# Protocolo de juego de la Semilla (versión 1)

Cómo hablan un **cliente** (el programa del jugador) y un **servidor de mundo** (Cardinal). Cualquiera puede
escribir un servidor o un cliente en cualquier lenguaje, sin Godot.

**Implementaciones:** el motor de referencia (`semilla/red/protocolo.gd`, servidor y cliente) y un cliente mínimo
en Python sin bibliotecas extra (`semilla/pruebas/cliente_protocolo.py`), que las pruebas usan para comprobar que el
protocolo es de verdad abierto.

## 1. Transporte

- **WebSocket sobre TLS** (`wss://host:puerto/semilla`), subprotocolo `semilla.1`. Es un estándar que existe en
  todos los lenguajes y en los navegadores, y trae el cifrado (TLS) incluido. Puerto por defecto: **7777 (TCP)**.
- El cliente verifica el certificado del servidor: el que le dio el dueño del servidor (`--cert-servidor`,
  `confianza.crt`) o uno reconocido por una autoridad. El certificado propio de la Semilla se llama `semilla` (su
  CN); los clientes comprueban ese nombre en lugar del de la dirección.
- `--sin-cifrado` (solo para redes de confianza): `ws://` sin TLS. Servidor y clientes deben coincidir.
- Cada mensaje es **un marco de texto con un objeto JSON** en UTF-8: `{"t": "tipo", ...}`. Tamaño máximo:
  **64 KB**, salvo el mensaje `mundo` (hasta **8 MB**). Un mensaje inválido, desconocido o demasiado grande se
  ignora; tras 20 en un minuto, el servidor cierra la conexión.
- **Latido**: quien no envió nada en 5 s manda `{"t": "ping"}`, y se responde `{"t": "pong"}`. Sin recibir nada en
  15 s, la conexión se da por perdida.
- Números en JSON; posiciones `[x, y, z]` en metros (`y` hacia arriba); giros en radianes sobre `y`; colores
  `"#rrggbb"`; bytes en Base64. Los campos que faltan o no tienen el tipo esperado valen vacío / cero.

## 2. Conexión y entrada

```
cliente                                         servidor
   ── (abre wss://…/semilla, subprotocolo semilla.1) ──▶
   ◀── bienvenida {protocolo: 1, motor, id} ───────────
   ── hola {protocolo: 1, nombre, contrasena} ────────▶   (valida con el Nexus)
   ◀── mundo {datos} ──────────────────────────────────   (el .seed completo + _recursos)
   ◀── aparecer {...} (todas las entidades) ───────────
   ◀── aparecer {id: <el tuyo>, clase: "jugador", ...}    (o aviso {motivo} y cierre)
   ◀── aviso {texto: "¡Bienvenido...!"} ───────────────
   ◀── estado / cambio / efecto / chat ... ────────────   (mientras se juega)
```

| Mensaje | Dirección | Campos |
|---|---|---|
| `bienvenida` | S→C | `protocolo` (1), `motor` ("semilla"), `id`: tu número en este servidor. Tu jugador será la entidad con ese `id`. `cert` (opcional, PEM): el certificado público del mundo, para la confianza al primer uso (abajo) |
| `hola` | C→S | `protocolo`, `nombre` (3-16 `[A-Za-z0-9_]`), `contrasena` (6-64), `pase` (opcional: el del último `viajar`; con él no hace falta la contraseña), `cuenta` (opcional, texto JSON hasta 400: cambiar o recuperar la contraseña, ver [nexus.md](nexus.md)) |
| `mundo` | S→C | `datos`: el mundo (`.seed`, ver `mundo.md`) con `_recursos` = `{nombre: {tipo, extension, huella, tamano}}` |

- El cliente debe enviar `hola` en **10 s**; si no, se cierra la conexión.
- **Confianza al primer uso** (como SSH): si el cliente no conoce el certificado del mundo, se conecta una vez *sin
  verificarlo*, lee `cert` de la `bienvenida`, cierra **sin enviar `hola`** (la contraseña nunca viaja por esa
  conexión), muestra al jugador la huella SHA-256 y, si confía, la recuerda para esa `IP:puerto` y se conecta de
  nuevo verificando solo ese certificado. Si más adelante el certificado no coincide, avisa que cambió.
- Si el `protocolo` no coincide, el servidor envía un `aviso` que lo explica y cierra.
- Si el Nexus rechaza la entrada (contraseña, el personaje ya juega en otro mundo...), el servidor envía un
  `aviso` con el motivo y cierra la conexión.
- El cliente **valida el mundo** (`mundo.md`) antes de construirlo y lo rechaza entero si es inválido.

## 3. Entidades

Todo lo que se mueve o se ve en el mundo es una entidad con un `id` (entero) único en ese servidor.

| Mensaje | Dirección | Campos |
|---|---|---|
| `aparecer` | S→C | `id`, `clase` (`jugador`, `enemigo`, `botin`, `entidad`), `pos`, `giro` y los campos de su clase (abajo) |
| `desaparecer` | S→C | `id` |
| `estado` | S→C | `tic` (reloj del servidor, ms), `e`: lista de `[id, x, y, z, giro]` de las entidades que se movieron (jugadores, enemigos y entidades con `fisica` o `vehiculo`, [fisica.md](fisica.md)). Hasta 30 por segundo |
| `cambio` | S→C | `id` y los campos que cambiaron (solo esos) |

Campos de cada clase en `aparecer` (los marcados con * pueden llegar después en `cambio`):

- **jugador**: `nombre`, `tono` (color, 0-1), `mundo` (id del mundo), `nivel`*, `experiencia`*, `vida`*,
  `vida_max`*, `stats`* (estadística → valor, con el equipo), `recursos`* (recurso → valor actual), `inventario`*
  (objeto → cantidad), `equipo`* (ranura → objeto), `misiones`* (`"mundo/mision"` → `{estado, progreso}`).
- **enemigo**: `tipo` (de `tipos_enemigo` del mundo), `vida`*, `vida_max`*.
- **botin**: `objeto` (del catálogo del mundo).
- **entidad**: `tipo` (de `tipos_entidad` del mundo, ver [entidades.md](entidades.md)), `comps`* (solo los
  componentes que difieren de su tipo; la vida actual va en `comps.vida.actual`, ausente = llena). En `cambio`,
  `comps` lleva solo los **campos** que cambiaron (`{"vida": {"actual": 22}}`) y `null` quita un campo. Su `giro` va
  en **grados** (las demás clases, en radianes). No se mueve: no aparece en `estado`. Al romperse o recogerse,
  `desaparecer`; si reaparece, llega otro `aparecer` con un `id` nuevo.

**Interés por zonas.** Cada cliente conoce solo las entidades a menos de `juego.interes` metros de su jugador (en el
plano; por defecto 80, `0` = todas; una `entidad` con componente `red` usa su propia `distancia`, y con `0` la
conocen todos): le llega `aparecer` cuando entran en ese radio y `desaparecer` cuando se alejan a
más de 1,15 veces el radio. `estado`, `cambio` y los `efecto` de una entidad solo van a quien la conoce. De **otro**
jugador no llegan `experiencia`, `stats`, `recursos`, `inventario`, `equipo` ni `misiones`: solo los recibe su dueño.

Las reglas, el catálogo de objetos, los tipos de enemigo y las misiones **salen del mundo**: no viajan con cada
entidad. El cliente **interpola** hacia la posición oficial (o salta si está a más de 4 m). Nunca decide
posiciones, daño ni inventario: solo muestra lo que dice el servidor.

## 4. Lo que pide el jugador

| Mensaje | Campos | El servidor comprueba |
|---|---|---|
| `entrada` | `dir` `[x, z]` (dirección en el mundo, longitud ≤ 1), `salto` (bool) | Es su personaje; se limita la longitud. El cliente la envía al cambiar y, si no, cada 250 ms |
| `atacar` | — | Vivo; espera del ataque básico; solo golpea lo que está a su alcance (según el servidor) Con predicción, `visto` (opcional): el `tic` del último `estado` recibido, para compensar el retraso ([prediccion.md](prediccion.md)) |
| `habilidad` | `id` | Existe, nivel mínimo, espera, coste y objetivos (ver `mundo.md`) |
| `usar` | `objeto` | Lo tiene; consumible útil, o lo equipa en la ranura de su tipo |
| `hablar` | `npc` | Está cerca (3,5 m + 0,5) |
| `usar_entidad` | `id` (id de red de la entidad) | Vivo; la entidad existe, su tipo tiene código `usar` y está a menos de 4 m de su borde (S18) |
| `tecla` | `tecla` (1 a 4) | Vivo; una cada 100 ms; ejecuta el código `tecla` de las 20 entidades más cercanas a menos de 10 m (S18) |
| `chat` | `texto` (hasta 200 caracteres) | Límite de mensajes; comandos `/p`, `/g`, `/invitar`, `/aceptar`, `/rechazar`, `/salir`, `/decir`, `/pasaporte`, `/ayuda` |

## 5. Lo que avisa el servidor

| Mensaje | Campos | Para qué |
|---|---|---|
| `efecto` | `tipo` y, según el tipo: `golpe` (`id`, `cantidad`), `ataque` (`id`), `habilidad` (`id`, `texto`, `color`, `radio`), `texto` (`id`, `texto`, `color`), `subida` (`id`, `cantidad` = nuevo nivel), `estallido` (`pos`, `color`: un enemigo derrotado) | Solo visual |
| `aviso` | `texto` | Mensaje en pantalla |
| `chat` | `canal` (`general`, `grupo`, `privado_de`, `privado_a`, `sistema`, `npc`), `autor`, `texto` | |
| `grupo` | `miembros` (nombres), `lider` | Panel del grupo (vacío al salir) |
| `dialogo` | `npc` (su nombre), `lineas`, `texto` (estado de la misión) | Ventana de diálogo de un NPC |
| `viajar` | `ip`, `puerto`, `nombre`, `pase`, `cert` | Conectarse a otro mundo (portal). El personaje ya está guardado y su sesión pasó al destino. `pase` (opcional): se manda en el `hola` del destino en lugar de la contraseña (una vez, 60 s). `cert` (opcional, PEM): el certificado del mundo de destino cuando es de otra Semilla ([federacion.md](federacion.md)); el cliente confía en él para ese viaje |
| `bloque` | `id`, `visible`, `pos`, `duracion` | Un evento mostró, ocultó o movió un bloque |
| `misiones` | `misiones` (todas las del mundo, como en `mundo.md`), `ofrece` (`{npc: [ids]}`) | Cambiaron las misiones del mundo: el Cardinal creó o retiró encargos, o la IA les cambió el texto ([cardinal.md](cardinal.md)). El cliente las cambia en su copia del mundo (seguimiento en pantalla y «!» sobre los NPC). Quien entra después las recibe en el `mundo` (Rust) o en este mensaje justo después (Godot) |
| `sonido` | `recurso` | Un evento hace sonar un sonido del mundo |
| `partida` | `estado` (`jugando`/`fin`), `ronda`, `queda` (s; `-1` sin tiempo), `jugadores`, `equipos` (`{id: puntos}`), `tabla` (`[[nombre, equipo, puntos]]`, hasta 20), `ganador`, `variables` | Cómo va la partida ([partida.md](partida.md)). Llega al entrar y cuando algo cambia; el cliente descuenta el reloj y arma el HUD con el `hud` del mundo |
| `anuncio` | `texto` | Letrero grande en el centro de la pantalla (fin de ronda, acción `anunciar`) |
| `yo` | `n`, `pos`, `vel` | Solo al dueño, 30 por segundo, en mundos con `juego.prediccion`: la última entrada aplicada y dónde está de verdad ([prediccion.md](prediccion.md)) |
| `voxel` | `pos` (`[x, y, z]`, índices de cubo), `m` | Alguien rompió (`m` = 0) o puso un cubo ([voxeles.md](voxeles.md)) |
| `voxeles` | `cambios` (`[[x, y, z, m], …]`, hasta 5000 por mensaje) | Al entrar: los cubos que cambiaron desde la generación |

## 6. Archivos: avatares y recursos

Van **en trozos de 32 KB** (en `datos`, en Base64) **con confirmación**: quien envía no deja más de **4 trozos sin
confirmar**. Así los archivos grandes no frenan el juego. Cada archivo se identifica por su **huella SHA-256**
(64 caracteres hexadecimales) y quien lo recibe **comprueba la huella y lo vuelve a revisar** antes de abrirlo
(`mundo.md`, límites de recursos y de glTF). Una transferencia parada 90 s (120 s los recursos) se cancela.

| Mensaje | Dirección | Campos |
|---|---|---|
| `avatar_ofrecer` | C→S | `huella` (`""` = sin avatar), `tamano`: el avatar de este jugador |
| `avatar_pedir` | S→C | `huella`: el servidor no lo tiene; el cliente lo sube |
| `avatar_trozo` | C→S | `huella`, `i` (número de trozo), `datos` |
| `avatar_trozo` | S→C | `huella`, `i`, `tamano` (total), `datos` |
| `avatar_recibido` | S→C y C→S | `huella`, `i` (confirma el trozo `i`) |
| `avatares` | S→C | `mapa`: `{id de jugador: huella}` de todos (al entrar) |
| `avatar` | S→C | `jugador` (id), `huella` (`""` = sin avatar) |
| `avatar_bajar` | C→S | `huella`: solo de avatares que alguien usa en ese mundo |
| `recurso_pedir` | C→S | `huella`: solo de recursos del mundo actual |
| `recurso_trozo` | S→C | `huella`, `i`, `datos` |
| `recurso_recibido` | C→S | `huella`, `i` |

Límites: un avatar ≤ 32 MB (VRM 0.x o 1.0, ver `semilla/core/avatar.gd`); hasta 3 avatares distintos por conexión.

## 7. Ejemplo

```json
{"t":"bienvenida","protocolo":1,"motor":"semilla","id":2}
{"t":"hola","protocolo":1,"nombre":"Kirito","contrasena":"secreto1","cuenta":""}
{"t":"aparecer","id":2,"clase":"jugador","pos":[0,1,0],"giro":0,"nombre":"Kirito","tono":0.42,"mundo":"valle","nivel":7,"vida":160,"vida_max":160, "...": "..."}
{"t":"entrada","dir":[1,0],"salto":false}
{"t":"estado","tic":81234,"e":[[2,0.1,1,0,1.571],[1000,3,1,2,0]]}
{"t":"atacar"}
{"t":"efecto","tipo":"golpe","id":1000,"cantidad":12}
{"t":"cambio","id":1000,"vida":18}
```

## 8. Lo que no cubre esta versión

- La **edición colaborativa** de mundos (el editor en red) usa el mismo transporte con sus propios mensajes y el
  subprotocolo `semilla-editor.1`: está en [editor.md](editor.md).
- Mensajes binarios (más compactos que JSON + Base64) y compresión: posibles en una versión 2, negociados en
  `bienvenida` / `hola`.
