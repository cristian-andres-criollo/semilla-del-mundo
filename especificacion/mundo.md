# Formato de mundo `.seed` (versión 2)

Un mundo es un archivo JSON en UTF-8. Su **estructura** está en
[`esquemas/mundo.schema.json`](esquemas/mundo.schema.json) (JSON Schema 2020-12). Este documento añade lo que el
esquema no puede expresar: **las reglas entre secciones y el significado**. Un mundo es válido solo si cumple las
dos cosas; una implementación debe rechazar un mundo inválido entero (no a medias) y decir por qué.

Las explicaciones para creadores, con ejemplos, están en `semilla/README.md` y `semilla/GUIA_DEL_CREADOR.md`.

## Generales

- `formato` = `"semilla-mundo"`. `version` 1 o 2; un mundo con `reglas` debe ser versión 2.
- Las claves desconocidas en la raíz se ignoran (para que versiones futuras sean compatibles), salvo dentro de
  `reglas`, donde son un error.
- Posiciones `[x, y, z]` en metros; `y` hacia arriba; los personajes miran hacia `-z`. Giros en grados sobre `y`.
- El **id del mundo** es el nombre de su archivo sin `.seed` (`desierto.seed` → `desierto`), el que usan los portales,
  las sesiones y el pasaporte.

## Reglas entre secciones

| Regla | |
|---|---|
| Enemigos | `enemigos[].tipo` existe en `tipos_enemigo` |
| Objetos | El catálogo del mundo es el **catálogo base** (abajo) más `objetos`; `botin[].objeto`, `objetos_en_suelo[].objeto`, recompensas, `dar_objeto`, `quitar_objeto`, `recoger.objeto` deben existir en él. Un objeto **propio** debe tener `tipo` = `consumible` o una de `reglas.ranuras` |
| Misiones | `derrotar` → `objetivo` en `tipos_enemigo`; `recolectar` → objeto del catálogo. `npcs[].misiones` existen en `misiones`. Ids de NPC únicos |
| Bloques | `id` únicos. `textura` es un recurso de tipo `textura` |
| Recursos | `modelos[].recurso`, `tipos_enemigo[].modelo` y `npcs[].modelo` son de tipo `modelo`; `musica` y la acción `sonido`, de tipo `sonido`. `archivo` es solo un nombre (sin carpetas ni `..`) con extensión acorde: modelo `glb`; textura `png`, `jpg`, `jpeg`; sonido `ogg`, `wav`, `mp3` |
| Eventos | `zona` existe en `zonas`; `enemigo` en `tipos_enemigo`; `objeto` en el catálogo; `npc` en `npcs`; `variable` declarada en `variables`; `*_bloque` es un `id` de bloque; `aparecer_enemigo` un tipo. Las acciones de jugador (`dar_objeto`, `quitar_objeto`, `dar_experiencia`, `restaurar`, `danio`, `teletransportar`, `marca`, `logro`) no valen en `inicio` ni `cada` |
| Reglas | Ver «Reglas de juego» |

### Catálogo base de objetos

| id | tipo | efecto |
|---|---|---|
| `pocion` / `pocion_grande` | consumible | `cura` 40 / 120 |
| `espada_madera` / `espada_hierro` | arma | `ataque` +3 / +7 |
| `armadura_cuero` / `armadura_hierro` | armadura | `defensa` +3 / +6 |

Un mundo puede cambiar sus valores en `objetos` («convertirlos»). Un objeto que el mundo no conoce se conserva en
el inventario, pero no hace nada en ese mundo.

## Reglas de juego (`reglas`)

Sin `reglas` (o en la versión 1) se aplica la **plantilla de acción**:

```json
{
  "estadisticas": { "vida": {"base": 100, "por_nivel": 10}, "ataque": {"base": 10, "por_nivel": 2}, "defensa": {"base": 2, "por_nivel": 1} },
  "formulas": { "danio": "max(1, atacante.ataque - objetivo.defensa + aleatorio(-1, 2))", "experiencia_para_subir": "20 * nivel" },
  "ataque_basico": { "alcance": 2.2, "espera": 0.5 },
  "movimiento": { "velocidad": 6, "salto": 5 },
  "ranuras": [ "arma", "armadura" ],
  "habilidades": {}
}
```

En la versión 1, `jugador` (`vida`, `ataque`, `defensa` y `por_nivel`) cambia esas bases. Las secciones de `reglas`
que el mundo da **reemplazan** (`estadisticas`, `habilidades`, `ranuras`) o **se mezclan** con (`formulas`,
`ataque_basico`, `movimiento`) las de la plantilla.

- **Estadística** = `formula` (que solo puede usar `nivel`) o `base + (nivel - 1) × por_nivel`, redondeada, entre 0
  (1 para `vida`) y `maximo`. `vida` es siempre un **recurso**; las demás lo son con `"recurso": true`. Un recurso
  tiene valor actual y máximo; `regenera` = unidades por segundo.
- **Variables de las fórmulas de combate** (`danio`, `danio` y `restaura` de habilidades): `atacante.X`, `objetivo.X`
  (X = estadística: su máximo con los bonos del equipo), `atacante.X_actual` / `objetivo.X_actual` (recursos),
  `atacante.nivel`, `objetivo.nivel`. **`experiencia_para_subir`**: `nivel`. El daño es entero ≥ 0; la experiencia
  para subir, entero ≥ 1.
- **Equipo**: un objeto equipado en la ranura igual a su `tipo` suma sus `bonos` (o, en v1, la clave con el nombre
  de la estadística: `"ataque": 3`). Los bonos de estadísticas que el mundo no tiene se ignoran.
- **Consumibles**: `restaura` (o `cura` = vida) suma a recursos sin pasar del máximo; si no restaura nada útil, no se gasta.
- **Habilidades**: `tecla` 2-9 única (si falta, la siguiente libre desde 2). `coste` solo en recursos. `objetivo`:
  `enemigo` (el vivo más cercano en `alcance`), `area` (todos en `alcance`), `propio` (necesita `restaura`). No se
  gasta nada si no hay objetivo o si no restauraría nada.
- **Subir de nivel** llena la vida y los recursos. Al morir se reaparece con todo lleno y 2 s de invulnerabilidad.

### La conversión

El **nivel** y la **experiencia** son universales (los guarda el Nexus); cada mundo los convierte en sus
estadísticas con sus fórmulas. El inventario, el equipo, las misiones, las marcas, los logros y las visitas viajan
con el personaje.

## Eventos

`cuando`, filtros (`zona`, `enemigo`, `objeto`, `npc`, `segundos`), `si`, `una_vez` (en todo el mundo),
`una_vez_por_jugador`, `espera` (segundos por jugador antes de repetir) y `hacer` (1 a 20 acciones, en orden).

- **Variables de `si` y de los valores**: `jugadores`, `mundo.V` (declaradas en `variables`) y, en eventos con
  jugador: `jugador.nivel`, `jugador.X`, `jugador.X_actual`, `jugador.logros`, `objeto.ID` (cantidad en el
  inventario), `marca.M`, y el **pasaporte**: `pasaporte.MUNDO.MARCA`, `visitado.MUNDO`, `logro.MUNDO.ID`.
- `mensaje`: hasta 300 caracteres; `{jugador}` y `{VARIABLE}` (cualquiera de las anteriores) se rellenan.
- `marca` y `logro` se guardan en el personaje con la clave `"<id del mundo>/<nombre>"`. Un mundo solo escribe las
  suyas. Las marcas son números; un logro se da una sola vez.
- `esperar` (0-300 s) pausa solo esa secuencia. Límites de una implementación: 100 secuencias a la vez, 400
  acciones por segundo, 50 enemigos creados por eventos vivos a la vez (no reaparecen solos).
- `inicio` se dispara al arrancar el mundo; `cada`, cada `segundos` (≥ 1) desde el arranque.

## Terreno

`terreno` (opcional) es un suelo esculpido: una rejilla de alturas.

| Campo | Qué es |
|---|---|
| `celdas` | Cuadros por lado, entero de 2 a 128 |
| `paso` | Metros por cuadro, de 0,25 a 8 (por defecto 1) |
| `centro` | Centro del terreno, `[x, y, z]` (por defecto `[0, 0, 0]`) |
| `alturas` | `(celdas+1)²` números entre -100 y 200, fila por fila (z, luego x). Sin ella, el terreno es plano |
| `color`, `color_alto` | Color de lo bajo y de lo alto (se mezclan según la altura) |

Cada cuadro son dos triángulos, `((i,j),(i+1,j),(i,j+1))` y `((i+1,j),(i+1,j+1),(i,j+1))`: la malla, el choque de
Godot y el servidor en Rust calculan así la misma altura en cualquier punto.

## Recursos

Los archivos de un mundo `X.seed` están en la carpeta `X/`, a su lado. Límites: 64 recursos, 64 MB en total,
16 MB por modelo, 8 MB por textura o sonido, texturas de hasta 2048 px de lado. Los modelos glTF binarios no
pueden apuntar a archivos externos (`uri`) y tienen límites de nodos (2000), mallas (200), materiales (200),
imágenes (64, PNG o JPEG de hasta 4096 px) y vértices (600 000). Ver también `protocolo.md` (reparto por la red).
