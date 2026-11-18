//! Cómo habla Cardinal con el Nexus. Ahora: una carpeta local (la misma que usan
//! `semilla-nexus` y los mundos de Godot con --nexus=CARPETA), con la biblioteca
//! del Nexus en Rust. Pendiente: el Nexus en red (HTTPS).

use semilla_nexus::datos::{Nexus, sanear};
use serde_json::{Map, Value};
use std::path::Path;

pub trait ServicioNexus: Send {
    fn descripcion(&self) -> String;
    /// `{ok, personaje, nuevo}` o `{ok: false, motivo}`.
    fn entrar(&mut self, nombre: &str, contrasena: &str, mundo: &str) -> Value;
    fn guardar(&mut self, personaje: &Map<String, Value>, mundo: &str) -> bool;
    fn salir(&mut self, personaje: &Map<String, Value>, mundo: &str, hacia: &str) -> bool;
    fn latido(&mut self, id: &str, nombre: &str, ip: &str, puerto: u16, jugadores: &[String]);
    fn quitar_mundo(&mut self, id: &str);
    /// `{id, nombre, ip, puerto}` del mundo, si está en línea.
    fn buscar_mundo(&mut self, id: &str) -> Option<Map<String, Value>>;
}

pub struct NexusLocal {
    nexus: Nexus,
    carpeta: String,
}

impl NexusLocal {
    pub fn nuevo(carpeta: &Path) -> NexusLocal {
        let _ = std::fs::create_dir_all(carpeta);
        let ruta = carpeta.canonicalize().unwrap_or(carpeta.to_path_buf());
        NexusLocal { nexus: Nexus::new(&ruta), carpeta: ruta.display().to_string() }
    }
}

impl ServicioNexus for NexusLocal {
    fn descripcion(&self) -> String {
        self.carpeta.clone()
    }

    fn entrar(&mut self, nombre: &str, contrasena: &str, mundo: &str) -> Value {
        self.nexus.entrar(nombre, contrasena, false, mundo)
    }

    fn guardar(&mut self, personaje: &Map<String, Value>, mundo: &str) -> bool {
        match sanear(personaje.clone()) {
            Some(p) => self.nexus.guardar_personaje(&p, mundo),
            None => false,
        }
    }

    fn salir(&mut self, personaje: &Map<String, Value>, mundo: &str, hacia: &str) -> bool {
        match sanear(personaje.clone()) {
            Some(p) => self.nexus.salir(&p, mundo, hacia),
            None => false,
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
}
