# Semilla del Mundo 🌱

Proyecto de investigación y desarrollo inspirado en **"La Semilla" (The Seed)** del anime
*Sword Art Online*: un paquete que permite a cualquier persona crear su propio mundo
multijugador, administrado automáticamente por un sistema llamado **Cardinal**.

Este proyecto construye una versión realista de esa idea sobre el motor **Godot 4** (GDScript):

- **Servidor autoritativo (Cardinal):** el servidor decide qué pasa en el mundo y valida lo que hacen los jugadores.
- **Mundos como datos:** un mundo es un archivo `.seed` (JSON). Crear un mundo nuevo no requiere programar.
- **Mundos compartidos:** el servidor envía el mundo a cada jugador al conectarse.
- **Combate validado:** vida, niveles y enemigos con inteligencia en el servidor; el cliente no puede hacer trampa.
- **Viaje entre mundos:** cada mundo es un servidor; tu personaje viaja por portales y su nivel se **convierte** a las reglas de cada mundo (registro compartido: el **Nexus**).
- **Editor de mundos:** crea mundos con el ratón dentro del juego, pruébalos y publícalos.
- **Vida en el mundo:** objetos e inventario que viajan entre mundos, NPCs con misiones, chat y grupos.
- **Nexus en red y cuentas:** mundos en varias PCs compartiendo personajes con contraseña; Docker y ejecutables.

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
| Fase D | Cardinal con IA, avatares VRM, realidad virtual, edición colaborativa | 🚧 |

## Ramas del repositorio
| Rama | Contenido |
|---|---|
| `main` | Rama principal: presentación y código estable del proyecto Godot (carpeta `semilla/`) |
| `feature/codigo` | Rama de trabajo del código; los avances se fusionan a `main` |
| `feature/documentos` | Documentos de planificación y cronograma (.docx) |

## Probarlo
Instala [Godot 4](https://godotengine.org/) y sigue el README de la carpeta [`semilla/`](semilla/README.md).
Para un servidor completo (Nexus + mundos) con Docker: `docker compose up -d --build` (ver el mismo README).
