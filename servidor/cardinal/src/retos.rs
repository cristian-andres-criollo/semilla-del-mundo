//! Retos del Cardinal (S27, especificacion/cardinal.md, sección 7): desafíos para todos los jugadores que el
//! Cardinal inventa solo con lo que hay en el mundo, sirvan para el género que sea (cubos, entidades que se usan
//! o se rompen, sensores, enemigos, puntos de la partida). La lista de retos posibles sale siempre igual del mismo
//! mundo, en Godot (`cardinal/retos.gd`) y aquí: casos compartidos en `especificacion/casos_retos.json`.

use serde_json::{Map, Value, json};

/// Cuánto dura un reto (segundos).
pub const DURACION_S: f64 = 300.0;
pub const MAX_CANDIDATOS: usize = 50;

fn nombre(def: Option<&Value>, id: &str) -> String {
    def.and_then(|d| d.get("nombre")).and_then(Value::as_str).unwrap_or(id).to_string()
}

fn reto(tipo: &str, objetivo: &str, cantidad: i64, texto: String, premio: &Value) -> Value {
    json!({"tipo": tipo, "objetivo": objetivo, "cantidad": cantidad, "texto": texto, "premio": premio,
           "duracion": DURACION_S})
}

/// Los retos que tiene sentido proponer en este mundo, en un orden fijo.
pub fn candidatos(d: &Map<String, Value>) -> Vec<Value> {
    let premio = if d.get("partida").is_some_and(Value::is_object) { json!({"puntos": 5}) } else { json!({"experiencia": 100}) };
    let mut r = vec![];
    if d.get("partida").is_some_and(Value::is_object) {
        r.push(reto("puntos", "", 5, "Consigue 5 puntos".into(), &premio));
    }
    if let Some(v) = d.get("voxeles").and_then(Value::as_object) {
        if v.get("editable").and_then(Value::as_bool) != Some(false) {
            r.push(reto("romper_voxel", "", 10, "Rompe 10 cubos".into(), &premio));
            r.push(reto("poner_voxel", "", 10, "Pon 10 cubos".into(), &premio));
        }
    }
    let tipos = d.get("tipos_entidad").and_then(Value::as_object);
    let mut cuantas: Vec<(String, i64)> = vec![];
    for e in d.get("entidades").and_then(Value::as_array).into_iter().flatten() {
        let Some(t) = e.get("tipo").and_then(Value::as_str) else { continue };
        match cuantas.iter_mut().find(|(x, _)| x == t) {
            Some(c) => c.1 += 1,
            None => cuantas.push((t.to_string(), 1)),
        }
    }
    cuantas.sort();
    for (t, n) in &cuantas {
        let Some(def) = tipos.and_then(|x| x.get(t)) else { continue };
        let visible = nombre(Some(def), t);
        let comps = def.get("componentes").and_then(Value::as_object);
        if def.get("codigo").and_then(|c| c.get("usar")).is_some() {
            r.push(reto("usar", t, 3, format!("Usa «{visible}» 3 veces"), &premio));
        }
        if comps.and_then(|c| c.get("vida")).and_then(|v| v.get("max")).and_then(Value::as_f64).unwrap_or(0.0) > 0.0 {
            let k = (*n).min(3);
            r.push(reto("romper", t, k, format!("Rompe {k} «{visible}»"), &premio));
        }
        if comps.is_some_and(|c| c.contains_key("sensor")) {
            r.push(reto("llegar", t, 1, format!("Llega a «{visible}»"), &premio));
        }
    }
    let enemigos = d.get("tipos_enemigo").and_then(Value::as_object);
    let mut presentes: Vec<String> = vec![];
    for e in d.get("enemigos").and_then(Value::as_array).into_iter().flatten() {
        if let Some(t) = e.get("tipo").and_then(Value::as_str) {
            if enemigos.is_some_and(|x| x.contains_key(t)) && !presentes.iter().any(|p| p == t) {
                presentes.push(t.to_string());
            }
        }
    }
    presentes.sort();
    for t in &presentes {
        let visible = nombre(enemigos.and_then(|x| x.get(t)), t);
        r.push(reto("derrotar", t, 3, format!("Derrota 3 «{visible}»"), &premio));
    }
    r.truncate(MAX_CANDIDATOS);
    r
}

#[cfg(test)]
mod pruebas {
    use super::*;

    #[test]
    fn casos_compartidos() {
        let ruta = concat!(env!("CARGO_MANIFEST_DIR"), "/../../especificacion/casos_retos.json");
        let texto = std::fs::read_to_string(ruta).unwrap();
        let casos: Value = serde_json::from_str(&texto).unwrap();
        let mut n = 0;
        if std::env::var("GENERAR_CASOS_RETOS").is_ok() {
            let mut nuevos = casos.clone();
            for c in nuevos["casos"].as_array_mut().unwrap() {
                c["candidatos"] = Value::Array(candidatos(c["mundo"].as_object().unwrap()));
            }
            std::fs::write(ruta, serde_json::to_string_pretty(&nuevos).unwrap() + "\n").unwrap();
            return;
        }
        for c in casos["casos"].as_array().unwrap() {
            let d = c["mundo"].as_object().unwrap();
            assert_eq!(Value::Array(candidatos(d)), c["candidatos"], "caso '{}'", c["nombre"]);
            n += 1;
        }
        assert!(n >= 5);
    }
}
