//! Conversación con IA para los NPC, como `semilla/cardinal/ia.gd`.
//!
//! Cardinal prueba una **cadena de proveedores** en orden y pasa al siguiente si
//! uno falla, se queda sin cupo (HTTP 429) o tarda; si todos fallan, el NPC usa su
//! diálogo fijo. Los proveedores en internet usan la API compatible con OpenAI y
//! tienen un plan gratis; sus claves se leen de variables de entorno del servidor
//! (nunca viajan a los jugadores):
//!   groq        GROQ_API_KEY        (https://console.groq.com/keys)
//!   openrouter  OPENROUTER_API_KEY  (modelos «:free»)
//!   gemini      GEMINI_API_KEY      (Google AI Studio)
//!   ollama      local, sin clave: se activa con --ia / --ia=URL
//! Opciones:
//!   --ia / --ia=URL             activa Ollama (por defecto http://127.0.0.1:11434)
//!   --ia-modelo=NOMBRE          modelo de Ollama (llama3.1:8b)
//!   --ia-orden=a,b,c            orden de la cadena (groq,openrouter,gemini,ollama)
//!   --ia-modelo-groq=…, --ia-modelo-openrouter=…, --ia-modelo-gemini=…
//!   --ia-url-groq=…  (y las demás): otra dirección compatible con OpenAI
//!   --ia-espera=SEGUNDOS        espera máxima por respuesta, para toda la cadena (8)
//!
//! La IA solo conversa: no da objetos ni experiencia ni cambia misiones. Las
//! preguntas van en otro hilo; las respuestas llegan en `respuestas()`.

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
pub const ORDEN_POR_DEFECTO: &str = "groq,openrouter,gemini,ollama";
/// Proveedores en internet: nombre, variable con la clave, dirección y modelo por defecto.
const EXTERNOS: [(&str, &str, &str, &str); 3] = [
    ("groq", "GROQ_API_KEY", "https://api.groq.com/openai/v1/chat/completions", "llama-3.1-8b-instant"),
    ("openrouter", "OPENROUTER_API_KEY", "https://openrouter.ai/api/v1/chat/completions", "meta-llama/llama-3.3-70b-instruct:free"),
    ("gemini", "GEMINI_API_KEY", "https://generativelanguage.googleapis.com/v1beta/openai/chat/completions", "gemini-2.5-flash"),
];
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

/// Un proveedor de la cadena.
#[derive(Clone, Debug)]
pub struct Proveedor {
    pub nombre: String,
    /// true: API compatible con OpenAI (/chat/completions); false: Ollama (/api/chat).
    pub openai: bool,
    pub url: String,
    pub modelo: String,
    pub clave: String,
}

/// Arma la cadena a partir de las opciones (`valor`) y las variables de entorno (`entorno`).
/// Un proveedor en internet sin clave no entra; Ollama entra solo con --ia.
pub fn proveedores_desde(valor: impl Fn(&str) -> Option<String>, tiene: impl Fn(&str) -> bool, entorno: impl Fn(&str) -> Option<String>) -> Vec<Proveedor> {
    let orden = valor("ia-orden").unwrap_or_else(|| ORDEN_POR_DEFECTO.into());
    let mut lista = vec![];
    for nombre in orden.split(',').map(|n| n.trim().to_lowercase()) {
        if lista.iter().any(|p: &Proveedor| p.nombre == nombre) {
            continue;
        }
        if nombre == "ollama" {
            if tiene("ia") {
                let url = valor("ia").filter(|u| !u.trim().is_empty()).unwrap_or_else(|| URL_POR_DEFECTO.into());
                lista.push(Proveedor {
                    nombre,
                    openai: false,
                    url: url.trim().trim_end_matches('/').to_string(),
                    modelo: valor("ia-modelo").unwrap_or_else(|| MODELO_POR_DEFECTO.into()),
                    clave: String::new(),
                });
            }
            continue;
        }
        let Some((_, variable, url, modelo)) = EXTERNOS.iter().find(|e| e.0 == nombre) else {
            println!("[IA] Proveedor desconocido en --ia-orden: '{nombre}' (hay: {ORDEN_POR_DEFECTO}).");
            continue;
        };
        let clave = entorno(variable).map(|c| c.trim().to_string()).unwrap_or_default();
        if clave.is_empty() {
            continue;
        }
        lista.push(Proveedor {
            url: valor(&format!("ia-url-{nombre}")).unwrap_or_else(|| url.to_string()),
            modelo: valor(&format!("ia-modelo-{nombre}")).unwrap_or_else(|| modelo.to_string()),
            nombre,
            openai: true,
            clave,
        });
    }
    lista
}

pub struct Ia {
    pub activa: bool,
    proveedores: Arc<Vec<Proveedor>>,
    /// Proveedor → hasta cuándo no se le pregunta (tras un fallo, sin cupo o clave mala).
    castigo: Arc<Mutex<HashMap<String, Instant>>>,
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
    /// Solo Ollama (o apagada): como antes de la cadena.
    #[cfg(test)]
    pub fn nueva(activa: bool, url: &str, modelo: &str, espera: f64) -> Ia {
        let proveedores = if activa {
            proveedores_desde(
                |k| match k {
                    "ia" => Some(url.to_string()),
                    "ia-modelo" => Some(modelo.to_string()),
                    "ia-orden" => Some("ollama".into()),
                    _ => None,
                },
                |k| k == "ia",
                |_| None,
            )
        } else {
            vec![]
        };
        Ia::con_proveedores(proveedores, espera)
    }

    pub fn con_proveedores(proveedores: Vec<Proveedor>, espera: f64) -> Ia {
        let (enviar, recibir) = channel();
        let (enviar_redaccion, recibir_redaccion) = channel();
        let ia = Ia {
            activa: !proveedores.is_empty(),
            proveedores: Arc::new(proveedores),
            castigo: Arc::new(Mutex::new(HashMap::new())),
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
            let cadena: Vec<String> = ia.proveedores.iter().map(|p| format!("{} ({})", p.nombre, p.modelo)).collect();
            println!("[IA] NPC con IA: {} → diálogo fijo (espera máxima {:.0} s).", cadena.join(" → "), ia.espera);
            ia.calentar();
        } else {
            println!("[IA] Apagada: los NPC usan su diálogo fijo (actívala con una clave de Groq, OpenRouter o Gemini, o con --ia para Ollama).");
        }
        ia
    }

    /// Pide a Ollama (si está en la cadena) que cargue el modelo ya, para que la
    /// primera pregunta no tarde.
    fn calentar(&self) {
        let Some(p) = self.proveedores.iter().find(|p| !p.openai).cloned() else { return };
        std::thread::spawn(move || {
            let cuerpo = json!({"model": p.modelo, "prompt": "", "keep_alive": "15m", "stream": false});
            match intentar(&format!("{}/api/generate", p.url), &cuerpo, "", ESPERA_CALENTAR) {
                Ok(_) => println!("[IA] Modelo '{}' de Ollama listo.", p.modelo),
                Err(motivo) => println!("[IA] No se pudo usar Ollama en {} con '{}' ({motivo}).", p.url, p.modelo),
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
        self.pendiente.lock().unwrap().push(id);
        self.en_curso.fetch_add(1, Ordering::SeqCst);
        let (proveedores, castigo, espera, enviar) = (self.proveedores.clone(), self.castigo.clone(), self.espera, self.enviar.clone());
        let (historial, pendiente, en_curso) = (self.historial.clone(), self.pendiente.clone(), self.en_curso.clone());
        let (npc, texto) = (npc.to_string(), texto.to_string());
        std::thread::spawn(move || {
            let respuesta = conversar(&proveedores, &castigo, &mensajes, MAX_TOKENS, 0.7, false, espera)
                .map(|t| recortar(&t))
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
        let mensajes = vec![json!({"role": "system", "content": sistema}), json!({"role": "user", "content": pedido})];
        self.en_curso.fetch_add(1, Ordering::SeqCst);
        let (proveedores, castigo) = (self.proveedores.clone(), self.castigo.clone());
        let (espera, enviar, en_curso) = ((self.espera * 3.0).max(30.0), self.enviar_redaccion.clone(), self.en_curso.clone());
        let etiqueta = etiqueta.to_string();
        std::thread::spawn(move || {
            let texto = conversar(&proveedores, &castigo, &mensajes, 200, 0.8, true, espera).unwrap_or_default();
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

/// Recorre la cadena: el primer proveedor que contesta gana. Cada uno tiene como
/// mucho el 60 % de la espera que queda, para que haya tiempo de probar el siguiente.
/// Un proveedor que falla se salta un rato (sin cupo: 60 s; clave mala: 10 min).
fn conversar(
    proveedores: &[Proveedor],
    castigo: &Mutex<HashMap<String, Instant>>,
    mensajes: &[Value],
    max_tokens: u32,
    temperatura: f64,
    json_salida: bool,
    espera: f64,
) -> Option<String> {
    let limite = Instant::now() + Duration::from_secs_f64(espera);
    for (i, p) in proveedores.iter().enumerate() {
        if castigo.lock().unwrap().get(&p.nombre).is_some_and(|hasta| Instant::now() < *hasta) {
            continue;
        }
        let queda = limite.saturating_duration_since(Instant::now()).as_secs_f64();
        if queda < 0.5 {
            break;
        }
        let ultimo = i + 1 == proveedores.len();
        let segundos = if ultimo { queda } else { (queda * 0.6).max(2.0_f64.min(queda)) };
        let (url, cuerpo) = if p.openai {
            let mut c = json!({"model": p.modelo, "messages": mensajes, "max_tokens": max_tokens, "temperature": temperatura});
            if json_salida {
                c["response_format"] = json!({"type": "json_object"});
            }
            (p.url.clone(), c)
        } else {
            let mut c = json!({
                "model": p.modelo, "messages": mensajes, "stream": false, "keep_alive": "15m",
                "options": {"num_predict": max_tokens, "temperature": temperatura},
            });
            if json_salida {
                c["format"] = json!("json");
            }
            (format!("{}/api/chat", p.url), c)
        };
        match intentar(&url, &cuerpo, &p.clave, segundos) {
            Ok(datos) => {
                let texto = if p.openai {
                    datos.get("choices").and_then(|c| c.get(0)).and_then(|c| c.get("message")).and_then(|m| m.get("content"))
                } else {
                    datos.get("message").and_then(|m| m.get("content"))
                }
                .and_then(Value::as_str)
                .unwrap_or_default()
                .trim()
                .to_string();
                if !texto.is_empty() {
                    return Some(texto);
                }
                println!("[IA] {} respondió vacío; se prueba el siguiente.", p.nombre);
            }
            Err(motivo) => {
                let pausa = if motivo.contains("HTTP 401") || motivo.contains("HTTP 403") {
                    println!("[IA] {} rechazó la clave ({motivo}): revisa la variable de su clave. Se salta 10 min.", p.nombre);
                    600
                } else if motivo.contains("HTTP 429") {
                    println!("[IA] {} sin cupo por ahora ({motivo}): se salta 60 s.", p.nombre);
                    60
                } else {
                    println!("[IA] {} no respondió ({motivo}); se prueba el siguiente.", p.nombre);
                    15
                };
                castigo.lock().unwrap().insert(p.nombre.clone(), Instant::now() + Duration::from_secs(pausa));
            }
        }
    }
    None
}

type Map = serde_json::Map<String, Value>;

/// Un flujo de bytes de ida y vuelta: TCP, o TLS sobre TCP.
trait Flujo: Read + Write {}
impl<T: Read + Write> Flujo for T {}

/// POST JSON por http:// o https:// (con las autoridades reconocidas) con un límite
/// de tiempo. `clave`: va como «Authorization: Bearer» si no está vacía.
fn intentar(url: &str, cuerpo: &Value, clave: &str, segundos: f64) -> Result<Map, String> {
    let limite = Instant::now() + Duration::from_secs_f64(segundos);
    let tarde = || format!("tardó más de {segundos:.0} s");
    let (https, resto) = match url.split_once("://") {
        Some(("https", r)) => (true, r),
        Some(("http", r)) => (false, r),
        _ => return Err(format!("dirección no válida: {url}")),
    };
    let (anfitrion, ruta) = match resto.find('/') {
        Some(i) => (&resto[..i], &resto[i..]),
        None => (resto, "/"),
    };
    let (host, puerto) = match anfitrion.rsplit_once(':') {
        Some((h, p)) if !h.ends_with(']') || anfitrion.starts_with('[') => match p.parse::<u16>() {
            Ok(n) => (h.trim_matches(['[', ']']).to_string(), n),
            Err(_) => (anfitrion.trim_matches(['[', ']']).to_string(), if https { 443 } else { 80 }),
        },
        _ => (anfitrion.trim_matches(['[', ']']).to_string(), if https { 443 } else { 80 }),
    };
    let direccion = (host.as_str(), puerto)
        .to_socket_addrs()
        .map_err(|e| e.to_string())?
        .next()
        .ok_or("dirección desconocida")?;
    let tcp = TcpStream::connect_timeout(&direccion, Duration::from_secs_f64(segundos.min(10.0)))
        .map_err(|e| format!("error {}", e.kind()))?;
    // Lecturas cortas: así se revisa el límite de tiempo entre una y otra.
    tcp.set_read_timeout(Some(Duration::from_millis(250))).ok();
    tcp.set_write_timeout(Some(Duration::from_secs_f64(segundos.min(10.0)))).ok();
    let mut flujo: Box<dyn Flujo> = if https {
        let proveedor = Arc::new(rustls::crypto::ring::default_provider());
        let raices = rustls::RootCertStore { roots: webpki_roots::TLS_SERVER_ROOTS.to_vec() };
        let config = rustls::ClientConfig::builder_with_provider(proveedor)
            .with_safe_default_protocol_versions()
            .map_err(|e| e.to_string())?
            .with_root_certificates(raices)
            .with_no_client_auth();
        let nombre = rustls::pki_types::ServerName::try_from(host.clone()).map_err(|e| e.to_string())?;
        let conexion = rustls::ClientConnection::new(Arc::new(config), nombre).map_err(|e| e.to_string())?;
        Box::new(rustls::StreamOwned::new(conexion, tcp))
    } else {
        Box::new(tcp)
    };
    let texto = cuerpo.to_string();
    let autorizacion = if clave.is_empty() { String::new() } else { format!("Authorization: Bearer {clave}\r\n") };
    let pedido = format!(
        "POST {ruta} HTTP/1.1\r\nHost: {anfitrion}\r\nContent-Type: application/json\r\nUser-Agent: semilla-cardinal\r\n{autorizacion}Content-Length: {}\r\nConnection: close\r\n\r\n{texto}",
        texto.len()
    );
    flujo.write_all(pedido.as_bytes()).map_err(|e| e.to_string())?;
    flujo.flush().ok();
    let mut respuesta = vec![];
    let mut trozo = [0u8; 16384];
    loop {
        if Instant::now() >= limite {
            return Err(tarde());
        }
        match flujo.read(&mut trozo) {
            Ok(0) => break,
            Ok(n) => respuesta.extend_from_slice(&trozo[..n]),
            Err(e) if matches!(e.kind(), std::io::ErrorKind::WouldBlock | std::io::ErrorKind::TimedOut) => continue,
            // Algunos servidores cierran TLS sin avisar al terminar: si ya llegó todo, vale.
            Err(_) if respuesta_completa(&respuesta) || cuerpo_en_trozos_completo(&respuesta) => break,
            Err(e) => return Err(e.to_string()),
        }
        if respuesta.len() > 4 * 1024 * 1024 {
            return Err("respuesta demasiado grande".into());
        }
        if respuesta_completa(&respuesta) || cuerpo_en_trozos_completo(&respuesta) {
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

/// Respuesta «chunked» que ya trae el trozo final (0).
fn cuerpo_en_trozos_completo(datos: &[u8]) -> bool {
    let Some(fin) = datos.windows(4).position(|w| w == b"\r\n\r\n") else { return false };
    String::from_utf8_lossy(&datos[..fin]).to_lowercase().contains("transfer-encoding: chunked") && datos.ends_with(b"0\r\n\r\n")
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

    #[test]
    fn arma_la_cadena() {
        let opciones: HashMap<&str, &str> = HashMap::from([("ia-modelo-groq", "otro-modelo")]);
        let claves: HashMap<&str, &str> = HashMap::from([("GROQ_API_KEY", " gsk_123 "), ("GEMINI_API_KEY", "")]);
        let lista = proveedores_desde(
            |k| opciones.get(k).map(|v| v.to_string()),
            |k| opciones.contains_key(k),
            |v| claves.get(v).map(|c| c.to_string()),
        );
        let nombres: Vec<&str> = lista.iter().map(|p| p.nombre.as_str()).collect();
        assert_eq!(nombres, ["groq"], "sin clave no entra, y Ollama solo con --ia");
        assert_eq!((lista[0].clave.as_str(), lista[0].modelo.as_str()), ("gsk_123", "otro-modelo"));
        let con_ollama = proveedores_desde(
            |k| match k {
                "ia-orden" => Some("ollama,groq,nada".into()),
                "ia" => Some(String::new()),
                _ => None,
            },
            |k| k == "ia",
            |v| claves.get(v).map(|c| c.to_string()),
        );
        let nombres: Vec<&str> = con_ollama.iter().map(|p| p.nombre.as_str()).collect();
        assert_eq!(nombres, ["ollama", "groq"], "respeta --ia-orden");
        assert_eq!(con_ollama[0].url, URL_POR_DEFECTO);
    }

    /// Un servidor HTTP de una sola respuesta fija por conexión; cuenta los pedidos.
    fn servidor_falso(respuesta: &'static str) -> (String, Arc<AtomicUsize>) {
        let oyente = std::net::TcpListener::bind("127.0.0.1:0").unwrap();
        let url = format!("http://{}/v1/chat/completions", oyente.local_addr().unwrap());
        let pedidos = Arc::new(AtomicUsize::new(0));
        let cuenta = pedidos.clone();
        std::thread::spawn(move || {
            for conexion in oyente.incoming() {
                let Ok(mut c) = conexion else { continue };
                cuenta.fetch_add(1, Ordering::SeqCst);
                let mut leido = vec![];
                let mut trozo = [0u8; 4096];
                while let Ok(n) = c.read(&mut trozo) {
                    leido.extend_from_slice(&trozo[..n]);
                    if n == 0 || leido.windows(4).any(|w| w == b"\r\n\r\n") && leido.ends_with(b"}") {
                        break;
                    }
                }
                let _ = c.write_all(respuesta.as_bytes());
            }
        });
        (url, pedidos)
    }

    #[test]
    fn la_cadena_pasa_al_siguiente_si_uno_falla() {
        let (sin_cupo, pedidos_sin_cupo) = servidor_falso("HTTP/1.1 429 Too Many Requests\r\nContent-Length: 2\r\n\r\n{}");
        let cuerpo = r#"{"choices":[{"message":{"role":"assistant","content":"¡Hola, viajero!"}}]}"#;
        let bien = Box::leak(format!("HTTP/1.1 200 OK\r\nContent-Length: {}\r\n\r\n{cuerpo}", cuerpo.len()).into_boxed_str());
        let (contesta, pedidos_bien) = servidor_falso(bien);
        let p = |nombre: &str, url: String| Proveedor { nombre: nombre.into(), openai: true, url, modelo: "m".into(), clave: "k".into() };
        let cadena = vec![p("groq", sin_cupo), p("openrouter", contesta)];
        let castigo = Mutex::new(HashMap::new());
        let mensajes = [json!({"role": "user", "content": "hola"})];
        assert_eq!(conversar(&cadena, &castigo, &mensajes, 50, 0.7, false, 5.0).as_deref(), Some("¡Hola, viajero!"));
        assert!(castigo.lock().unwrap().contains_key("groq"), "el que no tiene cupo queda en pausa");
        assert_eq!(conversar(&cadena, &castigo, &mensajes, 50, 0.7, false, 5.0).as_deref(), Some("¡Hola, viajero!"));
        assert_eq!(pedidos_sin_cupo.load(Ordering::SeqCst), 1, "en pausa no se le vuelve a preguntar");
        assert_eq!(pedidos_bien.load(Ordering::SeqCst), 2);
        // Si nadie contesta: None (el NPC usa su diálogo fijo).
        let castigo = Mutex::new(HashMap::new());
        let (otro_sin_cupo, _) = servidor_falso("HTTP/1.1 503 Service Unavailable\r\nContent-Length: 2\r\n\r\n{}");
        assert_eq!(conversar(&[p("gemini", otro_sin_cupo)], &castigo, &mensajes, 50, 0.7, false, 3.0), None);
    }
}
