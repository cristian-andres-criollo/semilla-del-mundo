//! La partida de un mundo (especificacion/partida.md): equipos, rondas y la pantalla del juego (HUD).
//! La revisión del .seed, el reparto de equipos y quién gana: lo mismo que semilla/core/partida.gd
//! (casos compartidos en especificacion/casos_partida.json).

use serde_json::{Map, Value};

const CLAVES: [&str; 3] = ["equipos", "hud", "rondas"];
const LUGARES: [&str; 6] = ["arriba_izquierda", "arriba", "arriba_derecha", "abajo_izquierda", "abajo", "abajo_derecha"];
const TAMANOS: [&str; 3] = ["chico", "normal", "grande"];
const MARCAS: [&str; 6] = ["puntos", "equipo", "puntos_equipo", "ronda", "tiempo", "jugadores"];
pub const MAX_HUD: usize = 12;
pub const MAX_TABLA: usize = 20;

fn num(v: Option<&Value>) -> Option<f64> {
    v.and_then(Value::as_f64).filter(|x| x.is_finite())
}

fn entre(v: Option<&Value>, min: f64, max: f64) -> bool {
    num(v).is_some_and(|x| x >= min && x <= max)
}

fn id_valido(v: Option<&Value>) -> bool {
    v.and_then(Value::as_str).is_some_and(|s| {
        let n = s.chars().count();
        (1..=24).contains(&n) && s.chars().all(|c| c.is_ascii_lowercase() || c.is_ascii_digit() || c == '_')
    })
}

fn color_valido(v: &Value) -> bool {
    v.as_str().is_some_and(|s| s.len() == 7 && s.starts_with('#') && s[1..].chars().all(|c| c.is_ascii_hexdigit()))
}

/// Las marcas `{…}` de un texto, en orden (lo que está entre llaves sin otras llaves adentro).
pub fn marcas(texto: &str) -> Vec<String> {
    let mut salida = vec![];
    let mut abierta: Option<usize> = None;
    for (i, c) in texto.char_indices() {
        match c {
            '{' => abierta = Some(i + 1),
            '}' => {
                if let Some(a) = abierta.take() {
                    salida.push(texto[a..i].to_string());
                }
            }
            _ => {}
        }
    }
    salida
}

/// Ok si `partida` está bien (o no está); si no, el primer problema.
pub fn validar(d: &Map<String, Value>) -> Result<(), String> {
    let Some(p) = d.get("partida") else { return Ok(()) };
    let Some(p) = p.as_object() else { return Err("'partida' debe ser un objeto { }".into()) };
    let mut claves: Vec<&String> = p.keys().collect();
    claves.sort();
    for k in claves {
        if !CLAVES.contains(&k.as_str()) {
            return Err(format!("'partida' no tiene '{k}' (hay: {})", CLAVES.join(", ")));
        }
    }
    let mut ids: Vec<String> = vec![];
    if let Some(eq) = p.get("equipos") {
        let Some(eq) = eq.as_array().filter(|l| (2..=8).contains(&l.len())) else {
            return Err("'partida.equipos' debe ser una lista de 2 a 8 equipos".into());
        };
        for (i, e) in eq.iter().enumerate() {
            let nombre_ok = e.get("nombre").and_then(Value::as_str).is_some_and(|n| !n.trim().is_empty() && n.chars().count() <= 30);
            if !e.is_object() || !id_valido(e.get("id")) || !nombre_ok {
                return Err(format!(
                    "el equipo {i} necesita 'id' (letras minúsculas, números o _, hasta 24) y 'nombre' (hasta 30 letras)"
                ));
            }
            let id = e["id"].as_str().unwrap_or("").to_string();
            if e.get("color").is_some_and(|c| !color_valido(c)) {
                return Err(format!("el color del equipo '{id}' debe ser \"#rrggbb\""));
            }
            if ids.contains(&id) {
                return Err(format!("hay dos equipos con el id '{id}'"));
            }
            ids.push(id);
        }
    }
    if let Some(r) = p.get("rondas") {
        let Some(r) = r.as_object() else { return Err("'partida.rondas' debe ser un objeto { }".into()) };
        if r.contains_key("duracion") && !num(r.get("duracion")).is_some_and(|x| x == 0.0 || (10.0..=3600.0).contains(&x)) {
            return Err("'rondas.duracion' debe ser 0 (sin tiempo) o de 10 a 3600 segundos".into());
        }
        if r.contains_key("puntos_para_ganar") && !entre(r.get("puntos_para_ganar"), 0.0, 100000.0) {
            return Err("'rondas.puntos_para_ganar' debe estar entre 0 y 100000".into());
        }
        if r.contains_key("espera") && !entre(r.get("espera"), 1.0, 120.0) {
            return Err("'rondas.espera' debe estar entre 1 y 120 segundos".into());
        }
        if r.get("reiniciar").is_some_and(|v| !v.is_boolean()) {
            return Err("'rondas.reiniciar' debe ser true o false".into());
        }
    }
    if let Some(hud) = p.get("hud") {
        let Some(hud) = hud.as_array().filter(|l| l.len() <= MAX_HUD) else {
            return Err(format!("'partida.hud' debe ser una lista de hasta {MAX_HUD} elementos"));
        };
        let vacio = Map::new();
        let variables = d.get("variables").and_then(Value::as_object).unwrap_or(&vacio);
        for (i, h) in hud.iter().enumerate() {
            let texto = h.get("texto").and_then(Value::as_str).filter(|t| t.chars().count() <= 80);
            if !h.is_object() || (texto.is_none() && h.get("marcador") != Some(&Value::Bool(true))) {
                return Err(format!("el elemento {i} del hud necesita 'texto' (hasta 80 letras) o \"marcador\": true"));
            }
            if h.get("lugar").is_some_and(|l| !l.as_str().is_some_and(|l| LUGARES.contains(&l))) {
                return Err(format!("el 'lugar' del elemento {i} del hud debe ser uno de: {}", LUGARES.join(", ")));
            }
            if h.get("tamano").is_some_and(|t| !t.as_str().is_some_and(|t| TAMANOS.contains(&t))) {
                return Err(format!("el 'tamano' del elemento {i} del hud debe ser chico, normal o grande"));
            }
            for m in marcas(texto.unwrap_or("")) {
                if let Some(e) = m.strip_prefix("equipo.") {
                    if !ids.iter().any(|x| x == e) {
                        return Err(format!("el texto del elemento {i} del hud usa el equipo '{e}', que no está en 'equipos'"));
                    }
                } else if let Some(v) = m.strip_prefix("mundo.") {
                    if !variables.contains_key(v) {
                        return Err(format!("el texto del elemento {i} del hud usa la variable '{v}', que no está en 'variables'"));
                    }
                } else if !MARCAS.contains(&m.as_str()) {
                    return Err(format!("el texto del elemento {i} del hud usa '{{{m}}}', que no existe"));
                }
            }
        }
    }
    Ok(())
}

/// Las variables del mundo que muestra el HUD (las que se mandan en `partida`).
pub fn variables_del_hud(d: &Map<String, Value>) -> Vec<String> {
    let mut salida: Vec<String> = vec![];
    for h in d.get("partida").and_then(|p| p.get("hud")).and_then(Value::as_array).into_iter().flatten() {
        for m in marcas(h.get("texto").and_then(Value::as_str).unwrap_or("")) {
            if let Some(v) = m.strip_prefix("mundo.") {
                if !salida.iter().any(|x| x == v) {
                    salida.push(v.to_string());
                }
            }
        }
    }
    salida
}

/// El equipo para quien entra: el que tiene menos jugadores (si empatan, el primero). "" sin equipos.
pub fn reparto(equipos: &[String], conteo: &dyn Fn(&str) -> usize) -> String {
    let mut mejor = String::new();
    let mut menos = usize::MAX;
    for e in equipos {
        let n = conteo(e);
        if n < menos {
            menos = n;
            mejor = e.clone();
        }
    }
    mejor
}

/// Quién va primero en [(id o nombre, puntos)]: su clave, o "empate" si hay empate arriba (o nadie).
pub fn ganador<'a>(puntos: impl IntoIterator<Item = (&'a str, f64)>) -> String {
    let (mut mejor, mut max_p, mut empate) = (String::new(), f64::NEG_INFINITY, true);
    for (k, v) in puntos {
        if v > max_p {
            max_p = v;
            mejor = k.to_string();
            empate = false;
        } else if v == max_p {
            empate = true;
        }
    }
    if empate || mejor.is_empty() { "empate".into() } else { mejor }
}

#[cfg(test)]
mod pruebas {
    use super::*;

    #[test]
    fn casos_compartidos_con_godot() {
        let casos: Value = serde_json::from_str(include_str!("../../../especificacion/casos_partida.json")).unwrap();
        for c in casos["validar"].as_array().unwrap() {
            let dio = validar(c["mundo"].as_object().unwrap()).err().unwrap_or_default();
            assert_eq!(dio, c["error"].as_str().unwrap(), "caso «{}»", c["nombre"]);
        }
        for c in casos["reparto"].as_array().unwrap() {
            let equipos: Vec<String> = c["equipos"].as_array().unwrap().iter().map(|e| e.as_str().unwrap().to_string()).collect();
            let conteo = |e: &str| c["conteo"].get(e).and_then(Value::as_u64).unwrap_or(0) as usize;
            assert_eq!(reparto(&equipos, &conteo), c["resultado"].as_str().unwrap(), "reparto {c}");
        }
        for c in casos["ganador"].as_array().unwrap() {
            // Las claves en el orden del JSON no importan: un empate arriba es empate en cualquier orden.
            let puntos: Vec<(&str, f64)> = c["puntos"].as_object().unwrap().iter().map(|(k, v)| (k.as_str(), v.as_f64().unwrap())).collect();
            assert_eq!(ganador(puntos), c["resultado"].as_str().unwrap(), "ganador {c}");
        }
        let d = casos["validar"][1]["mundo"].as_object().unwrap();
        assert_eq!(variables_del_hud(d), vec!["monedas".to_string()]);
    }

    #[test]
    fn marcas_de_un_texto() {
        assert_eq!(marcas("a { b {puntos} y {mundo.x}"), vec!["puntos", "mundo.x"]);
        assert!(marcas("sin marcas").is_empty());
    }
}
