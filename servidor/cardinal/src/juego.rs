//! Cardinal: la autoridad de un mundo. Decide quién entra, simula a jugadores y
//! enemigos, valida cada pedido (especificacion/protocolo.md, «Lo que pide el
//! jugador») y guarda los personajes en el Nexus.
//!
//! Hace lo mismo que el Cardinal de Godot (`semilla/cardinal/`, `core/jugador.gd`,
//! `core/enemigo.gd`) con los mismos mensajes en la consola. Todavía no: NPC y
//! misiones, eventos, grupos, IA, avatares ni contenido propio (ver README).

use crate::fisica::{Cuerpo, GRAVEDAD, V3};
use crate::mundo::{Mundo, num, v3};
use crate::nexus::ServicioNexus;
use crate::reglas::Variables;
use rand::Rng;
use serde_json::{Map, Value, json};
use std::collections::{BTreeMap, HashMap};
use std::time::{Duration, Instant};

const INVULNERABLE_AL_REVIVIR: Duration = Duration::from_millis(2000);
const RADIO_RECOGER: f64 = 2.5;
const DURACION_BOTIN: Duration = Duration::from_secs(60);
const GRACIA_PORTAL: Duration = Duration::from_millis(3000);
const MAX_POR_OBJETO: i64 = 99;
const MAX_CHAT: usize = 140;
const MAX_FICHAS: f64 = 4.0;
const RECARGA_FICHA_MS: f64 = 800.0;
const AYUDA: &str = "Comandos: /p Nombre texto · /g texto · /invitar Nombre · /aceptar · /rechazar · /salir · /decir texto (al NPC cercano) · /pasaporte (tus mundos y logros)";
const MAX_GRUPO: usize = 4;
const RADIO_EXP_GRUPO: f64 = 25.0;
const EXTRA_POR_MIEMBRO: f64 = 0.2;
const DISTANCIA_HABLAR: f64 = 3.5 + 0.5;

/// A quién va un mensaje.
#[derive(Debug, Clone, PartialEq)]
pub enum Destino {
    Todos,
    Uno(u32),
}

#[derive(Debug, Clone)]
pub enum Salida {
    /// Un mensaje. `descartable`: posiciones, que se pueden saltar si el cliente va lento.
    Texto { a: Destino, texto: String, descartable: bool },
    Cerrar(u32),
}

struct Conexion {
    fichas: f64,
    recarga: Instant,
    aviso_portal: Option<Instant>,
}

struct Jugador {
    nombre: String,
    tono: f64,
    nivel: i64,
    experiencia: i64,
    vida: i64,
    vida_max: i64,
    stats: Map<String, Value>,
    recursos: Map<String, Value>,
    inventario: Map<String, Value>,
    equipo: Map<String, Value>,
    misiones: Value,
    cuerpo: Cuerpo,
    entrada: (f64, f64),
    saltar: bool,
    orientacion: f64,
    ultimo_ataque: Option<Instant>,
    invulnerable_hasta: Instant,
    esperas: HashMap<String, Instant>,
    regeneracion: HashMap<String, f64>,
    personaje: Map<String, Value>,
    llegada: Instant,
    viajando: bool,
}

struct Enemigo {
    tipo: String,
    nombre_visible: String,
    vida: i64,
    vida_max: i64,
    nivel: i64,
    stats: Map<String, Value>,
    alcance: f64,
    espera: Duration,
    velocidad: f64,
    vision: f64,
    experiencia: i64,
    reaparicion: f64,
    tamano: f64,
    color: String,
    casa: V3,
    cuerpo: Cuerpo,
    orientacion: f64,
    ultimo_ataque: Option<Instant>,
}

struct Botin {
    objeto: String,
    nombre_visible: String,
    pos: V3,
    reaparicion: f64,
    nacio: Instant,
}

enum Pendiente {
    Enemigo(String, V3),
    Botin(String, V3, f64),
    Cerrar(u32),
}

/// Lo último enviado de una entidad (para mandar solo lo que cambia).
#[derive(Default)]
struct Enviado {
    pos: Option<(V3, f64)>,
    campos: Map<String, Value>,
}

pub struct Juego {
    pub mundo: Mundo,
    nexus: Box<dyn ServicioNexus>,
    pub ip_publica: String,
    pub puerto: u16,
    conexiones: BTreeMap<u32, Conexion>,
    jugadores: BTreeMap<u32, Jugador>,
    enemigos: BTreeMap<u32, Enemigo>,
    botines: BTreeMap<u32, Botin>,
    enviado: HashMap<u32, Enviado>,
    siguiente_entidad: u32,
    // Grupos (como semilla/cardinal/social.gd): id -> miembros (el primero es el líder).
    grupos: BTreeMap<u32, Vec<u32>>,
    grupo_de: HashMap<u32, u32>,
    invitaciones: HashMap<u32, u32>,
    siguiente_grupo: u32,
    pendientes: Vec<(Instant, Pendiente)>,
    salida: Vec<Salida>,
    inicio: Instant,
    /// Reloj de la simulación: avanza con cada paso (así todo cuenta igual de rápido
    /// aunque un paso se retrase, y las pruebas no esperan de verdad).
    reloj: Duration,
}

fn i(m: &Map<String, Value>, k: &str) -> i64 {
    m.get(k).and_then(Value::as_f64).map(|x| x as i64).unwrap_or(0)
}

fn redondeo(x: f64) -> f64 {
    (x * 1000.0).round() / 1000.0
}

fn vec_json(v: V3) -> Value {
    json!([redondeo(v.x), redondeo(v.y), redondeo(v.z)])
}

/// Color de Godot (0-1) en "#rrggbb".
fn color(r: f64, g: f64, b: f64) -> String {
    let c = |x: f64| (x.clamp(0.0, 1.0) * 255.0).round() as u8;
    format!("#{:02x}{:02x}{:02x}", c(r), c(g), c(b))
}

impl Juego {
    pub fn nuevo(mundo: Mundo, nexus: Box<dyn ServicioNexus>, ip_publica: String, puerto: u16) -> Juego {
        let mut juego = Juego {
            mundo,
            nexus,
            ip_publica,
            puerto,
            conexiones: BTreeMap::new(),
            jugadores: BTreeMap::new(),
            enemigos: BTreeMap::new(),
            botines: BTreeMap::new(),
            enviado: HashMap::new(),
            siguiente_entidad: 1000,
            grupos: BTreeMap::new(),
            grupo_de: HashMap::new(),
            invitaciones: HashMap::new(),
            siguiente_grupo: 1,
            pendientes: vec![],
            salida: vec![],
            inicio: Instant::now(),
            reloj: Duration::ZERO,
        };
        for e in juego.mundo.lista("enemigos") {
            let tipo = e.get("tipo").and_then(Value::as_str).unwrap_or("").to_string();
            juego.crear_enemigo(&tipo, v3(e.get("pos"), V3::ZERO));
        }
        for o in juego.mundo.lista("objetos_en_suelo") {
            let objeto = o.get("objeto").and_then(Value::as_str).unwrap_or("").to_string();
            juego.crear_botin(&objeto, v3(o.get("pos"), V3::ZERO), num(o.get("reaparicion"), 30.0));
        }
        juego.latido();
        println!(
            "[Cardinal] Mundo '{}' ({}) en línea con {} enemigos. Anunciado en el Nexus ({}) como {}:{}.",
            juego.mundo.nombre(), juego.mundo.id, juego.enemigos.len(), juego.nexus.descripcion(), juego.ip_publica, juego.puerto
        );
        for falta in juego.mundo.sin_soporte() {
            println!("[Cardinal] Aviso: este servidor todavía no tiene {falta}; el mundo funciona sin eso.");
        }
        juego
    }

    fn ahora(&self) -> Instant {
        self.inicio + self.reloj
    }

    pub fn tomar_salida(&mut self) -> Vec<Salida> {
        std::mem::take(&mut self.salida)
    }

    /// Quiénes reciben los mensajes "a todos" (los que ya recibieron el mundo).
    pub fn conectados(&self) -> Vec<u32> {
        self.conexiones.keys().copied().collect()
    }

    fn enviar(&mut self, a: Destino, mensaje: Value) {
        self.salida.push(Salida::Texto { a, texto: mensaje.to_string(), descartable: false });
    }

    fn aviso(&mut self, id: u32, texto: &str) {
        self.enviar(Destino::Uno(id), json!({"t": "aviso", "texto": texto}));
    }

    fn efecto(&mut self, a: Destino, tipo: &str, id: u32, mut extra: Value) {
        let m = extra.as_object_mut().unwrap();
        m.insert("t".into(), json!("efecto"));
        m.insert("tipo".into(), json!(tipo));
        m.insert("id".into(), json!(id));
        self.enviar(a, extra);
    }

    fn chat(&mut self, id: u32, canal: &str, autor: &str, texto: &str) {
        self.enviar(Destino::Uno(id), json!({"t": "chat", "canal": canal, "autor": autor, "texto": texto}));
    }

    // --- Entrar y salir -------------------------------------------------------

    /// Una conexión se presentó (mensaje `hola`): recibe el mundo y lo que hay en él,
    /// y el Nexus decide si entra.
    pub fn hola(&mut self, id: u32, nombre: &str, contrasena: &str) {
        if self.conexiones.contains_key(&id) {
            return;
        }
        self.conexiones.insert(id, Conexion { fichas: MAX_FICHAS, recarga: self.ahora(), aviso_portal: None });
        println!("[Cardinal] Conexión {id}: esperando su nombre...");
        let mut datos = self.mundo.datos.clone();
        datos.insert("_recursos".into(), json!({}));
        self.enviar(Destino::Uno(id), json!({"t": "mundo", "datos": datos}));
        let entidades: Vec<u32> =
            self.jugadores.keys().chain(self.enemigos.keys()).chain(self.botines.keys()).copied().collect();
        for e in entidades {
            if let Some(m) = self.aparecer(e) {
                self.enviar(Destino::Uno(id), m);
            }
        }
        self.enviar(Destino::Uno(id), json!({"t": "avatares", "mapa": {}}));
        self.presentar(id, nombre, contrasena);
    }

    fn presentar(&mut self, id: u32, nombre: &str, contrasena: &str) {
        let nombre: String = nombre.trim().chars().take(32).collect();
        if !semilla_nexus::datos::nombre_valido(&nombre) {
            return self.rechazar(id, "Nombre no válido: usa de 3 a 16 letras, números o _ (sin espacios ni tildes).");
        }
        let contrasena: String = contrasena.chars().take(128).collect();
        let r = self.nexus.entrar(&nombre, &contrasena, &self.mundo.id);
        if r["ok"] != json!(true) {
            let motivo = r["motivo"].as_str().unwrap_or("El Nexus rechazó la entrada.").to_string();
            return self.rechazar(id, &motivo);
        }
        if self.jugadores.values().any(|j| j.nombre.to_lowercase() == nombre.to_lowercase()) {
            return self.rechazar(id, &format!("'{nombre}' ya está conectado en este mundo."));
        }
        let mut personaje = r["personaje"].as_object().cloned().unwrap_or_default();
        let es_nuevo = r["nuevo"] == json!(true);
        let venia_de = personaje.remove("viene_de").and_then(|v| v.as_str().map(String::from)).unwrap_or_default();
        personaje.insert("mundo".into(), json!(self.mundo.id));
        // Pasaporte: este mundo queda entre los visitados.
        let mut visitados = personaje.get("visitados").and_then(Value::as_object).cloned().unwrap_or_default();
        let mut visita = visitados
            .get(&self.mundo.id)
            .and_then(Value::as_object)
            .cloned()
            .unwrap_or_else(|| json!({"primera": semilla_nexus::datos::fecha_hora(), "veces": 0}).as_object().unwrap().clone());
        visita.insert("veces".into(), json!(i(&visita, "veces") + 1));
        visitados.insert(self.mundo.id.clone(), Value::Object(visita));
        personaje.insert("visitados".into(), Value::Object(visitados));
        self.nexus.guardar(&personaje, &self.mundo.id);
        self.crear_jugador(id, personaje);

        let nivel = self.jugadores[&id].nivel;
        let texto = if es_nuevo {
            format!("¡Bienvenido a la Semilla, {nombre}! Estás en {}.", self.mundo.nombre())
        } else if !venia_de.is_empty() && venia_de != self.mundo.id {
            format!("{nombre} llegó desde '{venia_de}'. Su nivel {nivel} fue convertido a las reglas de {}.", self.mundo.nombre())
        } else {
            format!("Bienvenido de vuelta a {}, {nombre} (nivel {nivel}).", self.mundo.nombre())
        };
        println!("[Cardinal] {texto}");
        self.aviso(id, &texto);
    }

    fn rechazar(&mut self, id: u32, motivo: &str) {
        println!("[Cardinal] Conexión {id} rechazada: {motivo}");
        self.aviso(id, motivo);
        self.pendientes.push((self.ahora() + Duration::from_millis(500), Pendiente::Cerrar(id)));
    }

    /// La conexión se cerró (salió, viajó o se cortó).
    pub fn desconectar(&mut self, id: u32) {
        if self.jugadores.contains_key(&id) {
            self.salir_grupo(id, false);
        }
        if let Some(j) = self.jugadores.get(&id) {
            if !j.viajando {
                let personaje = self.actualizar_personaje(id);
                self.nexus.salir(&personaje, &self.mundo.id, "");
                println!("[Cardinal] {} salió del mundo. Progreso guardado en el Nexus.", j.nombre);
            }
            self.jugadores.remove(&id);
            self.quitar_entidad(id);
        }
        self.conexiones.remove(&id);
    }

    /// El servidor se apaga: todos salen y el mundo deja de anunciarse.
    pub fn cerrar(&mut self) {
        let ids: Vec<u32> = self.jugadores.keys().copied().collect();
        for id in ids {
            self.desconectar(id);
            self.salida.push(Salida::Cerrar(id));
        }
        self.nexus.quitar_mundo(&self.mundo.id);
    }

    fn actualizar_personaje(&self, id: u32) -> Map<String, Value> {
        let j = &self.jugadores[&id];
        let mut p = j.personaje.clone();
        p.insert("nivel".into(), json!(j.nivel));
        p.insert("experiencia".into(), json!(j.experiencia));
        p.insert("inventario".into(), Value::Object(j.inventario.clone()));
        p.insert("equipo".into(), Value::Object(j.equipo.clone()));
        p.insert("misiones".into(), j.misiones.clone());
        p
    }

    fn guardar(&mut self, id: u32) {
        if self.jugadores.get(&id).is_some_and(|j| !j.viajando) {
            let p = self.actualizar_personaje(id);
            self.nexus.guardar(&p, &self.mundo.id);
        }
    }

    /// Cada 5 s: anuncia el mundo, renueva las sesiones y guarda a todos.
    pub fn latido(&mut self) {
        let nombres: Vec<String> = self.jugadores.values().filter(|j| !j.viajando).map(|j| j.nombre.clone()).collect();
        let (id, nombre) = (self.mundo.id.clone(), self.mundo.nombre());
        self.nexus.latido(&id, &nombre, &self.ip_publica, self.puerto, &nombres);
        let ids: Vec<u32> = self.jugadores.keys().copied().collect();
        for id in ids {
            self.guardar(id);
        }
    }

    // --- Entidades ------------------------------------------------------------

    fn crear_jugador(&mut self, id: u32, personaje: Map<String, Value>) {
        let pos = self.punto_libre(None);
        let mut j = Jugador {
            nombre: personaje.get("nombre").and_then(Value::as_str).unwrap_or("Jugador").to_string(),
            tono: num(personaje.get("tono"), 0.5),
            nivel: i(&personaje, "nivel").max(1),
            experiencia: i(&personaje, "experiencia").max(0),
            vida: 1,
            vida_max: 1,
            stats: Map::new(),
            recursos: Map::new(),
            inventario: personaje.get("inventario").and_then(Value::as_object).cloned().unwrap_or_default(),
            equipo: personaje.get("equipo").and_then(Value::as_object).cloned().unwrap_or_default(),
            misiones: personaje.get("misiones").cloned().filter(Value::is_object).unwrap_or(json!({})),
            cuerpo: Cuerpo::nuevo(pos, 0.4, 1.8),
            entrada: (0.0, 0.0),
            saltar: false,
            orientacion: 0.0,
            ultimo_ataque: None,
            invulnerable_hasta: self.ahora(),
            esperas: HashMap::new(),
            regeneracion: HashMap::new(),
            personaje,
            llegada: self.ahora(),
            viajando: false,
        };
        self.aplicar_reglas(&mut j);
        j.vida = j.vida_max;
        llenar_recursos(&mut j);
        self.jugadores.insert(id, j);
        self.anunciar(id);
    }

    /// Las estadísticas del nivel (la conversión) más lo que da el equipo en este mundo.
    fn aplicar_reglas(&self, j: &mut Jugador) {
        let reglas = &self.mundo.reglas;
        let mut nuevas: Map<String, Value> =
            reglas.stats_para_nivel(j.nivel).into_iter().map(|(k, v)| (k, json!(v))).collect();
        for (ranura, objeto) in &j.equipo {
            let Some(def) = objeto.as_str().and_then(|o| self.mundo.catalogo.get(o)).and_then(Value::as_object) else {
                continue;
            };
            if def.get("tipo").and_then(Value::as_str) != Some(ranura) || !reglas.ranuras.contains(ranura) {
                continue;
            }
            for (id, b) in reglas.bonos(def) {
                let v = (i(&nuevas, &id) + b).max(0);
                nuevas.insert(id, json!(v));
            }
        }
        let vida = i(&nuevas, "vida").max(1);
        nuevas.insert("vida".into(), json!(vida));
        j.vida_max = vida;
        j.vida = j.vida.min(vida);
        let mut recursos = Map::new();
        for e in &reglas.estadisticas {
            if e.id != "vida" && e.recurso {
                let maximo = i(&nuevas, &e.id);
                let actual = j.recursos.get(&e.id).and_then(Value::as_i64).unwrap_or(maximo);
                recursos.insert(e.id.clone(), json!(actual.min(maximo)));
            }
        }
        j.stats = nuevas;
        j.recursos = recursos;
    }

    fn crear_enemigo(&mut self, tipo: &str, pos: V3) -> u32 {
        let def = self.mundo.tipos_enemigo().get(tipo).and_then(Value::as_object).cloned().unwrap_or_default();
        let mut stats = Map::new();
        for e in &self.mundo.reglas.estadisticas {
            let v = def.get(&e.id).and_then(Value::as_f64).map(|x| x as i64).unwrap_or(if e.id == "vida" { 30 } else { 0 });
            stats.insert(e.id.clone(), json!(v));
        }
        let vida_max = i(&stats, "vida").max(1);
        let tamano = num(def.get("tamano"), 1.0).clamp(0.3, 5.0);
        let id = self.siguiente_entidad;
        self.siguiente_entidad += 1;
        self.enemigos.insert(id, Enemigo {
            tipo: tipo.to_string(),
            nombre_visible: def.get("nombre").and_then(Value::as_str).unwrap_or(tipo).to_string(),
            vida: vida_max,
            vida_max,
            nivel: (num(def.get("nivel"), 1.0) as i64).max(1),
            stats,
            alcance: num(def.get("alcance_ataque"), 1.5).clamp(0.5, 20.0),
            espera: Duration::from_secs_f64(num(def.get("espera_ataque"), 1.2).clamp(0.2, 30.0)),
            velocidad: num(def.get("velocidad"), 2.5),
            vision: num(def.get("vision"), 8.0),
            experiencia: num(def.get("experiencia"), 10.0) as i64,
            reaparicion: num(def.get("reaparicion"), 8.0),
            tamano,
            color: def.get("color").and_then(Value::as_str).unwrap_or("#cc4d4d").to_string(),
            casa: pos,
            cuerpo: Cuerpo::nuevo(pos, tamano * 0.4, tamano * 0.8),
            orientacion: 0.0,
            ultimo_ataque: None,
        });
        self.anunciar(id);
        id
    }

    fn crear_botin(&mut self, objeto: &str, pos: V3, reaparicion: f64) {
        if !self.mundo.catalogo.contains_key(objeto) {
            return;
        }
        let id = self.siguiente_entidad;
        self.siguiente_entidad += 1;
        let nombre_visible = self.mundo.nombre_objeto(objeto);
        self.botines.insert(id, Botin { objeto: objeto.to_string(), nombre_visible, pos, reaparicion, nacio: self.ahora() });
        self.anunciar(id);
    }

    /// Todos ven aparecer la entidad nueva.
    fn anunciar(&mut self, id: u32) {
        if let Some(m) = self.aparecer(id) {
            let enviado = Enviado { pos: self.posicion(id), campos: self.campos(id) };
            self.enviado.insert(id, enviado);
            self.enviar(Destino::Todos, m);
        }
    }

    fn quitar_entidad(&mut self, id: u32) {
        self.enviado.remove(&id);
        self.enviar(Destino::Todos, json!({"t": "desaparecer", "id": id}));
    }

    fn posicion(&self, id: u32) -> Option<(V3, f64)> {
        if let Some(j) = self.jugadores.get(&id) {
            return Some((j.cuerpo.pos, j.orientacion));
        }
        self.enemigos.get(&id).map(|e| (e.cuerpo.pos, e.orientacion))
    }

    /// Los campos que cambian (los de `cambio`).
    fn campos(&self, id: u32) -> Map<String, Value> {
        let mut m = Map::new();
        if let Some(j) = self.jugadores.get(&id) {
            m.insert("vida".into(), json!(j.vida));
            m.insert("vida_max".into(), json!(j.vida_max));
            m.insert("nivel".into(), json!(j.nivel));
            m.insert("experiencia".into(), json!(j.experiencia));
            m.insert("stats".into(), Value::Object(j.stats.clone()));
            m.insert("recursos".into(), Value::Object(j.recursos.clone()));
            m.insert("inventario".into(), Value::Object(j.inventario.clone()));
            m.insert("equipo".into(), Value::Object(j.equipo.clone()));
            m.insert("misiones".into(), j.misiones.clone());
        } else if let Some(e) = self.enemigos.get(&id) {
            m.insert("vida".into(), json!(e.vida));
            m.insert("vida_max".into(), json!(e.vida_max));
        }
        m
    }

    fn aparecer(&self, id: u32) -> Option<Value> {
        let mut m = Map::new();
        m.insert("t".into(), json!("aparecer"));
        m.insert("id".into(), json!(id));
        if let Some(j) = self.jugadores.get(&id) {
            m.insert("clase".into(), json!("jugador"));
            m.insert("pos".into(), vec_json(j.cuerpo.pos));
            m.insert("giro".into(), json!(redondeo(j.orientacion)));
            m.insert("nombre".into(), json!(j.nombre));
            m.insert("tono".into(), json!(j.tono));
            m.insert("mundo".into(), json!(self.mundo.id));
        } else if let Some(e) = self.enemigos.get(&id) {
            m.insert("clase".into(), json!("enemigo"));
            m.insert("pos".into(), vec_json(e.cuerpo.pos));
            m.insert("giro".into(), json!(redondeo(e.orientacion)));
            m.insert("tipo".into(), json!(e.tipo));
        } else if let Some(b) = self.botines.get(&id) {
            m.insert("clase".into(), json!("botin"));
            m.insert("pos".into(), vec_json(b.pos));
            m.insert("giro".into(), json!(0.0));
            m.insert("objeto".into(), json!(b.objeto));
        } else {
            return None;
        }
        m.extend(self.campos(id));
        Some(Value::Object(m))
    }

    /// 30 veces por segundo: posiciones que cambiaron (estado) y otros campos (cambio).
    pub fn replicar(&mut self) {
        let ids: Vec<u32> = self.jugadores.keys().chain(self.enemigos.keys()).copied().collect();
        let mut filas = vec![];
        let mut cambios = vec![];
        for id in ids {
            let Some((pos, giro)) = self.posicion(id) else { continue };
            let campos = self.campos(id);
            let antes = self.enviado.entry(id).or_default();
            let movio = match antes.pos {
                None => true,
                Some((p, g)) => p.distancia(&pos) > 0.001 || (g - giro).abs() > 0.001,
            };
            if movio {
                antes.pos = Some((pos, giro));
                filas.push(json!([id, redondeo(pos.x), redondeo(pos.y), redondeo(pos.z), redondeo(giro)]));
            }
            let mut cambio = Map::new();
            for (k, v) in campos {
                if antes.campos.get(&k) != Some(&v) {
                    antes.campos.insert(k.clone(), v.clone());
                    cambio.insert(k, v);
                }
            }
            if !cambio.is_empty() {
                cambio.insert("t".into(), json!("cambio"));
                cambio.insert("id".into(), json!(id));
                cambios.push(Value::Object(cambio));
            }
        }
        if !filas.is_empty() {
            let tic = self.reloj.as_millis() as u64;
            let texto = json!({"t": "estado", "tic": tic, "e": filas}).to_string();
            self.salida.push(Salida::Texto { a: Destino::Todos, texto, descartable: true });
        }
        for c in cambios {
            self.enviar(Destino::Todos, c);
        }
    }

    fn punto_libre(&self, excluir: Option<u32>) -> V3 {
        let base = self.mundo.punto_aparicion();
        for intento in 0..13 {
            let mut p = base;
            if intento > 0 {
                let angulo = intento as f64 * 2.4;
                p = p + V3::new(angulo.cos(), 0.0, angulo.sin()) * (1.2 + 0.25 * intento as f64);
            }
            let libre = self.jugadores.iter().all(|(id, j)| {
                Some(*id) == excluir || j.cuerpo.pos.distancia_plana(&p) >= 1.0 || (j.cuerpo.pos.y - p.y).abs() >= 2.5
            });
            if libre {
                return p;
            }
        }
        base
    }

    // --- Simulación -----------------------------------------------------------

    /// Un paso de simulación (60 por segundo).
    pub fn tic(&mut self, dt: f64) {
        self.reloj += Duration::from_secs_f64(dt);
        let ahora = self.ahora();
        self.cumplir_pendientes(ahora);
        let ids: Vec<u32> = self.jugadores.keys().copied().collect();
        for id in &ids {
            self.simular_jugador(*id, dt);
            self.regenerar(*id, dt);
        }
        let enemigos: Vec<u32> = self.enemigos.keys().copied().collect();
        for id in enemigos {
            self.simular_enemigo(id, dt, ahora);
        }
        for id in ids {
            let Some(j) = self.jugadores.get(&id) else { continue };
            if j.cuerpo.pos.y < self.mundo.limite_caida() {
                let nombre = j.nombre.clone();
                self.revivir(id);
                println!("[Cardinal] {nombre} cayó y reapareció.");
            }
            self.revisar_portales(id, ahora);
        }
        self.revisar_botines(ahora);
    }

    fn cumplir_pendientes(&mut self, ahora: Instant) {
        let (listos, resto): (Vec<_>, Vec<_>) = std::mem::take(&mut self.pendientes).into_iter().partition(|(t, _)| *t <= ahora);
        self.pendientes = resto;
        for (_, p) in listos {
            match p {
                Pendiente::Enemigo(tipo, casa) => {
                    self.crear_enemigo(&tipo, casa);
                }
                Pendiente::Botin(objeto, pos, reaparicion) => self.crear_botin(&objeto, pos, reaparicion),
                Pendiente::Cerrar(id) => self.salida.push(Salida::Cerrar(id)),
            }
        }
    }

    fn simular_jugador(&mut self, id: u32, dt: f64) {
        let (velocidad, salto) = (self.mundo.reglas.velocidad, self.mundo.reglas.salto);
        let j = self.jugadores.get_mut(&id).unwrap();
        if !j.cuerpo.en_suelo {
            j.cuerpo.vel.y -= GRAVEDAD * dt;
        } else if j.saltar {
            j.cuerpo.vel.y = salto;
        }
        j.cuerpo.vel.x = j.entrada.0 * velocidad;
        j.cuerpo.vel.z = j.entrada.1 * velocidad;
        j.cuerpo.mover(dt, &self.mundo.bloques);
        let (x, z) = j.entrada;
        if (x * x + z * z).sqrt() > 0.1 {
            j.orientacion = (-x).atan2(-z);
        }
    }

    fn regenerar(&mut self, id: u32, dt: f64) {
        let reglas = &self.mundo.reglas;
        let j = self.jugadores.get_mut(&id).unwrap();
        if j.vida <= 0 {
            return;
        }
        for e in &reglas.estadisticas {
            if !e.recurso || e.regenera <= 0.0 {
                continue;
            }
            let (actual, maximo) = if e.id == "vida" {
                (j.vida, j.vida_max)
            } else {
                (i(&j.recursos, &e.id), i(&j.stats, &e.id))
            };
            if actual >= maximo {
                j.regeneracion.remove(&e.id);
                continue;
            }
            let acumulado = j.regeneracion.get(&e.id).copied().unwrap_or(0.0) + e.regenera * dt;
            let entero = acumulado as i64;
            j.regeneracion.insert(e.id.clone(), acumulado - entero as f64);
            if entero <= 0 {
                continue;
            }
            if e.id == "vida" {
                j.vida = (j.vida + entero).min(j.vida_max);
            } else {
                j.recursos.insert(e.id.clone(), json!((actual + entero).min(maximo)));
            }
        }
    }

    fn simular_enemigo(&mut self, id: u32, dt: f64, ahora: Instant) {
        let Some(e) = self.enemigos.get(&id) else { return };
        if e.vida <= 0 {
            return;
        }
        // Correa: si se alejó mucho de casa, deja de perseguir y vuelve.
        let pos = e.cuerpo.pos;
        let mut objetivo: Option<(u32, V3)> = None;
        if pos.distancia(&e.casa) <= e.vision * 2.0 {
            let mut mejor = e.vision;
            for (jid, j) in &self.jugadores {
                if j.vida <= 0 {
                    continue;
                }
                let d = j.cuerpo.pos.distancia(&pos);
                if d <= mejor {
                    mejor = d;
                    objetivo = Some((*jid, j.cuerpo.pos));
                }
            }
        }
        let destino = objetivo.map(|o| o.1).unwrap_or(e.casa);
        let (hx, hz) = (destino.x - pos.x, destino.z - pos.z);
        let largo = (hx * hx + hz * hz).sqrt();
        let e = self.enemigos.get_mut(&id).unwrap();
        e.cuerpo.vel.x = 0.0;
        e.cuerpo.vel.z = 0.0;
        if largo > 0.3 {
            e.orientacion = (-hx).atan2(-hz);
        }
        let mut atacar = None;
        if let Some((jid, _)) = objetivo.filter(|_| largo <= e.alcance + e.tamano * 0.5) {
            if e.ultimo_ataque.is_none_or(|t| ahora.duration_since(t) >= e.espera) {
                e.ultimo_ataque = Some(ahora);
                atacar = Some(jid);
            }
        } else if largo > 0.3 {
            e.cuerpo.vel.x = hx / largo * e.velocidad;
            e.cuerpo.vel.z = hz / largo * e.velocidad;
        }
        if !e.cuerpo.en_suelo {
            e.cuerpo.vel.y -= GRAVEDAD * dt;
        }
        e.cuerpo.mover(dt, &self.mundo.bloques);
        if let Some(jid) = atacar {
            self.efecto(Destino::Todos, "ataque", id, json!({}));
            let danio = {
                let e = &self.enemigos[&id];
                self.mundo.reglas.danio(&variables_enemigo(e, &self.mundo), &variables_jugador(&self.jugadores[&jid]), None)
            };
            self.danio_a_jugador(jid, danio);
        }
    }

    fn danio_a_jugador(&mut self, id: u32, cantidad: i64) {
        let ahora = self.ahora();
        let Some(j) = self.jugadores.get_mut(&id) else { return };
        if j.vida <= 0 || ahora < j.invulnerable_hasta {
            return;
        }
        j.vida = (j.vida - cantidad).max(0);
        let muerto = j.vida == 0;
        let nombre = j.nombre.clone();
        self.efecto(Destino::Todos, "golpe", id, json!({"cantidad": cantidad}));
        if muerto {
            println!("[Cardinal] {nombre} fue derrotado. Reaparece en el inicio.");
            self.revivir(id);
        }
    }

    fn revivir(&mut self, id: u32) {
        let p = self.punto_libre(Some(id));
        let ahora = self.ahora();
        let j = self.jugadores.get_mut(&id).unwrap();
        j.invulnerable_hasta = ahora + INVULNERABLE_AL_REVIVIR;
        j.vida = j.vida_max;
        llenar_recursos(j);
        j.cuerpo.pos = p;
        j.cuerpo.vel = V3::ZERO;
    }

    fn danio_a_enemigo(&mut self, id: u32, cantidad: i64, atacante: u32) {
        let Some(e) = self.enemigos.get_mut(&id) else { return };
        if e.vida <= 0 {
            return;
        }
        e.vida = (e.vida - cantidad).max(0);
        let muerto = e.vida == 0;
        self.efecto(Destino::Todos, "golpe", id, json!({"cantidad": cantidad}));
        if muerto {
            self.enemigo_murio(id, atacante);
        }
    }

    fn enemigo_murio(&mut self, id: u32, atacante: u32) {
        let e = self.enemigos.remove(&id).unwrap();
        if let Some(j) = self.jugadores.get(&atacante) {
            // En grupo, la experiencia se reparte entre los compañeros cercanos y la
            // derrota cuenta para las misiones de todos.
            let (receptores, cada_uno) = self.repartir(atacante, e.experiencia, e.cuerpo.pos);
            println!("[Cardinal] {} derrotó a {} (+{cada_uno} EXP).", j.nombre, e.nombre_visible);
            if receptores.len() > 1 {
                println!("[Cardinal] El grupo de {} reparte {} EXP entre {} jugadores.", j.nombre, cada_uno * receptores.len() as i64, receptores.len());
            }
            for r in receptores {
                self.ganar_experiencia(r, cada_uno);
                self.registrar_derrota(r, &e.tipo);
            }
        }
        self.enviar(Destino::Todos, json!({"t": "efecto", "tipo": "estallido", "pos": vec_json(e.cuerpo.pos), "color": e.color}));
        let tipos = self.mundo.tipos_enemigo();
        let botin = tipos.get(&e.tipo).and_then(|t| t.get("botin")).and_then(Value::as_array).cloned().unwrap_or_default();
        let mut r = rand::thread_rng();
        for b in botin {
            if r.r#gen::<f64>() < num(b.get("probabilidad"), 1.0) {
                let desvio = V3::new(r.gen_range(-0.3..=0.3), 0.0, r.gen_range(-0.3..=0.3));
                let objeto = b.get("objeto").and_then(Value::as_str).unwrap_or("").to_string();
                self.crear_botin(&objeto, e.cuerpo.pos + desvio, -1.0);
            }
        }
        self.pendientes.push((self.ahora() + Duration::from_secs_f64(e.reaparicion.max(0.0)), Pendiente::Enemigo(e.tipo, e.casa)));
        self.quitar_entidad(id);
    }

    fn ganar_experiencia(&mut self, id: u32, cantidad: i64) {
        let mut subidas = vec![];
        {
            let reglas = &self.mundo.reglas;
            let j = self.jugadores.get_mut(&id).unwrap();
            j.experiencia += cantidad;
            while j.experiencia >= reglas.exp_para_subir(j.nivel) {
                j.experiencia -= reglas.exp_para_subir(j.nivel);
                j.nivel += 1;
                subidas.push(j.nivel);
            }
        }
        for nivel in subidas {
            let mut j = self.jugadores.remove(&id).unwrap();
            self.aplicar_reglas(&mut j);
            j.vida = j.vida_max;
            llenar_recursos(&mut j);
            println!("[Cardinal] {} subió a nivel {nivel}.", j.nombre);
            self.jugadores.insert(id, j);
            self.efecto(Destino::Todos, "subida", id, json!({"cantidad": nivel}));
            self.guardar(id);
        }
    }

    fn revisar_botines(&mut self, ahora: Instant) {
        let ids: Vec<u32> = self.botines.keys().copied().collect();
        for id in ids {
            let b = &self.botines[&id];
            if b.reaparicion < 0.0 && ahora.duration_since(b.nacio) > DURACION_BOTIN {
                self.botines.remove(&id);
                self.quitar_entidad(id);
                continue;
            }
            let (pos, objeto) = (b.pos, b.objeto.clone());
            let jugadores: Vec<u32> = self.jugadores.keys().copied().collect();
            for jid in jugadores {
                let j = &self.jugadores[&jid];
                if j.vida <= 0 || j.cuerpo.pos.distancia_plana(&pos) > RADIO_RECOGER || (j.cuerpo.pos.y - pos.y).abs() > 2.0 {
                    continue;
                }
                if self.dar_objeto(jid, &objeto, 1) {
                    let b = self.botines.remove(&id).unwrap();
                    println!("[Cardinal] {} recogió {}.", self.jugadores[&jid].nombre, b.nombre_visible);
                    if b.reaparicion > 0.0 {
                        self.pendientes.push((ahora + Duration::from_secs_f64(b.reaparicion), Pendiente::Botin(b.objeto, pos, b.reaparicion)));
                    }
                    self.quitar_entidad(id);
                    break;
                }
            }
        }
    }

    fn dar_objeto(&mut self, id: u32, objeto: &str, cantidad: i64) -> bool {
        let nombre = format!("+{}", self.mundo.nombre_objeto(objeto));
        let j = self.jugadores.get_mut(&id).unwrap();
        let actual = i(&j.inventario, objeto);
        if actual >= MAX_POR_OBJETO {
            return false;
        }
        j.inventario.insert(objeto.to_string(), json!((actual + cantidad).min(MAX_POR_OBJETO)));
        self.efecto(Destino::Todos, "texto", id, json!({"texto": nombre, "color": color(0.6, 1.0, 0.6)}));
        true
    }

    fn revisar_portales(&mut self, id: u32, ahora: Instant) {
        let j = &self.jugadores[&id];
        if j.viajando || ahora.duration_since(j.llegada) < GRACIA_PORTAL {
            return;
        }
        let pos = j.cuerpo.pos;
        for portal in self.mundo.lista("portales") {
            let p = v3(portal.get("pos"), V3::ZERO);
            if pos.distancia_plana(&p) <= num(portal.get("radio"), 1.5) && (pos.y - p.y).abs() < 3.0 {
                let destino = portal.get("destino").and_then(Value::as_str).unwrap_or("").to_string();
                self.usar_portal(id, &destino, ahora);
                break;
            }
        }
    }

    fn usar_portal(&mut self, id: u32, destino: &str, ahora: Instant) {
        let Some(servidor) = self.nexus.buscar_mundo(destino) else {
            let c = self.conexiones.get_mut(&id).unwrap();
            if c.aviso_portal.is_none_or(|t| ahora.duration_since(t) > Duration::from_secs(4)) {
                c.aviso_portal = Some(ahora);
                self.aviso(id, &format!(
                    "El mundo '{destino}' no está en línea. Arranca su servidor: --server --mundo={destino} --puerto=OTRO"
                ));
            }
            return;
        };
        self.salir_grupo(id, true); // los grupos son de este mundo
        let mut personaje = self.actualizar_personaje(id);
        personaje.insert("mundo".into(), json!(destino));
        personaje.insert("viene_de".into(), json!(self.mundo.id));
        if !self.nexus.salir(&personaje, &self.mundo.id, destino) {
            self.aviso(id, "El Nexus no responde: no se puede viajar ahora.");
            return;
        }
        let j = self.jugadores.get_mut(&id).unwrap();
        j.viajando = true;
        let (ip, puerto) = (servidor["ip"].as_str().unwrap_or("").to_string(), i(&servidor, "puerto"));
        let nombre = servidor.get("nombre").and_then(Value::as_str).unwrap_or(destino).to_string();
        println!("[Cardinal] {} viaja a '{destino}' ({ip}:{puerto}).", j.nombre);
        self.enviar(Destino::Uno(id), json!({"t": "viajar", "ip": ip, "puerto": puerto, "nombre": nombre}));
    }

    // --- Lo que pide el jugador --------------------------------------------------

    /// Un mensaje de un cliente (ya comprobado que es un objeto con "t").
    pub fn mensaje(&mut self, id: u32, m: &Map<String, Value>) {
        let Some(j) = self.jugadores.get_mut(&id) else { return };
        let texto = |k: &str| m.get(k).and_then(Value::as_str).unwrap_or("").to_string();
        match m.get("t").and_then(Value::as_str).unwrap_or("") {
            "entrada" => {
                let dir = m.get("dir").and_then(Value::as_array);
                let (mut x, mut z) = match dir {
                    Some(a) if a.len() == 2 => (a[0].as_f64().unwrap_or(0.0), a[1].as_f64().unwrap_or(0.0)),
                    _ => (0.0, 0.0),
                };
                let largo = (x * x + z * z).sqrt();
                if !largo.is_finite() {
                    (x, z) = (0.0, 0.0);
                } else if largo > 1.0 {
                    (x, z) = (x / largo, z / largo);
                }
                j.entrada = (x, z);
                j.saltar = m.get("salto").and_then(Value::as_bool).unwrap_or(false);
            }
            "atacar" => self.atacar(id),
            "habilidad" => self.usar_habilidad(id, &texto("id")),
            "usar" => self.usar_objeto(id, &texto("objeto")),
            "chat" => self.recibir_chat(id, &texto("texto")),
            "hablar" => self.hablar(id, &texto("npc")),
            _ => {} // avatares y recursos: todavía no en este servidor
        }
    }

    fn atacar(&mut self, id: u32) {
        let alcance = self.mundo.reglas.alcance_ataque;
        let espera = Duration::from_millis(self.mundo.reglas.espera_ataque_ms());
        let ahora = self.ahora();
        let j = self.jugadores.get_mut(&id).unwrap();
        if j.vida <= 0 || j.ultimo_ataque.is_some_and(|t| ahora.duration_since(t) < espera) {
            return;
        }
        j.ultimo_ataque = Some(ahora);
        let pos = j.cuerpo.pos;
        self.efecto(Destino::Todos, "ataque", id, json!({}));
        let objetivos: Vec<u32> =
            self.enemigos.iter().filter(|(_, e)| e.vida > 0 && e.cuerpo.pos.distancia(&pos) <= alcance).map(|(k, _)| *k).collect();
        for eid in objetivos {
            let Some(e) = self.enemigos.get(&eid) else { continue };
            let danio = self.mundo.reglas.danio(&variables_jugador(&self.jugadores[&id]), &variables_enemigo(e, &self.mundo), None);
            self.danio_a_enemigo(eid, danio, id);
        }
    }

    fn usar_habilidad(&mut self, id: u32, hid: &str) {
        let ahora = self.ahora();
        let reglas = &self.mundo.reglas;
        let Some(h) = reglas.habilidad(hid) else { return };
        let j = &self.jugadores[&id];
        if j.vida <= 0 || j.nivel < h.nivel_minimo || j.esperas.get(hid).is_some_and(|t| ahora < *t) {
            return;
        }
        for (recurso, coste) in &h.coste {
            let disponible = if recurso == "vida" { j.vida } else { i(&j.recursos, recurso) };
            if disponible < *coste {
                let texto = format!("Falta {}", reglas.nombre(recurso));
                self.efecto(Destino::Uno(id), "texto", id, json!({"texto": texto, "color": color(0.6, 0.7, 1.0)}));
                return;
            }
        }
        // Objetivos (antes de pagar: si no hay a quién, no se gasta nada).
        let mut objetivos = vec![];
        if h.objetivo != "propio" {
            let mut mas_cerca = h.alcance;
            for (eid, e) in &self.enemigos {
                let d = e.cuerpo.pos.distancia(&j.cuerpo.pos);
                if e.vida <= 0 || d > h.alcance {
                    continue;
                }
                if h.objetivo == "area" {
                    objetivos.push(*eid);
                } else if d <= mas_cerca {
                    mas_cerca = d;
                    objetivos = vec![*eid];
                }
            }
            if objetivos.is_empty() {
                return;
            }
        }
        let mut cura = vec![];
        if h.objetivo == "propio" {
            cura = reglas.restauracion(h, &variables_jugador(j));
            let util = cura.iter().any(|(r, c)| {
                let (actual, maximo) = if r == "vida" { (j.vida, j.vida_max) } else { (i(&j.recursos, r), i(&j.stats, r)) };
                actual < maximo && *c > 0
            });
            if !util {
                return;
            }
        }
        let (nombre_h, objetivo, alcance, color_h, espera, danio_h) =
            (h.nombre.clone(), h.objetivo.clone(), h.alcance, h.color.clone(), h.espera, h.danio.clone());
        let coste = h.coste.clone();
        let j = self.jugadores.get_mut(&id).unwrap();
        for (recurso, c) in coste {
            if recurso == "vida" {
                j.vida = (j.vida - c).max(1);
            } else {
                let v = i(&j.recursos, &recurso) - c;
                j.recursos.insert(recurso, json!(v));
            }
        }
        j.esperas.insert(hid.to_string(), ahora + Duration::from_secs_f64(espera));
        let nombre = j.nombre.clone();
        let radio = if objetivo == "area" { alcance } else { 1.0 };
        self.efecto(Destino::Todos, "habilidad", id, json!({"texto": nombre_h, "color": color_h, "radio": radio}));
        if objetivo == "propio" {
            let texto: Vec<String> = cura.iter().map(|(r, c)| format!("\"{r}\": {c}")).collect();
            self.restaurar(id, &cura);
            println!("[Cardinal] {nombre} usó {nombre_h} {{ {} }}.", texto.join(", "));
            return;
        }
        println!("[Cardinal] {nombre} usó {nombre_h} sobre {} enemigo(s).", objetivos.len());
        for eid in objetivos {
            let Some(e) = self.enemigos.get(&eid) else { continue };
            let danio = self.mundo.reglas.danio(&variables_jugador(&self.jugadores[&id]), &variables_enemigo(e, &self.mundo), danio_h.as_ref());
            self.danio_a_enemigo(eid, danio, id);
        }
    }

    /// Suma a la vida y los recursos sin pasar del máximo.
    fn restaurar(&mut self, id: u32, cantidades: &[(String, i64)]) {
        let mut textos = vec![];
        {
            let reglas = &self.mundo.reglas;
            let j = self.jugadores.get_mut(&id).unwrap();
            for (recurso, c) in cantidades {
                if recurso == "vida" {
                    j.vida = (j.vida + c).min(j.vida_max);
                } else if j.recursos.contains_key(recurso) {
                    let v = (i(&j.recursos, recurso) + c).min(i(&j.stats, recurso));
                    j.recursos.insert(recurso.clone(), json!(v));
                }
                if *c > 0 {
                    textos.push(format!("+{c} {}", reglas.nombre(recurso)));
                }
            }
        }
        for t in textos {
            self.efecto(Destino::Todos, "texto", id, json!({"texto": t, "color": color(0.4, 1.0, 0.5)}));
        }
    }

    fn usar_objeto(&mut self, id: u32, objeto: &str) {
        let j = &self.jugadores[&id];
        if j.vida <= 0 || i(&j.inventario, objeto) <= 0 {
            return;
        }
        let Some(def) = self.mundo.catalogo.get(objeto).and_then(Value::as_object).cloned() else {
            self.efecto(Destino::Todos, "texto", id, json!({"texto": "Ese objeto no funciona en este mundo", "color": color(1.0, 0.7, 0.3)}));
            return;
        };
        let nombre_objeto = def.get("nombre").and_then(Value::as_str).unwrap_or(objeto).to_string();
        let tipo = def.get("tipo").and_then(Value::as_str).unwrap_or("").to_string();
        if tipo == "consumible" {
            let efecto = self.mundo.reglas.restaura(&def);
            let util = efecto.iter().any(|(r, c)| {
                let (actual, maximo) = if r == "vida" {
                    (j.vida, j.vida_max)
                } else {
                    (j.recursos.get(r).and_then(Value::as_i64).unwrap_or(-1), i(&j.stats, r))
                };
                actual >= 0 && actual < maximo && *c > 0
            });
            if !util {
                if efecto.is_empty() {
                    self.efecto(Destino::Uno(id), "texto", id, json!({"texto": "No hace nada en este mundo", "color": color(1.0, 0.7, 0.3)}));
                }
                return;
            }
            let j = self.jugadores.get_mut(&id).unwrap();
            let quedan = i(&j.inventario, objeto) - 1;
            if quedan <= 0 {
                j.inventario.remove(objeto);
            } else {
                j.inventario.insert(objeto.to_string(), json!(quedan));
            }
            let nombre = j.nombre.clone();
            self.restaurar(id, &efecto);
            if efecto.len() == 1 && efecto[0].0 == "vida" {
                println!("[Cardinal] {nombre} usó {nombre_objeto} (+{} vida).", efecto[0].1);
            } else {
                println!("[Cardinal] {nombre} usó {nombre_objeto} {efecto:?}.");
            }
        } else if self.mundo.reglas.ranuras.contains(&tipo) {
            let mut j = self.jugadores.remove(&id).unwrap();
            if j.equipo.get(&tipo).and_then(Value::as_str) == Some(objeto) {
                j.equipo.remove(&tipo);
                println!("[Cardinal] {} se quitó {nombre_objeto}.", j.nombre);
            } else {
                j.equipo.insert(tipo, json!(objeto));
                println!("[Cardinal] {} equipó {nombre_objeto}.", j.nombre);
            }
            self.aplicar_reglas(&mut j);
            self.jugadores.insert(id, j);
        }
    }

    // --- Chat -------------------------------------------------------------------

    fn recibir_chat(&mut self, id: u32, texto: &str) {
        let limpio: String = texto.chars().filter(|c| (*c as u32) >= 32).collect::<String>().trim().chars().take(MAX_CHAT).collect();
        if limpio.is_empty() {
            return;
        }
        // Anti-spam: hasta 4 mensajes seguidos; se recupera uno cada 0,8 s.
        let ahora = self.ahora();
        let c = self.conexiones.get_mut(&id).unwrap();
        c.fichas = (c.fichas + ahora.duration_since(c.recarga).as_millis() as f64 / RECARGA_FICHA_MS).min(MAX_FICHAS);
        c.recarga = ahora;
        if c.fichas < 1.0 {
            self.chat(id, "sistema", "", "Vas demasiado rápido. Espera un momento.");
            return;
        }
        c.fichas -= 1.0;
        let nombre = self.jugadores[&id].nombre.clone();
        if !limpio.starts_with('/') {
            println!("[Chat] General {nombre}: {limpio}");
            let ids: Vec<u32> = self.jugadores.keys().copied().collect();
            for otro in ids {
                self.chat(otro, "general", &nombre, &limpio);
            }
            return;
        }
        let comando = limpio.split(' ').next().unwrap_or("").to_lowercase();
        let partes: Vec<&str> = limpio.splitn(3, ' ').filter(|p| !p.is_empty()).collect();
        match comando.as_str() {
            "/p" | "/privado" | "/susurrar" => {
                if partes.len() < 3 {
                    return self.sistema(id, "Uso: /p Nombre texto");
                }
                let Some(otro) = self.buscar(partes[1]) else {
                    return self.sistema(id, &format!("'{}' no está en este mundo.", partes[1]));
                };
                let onombre = self.jugadores[&otro].nombre.clone();
                println!("[Chat] Privado {nombre} → {onombre}: {}", partes[2]);
                self.chat(otro, "privado_de", &nombre, partes[2]);
                self.chat(id, "privado_a", &onombre, partes[2]);
            }
            "/g" | "/grupo" => {
                let resto = limpio[comando.len()..].trim().to_string();
                if !self.grupo_de.contains_key(&id) {
                    return self.sistema(id, "No estás en un grupo. Invita a alguien con /invitar Nombre.");
                }
                if resto.is_empty() {
                    return;
                }
                println!("[Chat] Grupo {nombre}: {resto}");
                for m in self.miembros(id) {
                    self.chat(m, "grupo", &nombre, &resto);
                }
            }
            "/invitar" => {
                if partes.len() < 2 {
                    return self.sistema(id, "Uso: /invitar Nombre");
                }
                let destino = partes[1].to_string();
                self.invitar(id, &destino);
            }
            "/aceptar" => self.aceptar(id),
            "/rechazar" => match self.invitaciones.remove(&id) {
                Some(quien) => {
                    self.sistema(id, "Rechazaste la invitación.");
                    if self.jugadores.contains_key(&quien) {
                        self.sistema(quien, &format!("{nombre} rechazó tu invitación."));
                    }
                }
                None => self.sistema(id, "No tienes invitaciones pendientes."),
            },
            "/salir" => {
                if self.grupo_de.contains_key(&id) {
                    self.salir_grupo(id, true);
                } else {
                    self.sistema(id, "No estás en un grupo.");
                }
            }
            "/decir" | "/d" => {
                let dicho = limpio[comando.len()..].trim().to_string();
                self.decir(id, &dicho);
            }
            "/pasaporte" => {
                let t = self.texto_pasaporte(id);
                self.sistema(id, &t);
            }
            "/ayuda" | "/?" => self.sistema(id, AYUDA),
            _ => self.sistema(id, &format!("Comando desconocido. {AYUDA}")),
        }
    }

    fn sistema(&mut self, id: u32, texto: &str) {
        self.chat(id, "sistema", "", texto);
    }

    fn buscar(&self, nombre: &str) -> Option<u32> {
        self.jugadores.iter().find(|(_, j)| j.nombre.to_lowercase() == nombre.to_lowercase()).map(|(k, _)| *k)
    }

    // --- Grupos ------------------------------------------------------------------

    /// Los miembros del grupo de este jugador (solo él si no tiene grupo).
    fn miembros(&self, id: u32) -> Vec<u32> {
        match self.grupo_de.get(&id) {
            Some(g) => self.grupos[g].iter().copied().filter(|m| self.jugadores.contains_key(m)).collect(),
            None => vec![id],
        }
    }

    fn invitar(&mut self, id: u32, nombre_destino: &str) {
        let Some(destino) = self.buscar(nombre_destino) else {
            return self.sistema(id, &format!("'{nombre_destino}' no está en este mundo."));
        };
        if destino == id {
            return self.sistema(id, "No puedes invitarte a ti mismo.");
        }
        if let Some(g) = self.grupo_de.get(&id) {
            if self.grupos[g][0] != id {
                return self.sistema(id, "Solo el líder del grupo puede invitar.");
            }
        }
        let dnombre = self.jugadores[&destino].nombre.clone();
        if self.grupo_de.contains_key(&destino) {
            return self.sistema(id, &format!("{dnombre} ya está en un grupo."));
        }
        if self.grupo_de.get(&id).is_some_and(|g| self.grupos[g].len() >= MAX_GRUPO) {
            return self.sistema(id, &format!("El grupo está lleno (máximo {MAX_GRUPO})."));
        }
        self.invitaciones.insert(destino, id);
        let nombre = self.jugadores[&id].nombre.clone();
        println!("[Cardinal] {nombre} invitó a {dnombre} a su grupo.");
        self.sistema(id, &format!("Invitaste a {dnombre}."));
        self.sistema(destino, &format!("{nombre} te invita a su grupo. Escribe /aceptar o /rechazar."));
    }

    fn aceptar(&mut self, id: u32) {
        let Some(lider) = self.invitaciones.remove(&id) else {
            return self.sistema(id, "No tienes invitaciones pendientes.");
        };
        if !self.jugadores.contains_key(&lider) {
            return self.sistema(id, "Quien te invitó ya no está en este mundo.");
        }
        if self.grupo_de.contains_key(&id) {
            return self.sistema(id, "Ya estás en un grupo. Usa /salir primero.");
        }
        let g = match self.grupo_de.get(&lider) {
            Some(g) => {
                if self.grupos[g].len() >= MAX_GRUPO {
                    return self.sistema(id, "Ese grupo ya está lleno.");
                }
                *g
            }
            None => {
                let g = self.siguiente_grupo;
                self.siguiente_grupo += 1;
                self.grupos.insert(g, vec![lider]);
                self.grupo_de.insert(lider, g);
                g
            }
        };
        self.grupos.get_mut(&g).unwrap().push(id);
        self.grupo_de.insert(id, g);
        // Las invitaciones cruzadas entre miembros ya no tienen sentido.
        let miembros = self.grupos[&g].clone();
        self.invitaciones.retain(|invitado, quien| !(miembros.contains(invitado) && miembros.contains(quien)));
        let (nombre, nlider) = (self.jugadores[&id].nombre.clone(), self.jugadores[&lider].nombre.clone());
        println!("[Cardinal] {nombre} se unió al grupo de {nlider}.");
        for m in self.miembros(id) {
            self.sistema(m, &format!("{nombre} se unió al grupo."));
        }
        self.anunciar_grupo(g);
    }

    /// Saca a un jugador de su grupo (al usar /salir, salir del mundo o viajar).
    fn salir_grupo(&mut self, id: u32, avisar: bool) {
        self.invitaciones.remove(&id);
        let Some(g) = self.grupo_de.remove(&id) else { return };
        let miembros = self.grupos.get_mut(&g).unwrap();
        miembros.retain(|m| *m != id);
        let resto = miembros.clone();
        let nombre = self.jugadores.get(&id).map(|j| j.nombre.clone()).unwrap_or_else(|| "Alguien".into());
        if avisar {
            self.sistema(id, "Dejaste el grupo.");
            self.enviar(Destino::Uno(id), json!({"t": "grupo", "miembros": [], "lider": ""}));
        }
        println!("[Cardinal] {nombre} dejó el grupo.");
        if resto.len() <= 1 {
            // Un grupo de uno no es grupo: se disuelve.
            for p in resto {
                self.grupo_de.remove(&p);
                if self.jugadores.contains_key(&p) {
                    self.sistema(p, &format!("{nombre} dejó el grupo. El grupo se disolvió."));
                    self.enviar(Destino::Uno(p), json!({"t": "grupo", "miembros": [], "lider": ""}));
                }
            }
            self.grupos.remove(&g);
            return;
        }
        for m in self.miembros(resto[0]) {
            self.sistema(m, &format!("{nombre} dejó el grupo."));
        }
        self.anunciar_grupo(g);
    }

    fn anunciar_grupo(&mut self, g: u32) {
        let ids: Vec<u32> = self.grupos[&g].iter().copied().filter(|m| self.jugadores.contains_key(m)).collect();
        let nombres: Vec<String> = ids.iter().map(|m| self.jugadores[m].nombre.clone()).collect();
        let lider = nombres.first().cloned().unwrap_or_default();
        for m in ids {
            self.enviar(Destino::Uno(m), json!({"t": "grupo", "miembros": nombres, "lider": lider}));
        }
    }

    /// Quién se lleva la experiencia: el atacante y, en grupo, los compañeros vivos
    /// cercanos (con un extra por jugar juntos). Devuelve (jugadores, EXP de cada uno).
    fn repartir(&self, atacante: u32, experiencia: i64, pos: V3) -> (Vec<u32>, i64) {
        let cerca: Vec<u32> = self
            .miembros(atacante)
            .into_iter()
            .filter(|m| *m == atacante || (self.jugadores[m].vida > 0 && self.jugadores[m].cuerpo.pos.distancia(&pos) <= RADIO_EXP_GRUPO))
            .collect();
        if cerca.len() <= 1 {
            return (vec![atacante], experiencia);
        }
        let total = experiencia as f64 * (1.0 + EXTRA_POR_MIEMBRO * (cerca.len() - 1) as f64);
        let cada_uno = (total / cerca.len() as f64).ceil() as i64;
        (cerca, cada_uno)
    }

    fn texto_pasaporte(&self, id: u32) -> String {
        let p = self.actualizar_personaje(id);
        let j = &self.jugadores[&id];
        let visitados = p.get("visitados").and_then(Value::as_object).cloned().unwrap_or_default();
        let logros = p.get("logros").and_then(Value::as_object).cloned().unwrap_or_default();
        let mundos: Vec<String> = visitados
            .iter()
            .map(|(m, v)| {
                let veces = v.get("veces").and_then(Value::as_f64).unwrap_or(1.0) as i64;
                format!("{m} ({veces} {})", if veces == 1 { "vez" } else { "veces" })
            })
            .collect();
        let lista: Vec<String> = logros
            .iter()
            .map(|(clave, l)| {
                let nombre = l.get("nombre").and_then(Value::as_str).unwrap_or("");
                format!("{nombre} [{}]", clave.split('/').next().unwrap_or(""))
            })
            .collect();
        format!(
            "Pasaporte de {} — nivel {}. Mundos visitados: {}. Logros ({}): {}.",
            j.nombre,
            j.nivel,
            if mundos.is_empty() { "ninguno".to_string() } else { mundos.join(", ") },
            lista.len(),
            if lista.is_empty() { "ninguno todavía".to_string() } else { lista.join(", ") }
        )
    }

    // --- NPC y misiones (como semilla/cardinal/misiones.gd) -------------------------

    /// El NPC al alcance del jugador (el más cercano), si hay uno.
    fn npc_cercano(&self, id: u32) -> Option<Map<String, Value>> {
        let pos = self.jugadores[&id].cuerpo.pos;
        let mut mejor = None;
        let mut distancia = DISTANCIA_HABLAR;
        for n in self.mundo.lista("npcs") {
            let d = v3(n.get("pos"), V3::ZERO).distancia_plana(&pos);
            if d <= distancia {
                distancia = d;
                mejor = n.as_object().cloned();
            }
        }
        mejor
    }

    fn hablar(&mut self, id: u32, npc_id: &str) {
        if self.jugadores[&id].vida <= 0 {
            return;
        }
        let Some(npc) = self.mundo.npc(npc_id) else { return };
        let p = v3(npc.get("pos"), V3::ZERO);
        if self.jugadores[&id].cuerpo.pos.distancia_plana(&p) > DISTANCIA_HABLAR {
            return;
        }
        let texto = self.misiones_hablar(id, &npc);
        let lineas: Vec<Value> = npc.get("dialogo").and_then(Value::as_array).cloned().unwrap_or_default()
            .iter().map(|l| json!(l.as_str().map(String::from).unwrap_or_else(|| l.to_string()))).collect();
        let nombre = npc.get("nombre").and_then(Value::as_str).unwrap_or(npc_id);
        self.enviar(Destino::Uno(id), json!({"t": "dialogo", "npc": nombre, "lineas": lineas, "texto": texto}));
    }

    /// "/decir texto": el NPC cercano responde con su diálogo fijo (sin IA en este servidor).
    fn decir(&mut self, id: u32, texto: &str) {
        let texto: String = texto.chars().take(200).collect();
        if texto.is_empty() {
            return self.chat(id, "sistema", "", "Uso: /decir texto (cerca de un NPC). Con su diálogo abierto, basta con escribir.");
        }
        let Some(npc) = self.npc_cercano(id) else {
            return self.chat(id, "sistema", "", "No hay nadie cerca que te escuche.");
        };
        let mut lineas = vec![json!(format!("Tú: {texto}"))];
        for l in npc.get("dialogo").and_then(Value::as_array).cloned().unwrap_or_default() {
            lineas.push(json!(l.as_str().map(String::from).unwrap_or_else(|| l.to_string())));
        }
        if lineas.len() == 1 {
            lineas.push(json!("…"));
        }
        let nombre = npc.get("nombre").or(npc.get("id")).and_then(Value::as_str).unwrap_or("").to_string();
        self.enviar(Destino::Uno(id), json!({"t": "dialogo", "npc": nombre, "lineas": lineas, "texto": ""}));
    }

    fn mision(&self, id: u32, clave: &str) -> Map<String, Value> {
        self.jugadores[&id].misiones.get(clave).and_then(Value::as_object).cloned().unwrap_or_default()
    }

    fn poner_mision(&mut self, id: u32, clave: &str, estado: Value) {
        let j = self.jugadores.get_mut(&id).unwrap();
        if let Some(m) = j.misiones.as_object_mut() {
            m.insert(clave.to_string(), estado);
        }
    }

    fn progreso(&self, id: u32, def: &Map<String, Value>, estado: &Map<String, Value>) -> i64 {
        let cantidad = num(def.get("cantidad"), 1.0) as i64;
        if def.get("tipo").and_then(Value::as_str) == Some("recolectar") {
            let objetivo = def.get("objetivo").and_then(Value::as_str).unwrap_or("");
            return i(&self.jugadores[&id].inventario, objetivo).min(cantidad);
        }
        i(estado, "progreso").min(cantidad)
    }

    /// Acepta, informa o entrega la primera misión sin terminar que ofrece el NPC.
    fn misiones_hablar(&mut self, id: u32, npc: &Map<String, Value>) -> String {
        let defs = self.mundo.misiones();
        for mid in npc.get("misiones").and_then(Value::as_array).cloned().unwrap_or_default() {
            let mid = mid.as_str().unwrap_or("").to_string();
            let Some(def) = defs.get(&mid).and_then(Value::as_object).cloned() else { continue };
            let clave = format!("{}/{mid}", self.mundo.id);
            let estado = self.mision(id, &clave);
            let nombre = def.get("nombre").and_then(Value::as_str).unwrap_or(&mid).to_string();
            let descripcion = def.get("descripcion").and_then(Value::as_str).unwrap_or("").to_string();
            let cantidad = num(def.get("cantidad"), 1.0) as i64;
            if estado.is_empty() {
                self.poner_mision(id, &clave, json!({"estado": "activa", "progreso": 0}));
                println!("[Cardinal] {} aceptó la misión '{nombre}'.", self.jugadores[&id].nombre);
                return format!("Nueva misión: {nombre}\n{descripcion}");
            }
            if estado.get("estado").and_then(Value::as_str) == Some("activa") {
                let hecho = self.progreso(id, &def, &estado);
                if hecho < cantidad {
                    return format!("{nombre}: {hecho}/{cantidad}\n{descripcion}");
                }
                return self.entregar(id, &def, &clave, &nombre);
            }
        }
        npc.get("despedida").and_then(Value::as_str).unwrap_or("Gracias por todo, viajero.").to_string()
    }

    fn entregar(&mut self, id: u32, def: &Map<String, Value>, clave: &str, nombre: &str) -> String {
        if def.get("tipo").and_then(Value::as_str) == Some("recolectar") {
            let objetivo = def.get("objetivo").and_then(Value::as_str).unwrap_or("").to_string();
            self.quitar_objeto(id, &objetivo, num(def.get("cantidad"), 1.0) as i64);
        }
        let mut partes = vec![];
        let recompensa = def.get("recompensa").and_then(Value::as_object).cloned().unwrap_or_default();
        for (o, c) in recompensa.get("objetos").and_then(Value::as_object).cloned().unwrap_or_default() {
            let c = c.as_f64().unwrap_or(1.0) as i64;
            self.dar_objeto(id, &o, c);
            partes.push(format!("{c} × {}", self.mundo.nombre_objeto(&o)));
        }
        let experiencia = num(recompensa.get("experiencia"), 0.0) as i64;
        if experiencia > 0 {
            self.ganar_experiencia(id, experiencia);
            partes.push(format!("{experiencia} EXP"));
        }
        if def.get("repetible").and_then(Value::as_bool).unwrap_or(false) {
            if let Some(m) = self.jugadores.get_mut(&id).unwrap().misiones.as_object_mut() {
                m.remove(clave);
            }
        } else {
            self.poner_mision(id, clave, json!({"estado": "completada"}));
        }
        println!("[Cardinal] {} completó la misión '{nombre}'.", self.jugadores[&id].nombre);
        format!(
            "¡Misión completada: {nombre}!\nRecompensa: {}",
            if partes.is_empty() { "la gratitud del pueblo".to_string() } else { partes.join(", ") }
        )
    }

    /// Un jugador derrotó a un enemigo: avanza sus misiones de "derrotar" de ese tipo.
    fn registrar_derrota(&mut self, id: u32, tipo: &str) {
        for (mid, def) in self.mundo.misiones() {
            let Some(def) = def.as_object() else { continue };
            if def.get("tipo").and_then(Value::as_str) != Some("derrotar") || def.get("objetivo").and_then(Value::as_str) != Some(tipo) {
                continue;
            }
            let clave = format!("{}/{mid}", self.mundo.id);
            let estado = self.mision(id, &clave);
            if estado.get("estado").and_then(Value::as_str) != Some("activa") {
                continue;
            }
            let cantidad = num(def.get("cantidad"), 1.0) as i64;
            let antes = i(&estado, "progreso");
            let ahora = (antes + 1).min(cantidad);
            if ahora == antes {
                continue;
            }
            self.poner_mision(id, &clave, json!({"estado": "activa", "progreso": ahora}));
            let nombre = def.get("nombre").and_then(Value::as_str).unwrap_or(&mid).to_string();
            self.efecto(Destino::Todos, "texto", id, json!({"texto": format!("{nombre} {ahora}/{cantidad}"), "color": color(1.0, 0.85, 0.4)}));
            if ahora == cantidad {
                println!("[Cardinal] {} cumplió el objetivo de '{nombre}'. Puede entregarla.", self.jugadores[&id].nombre);
            }
        }
    }

    /// Quita objetos; si se queda sin uno que tenía equipado, se lo quita del equipo.
    fn quitar_objeto(&mut self, id: u32, objeto: &str, cantidad: i64) -> bool {
        let mut j = self.jugadores.remove(&id).unwrap();
        let actual = i(&j.inventario, objeto);
        let ok = actual >= cantidad;
        if ok {
            if actual - cantidad <= 0 {
                j.inventario.remove(objeto);
                let ranuras: Vec<String> =
                    j.equipo.iter().filter(|(_, v)| v.as_str() == Some(objeto)).map(|(k, _)| k.clone()).collect();
                if !ranuras.is_empty() {
                    for r in ranuras {
                        j.equipo.remove(&r);
                    }
                    self.aplicar_reglas(&mut j);
                }
            } else {
                j.inventario.insert(objeto.to_string(), json!(actual - cantidad));
            }
        }
        self.jugadores.insert(id, j);
        ok
    }
}

fn llenar_recursos(j: &mut Jugador) {
    let llenos: Map<String, Value> = j.recursos.keys().map(|k| (k.clone(), json!(i(&j.stats, k)))).collect();
    j.recursos = llenos;
}

fn variables_jugador(j: &Jugador) -> Variables {
    let mut v: Variables = j.stats.iter().map(|(k, x)| (k.clone(), x.as_f64().unwrap_or(0.0))).collect();
    v.insert("nivel".into(), j.nivel as f64);
    v.insert("vida_actual".into(), j.vida as f64);
    for (k, x) in &j.recursos {
        v.insert(format!("{k}_actual"), x.as_f64().unwrap_or(0.0));
    }
    v
}

fn variables_enemigo(e: &Enemigo, mundo: &Mundo) -> Variables {
    let mut v: Variables = e.stats.iter().map(|(k, x)| (k.clone(), x.as_f64().unwrap_or(0.0))).collect();
    v.insert("nivel".into(), e.nivel as f64);
    v.insert("vida_actual".into(), e.vida as f64);
    for (k, x) in &e.stats {
        if mundo.reglas.es_recurso(k) && k != "vida" {
            v.insert(format!("{k}_actual"), x.as_f64().unwrap_or(0.0));
        }
    }
    v
}

#[cfg(test)]
mod pruebas {
    use super::*;
    use crate::nexus::NexusLocal;

    fn arena() -> Juego {
        let datos = json!({
            "formato": "semilla-mundo", "version": 1, "nombre": "Arena",
            "aparicion": {"centro": [0, 1, 0], "radio": 0},
            "tipos_enemigo": {"blanco": {"nombre": "Blanco", "vida": 12, "ataque": 3, "defensa": 0, "velocidad": 2,
                "vision": 12, "experiencia": 25, "reaparicion": 3, "botin": [{"objeto": "espada_madera", "probabilidad": 1}]}},
            "enemigos": [{"tipo": "blanco", "pos": [2.5, 1, 0]}],
            "bloques": [{"pos": [0, -0.5, 0], "tam": [24, 1, 24]}]
        });
        let mundo = Mundo::desde_datos("arena".into(), datos.as_object().unwrap().clone()).unwrap();
        let carpeta = std::env::temp_dir().join(format!("cardinal_prueba_{}_{}", std::process::id(), rand::random::<u32>()));
        Juego::nuevo(mundo, Box::new(NexusLocal::nuevo(&carpeta)), "127.0.0.1".into(), 7777)
    }

    fn tipos(salida: &[Salida]) -> Vec<String> {
        salida
            .iter()
            .filter_map(|s| match s {
                Salida::Texto { texto, .. } => serde_json::from_str::<Value>(texto).ok()?.get("t")?.as_str().map(String::from),
                _ => None,
            })
            .collect()
    }

    #[test]
    fn entra_combate_sube_de_nivel_y_equipa() {
        let mut juego = arena();
        juego.tomar_salida();
        juego.hola(2, "Kirito", "secreto1");
        let t = tipos(&juego.tomar_salida());
        assert_eq!(t[0], "mundo");
        assert!(t.contains(&"aparecer".to_string()) && t.contains(&"aviso".to_string()), "{t:?}");
        assert_eq!(juego.jugadores[&2].vida, 100);
        // Se queda quieto y ataca: el enemigo se acerca y cae; sube de nivel.
        for _ in 0..(8 * 60) {
            juego.mensaje(2, json!({"t": "atacar"}).as_object().unwrap());
            juego.tic(1.0 / 60.0);
            juego.replicar();
        }
        let j = &juego.jugadores[&2];
        assert!(j.nivel >= 2, "sube de nivel: {}", j.nivel);
        assert!(i(&j.inventario, "espada_madera") >= 1, "recoge el botín: {:?}", j.inventario);
        juego.mensaje(2, json!({"t": "usar", "objeto": "espada_madera"}).as_object().unwrap());
        let j = &juego.jugadores[&2];
        assert_eq!(i(&j.stats, "ataque"), 10 + 2 * (j.nivel - 1) + 3, "la espada suma ataque");
        let t = tipos(&juego.tomar_salida());
        assert!(t.contains(&"estado".to_string()) && t.contains(&"cambio".to_string()) && t.contains(&"efecto".to_string()));
        // Contraseña equivocada: rechazo y cierre.
        juego.hola(3, "Kirito", "otra_clave");
        let s = juego.tomar_salida();
        assert!(tipos(&s).contains(&"aviso".to_string()));
        assert!(!juego.jugadores.contains_key(&3));
    }

    #[test]
    fn chat_y_antispam() {
        let mut juego = arena();
        juego.hola(2, "Asuna", "secreto1");
        juego.tomar_salida();
        juego.mensaje(2, json!({"t": "chat", "texto": "hola\u{7} a todos"}).as_object().unwrap());
        let s = juego.tomar_salida();
        let Salida::Texto { texto, .. } = &s[0] else { panic!() };
        assert!(texto.contains("\"canal\":\"general\"") && texto.contains("hola a todos"), "{texto}");
        for _ in 0..6 {
            juego.mensaje(2, json!({"t": "chat", "texto": "spam"}).as_object().unwrap());
        }
        let todo: String = juego.tomar_salida().iter().filter_map(|s| match s { Salida::Texto { texto, .. } => Some(texto.clone()), _ => None }).collect();
        assert!(todo.contains("Vas demasiado rápido"));
    }
}
