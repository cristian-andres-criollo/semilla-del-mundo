//! Código avanzado en WebAssembly (especificacion/wasm.md): un intérprete propio, el mismo que
//! semilla/core/wasm.gd, con los mismos límites, los mismos pasos contados y los mismos errores
//! (casos compartidos en especificacion/casos_wasm.json).
//!
//! Cargar: leer el binario, revisar los tipos de cada función (como manda la especificación de
//! WebAssembly) y pasar cada instrucción a una forma fácil de ejecutar, una por una (así los pasos
//! se cuentan igual que en Godot). Ejecutar: una pila de valores (u64 con los bits de cada tipo),
//! una de etiquetas (bloques) y una de marcos (llamadas), sin recursión.

use std::collections::HashMap;

pub const MAX_BYTES: usize = 1024 * 1024;
pub const MAX_PAGINAS: u32 = 32;
const PAGINA: usize = 65536;
const MAX_FUNCIONES: usize = 10_000;
const MAX_LOCALES: usize = 1000;
const MAX_TABLA: u32 = 10_000;
pub const MAX_PASOS: u64 = 100_000;
const MAX_PROFUNDIDAD: usize = 200;
const MAX_PILA: usize = 10_000;
const MAX_TEXTO: u32 = 300;

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Tipo {
    I32,
    I64,
    F32,
    F64,
}

impl Tipo {
    fn de_letra(c: u8) -> Tipo {
        match c {
            b'i' => Tipo::I32,
            b'I' => Tipo::I64,
            b'f' => Tipo::F32,
            _ => Tipo::F64,
        }
    }
}

#[derive(Clone, PartialEq, Eq, Debug)]
pub struct Firma {
    pub params: Vec<Tipo>,
    pub results: Vec<Tipo>,
}

fn firma(t: &str) -> Firma {
    let (p, r) = t.split_once(':').unwrap();
    Firma { params: p.bytes().map(Tipo::de_letra).collect(), results: r.bytes().map(Tipo::de_letra).collect() }
}

/// Las funciones del servidor que un módulo puede importar (módulo "semilla").
pub const IMPORTACIONES: &[(&str, &str)] = &[
    ("mensaje", "ii:"),
    ("mensaje_todos", "ii:"),
    ("anunciar", "ii:"),
    ("anunciar_todos", "ii:"),
    ("leer", "ii:F"),
    ("cambiar", "iiF:"),
    ("sumar_puntos", "F:"),
    ("dar_objeto", "iii:"),
    ("registrar", "ii:"),
];

/// Lo que el módulo le pide al servidor (se hace al terminar la llamada).
#[derive(Clone, Debug, PartialEq)]
pub enum Pedido {
    Mensaje { texto: String, a_todos: bool },
    Anunciar { texto: String, a_todos: bool },
    Cambiar { nombre: String, valor: f64 },
    SumarPuntos(f64),
    DarObjeto { objeto: String, cantidad: i64 },
    Registrar(String),
}

/// Quien llama al módulo: le da las variables (`leer`) y recibe los pedidos.
pub trait Anfitrion {
    fn leer(&mut self, nombre: &str) -> f64;
    fn pedir(&mut self, p: Pedido);
}

/// Un anfitrión con variables que guarda los pedidos (para cargar, para el juego y para las pruebas).
#[derive(Default)]
pub struct Anotador {
    pub variables: HashMap<String, f64>,
    pub pedidos: Vec<Pedido>,
}

impl Anfitrion for Anotador {
    fn leer(&mut self, nombre: &str) -> f64 {
        self.variables.get(nombre).copied().unwrap_or(0.0)
    }
    fn pedir(&mut self, p: Pedido) {
        if let Pedido::Cambiar { nombre, valor } = &p {
            self.variables.insert(nombre.clone(), *valor);
        }
        self.pedidos.push(p);
    }
}

#[derive(Clone, Copy, Debug, Default)]
struct Instr {
    op: u16,
    a: u32,
    b: u32,
    c: u64,
}

struct Funcion {
    tipo: usize,
    /// Índice en IMPORTACIONES si es del servidor.
    importada: Option<usize>,
    locales: Vec<Tipo>,
    codigo: Vec<Instr>,
    /// La altura máxima de la pila de operandos (de la revisión de tipos).
    altura_max: usize,
}

pub struct Modulo {
    tipos: Vec<Firma>,
    funciones: Vec<Funcion>,
    tablas_br: Vec<u32>,
    tabla: Vec<Option<u32>>,
    con_tabla: bool,
    pub memoria: Vec<u8>,
    tiene_memoria: bool,
    max_paginas: u32,
    globales: Vec<u64>,
    tipos_globales: Vec<(Tipo, bool)>,
    exportaciones: HashMap<String, u32>,
    /// Pasos de la última llamada.
    pub pasos: u64,
}

// --- Lectura del binario ---

struct Lector<'a> {
    b: &'a [u8],
    i: usize,
}

const CORTADO: &str = "el módulo está cortado o mal escrito";

impl<'a> Lector<'a> {
    fn byte(&mut self) -> Result<u8, String> {
        let x = *self.b.get(self.i).ok_or(CORTADO)?;
        self.i += 1;
        Ok(x)
    }
    fn u32(&mut self) -> Result<u32, String> {
        let mut r: u64 = 0;
        for k in 0..5 {
            let x = self.byte()?;
            r |= ((x & 0x7f) as u64) << (7 * k);
            if x & 0x80 == 0 {
                if r > u32::MAX as u64 {
                    return Err(CORTADO.into());
                }
                return Ok(r as u32);
            }
        }
        Err(CORTADO.into())
    }
    fn signed(&mut self, bits: u32) -> Result<i64, String> {
        let mut r: i64 = 0;
        let mut desplazamiento = 0;
        for _ in 0..bits.div_ceil(7) {
            let x = self.byte()?;
            r |= ((x & 0x7f) as i64) << desplazamiento;
            desplazamiento += 7;
            if x & 0x80 == 0 {
                if desplazamiento < 64 && x & 0x40 != 0 {
                    r |= -1i64 << desplazamiento;
                }
                if bits < 64 && (r < -(1i64 << (bits - 1)) || r > (1i64 << (bits - 1)) - 1) {
                    return Err(CORTADO.into());
                }
                return Ok(r);
            }
        }
        Err(CORTADO.into())
    }
    fn fijo(&mut self, n: usize) -> Result<&'a [u8], String> {
        let s = self.b.get(self.i..self.i.checked_add(n).ok_or(CORTADO)?).ok_or(CORTADO)?;
        self.i += n;
        Ok(s)
    }
    fn nombre(&mut self) -> Result<String, String> {
        let n = self.u32()? as usize;
        String::from_utf8(self.fijo(n)?.to_vec()).map_err(|_| CORTADO.to_string())
    }
    fn tipo(&mut self) -> Result<Tipo, String> {
        match self.byte()? {
            0x7f => Ok(Tipo::I32),
            0x7e => Ok(Tipo::I64),
            0x7d => Ok(Tipo::F32),
            0x7c => Ok(Tipo::F64),
            x => Err(format!("usa algo de WebAssembly que no se acepta (tipo 0x{x:02x})")),
        }
    }
    fn limites(&mut self) -> Result<(u32, Option<u32>), String> {
        match self.byte()? {
            0 => Ok((self.u32()?, None)),
            1 => Ok((self.u32()?, Some(self.u32()?))),
            _ => Err("usa algo de WebAssembly que no se acepta (memoria compartida o de 64 bits)".into()),
        }
    }
}

/// Una expresión constante: `i32.const n end` (o de otro tipo, para las globales).
fn constante(l: &mut Lector, tipo: Tipo) -> Result<u64, String> {
    let op = l.byte()?;
    let v = match (op, tipo) {
        (0x41, Tipo::I32) => l.signed(32)? as u32 as u64,
        (0x42, Tipo::I64) => l.signed(64)? as u64,
        (0x43, Tipo::F32) => u32::from_le_bytes(l.fijo(4)?.try_into().unwrap()) as u64,
        (0x44, Tipo::F64) => u64::from_le_bytes(l.fijo(8)?.try_into().unwrap()),
        _ => return Err("usa algo de WebAssembly que no se acepta (expresión constante)".into()),
    };
    if l.byte()? != 0x0b {
        return Err("usa algo de WebAssembly que no se acepta (expresión constante)".into());
    }
    Ok(v)
}

/// Firma de las instrucciones numéricas, de conversión y de memoria (letras: i i32, I i64, f f32, F f64).
/// Las instrucciones 0xfc NN se guardan como 0x100 + NN.
fn firma_op(op: u16) -> Option<&'static str> {
    Some(match op {
        0x45 => "i:i",
        0x46..=0x4f => "ii:i",
        0x50 => "I:i",
        0x51..=0x5a => "II:i",
        0x5b..=0x60 => "ff:i",
        0x61..=0x66 => "FF:i",
        0x67..=0x69 => "i:i",
        0x6a..=0x78 => "ii:i",
        0x79..=0x7b => "I:I",
        0x7c..=0x8a => "II:I",
        0x8b..=0x91 => "f:f",
        0x92..=0x98 => "ff:f",
        0x99..=0x9f => "F:F",
        0xa0..=0xa6 => "FF:F",
        0xa7 => "I:i",
        0xa8 | 0xa9 => "f:i",
        0xaa | 0xab => "F:i",
        0xac | 0xad => "i:I",
        0xae | 0xaf => "f:I",
        0xb0 | 0xb1 => "F:I",
        0xb2 | 0xb3 => "i:f",
        0xb4 | 0xb5 => "I:f",
        0xb6 => "F:f",
        0xb7 | 0xb8 => "i:F",
        0xb9 | 0xba => "I:F",
        0xbb => "f:F",
        0xbc => "f:i",
        0xbd => "F:I",
        0xbe => "i:f",
        0xbf => "I:F",
        0xc0 | 0xc1 => "i:i",
        0xc2..=0xc4 => "I:I",
        0x100 | 0x101 => "f:i",
        0x102 | 0x103 => "F:i",
        0x104 | 0x105 => "f:I",
        0x106 | 0x107 => "F:I",
        // memoria: lecturas (dirección -> valor) y escrituras (dirección, valor ->)
        0x28 | 0x2c..=0x2f => "i:i",
        0x29 | 0x30..=0x35 => "i:I",
        0x2a => "i:f",
        0x2b => "i:F",
        0x36 | 0x3a | 0x3b => "ii:",
        0x37 | 0x3c..=0x3e => "iI:",
        0x38 => "if:",
        0x39 => "iF:",
        _ => return None,
    })
}

/// Alineación natural (log2 de los bytes) de una lectura o escritura.
fn alineacion(op: u16) -> u32 {
    match op {
        0x2c | 0x2d | 0x30 | 0x31 | 0x3a | 0x3c => 0,
        0x2e | 0x2f | 0x32 | 0x33 | 0x3b | 0x3d => 1,
        0x28 | 0x2a | 0x34 | 0x35 | 0x36 | 0x38 | 0x3e => 2,
        _ => 3,
    }
}

/// Bytes que lee o escribe una instrucción de memoria.
fn bytes_mem(op: u16) -> usize {
    1 << alineacion(op)
}

struct Marco {
    op: u16,
    ins: Vec<Tipo>,
    outs: Vec<Tipo>,
    altura: usize,
    inalcanzable: bool,
    pos: usize,
}

/// Revisa los tipos de un cuerpo de función (el algoritmo de la especificación de WebAssembly).
struct Revisor<'a> {
    m: &'a Modulo,
    vals: Vec<Option<Tipo>>,
    marcos: Vec<Marco>,
    max: usize,
    n: usize,
}

impl Revisor<'_> {
    fn mal(&self, que: &str) -> String {
        format!("la función {} no es válida: {que}", self.n)
    }
    fn push(&mut self, t: Option<Tipo>) {
        self.vals.push(t);
        self.max = self.max.max(self.vals.len());
    }
    fn pop(&mut self) -> Result<Option<Tipo>, String> {
        let m = self.marcos.last().unwrap();
        if self.vals.len() == m.altura {
            if m.inalcanzable {
                return Ok(None);
            }
            return Err(self.mal("la pila no tiene los tipos esperados"));
        }
        Ok(self.vals.pop().unwrap())
    }
    fn pop_t(&mut self, t: Tipo) -> Result<(), String> {
        match self.pop()? {
            Some(x) if x != t => Err(self.mal("la pila no tiene los tipos esperados")),
            _ => Ok(()),
        }
    }
    fn pop_ts(&mut self, ts: &[Tipo]) -> Result<(), String> {
        for t in ts.iter().rev() {
            self.pop_t(*t)?;
        }
        Ok(())
    }
    fn push_ts(&mut self, ts: &[Tipo]) {
        for t in ts {
            self.push(Some(*t));
        }
    }
    fn push_marco(&mut self, op: u16, ins: Vec<Tipo>, outs: Vec<Tipo>, pos: usize) {
        let altura = self.vals.len();
        self.push_ts(&ins);
        self.marcos.push(Marco { op, ins, outs, altura, inalcanzable: false, pos });
    }
    fn pop_marco(&mut self) -> Result<Marco, String> {
        let outs = self.marcos.last().unwrap().outs.clone();
        self.pop_ts(&outs)?;
        if self.vals.len() != self.marcos.last().unwrap().altura {
            return Err(self.mal("sobran valores al cerrar un bloque"));
        }
        Ok(self.marcos.pop().unwrap())
    }
    fn tipos_etiqueta(&self, n: u32) -> Result<Vec<Tipo>, String> {
        let n = n as usize;
        if n >= self.marcos.len() {
            return Err(self.mal("un salto a un bloque que no existe"));
        }
        let m = &self.marcos[self.marcos.len() - 1 - n];
        Ok(if m.op == 0x03 { m.ins.clone() } else { m.outs.clone() })
    }
    fn inalcanzable(&mut self) {
        let m = self.marcos.last_mut().unwrap();
        self.vals.truncate(m.altura);
        m.inalcanzable = true;
    }
    fn firma(&mut self, s: &str) -> Result<(), String> {
        let f = firma(s);
        self.pop_ts(&f.params)?;
        self.push_ts(&f.results);
        Ok(())
    }
    fn tipo_bloque(&self, l: &mut Lector) -> Result<(Vec<Tipo>, Vec<Tipo>), String> {
        let x = *l.b.get(l.i).ok_or(CORTADO)?;
        if x == 0x40 {
            l.i += 1;
            return Ok((vec![], vec![]));
        }
        if matches!(x, 0x7f | 0x7e | 0x7d | 0x7c) {
            return Ok((vec![], vec![l.tipo()?]));
        }
        let t = l.signed(33)?;
        let f = self.m.tipos.get(t as usize).filter(|_| t >= 0).ok_or_else(|| self.mal("un bloque con un tipo que no existe"))?;
        Ok((f.params.clone(), f.results.clone()))
    }
}

/// Revisa un cuerpo y lo pasa a instrucciones: (código, destinos de br_table, altura máxima de la pila).
fn revisar_cuerpo(m: &Modulo, n: usize, l: &mut Lector, fin: usize, locales: &[Tipo]) -> Result<(Vec<Instr>, Vec<u32>, usize), String> {
    let f = &m.tipos[m.funciones[n].tipo];
    let mut r = Revisor { m, vals: vec![], marcos: vec![], max: 0, n };
    r.marcos.push(Marco { op: 0x02, ins: vec![], outs: f.results.clone(), altura: 0, inalcanzable: false, pos: 0 });
    let mut codigo: Vec<Instr> = vec![];
    let mut tablas: Vec<u32> = vec![];
    let sin_memoria = |r: &Revisor| r.mal("usa la memoria y el módulo no tiene");
    while !r.marcos.is_empty() {
        if l.i >= fin {
            return Err(CORTADO.into());
        }
        let mut op = l.byte()? as u16;
        if op == 0xfc {
            op = 0x100 + l.u32()?.min(0xff) as u16;
        }
        let pos = codigo.len();
        let mut ins = Instr { op, ..Default::default() };
        match op {
            0x00 => r.inalcanzable(),
            0x01 => {}
            0x02..=0x04 => {
                let (p, s) = r.tipo_bloque(l)?;
                if op == 0x04 {
                    r.pop_t(Tipo::I32)?;
                }
                r.pop_ts(&p)?;
                ins.c = ((p.len() as u64) << 16) | s.len() as u64;
                r.push_marco(op, p, s, pos);
            }
            0x05 => {
                let marco = r.pop_marco()?;
                if marco.op != 0x04 {
                    return Err(r.mal("un 'else' sin 'if'"));
                }
                codigo[marco.pos].b = pos as u32;
                r.push_marco(0x05, marco.ins, marco.outs, marco.pos);
            }
            0x0b => {
                let marco = r.pop_marco()?;
                if marco.op == 0x04 && marco.ins != marco.outs {
                    return Err(r.mal("un 'if' sin 'else' que cambia los tipos"));
                }
                // El comienzo del bloque (y su 'else') saben dónde está su 'end'.
                if !r.marcos.is_empty() {
                    codigo[marco.pos].a = pos as u32;
                    if marco.op == 0x05 {
                        let i = codigo[marco.pos].b as usize;
                        codigo[i].a = pos as u32;
                    }
                }
                r.push_ts(&marco.outs);
            }
            0x0c => {
                ins.a = l.u32()?;
                let ts = r.tipos_etiqueta(ins.a)?;
                r.pop_ts(&ts)?;
                r.inalcanzable();
            }
            0x0d => {
                ins.a = l.u32()?;
                r.pop_t(Tipo::I32)?;
                let ts = r.tipos_etiqueta(ins.a)?;
                r.pop_ts(&ts)?;
                r.push_ts(&ts);
            }
            0x0e => {
                let cuantos = l.u32()?;
                if cuantos > 10_000 {
                    return Err(r.mal("pasa del límite de destinos de 'br_table'"));
                }
                ins.a = tablas.len() as u32;
                ins.b = cuantos;
                let mut destinos = vec![];
                for _ in 0..=cuantos {
                    destinos.push(l.u32()?);
                }
                r.pop_t(Tipo::I32)?;
                let defecto = r.tipos_etiqueta(*destinos.last().unwrap())?;
                for d in &destinos {
                    let ts = r.tipos_etiqueta(*d)?;
                    if ts.len() != defecto.len() {
                        return Err(r.mal("los destinos de 'br_table' no tienen los mismos tipos"));
                    }
                    let copia = r.vals.clone();
                    r.pop_ts(&ts)?;
                    r.vals = copia;
                }
                r.pop_ts(&defecto)?;
                tablas.extend(destinos);
                r.inalcanzable();
            }
            0x0f => {
                r.pop_ts(&f.results.clone())?;
                r.inalcanzable();
            }
            0x10 => {
                ins.a = l.u32()?;
                let g = m.funciones.get(ins.a as usize).ok_or_else(|| r.mal("llama a una función que no existe"))?;
                let t = m.tipos[g.tipo].clone();
                r.pop_ts(&t.params)?;
                r.push_ts(&t.results);
            }
            0x11 => {
                ins.a = l.u32()?;
                if l.byte()? != 0 || !m.con_tabla {
                    return Err(r.mal("'call_indirect' sin tabla"));
                }
                let t = m.tipos.get(ins.a as usize).ok_or_else(|| r.mal("'call_indirect' con un tipo que no existe"))?.clone();
                r.pop_t(Tipo::I32)?;
                r.pop_ts(&t.params)?;
                r.push_ts(&t.results);
            }
            0x1a => {
                r.pop()?;
            }
            0x1b => {
                r.pop_t(Tipo::I32)?;
                let a = r.pop()?;
                let b = r.pop()?;
                let t = match (a, b) {
                    (Some(x), Some(y)) if x != y => return Err(r.mal("'select' con dos tipos distintos")),
                    (Some(x), _) | (_, Some(x)) => Some(x),
                    _ => None,
                };
                r.push(t);
            }
            0x1c => {
                if l.u32()? != 1 {
                    return Err(r.mal("'select' con más de un tipo"));
                }
                let t = l.tipo()?;
                r.pop_t(Tipo::I32)?;
                r.pop_t(t)?;
                r.pop_t(t)?;
                r.push(Some(t));
                ins.op = 0x1b;
            }
            0x20..=0x22 => {
                ins.a = l.u32()?;
                let t = *locales.get(ins.a as usize).ok_or_else(|| r.mal("una variable local que no existe"))?;
                match op {
                    0x20 => r.push(Some(t)),
                    0x21 => r.pop_t(t)?,
                    _ => {
                        r.pop_t(t)?;
                        r.push(Some(t));
                    }
                }
            }
            0x23 | 0x24 => {
                ins.a = l.u32()?;
                let (t, mutable) = *m.tipos_globales.get(ins.a as usize).ok_or_else(|| r.mal("una variable global que no existe"))?;
                if op == 0x23 {
                    r.push(Some(t));
                } else {
                    if !mutable {
                        return Err(r.mal("cambia una variable global que no se puede cambiar"));
                    }
                    r.pop_t(t)?;
                }
            }
            0x28..=0x3e => {
                let alin = l.u32()?;
                ins.a = l.u32()?;
                if !m.tiene_memoria {
                    return Err(sin_memoria(&r));
                }
                if alin > alineacion(op) {
                    return Err(r.mal("una alineación mayor que la natural"));
                }
                r.firma(firma_op(op).unwrap())?;
            }
            0x3f | 0x40 => {
                if l.byte()? != 0 || !m.tiene_memoria {
                    return Err(sin_memoria(&r));
                }
                if op == 0x40 {
                    r.pop_t(Tipo::I32)?;
                }
                r.push(Some(Tipo::I32));
            }
            0x41 => {
                ins.c = l.signed(32)? as u32 as u64;
                r.push(Some(Tipo::I32));
            }
            0x42 => {
                ins.c = l.signed(64)? as u64;
                r.push(Some(Tipo::I64));
            }
            0x43 => {
                ins.c = u32::from_le_bytes(l.fijo(4)?.try_into().unwrap()) as u64;
                r.push(Some(Tipo::F32));
            }
            0x44 => {
                ins.c = u64::from_le_bytes(l.fijo(8)?.try_into().unwrap());
                r.push(Some(Tipo::F64));
            }
            0x10a | 0x10b => {
                let ceros = if op == 0x10a { 2 } else { 1 };
                for _ in 0..ceros {
                    if l.byte()? != 0 {
                        return Err(sin_memoria(&r));
                    }
                }
                if !m.tiene_memoria {
                    return Err(sin_memoria(&r));
                }
                r.firma("iii:")?;
            }
            _ => match firma_op(op) {
                Some(s) => r.firma(s)?,
                None => {
                    let x = if op >= 0x100 { format!("fc {:02x}", op - 0x100) } else { format!("{op:02x}") };
                    return Err(format!("la función {n} usa una instrucción que no se acepta (0x{x})"));
                }
            },
        }
        codigo.push(ins);
    }
    if l.i != fin {
        return Err(CORTADO.into());
    }
    Ok((codigo, tablas, r.max))
}

/// Lee, revisa y prepara un módulo; corre su función `start` (con el anfitrión).
pub fn cargar(bytes: &[u8], anfitrion: &mut dyn Anfitrion) -> Result<Modulo, String> {
    if bytes.len() > MAX_BYTES {
        return Err("pasa del límite de tamaño (1 MB)".into());
    }
    if bytes.len() < 8 || &bytes[0..4] != b"\0asm" || bytes[4..8] != [1, 0, 0, 0] {
        return Err("no es un módulo WebAssembly (versión 1)".into());
    }
    let mut m = Modulo {
        tipos: vec![],
        funciones: vec![],
        tablas_br: vec![],
        tabla: vec![],
        con_tabla: false,
        memoria: vec![],
        tiene_memoria: false,
        max_paginas: 0,
        globales: vec![],
        tipos_globales: vec![],
        exportaciones: HashMap::new(),
        pasos: 0,
    };
    let mut l = Lector { b: bytes, i: 8 };
    let mut vistas = [false; 13];
    let mut definidas: Vec<usize> = vec![]; // tipo de cada función definida
    let mut cuerpos: Vec<(usize, usize)> = vec![];
    let mut elementos: Vec<(u32, Vec<u32>)> = vec![];
    let mut datos: Vec<(u32, Vec<u8>)> = vec![];
    let mut inicio: Option<u32> = None;
    let mut paginas = 0;
    while l.i < bytes.len() {
        let id = l.byte()?;
        let largo = l.u32()? as usize;
        let fin = l.i.checked_add(largo).filter(|f| *f <= bytes.len()).ok_or(CORTADO)?;
        if id > 12 {
            return Err(CORTADO.into());
        }
        if id != 0 {
            if vistas[id as usize] {
                return Err(CORTADO.into());
            }
            vistas[id as usize] = true;
        }
        match id {
            1 => {
                for _ in 0..l.u32()? {
                    if l.byte()? != 0x60 {
                        return Err(CORTADO.into());
                    }
                    let mut f = Firma { params: vec![], results: vec![] };
                    for _ in 0..l.u32()? {
                        f.params.push(l.tipo()?);
                    }
                    for _ in 0..l.u32()? {
                        f.results.push(l.tipo()?);
                    }
                    m.tipos.push(f);
                }
            }
            2 => {
                for _ in 0..l.u32()? {
                    let modulo = l.nombre()?;
                    let nombre = l.nombre()?;
                    let ajena = || format!("importa '{modulo}.{nombre}', que no es una función del servidor");
                    if l.byte()? != 0 {
                        return Err(ajena());
                    }
                    let t = l.u32()? as usize;
                    let Some(i) = IMPORTACIONES.iter().position(|(n, _)| *n == nombre).filter(|_| modulo == "semilla") else {
                        return Err(ajena());
                    };
                    if m.tipos.get(t) != Some(&firma(IMPORTACIONES[i].1)) {
                        return Err(format!("importa 'semilla.{nombre}' con otra firma"));
                    }
                    m.funciones.push(Funcion { tipo: t, importada: Some(i), locales: vec![], codigo: vec![], altura_max: 0 });
                }
            }
            3 => {
                for _ in 0..l.u32()? {
                    let t = l.u32()? as usize;
                    if t >= m.tipos.len() {
                        return Err(CORTADO.into());
                    }
                    definidas.push(t);
                }
            }
            4 => {
                let n = l.u32()?;
                if n > 1 {
                    return Err("usa algo de WebAssembly que no se acepta (más de una tabla)".into());
                }
                if n == 1 {
                    if l.byte()? != 0x70 {
                        return Err("usa algo de WebAssembly que no se acepta (tabla de referencias)".into());
                    }
                    let (min, _) = l.limites()?;
                    if min > MAX_TABLA {
                        return Err("pasa del límite de la tabla (10 000 elementos)".into());
                    }
                    m.tabla = vec![None; min as usize];
                    m.con_tabla = true;
                }
            }
            5 => {
                let n = l.u32()?;
                if n > 1 {
                    return Err("usa algo de WebAssembly que no se acepta (más de una memoria)".into());
                }
                if n == 1 {
                    let (min, max) = l.limites()?;
                    if min > MAX_PAGINAS {
                        return Err("pide más memoria que la permitida (32 páginas, 2 MB)".into());
                    }
                    paginas = min;
                    m.max_paginas = max.unwrap_or(MAX_PAGINAS).min(MAX_PAGINAS);
                    m.tiene_memoria = true;
                }
            }
            6 => {
                for _ in 0..l.u32()? {
                    let t = l.tipo()?;
                    let mutable = match l.byte()? {
                        0 => false,
                        1 => true,
                        _ => return Err(CORTADO.into()),
                    };
                    let v = constante(&mut l, t)?;
                    m.tipos_globales.push((t, mutable));
                    m.globales.push(v);
                }
            }
            7 => {
                for _ in 0..l.u32()? {
                    let nombre = l.nombre()?;
                    let tipo = l.byte()?;
                    let i = l.u32()?;
                    if tipo == 0 {
                        m.exportaciones.insert(nombre, i);
                    }
                }
            }
            8 => inicio = Some(l.u32()?),
            9 => {
                for _ in 0..l.u32()? {
                    if l.u32()? != 0 {
                        return Err("usa algo de WebAssembly que no se acepta (elementos pasivos o de otra tabla)".into());
                    }
                    let desde = constante(&mut l, Tipo::I32)? as u32;
                    let mut fs = vec![];
                    for _ in 0..l.u32()? {
                        fs.push(l.u32()?);
                    }
                    elementos.push((desde, fs));
                }
            }
            10 => {
                let n = l.u32()? as usize;
                if n != definidas.len() {
                    return Err(CORTADO.into());
                }
                for _ in 0..n {
                    let largo = l.u32()? as usize;
                    let desde = l.i;
                    let hasta = desde.checked_add(largo).filter(|f| *f <= fin).ok_or(CORTADO)?;
                    cuerpos.push((desde, hasta));
                    l.i = hasta;
                }
            }
            11 => {
                for _ in 0..l.u32()? {
                    let marca = l.u32()?;
                    if marca == 1 || marca > 2 || (marca == 2 && l.u32()? != 0) {
                        return Err("usa algo de WebAssembly que no se acepta (datos pasivos o de otra memoria)".into());
                    }
                    let desde = constante(&mut l, Tipo::I32)? as u32;
                    let n = l.u32()? as usize;
                    datos.push((desde, l.fijo(n)?.to_vec()));
                }
            }
            _ => l.i = fin, // secciones propias (nombres, etc.) y la cuenta de datos
        }
        if l.i != fin {
            return Err(CORTADO.into());
        }
    }
    if definidas.len() != cuerpos.len() {
        return Err(CORTADO.into());
    }
    if m.funciones.len() + definidas.len() > MAX_FUNCIONES {
        return Err("pasa del límite de funciones (10 000)".into());
    }
    for t in &definidas {
        m.funciones.push(Funcion { tipo: *t, importada: None, locales: vec![], codigo: vec![], altura_max: 0 });
    }
    let mut nombres: Vec<&String> = m.exportaciones.keys().collect();
    nombres.sort();
    for nombre in nombres {
        if m.exportaciones[nombre] as usize >= m.funciones.len() {
            return Err(format!("exporta '{nombre}', una función que no existe"));
        }
    }
    let importadas = m.funciones.len() - definidas.len();
    for (k, (desde, hasta)) in cuerpos.iter().enumerate() {
        let n = importadas + k;
        let mut lc = Lector { b: bytes, i: *desde };
        let mut locales = m.tipos[m.funciones[n].tipo].params.clone();
        for _ in 0..lc.u32()? {
            let cuantos = lc.u32()? as usize;
            let t = lc.tipo()?;
            if locales.len() + cuantos > MAX_LOCALES {
                return Err(format!("la función {n} pasa del límite de variables locales (1000)"));
            }
            locales.extend(std::iter::repeat_n(t, cuantos));
        }
        let (mut codigo, tablas, altura) = revisar_cuerpo(&m, n, &mut lc, *hasta, &locales)?;
        let base = m.tablas_br.len() as u32;
        for ins in &mut codigo {
            if ins.op == 0x0e {
                ins.a += base;
            }
        }
        let f = &mut m.funciones[n];
        f.codigo = codigo;
        f.locales = locales;
        f.altura_max = altura;
        m.tablas_br.extend(tablas);
    }
    // Instanciar: memoria, datos, tabla, start.
    m.memoria = vec![0; paginas as usize * PAGINA];
    for (desde, d) in datos {
        let i = desde as usize;
        if i + d.len() > m.memoria.len() {
            return Err("un segmento de datos no cabe en la memoria".into());
        }
        m.memoria[i..i + d.len()].copy_from_slice(&d);
    }
    for (desde, fs) in elementos {
        if !m.con_tabla || desde as usize + fs.len() > m.tabla.len() {
            return Err("un segmento de elementos no cabe en la tabla".into());
        }
        for (k, f) in fs.iter().enumerate() {
            if *f as usize >= m.funciones.len() {
                return Err("un segmento de elementos con una función que no existe".into());
            }
            m.tabla[desde as usize + k] = Some(*f);
        }
    }
    if let Some(s) = inicio {
        let f = m.funciones.get(s as usize).ok_or("la función 'start' no existe")?;
        if m.tipos[f.tipo] != (Firma { params: vec![], results: vec![] }) {
            return Err("la función 'start' no puede tener parámetros ni resultados".into());
        }
        m.ejecutar(s as usize, &[], anfitrion).map_err(|e| format!("al empezar: {e}"))?;
    }
    Ok(m)
}

// --- Ejecución ---

struct Etiqueta {
    cont: usize,
    aridad: usize,
    altura: usize,
    es_loop: bool,
}

struct Llamada {
    f: usize,
    pc: usize,
    base: usize,
    etiquetas: usize,
}

const PILA_LLENA: &str = "se llenó la pila";
const FUERA: &str = "acceso fuera de la memoria";

fn f32v(v: u64) -> f32 {
    f32::from_bits(v as u32)
}
fn f64v(v: u64) -> f64 {
    f64::from_bits(v)
}
fn de_f32(x: f32) -> u64 {
    x.to_bits() as u64
}
fn de_f64(x: f64) -> u64 {
    x.to_bits()
}
fn de_i32(x: i32) -> u64 {
    x as u32 as u64
}
fn de_bool(b: bool) -> u64 {
    b as u64
}

fn fmin64(a: f64, b: f64) -> f64 {
    if a.is_nan() || b.is_nan() {
        f64::NAN
    } else if a == b {
        if a.is_sign_negative() { a } else { b }
    } else {
        a.min(b)
    }
}
fn fmax64(a: f64, b: f64) -> f64 {
    if a.is_nan() || b.is_nan() {
        f64::NAN
    } else if a == b {
        if a.is_sign_positive() { a } else { b }
    } else {
        a.max(b)
    }
}

/// Convierte un número con decimales a entero como `trunc` de WebAssembly (con trampa).
fn truncar(x: f64, min: f64, max: f64) -> Result<f64, String> {
    if x.is_nan() {
        return Err("conversión de un número que no es un número".into());
    }
    let t = x.trunc();
    if t < min || t >= max {
        return Err("el número no cabe en el entero".into());
    }
    Ok(t)
}

impl Modulo {
    /// La función exportada con ese nombre y su firma.
    pub fn exportacion(&self, nombre: &str) -> Option<(usize, &Firma)> {
        let i = *self.exportaciones.get(nombre)? as usize;
        Some((i, &self.tipos[self.funciones[i].tipo]))
    }

    /// Llama a una función exportada con argumentos ya en bits (los de su firma).
    pub fn llamar(&mut self, nombre: &str, args: &[u64], anfitrion: &mut dyn Anfitrion) -> Result<Vec<u64>, String> {
        let (i, f) = self.exportacion(nombre).ok_or_else(|| format!("no exporta la función '{nombre}'"))?;
        if f.params.len() != args.len() {
            return Err(format!("la función '{nombre}' recibe {} valores y se le dieron {}", f.params.len(), args.len()));
        }
        self.ejecutar(i, args, anfitrion)
    }

    /// Llama a una función exportada con números (las fórmulas de Código Semilla): a enteros truncando
    /// (sin pasar de su rango; NaN = 0) y a f32 redondeando.
    pub fn llamar_con_numeros(&mut self, nombre: &str, numeros: &[f64], anfitrion: &mut dyn Anfitrion) -> Result<Vec<u64>, String> {
        let (_, f) = self.exportacion(nombre).ok_or_else(|| format!("no exporta la función '{nombre}'"))?;
        let args: Vec<u64> = f
            .params
            .iter()
            .zip(numeros)
            .map(|(t, x)| match t {
                Tipo::I32 => de_i32(*x as i32),
                Tipo::I64 => (*x as i64) as u64,
                Tipo::F32 => de_f32(*x as f32),
                Tipo::F64 => de_f64(*x),
            })
            .collect();
        if f.params.len() != numeros.len() {
            return Err(format!("la función '{nombre}' recibe {} valores y se le dieron {}", f.params.len(), numeros.len()));
        }
        self.llamar(nombre, &args, anfitrion)
    }

    fn texto(&self, ptr: u64, largo: u64) -> Result<String, String> {
        let (p, n) = (ptr as u32 as usize, largo as u32);
        if n > MAX_TEXTO || p + n as usize > self.memoria.len() {
            return Err("texto fuera de la memoria".into());
        }
        Ok(String::from_utf8_lossy(&self.memoria[p..p + n as usize]).into_owned())
    }

    /// Una función del servidor: toma sus argumentos y devuelve su resultado (si tiene).
    fn servidor(&mut self, i: usize, a: &[u64], anfitrion: &mut dyn Anfitrion) -> Result<Option<u64>, String> {
        let nombre = IMPORTACIONES[i].0;
        match nombre {
            "mensaje" | "mensaje_todos" => {
                let texto = self.texto(a[0], a[1])?;
                anfitrion.pedir(Pedido::Mensaje { texto, a_todos: nombre == "mensaje_todos" });
            }
            "anunciar" | "anunciar_todos" => {
                let texto = self.texto(a[0], a[1])?;
                anfitrion.pedir(Pedido::Anunciar { texto, a_todos: nombre == "anunciar_todos" });
            }
            "leer" => {
                let n = self.texto(a[0], a[1])?;
                return Ok(Some(de_f64(anfitrion.leer(&n))));
            }
            "cambiar" => {
                let n = self.texto(a[0], a[1])?;
                anfitrion.pedir(Pedido::Cambiar { nombre: n, valor: f64v(a[2]) });
            }
            "sumar_puntos" => anfitrion.pedir(Pedido::SumarPuntos(f64v(a[0]))),
            "dar_objeto" => {
                let objeto = self.texto(a[0], a[1])?;
                anfitrion.pedir(Pedido::DarObjeto { objeto, cantidad: (a[2] as u32 as i32).clamp(1, 99) as i64 });
            }
            _ => {
                let t = self.texto(a[0], a[1])?;
                anfitrion.pedir(Pedido::Registrar(t));
            }
        }
        Ok(None)
    }

    fn direccion(&self, base: u64, desplazamiento: u32, n: usize) -> Result<usize, String> {
        let d = base as u32 as usize + desplazamiento as usize;
        if d + n > self.memoria.len() {
            return Err(FUERA.into());
        }
        Ok(d)
    }

    fn ejecutar(&mut self, inicio: usize, args: &[u64], anfitrion: &mut dyn Anfitrion) -> Result<Vec<u64>, String> {
        self.pasos = 0;
        if let Some(i) = self.funciones[inicio].importada {
            return Ok(self.servidor(i, args, anfitrion)?.into_iter().collect());
        }
        let mut pila: Vec<u64> = args.to_vec();
        let mut etiquetas: Vec<Etiqueta> = vec![];
        let mut marcos: Vec<Llamada> = vec![];
        #[allow(unused_assignments)]
        let (mut f, mut pc, mut base, mut etq) = (0usize, 0usize, 0usize, 0usize);
        // Entrar en una función definida: sus locales en la pila y la etiqueta de la función.
        macro_rules! entrar {
            ($g:expr) => {{
                let g = $g;
                let fun = &self.funciones[g];
                let t = &self.tipos[fun.tipo];
                let nb = pila.len() - t.params.len();
                let extra = fun.locales.len() - t.params.len();
                if marcos.len() >= MAX_PROFUNDIDAD || pila.len() + extra + fun.altura_max > MAX_PILA {
                    return Err(PILA_LLENA.into());
                }
                let aridad = t.results.len();
                pila.resize(pila.len() + extra, 0);
                f = g;
                pc = 0;
                base = nb;
                etq = etiquetas.len();
                etiquetas.push(Etiqueta { cont: 0, aridad, altura: nb, es_loop: false });
            }};
        }
        macro_rules! pop {
            () => {
                pila.pop().unwrap_or(0)
            };
        }
        // Volver de la función actual; si era la primera, terminar con sus resultados.
        macro_rules! volver {
            () => {{
                let aridad = etiquetas[etq].aridad;
                let desde = pila.len() - aridad;
                pila.copy_within(desde.., base);
                pila.truncate(base + aridad);
                etiquetas.truncate(etq);
                match marcos.pop() {
                    None => return Ok(pila),
                    Some(c) => {
                        f = c.f;
                        pc = c.pc;
                        base = c.base;
                        etq = c.etiquetas;
                    }
                }
            }};
        }
        macro_rules! saltar {
            ($n:expr) => {{
                let idx = etiquetas.len() - 1 - $n as usize;
                if idx == etq {
                    volver!();
                } else {
                    let e = &etiquetas[idx];
                    let (aridad, altura, cont, es_loop) = (e.aridad, e.altura, e.cont, e.es_loop);
                    let desde = pila.len() - aridad;
                    pila.copy_within(desde.., altura);
                    pila.truncate(altura + aridad);
                    etiquetas.truncate(if es_loop { idx + 1 } else { idx });
                    pc = cont;
                }
            }};
        }
        entrar!(inicio);
        loop {
            self.pasos += 1;
            if self.pasos > MAX_PASOS {
                return Err("demasiados pasos".into());
            }
            let ins = self.funciones[f].codigo[pc];
            pc += 1;
            match ins.op {
                0x00 => return Err("se llegó a 'unreachable'".into()),
                0x01 => {}
                0x02 | 0x03 => {
                    let (np, nr) = ((ins.c >> 16) as usize, (ins.c & 0xffff) as usize);
                    let altura = pila.len() - np;
                    if ins.op == 0x02 {
                        etiquetas.push(Etiqueta { cont: ins.a as usize + 1, aridad: nr, altura, es_loop: false });
                    } else {
                        etiquetas.push(Etiqueta { cont: pc, aridad: np, altura, es_loop: true });
                    }
                }
                0x04 => {
                    let cond = pop!() as u32;
                    let (np, nr) = ((ins.c >> 16) as usize, (ins.c & 0xffff) as usize);
                    let altura = pila.len() - np;
                    if cond != 0 || ins.b != 0 {
                        etiquetas.push(Etiqueta { cont: ins.a as usize + 1, aridad: nr, altura, es_loop: false });
                        if cond == 0 {
                            pc = ins.b as usize + 1;
                        }
                    } else {
                        pc = ins.a as usize + 1;
                    }
                }
                0x05 => {
                    etiquetas.pop();
                    pc = ins.a as usize + 1;
                }
                0x0b => {
                    if etiquetas.len() - 1 == etq {
                        volver!();
                    } else {
                        etiquetas.pop();
                    }
                }
                0x0c => saltar!(ins.a),
                0x0d => {
                    if pop!() as u32 != 0 {
                        saltar!(ins.a);
                    }
                }
                0x0e => {
                    let i = pop!() as u32;
                    let k = i.min(ins.b);
                    let n = self.tablas_br[(ins.a + k) as usize];
                    saltar!(n);
                }
                0x0f => volver!(),
                0x10 | 0x11 => {
                    let g = if ins.op == 0x10 {
                        ins.a as usize
                    } else {
                        let i = pop!() as u32 as usize;
                        let g = match self.tabla.get(i) {
                            Some(Some(g)) => *g as usize,
                            _ => return Err("llamada a un elemento de la tabla que no existe".into()),
                        };
                        if self.tipos[self.funciones[g].tipo] != self.tipos[ins.a as usize] {
                            return Err("llamada indirecta con otra firma".into());
                        }
                        g
                    };
                    if let Some(i) = self.funciones[g].importada {
                        let n = self.tipos[self.funciones[g].tipo].params.len();
                        let a: Vec<u64> = pila.split_off(pila.len() - n);
                        if let Some(v) = self.servidor(i, &a, anfitrion)? {
                            pila.push(v);
                        }
                    } else {
                        marcos.push(Llamada { f, pc, base, etiquetas: etq });
                        entrar!(g);
                    }
                }
                0x1a => {
                    pop!();
                }
                0x1b => {
                    let c = pop!() as u32;
                    let b = pop!();
                    let a = pop!();
                    pila.push(if c != 0 { a } else { b });
                }
                0x20 => pila.push(pila[base + ins.a as usize]),
                0x21 => {
                    let v = pop!();
                    pila[base + ins.a as usize] = v;
                }
                0x22 => {
                    let v = *pila.last().unwrap_or(&0);
                    pila[base + ins.a as usize] = v;
                }
                0x23 => pila.push(self.globales[ins.a as usize]),
                0x24 => {
                    let v = pop!();
                    self.globales[ins.a as usize] = v;
                }
                0x28..=0x35 => {
                    let n = bytes_mem(ins.op);
                    let d = self.direccion(pop!(), ins.a, n)?;
                    let mut b = [0u8; 8];
                    b[..n].copy_from_slice(&self.memoria[d..d + n]);
                    let x = u64::from_le_bytes(b);
                    pila.push(match ins.op {
                        0x2c => de_i32(x as u8 as i8 as i32),
                        0x2e => de_i32(x as u16 as i16 as i32),
                        0x30 => x as u8 as i8 as i64 as u64,
                        0x32 => x as u16 as i16 as i64 as u64,
                        0x34 => x as u32 as i32 as i64 as u64,
                        _ => x,
                    });
                }
                0x36..=0x3e => {
                    let v = pop!();
                    let n = bytes_mem(ins.op);
                    let d = self.direccion(pop!(), ins.a, n)?;
                    self.memoria[d..d + n].copy_from_slice(&v.to_le_bytes()[..n]);
                }
                0x3f => pila.push((self.memoria.len() / PAGINA) as u64),
                0x40 => {
                    let delta = pop!() as u32;
                    let actual = (self.memoria.len() / PAGINA) as u32;
                    if actual as u64 + delta as u64 > self.max_paginas as u64 {
                        pila.push(de_i32(-1));
                    } else {
                        self.memoria.resize((actual + delta) as usize * PAGINA, 0);
                        pila.push(actual as u64);
                    }
                }
                0x41..=0x44 => pila.push(ins.c),
                0x10a => {
                    let n = pop!() as u32 as usize;
                    let s = pop!() as u32 as usize;
                    let d = pop!() as u32 as usize;
                    if s + n > self.memoria.len() || d + n > self.memoria.len() {
                        return Err(FUERA.into());
                    }
                    self.memoria.copy_within(s..s + n, d);
                }
                0x10b => {
                    let n = pop!() as u32 as usize;
                    let v = pop!() as u8;
                    let d = pop!() as u32 as usize;
                    if d + n > self.memoria.len() {
                        return Err(FUERA.into());
                    }
                    self.memoria[d..d + n].fill(v);
                }
                op => {
                    let r = numerica(op, &mut pila)?;
                    pila.push(r);
                }
            }
        }
    }
}

/// Las instrucciones numéricas: toman sus operandos de la pila y devuelven el resultado.
fn numerica(op: u16, pila: &mut Vec<u64>) -> Result<u64, String> {
    let dos = matches!(op, 0x46..=0x4f | 0x51..=0x5a | 0x5b..=0x66 | 0x6a..=0x78 | 0x7c..=0x8a | 0x92..=0x98 | 0xa0..=0xa6);
    let b = if dos { pila.pop().unwrap_or(0) } else { 0 };
    let a = pila.pop().unwrap_or(0);
    let (ai, bi) = (a as u32, b as u32);
    let (af, bf) = (f32v(a), f32v(b));
    let (ad, bd) = (f64v(a), f64v(b));
    let cero = || Err::<u64, String>("división por cero".into());
    let desborde = || Err::<u64, String>("desbordamiento al dividir".into());
    Ok(match op {
        0x45 => de_bool(ai == 0),
        0x46 => de_bool(ai == bi),
        0x47 => de_bool(ai != bi),
        0x48 => de_bool((ai as i32) < (bi as i32)),
        0x49 => de_bool(ai < bi),
        0x4a => de_bool((ai as i32) > (bi as i32)),
        0x4b => de_bool(ai > bi),
        0x4c => de_bool((ai as i32) <= (bi as i32)),
        0x4d => de_bool(ai <= bi),
        0x4e => de_bool((ai as i32) >= (bi as i32)),
        0x4f => de_bool(ai >= bi),
        0x50 => de_bool(a == 0),
        0x51 => de_bool(a == b),
        0x52 => de_bool(a != b),
        0x53 => de_bool((a as i64) < (b as i64)),
        0x54 => de_bool(a < b),
        0x55 => de_bool((a as i64) > (b as i64)),
        0x56 => de_bool(a > b),
        0x57 => de_bool((a as i64) <= (b as i64)),
        0x58 => de_bool(a <= b),
        0x59 => de_bool((a as i64) >= (b as i64)),
        0x5a => de_bool(a >= b),
        0x5b => de_bool(af == bf),
        0x5c => de_bool(af != bf),
        0x5d => de_bool(af < bf),
        0x5e => de_bool(af > bf),
        0x5f => de_bool(af <= bf),
        0x60 => de_bool(af >= bf),
        0x61 => de_bool(ad == bd),
        0x62 => de_bool(ad != bd),
        0x63 => de_bool(ad < bd),
        0x64 => de_bool(ad > bd),
        0x65 => de_bool(ad <= bd),
        0x66 => de_bool(ad >= bd),
        0x67 => ai.leading_zeros() as u64,
        0x68 => ai.trailing_zeros() as u64,
        0x69 => ai.count_ones() as u64,
        0x6a => ai.wrapping_add(bi) as u64,
        0x6b => ai.wrapping_sub(bi) as u64,
        0x6c => ai.wrapping_mul(bi) as u64,
        0x6d => {
            if bi == 0 {
                return cero();
            }
            if ai as i32 == i32::MIN && bi as i32 == -1 {
                return desborde();
            }
            de_i32((ai as i32) / (bi as i32))
        }
        0x6e => {
            if bi == 0 {
                return cero();
            }
            (ai / bi) as u64
        }
        0x6f => {
            if bi == 0 {
                return cero();
            }
            de_i32((ai as i32).wrapping_rem(bi as i32))
        }
        0x70 => {
            if bi == 0 {
                return cero();
            }
            (ai % bi) as u64
        }
        0x71 => (ai & bi) as u64,
        0x72 => (ai | bi) as u64,
        0x73 => (ai ^ bi) as u64,
        0x74 => ai.wrapping_shl(bi) as u64,
        0x75 => de_i32((ai as i32).wrapping_shr(bi)),
        0x76 => ai.wrapping_shr(bi) as u64,
        0x77 => ai.rotate_left(bi % 32) as u64,
        0x78 => ai.rotate_right(bi % 32) as u64,
        0x79 => a.leading_zeros() as u64,
        0x7a => a.trailing_zeros() as u64,
        0x7b => a.count_ones() as u64,
        0x7c => a.wrapping_add(b),
        0x7d => a.wrapping_sub(b),
        0x7e => a.wrapping_mul(b),
        0x7f => {
            if b == 0 {
                return cero();
            }
            if a as i64 == i64::MIN && b as i64 == -1 {
                return desborde();
            }
            ((a as i64) / (b as i64)) as u64
        }
        0x80 => {
            if b == 0 {
                return cero();
            }
            a / b
        }
        0x81 => {
            if b == 0 {
                return cero();
            }
            (a as i64).wrapping_rem(b as i64) as u64
        }
        0x82 => {
            if b == 0 {
                return cero();
            }
            a % b
        }
        0x83 => a & b,
        0x84 => a | b,
        0x85 => a ^ b,
        0x86 => a.wrapping_shl(b as u32),
        0x87 => (a as i64).wrapping_shr(b as u32) as u64,
        0x88 => a.wrapping_shr(b as u32),
        0x89 => a.rotate_left((b % 64) as u32),
        0x8a => a.rotate_right((b % 64) as u32),
        0x8b => de_f32(af.abs()),
        0x8c => de_f32(-af),
        0x8d => de_f32(af.ceil()),
        0x8e => de_f32(af.floor()),
        0x8f => de_f32(af.trunc()),
        0x90 => de_f32(af.round_ties_even()),
        0x91 => de_f32(af.sqrt()),
        0x92 => de_f32(af + bf),
        0x93 => de_f32(af - bf),
        0x94 => de_f32(af * bf),
        0x95 => de_f32(af / bf),
        0x96 => de_f32(fmin64(af as f64, bf as f64) as f32),
        0x97 => de_f32(fmax64(af as f64, bf as f64) as f32),
        0x98 => de_f32(af.copysign(bf)),
        0x99 => de_f64(ad.abs()),
        0x9a => de_f64(-ad),
        0x9b => de_f64(ad.ceil()),
        0x9c => de_f64(ad.floor()),
        0x9d => de_f64(ad.trunc()),
        0x9e => de_f64(ad.round_ties_even()),
        0x9f => de_f64(ad.sqrt()),
        0xa0 => de_f64(ad + bd),
        0xa1 => de_f64(ad - bd),
        0xa2 => de_f64(ad * bd),
        0xa3 => de_f64(ad / bd),
        0xa4 => de_f64(fmin64(ad, bd)),
        0xa5 => de_f64(fmax64(ad, bd)),
        0xa6 => de_f64(ad.copysign(bd)),
        0xa7 => a as u32 as u64,
        0xa8 => de_i32(truncar(af as f64, -2147483648.0, 2147483648.0)? as i32),
        0xa9 => truncar(af as f64, -0.5, 4294967296.0)? as u32 as u64,
        0xaa => de_i32(truncar(ad, -2147483648.0, 2147483648.0)? as i32),
        0xab => truncar(ad, -0.5, 4294967296.0)? as u32 as u64,
        0xac => ai as i32 as i64 as u64,
        0xad => ai as u64,
        0xae => truncar(af as f64, -9223372036854775808.0, 9223372036854775808.0)? as i64 as u64,
        0xaf => truncar(af as f64, -0.5, 18446744073709551616.0)? as u64,
        0xb0 => truncar(ad, -9223372036854775808.0, 9223372036854775808.0)? as i64 as u64,
        0xb1 => truncar(ad, -0.5, 18446744073709551616.0)? as u64,
        0xb2 => de_f32(ai as i32 as f32),
        0xb3 => de_f32(ai as f32),
        0xb4 => de_f32(a as i64 as f32),
        0xb5 => de_f32(a as f32),
        0xb6 => de_f32(ad as f32),
        0xb7 => de_f64(ai as i32 as f64),
        0xb8 => de_f64(ai as f64),
        0xb9 => de_f64(a as i64 as f64),
        0xba => de_f64(a as f64),
        0xbb => de_f64(af as f64),
        0xbc..=0xbf => a,
        0xc0 => de_i32(ai as u8 as i8 as i32),
        0xc1 => de_i32(ai as u16 as i16 as i32),
        0xc2 => a as u8 as i8 as i64 as u64,
        0xc3 => a as u16 as i16 as i64 as u64,
        0xc4 => a as u32 as i32 as i64 as u64,
        0x100 => de_i32(af as i32),
        0x101 => af as u32 as u64,
        0x102 => de_i32(ad as i32),
        0x103 => ad as u32 as u64,
        0x104 => af as i64 as u64,
        0x105 => af as u64,
        0x106 => ad as i64 as u64,
        0x107 => ad as u64,
        _ => return Err("instrucción desconocida".into()),
    })
}

#[cfg(test)]
/// Un valor para las pruebas: "i32:-5", "i64:7", "f32:0x3fc00000", "f64:0x3ff8000000000000" o "f64:nan".
pub fn mostrar(t: Tipo, v: u64) -> String {
    match t {
        Tipo::I32 => format!("i32:{}", v as u32 as i32),
        Tipo::I64 => format!("i64:{}", v as i64),
        Tipo::F32 if f32v(v).is_nan() => "f32:nan".into(),
        Tipo::F64 if f64v(v).is_nan() => "f64:nan".into(),
        Tipo::F32 => format!("f32:0x{:08x}", v as u32),
        Tipo::F64 => format!("f64:0x{v:016x}"),
    }
}

#[cfg(test)]
/// Lo contrario de `mostrar` (para los argumentos de las pruebas).
pub fn leer_valor(s: &str) -> Option<u64> {
    let (t, v) = s.split_once(':')?;
    let hex = |v: &str| u64::from_str_radix(v.trim_start_matches("0x"), 16).ok();
    Some(match t {
        "i32" => de_i32(v.parse::<i64>().ok()? as i32),
        "i64" => v.parse::<i64>().ok()? as u64,
        _ => hex(v)?,
    })
}

#[cfg(test)]
mod pruebas {
    use super::*;
    use serde_json::{json, Value};

    fn pedido_json(p: &Pedido) -> Value {
        match p {
            Pedido::Mensaje { texto, a_todos } => json!(["mensaje", texto, a_todos]),
            Pedido::Anunciar { texto, a_todos } => json!(["anunciar", texto, a_todos]),
            Pedido::Cambiar { nombre, valor } => json!(["cambiar", nombre, valor]),
            Pedido::SumarPuntos(x) => json!(["sumar_puntos", x]),
            Pedido::DarObjeto { objeto, cantidad } => json!(["dar_objeto", objeto, cantidad]),
            Pedido::Registrar(t) => json!(["registrar", t]),
        }
    }

    fn bytes_hex(h: &str) -> Vec<u8> {
        (0..h.len()).step_by(2).map(|i| u8::from_str_radix(&h[i..i + 2], 16).unwrap()).collect()
    }

    #[test]
    fn casos_compartidos_con_godot() {
        let casos: Value = serde_json::from_str(include_str!("../../../especificacion/casos_wasm.json")).unwrap();
        let mut llamadas = 0;
        for m in casos["modulos"].as_array().unwrap() {
            let nombre = m["nombre"].as_str().unwrap();
            let mut anf = Anotador::default();
            let cargado = cargar(&bytes_hex(m["wasm"].as_str().unwrap()), &mut anf);
            if let Some(e) = m.get("error") {
                assert_eq!(cargado.err().as_deref(), e.as_str(), "error al cargar «{nombre}»");
                continue;
            }
            let mut modulo = cargado.unwrap_or_else(|e| panic!("«{nombre}» no carga: {e}"));
            if let Some(p) = m.get("pedidos_inicio") {
                let dio: Vec<Value> = anf.pedidos.iter().map(pedido_json).collect();
                assert_eq!(&Value::from(dio), p, "pedidos al empezar «{nombre}»");
            }
            for ll in m["llamadas"].as_array().unwrap() {
                llamadas += 1;
                let f = ll["funcion"].as_str().unwrap();
                let args: Vec<u64> = ll["args"].as_array().unwrap().iter().map(|a| leer_valor(a.as_str().unwrap()).unwrap_or_else(|| panic!("valor {a}"))).collect();
                let mut anf = Anotador::default();
                for (k, v) in ll.get("variables").and_then(Value::as_object).into_iter().flatten() {
                    anf.variables.insert(k.clone(), v.as_f64().unwrap());
                }
                let r = modulo.llamar(f, &args, &mut anf);
                let que = format!("«{nombre}» {f}({})", ll["args"]);
                match (r, ll.get("trampa")) {
                    (Err(e), Some(t)) => assert_eq!(Some(e.as_str()), t.as_str(), "{que}"),
                    (Err(e), None) => panic!("{que}: trampa «{e}», se esperaba {}", ll["resultado"]),
                    (Ok(v), Some(t)) => panic!("{que}: dio {v:?}, se esperaba la trampa {t}"),
                    (Ok(v), None) => {
                        let tipos = modulo.exportacion(f).unwrap().1.results.clone();
                        let dio: Vec<String> = tipos.iter().zip(&v).map(|(t, x)| mostrar(*t, *x)).collect();
                        assert_eq!(json!(dio), ll["resultado"], "{que}");
                    }
                }
                if let Some(p) = ll.get("pasos") {
                    assert_eq!(Some(modulo.pasos), p.as_u64(), "pasos de {que}");
                }
                if let Some(p) = ll.get("pedidos") {
                    let dio: Vec<Value> = anf.pedidos.iter().map(pedido_json).collect();
                    assert_eq!(&Value::from(dio), p, "pedidos de {que}");
                }
            }
        }
        assert!(llamadas > 1000, "solo {llamadas} llamadas");
    }

    #[test]
    fn numeros_de_codigo_semilla() {
        let wat = include_bytes!("../../../especificacion/wasm_ejemplo/ejemplo.wasm");
        let mut anf = Anotador::default();
        let mut m = cargar(wat, &mut anf).unwrap();
        let r = m.llamar_con_numeros("primos", &[100.9], &mut anf).unwrap();
        assert_eq!(r, vec![25]);
        assert!(m.llamar_con_numeros("primos", &[1.0, 2.0], &mut anf).unwrap_err().contains("recibe 1 valores"));
        assert!(m.llamar_con_numeros("nada", &[], &mut anf).unwrap_err().contains("no exporta"));
    }
}
