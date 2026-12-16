# Cobertura de las pruebas (2026-12-09)

Meta de la hoja de ruta (años 4-5): **cobertura ≥ 60 %**. Medido con `cargo llvm-cov` sobre las pruebas de Rust
(`bash investigacion/cobertura.sh`).

## Servidores en Rust: 65,9 % de las líneas (solo con `cargo test`)

| Parte | Líneas cubiertas | Comentario |
|---|---|---|
| Código de los eventos (`codigo.rs`) | 96 % | 51 casos compartidos con Godot |
| Moderación (`moderacion.rs`) | 97 % | 26 casos compartidos con Godot |
| Tipo de juego, física, equilibrio, encargos | 96-98 % | |
| Reglas, fórmulas, Nexus (`datos.rs`) | 92-93 % | |
| Eventos (`eventos.rs`) | 87 % | |
| Recursos, IA, mundo | 61-69 % | |
| Bucle del juego (`juego.rs`) | 58 % | Lo grueso se prueba de punta a punta (abajo) |
| `main.rs`, `red.rs`, `tls.rs`, `cliente.rs` del Nexus, relevo | 0 % | Solo arrancan programas y sockets: los prueban los scripts de bash con servidores reales |
| **Total** | **65,9 %** (64,9 % de las funciones) | |

El número es **por debajo de lo real**: las pruebas de punta a punta (`prueba_cardinal_rust.sh`,
`prueba_cardinal_autonomo.sh`, `prueba_relevo.sh`, `prueba_federacion.sh`, `prueba_carga.sh`…) ejercitan los
servidores compilados, y esa ejecución no entra en la medición.

## Juego y editor en GDScript: sin medir

Godot no trae una herramienta de cobertura para GDScript. Hay 27 suites de prueba (GDScript y de red) que corren en cada commit (CI),
pero el porcentaje de líneas no se puede sacar todavía. Opciones para medirlo: una herramienta de la comunidad
(instrumentar los scripts antes de correr las pruebas) o un contador propio en el motor Semilla.
