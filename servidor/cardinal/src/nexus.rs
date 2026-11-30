//! Cómo habla Cardinal con el Nexus (especificacion/nexus.md), como
//! `semilla/nexus/conexion.gd`:
//!   - Local  (--nexus=CARPETA): la carpeta compartida, con la biblioteca del Nexus.
//!   - Remoto (--nexus=https://IP:7800 --nexus-clave=CLAVE [--nexus-cert=nexus.crt]):
//!     el servicio del Nexus por HTTPS. Con --nexus-cert solo se acepta ESE
//!     certificado (el que el Nexus crea en su carpeta tls/); sin él, uno
//!     reconocido por una autoridad.
//!
//! Los pedidos que esperan respuesta (entrar, salir para viajar) contestan más
//! tarde en `respuestas()`: así el juego nunca se detiene esperando a la red.

use rustls::client::danger::{HandshakeSignatureValid, ServerCertVerified, ServerCertVerifier};
use rustls::pki_types::{CertificateDer, ServerName, UnixTime};
use rustls::{ClientConfig, ClientConnection, DigitallySignedStruct, SignatureScheme, StreamOwned};
use semilla_nexus::datos::{Nexus, sanear};
use serde_json::{Map, Value, json};
use std::io::{Read, Write};
use std::net::{TcpStream, ToSocketAddrs};
use std::path::Path;
use std::sync::mpsc::{Receiver, Sender, channel};
use std::sync::{Arc, Mutex};
use std::time::Duration;

const ESPERA: Duration = Duration::from_secs(6);
const MAX_RESPUESTA: usize = 1024 * 1024;

/// Lo que contesta el Nexus a un pedido que se hizo antes.
pub enum Respuesta {
    /// `{ok, personaje, nuevo}` o `{ok: false, motivo}`.
    Entrada { id: u32, valor: Value },
    /// El personaje salió hacia `destino` (ok = guardado y sesión pasada).
    Salida { id: u32, destino: String, ok: bool },
}

pub trait ServicioNexus: Send {
    fn descripcion(&self) -> String;
    fn entrar(&mut self, id: u32, nombre: &str, contrasena: &str, mundo: &str);
    fn guardar(&mut self, personaje: &Map<String, Value>, mundo: &str);
    /// Guarda y libera la sesión (o la pasa a `hacia`). Con `id`, avisa en `respuestas()`.
    fn salir(&mut self, personaje: &Map<String, Value>, mundo: &str, hacia: &str, id: Option<u32>);
    fn latido(&mut self, id: &str, nombre: &str, ip: &str, puerto: u16, jugadores: &[String]);
    fn quitar_mundo(&mut self, id: &str);
    /// `{id, nombre, ip, puerto}` del mundo, si está en línea.
    fn buscar_mundo(&mut self, id: &str) -> Option<Map<String, Value>>;
    fn respuestas(&mut self) -> Vec<Respuesta>;
    /// Auto-mantenimiento: copia de seguridad de los personajes (solo la carpeta local).
    fn copia_de_seguridad(&mut self) {}
}

// --- Local -------------------------------------------------------------------------

pub struct NexusLocal {
    nexus: Nexus,
    carpeta: String,
    pendientes: Vec<Respuesta>,
}

impl NexusLocal {
    pub fn nuevo(carpeta: &Path) -> NexusLocal {
        let _ = std::fs::create_dir_all(carpeta);
        let ruta = carpeta.canonicalize().unwrap_or(carpeta.to_path_buf());
        NexusLocal { nexus: Nexus::new(&ruta), carpeta: ruta.display().to_string(), pendientes: vec![] }
    }
}

impl ServicioNexus for NexusLocal {
    fn descripcion(&self) -> String {
        self.carpeta.clone()
    }

    fn copia_de_seguridad(&mut self) {
        self.nexus.copia_de_seguridad(48);
    }

    fn entrar(&mut self, id: u32, nombre: &str, contrasena: &str, mundo: &str) {
        let valor = self.nexus.entrar(nombre, contrasena, false, mundo);
        self.pendientes.push(Respuesta::Entrada { id, valor });
    }

    fn guardar(&mut self, personaje: &Map<String, Value>, mundo: &str) {
        if let Some(p) = sanear(personaje.clone()) {
            self.nexus.guardar_personaje(&p, mundo);
        }
    }

    fn salir(&mut self, personaje: &Map<String, Value>, mundo: &str, hacia: &str, id: Option<u32>) {
        let ok = sanear(personaje.clone()).is_some_and(|p| self.nexus.salir(&p, mundo, hacia));
        if let Some(id) = id {
            self.pendientes.push(Respuesta::Salida { id, destino: hacia.to_string(), ok });
        }
    }

    fn latido(&mut self, id: &str, nombre: &str, ip: &str, puerto: u16, jugadores: &[String]) {
        self.nexus.registrar_mundo(id, nombre, ip, puerto as i64);
        let nombres: Vec<Value> = jugadores.iter().map(|n| Value::String(n.clone())).collect();
        self.nexus.renovar_sesiones(id, &nombres);
    }

    fn quitar_mundo(&mut self, id: &str) {
        self.nexus.quitar_mundo(id);
    }

    fn buscar_mundo(&mut self, id: &str) -> Option<Map<String, Value>> {
        self.nexus.buscar_mundo(id)
    }

    fn respuestas(&mut self) -> Vec<Respuesta> {
        std::mem::take(&mut self.pendientes)
    }
}

// --- Remoto (HTTPS) ------------------------------------------------------------------

pub struct NexusRemoto {
    url: String,
    cliente: Arc<ClienteHttp>,
    mundos: Arc<Mutex<Map<String, Value>>>,
    enviar: Sender<Respuesta>,
    recibir: Receiver<Respuesta>,
}

struct ClienteHttp {
    host: String,
    puerto: u16,
    clave: String,
    tls: Option<Arc<ClientConfig>>,
}

impl NexusRemoto {
    /// `url`: http(s)://host:puerto. `cert`: el certificado del Nexus en el que confiar.
    pub fn nuevo(url: &str, clave: &str, cert: Option<&Path>) -> Result<NexusRemoto, String> {
        let url = url.trim_end_matches('/').to_string();
        let (https, resto) = match url.split_once("://") {
            Some(("https", r)) => (true, r),
            Some(("http", r)) => (false, r),
            _ => return Err(format!("dirección del Nexus no válida: {url}")),
        };
        let (host, puerto) = match resto.rsplit_once(':') {
            Some((h, p)) => (h.trim_matches(['[', ']']).to_string(), p.parse().map_err(|_| format!("puerto no válido en {url}"))?),
            None => (resto.to_string(), if https { 443 } else { 80 }),
        };
        let tls = if https {
            let proveedor = Arc::new(rustls::crypto::ring::default_provider());
            let constructor = ClientConfig::builder_with_provider(proveedor.clone())
                .with_safe_default_protocol_versions()
                .map_err(|e| e.to_string())?;
            let config = match cert {
                Some(ruta) => {
                    let der = CertificateDer::from_pem_file(ruta)
                        .map_err(|e| format!("no se pudo leer el certificado del Nexus {} ({e})", ruta.display()))?;
                    constructor
                        .dangerous()
                        .with_custom_certificate_verifier(Arc::new(CertificadoFijo { der: der.to_vec(), proveedor }))
                        .with_no_client_auth()
                }
                None => {
                    let raices = rustls::RootCertStore { roots: webpki_roots::TLS_SERVER_ROOTS.to_vec() };
                    constructor.with_root_certificates(raices).with_no_client_auth()
                }
            };
            Some(Arc::new(config))
        } else {
            eprintln!("WARNING: [Nexus] La conexión con {url} va SIN CIFRAR: la clave del Nexus y las contraseñas viajan a la vista. Usa https://.");
            None
        };
        let (enviar, recibir) = channel();
        Ok(NexusRemoto {
            url,
            cliente: Arc::new(ClienteHttp { host, puerto, clave: clave.to_string(), tls }),
            mundos: Arc::new(Mutex::new(Map::new())),
            enviar,
            recibir,
        })
    }

    /// Hace el pedido en otro hilo; `luego` recibe la respuesta allí.
    fn pedir(&self, ruta: &'static str, cuerpo: Value, luego: impl FnOnce(Value) + Send + 'static) {
        let cliente = self.cliente.clone();
        std::thread::spawn(move || luego(cliente.pedir(ruta, &cuerpo)));
    }
}

use rustls::pki_types::pem::PemObject;

impl ClienteHttp {
    fn pedir(&self, ruta: &str, cuerpo: &Value) -> Value {
        match self.intentar(ruta, cuerpo) {
            Ok(v) => v,
            Err(motivo) => {
                eprintln!("WARNING: [Nexus] Sin respuesta de {}:{}{ruta} ({motivo}).", self.host, self.puerto);
                if motivo.contains("certificado") {
                    eprintln!("WARNING: [Nexus] El certificado del Nexus no es el esperado. ¿Falta --nexus-cert=nexus.crt o es de otro Nexus?");
                }
                json!({"ok": false, "motivo": "El Nexus no responde. Inténtalo de nuevo en un momento."})
            }
        }
    }

    fn intentar(&self, ruta: &str, cuerpo: &Value) -> Result<Value, String> {
        let direccion = (self.host.as_str(), self.puerto)
            .to_socket_addrs()
            .map_err(|e| e.to_string())?
            .next()
            .ok_or("dirección desconocida")?;
        let tcp = TcpStream::connect_timeout(&direccion, ESPERA).map_err(|e| e.to_string())?;
        tcp.set_read_timeout(Some(ESPERA)).ok();
        tcp.set_write_timeout(Some(ESPERA)).ok();
        let texto = cuerpo.to_string();
        let pedido = format!(
            "POST {ruta} HTTP/1.1\r\nHost: {}:{}\r\nContent-Type: application/json\r\nX-Clave-Nexus: {}\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{texto}",
            self.host, self.puerto, self.clave, texto.len()
        );
        let mut respuesta = Vec::new();
        match &self.tls {
            Some(config) => {
                let nombre = ServerName::try_from(self.host.clone()).map_err(|e| e.to_string())?;
                let conexion = ClientConnection::new(config.clone(), nombre).map_err(|e| e.to_string())?;
                let mut flujo = StreamOwned::new(conexion, tcp);
                flujo.write_all(pedido.as_bytes()).map_err(traducir)?;
                leer_todo(&mut flujo, &mut respuesta)?;
            }
            None => {
                let mut tcp = tcp;
                tcp.write_all(pedido.as_bytes()).map_err(|e| e.to_string())?;
                leer_todo(&mut tcp, &mut respuesta)?;
            }
        }
        let fin = respuesta.windows(4).position(|w| w == b"\r\n\r\n").ok_or("respuesta incompleta")?;
        let cuerpo = &respuesta[fin + 4..];
        serde_json::from_slice::<Value>(cuerpo).ok().filter(Value::is_object).ok_or_else(|| "respuesta inválida".into())
    }
}

fn leer_todo(flujo: &mut impl Read, destino: &mut Vec<u8>) -> Result<(), String> {
    let mut trozo = [0u8; 16 * 1024];
    loop {
        match flujo.read(&mut trozo) {
            Ok(0) => return Ok(()),
            Ok(n) => {
                destino.extend_from_slice(&trozo[..n]);
                if destino.len() > MAX_RESPUESTA {
                    return Err("respuesta demasiado grande".into());
                }
                if crate::ia::respuesta_completa(destino) {
                    return Ok(());
                }
            }
            // El Nexus cierra sin aviso TLS tras responder: lo leído vale.
            Err(e) if e.kind() == std::io::ErrorKind::UnexpectedEof && !destino.is_empty() => return Ok(()),
            Err(e) => return Err(traducir(e)),
        }
    }
}

fn traducir(e: std::io::Error) -> String {
    let texto = e.to_string();
    if texto.contains("certificate") || texto.contains("Certificate") {
        format!("certificado rechazado: {texto}")
    } else {
        texto
    }
}

/// Solo acepta el certificado exacto del Nexus (como `TLSOptions.client(cert)` de Godot).
#[derive(Debug)]
struct CertificadoFijo {
    der: Vec<u8>,
    proveedor: Arc<rustls::crypto::CryptoProvider>,
}

impl ServerCertVerifier for CertificadoFijo {
    fn verify_server_cert(
        &self, certificado: &CertificateDer<'_>, _intermedios: &[CertificateDer<'_>], _nombre: &ServerName<'_>,
        _ocsp: &[u8], _ahora: UnixTime,
    ) -> Result<ServerCertVerified, rustls::Error> {
        if certificado.as_ref() == self.der.as_slice() {
            Ok(ServerCertVerified::assertion())
        } else {
            Err(rustls::Error::InvalidCertificate(rustls::CertificateError::ApplicationVerificationFailure))
        }
    }

    fn verify_tls12_signature(
        &self, mensaje: &[u8], certificado: &CertificateDer<'_>, firma: &DigitallySignedStruct,
    ) -> Result<HandshakeSignatureValid, rustls::Error> {
        rustls::crypto::verify_tls12_signature(mensaje, certificado, firma, &self.proveedor.signature_verification_algorithms)
    }

    fn verify_tls13_signature(
        &self, mensaje: &[u8], certificado: &CertificateDer<'_>, firma: &DigitallySignedStruct,
    ) -> Result<HandshakeSignatureValid, rustls::Error> {
        rustls::crypto::verify_tls13_signature(mensaje, certificado, firma, &self.proveedor.signature_verification_algorithms)
    }

    fn supported_verify_schemes(&self) -> Vec<SignatureScheme> {
        self.proveedor.signature_verification_algorithms.supported_schemes()
    }
}

impl ServicioNexus for NexusRemoto {
    fn descripcion(&self) -> String {
        self.url.clone()
    }

    fn entrar(&mut self, id: u32, nombre: &str, contrasena: &str, mundo: &str) {
        let enviar = self.enviar.clone();
        let cuerpo = json!({"nombre": nombre, "contrasena": contrasena, "confiar": false, "mundo": mundo});
        self.pedir("/entrar", cuerpo, move |mut r| {
            if r["ok"] == json!(true) {
                match r.get("personaje").and_then(Value::as_object).cloned().and_then(sanear) {
                    Some(p) => r["personaje"] = Value::Object(p),
                    None => r = json!({"ok": false, "motivo": "El Nexus envió un personaje inválido."}),
                }
            }
            let _ = enviar.send(Respuesta::Entrada { id, valor: r });
        });
    }

    fn guardar(&mut self, personaje: &Map<String, Value>, mundo: &str) {
        self.pedir("/guardar", json!({"personaje": personaje, "mundo": mundo}), |_| {});
    }

    fn salir(&mut self, personaje: &Map<String, Value>, mundo: &str, hacia: &str, id: Option<u32>) {
        let (enviar, destino) = (self.enviar.clone(), hacia.to_string());
        self.pedir("/salir", json!({"personaje": personaje, "mundo": mundo, "hacia": hacia}), move |r| {
            if let Some(id) = id {
                let _ = enviar.send(Respuesta::Salida { id, destino, ok: r["ok"] == json!(true) });
            }
        });
    }

    fn latido(&mut self, id: &str, nombre: &str, ip: &str, puerto: u16, jugadores: &[String]) {
        let mundos = self.mundos.clone();
        let cuerpo = json!({"id": id, "nombre": nombre, "ip": ip, "puerto": puerto, "jugadores": jugadores});
        self.pedir("/latido", cuerpo, move |r| {
            if let (Some(true), Some(m)) = (r["ok"].as_bool(), r.get("mundos").and_then(Value::as_object)) {
                *mundos.lock().unwrap() = m.clone();
            }
        });
    }

    fn quitar_mundo(&mut self, id: &str) {
        // Al apagar: se espera la respuesta (un momento) para que llegue antes de cerrar.
        let _ = self.cliente.pedir("/quitar", &json!({"id": id}));
    }

    fn buscar_mundo(&mut self, id: &str) -> Option<Map<String, Value>> {
        self.mundos.lock().unwrap().get(id).and_then(Value::as_object).cloned()
    }

    fn respuestas(&mut self) -> Vec<Respuesta> {
        self.recibir.try_iter().collect()
    }
}
