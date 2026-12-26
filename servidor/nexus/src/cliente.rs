//! Cliente HTTPS mínimo para hablar con un Nexus (el de un mundo con su Nexus, o
//! un Nexus con otro Nexus federado). Con un certificado fijado solo acepta ESE
//! certificado (el que el Nexus crea en su carpeta tls/); sin él, uno reconocido
//! por una autoridad. Una conexión por pedido, con 6 s como máximo.

use rustls::client::danger::{HandshakeSignatureValid, ServerCertVerified, ServerCertVerifier};
use rustls::pki_types::{CertificateDer, ServerName, UnixTime};
use rustls::pki_types::pem::PemObject;
use rustls::{ClientConfig, ClientConnection, DigitallySignedStruct, SignatureScheme, StreamOwned};
use serde_json::{Value, json};
use std::io::{Read, Write};
use std::net::{TcpStream, ToSocketAddrs};
use std::path::Path;
use std::sync::Arc;
use std::time::Duration;

const ESPERA: Duration = Duration::from_secs(6);
const MAX_RESPUESTA: usize = 1024 * 1024;

pub struct ClienteHttp {
    host: String,
    puerto: u16,
    /// Cabeceras que van en cada pedido (la clave del Nexus o de la federación).
    cabeceras: Vec<(String, String)>,
    tls: Option<Arc<ClientConfig>>,
}

impl ClienteHttp {
    /// `url`: http(s)://host:puerto. `cert`: el certificado en el que confiar.
    pub fn nuevo(url: &str, cert: Option<&Path>, cabeceras: Vec<(String, String)>) -> Result<ClienteHttp, String> {
        let der = match cert {
            Some(ruta) => Some(CertificateDer::from_pem_file(ruta)
                .map_err(|e| format!("no se pudo leer el certificado {} ({e})", ruta.display()))?.to_vec()),
            None => None,
        };
        Self::con_der(url, der, cabeceras)
    }

    /// Como `nuevo`, con el certificado en texto PEM (el que manda una Semilla al anunciarse en la red).
    pub fn nuevo_pem(url: &str, pem: Option<&str>, cabeceras: Vec<(String, String)>) -> Result<ClienteHttp, String> {
        let der = match pem.filter(|p| !p.trim().is_empty()) {
            Some(p) => Some(CertificateDer::from_pem_slice(p.as_bytes()).map_err(|e| format!("el certificado no es válido ({e})"))?.to_vec()),
            None => None,
        };
        Self::con_der(url, der, cabeceras)
    }

    fn con_der(url: &str, der: Option<Vec<u8>>, cabeceras: Vec<(String, String)>) -> Result<ClienteHttp, String> {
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
            let config = match der {
                Some(der) => constructor
                    .dangerous()
                    .with_custom_certificate_verifier(Arc::new(CertificadoFijo { der, proveedor }))
                    .with_no_client_auth(),
                None => {
                    let raices = rustls::RootCertStore { roots: webpki_roots::TLS_SERVER_ROOTS.to_vec() };
                    constructor.with_root_certificates(raices).with_no_client_auth()
                }
            };
            Some(Arc::new(config))
        } else {
            eprintln!("WARNING: [Nexus] La conexión con {url} va SIN CIFRAR: las claves viajan a la vista. Usa https://.");
            None
        };
        Ok(ClienteHttp { host, puerto, cabeceras, tls })
    }

    /// GET `ruta`; si falla, `{ok: false, motivo}`.
    pub fn obtener(&self, ruta: &str) -> Value {
        self.intentar_metodo("GET", ruta, None).unwrap_or_else(|m| json!({"ok": false, "motivo": m}))
    }

    /// POST `ruta` con `cuerpo`; si falla, `{ok: false, motivo}`.
    pub fn pedir(&self, ruta: &str, cuerpo: &Value) -> Value {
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
        self.intentar_metodo("POST", ruta, Some(cuerpo))
    }

    fn intentar_metodo(&self, metodo: &str, ruta: &str, cuerpo: Option<&Value>) -> Result<Value, String> {
        let direccion = (self.host.as_str(), self.puerto)
            .to_socket_addrs()
            .map_err(|e| e.to_string())?
            .next()
            .ok_or("dirección desconocida")?;
        let tcp = TcpStream::connect_timeout(&direccion, ESPERA).map_err(|e| e.to_string())?;
        tcp.set_read_timeout(Some(ESPERA)).ok();
        tcp.set_write_timeout(Some(ESPERA)).ok();
        let texto = cuerpo.map(Value::to_string).unwrap_or_default();
        let pedido = format!(
            "{metodo} {ruta} HTTP/1.1\r\nHost: {}:{}\r\nContent-Type: application/json\r\n{}Content-Length: {}\r\nConnection: close\r\n\r\n{texto}",
            self.host, self.puerto, self.cabeceras.iter().map(|(k, v)| format!("{k}: {v}\r\n")).collect::<String>(), texto.len()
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

/// La respuesta HTTP llegó entera (según su Content-Length).
pub fn respuesta_completa(datos: &[u8]) -> bool {
    let Some(fin) = datos.windows(4).position(|w| w == b"\r\n\r\n") else { return false };
    let cabeza = String::from_utf8_lossy(&datos[..fin]).to_lowercase();
    let largo = cabeza
        .lines()
        .find_map(|l| l.strip_prefix("content-length:"))
        .and_then(|v| v.trim().parse::<usize>().ok());
    largo.is_some_and(|l| datos.len() - (fin + 4) >= l)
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
                if respuesta_completa(destino) {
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
