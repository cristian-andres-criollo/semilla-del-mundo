# Protocolo de edición colaborativa de la Semilla (versión 1)

Cómo varios **creadores** editan el mismo mundo en vivo. Uno es el **anfitrión**: tiene el mundo, revisa cada
cambio y lo reparte; los demás son **invitados**. Cualquiera puede escribir un anfitrión o un invitado en cualquier
lenguaje, sin Godot.

**Implementación de referencia:** `semilla/editor/colaboracion.gd` (anfitrión e invitado) sobre
`semilla/red/protocolo.gd` (perfil `"editor"`), con las operaciones de `semilla/editor/operaciones.gd`.

## 1. Transporte

Es el mismo que el del juego ([protocolo.md](protocolo.md), sección 1), con estas diferencias:

- **WebSocket sobre TLS** en `wss://host:puerto/semilla-editor`, subprotocolo **`semilla-editor.1`** (el juego usa
  `semilla.1`: un cliente del juego nunca entra en una sesión de edición, ni al revés). Puerto por defecto: el que
  elija el anfitrión (7777 si no elige otro).
- Los mismos certificados, la misma verificación (CN `semilla`), el mismo `--sin-cifrado`, el mismo latido
  (`ping` / `pong`), los mismos límites (64 KB por mensaje del invitado; hasta 8 MB el mensaje `sesion`) y el mismo
  cierre tras 20 mensajes inválidos en un minuto.
- Las claves de los objetos JSON se envían **en su orden** (sin ordenarlas): así todos guardan el mundo con el mismo
  texto y la misma huella.

## 2. Entrar en la sesión

```
invitado                                        anfitrión
   ── (abre wss://…/semilla-editor, subprotocolo semilla-editor.1) ──▶
   ◀── bienvenida {protocolo: 1, motor, id} ───────────
   ── hola {protocolo: 1, nombre, clave} ─────────────▶   (revisa nombre, clave y cupo)
   ◀── sesion {mundo, id_mundo, creadores, n} ─────────   (o rechazo {motivo} y cierre)
   ◀── creadores {lista, aviso} (a los demás) ─────────
```

- `nombre`: de 3 a 16 letras, números o `_`, distinto (sin mayúsculas) de los que ya están.
- `clave`: la clave de la sesión, si el anfitrión puso una.
- Como mucho **8 creadores** (con el anfitrión). Quien no se presenta en **10 s** queda fuera.
- El anfitrión siempre tiene el id **1**; cada invitado, el `id` de su `bienvenida`.

## 3. Mensajes

### Anfitrión → invitado

| Mensaje | Campos | Qué es |
|---|---|---|
| `sesion` | `mundo` (objeto), `id_mundo`, `creadores`, `n` | El mundo completo, tal como está ahora (formato [mundo.md](mundo.md)), con un `_id` en cada bloque, enemigo y portal. `n` es el número del último cambio. También responde a `pedir_sesion`. |
| `rechazo` | `motivo` | No se pudo entrar (nombre, clave o cupo). Después se cierra la conexión. |
| `operacion` | `op`, `autor`, `n` | Un cambio aceptado, en orden: `n` es el anterior + 1. |
| `rechazada` | `motivo` | El anfitrión no aceptó un cambio de este invitado. |
| `creadores` | `lista`, `aviso` | Quién está en la sesión, tras una entrada o una salida. |
| `cursor` | `id`, `pos` | Dónde está el cursor de otro creador (como mucho 10 por segundo). |
| `guardado` | `id_mundo`, `huella` | El anfitrión guardó el mundo; `huella` es el MD5 del texto guardado. |

`creadores` es un objeto `{"<id>": {"nombre": "...", "color": "#rrggbb"}}`.

### Invitado → anfitrión

| Mensaje | Campos | Qué es |
|---|---|---|
| `hola` | `protocolo`, `nombre`, `clave` | Presentarse (solo una vez, lo primero). |
| `operacion` | `op` | Pedir un cambio. |
| `deshacer` | — | Deshacer el último cambio propio (cada uno deshace solo lo suyo). |
| `rehacer` | — | Rehacer lo último que deshizo este creador (un cambio nuevo suyo lo olvida). |
| `pedir_sesion` | — | Volver a recibir el mundo completo (si la copia propia no cuadra). |
| `cursor` | `pos` | Dónde está mi cursor. |

Anti-spam: cada invitado tiene una ráfaga de **40** pedidos (`operacion`, `deshacer`, `pedir_sesion`) que se
recupera a **20 por segundo**; si se pasa, recibe `rechazada`.

## 4. Operaciones

Un cambio es un objeto pequeño con el campo `op`. El anfitrión **revisa** cada uno (tipos, límites, textos; lo que
no conoce lo descarta), lo aplica y comprueba que el mundo siga siendo válido ([mundo.md](mundo.md)); si no, lo
deshace y responde `rechazada`.

| `op` | Campos | Qué hace |
|---|---|---|
| `agregar` | `lista` (`bloques`, `enemigos`, `portales` o `modelos`), `elemento` | Añade un modelo (`recurso`, `pos`, y opcionales `giro`, `escala`, `solido`), un bloque (`pos`, `tam`, `color`, `giro`, y opcionales `id`, `textura`, `escala_textura`), un enemigo (`tipo`, `pos`) o un portal (`pos`, `destino`, `nombre`, y opcionales `color`, `radio`). El anfitrión le pone su `_id`. |
| `cambiar` | `lista`, `id`, `elemento` | Reemplaza el elemento con ese `_id` por `elemento` (se revisa igual que en `agregar`; conserva su `_id`). Lo usan el Inspector y el arrastre. Si un enemigo pasa a un tipo del catálogo que el mundo no tiene, el anfitrión añade su definición. |
| `borrar` | `lista`, `id` | Quita el elemento con ese `_id`. |
| `alturas` | `cambios` (de 1 a 3000 pares `[índice, altura]`) | Cambia puntos del terreno (un trazo del pincel); la altura entre -100 y 200. |
| `lote` | `ops` (lista de 1 a 300 operaciones, sin otro `lote` dentro) | Varios cambios juntos (mover, duplicar o pegar varias cosas): se aplican todos o ninguno, y se deshacen y rehacen de una vez. |
| `aparicion` | `centro` | Mueve el punto de aparición. |
| `cielo` | `clave` (`arriba`, `horizonte` o `suelo`), `color` | Cambia un color del cielo. |
| `nombre` | `texto` | Cambia el nombre del mundo. |
| `seccion` | `clave`, `valor` | Reemplaza una sección entera del juego: `npcs`, `misiones`, `objetos`, `tipos_enemigo`, `reglas`, `eventos`, `zonas`, `variables` `recursos` o `terreno` (`null` la quita). Se revisa con las reglas de [mundo.md](mundo.md). Los archivos de `recursos` no viajan por la sesión: quedan en la PC del anfitrión. |

- Coordenadas entre −2000 y 2000; tamaños entre 0,05 y 500; textos de hasta 60 caracteres.
- Un enemigo puede ser de un tipo del mundo o del catálogo del editor; si es nuevo, la `operacion` que reparte el
  anfitrión lleva también su `definicion`.
- Las operaciones que reparte el anfitrión ya están completas (con `_id`, `indice`…): el invitado las **aplica tal
  cual**, sin revisarlas otra vez.

## 5. Todos ven lo mismo

- Los invitados **nunca** cambian su copia por su cuenta: solo aplican las `operacion` del anfitrión, en orden.
- Si a un invitado le llega un `n` que no es el siguiente, o una operación no encaja en su copia, pide
  `pedir_sesion` y sigue con el mundo que le llega.
- Al recibir `guardado`, cada invitado calcula la huella de su copia (el MD5 del texto que se guardaría: JSON con
  tabuladores, en el orden de las claves, sin los `_id` y con los números enteros sin decimales) y la compara; si
  difiere, pide `pedir_sesion`.
- Si el anfitrión cierra la sesión, los invitados se quedan con su copia local del mundo.
