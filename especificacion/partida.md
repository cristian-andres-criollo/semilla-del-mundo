# La partida: equipos, rondas y pantalla del juego (S19)

Con las entidades (S16-S18) el creador inventa las cosas de su juego. Con la **partida** decide las reglas de una
partida: si hay **equipos**, si se juega por **rondas** con tiempo y un objetivo de puntos, y qué ve cada jugador
en su **pantalla** (HUD): sus puntos, el tiempo, el marcador, las variables del mundo. Junto con el código (nuevas
acciones `sumar_puntos`, `poner_equipo`, `terminar_ronda`, `anunciar` y los eventos `ronda_empieza` y
`ronda_termina`) alcanza para juegos de recoger, de captura, de carreras con vueltas o de equipos contra equipos.

Lo mismo en los dos servidores (Godot y Rust), con los casos compartidos de
[`casos_partida.json`](casos_partida.json) (la revisión del `.seed`, el reparto de equipos y quién gana).

## En el `.seed`

```json
"partida": {
  "equipos": [
    {"id": "rojo", "nombre": "Rojos", "color": "#e5484d"},
    {"id": "azul", "nombre": "Azules", "color": "#3e63dd"}
  ],
  "rondas": {"duracion": 180, "puntos_para_ganar": 10, "espera": 8, "reiniciar": true},
  "hud": [
    {"texto": "Ronda {ronda} · {tiempo}", "lugar": "arriba", "tamano": "grande"},
    {"texto": "Tus puntos: {puntos}", "lugar": "arriba_izquierda"},
    {"texto": "Monedas en el mapa: {mundo.monedas}", "lugar": "abajo_izquierda"},
    {"marcador": true, "lugar": "arriba_derecha"}
  ]
}
```

Todo es opcional: un mundo sin `partida` funciona como siempre.

| Campo | Qué es |
|---|---|
| `equipos` | De 2 a 8 equipos: `id` (letras minúsculas, números o `_`, hasta 24), `nombre` (hasta 30 letras) y `color` (`"#rrggbb"`, opcional). Cada jugador que entra va al equipo **con menos jugadores** (si empatan, al primero de la lista) |
| `rondas.duracion` | Segundos de cada ronda, de 10 a 3600; `0` = sin tiempo (termina solo por puntos o con `terminar_ronda`) |
| `rondas.puntos_para_ganar` | Al llegar (el equipo, o el jugador si no hay equipos) la ronda termina; `0` = sin objetivo |
| `rondas.espera` | Segundos entre rondas mostrando quién ganó, de 1 a 120 (por defecto 8) |
| `rondas.reiniciar` | Si al empezar cada ronda los puntos vuelven a 0 y los jugadores al punto de aparición (por defecto sí) |
| `hud` | Hasta 12 elementos de la pantalla: un `texto` (hasta 80 letras, con `{…}`, abajo) o el `marcador` (`"marcador": true`, la tabla de puntos); `lugar` (`arriba_izquierda`, `arriba`, `arriba_derecha`, `abajo_izquierda`, `abajo`, `abajo_derecha`; por defecto `arriba_izquierda`) y `tamano` (`chico`, `normal`, `grande`; por defecto `normal`) |

Sin `rondas` la partida es **una sola ronda sin fin**: los puntos se acumulan mientras el jugador está en el mundo.
Los puntos **no se guardan** en el personaje (son de la partida): al salir se pierden.

### Lo que se puede poner en un texto del HUD

| Marca | Se ve |
|---|---|
| `{puntos}` | Los puntos del jugador que mira la pantalla |
| `{equipo}` | El nombre de su equipo (vacío si no hay equipos) |
| `{puntos_equipo}` | Los puntos de su equipo (0 si no hay equipos) |
| `{equipo.ID}` | Los puntos del equipo `ID` |
| `{ronda}` | El número de ronda (empieza en 1) |
| `{tiempo}` | Lo que queda de la ronda, `m:ss` (`—` si no hay tiempo) |
| `{jugadores}` | Cuántos jugadores hay en el mundo |
| `{mundo.V}` | La variable del mundo `V` (declarada en `variables`) |

## En el código (Código Semilla y acciones de los eventos)

| Código | Acción en JSON | Qué hace |
|---|---|---|
| `sumar_puntos(FÓRMULA)` | `{"sumar_puntos": "fórmula"}` | Suma (o resta, si es negativo) al jugador y a su equipo. Necesita un jugador |
| `poner_equipo("id")` | `{"poner_equipo": "id"}` | Cambia al jugador de equipo. Necesita un jugador y que el equipo exista |
| `terminar_ronda()` | `{"terminar_ronda": true}` | Termina la ronda ya (gana quien va primero). Necesita `rondas` |
| `anunciar("texto")`, `anunciar("texto", "todos")` | `{"anunciar": "texto", "a": "todos"}` | Un letrero grande en el centro de la pantalla (3 s). Los `{…}` de `mensaje` valen igual |

Variables nuevas en las fórmulas: `puntos` y `puntos_equipo` (del jugador del evento; solo en eventos con
jugador) y `ronda` y `tiempo_ronda` (segundos que quedan; `-1` si no hay tiempo) en cualquiera.

Eventos nuevos (`cuando`): `ronda_empieza` y `ronda_termina` (sin jugador). En `ronda_termina` vale la variable
`ganador_equipo` (1 a 8, la posición del equipo ganador en `equipos`; 0 = empate o sin equipos).

**Quién gana** una ronda: el equipo con más puntos (si hay equipos) o el jugador con más puntos; si hay empate en
el primer lugar, nadie (empate). En **jugador contra jugador** (`juego.modo` `jcj`), los de un mismo equipo no se
hacen daño.

## Errores (los mismos en Godot y Rust)

| Problema | Mensaje |
|---|---|
| `partida` no es un objeto | `'partida' debe ser un objeto { }` |
| Clave desconocida | `'partida' no tiene 'X' (hay: equipos, hud, rondas)` |
| `equipos` no es lista o tiene menos de 2 o más de 8 | `'partida.equipos' debe ser una lista de 2 a 8 equipos` |
| Equipo mal escrito | `el equipo N necesita 'id' (letras minúsculas, números o _, hasta 24) y 'nombre' (hasta 30 letras)` |
| `color` mal | `el color del equipo 'I' debe ser "#rrggbb"` |
| Id repetido | `hay dos equipos con el id 'I'` |
| `rondas` no es objeto | `'partida.rondas' debe ser un objeto { }` |
| `duracion` mal | `'rondas.duracion' debe ser 0 (sin tiempo) o de 10 a 3600 segundos` |
| `puntos_para_ganar` mal | `'rondas.puntos_para_ganar' debe estar entre 0 y 100000` |
| `espera` mal | `'rondas.espera' debe estar entre 1 y 120 segundos` |
| `reiniciar` mal | `'rondas.reiniciar' debe ser true o false` |
| `hud` no es lista o más de 12 | `'partida.hud' debe ser una lista de hasta 12 elementos` |
| Elemento sin texto ni marcador | `el elemento N del hud necesita 'texto' (hasta 80 letras) o "marcador": true` |
| `lugar` mal | `el 'lugar' del elemento N del hud debe ser uno de: arriba_izquierda, arriba, arriba_derecha, abajo_izquierda, abajo, abajo_derecha` |
| `tamano` mal | `el 'tamano' del elemento N del hud debe ser chico, normal o grande` |
| Marca desconocida en un texto | `el texto del elemento N del hud usa '{M}', que no existe` |
| `{equipo.I}` de un equipo que no existe | `el texto del elemento N del hud usa el equipo 'I', que no está en 'equipos'` |
| `{mundo.V}` sin declarar | `el texto del elemento N del hud usa la variable 'V', que no está en 'variables'` |

Los elementos (`N`) cuentan desde 0. Las acciones nuevas en los eventos se revisan con el resto
([codigo.md](codigo.md)): `poner_equipo` de un equipo que no existe, `terminar_ronda` sin `rondas`, o una acción
de jugador en un evento sin jugador, dan su error.

## En la red ([protocolo.md](protocolo.md))

| Mensaje | Dirección | Campos |
|---|---|---|
| `partida` | S→C | `estado` (`jugando` o `fin`), `ronda`, `queda` (segundos que quedan al enviarlo; `-1` sin tiempo; en `fin`, los que faltan para la ronda siguiente), `jugadores` (cuántos hay en el mundo), `equipos` (`{id: puntos}`), `tabla` (`[[nombre, equipo, puntos], …]`, de más a menos puntos, hasta 20), `ganador` (`""`, un id de equipo, un nombre de jugador o `"empate"`, solo en `fin`), `variables` (solo las `mundo.V` que usa el HUD) |
| `anuncio` | S→C | `texto`: el letrero grande |

El servidor manda `partida` a todos cuando algo cambia (puntos, equipos, quién entra o sale, estado de la ronda,
una variable que muestra el HUD) y a cada jugador al entrar; el reloj lo descuenta el cliente. El cliente arma el
HUD con el `hud` del mundo que ya tiene.

## Lo que pasa en cada servidor

- Al terminar una ronda el servidor anuncia a todos «¡Gana el equipo N!», «¡Gana NOMBRE!» o «¡Empate!», y al
  empezar la siguiente, «Ronda N»; con `reiniciar`, todos vuelven al punto de aparición.
- La primera ronda empieza al arrancar el mundo (`ronda_empieza` se dispara justo después de `inicio`).
- En el fin de ronda no se suman puntos.
- Godot: `cardinal/partida.gd` (estado) y `cardinal/cardinal.gd`; cliente: `cliente/hud_partida.gd`.
  Rust: `partida.rs` (`Estado`) y `juego.rs`.
- Pruebas: `semilla/pruebas/prueba_partida.gd`, `cargo test partida` y la prueba de red
  `semilla/pruebas/prueba_partida_red.sh` (mundo `pruebas/arena_partida.seed`), que corre contra los dos servidores.
