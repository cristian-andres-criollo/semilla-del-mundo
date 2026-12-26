//! El transporte del protocolo (especificacion/protocolo.md, «Transporte» y
//! «Conexión y entrada»): WebSocket sobre TLS, subprotocolo `semilla.1`,
//! mensajes JSON de hasta 64 KB, latido y límites.
//!
//! Cada conexión es una tarea: saluda (`bienvenida`), espera el `hola` y luego
//! pasa los mensajes al juego por un canal; el juego le devuelve lo que hay que
//! enviar por otro.

use futures_util::{SinkExt, StreamExt};
use serde_json::{Value, json};
use std::sync::Arc;
use std::sync::atomic::{AtomicU32, AtomicUsize, Ordering};
use std::time::Duration;
use tokio::io::{AsyncRead, AsyncWrite};
use tokio::net::{TcpListener, TcpStream};
use tokio::sync::mpsc::{UnboundedReceiver, UnboundedSender, unbounded_channel};
use tokio::time::{Instant, sleep_until, timeout};
use tokio_rustls::TlsAcceptor;
use tokio_tungstenite::tungstenite::handshake::server::{ErrorResponse, Request, Response};
use tokio_tungstenite::tungstenite::http::HeaderValue;
use tokio_tungstenite::tungstenite::protocol::WebSocketConfig;
use tokio_tungstenite::tungstenite::{Message, protocol::CloseFrame, protocol::frame::coding::CloseCode};

pub const PROTOCOLO: i64 = 1;
pub const SUBPROTOCOLO: &str = "semilla.1";
const MAX_MENSAJE: usize = 64 * 1024;
const ESPERA_HOLA: Duration = Duration::from_secs(10);
const LATIDO: Duration = Duration::from_secs(5);
const PERDIDA: Duration = Duration::from_secs(15);
const MAX_INVALIDOS: usize = 20;

/// Lo que el juego manda a una conexión.
pub enum Envio {
    Texto(String),
    Cerrar,
}

/// Lo que llega de las conexiones al juego.
pub enum Evento {
    Hola { id: u32, nombre: String, contrasena: String, pase: String, cuenta: String, envio: UnboundedSender<Envio>, pendientes: Arc<AtomicUsize> },
    Mensaje { id: u32, mensaje: serde_json::Map<String, Value> },
    Fin { id: u32 },
}

/// Los tipos de mensaje que un cliente puede enviar (los demás cuentan como inválidos).
const DEL_CLIENTE: &[&str] = &[
    "hola", "entrada", "atacar", "habilidad", "usar", "hablar", "usar_entidad", "voxel", "tecla", "chat", "avatar_ofrecer", "avatar_trozo",
    "avatar_bajar", "avatar_recibido", "recurso_pedir", "recurso_recibido", "ping", "pong",
];

/// `cert_publico`: el certificado del mundo en PEM (público), que va en la `bienvenida`
/// para que un cliente que no conoce el mundo pueda preguntarle a su jugador si confía.
/// `max_conexiones`: el cupo del mundo (según su modo) más un margen para quien entra y sale.
pub async fn escuchar(oyente: TcpListener, tls: Option<TlsAcceptor>, cert_publico: String, eventos: UnboundedSender<Evento>, max_conexiones: usize) {
    let siguiente = Arc::new(AtomicU32::new(2));
    let abiertas = Arc::new(AtomicUsize::new(0));
    loop {
        let Ok((tcp, _)) = oyente.accept().await else { continue };
        if abiertas.load(Ordering::SeqCst) >= max_conexiones {
            continue;
        }
        let _ = tcp.set_nodelay(true);
        let id = siguiente.fetch_add(1, Ordering::SeqCst);
        let (tls, eventos, abiertas, cert) = (tls.clone(), eventos.clone(), abiertas.clone(), cert_publico.clone());
        abiertas.fetch_add(1, Ordering::SeqCst);
        tokio::spawn(async move {
            atender(tcp, tls, cert, id, eventos).await;
            abiertas.fetch_sub(1, Ordering::SeqCst);
        });
    }
}

async fn atender(tcp: TcpStream, tls: Option<TlsAcceptor>, cert: String, id: u32, eventos: UnboundedSender<Evento>) {
    match tls {
        Some(acceptor) => {
            if let Ok(Ok(flujo)) = timeout(ESPERA_HOLA, acceptor.accept(tcp)).await {
                conversar(flujo, cert, id, eventos).await;
            }
        }
        None => conversar(tcp, cert, id, eventos).await,
    }
}

async fn conversar<S: AsyncRead + AsyncWrite + Unpin + Send + 'static>(flujo: S, cert: String, id: u32, eventos: UnboundedSender<Evento>) {
    // Saludo WebSocket: se acepta el subprotocolo semilla.1.
    let elegir = |pedido: &Request, mut respuesta: Response| -> Result<Response, ErrorResponse> {
        let pide = pedido
            .headers()
            .get_all("Sec-WebSocket-Protocol")
            .iter()
            .filter_map(|v| v.to_str().ok())
            .flat_map(|v| v.split(',').map(str::trim))
            .any(|p| p == SUBPROTOCOLO);
        if pide {
            respuesta.headers_mut().insert("Sec-WebSocket-Protocol", HeaderValue::from_static(SUBPROTOCOLO));
        }
        Ok(respuesta)
    };
    let mut config = WebSocketConfig::default();
    config.max_message_size = Some(MAX_MENSAJE + 1024);
    config.max_frame_size = Some(MAX_MENSAJE + 1024);
    let Ok(Ok(ws)) = timeout(ESPERA_HOLA, tokio_tungstenite::accept_hdr_async_with_config(flujo, elegir, Some(config))).await else {
        return;
    };
    let (mut escribir, mut leer) = ws.split();
    let mut bienvenida = json!({"t": "bienvenida", "protocolo": PROTOCOLO, "motor": "semilla", "id": id});
    if !cert.is_empty() {
        bienvenida["cert"] = json!(cert);
    }
    let bienvenida = bienvenida.to_string();
    if escribir.send(Message::Text(bienvenida)).await.is_err() {
        return;
    }

    // El cliente se presenta en 10 s.
    let limite = Instant::now() + ESPERA_HOLA;
    let hola = loop {
        let m = match tokio::time::timeout_at(limite, leer.next()).await {
            Ok(Some(Ok(Message::Text(t)))) => t,
            Ok(Some(Ok(Message::Ping(_) | Message::Pong(_)))) => continue,
            _ => {
                println!("[Protocolo] Conexión {id} no se presentó a tiempo.");
                let _ = escribir.close().await;
                return;
            }
        };
        match serde_json::from_str::<Value>(&m) {
            Ok(Value::Object(o)) if o.get("t").and_then(Value::as_str) == Some("hola") => break o,
            Ok(Value::Object(o)) if o.get("t").and_then(Value::as_str) == Some("ping") => {
                let _ = escribir.send(Message::Text("{\"t\":\"pong\"}".into())).await;
            }
            _ => {}
        }
    };
    if hola.get("protocolo").and_then(Value::as_i64) != Some(PROTOCOLO) {
        let texto = format!("Este mundo habla la versión {PROTOCOLO} del protocolo de la Semilla: actualiza tu programa.");
        let _ = escribir.send(Message::Text(json!({"t": "aviso", "texto": texto}).to_string())).await;
        let _ = escribir.close().await;
        return;
    }
    let texto = |k: &str| hola.get(k).and_then(Value::as_str).unwrap_or("").to_string();
    let (envio, recibir): (UnboundedSender<Envio>, UnboundedReceiver<Envio>) = unbounded_channel();
    let pendientes = Arc::new(AtomicUsize::new(0));
    let _ = eventos.send(Evento::Hola {
        id,
        nombre: texto("nombre"),
        contrasena: texto("contrasena"),
        pase: texto("pase"),
        cuenta: texto("cuenta").chars().take(400).collect(),
        envio: envio.clone(),
        pendientes: pendientes.clone(),
    });
    let pendientes_lectura = pendientes.clone();

    // Escritura: lo que manda el juego, y un ping si no se envió nada en 5 s.
    let escritor = tokio::spawn(async move {
        let mut recibir = recibir;
        let mut ultimo = Instant::now();
        loop {
            tokio::select! {
                m = recibir.recv() => match m {
                    Some(Envio::Texto(t)) => {
                        pendientes.fetch_sub(1, Ordering::SeqCst);
                        if escribir.send(Message::Text(t)).await.is_err() {
                            break;
                        }
                        ultimo = Instant::now();
                    }
                    Some(Envio::Cerrar) | None => {
                        let _ = escribir.send(Message::Close(Some(CloseFrame { code: CloseCode::Normal, reason: "".into() }))).await;
                        break;
                    }
                },
                _ = sleep_until(ultimo + LATIDO) => {
                    if escribir.send(Message::Text("{\"t\":\"ping\"}".into())).await.is_err() {
                        break;
                    }
                    ultimo = Instant::now();
                }
            }
        }
    });

    // Lectura: mensajes válidos al juego; sin nada en 15 s, la conexión se da por perdida.
    let mut invalidos: Vec<Instant> = vec![];
    loop {
        let m = match timeout(PERDIDA, leer.next()).await {
            Ok(Some(Ok(Message::Text(t)))) => t,
            Ok(Some(Ok(Message::Ping(_) | Message::Pong(_)))) => continue,
            Ok(Some(Ok(Message::Binary(_)))) => String::new(),
            Err(_) => {
                println!("[Protocolo] Conexión {id} sin respuesta: se da por perdida.");
                break;
            }
            _ => break, // cerrada o con error
        };
        let valido = match serde_json::from_str::<Value>(&m) {
            Ok(Value::Object(o)) => match o.get("t").and_then(Value::as_str) {
                Some("ping") => {
                    pendientes_lectura.fetch_add(1, Ordering::SeqCst);
                    let _ = envio.send(Envio::Texto("{\"t\":\"pong\"}".into()));
                    true
                }
                Some("pong" | "hola") => true,
                Some(t) if DEL_CLIENTE.contains(&t) => {
                    let _ = eventos.send(Evento::Mensaje { id, mensaje: o });
                    true
                }
                _ => false,
            },
            _ => false,
        };
        if !valido {
            let ahora = Instant::now();
            invalidos.retain(|t| ahora.duration_since(*t) < Duration::from_secs(60));
            invalidos.push(ahora);
            if invalidos.len() > MAX_INVALIDOS {
                println!("[Protocolo] Conexión {id} envía demasiados mensajes inválidos: se cierra.");
                break;
            }
        }
    }
    let _ = envio.send(Envio::Cerrar);
    let _ = eventos.send(Evento::Fin { id });
    let _ = escritor.await;
}
