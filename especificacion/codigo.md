# Código en los eventos y en las entidades («código Semilla»)

Un evento puede decir qué hacer con **código** en lugar de con la lista `hacer`. Es un lenguaje pequeño, en español,
pensado para quien empieza: una instrucción por línea, bloques que terminan en `fin` y las mismas fórmulas y
acciones que ya tienen los eventos. Lo ejecuta el Cardinal en el servidor (Godot y Rust, con los mismos resultados).

```json
{ "cuando": "entrar_zona", "zona": "puerta",
  "codigo": "si objeto.llave >= 1 entonces\n  ocultar_bloque(\"reja\")\n  mensaje(\"{jugador} abrió la reja\", \"todos\")\n  esperar(5)\n  mostrar_bloque(\"reja\")\nsino\n  mensaje(\"Está cerrada. Busca la llave.\")\nfin" }
```

Que se lee así:

```
si objeto.llave >= 1 entonces
  ocultar_bloque("reja")
  mensaje("{jugador} abrió la reja", "todos")
  esperar(5)
  mostrar_bloque("reja")
sino
  mensaje("Está cerrada. Busca la llave.")
fin
```

## El evento

- `codigo` (texto) **en lugar de** `hacer`: un evento tiene uno de los dos, no ambos.
- `cuando`, los filtros, `si`, `una_vez`, `una_vez_por_jugador` y `espera` funcionan igual que siempre: deciden
  **si** el evento se dispara; el código decide **qué hace**.

## Seguro por construcción

- **No puede** leer ni escribir archivos, abrir conexiones, llamar al motor ni a otros programas: solo existen las
  instrucciones de esta página.
- **No puede colgar el servidor**: como mucho **10 000 pasos** por ejecución (cada instrucción, y cada vuelta de un
  bucle, es un paso) y **100 acciones** por ejecución; además, el límite de siempre de 400 acciones por segundo en
  todo el mundo. Si un código se pasa, se detiene ahí y el servidor lo avisa en su registro.
- **Límites del texto**: hasta 4000 caracteres, 200 líneas, 500 instrucciones y 10 bloques uno dentro de otro.
- Se revisa **entero al cargar el mundo**: un error de escritura impide cargar el mundo y se explica con el número de
  línea («línea 3: falta `entonces`»).

## Instrucciones

Una por línea. Los espacios al principio no importan (sirven para leer mejor). `#` empieza un comentario hasta el
final de la línea (fuera de los textos). Las líneas vacías se ignoran.

| Instrucción | Qué hace |
|---|---|
| `si CONDICIÓN entonces` … `sino si CONDICIÓN entonces` … `sino` … `fin` | Hace el primer bloque cuya condición no sea 0 |
| `mientras CONDICIÓN hacer` … `fin` | Repite mientras la condición no sea 0 |
| `repetir CANTIDAD veces` … `fin` | Repite el bloque esa cantidad de veces (se redondea; 0 o menos: ninguna) |
| `nombre = FÓRMULA` | Variable **local** del código (solo vive en esta ejecución). La primera asignación la crea |
| `mundo.V = FÓRMULA` | Cambia la variable del mundo `V` (declarada en `variables`). Igual que la acción `variable` |
| `marca.M = FÓRMULA` | Cambia la marca `M` del jugador. Igual que la acción `marca` |
| `ACCIÓN(argumentos)` | Una acción, ver abajo |
| `esperar(SEGUNDOS)` | Pausa solo este código (0 a 300 s; los segundos pueden ser una fórmula). Las variables locales se conservan |
| `parar` | Termina el código ahí |

- **CONDICIÓN**, **CANTIDAD**, **FÓRMULA** y los números de las acciones son [fórmulas](formulas.md) normales:
  `+ - * / % ^`, comparaciones, `y`, `o`, `no`, y funciones (`min`, `max`, `aleatorio`…). Pueden usar las variables
  del evento (`jugador.nivel`, `objeto.llave`, `mundo.V`, `marca.M`, `jugadores`…) y las **locales** ya creadas
  más arriba en el código.
- Un **texto** va entre comillas dobles: `"hola"`. No puede llevar comillas dobles dentro.
- Nombres de variables locales: minúsculas, números y `_`, empezando por letra (`vueltas`, `total_2`). No pueden
  llamarse como una palabra del lenguaje (`si`, `sino`, `entonces`, `fin`, `mientras`, `hacer`, `repetir`, `veces`,
  `parar`, `y`, `o`, `no`) ni como una función de las fórmulas.
- Leer una local antes de crearla es un error.

## Acciones

Son las mismas que en `hacer`, con argumentos en orden. Las que necesitan un jugador no valen en eventos `inicio` ni
`cada`.

| Código | Equivale a |
|---|---|
| `mensaje("texto")`, `mensaje("texto", "todos")` | `{"mensaje": "texto", "a": "todos"}`. `{jugador}`, `{mundo.V}`, `{marca.M}` y **`{local}`** se rellenan |
| `dar_objeto("id")`, `dar_objeto("id", CANTIDAD)` | `{"dar_objeto": "id", "cantidad": N}` (1 a 99; la cantidad puede ser una fórmula) |
| `quitar_objeto("id")`, `quitar_objeto("id", CANTIDAD)` | `{"quitar_objeto": "id", "cantidad": N}` |
| `dar_experiencia(FÓRMULA)` | `{"dar_experiencia": "fórmula"}` |
| `danio(FÓRMULA)` | `{"danio": "fórmula"}` |
| `restaurar("recurso", FÓRMULA)` | `{"restaurar": {"recurso": "fórmula"}}` |
| `teletransportar(x, y, z)` | `{"teletransportar": [x, y, z]}` (números) |
| `mover_bloque("id", x, y, z)`, `mover_bloque("id", x, y, z, duración)` | `{"mover_bloque": "id", "a": [x, y, z], "duracion": d}` (números) |
| `ocultar_bloque("id")`, `mostrar_bloque("id")` | `{"ocultar_bloque": "id"}`, `{"mostrar_bloque": "id"}` |
| `aparecer_enemigo("tipo", x, y, z)` | `{"aparecer_enemigo": "tipo", "pos": [x, y, z]}` (números) |
| `sonido("id")`, `sonido("id", "todos")` | `{"sonido": "id", "a": "todos"}` |
| `logro("id", "Nombre que ve el jugador")` | `{"logro": "id", "nombre": "…"}` |
| `cambiar_entidad("id", "componente.campo", VALOR)` | `{"cambiar_entidad": "id", "componentes": {"componente": {"campo": VALOR}}}` (un campo por línea; ver abajo) |
| `crear_entidad("tipo", x, y, z)` | `{"crear_entidad": "tipo", "pos": [x, y, z]}` (x, y, z pueden ser fórmulas) |
| `borrar_entidad("id")` | `{"borrar_entidad": "id"}`: la entidad con ese `id` se quita y no vuelve |
| `sumar_puntos(FÓRMULA)` | `{"sumar_puntos": "fórmula"}`: puntos de la partida al jugador y a su equipo ([partida.md](partida.md)) |
| `poner_equipo("id")` | `{"poner_equipo": "id"}`: cambia al jugador de equipo |
| `terminar_ronda()` | `{"terminar_ronda": true}`: termina la ronda ya (necesita `partida.rondas`) |
| `anunciar("texto")`, `anunciar("texto", "todos")` | `{"anunciar": "texto", "a": "todos"}`: letrero grande en el centro (hasta 80 letras) |
| `empujar(VX, VY, VZ)`, `empujar_entidad("id", VX, VY, VZ)` | `{"empujar_entidad": "" o "id", "velocidad": [...]}`: suma velocidad a un cuerpo con física ([fisica.md](fisica.md)) |
| `lanzar("tipo", X, Y, Z, VX, VY, VZ)` | `{"lanzar": "tipo", "pos": [...], "velocidad": [...]}`: crea una entidad con física lanzada |
| `poner_voxel(X, Y, Z, M)`, `quitar_voxel(X, Y, Z)` | `{"poner_voxel": [...], "material": M}`, `{"quitar_voxel": [...]}`: cambia el cubo que contiene el punto (mundos de cubos, [voxeles.md](voxeles.md)) |
| `wasm("modulo", "funcion", F1, …)` | `{"wasm": "modulo", "funcion": "funcion", "args": ["F1", …]}`: llama a código avanzado en WebAssembly, hasta 8 fórmulas ([wasm.md](wasm.md)) |

Las reglas de cada acción (objetos que existen, bloques con ese `id`, variables declaradas…) son las mismas que en
`hacer` y se revisan al cargar el mundo.

## Código por entidad (S18)

Cada **tipo de entidad** ([entidades.md](entidades.md)) puede tener código que reacciona a lo que le pasa. Va en
`codigo` dentro del tipo, un texto por **suceso**:

```json
"tipos_entidad": {
  "palanca": {
    "componentes": { "modelo": {"forma": "caja", "tamano": [0.3, 1, 0.3]}, "etiqueta": {"texto": "Palanca"} },
    "codigo": {
      "usar": "memoria.usos = memoria.usos + 1\ncambiar(\"etiqueta.texto\", \"Usada {memoria.usos} veces\")\ncambiar_entidad(\"puerta\", \"colision.solida\", falso)",
      "cada": { "segundos": 10, "codigo": "cambiar_entidad(\"puerta\", \"colision.solida\", verdadero)" }
    }
  }
}
```

| Suceso | Cuándo se ejecuta | Jugador | Variables propias |
|---|---|---|---|
| `usar` | Un jugador pulsa **E** (usar) a menos de 4 m de su borde. Si hay un NPC cerca, E habla con el NPC | Sí | — |
| `tocar` | Un jugador **empieza** a tocarla (a 1,5 m de su borde, como al recoger). Vuelve a valer cuando se separa | Sí | — |
| `danio` | Le pegan (ataque o habilidad), **antes** de ver si se rompe. Necesita el componente `vida` | Sí (quien pegó) | `danio_recibido` |
| `tecla` | Un jugador a menos de 10 m pulsa una **tecla de acción** (1 a 4; por defecto Z, X, C y V, se pueden cambiar en Ajustes). Reaccionan las 20 más cercanas | Sí | `tecla` (1 a 4) |
| `cada` | Cada `segundos` (1 a 3600) desde que arranca el mundo, en todas las entidades de ese tipo (en el orden en que nacieron). Se escribe `{"segundos": N, "codigo": "…"}` | No | — |

Además de todo lo de arriba, el código de una entidad puede:

- **Leer su entidad**: `entidad.x`, `entidad.y`, `entidad.z` (dónde está), `entidad.giro` (grados), `entidad.vida`
  y `entidad.vida_max` (0 si no tiene `vida`).
- **Recordar números**: `memoria.N = FÓRMULA` guarda un número en **esa** entidad (empieza en 0; hasta 20 por
  entidad; se pierde si la entidad desaparece). Se lee como `memoria.N` y se rellena en los textos (`{memoria.N}`).
- **Cambiarse**: `cambiar("componente.campo", VALOR)`. Si es una entidad del `.seed`, el cambio se recuerda y
  reaparece así (como con `cambiar_entidad`).
- **Borrarse**: `borrar()`: desaparece sin soltar nada y no vuelve.

Las acciones de jugador (`dar_objeto`, `danio`, `marca`…) valen en todos los sucesos menos `cada`. `cambiar`,
`borrar` y `memoria` solo valen en el código de una entidad (en un evento, usa `cambiar_entidad` y `borrar_entidad`
con el `id`).

**VALOR** de `cambiar` y `cambiar_entidad`: un texto `"…"` (rellena `{jugador}` y las variables, como `mensaje`),
`verdadero` o `falso`, un número o una fórmula (se calcula al ejecutarse; en `colision.solida` y `modelo.brillo`,
una fórmula que no vale 0 es `verdadero`). Los campos que se pueden cambiar:

| Componente | Campos |
|---|---|
| `modelo` | `forma`, `color`, `brillo`, `recurso`, `escala` |
| `colision` | `solida` |
| `vida` | `max`, `reaparecer`, `experiencia` |
| `recogible` | `objeto`, `cantidad`, `reaparecer` |
| `movimiento` | `tipo`, `velocidad` |
| `etiqueta` | `texto`, `color` |
| `red` | `distancia` |

Al cargar el mundo se revisa cada cambio con un valor escrito (no una fórmula) contra los componentes que tiene la
entidad; si la entidad aún no tiene ese componente, o el valor es una fórmula, se revisa **al ejecutarse**: si la
dejaría inválida (por ejemplo, una `velocidad` sin `tipo` de movimiento), no se aplica y el servidor lo avisa en su
registro.

### Límites (para que el código no pueda saturar el servidor)

- Los de siempre por ejecución: 10 000 pasos y 100 acciones; 400 acciones por segundo en todo el mundo; 100
  códigos con `esperar` a la vez (eventos y entidades juntos).
- Como mucho **200 códigos de entidad arrancan por segundo** en el mundo; los demás se ignoran (y se avisa una vez).
- Como mucho **100 entidades creadas por código** a la vez (las del `.seed` no cuentan). Cuando una se rompe, se
  recoge o se borra, deja sitio. Las creadas por código no reaparecen.
- Una tecla de acción por jugador cada 100 ms, y reaccionan como mucho las 20 entidades más cercanas.
- Si la entidad desaparece mientras su código espera (`esperar`), el código termina.

### Errores (los mismos en Godot y Rust)

Se revisan después de los eventos, los tipos en orden alfabético y los sucesos también. Los del código llevan el
lugar: `el tipo de entidad 'palanca', código 'usar', línea 2: …`.

| Problema | Mensaje |
|---|---|
| `codigo` no es un objeto | `el tipo de entidad 'X': 'codigo' debe ser un objeto { suceso: "código" }` |
| Suceso desconocido | `el tipo de entidad 'X' usa el suceso 'S', que no existe (hay: bajar, cada, chocar, danio, entrar, salir, subir, tecla, tocar, usar)` |
| `cada` mal escrito | `el tipo de entidad 'X', código 'cada': necesita {"segundos": de 1 a 3600, "codigo": "..."}` |
| Campo que no se puede cambiar | `…: 'C.F' no es un campo que se pueda cambiar (por ejemplo: etiqueta.texto, modelo.color, colision.solida)` |
| Un valor que deja mal la entidad | el mensaje de [entidades.md](entidades.md), por ejemplo `…: la 'etiqueta' de 'X' necesita 'texto' (hasta 60 letras)` |
| `crear_entidad` de un tipo que no existe | `…: el tipo de entidad 'T' no está en 'tipos_entidad'` |
| `cambiar_entidad` o `borrar_entidad` sin esa entidad | `…: no hay ninguna entidad con "id": "I"` |
| `cambiar`, `borrar` o `memoria` en un evento | `…: 'cambiar' solo vale en el código de una entidad (aquí usa 'cambiar_entidad' con un id)` (y lo mismo con `borrar`; `'memoria' solo vale en el código de una entidad`) |
| Una variable de otro suceso (`danio_recibido`, `tecla`) o `entidad.x` en un evento | `…: no existe la variable '…'` |

### En el editor

«Juego del mundo → Entidades»: cada tipo tiene un recuadro de código por suceso (con los colores del lenguaje) y
«Cada cuántos segundos». **Revisar el código** comprueba el tipo sin guardarlo y marca en rojo la línea del error;
«Guardar cambios» no guarda un código con errores. «Pasar a código» en los eventos ya escribe `cambiar_entidad`
(un campo por línea).

**Ensayar el código** (S24) es el depurador: corre el código de un suceso como está en el formulario, sin guardarlo
y sin abrir el juego, y muestra paso a paso lo que haría. Se eligen el suceso y los valores de las variables
(`jugador.nivel = 5, objeto.llave = 1, choque_fuerza = 8`; las que no se escriben valen 0 y las del mundo su
valor inicial). Las acciones no se hacen: se anotan con sus fórmulas ya calculadas (`dar_experiencia(valor: 50)`,
`mensaje «Abriste 1»`); solo `mundo.V = …`, `marca.M = …` y `memoria.N = …` cambian lo que lee el resto del
código. Los `esperar` no esperan (se anotan con el tiempo que va) y al final se ven las variables locales. Un
código con errores no se ensaya: dice el error y marca la línea. Lo hace `Eventos.ensayar` (vía
`Mundo.ensayar_codigo`), con el mismo compilador y la misma ejecución que el juego.

## Ejemplos

Una cuenta regresiva para todos (`quedan` es una variable local):

```
quedan = 3
repetir 3 veces
  mensaje("La puerta se abre en {quedan}...", "todos")
  quedan = quedan - 1
  esperar(1)
fin
ocultar_bloque("puerta")
```

Un premio que crece con cada visita:

```
marca.visitas = marca.visitas + 1
si marca.visitas == 1 entonces
  mensaje("¡Bienvenido por primera vez, {jugador}!")
  dar_objeto("pocion")
sino si marca.visitas % 10 == 0 entonces
  mensaje("¡Visita número {marca.visitas}! Toma un premio.")
  dar_objeto("pocion", 3)
fin
```

## Cómo lo ejecuta una implementación

1. Al cargar el mundo, el código se **compila** a una lista de instrucciones: `accion` (una acción ya revisada como
   las de `hacer`), `local` (asignar), `si_no` (saltar si la fórmula vale 0), `ir` (saltar), `esperar` y `parar`.
   `repetir N veces` usa un contador oculto que el creador no puede nombrar.
2. Al dispararse el evento, se ejecuta desde la primera instrucción con las locales vacías. Las fórmulas ven las
   variables del evento **en ese momento** (si una acción cambia `mundo.V`, la siguiente línea ya ve el valor nuevo)
   más las locales.
3. `esperar` guarda dónde iba (instrucción y locales) y sigue después, como `esperar` en `hacer`.
4. Los casos de `especificacion/casos_codigo.json` (código, variables de entrada y acciones esperadas, o el error
   esperado; con `cuando` para un evento o con `tipo_entidad` y `suceso` para una entidad) se prueban igual en las
   dos implementaciones.
5. El código de una entidad se ejecuta igual, con las variables de su entidad y de su suceso, y termina si la
   entidad desaparece.
