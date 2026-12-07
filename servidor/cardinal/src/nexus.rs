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

use semilla_nexus::cliente::ClienteHttp;
use semilla_nexus::datos::{Nexus, sanear};
use serde_json::{Map, Value, json};
use std::path::Path;
use std::sync::mpsc::{Receiver, Sender, channel};
use std::sync::{Arc, Mutex};

/// Lo que contesta el Nexus a un pedido que se hizo antes.
pub enum Respuesta {
    /// `{ok, personaje, nuevo}` o `{ok: false, motivo}`.
    Entrada { id: u32, valor: Value },
    /// El personaje salió hacia `destino` (ok = guardado y sesión pasada). `viaje`:
    /// el pase de viaje y, si el destino es de otra Semilla, `{ip, puerto, nombre, cert}`.
    Salida { id: u32, destino: String, ok: bool, viaje: Map<String, Value>, motivo: String },
}

pub trait ServicioNexus: Send {
    fn descripcion(&self) -> String;
    /// Con `pase` (el de un viaje) no hace falta la contraseña.
    /// `cuenta`: el pedido para la cuenta (JSON: cambiar o recuperar la contraseña), o "".
    fn entrar(&mut self, id: u32, nombre: &str, contrasena: &str, pase: &str, mundo: &str, cuenta: &str);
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
    /// El certificado público del mundo (PEM): va en el latido para los viajeros de otras Semillas.
    fn usar_cert(&mut self, cert: String);
}

// --- Local -------------------------------------------------------------------------

pub struct NexusLocal {
    nexus: Nexus,
    carpeta: String,
    pendientes: Vec<Respuesta>,
    cert: String,
}

impl NexusLocal {
    pub fn nuevo(carpeta: &Path) -> NexusLocal {
        let _ = std::fs::create_dir_all(carpeta);
        let ruta = carpeta.canonicalize().unwrap_or(carpeta.to_path_buf());
        NexusLocal { nexus: Nexus::new(&ruta), carpeta: ruta.display().to_string(), pendientes: vec![], cert: String::new() }
    }
}

impl ServicioNexus for NexusLocal {
    fn descripcion(&self) -> String {
        self.carpeta.clone()
    }

    fn copia_de_seguridad(&mut self) {
        self.nexus.copia_de_seguridad(48);
    }

    fn usar_cert(&mut self, cert: String) {
        self.cert = cert;
    }

    fn entrar(&mut self, id: u32, nombre: &str, contrasena: &str, pase: &str, mundo: &str, cuenta: &str) {
        let valor = self.nexus.entrar_cuenta(nombre, contrasena, pase, false, mundo, cuenta);
        self.pendientes.push(Respuesta::Entrada { id, valor });
    }

    fn guardar(&mut self, personaje: &Map<String, Value>, mundo: &str) {
        if let Some(p) = sanear(personaje.clone()) {
            self.nexus.guardar_personaje(&p, mundo);
        }
    }

    fn salir(&mut self, personaje: &Map<String, Value>, mundo: &str, hacia: &str, id: Option<u32>) {
        let (mut ok, mut viaje, mut motivo) = (false, Map::new(), String::new());
        if hacia.contains('@') {
            motivo = "Para viajar a otra Semilla hace falta el Nexus en red (semilla-nexus con federacion.json).".into();
        } else if let Some(p) = sanear(personaje.clone()) {
            let (hecho, pase) = self.nexus.salir_viaje(&p, mundo, hacia);
            ok = hecho;
            if let Some(pase) = pase {
                viaje.insert("pase".into(), json!(pase));
            }
        }
        if let Some(id) = id {
            self.pendientes.push(Respuesta::Salida { id, destino: hacia.to_string(), ok, viaje, motivo });
        }
    }

    fn latido(&mut self, id: &str, nombre: &str, ip: &str, puerto: u16, jugadores: &[String]) {
        self.nexus.registrar_mundo(id, nombre, ip, puerto as i64, jugadores.len(), &self.cert);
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
    cert: String,
    url: String,
    cliente: Arc<ClienteHttp>,
    mundos: Arc<Mutex<Map<String, Value>>>,
    enviar: Sender<Respuesta>,
    recibir: Receiver<Respuesta>,
}

impl NexusRemoto {
    /// `url`: http(s)://host:puerto. `cert`: el certificado del Nexus en el que confiar.
    pub fn nuevo(url: &str, clave: &str, cert: Option<&Path>) -> Result<NexusRemoto, String> {
        let url = url.trim_end_matches('/').to_string();
        let cliente = ClienteHttp::nuevo(&url, cert, vec![("X-Clave-Nexus".into(), clave.to_string())])?;
        let (enviar, recibir) = channel();
        Ok(NexusRemoto { cert: String::new(), url, cliente: Arc::new(cliente), mundos: Arc::new(Mutex::new(Map::new())), enviar, recibir })
    }

    /// Hace el pedido en otro hilo; `luego` recibe la respuesta allí.
    fn pedir(&self, ruta: &'static str, cuerpo: Value, luego: impl FnOnce(Value) + Send + 'static) {
        let cliente = self.cliente.clone();
        std::thread::spawn(move || luego(cliente.pedir(ruta, &cuerpo)));
    }
}

impl ServicioNexus for NexusRemoto {
    fn descripcion(&self) -> String {
        self.url.clone()
    }

    fn usar_cert(&mut self, cert: String) {
        self.cert = cert;
    }

    fn entrar(&mut self, id: u32, nombre: &str, contrasena: &str, pase: &str, mundo: &str, cuenta: &str) {
        let enviar = self.enviar.clone();
        let cuerpo = json!({"nombre": nombre, "contrasena": contrasena, "pase": pase, "confiar": false, "mundo": mundo, "cuenta": cuenta});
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
                let mut viaje = r.get("viaje").and_then(Value::as_object).cloned().unwrap_or_default();
                if let Some(pase) = r.get("pase").and_then(Value::as_str) {
                    viaje.insert("pase".into(), json!(pase));
                }
                let motivo = r.get("motivo").and_then(Value::as_str).unwrap_or("").to_string();
                let _ = enviar.send(Respuesta::Salida { id, destino, ok: r["ok"] == json!(true), viaje, motivo });
            }
        });
    }

    fn latido(&mut self, id: &str, nombre: &str, ip: &str, puerto: u16, jugadores: &[String]) {
        let mundos = self.mundos.clone();
        let cuerpo = json!({"id": id, "nombre": nombre, "ip": ip, "puerto": puerto, "jugadores": jugadores, "cert": self.cert});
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
