//! Entidades por componentes (especificacion/entidades.md): los tipos de cosas que inventa el
//! creador (`tipos_entidad`) y dónde están (`entidades`). La revisión da los mismos errores,
//! letra por letra, que semilla/core/entidades.gd (casos en especificacion/casos_entidades.json).

use serde_json::{Map, Value};

pub const COMPONENTES: [&str; 10] = ["colision", "etiqueta", "fisica", "modelo", "movimiento", "recogible", "red", "sensor", "vehiculo", "vida"];
/// Campos numéricos de la física y el vehículo (especificacion/fisica.md): (campo, mínimo, máximo).
const RANGOS_FISICA: [(&str, f64, f64); 4] = [("gravedad", 0.0, 5.0), ("rebote", 0.0, 1.0), ("friccion", 0.0, 1.0), ("vida_s", 0.0, 3600.0)];
const RANGOS_VEHICULO: [(&str, f64, f64); 2] = [("velocidad", 1.0, 40.0), ("altura", 0.0, 5.0)];
const FORMAS: [&str; 3] = ["caja", "esfera", "cilindro"];
const MOVIMIENTOS: [&str; 2] = ["girar", "flotar"];
pub const MAX_TIPOS: usize = 200;
pub const MAX_ENTIDADES: usize = 2000;
const MAX_DISTANCIA_RED: f64 = 1000.0;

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
    let mut vistos = std::collections::HashSet::new();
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
        if let Some(id) = o.get("id") {
            let Some(id) = id.as_str().filter(|t| id_valido(t)) else {
                return Err(format!("la entidad {i} necesita un 'id' de letras minúsculas, números o _ (hasta 32)"));
            };
            if !vistos.insert(id) {
                return Err(format!("la entidad {i} repite el id '{id}'"));
            }
        }
        if let Some(propios) = o.get("componentes") {
            let Some(propios) = propios.as_object() else {
                return Err(format!("'componentes' de la entidad {i} debe ser un objeto {{ }}"));
            };
            revisar_cambios(propios, &format!("la entidad {i}"))?;
            let base = componentes(tipos, tipo).cloned().unwrap_or_default();
            validar_componentes(&format!("{tipo} (entidad {i})"), &combinar(&base, propios), catalogo, recursos)?;
        }
    }
    Ok(())
}

/// Cambios a los componentes (los propios de una entidad, o los de `cambiar_entidad`): cada uno
/// es un componente que existe y es un objeto.
fn revisar_cambios(cambios: &Map<String, Value>, quien: &str) -> Result<(), String> {
    let mut nombres: Vec<&String> = cambios.keys().collect();
    nombres.sort();
    for c in nombres {
        if !COMPONENTES.contains(&c.as_str()) {
            return Err(format!("{quien} usa el componente '{c}', que no existe (hay: {})", COMPONENTES.join(", ")));
        }
        if !cambios[c].is_object() {
            return Err(format!("el componente '{c}' de {quien} debe ser un objeto {{ }}"));
        }
    }
    Ok(())
}

/// Revisa cambios a una entidad ya armada (la acción `cambiar_entidad` de los eventos).
pub fn validar_cambios(
    nombre: &str, comps: &Map<String, Value>, cambios: &Map<String, Value>, catalogo: &Map<String, Value>,
    recursos: &Map<String, Value>,
) -> Result<(), String> {
    revisar_cambios(cambios, &format!("'{nombre}'"))?;
    validar_componentes(nombre, &combinar(comps, cambios), catalogo, recursos)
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
    validar_componentes(id, comps, catalogo, recursos)
}

/// Revisa los componentes (ya se sabe que todos existen) de un tipo, o de una entidad con sus
/// componentes propios.
pub fn validar_componentes(
    id: &str, comps: &Map<String, Value>, catalogo: &Map<String, Value>, recursos: &Map<String, Value>,
) -> Result<(), String> {
    let mut nombres: Vec<&String> = comps.keys().collect();
    nombres.sort();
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
            "fisica" => validar_fisica(id, p, comps)?,
            "sensor" if !entre(p.get("radio"), 0.5, 50.0) => {
                return Err(format!("el 'radio' del 'sensor' de '{id}' debe estar entre 0.5 y 50"));
            }
            "vehiculo" => {
                for (campo, min, max) in RANGOS_VEHICULO {
                    if p.contains_key(campo) && !entre(p.get(campo), min, max) {
                        return Err(format!("el campo '{campo}' del 'vehiculo' de '{id}' debe estar entre {min} y {max}"));
                    }
                }
            }
            "red" if !entre(p.get("distancia"), 0.0, MAX_DISTANCIA_RED) => {
                return Err(format!("la 'distancia' de red de '{id}' debe estar entre 0 y 1000 metros (0 = la ven todos)"));
            }
            "etiqueta" if !p.get("texto").and_then(Value::as_str).is_some_and(|t| t.chars().count() <= 60) => {
                return Err(format!("la 'etiqueta' de '{id}' necesita 'texto' (hasta 60 letras)"));
            }
            _ => {}
        }
    }
    Ok(())
}

fn validar_fisica(id: &str, p: &Map<String, Value>, comps: &Map<String, Value>) -> Result<(), String> {
    if p.contains_key("tipo") && !matches!(p.get("tipo").and_then(Value::as_str), Some("rigido" | "proyectil")) {
        return Err(format!("la 'fisica' de '{id}' debe ser rigido o proyectil"));
    }
    for (campo, min, max) in RANGOS_FISICA {
        if p.contains_key(campo) && !entre(p.get(campo), min, max) {
            return Err(format!("el campo '{campo}' de la 'fisica' de '{id}' debe estar entre {min} y {max}"));
        }
    }
    if let Some(v) = p.get("velocidad") {
        let bien = v.as_array().is_some_and(|a| a.len() == 3 && a.iter().all(|x| entre(Some(x), -200.0, 200.0)));
        if !bien {
            return Err(format!("la 'velocidad' de la 'fisica' de '{id}' debe ser [x, y, z]"));
        }
    }
    if p.get("empujable").is_some_and(|e| !e.is_boolean()) {
        return Err(format!("el campo 'empujable' de la 'fisica' de '{id}' debe ser true o false"));
    }
    if !comps.contains_key("modelo") {
        return Err(format!("la 'fisica' de '{id}' necesita un 'modelo' (usa su tamaño)"));
    }
    if comps.get("colision").and_then(|c| c.get("solida")).and_then(Value::as_bool) == Some(true) {
        return Err(format!("'{id}' no puede tener 'fisica' y 'colision.solida' a la vez"));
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

/// Los componentes con que nace la entidad `i` de `entidades`: los de su tipo más los propios.
pub fn de_entidad(d: &Map<String, Value>, i: usize) -> Map<String, Value> {
    let Some(e) = d.get("entidades").and_then(Value::as_array).and_then(|l| l.get(i)) else { return Map::new() };
    let tipo = e.get("tipo").and_then(Value::as_str).unwrap_or("");
    let base = d.get("tipos_entidad").and_then(Value::as_object).and_then(|t| componentes(t, tipo)).cloned().unwrap_or_default();
    match e.get("componentes").and_then(Value::as_object) {
        Some(propios) => combinar(&base, propios),
        None => base,
    }
}

/// `base` con los `cambios` encima, campo por campo. Un campo o un componente en null se quita.
pub fn combinar(base: &Map<String, Value>, cambios: &Map<String, Value>) -> Map<String, Value> {
    let mut r = base.clone();
    for (c, cambio) in cambios {
        let Some(campos) = cambio.as_object() else {
            r.remove(c);
            continue;
        };
        if !r.get(c).is_some_and(Value::is_object) {
            r.insert(c.clone(), Value::Object(Map::new()));
        }
        let destino = r.get_mut(c).and_then(Value::as_object_mut).unwrap();
        for (campo, v) in campos {
            if v.is_null() {
                destino.remove(campo);
            } else {
                destino.insert(campo.clone(), v.clone());
            }
        }
    }
    r
}

fn iguales(a: &Value, b: &Value) -> bool {
    match (a.as_f64(), b.as_f64()) {
        (Some(x), Some(y)) => x == y,
        _ => match (a, b) {
            (Value::Array(x), Value::Array(y)) => x.len() == y.len() && x.iter().zip(y).all(|(p, q)| iguales(p, q)),
            (Value::Object(x), Value::Object(y)) => x.len() == y.len() && x.iter().all(|(k, v)| y.get(k).is_some_and(|w| iguales(v, w))),
            _ => a == b,
        },
    }
}

/// Lo que cambió de `antes` a `ahora`, campo por campo (lo que va por la red). Vacío si nada.
pub fn diferencia(antes: &Map<String, Value>, ahora: &Map<String, Value>) -> Map<String, Value> {
    let mut r = Map::new();
    for (c, b) in ahora {
        match (antes.get(c).and_then(Value::as_object), b.as_object()) {
            (Some(a), Some(b)) => {
                let mut campos = Map::new();
                for (campo, v) in b {
                    if !a.get(campo).is_some_and(|w| iguales(w, v)) {
                        campos.insert(campo.clone(), v.clone());
                    }
                }
                for campo in a.keys() {
                    if !b.contains_key(campo) {
                        campos.insert(campo.clone(), Value::Null);
                    }
                }
                if !campos.is_empty() {
                    r.insert(c.clone(), Value::Object(campos));
                }
            }
            _ => {
                if !antes.get(c).is_some_and(|a| iguales(a, b)) {
                    r.insert(c.clone(), b.clone());
                }
            }
        }
    }
    for c in antes.keys() {
        if !ahora.contains_key(c) {
            r.insert(c.clone(), Value::Null);
        }
    }
    r
}

/// Hasta qué distancia la ve cada jugador: la de su componente `red`, o None (la del mundo).
pub fn distancia_red(comps: &Map<String, Value>) -> Option<f64> {
    comps.get("red").and_then(|r| num(r.get("distancia")))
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
    fn combinar_y_diferencia_compartidos_con_godot() {
        let casos: Value = serde_json::from_str(include_str!("../../../especificacion/casos_entidades.json")).unwrap();
        for c in casos["combinar"].as_array().unwrap() {
            let r = combinar(c["base"].as_object().unwrap(), c["cambios"].as_object().unwrap());
            assert!(iguales(&Value::Object(r.clone()), &c["resultado"]), "combinar «{}»: {r:?}", c["nombre"]);
        }
        for c in casos["diferencia"].as_array().unwrap() {
            let (antes, ahora) = (c["antes"].as_object().unwrap(), c["ahora"].as_object().unwrap());
            let r = diferencia(antes, ahora);
            assert!(iguales(&Value::Object(r.clone()), &c["resultado"]), "diferencia «{}»: {r:?}", c["nombre"]);
            assert!(iguales(&Value::Object(combinar(antes, &r)), &c["ahora"]), "antes + diferencia «{}»", c["nombre"]);
        }
    }

    #[test]
    fn cambiar_entidad_compartido_con_godot() {
        let casos: Value = serde_json::from_str(include_str!("../../../especificacion/casos_entidades.json")).unwrap();
        let catalogo = casos["catalogo"].as_object().unwrap();
        let estadisticas = ["vida".to_string(), "ataque".into(), "defensa".into()];
        for c in casos["eventos"].as_array().unwrap() {
            let dio = crate::eventos::compilar(c["mundo"].as_object().unwrap(), catalogo, &estadisticas).err().unwrap_or_default();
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
