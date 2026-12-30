//! Un módulo de ejemplo para la Semilla: funciones que el mundo llama con
//! `wasm("ejemplo", "funcion", ...)` desde Código Semilla (especificacion/wasm.md).
#![no_std]

#[panic_handler]
fn al_fallar(_: &core::panic::PanicInfo) -> ! {
    core::arch::wasm32::unreachable()
}

// Las funciones del servidor (módulo "semilla").
#[link(wasm_import_module = "semilla")]
unsafe extern "C" {
    fn mensaje(texto: *const u8, largo: usize);
    fn leer(nombre: *const u8, largo: usize) -> f64;
    fn cambiar(nombre: *const u8, largo: usize, valor: f64);
}

fn decir(texto: &[u8]) {
    unsafe { mensaje(texto.as_ptr(), texto.len()) }
}

fn variable(nombre: &str) -> f64 {
    unsafe { leer(nombre.as_ptr(), nombre.len()) }
}

/// El número de Fibonacci `n`.
#[unsafe(no_mangle)]
pub extern "C" fn fib(n: f64) -> f64 {
    let (mut a, mut b) = (0.0, 1.0);
    for _ in 0..(n as i32) {
        let t = a + b;
        a = b;
        b = t;
    }
    a
}

/// Cuántos números primos hay menores que `n` (criba en la memoria del módulo).
#[unsafe(no_mangle)]
pub extern "C" fn primos(n: i32) -> i32 {
    static mut CRIBA: [bool; 4096] = [false; 4096];
    let n = n.clamp(0, 4096) as usize;
    let criba = unsafe { &mut *core::ptr::addr_of_mut!(CRIBA) };
    let mut cuenta = 0;
    for i in 0..n {
        criba[i] = i >= 2;
    }
    for i in 2..n {
        if criba[i] {
            cuenta += 1;
            let mut j = i * i;
            while j < n {
                criba[j] = false;
                j += i;
            }
        }
    }
    cuenta
}

/// Saluda según el nivel del jugador y cuenta los saludos en `mundo.saludos`.
#[unsafe(no_mangle)]
pub extern "C" fn saludo() {
    let mut texto = *b"Nivel 00: hola";
    let nivel = (variable("jugador.nivel") as i32).clamp(0, 99) as u8;
    texto[6] = b'0' + nivel / 10;
    texto[7] = b'0' + nivel % 10;
    decir(&texto);
    let n = variable("mundo.saludos");
    unsafe { cambiar("mundo.saludos".as_ptr(), 13, n + 1.0) }
}
