//! Nexus de la Semilla, sin Godot.
//!
//!   semilla-nexus --nexus-clave=CLAVE [--puerto-nexus=7800] [--nexus=CARPETA]
//!                 [--nexus-cert=RUTA.crt --nexus-llave=RUTA.key] [--nexus-sin-tls]
//!
//! Implementa `especificacion/nexus.md` con las mismas opciones, los mismos
//! archivos y las mismas respuestas que el servicio de referencia
//! (`semilla/nexus/servicio.gd`): los mundos de Godot se conectan a él igual.

use semilla_nexus::cliente::ClienteHttp;
use semilla_nexus::datos::{Nexus, entero, iguales, izquierda, mundo_valido, nombre_valido, sanear, texto};
use semilla_nexus::federacion::{Federacion, destino_federado, mezclar};
use semilla_nexus::red::Red;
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
    /// Semillas amigas (federacion.json); `None` si esta Semilla no está federada.
    federacion: Option<Federacion>,
    /// Los directorios de las Semillas amigas (se piden como mucho cada 30 s).
    directorios_amigos: Mutex<Option<(Instant, Vec<Value>)>>,
    /// La red de la Semilla (red.rs): `Some` si este Nexus es un índice (--indice).
    red: Option<Mutex<Red>>,
    /// Anuncios recientes por IP y dirección anunciada (como mucho 10 por minuto).
    anuncios_ip: Mutex<HashMap<String, Vec<Instant>>>,
    /// Viajes abiertos (especificacion/red.md): boletos de un solo uso que esta Semilla dio a otra
    /// (boleto → para quién, qué lleva, cuándo).
    boletos: Mutex<HashMap<String, (String, Value, Instant)>>,
    /// La red, pedida al índice (se pide como mucho cada 5 s).
    red_vista: Mutex<Option<(Instant, Value)>>,
}

/// Un boleto de viaje abierto vale este tiempo.
const BOLETO_VALE: Duration = Duration::from_secs(60);

fn ahora_unix() -> u64 {
    std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).map(|d| d.as_secs()).unwrap_or(0)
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
    let mut cert_propio = String::new();
    let mut config_tls: Option<Arc<ServerConfig>> = None;
    if !opciones.contains_key("nexus-sin-tls") {
        let propios = valor("nexus-cert").is_some() || valor("nexus-llave").is_some();
        let ruta_cert = valor("nexus-cert").map(PathBuf::from).unwrap_or_else(|| raiz.join("tls/nexus.crt"));
        let ruta_llave = valor("nexus-llave").map(PathBuf::from).unwrap_or_else(|| raiz.join("tls/nexus.key"));
        let (config, creado) = tls::cargar_o_crear(&ruta_cert, &ruta_llave, !propios)
            .unwrap_or_else(|e| fallar(&format!("[TLS] {e}")));
        config_tls = Some(config);
        cert_propio = std::fs::read_to_string(&ruta_cert).unwrap_or_default();
        let ruta = ruta_cert.canonicalize().unwrap_or(ruta_cert.clone());
        cifrado = format!("HTTPS, certificado {}{}, huella {}", ruta.display(),
            if creado { " (recién creado)" } else { "" }, tls::huella(&ruta_cert));
    }
    let oyente = TcpListener::bind(("::", puerto))
        .or_else(|_| TcpListener::bind(("0.0.0.0", puerto)))
        .unwrap_or_else(|e| fallar(&format!("[Nexus] No se pudo abrir el puerto {puerto} ({e}).")));
    println!("[Nexus] Servicio en el puerto {puerto} ({cifrado}). Datos en {} (Nexus sin Godot, Rust)", raiz.display());

    let federacion = Federacion::cargar(&raiz).unwrap_or_else(|e| fallar(&format!("[Federación] {e}")));
    if let Some(f) = &federacion {
        let amigas: Vec<String> = f.pares.iter().map(|p| format!("{} ({})", p.id, if p.confianza == semilla_nexus::federacion::Confianza::Completa { "completa" } else { "pasaporte" })).collect();
        println!("[Federación] Esta Semilla es «{}» ({}). Semillas amigas: {}. Directorio {}.", f.nombre, f.id,
            if amigas.is_empty() { "ninguna".to_string() } else { amigas.join(", ") }, if f.publico { "público en GET /directorio" } else { "privado" });
    }
    let indice = opciones.contains_key("indice");
    if indice {
        println!("[Red] Este Nexus es un índice de la red de la Semilla: GET /red, POST /red/anunciar y /red/reportar.");
    }
    let servicio = Arc::new(Servicio {
        nexus: Mutex::new(Nexus::new(&raiz)), clave, federacion, directorios_amigos: Mutex::new(None),
        red: indice.then(|| Mutex::new(Red::cargar(&raiz))), anuncios_ip: Mutex::new(HashMap::new()),
        boletos: Mutex::new(HashMap::new()), red_vista: Mutex::new(None),
    });
    let red_cada = Duration::from_secs(valor("red-cada").and_then(|v| v.parse().ok()).unwrap_or(300u64).max(1));
    revisar_red(servicio.clone(), red_cada);
    anunciarse_en_la_red(servicio.clone(), cert_propio, red_cada);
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
            Some(mut p) => {
                p.origen = flujo.tcp().peer_addr().map(|a| a.ip().to_string()).unwrap_or_default();
                let (codigo, respuesta) = atender(&p, servicio);
                break responder(flujo.as_mut(), codigo, respuesta);
            }
        }
    }
}

struct Pedido {
    /// IP de quien hizo el pedido (para comprobar luego si un mundo sigue vivo).
    origen: String,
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
    let mut p = Pedido { origen: String::new(), metodo: String::new(), ruta: String::new(), cabeceras: HashMap::new(), cuerpo: String::new(), grande: false };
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
    if p.metodo == "GET" && (p.ruta == "/directorio" || p.ruta == "/directorio?solo=propios") {
        return directorio(servicio, p.ruta == "/directorio");
    }
    if p.metodo == "POST" && p.ruta.starts_with("/federacion/") {
        return federacion(p, servicio);
    }
    if p.ruta == "/red" || p.ruta.starts_with("/red/") {
        return red(p, servicio);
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
    // Viajes a otra Semilla y regresos: hablan con el otro Nexus sin bloquear este.
    if p.ruta == "/salir" && destino_federado(&texto(d.get("hacia"), "")).is_some() {
        return salir_federado(&d, servicio);
    }
    if p.ruta == "/entrar" && texto(d.get("pase"), "").is_empty() {
        if let Some(motivo) = traer_de_viaje(&texto(d.get("nombre"), ""), &texto(d.get("contrasena"), ""), servicio) {
            return (200, json!({"ok": false, "motivo": motivo}));
        }
    }
    let mut nexus = servicio.nexus.lock().unwrap_or_else(|e| e.into_inner());
    match p.ruta.as_str() {
        "/entrar" => {
            let nombre = texto(d.get("nombre"), "");
            let confiar = matches!(d.get("confiar"), Some(Value::Bool(true)));
            let pase = izquierda(&texto(d.get("pase"), ""), 64);
            let cuenta = izquierda(&texto(d.get("cuenta"), ""), 400);
            let r = nexus.entrar_cuenta(&nombre, &texto(d.get("contrasena"), ""), &pase, confiar, &mundo_pedido(&d), &cuenta);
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
                let (ok, pase) = nexus.salir_viaje(&limpio, &mundo, &hacia);
                return (200, json!({"ok": ok, "pase": pase}));
            }
            (200, json!({"ok": nexus.guardar_personaje(&limpio, &mundo)}))
        }
        "/latido" => {
            let id = texto(d.get("id"), "");
            if !mundo_valido(&id) {
                return (400, json!({"ok": false, "motivo": "Id de mundo inválido."}));
            }
            let jugadores = d.get("jugadores").and_then(Value::as_array).map_or(0, Vec::len);
            nexus.registrar_mundo_desde(&id, &izquierda(&texto(d.get("nombre"), &id), 80),
                &izquierda(&texto(d.get("ip"), ""), 64), entero(d.get("puerto"), 0), jugadores, &texto(d.get("cert"), ""),
                &p.origen);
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

// --- La red de la Semilla (semilla_nexus::red, especificacion/red.md) -----------------

/// `GET /red`, `POST /red/anunciar` {url, cert} y `POST /red/reportar` {semilla, motivo}: sin clave (son públicos).
fn red(p: &Pedido, servicio: &Servicio) -> (u16, Value) {
    let Some(red) = &servicio.red else {
        return (404, json!({"ok": false, "motivo": "Este Nexus no es un índice de la red."}));
    };
    if p.metodo == "GET" && p.ruta == "/red" {
        return (200, red.lock().unwrap_or_else(|e| e.into_inner()).lista(ahora_unix()));
    }
    if p.metodo != "POST" {
        return (405, json!({"ok": false, "motivo": "Usa POST."}));
    }
    let Ok(Value::Object(d)) = serde_json::from_str::<Value>(&p.cuerpo) else {
        return (400, json!({"ok": false, "motivo": "Se esperaba un objeto JSON."}));
    };
    match p.ruta.as_str() {
        "/red/anunciar" => {
            let url = izquierda(&texto(d.get("url"), ""), 200);
            {
                // Como mucho 10 anuncios por minuto de cada IP para cada dirección.
                let mut ips = servicio.anuncios_ip.lock().unwrap_or_else(|e| e.into_inner());
                if ips.len() > 10000 {
                    ips.clear();
                }
                let lista = ips.entry(format!("{} {url}", p.origen)).or_default();
                lista.retain(|t| t.elapsed() < Duration::from_secs(60));
                if lista.len() >= 10 {
                    return (429, json!({"ok": false, "motivo": "Demasiados anuncios: espera un minuto."}));
                }
                lista.push(Instant::now());
            }
            let cert = izquierda(&texto(d.get("cert"), ""), 8000);
            if !(url.starts_with("https://") || url.starts_with("http://")) {
                return (400, json!({"ok": false, "motivo": "'url' debe ser la dirección http(s):// de tu Nexus."}));
            }
            // Se le pide su directorio por TLS con SU certificado: así prueba que controla esa dirección.
            let directorio = ClienteHttp::nuevo_pem(&url, Some(&cert), vec![]).ok()
                .map(|c| c.obtener("/directorio?solo=propios"))
                .filter(|v| v.get("ok") == Some(&json!(true)));
            let r = red.lock().unwrap_or_else(|e| e.into_inner()).anunciar(&url, &cert, directorio.as_ref(), ahora_unix());
            println!("[Red] Anuncio desde {url}: {}", if r["ok"] == json!(true) { format!("«{}» está en la red (reputación {})", texto(r.get("id"), ""), r["reputacion"]) } else { texto(r.get("motivo"), "") });
            (200, r)
        }
        "/red/reportar" => {
            let semilla = texto(d.get("semilla"), "");
            let r = red.lock().unwrap_or_else(|e| e.into_inner()).reportar(&semilla, &p.origen, &texto(d.get("motivo"), ""), ahora_unix());
            if r["ok"] == json!(true) {
                println!("[Red] Reportaron a «{semilla}» (reputación {}).", r["reputacion"]);
            }
            (200, r)
        }
        _ => (404, json!({"ok": false, "motivo": "Ruta desconocida."})),
    }
}

/// Índice: revisa cada `cada` todas las Semillas de la red (su directorio, con su certificado).
fn revisar_red(servicio: Arc<Servicio>, cada: Duration) {
    if servicio.red.is_none() {
        return;
    }
    std::thread::spawn(move || loop {
        std::thread::sleep(cada);
        let Some(red) = &servicio.red else { return };
        let lista: Vec<(String, String, String)> = red.lock().unwrap_or_else(|e| e.into_inner())
            .semillas.values().map(|s| (s.id.clone(), s.url.clone(), s.cert.clone())).collect();
        for (id, url, cert) in lista {
            let d = ClienteHttp::nuevo_pem(&url, Some(&cert), vec![]).ok()
                .map(|c| c.obtener("/directorio?solo=propios")).filter(|v| v.get("ok") == Some(&json!(true)));
            red.lock().unwrap_or_else(|e| e.into_inner()).revisada(&id, d.as_ref(), ahora_unix());
        }
    });
}

/// Una Semilla con `red` en federacion.json se anuncia en su índice al arrancar y luego cada `cada`.
fn anunciarse_en_la_red(servicio: Arc<Servicio>, cert_propio: String, cada: Duration) {
    let Some(en_red) = servicio.federacion.as_ref().and_then(|f| f.red.clone()) else { return };
    std::thread::spawn(move || loop {
        std::thread::sleep(Duration::from_secs(2));
        let r = ClienteHttp::nuevo(&en_red.indice, en_red.cert.as_deref(), vec![])
            .map(|c| c.pedir("/red/anunciar", &json!({"url": en_red.url_publica, "cert": cert_propio})))
            .unwrap_or_else(|e| json!({"ok": false, "motivo": e}));
        if r["ok"] == json!(true) {
            println!("[Red] Anunciada en la red ({}): reputación {}.", en_red.indice, r["reputacion"]);
        } else {
            println!("[Red] No se pudo anunciar en {}: {}", en_red.indice, texto(r.get("motivo"), ""));
        }
        std::thread::sleep(cada.saturating_sub(Duration::from_secs(2)));
    });
}

// --- Federación (semilla_nexus::federacion) ---------------------------------------

/// `GET /directorio`: la Semilla, sus mundos en línea (con el certificado de cada uno)
/// y los directorios de sus Semillas amigas que también son públicos. Sin clave:
/// es público. Así un jugador que confía en este Nexus encuentra y verifica los
/// mundos de todas sus Semillas amigas. `?solo=propios`: sin las amigas.
fn directorio(servicio: &Servicio, con_amigas: bool) -> (u16, Value) {
    let Some(f) = servicio.federacion.as_ref().filter(|f| f.publico) else {
        return (404, json!({"ok": false, "motivo": "Esta Semilla no tiene directorio público."}));
    };
    let mundos: Vec<Value> = {
        let nexus = servicio.nexus.lock().unwrap_or_else(|e| e.into_inner());
        nexus
            .mundos_en_linea()
            .values()
            .map(|m| json!({"id": m.get("id"), "nombre": m.get("nombre"), "ip": m.get("ip"), "puerto": m.get("puerto"),
                            "jugadores": m.get("jugadores").cloned().unwrap_or(json!(0)), "cert": m.get("cert").cloned().unwrap_or(json!("")),
                            "destino": format!("{}@{}", texto(m.get("id"), ""), f.id)}))
            .collect()
    };
    let mut r = json!({"ok": true, "formato": "semilla-directorio", "version": 1, "id": f.id, "nombre": f.nombre, "mundos": mundos});
    if con_amigas {
        r["semillas"] = json!(directorios_amigos(f, servicio));
    }
    (200, r)
}

/// Los directorios públicos de las Semillas amigas (por el canal verificado entre Nexus).
fn directorios_amigos(f: &Federacion, servicio: &Servicio) -> Vec<Value> {
    if let Some((cuando, lista)) = servicio.directorios_amigos.lock().unwrap_or_else(|e| e.into_inner()).as_ref() {
        if cuando.elapsed() < Duration::from_secs(30) {
            return lista.clone();
        }
    }
    let hilos: Vec<_> = f
        .pares
        .iter()
        .map(|par| {
            let cliente = cliente_de(f, par);
            let id = par.id.clone();
            std::thread::spawn(move || {
                let d = cliente.map(|c| c.obtener("/directorio?solo=propios")).unwrap_or(json!({"ok": false}));
                (d.get("formato") == Some(&json!("semilla-directorio")) && texto(d.get("id"), "") == id).then(|| {
                    json!({"id": id, "nombre": d.get("nombre"), "mundos": d.get("mundos").cloned().unwrap_or(json!([]))})
                })
            })
        })
        .collect();
    let lista: Vec<Value> = hilos.into_iter().filter_map(|h| h.join().ok().flatten()).collect();
    *servicio.directorios_amigos.lock().unwrap_or_else(|e| e.into_inner()) = Some((Instant::now(), lista.clone()));
    lista
}

/// Pedidos de otra Semilla: `/federacion/llegada` y `/federacion/devolver`.
fn federacion(p: &Pedido, servicio: &Servicio) -> (u16, Value) {
    let Some(f) = &servicio.federacion else {
        return (404, json!({"ok": false, "motivo": "Esta Semilla no está federada."}));
    };
    if p.ruta.starts_with("/federacion/abierta/") {
        return federacion_abierta(p, f, servicio);
    }
    let origen = p.cabeceras.get("x-federacion-origen").map_or("", |s| s.as_str());
    let Some(par) = f.autenticar(origen, p.cabeceras.get("x-clave-federacion").map_or("", |s| s.as_str())) else {
        println!("[Federación] Pedido rechazado a {}: «{origen}» no es una Semilla amiga o su clave no es la acordada.", p.ruta);
        return (401, json!({"ok": false, "motivo": "Esta Semilla no reconoce a la tuya (id o clave de la federación)."}));
    };
    let Ok(Value::Object(d)) = serde_json::from_str::<Value>(&p.cuerpo) else {
        return (400, json!({"ok": false, "motivo": "Se esperaba un objeto JSON."}));
    };
    let nexus = servicio.nexus.lock().unwrap_or_else(|e| e.into_inner());
    match p.ruta.as_str() {
        "/federacion/llegada" => {
            let personaje = d.get("personaje").and_then(Value::as_object).cloned().unwrap_or_default();
            let r = f.llegada(&nexus, par, personaje, &texto(d.get("mundo"), ""));
            if r["ok"] != json!(true) {
                println!("[Federación] Llegada desde «{}» rechazada: {}", par.id, texto(r.get("motivo"), ""));
            }
            (200, r)
        }
        "/federacion/devolver" => (200, f.devolver(&nexus, par, &texto(d.get("nombre"), ""))),
        _ => (404, json!({"ok": false, "motivo": "Ruta desconocida."})),
    }
}

fn cliente_de(f: &Federacion, par: &semilla_nexus::federacion::Par) -> Result<ClienteHttp, String> {
    ClienteHttp::nuevo(&par.url, par.cert.as_deref(), f.cabeceras(par))
}

// --- Viajes abiertos: entre Semillas de la red que no acordaron una clave (especificacion/red.md) -------

/// La dirección y el certificado de una Semilla según el índice de la red de esta Semilla.
fn buscar_en_red(servicio: &Servicio, id: &str) -> Option<(String, String)> {
    let en_red = servicio.federacion.as_ref()?.red.clone()?;
    let red = {
        let mut vista = servicio.red_vista.lock().unwrap_or_else(|e| e.into_inner());
        match vista.as_ref() {
            Some((cuando, r)) if cuando.elapsed() < Duration::from_secs(5) => r.clone(),
            _ => {
                let r = ClienteHttp::nuevo(&en_red.indice, en_red.cert.as_deref(), vec![]).map(|c| c.obtener("/red")).unwrap_or(json!({}));
                if r.get("formato") == Some(&json!("semilla-red")) {
                    *vista = Some((Instant::now(), r.clone()));
                }
                r
            }
        }
    };
    red.get("semillas").and_then(Value::as_array)?.iter()
        .find(|s| texto(s.get("id"), "") == id)
        .map(|s| (texto(s.get("url"), ""), texto(s.get("cert"), "")))
}

/// Una Semilla de la red, vista como par (sin clave; confianza «pasaporte», siempre).
fn par_abierto(id: &str, url: &str) -> semilla_nexus::federacion::Par {
    semilla_nexus::federacion::Par { id: id.to_string(), url: url.to_string(), clave: String::new(), cert: None,
        confianza: semilla_nexus::federacion::Confianza::Pasaporte }
}

/// Un boleto de un solo uso para la Semilla `para`, que lleva `carga`.
fn dar_boleto(servicio: &Servicio, para: &str, carga: Value) -> String {
    let boleto: String = semilla_nexus::datos::aleatorio(24).iter().map(|b| format!("{b:02x}")).collect();
    let mut boletos = servicio.boletos.lock().unwrap_or_else(|e| e.into_inner());
    boletos.retain(|_, (_, _, t)| t.elapsed() < BOLETO_VALE);
    boletos.insert(boleto.clone(), (para.to_string(), carga, Instant::now()));
    boleto
}

/// Comprueba con la Semilla `origen` (en la dirección y con el certificado que da la red) que el boleto es suyo y
/// para esta Semilla; devuelve lo que lleva. Así nadie puede hacerse pasar por otra Semilla.
fn verificar_boleto(servicio: &Servicio, f: &Federacion, origen: &str, boleto: &str) -> Result<(String, Value), String> {
    let (url, cert) = buscar_en_red(servicio, origen).ok_or_else(|| format!("«{origen}» no está en la red de esta Semilla."))?;
    let r = ClienteHttp::nuevo_pem(&url, Some(&cert), vec![]).map(|c| c.pedir("/federacion/abierta/boleto", &json!({"boleto": boleto, "para": f.id})))
        .unwrap_or_else(|e| json!({"ok": false, "motivo": e}));
    if r.get("ok") != Some(&json!(true)) {
        return Err(format!("«{origen}» no reconoce ese boleto de viaje."));
    }
    Ok((url, r.get("carga").cloned().unwrap_or(json!({}))))
}

/// `/federacion/abierta/boleto` (la otra Semilla comprueba un boleto nuestro), `/federacion/abierta/llegada` y
/// `/federacion/abierta/devolver` (como los de la federación, pero comprobando el boleto con quien dice mandarlo).
fn federacion_abierta(p: &Pedido, f: &Federacion, servicio: &Servicio) -> (u16, Value) {
    let Ok(Value::Object(d)) = serde_json::from_str::<Value>(&p.cuerpo) else {
        return (400, json!({"ok": false, "motivo": "Se esperaba un objeto JSON."}));
    };
    if p.ruta == "/federacion/abierta/boleto" {
        let mut boletos = servicio.boletos.lock().unwrap_or_else(|e| e.into_inner());
        let boleto = texto(d.get("boleto"), "");
        return match boletos.remove(&boleto) {
            Some((para, carga, t)) if para == texto(d.get("para"), "") && t.elapsed() < BOLETO_VALE => (200, json!({"ok": true, "carga": carga})),
            _ => (200, json!({"ok": false, "motivo": "Boleto desconocido, vencido o para otra Semilla."})),
        };
    }
    if f.red.is_none() {
        return (404, json!({"ok": false, "motivo": "Esta Semilla no está en la red: no recibe viajes abiertos."}));
    }
    let origen = texto(d.get("origen"), "");
    if f.par(&origen).is_some() {
        return (401, json!({"ok": false, "motivo": "Esa Semilla es amiga: usa la federación con su clave."}));
    }
    let (url, carga) = match verificar_boleto(servicio, f, &origen, &texto(d.get("boleto"), "")) {
        Ok(x) => x,
        Err(motivo) => {
            println!("[Red] Viaje abierto rechazado ({}): {motivo}", p.ruta);
            return (401, json!({"ok": false, "motivo": motivo}));
        }
    };
    let par = par_abierto(&origen, &url);
    let nexus = servicio.nexus.lock().unwrap_or_else(|e| e.into_inner());
    match p.ruta.as_str() {
        "/federacion/abierta/llegada" => {
            let personaje = carga.get("personaje").and_then(Value::as_object).cloned().unwrap_or_default();
            println!("[Red] Viaje abierto desde «{origen}» (boleto comprobado con su Nexus).");
            (200, f.llegada(&nexus, &par, personaje, &texto(d.get("mundo"), "")))
        }
        "/federacion/abierta/devolver" => {
            let nombre = texto(d.get("nombre"), "");
            if texto(carga.get("devolver"), "") != nombre {
                return (401, json!({"ok": false, "motivo": "El boleto no es para ese personaje."}));
            }
            (200, f.devolver(&nexus, &par, &nombre))
        }
        _ => (404, json!({"ok": false, "motivo": "Ruta desconocida."})),
    }
}

/// Un mundo de esta Semilla manda a un jugador por un portal a `mundo@semilla`:
/// se guarda aquí, se manda a la otra Semilla y esta da el pase y la dirección.
fn salir_federado(d: &Map<String, Value>, servicio: &Servicio) -> (u16, Value) {
    let hacia = texto(d.get("hacia"), "");
    let (destino, semilla) = destino_federado(&hacia).unwrap_or_default();
    let mundo = mundo_pedido(d);
    let Some(f) = &servicio.federacion else {
        return (200, json!({"ok": false, "motivo": "Esta Semilla no está federada con ninguna otra."}));
    };
    // Una Semilla amiga (con clave del par) o, si no, una de la red (viaje abierto, con boleto).
    let abierta = if f.par(&semilla).is_some() { None } else { buscar_en_red(servicio, &semilla) };
    if f.par(&semilla).is_none() && abierta.is_none() {
        return (200, json!({"ok": false, "motivo": format!("Esta Semilla no está conectada con «{semilla}» ni la encuentra en la red.")}));
    }
    let Some(mut personaje) = d.get("personaje").and_then(Value::as_object).cloned().and_then(sanear) else {
        return (400, json!({"ok": false, "motivo": "Personaje inválido."}));
    };
    let nombre = texto(personaje.get("nombre"), "");
    {
        let nexus = servicio.nexus.lock().unwrap_or_else(|e| e.into_inner());
        let origen = texto(personaje.get("origen"), "");
        if !origen.is_empty() && origen != semilla {
            return (200, json!({"ok": false, "motivo": format!("Eres visitante de «{origen}»: desde aquí solo puedes volver a tu Semilla.")}));
        }
        if !nexus.guardar_personaje(&personaje, &mundo) {
            return (200, json!({"ok": false, "motivo": "No se pudo guardar tu progreso."}));
        }
    }
    // Lo que viaja: el personaje sin su cuenta ni sus datos de esta Semilla.
    for k in ["cuenta", "origen", "de_viaje"] {
        personaje.remove(k);
    }
    personaje.insert("viene_de".into(), json!(format!("{mundo}@{}", f.id)));
    let r = match (f.par(&semilla), &abierta) {
        (Some(par), _) => match cliente_de(f, par) {
            Ok(c) => c.pedir("/federacion/llegada", &json!({"personaje": personaje, "mundo": destino})),
            Err(e) => json!({"ok": false, "motivo": e}),
        },
        (None, Some((url, cert))) => {
            let boleto = dar_boleto(servicio, &semilla, json!({"personaje": personaje}));
            ClienteHttp::nuevo_pem(url, Some(cert), vec![])
                .map(|c| c.pedir("/federacion/abierta/llegada", &json!({"origen": f.id, "boleto": boleto, "mundo": destino})))
                .unwrap_or_else(|e| json!({"ok": false, "motivo": e}))
        }
        _ => json!({"ok": false}),
    };
    if r["ok"] != json!(true) {
        let motivo = texto(r.get("motivo"), "La otra Semilla no responde.");
        println!("[Federación] '{nombre}' no pudo viajar a {hacia}: {motivo}");
        return (200, json!({"ok": false, "motivo": motivo}));
    }
    let nexus = servicio.nexus.lock().unwrap_or_else(|e| e.into_inner());
    if let Some(mut guardado) = nexus.cargar_personaje(&nombre) {
        // Uno propio queda «de viaje» (para traer su progreso al volver); un visitante vuelve a su casa.
        if texto(guardado.get("origen"), "").is_empty() {
            guardado.insert("de_viaje".into(), json!(semilla));
            nexus.guardar_personaje(&guardado, "");
        }
    }
    nexus.liberar_sesion(&nombre);
    println!("[Federación] '{nombre}' viaja de '{mundo}' a '{destino}' en «{semilla}»{}.", if abierta.is_some() { " (viaje abierto por la red)" } else { "" });
    let servidor = r.get("servidor").and_then(Value::as_object).cloned().unwrap_or_default();
    let mut viaje = servidor;
    viaje.insert("pase".into(), r.get("pase").cloned().unwrap_or(json!("")));
    (200, json!({"ok": true, "viaje": viaje}))
}

/// Alguien entra con su contraseña y su personaje se había ido de viaje a otra
/// Semilla: se trae lo ganado allí. Si está jugando allí ahora mismo, no puede
/// entrar también aquí (devuelve el motivo).
fn traer_de_viaje(nombre: &str, contrasena: &str, servicio: &Servicio) -> Option<String> {
    let f = servicio.federacion.as_ref()?;
    if !nombre_valido(nombre) {
        return None;
    }
    let semilla = {
        let nexus = servicio.nexus.lock().unwrap_or_else(|e| e.into_inner());
        // Solo con la contraseña correcta: así nadie averigua dónde está otro.
        if !nexus.contrasena_valida(nombre, contrasena) {
            return None;
        }
        nexus.cargar_personaje(nombre).map(|p| texto(p.get("de_viaje"), "")).unwrap_or_default()
    };
    if semilla.is_empty() {
        return None;
    }
    let abierto;
    let par = match f.par(&semilla) {
        Some(p) => p,
        None => {
            let (url, _) = buscar_en_red(servicio, &semilla)?;
            abierto = par_abierto(&semilla, &url);
            &abierto
        }
    };
    let r = if f.par(&semilla).is_some() {
        match cliente_de(f, par) {
            Ok(c) => c.pedir("/federacion/devolver", &json!({"nombre": nombre})),
            Err(_) => json!({"ok": false}),
        }
    } else {
        let (url, cert) = buscar_en_red(servicio, &semilla)?;
        let boleto = dar_boleto(servicio, &semilla, json!({"devolver": nombre}));
        ClienteHttp::nuevo_pem(&url, Some(&cert), vec![])
            .map(|c| c.pedir("/federacion/abierta/devolver", &json!({"origen": f.id, "boleto": boleto, "nombre": nombre})))
            .unwrap_or(json!({"ok": false}))
    };
    if r.get("jugando") == Some(&json!(true)) {
        return Some(format!("'{nombre}' está de viaje en «{semilla}» ahora mismo. Vuelve por un portal o sal de allí primero."));
    }
    let nexus = servicio.nexus.lock().unwrap_or_else(|e| e.into_inner());
    let mut propio = nexus.cargar_personaje(nombre)?;
    if let Some(Value::Object(de_alla)) = r.get("personaje") {
        propio = mezclar(propio, de_alla, par.confianza);
        println!("[Federación] '{nombre}' trae de «{}» lo que ganó allí.", par.id);
    } else {
        println!("[Federación] «{}» no devolvió a '{nombre}' (no responde o no estaba): entra con lo que tenía aquí.", par.id);
    }
    propio.remove("de_viaje");
    nexus.guardar_personaje(&propio, "");
    None
}

/// El mundo que hace el pedido ("" si no lo dice o no es válido).
fn mundo_pedido(d: &Map<String, Value>) -> String {
    let mundo = texto(d.get("mundo"), "");
    if mundo_valido(&mundo) { mundo } else { String::new() }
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
