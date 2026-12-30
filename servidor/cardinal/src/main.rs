//! Cardinal de la Semilla, sin Godot: el servidor de un mundo.
//!
//!   semilla-cardinal --mundo=RUTA.seed [--puerto=7777] [--ip-publica=IP]
//!                    [--nexus=CARPETA | --nexus=https://IP:7800 --nexus-clave=CLAVE --nexus-cert=nexus.crt]
//!                    [--cert=RUTA.crt --llave=RUTA.key] [--sin-cifrado]
//!
//! Habla el protocolo de la Semilla (especificacion/protocolo.md): los clientes
//! de Godot, el cliente en Python o cualquier otro se conectan igual que a un
//! mundo de Godot. Comparte el Nexus (una carpeta o el servicio en red) con los
//! demás mundos.

mod codigo;
mod conversion;
mod encargos;
mod entidades;
mod fisica;
mod equilibrio;
mod eventos;
mod formula;
mod ia;
mod juego;
mod moderacion;
mod mundo;
mod partida;
mod voxeles;
mod wasm;
mod nexus;
mod recursos;
mod red;
mod reglas;
mod retos;
mod supervisor;
mod tipo_juego;

use juego::{Destino, Juego, Salida};
use red::{Envio, Evento};
use std::collections::HashMap;
use std::path::PathBuf;
use std::sync::Arc;
use std::sync::atomic::{AtomicUsize, Ordering};
use std::time::Duration;
use tokio::sync::mpsc::{UnboundedSender, unbounded_channel};

const PUERTO_POR_DEFECTO: u16 = 7777;
const PASOS_POR_SEGUNDO: u32 = 60;
const MAX_PENDIENTES: usize = 512; // mensajes sin enviar a un cliente: si pasa, se saltan posiciones

fn fallar(mensaje: &str) -> ! {
    eprintln!("ERROR: {mensaje}");
    std::process::exit(1);
}

#[tokio::main]
async fn main() {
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
    // --crear-certificado=BASE: crea BASE.crt (público) y BASE.key (secreta) y sale,
    // para usar el mismo certificado en varios servidores (no sobrescribe nada).
    if opciones.contains_key("crear-certificado") {
        let base = valor("crear-certificado").unwrap_or_else(|| "tls/mundo".into());
        let (cert, llave) = (PathBuf::from(format!("{base}.crt")), PathBuf::from(format!("{base}.key")));
        let existia = cert.exists() && llave.exists();
        if let Err(e) = semilla_nexus::tls::cargar_o_crear(&cert, &llave, true) {
            fallar(&format!("[TLS] {e}"));
        }
        if existia {
            println!("[TLS] Ya existe {}.crt / .key: no se cambió nada.", base);
        } else {
            println!("[TLS] Certificado creado: {base}.crt (público: se puede compartir) y {base}.key (secreta: solo en los servidores).");
        }
        println!("[TLS] Huella SHA-256: {}", semilla_nexus::tls::huella(&cert));
        return;
    }
    let ruta_mundo = valor("mundo").unwrap_or_else(|| fallar("[Cardinal] Falta --mundo=RUTA.seed (el mundo que sirve este servidor)."));
    let mundo = mundo::Mundo::cargar(&PathBuf::from(&ruta_mundo))
        .unwrap_or_else(|e| fallar(&format!("[Cardinal] El mundo {ruta_mundo} no es válido: {e}")));
    let puerto: u16 = match valor("puerto") {
        None => PUERTO_POR_DEFECTO,
        Some(p) => p.parse().unwrap_or_else(|_| fallar(&format!("[Red] Puerto no válido: {p}"))),
    };
    let direccion_nexus = valor("nexus").unwrap_or_else(|| "nexus".into());
    let ip_publica = valor("ip-publica").unwrap_or_else(|| "127.0.0.1".into());

    // Cifrado TLS: el certificado del mundo (lo crea si no se da uno).
    let mut detalle = "SIN CIFRAR (--sin-cifrado)".to_string();
    let mut tls = None;
    let mut ruta_cert: Option<PathBuf> = None;
    if !opciones.contains_key("sin-cifrado") {
        let propios = valor("cert").is_some() || valor("llave").is_some();
        let cert = valor("cert").map(PathBuf::from).unwrap_or_else(|| PathBuf::from("tls/mundo.crt"));
        let llave = valor("llave").map(PathBuf::from).unwrap_or_else(|| PathBuf::from("tls/mundo.key"));
        let (config, creado) = semilla_nexus::tls::cargar_o_crear(&cert, &llave, !propios)
            .unwrap_or_else(|e| fallar(&format!("[TLS] {e}")));
        tls = Some(tokio_rustls::TlsAcceptor::from(config));
        ruta_cert = Some(cert.clone());
        let ruta = cert.canonicalize().unwrap_or(cert.clone());
        detalle = format!("cifrado TLS, certificado {}{}, huella {}", ruta.display(),
            if creado { " (recién creado)" } else { "" }, semilla_nexus::tls::huella(&cert));
    }
    let oyente = match tokio::net::TcpListener::bind(("::", puerto)).await {
        Ok(o) => o,
        Err(_) => tokio::net::TcpListener::bind(("0.0.0.0", puerto))
            .await
            .unwrap_or_else(|e| fallar(&format!("[Red] No se pudo abrir el puerto {puerto} ({e})."))),
    };
    println!("[Red] Servidor escuchando en el puerto {puerto} (protocolo Semilla {} sobre WebSocket, {detalle}) — Cardinal sin Godot, Rust", red::PROTOCOLO);
    println!("[Mundo] Construido '{}' con {} bloques.", mundo.nombre(), mundo.bloques.len());
    let t = &mundo.tipo;
    println!("[Mundo] Tipo de juego: {}, cámara {}, mapa {}, modo {} (hasta {} jugadores), gravedad {}, {} zonas con mecánica.",
        t.vista.to_uppercase(), t.camara, if t.cerrado { "cerrado" } else { "abierto" }, t.modo, t.max_jugadores, t.gravedad, mundo.zonas.len());

    let nexus: Box<dyn nexus::ServicioNexus> =
        if direccion_nexus.starts_with("http://") || direccion_nexus.starts_with("https://") {
            let clave = valor("nexus-clave").unwrap_or_default();
            if clave.chars().count() < 8 {
                fallar("[Nexus] Falta --nexus-clave=CLAVE (al menos 8 caracteres): la del servicio del Nexus.");
            }
            let cert = valor("nexus-cert").map(PathBuf::from);
            Box::new(
                nexus::NexusRemoto::nuevo(&direccion_nexus, &clave, cert.as_deref())
                    .unwrap_or_else(|e| fallar(&format!("[Nexus] {e}"))),
            )
        } else {
            Box::new(nexus::NexusLocal::nuevo(&PathBuf::from(&direccion_nexus)))
        };
    let ia = ia::Ia::con_proveedores(
        ia::proveedores_desde(&valor, |k| opciones.contains_key(k), |v| std::env::var(v).ok()),
        valor("ia-espera").and_then(|e| e.parse().ok()).unwrap_or(8.0),
    );
    let mut nexus = nexus;
    // El certificado público del mundo va en el latido: así los viajeros de otras
    // Semillas pueden verificar este mundo (la llave nunca sale de aquí).
    if let Some(ruta) = &ruta_cert {
        nexus.usar_cert(std::fs::read_to_string(ruta).unwrap_or_default());
    }
    // Conexiones abiertas a la vez: el cupo del mundo (según su modo) más un margen (mínimo 64).
    let max_conexiones = (mundo.tipo.max_jugadores + 16).max(64);
    let mut juego = Juego::nuevo(mundo, nexus, ia, ip_publica, puerto);
    juego.usar_carpeta_avatares(PathBuf::from(valor("avatares").unwrap_or_else(|| "avatares".into())));
    let minutos = |k: &str, defecto: u64| Duration::from_secs(60 * valor(k).and_then(|v| v.parse().ok()).unwrap_or(defecto).max(1));
    juego.equilibrio_cada = minutos("equilibrio-cada", 5);
    juego.encargos_cada = minutos("encargos-cada", 10);
    juego.encargos_activos = !opciones.contains_key("sin-encargos");
    // Retos del Cardinal (retos.rs): cada --retos-cada minutos (admite decimales; por defecto 10).
    let retos_min: f64 = valor("retos-cada").and_then(|v| v.parse().ok()).filter(|v: &f64| v.is_finite() && *v > 0.0).unwrap_or(10.0);
    juego.retos_cada = Duration::from_secs_f64((retos_min * 60.0).max(1.0));
    juego.retos_duran = valor("retos-duran").and_then(|v| v.parse::<f64>().ok()).filter(|v| v.is_finite() && *v > 0.0).map(|m| (m * 60.0).max(1.0));
    juego.programar_primer_reto();
    juego.retos_activos = !opciones.contains_key("sin-retos");
    // Un pánico atrapado (por el supervisor o por el ciclo principal) deja una sola línea.
    std::panic::set_hook(Box::new(|info| eprintln!("ERROR: [Pánico] {info}")));
    juego.supervisor = supervisor::Supervisor::nuevo(!opciones.contains_key("sin-supervisor"), &valor("inyectar-fallo").unwrap_or_default());
    juego.estado_supervisor = valor("estado-supervisor").map(PathBuf::from);
    juego.usar_carpeta_cardinal(PathBuf::from(valor("cardinal").unwrap_or_else(|| "cardinal-datos".into())));
    let copias_cada = Duration::from_secs(60 * valor("copias-cada").and_then(|v| v.parse().ok()).unwrap_or(60u64));

    let (eventos, mut recibir) = unbounded_channel();
    let cert_publico = ruta_cert.as_ref().and_then(|r| std::fs::read_to_string(r).ok()).unwrap_or_default();
    tokio::spawn(red::escuchar(oyente, tls, cert_publico, eventos, max_conexiones));

    let mut conexiones: HashMap<u32, (UnboundedSender<Envio>, Arc<AtomicUsize>)> = HashMap::new();
    let dt = 1.0 / PASOS_POR_SEGUNDO as f64;
    let mut reloj = tokio::time::interval(Duration::from_secs_f64(dt));
    reloj.set_missed_tick_behavior(tokio::time::MissedTickBehavior::Burst);
    let mut paso: u64 = 0;
    let apagar = async {
        #[cfg(unix)]
        {
            let mut terminar = tokio::signal::unix::signal(tokio::signal::unix::SignalKind::terminate()).unwrap();
            tokio::select! { _ = tokio::signal::ctrl_c() => {}, _ = terminar.recv() => {} }
        }
        #[cfg(not(unix))]
        let _ = tokio::signal::ctrl_c().await;
    };
    tokio::pin!(apagar);
    loop {
        tokio::select! {
            _ = reloj.tick() => {}
            _ = &mut apagar => {
                println!("[Cardinal] Apagando: se guardan todos en el Nexus.");
                juego.cerrar();
                repartir(&mut juego, &mut conexiones);
                tokio::time::sleep(Duration::from_millis(300)).await;
                return;
            }
        }
        // Un fallo interno (un error de programación) no debe dejar el mundo roto ni
        // perder el progreso: se guarda a todos en el Nexus y se sale con error, para
        // que quien lo vigila (Docker, systemd) lo arranque de nuevo, limpio.
        let resultado = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
            // Lo que llegó de la red desde el paso anterior, en orden.
            while let Ok(evento) = recibir.try_recv() {
                match evento {
                    Evento::Hola { id, nombre, contrasena, pase, cuenta, envio, pendientes } => {
                        conexiones.insert(id, (envio, pendientes));
                        juego.hola_cuenta(id, &nombre, &contrasena, &pase, &cuenta);
                    }
                    Evento::Mensaje { id, mensaje } => juego.mensaje(id, &mensaje),
                    Evento::Fin { id } => {
                        juego.desconectar(id);
                        conexiones.remove(&id);
                    }
                }
                repartir(&mut juego, &mut conexiones);
            }
            juego.tic(dt);
            paso += 1;
            if paso % 2 == 0 {
                juego.replicar();
            }
            if paso % (5 * PASOS_POR_SEGUNDO as u64) == 0 {
                juego.latido();
            }
            // Con el Nexus en una carpeta, el auto-mantenimiento incluye sus copias de seguridad.
            if !copias_cada.is_zero() && paso % (copias_cada.as_secs() * PASOS_POR_SEGUNDO as u64) == 1 {
                juego.copia_de_seguridad();
            }
            repartir(&mut juego, &mut conexiones);
        }));
        if resultado.is_err() {
            eprintln!("ERROR: [Cardinal] Fallo interno: se guarda a todos en el Nexus y el servidor se reinicia.");
            let _ = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
                juego.cerrar();
                repartir(&mut juego, &mut conexiones);
            }));
            tokio::time::sleep(Duration::from_millis(500)).await;
            std::process::exit(70);
        }
    }
}

/// Envía a cada conexión lo que el juego quiere decir.
fn repartir(juego: &mut Juego, conexiones: &mut HashMap<u32, (UnboundedSender<Envio>, Arc<AtomicUsize>)>) {
    for s in juego.tomar_salida() {
        match s {
            Salida::Texto { a, texto, descartable } => {
                let ids = match a {
                    Destino::Todos => juego.conectados(),
                    Destino::Uno(id) => vec![id],
                };
                for id in ids {
                    if let Some((envio, pendientes)) = conexiones.get(&id) {
                        if descartable && pendientes.load(Ordering::SeqCst) > MAX_PENDIENTES {
                            continue;
                        }
                        pendientes.fetch_add(1, Ordering::SeqCst);
                        let _ = envio.send(Envio::Texto(texto.clone()));
                    }
                }
            }
            Salida::Cerrar(id) => {
                if let Some((envio, _)) = conexiones.get(&id) {
                    let _ = envio.send(Envio::Cerrar);
                }
            }
        }
    }
}
