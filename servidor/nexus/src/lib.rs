//! Nexus de la Semilla como biblioteca: los datos (personajes, cuentas,
//! sesiones, mundos en línea) y los certificados. Lo usan el programa
//! `semilla-nexus` y el servidor de mundo `semilla-cardinal`.

pub mod cliente;
pub mod datos;
pub mod federacion;
pub mod red;
pub mod tls;
