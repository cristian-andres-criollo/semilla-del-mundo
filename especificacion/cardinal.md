# El Cardinal autónomo (versión 1)

Lo que hace un servidor de mundo (Cardinal) **por sí mismo, sin personal humano**, para que un mundo siga sano
aunque su dueño no esté mirando. Las reglas del juego están en [mundo.md](mundo.md) y la conexión en
[protocolo.md](protocolo.md); esto es lo que el Cardinal añade encima.

**Implementación de referencia:** el Cardinal en Rust (`servidor/cardinal/src/moderacion.rs`, `equilibrio.rs`,
`encargos.rs` y la vigilancia de `juego.rs`) y el Nexus en Rust (copias de seguridad y reparación). El Cardinal de Godot
hace la **moderación automática** (`semilla/cardinal/moderacion.gd`: filtro, faltas y sanciones, `/reportar`, vetos y
órdenes del dueño y `/bloquear`, con los mismos textos; casos compartidos en `casos_moderacion.json`) y la
**vigilancia** (`semilla/cardinal/vigilancia.gd`) y el **equilibrio automático** (`semilla/cardinal/equilibrio.gd`, casos
compartidos en `casos_equilibrio.json`; `--equilibrio-cada=SEGUNDOS`) y los **encargos** (`semilla/cardinal/encargos.gd`,
con las mismas reglas, textos, opciones y `encargos.json`). Los dos servidores hacen lo mismo.

## 1. Moderación automática

### Lenguaje ofensivo

- Todo lo que un jugador **dice** (chat general, `/p`, `/g`, `/decir`) pasa por un filtro de palabras.
- Las palabras se comparan **normalizadas**: minúsculas, sin tildes, con los trucos más comunes deshechos
  (`4`/`@`→a, `3`→e, `1`→i, `0`→o, `5`/`$`→s, `7`→t) y con las letras estiradas recortadas («puuuta») si la palabra
  queda al menos igual de larga. Así «m13rd4» se detecta pero «pera» no se confunde con «perra».
- La palabra se tapa con asteriscos (del mismo largo) para **todos**, y cuenta como una falta de quien la dijo.
- La lista trae palabras por defecto. El dueño añade las suyas en `moderacion.json` de la carpeta del Cardinal:
  `{"palabras": ["..."], "sin_lista_por_defecto": false}` (hasta 2000).

### Faltas y sanciones

Cuentan como falta el lenguaje ofensivo y el **spam** (agotar el anti-spam del chat: 4 mensajes seguidos y uno más
cada 0,8 s; como mucho una falta cada 10 s). Las faltas se olvidan a los **10 minutos**. Con cada una, la sanción sube:

| Falta (en 10 min) | Medida |
|---|---|
| 1.ª y 2.ª | Aviso por el chat de sistema («Aviso del Cardinal (n/5)») |
| 3.ª | **Silencio** de 2 min: puede jugar y usar comandos, pero no hablar |
| 4.ª | Silencio de 10 min |
| 5.ª | **Expulsión** de 30 min: se cierra su conexión y no puede volver a ese mundo hasta que pase |

Las sanciones en curso se guardan (`sanciones.json`) y siguen vigentes aunque el servidor se reinicie.

### Lo que hacen los jugadores

| Comando | Qué hace |
|---|---|
| `/reportar Nombre motivo` | Reporta a alguien. El reporte se guarda con sus **últimas 10 frases** para que el dueño lo revise. Cada persona cuenta una vez cada 10 min; si **3 personas distintas** reportan a la misma en 10 min, queda silenciada 10 min. |
| `/bloquear Nombre` | No recibir sus mensajes (general, privados, grupo) ni sus invitaciones. Se guarda con el personaje (campo `bloqueados`, ver [nexus.md](nexus.md)), así que vale **en todos los mundos**. |
| `/desbloquear Nombre`, `/bloqueados` | Quitar un bloqueo y ver la lista. |

Quien escribe a alguien que lo bloqueó recibe «no acepta tus mensajes» (o «tus invitaciones»).

### Lo que hace el dueño

Desde la app (**Publicar → Moderación**) el dueño ve los reportes (con las últimas frases del reportado), las
sanciones en curso y los vetados de cada mundo que publicó, y decide. Cada decisión es una línea en `ordenes.jsonl`
de la carpeta del Cardinal, que este lee **cada 2 s** (o al arrancar) y borra:

| Orden | Qué hace |
|---|---|
| `{"orden": "vetar", "jugador": "Nombre"}` | **Veto para siempre**: sale del mundo enseguida y no puede volver («El dueño de este mundo te vetó»). Se guarda en `vetados` de `moderacion.json` |
| `{"orden": "quitar_veto", "jugador": "Nombre"}` | Le quita el veto |
| `{"orden": "perdonar", "jugador": "Nombre"}` | Le quita la sanción en curso (silencio o expulsión) y sus faltas |

Cada orden aplicada queda en `registro.jsonl` (`veto`, `quitar_veto`, `perdon`).

## 2. Vigilancia: el segundo núcleo

Una vez por segundo, el Cardinal revisa que el estado del mundo cumpla las reglas y **corrige lo que no**:

- Jugadores: posición o velocidad imposibles (no finitas, o a más de 100 km del centro) → vuelve al punto de
  aparición; vida por encima del máximo; nivel < 1 o experiencia < 0; recursos fuera de rango; cantidades imposibles
  en el inventario (no enteras o < 1 se quitan; más de 99 se recortan); equipo que no está en el inventario.
- Enemigos: perdidos fuera de su zona (cayeron del mundo o están a más de `max(60, 6 × visión)` m de su sitio) →
  vuelven a su sitio; vida por encima del máximo.

- Jugadores **atrapados** (S27) dentro de algo sólido —un bloque que apareció encima, una entidad sólida, cubos—:
  si su pecho (0,9 m sobre los pies) está dentro de un bloque activo o de un cubo en **3 revisiones seguidas**, sale
  por arriba al primer hueco libre (pies, pecho y cabeza libres, hasta 40 m) o, si no hay, vuelve al punto de
  aparición. (Si al lado hay espacio, la física ya lo empuja por el costado más cercano; esto es para cuando no.)
- Las entidades con física que se caen del mundo ya las devuelve o las quita la física ([fisica.md](fisica.md)).

Cada corrección se escribe en la consola («Corrección: …») y en el registro.

**Sospechas de trampa** (S27): el servidor decide todo (los jugadores solo mandan sus teclas), así que una trampa
solo puede ser **pedir cosas imposibles**: usar una entidad lejana o que no existe, romper o poner cubos lejos (más de
6,5 m) o fuera del mundo. El servidor no las hace; si un jugador junta **10 en un minuto**, el Cardinal anota una
sospecha (`{"tipo": "sospecha", "quien", "detalle": "N acciones imposibles en un minuto (la última: …)"}`) como mucho
una vez por minuto, y queda en el informe para que el dueño decida (no sanciona solo: puede ser un cliente con fallas).

## 3. Equilibrio automático

Cada 5 minutos (`--equilibrio-cada`) el Cardinal mira qué pasó con cada tipo de enemigo y lo ajusta. Solo cambia
los enemigos que aparecen después (los que ya están no se tocan):

| Lo que observa (con al menos 5 encuentros) | Lo que hace |
|---|---|
| Derrota a los jugadores más de una vez por cada dos que cae | **Dificultad** −5 % (vida y ataque) |
| Casi nunca derrota a nadie (< 1 de cada 20) y cae en menos de 3 s de combate | Dificultad +5 % |
| Se caza sin parar: más de 60 por hora de juego de cada jugador («farmeo») | **Botín** −10 % (la probabilidad de cada objeto) |
| Se caza con calma (menos de 20 por hora) y el botín estaba rebajado | Botín +5 % |

Siempre dentro de los límites que fija el dueño en `equilibrio.json`:
`{"activo": true, "dificultad": [0.7, 1.3], "botin": [0.5, 1.0]}` (estos son los de por defecto; `"activo": false`
lo apaga). Los multiplicadores se guardan en `equilibrio_estado.json` y siguen al reiniciar.

## 4. Encargos: misiones que crea el Cardinal

Para que los NPC siempre tengan algo que pedir, cada 10 minutos (`--encargos-cada`; `--sin-encargos` lo apaga) el
Cardinal da a cada NPC hasta **2 encargos**:

- **Las reglas las pone el Cardinal**, con lo que ya hay en el mundo: derrotar entre 2 y 8 enemigos de un tipo que
  vive en el mundo, o traer 1 a 3 objetos que sueltan esos enemigos. La recompensa sale de sus datos (la experiencia
  del enemigo y la probabilidad del botín; como mucho 5000 EXP) y, a veces, un consumible del mundo.
- Cada encargo pasa **la misma revisión que las misiones del creador** ([mundo.md](mundo.md)) antes de existir: nunca
  rompe el mundo.
- **El texto lo escribe la IA** (si está activa): el NPC redacta el nombre y la descripción con su personalidad, en
  JSON. La IA nunca decide qué se pide ni cuánto se paga; su texto se revisa (largo, formato) y pasa por el filtro de
  la moderación. Sin IA, o si su texto no sirve, queda el de la plantilla.
- El NPC los ofrece **después de sus propias misiones**: al terminarlas, se despide y propone un encargo.
- Cada jugador hace cada encargo una vez: al entregarlo queda `completada` en su personaje (sin «!» sobre el NPC)
  hasta que el Cardinal lo retira; entonces se borra, también de quien vuelva más tarde. Un encargo que nadie está haciendo se retira a las **2 horas** y llega otro.
- Se guardan en `encargos.json` (con quién los hizo) y siguen al reiniciar. Su id es `encargo_<npc>_<n>`.
- Cada vez que cambian (nuevos, retirados o con texto nuevo de la IA) el servidor avisa a todos con el mensaje
  `misiones` ([protocolo.md](protocolo.md)), así el jugador ve el encargo en su pantalla y el «!» sobre el NPC.

## 5. Auto-mantenimiento

- **Copias de seguridad** de los personajes en el Nexus: al arrancar y cada hora (`--copias-cada`), guardando las 48
  más recientes (`--copias`). Solo se copian los archivos que están bien.
- **Reparación**: si el archivo de un personaje está dañado, el Nexus lo recupera de la copia más reciente que sirva
  al leerlo, guarda el dañado aparte (`.danado`) y lo anota.
- **Fallo interno**: si el Cardinal sufre un error de programación, guarda a todos en el Nexus y sale con error (código
  70) para que quien lo vigila (Docker con `restart: unless-stopped`, systemd…) lo arranque de nuevo, limpio.
- **Apagado ordenado**: con SIGTERM (`docker stop`) o Ctrl+C, el Cardinal guarda a todos y el Nexus termina los pedidos
  en curso antes de salir.

## 6. El registro para el dueño

En la carpeta del Cardinal (`--cardinal=CARPETA`, `./cardinal-datos` si no se indica), una línea JSON por suceso:

| Archivo | Qué guarda |
|---|---|
| `registro.jsonl` | Lo que hizo el Cardinal: `{"tipo": "aviso" \| "silencio" \| "expulsion" \| "correccion" \| "equilibrio" \| "encargo" \| "reto" \| "sospecha", …, "fecha", "mundo"}` |
| `reportes.jsonl` | Los reportes: `{"de", "a", "motivo", "ultimas_frases", "fecha", "mundo"}` |
| `sanciones.json` | Las sanciones en curso: `{"<nombre en minúsculas>": {"tipo", "hasta" (segundos Unix), "motivo"}}` |
| `moderacion.json`, `equilibrio.json` | La configuración que escribe el dueño (palabras propias, `vetados`, límites del equilibrio). |
| `ordenes.jsonl` | Las órdenes del panel de moderación, pendientes de aplicar (ver «Lo que hace el dueño»). |
| `equilibrio_estado.json`, `encargos.json` | Los ajustes de cada enemigo y los encargos en curso. |
| `informe.md` | **El informe del dueño** (S27), para leer de un vistazo: cuántas veces pasó cada cosa desde que arrancó (correcciones, sospechas de trampa, retos, encargos, equilibrio, avisos, silencios, expulsiones, vetos) y las 20 últimas, en palabras («fecha · tipo · quién: detalle»). Se reescribe cada 5 s si hubo algo nuevo, y si no cada minuto. |

## 7. Retos del Cardinal (S27)

Además de los encargos de los NPC (que son de rol), el Cardinal propone **retos para todos los jugadores**, sea cual
sea el género del mundo. Cada 10 minutos (`--retos-cada=MINUTOS`, admite decimales; `--sin-retos` los apaga), si hay
alguien jugando y no hay otro en curso, elige uno de los retos posibles del mundo y lo anuncia a todos
(«Reto del Cardinal: Rompe 10 cubos (5 min)»). Dura 5 minutos.

Los retos posibles salen solo de lo que tiene el mundo, siempre en este orden (los mismos en Godot y en Rust:
`cardinal/retos.gd`, `retos.rs`; casos compartidos en [`casos_retos.json`](casos_retos.json)):

| Si el mundo tiene… | Reto | Cuenta |
|---|---|---|
| `partida` | Consigue 5 puntos | Los puntos que gana el jugador |
| `voxeles` editables | Rompe 10 cubos · Pon 10 cubos | Cada cubo |
| Una entidad puesta cuyo tipo tiene código `usar` | Usa «Nombre» 3 veces | Cada uso que llega a su código |
| … con `vida` | Rompe N «Nombre» (N = las que hay, hasta 3) | Cada una que rompe |
| … con `sensor` | Llega a «Nombre» | Entrar en su sensor |
| Enemigos puestos (de `tipos_enemigo`) | Derrota 3 «Nombre» | Cada uno que derrota |

Se va eligiendo el siguiente de la lista (el 1.º, el 2.º… y vuelve a empezar). `--retos-duran=MINUTOS` cambia cuánto
dura cada uno (para pruebas).

**El premio se equilibra solo**: al terminar un reto, si lo cumplió menos del 20 % de los jugadores que había, el
premio de ese tipo de reto («tipo:objetivo») sube un 25 % para la próxima vez; si lo cumplió más del 80 %, baja un
20 %; siempre entre la mitad y el triple del de siempre (`retos::ajustar`, casos `ajustes` y `premios` de
`casos_retos.json`). Se guarda en `retos_estado.json` y sigue al reiniciar. El anuncio dice el premio («Reto del
Cardinal: Rompe 10 cubos (5 min, premio: 6 puntos)»). Cada jugador ve su avance
(«Reto: 3/10 · Rompe 10 cubos») y, al cumplirlo, gana el **premio** (5 puntos si hay `partida`; si no, 100 de
experiencia) y todos ven «¡Nombre cumplió el reto: …!». Cada jugador lo cumple una vez. Al vencer, todos ven «Se
acabó el reto del Cardinal: …». Todo queda en el registro (`"tipo": "reto"`: nuevo, cumplido, terminó). Los retos no se
guardan: al reiniciar, empieza de nuevo la cuenta.
