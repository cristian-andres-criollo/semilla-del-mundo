//! Supervisor de subsistemas (línea de investigación 3 del tratado MVJM: aislamiento
//! de fallos).
//!
//! El núcleo del mundo (mover jugadores y enemigos, combate, portales) no se
//! supervisa: si falla, el servidor guarda a todos y se reinicia entero (main.rs).
//! Los demás subsistemas (IA, eventos, encargos, equilibrio, vigilancia, reparto de
//! archivos y cada mensaje de un jugador) corren dentro del supervisor: si uno
//! entra en pánico, solo ese se detiene y se vuelve a intentar más tarde:
//!   - espera creciente: 1, 2, 4, 8… hasta 30 s (según los fallos del último minuto);
//!   - cortacircuitos: con 5 fallos en un minuto se apaga y el mundo sigue sin él.
//! Los mensajes de los jugadores no se pausan (pausarlos sería dejar a todos sin
//! poder jugar): un mensaje que falla se descarta y se cuenta.
//!
//! Para medirlo, `--inyectar-fallo=ia:5,eventos:3` provoca un pánico en ese
//! subsistema cada N segundos del reloj del juego (solo para pruebas e investigación),
//! y `--sin-supervisor` vuelve al comportamiento anterior (todo fallo reinicia el servidor).
//!
//! Límite conocido: `catch_unwind` no deshace lo que el subsistema alcanzó a cambiar
//! antes de fallar; la vigilancia del Cardinal (revisar_integridad) corrige cada
//! segundo los valores imposibles que pudieran quedar.

use serde_json::{Value, json};
use std::collections::{BTreeMap, HashMap, VecDeque};
use std::time::Duration;

pub const VENTANA: Duration = Duration::from_secs(60);
pub const MAX_FALLOS_EN_VENTANA: usize = 5;
pub const ESPERA_MAXIMA: f64 = 30.0;
/// Subsistemas que no se pausan al fallar (solo se descarta lo que falló).
const SIN_PAUSA: [&str; 1] = ["mensajes"];

#[derive(Default, Debug, Clone)]
pub struct Estado {
    pub fallos: u32,
    pub reinicios: u32,
    pub apagado: bool,
    recientes: VecDeque<Duration>,
    suspendido_hasta: Option<Duration>,
    caido_desde: Option<Duration>,
    pub tiempo_caido: Duration,
    pub ultimo_motivo: String,
}

#[derive(Default)]
pub struct Supervisor {
    pub activo: bool,
    pub estados: BTreeMap<&'static str, Estado>,
    /// subsistema -> (cada cuántos segundos falla a propósito, próximo fallo)
    inyectar: HashMap<String, (f64, Duration)>,
}

impl Supervisor {
    pub fn nuevo(activo: bool, inyectar: &str) -> Supervisor {
        let mut s = Supervisor { activo, ..Default::default() };
        for parte in inyectar.split(',').map(str::trim).filter(|p| !p.is_empty()) {
            if let Some((nombre, cada)) = parte.split_once(':') {
                if let Ok(segundos) = cada.trim().parse::<f64>() {
                    if segundos > 0.0 {
                        s.inyectar.insert(nombre.trim().to_string(), (segundos, Duration::from_secs_f64(segundos)));
                        println!("[Supervisor] Fallo inyectado (investigación): '{}' cada {segundos} s.", nombre.trim());
                    }
                }
            }
        }
        if !activo {
            println!("[Supervisor] Desactivado (--sin-supervisor): cualquier fallo reinicia el servidor.");
        }
        s
    }

    /// Corre `f` como el subsistema `nombre` en el instante `ahora` (reloj del juego).
    /// Devuelve false si no se corrió (pausado o apagado) o si falló.
    pub fn ejecutar(&mut self, nombre: &'static str, ahora: Duration, f: impl FnOnce()) -> bool {
        let inyectar = self.toca_inyectar(nombre, ahora);
        if !self.activo {
            // Sin supervisor: el fallo sube hasta main.rs, que reinicia el servidor.
            if inyectar {
                panic!("fallo inyectado en '{nombre}' (investigación)");
            }
            f();
            return true;
        }
        let e = self.estados.entry(nombre).or_default();
        if e.apagado {
            return false;
        }
        if let Some(hasta) = e.suspendido_hasta {
            if ahora < hasta {
                return false;
            }
            e.suspendido_hasta = None;
            e.reinicios += 1;
            if let Some(desde) = e.caido_desde.take() {
                e.tiempo_caido += ahora.saturating_sub(desde);
                println!("[Supervisor] '{nombre}' reiniciado tras {:.1} s detenido (reinicio {}).", ahora.saturating_sub(desde).as_secs_f64(), e.reinicios);
            }
        }
        let resultado = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
            if inyectar {
                panic!("fallo inyectado en '{nombre}' (investigación)");
            }
            f();
        }));
        let Err(error) = resultado else { return true };
        let motivo = error
            .downcast_ref::<String>()
            .cloned()
            .or_else(|| error.downcast_ref::<&str>().map(|s| s.to_string()))
            .unwrap_or_else(|| "pánico sin mensaje".into());
        let e = self.estados.entry(nombre).or_default();
        e.fallos += 1;
        e.ultimo_motivo = motivo.chars().take(200).collect();
        if SIN_PAUSA.contains(&nombre) {
            println!("[Supervisor] '{nombre}' falló ({motivo}): se descarta y el resto sigue (fallo {}).", e.fallos);
            return false;
        }
        e.recientes.push_back(ahora);
        while e.recientes.front().is_some_and(|t| ahora.saturating_sub(*t) > VENTANA) {
            e.recientes.pop_front();
        }
        e.caido_desde = Some(ahora);
        if e.recientes.len() >= MAX_FALLOS_EN_VENTANA {
            e.apagado = true;
            println!("[Supervisor] '{nombre}' falló {} veces en un minuto ({motivo}): se APAGA; el mundo sigue sin él.", e.recientes.len());
            return false;
        }
        let espera = 2f64.powi(e.recientes.len() as i32 - 1).min(ESPERA_MAXIMA);
        e.suspendido_hasta = Some(ahora + Duration::from_secs_f64(espera));
        println!("[Supervisor] '{nombre}' falló ({motivo}): se detiene {espera:.0} s y vuelve a intentar (fallo {}).", e.fallos);
        false
    }

    fn toca_inyectar(&mut self, nombre: &str, ahora: Duration) -> bool {
        let Some((cada, proximo)) = self.inyectar.get_mut(nombre) else { return false };
        if ahora < *proximo {
            return false;
        }
        *proximo = ahora + Duration::from_secs_f64(*cada);
        true
    }

    #[cfg(test)]
    pub fn funcionando(&self, nombre: &str) -> bool {
        self.estados.get(nombre).is_none_or(|e| !e.apagado && e.suspendido_hasta.is_none())
    }

    /// Estado de todos los subsistemas (para el registro y la investigación).
    pub fn informe(&self, ahora: Duration) -> Value {
        let mut m = serde_json::Map::new();
        for (nombre, e) in &self.estados {
            let caido = e.tiempo_caido + e.caido_desde.map(|d| ahora.saturating_sub(d)).unwrap_or_default();
            m.insert(nombre.to_string(), json!({
                "fallos": e.fallos, "reinicios": e.reinicios, "apagado": e.apagado,
                "funcionando": !e.apagado && e.suspendido_hasta.is_none(),
                "segundos_detenido": (caido.as_secs_f64() * 10.0).round() / 10.0,
                "ultimo_motivo": e.ultimo_motivo,
            }));
        }
        json!({"activo": self.activo, "subsistemas": m})
    }
}

#[cfg(test)]
mod pruebas {
    use super::*;

    fn s(segundos: f64) -> Duration {
        Duration::from_secs_f64(segundos)
    }

    #[test]
    fn aisla_reintenta_y_apaga() {
        let mut sup = Supervisor::nuevo(true, "");
        let mut corridas = 0;
        assert!(sup.ejecutar("ia", s(0.0), || corridas += 1));
        // Un fallo: se detiene 1 s, y luego vuelve.
        assert!(!sup.ejecutar("ia", s(1.0), || panic!("roto")));
        assert!(!sup.funcionando("ia"));
        assert!(!sup.ejecutar("ia", s(1.5), || corridas += 1), "pausado: no corre");
        assert!(sup.ejecutar("ia", s(2.0), || corridas += 1), "tras 1 s vuelve");
        assert_eq!((corridas, sup.estados["ia"].fallos, sup.estados["ia"].reinicios), (2, 1, 1));
        assert!((sup.estados["ia"].tiempo_caido.as_secs_f64() - 1.0).abs() < 1e-9);
        // Otro subsistema no se entera.
        assert!(sup.ejecutar("eventos", s(2.0), || {}));
        // Fallos seguidos: la espera crece (1, 2, 4, 8) y al quinto en un minuto se apaga.
        let mut t = 3.0;
        for esperado in [2.0, 4.0, 8.0] {
            assert!(!sup.ejecutar("ia", s(t), || panic!("roto")));
            assert!(!sup.ejecutar("ia", s(t + esperado - 0.01), || {}), "aún pausado");
            t += esperado;
        }
        assert!(!sup.ejecutar("ia", s(t), || panic!("roto")));
        assert!(sup.estados["ia"].apagado, "5 fallos en un minuto: apagado");
        assert!(!sup.ejecutar("ia", s(t + 100.0), || {}), "apagado no vuelve a correr");
        assert!(sup.funcionando("eventos"));
    }

    #[test]
    fn mensajes_no_se_pausan_e_inyeccion() {
        let mut sup = Supervisor::nuevo(true, "eventos:5");
        assert!(!sup.ejecutar("mensajes", s(0.0), || panic!("mensaje roto")));
        assert!(sup.ejecutar("mensajes", s(0.0), || {}), "el siguiente mensaje se atiende");
        assert!(sup.ejecutar("eventos", s(4.9), || {}));
        assert!(!sup.ejecutar("eventos", s(5.0), || {}), "a los 5 s falla a propósito");
        assert_eq!(sup.estados["eventos"].fallos, 1);
        assert!(sup.estados["eventos"].ultimo_motivo.contains("inyectado"));
        let informe = sup.informe(s(5.5));
        assert_eq!(informe["subsistemas"]["eventos"]["segundos_detenido"], 0.5);
    }

    #[test]
    #[should_panic(expected = "inyectado")]
    fn sin_supervisor_el_fallo_sube() {
        let mut sup = Supervisor::nuevo(false, "ia:1");
        sup.ejecutar("ia", s(1.0), || {});
    }
}
