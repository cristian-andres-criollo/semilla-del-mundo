//! Los datos del Nexus: personajes, cuentas, sesiones y mundos en línea.
//!
//! Sigue `especificacion/nexus.md` y guarda todo en una carpeta con los MISMOS
//! archivos que el Nexus de referencia (`semilla/nexus/nexus.gd`):
//!   personajes/<nombre en minúsculas>.json, sesiones/<nombre>.json, mundos/<id>.json
//! Así una carpeta del Nexus sirve igual para los dos.

use serde_json::{Map, Value, json};
use sha2::{Digest, Sha256};
use std::collections::HashMap;
use std::fs;
use std::path::{Path, PathBuf};
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};

pub const CADUCIDAD_MUNDO_S: f64 = 15.0;
/// Un mundo que lleva más que esto sin latido (se saltó uno: late cada 5 s) se comprueba:
/// si su puerto rechaza la conexión, se apagó de golpe y se da por apagado ya.
pub const LATIDO_ATRASADO_S: f64 = 6.5;
pub const MIN_CONTRASENA: usize = 6;
pub const MAX_CONTRASENA: usize = 64;
pub const ITERACIONES_HASH: usize = 10_000;
pub const MAX_FALLOS: u32 = 5;
pub const BLOQUEO: Duration = Duration::from_secs(30);

pub struct Nexus {
    raiz: PathBuf,
    /// Una sesión sin renovar en este tiempo caduca (los mundos la renuevan cada 5 s).
    pub caducidad_sesion_s: f64,
    fallos: HashMap<String, (u32, Instant)>,
}

/// true si el puerto del mundo rechaza la conexión (nadie escucha: se apagó). Si no
/// contesta a tiempo no se sabe (red lenta, cortafuegos) y se le da por vivo.
fn apagado(d: &Map<String, Value>) -> bool {
    let origen = texto(d.get("origen"), "127.0.0.1");
    let puerto = decimal(d.get("puerto"), 0.0);
    if !(1.0..=65535.0).contains(&puerto) {
        return false;
    }
    let Ok(ip) = origen.parse::<std::net::IpAddr>() else { return false };
    let direccion = std::net::SocketAddr::new(ip, puerto as u16);
    matches!(std::net::TcpStream::connect_timeout(&direccion, Duration::from_millis(800)),
        Err(e) if e.kind() == std::io::ErrorKind::ConnectionRefused)
}

// --- Validaciones -------------------------------------------------------------

/// `^[A-Za-z0-9_]{3,16}$`
pub fn nombre_valido(nombre: &str) -> bool {
    (3..=16).contains(&nombre.len()) && nombre.bytes().all(|b| b.is_ascii_alphanumeric() || b == b'_')
}

/// `^[A-Za-z0-9_-]{1,40}$`
/// Id de una Semilla (un Nexus) en la federación: 3 a 32 de `[a-z0-9_-]`.
pub fn semilla_valida(id: &str) -> bool {
    (3..=32).contains(&id.len()) && id.bytes().all(|b| b.is_ascii_lowercase() || b.is_ascii_digit() || b == b'_' || b == b'-')
}

pub fn mundo_valido(id: &str) -> bool {
    (1..=40).contains(&id.len()) && id.bytes().all(|b| b.is_ascii_alphanumeric() || b == b'_' || b == b'-')
}

/// `^[a-z_][a-z0-9_]{0,19}$`
fn ranura_valida(r: &str) -> bool {
    let b = r.as_bytes();
    !b.is_empty()
        && b.len() <= 20
        && (b[0].is_ascii_lowercase() || b[0] == b'_')
        && b.iter().all(|c| c.is_ascii_lowercase() || c.is_ascii_digit() || *c == b'_')
}

// --- Conversiones (como las de GDScript: int(), float(), str()) ------------------

pub fn entero(v: Option<&Value>, defecto: i64) -> i64 {
    match v {
        None => defecto,
        Some(Value::Number(n)) => n.as_i64().unwrap_or_else(|| n.as_f64().map_or(0, |f| f as i64)),
        Some(Value::Bool(b)) => *b as i64,
        Some(Value::String(s)) => s.trim().parse::<i64>().or_else(|_| s.trim().parse::<f64>().map(|f| f as i64)).unwrap_or(0),
        Some(_) => 0,
    }
}

pub fn decimal(v: Option<&Value>, defecto: f64) -> f64 {
    match v {
        None => defecto,
        Some(Value::Number(n)) => n.as_f64().unwrap_or(0.0),
        Some(Value::Bool(b)) => *b as i64 as f64,
        Some(Value::String(s)) => s.trim().parse().unwrap_or(0.0),
        Some(_) => 0.0,
    }
}

pub fn texto(v: Option<&Value>, defecto: &str) -> String {
    match v {
        None | Some(Value::Null) => defecto.to_string(),
        Some(Value::String(s)) => s.clone(),
        Some(otro) => otro.to_string(),
    }
}

/// Los primeros `n` caracteres (no bytes), como `String.left()`.
pub fn izquierda(s: &str, n: usize) -> String {
    s.chars().take(n).collect()
}

pub fn ahora_unix() -> f64 {
    SystemTime::now().duration_since(UNIX_EPOCH).map(|d| d.as_secs_f64()).unwrap_or(0.0)
}

/// Fecha y hora UTC "AAAA-MM-DDTHH:MM:SS".
pub fn fecha_hora() -> String {
    let s = ahora_unix() as i64;
    let (a, m, d) = civil(s.div_euclid(86_400));
    let r = s.rem_euclid(86_400);
    format!("{a:04}-{m:02}-{d:02}T{:02}:{:02}:{:02}", r / 3600, r % 3600 / 60, r % 60)
}

/// Año, mes y día de un número de días desde 1970-01-01 (algoritmo de H. Hinnant).
/// Cuánto vale un pase de viaje (segundos).
pub const VIDA_PASE_S: f64 = 60.0;

fn huella_pase(pase: &str) -> String {
    hex(&Sha256::digest(format!("semilla-pase:{pase}").as_bytes()))
}

/// Compara dos textos sin delatar cuántos caracteres coinciden (tiempo constante).
pub fn iguales(a: &str, b: &str) -> bool {
    a.len() == b.len() && a.bytes().zip(b.bytes()).fold(0u8, |acc, (x, y)| acc | (x ^ y)) == 0
}

/// "AAAAMMDD-HHMMSS" (UTC), para nombrar las copias de seguridad.
pub fn sello_fecha() -> String {
    let s = ahora_unix() as i64;
    let (a, m, d) = civil(s.div_euclid(86_400));
    let r = s.rem_euclid(86_400);
    format!("{a:04}{m:02}{d:02}-{:02}{:02}{:02}", r / 3600, r % 3600 / 60, r % 60)
}

pub fn civil(dias: i64) -> (i64, u32, u32) {
    let z = dias + 719_468;
    let era = z.div_euclid(146_097);
    let doe = z - era * 146_097;
    let yoe = (doe - doe / 1460 + doe / 36_524 - doe / 146_096) / 365;
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    let mp = (5 * doy + 2) / 153;
    let d = (doy - (153 * mp + 2) / 5 + 1) as u32;
    let m = if mp < 10 { mp + 3 } else { mp - 9 } as u32;
    (yoe + era * 400 + (m <= 2) as i64, m, d)
}

pub fn aleatorio(n: usize) -> Vec<u8> {
    let mut b = vec![0u8; n];
    getrandom::getrandom(&mut b).expect("sin fuente de números aleatorios");
    b
}

fn hex(bytes: &[u8]) -> String {
    bytes.iter().map(|b| format!("{b:02x}")).collect()
}

/// SHA-256 aplicado 10 000 veces a "sal:contraseña" (en hexadecimal).
/// Código de recuperación: 3 grupos de 4 (sin 0/O ni 1/I/L), p. ej. «K7QM-2XPA-9HTB».
const LETRAS_CODIGO: &[u8] = b"23456789ABCDEFGHJKMNPQRSTUVWXYZ";

/// Un código nuevo: guarda su hash en la cuenta y lo devuelve (en claro, una vez).
fn poner_recuperacion(cuenta: &mut serde_json::Map<String, Value>) -> String {
    let bytes = aleatorio(12);
    let mut codigo = String::new();
    for (i, b) in bytes.iter().enumerate() {
        codigo.push(LETRAS_CODIGO[*b as usize % LETRAS_CODIGO.len()] as char);
        if i == 3 || i == 7 {
            codigo.push('-');
        }
    }
    let sal = cuenta.get("sal").and_then(Value::as_str).unwrap_or("").to_string();
    cuenta.insert("recuperacion".into(), json!(hash(&sal, &normalizar_codigo(&codigo))));
    codigo
}

/// «k7qm 2xpa-9htb» → «K7QM2XPA9HTB».
pub fn normalizar_codigo(codigo: &str) -> String {
    codigo.to_uppercase().chars().filter(|c| *c != '-' && !c.is_whitespace()).collect()
}

pub fn hash(sal: &str, contrasena: &str) -> String {
    let mut datos = format!("{sal}:{contrasena}").into_bytes();
    for _ in 0..ITERACIONES_HASH {
        datos = Sha256::digest(&datos).to_vec();
    }
    hex(&datos)
}

/// Corrige tipos y valores de un personaje leído de JSON (archivo o red).
/// Devuelve `None` si no es un personaje.
pub fn sanear(mut d: Map<String, Value>) -> Option<Map<String, Value>> {
    if d.is_empty() || texto(d.get("formato"), "") != "semilla-personaje" {
        return None;
    }
    d.insert("nivel".into(), json!(entero(d.get("nivel"), 1).max(1)));
    d.insert("experiencia".into(), json!(entero(d.get("experiencia"), 0).max(0)));
    d.insert("tono".into(), json!(decimal(d.get("tono"), 0.5)));

    let mut inventario = Map::new();
    if let Some(Value::Object(g)) = d.get("inventario") {
        for (id, v) in g {
            let cantidad = entero(Some(v), 0).clamp(0, 99);
            if cantidad > 0 {
                inventario.insert(id.clone(), json!(cantidad));
            }
        }
    }
    let mut equipo = Map::new();
    if let Some(Value::Object(g)) = d.get("equipo") {
        for (ranura, v) in g {
            let id = texto(Some(v), "");
            if equipo.len() < 8 && ranura_valida(ranura) && !id.is_empty() && inventario.contains_key(&id) {
                equipo.insert(ranura.clone(), json!(id));
            }
        }
    }
    if !matches!(d.get("misiones"), Some(Value::Object(_))) {
        d.insert("misiones".into(), json!({}));
    }
    let mut marcas = Map::new();
    if let Some(Value::Object(g)) = d.get("marcas") {
        for (clave, v) in g {
            if let Value::Number(n) = v {
                if marcas.len() < 500 && clave.chars().count() <= 72 {
                    marcas.insert(clave.clone(), json!(n.as_f64().unwrap_or(0.0).clamp(-1.0e9, 1.0e9)));
                }
            }
        }
    }
    let mut visitados = Map::new();
    if let Some(Value::Object(g)) = d.get("visitados") {
        for (mundo, v) in g {
            if let Value::Object(v) = v {
                if visitados.len() < 200 && mundo_valido(mundo) {
                    visitados.insert(mundo.clone(), json!({
                        "primera": izquierda(&texto(v.get("primera"), ""), 25),
                        "veces": entero(v.get("veces"), 1).clamp(1, 1_000_000),
                    }));
                }
            }
        }
    }
    let mut logros = Map::new();
    if let Some(Value::Object(g)) = d.get("logros") {
        for (clave, l) in g {
            if let Value::Object(l) = l {
                if logros.len() < 500 && clave.chars().count() <= 72 && clave.contains('/') {
                    logros.insert(clave.clone(), json!({
                        "nombre": izquierda(&texto(l.get("nombre"), ""), 60),
                        "fecha": izquierda(&texto(l.get("fecha"), ""), 25),
                    }));
                }
            }
        }
    }
    d.insert("inventario".into(), Value::Object(inventario));
    d.insert("equipo".into(), Value::Object(equipo));
    d.insert("marcas".into(), Value::Object(marcas));
    d.insert("visitados".into(), Value::Object(visitados));
    d.insert("logros".into(), Value::Object(logros));
    // Personas bloqueadas (Cardinal autónomo): nombres válidos, sin repetir, hasta 100.
    let mut bloqueados: Vec<String> = vec![];
    if let Some(Value::Array(g)) = d.get("bloqueados") {
        for b in g.iter().filter_map(Value::as_str) {
            if bloqueados.len() < 100 && nombre_valido(b) && !bloqueados.iter().any(|x| x.eq_ignore_ascii_case(b)) {
                bloqueados.push(b.to_string());
            }
        }
    }
    d.insert("bloqueados".into(), json!(bloqueados));
    // Perfil: una frase propia (hasta 120 caracteres, sin saltos ni caracteres de control).
    let lema: String = d.get("perfil").and_then(|p| p.get("lema")).and_then(Value::as_str).unwrap_or("")
        .chars().filter(|c| !c.is_control()).take(120).collect();
    if lema.trim().is_empty() {
        d.remove("perfil");
    } else {
        d.insert("perfil".into(), json!({"lema": lema.trim()}));
    }
    // Federación: de qué Semilla viene un visitante, y a cuál viajó uno propio.
    for k in ["origen", "de_viaje"] {
        let v = texto(d.get(k), "");
        if !v.is_empty() && !semilla_valida(&v) {
            d.remove(k);
        }
    }
    Some(d)
}

impl Nexus {
    pub fn new(raiz: impl Into<PathBuf>) -> Self {
        Nexus { raiz: raiz.into(), caducidad_sesion_s: 20.0, fallos: HashMap::new() }
    }

    // --- Personajes -------------------------------------------------------------

    pub fn crear_personaje(nombre: &str) -> Map<String, Value> {
        let tono = u32::from_le_bytes(aleatorio(4).try_into().unwrap()) as f64 / u32::MAX as f64;
        let v = json!({
            "formato": "semilla-personaje",
            "version": 1,
            "nombre": nombre,
            "nivel": 1,
            "experiencia": 0,
            "tono": tono,
            "inventario": {},
            "equipo": {},
            "misiones": {},
            "mundo": "",
            "creado": fecha_hora(),
        });
        v.as_object().unwrap().clone()
    }

    /// El personaje guardado (con su "cuenta", solo para uso interno), o `None`.
    /// Si el archivo existe pero está dañado (no es un personaje válido), se
    /// repara solo con la copia de seguridad más reciente que esté bien.
    pub fn cargar_personaje(&self, nombre: &str) -> Option<Map<String, Value>> {
        if !nombre_valido(nombre) {
            return None;
        }
        let ruta = self.ruta_personaje(nombre);
        if let Some(p) = sanear(self.leer(&ruta)) {
            return Some(p);
        }
        if !ruta.exists() {
            return None;
        }
        let reparado = self.reparar_personaje(nombre)?;
        sanear(reparado)
    }

    // --- Copias de seguridad y reparación (auto-mantenimiento) ----------------------

    /// Copia los personajes y las cuentas a `copias/AAAAMMDD-HHMMSS/` y deja solo
    /// las `maximo` más recientes. Devuelve la carpeta creada.
    pub fn copia_de_seguridad(&self, maximo: usize) -> Option<PathBuf> {
        let origen = self.raiz.join("personajes");
        let archivos: Vec<PathBuf> = fs::read_dir(&origen)
            .ok()?
            .flatten()
            .map(|e| e.path())
            .filter(|p| p.extension().is_some_and(|x| x == "json"))
            .collect();
        if archivos.is_empty() {
            return None;
        }
        let nombre = sello_fecha();
        let destino = self.raiz.join("copias").join(&nombre).join("personajes");
        if destino.exists() || fs::create_dir_all(&destino).is_err() {
            return None;
        }
        let mut copiados = 0;
        for a in &archivos {
            // Solo los que están bien: una copia nunca guarda un archivo dañado.
            if sanear(self.leer(a)).is_some() && fs::copy(a, destino.join(a.file_name()?)).is_ok() {
                copiados += 1;
            }
        }
        let mut copias = self.copias();
        while copias.len() > maximo.max(1) {
            let _ = fs::remove_dir_all(copias.remove(0));
        }
        println!("[Nexus] Copia de seguridad {nombre}: {copiados} personajes.");
        Some(destino.parent()?.to_path_buf())
    }

    /// Las copias de seguridad, de la más antigua a la más reciente.
    pub fn copias(&self) -> Vec<PathBuf> {
        let mut copias: Vec<PathBuf> = fs::read_dir(self.raiz.join("copias"))
            .map(|l| l.flatten().map(|e| e.path()).filter(|p| p.is_dir()).collect())
            .unwrap_or_default();
        copias.sort();
        copias
    }

    /// Recupera un personaje dañado desde la copia más reciente que esté bien.
    /// El archivo dañado se guarda aparte (`.danado`) para poder revisarlo.
    fn reparar_personaje(&self, nombre: &str) -> Option<Map<String, Value>> {
        let ruta = self.ruta_personaje(nombre);
        for copia in self.copias().iter().rev() {
            let respaldo = copia.join("personajes").join(ruta.file_name()?);
            let datos = self.leer(&respaldo);
            if sanear(datos.clone()).is_some() {
                let _ = fs::rename(&ruta, ruta.with_extension("json.danado"));
                if self.escribir(&ruta, &datos) {
                    println!(
                        "[Nexus] Reparado el personaje '{nombre}': su archivo estaba dañado y se recuperó de la copia {}.",
                        copia.file_name()?.to_string_lossy()
                    );
                    return Some(datos);
                }
            }
        }
        eprintln!("ERROR: [Nexus] El personaje '{nombre}' está dañado y no hay ninguna copia de seguridad que sirva.");
        None
    }

    /// Guarda el progreso sin tocar la cuenta. Si `mundo` no está vacío y el
    /// personaje juega en otro mundo, no se guarda. Devuelve si quedó guardado.
    pub fn guardar_personaje(&self, personaje: &Map<String, Value>, mundo: &str) -> bool {
        let nombre = texto(personaje.get("nombre"), "");
        if !nombre_valido(&nombre) {
            return false;
        }
        if !mundo.is_empty() {
            if let Some((actual, _)) = self.sesion(&nombre) {
                if actual != mundo {
                    println!("[Nexus] Guardado de '{nombre}' desde '{mundo}' rechazado: ahora juega en '{actual}'.");
                    return false;
                }
            }
        }
        let mut datos = personaje.clone();
        datos.remove("cuenta");
        if let Some(cuenta @ Value::Object(_)) = self.leer(&self.ruta_personaje(&nombre)).remove("cuenta") {
            datos.insert("cuenta".into(), cuenta);
        }
        self.escribir(&self.ruta_personaje(&nombre), &datos)
    }

    fn ruta_personaje(&self, nombre: &str) -> PathBuf {
        self.raiz.join("personajes").join(format!("{}.json", nombre.to_lowercase()))
    }

    // --- Sesiones ------------------------------------------------------------------

    /// (mundo, latido) donde juega el personaje, o `None`.
    pub fn sesion(&self, nombre: &str) -> Option<(String, f64)> {
        if !nombre_valido(nombre) {
            return None;
        }
        let d = self.leer(&self.ruta_sesion(nombre));
        let latido = decimal(d.get("latido"), 0.0);
        if d.is_empty() || ahora_unix() - latido > self.caducidad_sesion_s {
            return None;
        }
        let mundo = texto(d.get("mundo"), "");
        // Sin renovar en un latido y su mundo ya no está: el mundo se cayó, la sesión también.
        if ahora_unix() - latido > LATIDO_ATRASADO_S && mundo_valido(&mundo) && self.buscar_mundo(&mundo).is_none() {
            return None;
        }
        Some((mundo, latido))
    }

    /// Guarda y libera la sesión (o la pasa a `hacia` si viaja).
    pub fn salir(&self, personaje: &Map<String, Value>, mundo: &str, hacia: &str) -> bool {
        self.salir_viaje(personaje, mundo, hacia).0
    }

    /// Como `salir`; si viaja a otro mundo, devuelve también un **pase de viaje**:
    /// el mundo de destino lo acepta en lugar de la contraseña (una sola vez y
    /// durante 60 s). Así viajan también los visitantes de otras Semillas.
    pub fn salir_viaje(&self, personaje: &Map<String, Value>, mundo: &str, hacia: &str) -> (bool, Option<String>) {
        let nombre = texto(personaje.get("nombre"), "");
        if !self.guardar_personaje(personaje, mundo) {
            return (false, None);
        }
        let libre = match self.sesion(&nombre) {
            None => true,
            Some((actual, _)) => actual == mundo,
        };
        let mut pase = None;
        if libre {
            if !hacia.is_empty() {
                pase = Some(self.sesion_con_pase(&nombre, hacia));
            } else {
                let _ = fs::remove_file(self.ruta_sesion(&nombre));
            }
        }
        (true, pase)
    }

    /// Pasa la sesión a `mundo` con un pase nuevo (se guarda solo su huella).
    pub fn sesion_con_pase(&self, nombre: &str, mundo: &str) -> String {
        let pase = hex(&aleatorio(16));
        let d = json!({"mundo": mundo, "latido": ahora_unix(), "pase": huella_pase(&pase), "pase_hasta": ahora_unix() + VIDA_PASE_S});
        self.escribir(&self.ruta_sesion(nombre), d.as_object().unwrap());
        pase
    }

    /// ¿Es válido este pase para entrar en `mundo`? Si lo es, se gasta.
    fn usar_pase(&self, nombre: &str, mundo: &str, pase: &str) -> bool {
        let ruta = self.ruta_sesion(nombre);
        let d = self.leer(&ruta);
        let valido = !pase.is_empty()
            && texto(d.get("mundo"), "") == mundo
            && iguales(&texto(d.get("pase"), ""), &huella_pase(pase))
            && ahora_unix() <= decimal(d.get("pase_hasta"), 0.0);
        if valido {
            self.escribir_sesion(nombre, mundo);
        }
        valido
    }

    /// Libera la sesión de un personaje (por ejemplo, cuando viaja a otra Semilla).
    pub fn liberar_sesion(&self, nombre: &str) {
        let _ = fs::remove_file(self.ruta_sesion(nombre));
    }

    pub fn renovar_sesiones(&self, mundo: &str, nombres: &[Value]) {
        for n in nombres {
            let nombre = texto(Some(n), "");
            if matches!(self.sesion(&nombre), Some((actual, _)) if actual == mundo) {
                self.escribir_sesion(&nombre, mundo);
            }
        }
    }

    fn escribir_sesion(&self, nombre: &str, mundo: &str) {
        let d = json!({"mundo": mundo, "latido": ahora_unix()});
        self.escribir(&self.ruta_sesion(nombre), d.as_object().unwrap());
    }

    fn ruta_sesion(&self, nombre: &str) -> PathBuf {
        self.raiz.join("sesiones").join(format!("{}.json", nombre.to_lowercase()))
    }

    // --- Cuentas -------------------------------------------------------------------

    /// ¿Es esta la contraseña del personaje? (Sin efectos: no cuenta fallos ni toca sesiones.)
    pub fn contrasena_valida(&self, nombre: &str, contrasena: &str) -> bool {
        let Some(p) = self.cargar_personaje(nombre) else { return false };
        match p.get("cuenta") {
            Some(Value::Object(c)) => iguales(&hash(&texto(c.get("sal"), ""), contrasena), &texto(c.get("hash"), "")),
            _ => false,
        }
    }

    /// Un jugador quiere entrar. Devuelve `{ok, personaje, nuevo}` o `{ok: false, motivo}`.
    pub fn entrar(&mut self, nombre: &str, contrasena: &str, confiar: bool, mundo: &str) -> Value {
        self.entrar_con_pase(nombre, contrasena, "", confiar, mundo)
    }

    /// Como `entrar`, pero también con un pase de viaje (en lugar de la contraseña).
    pub fn entrar_con_pase(&mut self, nombre: &str, contrasena: &str, pase: &str, confiar: bool, mundo: &str) -> Value {
        self.entrar_cuenta(nombre, contrasena, pase, confiar, mundo, "")
    }

    /// Como `entrar_con_pase`, con un pedido para la cuenta (JSON, como `semilla/nexus/nexus.gd`):
    /// `{"nueva": …}` cambia la contraseña (con la actual en `contrasena`); `{"recuperacion": …}`
    /// pone `contrasena` como nueva si el código es el de la cuenta. La respuesta puede traer
    /// `recuperacion` (un código nuevo, se muestra una vez) y `aviso`.
    pub fn entrar_cuenta(&mut self, nombre: &str, contrasena: &str, pase: &str, confiar: bool, mundo: &str, cuenta: &str) -> Value {
        let pedido: serde_json::Map<String, Value> = serde_json::from_str(cuenta).ok().and_then(|v: Value| v.as_object().cloned()).unwrap_or_default();
        let recuperar = normalizar_codigo(&texto(pedido.get("recuperacion"), ""));
        let nueva = texto(pedido.get("nueva"), "");
        let mut codigo_nuevo = String::new();
        let mut aviso = String::new();
        let nombre = nombre.trim();
        let con_pase = !pase.is_empty() && nombre_valido(nombre) && !mundo.is_empty() && self.usar_pase(nombre, mundo, pase);
        if !pase.is_empty() && !con_pase && contrasena.is_empty() {
            return json!({"ok": false, "motivo": "El pase de viaje caducó o no es válido. Vuelve a entrar con tu contraseña."});
        }
        let confiar = confiar || con_pase;
        let nombre = nombre.trim();
        if !nombre_valido(nombre) {
            return json!({"ok": false, "motivo": "Nombre no válido: usa de 3 a 16 letras, números o _ (sin espacios ni tildes)."});
        }
        let clave_fallos = nombre.to_lowercase();
        let (fallos, ultimo) = self.fallos.get(&clave_fallos).copied().unwrap_or((0, Instant::now() - BLOQUEO));
        if fallos >= MAX_FALLOS && ultimo.elapsed() < BLOQUEO {
            return json!({"ok": false, "motivo": format!("Demasiados intentos fallidos con '{nombre}'. Espera unos segundos.")});
        }
        let guardado = self.cargar_personaje(nombre);
        let nuevo = guardado.is_none();
        let mut escribir = nuevo;
        let mut personaje = guardado.unwrap_or_else(|| Self::crear_personaje(nombre));
        // Un visitante de otra Semilla no tiene contraseña aquí: solo entra por un portal.
        let origen = texto(personaje.get("origen"), "");
        if !confiar && !origen.is_empty() && !matches!(personaje.get("cuenta"), Some(Value::Object(_))) {
            return json!({"ok": false, "motivo": format!(
                "'{nombre}' es un visitante de la Semilla «{origen}»: entra por un portal desde allí.")});
        }
        if !confiar {
            let largo = contrasena.chars().count();
            if !(MIN_CONTRASENA..=MAX_CONTRASENA).contains(&largo) {
                return json!({"ok": false, "motivo": format!(
                    "La contraseña debe tener de {MIN_CONTRASENA} a {MAX_CONTRASENA} caracteres.")});
            }
            match personaje.get_mut("cuenta") {
                Some(Value::Object(c)) if c.contains_key("sal") && c.contains_key("hash") => {
                    let sal = texto(c.get("sal"), "");
                    if !recuperar.is_empty() {
                        // Olvidó la contraseña: el código de recuperación pone `contrasena` como la nueva.
                        if texto(c.get("recuperacion"), "").is_empty() || hash(&sal, &recuperar) != texto(c.get("recuperacion"), "") {
                            self.fallos.insert(clave_fallos, (fallos + 1, Instant::now()));
                            return json!({"ok": false, "motivo": format!("El código de recuperación no es el de '{nombre}'.")});
                        }
                        c.insert("hash".into(), json!(hash(&sal, contrasena)));
                        codigo_nuevo = poner_recuperacion(c); // el código se gasta: hay uno nuevo
                        aviso = "Contraseña cambiada con tu código de recuperación.".into();
                        escribir = true;
                    } else if hash(&sal, contrasena) != texto(c.get("hash"), "") {
                        self.fallos.insert(clave_fallos, (fallos + 1, Instant::now()));
                        return json!({"ok": false, "motivo": format!("Contraseña incorrecta para '{nombre}'.")});
                    } else if !nueva.is_empty() {
                        let largo = nueva.chars().count();
                        if !(MIN_CONTRASENA..=MAX_CONTRASENA).contains(&largo) {
                            return json!({"ok": false, "motivo": format!(
                                "La contraseña nueva debe tener de {MIN_CONTRASENA} a {MAX_CONTRASENA} caracteres.")});
                        }
                        c.insert("hash".into(), json!(hash(&sal, &nueva)));
                        aviso = "Contraseña cambiada.".into();
                        escribir = true;
                    }
                    if !c.contains_key("recuperacion") {
                        codigo_nuevo = poner_recuperacion(c); // cuentas de antes: reciben su código
                        escribir = true;
                    }
                }
                _ => {
                    let sal = hex(&aleatorio(16));
                    let h = hash(&sal, contrasena);
                    let mut c = serde_json::Map::new();
                    c.insert("sal".into(), json!(sal));
                    c.insert("hash".into(), json!(h));
                    codigo_nuevo = poner_recuperacion(&mut c);
                    personaje.insert("cuenta".into(), Value::Object(c));
                    escribir = true;
                }
            }
        }
        self.fallos.remove(&clave_fallos);
        // Después de la contraseña: así nadie averigua dónde juega otro.
        if !mundo.is_empty() {
            if let Some((actual, _)) = self.sesion(nombre) {
                if actual != mundo {
                    return json!({"ok": false, "motivo": format!(
                        "'{nombre}' ya está jugando en otro mundo ({actual}). Sal de allí primero o espera unos segundos.")});
                }
            }
            self.escribir_sesion(nombre, mundo);
        }
        if escribir {
            self.escribir(&self.ruta_personaje(nombre), &personaje);
        }
        personaje.remove("cuenta");
        let mut r = json!({"ok": true, "personaje": personaje, "nuevo": nuevo});
        if !codigo_nuevo.is_empty() {
            r["recuperacion"] = json!(codigo_nuevo);
        }
        if !aviso.is_empty() {
            r["aviso"] = json!(aviso);
        }
        r
    }

    // --- Mundos en línea ------------------------------------------------------------

    /// `jugadores`: cuántos hay; `cert`: el certificado público del mundo (PEM), para
    /// que los viajeros de otras Semillas puedan verificarlo.
    pub fn registrar_mundo(&self, id: &str, nombre: &str, ip: &str, puerto: i64, jugadores: usize, cert: &str) {
        self.registrar_mundo_desde(id, nombre, ip, puerto, jugadores, cert, "127.0.0.1");
    }

    /// `origen`: la IP desde la que llegó el latido. Es la que se usa para comprobar si el
    /// mundo sigue vivo (la IP anunciada puede ser una pública que el Nexus no alcanza).
    #[allow(clippy::too_many_arguments)]
    pub fn registrar_mundo_desde(&self, id: &str, nombre: &str, ip: &str, puerto: i64, jugadores: usize, cert: &str, origen: &str) {
        if !mundo_valido(id) {
            return;
        }
        let cert = if cert.len() <= 8192 && cert.contains("BEGIN CERTIFICATE") { cert } else { "" };
        let d = json!({"id": id, "nombre": nombre, "ip": ip, "puerto": puerto, "latido": ahora_unix(),
                       "jugadores": jugadores, "cert": cert, "origen": origen});
        self.escribir(&self.ruta_mundo(id), d.as_object().unwrap());
    }

    pub fn quitar_mundo(&self, id: &str) {
        if mundo_valido(id) {
            let _ = fs::remove_file(self.ruta_mundo(id));
        }
    }

    pub fn buscar_mundo(&self, id: &str) -> Option<Map<String, Value>> {
        if !mundo_valido(id) {
            return None;
        }
        let d = self.leer(&self.ruta_mundo(id));
        let edad = ahora_unix() - decimal(d.get("latido"), 0.0);
        if d.is_empty() || edad > CADUCIDAD_MUNDO_S {
            return None;
        }
        if edad > LATIDO_ATRASADO_S && apagado(&d) {
            // Se cerró de golpe: fuera de la lista ya, sin esperar a que caduque.
            let _ = fs::remove_file(self.ruta_mundo(id));
            return None;
        }
        Some(d)
    }

    pub fn mundos_en_linea(&self) -> Map<String, Value> {
        let mut lista = Map::new();
        let Ok(dir) = fs::read_dir(self.raiz.join("mundos")) else { return lista };
        let mut archivos: Vec<String> = dir.filter_map(|e| e.ok()?.file_name().into_string().ok()).collect();
        archivos.sort();
        for archivo in archivos {
            if let Some(id) = archivo.strip_suffix(".json") {
                if let Some(d) = self.buscar_mundo(id) {
                    lista.insert(texto(d.get("id"), id), Value::Object(d));
                }
            }
        }
        lista
    }

    fn ruta_mundo(&self, id: &str) -> PathBuf {
        self.raiz.join("mundos").join(format!("{id}.json"))
    }

    // --- Archivos ------------------------------------------------------------------

    fn leer(&self, ruta: &Path) -> Map<String, Value> {
        match fs::read_to_string(ruta).ok().and_then(|t| serde_json::from_str::<Value>(&t).ok()) {
            Some(Value::Object(m)) => m,
            _ => Map::new(),
        }
    }

    /// Escribe en un archivo temporal y lo renombra: un corte a mitad nunca deja
    /// un personaje a medio escribir.
    fn escribir(&self, ruta: &Path, datos: &Map<String, Value>) -> bool {
        let temporal = ruta.with_extension("json.tmp");
        let hecho = ruta.parent().map_or(Ok(()), fs::create_dir_all).is_ok()
            && fs::write(&temporal, serde_json::to_string_pretty(datos).unwrap_or_default()).is_ok()
            && fs::rename(&temporal, ruta).is_ok();
        if !hecho {
            eprintln!("ERROR: [Nexus] No se pudo escribir {}", ruta.display());
        }
        hecho
    }
}

#[cfg(test)]
mod pruebas {
    use super::*;

    fn carpeta(nombre: &str) -> PathBuf {
        let c = std::env::temp_dir().join(format!("nexus_prueba_{nombre}_{}", std::process::id()));
        let _ = fs::remove_dir_all(&c);
        c
    }

    #[test]
    fn recuperacion_y_cambio_de_contrasena() {
        // Los mismos casos que semilla/pruebas/prueba_nexus.gd (_probar_recuperacion).
        let raiz = carpeta("recuperacion");
        let mut n = Nexus::new(&raiz);
        let r = n.entrar("Lisbeth", "martillo1", false, "");
        let codigo = r["recuperacion"].as_str().unwrap().to_string();
        assert_eq!(codigo.len(), 14);
        let guardado = std::fs::read_to_string(n.ruta_personaje("Lisbeth")).unwrap();
        assert!(!guardado.contains(&codigo) && !guardado.contains(&normalizar_codigo(&codigo)));
        assert!(n.entrar("Lisbeth", "martillo1", false, "").get("recuperacion").is_none());
        let mal = n.entrar_cuenta("Lisbeth", "olvidada-nueva", "", false, "", r#"{"recuperacion":"AAAA-BBBB-CCCC"}"#);
        assert_eq!(mal["ok"], json!(false));
        let pedido = json!({"recuperacion": codigo.to_lowercase().replace('-', " ")}).to_string();
        let r = n.entrar_cuenta("Lisbeth", "olvidada-nueva", "", false, "", &pedido);
        assert_eq!(r["ok"], json!(true));
        let codigo2 = r["recuperacion"].as_str().unwrap().to_string();
        assert!(codigo2 != codigo && r["aviso"].as_str().unwrap().contains("cambiada"));
        assert_eq!(n.entrar("Lisbeth", "martillo1", false, "")["ok"], json!(false));
        assert_eq!(n.entrar("Lisbeth", "olvidada-nueva", false, "")["ok"], json!(true));
        let otra_vez = json!({"recuperacion": codigo}).to_string();
        assert_eq!(n.entrar_cuenta("Lisbeth", "otra-mas", "", false, "", &otra_vez)["ok"], json!(false));
        assert_eq!(n.entrar_cuenta("Lisbeth", "olvidada-nueva", "", false, "", r#"{"nueva":"123"}"#)["ok"], json!(false));
        let r = n.entrar_cuenta("Lisbeth", "olvidada-nueva", "", false, "", r#"{"nueva":"mas-segura-77"}"#);
        assert_eq!(r["aviso"], json!("Contraseña cambiada."));
        assert_eq!(n.entrar("Lisbeth", "mas-segura-77", false, "")["ok"], json!(true));
        assert_eq!(n.entrar_cuenta("Lisbeth", "equivocada", "", false, "", r#"{"nueva":"hackeada-1"}"#)["ok"], json!(false));
        assert_eq!(n.entrar("Lisbeth", "hackeada-1", false, "")["ok"], json!(false));
    }

    #[test]
    fn hash_igual_que_el_de_referencia() {
        // Calculado con Python: sha256 aplicado 10 000 veces a b"abc:secreto1".
        assert_eq!(hash("abc", "secreto1"), include_str!("../pruebas/hash_abc_secreto1.txt").trim());
    }

    #[test]
    fn validaciones() {
        assert!(nombre_valido("Kirito_7") && !nombre_valido("ab") && !nombre_valido("con espacio") && !nombre_valido("ñandú"));
        assert!(mundo_valido("valle-2") && !mundo_valido("") && !mundo_valido("../x"));
        assert!(ranura_valida("arma") && ranura_valida("_x1") && !ranura_valida("Arma") && !ranura_valida("1a"));
    }

    #[test]
    fn fechas() {
        assert_eq!(civil(0), (1970, 1, 1));
        assert_eq!(civil(20_774), (2026, 11, 17));
        assert_eq!(civil(-1), (1969, 12, 31));
    }

    #[test]
    fn sanear_corrige_y_limita() {
        let d = json!({
            "formato": "semilla-personaje", "nombre": "Ana", "nivel": -3, "experiencia": 12.7,
            "inventario": {"pocion": 150.0, "nada": 0, "espada": 1},
            "equipo": {"arma": "espada", "Mala": "espada", "armadura": "no_la_tiene"},
            "misiones": [], "marcas": {"valle/a": 3, "valle/b": "texto"},
            "visitados": {"valle": {"primera": "2026-11-17T22:31:05xxxxxxxxxxxx", "veces": 0}, "../x": {}},
            "logros": {"valle/l": {"nombre": "Explorador"}, "sin_barra": {"nombre": "x"}},
            "otro": "se conserva"
        });
        let s = sanear(d.as_object().unwrap().clone()).unwrap();
        assert_eq!(s["nivel"], json!(1));
        assert_eq!(s["experiencia"], json!(12));
        assert_eq!(s["inventario"], json!({"pocion": 99, "espada": 1}));
        assert_eq!(s["equipo"], json!({"arma": "espada"}));
        assert_eq!(s["misiones"], json!({}));
        assert_eq!(s["marcas"], json!({"valle/a": 3.0}));
        assert_eq!(s["visitados"], json!({"valle": {"primera": "2026-11-17T22:31:05xxxxxx", "veces": 1}}));
        assert_eq!(s["logros"], json!({"valle/l": {"nombre": "Explorador", "fecha": ""}}));
        assert_eq!(s["otro"], json!("se conserva"));
        assert!(sanear(json!({"formato": "otro"}).as_object().unwrap().clone()).is_none());
    }

    #[test]
    fn un_mundo_que_se_cae_de_golpe_se_detecta_enseguida() {
        let raiz = carpeta("caidas");
        let n = Nexus::new(&raiz);
        // Un puerto donde escucha alguien (vivo) y otro donde ya nadie escucha (caído).
        let vivo = std::net::TcpListener::bind("127.0.0.1:0").unwrap();
        let puerto_vivo = vivo.local_addr().unwrap().port() as i64;
        let puerto_caido = std::net::TcpListener::bind("127.0.0.1:0").unwrap().local_addr().unwrap().port() as i64;
        n.registrar_mundo("vivo", "Vivo", "203.0.113.5", puerto_vivo, 0, "");
        n.registrar_mundo("caido", "Caído", "203.0.113.5", puerto_caido, 1, "");
        // Los dos se saltaron un latido (hace 8 s), y Asuna jugaba en el caído.
        for id in ["vivo", "caido"] {
            let ruta = raiz.join(format!("mundos/{id}.json"));
            let mut d: Map<String, Value> = serde_json::from_str(&fs::read_to_string(&ruta).unwrap()).unwrap();
            d.insert("latido".into(), json!(ahora_unix() - 8.0));
            fs::write(&ruta, Value::Object(d).to_string()).unwrap();
        }
        fs::create_dir_all(raiz.join("sesiones")).unwrap();
        fs::write(raiz.join("sesiones/asuna.json"), json!({"mundo": "caido", "latido": ahora_unix() - 8.0}).to_string()).unwrap();
        assert!(n.buscar_mundo("vivo").is_some(), "si su puerto contesta, sigue en la lista");
        assert!(n.sesion("Asuna").is_none(), "la sesión en un mundo caído se libera sin esperar 20 s");
        assert!(n.buscar_mundo("caido").is_none(), "el mundo caído sale de la lista");
        assert!(!raiz.join("mundos/caido.json").exists());
        drop(vivo);
    }

    #[test]
    fn cuentas_sesiones_y_mundos() {
        let raiz = carpeta("cuentas");
        let mut n = Nexus::new(&raiz);
        let r = n.entrar("Kirito", "secreto1", false, "valle");
        assert_eq!(r["ok"], json!(true), "{r}");
        assert_eq!(r["nuevo"], json!(true));
        assert!(r["personaje"].get("cuenta").is_none(), "la cuenta nunca sale del Nexus");
        // El archivo guarda sal y hash.
        let guardado: Value = serde_json::from_str(&fs::read_to_string(raiz.join("personajes/kirito.json")).unwrap()).unwrap();
        assert_eq!(guardado["cuenta"]["hash"], json!(hash(guardado["cuenta"]["sal"].as_str().unwrap(), "secreto1")));
        // Contraseña corta y equivocada.
        assert_eq!(n.entrar("Kirito", "corta", false, "")["ok"], json!(false));
        assert_eq!(n.entrar("kirito", "otra_clave", false, "valle")["motivo"], json!("Contraseña incorrecta para 'kirito'."));
        // Un personaje en un solo mundo.
        let r = n.entrar("Kirito", "secreto1", false, "desierto");
        assert!(r["motivo"].as_str().unwrap().contains("ya está jugando en otro mundo (valle)"), "{r}");
        // Guardar desde otro mundo no hace nada; desde el suyo, sí (sin tocar la cuenta).
        let mut p = r_personaje(&mut n);
        p.insert("nivel".into(), json!(7));
        p.insert("cuenta".into(), json!({"sal": "x", "hash": "x"}));
        assert!(!n.guardar_personaje(&p, "desierto"));
        assert!(n.guardar_personaje(&p, "valle"));
        assert_eq!(n.cargar_personaje("Kirito").unwrap()["nivel"], json!(7));
        assert_eq!(n.cargar_personaje("Kirito").unwrap()["cuenta"], guardado["cuenta"]);
        // Viajar: la sesión pasa al destino.
        assert!(n.salir(&p, "valle", "desierto"));
        assert_eq!(n.sesion("Kirito").unwrap().0, "desierto");
        assert_eq!(n.entrar("Kirito", "secreto1", false, "desierto")["ok"], json!(true));
        // Una sesión sin renovar caduca.
        n.caducidad_sesion_s = -1.0;
        assert!(n.sesion("Kirito").is_none());
        n.caducidad_sesion_s = 20.0;
        // El anfitrión entra sin contraseña.
        assert_eq!(n.entrar("Anfitrion", "", true, "")["ok"], json!(true));
        // Mundos en línea.
        n.registrar_mundo("valle", "El valle", "127.0.0.1", 7000, 0, "");
        n.registrar_mundo("../malo", "x", "x", 1, 0, "");
        assert_eq!(n.mundos_en_linea().keys().collect::<Vec<_>>(), vec!["valle"]);
        n.quitar_mundo("valle");
        assert!(n.mundos_en_linea().is_empty());
        let _ = fs::remove_dir_all(&raiz);
    }

    fn r_personaje(n: &mut Nexus) -> Map<String, Value> {
        let mut p = n.cargar_personaje("Kirito").unwrap();
        p.remove("cuenta");
        p
    }

    #[test]
    fn copias_y_reparacion() {
        let raiz = carpeta("copias");
        let mut n = Nexus::new(&raiz);
        assert!(n.copia_de_seguridad(3).is_none(), "sin personajes no hay copia");
        assert_eq!(n.entrar("Ana", "secreta1", false, "inicio")["ok"], json!(true));
        let mut p = n.cargar_personaje("Ana").unwrap();
        p.insert("nivel".into(), json!(7));
        assert!(n.guardar_personaje(&p, "inicio"));
        let copia = n.copia_de_seguridad(3).unwrap();
        assert!(copia.join("personajes/ana.json").exists());
        // El archivo se daña (un corte, un disco que falla...): se repara solo.
        fs::write(raiz.join("personajes/ana.json"), "{\"formato\": \"semilla-pers").unwrap();
        let reparado = n.cargar_personaje("Ana").unwrap();
        assert_eq!(reparado["nivel"], json!(7));
        assert!(raiz.join("personajes/ana.json.danado").exists());
        assert_eq!(n.cargar_personaje("Ana").unwrap()["nivel"], json!(7));
        // La cuenta (la contraseña) también vuelve.
        assert_eq!(n.entrar("Ana", "secreta1", false, "inicio")["ok"], json!(true));
        // Solo se guardan las más recientes.
        for i in 0..4 {
            let c = raiz.join("copias").join(format!("19990101-00000{i}"));
            fs::create_dir_all(c.join("personajes")).unwrap();
        }
        std::thread::sleep(Duration::from_millis(1100));
        n.copia_de_seguridad(3).unwrap();
        let copias = n.copias();
        assert_eq!(copias.len(), 3);
        assert!(!copias[0].ends_with("19990101-000000"));
        let _ = fs::remove_dir_all(&raiz);
    }

    #[test]
    fn bloqueo_tras_fallos() {
        let raiz = carpeta("bloqueo");
        let mut n = Nexus::new(&raiz);
        assert_eq!(n.entrar("Asuna", "secreto1", false, "")["ok"], json!(true));
        for _ in 0..MAX_FALLOS {
            assert_eq!(n.entrar("Asuna", "mal_mal", false, "")["ok"], json!(false));
        }
        let r = n.entrar("Asuna", "secreto1", false, "");
        assert!(r["motivo"].as_str().unwrap().starts_with("Demasiados intentos"), "{r}");
        let _ = fs::remove_dir_all(&raiz);
    }
}
