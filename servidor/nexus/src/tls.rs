//! Certificados del Nexus: los mismos archivos y el mismo nombre ("semilla") que
//! `semilla/red/certificados.gd`, para que los mundos lo verifiquen igual.

use rustls::ServerConfig;
use rustls_pki_types::pem::PemObject;
use rustls_pki_types::{CertificateDer, PrivateKeyDer};
use sha2::{Digest, Sha256};
use std::fs;
use std::path::Path;
use std::sync::Arc;

pub const NOMBRE_COMUN: &str = "semilla";
const ANOS_VALIDEZ: i32 = 10;

/// Carga el certificado y la llave; si faltan y `crear`, los crea.
/// Devuelve (configuración TLS, si se creó ahora).
pub fn cargar_o_crear(ruta_cert: &Path, ruta_llave: &Path, crear: bool) -> Result<(Arc<ServerConfig>, bool), String> {
    let mut creado = false;
    if !ruta_cert.exists() || !ruta_llave.exists() {
        if !crear {
            return Err(format!("Falta el certificado {} o su llave {}.", ruta_cert.display(), ruta_llave.display()));
        }
        crear_par(ruta_cert, ruta_llave)?;
        creado = true;
    }
    let certs: Vec<CertificateDer<'static>> = CertificateDer::pem_file_iter(ruta_cert)
        .and_then(|i| i.collect::<Result<_, _>>())
        .map_err(|e| format!("El certificado {} no es válido ({e}).", ruta_cert.display()))?;
    if certs.is_empty() {
        return Err(format!("El certificado {} está vacío.", ruta_cert.display()));
    }
    let llave = PrivateKeyDer::from_pem_file(ruta_llave)
        .map_err(|e| format!("La llave {} no es válida ({e}).", ruta_llave.display()))?;
    let config = ServerConfig::builder_with_provider(Arc::new(rustls::crypto::ring::default_provider()))
        .with_safe_default_protocol_versions()
        .map_err(|e| e.to_string())?
        .with_no_client_auth()
        .with_single_cert(certs, llave)
        .map_err(|e| format!("El certificado y la llave no encajan ({e})."))?;
    Ok((Arc::new(config), creado))
}

/// Crea una llave y su certificado autofirmado (CN y nombre "semilla").
/// No sobrescribe archivos existentes.
fn crear_par(ruta_cert: &Path, ruta_llave: &Path) -> Result<(), String> {
    if ruta_cert.exists() || ruta_llave.exists() {
        return Err(format!("Ya existe {} o {}.", ruta_cert.display(), ruta_llave.display()));
    }
    for ruta in [ruta_cert, ruta_llave] {
        if let Some(c) = ruta.parent() {
            fs::create_dir_all(c).map_err(|e| format!("No se pudo crear {} ({e}).", c.display()))?;
        }
    }
    let ano = crate::datos::civil(crate::datos::ahora_unix() as i64 / 86_400).0 as i32;
    let llave = rcgen::KeyPair::generate().map_err(|e| e.to_string())?;
    let mut p = rcgen::CertificateParams::new(vec![NOMBRE_COMUN.to_string()]).map_err(|e| e.to_string())?;
    p.distinguished_name = rcgen::DistinguishedName::new();
    p.distinguished_name.push(rcgen::DnType::CommonName, NOMBRE_COMUN);
    p.distinguished_name.push(rcgen::DnType::OrganizationName, "La Semilla del Mundo");
    p.distinguished_name.push(rcgen::DnType::CountryName, "CO");
    p.not_before = rcgen::date_time_ymd(ano - 1, 1, 1);
    p.not_after = rcgen::date_time_ymd(ano + ANOS_VALIDEZ, 1, 1);
    let cert = p.self_signed(&llave).map_err(|e| e.to_string())?;
    // La llave primero: si algo falla a medias, no queda un certificado sin llave.
    escribir_privado(ruta_llave, &llave.serialize_pem())?;
    fs::write(ruta_cert, cert.pem()).map_err(|e| format!("No se pudo guardar {} ({e}).", ruta_cert.display()))
}

fn escribir_privado(ruta: &Path, texto: &str) -> Result<(), String> {
    use std::io::Write;
    let mut o = fs::OpenOptions::new();
    o.write(true).create_new(true);
    #[cfg(unix)]
    std::os::unix::fs::OpenOptionsExt::mode(&mut o, 0o600);
    o.open(ruta)
        .and_then(|mut f| f.write_all(texto.as_bytes()))
        .map_err(|e| format!("No se pudo guardar {} ({e}).", ruta.display()))
}

/// Huella SHA-256 del certificado ("AB:CD:..."), la de `openssl x509 -fingerprint -sha256`.
pub fn huella(ruta_cert: &Path) -> String {
    match CertificateDer::from_pem_file(ruta_cert) {
        Ok(der) => Sha256::digest(der.as_ref()).iter().map(|b| format!("{b:02X}")).collect::<Vec<_>>().join(":"),
        Err(_) => "?".into(),
    }
}
