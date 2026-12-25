//! Un mundo `.seed` (especificacion/mundo.md) visto por el servidor: sus datos,
//! sus reglas, su catálogo de objetos y sus bloques sólidos.

use crate::eventos::{self, Eventos};
use crate::fisica::{Bloque, Terreno, V3};
use crate::recursos::{self, Recurso};
use crate::reglas::Reglas;
use crate::tipo_juego::{self, TipoJuego, Zona};
use serde_json::{Map, Value, json};
use std::path::Path;

pub struct Mundo {
    /// El id del mundo: el nombre de su archivo sin `.seed`.
    pub id: String,
    pub datos: Map<String, Value>,
    pub reglas: Reglas,
    pub catalogo: Map<String, Value>,
    /// Cómo cuenta aquí lo que trae un personaje de otros mundos (conversion.rs).
    pub conversion: crate::conversion::Conversion,
    pub bloques: Vec<Bloque>,
    /// El terreno esculpido (si el mundo tiene).
    pub terreno: Option<Terreno>,
    /// Los cubos (si el mundo es de cubos; especificacion/voxeles.md).
    pub voxeles: Option<crate::voxeles::Voxeles>,
    /// "id" de bloque -> índice en `bloques` (los eventos los ocultan, muestran o mueven).
    pub ids_bloques: Vec<(String, usize)>,
    pub eventos: Eventos,
    /// Contenido propio ya leído y revisado (vacío hasta `cargar`).
    pub recursos: Vec<(String, Recurso)>,
    /// Tipo de juego (vista, mapa, modo, física) y zonas con mecánica (agua, lava...).
    pub tipo: TipoJuego,
    pub zonas: Vec<Zona>,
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
        let mut mundo = Self::desde_datos(id, datos)?;
        mundo.recursos = recursos::leer_del_mundo(ruta, &mundo.datos)?;
        mundo.colocar_modelos();
        Ok(mundo)
    }

    /// Los modelos "solido" chocan: una caja del tamaño del modelo (como core/mundo.gd).
    fn colocar_modelos(&mut self) {
        let modelos = self.lista("modelos");
        let mut solidos = 0;
        for m in &modelos {
            if !m.get("solido").and_then(Value::as_bool).unwrap_or(false) {
                continue;
            }
            let recurso = m.get("recurso").and_then(Value::as_str).unwrap_or("");
            let Some(r) = self.recursos.iter().find(|(n, _)| n == recurso).map(|(_, r)| r) else { continue };
            // "piezas": una caja por cada malla del modelo (se ajusta a su forma); si no, una sola.
            let cajas: Vec<(V3, V3)> = if m.get("colision").and_then(Value::as_str) == Some("piezas") && !r.piezas.is_empty() {
                r.piezas.clone()
            } else {
                r.caja.into_iter().collect()
            };
            let escala = match m.get("escala") {
                Some(Value::Array(_)) => v3(m.get("escala"), V3::new(1.0, 1.0, 1.0)),
                Some(e) => { let k = e.as_f64().unwrap_or(1.0); V3::new(k, k, k) }
                None => V3::new(1.0, 1.0, 1.0),
            };
            let giro = num(m.get("giro"), 0.0).to_radians();
            let (seno, coseno) = giro.sin_cos();
            let pos = v3(m.get("pos"), V3::ZERO);
            let mut puestas = 0;
            for (min, max) in cajas {
                let (min, max) = (V3::new(min.x * escala.x, min.y * escala.y, min.z * escala.z), V3::new(max.x * escala.x, max.y * escala.y, max.z * escala.z));
                let tam = V3::new((max.x - min.x).abs(), (max.y - min.y).abs(), (max.z - min.z).abs());
                if (tam.x * tam.x + tam.y * tam.y + tam.z * tam.z).sqrt() <= 0.01 {
                    continue;
                }
                let medio = (min + max) * 0.5;
                let centro = pos + V3::new(medio.x * coseno + medio.z * seno, medio.y, -medio.x * seno + medio.z * coseno);
                self.bloques.push(Bloque::nuevo(centro, tam, giro));
                puestas += 1;
            }
            if puestas > 0 {
                solidos += 1;
            }
        }
        if !self.recursos.is_empty() {
            let total: usize = self.recursos.iter().map(|(_, r)| r.bytes.len()).sum();
            println!("[Recursos] {} recursos del mundo listos para repartir ({:.1} MB).", self.recursos.len(), total as f64 / 1048576.0);
        }
        if !modelos.is_empty() {
            println!("[Mundo] {} modelos colocados ({solidos} sólidos).", modelos.len());
        }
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
        tipo_juego::validar(&datos)?;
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
        let conversion = crate::conversion::leer(&datos, &catalogo)?;
        conversion.ampliar(&mut catalogo);
        validar_misiones(&datos, &catalogo)?;
        crate::entidades::validar(&datos, &catalogo)?;
        crate::partida::validar(&datos)?;
        crate::voxeles::validar(&datos)?;
        recursos::validar_declaracion(&datos)?;
        let estadisticas: Vec<String> = reglas.estadisticas.iter().map(|e| e.id.clone()).collect();
        let eventos = eventos::compilar(&datos, &catalogo, &estadisticas)?;
        let mut bloques = vec![];
        let mut ids_bloques = vec![];
        for b in lista {
            // Los volúmenes (agua, viento...) se atraviesan: son zonas, no bloques que chocan.
            if !tipo_juego::es_solido(b) {
                continue;
            }
            if let Some(id) = b.get("id").and_then(Value::as_str) {
                ids_bloques.push((id.to_string(), bloques.len()));
            }
            bloques.push(Bloque::nuevo(
                v3(b.get("pos"), V3::ZERO),
                v3(b.get("tam"), V3::new(1.0, 1.0, 1.0)),
                num(b.get("giro"), 0.0).to_radians(),
            ));
        }
        let terreno = match datos.get("terreno") {
            Some(t) => Some(Terreno::desde(t)?),
            None => None,
        };
        let (tipo, zonas) = (TipoJuego::leer(&datos), tipo_juego::zonas(&datos));
        let voxeles = crate::voxeles::Voxeles::desde(&datos);
        Ok(Mundo { id, datos, reglas, catalogo, conversion, bloques, terreno, voxeles, ids_bloques, eventos, recursos: vec![], tipo, zonas })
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

    pub fn misiones(&self) -> Map<String, Value> {
        self.datos.get("misiones").and_then(Value::as_object).cloned().unwrap_or_default()
    }

    pub fn npc(&self, id: &str) -> Option<Map<String, Value>> {
        self.lista("npcs").into_iter().filter_map(|n| n.as_object().cloned()).find(|n| n.get("id").and_then(Value::as_str) == Some(id))
    }

    pub fn indice_bloque(&self, id: &str) -> Option<usize> {
        self.ids_bloques.iter().find(|(n, _)| n == id).map(|(_, i)| *i)
    }

    pub fn nombre_objeto(&self, id: &str) -> String {
        self.catalogo.get(id).and_then(|o| o.get("nombre")).and_then(Value::as_str).unwrap_or(id).to_string()
    }

}

fn es_v3(v: Option<&Value>) -> bool {
    matches!(v.and_then(Value::as_array), Some(a) if a.len() == 3 && a.iter().all(Value::is_number))
}

/// "misiones" y "npcs" (como `semilla/cardinal/misiones.gd`).
pub fn validar_misiones(d: &Map<String, Value>, catalogo: &Map<String, Value>) -> Result<(), String> {
    let vacio = Map::new();
    let misiones = match d.get("misiones") {
        None => &vacio,
        Some(Value::Object(m)) => m,
        Some(_) => return Err("'misiones' debe ser un objeto { }".into()),
    };
    let tipos = d.get("tipos_enemigo").and_then(Value::as_object);
    for (id, m) in misiones {
        let Value::Object(m) = m else { return Err(format!("la misión '{id}' debe ser un objeto {{ }}")) };
        let tipo = m.get("tipo").and_then(Value::as_str).unwrap_or("");
        let objetivo = m.get("objetivo").and_then(Value::as_str).unwrap_or("");
        match tipo {
            "derrotar" if !tipos.is_some_and(|t| t.contains_key(objetivo)) => {
                return Err(format!("la misión '{id}' pide derrotar '{objetivo}', que no está en 'tipos_enemigo'"));
            }
            "recolectar" if !catalogo.contains_key(objetivo) => {
                return Err(format!("la misión '{id}' pide el objeto '{objetivo}', que no existe"));
            }
            "derrotar" | "recolectar" => {}
            _ => return Err(format!("la misión '{id}' necesita 'tipo': derrotar o recolectar")),
        }
        if num(m.get("cantidad"), 1.0) < 1.0 {
            return Err(format!("la misión '{id}' necesita una 'cantidad' de al menos 1"));
        }
        let recompensa = match m.get("recompensa") {
            None => &vacio,
            Some(Value::Object(r)) => r,
            Some(_) => return Err(format!("la 'recompensa' de '{id}' debe ser un objeto {{ }}")),
        };
        match recompensa.get("objetos") {
            None => {}
            Some(Value::Object(o)) => {
                if let Some(falta) = o.keys().find(|k| !catalogo.contains_key(*k)) {
                    return Err(format!("la recompensa de '{id}' usa el objeto '{falta}', que no existe"));
                }
            }
            Some(_) => return Err(format!("los 'objetos' de la recompensa de '{id}' deben ser {{ \"pocion\": 2 }}")),
        }
    }
    let npcs = match d.get("npcs") {
        None => vec![],
        Some(Value::Array(a)) => a.clone(),
        Some(_) => return Err("'npcs' debe ser una lista [ ]".into()),
    };
    let mut vistos = vec![];
    for (i, n) in npcs.iter().enumerate() {
        let id = n.get("id").and_then(Value::as_str).unwrap_or("");
        if id.is_empty() || !es_v3(n.get("pos")) {
            return Err(format!("el NPC {i} necesita 'id' y 'pos' como [x, y, z]"));
        }
        if vistos.contains(&id) {
            return Err(format!("hay dos NPC con el id '{id}'"));
        }
        vistos.push(id);
        match n.get("misiones") {
            None => {}
            Some(Value::Array(ofrece)) => {
                for mid in ofrece {
                    let mid = mid.as_str().unwrap_or("");
                    if !misiones.contains_key(mid) {
                        return Err(format!("el NPC '{id}' ofrece la misión '{mid}', que no está en 'misiones'"));
                    }
                }
            }
            Some(_) => return Err(format!("las 'misiones' del NPC '{id}' deben ser una lista [ ]")),
        }
    }
    Ok(())
}
