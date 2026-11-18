//! Las fórmulas de los creadores (especificacion/formulas.md): una calculadora y
//! nada más. Misma gramática y mismos resultados que `semilla/core/formula.gd`.

use rand::Rng;
use std::collections::HashMap;

const MAX_LARGO: usize = 400;
const MAX_NODOS: usize = 300;
const MAX_PROFUNDIDAD: usize = 40;
const LIMITE: f64 = 1.0e9;

/// nombre, mínimo de argumentos, máximo (None = sin límite)
const FUNCIONES: &[(&str, usize, Option<usize>)] = &[
    ("min", 1, None), ("max", 1, None), ("abs", 1, Some(1)), ("redondear", 1, Some(1)),
    ("piso", 1, Some(1)), ("techo", 1, Some(1)), ("raiz", 1, Some(1)), ("limitar", 3, Some(3)),
    ("si", 3, Some(3)), ("aleatorio", 2, Some(2)), ("azar", 0, Some(0)),
];

#[derive(Debug, Clone)]
pub enum Nodo {
    Num(f64),
    Var(String),
    Neg(Box<Nodo>),
    No(Box<Nodo>),
    Op(String, Box<Nodo>, Box<Nodo>),
    Fun(String, Vec<Nodo>),
}

#[derive(Debug, Clone, PartialEq)]
enum Ficha {
    Num(f64, String),
    Id(String),
    Op(String),
}

struct Analizador {
    fichas: Vec<Ficha>,
    pos: usize,
    nodos: usize,
    error: String,
}

/// Una fórmula compilada y las variables que usa.
#[derive(Debug, Clone)]
pub struct Formula {
    pub arbol: Nodo,
    pub variables: Vec<String>,
}

/// Compila un texto (o un número). Error: el motivo, explicado.
pub fn compilar(valor: &serde_json::Value) -> Result<Formula, String> {
    let texto = match valor {
        serde_json::Value::Number(n) => {
            return Ok(Formula { arbol: Nodo::Num(n.as_f64().unwrap_or(0.0)), variables: vec![] });
        }
        serde_json::Value::String(s) => s,
        _ => return Err("una fórmula debe ser un texto o un número".into()),
    };
    compilar_texto(texto)
}

pub fn compilar_texto(texto: &str) -> Result<Formula, String> {
    if texto.chars().count() > MAX_LARGO {
        return Err(format!("la fórmula es muy larga (máximo {MAX_LARGO} caracteres)"));
    }
    let mut a = Analizador { fichas: vec![], pos: 0, nodos: 0, error: String::new() };
    a.fichas = a.separar(texto);
    if a.error.is_empty() && a.fichas.is_empty() {
        a.error = "la fórmula está vacía".into();
    }
    let mut arbol = None;
    if a.error.is_empty() {
        arbol = a.expresion(0);
    }
    if a.error.is_empty() && a.pos < a.fichas.len() {
        a.error = format!("sobra '{}'", match &a.fichas[a.pos] {
            Ficha::Num(_, t) => t.clone(),
            Ficha::Id(t) | Ficha::Op(t) => t.clone(),
        });
    }
    match (a.error.is_empty(), arbol) {
        (true, Some(arbol)) => {
            let mut variables = vec![];
            variables_de(&arbol, &mut variables);
            Ok(Formula { arbol, variables })
        }
        _ => Err(format!("fórmula «{texto}»: {}", if a.error.is_empty() { "no se entiende" } else { &a.error })),
    }
}

fn es_letra(c: char) -> bool {
    c == '_' || c.is_alphabetic()
}

impl Analizador {
    fn separar(&mut self, texto: &str) -> Vec<Ficha> {
        let c: Vec<char> = texto.chars().collect();
        let mut fichas = vec![];
        let mut i = 0;
        while i < c.len() {
            let ch = c[i];
            if ch == ' ' || ch == '\t' || ch == '\n' {
                i += 1;
            } else if ch.is_ascii_digit() || (ch == '.' && i + 1 < c.len() && c[i + 1].is_ascii_digit()) {
                let mut j = i;
                while j < c.len() && (c[j].is_ascii_digit() || c[j] == '.') {
                    j += 1;
                }
                let numero: String = c[i..j].iter().collect();
                match numero.parse::<f64>() {
                    Ok(v) if numero.matches('.').count() <= 1 => fichas.push(Ficha::Num(v, numero)),
                    _ => {
                        self.error = format!("número mal escrito: {numero}");
                        return vec![];
                    }
                }
                i = j;
            } else if es_letra(ch) {
                let mut j = i;
                while j < c.len() && (es_letra(c[j]) || c[j].is_ascii_digit() || c[j] == '.') {
                    j += 1;
                }
                let palabra: String = c[i..j].iter().collect();
                if ["y", "o", "no"].contains(&palabra.as_str()) {
                    fichas.push(Ficha::Op(palabra));
                } else {
                    fichas.push(Ficha::Id(palabra));
                }
                i = j;
            } else {
                let dos: String = c[i..(i + 2).min(c.len())].iter().collect();
                if ["<=", ">=", "==", "!="].contains(&dos.as_str()) {
                    fichas.push(Ficha::Op(dos));
                    i += 2;
                } else if "+-*/%^<>(),".contains(ch) {
                    fichas.push(Ficha::Op(ch.to_string()));
                    i += 1;
                } else {
                    self.error = format!("no se entiende el símbolo '{ch}'");
                    return vec![];
                }
            }
        }
        fichas
    }

    fn ver(&self, op: &str) -> bool {
        matches!(self.fichas.get(self.pos), Some(Ficha::Op(o)) if o == op)
    }

    fn nodo(&mut self, n: Nodo) -> Option<Nodo> {
        self.nodos += 1;
        if self.nodos > MAX_NODOS {
            self.error = "la fórmula es demasiado complicada".into();
            return None;
        }
        Some(n)
    }

    fn binaria(&mut self, ops: &[&str], siguiente: fn(&mut Self, usize) -> Option<Nodo>, prof: usize) -> Option<Nodo> {
        let mut a = siguiente(self, prof)?;
        while self.error.is_empty() {
            let op = match self.fichas.get(self.pos) {
                Some(Ficha::Op(o)) if ops.contains(&o.as_str()) => o.clone(),
                _ => break,
            };
            self.pos += 1;
            let b = siguiente(self, prof)?;
            a = self.nodo(Nodo::Op(op, Box::new(a), Box::new(b)))?;
        }
        Some(a)
    }

    fn expresion(&mut self, prof: usize) -> Option<Nodo> {
        self.binaria(&["o"], Self::y, prof)
    }

    fn y(&mut self, prof: usize) -> Option<Nodo> {
        self.binaria(&["y"], Self::no, prof)
    }

    fn no(&mut self, prof: usize) -> Option<Nodo> {
        if self.ver("no") {
            self.pos += 1;
            let a = self.no(prof + 1)?;
            return self.nodo(Nodo::No(Box::new(a)));
        }
        self.comparacion(prof)
    }

    fn comparacion(&mut self, prof: usize) -> Option<Nodo> {
        let a = self.suma(prof)?;
        for op in ["<", ">", "<=", ">=", "==", "!="] {
            if self.ver(op) {
                self.pos += 1;
                let b = self.suma(prof)?;
                return self.nodo(Nodo::Op(op.into(), Box::new(a), Box::new(b)));
            }
        }
        Some(a)
    }

    fn suma(&mut self, prof: usize) -> Option<Nodo> {
        self.binaria(&["+", "-"], Self::producto, prof)
    }

    fn producto(&mut self, prof: usize) -> Option<Nodo> {
        self.binaria(&["*", "/", "%"], Self::signo, prof)
    }

    fn signo(&mut self, prof: usize) -> Option<Nodo> {
        if prof > MAX_PROFUNDIDAD {
            self.error = "la fórmula tiene demasiados niveles de paréntesis".into();
            return None;
        }
        if self.ver("-") {
            self.pos += 1;
            let a = self.signo(prof + 1)?;
            return self.nodo(Nodo::Neg(Box::new(a)));
        }
        if self.ver("+") {
            self.pos += 1;
            return self.signo(prof + 1);
        }
        self.potencia(prof)
    }

    fn potencia(&mut self, prof: usize) -> Option<Nodo> {
        let base = self.primario(prof)?;
        if self.ver("^") {
            self.pos += 1;
            let exponente = self.signo(prof + 1)?; // 2^3^2 = 2^(3^2)
            return self.nodo(Nodo::Op("^".into(), Box::new(base), Box::new(exponente)));
        }
        Some(base)
    }

    fn primario(&mut self, prof: usize) -> Option<Nodo> {
        if !self.error.is_empty() {
            return None;
        }
        let Some(ficha) = self.fichas.get(self.pos).cloned() else {
            self.error = "la fórmula termina antes de tiempo".into();
            return None;
        };
        self.pos += 1;
        match ficha {
            Ficha::Num(v, _) => self.nodo(Nodo::Num(v)),
            Ficha::Id(nombre) => {
                if self.ver("(") {
                    return self.llamada(nombre, prof);
                }
                if nombre.starts_with('.') || nombre.ends_with('.') || nombre.contains("..") {
                    self.error = format!("nombre mal escrito: {nombre}");
                    return None;
                }
                self.nodo(Nodo::Var(nombre))
            }
            Ficha::Op(o) if o == "(" => {
                let dentro = self.expresion(prof + 1);
                if !self.ver(")") {
                    if self.error.is_empty() {
                        self.error = "falta cerrar un paréntesis".into();
                    }
                    return None;
                }
                self.pos += 1;
                dentro
            }
            Ficha::Op(o) => {
                self.error = format!("no se esperaba '{o}'");
                None
            }
        }
    }

    fn llamada(&mut self, nombre: String, prof: usize) -> Option<Nodo> {
        let Some(&(_, minimo, maximo)) = FUNCIONES.iter().find(|f| f.0 == nombre) else {
            let hay: Vec<&str> = FUNCIONES.iter().map(|f| f.0).collect();
            self.error = format!("no existe la función '{nombre}' (hay: {})", hay.join(", "));
            return None;
        };
        self.pos += 1; // "("
        let mut argumentos = vec![];
        if !self.ver(")") {
            loop {
                let a = self.expresion(prof + 1);
                if !self.error.is_empty() {
                    return None;
                }
                argumentos.push(a?);
                if self.ver(",") {
                    self.pos += 1;
                    continue;
                }
                break;
            }
        }
        if !self.ver(")") {
            if self.error.is_empty() {
                self.error = format!("falta cerrar el paréntesis de {nombre}(...)");
            }
            return None;
        }
        self.pos += 1;
        if argumentos.len() < minimo || maximo.is_some_and(|m| argumentos.len() > m) {
            self.error = format!("{nombre}(...) no lleva {} valores", argumentos.len());
            return None;
        }
        self.nodo(Nodo::Fun(nombre, argumentos))
    }
}

fn variables_de(n: &Nodo, lista: &mut Vec<String>) {
    match n {
        Nodo::Var(v) => {
            if !lista.contains(v) {
                lista.push(v.clone());
            }
        }
        Nodo::Op(_, a, b) => {
            variables_de(a, lista);
            variables_de(b, lista);
        }
        Nodo::Neg(a) | Nodo::No(a) => variables_de(a, lista),
        Nodo::Fun(_, args) => args.iter().for_each(|a| variables_de(a, lista)),
        Nodo::Num(_) => {}
    }
}

/// Evalúa con estas variables (una que falta vale 0). Nunca falla.
pub fn evaluar(n: &Nodo, v: &HashMap<String, f64>) -> f64 {
    let r = eval(n, v);
    if r.is_nan() { 0.0 } else { r.clamp(-LIMITE, LIMITE) }
}

fn casi_igual(a: f64, b: f64) -> bool {
    // Como is_equal_approx de Godot.
    if a == b {
        return true;
    }
    let tolerancia = (a.abs() * 0.00001).max(0.00001);
    (a - b).abs() < tolerancia
}

fn eval(n: &Nodo, v: &HashMap<String, f64>) -> f64 {
    match n {
        Nodo::Num(x) => *x,
        Nodo::Var(nombre) => v.get(nombre).copied().unwrap_or(0.0),
        Nodo::Neg(a) => -eval(a, v),
        Nodo::No(a) => if eval(a, v) != 0.0 { 0.0 } else { 1.0 },
        Nodo::Op(op, a, b) => {
            if op == "y" {
                return if eval(a, v) != 0.0 && eval(b, v) != 0.0 { 1.0 } else { 0.0 };
            }
            if op == "o" {
                return if eval(a, v) != 0.0 || eval(b, v) != 0.0 { 1.0 } else { 0.0 };
            }
            let (a, b) = (eval(a, v), eval(b, v));
            let si = |c: bool| if c { 1.0 } else { 0.0 };
            match op.as_str() {
                "+" => a + b,
                "-" => a - b,
                "*" => a * b,
                "/" => if b != 0.0 { a / b } else { 0.0 },
                "%" => if b != 0.0 { a % b } else { 0.0 },
                "^" => a.powf(b),
                "<" => si(a < b),
                ">" => si(a > b),
                "<=" => si(a <= b),
                ">=" => si(a >= b),
                "==" => si(casi_igual(a, b)),
                "!=" => si(!casi_igual(a, b)),
                _ => 0.0,
            }
        }
        Nodo::Fun(nombre, args) => match nombre.as_str() {
            "si" => if eval(&args[0], v) != 0.0 { eval(&args[1], v) } else { eval(&args[2], v) },
            "min" => args.iter().map(|a| eval(a, v)).fold(f64::INFINITY, f64::min),
            "max" => args.iter().map(|a| eval(a, v)).fold(f64::NEG_INFINITY, f64::max),
            "abs" => eval(&args[0], v).abs(),
            "redondear" => redondear(eval(&args[0], v)),
            "piso" => eval(&args[0], v).floor(),
            "techo" => eval(&args[0], v).ceil(),
            "raiz" => eval(&args[0], v).max(0.0).sqrt(),
            "limitar" => {
                let (x, lo, hi) = (eval(&args[0], v), eval(&args[1], v), eval(&args[2], v));
                if x < lo { lo } else if x > hi { hi } else { x }
            }
            "aleatorio" => {
                let (a, b) = (eval(&args[0], v) as i64, eval(&args[1], v) as i64);
                rand::thread_rng().gen_range(a.min(b)..=a.max(b)) as f64
            }
            "azar" => rand::thread_rng().r#gen::<f64>(),
            _ => 0.0,
        },
    }
}

/// Redondeo como el de Godot (la mitad se aleja del cero).
pub fn redondear(x: f64) -> f64 {
    x.round()
}

#[cfg(test)]
mod pruebas {
    use super::*;

    fn e(texto: &str, vars: &[(&str, f64)]) -> f64 {
        let f = compilar_texto(texto).unwrap_or_else(|m| panic!("{m}"));
        let v: HashMap<String, f64> = vars.iter().map(|(k, x)| (k.to_string(), *x)).collect();
        evaluar(&f.arbol, &v)
    }

    #[test]
    fn calcula_como_la_referencia() {
        assert_eq!(e("1 + 2 * 3", &[]), 7.0);
        assert_eq!(e("(1 + 2) * 3", &[]), 9.0);
        assert_eq!(e("2 ^ 3 ^ 2", &[]), 512.0);
        assert_eq!(e("-2 ^ 2", &[]), -4.0);
        assert_eq!(e("10 / 0", &[]), 0.0);
        assert_eq!(e("7 % 3", &[]), 1.0);
        assert_eq!(e("max(1, atacante.ataque - objetivo.defensa)", &[("atacante.ataque", 10.0), ("objetivo.defensa", 3.0)]), 7.0);
        assert_eq!(e("max(1, x - 50)", &[("x", 10.0)]), 1.0);
        assert_eq!(e("si(nivel >= 5, 100, 10)", &[("nivel", 5.0)]), 100.0);
        assert_eq!(e("no 0 y 1 o 0", &[]), 1.0);
        assert_eq!(e("limitar(15, 0, 10) + abs(-2) + piso(2.7) + techo(2.1) + redondear(2.5)", &[]), 10.0 + 2.0 + 2.0 + 3.0 + 3.0);
        assert_eq!(e("raiz(-4)", &[]), 0.0);
        assert_eq!(e("variable_que_no_existe + 1", &[]), 1.0);
        assert_eq!(e("10 + (5 - 1) * 2.0", &[]), 18.0);
        assert_eq!(e("2000000000 * 2", &[]), 1.0e9);
        for _ in 0..50 {
            let x = e("aleatorio(-1, 2)", &[]);
            assert!((-1.0..=2.0).contains(&x) && x.fract() == 0.0);
        }
    }

    #[test]
    fn rechaza_lo_mal_escrito() {
        for (texto, parte) in [
            ("", "vacía"), ("1 +", "termina antes"), ("(1 + 2", "paréntesis"), ("1 2", "sobra"),
            ("abrir_archivo(1)", "no existe la función"), ("max()", "no lleva 0"), ("1 $ 2", "símbolo"),
            ("1..2", "número mal escrito"), ("limitar(1, 2)", "no lleva 2"),
        ] {
            let error = compilar_texto(texto).err().unwrap_or_default();
            assert!(error.contains(parte), "{texto}: {error}");
        }
        let largo = "1+".repeat(250) + "1";
        assert!(compilar_texto(&largo).is_err());
        let profundo = "(".repeat(50) + "1" + &")".repeat(50);
        assert!(compilar_texto(&profundo).unwrap_err().contains("niveles"));
    }

    #[test]
    fn lista_variables() {
        let f = compilar_texto("atacante.ataque - objetivo.defensa + atacante.ataque").unwrap();
        assert_eq!(f.variables, vec!["atacante.ataque", "objetivo.defensa"]);
    }
}
