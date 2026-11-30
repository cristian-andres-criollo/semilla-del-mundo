//! Encargos: misiones nuevas que el Cardinal crea solo con lo que ya hay en el
//! mundo, para que los NPC siempre tengan algo que pedir.
//!
//! - Las **reglas** las pone el Cardinal: un encargo pide derrotar a un tipo de
//!   enemigo que vive en el mundo o traer un objeto que sueltan esos enemigos,
//!   con una cantidad y una recompensa calculadas de sus datos (experiencia del
//!   enemigo, probabilidad del botín). Después se revisa con las mismas reglas
//!   que las misiones del creador: nunca rompe el mundo.
//! - El **texto** (nombre y descripción) sale de una plantilla y, si la IA está
//!   activa, el NPC lo reescribe con su personalidad. La IA nunca decide qué se
//!   pide ni cuánto se paga, y su texto pasa por el filtro de la moderación.

use rand::Rng;
use rand::seq::SliceRandom;
use serde_json::{Map, Value, json};

pub const MAX_POR_NPC: usize = 2;
/// Un encargo que nadie está haciendo se retira a las 2 h (y llega otro nuevo).
pub const VIDA_S: f64 = 7200.0;
pub const MAX_EXPERIENCIA: i64 = 5000;
pub const MAX_NOMBRE: usize = 48;
pub const MAX_DESCRIPCION: usize = 160;

/// Un encargo nuevo para un NPC: (id, definición de la misión).
pub fn crear(datos: &Map<String, Value>, catalogo: &Map<String, Value>, npc: &Map<String, Value>, n: u64, r: &mut impl Rng) -> Option<(String, Map<String, Value>)> {
    let tipos = datos.get("tipos_enemigo").and_then(Value::as_object)?;
    let npc_id = npc.get("id").and_then(Value::as_str)?;
    let npc_nombre = npc.get("nombre").and_then(Value::as_str).unwrap_or(npc_id);
    // Solo enemigos que de verdad viven en el mundo (se pueden encontrar).
    let mut presentes: Vec<(String, usize)> = vec![];
    for e in datos.get("enemigos").and_then(Value::as_array).into_iter().flatten() {
        let Some(t) = e.get("tipo").and_then(Value::as_str) else { continue };
        if !tipos.contains_key(t) {
            continue;
        }
        match presentes.iter_mut().find(|(x, _)| x == t) {
            Some(p) => p.1 += 1,
            None => presentes.push((t.to_string(), 1)),
        }
    }
    let (tipo, cuantos) = presentes.choose(r)?.clone();
    let def = tipos.get(&tipo)?.as_object()?;
    let nombre_enemigo = def.get("nombre").and_then(Value::as_str).unwrap_or(&tipo).to_string();
    let exp_enemigo = def.get("experiencia").and_then(Value::as_f64).unwrap_or(10.0).max(1.0);
    // Objetos que suelta ese enemigo y existen en el catálogo.
    let botin: Vec<(String, f64)> = def
        .get("botin")
        .and_then(Value::as_array)
        .into_iter()
        .flatten()
        .filter_map(|b| {
            let o = b.get("objeto").and_then(Value::as_str)?;
            let p = b.get("probabilidad").and_then(Value::as_f64).unwrap_or(1.0);
            (catalogo.contains_key(o) && p > 0.0).then(|| (o.to_string(), p.min(1.0)))
        })
        .collect();

    let mut m = Map::new();
    let experiencia;
    if !botin.is_empty() && r.gen_bool(0.4) {
        let (objeto, p) = botin.choose(r)?.clone();
        let cantidad: i64 = if p >= 0.5 { r.gen_range(2..=3) } else { 1 };
        let nombre_objeto = catalogo.get(&objeto).and_then(|o| o.get("nombre")).and_then(Value::as_str).unwrap_or(&objeto).to_string();
        experiencia = (exp_enemigo * cantidad as f64 / p.max(0.1) * 1.2).round() as i64;
        m.insert("nombre".into(), json!(format!("Encargo: {nombre_objeto}")));
        m.insert("tipo".into(), json!("recolectar"));
        m.insert("objetivo".into(), json!(objeto));
        m.insert("cantidad".into(), json!(cantidad));
        m.insert("descripcion".into(), json!(format!("{npc_nombre} necesita {cantidad} × {nombre_objeto}. Lo sueltan los enemigos «{nombre_enemigo}».")));
    } else {
        let cantidad: i64 = if cuantos >= 2 { r.gen_range(4..=8) } else { r.gen_range(2..=4) };
        experiencia = (exp_enemigo * cantidad as f64 * 1.5).round() as i64;
        let plantillas = ["Cacería: {e}", "Encargo: {e}", "{e} al acecho"];
        let nombre = plantillas.choose(r)?.replace("{e}", &nombre_enemigo);
        m.insert("nombre".into(), json!(nombre));
        m.insert("tipo".into(), json!("derrotar"));
        m.insert("objetivo".into(), json!(tipo));
        m.insert("cantidad".into(), json!(cantidad));
        m.insert("descripcion".into(), json!(format!("{npc_nombre} te pide derrotar {cantidad} × {nombre_enemigo} y volver a contárselo.")));
    }
    let mut recompensa = Map::new();
    recompensa.insert("experiencia".into(), json!(experiencia.clamp(10, MAX_EXPERIENCIA)));
    // A veces, también un consumible del mundo.
    let consumibles: Vec<&String> =
        catalogo.iter().filter(|(_, o)| o.get("tipo").and_then(Value::as_str) == Some("consumible")).map(|(k, _)| k).collect();
    if let Some(c) = consumibles.choose(r) {
        if r.gen_bool(0.5) {
            recompensa.insert("objetos".into(), json!({ (*c).clone(): 1 }));
        }
    }
    m.insert("recompensa".into(), Value::Object(recompensa));
    m.insert("repetible".into(), json!(true)); // se borra del personaje al entregarlo (el Cardinal recuerda quién lo hizo)
    m.insert("encargo".into(), json!(true));
    Some((format!("encargo_{npc_id}_{n}"), m))
}

/// Lo que se le pide a la IA para que el NPC escriba el encargo con su voz.
pub fn pedido_ia(npc: &Map<String, Value>, mision: &Map<String, Value>) -> (String, String) {
    let nombre = npc.get("nombre").and_then(Value::as_str).unwrap_or("un NPC");
    let personalidad = npc.get("personalidad").and_then(Value::as_str).unwrap_or("");
    let sistema = format!(
        "Eres {nombre}, un personaje de un mundo de fantasía. {personalidad}\n\
         Escribe el título y la descripción de un encargo para un aventurero, en español y con tu forma de hablar. \
         No cambies lo que se pide ni la cantidad. Responde SOLO con JSON: \
         {{\"nombre\": \"(hasta {MAX_NOMBRE} caracteres)\", \"descripcion\": \"(una o dos frases, hasta {MAX_DESCRIPCION} caracteres)\"}}"
    );
    let pedido = format!(
        "Encargo: {}. Título actual: {}.",
        mision.get("descripcion").and_then(Value::as_str).unwrap_or(""),
        mision.get("nombre").and_then(Value::as_str).unwrap_or("")
    );
    (sistema, pedido)
}

/// El nombre y la descripción que escribió la IA, si son válidos.
pub fn leer_texto_ia(respuesta: &str) -> Option<(String, String)> {
    let inicio = respuesta.find('{')?;
    let fin = respuesta.rfind('}')?;
    let v: Value = serde_json::from_str(respuesta.get(inicio..=fin)?).ok()?;
    let limpio = |k: &str, largo: usize| -> Option<String> {
        let t = crate::ia::limpiar(v.get(k)?.as_str()?, largo + 1);
        (t.chars().count() >= 3 && t.chars().count() <= largo).then_some(t)
    };
    Some((limpio("nombre", MAX_NOMBRE)?, limpio("descripcion", MAX_DESCRIPCION)?))
}

#[cfg(test)]
mod pruebas {
    use super::*;

    fn mundo() -> (Map<String, Value>, Map<String, Value>) {
        let datos = json!({
            "tipos_enemigo": {
                "limo": {"nombre": "Limo", "experiencia": 10, "botin": [{"objeto": "gelatina", "probabilidad": 0.8}]},
                "fantasma": {"nombre": "Fantasma", "experiencia": 99}
            },
            "enemigos": [{"tipo": "limo", "pos": [0, 0, 0]}, {"tipo": "limo", "pos": [1, 0, 0]}],
            "npcs": [{"id": "kaede", "nombre": "Kaede", "pos": [0, 0, 0]}]
        });
        let catalogo = json!({"gelatina": {"nombre": "Gelatina"}, "pocion": {"nombre": "Poción", "tipo": "consumible"}});
        (datos.as_object().unwrap().clone(), catalogo.as_object().unwrap().clone())
    }

    #[test]
    fn los_encargos_solo_usan_lo_que_hay_en_el_mundo() {
        let (datos, catalogo) = mundo();
        let npc = datos["npcs"][0].as_object().unwrap().clone();
        let mut r = rand::thread_rng();
        let (mut derrotar, mut recolectar) = (0, 0);
        for n in 0..200 {
            let (id, m) = crear(&datos, &catalogo, &npc, n, &mut r).unwrap();
            assert_eq!(id, format!("encargo_kaede_{n}"));
            match m["tipo"].as_str().unwrap() {
                "derrotar" => {
                    derrotar += 1;
                    assert_eq!(m["objetivo"], json!("limo"), "el fantasma no vive en el mundo");
                    assert!((4..=8).contains(&m["cantidad"].as_i64().unwrap()));
                }
                "recolectar" => {
                    recolectar += 1;
                    assert_eq!(m["objetivo"], json!("gelatina"));
                }
                t => panic!("tipo {t}"),
            }
            let exp = m["recompensa"]["experiencia"].as_i64().unwrap();
            assert!((10..=MAX_EXPERIENCIA).contains(&exp));
            if let Some(o) = m["recompensa"].get("objetos") {
                assert_eq!(o, &json!({"pocion": 1}));
            }
            // Pasa la misma revisión que las misiones del creador.
            let mut con = datos.clone();
            con.insert("misiones".into(), json!({ id.clone(): m }));
            assert!(crate::mundo::validar_misiones(&con, &catalogo).is_ok());
        }
        assert!(derrotar > 0 && recolectar > 0);
        // Sin enemigos en el mundo no hay encargos.
        let mut vacio = datos.clone();
        vacio.insert("enemigos".into(), json!([]));
        assert!(crear(&vacio, &catalogo, &npc, 0, &mut r).is_none());
    }

    #[test]
    fn el_texto_de_la_ia_se_revisa() {
        assert_eq!(
            leer_texto_ia("Claro: {\"nombre\": \"Limos en mi huerto\", \"descripcion\": \"Échalos, cariño.\"}"),
            Some(("Limos en mi huerto".into(), "Échalos, cariño.".into()))
        );
        assert_eq!(leer_texto_ia("no es json"), None);
        assert_eq!(leer_texto_ia("{\"nombre\": \"x\", \"descripcion\": \"bien\"}"), None);
        let largo = "a".repeat(MAX_DESCRIPCION + 5);
        assert_eq!(leer_texto_ia(&format!("{{\"nombre\": \"Bien\", \"descripcion\": \"{largo}\"}}")), None);
    }
}
