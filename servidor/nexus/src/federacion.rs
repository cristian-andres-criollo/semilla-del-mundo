//! Federación: Semillas de dueños distintos conectadas («Seed Nexus»).
//!
//! Cada Nexus tiene un id (su Semilla) y una lista de Semillas amigas en
//! `federacion.json` de su carpeta de datos. Dos dueños que quieren conectarse
//! se ponen de acuerdo en una **clave del par** (solo para ellos dos) y se
//! dan su dirección y su certificado:
//!
//! ```json
//! {
//!   "id": "pradera", "nombre": "La Semilla de la Pradera", "publico": true,
//!   "semillas": [
//!     {"id": "montana", "url": "https://203.0.113.7:7800", "cert": "montana.crt",
//!      "clave": "clave-del-par-pradera-montana", "confianza": "pasaporte"}
//!   ]
//! }
//! ```
//!
//! - Un portal con destino `mundo@semilla` lleva a un mundo de otra Semilla.
//!   El Nexus de origen manda el personaje al de destino (`POST
//!   /federacion/llegada`), que lo recibe como **visitante** y da un pase de
//!   viaje de un solo uso para entrar sin contraseña.
//! - `confianza` dice qué se acepta del otro: `"pasaporte"` (lo de por
//!   defecto: solo marcas, mundos visitados, logros y bloqueos; los visitantes
//!   empiezan en nivel 1 y lo ganado fuera no cambia el nivel ni el inventario
//!   de casa) o `"completa"` (también nivel, experiencia, inventario, equipo y
//!   misiones).
//! - Al volver a casa por un portal, o al entrar con la contraseña tras un
//!   viaje, el progreso del viaje se trae de vuelta con la misma regla.

use crate::datos::{Nexus, iguales, mundo_valido, nombre_valido, sanear, semilla_valida, texto};
use serde_json::{Map, Value, json};
use std::path::{Path, PathBuf};

#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Confianza {
    Pasaporte,
    Completa,
}

#[derive(Clone, Debug)]
pub struct Par {
    pub id: String,
    pub url: String,
    pub clave: String,
    pub cert: Option<PathBuf>,
    pub confianza: Confianza,
}

#[derive(Clone, Debug, Default)]
pub struct Federacion {
    pub id: String,
    pub nombre: String,
    pub publico: bool,
    pub pares: Vec<Par>,
    /// La red de la Semilla (S29, especificacion/red.md): el índice donde esta Semilla se anuncia.
    pub red: Option<EnRed>,
}

/// `"red": {"indice": "https://…:7800", "cert": "indice.crt", "url_publica": "https://mi-ip:7800"}`
#[derive(Clone, Debug, Default)]
pub struct EnRed {
    pub indice: String,
    pub cert: Option<PathBuf>,
    pub url_publica: String,
}

/// "mundo@semilla" → (mundo, semilla).
pub fn destino_federado(hacia: &str) -> Option<(String, String)> {
    let (mundo, semilla) = hacia.split_once('@')?;
    (mundo_valido(mundo) && semilla_valida(semilla)).then(|| (mundo.to_string(), semilla.to_string()))
}

impl Federacion {
    /// Lee `federacion.json` de la carpeta de datos (si no existe, la Semilla no está federada).
    pub fn cargar(raiz: &Path) -> Result<Option<Federacion>, String> {
        let ruta = raiz.join("federacion.json");
        let Ok(t) = std::fs::read_to_string(&ruta) else { return Ok(None) };
        let v: Value = serde_json::from_str(&t).map_err(|e| format!("{} no es JSON válido ({e})", ruta.display()))?;
        let id = texto(v.get("id"), "");
        if !semilla_valida(&id) {
            return Err(format!("{}: 'id' debe tener de 3 a 32 letras minúsculas, números, _ o -", ruta.display()));
        }
        let mut f = Federacion {
            nombre: texto(v.get("nombre"), &id).chars().take(80).collect(),
            id,
            publico: v.get("publico") != Some(&json!(false)),
            pares: vec![],
            red: None,
        };
        if let Some(r) = v.get("red") {
            let indice = texto(r.get("indice"), "");
            let url_publica = texto(r.get("url_publica"), "");
            let es_url = |u: &str| u.starts_with("https://") || u.starts_with("http://");
            if !es_url(&indice) || !es_url(&url_publica) {
                return Err(format!("{}: 'red' necesita 'indice' (el Nexus índice) y 'url_publica' (la de este Nexus), las dos http(s)://", ruta.display()));
            }
            let cert = r.get("cert").and_then(Value::as_str).filter(|c| !c.is_empty()).map(|c| {
                let c = PathBuf::from(c);
                if c.is_absolute() { c } else { raiz.join(c) }
            });
            f.red = Some(EnRed { indice, cert, url_publica });
        }
        for p in v.get("semillas").and_then(Value::as_array).into_iter().flatten() {
            let pid = texto(p.get("id"), "");
            let clave = texto(p.get("clave"), "");
            let url = texto(p.get("url"), "");
            if !semilla_valida(&pid) || pid == f.id || clave.chars().count() < 16 || !(url.starts_with("https://") || url.starts_with("http://")) {
                return Err(format!("{}: cada Semilla amiga necesita 'id' válido (distinto del propio), 'url' http(s):// y una 'clave' de al menos 16 caracteres ({pid})", ruta.display()));
            }
            let cert = p.get("cert").and_then(Value::as_str).filter(|c| !c.is_empty()).map(|c| {
                let c = PathBuf::from(c);
                if c.is_absolute() { c } else { raiz.join(c) }
            });
            let confianza = match texto(p.get("confianza"), "pasaporte").as_str() {
                "completa" => Confianza::Completa,
                _ => Confianza::Pasaporte,
            };
            f.pares.push(Par { id: pid, url, clave, cert, confianza });
        }
        Ok(Some(f))
    }

    pub fn par(&self, id: &str) -> Option<&Par> {
        self.pares.iter().find(|p| p.id == id)
    }

    /// El par que hace un pedido, si su clave es la acordada.
    pub fn autenticar(&self, origen: &str, clave: &str) -> Option<&Par> {
        self.par(origen).filter(|p| iguales(&p.clave, clave))
    }

    /// Las cabeceras con las que esta Semilla se presenta ante `par`.
    pub fn cabeceras(&self, par: &Par) -> Vec<(String, String)> {
        vec![("X-Federacion-Origen".into(), self.id.clone()), ("X-Clave-Federacion".into(), par.clave.clone())]
    }

    /// Llega un personaje desde la Semilla `par` para jugar en `mundo` de esta
    /// Semilla: un visitante, o uno propio que vuelve de viaje.
    /// Devuelve `{ok, pase, servidor: {ip, puerto, nombre, cert}}` o `{ok: false, motivo}`.
    pub fn llegada(&self, nexus: &Nexus, par: &Par, entrante: Map<String, Value>, mundo: &str) -> Value {
        let Some(entrante) = sanear(entrante) else {
            return json!({"ok": false, "motivo": "El personaje que llegó no es válido."});
        };
        let nombre = texto(entrante.get("nombre"), "");
        if !nombre_valido(&nombre) || !mundo_valido(mundo) {
            return json!({"ok": false, "motivo": "Nombre o mundo no válidos."});
        }
        let Some(servidor) = nexus.buscar_mundo(mundo) else {
            return json!({"ok": false, "motivo": format!("El mundo '{mundo}' de «{}» no está en línea.", self.nombre)});
        };
        if nexus.sesion(&nombre).is_some() {
            return json!({"ok": false, "motivo": format!("Ya hay alguien jugando como '{nombre}' en «{}».", self.nombre)});
        }
        let guardado = nexus.cargar_personaje(&nombre);
        let origen = guardado.as_ref().map(|g| texto(g.get("origen"), "")).unwrap_or_default();
        let personaje = match guardado {
            // Uno de los nuestros que vuelve de ese viaje.
            Some(g) if origen.is_empty() && texto(g.get("de_viaje"), "") == par.id => {
                let mut p = mezclar(g, &entrante, par.confianza);
                p.remove("de_viaje");
                println!("[Nexus] '{nombre}' vuelve de «{}» ({}).", par.id, nombre_confianza(par.confianza));
                p
            }
            Some(_) if origen.is_empty() => {
                return json!({"ok": false, "motivo": format!(
                    "Ya hay un personaje llamado '{nombre}' en «{}»: no puede entrar con ese nombre.", self.nombre)});
            }
            // Un visitante que ya estuvo aquí.
            Some(g) if origen == par.id => mezclar(g, &entrante, par.confianza),
            Some(_) => {
                return json!({"ok": false, "motivo": format!(
                    "El nombre '{nombre}' ya lo usa un visitante de otra Semilla en «{}».", self.nombre)});
            }
            // Un visitante nuevo.
            None => {
                let mut p = mezclar(Nexus::crear_personaje(&nombre), &entrante, par.confianza);
                p.insert("origen".into(), json!(par.id));
                println!("[Nexus] Llega '{nombre}', visitante de «{}» ({}).", par.id, nombre_confianza(par.confianza));
                p
            }
        };
        let mut personaje = personaje;
        personaje.insert("mundo".into(), json!(mundo));
        if let Some(v) = entrante.get("viene_de") {
            personaje.insert("viene_de".into(), v.clone());
        }
        if !nexus.guardar_personaje(&personaje, "") {
            return json!({"ok": false, "motivo": "No se pudo guardar el personaje."});
        }
        let pase = nexus.sesion_con_pase(&nombre, mundo);
        json!({"ok": true, "pase": pase, "servidor": {
            "ip": servidor.get("ip"), "puerto": servidor.get("puerto"), "nombre": servidor.get("nombre"),
            "cert": servidor.get("cert").cloned().unwrap_or(json!("")),
        }})
    }

    /// Otra Semilla pide de vuelta a uno de sus personajes que está aquí de
    /// visita (su dueño entró en casa con la contraseña). Si está jugando, no.
    pub fn devolver(&self, nexus: &Nexus, par: &Par, nombre: &str) -> Value {
        let Some(p) = nexus.cargar_personaje(nombre).filter(|p| texto(p.get("origen"), "") == par.id) else {
            return json!({"ok": false, "motivo": "No está aquí."});
        };
        if nexus.sesion(nombre).is_some() {
            return json!({"ok": false, "jugando": true, "motivo": format!("'{nombre}' está jugando ahora en «{}».", self.nombre)});
        }
        let mut p = p;
        p.remove("cuenta");
        json!({"ok": true, "personaje": p})
    }
}

fn nombre_confianza(c: Confianza) -> &'static str {
    match c {
        Confianza::Pasaporte => "confianza: pasaporte",
        Confianza::Completa => "confianza: completa",
    }
}

/// Lo que se acepta de `otro` sobre `base`, según la confianza.
/// - Siempre: marcas (el valor más alto), mundos visitados (la primera fecha y
///   las más visitas), logros y personas bloqueadas (todos).
/// - Con confianza completa, además: nivel, experiencia, inventario, equipo y misiones.
pub fn mezclar(mut base: Map<String, Value>, otro: &Map<String, Value>, confianza: Confianza) -> Map<String, Value> {
    let objeto = |p: &Map<String, Value>, k: &str| p.get(k).and_then(Value::as_object).cloned().unwrap_or_default();
    let mut marcas = objeto(&base, "marcas");
    for (k, v) in objeto(otro, "marcas") {
        let nuevo = v.as_f64().unwrap_or(0.0);
        if marcas.get(&k).and_then(Value::as_f64).is_none_or(|actual| nuevo > actual) {
            marcas.insert(k, v);
        }
    }
    let mut visitados = objeto(&base, "visitados");
    for (k, v) in objeto(otro, "visitados") {
        match visitados.get_mut(&k).and_then(Value::as_object_mut) {
            Some(actual) => {
                let veces = actual.get("veces").and_then(Value::as_i64).unwrap_or(1).max(v.get("veces").and_then(Value::as_i64).unwrap_or(1));
                actual.insert("veces".into(), json!(veces));
            }
            None => {
                visitados.insert(k, v);
            }
        }
    }
    let mut logros = objeto(&base, "logros");
    for (k, v) in objeto(otro, "logros") {
        logros.entry(k).or_insert(v);
    }
    let mut bloqueados: Vec<Value> = base.get("bloqueados").and_then(Value::as_array).cloned().unwrap_or_default();
    for b in otro.get("bloqueados").and_then(Value::as_array).into_iter().flatten() {
        let ya = bloqueados.iter().any(|x| x.as_str().zip(b.as_str()).is_some_and(|(x, b)| x.eq_ignore_ascii_case(b)));
        if !ya && bloqueados.len() < 100 {
            bloqueados.push(b.clone());
        }
    }
    base.insert("marcas".into(), Value::Object(marcas));
    base.insert("visitados".into(), Value::Object(visitados));
    base.insert("logros".into(), Value::Object(logros));
    base.insert("bloqueados".into(), Value::Array(bloqueados));
    if let Some(t) = otro.get("tono") {
        base.insert("tono".into(), t.clone());
    }
    if confianza == Confianza::Completa {
        for k in ["nivel", "experiencia", "inventario", "equipo", "misiones"] {
            if let Some(v) = otro.get(k) {
                base.insert(k.into(), v.clone());
            }
        }
    }
    sanear(base.clone()).unwrap_or(base)
}

#[cfg(test)]
mod pruebas {
    use super::*;

    fn carpeta(nombre: &str) -> PathBuf {
        let c = std::env::temp_dir().join(format!("federacion_{nombre}_{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&c);
        std::fs::create_dir_all(&c).unwrap();
        c
    }

    fn par(confianza: Confianza) -> Par {
        Par { id: "montana".into(), url: "https://x:1".into(), clave: "una-clave-de-par-larga".into(), cert: None, confianza }
    }

    #[test]
    fn destinos_y_configuracion() {
        assert_eq!(destino_federado("plaza@montana"), Some(("plaza".into(), "montana".into())));
        assert_eq!(destino_federado("plaza"), None);
        assert_eq!(destino_federado("pla za@montana"), None);
        assert_eq!(destino_federado("plaza@Montana"), None);
        let raiz = carpeta("config");
        assert!(Federacion::cargar(&raiz).unwrap().is_none());
        std::fs::write(raiz.join("federacion.json"), r#"{"id": "pradera", "semillas": [
            {"id": "montana", "url": "https://1.2.3.4:7800", "cert": "montana.crt", "clave": "una-clave-de-par-larga", "confianza": "completa"}]}"#).unwrap();
        let f = Federacion::cargar(&raiz).unwrap().unwrap();
        assert!(f.publico);
        let p = f.par("montana").unwrap();
        assert_eq!(p.confianza, Confianza::Completa);
        assert_eq!(p.cert.as_deref(), Some(raiz.join("montana.crt").as_path()));
        assert!(f.autenticar("montana", "una-clave-de-par-larga").is_some());
        assert!(f.autenticar("montana", "otra").is_none());
        std::fs::write(raiz.join("federacion.json"), r#"{"id": "pradera", "semillas": [{"id": "montana", "url": "https://x", "clave": "corta"}]}"#).unwrap();
        assert!(Federacion::cargar(&raiz).is_err());
        let _ = std::fs::remove_dir_all(&raiz);
    }

    #[test]
    fn mezclar_segun_la_confianza() {
        let mut casa = Nexus::crear_personaje("Kirito");
        casa.insert("nivel".into(), json!(10));
        casa.insert("marcas".into(), json!({"a/x": 1}));
        let fuera = json!({"formato": "semilla-personaje", "nombre": "Kirito", "nivel": 50, "inventario": {"espada": 1},
            "marcas": {"a/x": 3, "b/y": 1}, "logros": {"b/explorador": {"nombre": "Explorador", "fecha": "hoy"}}});
        let p = mezclar(casa.clone(), fuera.as_object().unwrap(), Confianza::Pasaporte);
        assert_eq!(p["nivel"], json!(10), "con pasaporte, el nivel no cambia");
        assert_eq!(p["marcas"], json!({"a/x": 3.0, "b/y": 1.0}));
        assert!(p["logros"].get("b/explorador").is_some());
        let p = mezclar(casa, fuera.as_object().unwrap(), Confianza::Completa);
        assert_eq!(p["nivel"], json!(50));
        assert_eq!(p["inventario"], json!({"espada": 1}));
    }

    #[test]
    fn visitantes_llegan_vuelven_y_no_se_hacen_pasar() {
        let raiz = carpeta("llegada");
        let mut n = Nexus::new(&raiz);
        n.registrar_mundo("plaza", "La plaza", "127.0.0.1", 7000, 0, "");
        let f = Federacion { id: "pradera".into(), nombre: "Pradera".into(), publico: true, pares: vec![par(Confianza::Pasaporte)], red: None };
        let visitante = json!({"formato": "semilla-personaje", "nombre": "Asuna", "nivel": 30, "marcas": {"m/z": 2}});
        let r = f.llegada(&n, f.par("montana").unwrap(), visitante.as_object().unwrap().clone(), "plaza");
        assert_eq!(r["ok"], json!(true), "{r}");
        assert_eq!(r["servidor"]["puerto"], json!(7000));
        let pase = r["pase"].as_str().unwrap().to_string();
        // Entra con el pase (sin contraseña); como visitante con pasaporte, empieza en nivel 1.
        let e = n.entrar_con_pase("Asuna", "", &pase, false, "plaza");
        assert_eq!(e["ok"], json!(true), "{e}");
        assert_eq!(e["personaje"]["nivel"], json!(1));
        assert_eq!(e["personaje"]["origen"], json!("montana"));
        assert_eq!(e["personaje"]["marcas"]["m/z"], json!(2.0));
        // El pase se gasta.
        assert_eq!(n.entrar_con_pase("Asuna", "", &pase, false, "plaza")["ok"], json!(false));
        // Nadie entra como el visitante con una contraseña.
        n.liberar_sesion("Asuna");
        let robo = n.entrar("Asuna", "secreta1", false, "plaza");
        assert_eq!(robo["ok"], json!(false));
        assert!(robo["motivo"].as_str().unwrap().contains("visitante"));
        // Un personaje local con el mismo nombre que uno que llega: no se pisa.
        assert_eq!(n.entrar("Kirito", "secreta1", false, "")["ok"], json!(true));
        let falso = json!({"formato": "semilla-personaje", "nombre": "Kirito"});
        assert_eq!(f.llegada(&n, f.par("montana").unwrap(), falso.as_object().unwrap().clone(), "plaza")["ok"], json!(false));
        // Uno propio que salió de viaje a «montana» vuelve con lo ganado (según la confianza).
        let mut k = n.cargar_personaje("Kirito").unwrap();
        k.insert("de_viaje".into(), json!("montana"));
        n.guardar_personaje(&k, "");
        let vuelve = json!({"formato": "semilla-personaje", "nombre": "Kirito", "nivel": 99, "logros": {"m/rey": {"nombre": "Rey"}}});
        let r = f.llegada(&n, f.par("montana").unwrap(), vuelve.as_object().unwrap().clone(), "plaza");
        assert_eq!(r["ok"], json!(true), "{r}");
        let k = n.cargar_personaje("Kirito").unwrap();
        assert_eq!(k["nivel"], json!(1));
        assert!(k["logros"].get("m/rey").is_some() && k.get("de_viaje").is_none());
        assert!(k.contains_key("cuenta"), "conserva su contraseña");
        // Mundo apagado: no se puede llegar.
        let r = f.llegada(&n, f.par("montana").unwrap(), visitante.as_object().unwrap().clone(), "cueva");
        assert_eq!(r["ok"], json!(false));
        let _ = std::fs::remove_dir_all(&raiz);
    }
}
