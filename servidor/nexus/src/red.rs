//! La red de la Semilla (S29, especificacion/red.md): un Nexus **índice** junta los directorios públicos de las
//! Semillas que se anuncian en él, sin que sus dueños tengan que conocerse. Para anunciarse, una Semilla da su
//! dirección y su certificado; el índice le pide su directorio por TLS con ESE certificado (así prueba que la
//! controla) y después la revisa cada tanto: su **reputación** (0 a 100) sale de qué tan seguido responde, de su
//! antigüedad y de los reportes de los jugadores.

use crate::datos::texto;
use serde_json::{Map, Value, json};
use std::collections::{BTreeMap, VecDeque};
use std::path::{Path, PathBuf};

/// Revisiones que cuentan para la reputación (las últimas).
pub const REVISIONES: usize = 48;
pub const MAX_SEMILLAS: usize = 1000;
/// Sin responder en tanto tiempo, la Semilla sale de la red (segundos).
pub const OLVIDO_S: u64 = 7 * 86400;
const DIA: u64 = 86400;

#[derive(Clone, Debug, Default)]
pub struct Inscrita {
    pub id: String,
    pub nombre: String,
    pub url: String,
    pub cert: String,
    pub mundos: Vec<Value>,
    pub desde: u64,
    pub visto: u64,
    pub revisiones: VecDeque<bool>,
    /// Quién la reportó (ip → cuándo y por qué).
    pub reportes: BTreeMap<String, (u64, String)>,
}

/// La reputación de 0 a 100: la parte de las revisiones en que respondió, por un factor de antigüedad (una Semilla
/// de menos de una semana no llega a 100: de 1/7 el primer día a 7/7 a la semana) y −10 por cada persona distinta que
/// la reportó en los últimos 7 días.
pub fn reputacion(aciertos: usize, revisiones: usize, dias: u64, reportes: usize) -> u32 {
    if revisiones == 0 {
        return 0;
    }
    let base = 100.0 * aciertos as f64 / revisiones as f64;
    let edad = ((dias + 1) as f64 / 7.0).min(1.0);
    ((base * edad).round() as i64 - 10 * reportes as i64).clamp(0, 100) as u32
}

impl Inscrita {
    pub fn reputacion(&self, ahora: u64) -> u32 {
        let aciertos = self.revisiones.iter().filter(|x| **x).count();
        let recientes = self.reportes.values().filter(|(t, _)| ahora.saturating_sub(*t) < 7 * DIA).count();
        reputacion(aciertos, self.revisiones.len(), ahora.saturating_sub(self.desde) / DIA, recientes)
    }

    fn revisada(&mut self, d: Option<&Value>, ahora: u64) {
        let ok = d.is_some();
        if let Some(d) = d {
            self.nombre = texto(d.get("nombre"), &self.id).chars().take(80).collect();
            self.mundos = d.get("mundos").and_then(Value::as_array).cloned().unwrap_or_default().into_iter().take(200).collect();
            self.visto = ahora;
        }
        self.revisiones.push_back(ok);
        while self.revisiones.len() > REVISIONES {
            self.revisiones.pop_front();
        }
    }
}

/// Si una respuesta es el directorio propio de una Semilla válido; devuelve su id.
pub fn directorio_valido(d: &Value) -> Option<String> {
    let id = texto(d.get("id"), "");
    (d.get("formato") == Some(&json!("semilla-directorio")) && crate::datos::semilla_valida(&id)).then_some(id)
}

#[derive(Default)]
pub struct Red {
    ruta: Option<PathBuf>,
    pub semillas: BTreeMap<String, Inscrita>,
}

impl Red {
    /// Lee `red.json` de la carpeta del Nexus índice.
    pub fn cargar(raiz: &Path) -> Red {
        let ruta = raiz.join("red.json");
        let mut red = Red { ruta: Some(ruta.clone()), semillas: BTreeMap::new() };
        let Some(Value::Object(m)) = std::fs::read_to_string(&ruta).ok().and_then(|t| serde_json::from_str(&t).ok()) else {
            return red;
        };
        for (id, s) in m {
            let n = |k: &str| s.get(k).and_then(Value::as_u64).unwrap_or(0);
            let revisiones = s.get("revisiones").and_then(Value::as_array).into_iter().flatten().filter_map(Value::as_bool).collect();
            let reportes = s.get("reportes").and_then(Value::as_object).into_iter().flatten()
                .map(|(ip, r)| (ip.clone(), (r.get("fecha").and_then(Value::as_u64).unwrap_or(0), texto(r.get("motivo"), "")))).collect();
            red.semillas.insert(id.clone(), Inscrita {
                id: id.clone(), nombre: texto(s.get("nombre"), &id), url: texto(s.get("url"), ""), cert: texto(s.get("cert"), ""),
                mundos: s.get("mundos").and_then(Value::as_array).cloned().unwrap_or_default(), desde: n("desde"), visto: n("visto"),
                revisiones, reportes,
            });
        }
        red
    }

    pub fn guardar(&self) {
        let Some(ruta) = &self.ruta else { return };
        let m: Map<String, Value> = self.semillas.iter().map(|(id, s)| (id.clone(), json!({
            "nombre": s.nombre, "url": s.url, "cert": s.cert, "mundos": s.mundos, "desde": s.desde, "visto": s.visto,
            "revisiones": s.revisiones.iter().collect::<Vec<_>>(),
            "reportes": s.reportes.iter().map(|(ip, (t, m))| (ip.clone(), json!({"fecha": t, "motivo": m}))).collect::<Map<String, Value>>(),
        }))).collect();
        let temporal = ruta.with_extension("json.tmp");
        if std::fs::write(&temporal, Value::Object(m).to_string()).is_ok() {
            let _ = std::fs::rename(temporal, ruta);
        }
    }

    /// Una Semilla se anuncia: `directorio` es lo que respondió su Nexus en `url` con el certificado `cert`
    /// (None si no respondió o no lo verificó). Devuelve la respuesta para quien se anuncia.
    pub fn anunciar(&mut self, url: &str, cert: &str, directorio: Option<&Value>, ahora: u64) -> Value {
        let Some(d) = directorio else {
            return json!({"ok": false, "motivo": "No se pudo leer el directorio de tu Semilla en esa dirección con ese certificado (¿es pública y se llega desde internet?)."});
        };
        let Some(id) = directorio_valido(d) else {
            return json!({"ok": false, "motivo": "Esa dirección no responde con el directorio de una Semilla."});
        };
        if let Some(antes) = self.semillas.get(&id) {
            if antes.cert != cert && !antes.cert.is_empty() {
                return json!({"ok": false, "motivo": format!("Ya hay en la red una Semilla «{id}» con otro certificado.")});
            }
        } else if self.semillas.len() >= MAX_SEMILLAS {
            return json!({"ok": false, "motivo": "La red está llena en este índice."});
        }
        let s = self.semillas.entry(id.clone()).or_insert_with(|| Inscrita { id: id.clone(), desde: ahora, ..Default::default() });
        s.url = url.to_string();
        s.cert = cert.to_string();
        s.revisada(Some(d), ahora);
        let reputacion = s.reputacion(ahora);
        self.guardar();
        json!({"ok": true, "id": id, "reputacion": reputacion})
    }

    /// El resultado de revisar una Semilla (su directorio, o None si no respondió); las que llevan una semana sin
    /// responder salen de la red.
    pub fn revisada(&mut self, id: &str, directorio: Option<&Value>, ahora: u64) {
        let d = directorio.filter(|d| directorio_valido(d).as_deref() == Some(id));
        if let Some(s) = self.semillas.get_mut(id) {
            s.revisada(d, ahora);
        }
        self.semillas.retain(|_, s| ahora.saturating_sub(s.visto) < OLVIDO_S);
        self.guardar();
    }

    /// Un jugador reporta una Semilla (una vez por persona y por Semilla cada 7 días).
    pub fn reportar(&mut self, id: &str, ip: &str, motivo: &str, ahora: u64) -> Value {
        let Some(s) = self.semillas.get_mut(id) else {
            return json!({"ok": false, "motivo": "No hay en la red una Semilla con ese id."});
        };
        if s.reportes.get(ip).is_some_and(|(t, _)| ahora.saturating_sub(*t) < 7 * DIA) {
            return json!({"ok": false, "motivo": "Ya reportaste esta Semilla esta semana."});
        }
        s.reportes.insert(ip.to_string(), (ahora, motivo.chars().take(200).collect()));
        let reputacion = s.reputacion(ahora);
        self.guardar();
        json!({"ok": true, "reputacion": reputacion})
    }

    /// `GET /red`: todas las Semillas, de la mejor reputación a la peor, con sus mundos (y el certificado de cada
    /// mundo, como en el directorio) y el certificado de su Nexus.
    pub fn lista(&self, ahora: u64) -> Value {
        let mut semillas: Vec<(u32, &Inscrita)> = self.semillas.values().map(|s| (s.reputacion(ahora), s)).collect();
        semillas.sort_by(|a, b| b.0.cmp(&a.0).then(a.1.nombre.cmp(&b.1.nombre)));
        let lista: Vec<Value> = semillas.into_iter().map(|(r, s)| json!({
            "id": s.id, "nombre": s.nombre, "url": s.url, "cert": s.cert, "reputacion": r,
            "en_linea": s.revisiones.back() == Some(&true), "desde": s.desde, "mundos": s.mundos,
        })).collect();
        json!({"ok": true, "formato": "semilla-red", "version": 1, "semillas": lista})
    }
}

#[cfg(test)]
mod pruebas {
    use super::*;

    fn dir(id: &str) -> Value {
        json!({"ok": true, "formato": "semilla-directorio", "version": 1, "id": id, "nombre": format!("Semilla {id}"),
               "mundos": [{"id": "plaza", "destino": format!("plaza@{id}")}]})
    }

    #[test]
    fn reputacion_y_reportes() {
        assert_eq!(reputacion(0, 0, 100, 0), 0);
        assert_eq!(reputacion(1, 1, 0, 0), 14);
        assert_eq!(reputacion(48, 48, 6, 0), 100);
        assert_eq!(reputacion(24, 48, 30, 0), 50);
        assert_eq!(reputacion(48, 48, 30, 3), 70);
        assert_eq!(reputacion(1, 48, 30, 5), 0);
    }

    #[test]
    fn anunciar_revisar_reportar() {
        let mut red = Red::default();
        assert_eq!(red.anunciar("https://a:1", "CERT-A", None, 1000)["ok"], json!(false));
        assert_eq!(red.anunciar("https://a:1", "CERT-A", Some(&json!({"formato": "otra"})), 1000)["ok"], json!(false));
        let r = red.anunciar("https://a:1", "CERT-A", Some(&dir("pradera")), 1000);
        assert_eq!(r["ok"], json!(true));
        assert_eq!(r["id"], json!("pradera"));
        // Otro que dice ser «pradera» con otro certificado no la reemplaza.
        let r = red.anunciar("https://falsa:1", "CERT-FALSO", Some(&dir("pradera")), 1001);
        assert_eq!(r["ok"], json!(false));
        assert_eq!(red.semillas["pradera"].url, "https://a:1");
        // La misma, con el mismo certificado, puede cambiar de dirección.
        assert_eq!(red.anunciar("https://nueva:1", "CERT-A", Some(&dir("pradera")), 1002)["ok"], json!(true));
        assert_eq!(red.semillas["pradera"].url, "https://nueva:1");
        red.anunciar("https://m:1", "CERT-M", Some(&dir("montana")), 1003);
        // Revisiones: la montaña deja de responder.
        for t in 0..10 {
            red.revisada("pradera", Some(&dir("pradera")), 2000 + t);
            red.revisada("montana", None, 2000 + t);
        }
        let l = red.lista(3000);
        assert_eq!(l["formato"], json!("semilla-red"));
        assert_eq!(l["semillas"][0]["id"], json!("pradera"));
        assert_eq!(l["semillas"][1]["en_linea"], json!(false));
        assert!(l["semillas"][0]["reputacion"].as_u64() > l["semillas"][1]["reputacion"].as_u64());
        // Reportes: una vez por persona por semana.
        assert_eq!(red.reportar("pradera", "1.2.3.4", "estafa", 3000)["ok"], json!(true));
        assert_eq!(red.reportar("pradera", "1.2.3.4", "otra vez", 3001)["ok"], json!(false));
        assert_eq!(red.reportar("nadie", "1.2.3.4", "x", 3001)["ok"], json!(false));
        // Una semana sin responder: sale de la red.
        red.revisada("pradera", Some(&dir("pradera")), 2000 + OLVIDO_S);
        assert!(!red.semillas.contains_key("montana"));
    }
}
