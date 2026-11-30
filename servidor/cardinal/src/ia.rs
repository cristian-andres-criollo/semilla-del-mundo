//! Conversación con IA local (Ollama) para los NPC, como `semilla/cardinal/ia.gd`.
//!
//! Es opcional: sin --ia está apagada y los NPC responden con su diálogo fijo.
//!   --ia / --ia=URL       activa la IA (por defecto http://127.0.0.1:11434)
//!   --ia-modelo=NOMBRE    modelo de Ollama (llama3.1:8b)
//!   --ia-espera=SEGUNDOS  cuánto se espera una respuesta (8)
//!
//! La IA solo conversa: no da objetos ni experiencia ni cambia misiones. Si
//! tarda, falla o está apagada, la respuesta es "" y Cardinal usa el diálogo
//! fijo del NPC: el juego nunca depende de Ollama. Las preguntas van en otro
//! hilo; las respuestas llegan en `respuestas()`.

use serde_json::{Value, json};
use std::collections::HashMap;
use std::io::{Read, Write};
use std::net::{TcpStream, ToSocketAddrs};
use std::sync::atomic::{AtomicUsize, Ordering};
use std::sync::mpsc::{Receiver, Sender, channel};
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};

pub const URL_POR_DEFECTO: &str = "http://127.0.0.1:11434";
pub const MODELO_POR_DEFECTO: &str = "llama3.1:8b";
const ESPERA_CALENTAR: f64 = 120.0;
pub const MAX_ENTRADA: usize = 120;
const MAX_RESPUESTA: usize = 320;
const MAX_TOKENS: u32 = 110;
const MAX_HISTORIAL: usize = 6;
const ESPERA_ENTRE: Duration = Duration::from_millis(2500);
const MAX_SIMULTANEAS: usize = 4;

/// La respuesta del NPC a lo que dijo un jugador ("" = usar el diálogo fijo).
pub struct Contestacion {
    pub id: u32,
    pub npc: String,
    pub texto: String,
    pub respuesta: String,
}

/// Un texto que el Cardinal encargó a la IA (por ejemplo, un encargo de un NPC).
pub struct Redaccion {
    pub etiqueta: String,
    pub texto: String,
}

pub struct Ia {
    pub activa: bool,
    url: String,
    modelo: String,
    espera: f64,
    historial: Arc<Mutex<HashMap<String, Vec<Value>>>>,
    ultima: HashMap<u32, Instant>,
    pendiente: Arc<Mutex<Vec<u32>>>,
    en_curso: Arc<AtomicUsize>,
    enviar: Sender<Contestacion>,
    recibir: Receiver<Contestacion>,
    enviar_redaccion: Sender<Redaccion>,
    recibir_redaccion: Receiver<Redaccion>,
}

/// Quita saltos de línea y caracteres de control, y recorta la longitud.
pub fn limpiar(texto: &str, largo: usize) -> String {
    let limpio: String = texto.chars().map(|c| if (c as u32) < 32 { ' ' } else { c }).collect();
    limpio.trim().chars().take(largo).collect()
}

/// Una línea corta y sin formato, cortada al final de una frase.
fn recortar(texto: &str) -> String {
    let mut t = limpiar(&texto.replace(['*', '#'], ""), 2000);
    while t.contains("  ") {
        t = t.replace("  ", " ");
    }
    let n = t.chars().count();
    if n >= 2 && ((t.starts_with('"') && t.ends_with('"')) || (t.starts_with('«') && t.ends_with('»'))) {
        t = t.chars().skip(1).take(n - 2).collect::<String>().trim().to_string();
    }
    if t.chars().count() > MAX_RESPUESTA {
        let corte: String = t.chars().take(MAX_RESPUESTA).collect();
        let fin = [". ", "! ", "? "].iter().filter_map(|p| corte.rfind(p)).max();
        t = match fin {
            Some(f) if corte[..f].chars().count() > 40 => corte[..f + 1].to_string(),
            _ => corte.trim().to_string() + "…",
        };
    }
    t
}

impl Ia {
    pub fn nueva(activa: bool, url: &str, modelo: &str, espera: f64) -> Ia {
        let mut url = url.trim().trim_end_matches('/').to_string();
        if url.is_empty() {
            url = URL_POR_DEFECTO.into();
        }
        let (enviar, recibir) = channel();
        let (enviar_redaccion, recibir_redaccion) = channel();
        let ia = Ia {
            activa,
            url,
            modelo: modelo.to_string(),
            espera: espera.clamp(1.0, 180.0),
            historial: Arc::new(Mutex::new(HashMap::new())),
            ultima: HashMap::new(),
            pendiente: Arc::new(Mutex::new(vec![])),
            en_curso: Arc::new(AtomicUsize::new(0)),
            enviar,
            recibir,
            enviar_redaccion,
            recibir_redaccion,
        };
        if ia.activa {
            println!("[IA] NPC con IA: modelo '{}' en {} (espera máxima {:.0} s).", ia.modelo, ia.url, ia.espera);
            ia.calentar();
        } else {
            println!("[IA] Apagada: los NPC usan su diálogo fijo (actívala con --ia).");
        }
        ia
    }

    /// Pide a Ollama que cargue el modelo ya, para que la primera pregunta no tarde.
    fn calentar(&self) {
        let (url, modelo) = (self.url.clone(), self.modelo.clone());
        std::thread::spawn(move || {
            let cuerpo = json!({"model": modelo, "prompt": "", "keep_alive": "15m", "stream": false});
            match pedir(&url, "/api/generate", &cuerpo, ESPERA_CALENTAR) {
                Some(_) => println!("[IA] Modelo '{modelo}' listo."),
                None => println!("[IA] No se pudo usar Ollama en {url} con '{modelo}'. Los NPC usarán su diálogo fijo hasta que responda."),
            }
        });
    }

    /// Límite por jugador: None si puede hablar ahora (y cuenta este turno), o el motivo.
    /// Se aplica también con la IA apagada.
    pub fn reservar_turno(&mut self, id: u32, ahora: Instant) -> Option<&'static str> {
        if self.pendiente.lock().unwrap().contains(&id) {
            return Some("Espera a que te respondan.");
        }
        if self.ultima.get(&id).is_some_and(|t| ahora.duration_since(*t) < ESPERA_ENTRE) {
            return Some("Espera un momento antes de volver a hablar.");
        }
        self.ultima.insert(id, ahora);
        None
    }

    /// Pregunta al modelo; la contestación llega más tarde (vacía si falla).
    pub fn preguntar(&mut self, id: u32, npc: &str, sistema: String, texto: &str) {
        if !self.activa || self.en_curso.load(Ordering::SeqCst) >= MAX_SIMULTANEAS {
            let _ = self.enviar.send(Contestacion { id, npc: npc.into(), texto: texto.into(), respuesta: String::new() });
            return;
        }
        let clave = format!("{id}|{npc}");
        let previo = self.historial.lock().unwrap().get(&clave).cloned().unwrap_or_default();
        let mut mensajes = vec![json!({"role": "system", "content": sistema})];
        mensajes.extend(previo.iter().cloned());
        mensajes.push(json!({"role": "user", "content": texto}));
        let cuerpo = json!({
            "model": self.modelo,
            "messages": mensajes,
            "stream": false,
            "keep_alive": "15m",
            "options": {"num_predict": MAX_TOKENS, "temperature": 0.7},
        });
        self.pendiente.lock().unwrap().push(id);
        self.en_curso.fetch_add(1, Ordering::SeqCst);
        let (url, espera, enviar) = (self.url.clone(), self.espera, self.enviar.clone());
        let (historial, pendiente, en_curso) = (self.historial.clone(), self.pendiente.clone(), self.en_curso.clone());
        let (npc, texto) = (npc.to_string(), texto.to_string());
        std::thread::spawn(move || {
            let datos = pedir(&url, "/api/chat", &cuerpo, espera);
            let respuesta = datos
                .and_then(|d| d.get("message").and_then(|m| m.get("content")).and_then(Value::as_str).map(recortar))
                .unwrap_or_default();
            if !respuesta.is_empty() {
                let mut nuevo = previo;
                nuevo.push(json!({"role": "user", "content": texto}));
                nuevo.push(json!({"role": "assistant", "content": respuesta}));
                let desde = nuevo.len().saturating_sub(MAX_HISTORIAL);
                historial.lock().unwrap().insert(clave, nuevo[desde..].to_vec());
            }
            en_curso.fetch_sub(1, Ordering::SeqCst);
            pendiente.lock().unwrap().retain(|p| *p != id);
            let _ = enviar.send(Contestacion { id, npc, texto, respuesta });
        });
    }

    /// Pide un texto en JSON (sin historial ni jugador esperando). Si la IA está
    /// apagada u ocupada no hace nada: quien lo pide ya tiene un texto propio.
    pub fn redactar(&mut self, etiqueta: &str, sistema: String, pedido: String) {
        if !self.activa || self.en_curso.load(Ordering::SeqCst) >= MAX_SIMULTANEAS {
            return;
        }
        let cuerpo = json!({
            "model": self.modelo,
            "messages": [{"role": "system", "content": sistema}, {"role": "user", "content": pedido}],
            "stream": false,
            "format": "json",
            "keep_alive": "15m",
            "options": {"num_predict": 200, "temperature": 0.8},
        });
        self.en_curso.fetch_add(1, Ordering::SeqCst);
        let (url, espera, enviar, en_curso) = (self.url.clone(), (self.espera * 3.0).max(30.0), self.enviar_redaccion.clone(), self.en_curso.clone());
        let etiqueta = etiqueta.to_string();
        std::thread::spawn(move || {
            let texto = pedir(&url, "/api/chat", &cuerpo, espera)
                .and_then(|d| d.get("message").and_then(|m| m.get("content")).and_then(Value::as_str).map(String::from))
                .unwrap_or_default();
            en_curso.fetch_sub(1, Ordering::SeqCst);
            let _ = enviar.send(Redaccion { etiqueta, texto });
        });
    }

    pub fn redacciones(&mut self) -> Vec<Redaccion> {
        self.recibir_redaccion.try_iter().collect()
    }

    pub fn respuestas(&mut self) -> Vec<Contestacion> {
        self.recibir.try_iter().collect()
    }

    /// El jugador se fue: se olvida su conversación.
    pub fn olvidar(&mut self, id: u32) {
        self.ultima.remove(&id);
        self.pendiente.lock().unwrap().retain(|p| *p != id);
        let prefijo = format!("{id}|");
        self.historial.lock().unwrap().retain(|k, _| !k.starts_with(&prefijo));
    }
}

/// POST JSON por HTTP con un límite de tiempo. None si falla (y lo cuenta en la consola).
fn pedir(url: &str, ruta: &str, cuerpo: &Value, segundos: f64) -> Option<Map> {
    match intentar(url, ruta, cuerpo, segundos) {
        Ok(v) => Some(v),
        Err(motivo) => {
            println!("[IA] Ollama no respondió ({motivo}).");
            None
        }
    }
}

type Map = serde_json::Map<String, Value>;

fn intentar(url: &str, ruta: &str, cuerpo: &Value, segundos: f64) -> Result<Map, String> {
    let limite = Instant::now() + Duration::from_secs_f64(segundos);
    let tarde = || format!("tardó más de {segundos:.0} s");
    let Some(resto) = url.strip_prefix("http://") else {
        return Err("solo se admite http:// (Ollama en tu red)".into());
    };
    let anfitrion = resto.split('/').next().unwrap_or("");
    let direccion = anfitrion
        .to_socket_addrs()
        .or_else(|_| format!("{anfitrion}:80").to_socket_addrs())
        .map_err(|e| e.to_string())?
        .next()
        .ok_or("dirección desconocida")?;
    let mut tcp = TcpStream::connect_timeout(&direccion, Duration::from_secs_f64(segundos.min(10.0)))
        .map_err(|e| format!("error {}", e.kind()))?;
    let texto = cuerpo.to_string();
    let pedido = format!(
        "POST {ruta} HTTP/1.1\r\nHost: {anfitrion}\r\nContent-Type: application/json\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{texto}",
        texto.len()
    );
    tcp.write_all(pedido.as_bytes()).map_err(|e| e.to_string())?;
    let mut respuesta = vec![];
    let mut trozo = [0u8; 16384];
    loop {
        let queda = limite.saturating_duration_since(Instant::now());
        if queda.is_zero() {
            return Err(tarde());
        }
        tcp.set_read_timeout(Some(queda)).ok();
        match tcp.read(&mut trozo) {
            Ok(0) => break,
            Ok(n) => respuesta.extend_from_slice(&trozo[..n]),
            Err(e) if matches!(e.kind(), std::io::ErrorKind::WouldBlock | std::io::ErrorKind::TimedOut) => return Err(tarde()),
            Err(e) => return Err(e.to_string()),
        }
        if respuesta.len() > 4 * 1024 * 1024 {
            return Err("respuesta demasiado grande".into());
        }
        if respuesta_completa(&respuesta) {
            break; // ya llegó todo lo anunciado (el servidor puede dejar la conexión abierta)
        }
    }
    let fin = respuesta.windows(4).position(|w| w == b"\r\n\r\n").ok_or("respuesta incompleta")?;
    let cabeza = String::from_utf8_lossy(&respuesta[..fin]).to_lowercase();
    let codigo: u32 = cabeza.split_whitespace().nth(1).and_then(|c| c.parse().ok()).unwrap_or(0);
    if codigo != 200 {
        return Err(format!("HTTP {codigo}"));
    }
    let mut cuerpo = respuesta[fin + 4..].to_vec();
    if cabeza.contains("transfer-encoding: chunked") {
        cuerpo = deshacer_trozos(&cuerpo);
    }
    match serde_json::from_slice::<Value>(&cuerpo) {
        Ok(Value::Object(m)) => Ok(m),
        _ => Err("respuesta inválida".into()),
    }
}

/// ¿Llegó la respuesta entera? (cabeceras y los Content-Length bytes del cuerpo)
pub fn respuesta_completa(datos: &[u8]) -> bool {
    let Some(fin) = datos.windows(4).position(|w| w == b"\r\n\r\n") else { return false };
    let cabeza = String::from_utf8_lossy(&datos[..fin]).to_lowercase();
    let largo = cabeza
        .lines()
        .find_map(|l| l.strip_prefix("content-length:"))
        .and_then(|v| v.trim().parse::<usize>().ok());
    largo.is_some_and(|l| datos.len() - (fin + 4) >= l)
}

fn deshacer_trozos(datos: &[u8]) -> Vec<u8> {
    let mut salida = vec![];
    let mut i = 0;
    while let Some(fin) = datos[i..].windows(2).position(|w| w == b"\r\n") {
        let largo = usize::from_str_radix(String::from_utf8_lossy(&datos[i..i + fin]).trim(), 16).unwrap_or(0);
        i += fin + 2;
        if largo == 0 || i + largo > datos.len() {
            break;
        }
        salida.extend_from_slice(&datos[i..i + largo]);
        i += largo + 2;
    }
    salida
}

#[cfg(test)]
mod pruebas {
    use super::*;

    #[test]
    fn recorta_y_limpia() {
        assert_eq!(recortar("  \"**Hola**, viajero.\"  "), "Hola, viajero.");
        assert_eq!(recortar("Uno\n\ndos   tres"), "Uno dos tres");
        let largo = "Esta es una frase bastante larga para el NPC. ".repeat(20);
        let r = recortar(&largo);
        assert!(r.chars().count() <= MAX_RESPUESTA && r.ends_with('.'), "{r}");
        assert_eq!(limpiar("a\u{7}b", 10), "a b");
        assert_eq!(deshacer_trozos(b"4\r\nHola\r\n3\r\n!!!\r\n0\r\n\r\n"), b"Hola!!!");
        assert!(respuesta_completa(b"HTTP/1.1 200 OK\r\nContent-Length: 2\r\n\r\n{}"));
        assert!(!respuesta_completa(b"HTTP/1.1 200 OK\r\nContent-Length: 5\r\n\r\n{}"));
    }
}
