# Mundos de cubos (S22)

Un mundo puede ser de **cubos** (vóxeles) de 1 m: un terreno generado con una «semilla» numérica que los jugadores
rompen y construyen, y que se guarda. Sirve para juegos de construir, minar, sobrevivir, de islas flotantes, de
laberintos. Convive con todo lo demás (bloques, entidades, terreno esculpido, eventos).

Los cubos se guardan por **trozos** de 16 × 16 × 16. El servidor tiene todos; cada cliente **genera el mundo él
mismo** con la misma semilla (la generación es exactamente igual en Godot y en Rust: casos compartidos en
[`casos_voxeles.json`](casos_voxeles.json)) y solo arma (dibuja) los trozos que están cerca de su jugador. Por la red
viajan solo **los cambios**: los cubos que alguien rompió o puso.

## En el `.seed`

```json
"voxeles": {
  "tamano": [128, 48, 128],
  "origen": [-64, -16, -64],
  "materiales": {
    "1": {"nombre": "Tierra", "color": "#7a5230"},
    "2": {"nombre": "Piedra", "color": "#8a8a8a", "duro": true},
    "3": {"nombre": "Pasto", "color": "#4c9a3c"}
  },
  "generar": {"semilla": 1234, "forma": "colinas", "altura": 16, "variacion": 6, "escala": 24,
              "capas": [{"material": 3, "grosor": 1}, {"material": 1, "grosor": 3}, {"material": 2}]},
  "editable": true,
  "colocables": [1, 3]
}
```

| Campo | Qué es |
|---|---|
| `tamano` | Cubos en x, y, z: cada uno múltiplo de 16, de 16 a 512 en x y z y de 16 a 128 en y |
| `origen` | Dónde está la esquina del cubo (0, 0, 0) en el mundo (números enteros; por defecto, centrado en x y z y con el suelo en y = 0: `[-x/2, -altura, -z/2]` con la `altura` de `generar`) |
| `materiales` | Hasta 64, con número de 1 a 255 (0 es aire): `nombre` (hasta 30 letras), `color` (`#rrggbb`), `duro` (no se rompe; por defecto no) |
| `generar.forma` | `plano` (todo a la misma altura) o `colinas` (la altura cambia con un ruido suave) |
| `generar.semilla` | Entero de 0 a 2³¹-1: la misma semilla da el mismo mundo |
| `generar.altura` | Cubos de suelo (0 a la altura del mundo) |
| `generar.variacion` | Cuánto suben y bajan las colinas, en cubos (0 a 64) |
| `generar.escala` | Ancho de las colinas, en cubos (4 a 256) |
| `generar.capas` | De arriba hacia abajo: material y `grosor`; la última, sin `grosor`, llega hasta el fondo |
| `editable` | Si los jugadores pueden romper y poner cubos (por defecto sí) |
| `colocables` | Los materiales que los jugadores pueden poner (por defecto, todos los que no son duros) |

**Generación** (la misma en los dos): la altura de la columna (x, z) es
`altura + redondear(variacion × ruido(x / escala, z / escala))`, limitada al mundo, con `ruido` un ruido de valores
en una rejilla de enteros: `azar(i, j)` es un entero de 32 bits mezclado de la semilla, `i` y `j` (los pasos exactos
están en `semilla/core/voxeles.gd` y `servidor/cardinal/src/voxeles.rs`), pasado a [-1, 1] e interpolado con
`suave(t) = t² (3 − 2t)`. Debajo de la altura van las capas de arriba hacia abajo; arriba, aire.

## Jugar

- **Romper**: tecla **Q** mirando un cubo a 6 m o menos (los `duro` no se rompen).
- **Poner**: tecla **F** sobre la cara del cubo que mira; **R** cambia el material que se pone (de los `colocables`).
- El servidor revisa todo: que el mundo sea `editable`, la distancia (6 m desde los ojos), que quede dentro del mundo,
  que no se ponga un cubo donde hay un jugador, el material y que no sean más de 10 cambios por segundo por jugador.
- Los cubos chocan con los jugadores, los enemigos y las entidades con física, como los bloques.

## En el código

| Código | Acción en JSON | Qué hace |
|---|---|---|
| `poner_voxel(X, Y, Z, M)` | `{"poner_voxel": [X, Y, Z], "material": M}` | Pone el material `M` en el cubo que contiene el punto (X, Y, Z) (fórmulas) |
| `quitar_voxel(X, Y, Z)` | `{"quitar_voxel": [X, Y, Z]}` | Lo deja en aire (también los duros) |

Eventos nuevos (`cuando`): `romper_voxel` y `poner_voxel` (con jugador), con `filtro` opcional `material`. Variables:
`voxel_x`, `voxel_y`, `voxel_z` (el centro del cubo) y `voxel_material`.

## Guardado

Los cambios se guardan en la carpeta del Cardinal (`voxeles.json`: lista de `[x, y, z, material]` en índices de
cubo) y vuelven al reiniciar el mundo. Hasta 200 000 cambios.

## En la red ([protocolo.md](protocolo.md))

| Mensaje | Dirección | Campos |
|---|---|---|
| `voxel` | C→S | `pos` (`[x, y, z]`, índices de cubo), `m` (0 = romper, o el material a poner) |
| `voxeles` | S→C | `cambios`: `[[x, y, z, m], …]` (todos los cambios desde la generación, al entrar; en trozos de hasta 5000) |
| `voxel` | S→C | `pos`, `m`: un cambio que hizo alguien |

## Errores al cargar (los mismos en Godot y Rust)

| Cuándo | Mensaje |
|---|---|
| `tamano` mal | `'voxeles.tamano' debe ser [x, y, z] con múltiplos de 16 (x y z de 16 a 512, y de 16 a 128)` |
| `origen` mal | `'voxeles.origen' debe ser [x, y, z] con números enteros` |
| Material mal | `el material N de 'voxeles' necesita un número de 1 a 255, 'nombre' (hasta 30 letras) y 'color' ("#rrggbb")` |
| Demasiados materiales | `'voxeles.materiales' puede tener hasta 64` |
| `generar.forma` mal | `'voxeles.generar.forma' debe ser plano o colinas` |
| Número de `generar` fuera de rango | `'voxeles.generar.C' debe estar entre A y B` |
| Una capa con un material que no existe | `la capa N de 'voxeles' usa el material M, que no está en 'materiales'` |
| `colocables` con un material que no existe | `'voxeles.colocables' usa el material M, que no está en 'materiales'` |
