# Especificación de la Semilla

La Semilla es un **motor para crear mundos multijugador**. Esta carpeta describe, **sin depender de Godot ni de
ningún otro programa**, todo lo que una implementación de la Semilla tiene que entender: así cualquiera puede
escribir un servidor, un cliente o una herramienta compatible, en cualquier lenguaje.

| Documento | Qué define |
|---|---|
| [mundo.md](mundo.md) y [esquemas/mundo.schema.json](esquemas/mundo.schema.json) | El formato de los mundos (`.seed` versión 2): reglas de juego, eventos, recursos, NPC, misiones... |
| [formulas.md](formulas.md) | El lenguaje de las fórmulas que escriben los creadores |
| [nexus.md](nexus.md) | El servicio que guarda los personajes (cuentas, sesiones, pasaporte) |
| [protocolo.md](protocolo.md) | Cómo hablan el jugador y el servidor de un mundo (versión 1: WebSocket + TLS + JSON) |
| [cardinal.md](cardinal.md) | Lo que el servidor de un mundo hace solo, sin personal humano: moderación, vigilancia y auto-mantenimiento |
| [federacion.md](federacion.md) | Semillas de dueños distintos conectadas: viajar entre ellas y el directorio público de mundos |
| [editor.md](editor.md) | Cómo varios creadores editan el mismo mundo en vivo (el mismo transporte, con sus propios mensajes) |
| [sentidos.md](sentidos.md) | Capa de entrada y sentidos enchufable, y el puente local para dispositivos externos |
| [red.md](red.md) | La red de la Semilla: un índice donde cualquier Semilla pública se anuncia, con su reputación |
| [piezas.md](piezas.md) | Piezas compartidas: tipos de entidad con todo lo que usan, en un archivo `.pieza` para llevarlas a otros mundos |

## Principios

1. **El mundo son datos.** Un mundo es un archivo JSON (y una carpeta con sus archivos). El motor no trae juego
   propio: las reglas, la lógica y el contenido vienen del mundo.
2. **El servidor manda.** El cliente solo envía lo que el jugador quiere hacer y muestra lo que el servidor decide.
3. **Nada de fuera se ejecuta.** Ni los mundos ni los archivos de otros jugadores pueden ejecutar código: las
   fórmulas son una calculadora y los eventos, una lista cerrada de acciones con límites.
4. **No se confía en lo que llega por la red.** Todo archivo se revisa antes de abrirlo (tamaño, formato, límites)
   y se identifica por su huella SHA-256.
5. **El personaje es universal.** Nivel, experiencia, inventario, logros y pasaporte viajan entre mundos; cada mundo
   los convierte a sus reglas.

## Versiones

Cada documento lleva su versión. Un cambio que rompa lo anterior sube la versión; los mundos y los mensajes
indican la suya (`version` en el `.seed`, `protocolo` en la conexión).

## Comprobar mundos sin Godot

```
pip install jsonschema
python3 especificacion/validar_mundos.py            # todos los mundos del repositorio
python3 especificacion/validar_mundos.py mi.seed    # uno concreto
```

Comprueba la estructura; las reglas entre secciones las comprueba el motor (`--revisar-mundo`).

## Implementaciones

| | Estado |
|---|---|
| Motor de referencia (Godot): `semilla/` | Mundo, fórmulas, Nexus y protocolo completos (el editor en red aún usa la red de Godot) |
| Cliente mínimo en Python: `semilla/pruebas/cliente_protocolo.py` | Entra en un mundo, chatea, camina y ataca, sin Godot |
| Servidores sin Godot (Rust): `servidor/` | Nexus (`semilla-nexus`) y Cardinal (`semilla-cardinal`) completos: hacen todo lo que hace la referencia y son compatibles con sus mundos y clientes |
| Motor propio basado en Godot («Semilla») | [Godot-semilla](https://github.com/cristian-andres-criollo/Godot-semilla): nombre e identidad propios; pasa todas las pruebas |
