//! Movimiento con choques contra los bloques del mundo, como el
//! `move_and_slide` del Cardinal de Godot: gravedad, suelo, paredes y techo.
//!
//! Cada cuerpo es un cilindro vertical (radio y alto) con los pies en `pos`.
//! Los bloques son cajas que pueden girar sobre el eje vertical.

use std::ops::{Add, Mul, Sub};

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

    /// Un paso de simulación de `dt` segundos con la velocidad actual.
    pub fn mover(&mut self, dt: f64, bloques: &[Bloque]) {
        // Vertical.
        let antes = self.pos.y;
        self.pos.y += self.vel.y * dt;
        let mut en_suelo = false;
        for b in bloques.iter().filter(|b| b.activo) {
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
            for b in bloques.iter().filter(|b| b.activo) {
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
        self.en_suelo = en_suelo;
    }
}

#[cfg(test)]
mod pruebas {
    use super::*;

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
}
