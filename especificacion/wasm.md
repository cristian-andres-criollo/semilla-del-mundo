# Código avanzado en WebAssembly (S20)

El código de un mundo tiene dos capas: **Código Semilla** ([codigo.md](codigo.md)) para lo común y
**WebAssembly** (WASM) para lo avanzado: cálculos pesados, generación de mapas, inteligencia de enemigos, reglas
complicadas. El creador escribe en el lenguaje que quiera (Rust, C, Zig, AssemblyScript…), lo compila a `.wasm`
y lo agrega al mundo como un recurso. Lo llama desde Código Semilla.

Los dos servidores (Godot y Rust) traen **el mismo intérprete propio** (`semilla/core/wasm.gd` y
`servidor/cardinal/src/wasm.rs`): mismo subconjunto, mismos límites, mismos pasos contados y mismos errores.
Casos compartidos en [`casos_wasm.json`](casos_wasm.json) (generados con `generar_casos_wasm.py`, que verifica los
resultados con `wasmtime`, la implementación de referencia).

## En el `.seed`

```json
"recursos": {
  "ia": {"tipo": "wasm", "archivo": "ia.wasm"}
}
```

El archivo va en la carpeta del mundo como los demás recursos. Solo lo usa el servidor: **no se manda a los
jugadores**. Hasta 1 MB por módulo.

## Desde Código Semilla

| Código | Acción en JSON |
|---|---|
| `wasm("modulo", "funcion")`, `wasm("modulo", "funcion", F1, F2, …)` | `{"wasm": "modulo", "funcion": "funcion", "args": ["F1", "F2", …]}` |

- `modulo` es un recurso de tipo `wasm`; `funcion`, el nombre con que el módulo la exporta.
- Hasta 8 argumentos; cada uno es una fórmula. La función recibe parámetros `f64`, `f32`, `i32` o `i64` (las
  fórmulas se convierten: a entero, truncando y sin pasar de su rango; NaN = 0). Lo que devuelve se ignora: la
  función actúa con las funciones del servidor (abajo).
- Vale en los eventos y en el código de las entidades; lee las mismas variables que el código que la llama.
- Si la función no existe o recibe otra cantidad de parámetros, o si falla (abajo), el servidor lo anota en su
  registro (`[WASM] …`) y el código sigue con la línea siguiente.

## Funciones del servidor (importaciones del módulo `semilla`)

Los textos se pasan como `(puntero, largo)` a la memoria del módulo, en UTF-8, hasta 300 bytes.

| Función | Firma | Qué hace |
|---|---|---|
| `mensaje` | `(i32, i32)` | Aviso al jugador del suceso (a todos si no hay jugador) |
| `mensaje_todos` | `(i32, i32)` | Aviso a todos |
| `anunciar` | `(i32, i32)` | Letrero grande al jugador (a todos si no hay jugador) ([partida.md](partida.md)) |
| `anunciar_todos` | `(i32, i32)` | Letrero grande a todos |
| `leer` | `(i32, i32) -> f64` | Una variable con el nombre de las fórmulas (`mundo.oro`, `jugador.nivel`, `puntos`, `entidad.x`, `memoria.n`…); 0 si no existe |
| `cambiar` | `(i32, i32, f64)` | Cambia `mundo.V` (declarada en `variables`) o, en el código de una entidad, `memoria.N`; lo demás se ignora |
| `sumar_puntos` | `(f64)` | Puntos de la partida al jugador del suceso (sin jugador o sin `partida`, nada) |
| `dar_objeto` | `(i32, i32, i32)` | Da un objeto del catálogo (id, cantidad 1-99) al jugador del suceso |
| `registrar` | `(i32, i32)` | Escribe una línea en el registro del servidor (`[WASM] modulo: texto`), para depurar |

Las acciones se hacen **al terminar la función**, en el orden en que se pidieron; si la función falla, no se hace
ninguna. `leer` ve los valores de cuando empezó la llamada más lo que la misma llamada cambió con `cambiar`.

Un módulo no puede importar otra cosa (ni memoria, ni tablas, ni variables globales), ni otras funciones, ni con
otra firma.

## Cada módulo, una instancia

El servidor carga cada módulo **una vez** al arrancar el mundo (y corre su función `start`, si tiene). Su memoria
y sus variables globales se conservan entre llamadas: un módulo puede guardar estado mientras el mundo esté
encendido (se pierde al apagarlo). Si una llamada falla, lo que ya cambió en la memoria se queda.

## Lo que se acepta

WebAssembly 1.0 más lo que los compiladores actuales usan por defecto:

- Tipos `i32`, `i64`, `f32`, `f64`; todas las instrucciones numéricas, de variables, de memoria y de control.
- Extensión de signo (`i32.extend8_s`…), conversiones que no fallan (`i32.trunc_sat_f64_s`…), `memory.copy` y
  `memory.fill`, bloques con varios resultados (tipo por índice), una tabla de funciones con `call_indirect`.
- **No**: SIMD, hilos, referencias (salvo la tabla de funciones), segmentos pasivos, `memory.init`, `data.drop`,
  instrucciones de tabla, más de una memoria o tabla. Un módulo que las use no se carga.

El módulo se **revisa al cargarse** como manda la especificación de WebAssembly (tipos de la pila, bloques,
índices): uno mal formado no se carga y el servidor dice por qué.

## Límites

| Qué | Límite |
|---|---|
| Tamaño del archivo | 1 MB |
| Memoria | 32 páginas (2 MB) al empezar y al crecer: `memory.grow` más allá devuelve -1 |
| Funciones | 10 000 (con las importadas); 1 000 variables locales por función |
| Tabla | 10 000 elementos |
| Pasos por llamada | 100 000 (la función `start`, igual) |
| Pasos por segundo en el mundo | 300 000 (sumando todas las llamadas; las que pasen del tope no se hacen y se anotan en el registro) |
| Llamadas anidadas | 200 |
| Valores en la pila | 10 000 |

**Pasos**: cada instrucción que se ejecuta cuenta 1, incluidos `block`, `loop`, `if`, `else` y `end` cuando se
ejecutan (un salto no ejecuta el `end` ni el `else` que se salta; volver al principio de un `loop` no vuelve a
ejecutar el `loop`). El `end` final de una función cuenta 1. Así los dos servidores cuentan exactamente igual.

**Rapidez**: el intérprete de Rust hace decenas de millones de pasos por segundo; el de Godot (GDScript), alrededor
de 1,4 millones en la máquina de pruebas. Por eso el tope por segundo es bajo: con el servidor de Godot, el
código avanzado no puede llevarse más de una cuarta parte del tiempo. Para mundos con mucho código avanzado,
publicar con el Cardinal de Rust.

## Un ejemplo

[`wasm_ejemplo/`](wasm_ejemplo) es un módulo escrito en Rust (`no_std`, sin dependencias): `fib`, `primos` (una criba
en la memoria del módulo) y `saludo` (lee `jugador.nivel`, manda un aviso y suma 1 a `mundo.saludos`). Se compila con
`cargo build --release --target wasm32-unknown-unknown` y pesa alrededor de 1 KB. El mundo de prueba
`semilla/pruebas/arena_wasm.seed` lo usa (prueba de red `semilla/pruebas/prueba_wasm_red.sh`).

## Errores al ejecutar (trampas)

| Cuándo | Mensaje |
|---|---|
| `unreachable` | `se llegó a 'unreachable'` |
| División o resto entre 0 | `división por cero` |
| `i32.div_s` de -2³¹ entre -1 (y en i64) | `desbordamiento al dividir` |
| Convertir NaN a entero | `conversión de un número que no es un número` |
| Convertir un número que no cabe | `el número no cabe en el entero` |
| Leer o escribir fuera de la memoria | `acceso fuera de la memoria` |
| `call_indirect` a un elemento vacío o fuera de la tabla | `llamada a un elemento de la tabla que no existe` |
| `call_indirect` con otra firma | `llamada indirecta con otra firma` |
| Más de 100 000 pasos | `demasiados pasos` |
| Más de 200 llamadas anidadas o la pila llena | `se llenó la pila` |
| Texto de una función del servidor fuera de la memoria, sin memoria o de más de 300 bytes | `texto fuera de la memoria` |

## Errores al cargar

| Cuándo | Mensaje |
|---|---|
| No empieza con `\0asm` versión 1 | `no es un módulo WebAssembly (versión 1)` |
| Termina antes de tiempo o un número mal escrito | `el módulo está cortado o mal escrito` |
| Instrucción que no se acepta | `la función N usa una instrucción que no se acepta (0xXX)` |
| Un tipo o una sección que no se acepta | `usa algo de WebAssembly que no se acepta (…)` |
| Importa algo que no es una función del servidor | `importa 'M.N', que no es una función del servidor` |
| Una función del servidor con otra firma | `importa 'semilla.N' con otra firma` |
| Memoria inicial de más de 32 páginas | `pide más memoria que la permitida (32 páginas, 2 MB)` |
| La revisión de tipos o de bloques falla | `la función N no es válida: …` |
| La función `start` falla | `al empezar: …` (el mensaje de la trampa) |
| Pasa de algún otro límite | `pasa del límite de …` |

`N` cuenta las funciones como WebAssembly: primero las importadas, desde 0.

## Errores en Código Semilla (al cargar el mundo)

| Cuándo | Mensaje |
|---|---|
| El módulo no es un recurso de tipo `wasm` | `…: 'M' no es un recurso de tipo 'wasm' del mundo` |
| Sin nombre de función | `…: 'wasm' necesita "funcion": el nombre de una función del módulo` |
| Más de 8 argumentos | `…: 'wasm' lleva 2 o 10 argumentos` (en el código) o `…: 'wasm' recibe hasta 8 argumentos` (en `hacer`) |

Casos compartidos en [`casos_codigo.json`](casos_codigo.json).
