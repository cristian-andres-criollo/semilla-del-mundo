# Código en los eventos («código Semilla»)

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

Las reglas de cada acción (objetos que existen, bloques con ese `id`, variables declaradas…) son las mismas que en
`hacer` y se revisan al cargar el mundo.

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
   esperado) se prueban igual en las dos implementaciones.
