//! Mundos de cubos (especificacion/voxeles.md): la revisión del .seed, la generación con semilla y los
//! cambios. Lo mismo que semilla/core/voxeles.gd (casos compartidos en especificacion/casos_voxeles.json).
//!
//! No se guardan todos los cubos: el material de un cubo es el de su cambio (si alguien lo cambió) o el que
//! da la generación, que se calcula al momento (con las alturas de las columnas guardadas al calcularlas).

use crate::fisica::{Bloque, V3};
use serde_json::{Map, Value};
use std::collections::{BTreeMap, HashMap};

pub const MAX_CAMBIOS: usize = 200_000;
const MAX_MATERIALES: usize = 64;

#[derive(Clone, Debug)]
pub struct Material {
    pub nombre: String,
    pub color: String,
    pub duro: bool,
}

pub struct Voxeles {
    pub tam: [i64; 3],
    pub origen: [i64; 3],
    pub materiales: BTreeMap<u8, Material>,
    pub editable: bool,
    pub colocables: Vec<u8>,
    forma_colinas: bool,
    semilla: u32,
    altura: i64,
    variacion: f64,
    escala: f64,
    capas: Vec<(u8, Option<i64>)>,
    alturas: HashMap<(i64, i64), i64>,
    /// índice de cubo -> material (los que cambiaron desde la generación)
    pub cambios: BTreeMap<(i64, i64, i64), u8>,
}

fn entero(v: Option<&Value>) -> Option<i64> {
    let x = v?.as_f64()?;
    (x.fract() == 0.0 && x.abs() < 1e9).then_some(x as i64)
}

fn color_valido(v: Option<&Value>) -> bool {
    v.and_then(Value::as_str).is_some_and(|s| s.len() == 7 && s.starts_with('#') && s[1..].chars().all(|c| c.is_ascii_hexdigit()))
}

/// "" si `voxeles` está bien (o no está); si no, el primer problema.
pub fn validar(d: &Map<String, Value>) -> Result<(), String> {
    let Some(v) = d.get("voxeles") else { return Ok(()) };
    let Some(v) = v.as_object() else { return Err("'voxeles' debe ser un objeto { }".into()) };
    let tam_bien = v.get("tamano").and_then(Value::as_array).is_some_and(|t| {
        t.len() == 3
            && t.iter().enumerate().all(|(k, x)| {
                let max = if k == 1 { 128 } else { 512 };
                entero(Some(x)).is_some_and(|n| n >= 16 && n <= max && n % 16 == 0)
            })
    });
    if !tam_bien {
        return Err("'voxeles.tamano' debe ser [x, y, z] con múltiplos de 16 (x y z de 16 a 512, y de 16 a 128)".into());
    }
    if let Some(o) = v.get("origen") {
        if !o.as_array().is_some_and(|o| o.len() == 3 && o.iter().all(|x| entero(Some(x)).is_some())) {
            return Err("'voxeles.origen' debe ser [x, y, z] con números enteros".into());
        }
    }
    let vacio = Map::new();
    let mats = match v.get("materiales") {
        None => &vacio,
        Some(Value::Object(m)) => m,
        Some(_) => return Err("'voxeles.materiales' debe ser un objeto { }".into()),
    };
    if mats.len() > MAX_MATERIALES {
        return Err(format!("'voxeles.materiales' puede tener hasta {MAX_MATERIALES}"));
    }
    let mut claves: Vec<&String> = mats.keys().collect();
    claves.sort();
    for k in &claves {
        let m = &mats[*k];
        let num_bien = k.parse::<u32>().is_ok_and(|n| (1..=255).contains(&n) && n.to_string() == **k);
        let bien = num_bien
            && m.get("nombre").and_then(Value::as_str).is_some_and(|n| !n.is_empty() && n.chars().count() <= 30)
            && color_valido(m.get("color"))
            && m.get("duro").is_none_or(Value::is_boolean);
        if !bien {
            return Err(format!(
                "el material {k} de 'voxeles' necesita un número de 1 a 255, 'nombre' (hasta 30 letras) y 'color' (\"#rrggbb\")"
            ));
        }
    }
    let existe = |n: &Value| entero(Some(n)).is_some_and(|n| mats.contains_key(&n.to_string()));
    if let Some(g) = v.get("generar") {
        let Some(g) = g.as_object() else { return Err("'voxeles.generar' debe ser un objeto { }".into()) };
        if !matches!(g.get("forma").and_then(Value::as_str), Some("plano" | "colinas")) {
            return Err("'voxeles.generar.forma' debe ser plano o colinas".into());
        }
        let alto = entero(v["tamano"].get(1)).unwrap_or(16);
        for (campo, min, max) in [("semilla", 0, 2147483647), ("altura", 0, alto), ("variacion", 0, 64), ("escala", 4, 256)] {
            if g.contains_key(campo) && !entero(g.get(campo)).is_some_and(|n| n >= min && n <= max) {
                return Err(format!("'voxeles.generar.{campo}' debe estar entre {min} y {max}"));
            }
        }
        for (i, c) in g.get("capas").and_then(Value::as_array).into_iter().flatten().enumerate() {
            let m = c.get("material").cloned().unwrap_or(Value::Null);
            if !existe(&m) {
                return Err(format!("la capa {} de 'voxeles' usa el material {}, que no está en 'materiales'", i + 1, texto(&m)));
            }
        }
    }
    for m in v.get("colocables").and_then(Value::as_array).into_iter().flatten() {
        if !existe(m) {
            return Err(format!("'voxeles.colocables' usa el material {}, que no está en 'materiales'", texto(m)));
        }
    }
    Ok(())
}

fn texto(v: &Value) -> String {
    match v {
        Value::Number(n) if n.as_f64().is_some_and(|x| x.fract() == 0.0) => (n.as_f64().unwrap() as i64).to_string(),
        Value::String(s) => s.clone(),
        otro => otro.to_string(),
    }
}

/// Mezcla de enteros de 32 bits (la misma en Godot).
pub fn azar(i: i64, j: i64, semilla: u32) -> u32 {
    let mut h = semilla ^ 0x9E37_79B9;
    h = (h ^ i as u32).wrapping_mul(0x85EB_CA6B);
    h ^= h >> 13;
    h = (h ^ j as u32).wrapping_mul(0xC2B2_AE35);
    h ^= h >> 16;
    h = h.wrapping_mul(0x27D4_EB2F);
    h ^= h >> 15;
    h
}

fn valor(i: i64, j: i64, semilla: u32) -> f64 {
    azar(i, j, semilla) as f64 / 4294967295.0 * 2.0 - 1.0
}

fn suave(t: f64) -> f64 {
    t * t * (3.0 - 2.0 * t)
}

/// Ruido de valores suave en (x, z), de -1 a 1.
pub fn ruido(x: f64, z: f64, semilla: u32) -> f64 {
    let (i, j) = (x.floor(), z.floor());
    let (tx, tz) = (suave(x - i), suave(z - j));
    let (i, j) = (i as i64, j as i64);
    let a = valor(i, j, semilla) + (valor(i + 1, j, semilla) - valor(i, j, semilla)) * tx;
    let b = valor(i, j + 1, semilla) + (valor(i + 1, j + 1, semilla) - valor(i, j + 1, semilla)) * tx;
    a + (b - a) * tz
}

impl Voxeles {
    /// Del .seed ya revisado; None si no tiene `voxeles`.
    pub fn desde(d: &Map<String, Value>) -> Option<Voxeles> {
        let v = d.get("voxeles")?.as_object()?;
        let t = v["tamano"].as_array()?;
        let tam = [entero(t.first())?, entero(t.get(1))?, entero(t.get(2))?];
        let vacio = Map::new();
        let g = v.get("generar").and_then(Value::as_object).unwrap_or(&vacio);
        let num = |k: &str, d: i64| entero(g.get(k)).unwrap_or(d);
        let altura = if v.contains_key("generar") { num("altura", tam[1] / 2) } else { 0 };
        let origen = match v.get("origen").and_then(Value::as_array) {
            Some(o) => [entero(o.first())?, entero(o.get(1))?, entero(o.get(2))?],
            None => [-tam[0] / 2, -altura, -tam[2] / 2],
        };
        let mut materiales = BTreeMap::new();
        for (k, m) in v.get("materiales").and_then(Value::as_object).into_iter().flatten() {
            materiales.insert(
                k.parse::<u8>().ok()?,
                Material {
                    nombre: m["nombre"].as_str().unwrap_or("").to_string(),
                    color: m["color"].as_str().unwrap_or("#ffffff").to_string(),
                    duro: m.get("duro").and_then(Value::as_bool).unwrap_or(false),
                },
            );
        }
        let mut capas: Vec<(u8, Option<i64>)> = g
            .get("capas")
            .and_then(Value::as_array)
            .into_iter()
            .flatten()
            .map(|c| (entero(c.get("material")).unwrap_or(1) as u8, entero(c.get("grosor"))))
            .collect();
        if capas.is_empty() {
            if let Some(m) = materiales.keys().next() {
                capas.push((*m, None));
            }
        }
        let colocables = match v.get("colocables").and_then(Value::as_array) {
            Some(l) => l.iter().filter_map(|x| entero(Some(x))).map(|x| x as u8).collect(),
            None => materiales.iter().filter(|(_, m)| !m.duro).map(|(k, _)| *k).collect(),
        };
        Some(Voxeles {
            tam,
            origen,
            materiales,
            editable: v.get("editable").and_then(Value::as_bool).unwrap_or(true),
            colocables,
            forma_colinas: g.get("forma").and_then(Value::as_str) == Some("colinas"),
            semilla: num("semilla", 0) as u32,
            altura,
            variacion: num("variacion", 0) as f64,
            escala: num("escala", 24) as f64,
            capas,
            alturas: HashMap::new(),
            cambios: BTreeMap::new(),
        })
    }

    pub fn dentro(&self, x: i64, y: i64, z: i64) -> bool {
        x >= 0 && y >= 0 && z >= 0 && x < self.tam[0] && y < self.tam[1] && z < self.tam[2]
    }

    /// La altura del suelo generado en la columna (x, z): cuántos cubos llenos desde abajo.
    pub fn altura_columna(&mut self, x: i64, z: i64) -> i64 {
        if let Some(h) = self.alturas.get(&(x, z)) {
            return *h;
        }
        let r = if self.forma_colinas { ruido(x as f64 / self.escala, z as f64 / self.escala, self.semilla) } else { 0.0 };
        let h = (self.altura + (self.variacion * r).round() as i64).clamp(0, self.tam[1]);
        self.alturas.insert((x, z), h);
        h
    }

    /// El material que da la generación (0 = aire).
    pub fn generado(&mut self, x: i64, y: i64, z: i64) -> u8 {
        if !self.dentro(x, y, z) {
            return 0;
        }
        let h = self.altura_columna(x, z);
        if y >= h {
            return 0;
        }
        let hondo = h - 1 - y;
        let mut acumulado = 0;
        for (m, grosor) in &self.capas {
            match grosor {
                Some(g) => {
                    acumulado += g;
                    if hondo < acumulado {
                        return *m;
                    }
                }
                None => return *m,
            }
        }
        0
    }

    /// El material de un cubo ahora (con los cambios).
    pub fn material(&mut self, x: i64, y: i64, z: i64) -> u8 {
        match self.cambios.get(&(x, y, z)) {
            Some(m) => *m,
            None => self.generado(x, y, z),
        }
    }

    /// Cambia un cubo (si lo deja como lo generó, se olvida el cambio).
    pub fn poner(&mut self, x: i64, y: i64, z: i64, m: u8) {
        if !self.dentro(x, y, z) {
            return;
        }
        if self.generado(x, y, z) == m {
            self.cambios.remove(&(x, y, z));
        } else {
            self.cambios.insert((x, y, z), m);
        }
    }

    /// El cubo que contiene el punto del mundo.
    pub fn celda(&self, p: V3) -> (i64, i64, i64) {
        ((p.x.floor() as i64) - self.origen[0], (p.y.floor() as i64) - self.origen[1], (p.z.floor() as i64) - self.origen[2])
    }

    /// El centro de un cubo en el mundo.
    pub fn centro(&self, x: i64, y: i64, z: i64) -> V3 {
        V3::new((x + self.origen[0]) as f64 + 0.5, (y + self.origen[1]) as f64 + 0.5, (z + self.origen[2]) as f64 + 0.5)
    }

    /// Cajas de choque de los cubos llenos alrededor de un cilindro (pies en `p`), para el movimiento.
    pub fn cajas_cerca(&mut self, p: V3, radio: f64, alto: f64) -> Vec<Bloque> {
        let (x0, y0, z0) = self.celda(V3::new(p.x - radio - 1.0, p.y - 2.0, p.z - radio - 1.0));
        let (x1, y1, z1) = self.celda(V3::new(p.x + radio + 1.0, p.y + alto + 1.0, p.z + radio + 1.0));
        let mut cajas = vec![];
        for y in y0.max(0)..=y1.min(self.tam[1] - 1) {
            for z in z0.max(0)..=z1.min(self.tam[2] - 1) {
                for x in x0.max(0)..=x1.min(self.tam[0] - 1) {
                    if self.material(x, y, z) != 0 {
                        cajas.push(Bloque::nuevo(self.centro(x, y, z), V3::new(1.0, 1.0, 1.0), 0.0));
                    }
                }
            }
        }
        cajas
    }
}

#[cfg(test)]
mod pruebas {
    use super::*;
    use serde_json::json;

    /// Los casos de especificacion/casos_voxeles.json (los mismos en semilla/pruebas/prueba_voxeles.gd).
    #[test]
    fn casos_compartidos_con_godot() {
        let ruta = concat!(env!("CARGO_MANIFEST_DIR"), "/../../especificacion/casos_voxeles.json");
        let mut casos: Value = serde_json::from_str(&std::fs::read_to_string(ruta).unwrap()).unwrap();
        let generar = std::env::var("GENERAR_CASOS_VOXELES").is_ok();
        for c in casos["validar"].as_array().unwrap() {
            let dio = validar(c["mundo"].as_object().unwrap()).err().unwrap_or_default();
            assert_eq!(dio, c["error"].as_str().unwrap(), "caso «{}»", c["nombre"]);
        }
        for c in casos["generar"].as_array_mut().unwrap() {
            let mut v = Voxeles::desde(c["mundo"].as_object().unwrap()).unwrap();
            let alturas: Vec<i64> = c["columnas"].as_array().unwrap().iter()
                .map(|p| v.altura_columna(p[0].as_i64().unwrap(), p[1].as_i64().unwrap())).collect();
            let mats: Vec<u8> = c["cubos"].as_array().unwrap().iter()
                .map(|p| v.material(p[0].as_i64().unwrap(), p[1].as_i64().unwrap(), p[2].as_i64().unwrap())).collect();
            if generar {
                c["alturas"] = json!(alturas);
                c["materiales"] = json!(mats);
                c["origen"] = json!(v.origen);
                continue;
            }
            assert_eq!(json!(alturas), c["alturas"], "alturas de «{}»", c["nombre"]);
            assert_eq!(json!(mats), c["materiales"], "materiales de «{}»", c["nombre"]);
            assert_eq!(json!(v.origen), c["origen"], "origen de «{}»", c["nombre"]);
            for (k, h) in c["esperado_alturas"].as_object().into_iter().flatten() {
                // lo que se sabe de antemano: "min" y "max" de las alturas
                let lim = h.as_i64().unwrap();
                assert!(if k == "min" { alturas.iter().all(|a| *a >= lim) } else { alturas.iter().all(|a| *a <= lim) }, "{k} de «{}»", c["nombre"]);
            }
        }
        for c in casos["azar"].as_array_mut().unwrap() {
            let h = azar(c["i"].as_i64().unwrap(), c["j"].as_i64().unwrap(), c["semilla"].as_u64().unwrap() as u32);
            if generar {
                c["resultado"] = json!(h);
            } else {
                assert_eq!(json!(h), c["resultado"]);
            }
        }
        if generar {
            std::fs::write(ruta, serde_json::to_string_pretty(&casos).unwrap() + "\n").unwrap();
        }
    }

    #[test]
    fn cambios_y_cajas() {
        let d = json!({"voxeles": {"tamano": [16, 16, 16], "materiales": {"1": {"nombre": "Piedra", "color": "#888888"}},
            "generar": {"forma": "plano", "altura": 4}}});
        let mut v = Voxeles::desde(d.as_object().unwrap()).unwrap();
        assert_eq!(v.origen, [-8, -4, -8]);
        assert_eq!((v.material(0, 3, 0), v.material(0, 4, 0)), (1, 0));
        v.poner(0, 3, 0, 0);
        v.poner(0, 4, 0, 1);
        assert_eq!((v.material(0, 3, 0), v.material(0, 4, 0), v.cambios.len()), (0, 1, 2));
        v.poner(0, 3, 0, 1);
        assert_eq!(v.cambios.len(), 1, "volver a lo generado olvida el cambio");
        assert_eq!(v.celda(V3::new(-7.5, -0.5, -7.5)), (0, 3, 0));
        let cajas = v.cajas_cerca(V3::new(0.0, 0.0, 0.0), 0.4, 1.8);
        assert!(!cajas.is_empty());
    }
}
