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
| Bloques | `id` únicos. `textura` es un recurso de tipo `textura`. `acabado` (opcional): `piedra`, `ladrillo`, `madera`, `baldosa`, `metal`, `cesped`, `arena` o `nieve` (texturas generadas por el motor que se multiplican por el color) |
| NPC | `estilo` (opcional): `npc` (aldeano), `mago`, `guardia` o `comerciante` |
| Recursos | `modelos[].recurso`, `tipos_enemigo[].modelo` y `npcs[].modelo` son de tipo `modelo`; `musica` y la acción `sonido`, de tipo `sonido`. `archivo` es solo un nombre (sin carpetas ni `..`) con extensión acorde: modelo `glb`; textura `png`, `jpg`, `jpeg`; sonido `ogg`, `wav`, `mp3`; wasm `wasm` (código avanzado, solo del servidor: [wasm.md](wasm.md)) |
| Eventos | `zona` existe en `zonas`; `enemigo` en `tipos_enemigo`; `objeto` en el catálogo; `npc` en `npcs`; `variable` declarada en `variables`; `*_bloque` es un `id` de bloque; `aparecer_enemigo` un tipo; `cambiar_entidad` el `id` de una entidad y sus `componentes` válidos ([entidades.md](entidades.md)). Las acciones de jugador (`dar_objeto`, `quitar_objeto`, `dar_experiencia`, `restaurar`, `danio`, `teletransportar`, `marca`, `logro`, `sumar_puntos`, `poner_equipo`) no valen en `inicio`, `cada`, `ronda_empieza` ni `ronda_termina`. La sección `partida` (equipos, rondas, HUD) se revisa como dice [partida.md](partida.md) |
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

Cada mundo puede decir además, en la sección **`conversion`** (S28), cómo cuenta aquí lo que trae un personaje de
otros mundos. El personaje **no cambia** (su nivel universal, su experiencia y su inventario siguen igual): solo se
ve y se usa distinto mientras está en este mundo.

```json
"conversion": {
  "nivel": "min(nivel, 10)",
  "objetos": { "espada_solar": "espada_hierro", "tonico_lunar": "pocion" },
  "avatares": false
}
```

| Parte | Qué hace |
|---|---|
| `nivel` | Fórmula ([formulas.md](formulas.md)) que solo puede usar `nivel` (el universal): da el nivel con que cuenta **en este mundo** para sus estadísticas, redondeado y entre 1 y 1000. Sirve para un mundo de principiantes (`min(nivel, 10)`), uno que reparte la ventaja (`nivel / 2`) o uno donde todos empiezan iguales (`1`). La experiencia ganada aquí sigue sumando al nivel universal |
| `objetos` | Hasta 100 equivalencias `"objeto de otro mundo": "objeto de este mundo"`: aquí aquel funciona **como** este (se equipa, se usa y da lo mismo); entra al catálogo del mundo con `equivale_a`. El de otro mundo no puede existir ya aquí, y el de este mundo sí tiene que existir |
| `avatares` | `false`: este mundo usa su propia apariencia y no muestra los avatares propios (VRM) de los jugadores (por defecto, `true`) |

Al llegar, el jugador ve lo que se convirtió («En este mundo tu nivel 23 cuenta como nivel 10.», «Aquí tus objetos
de otros mundos funcionan así: espada_solar → Espada de hierro.», «Este mundo usa su propia apariencia…»). Lo
mismo en Godot (`core/conversion.gd`) y en Rust (`conversion.rs`): casos compartidos en
[`casos_conversion.json`](casos_conversion.json) (regenerar con `GENERAR_CASOS_CONVERSION=1 cargo test conversion`).

| Error | Mensaje |
|---|---|
| No es un objeto | `conversion: debe ser un objeto { }` |
| Una parte que no existe | `conversion: tiene una parte desconocida 'X' (hay: avatares, nivel, objetos)` |
| `nivel` con otra variable | `conversion: 'nivel' solo puede usar la variable 'nivel' (usa 'X')` |
| Un objeto que ya es de este mundo | `conversion: el objeto 'X' ya existe en este mundo (no hace falta convertirlo)` |
| Un equivalente que no existe | `conversion: 'X' se convierte en 'Y', que no es un objeto de este mundo` |

## Eventos

`cuando`, filtros (`zona`, `enemigo`, `objeto`, `npc`, `segundos`), `si`, `una_vez` (en todo el mundo),
`una_vez_por_jugador`, `espera` (segundos por jugador antes de repetir) y `hacer` (1 a 20 acciones, en orden).
En lugar de `hacer`, un evento puede llevar `codigo`: un texto con el **código Semilla** (condiciones, bucles,
variables locales y las mismas acciones), definido en [codigo.md](codigo.md). Un evento tiene uno de los dos.

- **Variables de `si` y de los valores**: `jugadores`, `mundo.V` (declaradas en `variables`) y, en eventos con
  jugador: `jugador.nivel`, `jugador.X`, `jugador.X_actual`, `jugador.logros`, `objeto.ID` (cantidad en el
  inventario), `marca.M`, y el **pasaporte**: `pasaporte.MUNDO.MARCA`, `visitado.MUNDO`, `logro.MUNDO.ID`.
- `mensaje`: hasta 300 caracteres; `{jugador}` y `{VARIABLE}` (cualquiera de las anteriores) se rellenan.
- `marca` y `logro` se guardan en el personaje con la clave `"<id del mundo>/<nombre>"`. Un mundo solo escribe las
  suyas. Las marcas son números; un logro se da una sola vez.
- `esperar` (0-300 s) pausa solo esa secuencia. Límites de una implementación: 100 secuencias a la vez, 400
  acciones por segundo, 50 enemigos creados por eventos vivos a la vez (no reaparecen solos).
- `inicio` se dispara al arrancar el mundo; `cada`, cada `segundos` (≥ 1) desde el arranque.
- `romper_voxel` y `poner_voxel` (mundos de cubos, [voxeles.md](voxeles.md)): cuando un jugador rompe o pone un
  cubo; `material` (opcional) filtra por material; valen `voxel_x`, `voxel_y`, `voxel_z` y `voxel_material`.
- `ronda_empieza` y `ronda_termina` (mundos con `partida`, [partida.md](partida.md)): al empezar cada ronda (la
  primera, justo después de `inicio`) y al terminar; en `ronda_termina` vale `ganador_equipo`.
- `cambiar_entidad` (desde S17): `{"cambiar_entidad": "<id de entidad>", "componentes": {componente: {campo: valor}}}`
  cambia componentes de una entidad del mundo (campo por campo; `null` quita un campo). Los jugadores cercanos
  reciben solo lo que cambió. En `codigo` se escribe `cambiar_entidad("id", "componente.campo", valor)`.
- `crear_entidad` (desde S18): `{"crear_entidad": "<tipo>", "pos": [x, y, z]}` (números o fórmulas) crea una entidad
  de ese tipo; como mucho 100 creadas así vivas a la vez, y no reaparecen. `borrar_entidad`: `{"borrar_entidad":
  "<id>"}` la quita sin soltar nada y no vuelve.
- Los tipos de entidad pueden tener su propio código (`tipos_entidad.X.codigo`), ver [codigo.md](codigo.md).

## Tipo de juego y mecánicas

`juego` (opcional) dice qué clase de juego es el mundo. Los dos servidores (Godot y Rust) aplican **las mismas
cuentas** (`semilla/core/tipo_juego.gd` y `servidor/cardinal/src/tipo_juego.rs`, con las mismas pruebas).

| Campo | Valores | Por defecto | Qué hace |
|---|---|---|---|
| `vista` | `3d`, `2.5d`, `2d` | `3d` | En 2D todos se mueven solo en x (y saltan) en el plano z del punto de aparición |
| `camara` | `tercera_persona`, `primera_persona`, `isometrica`, `cenital`, `lateral` | según la vista | En 2D siempre `lateral`; en 2.5D, `isometrica`. Solo cambia lo que ve cada jugador |
| `mapa.tipo` | `abierto`, `cerrado` | `abierto` | Cerrado: muros invisibles en `centro ± tamano/2` (por defecto `[0, 0]` y `[200, 200]`) |
| `modo` | `un_jugador`, `cooperativo`, `mmorpg`, `jcj` | `mmorpg` | Cupo 1, 8, 200 y 32 (o `max_jugadores`, de 1 a 500). En `jcj` el ataque básico y las habilidades también golpean a otros jugadores |
| `fisica.gravedad` | 0,5 a 40 m/s² | 9,8 | |
| `fisica.doble_salto` | sí/no | no | Un segundo salto en el aire (al volver a pulsar) |
| `fisica.control_aire` | 0 a 1 | 1 | Menos de 1: en el aire cuesta cambiar de dirección |
| `dibujo` | `normal`, `plano` | `normal` | Solo cambia cómo se ve en el cliente. `plano`: colores planos con contorno de tinta, sin sombras, cámara lateral ortográfica (sin perspectiva) y colinas de fondo con paralaje; pensado para `vista: 2d` |
| `interes` | 0 o 10 a 2000 m | 80 | Cada jugador recibe solo lo que está a menos de esto (ver `protocolo.md`); 0 = todo el mundo |
| `luz.ciclo`, `luz.duracion`, `luz.hora` | sí/no; 30 a 86400 s; 0 a 24 | no; 600; 12 | Día y noche. La hora sale del reloj (`hora + (unix mod duracion)/duracion × 24`): todos ven la misma sin que el servidor la mande |

Un **bloque** con `mecanica` es una zona. Las sólidas (`hielo`, `trampolin`) se pisan; las demás se atraviesan.
Se mide en los pies + 0,5 m, en la caja del bloque (girada en y); la superficie, a ±0,15 m de la cara de arriba.

| `mecanica` | Parámetro (por defecto, rango) | Efecto |
|---|---|---|
| `agua` | | Fluido: gravedad × 0,25, se hunde a 2,5 m/s como máximo, salto = subir a 3,5 m/s, avanza al 55 % |
| `lava` | `danio` (12; 0-1000) por segundo | Fluido y quita vida |
| `hielo` | | Al pisarlo, la velocidad se acerca a la deseada con agarre 1,5 (resbala) |
| `trampolin` | `fuerza` (14; 1-60) | Al caer encima, sale hacia arriba a esa velocidad |
| `viento` | `empuje` (`[0, 14, 0]`; cada eje −60 a 60) | La parte horizontal se suma a la velocidad; la vertical es una aceleración |
| `gravedad` | `factor` (0,25; −2 a 4) | Multiplica la gravedad dentro (negativa: hacia arriba) |
| `escalera` | | Sin gravedad: sube a 3 m/s pulsando salto o una dirección; si no, baja a 1 m/s |
| `curacion` | `cura` (10; 0-1000) por segundo | Recupera vida |

Si el bloque tiene `id`, los eventos `ocultar_bloque`, `mostrar_bloque` y `mover_bloque` también apagan, encienden y mueven su zona.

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
16 MB por modelo, 8 MB por textura o sonido, 1 MB por módulo `wasm` (que se carga y revisa al arrancar), texturas de hasta 2048 px de lado. Los modelos glTF binarios no
pueden apuntar a archivos externos (`uri`) y tienen límites de nodos (2000), mallas (200), materiales (200),
imágenes (64, PNG o JPEG de hasta 4096 px) y vértices (600 000). Ver también `protocolo.md` (reparto por la red).

Un modelo colocado (`modelos[]`) puede llevar:

| Campo | Qué hace |
|---|---|
| `solido` | Si choca (por defecto no) |
| `colision` | `caja` (por defecto): una sola caja que lo contiene entero. `piezas`: una caja por cada nodo con malla del modelo (hasta 64), en el espacio del modelo; se ajusta mucho mejor a su forma (un arco deja pasar por el hueco). Godot y Rust calculan las mismas cajas |
| `animacion` | Nombre de la animación del `.glb` que se reproduce en bucle; sin él, la primera que traiga. Solo visual |
