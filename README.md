# Semilla del Mundo 🌱

Proyecto de investigación y desarrollo inspirado en **"La Semilla" (The Seed)** del anime
*Sword Art Online*: un paquete que permite a cualquier persona crear su propio mundo
multijugador, administrado automáticamente por un sistema llamado **Cardinal**.

Este proyecto construye una versión realista de esa idea sobre el motor **Godot 4** (GDScript):

- **Servidor autoritativo (Cardinal):** el servidor decide qué pasa en el mundo y valida lo que hacen los jugadores.
- **Mundos como datos:** un mundo es un archivo `.seed` (JSON). Crear un mundo nuevo no requiere programar.
- **Mundos compartidos:** el servidor envía el mundo a cada jugador al conectarse.
- **Meta:** varios mundos con reglas distintas y un personaje que puede viajar entre ellos.

## Hoja de ruta
| Hito | Descripción | Estado |
|---|---|---|
| 1 | Servidor autoritativo y clientes en red | ✅ |
| 2 | El mundo como datos (`.seed`) | ✅ |
| 3 | Combate y estadísticas validadas por Cardinal | ⬜ |
| 4 | Dos mundos con reglas distintas y un personaje que viaja entre ellos | ⬜ |
| 5 | Editor dentro del juego | ⬜ |

## Ramas del repositorio
| Rama | Contenido |
|---|---|
| `main` | Solo esta presentación del proyecto |
| `feature/codigo` | Código del proyecto Godot (carpeta `semilla/`, con su propio README de uso) |
| `feature/documentos` | Documentos de planificación y cronograma (.docx) |
