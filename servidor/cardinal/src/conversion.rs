//! Conversión de personajes entre mundos (S28, especificacion/mundo.md, «La conversión»): cada mundo dice, en la
//! sección `conversion` de su `.seed`, cómo cuenta aquí lo que trae un personaje de otros mundos:
//! - `nivel`: una fórmula con `nivel` (el universal) que da el nivel con que cuenta en este mundo (sus estadísticas);
//! - `objetos`: equivalencias `{"objeto de otro mundo": "objeto de este mundo"}` (aquí funciona como ese);
//! - `avatares`: si se ven los avatares propios (VRM) de los jugadores (por defecto sí).
//!   El personaje no cambia: el nivel universal, la experiencia y el inventario siguen igual; solo se ve y se usa
//!   distinto en este mundo. Igual que `semilla/core/conversion.gd`: casos en `especificacion/casos_conversion.json`.

use crate::formula::{self, Formula};
use serde_json::{Map, Value};
use std::collections::HashMap;

pub const MAX_OBJETOS: usize = 100;
pub const MAX_NIVEL: i64 = 1000;
const PARTES: [&str; 3] = ["avatares", "nivel", "objetos"];

#[derive(Debug, Clone)]
pub struct Conversion {
    nivel: Option<Formula>,
    pub objetos: Vec<(String, String)>,
    pub avatares: bool,
}

impl Default for Conversion {
    fn default() -> Self {
        Conversion { nivel: None, objetos: vec![], avatares: true }
    }
}

fn nombre_valido(s: &str) -> bool {
    let mut c = s.chars();
    matches!(c.next(), Some('a'..='z' | '_')) && s.len() <= 30 && c.all(|x| matches!(x, 'a'..='z' | '0'..='9' | '_'))
}

/// Lee y revisa la sección. `catalogo`: los objetos de este mundo (base + propios), sin las equivalencias.
pub fn leer(d: &Map<String, Value>, catalogo: &Map<String, Value>) -> Result<Conversion, String> {
    let mut c = Conversion::default();
    let Some(v) = d.get("conversion") else { return Ok(c) };
    let Some(v) = v.as_object() else { return Err("conversion: debe ser un objeto { }".into()) };
    let mut claves: Vec<&String> = v.keys().collect();
    claves.sort();
    for k in &claves {
        if !PARTES.contains(&k.as_str()) {
            return Err(format!("conversion: tiene una parte desconocida '{k}' (hay: {})", PARTES.join(", ")));
        }
    }
    if let Some(a) = v.get("avatares") {
        c.avatares = a.as_bool().ok_or("conversion: 'avatares' debe ser true o false")?;
    }
    if let Some(n) = v.get("nivel") {
        let f = formula::compilar(n).map_err(|e| format!("conversion: 'nivel': {e}"))?;
        if let Some(otra) = f.variables.iter().find(|x| *x != "nivel") {
            return Err(format!("conversion: 'nivel' solo puede usar la variable 'nivel' (usa '{otra}')"));
        }
        c.nivel = Some(f);
    }
    if let Some(o) = v.get("objetos") {
        let o = o.as_object().ok_or("conversion: 'objetos' debe ser un objeto { \"de otro mundo\": \"de este mundo\" }")?;
        if o.len() > MAX_OBJETOS {
            return Err(format!("conversion: 'objetos' tiene más de {MAX_OBJETOS} equivalencias"));
        }
        let mut ajenos: Vec<&String> = o.keys().collect();
        ajenos.sort();
        for ajeno in ajenos {
            if !nombre_valido(ajeno) {
                return Err(format!("conversion: el objeto '{ajeno}' no tiene un nombre válido (minúsculas, números y _)"));
            }
            if catalogo.contains_key(ajeno) {
                return Err(format!("conversion: el objeto '{ajeno}' ya existe en este mundo (no hace falta convertirlo)"));
            }
            let local = o[ajeno].as_str().unwrap_or("");
            if !catalogo.contains_key(local) {
                return Err(format!("conversion: '{ajeno}' se convierte en '{local}', que no es un objeto de este mundo"));
            }
            c.objetos.push((ajeno.clone(), local.to_string()));
        }
    }
    Ok(c)
}

impl Conversion {
    /// El nivel con que cuenta en este mundo un personaje de nivel universal `n` (de 1 a 1000).
    pub fn nivel(&self, n: i64) -> i64 {
        let Some(f) = &self.nivel else { return n };
        let v = formula::evaluar(&f.arbol, &HashMap::from([("nivel".to_string(), n as f64)]));
        if v.is_finite() { (v.round() as i64).clamp(1, MAX_NIVEL) } else { n }
    }

    /// Las equivalencias entran al catálogo: un objeto de otro mundo funciona aquí como su equivalente
    /// (`equivale_a` dice cuál).
    pub fn ampliar(&self, catalogo: &mut Map<String, Value>) {
        for (ajeno, local) in &self.objetos {
            if let Some(Value::Object(def)) = catalogo.get(local).cloned() {
                let mut def = def;
                def.insert("equivale_a".into(), Value::String(local.clone()));
                catalogo.insert(ajeno.clone(), Value::Object(def));
            }
        }
    }
}

#[cfg(test)]
mod pruebas {
    use super::*;
    use serde_json::json;

    #[test]
    fn casos_compartidos() {
        let ruta = concat!(env!("CARGO_MANIFEST_DIR"), "/../../especificacion/casos_conversion.json");
        let mut casos: Value = serde_json::from_str(&std::fs::read_to_string(ruta).unwrap()).unwrap();
        let generar = std::env::var("GENERAR_CASOS_CONVERSION").is_ok();
        for c in casos["casos"].as_array_mut().unwrap() {
            let d = c["mundo"].as_object().unwrap().clone();
            let mut catalogo = crate::mundo::catalogo_base();
            if let Some(Value::Object(p)) = d.get("objetos") {
                for (k, v) in p {
                    let mut base = catalogo.get(k).and_then(Value::as_object).cloned().unwrap_or_default();
                    for (a, b) in v.as_object().unwrap() {
                        base.insert(a.clone(), b.clone());
                    }
                    catalogo.insert(k.clone(), Value::Object(base));
                }
            }
            let obtenido = match leer(&d, &catalogo) {
                Err(e) => json!({"error": e}),
                Ok(conv) => {
                    let niveles: Map<String, Value> = [1, 5, 10, 30, 200].iter().map(|n| (n.to_string(), json!(conv.nivel(*n)))).collect();
                    let antes = catalogo.clone();
                    conv.ampliar(&mut catalogo);
                    let agregados: Map<String, Value> = catalogo.into_iter().filter(|(k, _)| !antes.contains_key(k)).collect();
                    json!({"error": "", "niveles": niveles, "agregados": agregados, "avatares": conv.avatares})
                }
            };
            if generar {
                c["esperado"] = obtenido;
            } else {
                assert_eq!(obtenido, c["esperado"], "caso '{}'", c["nombre"]);
            }
        }
        if generar {
            std::fs::write(ruta, serde_json::to_string_pretty(&casos).unwrap() + "\n").unwrap();
        }
    }
}
