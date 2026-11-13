# Semilla del Mundo

Framework sobre Godot inspirado en "La Semilla" de SAO: una base común para crear
mundos multijugador, administrados por un servidor autoritativo ("Cardinal").

## Estado
- **Hito 1 ✅ Servidor y clientes en red**: servidor dedicado o anfitrión; los clientes solo envían su entrada y el servidor simula, valida y replica.
- **Hito 2 ✅ El mundo como datos**: los mundos son archivos `.seed` (JSON). El servidor carga uno y **se lo envía a cada cliente**, así los jugadores no necesitan tenerlo instalado.
- **Hito 3 ✅ Combate validado por Cardinal**: vida, ataque, defensa, experiencia y niveles. Los enemigos se definen en el `.seed` y su IA corre en el servidor. El cliente solo *pide* atacar: el servidor valida distancia y ritmo, y calcula el daño.
- **Hito 4 ✅ Viajar entre mundos (la conversión de la Semilla)**: cada mundo corre en su propio servidor. Tu personaje (nombre, nivel, experiencia) vive en el **Nexus** y viaja por **portales**. El nivel es universal, pero cada mundo lo **convierte** a sus propias estadísticas.
- **Hito 5 ✅ Editor de mundos dentro del juego**: crea o modifica mundos con el ratón (bloques, enemigos, portales, punto de aparición, cielo), pruébalos al instante y publícalos con cualquier servidor. Sin escribir JSON ni programar.
- **Fase A ✅ Pulido**: movimiento fluido (interpolación a 30 envíos/s), cámara en tercera persona con ratón, personajes que miran hacia donde van, animaciones de ataque, golpe y derrota, y pruebas automáticas en GitHub Actions.
- **Fase B (en curso) — Objetos e inventario ✅**: botín de enemigos y objetos en el suelo, pociones, armas y armaduras. El inventario **viaja entre mundos** y cada mundo puede **convertir** los objetos (la espada de hierro corta más en el desierto).
- **Fase B (en curso) — NPCs y misiones ✅**: personajes con diálogo (tecla **E**) que ofrecen misiones de derrotar enemigos o recolectar objetos, con recompensas de EXP y objetos. Marcadores `!` `?` `…` sobre cada NPC y seguimiento en el HUD; el progreso se guarda en el Nexus.
- **Fase B ✅ Chat y grupos**: chat en el juego (tecla **Enter**) con canal general, privado y de grupo. Forma grupos de hasta 4 jugadores: la experiencia de cada enemigo se **reparte** entre los compañeros cercanos (con un 20 % extra por compañero) y las derrotas cuentan para las misiones de todos. Panel de grupo con el nivel y la vida de cada miembro.
- **Fase D (parte 1) ✅ NPCs que conversan con IA local** (opcional): con [Ollama](https://ollama.com) en el servidor, los NPC con `personalidad` responden lo que les escribes, en personaje y sabiendo cómo van tus misiones. Sin Ollama (o si tarda o falla) responden con su diálogo fijo: el juego nunca depende de la IA.

## Estructura
```
semilla/
├── project.godot
├── main.tscn          # escena principal (todo se arma por código)
├── red/red.gd         # autoload "Red": crea servidor / cliente ENet
├── red/sincronia.gd   # ayuda para replicar propiedades
├── cardinal/          # lógica que SOLO corre en el servidor
│   ├── misiones.gd    #   aceptar, progreso y entrega de misiones
│   ├── social.gd      #   chat (validación, canales, anti-spam) y grupos
│   ├── ia.gd          #   conversación de los NPC con IA local (Ollama), opcional
│   ├── cardinal.gd    #   entradas, salidas, muertes, experiencia, reapariciones
│   └── combate.gd     #   fórmulas de daño y niveles (el balance del juego)
├── core/jugador.gd    # jugador: movimiento, ataque y estadísticas autoritativas
├── core/enemigo.gd    # enemigo definido por datos, con IA en el servidor
├── core/efectos.gd    # números de daño, destellos y ondas (solo visual)
├── core/objetos.gd    # catálogo de objetos que entienden todos los mundos
├── core/botin.gd      # objeto tirado en el suelo
├── core/mundo.gd      # lee, valida y construye mundos .seed (incluye portales)
├── nexus/nexus.gd     # personajes universales y registro de mundos en línea
├── editor/            # editor de mundos dentro del juego
├── pruebas/           # pruebas automáticas (ver más abajo)
├── mundos/            # inicio.seed, desierto.seed, ...
├── cliente/chat.gd    # ventana de chat y panel de grupo (solo muestra y envía)
└── cliente/main.gd    # menú, modos de arranque y envío del mundo
```

## Cómo ejecutarlo
Los comandos asumen que la terminal está **dentro de la carpeta `semilla`** (por eso `--path .`).

| Qué | Comando |
|---|---|
| Servidor dedicado | `godot --path . --headless -- --server` |
| Servidor con otro mundo | `godot --path . --headless -- --server --mundo=desierto` |
| Cliente con ventana | `godot --path . -- --join=127.0.0.1` |
| Servidor + jugar (anfitrión) | `godot --path . -- --host --mundo=desierto` |
| Menú (elige mundo, crea o únete) | `godot --path .` |
| Editor de mundos | `godot --path . -- --editor=inicio` (o `--editor` para uno nuevo) |

Opciones extra (después de `--`):
- `--nombre=NOMBRE`: tu personaje (3 a 16 letras, números o `_`). También se escribe en el menú.
- `--mundo=NOMBRE`: mundo de `mundos/` (por defecto `inicio`), o la ruta a un archivo `.seed`.
- `--puerto=N`: puerto UDP (por defecto 7777).
- `--ip-publica=IP`: dirección que el servidor anuncia para que otros viajen a él (por defecto `127.0.0.1`).
- `--bot`: el jugador camina solo y ataca sin parar (pruebas).
- `--bot=quieto`: el jugador se queda quieto y ataca sin parar.
- `--bot=portal`: el jugador camina hacia el portal (prueba de viajes).
- `--bot=npc`: el jugador camina hacia el primer NPC y le habla (prueba de misiones).
- `--bot=grupo`: el jugador saluda por el chat, forma grupo con otro bot y caza con él (prueba de chat y grupos).
- `--bot=ia`: el jugador camina hacia el primer NPC y le escribe con `/decir` (prueba de la IA).
- `--ia`, `--ia=URL`, `--ia-modelo=NOMBRE`, `--ia-espera=SEGUNDOS` (servidor): NPCs que conversan con IA local (ver «NPCs con IA»).
- `--diagnostico`: imprime cada segundo lo que ve esa máquina (vida, nivel, enemigos vivos).
- `--nexus=RUTA`: usa otra carpeta como Nexus (las pruebas usan una temporal para no tocar tus personajes).
- `--captura=archivo.png` (`--captura-espera=SEGUNDOS`): guarda una imagen de la pantalla y cierra el juego.
- `--salir-tras=SEGUNDOS`: se desconecta ordenadamente y cierra el juego (pruebas de guardado).
- `--abrir-inventario`: empieza con el panel de inventario abierto (capturas).

Controles: WASD o flechas para moverte (relativo a la cámara), Espacio para saltar,
**J o clic izquierdo para atacar** (ataque en área a tu alrededor, una vez cada medio segundo),
**clic derecho + arrastrar** para girar la cámara y **rueda** para acercarla o alejarla,
**1** para beber una poción, **I** para abrir el inventario (usar, equipar o quitar objetos)
y **E** para hablar con un NPC cercano.
Los objetos del suelo se recogen solos al pasar cerca.
Para detener: cierra la ventana o pulsa Ctrl + C en la terminal.

Para jugar con otra PC en la misma red, usa la IP local del servidor (`ipconfig`) y abre el puerto UDP 7777 en el firewall.

## Chat y grupos
Pulsa **Enter** para escribir (Enter envía, Esc cancela; mientras escribes el personaje no se mueve).

| Escribe | Qué hace |
|---|---|
| `texto` | Canal general: lo leen todos los jugadores de este mundo |
| `/p Nombre texto` | Mensaje privado |
| `/g texto` | Canal del grupo |
| `/invitar Nombre` | Invita a tu grupo (si no tienes, se crea contigo de líder) |
| `/aceptar` · `/rechazar` | Responde a una invitación |
| `/salir` | Deja el grupo |
| `/decir texto` | Le hablas al NPC cercano (con su diálogo abierto basta con escribir) |
| `/ayuda` | Lista de comandos |

- Cardinal valida todo: limpia el texto, recorta a 140 caracteres y frena el spam (ráfagas cortas sí, largas no). El texto de los jugadores nunca se interpreta como formato.
- Grupos de hasta 4. La experiencia de un enemigo se reparte entre los miembros vivos a menos de 25 m, con un 20 % extra por cada compañero; la derrota cuenta para las misiones de «derrotar» de todos.
- Los grupos y el chat son de cada mundo: al cruzar un portal dejas el grupo.

## NPCs con IA (opcional, Ollama)
Los NPC que tienen `personalidad` en el `.seed` pueden conversar con una IA que corre **en la PC del servidor**
(los jugadores no necesitan instalar nada). Kaede y Bran (Pradera) y Saïd (Desierto) ya la tienen.

1. Instala [Ollama](https://ollama.com) y descarga un modelo: `ollama pull llama3.1:8b`
   (en una PC sin tarjeta gráfica es lento; un modelo pequeño como `llama3.2:3b` o `qwen2.5:1.5b` responde mucho antes).
2. Arranca el servidor con `--ia`:
   ```
   godot --path . --headless -- --server --mundo=inicio --ia
   godot --path . --headless -- --server --mundo=inicio --ia --ia-modelo=llama3.2:3b --ia-espera=20
   ```
3. En el juego, acércate a un NPC y pulsa **E**; con el diálogo abierto, **Enter** y escribe. También sirve `/decir texto` en el chat.

| Opción (servidor) | Qué hace |
|---|---|
| `--ia` | Activa la IA en `http://127.0.0.1:11434` (Ollama en la misma PC) |
| `--ia=URL` | Activa la IA en otra dirección, por ejemplo `--ia=http://192.168.1.5:11434` |
| `--ia-modelo=NOMBRE` | Modelo de Ollama (por defecto `llama3.1:8b`) |
| `--ia-espera=SEGUNDOS` | Cuánto se espera una respuesta antes de usar el diálogo fijo (por defecto 8, máximo 180) |

**Cómo funciona** (`cardinal/ia.gd`)
- Cardinal comprueba que estés cerca del NPC y arma las instrucciones con su `personalidad`, su diálogo, tu nombre y nivel, cómo van tus misiones con él (`Misiones.resumen`, de solo lectura) y los últimos 3 intercambios de **tu** conversación con él.
- La IA **solo conversa**: no puede dar objetos, EXP ni aceptar o entregar misiones; eso sigue haciéndolo `misiones.gd` cuando pulsas **E**.
- **Respaldo**: sin `--ia`, si Ollama no está, falla o tarda más que `--ia-espera`, el NPC responde con su `dialogo` fijo. Al arrancar, el servidor pide a Ollama que cargue el modelo, así la primera pregunta no espera la carga.
- **Límites**: tu texto se recorta a 120 caracteres; una pregunta a la vez y como mucho una cada 2,5 s por jugador; hasta 4 peticiones simultáneas por servidor (las demás reciben el diálogo fijo); respuestas de ~110 tokens recortadas a 320 caracteres, sin saltos de línea ni formato.
- La conversación se olvida al salir del mundo.

## Viajar entre mundos
Cada mundo es un servidor distinto, con su propio puerto. Abre **tres terminales** en `semilla`:

```
godot --path . --headless -- --server --mundo=inicio --puerto=7777
godot --path . --headless -- --server --mundo=desierto --puerto=7778
godot --path . -- --join=127.0.0.1 --nombre=Kirito
```

Camina hasta el anillo brillante («→ Desierto Carmesí»). Cardinal guarda tu personaje en el Nexus
y te envía al servidor del desierto. Tu nivel se conserva, pero tus estadísticas cambian:

| Nivel 5 | Vida | Ataque | Defensa |
|---|---|---|---|
| Pradera de Inicio | 140 | 18 | 6 |
| Desierto Carmesí | 192 | 24 | 7 |

**Cómo funciona**
- **Nexus** (`nexus/nexus.gd`): guarda los personajes y qué servidor atiende cada mundo. Los servidores se anuncian cada 5 s («latido»); un mundo sin latido durante 15 s se considera apagado.
- Solo los **servidores** leen y escriben el Nexus. El cliente únicamente dice su nombre, así que no puede editar su nivel.
- Los datos están en `%APPDATA%\Godot\app_userdata\Semilla del Mundo\nexus\` (un `.json` por personaje).

**Limitaciones actuales (para hitos futuros)**
- El Nexus es una carpeta: los mundos deben correr en la **misma PC**. Para varias PCs se reemplaza `nexus.gd` por un servicio en red.
- No hay contraseñas: quien conozca un nombre puede usar ese personaje.
- Si un servidor se cierra de golpe, durante unos segundos el Nexus aún lo da por encendido. Quien viaje en ese momento verá «No se pudo conectar».

## Editor de mundos
Ábrelo desde el menú («Editor de mundos») o con `--editor=NOMBRE`.

| Herramienta (tecla) | Qué hace con clic izquierdo |
|---|---|
| **1 Bloque** | Pone un bloque apoyado sobre la superficie señalada (tamaño, color y giro en el panel; **R** gira 15°) |
| **2 Enemigo** | Pone un enemigo del tipo elegido. Hay un catálogo listo (limo, lobo, escorpión, gólem…) que se copia al mundo |
| **3 Portal** | Pone un portal hacia otro mundo (escribe el archivo de destino, por ejemplo `desierto`) |
| **4 Aparición** | Mueve el lugar donde aparecen los jugadores |
| **5 Borrar** | Borra el enemigo o portal más cercano, o el bloque señalado |

Cámara: WASD mover · Q/E bajar/subir · Shift más rápido · clic derecho + arrastrar para girar · rueda para el zoom.
**Ctrl+Z** deshace (hasta 60 pasos) · **Ctrl+S** guarda · **Probar** guarda y te mete a jugar ese mundo (**F5** vuelve al editor).

**Dónde se guarda**
- Con «Guardar en el proyecto» marcado: `res://mundos/` (junto al código; se sube a git).
- Desmarcado: carpeta del usuario (`%APPDATA%\Godot\app_userdata\Semilla del Mundo\mundos\`). Un mundo del usuario con el mismo nombre que uno del proyecto **lo reemplaza** al cargar.

Para publicar tu mundo: `godot --path . --headless -- --server --mundo=NOMBRE --puerto=7779`.

## Pruebas automáticas
Se ejecutan solas en **GitHub Actions** en cada push y Pull Request (`.github/workflows/pruebas.yml`).
Para correrlas en tu PC (desde `semilla`, con Git Bash):

```
godot --path . --headless -s res://pruebas/prueba_editor.gd
bash pruebas/prueba_red.sh
```

| Prueba | Qué comprueba |
|---|---|
| `prueba_editor.gd` | 20 casos del editor: colocar, deshacer, borrar, validar, guardar y volver a cargar |
| `prueba_red.sh` | Servidores reales y clientes bot: conexión, combate, subida de nivel, replicación, objetos (botín, equipar, pociones, objetos que viajan y se convierten), viaje de ida y vuelta entre dos mundos, guardar y reconectar, NPCs y misiones (aceptar, progreso, entregar, recolectar, recompensa), chat y grupos (canales, privados, anti-spam, invitar, EXP compartida), NPCs con IA usando un Ollama falso (`pruebas/ollama_falso.gd`: personalidad y misiones en el prompt, historial, límite, y diálogo fijo si la IA tarda, no existe o está apagada), y que no haya errores de script (48 comprobaciones) |

Ambas terminan con `RESULTADO: TODO BIEN`. Los mundos `pruebas/arena_a.seed` y `arena_b.seed` existen solo para estas pruebas.
Si `godot` no es el comando de tu PC, indica la ruta: `GODOT=/ruta/a/godot bash pruebas/prueba_red.sh`.

## Crear un mundo a mano (formato .seed v1)
También puedes copiar `mundos/inicio.seed`, cambiarle el nombre y editarlo como texto.

```json
{
  "formato": "semilla-mundo",
  "version": 1,
  "nombre": "Mi mundo",
  "cielo": { "arriba": "#3a6fb5", "horizonte": "#b7d3ee", "suelo": "#3b4a2f" },
  "sol": { "rotacion": [-50, -30, 0], "color": "#fff6e0", "energia": 1.0 },
  "aparicion": { "centro": [0, 1, 0], "radio": 4 },
  "limite_caida": -20,
  "bloques": [
    { "pos": [0, -0.5, 0], "tam": [40, 1, 40], "color": "#598c4d" },
    { "pos": [5, 0.5, -5], "tam": [2, 1, 2], "color": "#9a7f66", "giro": 45 }
  ]
}
```

| Campo | Obligatorio | Significado |
|---|---|---|
| `formato`, `version` | sí | Siempre `"semilla-mundo"` y `1` |
| `nombre` | sí | Nombre que ven los jugadores |
| `bloques` | sí | Cajas sólidas: `pos` (centro x,y,z), `tam` (ancho, alto, fondo), `color`, `giro` (grados en Y) |
| `cielo` | no | Colores del cielo |
| `sol` | no | Dirección (grados), color e intensidad de la luz |
| `aparicion` | no | Dónde aparecen los jugadores (centro y radio aleatorio) |
| `limite_caida` | no | Altura a la que Cardinal reaparece a quien cae |
| `jugador` | no | Estadísticas en nivel 1 (`vida`, `ataque`, `defensa`) y cuánto suben por nivel (`por_nivel`). Así se convierte el nivel universal en este mundo |
| `objetos` | no | Objetos propios del mundo, o cambios a los del catálogo base (ver abajo) |
| `objetos_en_suelo` | no | Objetos colocados: `{ "objeto": "pocion", "pos": [x, y, z], "reaparicion": 45 }` |
| `npcs` | no | Personajes con diálogo y misiones (ver abajo) |
| `misiones` | no | Misiones que ofrecen los NPC (ver abajo) |
| `portales` | no | Puertas a otros mundos: `{ "pos": [x, y, z], "destino": "desierto", "nombre": "Desierto Carmesí", "color": "#ff9a4d", "radio": 1.5 }` |
| `tipos_enemigo` | no | Catálogo de enemigos (ver abajo) |
| `enemigos` | no | Dónde aparece cada uno: `{ "tipo": "limo", "pos": [x, y, z] }` |

Datos útiles: un jugador mide 1.8 de alto y salta unos 1.2, así que los escalones de 1 se suben saltando.
Si el archivo tiene un error, la consola dice exactamente cuál (por ejemplo: `el enemigo 2 usa el tipo 'lobo', que no está en 'tipos_enemigo'`).

### Enemigos
```json
"tipos_enemigo": {
  "limo": {
    "nombre": "Limo", "color": "#4fc36a", "tamano": 1.0,
    "vida": 30, "ataque": 6, "defensa": 0,
    "velocidad": 2.5, "vision": 9, "experiencia": 10, "reaparicion": 8
  }
},
"enemigos": [ { "tipo": "limo", "pos": [6, 1, 6] } ]
```
`vision` = distancia a la que te detecta · `experiencia` = EXP que da al morir · `reaparicion` = segundos hasta que vuelve.
Si un enemigo se aleja más del doble de su visión desde donde apareció, deja de perseguir y regresa.

### Objetos
Catálogo base (`core/objetos.gd`), válido en todos los mundos:

| id | Tipo | Efecto |
|---|---|---|
| `pocion` / `pocion_grande` | consumible | cura 40 / 120 |
| `espada_madera` / `espada_hierro` | arma | +3 / +7 ataque |
| `armadura_cuero` / `armadura_hierro` | armadura | +3 / +6 defensa |

En el `.seed` puedes **añadir** objetos o **convertir** los existentes:
```json
"objetos": {
  "espada_hierro": { "ataque": 10 },
  "reliquia_solar": { "nombre": "Reliquia Solar", "tipo": "arma", "ataque": 18, "color": "#ffd34d" }
}
```
Botín de un enemigo: en su tipo, `"botin": [ { "objeto": "pocion", "probabilidad": 0.35 } ]`.
El inventario se guarda en el Nexus y viaja contigo. Un objeto que un mundo no conoce se conserva, pero ahí no sirve.

### NPCs y misiones
```json
"npcs": [
  { "id": "kaede", "nombre": "Anciana Kaede", "pos": [-3, 0, -6], "giro": 160, "color": "#c9a0dc",
    "dialogo": [ "¡Bienvenido a la Pradera, viajero!" ],
    "misiones": [ "plaga_de_limos" ],
    "despedida": "Gracias a ti la pradera vuelve a estar en calma." }
],
"misiones": {
  "plaga_de_limos": {
    "nombre": "Plaga de limos", "tipo": "derrotar", "objetivo": "limo", "cantidad": 3,
    "descripcion": "Derrota 3 limos y vuelve con Kaede.",
    "recompensa": { "experiencia": 40, "objetos": { "pocion": 2 } }
  }
}
```
- `tipo`: **`derrotar`** (el `objetivo` es un tipo de enemigo) o **`recolectar`** (el `objetivo` es un objeto que se entrega).
- Al hablar con un NPC (**E**): la primera vez aceptas su misión; luego ves tu progreso; cuando la cumples, al volver recibes la recompensa. Un NPC ofrece sus misiones en orden.
- `"repetible": true` permite volver a hacer una misión.
- `"personalidad"` (opcional, texto de hasta 800 caracteres): quién es el NPC y cómo habla. Solo los NPC con personalidad conversan con IA (ver «NPCs con IA»).
- Sobre cada NPC: **!** misión nueva · **?** lista para entregar · **…** en curso.
- El progreso se guarda en el Nexus por mundo (`inicio/plaga_de_limos`), así misiones de mundos distintos no se mezclan.

### Reglas de combate (cardinal/combate.gd)
- Daño = ataque − defensa (±1), mínimo 1.
- Para subir de nivel se necesitan 20 × nivel de EXP. Subir de nivel cura por completo.
- Estadística = base del mundo + (nivel − 1) × `por_nivel` del mundo (si no se indica: +10 vida, +2 ataque, +1 defensa).
- Al morir reapareces en el punto de inicio con la vida llena y 2 segundos de invulnerabilidad.

## Después de los 5 hitos: ideas para seguir
- **Nexus en red** (un pequeño servicio HTTP) para que los mundos corran en PCs distintas, con cuentas y contraseñas.
- **Edición colaborativa**: varios creadores editando el mismo mundo en vivo, validado por Cardinal.
- **Modelos 3D y avatares VRM** en lugar de cápsulas, y soporte de **realidad virtual (OpenXR)**.
