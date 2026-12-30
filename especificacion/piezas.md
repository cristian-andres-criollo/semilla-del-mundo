# Piezas compartidas (S25)

Una **pieza** es una parte de un juego lista para usar en otro mundo: uno o más **tipos de entidad** con todo lo
que usan (objetos propios, variables del mundo, modelos, texturas, sonidos y módulos `wasm`, con sus archivos
dentro) y, si se quiere, **eventos** (un «sistema»: por ejemplo, el contador de cofres abiertos y su anuncio).
Se guarda en un archivo `.pieza`, aparece en la **Biblioteca del editor → Mis piezas**, se pasa a otra persona
como cualquier archivo y se mete en otro mundo con un clic.

Las piezas son del editor: no cambian el `.seed` ni el protocolo, y los servidores (Godot y Rust) no las ven.
Al importarla, lo que trae pasa a ser parte del mundo y se revisa con las mismas reglas que todo lo demás.
Implementación: `semilla/core/piezas.gd`; prueba: `semilla/pruebas/prueba_piezas.gd`.

## El archivo

Un JSON:

```json
{
  "formato": "semilla-pieza",
  "version": 1,
  "nombre": "Cofre con llave",
  "descripcion": "Un cofre que se abre con la llave dorada",
  "autor": "Ana",
  "tipos_entidad": {"cofre": {"componentes": {"modelo": {"recurso": "cofre"}}, "codigo": {"usar": "…"}}},
  "objetos": {"llave_dorada": {"nombre": "Llave dorada", "tipo": "consumible", "cura": 1}},
  "variables": {"abiertos": 0},
  "eventos": [],
  "recursos": {"cofre": {"tipo": "modelo", "archivo": "cofre.glb", "datos": "<el archivo en base64>"}}
}
```

| Campo | Qué es |
|---|---|
| `formato`, `version` | `"semilla-pieza"` y `1` |
| `nombre` | Lo que se ve en la Biblioteca (hasta 60 letras) |
| `descripcion`, `autor` | Opcionales (hasta 500 y 60 letras) |
| `tipos_entidad` | Como en el `.seed` ([entidades.md](entidades.md)); hasta 50 |
| `objetos`, `variables`, `eventos` | Como en el `.seed` ([mundo.md](mundo.md)); hasta 50 eventos |
| `recursos` | Como en el `.seed`, más `datos`: el archivo en base64. Se revisa igual que en el servidor (glb, imágenes, sonidos, wasm); todos juntos hasta 16 MB |

Debe tener al menos un tipo de entidad o un evento. Una sección desconocida, un nombre que no sea de minúsculas,
números y `_`, o un archivo dañado hacen que la pieza se rechace con el motivo.

## Guardar una pieza

En «Juego del mundo → Entidades», con un tipo elegido (y guardado): **Guardar como pieza**. Se lleva:

- el tipo y los tipos que su código crea con `crear_entidad("…")` (y los que crean esos, y así);
- los **objetos propios** del mundo que usa: `recogible.objeto`, `vida.soltar`, `objeto.X` en el código,
  `dar_objeto("X")` / `quitar_objeto("X")`; los objetos de siempre (poción, espada…) no hacen falta;
- las **variables** del mundo que usa (`mundo.X`), con su valor inicial;
- los **recursos**: el modelo de `modelo.recurso` y los módulos de `wasm("X", …)`, con sus archivos.

Queda en `user://piezas/<nombre>.pieza` (la carpeta se abre con **Abrir la carpeta** en la Biblioteca); ese
archivo es el que se comparte. `Piezas.exportar` también puede llevar eventos (por su número).

## Meter una pieza en un mundo

En la Biblioteca, **Mis piezas → la pieza** (o **Importar pieza…** para un archivo de otra persona). Todo entra en
un solo paso (Ctrl+Z lo quita entero) y queda elegida la herramienta Entidad con el primer tipo, lista para
ponerla con un clic. Si algo ya existe en el mundo:

| Qué | Si es igual | Si es distinto |
|---|---|---|
| Tipo de entidad | Se comparte | Entra como `nombre_2` (o la primera `nombre_N` que ya sea igual, o la primera libre); el código de la pieza que lo crea se ajusta |
| Objeto propio | Se comparte | Entra como `nombre_2`…; los componentes, el código (`objeto.X`, `dar_objeto("X")`…) y los eventos de la pieza se ajustan |
| Recurso | Se comparte (mismo tipo y mismo archivo) | Entra como `nombre_2`…; `modelo.recurso` y `wasm("X", …)` se ajustan |
| Archivo | — | Si ya hay un archivo con ese nombre y es distinto, se guarda como `archivo_2.ext` |
| Variable | Se comparte siempre, con el valor inicial del mundo | — |

Al final el mundo se revisa entero (`Mundo.validar`); si la pieza no encaja (por ejemplo, usa un objeto de
siempre que este mundo cambió), no entra nada y se dice por qué. Importar la misma pieza dos veces no duplica
nada.

## Después

Publicar piezas en la red, para que cualquiera las encuentre sin pasarse archivos, llega con el Nexus de la
Semilla (S29).
