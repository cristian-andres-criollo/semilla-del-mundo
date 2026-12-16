# Guía del creador de mundos

La Semilla es un **motor**: tú decides cómo se juega en tu mundo. Esta guía te lleva paso a paso desde una
plantilla hasta compartir tu mundo con otros. No hace falta programar: un mundo es un archivo de texto (`.seed`)
y, si quieres, una carpeta con tus modelos, texturas y sonidos.

Los comandos se escriben en una terminal **dentro de la carpeta `semilla`**. Si usas los ejecutables, cambia
`godot --path .` por `Semilla.exe` (Windows) o `./Semilla.x86_64` (Linux).

## 0. O empieza desde cero, eligiendo el tipo de juego

En **Crear → Desde cero** eliges qué clase de juego quieres y la Semilla arma un mundo base:

| Opción | Puedes elegir |
|---|---|
| Tipo de juego | **3D** (te mueves en todas las direcciones), **2.5D** (mundo 3D visto en diagonal desde arriba), **2D** (de lado, como un juego de plataformas) |
| Cámara (3D) | Tercera persona, primera persona, isométrica o cenital (desde arriba). En 2D siempre es de lado |
| Modo | **Un jugador**, **cooperativo** (hasta 8 contra los enemigos), **MMORPG** (muchos a la vez) o **jugador contra jugador** |
| Mapa | **Abierto** (sin muros; si te caes, reapareces) o **cerrado** (muros invisibles en el borde) |
| Tamaño | Pequeño (40 m), mediano (120 m) o grande (400 m) |
| Suelo (3D) | Plano, o **colinas** que luego esculpes con la herramienta Terreno |
| Gravedad | Normal (Tierra), baja (Luna), media (Marte) o alta |
| Luz | Día, atardecer, noche, o **día y noche** que cambia sola |
| Extras | Doble salto, agua para nadar, un guía y enemigos de ejemplo |

Todo se puede cambiar después en el editor: **Juego del mundo → Tipo de juego**.

### Mecánicas: agua, lava, hielo, viento...

En la Biblioteca del editor, el grupo **Mecánicas** trae piezas que cambian cómo se mueve quien las toca. Con una
pieza elegida en el mundo, el Inspector muestra su **Mecánica** y sus números:

| Pieza | Qué hace |
|---|---|
| Agua | Se nada: caes despacio, con salto subes, avanzas más lento |
| Lava | Como el agua, pero quita vida cada segundo (tú eliges cuánta) |
| Hielo | Resbala: cuesta frenar y girar |
| Trampolín | Al caer encima, rebotas hacia arriba (tú eliges la fuerza) |
| Viento | Empuja: hacia arriba (corriente para subir) o hacia un lado |
| Gravedad | Cambia la gravedad dentro: 0,25 = luna, 2 = pesada, negativa = flotas hacia arriba |
| Escalera | Se trepa con salto o avanzando; sin pulsar, bajas despacio |
| Curación | Recupera vida cada segundo (una zona segura) |

Las mecánicas funcionan igual en los dos servidores (el de Godot y el de Rust). Los detalles exactos están en
`especificacion/mundo.md`, «Tipo de juego y mecánicas».

## 1. Empieza desde una plantilla

| Plantilla | Para qué sirve |
|---|---|
| `accion` | Vida, ataque y defensa; enemigos, botín, un NPC con una misión, un portal y una habilidad (tecla 2) |
| `magia` | Maná que se regenera, poder y aguante, hechizos con las teclas 2-4, bastones y anillos |
| `exploracion` | Sin combate: busca tres gemas (zonas y marcas) para abrir la puerta del templo, todo con eventos |

```
godot --path . --headless -- --crear-mundo=mi_mundo --plantilla=magia --nombre-mundo="Mi torre"
```

El mundo queda en la carpeta de la Semilla (`mundos/mi_mundo.seed`). También puedes empezar desde el editor:
elige la plantilla en la lista de la sección «Archivo» y pulsa **Nuevo**.

## 2. Dale forma con el editor

```
godot --path . -- --editor=mi_mundo
```

Coloca bloques, enemigos, portales y el punto de aparición con el ratón; cambia el cielo; pulsa **Probar** para
jugarlo al instante (F5 vuelve al editor) y **Guardar**. Puedes editar con amigos a la vez (ver
«Editar entre varios» en el README).

### La Biblioteca

- **Construir**: piezas con su **acabado** (piedra, ladrillo, madera, baldosa, metal, césped, arena, nieve). En el
  Inspector puedes cambiar el acabado de cualquier bloque.
- **Mecánicas**: agua, lava, hielo, trampolín, viento, gravedad, escalera, curación.
- **Modelos**: 28 modelos libres (árboles, palmeras, cactus, hongos, cristales, casas, torres, arcos, estatuas,
  fuentes, tiendas, puentes, mesas, sillas, hogueras, lápidas...), o los tuyos (.glb).
- **NPC**: en el Inspector, su **estilo**: aldeano, mago (túnica y bastón), guardia (casco y lanza) o comerciante.

## 3. Cambia las reglas del juego

Abre `mi_mundo.seed` con cualquier editor de texto y busca la sección `"reglas"`. Ahí decides:

- **qué estadísticas hay** (vida, maná, energía, sigilo...) y cómo crecen con el nivel;
- **cómo se calcula el daño** y cuánta experiencia hace falta para subir;
- la velocidad, el salto, el ataque básico, **dónde se equipan los objetos** y las **habilidades** (teclas 2-9).

Las fórmulas son cuentas sencillas, por ejemplo `"max(1, atacante.poder - objetivo.aguante)"`. Todo está explicado
en el README, sección «Reglas del mundo».

## 4. Programa lo que pasa (sin código)

En el editor, **Juego del mundo → Lógica**: arrastra un bloque amarillo **«Cuando…»** (un jugador entra en una zona,
derrota a un enemigo, recoge un objeto, habla con un NPC, cada X segundos...) y suelta encima bloques verdes
**«Hacer…»** (mostrar un mensaje, dar un objeto, abrir una puerta, hacer aparecer enemigos, dar un logro...). Un
bloque azul **«Solo si…»** pone una condición (por ejemplo `jugador.nivel >= 3`). Los bloques se reordenan
arrastrándolos o con ▲ ▼. «Guardar lógica» lo revisa con las mismas reglas del juego. (La pestaña «Eventos» muestra
lo mismo como formulario.) La primera vez que abres el editor, un **tutorial** te guía paso a paso (y está en
**Archivo → Tutorial**).

Con `"eventos"` haces puertas que se abren, trampas, tesoros, enemigos que aparecen, temporizadores y misiones a tu
medida: «**cuando** pasa algo, **si** se cumple algo, **haz** esto». La plantilla `exploracion` es un buen ejemplo
para copiar. Guía completa: README, sección «Eventos».

**¿Quieres más? Escribe código.** Si la lógica crece (contar, repetir, elegir entre varios caminos), un evento
puede llevar código en español en lugar de bloques:

```
si objeto.llave >= 1 entonces
  ocultar_bloque("reja")
  esperar(5)
  mostrar_bloque("reja")
sino
  mensaje("Está cerrada. Busca la llave.")
fin
```

Son las mismas acciones de los bloques, más `si`/`sino`, `mientras`, `repetir N veces` y variables propias. No puede
romper nada: no toca archivos ni la red, y se detiene solo si da demasiadas vueltas. Guía: README, sección «Eventos
con código».

**Conecta tu mundo con otros:** un evento puede leer el *pasaporte* del jugador (lo que hizo en otros mundos):
`"si": "pasaporte.valle.llave >= 1"` abre una puerta solo a quien consiguió la llave en el mundo «valle», y la
acción `{ "logro": "heroe", "nombre": "Héroe del templo" }` le da un logro que queda en su pasaporte para siempre.
Guía: README, sección «Pasaporte universal».

## 5. Añade tus modelos, texturas y sonidos

Crea la carpeta `mundos/mi_mundo/` junto a `mi_mundo.seed`, copia ahí tus archivos (`.glb`, `.png`/`.jpg`,
`.ogg`/`.wav`/`.mp3`) y decláralos en `"recursos"`. Luego úsalos por su nombre en bloques, modelos colocados,
enemigos, NPC, música o eventos. Los jugadores los descargan solos. Guía: README, sección «Contenido propio».

## 6. Revisa tu mundo

```
godot --path . --headless -- --revisar-mundo=mi_mundo
```

Te dice si hay **errores** (el mundo no cargaría: una fórmula mal escrita, un recurso que falta...) y **avisos**
(cosas que seguramente son un descuido: un archivo que no se usa, un portal a un mundo que no tienes...).

## 7. Compártelo

```
godot --path . --headless -- --empaquetar=mi_mundo
```

Crea un solo archivo, `paquetes/mi_mundo.semilla`, con el mundo y todos sus archivos. Envíalo como quieras
(correo, una memoria USB, una página web).

Quien lo recibe lo instala desde el menú (**Instalar mundo (.semilla)**) o con:

```
godot --path . --headless -- --instalar=mi_mundo.semilla
```

El paquete **se revisa antes de instalarlo**: solo puede traer el mundo y los archivos que el mundo declara, sin
carpetas ni rutas raras, y cada archivo pasa la misma revisión que en el servidor. Si ya tienes un mundo con ese
nombre, no se reemplaza salvo que lo pidas (`--reemplazar`).

## 8. Ábrelo a otros jugadores

Lo más fácil: en el programa, **Publicar**. Tu computador queda como servidor y la Semilla le pide al router de
tu casa que abra el puerto (**UPnP**, sin configurar nada) y te dice la IP pública para compartir. Si el router no
lo permite (UPnP apagado), te lo dice: tus amigos de la misma red igual entran con tu IP de casa. Con `--sin-upnp`
no se intenta.

Si tienes un **servidor de relevo** (Ajustes → Relevo; se monta con `docker compose up relevo`), al publicar te da
un **código corto** como `SEMILLA-4F7K`: tus amigos lo escriben en **Jugar → Con un código** y entran sin IP ni
puertos, aunque el router no deje abrirlos. Marca «Mostrarlo en la lista de mundos públicos» para que aparezca en
**Jugar → Mundos públicos**.

A mano, como servidor dedicado:

```
godot --path . --headless -- --server --mundo=mi_mundo --puerto=7780
```

Comparte con tus jugadores el certificado del servidor (ver «Seguridad» en el README). Para que tu mundo forme parte
de una Semilla más grande, conéctalo a un Nexus y únelo a otros mundos con portales: cada jugador llega con su
nivel, su inventario y su avatar, y tu mundo los **convierte** a tus reglas.
