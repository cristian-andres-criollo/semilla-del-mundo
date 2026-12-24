//! Los eventos de un mundo (especificacion/mundo.md, «Eventos»): "cuando pasa X,
//! si se cumple Y, haz Z". Aquí se compilan y validan, con los mismos errores
//! que `semilla/cardinal/eventos.gd`; los ejecuta `juego.rs`.

use crate::fisica::V3;
use crate::formula::{self, Nodo};
use serde_json::{Map, Value};
use std::sync::Arc;

const MAX_EVENTOS: usize = 200;
const MAX_ACCIONES: usize = 20;
const MAX_ZONAS: usize = 100;
const MAX_VARIABLES: usize = 100;
const MAX_ESPERA_S: f64 = 300.0;
const MIN_CADA_S: f64 = 1.0;

const DISPARADORES: &[&str] = &["inicio", "cada", "entrar_mundo", "entrar_zona", "salir_zona", "derrotar", "recoger", "hablar", "morir", "ronda_empieza", "ronda_termina",
    "romper_voxel", "poner_voxel"];
/// Disparadores sin jugador.
const SIN_JUGADOR: &[&str] = &["inicio", "cada", "ronda_empieza", "ronda_termina"];
const ACCIONES: &[&str] = &[
    "mensaje", "dar_objeto", "quitar_objeto", "dar_experiencia", "restaurar", "danio", "teletransportar", "variable",
    "marca", "mover_bloque", "ocultar_bloque", "mostrar_bloque", "aparecer_enemigo", "esperar", "sonido", "logro",
    "cambiar_entidad", "crear_entidad", "borrar_entidad", "memoria", "sumar_puntos", "poner_equipo", "terminar_ronda", "anunciar", "wasm", "empujar_entidad", "lanzar", "poner_voxel",
    "quitar_voxel",
];
// --- Código por entidad (especificacion/codigo.md, «Código por entidad») ---
/// Sucesos a los que reacciona el código de un tipo de entidad.
pub const SUCESOS: &[&str] = &["bajar", "cada", "chocar", "danio", "entrar", "salir", "subir", "tecla", "tocar", "usar"];
/// Lo que el código puede leer de su entidad.
const VARIABLES_ENTIDAD: &[&str] = &[
    "entidad.x", "entidad.y", "entidad.z", "entidad.giro", "entidad.vida", "entidad.vida_max", "entidad.vx", "entidad.vy", "entidad.vz",
];
/// Campos que el código puede cambiar con cambiar("componente.campo", valor).
const CAMPOS: &[(&str, &[&str])] = &[
    ("modelo", &["forma", "color", "brillo", "recurso", "escala"]), ("colision", &["solida"]),
    ("vida", &["max", "reaparecer", "experiencia"]), ("recogible", &["objeto", "cantidad", "reaparecer"]),
    ("movimiento", &["tipo", "velocidad"]), ("etiqueta", &["texto", "color"]), ("red", &["distancia"]),
];
/// Campos de sí o no: una fórmula que no vale 0 es «verdadero».
pub const BOOLEANOS: &[&str] = &["colision.solida", "modelo.brillo"];
pub const MAX_MEMORIA: usize = 20;
pub const MAX_CREADAS: usize = 100;
pub const MAX_EJECUCIONES_POR_SEGUNDO: u32 = 200;
const MAX_CADA_ENTIDAD_S: f64 = 3600.0;
pub const DISTANCIA_TECLA: f64 = 10.0;
pub const MAX_TECLA: usize = 20;

/// Acciones que necesitan a un jugador (no valen en "inicio", "cada" ni los de ronda).
const DEL_JUGADOR: &[&str] = &[
    "dar_objeto", "quitar_objeto", "dar_experiencia", "restaurar", "danio", "teletransportar", "marca", "logro", "sumar_puntos",
    "poner_equipo",
];

#[derive(Debug, Clone)]
pub enum Zona {
    Circulo { centro: V3, radio: f64, alto: f64 },
    Caja { pos: V3, tam: V3 },
}

impl Zona {
    pub fn contiene(&self, p: &V3) -> bool {
        match self {
            Zona::Circulo { centro, radio, alto } => p.distancia_plana(centro) <= *radio && (p.y - centro.y).abs() <= *alto,
            Zona::Caja { pos, tam } => {
                let (min, max) = (*pos - *tam * 0.5, *pos + *tam * 0.5);
                p.x >= min.x && p.x <= max.x && p.y >= min.y - 0.1 && p.y <= max.y && p.z >= min.z && p.z <= max.z
            }
        }
    }
}

#[derive(Debug, Clone)]
pub enum Accion {
    Mensaje { texto: String, a_todos: bool },
    DarObjeto { objeto: String, cantidad: i64 },
    QuitarObjeto { objeto: String, cantidad: i64 },
    DarExperiencia(Nodo),
    Danio(Nodo),
    Restaurar(Vec<(String, Nodo)>),
    Teletransportar(V3),
    Variable { nombre: String, valor: Nodo },
    Marca { nombre: String, valor: Nodo },
    OcultarBloque(String),
    MostrarBloque(String),
    MoverBloque { bloque: String, pos: V3, duracion: f64 },
    AparecerEnemigo { tipo: String, pos: V3 },
    /// Cambia componentes de la entidad con ese `id` ("" = la que ejecuta el código;
    /// especificacion/entidades.md). `formulas`: (componente, campo, fórmula) que se calculan al ejecutarse.
    CambiarEntidad { entidad: String, cambios: Map<String, Value>, formulas: Vec<(String, String, Nodo)> },
    CrearEntidad { tipo: String, pos: [Nodo; 3] },
    /// "" = la que ejecuta el código.
    BorrarEntidad(String),
    Memoria { nombre: String, valor: Nodo },
    Esperar(f64),
    Sonido { nombre: String, a_todos: bool },
    Logro { id: String, nombre: String },
    // La partida (especificacion/partida.md).
    SumarPuntos(Nodo),
    PonerEquipo(String),
    TerminarRonda,
    Anunciar { texto: String, a_todos: bool },
    /// Código avanzado (especificacion/wasm.md): una función de un módulo WebAssembly.
    Wasm { modulo: String, funcion: String, args: Vec<Nodo> },
    /// Física general (especificacion/fisica.md): "" = la entidad que corre el código.
    EmpujarEntidad { entidad: String, vel: [Nodo; 3] },
    Lanzar { tipo: String, pos: [Nodo; 3], vel: [Nodo; 3] },
    /// Mundos de cubos (especificacion/voxeles.md): 0 = quitar.
    PonerVoxel { pos: [Nodo; 3], material: u8 },
}

impl Accion {
    pub fn del_jugador(&self) -> bool {
        matches!(
            self,
            Accion::DarObjeto { .. } | Accion::QuitarObjeto { .. } | Accion::DarExperiencia(_) | Accion::Restaurar(_)
                | Accion::Danio(_) | Accion::Teletransportar(_) | Accion::Marca { .. } | Accion::Logro { .. }
                | Accion::SumarPuntos(_) | Accion::PonerEquipo(_)
        )
    }
}

#[derive(Debug, Clone)]
pub struct Evento {
    pub id: String,
    pub cuando: String,
    pub indice: usize,
    pub una_vez: bool,
    pub una_vez_por_jugador: bool,
    pub espera: f64,
    /// (clave, valor): "zona", "enemigo", "objeto" o "npc" ("" = cualquiera).
    pub filtro: Option<(String, String)>,
    pub segundos: f64,
    pub si: Option<Nodo>,
    pub hacer: Vec<Accion>,
    /// El código del evento (especificacion/codigo.md), en lugar de `hacer`.
    pub codigo: Option<Arc<Vec<crate::codigo::Instr>>>,
}

/// El código de un tipo de entidad para un suceso.
#[derive(Debug, Clone)]
pub struct CodigoEntidad {
    pub suceso: String,
    /// Solo en «cada».
    pub segundos: f64,
    pub programa: Arc<Vec<crate::codigo::Instr>>,
}

pub struct Eventos {
    pub eventos: Vec<Evento>,
    pub variables: Vec<(String, f64)>,
    pub zonas: Vec<(String, Zona)>,
    /// tipo de entidad -> su código por suceso
    pub codigos: Vec<(String, Vec<CodigoEntidad>)>,
}

impl Eventos {
    pub fn codigo(&self, tipo: &str, suceso: &str) -> Option<&CodigoEntidad> {
        self.codigos.iter().find(|(t, _)| t == tipo)?.1.iter().find(|c| c.suceso == suceso)
    }
}

/// `^[a-z_][a-z0-9_]{0,29}$`
fn nombre_valido(s: &str) -> bool {
    let b = s.as_bytes();
    !b.is_empty() && b.len() <= 30 && (b[0].is_ascii_lowercase() || b[0] == b'_')
        && b.iter().all(|c| c.is_ascii_lowercase() || c.is_ascii_digit() || *c == b'_')
}

pub fn v3(v: Option<&Value>) -> Option<V3> {
    match v.and_then(Value::as_array) {
        Some(a) if a.len() == 3 && a.iter().all(Value::is_number) => {
            Some(V3::new(a[0].as_f64()?, a[1].as_f64()?, a[2].as_f64()?))
        }
        _ => None,
    }
}

fn texto(v: &Value) -> String {
    match v {
        Value::String(s) => s.clone(),
        otro => otro.to_string(),
    }
}

/// Compila y valida las zonas, variables y eventos del mundo.
pub fn compilar(d: &Map<String, Value>, catalogo: &Map<String, Value>, estadisticas: &[String]) -> Result<Eventos, String> {
    let vacio = Map::new();
    let variables = match d.get("variables") {
        None => &vacio,
        Some(Value::Object(m)) if m.len() <= MAX_VARIABLES => m,
        _ => return Err(format!("'variables' debe ser un objeto con hasta {MAX_VARIABLES} variables")),
    };
    let mut lista_variables = vec![];
    for (nombre, v) in variables {
        match v.as_f64() {
            Some(x) if nombre_valido(nombre) => lista_variables.push((nombre.clone(), x)),
            _ => return Err(format!("la variable '{nombre}' debe tener un nombre en minúsculas y un valor numérico")),
        }
    }
    let zonas = match d.get("zonas") {
        None => &vacio,
        Some(Value::Object(m)) if m.len() <= MAX_ZONAS => m,
        _ => return Err(format!("'zonas' debe ser un objeto con hasta {MAX_ZONAS} zonas")),
    };
    let mut lista_zonas = vec![];
    for (nombre, z) in zonas {
        let Value::Object(z) = z else {
            return Err(format!("la zona '{nombre}' debe tener un nombre en minúsculas y ser un objeto {{ }}"));
        };
        if !nombre_valido(nombre) {
            return Err(format!("la zona '{nombre}' debe tener un nombre en minúsculas y ser un objeto {{ }}"));
        }
        let zona = if let (Some(centro), Some(radio)) = (v3(z.get("centro")), z.get("radio").and_then(Value::as_f64)) {
            Zona::Circulo { centro, radio, alto: z.get("alto").and_then(Value::as_f64).unwrap_or(3.0) }
        } else if let (Some(pos), Some(tam)) = (v3(z.get("pos")), v3(z.get("tam"))) {
            Zona::Caja { pos, tam }
        } else {
            return Err(format!("la zona '{nombre}' necesita 'centro' y 'radio', o 'pos' y 'tam' como [x, y, z]"));
        };
        lista_zonas.push((nombre.clone(), zona));
    }
    let mut ids_bloques: Vec<String> = vec![];
    for b in d.get("bloques").and_then(Value::as_array).into_iter().flatten() {
        if let Some(id) = b.get("id") {
            match id.as_str() {
                Some(s) if nombre_valido(s) && !ids_bloques.iter().any(|x| x == s) => ids_bloques.push(s.to_string()),
                _ => return Err(format!("el id de bloque '{}' no es válido o está repetido", texto(id))),
            }
        }
    }
    let tipos_enemigo = d.get("tipos_enemigo").and_then(Value::as_object).cloned().unwrap_or_default();
    let npcs: Vec<String> = d.get("npcs").and_then(Value::as_array).into_iter().flatten()
        .filter_map(|n| n.get("id").map(texto)).collect();

    let lista = match d.get("eventos") {
        None => vec![],
        Some(Value::Array(a)) if a.len() <= MAX_EVENTOS => a.clone(),
        _ => return Err(format!("'eventos' debe ser una lista de hasta {MAX_EVENTOS} eventos")),
    };
    let mut compilados = vec![];
    for (i, e) in lista.iter().enumerate() {
        let mut nombre_evento = format!("el evento {}", i + 1);
        let Value::Object(e) = e else { return Err(format!("{nombre_evento} debe ser un objeto {{ }}")) };
        if let Some(id) = e.get("id") {
            nombre_evento = format!("el evento '{}'", texto(id));
        }
        let cuando = e.get("cuando").map(texto).unwrap_or_default();
        if !DISPARADORES.contains(&cuando.as_str()) {
            return Err(format!("{nombre_evento} necesita 'cuando': uno de {}", DISPARADORES.join(", ")));
        }
        let con_jugador = !SIN_JUGADOR.contains(&cuando.as_str());
        let mut ev = Evento {
            id: e.get("id").map(texto).unwrap_or_else(|| format!("evento_{}", i + 1)),
            cuando: cuando.clone(),
            indice: i,
            una_vez: e.get("una_vez").and_then(Value::as_bool).unwrap_or(false),
            una_vez_por_jugador: e.get("una_vez_por_jugador").and_then(Value::as_bool).unwrap_or(false),
            espera: e.get("espera").and_then(Value::as_f64).unwrap_or(0.0).clamp(0.0, 3600.0),
            filtro: None,
            segundos: 0.0,
            si: None,
            hacer: vec![],
            codigo: None,
        };
        match cuando.as_str() {
            "entrar_zona" | "salir_zona" => {
                let zona = e.get("zona").map(texto).unwrap_or_default();
                if !lista_zonas.iter().any(|(n, _)| *n == zona) {
                    return Err(format!("{nombre_evento} usa la zona '{zona}', que no está en 'zonas'"));
                }
                ev.filtro = Some(("zona".into(), zona));
            }
            "derrotar" => {
                let enemigo = e.get("enemigo").map(texto).unwrap_or_default();
                if e.contains_key("enemigo") && !tipos_enemigo.contains_key(&enemigo) {
                    return Err(format!("{nombre_evento} usa el enemigo '{enemigo}', que no está en 'tipos_enemigo'"));
                }
                ev.filtro = Some(("enemigo".into(), enemigo));
            }
            "recoger" => {
                let objeto = e.get("objeto").map(texto).unwrap_or_default();
                if e.contains_key("objeto") && !catalogo.contains_key(&objeto) {
                    return Err(format!("{nombre_evento} usa el objeto '{objeto}', que no existe"));
                }
                ev.filtro = Some(("objeto".into(), objeto));
            }
            "romper_voxel" | "poner_voxel" => {
                let material = e.get("material").map(texto).unwrap_or_default();
                let existe = d.get("voxeles").and_then(|v| v.get("materiales")).and_then(|m| m.get(&material)).is_some();
                if e.contains_key("material") && !existe {
                    return Err(format!("{nombre_evento} usa el material {material}, que no está en 'voxeles.materiales'"));
                }
                ev.filtro = Some(("material".into(), material));
            }
            "hablar" => {
                let npc = e.get("npc").map(texto).unwrap_or_default();
                if e.contains_key("npc") && !npcs.contains(&npc) {
                    return Err(format!("{nombre_evento} usa el NPC '{npc}', que no existe"));
                }
                ev.filtro = Some(("npc".into(), npc));
            }
            "cada" => match e.get("segundos").and_then(Value::as_f64) {
                Some(s) if s >= MIN_CADA_S => ev.segundos = s,
                _ => return Err(format!("{nombre_evento} necesita 'segundos' (al menos {})", MIN_CADA_S as i64)),
            },
            _ => {}
        }
        let mut permitidas = permitidas(&lista_variables, estadisticas, catalogo, con_jugador);
        if cuando == "ronda_termina" {
            permitidas.push("ganador_equipo".into());
        }
        if cuando == "romper_voxel" || cuando == "poner_voxel" {
            permitidas.extend(["voxel_x", "voxel_y", "voxel_z", "voxel_material"].map(String::from));
        }
        if let Some(si) = e.get("si") {
            ev.si = Some(formula_con(si, &permitidas, &format!("{nombre_evento} ('si')"))?);
        }
        if let Some(fuente) = e.get("codigo") {
            if e.contains_key("hacer") {
                return Err(format!("{nombre_evento}: usa 'hacer' o 'codigo', no los dos"));
            }
            let programa = crate::codigo::compilar(
                fuente,
                &format!("{nombre_evento}, código"),
                &permitidas,
                &|texto, vars, donde| formula_con(&Value::String(texto.to_string()), vars, donde),
                &|a, donde, vars| accion(a, donde, con_jugador, vars, variables, catalogo, estadisticas, &ids_bloques, &tipos_enemigo, d, ""),
            )?;
            ev.codigo = Some(Arc::new(programa));
            compilados.push(ev);
            continue;
        }
        let hacer = match e.get("hacer") {
            Some(Value::Array(a)) if !a.is_empty() && a.len() <= MAX_ACCIONES => a,
            _ => return Err(format!("{nombre_evento} necesita 'hacer': una lista de 1 a {MAX_ACCIONES} acciones")),
        };
        for (j, a) in hacer.iter().enumerate() {
            let donde = format!("{nombre_evento}, acción {}", j + 1);
            ev.hacer.push(accion(a, &donde, con_jugador, &permitidas, variables, catalogo, estadisticas, &ids_bloques, &tipos_enemigo, d, "")?);
        }
        compilados.push(ev);
    }
    // El código de cada tipo de entidad (`tipos_entidad.X.codigo`), en orden alfabético.
    let mut codigos = vec![];
    let tipos_entidad = d.get("tipos_entidad").and_then(Value::as_object).cloned().unwrap_or_default();
    let mut ids: Vec<&String> = tipos_entidad.keys().collect();
    ids.sort();
    for tipo in ids {
        let Some(fuente_tipo) = tipos_entidad[tipo].as_object().and_then(|t| t.get("codigo")) else { continue };
        let quien = format!("el tipo de entidad '{tipo}'");
        let Some(cod) = fuente_tipo.as_object() else {
            return Err(format!("{quien}: 'codigo' debe ser un objeto {{ suceso: \"código\" }}"));
        };
        let mut sucesos: Vec<&String> = cod.keys().collect();
        sucesos.sort();
        let mut lista = vec![];
        for suceso in sucesos {
            if !SUCESOS.contains(&suceso.as_str()) {
                return Err(format!("{quien} usa el suceso '{suceso}', que no existe (hay: {})", SUCESOS.join(", ")));
            }
            let mut fuente = &cod[suceso];
            let mut segundos = 0.0;
            if suceso == "cada" {
                let seg = fuente.get("segundos").and_then(Value::as_f64);
                match (seg, fuente.get("codigo")) {
                    (Some(s), Some(c)) if (MIN_CADA_S..=MAX_CADA_ENTIDAD_S).contains(&s) => {
                        segundos = s;
                        fuente = c;
                    }
                    _ => return Err(format!("{quien}, código 'cada': necesita {{\"segundos\": de 1 a 3600, \"codigo\": \"...\"}}")),
                }
            }
            let con_jugador = suceso != "cada";
            let mut permitidas = permitidas(&lista_variables, estadisticas, catalogo, con_jugador);
            permitidas.extend(VARIABLES_ENTIDAD.iter().map(|v| v.to_string()));
            permitidas.push("memoria.*".into());
            match suceso.as_str() {
                "danio" => permitidas.push("danio_recibido".into()),
                "tecla" => permitidas.push("tecla".into()),
                "chocar" => permitidas.extend(["choque_x", "choque_y", "choque_z", "choque_fuerza"].map(String::from)),
                _ => {}
            }
            let programa = crate::codigo::compilar(
                fuente,
                &format!("{quien}, código '{suceso}'"),
                &permitidas,
                &|texto, vars, donde| formula_con(&Value::String(texto.to_string()), vars, donde),
                &|a, donde, vars| accion(a, donde, con_jugador, vars, variables, catalogo, estadisticas, &ids_bloques, &tipos_enemigo, d, tipo),
            )?;
            lista.push(CodigoEntidad { suceso: suceso.clone(), segundos, programa: Arc::new(programa) });
        }
        codigos.push((tipo.clone(), lista));
    }
    Ok(Eventos { eventos: compilados, variables: lista_variables, zonas: lista_zonas, codigos })
}

/// La posición en `entidades` de la que tiene ese `id`.
pub fn indice_entidad(d: &Map<String, Value>, id: &str) -> Option<usize> {
    if id.is_empty() {
        return None;
    }
    d.get("entidades")?.as_array()?.iter().position(|e| e.get("id").and_then(Value::as_str) == Some(id))
}

#[allow(clippy::too_many_arguments)]
fn accion(
    a: &Value, donde: &str, con_jugador: bool, permitidas: &[String], variables: &Map<String, Value>,
    catalogo: &Map<String, Value>, estadisticas: &[String], ids_bloques: &[String], tipos_enemigo: &Map<String, Value>,
    datos: &Map<String, Value>, tipo_entidad: &str,
) -> Result<Accion, String> {
    let Value::Object(a) = a else { return Err(format!("{donde} debe ser un objeto {{ }}")) };
    let mut tipo = "";
    for clave in a.keys() {
        if let Some(t) = ACCIONES.iter().find(|t| **t == clave) {
            if !tipo.is_empty() {
                return Err(format!("{donde} tiene dos acciones ('{tipo}' y '{clave}'): una por objeto"));
            }
            tipo = t;
        }
    }
    if tipo.is_empty() {
        return Err(format!("{donde} no dice qué hacer (una de: {})", ACCIONES.join(", ")));
    }
    if DEL_JUGADOR.contains(&tipo) && !con_jugador {
        return Err(format!("{donde}: '{tipo}' necesita un jugador, y este evento no lo tiene ('inicio', 'cada' o los de ronda)"));
    }
    let v = &a[tipo];
    let destino_todos = |a: &Map<String, Value>| {
        !con_jugador || a.get("a").map(texto).unwrap_or_else(|| if con_jugador { "jugador".into() } else { "todos".into() }) == "todos"
    };
    Ok(match tipo {
        "mensaje" => match v.as_str() {
            Some(t) if t.chars().count() <= 300 => Accion::Mensaje { texto: t.to_string(), a_todos: destino_todos(a) },
            _ => return Err(format!("{donde}: 'mensaje' debe ser un texto de hasta 300 caracteres")),
        },
        "dar_objeto" | "quitar_objeto" => {
            let objeto = texto(v);
            if !catalogo.contains_key(&objeto) {
                return Err(format!("{donde}: el objeto '{objeto}' no existe"));
            }
            let cantidad = (a.get("cantidad").and_then(Value::as_f64).unwrap_or(1.0) as i64).clamp(1, 99);
            if tipo == "dar_objeto" { Accion::DarObjeto { objeto, cantidad } } else { Accion::QuitarObjeto { objeto, cantidad } }
        }
        "dar_experiencia" => Accion::DarExperiencia(formula_con(v, permitidas, &format!("{donde} ('{tipo}')"))?),
        "danio" => Accion::Danio(formula_con(v, permitidas, &format!("{donde} ('{tipo}')"))?),
        "restaurar" => {
            let Some(m) = v.as_object().filter(|m| !m.is_empty()) else {
                return Err(format!("{donde}: 'restaurar' debe ser un objeto {{recurso: cantidad}}"));
            };
            let mut arboles = vec![];
            for (recurso, f) in m {
                if !estadisticas.contains(recurso) {
                    return Err(format!("{donde}: 'restaurar' usa '{recurso}', que no es una estadística del mundo"));
                }
                arboles.push((recurso.clone(), formula_con(f, permitidas, &format!("{donde} ('restaurar')"))?));
            }
            Accion::Restaurar(arboles)
        }
        "teletransportar" => match v3(Some(v)) {
            Some(p) => Accion::Teletransportar(p),
            None => return Err(format!("{donde}: 'teletransportar' necesita una posición [x, y, z]")),
        },
        "variable" | "marca" => {
            let nombre = texto(v);
            if !nombre_valido(&nombre) {
                return Err(format!("{donde}: '{tipo}' necesita un nombre en minúsculas"));
            }
            if tipo == "variable" && !variables.contains_key(&nombre) {
                return Err(format!("{donde}: la variable '{nombre}' no está declarada en 'variables'"));
            }
            let valor = formula_con(a.get("valor").unwrap_or(&Value::from(1)), permitidas, &format!("{donde} ('valor')"))?;
            if tipo == "variable" { Accion::Variable { nombre, valor } } else { Accion::Marca { nombre, valor } }
        }
        "mover_bloque" | "ocultar_bloque" | "mostrar_bloque" => {
            let bloque = texto(v);
            if !ids_bloques.contains(&bloque) {
                return Err(format!("{donde}: no hay ningún bloque con \"id\": \"{bloque}\""));
            }
            match tipo {
                "ocultar_bloque" => Accion::OcultarBloque(bloque),
                "mostrar_bloque" => Accion::MostrarBloque(bloque),
                _ => match v3(a.get("a")) {
                    Some(pos) => Accion::MoverBloque {
                        bloque,
                        pos,
                        duracion: a.get("duracion").and_then(Value::as_f64).unwrap_or(1.0).clamp(0.0, 60.0),
                    },
                    None => return Err(format!("{donde}: 'mover_bloque' necesita \"a\": [x, y, z]")),
                },
            }
        }
        "aparecer_enemigo" => {
            let tipo_e = texto(v);
            if !tipos_enemigo.contains_key(&tipo_e) {
                return Err(format!("{donde}: el enemigo '{tipo_e}' no está en 'tipos_enemigo'"));
            }
            match v3(a.get("pos")) {
                Some(pos) => Accion::AparecerEnemigo { tipo: tipo_e, pos },
                None => return Err(format!("{donde}: 'aparecer_enemigo' necesita \"pos\": [x, y, z]")),
            }
        }
        "cambiar_entidad" => {
            let id = texto(v);
            let vacio = Map::new();
            let recursos = datos.get("recursos").and_then(Value::as_object).unwrap_or(&vacio);
            let (destino, nombre_destino) = if id.is_empty() {
                if tipo_entidad.is_empty() {
                    return Err(format!("{donde}: 'cambiar' solo vale en el código de una entidad (aquí usa 'cambiar_entidad' con un id)"));
                }
                let tipos = datos.get("tipos_entidad").and_then(Value::as_object).unwrap_or(&vacio);
                (crate::entidades::componentes(tipos, tipo_entidad).cloned().unwrap_or_default(), tipo_entidad.to_string())
            } else {
                let Some(i) = indice_entidad(datos, &id) else {
                    return Err(format!("{donde}: no hay ninguna entidad con \"id\": \"{id}\""));
                };
                (crate::entidades::de_entidad(datos, i), id.clone())
            };
            let mut formulas = vec![];
            let mut revisar = true;
            let cambios = if let Some(campo) = a.get("campo") {
                let campo = texto(campo);
                let partes: Vec<&str> = campo.split('.').collect();
                let valido = partes.len() == 2
                    && CAMPOS.iter().any(|(c, campos)| *c == partes[0] && campos.contains(&partes[1]));
                if !valido {
                    return Err(format!(
                        "{donde}: '{campo}' no es un campo que se pueda cambiar (por ejemplo: etiqueta.texto, modelo.color, colision.solida)"
                    ));
                }
                // Un campo de un componente que la entidad aún no tiene se revisa al ejecutarse.
                revisar = destino.contains_key(partes[0]);
                let mut cambios = Map::new();
                match a.get("valor").cloned().unwrap_or(Value::Null) {
                    Value::Object(f) => {
                        let c = formula_con(f.get("formula").unwrap_or(&Value::Null), permitidas, &format!("{donde} ('{campo}')"))?;
                        formulas.push((partes[0].to_string(), partes[1].to_string(), c));
                    }
                    mut valor => {
                        if BOOLEANOS.contains(&campo.as_str()) {
                            if let Some(x) = valor.as_f64() {
                                valor = Value::Bool(x != 0.0);
                            }
                        }
                        let mut c = Map::new();
                        c.insert(partes[1].to_string(), valor);
                        cambios.insert(partes[0].to_string(), Value::Object(c));
                    }
                }
                cambios
            } else {
                match a.get("componentes").and_then(Value::as_object).filter(|c| !c.is_empty()) {
                    Some(c) => c.clone(),
                    None => return Err(format!("{donde}: 'cambiar_entidad' necesita \"componentes\": {{ componente: {{ campo: valor }} }}")),
                }
            };
            if revisar {
                crate::entidades::validar_cambios(&nombre_destino, &destino, &cambios, catalogo, recursos)
                    .map_err(|e| format!("{donde}: {e}"))?;
            }
            Accion::CambiarEntidad { entidad: id, cambios, formulas }
        }
        "crear_entidad" => {
            let t = texto(v);
            if !datos.get("tipos_entidad").and_then(Value::as_object).is_some_and(|m| m.contains_key(&t)) {
                return Err(format!("{donde}: el tipo de entidad '{t}' no está en 'tipos_entidad'"));
            }
            let Some(pos) = a.get("pos").and_then(Value::as_array).filter(|p| p.len() == 3) else {
                return Err(format!("{donde}: 'crear_entidad' necesita \"pos\": [x, y, z]"));
            };
            let f = |x: &Value| formula_con(x, permitidas, &format!("{donde} ('pos')"));
            Accion::CrearEntidad { tipo: t, pos: [f(&pos[0])?, f(&pos[1])?, f(&pos[2])?] }
        }
        "borrar_entidad" => {
            let id = texto(v);
            if id.is_empty() {
                if tipo_entidad.is_empty() {
                    return Err(format!("{donde}: 'borrar' solo vale en el código de una entidad (aquí usa 'borrar_entidad' con un id)"));
                }
            } else if indice_entidad(datos, &id).is_none() {
                return Err(format!("{donde}: no hay ninguna entidad con \"id\": \"{id}\""));
            }
            Accion::BorrarEntidad(id)
        }
        "memoria" => {
            if tipo_entidad.is_empty() {
                return Err(format!("{donde}: 'memoria' solo vale en el código de una entidad"));
            }
            let nombre = texto(v);
            if !nombre_valido(&nombre) {
                return Err(format!("{donde}: 'memoria' necesita un nombre en minúsculas"));
            }
            let valor = formula_con(a.get("valor").unwrap_or(&Value::from(1)), permitidas, &format!("{donde} ('valor')"))?;
            Accion::Memoria { nombre, valor }
        }
        "logro" => {
            let id = texto(v);
            if !nombre_valido(&id) {
                return Err(format!("{donde}: 'logro' necesita un id en minúsculas"));
            }
            let nombre = a.get("nombre").map(texto).unwrap_or_default();
            if nombre.trim().is_empty() || nombre.chars().count() > 60 {
                return Err(format!("{donde}: el logro necesita \"nombre\" (hasta 60 caracteres), el que verá el jugador"));
            }
            Accion::Logro { id, nombre }
        }
        "sumar_puntos" => {
            if !datos.get("partida").is_some_and(Value::is_object) {
                return Err(format!("{donde}: 'sumar_puntos' necesita la sección 'partida' del mundo"));
            }
            Accion::SumarPuntos(formula_con(v, permitidas, &format!("{donde} ('sumar_puntos')"))?)
        }
        "poner_equipo" => {
            let id = texto(v);
            let existe = datos.get("partida").and_then(|p| p.get("equipos")).and_then(Value::as_array).into_iter().flatten()
                .any(|e| e.get("id").map(texto).as_deref() == Some(id.as_str()));
            if !existe {
                return Err(format!("{donde}: el equipo '{id}' no está en 'partida.equipos'"));
            }
            Accion::PonerEquipo(id)
        }
        "terminar_ronda" => {
            if !datos.get("partida").and_then(|p| p.get("rondas")).is_some_and(Value::is_object) {
                return Err(format!("{donde}: 'terminar_ronda' necesita 'partida.rondas'"));
            }
            Accion::TerminarRonda
        }
        "poner_voxel" | "quitar_voxel" => {
            let Some(vox) = datos.get("voxeles") else {
                return Err(format!("{donde}: '{tipo}' necesita un mundo de cubos ('voxeles')"));
            };
            let Some(l) = v.as_array().filter(|l| l.len() == 3) else {
                return Err(format!("{donde}: '{tipo}' necesita [x, y, z]"));
            };
            let material = if tipo == "quitar_voxel" {
                0
            } else {
                let m = a.get("material").and_then(Value::as_f64).unwrap_or(-1.0);
                let existe = m.fract() == 0.0 && vox.get("materiales").and_then(|ms| ms.get((m as i64).to_string())).is_some();
                if !existe {
                    let mt = a.get("material").unwrap_or(&Value::Null);
                    let mt = mt.as_f64().filter(|x| x.fract() == 0.0).map(|x| (x as i64).to_string()).unwrap_or_else(|| texto(mt));
                    return Err(format!("{donde}: el material {mt} no está en 'voxeles.materiales'"));
                }
                m as u8
            };
            let f = |x: &Value| formula_con(x, permitidas, &format!("{donde} ('{tipo}')"));
            Accion::PonerVoxel { pos: [f(&l[0])?, f(&l[1])?, f(&l[2])?], material }
        }
        "empujar_entidad" | "lanzar" => {
            let nombre = texto(v);
            let tipos_ent = datos.get("tipos_entidad").and_then(Value::as_object);
            if tipo == "lanzar" {
                let Some(tipos_ent) = tipos_ent.filter(|m| m.contains_key(&nombre)) else {
                    return Err(format!("{donde}: el tipo de entidad '{nombre}' no está en 'tipos_entidad'"));
                };
                if !crate::entidades::componentes(tipos_ent, &nombre).is_some_and(|c| c.contains_key("fisica")) {
                    return Err(format!("{donde}: el tipo de entidad '{nombre}' no tiene 'fisica'"));
                }
            } else if nombre.is_empty() {
                if tipo_entidad.is_empty() {
                    return Err(format!("{donde}: 'empujar' solo vale en el código de una entidad (aquí usa 'empujar_entidad' con un id)"));
                }
            } else if indice_entidad(datos, &nombre).is_none() {
                return Err(format!("{donde}: no hay ninguna entidad con \"id\": \"{nombre}\""));
            }
            let listas: &[&str] = if tipo == "lanzar" { &["pos", "velocidad"] } else { &["velocidad"] };
            let mut compiladas = vec![];
            for k in listas {
                let Some(l) = a.get(*k).and_then(Value::as_array).filter(|l| l.len() == 3) else {
                    let nombres: Vec<String> = listas.iter().map(|x| format!("\"{x}\"")).collect();
                    return Err(format!("{donde}: '{tipo}' necesita {}: [x, y, z]", nombres.join(" y ")));
                };
                let f = |x: &Value| formula_con(x, permitidas, &format!("{donde} ('{k}')"));
                compiladas.push([f(&l[0])?, f(&l[1])?, f(&l[2])?]);
            }
            if tipo == "lanzar" {
                let vel = compiladas.pop().unwrap();
                Accion::Lanzar { tipo: nombre, pos: compiladas.pop().unwrap(), vel }
            } else {
                Accion::EmpujarEntidad { entidad: nombre, vel: compiladas.pop().unwrap() }
            }
        }
        "wasm" => {
            let modulo = texto(v);
            let es_wasm = datos.get("recursos").and_then(|r| r.get(&modulo)).and_then(|r| r.get("tipo")).and_then(Value::as_str) == Some("wasm");
            if !es_wasm {
                return Err(format!("{donde}: '{modulo}' no es un recurso de tipo 'wasm' del mundo"));
            }
            let funcion = match a.get("funcion").and_then(Value::as_str) {
                Some(f) if !f.is_empty() && f.chars().count() <= 64 => f.to_string(),
                _ => return Err(format!("{donde}: 'wasm' necesita \"funcion\": el nombre de una función del módulo")),
            };
            let lista = match a.get("args") {
                None => vec![],
                Some(Value::Array(l)) if l.len() <= 8 => l.clone(),
                _ => return Err(format!("{donde}: 'wasm' recibe hasta 8 argumentos")),
            };
            let mut args = vec![];
            for x in &lista {
                args.push(formula_con(x, permitidas, &format!("{donde} ('wasm')"))?);
            }
            Accion::Wasm { modulo, funcion, args }
        }
        "anunciar" => match v.as_str() {
            Some(t) if !t.trim().is_empty() && t.chars().count() <= 80 => Accion::Anunciar { texto: t.to_string(), a_todos: destino_todos(a) },
            _ => return Err(format!("{donde}: 'anunciar' debe ser un texto de 1 a 80 caracteres")),
        },
        "sonido" => {
            let nombre = texto(v);
            let recurso = datos.get("recursos").and_then(|r| r.get(&nombre));
            if recurso.and_then(|r| r.get("tipo")).and_then(Value::as_str) != Some("sonido") {
                return Err(format!("{donde}: '{nombre}' no es un recurso de tipo 'sonido' del mundo"));
            }
            Accion::Sonido { nombre, a_todos: destino_todos(a) }
        }
        _ => match v.as_f64() {
            Some(s) if (0.0..=MAX_ESPERA_S).contains(&s) => Accion::Esperar(s),
            _ => return Err(format!("{donde}: 'esperar' debe ser un número de 0 a {} segundos", MAX_ESPERA_S as i64)),
        },
    })
}

fn permitidas(variables: &[(String, f64)], estadisticas: &[String], catalogo: &Map<String, Value>, con_jugador: bool) -> Vec<String> {
    let mut p = vec!["jugadores".to_string(), "ronda".into(), "tiempo_ronda".into()];
    p.extend(variables.iter().map(|(n, _)| format!("mundo.{n}")));
    if con_jugador {
        p.push("jugador.nivel".into());
        p.push("jugador.logros".into());
        p.push("puntos".into());
        p.push("puntos_equipo".into());
        p.extend(["pasaporte.*", "visitado.*", "logro.*"].map(String::from));
        for id in estadisticas {
            p.push(format!("jugador.{id}"));
            p.push(format!("jugador.{id}_actual"));
        }
        p.extend(catalogo.keys().map(|id| format!("objeto.{id}")));
    }
    p
}

fn formula_con(v: &Value, permitidas: &[String], donde: &str) -> Result<Nodo, String> {
    let f = formula::compilar(v).map_err(|m| format!("{donde}: {m}"))?;
    for var in &f.variables {
        if permitidas.contains(var) || var.starts_with("marca.") {
            continue;
        }
        let por_prefijo = ["pasaporte.", "visitado.", "logro.", "memoria."]
            .iter()
            .any(|pre| permitidas.contains(&format!("{pre}*")) && var.starts_with(pre));
        if por_prefijo {
            continue;
        }
        let pista = if var.starts_with("mundo.") { " (declárala en 'variables')" } else { "" };
        return Err(format!("{donde}: no existe la variable '{var}'{pista}"));
    }
    Ok(f.arbol)
}

#[cfg(test)]
mod pruebas {
    use super::*;
    use serde_json::json;

    fn compilar_json(v: Value) -> Result<Eventos, String> {
        let catalogo = crate::mundo::catalogo_base();
        compilar(v.as_object().unwrap(), &catalogo, &["vida".into(), "ataque".into(), "defensa".into()])
    }

    #[test]
    fn compila_la_arena_de_eventos() {
        let texto = include_str!("../../../semilla/pruebas/arena_eventos.seed");
        let d: Value = serde_json::from_str(texto).unwrap();
        let e = compilar_json(d).unwrap();
        assert_eq!((e.eventos.len(), e.zonas.len(), e.variables.len()), (6, 2, 2));
        assert!(e.eventos[3].codigo.as_ref().is_some_and(|c| c.iter().any(|i| matches!(i, crate::codigo::Instr::Esperar(_)))));
        assert!(e.eventos[2].hacer.len() == 2 && e.eventos[0].codigo.is_some());
        let trampa = &e.zonas.iter().find(|(n, _)| n == "trampa").unwrap().1;
        assert!(trampa.contiene(&V3::new(7.0, 0.0, 0.0)) && !trampa.contiene(&V3::new(0.0, 0.0, 0.0)));
    }

    #[test]
    fn compila_el_templo_del_codigo() {
        let d: Value = serde_json::from_str(include_str!("../../../semilla/pruebas/templo_codigo.seed")).unwrap();
        let mut catalogo = crate::mundo::catalogo_base();
        for (k, v) in d["objetos"].as_object().unwrap() {
            catalogo.insert(k.clone(), v.clone());
        }
        let e = compilar(d.as_object().unwrap(), &catalogo, &["vida".into(), "ataque".into(), "defensa".into()]).unwrap();
        assert_eq!(e.eventos.len(), 5);
        assert!(e.eventos.iter().all(|ev| ev.codigo.is_some() && ev.hacer.is_empty()));
    }

    #[test]
    fn errores_claros() {
        for (eventos, parte) in [
            (json!([{"cuando": "nunca", "hacer": [{"esperar": 1}]}]), "necesita 'cuando'"),
            (json!([{"cuando": "inicio", "hacer": [{"dar_objeto": "pocion"}]}]), "necesita un jugador"),
            (json!([{"cuando": "entrar_zona", "zona": "x", "hacer": [{"esperar": 1}]}]), "que no está en 'zonas'"),
            (json!([{"cuando": "entrar_mundo", "hacer": [{"mensaje": "a", "esperar": 1}]}]), "dos acciones"),
            (json!([{"cuando": "entrar_mundo", "si": "mundo.x > 1", "hacer": [{"esperar": 1}]}]), "declárala en 'variables'"),
            (json!([{"cuando": "cada", "segundos": 0.5, "hacer": [{"esperar": 1}]}]), "al menos 1"),
            (json!([{"cuando": "entrar_mundo", "hacer": [{"ocultar_bloque": "puerta"}]}]), "no hay ningún bloque"),
            (json!([{"cuando": "entrar_mundo", "hacer": [{"logro": "x"}]}]), "necesita \"nombre\""),
        ] {
            let error = compilar_json(json!({"eventos": eventos})).err().unwrap_or_default();
            assert!(error.contains(parte), "{error}");
        }
        assert!(compilar_json(json!({"eventos": [{"cuando": "entrar_mundo", "si": "pasaporte.valle.llave + visitado.valle + logro.valle.x + marca.y", "hacer": [{"esperar": 0}]}]})).is_ok());
    }
}
