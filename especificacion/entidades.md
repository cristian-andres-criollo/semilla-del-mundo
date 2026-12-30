# Entidades por componentes (S16, red general en S17)

Hasta ahora el motor traía fijas cuatro clases de cosas: jugador, enemigo, NPC y botín. Con las **entidades** el
creador inventa las suyas: un cofre que se rompe y suelta oro, una moneda que se recoge, un árbol que da madera, un
cartel, un cristal que gira. Cada tipo se arma con **componentes** (piezas con un comportamiento conocido) y luego se
ponen tantas como se quiera en el mundo. Es el primer paso para que la Semilla sirva para juegos de cualquier
género ([hoja-de-ruta.md](hoja-de-ruta.md), fase A).

Lo mismo en los dos servidores (Godot y Rust): la validación da **los mismos errores, letra por letra**, con los
casos compartidos de [`casos_entidades.json`](casos_entidades.json).

## En el `.seed`

```json
"tipos_entidad": {
  "cofre": {
    "nombre": "Cofre viejo",
    "componentes": {
      "modelo": {"forma": "caja", "tamano": [1, 0.8, 0.7], "color": "#8a5a2b"},
      "colision": {"solida": true},
      "vida": {"max": 30, "soltar": [{"objeto": "pocion", "probabilidad": 1}], "reaparecer": 60},
      "etiqueta": {"texto": "Cofre viejo"}
    }
  },
  "moneda": {
    "componentes": {
      "modelo": {"forma": "cilindro", "tamano": [0.5, 0.08, 0.5], "color": "#ffd23f", "brillo": true},
      "movimiento": {"tipo": "girar", "velocidad": 2},
      "recogible": {"objeto": "moneda_oro", "reaparecer": 30}
    }
  }
},
"entidades": [
  {"tipo": "cofre", "pos": [4, 0, -3], "giro": 90},
  {"tipo": "moneda", "pos": [0, 0.5, -6]}
]
```

- El **id** de un tipo: letras minúsculas, números o `_`, hasta 32. Hasta **200 tipos** y **2000 entidades**.
- `entidades[]`: `tipo` (obligatorio), `pos` `[x, y, z]` (obligatorio; los pies del modelo), `giro` en grados sobre
  `y` (opcional).
- Una entidad sin componentes es válida (un punto invisible, útil más adelante para el código).
- `id` (opcional, desde S17): un nombre único para la entidad (letras minúsculas, números o `_`, hasta 32), para
  que los eventos la encuentren (`cambiar_entidad`).
- `componentes` (opcional, desde S17): **componentes propios** de esa entidad, que se combinan campo por campo con
  los de su tipo (un campo propio gana; un componente que el tipo no tiene se agrega; `null` quita un campo). La
  combinación se revisa con las mismas reglas que un tipo, nombrada `tipo (entidad N)` en los errores.

```json
{"tipo": "cofre", "pos": [4, 0, -3], "id": "cofre_dorado",
 "componentes": {"etiqueta": {"texto": "Cofre de oro"}, "modelo": {"color": "#ffd23f"}}}
```

## Componentes

| Componente | Campos | Qué hace |
|---|---|---|
| `modelo` | `forma`: `caja`, `esfera` o `cilindro`; `tamano` `[x, y, z]` (0.05 a 20, por defecto `[1, 1, 1]`); `color` (`"#rrggbb"`); `brillo` (sí/no); o bien `recurso`: un modelo del mundo (`recursos`, tipo `modelo`) con `escala` (0.05 a 20) | Cómo se ve. Con `recurso` no hace falta `forma` |
| `colision` | `solida` (sí/no, por defecto sí) | Los jugadores y enemigos chocan con ella (una caja del `tamano` del modelo). Necesita `modelo` |
| `vida` | `max` (1 a 100000); `reaparecer` (segundos, -1 = nunca, por defecto -1); `soltar` `[{objeto, probabilidad}]`; `experiencia` (0 a 100000) | Se puede golpear con el ataque básico y las habilidades. A 0 desaparece, suelta lo suyo, da la experiencia a quien la rompió y, si `reaparecer` ≥ 0, vuelve con la vida llena |
| `recogible` | `objeto` (del catálogo); `cantidad` (1 a 99); `reaparecer` (como en `vida`) | Al tocarla, el jugador recibe el objeto y la entidad desaparece. Dispara el evento `recoger` como el botín |
| `movimiento` | `tipo`: `girar` o `flotar`; `velocidad` (0 a 20, por defecto 1) | Solo visual (no cambia dónde choca) |
| `fisica` | `tipo` (`rigido` o `proyectil`), `gravedad`, `rebote`, `friccion`, `velocidad`, `vida_s`, `empujable` | Se mueve con física: cae, choca, rebota, lo empujan y se lanza ([fisica.md](fisica.md)) |
| `sensor` | `radio` (0,5 a 50) | Su código `entrar` y `salir` corre cuando un jugador entra o sale de ese radio ([fisica.md](fisica.md)) |
| `vehiculo` | `velocidad` (1 a 40), `altura` (0 a 5) | Un jugador se sube con E y lo maneja con sus teclas ([fisica.md](fisica.md)) |
| `etiqueta` | `texto` (hasta 60 letras); `color` | Un letrero flotando encima |
| `red` | `distancia` (0 a 1000 metros) | Desde qué distancia la ven los jugadores, en vez de `juego.interes` del mundo. `0` = la ven todos, estén donde estén (un faro, una meta). Sin este componente, la del mundo |

Además de `componentes`, un tipo puede llevar `codigo`: Código Semilla que reacciona a lo que le pasa a cada
entidad de ese tipo (`usar`, `tocar`, `danio`, `tecla` y `cada`). Puede leer su entidad (`entidad.x`, `entidad.vida`…),
recordar números (`memoria.N`) y cambiar, crear o borrar entidades. Se explica en
[codigo.md](codigo.md#código-por-entidad-s18).

Más componentes llegan en los sprints siguientes (cuerpos con física en S21).

## Errores (los mismos en Godot y Rust)

Se revisan los tipos en orden alfabético y, dentro de cada uno, los componentes en orden alfabético. El primer
problema es el que se informa:

| Problema | Mensaje |
|---|---|
| `tipos_entidad` no es un objeto | `'tipos_entidad' debe ser un objeto { }` |
| Más de 200 tipos | `demasiados tipos de entidad (N, máximo 200)` |
| Id mal escrito | `el tipo de entidad 'X' necesita un id de letras minúsculas, números o _ (hasta 32)` |
| Sin `componentes` objeto | `el tipo de entidad 'X' debe tener 'componentes' { }` |
| Componente desconocido | `el tipo de entidad 'X' usa el componente 'C', que no existe (hay: colision, etiqueta, fisica, modelo, movimiento, recogible, red, sensor, vehiculo, vida)` |
| Un componente que no es objeto | `el componente 'C' de 'X' debe ser un objeto { }` |
| `modelo` sin forma válida ni recurso | `el modelo de 'X' necesita 'forma': caja, esfera o cilindro (o un 'recurso')` |
| `modelo.recurso` que no es un modelo | `el modelo de 'X' usa el recurso 'R', que no es un modelo del mundo` |
| `modelo.tamano` mal | `el 'tamano' del modelo de 'X' debe ser [x, y, z] entre 0.05 y 20` |
| `modelo.escala` mal | `la 'escala' del modelo de 'X' debe estar entre 0.05 y 20` |
| `colision` sin `modelo` | `la colisión de 'X' necesita un 'modelo' (usa su tamaño)` |
| `vida.max` mal | `la 'vida' de 'X' necesita 'max' entre 1 y 100000` |
| `reaparecer` mal (`vida` o `recogible`) | `'reaparecer' de 'X' debe ser -1 (nunca) o de 0 a 3600 segundos` |
| `soltar` mal | `'soltar' de 'X' debe ser una lista de {objeto, probabilidad}` |
| Objeto que no existe en `soltar` | `'X' suelta el objeto 'O', que no existe` |
| `experiencia` mal | `la 'experiencia' de 'X' debe estar entre 0 y 100000` |
| `recogible.objeto` que no existe | `'X' se recoge como el objeto 'O', que no existe` |
| `recogible.cantidad` mal | `la 'cantidad' de 'X' debe estar entre 1 y 99` |
| `movimiento.tipo` mal | `el 'movimiento' de 'X' debe ser girar o flotar` |
| `movimiento.velocidad` mal | `la 'velocidad' de 'X' debe estar entre 0 y 20` |
| `etiqueta.texto` mal | `la 'etiqueta' de 'X' necesita 'texto' (hasta 60 letras)` |
| `entidades` no es lista | `'entidades' debe ser una lista [ ]` |
| Más de 2000 entidades | `demasiadas entidades (N, máximo 2000)` |
| Entidad que no es objeto o sin `pos` | `la entidad N necesita 'tipo' y 'pos' como [x, y, z]` |
| Tipo que no existe | `la entidad N es de tipo 'T', que no está en 'tipos_entidad'` |
| `giro` que no es número | `el 'giro' de la entidad N debe ser un número` |
| `red.distancia` mal | `la 'distancia' de red de 'X' debe estar entre 0 y 1000 metros (0 = la ven todos)` |
| `id` de entidad mal escrito o repetido, `componentes` propios que no son objeto | ver los casos de `casos_entidades.json` (sección `validar`, los marcados S17) |
| Componentes propios con un error | el mismo mensaje de arriba, con `X` = `tipo (entidad N)` |

(`N` de las entidades cuenta desde 0.)

## Cambiar una entidad con un evento: `cambiar_entidad`

Acción de los eventos ([mundo.md](mundo.md)) para cambiar componentes de una entidad con `id` mientras se juega:

```json
{"cambiar_entidad": "puerta", "componentes": {"etiqueta": {"texto": "Abierta"}, "colision": {"solida": false}}}
```

Al cargar el mundo se revisa que exista la entidad y que el resultado (sus componentes combinados con los cambios)
sea válido; los errores llevan el número de evento y de acción (`el evento 1, acción 1: …`, ver la sección
`eventos` de `casos_entidades.json`). Los cambios se guardan: si la entidad se rompe y reaparece, vuelve cambiada.
Si cambia `modelo` o `colision`, el servidor rehace la caja con la que chocan. En el código Semilla se escribe un
campo por línea: `cambiar_entidad("puerta", "colision.solida", falso)` ([codigo.md](codigo.md)).

Desde S18 hay también `{"crear_entidad": "tipo", "pos": [x, y, z]}` (las coordenadas pueden ser fórmulas; hasta 100
entidades creadas por código o eventos vivas a la vez, que no reaparecen) y `{"borrar_entidad": "id"}` (la quita sin
soltar nada y no vuelve).

## En la red ([protocolo.md](protocolo.md))

Cada entidad es una entidad más del protocolo, de clase `entidad`. Lo que viaja son sus **componentes**, no una
lista fija de campos:

- `aparecer {id, clase: "entidad", tipo, pos, giro, comps?}`: `comps` lleva **solo lo que difiere de su tipo**
  (sus componentes propios, los cambios de los eventos y la vida actual en `vida.actual` si le pegaron). Si no
  difiere en nada, no se manda. El cliente ya tiene los tipos (vienen en el mundo) y combina.
- `cambio {id, comps: {componente: {campo: valor}}}`: **solo los campos que cambiaron**; `null` quita un campo
  (vuelve al del tipo o desaparece). Ejemplo al golpear: `{"vida": {"actual": 22}}`; al cambiar el letrero:
  `{"etiqueta": {"texto": "Abierta"}}`. Cualquier componente nuevo viaja igual sin tocar el protocolo.
- Las que se rompen o se recogen desaparecen (`desaparecer`) y, si reaparecen, vuelven a `aparecer` con otro `id`.

Ayudas compartidas por los dos servidores (con casos en `casos_entidades.json`): `combinar(base, cambios)` y
`diferencia(antes, ahora)` (campo por campo; los números enteros y decimales iguales cuentan como iguales).

**Interés por zonas.** Cada jugador recibe solo las entidades cercanas: a menos de `juego.interes` metros (o de la
`distancia` de su componente `red`), y las pierde a más de 1,15 veces esa distancia. Con `red.distancia` 0 la
reciben todos. Para no revisar todas las entidades por cada jugador, los servidores las reparten en una **rejilla**
de casillas del tamaño del radio de interés y miran solo las 9 casillas alrededor del jugador, más las de distancia
propia más grande que el radio. Con 2000 entidades, cada jugador revisa unas 70 en vez de 2000 (prueba
`red_general_de_entidades` del Cardinal de Rust, que compara la rejilla con revisarlas todas).
