# El Cardinal autónomo (versión 1)

Lo que hace un servidor de mundo (Cardinal) **por sí mismo, sin personal humano**, para que un mundo siga sano
aunque su dueño no esté mirando. Las reglas del juego están en [mundo.md](mundo.md) y la conexión en
[protocolo.md](protocolo.md); esto es lo que el Cardinal añade encima.

**Implementación de referencia:** el Cardinal en Rust (`servidor/cardinal/src/moderacion.rs` y la vigilancia de
`juego.rs`) y el Nexus en Rust (copias de seguridad y reparación). El Cardinal de Godot todavía no lo hace.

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

## 2. Vigilancia: el segundo núcleo

Una vez por segundo, el Cardinal revisa que el estado del mundo cumpla las reglas y **corrige lo que no**:

- Jugadores: posición o velocidad imposibles (no finitas, o a más de 100 km del centro) → vuelve al punto de
  aparición; vida por encima del máximo; nivel < 1 o experiencia < 0; recursos fuera de rango; cantidades imposibles
  en el inventario (no enteras o < 1 se quitan; más de 99 se recortan); equipo que no está en el inventario.
- Enemigos: perdidos fuera de su zona (cayeron del mundo o están a más de `max(60, 6 × visión)` m de su sitio) →
  vuelven a su sitio; vida por encima del máximo.

Cada corrección se escribe en la consola («Corrección: …») y en el registro.

## 3. Auto-mantenimiento

- **Copias de seguridad** de los personajes en el Nexus: al arrancar y cada hora (`--copias-cada`), guardando las 48
  más recientes (`--copias`). Solo se copian los archivos que están bien.
- **Reparación**: si el archivo de un personaje está dañado, el Nexus lo recupera de la copia más reciente que sirva
  al leerlo, guarda el dañado aparte (`.danado`) y lo anota.
- **Fallo interno**: si el Cardinal sufre un error de programación, guarda a todos en el Nexus y sale con error (código
  70) para que quien lo vigila (Docker con `restart: unless-stopped`, systemd…) lo arranque de nuevo, limpio.
- **Apagado ordenado**: con SIGTERM (`docker stop`) o Ctrl+C, el Cardinal guarda a todos y el Nexus termina los pedidos
  en curso antes de salir.

## 4. El registro para el dueño

En la carpeta del Cardinal (`--cardinal=CARPETA`, `./cardinal` si no se indica), una línea JSON por suceso:

| Archivo | Qué guarda |
|---|---|
| `registro.jsonl` | Lo que hizo el Cardinal: `{"tipo": "aviso" \| "silencio" \| "expulsion" \| "correccion", "jugador"/"quien", "motivo"/"detalle", "segundos", "fecha", "mundo"}` |
| `reportes.jsonl` | Los reportes: `{"de", "a", "motivo", "ultimas_frases", "fecha", "mundo"}` |
| `sanciones.json` | Las sanciones en curso: `{"<nombre en minúsculas>": {"tipo", "hasta" (segundos Unix), "motivo"}}` |
| `moderacion.json` | La configuración que escribe el dueño (palabras propias). |
