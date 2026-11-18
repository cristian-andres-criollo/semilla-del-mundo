//! Las reglas de juego de un mundo (especificacion/mundo.md, «Reglas de juego»).
//! Mismas reglas, valores y errores que `semilla/core/reglas.gd`.

use crate::formula::{self, Nodo};
use serde_json::{Map, Value, json};
use std::collections::HashMap;

const MAX_ESTADISTICAS: usize = 12;
const MAX_HABILIDADES: usize = 8;
const MAX_RANURAS: usize = 8;

pub struct Estadistica {
    pub id: String,
    pub nombre: String,
    pub recurso: bool,
    pub regenera: f64,
    pub maximo: f64,
    arbol: Nodo,
}

pub struct Habilidad {
    pub id: String,
    pub nombre: String,
    pub objetivo: String, // "area", "enemigo" o "propio"
    /// La tecla la usa el cliente; el servidor solo comprueba que no se repita.
    #[allow(dead_code)]
    pub tecla: i64,
    pub coste: Vec<(String, i64)>,
    pub espera: f64,
    pub alcance: f64,
    pub nivel_minimo: i64,
    pub color: String,
    pub danio: Option<Nodo>,
    pub restaura: Vec<(String, Nodo)>,
}

pub struct Reglas {
    pub estadisticas: Vec<Estadistica>,
    danio: Nodo,
    exp: Nodo,
    pub alcance_ataque: f64,
    pub espera_ataque: f64,
    pub velocidad: f64,
    pub salto: f64,
    pub ranuras: Vec<String>,
    pub habilidades: Vec<Habilidad>,
}

/// Variables de combate: estadística → valor (ver variables_combate).
pub type Variables = HashMap<String, f64>;

fn predeterminadas() -> Map<String, Value> {
    json!({
        "estadisticas": {
            "vida": {"nombre": "Vida", "base": 100, "por_nivel": 10},
            "ataque": {"nombre": "Ataque", "base": 10, "por_nivel": 2},
            "defensa": {"nombre": "Defensa", "base": 2, "por_nivel": 1},
        },
        "formulas": {
            "danio": "max(1, atacante.ataque - objetivo.defensa + aleatorio(-1, 2))",
            "experiencia_para_subir": "20 * nivel",
        },
        "ataque_basico": {"alcance": 2.2, "espera": 0.5},
        "movimiento": {"velocidad": 6.0, "salto": 5.0},
        "ranuras": ["arma", "armadura"],
        "habilidades": {},
    })
    .as_object()
    .unwrap()
    .clone()
}

/// `^[a-z_][a-z0-9_]{0,19}$`
pub fn id_valido(s: &str) -> bool {
    let b = s.as_bytes();
    !b.is_empty()
        && b.len() <= 20
        && (b[0].is_ascii_lowercase() || b[0] == b'_')
        && b.iter().all(|c| c.is_ascii_lowercase() || c.is_ascii_digit() || *c == b'_')
}

fn numero(v: Option<&Value>) -> Option<f64> {
    v.and_then(Value::as_f64)
}

/// Como str(float(x)) de Godot para escribir la fórmula de base y crecimiento.
fn texto_numero(v: Option<&Value>) -> String {
    match numero(v) {
        Some(x) => format!("{x:?}"),
        None => "0".into(),
    }
}

fn capitalizar(id: &str) -> String {
    id.split('_')
        .filter(|p| !p.is_empty())
        .map(|p| {
            let mut c = p.chars();
            c.next().map(|f| f.to_uppercase().collect::<String>() + c.as_str()).unwrap_or_default()
        })
        .collect::<Vec<_>>()
        .join(" ")
}

fn izquierda(s: &str, n: usize) -> String {
    s.chars().take(n).collect()
}

impl Reglas {
    /// Las reglas de un mundo (el .seed completo). Error: el problema explicado.
    pub fn desde_mundo(datos: &Map<String, Value>) -> Result<Reglas, String> {
        let propias = match datos.get("reglas") {
            None => Map::new(),
            Some(Value::Object(m)) => m.clone(),
            Some(_) => return Err("'reglas' debe ser un objeto { }".into()),
        };
        let mut def = predeterminadas();
        // Mundos v1: "jugador" con base y "por_nivel" de vida, ataque y defensa.
        if let Some(Value::Object(jugador)) = datos.get("jugador") {
            if !propias.contains_key("estadisticas") {
                let crecimiento = jugador.get("por_nivel").and_then(Value::as_object);
                let stats = def["estadisticas"].as_object_mut().unwrap();
                for id in ["vida", "ataque", "defensa"] {
                    let e = stats[id].as_object_mut().unwrap();
                    if let Some(v) = jugador.get(id) {
                        e.insert("base".into(), v.clone());
                    }
                    if let Some(v) = crecimiento.and_then(|c| c.get(id)) {
                        e.insert("por_nivel".into(), v.clone());
                    }
                }
            }
        }
        let base = predeterminadas();
        for (clave, valor) in &propias {
            let Some(original) = base.get(clave) else {
                let claves: Vec<&str> = base.keys().map(String::as_str).collect();
                return Err(format!("'reglas' no conoce '{clave}' (sí: {})", claves.join(", ")));
            };
            match (valor, original) {
                (Value::Object(nuevo), Value::Object(_)) if clave != "estadisticas" && clave != "habilidades" => {
                    let destino = def[clave].as_object_mut().unwrap();
                    for (k, v) in nuevo {
                        destino.insert(k.clone(), v.clone());
                    }
                }
                _ => {
                    def.insert(clave.clone(), valor.clone());
                }
            }
        }
        Self::compilar(&def)
    }

    fn compilar(def: &Map<String, Value>) -> Result<Reglas, String> {
        // Estadísticas.
        let stats = match def.get("estadisticas") {
            Some(Value::Object(m)) if !m.is_empty() => m,
            _ => return Err("'reglas.estadisticas' debe ser un objeto con al menos 'vida'".into()),
        };
        if !stats.contains_key("vida") {
            return Err("'reglas.estadisticas' necesita 'vida' (sin vida no hay combate)".into());
        }
        if stats.len() > MAX_ESTADISTICAS {
            return Err(format!("demasiadas estadísticas ({}, máximo {MAX_ESTADISTICAS})", stats.len()));
        }
        let mut estadisticas = vec![];
        for (id, e) in stats {
            if !id_valido(id) {
                return Err(format!("la estadística '{id}' debe usar minúsculas, números o _ (máximo 20)"));
            }
            let Value::Object(e) = e else {
                return Err(format!("la estadística '{id}' debe ser un objeto {{ }}"));
            };
            let texto = e.get("formula").cloned().unwrap_or_else(|| {
                Value::String(format!("{} + (nivel - 1) * {}", texto_numero(e.get("base")), texto_numero(e.get("por_nivel"))))
            });
            let f = formula::compilar(&texto).map_err(|m| format!("estadística '{id}': {m}"))?;
            if let Some(v) = f.variables.iter().find(|v| *v != "nivel") {
                return Err(format!("estadística '{id}': solo puede usar 'nivel' (usa '{v}')"));
            }
            estadisticas.push(Estadistica {
                id: id.clone(),
                nombre: izquierda(e.get("nombre").and_then(Value::as_str).map(String::from).unwrap_or_else(|| capitalizar(id)).as_str(), 24),
                recurso: id == "vida" || e.get("recurso").and_then(Value::as_bool).unwrap_or(false),
                regenera: numero(e.get("regenera")).unwrap_or(0.0).max(0.0),
                maximo: numero(e.get("maximo")).unwrap_or(1.0e6),
                arbol: f.arbol,
            });
        }
        let mut permitidas = vec!["atacante.nivel".to_string(), "objetivo.nivel".to_string()];
        for e in &estadisticas {
            for quien in ["atacante.", "objetivo."] {
                permitidas.push(format!("{quien}{}", e.id));
                if e.recurso {
                    permitidas.push(format!("{quien}{}_actual", e.id));
                }
            }
        }

        // Fórmulas de combate y de experiencia.
        let Some(Value::Object(formulas)) = def.get("formulas") else {
            return Err("'reglas.formulas' debe ser un objeto { }".into());
        };
        if let Some(clave) = formulas.keys().find(|k| *k != "danio" && *k != "experiencia_para_subir") {
            return Err(format!("'reglas.formulas' no conoce '{clave}' (sí: danio, experiencia_para_subir)"));
        }
        let danio = compilar_con(formulas.get("danio"), &permitidas, "fórmula 'danio'")?;
        let exp = compilar_con(formulas.get("experiencia_para_subir"), &["nivel".to_string()], "fórmula 'experiencia_para_subir'")?;

        // Ataque básico y movimiento.
        for clave in ["ataque_basico", "movimiento"] {
            if !def.get(clave).is_some_and(Value::is_object) {
                return Err(format!("'reglas.{clave}' debe ser un objeto {{ }}"));
            }
        }
        let rango = |seccion: &str, clave: &str, min: f64, max: f64| -> Result<f64, String> {
            match def[seccion].get(clave).and_then(Value::as_f64) {
                Some(v) if v >= min && v <= max => Ok(v),
                _ => Err(format!("'reglas.{seccion}.{clave}' debe ser un número entre {min} y {max}")),
            }
        };
        let alcance_ataque = rango("ataque_basico", "alcance", 0.5, 30.0)?;
        let espera_ataque = rango("ataque_basico", "espera", 0.1, 10.0)?;
        let velocidad = rango("movimiento", "velocidad", 0.5, 40.0)?;
        let salto = rango("movimiento", "salto", 0.0, 30.0)?;

        // Ranuras.
        let ranuras = match def.get("ranuras") {
            Some(Value::Array(a)) if a.len() <= MAX_RANURAS => a,
            _ => return Err(format!("'reglas.ranuras' debe ser una lista de hasta {MAX_RANURAS} nombres")),
        };
        let mut lista_ranuras = vec![];
        for r in ranuras {
            match r.as_str() {
                Some(s) if id_valido(s) && s != "consumible" => lista_ranuras.push(s.to_string()),
                _ => {
                    return Err(format!(
                        "la ranura '{}' no es válida (minúsculas, números o _; no puede llamarse 'consumible')",
                        r.as_str().map(String::from).unwrap_or_else(|| r.to_string())
                    ));
                }
            }
        }

        // Habilidades.
        let habilidades = match def.get("habilidades") {
            Some(Value::Object(m)) if m.len() <= MAX_HABILIDADES => m,
            _ => return Err(format!("'reglas.habilidades' debe ser un objeto con hasta {MAX_HABILIDADES} habilidades")),
        };
        let es_recurso = |id: &str| estadisticas.iter().any(|e| e.id == id && e.recurso);
        let mut lista = vec![];
        let mut teclas: Vec<i64> = vec![];
        let mut siguiente = 2;
        for (id, h) in habilidades {
            let Value::Object(h) = h else {
                return Err(format!("la habilidad '{id}' debe tener un nombre en minúsculas y ser un objeto {{ }}"));
            };
            if !id_valido(id) {
                return Err(format!("la habilidad '{id}' debe tener un nombre en minúsculas y ser un objeto {{ }}"));
            }
            let tipo = h.get("objetivo").and_then(Value::as_str).unwrap_or("enemigo").to_string();
            if !["area", "enemigo", "propio"].contains(&tipo.as_str()) {
                return Err(format!("habilidad '{id}': 'objetivo' debe ser uno de area, enemigo, propio"));
            }
            let tecla = numero(h.get("tecla")).map(|x| x as i64).unwrap_or(siguiente);
            if !(2..=9).contains(&tecla) || teclas.contains(&tecla) {
                return Err(format!("habilidad '{id}': 'tecla' debe ser un número del 2 al 9 que no use otra habilidad"));
            }
            teclas.push(tecla);
            siguiente = tecla + 1;
            let coste = match h.get("coste") {
                None => Map::new(),
                Some(Value::Object(c)) => c.clone(),
                Some(_) => return Err(format!("habilidad '{id}': 'coste' debe ser un objeto {{ }}")),
            };
            let mut lista_coste = vec![];
            for (recurso, v) in &coste {
                if !es_recurso(recurso) {
                    return Err(format!(
                        "habilidad '{id}': el coste usa '{recurso}', que no es un recurso (añade \"recurso\": true a esa estadística)"
                    ));
                }
                lista_coste.push((recurso.clone(), v.as_f64().unwrap_or(0.0) as i64));
            }
            let mut hab = Habilidad {
                id: id.clone(),
                nombre: izquierda(h.get("nombre").and_then(Value::as_str).map(String::from).unwrap_or_else(|| capitalizar(id)).as_str(), 32),
                objetivo: tipo.clone(),
                tecla,
                coste: lista_coste,
                espera: numero(h.get("espera")).unwrap_or(1.0).clamp(0.1, 600.0),
                alcance: numero(h.get("alcance")).unwrap_or(3.0).clamp(0.5, 40.0),
                nivel_minimo: (numero(h.get("nivel_minimo")).unwrap_or(1.0) as i64).max(1),
                color: h.get("color").and_then(Value::as_str).unwrap_or("#80c0ff").to_string(),
                danio: None,
                restaura: vec![],
            };
            if tipo == "propio" {
                let restaura = match h.get("restaura") {
                    Some(Value::Object(r)) if !r.is_empty() => r,
                    _ => {
                        return Err(format!(
                            "habilidad '{id}': una habilidad sobre uno mismo necesita 'restaura': {{recurso: fórmula}}"
                        ));
                    }
                };
                for (recurso, texto) in restaura {
                    if !es_recurso(recurso) {
                        return Err(format!("habilidad '{id}': 'restaura' usa '{recurso}', que no es un recurso"));
                    }
                    hab.restaura.push((recurso.clone(), compilar_con(Some(texto), &permitidas, &format!("habilidad '{id}'"))?));
                }
            } else {
                let texto = h.get("danio").or(formulas.get("danio"));
                hab.danio = Some(compilar_con(texto, &permitidas, &format!("habilidad '{id}'"))?);
            }
            lista.push(hab);
        }
        Ok(Reglas {
            estadisticas,
            danio,
            exp,
            alcance_ataque,
            espera_ataque,
            velocidad,
            salto,
            ranuras: lista_ranuras,
            habilidades: lista,
        })
    }

    pub fn es_recurso(&self, id: &str) -> bool {
        self.estadisticas.iter().any(|e| e.id == id && e.recurso)
    }

    pub fn nombre(&self, id: &str) -> String {
        self.estadisticas.iter().find(|e| e.id == id).map(|e| e.nombre.clone()).unwrap_or_else(|| id.to_string())
    }

    /// LA CONVERSIÓN: cada estadística para un nivel universal (sin equipo).
    pub fn stats_para_nivel(&self, nivel: i64) -> Vec<(String, i64)> {
        let vars: Variables = [("nivel".to_string(), nivel as f64)].into();
        self.estadisticas
            .iter()
            .map(|e| {
                let v = formula::redondear(formula::evaluar(&e.arbol, &vars)) as i64;
                let minimo = if e.id == "vida" { 1 } else { 0 };
                (e.id.clone(), v.clamp(minimo, (e.maximo as i64).max(minimo)))
            })
            .collect()
    }

    /// Daño de un golpe (con la fórmula de una habilidad o la del mundo).
    pub fn danio(&self, atacante: &Variables, objetivo: &Variables, arbol: Option<&Nodo>) -> i64 {
        let v = juntar(atacante, objetivo);
        (formula::redondear(formula::evaluar(arbol.unwrap_or(&self.danio), &v)) as i64).max(0)
    }

    pub fn exp_para_subir(&self, nivel: i64) -> i64 {
        let vars: Variables = [("nivel".to_string(), nivel as f64)].into();
        (formula::redondear(formula::evaluar(&self.exp, &vars)) as i64).max(1)
    }

    pub fn espera_ataque_ms(&self) -> u64 {
        (self.espera_ataque * 1000.0) as u64
    }

    pub fn habilidad(&self, id: &str) -> Option<&Habilidad> {
        self.habilidades.iter().find(|h| h.id == id)
    }

    /// Cuánto restaura una habilidad sobre uno mismo.
    pub fn restauracion(&self, h: &Habilidad, atacante: &Variables) -> Vec<(String, i64)> {
        let v = juntar(atacante, &Variables::new());
        h.restaura
            .iter()
            .map(|(r, arbol)| (r.clone(), (formula::redondear(formula::evaluar(arbol, &v)) as i64).max(0)))
            .collect()
    }

    /// Bonos de un objeto equipado: "bonos": {...} o, como en v1, "ataque": 3.
    pub fn bonos(&self, objeto: &Map<String, Value>) -> Vec<(String, i64)> {
        let explicitos = objeto.get("bonos").and_then(Value::as_object);
        self.estadisticas
            .iter()
            .filter_map(|e| {
                let v = explicitos.and_then(|b| b.get(&e.id)).filter(|v| !v.is_null()).or(objeto.get(&e.id))?;
                v.as_f64().map(|x| (e.id.clone(), x as i64))
            })
            .collect()
    }

    /// Lo que restaura un consumible: "restaura": {...} o "cura": N (vida).
    pub fn restaura(&self, objeto: &Map<String, Value>) -> Vec<(String, i64)> {
        let mut r: Vec<(String, i64)> = vec![];
        if let Some(Value::Object(m)) = objeto.get("restaura") {
            for (id, v) in m {
                if let Some(x) = v.as_f64() {
                    if self.es_recurso(id) {
                        r.push((id.clone(), x as i64));
                    }
                }
            }
        }
        if let Some(cura) = objeto.get("cura").and_then(Value::as_f64) {
            if !r.iter().any(|(id, _)| id == "vida") {
                r.push(("vida".into(), cura as i64));
            }
        }
        r
    }
}

fn compilar_con(texto: Option<&Value>, permitidas: &[String], donde: &str) -> Result<Nodo, String> {
    let texto = texto.cloned().unwrap_or(Value::Null);
    let f = formula::compilar(&texto).map_err(|m| format!("{donde}: {m}"))?;
    if let Some(v) = f.variables.iter().find(|v| !permitidas.contains(v)) {
        return Err(format!("{donde}: no existe la variable '{v}' (se puede usar: {})", permitidas.join(", ")));
    }
    Ok(f.arbol)
}

fn juntar(atacante: &Variables, objetivo: &Variables) -> Variables {
    let mut v = Variables::new();
    for (k, x) in atacante {
        v.insert(format!("atacante.{k}"), *x);
    }
    for (k, x) in objetivo {
        v.insert(format!("objetivo.{k}"), *x);
    }
    v
}

#[cfg(test)]
mod pruebas {
    use super::*;

    fn mundo(v: Value) -> Map<String, Value> {
        v.as_object().unwrap().clone()
    }

    #[test]
    fn plantilla_de_accion_y_mundos_v1() {
        let r = Reglas::desde_mundo(&mundo(json!({}))).unwrap();
        assert_eq!(r.stats_para_nivel(1), vec![("vida".into(), 100), ("ataque".into(), 10), ("defensa".into(), 2)]);
        assert_eq!(r.stats_para_nivel(3), vec![("vida".into(), 120), ("ataque".into(), 14), ("defensa".into(), 4)]);
        assert_eq!(r.exp_para_subir(2), 40);
        let b = Reglas::desde_mundo(&mundo(json!({"jugador": {"vida": 300, "ataque": 30, "defensa": 9}}))).unwrap();
        assert_eq!(b.stats_para_nivel(1)[0], ("vida".to_string(), 300));
        assert_eq!(b.stats_para_nivel(2)[0], ("vida".to_string(), 310));
        assert_eq!(r.ranuras, vec!["arma", "armadura"]);
    }

    #[test]
    fn reglas_propias() {
        let r = Reglas::desde_mundo(&mundo(json!({"reglas": {
            "estadisticas": {
                "vida": {"base": 80, "por_nivel": 8},
                "mana": {"nombre": "Maná", "base": 30, "por_nivel": 5, "recurso": true, "regenera": 2},
                "poder": {"formula": "5 + nivel * 3"}
            },
            "formulas": {"danio": "max(1, atacante.poder - objetivo.nivel)"},
            "movimiento": {"velocidad": 8},
            "habilidades": {
                "bola": {"nombre": "Bola de fuego", "coste": {"mana": 10}, "danio": "atacante.poder * 2", "objetivo": "area"},
                "curar": {"objetivo": "propio", "restaura": {"vida": "20 + atacante.nivel"}, "coste": {"mana": 5}}
            }
        }}))).unwrap();
        assert_eq!(r.velocidad, 8.0);
        assert_eq!(r.salto, 5.0);
        assert!(r.es_recurso("mana") && r.es_recurso("vida") && !r.es_recurso("poder"));
        assert_eq!(r.nombre("mana"), "Maná");
        assert_eq!(r.nombre("poder"), "Poder");
        let atacante: Variables = [("poder".into(), 11.0), ("nivel".into(), 2.0)].into();
        let objetivo: Variables = [("nivel".into(), 3.0)].into();
        assert_eq!(r.danio(&atacante, &objetivo, None), 8);
        let bola = r.habilidad("bola").unwrap();
        assert_eq!((bola.tecla, bola.objetivo.as_str()), (2, "area"));
        assert_eq!(r.danio(&atacante, &objetivo, bola.danio.as_ref()), 22);
        let curar = r.habilidad("curar").unwrap();
        assert_eq!(curar.tecla, 3);
        assert_eq!(r.restauracion(curar, &atacante), vec![("vida".into(), 22)]);
    }

    #[test]
    fn errores_claros() {
        for (reglas, parte) in [
            (json!({"magia": 1}), "no conoce 'magia'"),
            (json!({"estadisticas": {"mana": {}}}), "necesita 'vida'"),
            (json!({"estadisticas": {"vida": {"formula": "atacante.x"}}}), "solo puede usar 'nivel'"),
            (json!({"formulas": {"danio": "objetivo.magia"}}), "no existe la variable 'objetivo.magia'"),
            (json!({"movimiento": {"velocidad": 100}}), "entre 0.5 y 40"),
            (json!({"ranuras": ["consumible"]}), "no es válida"),
            (json!({"habilidades": {"x": {"coste": {"ataque": 1}}}}), "no es un recurso"),
            (json!({"habilidades": {"x": {"objetivo": "propio"}}}), "necesita 'restaura'"),
        ] {
            let error = Reglas::desde_mundo(&mundo(json!({"reglas": reglas}))).err().unwrap_or_default();
            assert!(error.contains(parte), "{error}");
        }
    }

    #[test]
    fn bonos_y_consumibles() {
        let r = Reglas::desde_mundo(&mundo(json!({}))).unwrap();
        assert_eq!(r.bonos(json!({"tipo": "arma", "ataque": 3}).as_object().unwrap()), vec![("ataque".into(), 3)]);
        assert_eq!(r.bonos(json!({"bonos": {"defensa": 4}, "ataque": 1}).as_object().unwrap()),
            vec![("ataque".into(), 1), ("defensa".into(), 4)]);
        assert_eq!(r.restaura(json!({"cura": 40}).as_object().unwrap()), vec![("vida".into(), 40)]);
    }
}
