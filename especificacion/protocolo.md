# Protocolo de juego de la Semilla (versión 1, borrador)

Cómo hablan un **cliente** (el programa del jugador) y un **servidor de mundo** (Cardinal). Está pensado para
que cualquiera pueda escribir un servidor o un cliente en cualquier lenguaje, sin Godot.

> **Estado:** borrador para implementar en la Fase G. El cliente y el servidor actuales (Godot) todavía usan el
> sistema de mensajes interno de Godot sobre ENet + DTLS. Este documento describe **los mismos mensajes y las
> mismas reglas** con un formato abierto; el siguiente paso es que el cliente de Godot hable este protocolo y,
> después, escribir el servidor sin Godot.

## 1. Transporte

- **WebSocket sobre TLS** (`wss://host:puerto/semilla`), subprotocolo `semilla.1`. Es un estándar que existe en
  todos los lenguajes y en los navegadores, y trae el cifrado (TLS) incluido.
- El cliente verifica el certificado del servidor igual que hoy: con el que le dio el dueño del servidor
  (`--cert-servidor`, `confianza.crt`) o con uno reconocido por una autoridad. Nombre esperado del certificado
  propio: `semilla`.
- Cada mensaje es **un marco de texto con un objeto JSON** en UTF-8: `{"t": "tipo", ...}`. Tamaño máximo de un
  mensaje: **64 KB**. Un mensaje inválido, desconocido o demasiado grande se ignora; tras 20 en un minuto, el
  servidor cierra la conexión.
- **Latido**: si no hubo mensajes en 5 s, se envía `{"t": "ping"}` y se responde `{"t": "pong"}`. Sin nada en
  15 s, la conexión se da por perdida.
- Números en JSON; posiciones `[x, y, z]` en metros; ángulos en radianes (giro sobre `y`, 0 = mirando a `-z`).

## 2. Conexión y entrada

```
cliente                                   servidor
   ── (abre wss://…/semilla) ─────────────────▶
   ◀── bienvenida {protocolo, motor, mundo} ──
   ── hola {protocolo, nombre, contrasena,  ─▶   (valida con el Nexus)
           avatar}
   ◀── mundo {datos} ─────────────────────────   (el .seed completo + _recursos)
   ◀── entrar {yo} ───────────────────────────   (o rechazo {motivo} y cierre)
   ◀── aparecer {...} (todas las entidades) ──
   ◀── estado / cambio / efecto / aviso ... ──   (mientras se juega)
```

| Mensaje | Dirección | Campos |
|---|---|---|
| `bienvenida` | S→C | `protocolo` (1), `motor` ("semilla"), `mundo` `{id, nombre}` |
| `hola` | C→S | `protocolo`, `nombre`, `contrasena`, `avatar` (`{huella, tamano}` o `null`) |
| `mundo` | S→C | `datos`: el mundo (`.seed`) con `_recursos` = `{nombre: {tipo, extension, huella, tamano}}` |
| `entrar` | S→C | `yo`: id de la entidad del jugador |
| `rechazo` | S→C | `motivo` (texto para mostrar); luego el servidor cierra |

- El cliente debe presentarse (`hola`) en **10 s**; si no, se cierra la conexión.
- Si el `protocolo` no coincide, el servidor responde `rechazo` con un motivo claro.
- El cliente **valida el mundo** (`mundo.md`) antes de construirlo y lo rechaza entero si es inválido.

## 3. Entidades

Todo lo que se mueve o se ve en el mundo es una entidad con un `id` (entero) único en esa conexión.

| Mensaje | Dirección | Campos |
|---|---|---|
| `aparecer` | S→C | `id`, `clase` (`jugador`, `enemigo`, `botin`), `pos`, `giro` y los datos de su clase (abajo) |
| `desaparecer` | S→C | `id` |
| `estado` | S→C | `tic` (contador), `e`: lista de `[id, x, y, z, giro]` de las entidades que se movieron. 30 por segundo |
| `cambio` | S→C | `id` y los campos que cambiaron (solo esos) |

Datos de cada clase en `aparecer` (y campos que puede traer `cambio`):

- **jugador**: `nombre`, `tono`, `nivel`, `experiencia`, `vida`, `vida_max`, `stats`, `recursos`, `inventario`,
  `equipo`, `misiones`, `avatar` (huella o `""`). El catálogo de objetos, las misiones y las reglas salen del mundo.
- **enemigo**: `tipo`, `vida`, `vida_max` (el resto de su aspecto sale de `tipos_enemigo`).
- **botin**: `objeto`.

El cliente **interpola** hacia la posición oficial (o salta si está a más de 4 m). Nunca decide posiciones, daño
ni inventario: solo muestra lo que dice el servidor.

## 4. Lo que pide el jugador

| Mensaje | Campos | El servidor comprueba |
|---|---|---|
| `entrada` | `dir` `[x, z]` (longitud ≤ 1, en el mundo), `salto` (bool) | Es su personaje. Máximo 60 por segundo |
| `atacar` | — | Vivo; espera del ataque básico; solo golpea lo que está a su alcance (según el servidor) |
| `habilidad` | `id` | Existe, nivel mínimo, espera, coste y objetivos (ver `mundo.md`) |
| `usar` | `objeto` | Lo tiene; consumible útil o ranura de este mundo |
| `hablar` | `npc` | Está cerca (3,5 m + 0,5) |
| `chat` | `texto` (hasta 200 caracteres) | Límite de mensajes; comandos `/p`, `/g`, `/invitar`, `/aceptar`, `/rechazar`, `/salir`, `/decir`, `/pasaporte`, `/ayuda` |

## 5. Lo que avisa el servidor

| Mensaje | Campos | Para qué |
|---|---|---|
| `efecto` | `id`, `tipo` (`golpe`, `ataque`, `habilidad`, `texto`, `subida`, `estallido`), y según el tipo `cantidad`, `texto`, `color` (`#rrggbb`), `radio`, `pos` | Solo visual |
| `aviso` | `texto` | Mensaje en pantalla |
| `chat` | `canal` (`general`, `grupo`, `privado_de`, `privado_a`, `sistema`, `npc`), `autor`, `texto` | |
| `grupo` | `miembros` `[{nombre, nivel, vida, vida_max}]`, `lider` | Panel del grupo (vacío al salir) |
| `dialogo` | `npc`, `lineas`, `texto` | Ventana de diálogo de un NPC |
| `viajar` | `ip`, `puerto`, `nombre` | Conectarse a otro mundo (portal). El personaje ya está guardado y su sesión pasó al destino |
| `bloque` | `id`, `visible`, `pos`, `duracion` | Un evento mostró, ocultó o movió un bloque |
| `sonido` | `recurso` | Un evento hace sonar un sonido del mundo |

## 6. Archivos: avatares y recursos

Van **en trozos de 32 KB** (en `datos`, en Base64) **con confirmación**: quien envía no deja más de **4 trozos sin
confirmar**. Así los archivos grandes no frenan el juego. Cada archivo se identifica por su **huella SHA-256**
(64 caracteres hexadecimales) y quien lo recibe **comprueba la huella y lo vuelve a revisar** antes de abrirlo
(`mundo.md`, límites de recursos y de glTF). Una transferencia parada 90 s (120 s los recursos) se cancela.

| Mensaje | Dirección | Campos |
|---|---|---|
| `avatar_pedir` | S→C | `huella`: el servidor no lo tiene; el cliente lo sube |
| `avatar_trozo` | C→S y S→C | `huella`, `i` (número de trozo), `tamano` (total), `datos` |
| `avatar_recibido` | S→C y C→S | `huella`, `i` (confirma el trozo `i`) |
| `avatar` | S→C | `jugador` (id de entidad), `huella` (`""` = sin avatar) |
| `avatar_bajar` | C→S | `huella`: solo de avatares que alguien usa en ese mundo |
| `recurso_pedir` | C→S | `huella`: solo de recursos del mundo actual |
| `recurso_trozo` | S→C | `huella`, `i`, `datos` |
| `recurso_recibido` | C→S | `huella`, `i` |

Límites: un avatar ≤ 32 MB (VRM 0.x o 1.0, ver `semilla/core/avatar.gd`); hasta 3 avatares distintos por conexión.

## 7. Lo que no cubre esta versión

- La **edición colaborativa** de mundos (el editor en red) tiene su propio intercambio de operaciones
  (`semilla/editor/operaciones.gd`); se especificará aparte.
- Mensajes binarios (más compactos que JSON + Base64) y compresión: posibles en una versión 2, negociados en
  `bienvenida` / `hola`.
