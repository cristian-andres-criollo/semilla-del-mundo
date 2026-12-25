//! Movimiento con choques contra los bloques del mundo, como el
//! `move_and_slide` del Cardinal de Godot: gravedad, suelo, paredes y techo.
//!
//! Cada cuerpo es un cilindro vertical (radio y alto) con los pies en `pos`.
//! Los bloques son cajas que pueden girar sobre el eje vertical.

use std::ops::{Add, Mul, Sub};

#[cfg(test)]
pub const GRAVEDAD: f64 = 9.8;

#[derive(Debug, Clone, Copy, PartialEq, Default)]
pub struct V3 {
    pub x: f64,
    pub y: f64,
    pub z: f64,
}

impl V3 {
    pub const ZERO: V3 = V3 { x: 0.0, y: 0.0, z: 0.0 };

    pub fn new(x: f64, y: f64, z: f64) -> V3 {
        V3 { x, y, z }
    }

    pub fn distancia(&self, o: &V3) -> f64 {
        ((self.x - o.x).powi(2) + (self.y - o.y).powi(2) + (self.z - o.z).powi(2)).sqrt()
    }

    /// Distancia en el plano (sin la altura).
    pub fn distancia_plana(&self, o: &V3) -> f64 {
        ((self.x - o.x).powi(2) + (self.z - o.z).powi(2)).sqrt()
    }
}

impl Add for V3 {
    type Output = V3;
    fn add(self, o: V3) -> V3 {
        V3::new(self.x + o.x, self.y + o.y, self.z + o.z)
    }
}

impl Sub for V3 {
    type Output = V3;
    fn sub(self, o: V3) -> V3 {
        V3::new(self.x - o.x, self.y - o.y, self.z - o.z)
    }
}

impl Mul<f64> for V3 {
    type Output = V3;
    fn mul(self, k: f64) -> V3 {
        V3::new(self.x * k, self.y * k, self.z * k)
    }
}

pub struct Bloque {
    pub centro: V3,
    /// Medio tamaño en cada eje (en el espacio del bloque).
    pub medio: V3,
    /// Los bloques que un evento oculta dejan de chocar (aún sin eventos en este servidor).
    pub activo: bool,
    seno: f64,
    coseno: f64,
}

impl Bloque {
    pub fn nuevo(centro: V3, tamano: V3, giro: f64) -> Bloque {
        Bloque {
            centro,
            medio: V3::new(tamano.x.abs() / 2.0, tamano.y.abs() / 2.0, tamano.z.abs() / 2.0),
            activo: true,
            seno: giro.sin(),
            coseno: giro.cos(),
        }
    }

    fn arriba(&self) -> f64 {
        self.centro.y + self.medio.y
    }

    /// Si el punto está bien adentro del bloque (5 cm de margen): para ver si alguien quedó atrapado.
    pub fn contiene(&self, p: V3) -> bool {
        const MARGEN: f64 = 0.05;
        let (lx, lz) = self.a_local(p.x, p.z);
        self.activo && p.y > self.abajo() + MARGEN && p.y < self.arriba() - MARGEN
            && lx.abs() < self.medio.x - MARGEN && lz.abs() < self.medio.z - MARGEN
    }

    fn abajo(&self) -> f64 {
        self.centro.y - self.medio.y
    }

    /// Punto del mundo (x, z) en el espacio del bloque.
    fn a_local(&self, x: f64, z: f64) -> (f64, f64) {
        let (dx, dz) = (x - self.centro.x, z - self.centro.z);
        // Giro inverso (Godot: un giro positivo lleva +x hacia -z).
        (dx * self.coseno - dz * self.seno, dx * self.seno + dz * self.coseno)
    }

    fn a_mundo(&self, lx: f64, lz: f64) -> (f64, f64) {
        (lx * self.coseno + lz * self.seno, -lx * self.seno + lz * self.coseno)
    }

    /// Cuánto hay que empujar un círculo (x, z, radio) para sacarlo del bloque
    /// en el plano, o None si no lo toca.
    fn empuje(&self, x: f64, z: f64, radio: f64) -> Option<(f64, f64)> {
        let (lx, lz) = self.a_local(x, z);
        let (mx, mz) = (self.medio.x, self.medio.z);
        let (cx, cz) = (lx.clamp(-mx, mx), lz.clamp(-mz, mz));
        let (dx, dz) = (lx - cx, lz - cz);
        let d2 = dx * dx + dz * dz;
        if d2 >= radio * radio {
            return None;
        }
        let (ex, ez) = if d2 > 1e-12 {
            let d = d2.sqrt();
            (dx / d * (radio - d), dz / d * (radio - d))
        } else {
            // El centro está dentro: sale por el lado más cercano.
            let (px, pz) = (mx - lx.abs() + radio, mz - lz.abs() + radio);
            if px < pz { (px * lx.signum_o(1.0), 0.0) } else { (0.0, pz * lz.signum_o(1.0)) }
        };
        Some(self.a_mundo(ex, ez))
    }

    /// ¿El círculo cae sobre la superficie del bloque (en planta)?
    fn debajo(&self, x: f64, z: f64, radio: f64) -> bool {
        let (lx, lz) = self.a_local(x, z);
        let (cx, cz) = (lx.clamp(-self.medio.x, self.medio.x), lz.clamp(-self.medio.z, self.medio.z));
        (lx - cx).powi(2) + (lz - cz).powi(2) < (radio * 0.95).powi(2)
    }
}

trait SignoO {
    fn signum_o(self, cero: f64) -> f64;
}

impl SignoO for f64 {
    fn signum_o(self, cero: f64) -> f64 {
        if self > 0.0 { 1.0 } else if self < 0.0 { -1.0 } else { cero }
    }
}

/// Un cuerpo que se mueve (jugador o enemigo).
#[derive(Debug, Clone)]
pub struct Cuerpo {
    pub pos: V3,
    pub vel: V3,
    pub radio: f64,
    pub alto: f64,
    pub en_suelo: bool,
}

const MARGEN: f64 = 0.001;
const AGARRE: f64 = 0.1; // distancia a la que el suelo "atrapa" los pies al bajar una pendiente pequeña

impl Cuerpo {
    pub fn nuevo(pos: V3, radio: f64, alto: f64) -> Cuerpo {
        Cuerpo { pos, vel: V3::ZERO, radio, alto, en_suelo: false }
    }

    /// Un paso de simulación de `dt` segundos con la velocidad actual (sin terreno).
    #[cfg(test)]
    pub fn mover(&mut self, dt: f64, bloques: &[Bloque]) {
        self.mover_en(dt, bloques, None);
    }

    /// Igual que `mover`, también sobre un terreno.
    pub fn mover_en(&mut self, dt: f64, bloques: &[Bloque], terreno: Option<&Terreno>) {
        self.mover_con(dt, bloques, &[], terreno);
    }

    /// Igual que `mover_en`, con más cajas (los cubos cercanos de un mundo de cubos, voxeles.rs).
    pub fn mover_con(&mut self, dt: f64, bloques: &[Bloque], extra: &[Bloque], terreno: Option<&Terreno>) {
        // Vertical.
        let antes = self.pos.y;
        self.pos.y += self.vel.y * dt;
        let mut en_suelo = false;
        for b in bloques.iter().chain(extra).filter(|b| b.activo) {
            if !b.debajo(self.pos.x, self.pos.z, self.radio) {
                continue;
            }
            let (pies, cabeza) = (self.pos.y, self.pos.y + self.alto);
            if pies < b.arriba() && cabeza > b.abajo() {
                if self.vel.y <= 0.0 && antes >= b.arriba() - 0.25 {
                    self.pos.y = b.arriba();
                    self.vel.y = 0.0;
                    en_suelo = true;
                } else if self.vel.y > 0.0 && antes + self.alto <= b.abajo() + 0.25 {
                    self.pos.y = b.abajo() - self.alto - MARGEN;
                    self.vel.y = 0.0;
                }
            } else if self.vel.y <= 0.0 && (self.pos.y - b.arriba()).abs() <= AGARRE && antes >= b.arriba() - MARGEN {
                // Parado (o casi) sobre el bloque.
                self.pos.y = b.arriba();
                self.vel.y = self.vel.y.max(0.0);
                en_suelo = true;
            }
        }
        // Horizontal: se mueve y se empuja fuera de las paredes (se desliza).
        self.pos.x += self.vel.x * dt;
        self.pos.z += self.vel.z * dt;
        for _ in 0..3 {
            let mut choco = false;
            for b in bloques.iter().chain(extra).filter(|b| b.activo) {
                let (pies, cabeza) = (self.pos.y, self.pos.y + self.alto);
                // Lo que está bajo los pies (o encima de la cabeza) no es pared.
                if pies >= b.arriba() - 0.05 || cabeza <= b.abajo() + 0.05 {
                    continue;
                }
                if let Some((ex, ez)) = b.empuje(self.pos.x, self.pos.z, self.radio) {
                    self.pos.x += ex;
                    self.pos.z += ez;
                    choco = true;
                }
            }
            if !choco {
                break;
            }
        }
        // El terreno: no se puede quedar debajo; al bajar una cuesta, los pies lo siguen.
        if let Some(h) = terreno.and_then(|t| t.altura_en(self.pos.x, self.pos.z)) {
            if self.pos.y < h {
                self.pos.y = h;
                self.vel.y = self.vel.y.max(0.0);
                en_suelo = true;
            } else if self.vel.y <= 0.0 && self.pos.y - h <= AGARRE + 0.15 && antes >= h - MARGEN - 0.5 {
                self.pos.y = h;
                self.vel.y = 0.0;
                en_suelo = true;
            }
        }
        self.en_suelo = en_suelo;
    }
}

/// El terreno de un mundo (`semilla/core/terreno.gd`): una rejilla de alturas con
/// dos triángulos por cuadro, los mismos que usa Godot, así la altura es la misma.
#[derive(Clone, Debug)]
pub struct Terreno {
    celdas: usize,
    paso: f64,
    origen: V3,
    alturas: Vec<f64>,
}

impl Terreno {
    /// Lee y revisa la sección "terreno" del mundo.
    pub fn desde(t: &serde_json::Value) -> Result<Terreno, String> {
        let celdas = t.get("celdas").and_then(serde_json::Value::as_f64).unwrap_or(0.0);
        if celdas.fract() != 0.0 || !(2.0..=128.0).contains(&celdas) {
            return Err("'terreno.celdas' debe ser un entero de 2 a 128".into());
        }
        let celdas = celdas as usize;
        let paso = t.get("paso").and_then(serde_json::Value::as_f64).unwrap_or(1.0);
        if !(0.25..=8.0).contains(&paso) {
            return Err("'terreno.paso' debe estar entre 0.25 y 8 metros".into());
        }
        let centro = match t.get("centro").and_then(serde_json::Value::as_array) {
            Some(c) if c.len() == 3 => V3::new(
                c[0].as_f64().unwrap_or(0.0),
                c[1].as_f64().unwrap_or(0.0),
                c[2].as_f64().unwrap_or(0.0),
            ),
            Some(_) => return Err("'terreno.centro' debe ser [x, y, z]".into()),
            None => V3::ZERO,
        };
        let n = (celdas + 1) * (celdas + 1);
        let alturas = match t.get("alturas") {
            None => vec![0.0; n],
            Some(serde_json::Value::Array(a)) if a.len() == n => {
                let mut v = Vec::with_capacity(n);
                for h in a {
                    match h.as_f64() {
                        Some(x) if (-100.0..=200.0).contains(&x) => v.push(x),
                        _ => return Err("las alturas del terreno deben estar entre -100 y 200".into()),
                    }
                }
                v
            }
            Some(_) => return Err(format!("'terreno.alturas' debe tener {n} números ((celdas+1)²)")),
        };
        let lado = celdas as f64 * paso;
        Ok(Terreno { celdas, paso, origen: centro - V3::new(lado / 2.0, 0.0, lado / 2.0), alturas })
    }

    /// Altura del terreno en (x, z), o None fuera de él.
    pub fn altura_en(&self, x: f64, z: f64) -> Option<f64> {
        let (fx, fz) = ((x - self.origen.x) / self.paso, (z - self.origen.z) / self.paso);
        let c = self.celdas as f64;
        if !(0.0..=c).contains(&fx) || !(0.0..=c).contains(&fz) {
            return None;
        }
        let (i, j) = ((fx as usize).min(self.celdas - 1), (fz as usize).min(self.celdas - 1));
        let (u, v) = (fx - i as f64, fz - j as f64);
        let n = self.celdas + 1;
        let (h00, h10) = (self.alturas[j * n + i], self.alturas[j * n + i + 1]);
        let (h01, h11) = (self.alturas[(j + 1) * n + i], self.alturas[(j + 1) * n + i + 1]);
        let h = if u + v <= 1.0 {
            h00 + (h10 - h00) * u + (h01 - h00) * v
        } else {
            h11 + (h01 - h11) * (1.0 - u) + (h10 - h11) * (1.0 - v)
        };
        Some(self.origen.y + h)
    }
}

/// Física general de las entidades (especificacion/fisica.md; igual que semilla/core/fisica.gd).
pub const PASO_FISICA: f64 = 1.0 / 30.0;

#[derive(Debug, Clone, Copy)]
pub struct Material {
    pub gravedad: f64,
    pub rebote: f64,
    pub friccion: f64,
}

impl Cuerpo {
    /// Un paso de 1/30 s de un cuerpo con física. Devuelve la fuerza del choque más fuerte (0 = no chocó).
    pub fn paso_fisico(&mut self, m: &Material, bloques: &[Bloque], extra: &[Bloque], terreno: Option<&Terreno>) -> f64 {
        self.vel.y -= 9.8 * m.gravedad * PASO_FISICA;
        let rapidez = (self.vel.x * self.vel.x + self.vel.y * self.vel.y + self.vel.z * self.vel.z).sqrt() * PASO_FISICA;
        let trozos = (rapidez / self.radio.max(0.05)).ceil().clamp(1.0, 8.0);
        let dt = PASO_FISICA / trozos;
        let mut choque: f64 = 0.0;
        for _ in 0..trozos as usize {
            let (v, p) = (self.vel, self.pos);
            self.mover_con(dt, bloques, extra, terreno);
            if self.en_suelo && v.y < -1.0 {
                self.vel.y = -v.y * m.rebote;
                choque = choque.max(-v.y);
            }
            // Una pared: lo que no avanzó en horizontal es su empuje; su dirección es la normal.
            let (ex, ez) = ((self.pos.x - p.x) - v.x * dt, (self.pos.z - p.z) - v.z * dt);
            let e = (ex * ex + ez * ez).sqrt();
            if e > 1e-9 {
                let (nx, nz) = (ex / e, ez / e);
                let vn = v.x * nx + v.z * nz;
                if vn < 0.0 {
                    self.vel.x = v.x - (1.0 + m.rebote) * vn * nx;
                    self.vel.z = v.z - (1.0 + m.rebote) * vn * nz;
                    choque = choque.max(-vn);
                }
            }
        }
        if self.en_suelo {
            let k = (1.0 - m.friccion * 4.0 * PASO_FISICA).max(0.0);
            self.vel.x *= k;
            self.vel.z *= k;
            if (self.vel.x * self.vel.x + self.vel.z * self.vel.z).sqrt() < 0.05 {
                self.vel.x = 0.0;
                self.vel.z = 0.0;
            }
        }
        choque
    }

    /// ¿Apoyado y quieto? (deja de simularse hasta que algo lo despierte).
    pub fn dormido(&self) -> bool {
        self.en_suelo && self.vel.x == 0.0 && self.vel.z == 0.0 && self.vel.y.abs() < 1e-9
    }
}

#[cfg(test)]
mod pruebas {
    use super::*;

    #[test]
    fn camina_sobre_el_terreno() {
        let alturas: Vec<f64> = (0..25).map(|k| (k % 5) as f64 * 0.5).collect();
        let t = Terreno::desde(&serde_json::json!({"celdas": 4, "paso": 2.0, "centro": [1, 0.5, 0], "alturas": alturas})).unwrap();
        // Esquina (-3, 0.5, -4): punto (0,0) = 0; el punto (1,0) = 0,5 está a 2 m en x.
        assert!((t.altura_en(-3.0, -4.0).unwrap() - 0.5).abs() < 1e-9);
        assert!((t.altura_en(-2.0, -4.0).unwrap() - 0.75).abs() < 1e-9);
        assert!(t.altura_en(100.0, 0.0).is_none());
        assert!(Terreno::desde(&serde_json::json!({"celdas": 4, "alturas": [1, 2]})).is_err());
        assert!(Terreno::desde(&serde_json::json!({"celdas": 500})).is_err());
        // Cae y queda parado sobre el terreno, y sube una cuesta caminando.
        let mut c = Cuerpo::nuevo(V3::new(-2.0, 5.0, -4.0), 0.4, 1.8);
        for _ in 0..240 {
            c.vel.y -= 20.0 / 60.0;
            c.mover_en(1.0 / 60.0, &[], Some(&t));
        }
        assert!(c.en_suelo && (c.pos.y - t.altura_en(c.pos.x, c.pos.z).unwrap()).abs() < 1e-6, "{:?}", c.pos);
        c.vel = V3::new(3.0, 0.0, 0.0);
        for _ in 0..60 {
            c.vel.y -= 20.0 / 60.0;
            c.mover_en(1.0 / 60.0, &[], Some(&t));
        }
        assert!(c.pos.x > 0.5 && (c.pos.y - t.altura_en(c.pos.x, c.pos.z).unwrap()).abs() < 1e-6, "{:?}", c.pos);
    }

    fn suelo() -> Vec<Bloque> {
        vec![Bloque::nuevo(V3::new(0.0, -0.5, 0.0), V3::new(24.0, 1.0, 24.0), 0.0)]
    }

    fn simular(c: &mut Cuerpo, bloques: &[Bloque], segundos: f64, vx: f64, vz: f64) {
        for _ in 0..(segundos * 60.0) as usize {
            if !c.en_suelo {
                c.vel.y -= GRAVEDAD / 60.0;
            }
            c.vel.x = vx;
            c.vel.z = vz;
            c.mover(1.0 / 60.0, bloques);
        }
    }

    #[test]
    fn cae_y_se_para_en_el_suelo() {
        let b = suelo();
        let mut c = Cuerpo::nuevo(V3::new(0.0, 1.0, 0.0), 0.4, 1.8);
        simular(&mut c, &b, 2.0, 0.0, 0.0);
        assert!(c.en_suelo && c.pos.y.abs() < 1e-9, "{:?}", c.pos);
        // Camina sin hundirse ni despegarse.
        simular(&mut c, &b, 1.0, 6.0, 0.0);
        assert!(c.en_suelo && c.pos.y.abs() < 1e-9 && (c.pos.x - 6.0).abs() < 0.2, "{:?}", c.pos);
    }

    #[test]
    fn cae_por_el_borde_y_choca_con_paredes() {
        let mut b = suelo();
        b.push(Bloque::nuevo(V3::new(3.0, 1.0, 0.0), V3::new(1.0, 2.0, 4.0), 0.0)); // pared en x = 2.5..3.5
        let mut c = Cuerpo::nuevo(V3::new(0.0, 0.0, 0.0), 0.4, 1.8);
        simular(&mut c, &b, 2.0, 6.0, 0.0);
        assert!((c.pos.x - 2.1).abs() < 0.01, "la pared lo para: {:?}", c.pos);
        // Rodea la pared y sigue hasta caer por el borde.
        let mut c = Cuerpo::nuevo(V3::new(0.0, 0.0, 5.0), 0.4, 1.8);
        simular(&mut c, &b, 3.0, 6.0, 0.0);
        assert!(c.pos.y < -2.0 && !c.en_suelo, "cae al salir del suelo: {:?}", c.pos);
    }

    #[test]
    fn salta_sobre_un_bloque_y_bloques_girados() {
        let mut b = suelo();
        b.push(Bloque::nuevo(V3::new(3.0, 0.25, 0.0), V3::new(2.0, 0.5, 2.0), 0.0)); // escalón de 0,5 m
        let mut c = Cuerpo::nuevo(V3::new(0.0, 0.0, 0.0), 0.4, 1.8);
        simular(&mut c, &b, 0.1, 0.0, 0.0);
        c.vel.y = 5.0;
        c.en_suelo = false;
        simular(&mut c, &b, 1.2, 3.0, 0.0);
        assert!(c.en_suelo && (c.pos.y - 0.5).abs() < 1e-9, "sube al escalón: {:?}", c.pos);
        // Un muro girado 45°: el cuerpo no lo atraviesa.
        let muro = vec![Bloque::nuevo(V3::new(0.0, 1.0, 0.0), V3::new(4.0, 2.0, 0.5), std::f64::consts::FRAC_PI_4)];
        let mut todo = suelo();
        todo.extend(muro);
        let mut c = Cuerpo::nuevo(V3::new(-3.0, 0.0, 0.0), 0.4, 1.8);
        simular(&mut c, &todo, 2.0, 3.0, 0.0);
        let (lx, lz) = todo[1].a_local(c.pos.x, c.pos.z);
        assert!(lz.abs() >= 0.25 + 0.4 - 0.01 || lx.abs() > 2.0, "no atraviesa el muro girado: {:?}", c.pos);
    }

    /// Los casos de especificacion/casos_fisica.json (los mismos en semilla/pruebas/prueba_fisica.gd).
    fn simular_caso(c: &serde_json::Value) -> (Cuerpo, Vec<f64>) {
        use serde_json::Value;
        let n3 = |v: &Value| V3::new(v[0].as_f64().unwrap(), v[1].as_f64().unwrap(), v[2].as_f64().unwrap());
        let bloques: Vec<Bloque> = c["bloques"].as_array().unwrap().iter()
            .map(|b| Bloque::nuevo(n3(&b["pos"]), n3(&b["tam"]), b["giro"].as_f64().unwrap_or(0.0).to_radians())).collect();
        let m = Material {
            gravedad: c["material"]["gravedad"].as_f64().unwrap(),
            rebote: c["material"]["rebote"].as_f64().unwrap(),
            friccion: c["material"]["friccion"].as_f64().unwrap(),
        };
        let mut cuerpo = Cuerpo::nuevo(n3(&c["pos"]), c["radio"].as_f64().unwrap(), c["alto"].as_f64().unwrap());
        cuerpo.vel = n3(&c["vel"]);
        let mut choques = vec![];
        for _ in 0..c["pasos"].as_u64().unwrap() {
            let f = cuerpo.paso_fisico(&m, &bloques, &[], None);
            if f > 0.0 {
                choques.push(f);
            }
        }
        (cuerpo, choques)
    }

    #[test]
    fn casos_compartidos_de_fisica() {
        let ruta = concat!(env!("CARGO_MANIFEST_DIR"), "/../../especificacion/casos_fisica.json");
        let mut casos: serde_json::Value = serde_json::from_str(&std::fs::read_to_string(ruta).unwrap()).unwrap();
        let generar = std::env::var("GENERAR_CASOS_FISICA").is_ok();
        for c in casos["casos"].as_array_mut().unwrap() {
            let (cuerpo, choques) = simular_caso(c);
            let pos = [cuerpo.pos.x, cuerpo.pos.y, cuerpo.pos.z];
            let vel = [cuerpo.vel.x, cuerpo.vel.y, cuerpo.vel.z];
            if generar {
                c["fin"] = serde_json::json!({"pos": pos, "vel": vel, "en_suelo": cuerpo.en_suelo, "choques": choques.len(),
                    "dormido": cuerpo.dormido()});
                continue;
            }
            let fin = &c["fin"];
            for k in 0..3 {
                assert!((fin["pos"][k].as_f64().unwrap() - pos[k]).abs() < 1e-6, "{}: pos {pos:?}", c["nombre"]);
                assert!((fin["vel"][k].as_f64().unwrap() - vel[k]).abs() < 1e-6, "{}: vel {vel:?}", c["nombre"]);
            }
            assert_eq!(fin["choques"].as_u64().unwrap() as usize, choques.len(), "{}", c["nombre"]);
            assert_eq!(fin["en_suelo"].as_bool().unwrap(), cuerpo.en_suelo, "{}", c["nombre"]);
            for (k, v) in c["esperado"].as_object().into_iter().flatten() {
                // Lo que se sabe de antemano (no lo inventa esta implementación): "y_min", "y_max", "x_max"...
                let x = match &k[..1] { "x" => pos[0], "y" => pos[1], _ => pos[2] };
                let lim = v.as_f64().unwrap();
                assert!(if k.ends_with("min") { x >= lim } else { x <= lim }, "{}: {k} {lim} y dio {x}", c["nombre"]);
            }
        }
        if generar {
            std::fs::write(ruta, serde_json::to_string_pretty(&casos).unwrap() + "\n").unwrap();
        }
    }
}
