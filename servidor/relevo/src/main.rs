//! Relevo de la Semilla (especificacion/relevo.md): para entrar al mundo de un amigo con
//! un **código corto** (`SEMILLA-4F7K`) cuando su router no deja abrir puertos.
//!
//! El anfitrión abre una conexión de control hacia el relevo y recibe un código. Cuando un
//! jugador llega con ese código, el relevo le pide al anfitrión una conexión de datos y une
//! las dos. Lo que pasa por ahí va **cifrado de punta a punta** (TLS del mundo): el relevo
//! solo copia bytes, no puede leerlos ni cambiarlos sin que el jugador lo note (huella).
//!
//! Todo por un solo puerto TCP, con una primera línea de texto:
//!   ANFITRION 1 <publico 0|1> <nombre>   → CODIGO SEMILLA-XXXX <ficha>   (y luego NUEVA <n> por cada jugador)
//!   DATOS <ficha> <n>                    → (se une con el jugador n)
//!   ENTRAR SEMILLA-XXXX                  → OK (y luego los bytes del mundo) | ERROR <motivo>
//!   GET /mundos HTTP/1.1                 → la lista de mundos públicos (JSON)
//!
//!   semilla-relevo [--puerto=7790] [--max-anfitriones=1000]

use rand::Rng;
use serde_json::json;
use std::collections::HashMap;
use std::sync::Arc;
use std::time::{Duration, Instant};
use tokio::io::{AsyncBufReadExt, AsyncWriteExt, BufReader};
use tokio::net::{TcpListener, TcpStream};
use tokio::sync::{Mutex, mpsc, oneshot};

const LETRAS: &[u8] = b"23456789ABCDEFGHJKMNPQRSTUVWXYZ"; // sin 0/O ni 1/I/L: se dictan sin confusión
const MAX_LINEA: usize = 200;
const ESPERA_LINEA: Duration = Duration::from_secs(10);
const ESPERA_ANFITRION: Duration = Duration::from_secs(10);
const MAX_JUGADORES_POR_CODIGO: usize = 256;

struct Anfitrion {
    ficha: String,
    nombre: String,
    publico: bool,
    avisar: mpsc::UnboundedSender<u64>,
    activos: usize,
    desde: Instant,
}

#[derive(Default)]
struct Estado {
    anfitriones: HashMap<String, Anfitrion>,
    /// (código, n) → a quién entregar la conexión de datos del anfitrión.
    esperando: HashMap<(String, u64), oneshot::Sender<TcpStream>>,
    siguiente: u64,
}

type Compartido = Arc<Mutex<Estado>>;

#[tokio::main]
async fn main() {
    let opciones: HashMap<String, String> = std::env::args()
        .skip(1)
        .filter_map(|a| a.strip_prefix("--").map(|a| a.split_once('=').map(|(k, v)| (k.into(), v.into())).unwrap_or((a.into(), String::new()))))
        .collect();
    if opciones.contains_key("ayuda") {
        println!("semilla-relevo [--puerto=7790] [--max-anfitriones=1000]");
        return;
    }
    let puerto: u16 = opciones.get("puerto").and_then(|p| p.parse().ok()).unwrap_or(7790);
    let max_anfitriones: usize = opciones.get("max-anfitriones").and_then(|p| p.parse().ok()).unwrap_or(1000);
    let oyente = match TcpListener::bind(("0.0.0.0", puerto)).await {
        Ok(o) => o,
        Err(e) => {
            eprintln!("ERROR: [Relevo] No se pudo abrir el puerto {puerto}: {e}");
            std::process::exit(1);
        }
    };
    println!("[Relevo] Escuchando en el puerto {puerto} (máximo {max_anfitriones} mundos a la vez).");
    let estado: Compartido = Arc::new(Mutex::new(Estado::default()));
    let apagar = tokio::signal::ctrl_c();
    tokio::pin!(apagar);
    loop {
        tokio::select! {
            _ = &mut apagar => { println!("[Relevo] Apagado."); return; }
            r = oyente.accept() => {
                let Ok((tcp, _)) = r else { continue };
                let _ = tcp.set_nodelay(true);
                let estado = estado.clone();
                tokio::spawn(async move { atender(tcp, estado, max_anfitriones).await });
            }
        }
    }
}

/// La primera línea (sin leer de más: lo que sigue son bytes del mundo).
async fn primera_linea(tcp: &mut TcpStream) -> Option<String> {
    let mut linea = Vec::new();
    let mut byte = [0u8; 1];
    let leer = async {
        loop {
            use tokio::io::AsyncReadExt;
            if tcp.read(&mut byte).await.ok()? == 0 {
                return None;
            }
            if byte[0] == b'\n' {
                return String::from_utf8(linea).ok().map(|s| s.trim_end_matches('\r').to_string());
            }
            linea.push(byte[0]);
            if linea.len() > MAX_LINEA {
                return None;
            }
        }
    };
    tokio::time::timeout(ESPERA_LINEA, leer).await.ok().flatten()
}

async fn atender(mut tcp: TcpStream, estado: Compartido, max_anfitriones: usize) {
    let Some(linea) = primera_linea(&mut tcp).await else { return };
    let partes: Vec<&str> = linea.splitn(4, ' ').collect();
    match partes.first().copied() {
        Some("ANFITRION") => anfitrion(tcp, estado, &partes, max_anfitriones).await,
        Some("ENTRAR") if partes.len() == 2 => entrar(tcp, estado, &partes[1].to_uppercase()).await,
        Some("DATOS") if partes.len() == 3 => datos(tcp, estado, partes[1], partes[2]).await,
        Some("GET") if partes.get(1).is_some_and(|r| r.starts_with("/mundos")) => mundos(tcp, estado).await,
        _ => {
            let _ = tcp.write_all(b"ERROR no entiendo\n").await;
        }
    }
}

fn codigo_nuevo(usados: &HashMap<String, Anfitrion>) -> String {
    let mut r = rand::thread_rng();
    loop {
        let c: String = (0..4).map(|_| LETRAS[r.gen_range(0..LETRAS.len())] as char).collect();
        let codigo = format!("SEMILLA-{c}");
        if !usados.contains_key(&codigo) {
            return codigo;
        }
    }
}

async fn anfitrion(tcp: TcpStream, estado: Compartido, partes: &[&str], max: usize) {
    if partes.get(1) != Some(&"1") {
        let mut tcp = tcp;
        let _ = tcp.write_all(b"ERROR version desconocida\n").await;
        return;
    }
    let publico = partes.get(2) == Some(&"1");
    let nombre: String = partes.get(3).unwrap_or(&"Mundo").chars().filter(|c| !c.is_control()).take(60).collect();
    let (avisar, mut avisos) = mpsc::unbounded_channel::<u64>();
    let ficha: String = (0..16).map(|_| format!("{:02x}", rand::thread_rng().r#gen::<u8>())).collect();
    let codigo = {
        let mut e = estado.lock().await;
        if e.anfitriones.len() >= max {
            drop(e);
            let mut tcp = tcp;
            let _ = tcp.write_all(b"ERROR el relevo esta lleno, prueba mas tarde\n").await;
            return;
        }
        let codigo = codigo_nuevo(&e.anfitriones);
        e.anfitriones.insert(codigo.clone(), Anfitrion { ficha: ficha.clone(), nombre: nombre.clone(), publico, avisar, activos: 0, desde: Instant::now() });
        codigo
    };
    println!("[Relevo] Mundo '{nombre}' con el código {codigo}{}.", if publico { " (público)" } else { "" });
    let (lector, mut escritor) = tcp.into_split();
    if escritor.write_all(format!("CODIGO {codigo} {ficha}\n").as_bytes()).await.is_err() {
        estado.lock().await.anfitriones.remove(&codigo);
        return;
    }
    // Mientras la conexión de control siga abierta, el código vale. Latido cada 20 s.
    let mut lector = BufReader::new(lector);
    let mut basura = String::new();
    let mut latido = tokio::time::interval(Duration::from_secs(20));
    loop {
        tokio::select! {
            n = avisos.recv() => {
                let Some(n) = n else { break };
                if escritor.write_all(format!("NUEVA {n}\n").as_bytes()).await.is_err() { break; }
            }
            r = lector.read_line(&mut basura) => {
                if matches!(r, Ok(0) | Err(_)) { break; }
                basura.clear();
            }
            _ = latido.tick() => {
                if escritor.write_all(b"LATIDO\n").await.is_err() { break; }
            }
        }
    }
    let mut e = estado.lock().await;
    if e.anfitriones.get(&codigo).is_some_and(|a| a.ficha == ficha) {
        e.anfitriones.remove(&codigo);
    }
    println!("[Relevo] El mundo '{nombre}' ({codigo}) se desconectó.");
}

async fn entrar(mut tcp: TcpStream, estado: Compartido, codigo: &str) {
    let (rx, n) = {
        let mut e = estado.lock().await;
        e.siguiente += 1;
        let n = e.siguiente;
        let Some(a) = e.anfitriones.get_mut(codigo) else {
            drop(e);
            let _ = tcp.write_all(b"ERROR no existe ese codigo (revisa que el mundo siga publicado)\n").await;
            return;
        };
        if a.activos >= MAX_JUGADORES_POR_CODIGO {
            drop(e);
            let _ = tcp.write_all(b"ERROR ese mundo tiene demasiadas conexiones\n").await;
            return;
        }
        let _ = a.avisar.send(n);
        let (tx, rx) = oneshot::channel();
        e.esperando.insert((codigo.to_string(), n), tx);
        (rx, n)
    };
    let otro = tokio::time::timeout(ESPERA_ANFITRION, rx).await;
    let Ok(Ok(mut otro)) = otro else {
        estado.lock().await.esperando.remove(&(codigo.to_string(), n));
        let _ = tcp.write_all(b"ERROR el anfitrion no respondio\n").await;
        return;
    };
    if tcp.write_all(b"OK\n").await.is_err() {
        return;
    }
    if let Some(a) = estado.lock().await.anfitriones.get_mut(codigo) {
        a.activos += 1;
    }
    let _ = tokio::io::copy_bidirectional(&mut tcp, &mut otro).await;
    if let Some(a) = estado.lock().await.anfitriones.get_mut(codigo) {
        a.activos = a.activos.saturating_sub(1);
    }
}

async fn datos(tcp: TcpStream, estado: Compartido, ficha: &str, n: &str) {
    let Ok(n) = n.parse::<u64>() else { return };
    let mut e = estado.lock().await;
    let Some(codigo) = e.anfitriones.iter().find(|(_, a)| a.ficha == ficha).map(|(c, _)| c.clone()) else { return };
    if let Some(tx) = e.esperando.remove(&(codigo, n)) {
        let _ = tx.send(tcp);
    }
}

async fn mundos(mut tcp: TcpStream, estado: Compartido) {
    let lista: Vec<_> = {
        let e = estado.lock().await;
        let mut l: Vec<_> = e
            .anfitriones
            .iter()
            .filter(|(_, a)| a.publico)
            .map(|(c, a)| json!({"codigo": c, "nombre": a.nombre, "conexiones": a.activos, "segundos": a.desde.elapsed().as_secs()}))
            .collect();
        l.sort_by(|a, b| b["conexiones"].as_u64().cmp(&a["conexiones"].as_u64()));
        l
    };
    let cuerpo = json!({"formato": "semilla-relevo", "version": 1, "mundos": lista}).to_string();
    let r = format!(
        "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: {}\r\nAccess-Control-Allow-Origin: *\r\nConnection: close\r\n\r\n{cuerpo}",
        cuerpo.len()
    );
    let _ = tcp.write_all(r.as_bytes()).await;
}
