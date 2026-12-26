//! Equilibrio automático del Cardinal: ajusta la dificultad y el botín de cada
//! tipo de enemigo según cómo se juega, sin que nadie lo toque.
//!
//! Cada cierto tiempo (5 min) mira lo que pasó con cada tipo:
//! - Si mata a los jugadores muy a menudo (más de 1 muerte por cada 2 derrotas),
//!   lo hace un 5 % más fácil (menos vida y ataque).
//! - Si casi nunca mata y cae enseguida (menos de 3 s de combate), un 5 % más difícil.
//! - Si se caza sin parar (más de 60 por hora de juego de cada jugador: «farmeo»),
//!   suelta un 10 % menos de botín; si se caza poco, el botín vuelve poco a poco.
//!
//! Siempre dentro de los límites que fija el dueño en `equilibrio.json` de la
//! carpeta del Cardinal: `{"activo": true, "dificultad": [0.7, 1.3], "botin": [0.5, 1.0]}`.
//! Los multiplicadores se guardan (`equilibrio_estado.json`) y siguen al reiniciar.

use serde_json::{Map, Value, json};
use std::collections::BTreeMap;
use std::path::PathBuf;

/// Con menos encuentros que esto, un tipo no se ajusta (no hay datos suficientes).
const MIN_ENCUENTROS: u32 = 5;
const PASO_DIFICULTAD: f64 = 0.05;
const BAJADA_BOTIN: f64 = 0.10;
const SUBIDA_BOTIN: f64 = 0.05;
const MUCHAS_MUERTES: f64 = 0.5;
const POCAS_MUERTES: f64 = 0.05;
const COMBATE_CORTO_S: f64 = 3.0;
const FARMEO_POR_HORA: f64 = 60.0;
const CAZA_TRANQUILA_POR_HORA: f64 = 20.0;

#[derive(Default, Clone)]
struct Datos {
    derrotas: u32,
    muertes: u32,
    segundos_combate: f64,
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Ajuste {
    pub dificultad: f64,
    pub botin: f64,
}

impl Default for Ajuste {
    fn default() -> Self {
        Ajuste { dificultad: 1.0, botin: 1.0 }
    }
}

/// Un cambio que decidió el Cardinal (para la consola y el registro).
#[derive(Debug, Clone)]
pub struct Cambio {
    pub tipo: String,
    pub antes: Ajuste,
    pub despues: Ajuste,
    pub motivo: String,
}

pub struct Equilibrio {
    pub activo: bool,
    carpeta: Option<PathBuf>,
    dificultad: (f64, f64),
    botin: (f64, f64),
    datos: BTreeMap<String, Datos>,
    ajustes: BTreeMap<String, Ajuste>,
    segundos_jugador: f64,
}

fn rango(v: Option<&Value>, defecto: (f64, f64), tope: (f64, f64)) -> (f64, f64) {
    let a = v.and_then(Value::as_array);
    let n = |i: usize, d: f64| a.and_then(|a| a.get(i)).and_then(Value::as_f64).filter(|x| x.is_finite()).unwrap_or(d);
    let (min, max) = (n(0, defecto.0).clamp(tope.0, tope.1), n(1, defecto.1).clamp(tope.0, tope.1));
    if min <= max { (min, max) } else { defecto }
}

impl Equilibrio {
    pub fn nuevo(carpeta: Option<PathBuf>) -> Equilibrio {
        let leer = |archivo: &str| -> Map<String, Value> {
            carpeta
                .as_ref()
                .and_then(|c| std::fs::read_to_string(c.join(archivo)).ok())
                .and_then(|t| serde_json::from_str::<Value>(&t).ok())
                .and_then(|v| v.as_object().cloned())
                .unwrap_or_default()
        };
        let config = leer("equilibrio.json");
        let estado = leer("equilibrio_estado.json");
        let mut e = Equilibrio {
            activo: config.get("activo") != Some(&json!(false)),
            dificultad: rango(config.get("dificultad"), (0.7, 1.3), (0.2, 5.0)),
            botin: rango(config.get("botin"), (0.5, 1.0), (0.0, 3.0)),
            carpeta,
            datos: BTreeMap::new(),
            ajustes: BTreeMap::new(),
            segundos_jugador: 0.0,
        };
        for (tipo, a) in estado {
            let f = |k: &str| a.get(k).and_then(Value::as_f64).unwrap_or(1.0);
            let ajuste = Ajuste {
                dificultad: f("dificultad").clamp(e.dificultad.0, e.dificultad.1),
                botin: f("botin").clamp(e.botin.0, e.botin.1),
            };
            e.ajustes.insert(tipo, ajuste);
        }
        e
    }

    pub fn ajuste(&self, tipo: &str) -> Ajuste {
        if !self.activo {
            return Ajuste::default();
        }
        self.ajustes.get(tipo).copied().unwrap_or_default()
    }

    pub fn tipos_ajustados(&self) -> usize {
        self.ajustes.values().filter(|a| **a != Ajuste::default()).count()
    }

    /// Pasa el tiempo con `jugadores` conectados.
    pub fn tiempo(&mut self, segundos: f64, jugadores: usize) {
        self.segundos_jugador += segundos * jugadores as f64;
    }

    /// Un jugador derrotó a un enemigo de este tipo tras `segundos` de combate.
    pub fn derrota(&mut self, tipo: &str, segundos: f64) {
        let d = self.datos.entry(tipo.to_string()).or_default();
        d.derrotas += 1;
        d.segundos_combate += segundos.clamp(0.0, 600.0);
    }

    /// Un enemigo de este tipo derrotó a un jugador.
    pub fn muerte(&mut self, tipo: &str) {
        self.datos.entry(tipo.to_string()).or_default().muertes += 1;
    }

    /// Revisa lo que pasó desde la última vez y ajusta cada tipo. Devuelve los cambios.
    pub fn revisar(&mut self) -> Vec<Cambio> {
        let datos = std::mem::take(&mut self.datos);
        let horas = self.segundos_jugador / 3600.0;
        self.segundos_jugador = 0.0;
        if !self.activo {
            return vec![];
        }
        let mut cambios = vec![];
        for (tipo, d) in datos {
            let antes = self.ajuste(&tipo);
            let mut despues = antes;
            let mut motivos = vec![];
            if d.derrotas + d.muertes >= MIN_ENCUENTROS {
                let muertes_por_derrota = d.muertes as f64 / d.derrotas.max(1) as f64;
                let combate = d.segundos_combate / d.derrotas.max(1) as f64;
                if muertes_por_derrota > MUCHAS_MUERTES {
                    despues.dificultad -= PASO_DIFICULTAD;
                    motivos.push(format!("derrotó a jugadores {} veces y cayó {}", d.muertes, d.derrotas));
                } else if muertes_por_derrota < POCAS_MUERTES && d.derrotas > 0 && combate < COMBATE_CORTO_S {
                    despues.dificultad += PASO_DIFICULTAD;
                    motivos.push(format!("cayó {} veces en {combate:.1} s de media sin apenas peligro", d.derrotas));
                }
            }
            if horas > 0.0 {
                let por_hora = d.derrotas as f64 / horas;
                if por_hora > FARMEO_POR_HORA {
                    despues.botin -= BAJADA_BOTIN;
                    motivos.push(format!("se caza demasiado ({por_hora:.0} por hora de juego)"));
                } else if por_hora < CAZA_TRANQUILA_POR_HORA && despues.botin < 1.0 {
                    despues.botin += SUBIDA_BOTIN;
                    motivos.push("se caza con calma: el botín se recupera".into());
                }
            }
            despues.dificultad = redondear(despues.dificultad.clamp(self.dificultad.0, self.dificultad.1));
            despues.botin = redondear(despues.botin.clamp(self.botin.0, self.botin.1));
            if despues != antes {
                self.ajustes.insert(tipo.clone(), despues);
                cambios.push(Cambio { tipo, antes, despues, motivo: motivos.join("; ") });
            }
        }
        if !cambios.is_empty() {
            self.guardar();
        }
        cambios
    }

    fn guardar(&self) {
        let Some(carpeta) = &self.carpeta else { return };
        let datos: Map<String, Value> = self
            .ajustes
            .iter()
            .map(|(t, a)| (t.clone(), json!({"dificultad": a.dificultad, "botin": a.botin})))
            .collect();
        let ruta = carpeta.join("equilibrio_estado.json");
        let temporal = ruta.with_extension("json.tmp");
        if std::fs::create_dir_all(carpeta).is_ok()
            && std::fs::write(&temporal, serde_json::to_string_pretty(&datos).unwrap_or_default()).is_ok()
        {
            let _ = std::fs::rename(&temporal, &ruta);
        }
    }
}

fn redondear(x: f64) -> f64 {
    (x * 1000.0).round() / 1000.0
}

#[cfg(test)]
mod pruebas {
    use super::*;

    #[test]
    fn un_enemigo_que_mata_mucho_se_vuelve_mas_facil() {
        let mut e = Equilibrio::nuevo(None);
        for _ in 0..3 {
            e.derrota("golem", 20.0);
        }
        for _ in 0..4 {
            e.muerte("golem");
        }
        e.tiempo(1800.0, 2);
        let cambios = e.revisar();
        assert_eq!(cambios.len(), 1);
        assert_eq!(e.ajuste("golem").dificultad, 0.95);
        // Nunca baja de su límite.
        for _ in 0..20 {
            e.derrota("golem", 20.0);
            for _ in 0..5 {
                e.muerte("golem");
            }
            e.revisar();
        }
        assert_eq!(e.ajuste("golem").dificultad, 0.7);
    }

    #[test]
    fn uno_que_cae_enseguida_se_vuelve_mas_dificil_y_el_farmeo_baja_el_botin() {
        let mut e = Equilibrio::nuevo(None);
        for _ in 0..90 {
            e.derrota("limo", 1.5);
        }
        e.tiempo(3600.0, 1); // 90 en una hora de un jugador: farmeo
        e.revisar();
        let a = e.ajuste("limo");
        assert_eq!(a.dificultad, 1.05);
        assert_eq!(a.botin, 0.9);
        // Con poca caza, el botín vuelve poco a poco (hasta 1).
        for _ in 0..5 {
            e.derrota("limo", 10.0);
        }
        e.tiempo(3600.0, 1);
        e.revisar();
        assert_eq!(e.ajuste("limo").botin, 0.95);
        // Sin datos suficientes no se toca la dificultad.
        e.derrota("lobo", 1.0);
        e.tiempo(3600.0, 1);
        e.revisar();
        assert_eq!(e.ajuste("lobo").dificultad, 1.0);
    }

    #[test]
    fn casos_compartidos_con_godot() {
        let datos: Value = serde_json::from_str(include_str!("../../../especificacion/casos_equilibrio.json")).unwrap();
        for (k, caso) in datos["casos"].as_array().unwrap().iter().enumerate() {
            let nombre = caso["nombre"].as_str().unwrap();
            let carpeta = std::env::temp_dir().join(format!("cardinal_equilibrio_caso_{}_{k}", std::process::id()));
            let _ = std::fs::remove_dir_all(&carpeta);
            std::fs::create_dir_all(&carpeta).unwrap();
            std::fs::write(carpeta.join("equilibrio.json"), caso["config"].to_string()).unwrap();
            let mut e = Equilibrio::nuevo(Some(carpeta.clone()));
            for ronda in caso["rondas"].as_array().unwrap() {
                for _ in 0..ronda.get("repetir").and_then(Value::as_u64).unwrap_or(1) {
                    for d in ronda["derrotas"].as_array().unwrap() {
                        for _ in 0..d[2].as_u64().unwrap() {
                            e.derrota(d[0].as_str().unwrap(), d[1].as_f64().unwrap());
                        }
                    }
                    for m in ronda["muertes"].as_array().unwrap() {
                        for _ in 0..m[1].as_u64().unwrap() {
                            e.muerte(m[0].as_str().unwrap());
                        }
                    }
                    e.tiempo(ronda["tiempo"][0].as_f64().unwrap(), ronda["tiempo"][1].as_u64().unwrap() as usize);
                    e.revisar();
                }
                for (tipo, esperado) in ronda["esperado"].as_object().unwrap() {
                    let a = e.ajuste(tipo);
                    assert_eq!((a.dificultad, a.botin), (esperado[0].as_f64().unwrap(), esperado[1].as_f64().unwrap()), "{nombre}: {tipo}");
                }
            }
            let _ = std::fs::remove_dir_all(&carpeta);
        }
    }

    #[test]
    fn respeta_la_configuracion_y_recuerda_los_ajustes() {
        let carpeta = std::env::temp_dir().join(format!("cardinal_equilibrio_{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&carpeta);
        std::fs::create_dir_all(&carpeta).unwrap();
        std::fs::write(carpeta.join("equilibrio.json"), r#"{"dificultad": [0.9, 1.1], "botin": [0.8, 1.0]}"#).unwrap();
        let mut e = Equilibrio::nuevo(Some(carpeta.clone()));
        for _ in 0..10 {
            for _ in 0..100 {
                e.derrota("limo", 1.0);
            }
            e.tiempo(3600.0, 1);
            e.revisar();
        }
        assert_eq!(e.ajuste("limo"), Ajuste { dificultad: 1.1, botin: 0.8 });
        let otra = Equilibrio::nuevo(Some(carpeta.clone()));
        assert_eq!(otra.ajuste("limo"), Ajuste { dificultad: 1.1, botin: 0.8 });
        std::fs::write(carpeta.join("equilibrio.json"), r#"{"activo": false}"#).unwrap();
        assert_eq!(Equilibrio::nuevo(Some(carpeta.clone())).ajuste("limo"), Ajuste::default());
        let _ = std::fs::remove_dir_all(&carpeta);
    }
}
