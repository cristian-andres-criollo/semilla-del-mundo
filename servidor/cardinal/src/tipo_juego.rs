//! Tipo de juego (sección "juego" del `.seed`) y mecánicas de zona de los bloques.
//! Es la copia exacta de `semilla/core/tipo_juego.gd`: los mismos números, así un mundo
//! se juega igual en el servidor de Godot y en este. Ver especificacion/mundo.md.

use crate::fisica::V3;
use serde_json::{Map, Value};

pub const VISTAS: [&str; 3] = ["3d", "2.5d", "2d"];
pub const CAMARAS: [&str; 5] = ["tercera_persona", "primera_persona", "isometrica", "cenital", "lateral"];
/// Cómo se dibuja (solo lo usa el cliente; aquí se valida): "plano" = 2D de dibujo animado.
pub const DIBUJOS: [&str; 2] = ["normal", "plano"];
pub const MODOS: [&str; 4] = ["un_jugador", "cooperativo", "mmorpg", "jcj"];
pub const MECANICAS: [&str; 8] = ["agua", "lava", "hielo", "trampolin", "viento", "gravedad", "escalera", "curacion"];

const FLUIDO_GRAVEDAD: f64 = 0.25;
const FLUIDO_HUNDIRSE: f64 = -2.5;
const FLUIDO_NADAR: f64 = 3.5;
const FLUIDO_VELOCIDAD: f64 = 0.55;
const HIELO_AGARRE: f64 = 1.5;
const ESCALERA_SUBIR: f64 = 3.0;
const ESCALERA_BAJAR: f64 = -1.0;
const AIRE_AGARRE: f64 = 12.0;
/// Radio de interés por defecto (m): más allá, un jugador no recibe posiciones ni cambios.
pub const RADIO_INTERES: f64 = 80.0;

#[derive(Debug, Clone)]
pub struct TipoJuego {
    pub vista: String,
    pub camara: String,
    pub cerrado: bool,
    pub tamano: (f64, f64),
    pub centro: (f64, f64),
    pub modo: String,
    pub max_jugadores: usize,
    pub jcj: bool,
    /// Predicción en el cliente (especificacion/prediccion.md): el servidor manda «yo».
    pub prediccion: bool,
    pub gravedad: f64,
    pub doble_salto: bool,
    pub control_aire: f64,
    pub plano_z: f64,
    /// Radio de interés: cada jugador recibe solo lo que está a menos de esto (0 = todo el mundo).
    pub interes: f64,
}

fn par(v: Option<&Value>) -> Option<(f64, f64)> {
    match v.and_then(Value::as_array) {
        Some(a) if a.len() == 2 && a.iter().all(Value::is_number) => Some((a[0].as_f64()?, a[1].as_f64()?)),
        _ => None,
    }
}

fn texto<'a>(o: &'a Map<String, Value>, k: &str) -> Option<&'a str> {
    o.get(k).and_then(Value::as_str)
}

impl TipoJuego {
    /// La sección "juego" con los valores por defecto puestos.
    pub fn leer(d: &Map<String, Value>) -> TipoJuego {
        let vacio = Map::new();
        let j = d.get("juego").and_then(Value::as_object).unwrap_or(&vacio);
        let vista = texto(j, "vista").filter(|v| VISTAS.contains(v)).unwrap_or("3d").to_string();
        let camara_defecto = match vista.as_str() { "2.5d" => "isometrica", "2d" => "lateral", _ => "tercera_persona" };
        let mut camara = texto(j, "camara").filter(|c| CAMARAS.contains(c)).unwrap_or(camara_defecto).to_string();
        if vista == "2d" {
            camara = "lateral".into();
        }
        let mapa = j.get("mapa").and_then(Value::as_object).unwrap_or(&vacio);
        let tamano = par(mapa.get("tamano")).map(|(x, z)| (x.clamp(4.0, 4000.0), z.clamp(4.0, 4000.0))).unwrap_or((200.0, 200.0));
        let modo = texto(j, "modo").filter(|m| MODOS.contains(m)).unwrap_or("mmorpg").to_string();
        let max_defecto = match modo.as_str() { "un_jugador" => 1.0, "cooperativo" => 8.0, "jcj" => 32.0, _ => 200.0 };
        let fisica = j.get("fisica").and_then(Value::as_object).unwrap_or(&vacio);
        let plano_z = d
            .get("aparicion")
            .and_then(|a| a.get("centro"))
            .and_then(Value::as_array)
            .filter(|c| c.len() == 3)
            .and_then(|c| c[2].as_f64())
            .unwrap_or(0.0);
        TipoJuego {
            jcj: modo == "jcj",
            prediccion: j.get("prediccion").and_then(Value::as_bool).unwrap_or(false),
            max_jugadores: j.get("max_jugadores").and_then(Value::as_f64).unwrap_or(max_defecto).clamp(1.0, 500.0) as usize,
            vista,
            camara,
            cerrado: texto(mapa, "tipo") == Some("cerrado"),
            tamano,
            centro: par(mapa.get("centro")).unwrap_or((0.0, 0.0)),
            modo,
            gravedad: fisica.get("gravedad").and_then(Value::as_f64).unwrap_or(9.8).clamp(0.5, 40.0),
            doble_salto: fisica.get("doble_salto").and_then(Value::as_bool).unwrap_or(false),
            control_aire: fisica.get("control_aire").and_then(Value::as_f64).unwrap_or(1.0).clamp(0.0, 1.0),
            plano_z,
            interes: j.get("interes").and_then(Value::as_f64).map(|r| if r <= 0.0 { 0.0 } else { r.clamp(10.0, 2000.0) }).unwrap_or(RADIO_INTERES),
        }
    }

    pub fn es_2d(&self) -> bool {
        self.vista == "2d"
    }

    /// Después de moverse: en 2D se queda en su plano; en un mapa cerrado, dentro de los muros.
    pub fn limitar(&self, mut pos: V3, radio: f64) -> V3 {
        if self.es_2d() {
            pos.z = self.plano_z;
        }
        if self.cerrado {
            let (mx, mz) = (self.tamano.0 * 0.5 - radio, self.tamano.1 * 0.5 - radio);
            pos.x = pos.x.clamp(self.centro.0 - mx, self.centro.0 + mx);
            if !self.es_2d() {
                pos.z = pos.z.clamp(self.centro.1 - mz, self.centro.1 + mz);
            }
        }
        pos
    }
}

/// Rangos de los parámetros de cada mecánica: (nombre, defecto, mínimo, máximo).
fn parametros(m: &str) -> &'static [(&'static str, f64, f64, f64)] {
    match m {
        "lava" => &[("danio", 12.0, 0.0, 1000.0)],
        "trampolin" => &[("fuerza", 14.0, 1.0, 60.0)],
        "gravedad" => &[("factor", 0.25, -2.0, 4.0)],
        "curacion" => &[("cura", 10.0, 0.0, 1000.0)],
        _ => &[],
    }
}

pub fn es_solido(b: &Value) -> bool {
    match b.get("mecanica").and_then(Value::as_str) {
        Some(m) if MECANICAS.contains(&m) => m == "hielo" || m == "trampolin",
        _ => true,
    }
}

/// Ok si la sección "juego" y las mecánicas de los bloques son válidas.
pub fn validar(d: &Map<String, Value>) -> Result<(), String> {
    if let Some(j) = d.get("juego") {
        let Some(j) = j.as_object() else { return Err("'juego' debe ser un objeto { }".into()) };
        for (k, lista) in [("vista", &VISTAS[..]), ("camara", &CAMARAS[..]), ("modo", &MODOS[..]), ("dibujo", &DIBUJOS[..])] {
            if let Some(v) = j.get(k) {
                if !v.as_str().is_some_and(|v| lista.contains(&v)) {
                    return Err(format!("juego: '{k}' debe ser uno de {}", lista.join(", ")));
                }
            }
        }
        if let Some(m) = j.get("mapa") {
            let Some(m) = m.as_object() else { return Err("juego: 'mapa' debe ser un objeto { }".into()) };
            if m.get("tipo").is_some_and(|t| !matches!(t.as_str(), Some("abierto" | "cerrado"))) {
                return Err("juego: el mapa debe ser 'abierto' o 'cerrado'".into());
            }
            if m.contains_key("tamano") && par(m.get("tamano")).is_none() {
                return Err("juego: 'tamano' del mapa debe ser [ancho, largo]".into());
            }
        }
        for s in ["fisica", "luz"] {
            if j.get(s).is_some_and(|v| !v.is_object()) {
                return Err(format!("juego: '{s}' debe ser un objeto {{ }}"));
            }
        }
        if j.get("prediccion").is_some_and(|p| !p.is_boolean()) {
            return Err("juego: 'prediccion' debe ser true o false".into());
        }
        if let Some(r) = j.get("interes") {
            if !r.as_f64().is_some_and(|r| r == 0.0 || (10.0..=2000.0).contains(&r)) {
                return Err("juego: 'interes' debe ser 0 (todo) o de 10 a 2000 metros".into());
            }
        }
        if let Some(g) = j.get("fisica").and_then(|f| f.get("gravedad")) {
            if !g.as_f64().is_some_and(|g| (0.5..=40.0).contains(&g)) {
                return Err("juego: la gravedad debe estar entre 0.5 y 40".into());
            }
        }
    }
    // Biblioteca: acabados de los bloques y estilos de los NPC (como semilla/core/mundo.gd).
    const ACABADOS: [&str; 8] = ["piedra", "ladrillo", "madera", "baldosa", "metal", "cesped", "arena", "nieve"];
    const ESTILOS: [&str; 4] = ["npc", "mago", "guardia", "comerciante"];
    for (i, b) in d.get("bloques").and_then(Value::as_array).into_iter().flatten().enumerate() {
        if let Some(a) = b.get("acabado") {
            if !a.as_str().is_some_and(|a| ACABADOS.contains(&a)) {
                return Err(format!("el bloque {i} tiene un acabado desconocido '{}' (hay: {})", a.as_str().unwrap_or("?"), ACABADOS.join(", ")));
            }
        }
    }
    for n in d.get("npcs").and_then(Value::as_array).into_iter().flatten() {
        if let Some(e) = n.get("estilo") {
            if !e.as_str().is_some_and(|e| ESTILOS.contains(&e)) {
                return Err(format!("el NPC '{}' tiene un estilo desconocido '{}' (hay: {})",
                    n.get("id").and_then(Value::as_str).unwrap_or(""), e.as_str().unwrap_or("?"), ESTILOS.join(", ")));
            }
        }
    }
    for (i, b) in d.get("bloques").and_then(Value::as_array).into_iter().flatten().enumerate() {
        let Some(m) = b.get("mecanica") else { continue };
        let m = m.as_str().unwrap_or("");
        if !MECANICAS.contains(&m) {
            return Err(format!("el bloque {i} tiene una mecánica desconocida '{m}' (hay: {})", MECANICAS.join(", ")));
        }
        for (p, _, min, max) in parametros(m) {
            if let Some(v) = b.get(*p) {
                if !v.as_f64().is_some_and(|v| v >= *min && v <= *max) {
                    return Err(format!("el bloque {i}: '{p}' debe estar entre {min} y {max}"));
                }
            }
        }
        if m == "viento" {
            if let Some(e) = b.get("empuje") {
                let ok = e.as_array().is_some_and(|a| a.len() == 3 && a.iter().all(|x| x.as_f64().is_some_and(|x| (-60.0..=60.0).contains(&x))));
                if !ok {
                    return Err(format!("el bloque {i}: 'empuje' debe ser [x, y, z] entre -60 y 60"));
                }
            }
        }
    }
    Ok(())
}

#[derive(Debug, Clone)]
pub struct Zona {
    pub mecanica: String,
    /// El "id" del bloque (si tiene): los eventos lo ocultan, muestran o mueven, y la zona con él.
    pub id: String,
    pub activo: bool,
    pub centro: V3,
    medio: V3,
    seno: f64,
    coseno: f64,
    valor: f64,
    empuje: V3,
}

impl Zona {
    fn dentro(&self, p: V3, margen: f64) -> bool {
        let (dx, dy, dz) = (p.x - self.centro.x, p.y - self.centro.y, p.z - self.centro.z);
        let lx = dx * self.coseno - dz * self.seno;
        let lz = dx * self.seno + dz * self.coseno;
        lx.abs() <= self.medio.x + margen && dy.abs() <= self.medio.y && lz.abs() <= self.medio.z + margen
    }
}

pub fn zonas(d: &Map<String, Value>) -> Vec<Zona> {
    let mut lista = vec![];
    for b in d.get("bloques").and_then(Value::as_array).into_iter().flatten() {
        let Some(m) = b.get("mecanica").and_then(Value::as_str).filter(|m| MECANICAS.contains(m)) else { continue };
        let giro = crate::mundo::num(b.get("giro"), 0.0).to_radians();
        let t = crate::mundo::v3(b.get("tam"), V3::new(1.0, 1.0, 1.0));
        let valor = parametros(m).first().map(|(p, def, min, max)| crate::mundo::num(b.get(*p), *def).clamp(*min, *max)).unwrap_or(0.0);
        lista.push(Zona {
            mecanica: m.to_string(),
            id: b.get("id").and_then(Value::as_str).unwrap_or("").to_string(),
            activo: true,
            centro: crate::mundo::v3(b.get("pos"), V3::ZERO),
            medio: V3::new(t.x.abs() * 0.5, t.y.abs() * 0.5, t.z.abs() * 0.5),
            seno: giro.sin(),
            coseno: giro.cos(),
            valor,
            empuje: crate::mundo::v3(b.get("empuje"), V3::new(0.0, 14.0, 0.0)),
        });
    }
    lista
}

/// Lo que siente un cuerpo con los pies en `pos`.
#[derive(Debug, Clone)]
pub struct Sentido {
    pub fluido: bool,
    pub empuje: V3,
    pub factor: f64,
    pub escalera: bool,
    pub danio: f64,
    pub cura: f64,
    pub superficie: &'static str,
    pub fuerza: f64,
}

pub fn sentir(zs: &[Zona], pos: V3, radio: f64) -> Sentido {
    let mut r = Sentido { fluido: false, empuje: V3::ZERO, factor: 1.0, escalera: false, danio: 0.0, cura: 0.0, superficie: "", fuerza: 0.0 };
    let centro = pos + V3::new(0.0, 0.5, 0.0);
    for z in zs.iter().filter(|z| z.activo) {
        match z.mecanica.as_str() {
            m @ ("hielo" | "trampolin") => {
                let arriba = z.centro.y + z.medio.y;
                if (pos.y - arriba).abs() <= 0.15 && z.dentro(V3::new(pos.x, z.centro.y, pos.z), radio) {
                    if m == "hielo" {
                        r.superficie = "hielo";
                    } else {
                        r.superficie = "trampolin";
                        r.fuerza = z.valor;
                    }
                }
            }
            m if z.dentro(centro, 0.0) => match m {
                "agua" => r.fluido = true,
                "lava" => {
                    r.fluido = true;
                    r.danio += z.valor;
                }
                "viento" => r.empuje = r.empuje + z.empuje,
                "gravedad" => r.factor *= z.valor,
                "escalera" => r.escalera = true,
                "curacion" => r.cura += z.valor,
                _ => {}
            },
            _ => {}
        }
    }
    r
}

/// Doble salto y viento entre pasos.
#[derive(Debug, Clone, Default)]
pub struct EstadoFisica {
    saltar_antes: bool,
    saltos: u8,
    empuje_x: f64,
    empuje_z: f64,
}

fn lerp(a: f64, b: f64, k: f64) -> f64 {
    a + (b - a) * k
}

#[allow(clippy::too_many_arguments)]
pub fn velocidad_jugador(t: &TipoJuego, s: &Sentido, mut vel: V3, en_suelo: bool, mut entrada: (f64, f64), saltar: bool,
    estado: &mut EstadoFisica, rapidez: f64, salto: f64, dt: f64) -> V3 {
    let trepar = saltar || (entrada.0 * entrada.0 + entrada.1 * entrada.1).sqrt() > 0.1;
    if t.es_2d() {
        entrada.1 = 0.0;
    }
    vel.x -= estado.empuje_x;
    vel.z -= estado.empuje_z;
    let g = t.gravedad * s.factor;
    let nuevo_salto = saltar && !estado.saltar_antes;
    estado.saltar_antes = saltar;
    if en_suelo {
        estado.saltos = 0;
    }
    let k = rapidez * if s.fluido { FLUIDO_VELOCIDAD } else { 1.0 };
    let objetivo = (entrada.0 * k, entrada.1 * k);
    if s.escalera {
        vel.y = if trepar { ESCALERA_SUBIR } else { ESCALERA_BAJAR };
    } else if s.fluido {
        vel.y = (vel.y - g * FLUIDO_GRAVEDAD * dt).max(FLUIDO_HUNDIRSE);
        if saltar {
            vel.y = FLUIDO_NADAR;
        }
    } else if en_suelo && s.superficie == "trampolin" && vel.y <= 0.0 {
        vel.y = s.fuerza;
    } else if en_suelo && saltar && g > 0.0 {
        vel.y = salto;
    } else if !en_suelo && nuevo_salto && t.doble_salto && estado.saltos == 0 {
        vel.y = salto;
        estado.saltos = 1;
    } else if !en_suelo || g < 0.0 {
        vel.y -= g * dt;
    }
    let agarre = if en_suelo && s.superficie == "hielo" {
        HIELO_AGARRE
    } else if !en_suelo && !s.fluido && t.control_aire < 1.0 {
        AIRE_AGARRE * t.control_aire
    } else {
        -1.0
    };
    if agarre < 0.0 {
        vel.x = objetivo.0;
        vel.z = objetivo.1;
    } else {
        let k = 1.0 - (-agarre * dt).exp();
        vel.x = lerp(vel.x, objetivo.0, k);
        vel.z = lerp(vel.z, objetivo.1, k);
    }
    vel.x += s.empuje.x;
    vel.z += s.empuje.z;
    estado.empuje_x = s.empuje.x;
    estado.empuje_z = s.empuje.z;
    vel.y += s.empuje.y * dt;
    if t.es_2d() {
        vel.z = 0.0;
        estado.empuje_z = 0.0;
    }
    vel
}

pub fn velocidad_enemigo(t: &TipoJuego, s: &Sentido, mut vel: V3, en_suelo: bool, dt: f64) -> V3 {
    if t.es_2d() {
        vel.z = 0.0;
    }
    let g = t.gravedad * s.factor;
    if s.fluido {
        vel.x *= FLUIDO_VELOCIDAD;
        vel.z *= FLUIDO_VELOCIDAD;
        vel.y = (vel.y - g * FLUIDO_GRAVEDAD * dt).max(FLUIDO_HUNDIRSE);
    } else if !en_suelo || g < 0.0 {
        vel.y -= g * dt;
    }
    vel
}

#[cfg(test)]
mod pruebas {
    //! Los mismos casos que semilla/pruebas/prueba_tipo_juego.gd.
    use super::*;
    use serde_json::json;

    fn mapa(v: Value) -> Map<String, Value> {
        v.as_object().unwrap().clone()
    }

    fn cerca(a: f64, b: f64) -> bool {
        (a - b).abs() < 1e-6
    }

    fn zs() -> Vec<Zona> {
        zonas(&mapa(json!({"bloques": [
            {"pos": [0, 1, 0], "tam": [4, 2, 4], "mecanica": "agua"},
            {"pos": [10, 0, 0], "tam": [4, 1, 4], "mecanica": "hielo"},
            {"pos": [20, 0, 0], "tam": [2, 1, 2], "mecanica": "trampolin", "fuerza": 20},
            {"pos": [30, 2, 0], "tam": [2, 4, 2], "mecanica": "viento", "empuje": [3, 10, 0]},
            {"pos": [40, 2, 0], "tam": [2, 4, 2], "mecanica": "gravedad", "factor": 0.5},
            {"pos": [50, 2, 0], "tam": [2, 4, 2], "mecanica": "escalera"},
            {"pos": [60, 1, 0], "tam": [2, 2, 2], "mecanica": "lava", "danio": 20},
            {"pos": [70, 1, 0], "tam": [2, 2, 2], "mecanica": "curacion"},
            {"pos": [80, 1, 0], "tam": [8, 2, 1], "giro": 90, "mecanica": "agua"},
            {"pos": [90, 0, 0], "tam": [2, 1, 2]}]})))
    }

    #[test]
    fn lectura_y_validacion() {
        let t = TipoJuego::leer(&Map::new());
        assert!(t.vista == "3d" && t.camara == "tercera_persona" && !t.cerrado && t.modo == "mmorpg" && t.max_jugadores == 200);
        assert_eq!(TipoJuego::leer(&mapa(json!({"juego": {"vista": "2d", "camara": "isometrica"}}))).camara, "lateral");
        assert_eq!(TipoJuego::leer(&mapa(json!({"juego": {"vista": "2.5d"}}))).camara, "isometrica");
        assert_eq!(TipoJuego::leer(&mapa(json!({"juego": {"modo": "un_jugador"}}))).max_jugadores, 1);
        assert!(TipoJuego::leer(&mapa(json!({"juego": {"modo": "jcj"}}))).jcj);
        assert!(cerca(TipoJuego::leer(&mapa(json!({"juego": {"fisica": {"gravedad": 500}}}))).gravedad, 40.0));
        assert!(cerca(TipoJuego::leer(&mapa(json!({"aparicion": {"centro": [1, 2, 3]}}))).plano_z, 3.0));
        assert!(validar(&mapa(json!({"juego": {"vista": "4d"}}))).is_err());
        assert!(validar(&mapa(json!({"juego": {"vista": "2d", "dibujo": "plano"}}))).is_ok());
        assert!(validar(&mapa(json!({"juego": {"dibujo": "acuarela"}}))).is_err());
        assert!(validar(&mapa(json!({"juego": {"mapa": {"tipo": "redondo"}}}))).is_err());
        assert!(validar(&mapa(json!({"juego": {"fisica": {"gravedad": 0}}}))).is_err());
        assert!(validar(&mapa(json!({"bloques": [{"pos": [0, 0, 0], "tam": [1, 1, 1], "mecanica": "magma"}]}))).is_err());
        assert!(validar(&mapa(json!({"bloques": [{"pos": [0, 0, 0], "tam": [1, 1, 1], "mecanica": "lava", "danio": 5000}]}))).is_err());
        assert!(validar(&mapa(json!({"bloques": [{"pos": [0, 0, 0], "tam": [1, 1, 1], "mecanica": "viento", "empuje": [1, 2]}]}))).is_err());
        assert!(validar(&mapa(json!({"juego": {"vista": "2d", "modo": "jcj", "mapa": {"tipo": "cerrado", "tamano": [40, 10]},
            "fisica": {"gravedad": 20, "doble_salto": true}, "luz": {"ciclo": true}}}))).is_ok());
        let arena: Value = serde_json::from_str(include_str!("../../../semilla/pruebas/arena_mecanicas.seed")).unwrap();
        assert!(validar(arena.as_object().unwrap()).is_ok());
        assert!(!es_solido(&json!({"mecanica": "agua"})) && es_solido(&json!({"mecanica": "hielo"})) && es_solido(&json!({})));
        assert!(validar(&mapa(json!({"bloques": [{"pos": [0, 0, 0], "tam": [1, 1, 1], "acabado": "ladrillo"}],
            "npcs": [{"id": "g", "estilo": "guardia"}]}))).is_ok());
        assert!(validar(&mapa(json!({"bloques": [{"pos": [0, 0, 0], "tam": [1, 1, 1], "acabado": "oro"}]}))).unwrap_err().contains("acabado desconocido"));
        assert!(validar(&mapa(json!({"npcs": [{"id": "g", "estilo": "dragon"}]}))).unwrap_err().contains("estilo desconocido"));
    }

    #[test]
    fn zonas_y_sentidos() {
        let zs = zs();
        assert_eq!(zs.len(), 9);
        assert!(sentir(&zs, V3::new(0.0, 0.0, 0.0), 0.4).fluido);
        assert!(!sentir(&zs, V3::new(5.0, 0.0, 0.0), 0.4).fluido);
        assert_eq!(sentir(&zs, V3::new(10.0, 0.5, 0.0), 0.4).superficie, "hielo");
        assert_eq!(sentir(&zs, V3::new(10.0, 2.0, 0.0), 0.4).superficie, "");
        let tr = sentir(&zs, V3::new(20.0, 0.5, 0.0), 0.4);
        assert!(tr.superficie == "trampolin" && cerca(tr.fuerza, 20.0));
        assert_eq!(sentir(&zs, V3::new(30.0, 1.0, 0.0), 0.4).empuje, V3::new(3.0, 10.0, 0.0));
        assert!(cerca(sentir(&zs, V3::new(40.0, 1.0, 0.0), 0.4).factor, 0.5));
        assert!(sentir(&zs, V3::new(50.0, 1.0, 0.0), 0.4).escalera);
        let lava = sentir(&zs, V3::new(60.0, 0.0, 0.0), 0.4);
        assert!(lava.fluido && cerca(lava.danio, 20.0));
        assert!(cerca(sentir(&zs, V3::new(70.0, 0.0, 0.0), 0.4).cura, 10.0));
        assert!(sentir(&zs, V3::new(80.0, 0.0, 3.5), 0.4).fluido && !sentir(&zs, V3::new(83.5, 0.0, 0.0), 0.4).fluido);
    }

    #[test]
    fn fisica_del_jugador() {
        let zs = zs();
        let base = TipoJuego::leer(&Map::new());
        let nada = sentir(&[], V3::ZERO, 0.4);
        let vj = |t: &TipoJuego, s: &Sentido, v: V3, suelo: bool, e: (f64, f64), saltar: bool, est: &mut EstadoFisica| {
            velocidad_jugador(t, s, v, suelo, e, saltar, est, 5.0, 6.5, 0.1)
        };
        let mut e = EstadoFisica::default();
        assert!(cerca(vj(&base, &nada, V3::ZERO, false, (0.0, 0.0), false, &mut e).y, -0.98));
        let luna = TipoJuego::leer(&mapa(json!({"juego": {"fisica": {"gravedad": 1.6}}})));
        assert!(cerca(vj(&luna, &nada, V3::ZERO, false, (0.0, 0.0), false, &mut EstadoFisica::default()).y, -0.16));
        let v = vj(&base, &nada, V3::ZERO, true, (1.0, 0.0), true, &mut EstadoFisica::default());
        assert!(cerca(v.y, 6.5) && cerca(v.x, 5.0));
        // Doble salto.
        let doble = TipoJuego::leer(&mapa(json!({"juego": {"fisica": {"doble_salto": true}}})));
        let mut e = EstadoFisica::default();
        vj(&doble, &nada, V3::new(0.0, 6.5, 0.0), true, (0.0, 0.0), true, &mut e);
        vj(&doble, &nada, V3::new(0.0, 2.0, 0.0), false, (0.0, 0.0), false, &mut e);
        assert!(cerca(vj(&doble, &nada, V3::new(0.0, 1.0, 0.0), false, (0.0, 0.0), true, &mut e).y, 6.5));
        vj(&doble, &nada, V3::new(0.0, 1.0, 0.0), false, (0.0, 0.0), false, &mut e);
        assert!(vj(&doble, &nada, V3::new(0.0, 1.0, 0.0), false, (0.0, 0.0), true, &mut e).y < 1.0);
        assert!(vj(&base, &nada, V3::new(0.0, 1.0, 0.0), false, (0.0, 0.0), true, &mut EstadoFisica::default()).y < 1.0);
        // Agua.
        let agua = sentir(&zs, V3::ZERO, 0.4);
        let v = vj(&base, &agua, V3::new(0.0, -10.0, 0.0), false, (1.0, 0.0), false, &mut EstadoFisica::default());
        assert!(cerca(v.y, -2.5) && cerca(v.x, 2.75));
        assert!(cerca(vj(&base, &agua, V3::new(0.0, -1.0, 0.0), false, (0.0, 0.0), true, &mut EstadoFisica::default()).y, 3.5));
        // Hielo y suelo normal.
        let hielo = sentir(&zs, V3::new(10.0, 0.5, 0.0), 0.4);
        assert!(vj(&base, &hielo, V3::new(5.0, 0.0, 0.0), true, (0.0, 0.0), false, &mut EstadoFisica::default()).x > 4.0);
        assert!(cerca(vj(&base, &nada, V3::new(5.0, 0.0, 0.0), true, (0.0, 0.0), false, &mut EstadoFisica::default()).x, 0.0));
        // Trampolín.
        let tr = sentir(&zs, V3::new(20.0, 0.5, 0.0), 0.4);
        assert!(cerca(vj(&base, &tr, V3::new(0.0, -3.0, 0.0), true, (0.0, 0.0), false, &mut EstadoFisica::default()).y, 20.0));
        // Viento.
        let viento = sentir(&zs, V3::new(30.0, 1.0, 0.0), 0.4);
        let mut e = EstadoFisica::default();
        let mut v = vj(&base, &viento, V3::ZERO, true, (0.0, 0.0), false, &mut e);
        v = vj(&base, &viento, v, true, (0.0, 0.0), false, &mut e);
        v = vj(&base, &viento, v, true, (0.0, 0.0), false, &mut e);
        assert!(cerca(v.x, 3.0));
        assert!(vj(&base, &viento, V3::ZERO, false, (0.0, 0.0), false, &mut EstadoFisica::default()).y > 0.0);
        // Gravedad por zona y escalera.
        let media = sentir(&zs, V3::new(40.0, 1.0, 0.0), 0.4);
        assert!(cerca(vj(&base, &media, V3::ZERO, false, (0.0, 0.0), false, &mut EstadoFisica::default()).y, -0.49));
        let esc = sentir(&zs, V3::new(50.0, 1.0, 0.0), 0.4);
        assert!(cerca(vj(&base, &esc, V3::ZERO, false, (0.0, -1.0), false, &mut EstadoFisica::default()).y, 3.0));
        assert!(cerca(vj(&base, &esc, V3::ZERO, false, (0.0, 0.0), false, &mut EstadoFisica::default()).y, -1.0));
        // Control en el aire.
        let resb = TipoJuego::leer(&mapa(json!({"juego": {"fisica": {"control_aire": 0.2}}})));
        let v = vj(&resb, &nada, V3::ZERO, false, (1.0, 0.0), false, &mut EstadoFisica::default());
        assert!(v.x > 0.0 && v.x < 5.0);
        // 2D.
        let plano = TipoJuego::leer(&mapa(json!({"juego": {"vista": "2d"}, "aparicion": {"centro": [0, 0, 2]}})));
        let v = vj(&plano, &nada, V3::ZERO, true, (1.0, -1.0), false, &mut EstadoFisica::default());
        assert!(cerca(v.x, 5.0) && cerca(v.z, 0.0));
        assert!(cerca(plano.limitar(V3::new(3.0, 0.0, 7.0), 0.4).z, 2.0));
        // Mapa cerrado.
        let cerrado = TipoJuego::leer(&mapa(json!({"juego": {"mapa": {"tipo": "cerrado", "tamano": [20, 10]}}})));
        let p = cerrado.limitar(V3::new(50.0, 0.0, -50.0), 0.4);
        assert!(cerca(p.x, 9.6) && cerca(p.z, -4.6));
        assert!(cerca(base.limitar(V3::new(500.0, 0.0, 0.0), 0.4).x, 500.0));
        // Enemigo.
        let v = velocidad_enemigo(&plano, &agua, V3::new(2.0, -5.0, 3.0), false, 0.1);
        assert!(cerca(v.z, 0.0) && cerca(v.x, 1.1) && cerca(v.y, -2.5));
    }
}
