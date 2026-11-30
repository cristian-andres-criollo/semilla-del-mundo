//! Nexus de la Semilla, sin Godot.
//!
//!   semilla-nexus --nexus-clave=CLAVE [--puerto-nexus=7800] [--nexus=CARPETA]
//!                 [--nexus-cert=RUTA.crt --nexus-llave=RUTA.key] [--nexus-sin-tls]
//!
//! Implementa `especificacion/nexus.md` con las mismas opciones, los mismos
//! archivos y las mismas respuestas que el servicio de referencia
//! (`semilla/nexus/servicio.gd`): los mundos de Godot se conectan a él igual.

use semilla_nexus::datos::{Nexus, entero, izquierda, mundo_valido, nombre_valido, sanear, texto};
use semilla_nexus::tls;
use rustls::{ServerConfig, ServerConnection, StreamOwned};
use serde_json::{Map, Value, json};
use std::collections::HashMap;
use std::io::{ErrorKind, Read, Write};
use std::net::{TcpListener, TcpStream};
use std::path::PathBuf;
use std::sync::atomic::{AtomicUsize, Ordering};
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};

const PUERTO_POR_DEFECTO: u16 = 7800;
const MAX_CUERPO: usize = 256 * 1024;
const ESPERA_CONEXION: Duration = Duration::from_secs(10);
const MAX_CONEXIONES: usize = 256;

struct Servicio {
    nexus: Mutex<Nexus>,
    clave: String,
}

fn main() {
    let mut opciones: HashMap<String, Option<String>> = HashMap::new();
    for a in std::env::args().skip(1) {
        let a = a.trim_start_matches("--");
        match a.split_once('=') {
            Some((k, v)) => opciones.insert(k.to_string(), Some(v.to_string())),
            None => opciones.insert(a.to_string(), None),
        };
    }
    let valor = |k: &str| opciones.get(k).cloned().flatten();
    if opciones.contains_key("ayuda") || opciones.contains_key("help") {
        println!("{}", include_str!("ayuda.txt"));
        return;
    }
    let clave = valor("nexus-clave").unwrap_or_default();
    if clave.chars().count() < 8 {
        fallar("[Nexus] Falta --nexus-clave=CLAVE (al menos 8 caracteres). Los mundos la usan para entrar.");
    }
    let puerto: u16 = match valor("puerto-nexus") {
        None => PUERTO_POR_DEFECTO,
        Some(p) => p.parse().unwrap_or_else(|_| fallar(&format!("[Nexus] Puerto no válido: {p}"))),
    };
    let raiz = PathBuf::from(valor("nexus").unwrap_or_else(|| "nexus".into()));
    if let Err(e) = std::fs::create_dir_all(&raiz) {
        fallar(&format!("[Nexus] No se pudo crear la carpeta {} ({e}).", raiz.display()));
    }
    let raiz = raiz.canonicalize().unwrap_or(raiz);

    let mut cifrado = "HTTP SIN CIFRAR (--nexus-sin-tls): úsalo solo en una red de confianza".to_string();
    let mut config_tls: Option<Arc<ServerConfig>> = None;
    if !opciones.contains_key("nexus-sin-tls") {
        let propios = valor("nexus-cert").is_some() || valor("nexus-llave").is_some();
        let ruta_cert = valor("nexus-cert").map(PathBuf::from).unwrap_or_else(|| raiz.join("tls/nexus.crt"));
        let ruta_llave = valor("nexus-llave").map(PathBuf::from).unwrap_or_else(|| raiz.join("tls/nexus.key"));
        let (config, creado) = tls::cargar_o_crear(&ruta_cert, &ruta_llave, !propios)
            .unwrap_or_else(|e| fallar(&format!("[TLS] {e}")));
        config_tls = Some(config);
        let ruta = ruta_cert.canonicalize().unwrap_or(ruta_cert.clone());
        cifrado = format!("HTTPS, certificado {}{}, huella {}", ruta.display(),
            if creado { " (recién creado)" } else { "" }, tls::huella(&ruta_cert));
    }
    let oyente = TcpListener::bind(("::", puerto))
        .or_else(|_| TcpListener::bind(("0.0.0.0", puerto)))
        .unwrap_or_else(|e| fallar(&format!("[Nexus] No se pudo abrir el puerto {puerto} ({e}).")));
    println!("[Nexus] Servicio en el puerto {puerto} ({cifrado}). Datos en {} (Nexus sin Godot, Rust)", raiz.display());

    let servicio = Arc::new(Servicio { nexus: Mutex::new(Nexus::new(&raiz)), clave });
    let abiertas = Arc::new(AtomicUsize::new(0));
    copias_periodicas(servicio.clone(), &valor);
    #[cfg(unix)]
    apagar_con_senales(servicio.clone(), abiertas.clone());
    for entrante in oyente.incoming() {
        let Ok(tcp) = entrante else { continue };
        if abiertas.load(Ordering::SeqCst) >= MAX_CONEXIONES {
            continue; // se cierra sola al soltarla
        }
        abiertas.fetch_add(1, Ordering::SeqCst);
        let (servicio, abiertas, config_tls) = (servicio.clone(), abiertas.clone(), config_tls.clone());
        std::thread::spawn(move || {
            atender_conexion(tcp, config_tls, &servicio);
            abiertas.fetch_sub(1, Ordering::SeqCst);
        });
    }
}

/// Auto-mantenimiento: una copia de seguridad de los personajes al arrancar y
/// luego cada `--copias-cada` minutos (60; 0 = nunca), guardando las `--copias`
/// más recientes (48). Si un personaje se daña, se repara solo con ellas.
fn copias_periodicas(servicio: Arc<Servicio>, valor: &dyn Fn(&str) -> Option<String>) {
    let minutos: u64 = valor("copias-cada").and_then(|v| v.parse().ok()).unwrap_or(60);
    let maximo: usize = valor("copias").and_then(|v| v.parse().ok()).unwrap_or(48).max(1);
    if minutos == 0 {
        println!("[Nexus] Copias de seguridad automáticas apagadas (--copias-cada=0).");
        return;
    }
    println!("[Nexus] Copias de seguridad automáticas cada {minutos} min (se guardan las {maximo} últimas).");
    std::thread::spawn(move || loop {
        if let Ok(nexus) = servicio.nexus.lock() {
            nexus.copia_de_seguridad(maximo);
        }
        std::thread::sleep(Duration::from_secs(minutos * 60));
    });
}

/// Con SIGTERM (`docker stop`) o SIGINT (Ctrl+C) se apaga enseguida y en orden:
/// deja terminar los pedidos en curso (como mucho 3 s) y sale sin ningún archivo
/// a medio escribir. Sin esto, como primer proceso de un contenedor ignoraría
/// SIGTERM y Docker tendría que esperar 10 s para forzarlo.
#[cfg(unix)]
fn apagar_con_senales(servicio: Arc<Servicio>, abiertas: Arc<AtomicUsize>) {
    use signal_hook::consts::{SIGINT, SIGTERM};
    let mut senales = signal_hook::iterator::Signals::new([SIGTERM, SIGINT])
        .unwrap_or_else(|e| fallar(&format!("[Nexus] No se pudieron vigilar las señales de apagado ({e}).")));
    std::thread::spawn(move || {
        if senales.forever().next().is_none() {
            return;
        }
        println!("[Nexus] Apagando: se terminan los pedidos en curso.");
        let limite = Instant::now() + Duration::from_secs(3);
        while abiertas.load(Ordering::SeqCst) > 0 && Instant::now() < limite {
            std::thread::sleep(Duration::from_millis(20));
        }
        // Con el Nexus bloqueado ningún pedido puede estar escribiendo.
        let _bloqueo = servicio.nexus.lock();
        println!("[Nexus] Apagado.");
        std::process::exit(0);
    });
}

fn fallar(mensaje: &str) -> ! {
    eprintln!("ERROR: {mensaje}");
    std::process::exit(1);
}

/// TCP o TLS: lo mismo para leer y escribir.
trait Flujo: Read + Write {
    fn cerrar(&mut self);
    fn tcp(&self) -> &TcpStream;
}

impl Flujo for TcpStream {
    fn cerrar(&mut self) {
        let _ = self.shutdown(std::net::Shutdown::Both);
    }
    fn tcp(&self) -> &TcpStream {
        self
    }
}

impl Flujo for StreamOwned<ServerConnection, TcpStream> {
    fn cerrar(&mut self) {
        self.conn.send_close_notify();
        let _ = self.flush();
        let _ = self.sock.shutdown(std::net::Shutdown::Both);
    }
    fn tcp(&self) -> &TcpStream {
        &self.sock
    }
}

fn atender_conexion(tcp: TcpStream, config_tls: Option<Arc<ServerConfig>>, servicio: &Servicio) {
    let mut flujo: Box<dyn Flujo> = match config_tls {
        Some(c) => match ServerConnection::new(c) {
            Ok(conn) => Box::new(StreamOwned::new(conn, tcp)),
            Err(_) => return,
        },
        None => Box::new(tcp),
    };
    let limite = Instant::now() + ESPERA_CONEXION;
    let mut datos: Vec<u8> = Vec::new();
    let mut trozo = [0u8; 16 * 1024];
    loop {
        let quedan = limite.saturating_duration_since(Instant::now());
        if quedan.is_zero() || flujo.tcp().set_read_timeout(Some(quedan)).is_err() {
            break flujo.cerrar();
        }
        match flujo.read(&mut trozo) {
            Ok(0) => break flujo.cerrar(),
            Ok(n) => datos.extend_from_slice(&trozo[..n]),
            Err(e) if e.kind() == ErrorKind::Interrupted => continue,
            Err(_) => break flujo.cerrar(), // tiempo agotado, cifrado inválido o conexión rota
        }
        match leer_pedido(&datos) {
            None if datos.len() > MAX_CUERPO + 8192 => {
                break responder(flujo.as_mut(), 413, json!({"ok": false, "motivo": "Pedido demasiado grande."}));
            }
            None => continue,
            Some(p) => {
                let (codigo, respuesta) = atender(&p, servicio);
                break responder(flujo.as_mut(), codigo, respuesta);
            }
        }
    }
}

struct Pedido {
    metodo: String,
    ruta: String,
    cabeceras: HashMap<String, String>,
    cuerpo: String,
    grande: bool,
}

/// El pedido, cuando llegó completo.
fn leer_pedido(datos: &[u8]) -> Option<Pedido> {
    let fin = datos.windows(4).position(|w| w == b"\r\n\r\n")?;
    let cabeza = String::from_utf8_lossy(&datos[..fin]);
    let mut lineas = cabeza.split("\r\n");
    let primera: Vec<&str> = lineas.next().unwrap_or("").split(' ').collect();
    let mut p = Pedido { metodo: String::new(), ruta: String::new(), cabeceras: HashMap::new(), cuerpo: String::new(), grande: false };
    if primera.len() < 2 {
        return Some(p);
    }
    for linea in lineas {
        if let Some((k, v)) = linea.split_once(':') {
            if !k.is_empty() {
                p.cabeceras.insert(k.trim().to_lowercase(), v.trim().to_string());
            }
        }
    }
    let largo = p.cabeceras.get("content-length").and_then(|l| l.parse::<usize>().ok()).unwrap_or(0);
    if largo > MAX_CUERPO {
        p.grande = true;
        return Some(p);
    }
    let inicio = fin + 4;
    if datos.len() - inicio < largo {
        return None;
    }
    p.metodo = primera[0].to_string();
    p.ruta = primera[1].to_string();
    p.cuerpo = String::from_utf8_lossy(&datos[inicio..inicio + largo]).into_owned();
    Some(p)
}

fn atender(p: &Pedido, servicio: &Servicio) -> (u16, Value) {
    if p.grande {
        return (413, json!({"ok": false, "motivo": "Pedido demasiado grande."}));
    }
    if p.metodo == "GET" && p.ruta == "/salud" {
        return (200, json!({"ok": true, "servicio": "nexus"}));
    }
    if p.metodo != "POST" {
        return (405, json!({"ok": false, "motivo": "Usa POST."}));
    }
    if !iguales(p.cabeceras.get("x-clave-nexus").map_or("", |s| s.as_str()), &servicio.clave) {
        println!("[Nexus] Pedido rechazado a {}: clave incorrecta.", p.ruta);
        return (401, json!({"ok": false, "motivo": "Clave del Nexus incorrecta: este servidor de mundo no está autorizado."}));
    }
    let Ok(Value::Object(d)) = serde_json::from_str::<Value>(&p.cuerpo) else {
        return (400, json!({"ok": false, "motivo": "Se esperaba un objeto JSON."}));
    };
    let mut nexus = servicio.nexus.lock().unwrap_or_else(|e| e.into_inner());
    match p.ruta.as_str() {
        "/entrar" => {
            let nombre = texto(d.get("nombre"), "");
            let confiar = matches!(d.get("confiar"), Some(Value::Bool(true)));
            let r = nexus.entrar(&nombre, &texto(d.get("contrasena"), ""), confiar, &mundo_pedido(&d));
            let estado = if r["ok"] == json!(true) { "aceptada".to_string() } else { texto(r.get("motivo"), "") };
            println!("[Nexus] Entrada de '{nombre}': {estado}");
            (200, r)
        }
        ruta @ ("/guardar" | "/salir") => {
            let limpio = match d.get("personaje") {
                Some(Value::Object(per)) if nombre_valido(&texto(per.get("nombre"), "")) => sanear(per.clone()),
                _ => None,
            };
            let Some(limpio) = limpio else {
                return (400, json!({"ok": false, "motivo": "Personaje inválido."}));
            };
            let mundo = mundo_pedido(&d);
            if ruta == "/salir" {
                let hacia = texto(d.get("hacia"), "");
                if mundo.is_empty() || (!hacia.is_empty() && !mundo_valido(&hacia)) {
                    return (400, json!({"ok": false, "motivo": "Mundo inválido."}));
                }
                return (200, json!({"ok": nexus.salir(&limpio, &mundo, &hacia)}));
            }
            (200, json!({"ok": nexus.guardar_personaje(&limpio, &mundo)}))
        }
        "/latido" => {
            let id = texto(d.get("id"), "");
            if !mundo_valido(&id) {
                return (400, json!({"ok": false, "motivo": "Id de mundo inválido."}));
            }
            nexus.registrar_mundo(&id, &izquierda(&texto(d.get("nombre"), &id), 80),
                &izquierda(&texto(d.get("ip"), ""), 64), entero(d.get("puerto"), 0));
            if let Some(Value::Array(j)) = d.get("jugadores") {
                if j.len() <= 256 {
                    nexus.renovar_sesiones(&id, j);
                }
            }
            (200, json!({"ok": true, "mundos": nexus.mundos_en_linea()}))
        }
        "/quitar" => {
            nexus.quitar_mundo(&texto(d.get("id"), ""));
            (200, json!({"ok": true}))
        }
        _ => (404, json!({"ok": false, "motivo": "Ruta desconocida."})),
    }
}

/// El mundo que hace el pedido ("" si no lo dice o no es válido).
fn mundo_pedido(d: &Map<String, Value>) -> String {
    let mundo = texto(d.get("mundo"), "");
    if mundo_valido(&mundo) { mundo } else { String::new() }
}

/// Compara la clave sin delatar cuántos caracteres acertó (tiempo constante).
fn iguales(a: &str, b: &str) -> bool {
    a.len() == b.len() && a.bytes().zip(b.bytes()).fold(0u8, |acc, (x, y)| acc | (x ^ y)) == 0
}

fn responder(flujo: &mut dyn Flujo, codigo: u16, datos: Value) {
    let cuerpo = datos.to_string();
    let texto = match codigo {
        200 => "OK",
        400 => "Bad Request",
        401 => "Unauthorized",
        404 => "Not Found",
        405 => "Method Not Allowed",
        413 => "Payload Too Large",
        _ => "OK",
    };
    let cabecera = format!(
        "HTTP/1.1 {codigo} {texto}\r\nContent-Type: application/json; charset=utf-8\r\nContent-Length: {}\r\nConnection: close\r\n\r\n",
        cuerpo.len()
    );
    let _ = flujo.tcp().set_write_timeout(Some(ESPERA_CONEXION));
    let _ = flujo.write_all(cabecera.as_bytes()).and_then(|_| flujo.write_all(cuerpo.as_bytes()));
    flujo.cerrar();
}
