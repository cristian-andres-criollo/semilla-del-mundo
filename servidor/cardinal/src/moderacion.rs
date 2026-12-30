//! Moderación automática del Cardinal: cuida el mundo sin personal humano.
//!
//! - Filtra el lenguaje ofensivo del chat (también escrito con trucos como
//!   «m13rd4» o «puuuta») y lo tapa con asteriscos.
//! - Cada falta (lenguaje ofensivo, spam) suma; las sanciones suben solas:
//!   aviso, aviso, silencio de 2 min, silencio de 10 min y expulsión de 30 min.
//!   Las faltas se olvidan a los 10 min.
//! - Los jugadores reportan a otros (`/reportar`); si tres personas distintas
//!   reportan a la misma en 10 min, queda silenciada 10 min.
//! - Todo queda escrito para el dueño del mundo en la carpeta del Cardinal:
//!   `registro.jsonl` (lo que hizo el Cardinal), `reportes.jsonl` (con las
//!   últimas frases del reportado) y `sanciones.json` (las sanciones en curso,
//!   que siguen vigentes aunque el servidor se reinicie).
//! - El dueño puede añadir palabras en `moderacion.json`:
//!   `{"palabras": ["..."], "sin_lista_por_defecto": false}`.

use serde_json::{Map, Value, json};
use std::cell::{Cell, RefCell};
use std::collections::{BTreeMap, BTreeSet, HashMap, VecDeque};
use std::io::Write;
use std::path::PathBuf;

/// Cuánto se recuerdan las faltas y los reportes (segundos).
pub const VENTANA_S: f64 = 600.0;
const REPORTES_PARA_SILENCIAR: usize = 3;
const SILENCIO_POR_REPORTES_S: u64 = 600;
const FRASES_DE_CONTEXTO: usize = 10;
const MAX_PALABRAS: usize = 2000;

/// Palabras que se tapan si el dueño no dice lo contrario (se comparan normalizadas).
const POR_DEFECTO: &[&str] = &[
    "puta", "puto", "putas", "putos", "mierda", "mierdas", "cabron", "cabrona", "cabrones", "pendejo", "pendeja",
    "pendejos", "gilipollas", "maricon", "zorra", "hijueputa", "hijoputa", "malparido", "malparida", "gonorrea",
    "coño", "carajo", "verga", "culero", "culera", "pinche", "chinga", "chingada", "joder", "subnormal", "mamon",
    "fuck", "fucking", "fucker", "shit", "bitch", "asshole", "cunt", "motherfucker",
];

/// Lo que el Cardinal decide ante una falta.
#[derive(Debug, Clone, PartialEq)]
pub enum Medida {
    Aviso(String),
    Silencio(u64),
    Expulsion(u64),
}

#[derive(Debug, Clone)]
struct Sancion {
    tipo: String, // "silencio" o "expulsion"
    hasta: f64,
    motivo: String,
}

pub struct Moderacion {
    carpeta: Option<PathBuf>,
    mundo: String,
    palabras: Vec<String>,
    faltas: HashMap<String, Vec<f64>>,
    sanciones: BTreeMap<String, Sancion>,
    reportes: HashMap<String, Vec<(String, f64)>>,
    frases: HashMap<String, VecDeque<String>>,
    /// Vetados para siempre por el dueño (en minúsculas; "vetados" de moderacion.json).
    vetados: BTreeSet<String>,
    /// Para el informe del dueño (informe.md): cuántas veces pasó cada cosa y lo último que pasó.
    conteo: RefCell<BTreeMap<String, u64>>,
    ultimos: RefCell<VecDeque<Value>>,
    informe_sucio: Cell<bool>,
}

/// Lo que se ve en el informe por cada tipo del registro (en este orden; los demás, después).
pub const NOMBRES_INFORME: [(&str, &str); 9] = [
    ("correccion", "Correcciones de la vigilancia"),
    ("sospecha", "Sospechas de trampa"),
    ("reto", "Retos (nuevos, cumplidos y terminados)"),
    ("encargo", "Encargos nuevos de los NPC"),
    ("equilibrio", "Ajustes del equilibrio"),
    ("aviso", "Avisos por lenguaje"),
    ("silencio", "Silencios"),
    ("expulsion", "Expulsiones"),
    ("veto", "Vetos del dueño"),
];
pub const MAX_ULTIMOS: usize = 20;

/// Una línea del registro en palabras: «fecha · tipo · quién: detalle».
pub fn linea_informe(d: &Value) -> String {
    let texto = |k: &str| d.get(k).map(|v| v.as_str().map(str::to_string).unwrap_or_else(|| v.to_string())).unwrap_or_default();
    let quien = ["quien", "jugador", "nombre", "npc", "enemigo"].iter().map(|k| texto(k)).find(|x| !x.is_empty()).unwrap_or_default();
    let detalle = ["detalle", "motivo", "mision", "texto"].iter().map(|k| texto(k)).find(|x| !x.is_empty()).unwrap_or_default();
    let mut l = format!("{} · {}", texto("fecha"), texto("tipo"));
    if !quien.is_empty() {
        l += &format!(" · {quien}");
    }
    if !detalle.is_empty() {
        l += &format!(": {detalle}");
    }
    l
}

/// Minúsculas, sin tildes y sin los trucos más comunes (4→a, 3→e, 1→i, 0→o, 5→s, 7→t, @→a, $→s).
pub fn normalizar(palabra: &str) -> String {
    palabra
        .chars()
        .flat_map(char::to_lowercase)
        .map(|c| match c {
            'á' | 'à' | 'ä' | 'â' | '4' | '@' => 'a',
            'é' | 'è' | 'ë' | 'ê' | '3' => 'e',
            'í' | 'ì' | 'ï' | 'î' | '1' => 'i',
            'ó' | 'ò' | 'ö' | 'ô' | '0' => 'o',
            'ú' | 'ù' | 'ü' | 'û' => 'u',
            'ñ' => 'n',
            '5' | '$' => 's',
            '7' => 't',
            c => c,
        })
        .collect()
}

/// Sin letras repetidas seguidas ("puuuta" → "puta").
fn sin_repetidas(p: &str) -> String {
    let mut s = String::new();
    for c in p.chars() {
        if !s.ends_with(c) {
            s.push(c);
        }
    }
    s
}

fn letra_de_palabra(c: char) -> bool {
    c.is_alphanumeric() || c == '@' || c == '$'
}

impl Moderacion {
    /// `carpeta`: dónde escribe el registro y lee la configuración (`None` en las pruebas).
    pub fn nueva(carpeta: Option<PathBuf>, mundo: &str) -> Moderacion {
        let mut m = Moderacion {
            carpeta,
            mundo: mundo.to_string(),
            palabras: vec![],
            faltas: HashMap::new(),
            sanciones: BTreeMap::new(),
            reportes: HashMap::new(),
            frases: HashMap::new(),
            vetados: BTreeSet::new(),
            conteo: RefCell::new(BTreeMap::new()),
            ultimos: RefCell::new(VecDeque::new()),
            informe_sucio: Cell::new(true),
        };
        let config = m.leer("moderacion.json");
        if config.get("sin_lista_por_defecto") != Some(&json!(true)) {
            m.palabras.extend(POR_DEFECTO.iter().map(|p| normalizar(p)));
        }
        if let Some(Value::Array(extra)) = config.get("palabras") {
            m.palabras.extend(extra.iter().filter_map(Value::as_str).map(normalizar).filter(|p| p.chars().count() >= 2));
        }
        if let Some(Value::Array(v)) = config.get("vetados") {
            m.vetados.extend(v.iter().filter_map(Value::as_str).map(str::to_lowercase));
        }
        m.palabras.truncate(MAX_PALABRAS);
        m.palabras.sort();
        m.palabras.dedup();
        for (nombre, s) in m.leer("sanciones.json") {
            let Value::Object(s) = s else { continue };
            let tipo = s.get("tipo").and_then(Value::as_str).unwrap_or("").to_string();
            if tipo == "silencio" || tipo == "expulsion" {
                let hasta = s.get("hasta").and_then(Value::as_f64).unwrap_or(0.0);
                let motivo = s.get("motivo").and_then(Value::as_str).unwrap_or("").to_string();
                m.sanciones.insert(nombre, Sancion { tipo, hasta, motivo });
            }
        }
        m
    }

    pub fn cantidad_de_palabras(&self) -> usize {
        self.palabras.len()
    }

    pub fn sanciones_en_curso(&self, ahora: f64) -> usize {
        self.sanciones.values().filter(|s| s.hasta > ahora).count()
    }

    /// El texto con el lenguaje ofensivo tapado, y si había alguno.
    pub fn filtrar(&self, texto: &str) -> (String, bool) {
        let mut salida = String::with_capacity(texto.len());
        let mut palabra = String::new();
        let mut hubo = false;
        let cerrar = |palabra: &mut String, salida: &mut String, hubo: &mut bool| {
            if !palabra.is_empty() {
                if self.ofensiva(palabra) {
                    *hubo = true;
                    salida.extend(std::iter::repeat_n('*', palabra.chars().count()));
                } else {
                    salida.push_str(palabra);
                }
                palabra.clear();
            }
        };
        for c in texto.chars() {
            if letra_de_palabra(c) {
                palabra.push(c);
            } else {
                cerrar(&mut palabra, &mut salida, &mut hubo);
                salida.push(c);
            }
        }
        cerrar(&mut palabra, &mut salida, &mut hubo);
        (salida, hubo)
    }

    fn ofensiva(&self, palabra: &str) -> bool {
        let n = normalizar(palabra);
        if self.palabras.binary_search(&n).is_ok() {
            return true;
        }
        // Con letras estiradas ("puuuuta"): igual sin repeticiones y al menos igual de larga.
        let corta = sin_repetidas(&n);
        corta != n
            && self.palabras.iter().any(|p| sin_repetidas(p) == corta && n.chars().count() >= p.chars().count())
    }

    /// Recuerda lo que dijo alguien (para dar contexto a los reportes).
    pub fn recordar(&mut self, nombre: &str, texto: &str) {
        let frases = self.frases.entry(nombre.to_lowercase()).or_default();
        frases.push_back(texto.to_string());
        while frases.len() > FRASES_DE_CONTEXTO {
            frases.pop_front();
        }
    }

    /// Una falta: la cuenta y decide la medida (las sanciones suben con cada una).
    pub fn falta(&mut self, nombre: &str, motivo: &str, ahora: f64) -> Medida {
        let clave = nombre.to_lowercase();
        let lista = self.faltas.entry(clave.clone()).or_default();
        lista.retain(|t| ahora - t < VENTANA_S);
        lista.push(ahora);
        let n = lista.len();
        let medida = match n {
            1 | 2 => Medida::Aviso(format!("Aviso del Cardinal ({n}/5): {motivo}. Si sigues, te silenciaré.")),
            3 => Medida::Silencio(120),
            4 => Medida::Silencio(600),
            _ => Medida::Expulsion(1800),
        };
        if matches!(medida, Medida::Expulsion(_)) {
            self.faltas.remove(&clave);
        }
        self.aplicar(nombre, &medida, motivo, ahora);
        medida
    }

    fn aplicar(&mut self, nombre: &str, medida: &Medida, motivo: &str, ahora: f64) {
        let (tipo, segundos) = match medida {
            Medida::Aviso(_) => ("aviso", 0),
            Medida::Silencio(s) => ("silencio", *s),
            Medida::Expulsion(s) => ("expulsion", *s),
        };
        if segundos > 0 {
            let hasta = ahora + segundos as f64;
            let s = self.sanciones.entry(nombre.to_lowercase()).or_insert(Sancion { tipo: tipo.into(), hasta, motivo: motivo.into() });
            // Una expulsión manda sobre un silencio; dos del mismo tipo, la más larga.
            if tipo == "expulsion" || s.tipo == tipo {
                s.tipo = tipo.into();
                s.hasta = s.hasta.max(hasta);
                s.motivo = motivo.into();
            }
            self.guardar_sanciones(ahora);
        }
        println!("[Moderación] {nombre}: {tipo}{} por {motivo}.",
            if segundos > 0 { format!(" de {} min", segundos.div_ceil(60)) } else { String::new() });
        self.registrar(json!({"tipo": tipo, "jugador": nombre, "motivo": motivo, "segundos": segundos}), ahora);
    }

    fn sancion(&self, nombre: &str, tipo: &str, ahora: f64) -> Option<f64> {
        self.sanciones.get(&nombre.to_lowercase()).filter(|s| s.tipo == tipo && s.hasta > ahora).map(|s| s.hasta - ahora)
    }

    /// Segundos de silencio que le quedan, si está silenciado.
    pub fn silenciado(&self, nombre: &str, ahora: f64) -> Option<f64> {
        self.sancion(nombre, "silencio", ahora)
    }

    /// Segundos de expulsión que le quedan (y el motivo), si está expulsado.
    pub fn expulsado(&self, nombre: &str, ahora: f64) -> Option<(f64, String)> {
        let quedan = self.sancion(nombre, "expulsion", ahora)?;
        Some((quedan, self.sanciones[&nombre.to_lowercase()].motivo.clone()))
    }

    /// ¿El dueño lo vetó para siempre?
    pub fn vetado(&self, nombre: &str) -> bool {
        self.vetados.contains(&nombre.to_lowercase())
    }

    /// Lee y aplica las órdenes del dueño (`ordenes.jsonl`, una por línea, la escribe el panel de
    /// moderación de la app): `{"orden": "vetar" | "quitar_veto" | "perdonar", "jugador": "Nombre"}`.
    /// El archivo se borra al leerlo. Devuelve los nombres recién vetados (para sacarlos del mundo).
    pub fn atender_ordenes(&mut self, ahora: f64) -> Vec<String> {
        let Some(carpeta) = self.carpeta.clone() else { return vec![] };
        let ruta = carpeta.join("ordenes.jsonl");
        let leyendo = carpeta.join("ordenes.jsonl.leyendo");
        if std::fs::rename(&ruta, &leyendo).is_err() {
            return vec![];
        }
        let texto = std::fs::read_to_string(&leyendo).unwrap_or_default();
        let _ = std::fs::remove_file(&leyendo);
        let mut vetados_ahora = vec![];
        let mut cambiaron_vetos = false;
        for linea in texto.lines() {
            let Ok(Value::Object(o)) = serde_json::from_str::<Value>(linea) else { continue };
            let jugador: String = o.get("jugador").and_then(Value::as_str).unwrap_or("").trim().chars().take(30).collect();
            if jugador.is_empty() {
                continue;
            }
            let clave = jugador.to_lowercase();
            match o.get("orden").and_then(Value::as_str).unwrap_or("") {
                "vetar" => {
                    if self.vetados.insert(clave) {
                        cambiaron_vetos = true;
                        vetados_ahora.push(jugador.clone());
                        println!("[Moderación] El dueño vetó a {jugador}.");
                        self.registrar(json!({"tipo": "veto", "jugador": jugador, "motivo": "decisión del dueño"}), ahora);
                    }
                }
                "quitar_veto" => {
                    if self.vetados.remove(&clave) {
                        cambiaron_vetos = true;
                        println!("[Moderación] El dueño le quitó el veto a {jugador}.");
                        self.registrar(json!({"tipo": "quitar_veto", "jugador": jugador}), ahora);
                    }
                }
                "perdonar" => {
                    self.faltas.remove(&clave);
                    if self.sanciones.remove(&clave).is_some() {
                        self.guardar_sanciones(ahora);
                        println!("[Moderación] El dueño perdonó a {jugador}.");
                        self.registrar(json!({"tipo": "perdon", "jugador": jugador}), ahora);
                    }
                }
                _ => {}
            }
        }
        if cambiaron_vetos {
            let mut config = self.leer("moderacion.json");
            config.insert("vetados".into(), json!(self.vetados.iter().collect::<Vec<_>>()));
            let _ = std::fs::write(carpeta.join("moderacion.json"), serde_json::to_string_pretty(&Value::Object(config)).unwrap_or_default());
        }
        vetados_ahora
    }

    /// Un jugador reporta a otro. Devuelve la medida si los reportes llegan al límite,
    /// o el motivo por el que no se aceptó.
    pub fn reportar(&mut self, quien: &str, a: &str, motivo: &str, ahora: f64) -> Result<Option<Medida>, String> {
        let (q, clave) = (quien.to_lowercase(), a.to_lowercase());
        if q == clave {
            return Err("No puedes reportarte a ti mismo.".into());
        }
        let lista = self.reportes.entry(clave.clone()).or_default();
        lista.retain(|(_, t)| ahora - t < VENTANA_S);
        if lista.iter().any(|(r, _)| *r == q) {
            return Err(format!("Ya reportaste a {a} hace poco; el Cardinal lo tiene en cuenta."));
        }
        lista.push((q, ahora));
        let distintos = lista.len();
        let contexto: Vec<String> = self.frases.get(&clave).map(|f| f.iter().cloned().collect()).unwrap_or_default();
        let motivo: String = motivo.chars().take(200).collect();
        self.escribir_linea(
            "reportes.jsonl",
            json!({"fecha": semilla_nexus::datos::fecha_hora(), "mundo": self.mundo, "de": quien, "a": a,
                   "motivo": motivo, "ultimas_frases": contexto}),
        );
        println!("[Moderación] {quien} reportó a {a}: {motivo}");
        if distintos >= REPORTES_PARA_SILENCIAR {
            self.reportes.remove(&clave);
            let medida = Medida::Silencio(SILENCIO_POR_REPORTES_S);
            self.aplicar(a, &medida, &format!("{distintos} jugadores lo reportaron"), ahora);
            return Ok(Some(medida));
        }
        Ok(None)
    }

    /// Anota algo en el registro del Cardinal (lo que hizo y por qué).
    pub fn registrar(&self, mut datos: Value, _ahora: f64) {
        if let Some(m) = datos.as_object_mut() {
            m.insert("fecha".into(), json!(semilla_nexus::datos::fecha_hora()));
            m.insert("mundo".into(), json!(self.mundo));
        }
        let tipo = datos.get("tipo").and_then(Value::as_str).unwrap_or("otro").to_string();
        *self.conteo.borrow_mut().entry(tipo).or_insert(0) += 1;
        let mut ultimos = self.ultimos.borrow_mut();
        ultimos.push_back(datos.clone());
        if ultimos.len() > MAX_ULTIMOS {
            ultimos.pop_front();
        }
        self.informe_sucio.set(true);
        self.escribir_linea("registro.jsonl", datos);
    }

    /// Si hay algo nuevo para el informe desde la última vez que se escribió.
    pub fn informe_sucio(&self) -> bool {
        self.informe_sucio.get()
    }

    /// Escribe informe.md en la carpeta del Cardinal: un resumen para leer de un vistazo (lo mismo que el
    /// Cardinal de Godot, cardinal/moderacion.gd).
    pub fn escribir_informe(&self, jugadores: usize) {
        self.informe_sucio.set(false);
        let Some(carpeta) = &self.carpeta else { return };
        let conteo = self.conteo.borrow();
        let mut t = format!("# Informe del Cardinal — {}\n\nActualizado: {}. Jugadores ahora: {jugadores}.\n\n", self.mundo,
            semilla_nexus::datos::fecha_hora());
        t += "## Desde que arrancó\n\n| Qué | Cuántas veces |\n|---|---|\n";
        let mut vistos = vec![];
        for (tipo, nombre) in NOMBRES_INFORME {
            t += &format!("| {nombre} | {} |\n", conteo.get(tipo).copied().unwrap_or(0));
            vistos.push(tipo);
        }
        for (tipo, n) in conteo.iter().filter(|(k, _)| !vistos.contains(&k.as_str())) {
            t += &format!("| {tipo} | {n} |\n");
        }
        t += "\n## Lo último que pasó\n\n";
        let ultimos = self.ultimos.borrow();
        if ultimos.is_empty() {
            t += "Nada todavía.\n";
        }
        for d in ultimos.iter().rev() {
            t += &format!("- {}\n", linea_informe(d));
        }
        t += "\nEl detalle completo está en registro.jsonl (una línea por suceso).\n";
        let _ = std::fs::create_dir_all(carpeta);
        let temporal = carpeta.join("informe.md.tmp");
        if std::fs::write(&temporal, t).is_ok() {
            let _ = std::fs::rename(temporal, carpeta.join("informe.md"));
        }
    }

    fn guardar_sanciones(&mut self, ahora: f64) {
        self.sanciones.retain(|_, s| s.hasta > ahora);
        let Some(carpeta) = &self.carpeta else { return };
        let datos: Map<String, Value> = self
            .sanciones
            .iter()
            .map(|(k, s)| (k.clone(), json!({"tipo": s.tipo, "hasta": s.hasta, "motivo": s.motivo})))
            .collect();
        let ruta = carpeta.join("sanciones.json");
        let temporal = ruta.with_extension("json.tmp");
        if std::fs::create_dir_all(carpeta).is_ok()
            && std::fs::write(&temporal, serde_json::to_string_pretty(&datos).unwrap_or_default()).is_ok()
        {
            let _ = std::fs::rename(&temporal, &ruta);
        }
    }

    fn escribir_linea(&self, archivo: &str, datos: Value) {
        let Some(carpeta) = &self.carpeta else { return };
        let _ = std::fs::create_dir_all(carpeta);
        if let Ok(mut f) = std::fs::OpenOptions::new().create(true).append(true).open(carpeta.join(archivo)) {
            let _ = writeln!(f, "{datos}");
        }
    }

    fn leer(&self, archivo: &str) -> Map<String, Value> {
        let Some(carpeta) = &self.carpeta else { return Map::new() };
        match std::fs::read_to_string(carpeta.join(archivo)).ok().and_then(|t| serde_json::from_str(&t).ok()) {
            Some(Value::Object(m)) => m,
            _ => Map::new(),
        }
    }
}

#[cfg(test)]
mod pruebas {
    use super::*;

    #[test]
    fn tapa_el_lenguaje_ofensivo_tambien_disfrazado() {
        let m = Moderacion::nueva(None, "prueba");
        assert_eq!(m.filtrar("hola, ¿qué tal?"), ("hola, ¿qué tal?".to_string(), false));
        assert_eq!(m.filtrar("eres un CABRÓN!"), ("eres un ******!".to_string(), true));
        assert_eq!(m.filtrar("m13rd4 de juego").0, "****** de juego");
        assert_eq!(m.filtrar("puuuuta vida").0, "******* vida");
        // Palabras normales que se parecen no se tapan.
        assert_eq!(m.filtrar("una pera y un pendejo").0, "una pera y un *******");
        assert_eq!(m.filtrar("computadora disputa").0, "computadora disputa");
    }

    #[test]
    fn las_sanciones_suben_y_se_olvidan() {
        let mut m = Moderacion::nueva(None, "prueba");
        assert!(matches!(m.falta("Beto", "lenguaje ofensivo", 0.0), Medida::Aviso(_)));
        assert!(matches!(m.falta("beto", "lenguaje ofensivo", 1.0), Medida::Aviso(_)));
        assert_eq!(m.falta("Beto", "spam", 2.0), Medida::Silencio(120));
        assert!(m.silenciado("BETO", 3.0).is_some());
        assert!(m.silenciado("Beto", 123.0).is_none());
        assert_eq!(m.falta("Beto", "spam", 130.0), Medida::Silencio(600));
        assert_eq!(m.falta("Beto", "spam", 131.0), Medida::Expulsion(1800));
        assert!(m.expulsado("beto", 500.0).is_some());
        assert!(m.expulsado("beto", 2000.0).is_none());
        // Pasados 10 min, se empieza de nuevo.
        assert!(matches!(m.falta("Caro", "spam", 0.0), Medida::Aviso(_)));
        assert!(matches!(m.falta("Caro", "spam", 1.0), Medida::Aviso(_)));
        assert!(matches!(m.falta("Caro", "spam", 700.0), Medida::Aviso(_)));
    }

    #[test]
    fn tres_reportes_distintos_silencian() {
        let mut m = Moderacion::nueva(None, "prueba");
        m.recordar("Dani", "algo feo");
        assert!(m.reportar("Dani", "dani", "x", 0.0).is_err());
        assert_eq!(m.reportar("Ana", "Dani", "me insulta", 0.0), Ok(None));
        assert!(m.reportar("ana", "Dani", "otra vez", 1.0).is_err(), "el mismo no cuenta dos veces");
        assert_eq!(m.reportar("Beto", "Dani", "acoso", 2.0), Ok(None));
        assert_eq!(m.reportar("Caro", "Dani", "acoso", 3.0), Ok(Some(Medida::Silencio(600))));
        assert!(m.silenciado("Dani", 10.0).is_some());
    }

    #[test]
    fn las_sanciones_sobreviven_al_reinicio_y_se_configuran() {
        let carpeta = std::env::temp_dir().join(format!("cardinal_moderacion_{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&carpeta);
        std::fs::create_dir_all(&carpeta).unwrap();
        std::fs::write(carpeta.join("moderacion.json"), r#"{"palabras": ["Tonto"], "sin_lista_por_defecto": true}"#).unwrap();
        let ahora = semilla_nexus::datos::ahora_unix();
        let mut m = Moderacion::nueva(Some(carpeta.clone()), "prueba");
        assert_eq!(m.cantidad_de_palabras(), 1);
        assert_eq!(m.filtrar("tonto y mierda").0, "***** y mierda");
        for _ in 0..5 {
            m.falta("Beto", "spam", ahora);
        }
        m.reportar("Ana", "Caro", "acoso", ahora).unwrap();
        let otra = Moderacion::nueva(Some(carpeta.clone()), "prueba");
        assert!(otra.expulsado("Beto", ahora + 10.0).is_some());
        let reportes = std::fs::read_to_string(carpeta.join("reportes.jsonl")).unwrap();
        assert!(reportes.contains("\"a\":\"Caro\""));
        let registro = std::fs::read_to_string(carpeta.join("registro.jsonl")).unwrap();
        assert_eq!(registro.lines().count(), 5);
        let _ = std::fs::remove_dir_all(&carpeta);
    }

    #[test]
    fn casos_compartidos_con_godot() {
        let casos: Value = serde_json::from_str(include_str!("../../../especificacion/casos_moderacion.json")).unwrap();
        let m = Moderacion::nueva(None, "prueba");
        for c in casos["filtrar"].as_array().unwrap() {
            let (texto, tapado, ofensivo) = (c[0].as_str().unwrap(), c[1].as_str().unwrap(), c[2].as_bool().unwrap());
            assert_eq!(m.filtrar(texto), (tapado.to_string(), ofensivo), "filtrar «{texto}»");
        }
        for caso in casos["faltas"].as_array().unwrap() {
            let mut m = Moderacion::nueva(None, "prueba");
            let jugador = caso["jugador"].as_str().unwrap();
            for (f, esperada) in caso["faltas"].as_array().unwrap().iter().zip(caso["medidas"].as_array().unwrap()) {
                let medida = match m.falta(jugador, f[1].as_str().unwrap(), f[0].as_f64().unwrap()) {
                    Medida::Aviso(t) => format!("aviso:{t}"),
                    Medida::Silencio(s) => format!("silencio:{s}"),
                    Medida::Expulsion(s) => format!("expulsion:{s}"),
                };
                assert_eq!(medida, esperada.as_str().unwrap(), "{jugador}");
            }
            for (clave, f) in [("silenciado", 0), ("expulsado", 1)] {
                for par in caso.get(clave).and_then(Value::as_array).into_iter().flatten() {
                    let t = par[0].as_f64().unwrap();
                    let si = if f == 0 { m.silenciado(jugador, t).is_some() } else { m.expulsado(jugador, t).is_some() };
                    assert_eq!(si, par[1].as_bool().unwrap(), "{jugador} {clave} a los {t} s");
                }
            }
        }
        let mut m = Moderacion::nueva(None, "prueba");
        for r in casos["reportes"].as_array().unwrap() {
            let res = match m.reportar(r["de"].as_str().unwrap(), r["a"].as_str().unwrap(), "x", r["ahora"].as_f64().unwrap()) {
                Err(e) => format!("error:{e}"),
                Ok(None) => "ok".to_string(),
                Ok(Some(Medida::Silencio(s))) => format!("silencio:{s}"),
                Ok(Some(otra)) => format!("{otra:?}"),
            };
            assert_eq!(res, r["resultado"].as_str().unwrap());
        }
    }

    #[test]
    fn el_dueno_veta_perdona_y_quita_vetos() {
        let carpeta = std::env::temp_dir().join(format!("cardinal_ordenes_{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&carpeta);
        std::fs::create_dir_all(&carpeta).unwrap();
        std::fs::write(carpeta.join("moderacion.json"), r#"{"palabras": ["tonto"]}"#).unwrap();
        let ahora = semilla_nexus::datos::ahora_unix();
        let mut m = Moderacion::nueva(Some(carpeta.clone()), "prueba");
        for _ in 0..3 {
            m.falta("Beto", "spam", ahora);
        }
        assert!(m.silenciado("Beto", ahora + 1.0).is_some());
        assert!(m.atender_ordenes(ahora).is_empty(), "sin órdenes no pasa nada");
        std::fs::write(carpeta.join("ordenes.jsonl"),
            "{\"orden\": \"vetar\", \"jugador\": \"Dani\"}\n{\"orden\": \"perdonar\", \"jugador\": \"beto\"}\nbasura\n").unwrap();
        assert_eq!(m.atender_ordenes(ahora), vec!["Dani".to_string()]);
        assert!(m.vetado("DANI") && m.silenciado("Beto", ahora + 1.0).is_none());
        assert!(!carpeta.join("ordenes.jsonl").exists(), "las órdenes se consumen");
        let config = std::fs::read_to_string(carpeta.join("moderacion.json")).unwrap();
        assert!(config.contains("\"dani\"") && config.contains("tonto"), "el veto se guarda sin perder las palabras");
        assert!(Moderacion::nueva(Some(carpeta.clone()), "prueba").vetado("dani"), "el veto sobrevive al reinicio");
        std::fs::write(carpeta.join("ordenes.jsonl"), "{\"orden\": \"quitar_veto\", \"jugador\": \"Dani\"}\n").unwrap();
        m.atender_ordenes(ahora);
        assert!(!m.vetado("dani") && !Moderacion::nueva(Some(carpeta.clone()), "prueba").vetado("dani"));
        let _ = std::fs::remove_dir_all(&carpeta);
    }
}
