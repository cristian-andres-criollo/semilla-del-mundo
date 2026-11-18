//! Un mundo `.seed` (especificacion/mundo.md) visto por el servidor: sus datos,
//! sus reglas, su catálogo de objetos y sus bloques sólidos.

use crate::fisica::{Bloque, V3};
use crate::reglas::Reglas;
use serde_json::{Map, Value, json};
use std::path::Path;

pub struct Mundo {
    /// El id del mundo: el nombre de su archivo sin `.seed`.
    pub id: String,
    pub datos: Map<String, Value>,
    pub reglas: Reglas,
    pub catalogo: Map<String, Value>,
    pub bloques: Vec<Bloque>,
}

/// Los objetos que todos los mundos entienden (`semilla/core/objetos.gd`).
pub fn catalogo_base() -> Map<String, Value> {
    json!({
        "pocion": {"nombre": "Poción", "tipo": "consumible", "cura": 40, "color": "#e04a6a"},
        "pocion_grande": {"nombre": "Poción grande", "tipo": "consumible", "cura": 120, "color": "#b02a8a"},
        "espada_madera": {"nombre": "Espada de madera", "tipo": "arma", "ataque": 3, "color": "#a07850"},
        "espada_hierro": {"nombre": "Espada de hierro", "tipo": "arma", "ataque": 7, "color": "#b8c0c8"},
        "armadura_cuero": {"nombre": "Armadura de cuero", "tipo": "armadura", "defensa": 3, "color": "#8a5a3a"},
        "armadura_hierro": {"nombre": "Armadura de hierro", "tipo": "armadura", "defensa": 6, "color": "#9aa4b0"},
    })
    .as_object()
    .unwrap()
    .clone()
}

pub fn v3(v: Option<&Value>, defecto: V3) -> V3 {
    match v.and_then(Value::as_array) {
        Some(a) if a.len() == 3 && a.iter().all(Value::is_number) => {
            V3::new(a[0].as_f64().unwrap(), a[1].as_f64().unwrap(), a[2].as_f64().unwrap())
        }
        _ => defecto,
    }
}

pub fn num(v: Option<&Value>, defecto: f64) -> f64 {
    v.and_then(Value::as_f64).unwrap_or(defecto)
}

impl Mundo {
    /// Lee y revisa un mundo. Error: el motivo, para mostrarlo al dueño.
    pub fn cargar(ruta: &Path) -> Result<Mundo, String> {
        let texto = std::fs::read_to_string(ruta).map_err(|e| format!("no se pudo leer {} ({e})", ruta.display()))?;
        let datos = match serde_json::from_str::<Value>(&texto) {
            Ok(Value::Object(m)) => m,
            Ok(_) => return Err("el mundo debe ser un objeto JSON { }".into()),
            Err(e) => return Err(format!("el mundo no es JSON válido ({e})")),
        };
        let id = ruta.file_stem().and_then(|s| s.to_str()).unwrap_or("mundo").to_string();
        Self::desde_datos(id, datos)
    }

    pub fn desde_datos(id: String, datos: Map<String, Value>) -> Result<Mundo, String> {
        if datos.get("formato").and_then(Value::as_str) != Some("semilla-mundo") {
            return Err("no es un mundo de la Semilla (\"formato\": \"semilla-mundo\")".into());
        }
        let version = num(datos.get("version"), 0.0) as i64;
        if !(1..=2).contains(&version) {
            return Err(format!("versión {version} desconocida (este servidor entiende la 1 y la 2)"));
        }
        if version == 1 && datos.contains_key("reglas") {
            return Err("un mundo con \"reglas\" debe ser versión 2".into());
        }
        let Some(Value::Array(lista)) = datos.get("bloques") else {
            return Err("falta la lista de \"bloques\"".into());
        };
        if lista.len() > 5000 {
            return Err("demasiados bloques (máximo 5000)".into());
        }
        let reglas = Reglas::desde_mundo(&datos)?;
        let mut catalogo = catalogo_base();
        if let Some(Value::Object(propios)) = datos.get("objetos") {
            for (id, def) in propios {
                let Value::Object(def) = def else {
                    return Err(format!("el objeto '{id}' debe ser un objeto {{ }}"));
                };
                let mut base = catalogo.get(id).and_then(Value::as_object).cloned().unwrap_or_default();
                for (k, v) in def {
                    base.insert(k.clone(), v.clone());
                }
                catalogo.insert(id.clone(), Value::Object(base));
            }
        }
        for (id, def) in &catalogo {
            let tipo = def.get("tipo").and_then(Value::as_str).unwrap_or("");
            if tipo != "consumible" && !reglas.ranuras.iter().any(|r| r == tipo) {
                return Err(format!("el objeto '{id}' necesita 'tipo': consumible o una de {}", reglas.ranuras.join(", ")));
            }
        }
        let tipos = datos.get("tipos_enemigo").and_then(Value::as_object).cloned().unwrap_or_default();
        for e in datos.get("enemigos").and_then(Value::as_array).into_iter().flatten() {
            let tipo = e.get("tipo").and_then(Value::as_str).unwrap_or("");
            if !tipos.contains_key(tipo) {
                return Err(format!("el enemigo de tipo '{tipo}' no está en \"tipos_enemigo\""));
            }
        }
        let mut bloques = vec![];
        for b in lista {
            bloques.push(Bloque::nuevo(
                v3(b.get("pos"), V3::ZERO),
                v3(b.get("tam"), V3::new(1.0, 1.0, 1.0)),
                num(b.get("giro"), 0.0).to_radians(),
            ));
        }
        Ok(Mundo { id, datos, reglas, catalogo, bloques })
    }

    pub fn nombre(&self) -> String {
        self.datos.get("nombre").and_then(Value::as_str).unwrap_or("Mundo sin nombre").to_string()
    }

    pub fn limite_caida(&self) -> f64 {
        num(self.datos.get("limite_caida"), -20.0)
    }

    pub fn punto_aparicion(&self) -> V3 {
        let aparicion = self.datos.get("aparicion");
        let centro = v3(aparicion.and_then(|a| a.get("centro")), V3::new(0.0, 1.0, 0.0));
        let radio = num(aparicion.and_then(|a| a.get("radio")), 3.0).abs();
        if radio == 0.0 {
            return centro;
        }
        use rand::Rng;
        let mut r = rand::thread_rng();
        centro + V3::new(r.gen_range(-radio..=radio), 0.0, r.gen_range(-radio..=radio))
    }

    pub fn tipos_enemigo(&self) -> Map<String, Value> {
        self.datos.get("tipos_enemigo").and_then(Value::as_object).cloned().unwrap_or_default()
    }

    pub fn lista(&self, clave: &str) -> Vec<Value> {
        self.datos.get(clave).and_then(Value::as_array).cloned().unwrap_or_default()
    }

    pub fn nombre_objeto(&self, id: &str) -> String {
        self.catalogo.get(id).and_then(|o| o.get("nombre")).and_then(Value::as_str).unwrap_or(id).to_string()
    }

    /// Lo que todavía no hace este servidor (para avisar al dueño al arrancar).
    pub fn sin_soporte(&self) -> Vec<&'static str> {
        let mut faltan = vec![];
        let tiene = |clave: &str| match self.datos.get(clave) {
            Some(Value::Array(a)) => !a.is_empty(),
            Some(Value::Object(o)) => !o.is_empty(),
            _ => false,
        };
        if tiene("npcs") || tiene("misiones") {
            faltan.push("NPC y misiones");
        }
        if tiene("eventos") {
            faltan.push("eventos");
        }
        if tiene("recursos") {
            faltan.push("contenido propio (modelos, texturas y sonidos)");
        }
        faltan
    }
}
