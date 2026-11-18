# Semilla del Mundo 🌱

Proyecto de investigación y desarrollo inspirado en **"La Semilla" (The Seed)** del anime
*Sword Art Online*: un paquete que permite a cualquier persona crear su propio mundo
multijugador, administrado automáticamente por un sistema llamado **Cardinal**.

La Semilla es un **motor**: no trae un juego fijo, sino lo necesario para que cualquiera cree los suyos. Su
**especificación** ([`especificacion/`](especificacion/README.md)) describe el formato de los mundos, las reglas, los
eventos, el Nexus y el protocolo de red **sin depender de ningún programa externo**. La implementación de
referencia está hecha sobre **Godot 4** (GDScript):

- **Servidor autoritativo (Cardinal):** el servidor decide qué pasa en el mundo y valida lo que hacen los jugadores.
- **Mundos como datos:** un mundo es un archivo `.seed` (JSON). Crear un mundo nuevo no requiere programar.
- **Mundos compartidos:** el servidor envía el mundo a cada jugador al conectarse.
- **Combate validado:** vida, niveles y enemigos con inteligencia en el servidor; el cliente no puede hacer trampa.
- **Viaje entre mundos:** cada mundo es un servidor; tu personaje viaja por portales y su nivel se **convierte** a las reglas de cada mundo (registro compartido: el **Nexus**).
- **Editor de mundos:** crea mundos con el ratón dentro del juego, pruébalos y publícalos.
- **Vida en el mundo:** objetos e inventario que viajan entre mundos, NPCs con misiones, chat y grupos.
- **Nexus en red y cuentas:** mundos en varias PCs compartiendo personajes con contraseña; Docker y ejecutables.
- **Cada mundo, su juego:** reglas propias (estadísticas, fórmulas, habilidades), eventos sin código, modelos, texturas y sonidos propios, kit del creador y un pasaporte universal entre mundos.
- **Sin depender de Godot (en camino):** jugadores y mundos hablan un **protocolo abierto** propio ([WebSocket + TLS + JSON](especificacion/protocolo.md)) que cualquier lenguaje puede usar; el Nexus y el servidor de los mundos (Cardinal) ya existen completos escritos en Rust ([`servidor/`](servidor/README.md)) y un jugador puede viajar de un mundo servido por Godot a uno servido por Rust; y el motor gráfico propio, **«Semilla»**, parte de Godot con licencia MIT ([Godot-semilla](https://github.com/cristian-andres-criollo/Godot-semilla)).

## Hoja de ruta
| Hito | Descripción | Estado |
|---|---|---|
| 1 | Servidor autoritativo y clientes en red | ✅ |
| 2 | El mundo como datos (`.seed`) | ✅ |
| 3 | Combate y estadísticas validadas por Cardinal | ✅ |
| 4 | Viajar entre mundos con conversión de personaje (Nexus y portales) | ✅ |
| 5 | Editor de mundos dentro del juego | ✅ |
| Fase A | Pulido: movimiento fluido, cámara, animaciones, pruebas automáticas | ✅ |
| Fase B | Objetos e inventario, NPCs y misiones, chat y grupos | ✅ |
| Fase C | Nexus en red, cuentas con contraseña, Docker y ejecutables | ✅ |
| Fase D | Cardinal con IA, avatares VRM, realidad virtual, edición colaborativa | ✅ |
| Fase E | Seguridad: cifrado (TLS y HTTPS) y un personaje en un solo mundo | ✅ |
| Fase F | La Semilla como motor: reglas, eventos y contenido de cada mundo, kit del creador, pasaporte | ✅ |
| Fase G | Independencia: especificación propia, protocolo abierto, servidor sin Godot y motor propio «Semilla» | 🚧 |

## Ramas del repositorio
| Rama | Contenido |
|---|---|
| `main` | Rama principal: presentación y código estable del proyecto Godot (carpeta `semilla/`) |
| `feature/codigo` | Rama de trabajo del código; los avances se fusionan a `main` |
| `feature/documentos` | Documentos de planificación y cronograma (.docx) |

## Probarlo
Descarga el motor propio **«Semilla»** de sus [versiones publicadas](https://github.com/cristian-andres-criollo/Godot-semilla/releases)
(`semilla-linuxbsd-editor.zip` o `semilla-windows-editor.zip`; también funciona [Godot 4.7](https://godotengine.org/), del
que parte) y sigue el README de la carpeta [`semilla/`](semilla/README.md): donde ponga `godot`, usa el programa del
motor Semilla. Las pruebas automáticas y los ejecutables publicados ya usan el motor Semilla.
Para un servidor completo (Nexus + mundos) con Docker: `docker compose up -d --build`, con los servidores de Rust y sin Godot (ver el mismo README).
