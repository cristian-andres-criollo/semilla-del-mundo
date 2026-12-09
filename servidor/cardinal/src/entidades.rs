//! Entidades por componentes (especificacion/entidades.md): los tipos de cosas que inventa el
//! creador (`tipos_entidad`) y dónde están (`entidades`). La revisión da los mismos errores,
//! letra por letra, que semilla/core/entidades.gd (casos en especificacion/casos_entidades.json).

use serde_json::{Map, Value};

pub const COMPONENTES: [&str; 6] = ["colision", "etiqueta", "modelo", "movimiento", "recogible", "vida"];
const FORMAS: [&str; 3] = ["caja", "esfera", "cilindro"];
const MOVIMIENTOS: [&str; 2] = ["girar", "flotar"];
pub const MAX_TIPOS: usize = 200;
pub const MAX_ENTIDADES: usize = 2000;

fn texto(v: Option<&Value>) -> String {
    match v {
        Some(Value::String(s)) => s.clone(),
        Some(otro) => otro.to_string(),
        None => String::new(),
    }
}

fn num(v: Option<&Value>) -> Option<f64> {
    v.and_then(Value::as_f64).filter(|x| x.is_finite())
}

fn entre(v: Option<&Value>, min: f64, max: f64) -> bool {
    num(v).is_some_and(|x| x >= min && x <= max)
}

fn es_v3(v: Option<&Value>) -> bool {
    v.and_then(Value::as_array).is_some_and(|a| a.len() == 3 && a.iter().all(|x| num(Some(x)).is_some()))
}

fn id_valido(id: &str) -> bool {
    let n = id.chars().count();
    (1..=32).contains(&n) && id.chars().all(|c| c.is_ascii_lowercase() || c.is_ascii_digit() || c == '_')
}

fn reaparecer_valido(p: &Map<String, Value>) -> bool {
    match p.get("reaparecer") {
        None => true,
        r => num(r).is_some_and(|x| x == -1.0 || (0.0..=3600.0).contains(&x)),
    }
}

/// Ok si `tipos_entidad` y `entidades` están bien; si no, el primer problema.
pub fn validar(d: &Map<String, Value>, catalogo: &Map<String, Value>) -> Result<(), String> {
    let vacio = Map::new();
    let tipos = match d.get("tipos_entidad") {
        None => &vacio,
        Some(Value::Object(t)) => t,
        Some(_) => return Err("'tipos_entidad' debe ser un objeto { }".into()),
    };
    if tipos.len() > MAX_TIPOS {
        return Err(format!("demasiados tipos de entidad ({}, máximo {MAX_TIPOS})", tipos.len()));
    }
    let recursos = d.get("recursos").and_then(Value::as_object).unwrap_or(&vacio);
    let mut ids: Vec<&String> = tipos.keys().collect();
    ids.sort();
    for id in ids {
        validar_tipo(id, &tipos[id], catalogo, recursos)?;
    }
    let lista = match d.get("entidades") {
        None => return Ok(()),
        Some(Value::Array(l)) => l,
        Some(_) => return Err("'entidades' debe ser una lista [ ]".into()),
    };
    if lista.len() > MAX_ENTIDADES {
        return Err(format!("demasiadas entidades ({}, máximo {MAX_ENTIDADES})", lista.len()));
    }
    for (i, e) in lista.iter().enumerate() {
        let (Some(o), Some(tipo)) = (e.as_object(), e.get("tipo").and_then(Value::as_str)) else {
            return Err(format!("la entidad {i} necesita 'tipo' y 'pos' como [x, y, z]"));
        };
        if !es_v3(o.get("pos")) {
            return Err(format!("la entidad {i} necesita 'tipo' y 'pos' como [x, y, z]"));
        }
        if !tipos.contains_key(tipo) {
            return Err(format!("la entidad {i} es de tipo '{tipo}', que no está en 'tipos_entidad'"));
        }
        if o.contains_key("giro") && num(o.get("giro")).is_none() {
            return Err(format!("el 'giro' de la entidad {i} debe ser un número"));
        }
    }
    Ok(())
}

fn validar_tipo(id: &str, t: &Value, catalogo: &Map<String, Value>, recursos: &Map<String, Value>) -> Result<(), String> {
    if !id_valido(id) {
        return Err(format!("el tipo de entidad '{id}' necesita un id de letras minúsculas, números o _ (hasta 32)"));
    }
    let Some(comps) = t.get("componentes").and_then(Value::as_object) else {
        return Err(format!("el tipo de entidad '{id}' debe tener 'componentes' {{ }}"));
    };
    let mut nombres: Vec<&String> = comps.keys().collect();
    nombres.sort();
    for c in &nombres {
        if !COMPONENTES.contains(&c.as_str()) {
            return Err(format!(
                "el tipo de entidad '{id}' usa el componente '{c}', que no existe (hay: {})",
                COMPONENTES.join(", ")
            ));
        }
    }
    for c in nombres {
        let Some(p) = comps[c].as_object() else {
            return Err(format!("el componente '{c}' de '{id}' debe ser un objeto {{ }}"));
        };
        match c.as_str() {
            "modelo" => validar_modelo(id, p, recursos)?,
            "colision" => {
                if !comps.contains_key("modelo") {
                    return Err(format!("la colisión de '{id}' necesita un 'modelo' (usa su tamaño)"));
                }
            }
            "vida" => {
                if !entre(p.get("max"), 1.0, 100000.0) {
                    return Err(format!("la 'vida' de '{id}' necesita 'max' entre 1 y 100000"));
                }
                if !reaparecer_valido(p) {
                    return Err(format!("'reaparecer' de '{id}' debe ser -1 (nunca) o de 0 a 3600 segundos"));
                }
                if let Some(s) = p.get("soltar") {
                    validar_soltar(id, s, catalogo)?;
                }
                if p.contains_key("experiencia") && !entre(p.get("experiencia"), 0.0, 100000.0) {
                    return Err(format!("la 'experiencia' de '{id}' debe estar entre 0 y 100000"));
                }
            }
            "recogible" => {
                let objeto = p.get("objeto").and_then(Value::as_str).unwrap_or("");
                if !catalogo.contains_key(objeto) {
                    return Err(format!("'{id}' se recoge como el objeto '{objeto}', que no existe"));
                }
                if p.contains_key("cantidad") && !entre(p.get("cantidad"), 1.0, 99.0) {
                    return Err(format!("la 'cantidad' de '{id}' debe estar entre 1 y 99"));
                }
                if !reaparecer_valido(p) {
                    return Err(format!("'reaparecer' de '{id}' debe ser -1 (nunca) o de 0 a 3600 segundos"));
                }
            }
            "movimiento" => {
                if !MOVIMIENTOS.contains(&p.get("tipo").and_then(Value::as_str).unwrap_or("")) {
                    return Err(format!("el 'movimiento' de '{id}' debe ser girar o flotar"));
                }
                if p.contains_key("velocidad") && !entre(p.get("velocidad"), 0.0, 20.0) {
                    return Err(format!("la 'velocidad' de '{id}' debe estar entre 0 y 20"));
                }
            }
            "etiqueta" => {
                if !p.get("texto").and_then(Value::as_str).is_some_and(|t| t.chars().count() <= 60) {
                    return Err(format!("la 'etiqueta' de '{id}' necesita 'texto' (hasta 60 letras)"));
                }
            }
            _ => {}
        }
    }
    Ok(())
}

fn validar_modelo(id: &str, p: &Map<String, Value>, recursos: &Map<String, Value>) -> Result<(), String> {
    if p.contains_key("recurso") {
        let nombre = texto(p.get("recurso"));
        let es_modelo = recursos.get(&nombre).and_then(|r| r.get("tipo")).and_then(Value::as_str) == Some("modelo");
        if !es_modelo {
            return Err(format!("el modelo de '{id}' usa el recurso '{nombre}', que no es un modelo del mundo"));
        }
        if p.contains_key("escala") && !entre(p.get("escala"), 0.05, 20.0) {
            return Err(format!("la 'escala' del modelo de '{id}' debe estar entre 0.05 y 20"));
        }
    } else if !FORMAS.contains(&p.get("forma").and_then(Value::as_str).unwrap_or("")) {
        return Err(format!("el modelo de '{id}' necesita 'forma': caja, esfera o cilindro (o un 'recurso')"));
    }
    if p.contains_key("tamano") {
        let ok = es_v3(p.get("tamano"))
            && p["tamano"].as_array().unwrap().iter().all(|x| x.as_f64().is_some_and(|v| (0.05..=20.0).contains(&v)));
        if !ok {
            return Err(format!("el 'tamano' del modelo de '{id}' debe ser [x, y, z] entre 0.05 y 20"));
        }
    }
    Ok(())
}

fn validar_soltar(id: &str, s: &Value, catalogo: &Map<String, Value>) -> Result<(), String> {
    let Some(lista) = s.as_array() else {
        return Err(format!("'soltar' de '{id}' debe ser una lista de {{objeto, probabilidad}}"));
    };
    for b in lista {
        let objeto = b.get("objeto").and_then(Value::as_str);
        let prob_ok = b.get("probabilidad").is_none() || entre(b.get("probabilidad"), 0.0, 1.0);
        let Some(objeto) = objeto.filter(|_| b.is_object() && prob_ok) else {
            return Err(format!("'soltar' de '{id}' debe ser una lista de {{objeto, probabilidad}}"));
        };
        if !catalogo.contains_key(objeto) {
            return Err(format!("'{id}' suelta el objeto '{objeto}', que no existe"));
        }
    }
    Ok(())
}

// --- Lo que usa el juego -------------------------------------------------------

/// Los componentes de un tipo (vacío si no existe).
pub fn componentes<'a>(tipos: &'a Map<String, Value>, tipo: &str) -> Option<&'a Map<String, Value>> {
    tipos.get(tipo).and_then(|t| t.get("componentes")).and_then(Value::as_object)
}

/// El tamaño del modelo (para la caja de colisión).
pub fn tamano(comps: &Map<String, Value>) -> [f64; 3] {
    let m = comps.get("modelo").and_then(Value::as_object);
    let t = m.and_then(|m| m.get("tamano")).and_then(Value::as_array);
    let escala = if m.is_some_and(|m| m.contains_key("recurso")) { num(m.and_then(|m| m.get("escala"))).unwrap_or(1.0) } else { 1.0 };
    let eje = |i: usize| t.and_then(|t| t.get(i)).and_then(Value::as_f64).unwrap_or(1.0) * escala;
    [eje(0), eje(1), eje(2)]
}

/// ¿Choca? (tiene `colision` con `solida` distinto de false, y modelo).
pub fn solida(comps: &Map<String, Value>) -> bool {
    comps.contains_key("modelo") && comps.get("colision").is_some_and(|c| c.get("solida") != Some(&Value::Bool(false)))
}

#[cfg(test)]
mod pruebas {
    use super::*;

    #[test]
    fn casos_compartidos_con_godot() {
        let casos: Value = serde_json::from_str(include_str!("../../../especificacion/casos_entidades.json")).unwrap();
        let catalogo = casos["catalogo"].as_object().unwrap();
        for c in casos["validar"].as_array().unwrap() {
            let dio = validar(c["mundo"].as_object().unwrap(), catalogo).err().unwrap_or_default();
            assert_eq!(dio, c["error"].as_str().unwrap(), "caso «{}»", c["nombre"]);
        }
    }

    #[test]
    fn tamano_y_solidez() {
        let comps: Value = serde_json::json!({"modelo": {"forma": "caja", "tamano": [2, 1, 0.5]}, "colision": {}});
        let c = comps.as_object().unwrap();
        assert_eq!(tamano(c), [2.0, 1.0, 0.5]);
        assert!(solida(c));
        let no: Value = serde_json::json!({"modelo": {"recurso": "x", "escala": 2}, "colision": {"solida": false}});
        assert_eq!(tamano(no.as_object().unwrap()), [2.0, 2.0, 2.0]);
        assert!(!solida(no.as_object().unwrap()));
    }
}
