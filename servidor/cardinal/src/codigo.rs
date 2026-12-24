//! Código en los eventos («código Semilla», especificacion/codigo.md): un lenguaje
//! pequeño en español, una instrucción por línea. Mismas reglas, mismos errores y
//! mismos resultados que `semilla/core/codigo.gd`; los casos compartidos de
//! `especificacion/casos_codigo.json` se prueban en los dos.
//!
//! Se compila al cargar el mundo a una lista de instrucciones y se ejecuta con
//! `avanzar`, que se detiene en cada acción y en cada «esperar» (quien llama ejecuta
//! la acción o espera, y vuelve a llamar).

use crate::eventos::Accion;
use crate::formula::{self, Nodo};
use crate::reglas::Variables;
use serde_json::{json, Value};

const MAX_LARGO: usize = 4000;
const MAX_LINEAS: usize = 200;
const MAX_INSTRUCCIONES: usize = 500;
const MAX_PROFUNDIDAD: usize = 10;
pub const MAX_PASOS: u32 = 10_000;
pub const MAX_ACCIONES: u32 = 100;
const MAX_ESPERA_S: f64 = 300.0;

const RESERVADAS: &[&str] = &["si", "sino", "entonces", "fin", "mientras", "hacer", "repetir", "veces", "parar", "y", "o", "no"];
const FUNCIONES_FORMULA: &[&str] = &["min", "max", "abs", "redondear", "piso", "techo", "raiz", "limitar", "si", "aleatorio", "azar"];

/// Acción -> (argumentos mínimos, máximos, tipos: 't' texto, 'f' fórmula, 'n' número,
/// 'v' valor de un componente: texto, verdadero/falso, número o fórmula)
const ACCIONES: &[(&str, usize, usize, &str)] = &[
    ("mensaje", 1, 2, "tt"), ("dar_objeto", 1, 2, "tf"), ("quitar_objeto", 1, 2, "tf"),
    ("dar_experiencia", 1, 1, "f"), ("danio", 1, 1, "f"), ("restaurar", 2, 2, "tf"),
    ("teletransportar", 3, 3, "nnn"), ("mover_bloque", 4, 5, "tnnnn"), ("ocultar_bloque", 1, 1, "t"),
    ("mostrar_bloque", 1, 1, "t"), ("aparecer_enemigo", 4, 4, "tnnn"), ("sonido", 1, 2, "tt"),
    ("logro", 2, 2, "tt"),
    // Entidades (especificacion/codigo.md, «Código por entidad»).
    ("cambiar", 2, 2, "tv"), ("cambiar_entidad", 3, 3, "ttv"), ("crear_entidad", 4, 4, "tfff"),
    ("borrar", 0, 0, ""), ("borrar_entidad", 1, 1, "t"),
    // La partida (especificacion/partida.md).
    ("sumar_puntos", 1, 1, "f"), ("poner_equipo", 1, 1, "t"), ("terminar_ronda", 0, 0, ""),
    ("anunciar", 1, 2, "tt"),
    // Código avanzado (especificacion/wasm.md): módulo, función y hasta 8 fórmulas.
    ("wasm", 2, 10, "ttffffffff"),
    // Física general (especificacion/fisica.md).
    ("empujar", 3, 3, "fff"), ("empujar_entidad", 4, 4, "tfff"), ("lanzar", 7, 7, "tffffff"),
    // Mundos de cubos (especificacion/voxeles.md).
    ("poner_voxel", 4, 4, "fffn"), ("quitar_voxel", 3, 3, "fff"),
];

const SIN_DESTINO: usize = usize::MAX;

/// formula(texto, permitidas, donde): compila una fórmula y revisa sus variables.
pub type CompilarFormula<'a> = &'a dyn Fn(&str, &[String], &str) -> Result<Nodo, String>;
/// compilar_accion(fuente, donde, permitidas): una acción escrita como en "hacer".
pub type CompilarAccion<'a> = &'a dyn Fn(&Value, &str, &[String]) -> Result<Accion, String>;

#[derive(Debug, Clone)]
pub enum Instr {
    /// La acción y, si la cantidad es una fórmula, esa fórmula.
    Accion(Accion, Option<Nodo>),
    Local(String, Nodo),
    /// Salta al destino si la fórmula vale 0.
    SiNo(Nodo, usize),
    Ir(usize),
    Esperar(Nodo),
    Parar,
}

/// Por dónde va una ejecución (se guarda mientras espera).
#[derive(Debug, Default, Clone)]
pub struct Estado {
    pub pc: usize,
    pub locales: Vec<(String, f64)>,
    pasos: u32,
    acciones: u32,
    /// Las variables del evento más las locales; se vuelven a leer después de cada acción.
    vars: Option<Variables>,
}

#[derive(Debug)]
pub enum Paso {
    Accion(Accion),
    Esperar(f64),
    Fin,
    /// "pasos" o "acciones"
    Cortado(&'static str),
}

struct Bloque {
    tipo: &'static str,
    linea: usize,
    pendiente: Option<usize>,
    saltos: Vec<usize>,
    tuvo_sino: bool,
    inicio: usize,
    contador: Option<String>,
}

fn mal(prefijo: &str, linea: usize, motivo: &str) -> String {
    if linea == 0 { format!("{prefijo}: {motivo}") } else { format!("{prefijo}, línea {linea}: {motivo}") }
}

/// Compila el código de un evento.
///   formula(texto, permitidas, donde) y compilar_accion(fuente, donde, permitidas) son los de los eventos.
pub fn compilar(
    texto: &Value, prefijo: &str, permitidas: &[String], formula: CompilarFormula, compilar_accion: CompilarAccion,
) -> Result<Vec<Instr>, String> {
    let Some(texto) = texto.as_str() else { return Err(mal(prefijo, 0, "'codigo' debe ser un texto")) };
    if texto.chars().count() > MAX_LARGO {
        return Err(mal(prefijo, 0, &format!("es muy largo (máximo {MAX_LARGO} caracteres)")));
    }
    let lineas: Vec<&str> = texto.split('\n').collect();
    if lineas.len() > MAX_LINEAS {
        return Err(mal(prefijo, 0, &format!("tiene demasiadas líneas (máximo {MAX_LINEAS})")));
    }
    let mut p: Vec<Instr> = vec![];
    let mut bloques: Vec<Bloque> = vec![];
    let mut locales: Vec<String> = vec![];
    let mut contadores = 0;
    let mut alguna = false;
    for (n, linea) in lineas.iter().enumerate() {
        let num = n + 1;
        let donde = format!("{prefijo}, línea {num}");
        let l = sin_comentario(linea).trim();
        if l.matches('"').count() % 2 == 1 {
            return Err(mal(prefijo, num, "falta cerrar las comillas"));
        }
        if l.is_empty() {
            continue;
        }
        alguna = true;
        let mut vars: Vec<String> = permitidas.to_vec();
        vars.extend(locales.iter().cloned());
        vars.extend(bloques.iter().filter_map(|b| b.contador.clone()));
        let palabra = l.split(' ').next().unwrap_or("");
        if let Some((destino, valor)) = asignacion(l) {
            if valor.is_empty() {
                return Err(mal(prefijo, num, "falta el valor después de '='"));
            }
            if destino.starts_with("mundo.") || destino.starts_with("marca.") || destino.starts_with("memoria.") {
                let punto = destino.find('.').unwrap();
                let tipo = if destino.starts_with("mundo.") { "variable" } else { &destino[..punto] };
                let a = compilar_accion(&json!({tipo: &destino[punto + 1..], "valor": valor}), &donde, &vars)?;
                p.push(Instr::Accion(a, None));
            } else if RESERVADAS.contains(&destino) {
                return Err(mal(prefijo, num, &format!("'{destino}' es una palabra del lenguaje y no puede ser una variable")));
            } else if FUNCIONES_FORMULA.contains(&destino) {
                return Err(mal(prefijo, num, &format!("'{destino}' es una función de las fórmulas y no puede ser una variable")));
            } else if !local_valida(destino) {
                return Err(mal(prefijo, num, &format!(
                    "no se puede guardar en '{destino}' (una variable local va en minúsculas, mundo.V o marca.M)"
                )));
            } else {
                let c = formula(valor, &vars, &donde)?;
                if !locales.iter().any(|x| x == destino) {
                    locales.push(destino.to_string());
                }
                p.push(Instr::Local(destino.to_string(), c));
            }
        } else if palabra == "si" {
            if !l.ends_with(" entonces") {
                return Err(mal(prefijo, num, "falta 'entonces' al final"));
            }
            profundidad(&bloques, prefijo, num)?;
            let c = formula(entre(l, "si", "entonces"), &vars, &donde)?;
            bloques.push(Bloque { tipo: "si", linea: num, pendiente: Some(p.len()), saltos: vec![], tuvo_sino: false, inicio: 0, contador: None });
            p.push(Instr::SiNo(c, SIN_DESTINO));
        } else if palabra == "sino" {
            if bloques.last().is_none_or(|b| b.tipo != "si" || b.tuvo_sino) {
                return Err(mal(prefijo, num, "'sino' sin un 'si' antes"));
            }
            let salto = p.len();
            p.push(Instr::Ir(SIN_DESTINO));
            let aqui = p.len();
            let b = bloques.last_mut().unwrap();
            b.saltos.push(salto);
            if let Some(i) = b.pendiente.take() {
                if let Instr::SiNo(_, d) = &mut p[i] {
                    *d = aqui;
                }
            }
            if l == "sino" {
                b.tuvo_sino = true;
            } else {
                let resto = l[4..].trim();
                if !resto.starts_with("si ") || !resto.ends_with(" entonces") {
                    return Err(mal(prefijo, num, "después de 'sino' va el fin de la línea o 'si ... entonces'"));
                }
                let c = formula(entre(resto, "si", "entonces"), &vars, &donde)?;
                bloques.last_mut().unwrap().pendiente = Some(p.len());
                p.push(Instr::SiNo(c, SIN_DESTINO));
            }
        } else if palabra == "mientras" {
            if !l.ends_with(" hacer") {
                return Err(mal(prefijo, num, "falta 'hacer' al final"));
            }
            profundidad(&bloques, prefijo, num)?;
            let c = formula(entre(l, "mientras", "hacer"), &vars, &donde)?;
            bloques.push(Bloque { tipo: "mientras", linea: num, pendiente: Some(p.len()), saltos: vec![], tuvo_sino: false, inicio: p.len(), contador: None });
            p.push(Instr::SiNo(c, SIN_DESTINO));
        } else if palabra == "repetir" {
            if !l.ends_with(" veces") {
                return Err(mal(prefijo, num, "falta 'veces' al final"));
            }
            profundidad(&bloques, prefijo, num)?;
            contadores += 1;
            let contador = format!("_r{contadores}");
            let c = formula(&format!("redondear({})", entre(l, "repetir", "veces")), &vars, &donde)?;
            p.push(Instr::Local(contador.clone(), c));
            let arriba = p.len();
            p.push(Instr::SiNo(interna(&format!("{contador} > 0")), SIN_DESTINO));
            bloques.push(Bloque { tipo: "repetir", linea: num, pendiente: Some(arriba), saltos: vec![], tuvo_sino: false, inicio: arriba, contador: Some(contador) });
        } else if l == "fin" {
            let Some(b) = bloques.pop() else { return Err(mal(prefijo, num, "'fin' sin un bloque que cerrar")) };
            if b.tipo == "mientras" {
                p.push(Instr::Ir(b.inicio));
            } else if let Some(c) = &b.contador {
                p.push(Instr::Local(c.clone(), interna(&format!("{c} - 1"))));
                p.push(Instr::Ir(b.inicio));
            }
            let aqui = p.len();
            if let Some(i) = b.pendiente {
                if let Instr::SiNo(_, d) = &mut p[i] {
                    *d = aqui;
                }
            }
            for s in b.saltos {
                p[s] = Instr::Ir(aqui);
            }
        } else if l == "parar" {
            p.push(Instr::Parar);
        } else if let Some((nombre, dentro)) = llamada(l) {
            let args = argumentos(dentro);
            if nombre == "esperar" {
                if args.len() != 1 || es_texto(&args[0]) {
                    return Err(mal(prefijo, num, "'esperar' lleva un número de segundos"));
                }
                p.push(Instr::Esperar(formula(&args[0], &vars, &donde)?));
            } else if let Some(spec) = ACCIONES.iter().find(|a| a.0 == nombre) {
                let (fuente, cantidad) = accion(spec, &args, prefijo, num)?;
                let cantidad = match cantidad {
                    Some(t) => Some(formula(&t, &vars, &donde)?),
                    None => None,
                };
                p.push(Instr::Accion(compilar_accion(&fuente, &donde, &vars)?, cantidad));
            } else {
                return Err(mal(prefijo, num, &format!("no se entiende '{nombre}': no es una acción ni una instrucción")));
            }
        } else {
            let corta: String = if palabra.chars().count() <= 30 { palabra.to_string() } else { palabra.chars().take(30).collect::<String>() + "…" };
            return Err(mal(prefijo, num, &format!("no se entiende '{corta}'")));
        }
        if p.len() > MAX_INSTRUCCIONES {
            return Err(mal(prefijo, num, &format!("el código es muy largo (más de {MAX_INSTRUCCIONES} instrucciones)")));
        }
    }
    if let Some(b) = bloques.last() {
        return Err(mal(prefijo, b.linea, &format!("falta 'fin' para cerrar el '{}'", b.tipo)));
    }
    if !alguna {
        return Err(mal(prefijo, 0, "el código está vacío"));
    }
    Ok(p)
}

fn profundidad(bloques: &[Bloque], prefijo: &str, num: usize) -> Result<(), String> {
    if bloques.len() >= MAX_PROFUNDIDAD {
        return Err(mal(prefijo, num, &format!("hay más de {MAX_PROFUNDIDAD} bloques uno dentro de otro")));
    }
    Ok(())
}

/// Fórmulas internas (los contadores de «repetir»): siempre bien escritas.
fn interna(texto: &str) -> Nodo {
    formula::compilar_texto(texto).map(|f| f.arbol).unwrap_or(Nodo::Num(0.0))
}

/// Una acción con sus argumentos -> la acción como en "hacer" (y la fórmula de la cantidad, si la hay).
fn accion(spec: &(&str, usize, usize, &str), args: &[String], prefijo: &str, num: usize) -> Result<(Value, Option<String>), String> {
    let (nombre, minimo, maximo, tipos) = *spec;
    if args.len() < minimo || args.len() > maximo {
        let cuantos = if minimo == maximo { minimo.to_string() } else { format!("{minimo} o {maximo}") };
        return Err(mal(prefijo, num, &format!("'{nombre}' lleva {cuantos} argumentos")));
    }
    let mut textos: Vec<String> = vec![];
    let mut numeros: Vec<f64> = vec![];
    let mut formulas: Vec<String> = vec![];
    let mut valor = Value::Null;
    for (i, a) in args.iter().enumerate() {
        match tipos.as_bytes()[i] {
            b'v' => {
                if a.is_empty() {
                    return Err(mal(prefijo, num, &format!("'{nombre}': falta el valor")));
                }
                valor = valor_de(a);
            }
            b't' => {
                if !es_texto(a) {
                    return Err(mal(prefijo, num, &format!("'{nombre}': el argumento {} debe ser un texto entre comillas", i + 1)));
                }
                textos.push(a[1..a.len() - 1].to_string());
            }
            b'n' => match numero(a) {
                Some(x) => numeros.push(x),
                None => return Err(mal(prefijo, num, &format!("'{nombre}': el argumento {} debe ser un número", i + 1))),
            },
            _ => {
                if es_texto(a) || a.is_empty() {
                    return Err(mal(prefijo, num, &format!("'{nombre}': el argumento {} debe ser una fórmula, no un texto", i + 1)));
                }
                formulas.push(a.clone());
            }
        }
    }
    let con_a = |mut v: Value| {
        if textos.len() > 1 {
            v["a"] = json!(textos[1]);
        }
        v
    };
    Ok(match nombre {
        "mensaje" => (con_a(json!({"mensaje": textos[0]})), None),
        "sonido" => (con_a(json!({"sonido": textos[0]})), None),
        "dar_objeto" | "quitar_objeto" => (json!({nombre: textos[0], "cantidad": 1}), formulas.first().cloned()),
        "dar_experiencia" | "danio" => (json!({nombre: formulas[0]}), None),
        "restaurar" => (json!({"restaurar": {textos[0].clone(): formulas[0]}}), None),
        "teletransportar" => (json!({"teletransportar": [numeros[0], numeros[1], numeros[2]]}), None),
        "mover_bloque" => {
            let mut v = json!({"mover_bloque": textos[0], "a": [numeros[0], numeros[1], numeros[2]]});
            if numeros.len() > 3 {
                v["duracion"] = json!(numeros[3]);
            }
            (v, None)
        }
        "ocultar_bloque" | "mostrar_bloque" => (json!({nombre: textos[0]}), None),
        "aparecer_enemigo" => (json!({"aparecer_enemigo": textos[0], "pos": [numeros[0], numeros[1], numeros[2]]}), None),
        "cambiar" => (json!({"cambiar_entidad": "", "campo": textos[0], "valor": valor}), None),
        "cambiar_entidad" => (json!({"cambiar_entidad": textos[0], "campo": textos[1], "valor": valor}), None),
        "crear_entidad" => (json!({"crear_entidad": textos[0], "pos": [formulas[0], formulas[1], formulas[2]]}), None),
        "borrar" => (json!({"borrar_entidad": ""}), None),
        "borrar_entidad" => (json!({"borrar_entidad": textos[0]}), None),
        "sumar_puntos" => (json!({"sumar_puntos": formulas[0]}), None),
        "poner_equipo" => (json!({"poner_equipo": textos[0]}), None),
        "terminar_ronda" => (json!({"terminar_ronda": true}), None),
        "anunciar" => (con_a(json!({"anunciar": textos[0]})), None),
        "wasm" => (json!({"wasm": textos[0], "funcion": textos[1], "args": formulas}), None),
        "empujar" => (json!({"empujar_entidad": "", "velocidad": formulas}), None),
        "empujar_entidad" => (json!({"empujar_entidad": textos[0], "velocidad": formulas}), None),
        "lanzar" => (json!({"lanzar": textos[0], "pos": formulas[..3], "velocidad": formulas[3..]}), None),
        "poner_voxel" => (json!({"poner_voxel": formulas, "material": numeros[0]}), None),
        "quitar_voxel" => (json!({"quitar_voxel": formulas}), None),
        _ => (json!({"logro": textos[0], "nombre": textos[1]}), None),
    })
}

/// El valor de un componente escrito en el código: "texto", verdadero, falso, un número o una
/// fórmula ({"formula": texto}, se calcula al ejecutarse).
fn valor_de(a: &str) -> Value {
    if es_texto(a) {
        return json!(a[1..a.len() - 1]);
    }
    if a == "verdadero" || a == "falso" {
        return json!(a == "verdadero");
    }
    if let Some(x) = numero(a) {
        return json!(x);
    }
    json!({"formula": a})
}

/// Quita el comentario (# fuera de los textos).
fn sin_comentario(linea: &str) -> &str {
    let mut en_texto = false;
    for (i, c) in linea.char_indices() {
        if c == '"' {
            en_texto = !en_texto;
        } else if c == '#' && !en_texto {
            return &linea[..i];
        }
    }
    linea
}

/// "si X entonces" -> "X"
fn entre<'a>(l: &'a str, inicio: &str, fin: &str) -> &'a str {
    l[inicio.len()..l.len() - fin.len()].trim()
}

/// `^([A-Za-z_][A-Za-z0-9_.]*)\s*=(?!=)\s*(.*)$` -> (destino, valor sin espacios a los lados)
fn asignacion(l: &str) -> Option<(&str, &str)> {
    let b = l.as_bytes();
    if b.is_empty() || !(b[0].is_ascii_alphabetic() || b[0] == b'_') {
        return None;
    }
    let mut i = 1;
    while i < b.len() && (b[i].is_ascii_alphanumeric() || b[i] == b'_' || b[i] == b'.') {
        i += 1;
    }
    let destino = &l[..i];
    let mut j = i;
    while j < b.len() && b[j].is_ascii_whitespace() {
        j += 1;
    }
    if j >= b.len() || b[j] != b'=' || (j + 1 < b.len() && b[j + 1] == b'=') {
        return None;
    }
    Some((destino, l[j + 1..].trim()))
}

/// `^([a-z_]+)\s*\((.*)\)$` -> (nombre, lo de dentro)
fn llamada(l: &str) -> Option<(&str, &str)> {
    let b = l.as_bytes();
    let mut i = 0;
    while i < b.len() && (b[i].is_ascii_lowercase() || b[i] == b'_') {
        i += 1;
    }
    if i == 0 {
        return None;
    }
    let mut j = i;
    while j < b.len() && b[j].is_ascii_whitespace() {
        j += 1;
    }
    if j >= b.len() || b[j] != b'(' || !l.ends_with(')') || l.len() < j + 2 {
        return None;
    }
    Some((&l[..i], &l[j + 1..l.len() - 1]))
}

/// `^[a-z][a-z0-9_]{0,29}$`
fn local_valida(s: &str) -> bool {
    let b = s.as_bytes();
    !b.is_empty() && b.len() <= 30 && b[0].is_ascii_lowercase()
        && b.iter().all(|c| c.is_ascii_lowercase() || c.is_ascii_digit() || *c == b'_')
}

/// `^-?[0-9]+(\.[0-9]+)?$`
fn numero(a: &str) -> Option<f64> {
    let s = a.strip_prefix('-').unwrap_or(a);
    let (entero, decimales) = match s.split_once('.') {
        Some((e, d)) => (e, Some(d)),
        None => (s, None),
    };
    let digitos = |t: &str| !t.is_empty() && t.bytes().all(|c| c.is_ascii_digit());
    if !digitos(entero) || decimales.is_some_and(|d| !digitos(d)) {
        return None;
    }
    a.parse().ok()
}

/// Separa los argumentos por las comas de primer nivel (fuera de textos y paréntesis).
fn argumentos(texto: &str) -> Vec<String> {
    if texto.trim().is_empty() {
        return vec![];
    }
    let (mut args, mut actual, mut nivel, mut en_texto) = (vec![], String::new(), 0, false);
    for c in texto.chars() {
        match c {
            '"' => en_texto = !en_texto,
            '(' if !en_texto => nivel += 1,
            ')' if !en_texto => nivel -= 1,
            ',' if !en_texto && nivel == 0 => {
                args.push(actual.trim().to_string());
                actual.clear();
                continue;
            }
            _ => {}
        }
        actual.push(c);
    }
    args.push(actual.trim().to_string());
    args
}

fn es_texto(a: &str) -> bool {
    a.len() >= 2 && a.starts_with('"') && a.ends_with('"')
}

// --- Ejecución --------------------------------------------------------------------

impl Estado {
    fn vars(&mut self, leer: &mut dyn FnMut() -> Variables) -> &Variables {
        if self.vars.is_none() {
            let mut v = leer();
            for (k, x) in &self.locales {
                v.insert(k.clone(), *x);
            }
            self.vars = Some(v);
        }
        self.vars.as_ref().unwrap()
    }

    fn calcular(&mut self, n: &Nodo, leer: &mut dyn FnMut() -> Variables) -> f64 {
        formula::evaluar(n, self.vars(leer))
    }
}

/// Sigue la ejecución hasta la próxima acción, un «esperar», el final o un tope.
///   leer(): las variables del evento en este momento.
pub fn avanzar(p: &[Instr], e: &mut Estado, leer: &mut dyn FnMut() -> Variables) -> Paso {
    loop {
        if e.pc >= p.len() {
            return Paso::Fin;
        }
        e.pasos += 1;
        if e.pasos > MAX_PASOS {
            return Paso::Cortado("pasos");
        }
        match &p[e.pc] {
            Instr::Local(nombre, f) => {
                let x = e.calcular(f, leer);
                match e.locales.iter_mut().find(|(n, _)| n == nombre) {
                    Some(l) => l.1 = x,
                    None => e.locales.push((nombre.clone(), x)),
                }
                if let Some(v) = &mut e.vars {
                    v.insert(nombre.clone(), x);
                }
                e.pc += 1;
            }
            Instr::SiNo(f, destino) => {
                e.pc = if e.calcular(f, leer) == 0.0 { *destino } else { e.pc + 1 };
            }
            Instr::Ir(destino) => e.pc = *destino,
            Instr::Parar => {
                e.pc = p.len();
                return Paso::Fin;
            }
            Instr::Esperar(f) => {
                let s = e.calcular(f, leer).clamp(0.0, MAX_ESPERA_S);
                e.pc += 1;
                return Paso::Esperar(s);
            }
            Instr::Accion(a, cantidad) => {
                e.acciones += 1;
                if e.acciones > MAX_ACCIONES {
                    return Paso::Cortado("acciones");
                }
                let mut a = a.clone();
                if let Some(f) = cantidad {
                    let c = (formula::redondear(e.calcular(f, leer)) as i64).clamp(1, 99);
                    if let Accion::DarObjeto { cantidad, .. } | Accion::QuitarObjeto { cantidad, .. } = &mut a {
                        *cantidad = c;
                    }
                }
                e.pc += 1;
                e.vars = None; // la acción puede cambiar el mundo: se vuelve a leer
                return Paso::Accion(a);
            }
        }
    }
}

#[cfg(test)]
mod pruebas {
    use super::*;
    use crate::fisica::V3;
    use serde_json::Map;

    /// Una acción ejecutada, con sus fórmulas ya calculadas (como en semilla/pruebas/prueba_codigo.gd).
    fn normalizar(a: &Accion, v: &Variables, jugador: &str) -> Value {
        let calc = |n: &Nodo| formula::evaluar(n, v);
        let entero = |n: &Nodo| (formula::redondear(calc(n)) as i64).max(0);
        let pos = |p: &V3| json!([p.x, p.y, p.z]);
        match a {
            Accion::Mensaje { texto, a_todos } => {
                let mut t = texto.replace("{jugador}", jugador);
                for (k, x) in v {
                    let bonito = if (x - x.round()).abs() < 1e-9 { format!("{}", *x as i64) } else { format!("{x:.1}") };
                    t = t.replace(&format!("{{{k}}}"), &bonito);
                }
                json!({"tipo": "mensaje", "texto": t, "a_todos": a_todos})
            }
            Accion::DarObjeto { objeto, cantidad } => json!({"tipo": "dar_objeto", "objeto": objeto, "cantidad": cantidad}),
            Accion::QuitarObjeto { objeto, cantidad } => json!({"tipo": "quitar_objeto", "objeto": objeto, "cantidad": cantidad}),
            Accion::DarExperiencia(n) => json!({"tipo": "dar_experiencia", "valor": entero(n)}),
            Accion::Danio(n) => json!({"tipo": "danio", "valor": entero(n)}),
            Accion::Restaurar(l) => {
                let m: Map<String, Value> = l.iter().map(|(r, n)| (r.clone(), json!(entero(n)))).collect();
                json!({"tipo": "restaurar", "restaura": m})
            }
            Accion::Variable { nombre, valor } => json!({"tipo": "variable", "nombre": nombre, "valor": calc(valor)}),
            Accion::Marca { nombre, valor } => json!({"tipo": "marca", "nombre": nombre, "valor": calc(valor)}),
            Accion::Teletransportar(p) => json!({"tipo": "teletransportar", "pos": pos(p)}),
            Accion::MoverBloque { bloque, pos: p, duracion } => json!({"tipo": "mover_bloque", "bloque": bloque, "pos": pos(p), "duracion": duracion}),
            Accion::OcultarBloque(b) => json!({"tipo": "ocultar_bloque", "bloque": b}),
            Accion::MostrarBloque(b) => json!({"tipo": "mostrar_bloque", "bloque": b}),
            Accion::AparecerEnemigo { tipo, pos: p } => json!({"tipo": "aparecer_enemigo", "enemigo": tipo, "pos": pos(p)}),
            Accion::Logro { id, nombre } => json!({"tipo": "logro", "logro": id, "nombre": nombre}),
            Accion::Sonido { nombre, a_todos } => json!({"tipo": "sonido", "sonido": nombre, "a_todos": a_todos}),
            Accion::Esperar(s) => json!({"tipo": "esperar", "segundos": s}),
            Accion::CambiarEntidad { entidad, cambios, formulas } => {
                let mut c = cambios.clone();
                for comp in c.values_mut().filter_map(Value::as_object_mut) {
                    for valor in comp.values_mut() {
                        if let Some(t) = valor.as_str() {
                            let mut t = t.replace("{jugador}", jugador);
                            for (k, x) in v {
                                let bonito = if (x - x.round()).abs() < 1e-9 { format!("{}", *x as i64) } else { format!("{x:.1}") };
                                t = t.replace(&format!("{{{k}}}"), &bonito);
                            }
                            *valor = json!(t);
                        }
                    }
                }
                for (comp, campo, f) in formulas {
                    let x = calc(f);
                    let valor = if crate::eventos::BOOLEANOS.contains(&format!("{comp}.{campo}").as_str()) { json!(x != 0.0) } else { json!(x) };
                    if let Some(m) = c.entry(comp.clone()).or_insert_with(|| json!({})).as_object_mut() {
                        m.insert(campo.clone(), valor);
                    }
                }
                json!({"tipo": "cambiar_entidad", "entidad": entidad, "componentes": c})
            }
            Accion::CrearEntidad { tipo, pos: p } => json!({"tipo": "crear_entidad", "entidad": tipo, "pos": [calc(&p[0]), calc(&p[1]), calc(&p[2])]}),
            Accion::BorrarEntidad(id) => json!({"tipo": "borrar_entidad", "entidad": id}),
            Accion::Memoria { nombre, valor } => json!({"tipo": "memoria", "nombre": nombre, "valor": calc(valor)}),
            Accion::SumarPuntos(n) => json!({"tipo": "sumar_puntos", "valor": formula::redondear(calc(n)) as i64}),
            Accion::PonerEquipo(e) => json!({"tipo": "poner_equipo", "equipo": e}),
            Accion::TerminarRonda => json!({"tipo": "terminar_ronda"}),
            Accion::Anunciar { texto, a_todos } => {
                let mut t = texto.replace("{jugador}", jugador);
                for (k, x) in v {
                    let bonito = if (x - x.round()).abs() < 1e-9 { format!("{}", *x as i64) } else { format!("{x:.1}") };
                    t = t.replace(&format!("{{{k}}}"), &bonito);
                }
                json!({"tipo": "anunciar", "texto": t, "a_todos": a_todos})
            }
            Accion::EmpujarEntidad { entidad, vel } => {
                json!({"tipo": "empujar_entidad", "entidad": entidad, "velocidad": vel.iter().map(calc).collect::<Vec<f64>>()})
            }
            Accion::Lanzar { tipo, pos, vel } => json!({"tipo": "lanzar", "entidad": tipo,
                "pos": pos.iter().map(calc).collect::<Vec<f64>>(), "velocidad": vel.iter().map(calc).collect::<Vec<f64>>()}),
            Accion::PonerVoxel { pos, material } => {
                json!({"tipo": "poner_voxel", "pos": pos.iter().map(calc).collect::<Vec<f64>>(), "material": material})
            }
            Accion::Wasm { modulo, funcion, args } => {
                json!({"tipo": "wasm", "modulo": modulo, "funcion": funcion, "args": args.iter().map(calc).collect::<Vec<f64>>()})
            }
        }
    }

    fn igual(a: &Value, b: &Value) -> bool {
        match (a, b) {
            (Value::Number(x), Value::Number(y)) => (x.as_f64().unwrap() - y.as_f64().unwrap()).abs() < 1e-4,
            (Value::Array(x), Value::Array(y)) => x.len() == y.len() && x.iter().zip(y).all(|(p, q)| igual(p, q)),
            (Value::Object(x), Value::Object(y)) => x.len() == y.len() && x.iter().all(|(k, p)| y.get(k).is_some_and(|q| igual(p, q))),
            _ => a == b,
        }
    }

    #[test]
    fn casos_compartidos_con_godot() {
        let datos: Value = serde_json::from_str(include_str!("../../../especificacion/casos_codigo.json")).unwrap();
        let mundo = &datos["mundo"];
        let jugador_nombre = mundo["jugador"].as_str().unwrap();
        let catalogo: Map<String, Value> = mundo["objetos"].as_array().unwrap().iter().map(|o| (o.as_str().unwrap().to_string(), json!({}))).collect();
        let estadisticas: Vec<String> = mundo["estadisticas"].as_array().unwrap().iter().map(|s| s.as_str().unwrap().to_string()).collect();
        let bloques: Vec<Value> = mundo["bloques"].as_array().unwrap().iter().map(|b| json!({"id": b, "pos": [0, 0, 0], "tam": [1, 1, 1]})).collect();
        let tipos: Map<String, Value> = mundo["tipos_enemigo"].as_array().unwrap().iter().map(|t| (t.as_str().unwrap().to_string(), json!({"vida": 10}))).collect();
        let mut fallos = vec![];
        for caso in datos["casos"].as_array().unwrap() {
            let nombre = caso["nombre"].as_str().unwrap();
            // Código de un evento («cuando») o de un tipo de entidad («tipo_entidad» y «suceso»).
            let suceso = caso.get("suceso").and_then(Value::as_str);
            let cuando = caso.get("cuando").and_then(Value::as_str).unwrap_or("");
            let mut ev = json!({"cuando": cuando, "codigo": caso["codigo"]});
            if caso.get("hacer_tambien").and_then(Value::as_bool).unwrap_or(false) {
                ev["hacer"] = json!([{"mensaje": "x"}]);
            }
            let mut tipos_entidad = mundo["tipos_entidad"].clone();
            if let Some(s) = suceso {
                let t = &mut tipos_entidad[caso["tipo_entidad"].as_str().unwrap()];
                t["codigo"] = match caso.get("codigo_entidad") {
                    Some(c) => c.clone(),
                    None if s == "cada" => json!({"cada": {"segundos": 2, "codigo": caso["codigo"]}}),
                    None => json!({s: caso["codigo"]}),
                };
            }
            let eventos_mundo = if suceso.is_some() { json!([]) } else { json!([ev]) };
            let d = json!({"variables": mundo["variables"], "bloques": bloques, "tipos_enemigo": tipos, "eventos": eventos_mundo,
                "tipos_entidad": tipos_entidad, "entidades": mundo["entidades"],
                "partida": mundo["partida"], "recursos": mundo["recursos"], "voxeles": mundo["voxeles"]});
            let r = crate::eventos::compilar(d.as_object().unwrap(), &catalogo, &estadisticas);
            if let Some(error) = caso.get("error").and_then(Value::as_str) {
                match r {
                    Err(m) if m.contains(error) => {}
                    otro => fallos.push(format!("{nombre}: se esperaba el error «{error}», dio {:?}", otro.err())),
                }
                continue;
            }
            let eventos = match r {
                Ok(e) => e,
                Err(m) => {
                    fallos.push(format!("{nombre}: no compiló: {m}"));
                    continue;
                }
            };
            let (programa, con_jugador) = match suceso {
                Some(s) => (eventos.codigo(caso["tipo_entidad"].as_str().unwrap(), s).expect("un tipo con código").programa.clone(), s != "cada"),
                None => (eventos.eventos[0].codigo.clone().expect("un evento con código"), cuando != "inicio" && cuando != "cada"),
            };
            let mut vars = Variables::new();
            vars.insert("jugadores".into(), 1.0);
            for (k, x) in mundo["variables"].as_object().unwrap() {
                vars.insert(format!("mundo.{k}"), x.as_f64().unwrap());
            }
            for (k, x) in caso["variables"].as_object().unwrap() {
                vars.insert(k.clone(), x.as_f64().unwrap());
            }
            let mut hechas: Vec<Value> = vec![];
            let mut estado = Estado::default();
            loop {
                let base = vars.clone();
                match avanzar(&programa, &mut estado, &mut || base.clone()) {
                    Paso::Fin => break,
                    Paso::Cortado(_) => {
                        hechas.push(json!({"tipo": "cortado"}));
                        break;
                    }
                    Paso::Esperar(s) => hechas.push(json!({"tipo": "esperar", "segundos": s})),
                    Paso::Accion(a) => {
                        let mut v = vars.clone();
                        for (k, x) in &estado.locales {
                            v.insert(k.clone(), *x);
                        }
                        hechas.push(normalizar(&a, &v, if con_jugador { jugador_nombre } else { "" }));
                        match &a {
                            Accion::Variable { nombre, valor } => { vars.insert(format!("mundo.{nombre}"), formula::evaluar(valor, &v)); }
                            Accion::Marca { nombre, valor } => { vars.insert(format!("marca.{nombre}"), formula::evaluar(valor, &v)); }
                            Accion::Memoria { nombre, valor } => { vars.insert(format!("memoria.{nombre}"), formula::evaluar(valor, &v)); }
                            _ => {}
                        }
                    }
                }
            }
            if let Some(cuenta) = caso.get("cuenta").and_then(Value::as_u64) {
                let ultima = hechas.last().map(|h| h["tipo"].clone()).unwrap_or(Value::Null);
                if hechas.len() as u64 != cuenta || ultima != caso["ultima"] {
                    fallos.push(format!("{nombre}: {} acciones, la última {ultima}", hechas.len()));
                }
                continue;
            }
            let obtenido = Value::Array(hechas);
            if !igual(&obtenido, &caso["acciones"]) {
                fallos.push(format!("{nombre}:\n  esperado {}\n  obtenido {obtenido}", caso["acciones"]));
            }
        }
        assert!(fallos.is_empty(), "{} casos fallan:\n{}", fallos.len(), fallos.join("\n"));
    }
}
