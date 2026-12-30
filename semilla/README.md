# Semilla del Mundo

**Motor** sobre Godot inspirado en "La Semilla" de SAO: una base común para crear
mundos multijugador, administrados por un servidor autoritativo ("Cardinal").
El motor no trae un juego fijo: **cada mundo define sus propias reglas** (estadísticas,
fórmulas, equipo y habilidades) y el personaje se **convierte** al viajar entre mundos.
Los mundos incluidos son ejemplos hechos con la plantilla de acción.
**¿Quieres crear un mundo?** Empieza por la [Guía del creador](GUIA_DEL_CREADOR.md).

## Estado
- **Hito 1 ✅ Servidor y clientes en red**: servidor dedicado o anfitrión; los clientes solo envían su entrada y el servidor simula, valida y replica.
- **Hito 2 ✅ El mundo como datos**: los mundos son archivos `.seed` (JSON). El servidor carga uno y **se lo envía a cada cliente**, así los jugadores no necesitan tenerlo instalado.
- **Hito 3 ✅ Combate validado por Cardinal**: vida, ataque, defensa, experiencia y niveles. Los enemigos se definen en el `.seed` y su IA corre en el servidor. El cliente solo *pide* atacar: el servidor valida distancia y ritmo, y calcula el daño.
- **Hito 4 ✅ Viajar entre mundos (la conversión de la Semilla)**: cada mundo corre en su propio servidor. Tu personaje (nombre, nivel, experiencia) vive en el **Nexus** y viaja por **portales**. El nivel es universal, pero cada mundo lo **convierte** a sus propias estadísticas.
- **Hito 5 ✅ Editor de mundos dentro del juego**: crea o modifica mundos con el ratón (bloques, enemigos, portales, punto de aparición, cielo), pruébalos al instante y publícalos con cualquier servidor. Sin escribir JSON ni programar.
- **Fase 3.1 ✅ Creador estilo Unity**: Jerarquía, Inspector, Biblioteca de piezas y herramienta Seleccionar (elegir, arrastrar, duplicar, borrar y cambiar cualquier objeto ya colocado).
- **Fase 3.2 ✅ Modelos 3D**: 28 modelos libres generados por el motor (árboles, palmeras, cactus, rocas, casas, torres, arcos, fuentes, tiendas, cofres, hogueras…), 8 acabados para los bloques y 4 estilos de NPC e importación de modelos `.glb` propios, revisados como en el servidor.
- **Fase A ✅ Pulido**: movimiento fluido (interpolación a 30 envíos/s), cámara en tercera persona con ratón, personajes que miran hacia donde van, animaciones de ataque, golpe y derrota, y pruebas automáticas en GitHub Actions.
- **Fase B (en curso) — Objetos e inventario ✅**: botín de enemigos y objetos en el suelo, pociones, armas y armaduras. El inventario **viaja entre mundos** y cada mundo puede **convertir** los objetos (la espada de hierro corta más en el desierto).
- **Fase B (en curso) — NPCs y misiones ✅**: personajes con diálogo (tecla **E**) que ofrecen misiones de derrotar enemigos o recolectar objetos, con recompensas de EXP y objetos. Marcadores `!` `?` `…` sobre cada NPC y seguimiento en el HUD; el progreso se guarda en el Nexus.
- **Fase B ✅ Chat y grupos**: chat en el juego (tecla **Enter**) con canal general, privado y de grupo. Forma grupos de hasta 4 jugadores: la experiencia de cada enemigo se **reparte** entre los compañeros cercanos (con un 20 % extra por compañero) y las derrotas cuentan para las misiones de todos. Panel de grupo con el nivel y la vida de cada miembro.
- **Fase C ✅ Nexus en red y cuentas**: el Nexus puede ser un **servicio en red** al que se conectan mundos de varias PCs (protegido con una clave). Cada personaje tiene **contraseña** (guardada con sal y hash, con bloqueo tras varios intentos fallidos). **Imagen Docker** y `docker-compose.yml` para levantar el Nexus y los mundos, y **ejecutables** de Windows y Linux generados por GitHub Actions.
- **Fase D (parte 1) ✅ NPCs que conversan con IA** (opcional): con Groq, OpenRouter o Gemini (gratis, en cadena) u [Ollama](https://ollama.com) en el servidor, los NPC con `personalidad` responden lo que les escribes, en personaje y sabiendo cómo van tus misiones. Sin Ollama (o si tarda o falla) responden con su diálogo fijo: el juego nunca depende de la IA.
- **Fase D (parte 2) ✅ Edición colaborativa**: varios creadores editan el mismo mundo en vivo. El anfitrión de la sesión valida cada cambio con las reglas del juego y lo reparte a todos; se ven los cursores y nombres de los demás, cada uno deshace solo lo suyo y el anfitrión guarda un archivo idéntico a la copia de todos (ver [Editar entre varios](#editar-entre-varios-en-red)).
- **Fase D (parte 3) ✅ Avatares VRM y realidad virtual**: cada jugador usa **su propio avatar** (archivo `.vrm`, VRM 0.x o 1.0) en lugar del personaje de siempre: lo sube al servidor, que lo **valida** y lo reparte a los demás, y se anima solo al caminar, atacar y recibir golpes. Se puede jugar con **visor de realidad virtual** (OpenXR) con los mandos (ver [Avatares](#avatares-vrm) y [Realidad virtual](#realidad-virtual-openxr)).
- **Fase F (parte 1) ✅ Reglas por mundo — la Semilla como motor**: el motor deja de imponer un juego. Cada `.seed` (formato v2) define sus **estadísticas** (vida, maná, poder… lo que quiera), sus **fórmulas** de daño y de experiencia, el ataque básico, la velocidad, sus **ranuras de equipo** y sus **habilidades** (teclas 2-9). Las fórmulas las escribe el creador y Cardinal las calcula con una calculadora segura. Al viajar, el nivel universal se **convierte** a las estadísticas del mundo de destino (ver [Reglas del mundo](#reglas-del-mundo-el-juego-lo-define-cada-mundo)).
- **Fase F (parte 2) ✅ Eventos: la lógica de cada mundo**: el creador programa su mundo **sin código**, con eventos «cuando pasa X, si se cumple Y, haz Z»: zonas, puertas que se abren, trampas, enemigos que aparecen, temporizadores, variables del mundo y marcas de cada jugador que se guardan en el Nexus (ver [Eventos](#eventos-la-lógica-de-cada-mundo)).
- **Fase F (parte 3) ✅ Contenido propio**: cada mundo trae sus **modelos 3D** (`.glb`), **texturas** (`.png`/`.jpg`) y **sonidos** (`.ogg`/`.wav`/`.mp3`) en una carpeta junto a su `.seed`. El servidor los revisa y los reparte; cada jugador los descarga una vez. Texturas en bloques, modelos colocados (sólidos o no), modelos para enemigos y NPC, música y sonidos en los eventos (ver [Contenido propio](#contenido-propio-modelos-texturas-y-sonidos)).
- **Fase F (parte 5) ✅ Pasaporte universal**: el Nexus guarda en cada personaje los **mundos visitados** y sus **logros**, y un mundo puede **reconocer lo que hiciste en otros** (una puerta que se abre con la llave que conseguiste en el mundo vecino). El comando `/pasaporte` del chat lo muestra (ver [Pasaporte universal](#pasaporte-universal-lo-que-hiciste-en-otros-mundos)).
- **Fase F (parte 4) ✅ Kit del creador**: **plantillas** de mundo (acción, magia y exploración), crear un mundo desde una plantilla (también desde el editor), **revisar** un mundo antes de publicarlo (errores y avisos), **empaquetar** un mundo con sus archivos en un solo `.semilla` e **instalar** los que te compartan, revisándolos antes. Paso a paso en la [Guía del creador](GUIA_DEL_CREADOR.md).
- **Fase G ✅ Protocolo propio**: jugadores y mundos ya no usan la red interna de Godot, sino el **protocolo abierto de la Semilla** ([especificacion/protocolo.md](../especificacion/protocolo.md)): WebSocket cifrado con TLS y mensajes JSON. Cualquier programa, en cualquier lenguaje, puede ser cliente o servidor: las pruebas lo comprueban con un cliente escrito en Python sin Godot (`pruebas/cliente_protocolo.py`).
- **S16 ✅ Entidades por componentes** (primer paso para que la Semilla sirva para **juegos de cualquier género**, ver la [hoja de ruta](../especificacion/hoja-de-ruta.md)): el creador inventa sus propias cosas (`tipos_entidad`) armadas con componentes —modelo, colisión, vida, recogible, movimiento, etiqueta— y las pone en el mundo (`entidades`). Funciona igual en el servidor de Godot y en el de Rust (ver [Entidades](#entidades-las-cosas-que-inventa-el-creador)).
- **S18 ✅ Código por entidad**: cada tipo de entidad puede tener su propio **Código Semilla** que reacciona a lo que le pasa: cuando un jugador la **usa** (E), la **toca**, le **pega**, pulsa una **tecla de acción** cerca (Z, X, C, V) o **cada** tantos segundos. El código lee su entidad (`entidad.x`, `entidad.vida`), recuerda números (`memoria.N`) y **cambia, crea y borra entidades** (`cambiar`, `cambiar_entidad`, `crear_entidad`, `borrar`, `borrar_entidad`; ahora también desde el código de los eventos). Con los mismos límites de seguridad y un tope de 100 entidades creadas por código. El editor lo escribe con colores y lo revisa marcando la línea del error. Igual en los dos servidores (ver [Código por entidad](#código-por-entidad)).
- **S17 ✅ Red general de las entidades**: cada entidad lleva sus **componentes** por la red (no una lista fija de campos): al aparecer, solo lo que difiere de su tipo, y en cada cambio, solo los campos que cambiaron. Una entidad puede tener un **nombre** (`id`) y **componentes propios** (su letrero, su color…); los eventos la cambian con `cambiar_entidad`; el componente `red` dice desde qué distancia se ve (0 = desde todo el mundo) y el interés por zonas usa una **rejilla** para no revisar las 2000 entidades por jugador. El **editor** las pone (herramienta **Entidad**, tecla 0) y las edita (tipos en «Juego del mundo → Entidades», cada una en el Inspector). Igual en los dos servidores (ver [Entidades](#entidades-las-cosas-que-inventa-el-creador)).
- **Fase E ✅ Seguridad**: las conexiones van **cifradas**: TLS entre jugadores y mundos, y HTTPS entre los mundos y el Nexus, con certificados que se crean solos. Las contraseñas y la clave del Nexus ya no viajan a la vista, y nadie puede hacerse pasar por un servidor. Además, **un personaje solo puede jugar en un mundo a la vez** (ver [Seguridad](#seguridad-cifrado-y-un-personaje-en-un-solo-mundo)).

## Estructura
```
semilla/
├── project.godot
├── main.tscn          # escena principal (todo se arma por código)
├── red/red.gd         # autoload "Red": crea el servidor o el cliente (protocolo propio, cifrado TLS)
├── red/protocolo.gd   # el protocolo de la Semilla: WebSocket + TLS + JSON (especificacion/protocolo.md)
├── red/clases.gd      # qué lleva el mensaje "aparecer" de jugadores, enemigos y objetos
├── red/aparecedor.gd  # crea entidades en el servidor y las hace aparecer en todos
├── red/certificados.gd# certificados para TLS y HTTPS (los crea si no existen)
├── red/avatares.gd    # reparto de avatares VRM: subir, validar, caché y descargar
├── red/recursos_red.gd# reparto del contenido propio de cada mundo
├── red/sincronia.gd   # ayuda para replicar propiedades
├── cardinal/          # lógica que SOLO corre en el servidor
│   ├── misiones.gd    #   aceptar, progreso y entrega de misiones
│   ├── encargos.gd    #   misiones que crea el Cardinal solo para los NPC (como encargos.rs)
│   ├── social.gd      #   chat (validación, canales, anti-spam) y grupos
│   ├── ia.gd          #   conversación de los NPC con IA (Groq → OpenRouter → Gemini → Ollama), opcional
│   ├── eventos.gd     #   la lógica programable de cada mundo (zonas, puertas, trampas...)
│   ├── cardinal.gd    #   entradas, salidas, muertes, experiencia, reapariciones
├── core/jugador.gd    # jugador: movimiento, ataque y estadísticas autoritativas
├── core/enemigo.gd    # enemigo definido por datos, con IA en el servidor
├── core/efectos.gd    # números de daño, destellos y ondas (solo visual)
├── core/objetos.gd    # catálogo de objetos que entienden todos los mundos
├── core/botin.gd      # objeto tirado en el suelo
├── core/entidades.gd # entidades por componentes: revisión del .seed (igual que entidades.rs)
├── core/entidad.gd   # una entidad del creador: modelo, colisión, vida, recogible, movimiento, etiqueta
├── core/mundo.gd      # lee, valida y construye mundos .seed (incluye portales)
├── core/reglas.gd     # las reglas de juego de cada mundo (estadísticas, fórmulas, habilidades)
├── core/formula.gd    # calculadora segura para las fórmulas que escriben los creadores
├── core/recursos.gd   # contenido propio de los mundos: revisar y construir modelos, texturas y sonidos
├── core/kit.gd        # kit del creador: plantillas, revisar, empaquetar e instalar mundos
├── plantillas/        # accion.seed, magia.seed, exploracion.seed (para empezar un mundo)
├── core/glb.gd        # revisión de archivos glTF (.glb y .vrm) que llegan de fuera
├── core/mtoon.gd     # materiales MToon (estilo anime) de los VRM: sombra de color y contorno
├── core/avatar.gd     # lee y valida archivos VRM y construye el avatar
├── core/avatar_animador.gd # anima el avatar (caminar, atacar, golpe) sin archivos de animación
├── nexus/nexus.gd     # personajes, cuentas, sesiones (un mundo a la vez) y registro de mundos
├── nexus/conexion.gd  # cómo habla Cardinal con el Nexus: carpeta local o servicio en red
├── nexus/servicio.gd  # el Nexus como servicio HTTPS para mundos en varias PCs
├── editor/            # editor de mundos dentro del juego
│   ├── editor.gd      #   herramientas, cámara e interfaz
│   ├── operaciones.gd #   cada cambio como operación: revisar, aplicar, deshacer
│   └── colaboracion.gd#   sesión de edición en red (anfitrión + invitados)
├── pruebas/           # pruebas automáticas (ver más abajo)
├── mundos/            # inicio.seed, desierto.seed, ...
├── cliente/chat.gd    # ventana de chat y panel de grupo (solo muestra y envía)
├── cliente/vr.gd      # realidad virtual: cámara del visor y mandos (OpenXR)
├── cliente/vr_mano.gd # las manos del visor: palma y dedos que se cierran con el agarre
├── cliente/vr_menu.gd # el menú de la muñeca en VR: datos, chat, inventario, frases y teclado
└── cliente/main.gd    # menú, modos de arranque y envío del mundo
```

## Cómo ejecutarlo
Los comandos asumen que la terminal está **dentro de la carpeta `semilla`** (por eso `--path .`).

| Qué | Comando |
|---|---|
| Servidor dedicado | `godot --path . --headless -- --server` |
| Servidor con otro mundo | `godot --path . --headless -- --server --mundo=desierto` |
| Cliente con ventana | `godot --path . -- --join=127.0.0.1` |
| Nexus en red (servicio) | `godot --path . --headless -- --nexus-servicio --nexus-clave=UNA_CLAVE_LARGA` |
| Servidor + jugar (anfitrión) | `godot --path . -- --host --mundo=desierto` |
| Menú (elige mundo, crea o únete) | `godot --path .` |
| Editor de mundos | `godot --path . -- --editor=inicio` (o `--editor` para uno nuevo) |
| Editar en red (anfitrión) | `godot --path . -- --editor-servidor=inicio --puerto=7780 --nombre=Ana` |
| Editar en red (unirse) | `godot --path . -- --editor-unirse=IP --puerto=7780 --nombre=Beto` |
| Crear un mundo desde una plantilla | `godot --path . --headless -- --crear-mundo=mi_mundo --plantilla=magia` |
| Revisar un mundo | `godot --path . --headless -- --revisar-mundo=mi_mundo` |
| Empaquetar un mundo para compartirlo | `godot --path . --headless -- --empaquetar=mi_mundo` |
| Instalar un mundo compartido | `godot --path . --headless -- --instalar=mi_mundo.semilla` (o el botón del menú) |

Opciones extra (después de `--`):
- `--nombre=NOMBRE`: tu personaje (3 a 16 letras, números o `_`). También se escribe en el menú.
- `--contrasena=CLAVE`: la contraseña de tu personaje (6 a 64 caracteres). También se escribe en el menú. La primera vez que entras con un nombre nuevo, esa contraseña queda guardada.
- `--mundo=NOMBRE`: mundo de `mundos/` (por defecto `inicio`), o la ruta a un archivo `.seed`.
- `--puerto=N`: puerto TCP (por defecto 7777).
- `--ip-publica=IP`: dirección que el servidor anuncia para que otros viajen a él (por defecto `127.0.0.1`).
- `--bot`: el jugador camina solo y ataca sin parar (pruebas).
- `--bot=quieto`: el jugador se queda quieto y ataca sin parar.
- `--bot=portal`: el jugador camina hacia el portal (prueba de viajes).
- `--bot=npc`: el jugador camina hacia el primer NPC y le habla (prueba de misiones).
- `--bot=grupo`: el jugador saluda por el chat, forma grupo con otro bot y caza con él (prueba de chat y grupos).
- `--bot=ia`: el jugador camina hacia el primer NPC y le escribe con `/decir` (prueba de la IA).
- `--ia`, `--ia=URL`, `--ia-modelo=NOMBRE`, `--ia-orden=…`, `--ia-espera=SEGUNDOS` (servidor): NPCs que conversan con IA; las claves de Groq, OpenRouter y Gemini van en variables de entorno (ver «NPCs con IA»).
- `--diagnostico`: imprime cada segundo lo que ve esa máquina (vida, nivel, enemigos vivos).
- `--nexus=RUTA`: usa otra carpeta como Nexus (las pruebas usan una temporal para no tocar tus personajes).
- `--nexus=https://IP:7800`, `--nexus-clave=CLAVE` y `--nexus-cert=nexus.crt`: el mundo usa un Nexus en red (ver «Nexus en red»).
- `--nexus-servicio` (`--puerto-nexus=7800`, `--nexus-cert=RUTA --nexus-llave=RUTA`, `--nexus-sin-tls`): arranca el servicio del Nexus en lugar de un mundo.
- `--cert=RUTA.crt --llave=RUTA.key` (servidor): certificado propio para el cifrado TLS (por defecto se crea uno en la carpeta de la Semilla, `tls/mundo.crt`).
- `--cert-servidor=RUTA.crt` (cliente): solo se conecta a un servidor con ese certificado.
- `--crear-certificado` o `--crear-certificado=RUTA`: crea un certificado (`RUTA.crt` y `RUTA.key`) y sale.
- `--avatar=RUTA.vrm`: tu avatar VRM (se recuerda para la próxima vez; también con el botón «Elegir avatar» del menú). `--sin-avatar` vuelve al personaje de siempre.
- `--avatares=CARPETA`: dónde se guardan los avatares descargados (por defecto `avatares/` en la carpeta de la Semilla).
- `--vr`: avisa si no hay visor de realidad virtual (el modo VR se activa con `--xr-mode on`, ver «Realidad virtual»).
- `--sin-cifrado`: sin TLS (el servidor y sus jugadores deben usarlo los dos). Solo para pruebas.
- `--captura=archivo.png` (`--captura-espera=SEGUNDOS`): guarda una imagen de la pantalla y cierra el juego.
- `--salir-tras=SEGUNDOS`: se desconecta ordenadamente y cierra el juego (pruebas de guardado).
- `--abrir-inventario`: empieza con el panel de inventario abierto (capturas).

Controles: WASD o flechas para moverte (relativo a la cámara), Espacio para saltar,
**J o clic izquierdo para atacar** (ataque en área a tu alrededor, una vez cada medio segundo),
**clic derecho + arrastrar** para girar la cámara y **rueda** para acercarla o alejarla,
**1** para beber una poción, **I** para abrir el inventario (usar, equipar o quitar objetos)
y **E** para hablar con un NPC cercano (o usar una entidad que tenga código, si no hay NPC cerca).
**Z, X, C y V** son las teclas de acción 1 a 4 (para los mundos con código de entidad; se cambian en Ajustes).
Los objetos del suelo se recogen solos al pasar cerca.
Para detener: cierra la ventana o pulsa Ctrl + C en la terminal.

Para jugar con otra PC en la misma red, usa la IP local del servidor (`ipconfig`) y abre el puerto TCP 7777 en el firewall.
El jugador necesita además el **certificado** del servidor (ver [Seguridad](#seguridad-cifrado-y-un-personaje-en-un-solo-mundo)).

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

## NPCs con IA (opcional y gratis)
Los NPC que tienen `personalidad` en el `.seed` pueden conversar con IA. La IA la usa **el servidor** (los jugadores
no necesitan nada). Kaede y Bran (Pradera) y Saïd (Desierto) ya la tienen.

Cardinal prueba una **cadena de proveedores** y pasa al siguiente si uno falla, se queda sin cupo o tarda:
**Groq → OpenRouter → Gemini → Ollama (local) → diálogo fijo**. Los tres primeros tienen plan gratis y se activan
con su clave; Ollama corre en tu PC y se activa con `--ia`.

1. **Desde la app:** **Publicar → IA de Cardinal**: pega tu clave de Groq (botón «Conseguir clave») y, si quieres,
   las de respaldo. Se guardan solo en tu PC (`user://ia.cfg`) y sirven al publicar y al jugar en tu computador.
2. **En un servidor:** variables de entorno `GROQ_API_KEY`, `OPENROUTER_API_KEY`, `GEMINI_API_KEY` (con Docker, en
   el archivo `.env`). Por ejemplo: `GROQ_API_KEY=gsk_... godot --path . --headless -- --server --mundo=inicio`
3. **Ollama local** (sin internet): instala [Ollama](https://ollama.com), `ollama pull llama3.1:8b` y arranca el
   servidor con `--ia` (en una PC sin tarjeta gráfica es lento; `llama3.2:3b` responde antes).
4. En el juego, acércate a un NPC y pulsa **E**; con el diálogo abierto, **Enter** y escribe. También sirve `/decir texto`.

| Opción (servidor) | Qué hace |
|---|---|
| `--ia` / `--ia=URL` | Añade Ollama a la cadena (por defecto `http://127.0.0.1:11434`) |
| `--ia-modelo=NOMBRE` | Modelo de Ollama (por defecto `llama3.1:8b`) |
| `--ia-orden=a,b,c` | Orden de la cadena (por defecto `groq,openrouter,gemini,ollama`) |
| `--ia-modelo-groq=…` (y `-openrouter`, `-gemini`) | Otro modelo de ese proveedor (por defecto `llama-3.1-8b-instant`, `meta-llama/llama-3.3-70b-instruct:free`, `gemini-2.5-flash`; los proveedores cambian sus modelos gratis de vez en cuando) |
| `--ia-url-groq=…` (y los demás) | Otra dirección compatible con OpenAI |
| `--ia-espera=SEGUNDOS` | Espera máxima por respuesta, para toda la cadena (por defecto 8, máximo 180) |

**Cómo funciona** (`cardinal/ia.gd`)
- Cardinal comprueba que estés cerca del NPC y arma las instrucciones con su `personalidad`, su diálogo, tu nombre y nivel, cómo van tus misiones con él (`Misiones.resumen`, de solo lectura) y los últimos 3 intercambios de **tu** conversación con él.
- La IA **solo conversa**: no puede dar objetos, EXP ni aceptar o entregar misiones; eso sigue haciéndolo `misiones.gd` cuando pulsas **E**.
- **Respaldo**: cada proveedor tiene como mucho el 60 % de la espera que queda, para que haya tiempo de probar el siguiente. Uno sin cupo (HTTP 429) se salta 60 s; con la clave rechazada, 10 min; otro fallo, 15 s. Si ninguno contesta a tiempo, el NPC responde con su `dialogo` fijo: el juego nunca depende de la IA. Si Ollama está en la cadena, al arrancar el servidor le pide cargar el modelo.
- **Límites**: tu texto se recorta a 120 caracteres; una pregunta a la vez y como mucho una cada 2,5 s por jugador; hasta 4 peticiones simultáneas por servidor (las demás reciben el diálogo fijo); respuestas de ~110 tokens recortadas a 320 caracteres, sin saltos de línea ni formato.
- La conversación se olvida al salir del mundo.

## Viajar entre mundos
Cada mundo es un servidor distinto, con su propio puerto. Abre **tres terminales** en `semilla`:

```
godot --path . --headless -- --server --mundo=inicio --puerto=7777
godot --path . --headless -- --server --mundo=desierto --puerto=7778
godot --path . -- --join=127.0.0.1 --nombre=Kirito --contrasena=TuClave
```

Camina hasta el anillo brillante («→ Desierto Carmesí»). Cardinal guarda tu personaje en el Nexus
y te envía al servidor del desierto.

**Publicar mi mundo.** En el menú, elige un mundo y pulsa «Publicar mi mundo»: el juego arranca el servidor de Rust
que viene a su lado en el paquete (el Cardinal autónomo, con su Nexus en una carpeta), crea su certificado la primera
vez, entras a jugar y se abre la carpeta del certificado `mundo.crt` para compartirlo. Lo que escribe el servidor sale
en la consola del juego («[Servidor] ...»), y al cerrar el juego se detiene en orden. Los datos quedan en
`user://publicar/<mundo>/`. Sin ventana: `--publicar=MUNDO [--puerto=N] [--servidores=CARPETA]`.

**Explorar mundos.** En el menú, escribe la dirección del Nexus de una Semilla (`https://IP:7800`) y pulsa
«Explorar mundos»: aparecen sus mundos en línea y los de sus Semillas amigas, con cuántos juegan. Elige uno y entras
(con tu nombre y contraseña de esa Semilla). Solo necesitas el certificado de ese Nexus (en `tls/confianza.crt` o con
`--directorio-cert=nexus.crt`); el de cada mundo lo da el directorio. Sin ventana:
`--explorar=https://IP:7800 --explorar-entrar=mundo@semilla`. Ver [federacion.md](../especificacion/federacion.md). Tu nivel se conserva, pero tus estadísticas cambian:

| Nivel 5 | Vida | Ataque | Defensa |
|---|---|---|---|
| Pradera de Inicio | 140 | 18 | 6 |
| Desierto Carmesí | 192 | 24 | 7 |

**Cómo funciona**
- **Nexus** (`nexus/nexus.gd`): guarda los personajes y qué servidor atiende cada mundo. Los servidores se anuncian cada 5 s («latido»); un mundo sin latido durante 15 s se considera apagado.
- Solo los **servidores** leen y escriben el Nexus. El cliente únicamente dice su nombre y su contraseña, así que no puede editar su nivel.
- Los datos están en `%APPDATA%\Godot\app_userdata\Semilla del Mundo\nexus\` (un `.json` por personaje).

**Mundos que se caen y mundos en otras PCs**
- Si un servidor se cierra de golpe, el Nexus lo nota en cuanto se salta un latido (unos 6 s): comprueba su puerto y,
  si ya nadie escucha, lo quita de la lista y libera las sesiones de sus jugadores, que pueden entrar en otro mundo enseguida.
- Para viajar entre mundos de **PCs distintas** no hace falta compartir certificados: cada mundo anuncia el suyo al
  Nexus y el viaje se lo entrega al jugador.

## Nexus en red y cuentas
Por defecto el Nexus es una carpeta de tu PC, así que todos los mundos deben correr en ella.
Con el **servicio del Nexus**, mundos de varias PCs comparten los mismos personajes:

```
# PC del Nexus (puerto TCP 7800; solo los servidores de mundo deben poder llegar a él)
godot --path . --headless -- --nexus-servicio --nexus-clave=UNA_CLAVE_LARGA
#   La primera vez crea su certificado en la carpeta del Nexus: tls/nexus.crt.
#   Copia ese archivo (es público) a cada PC de mundo.

# Cada PC de mundo (la IP pública es la que usarán los jugadores al viajar)
godot --path . --headless -- --server --mundo=inicio --puerto=7777 --ip-publica=IP_DE_ESTA_PC --nexus=https://IP_DEL_NEXUS:7800 --nexus-cert=nexus.crt --nexus-clave=UNA_CLAVE_LARGA
godot --path . --headless -- --server --mundo=desierto --puerto=7778 --ip-publica=IP_DE_ESTA_PC --nexus=https://IP_DEL_NEXUS:7800 --nexus-cert=nexus.crt --nexus-clave=UNA_CLAVE_LARGA
```

- **La clave del Nexus** solo la conocen los servidores de mundo: un mundo sin ella no puede leer personajes ni anunciarse.
- **Cuentas:** cada personaje tiene contraseña. El Nexus guarda solo un hash con sal (nunca la contraseña), y tras 5 intentos fallidos bloquea ese nombre 30 segundos. Los mundos nunca reciben el hash.
- **Personajes antiguos** (creados antes de las cuentas, como los de tu PC): la primera contraseña con la que entres queda guardada.
- **El anfitrión** (opción «Crear mundo» del menú, o `--host`) entra sin contraseña: su PC es el propio servidor.
- **Cifrado:** la contraseña viaja del jugador al mundo cifrada con TLS, y la clave del Nexus y los personajes viajan del mundo al Nexus por HTTPS (ver «Seguridad»).
- **Un personaje, un mundo:** el Nexus sabe en qué mundo juega cada personaje y no deja entrar con él en otro a la vez.

## Avatares VRM
Cada jugador puede verse con **su propio avatar 3D** en lugar del personaje de siempre (un muñeco de piezas animado, del color del jugador). Sirve cualquier
archivo **`.vrm`** (VRM 0.x o 1.0), por ejemplo uno creado gratis con [VRoid Studio](https://vroid.com/studio).

- **Elegirlo**: botón **«Elegir avatar (.vrm)»** del menú, o `--avatar=mi_avatar.vrm`. Se recuerda para la
  próxima vez. «Quitar» (o `--sin-avatar`) vuelve a la cápsula.
- **Cómo llega a los demás**: al entrar en un mundo, tu juego envía la **huella** (SHA-256) del avatar. Si el
  servidor no lo tiene, se lo sube en trozos; el servidor lo **revisa** y lo reparte a los demás jugadores,
  que lo descargan una sola vez (queda en su caché). Al viajar a otro mundo se sube a ese servidor si no lo tenía.
  Mientras tanto se sigue jugando con normalidad: los trozos van con confirmación para no frenar el juego.
- **Revisión** (en el servidor y otra vez en cada jugador antes de abrirlo): máximo 32 MB, solo glTF binario con la
  extensión VRM y los huesos principales del cuerpo, sin enlaces a archivos externos, hasta 600 000 vértices,
  64 imágenes PNG o JPEG de hasta 4096 píxeles de lado, y límites de nodos, mallas y materiales. Un archivo que no
  pasa se rechaza con un aviso y ese jugador se ve con su cápsula.
- **Se anima solo**: brazos a los costados, pasos al caminar, brazo hacia adelante al atacar y un retroceso al
  recibir un golpe (`core/avatar_animador.gd`; funciona con cualquier VRM porque cada giro se calcula en el
  espacio del modelo).
- El avatar solo cambia **cómo te ves**: la colisión sigue siendo la misma para todos (nadie gana ventaja con un
  avatar más pequeño). El tamaño se ajusta entre 1,3 y 2 m.
- **Pelo y ropa con movimiento**: los «huesos elásticos» del VRM (VRMC_springBone en 1.0, secondaryAnimation en
  0.x) se simulan con el motor y chocan con las esferas del avatar; en calidad baja quedan quietos (ahorra CPU).
- **Cara con vida**: si el VRM trae expresiones (en 1.0 o 0.x), el avatar parpadea solo, mueve la boca cuando su
  jugador escribe en el chat (siguiendo sus vocales a, e, i, o, u si el VRM trae esas formas; los avatares a menos
  de 10 m giran la cabeza hacia quien habló, como mucho 65°, y si traen huesos de ojos estos completan hasta 25° más), sonríe al subir de nivel, pone cara de enojo al atacar, de sorpresa al recibir un golpe
  y triste (con los ojos cerrados) al caer. Las que el VRM no traiga simplemente no se usan (en 0.x no hay sorpresa).
- **Estilo anime (MToon)**: los materiales MToon del VRM (VRMC_materials_mtoon en 1.0, `VRM/MToon` en 0.x) se
  dibujan como en su programa de origen (`core/mtoon.gd`): la sombra con **el color que eligió el autor** (no negra),
  el paso luz → sombra con su dureza, la **textura de sombra** si la trae, el brillo **MatCap** (el reflejo de «esfera» del pelo y la ropa), el brillo del borde, la emisión y el **contorno** (en metros o en proporción
  a la pantalla, con su color). El grosor del contorno tiene un máximo (5 cm o 5 % de la pantalla) y cada número se
  recorta a un rango seguro. En calidad baja no se dibuja el contorno (es una pasada más por malla). Funciona igual
  en el modo de dibujo normal y en el liviano.
- **Limitaciones**: de MToon no se usan todavía las texturas de borde y de grosor del contorno ni las UV
  animadas. Un servidor guarda hasta 512 MB de avatares y borra los más viejos que no estén en uso.

## Realidad virtual (OpenXR)
Se puede jugar con un **visor** en PC: Quest (con Link o Air Link), Index, Vive, Pico, Windows MR… cualquiera que
funcione con OpenXR (SteamVR, Meta Quest Link, etc.). Con el visor conectado y su programa abierto:

```
godot --path . --xr-mode on -- --join=IP --nombre=TuNombre --contrasena=TuClave
```

`--xr-mode on` es una opción de Godot (va **antes** de `--`). Con los ejecutables:
`Semilla.exe --xr-mode on -- --join=IP ...`. Si no hay visor, el juego avisa y sigue en la pantalla.

| Mando | Acción |
|---|---|
| Stick izquierdo | caminar (hacia donde miras) |
| Stick derecho | girar de 30 en 30 grados |
| Gatillo derecho | atacar (en Inventario, Frases y Teclado: usar el objeto, decir la frase o pulsar la tecla) |
| Stick derecho arriba/abajo | elegir en Inventario, Frases y Teclado (en el Teclado, también de lado a lado) |
| Botón A | saltar |
| Botón B | hablar con el NPC cercano (y cerrar lo que dice) |
| Botón X | cambiar la pestaña del menú de la muñeca |
| Gatillo izquierdo | beber una poción |
| Agarre (grip) | cerrar la mano |

- Ves en **primera persona**. En tu **mano izquierda** llevas un menú con cinco pestañas
  (`cliente/vr_menu.gd`): **Datos** (nivel, vida, ataque, defensa), **Chat** (los últimos 8 mensajes, con el canal),
  **Inventario** (equipar, quitar o usar objetos), **Frases** rápidas y un **Teclado** para escribir cualquier
  mensaje (letras, ñ, tildes, ¿¡, Mayús para la siguiente letra, Borrar y Enviar; hasta 140 letras). En el
  Teclado el stick derecho no gira: se mueve por las teclas. También se puede **apuntar con el mando derecho**: sale
  un rayo, lo apuntado (fila o tecla) queda elegido y el gatillo lo confirma.
- Lo que dice un NPC, y la pista «Hablar con…», **flota delante de ti** y se lee aunque haya una pared.
- Los demás te ven con tu avatar (o tu cápsula) como siempre: para el servidor eres un jugador normal.
- **Limitaciones**: en el visor no se pueden abrir las ventanas del menú (úsalos desde la pantalla antes o después); no se puede caminar físicamente por la habitación para mover al personaje (se camina con el stick);
  no hay versión para Quest sin PC.
- Probado con **Monado** (un visor simulado, en las pruebas automáticas): entra en modo VR, sigue la cabeza y
  juega en un servidor. **No se ha probado con un visor real ni con mandos reales.**

## Seguridad: cifrado y un personaje en un solo mundo
**Cifrado entre jugadores y mundos (TLS).** Jugadores y mundos hablan el [protocolo propio de la
Semilla](../especificacion/protocolo.md) (WebSocket + JSON) cifrado con TLS. Cada servidor de mundo cifra la conexión con un
certificado. Si no le das uno, la primera vez crea uno autofirmado en la carpeta de la Semilla
(`tls/mundo.crt` y `tls/mundo.key`; en Windows, `%APPDATA%\Godot\app_userdata\Semilla del Mundo\tls\`)
y en la consola muestra su ruta y su **huella** (SHA-256).

- El **`.crt` es público**: dáselo a tus jugadores. La **`.key` es secreta**: no la compartas ni la subas al repositorio.
- El jugador **solo se conecta a servidores cuyo certificado tiene**. Así nadie puede hacerse pasar por
  tu servidor para robar contraseñas. Puede guardarlo de tres formas:
  - en el juego, **Ajustes → Certificados de servidores → «Agregar certificado (.crt)…»** (ahí también se ven, se
    quitan y se olvidan los mundos en los que ya confió al entrar), o
  - copiarlo a su carpeta de la Semilla como `tls/confianza.crt` (puede pegar ahí varios certificados, uno tras otro), o
  - arrancar con `--cert-servidor=mundo.crt` (entonces solo confía en ese).
- En la misma PC no hace falta nada: el cliente confía en el certificado de los servidores de esa PC.
- **Varios mundos en varias PCs:** crea un certificado una vez y úsalo en todas, así el jugador necesita uno solo:
  ```
  godot --path . --headless -- --crear-certificado=semilla      # crea semilla.crt y semilla.key
  godot --path . --headless -- --server --mundo=inicio --cert=semilla.crt --llave=semilla.key
  ```
- Si el jugador no tiene el certificado, el juego lo avisa y dice dónde copiarlo. Si tiene uno equivocado verá «No se pudo conectar».
- `--sin-cifrado` (en el servidor y en sus jugadores) desactiva el cifrado. Solo para pruebas.
- El cliente siempre comprueba el certificado (no hay modo «cifrar sin comprobar»), por eso el jugador lo necesita.
- La edición colaborativa (editor en red) habla también el protocolo propio, con sus propios mensajes
  ([especificacion/editor.md](../especificacion/editor.md)): WebSocket + TLS, con los mismos certificados.

**Cifrado entre mundos y Nexus (HTTPS).** El servicio del Nexus crea su certificado en su carpeta
(`tls/nexus.crt`) o usa uno propio con `--nexus-cert=RUTA --nexus-llave=RUTA`. Cada mundo se conecta con
`--nexus=https://IP:7800 --nexus-cert=nexus.crt` (una copia del `.crt` del Nexus). Si el certificado no
coincide, el mundo avisa «El certificado del Nexus no es el esperado». Con un certificado reconocido
(por ejemplo de Let's Encrypt) no hace falta `--nexus-cert`. `--nexus-sin-tls` en el servicio vuelve al HTTP sin cifrar.

**Un personaje en un solo mundo a la vez.** Al entrar en un mundo, el Nexus apunta en qué mundo juega
ese personaje (su «sesión») y rechaza entrar con él en otro: «'Kirito' ya está jugando en otro mundo».
- Al salir del juego, la sesión queda libre. Al **viajar** por un portal, pasa directamente al mundo de
  destino: mientras viaja nadie puede entrar con su personaje.
- Solo el mundo donde juega puede **guardar** su progreso: un servidor viejo o colgado no puede pisar lo que ganaste en otro mundo.
- Cada mundo renueva las sesiones de sus jugadores cada 5 s. Si un mundo se apaga de golpe, sus sesiones
  caducan en 20 s y esos jugadores pueden volver a entrar en cualquier mundo.
- Se comprueba después de la contraseña: nadie puede averiguar dónde juega otro sin saber su contraseña.

## Docker y ejecutables
**Docker** (en la raíz del repositorio): una imagen con los **servidores de Rust, sin Godot** (`semilla-cardinal` y
`semilla-nexus`, ver [servidor/](../servidor/README.md)), que sirve tanto para el Nexus como para un mundo y trae los
mundos de `semilla/mundos`. Si prefieres los servidores de Godot, usa `Dockerfile.godot`.

```
cp .env.ejemplo .env        # y cambia NEXUS_CLAVE (y IP_PUBLICA si juegan desde otras PCs)
docker compose up -d --build
```

Levanta el Nexus y dos mundos (pradera en el puerto TCP 7777 y desierto en el 7778) que lo comparten.
Los personajes se guardan en el volumen `datos-nexus`. Antes, un servicio `certificados` crea una sola vez
los certificados del cifrado en el volumen `certificados` (los dos mundos usan el mismo). Dale a tus
jugadores el certificado de los mundos y se unen con `--join=IP_PUBLICA`. Para servir un mundo propio, cópialo a
`semilla/mundos/` (con su carpeta de recursos) antes de construir la imagen:

```
docker compose cp inicio:/home/semilla/certificados/mundo.crt .
```

**Ejecutables:** el flujo `.github/workflows/publicar.yml` exporta el juego para **Windows** y **Linux**
y comprueba que el ejecutable de Linux arranca un mundo. Se ejecuta a mano desde la pestaña *Actions*
(«Publicar» → *Run workflow*) o al crear una etiqueta `v*` (por ejemplo `v0.3.0`), que además crea una
versión en GitHub con los archivos adjuntos. Con los ejecutables no hace falta instalar Godot:
`Semilla.exe -- --join=IP --nombre=TuNombre --contrasena=TuClave` (o sin opciones para ver el menú).

## Tipo de juego y mecánicas

Cada mundo elige qué clase de juego es (sección `"juego"` del `.seed`): **2D, 2.5D o 3D**; cámara en tercera o
primera persona, isométrica, cenital o lateral; **mapa abierto o cerrado**; **un jugador, cooperativo, MMORPG o
jugador contra jugador**; gravedad, doble salto, control en el aire y **día y noche**; y el **dibujo plano** para 2D
(colores planos con contorno, cámara sin perspectiva y fondo con paralaje). Los bloques pueden tener una
**mecánica**: agua, lava, hielo, trampolín, viento, gravedad, escalera o curación. Se eligen al **crear desde cero**
(Crear → Desde cero), en la Biblioteca y el Inspector del editor, y en **Juego del mundo → Tipo de juego**. Ver la
[guía del creador](GUIA_DEL_CREADOR.md) y `especificacion/mundo.md`. Pruebas: `pruebas/prueba_tipo_juego.gd` (los
mismos casos que en Rust) y `pruebas/prueba_mecanicas.sh` (un juego 2D real en los dos servidores).

## Editor de mundos (estilo Unity)
Ábrelo desde el inicio (**Crear**) o con `--editor=NOMBRE`. La ventana se parece a la de Unity:

| Parte | Para qué sirve |
|---|---|
| **Barra de arriba** | Archivo (nuevo, desde plantilla, abrir, guardar, salir), Deshacer, las herramientas, **▶ Probar**, **▶ Probar aquí**, «Juego del mundo…» y «Editar en grupo…» |
| **Jerarquía** (izquierda) | Todo lo que hay en el mundo, por grupos (bloques, enemigos, portales, personajes, aparición), con buscador. Clic: lo selecciona; doble clic: la cámara va hacia él |
| **Vista** (centro) | El mundo en 3D |
| **Inspector** (derecha) | Los datos de lo seleccionado para cambiarlos: posición, tamaño, giro, color, nombre para los eventos y textura de un bloque; tipo de un enemigo; destino, texto, color y radio de un portal; nombre, diálogo y personalidad de un personaje. Sin nada seleccionado: los ajustes del mundo (nombre, archivo, cielo) |
| **Biblioteca** (abajo) | Piezas listas: suelo, camino, muro, columna, escalón, plataforma, caja, agua, lava, techo; **modelos 3D** (pino, árbol, arbusto, roca, tronco, flores, casa, torre, pozo, valla, puente, barril, cofre, farola, cartel, banco); **tus modelos** («Importar .glb…»); los enemigos; portal, personaje y aparición. Elige una y haz clic en el mundo |

| Herramienta (tecla) | Qué hace con clic izquierdo |
|---|---|
| **1 Seleccionar** | Elige un objeto; arrástralo para moverlo (en una rejilla de 0,25). **Flechas**: mover · **RePág/AvPág**: subir/bajar (Shift: de 1 en 1) · **Ctrl+D**: duplicar · **Supr**: borrar · **F**: verlo · **Esc**: soltar |

**Flechas 3D (gizmo)** sobre lo seleccionado, como en Unity. Se elige el modo en la barra o con una tecla:
**M ↔ Mover** (flechas roja X, verde Y y azul Z, en pasos de 0,25) · **G ⟳ Girar** (anillo amarillo, de 15° en 15°) ·
**T ⤢ Tamaño** (cubos por eje: el bloque crece a los dos lados; cubo blanco del centro: todo parejo, también para
modelos). Con **Shift** los pasos son finos. Mientras arrastras ves el cambio, que se aplica al soltar: un solo paso
de Ctrl+Z.

**Varios a la vez.** **Shift+clic** en el mundo (o Ctrl+clic y Shift+clic en la Jerarquía) agrega o quita objetos
(bloques, enemigos, portales y modelos). Las flechas del teclado, el arrastre y las flechas 3D los mueven juntos;
**Ctrl+D** duplica el grupo y **Supr** lo borra, cada cosa en un solo paso de Ctrl+Z. **Ctrl+C / Ctrl+X / Ctrl+V**
copian, cortan y pegan donde está el ratón, también entre mundos (lo copiado va al portapapeles del sistema; un modelo
cuyo archivo no tiene el otro mundo no se pega).
| **2 Bloque** | Pone un bloque apoyado sobre la superficie señalada (tamaño, color y giro a la derecha; **R** gira 15°) |
| **3 Enemigo** | Pone un enemigo del tipo elegido. Hay un catálogo listo (limo, lobo, escorpión, gólem…) que se copia al mundo |
| **4 Portal** | Pone un portal hacia otro mundo (escribe el archivo de destino, por ejemplo `desierto`) |
| **5 Personaje** | Pone un personaje (NPC) y lo selecciona para que le pongas nombre y diálogo |
| **6 Aparición** | Mueve el lugar donde aparecen los jugadores |
| **7 Borrar** | Borra el enemigo, portal o personaje más cercano, o el bloque señalado |
| **9 Terreno** | Crea un terreno (32, 64 o 128 m de lado) y lo esculpe: mantén el clic con el pincel **Subir**, **Bajar**, **Aplanar** o **Suavizar** (radio y fuerza a la derecha). Cada trazo es un paso de Ctrl+Z |
| **0 Entidad** | Pone una entidad del tipo elegido a la derecha (los tipos se crean en «Juego del mundo → Entidades»). **R** gira 15°. En el Inspector se le da un nombre (`id`, para los eventos) y un letrero o color propio |
| **8 Modelo** | Pone el modelo 3D elegido en la Biblioteca (escala y «sólido» a la derecha; **R** gira 15°) |

**Modelos 3D.** Los de la Biblioteca no vienen de internet: `editor/modelos_biblioteca.gd` los arma con piezas
geométricas (estilo *low poly*), así son libres (CC0) y pesan de 4 a 16 KB. Al poner uno, su `.glb` se guarda en la
carpeta del mundo y se declara en `recursos`, igual que un modelo propio; «Importar .glb…» copia un modelo tuyo
después de revisarlo con las reglas del servidor (sin archivos externos, límites de tamaño, nodos y vértices). En el
Inspector se cambian su posición, giro, escala y si es sólido, y un personaje puede usar uno de ellos en vez de la
cápsula. Al guardar en otra carpeta, los archivos del mundo se copian con él. En una sesión de edición, los modelos
nuevos los agrega el anfitrión (los archivos quedan en su PC).

Cada cambio (también los del Inspector y los arrastres) es una operación que se revisa con las reglas del juego, se
puede deshacer y funciona igual editando entre varios. La Jerarquía, el Inspector y la Biblioteca son piezas
separadas (`editor/jerarquia.gd`, `editor/inspector.gd`, `editor/biblioteca.gd`) que solo hablan con el editor por su API.

**El juego de este mundo, con el ratón.** El botón «Juego del mundo…» abre el panel
**«Juego del mundo»**, con una pestaña para cada cosa que hace de un mundo un juego, sin escribir el `.seed`:

| Pestaña | Qué editas |
|---|---|
| NPC | Nombre, color, lo que dice, su personalidad (para la IA), las misiones que da (casillas) y su despedida |
| Misiones | Nombre, descripción, derrotar o recolectar, objetivo (de una lista), cantidad y recompensa (experiencia y objeto) |
| Objetos | Consumibles (vida que cura) y equipo (arma, armadura…) con sus bonos de ataque, defensa y vida |
| Enemigos | Tipos de enemigo: vida, ataque, defensa, velocidad, visión, experiencia, reaparición y botín |
| Reglas | Vida, ataque y defensa (base y por nivel), velocidad, salto, ataque básico y las fórmulas de daño y de experiencia |
| Eventos | «Cuando pasa algo, haz esto»: al entrar en una zona, derrotar, recoger, hablar…; acciones como dar objetos, mensajes, abrir puertas (bloques), aparecer enemigos o teletransportar |
| Zonas y Variables | Las zonas y variables que usan los eventos |

Cada «Guardar» se revisa con las mismas reglas que el juego: si algo no es válido (una fórmula mal escrita, una
misión de un enemigo que no existe…), no se aplica y se dice por qué. Funciona igual editando entre varios, y
**Ctrl+Z** lo deshace.

Cámara: WASD mover · Q/E bajar/subir · Shift más rápido · clic derecho + arrastrar para girar · botón del medio para desplazar · rueda para el zoom.
**Ctrl+Z** deshace (hasta 60 pasos) · **Ctrl+Y** (o Ctrl+Shift+Z) rehace · **Ctrl+S** guarda · **Probar** guarda y te mete a jugar ese mundo; **Probar aquí** igual, pero apareces donde mira la cámara del editor (**F5** vuelve al editor, con la cámara donde estaba).

**Dónde se guarda**
- Con «Guardar en el proyecto» marcado: `res://mundos/` (junto al código; se sube a git).
- Desmarcado: carpeta del usuario (`%APPDATA%\Godot\app_userdata\Semilla del Mundo\mundos\`). Un mundo del usuario con el mismo nombre que uno del proyecto **lo reemplaza** al cargar.

Para publicar tu mundo: `godot --path . --headless -- --server --mundo=NOMBRE --puerto=7779`.

### Editar entre varios (en red)
Varios creadores pueden editar **el mismo mundo a la vez**. Uno es el **anfitrión**: su PC hace de
servidor de la sesión (como Cardinal en el juego) y es quien guarda. Los demás se unen por red.

- **Desde el editor**: en «Editar en red» escribe tu nombre (y, si quieres, una clave). El anfitrión
  pulsa **Abrir sesión**; los demás escriben su IP y el mismo puerto y pulsan **Unirse**.
- **Por argumentos**: `--editor-servidor=MUNDO` abre una sesión con ese mundo y `--editor-unirse=IP`
  se une a una. Con `--puerto=N` (por defecto 7777), `--nombre=NOMBRE` y, opcional,
  `--clave-edicion=CLAVE` (sin ella cualquiera que llegue al puerto puede editar).

Cómo funciona:
- **Al unirte recibes el mundo completo** (lo que tenías abierto se reemplaza).
- **Cada cambio es una operación** (poner o borrar un bloque, enemigo o portal, mover la aparición,
  cambiar el cielo o el nombre). Tu editor no cambia el mundo: envía la operación al anfitrión, que la
  **revisa** (campos y tipos conocidos, coordenadas a menos de 2000, tamaños de 0,05 a 500, colores,
  destinos válidos, tipos de enemigo del catálogo), la aplica, comprueba que el mundo **siga siendo
  válido** con las mismas reglas que usa el juego (`Mundo.validar`: máximo 5000 bloques, 300 enemigos…;
  y 100 portales) y la **reparte a todos en el mismo orden**. Si algo no cuadra se rechaza y se te avisa.
  Así todos ven exactamente lo mismo y nadie puede meter un mundo inválido. Hay un límite
  anti-spam (ráfagas de 40 cambios, luego 20 por segundo).
- Cada bloque, enemigo y portal lleva un identificador mientras se edita (`_id`; no se guarda en el
  `.seed`), así borrar «ese bloque» funciona aunque otro creador haya cambiado la lista a la vez. Si dos
  borran lo mismo, gana el primero y al segundo se le avisa.
- **Quién edita**: arriba a la derecha está la lista de creadores con su color; en el mundo ves el
  cursor de cada uno con su nombre, y un aviso cuando alguien entra o sale.
- **Ctrl+Z deshace solo tus cambios**, no los de los demás. Si otro ya borró lo que ibas a deshacer,
  se salta y se deshace tu cambio anterior.
- **Solo el anfitrión guarda** (el botón Guardar se desactiva para los invitados): así hay un único
  archivo y nadie pisa el trabajo de otro. Al guardar, el anfitrión envía la huella (MD5) del archivo y
  cada invitado comprueba que su copia es idéntica (si no, la pide de nuevo).
- En una sesión no se puede usar Nuevo ni Probar (sal de la sesión primero). El nombre visible del
  mundo se envía al dejar de escribir y los colores del cielo al cerrar el selector de color.
- Si el anfitrión cierra la sesión, los invitados siguen con una copia local que pueden guardar como suya.
- Los NPC se ponen con el ratón y se editan, igual que las misiones, en «Juego del mundo» (pestañas NPC y Misiones).

## Pruebas automáticas
Se ejecutan solas en **GitHub Actions** en cada push y Pull Request (`.github/workflows/pruebas.yml`).
Para correrlas en tu PC (desde `semilla`, con Git Bash):

```
godot --path . --headless -s res://pruebas/prueba_editor.gd
godot --path . --headless -s res://pruebas/prueba_nexus.gd
godot --path . --headless -s res://pruebas/prueba_avatares.gd
godot --path . --headless -s res://pruebas/prueba_reglas.gd
godot --path . --headless -s res://pruebas/prueba_eventos.gd
godot --path . --headless -s res://pruebas/prueba_recursos.gd
godot --path . --headless -s res://pruebas/prueba_kit.gd
bash pruebas/prueba_red.sh
bash pruebas/prueba_motor.sh
bash pruebas/prueba_colaboracion.sh
bash pruebas/prueba_vr.sh        # necesita Linux con Monado (si no, se omite la parte del visor)
```

| Prueba | Qué comprueba |
|---|---|
| `prueba_editor.gd` | Casos del editor: colocar (también entidades: poner, nombrar, cambiar tipo y componentes propios, tipos en el panel con física, sensor, vehículo y «Ensayar el código»), deshacer, borrar, validar, guardar y volver a cargar; y las operaciones de la edición en red: deshacer por creador, operaciones inválidas rechazadas (formato, límites, tipos, máximo de bloques) y anfitrión e invitado con el mismo archivo |
| `prueba_probar_aqui.gd` | «▶ Probar aquí» de punta a punta: el editor guarda, el juego arranca como anfitrión con el jugador donde miraba la cámara, y F5 vuelve al editor con la cámara como estaba |
| `prueba_piezas.gd` | Piezas compartidas (S25): exportar un tipo con lo que usa (otros tipos, objetos, variables, modelo y wasm con sus archivos), revisarlas, importarlas compartiendo lo igual y renombrando lo distinto (con el código ajustado), la biblioteca de piezas, y en el editor «Guardar como pieza» e importarla en otro mundo en un paso |
| `prueba_colaboracion.sh` | Edición colaborativa con una anfitriona y tres invitados bot (`pruebas/bot_editor.gd`, puerto 7920) que editan a la vez: recibir el mundo al unirse (también tarde), avisos de entrada y salida, cursores, clave de la sesión, operaciones inválidas y anti-spam, deshacer solo lo propio, dos creadores que borran lo mismo, que la sesión hable el protocolo propio (WebSocket + TLS) y que las cuatro copias y el archivo guardado sean idénticos (28 comprobaciones) |
| `prueba_nexus.gd` | Cuentas: crear, contraseña correcta e incorrecta, solo se guarda el hash, personajes antiguos, bloqueo tras fallos y validación de nombres; sesiones (un personaje en un solo mundo, viajar pasa la sesión, solo su mundo guarda, caducidad), certificados y el pasaporte (mundos visitados, logros y marcas saneados) (41 casos) |
| `prueba_avatares.gd` | Avatares VRM con un modelo creado por código (`pruebas/vrm_de_prueba.gd`): revisión de un VRM válido; rechazo de archivos dañados, sin VRM, sin cabeza, con enlaces externos, con demasiados vértices, con imágenes gigantes o de otro formato, o de más de 32 MB; construirlo (altura y orientación), animarlo (brazos abajo, caminar, atacar), pelo elástico, expresiones, materiales MToon (1.0 y 0.x, contorno, calidad baja sin contorno, valores recortados) y elegir o quitar el avatar propio |
| `prueba_reglas.gd` | Reglas por mundo: la calculadora de fórmulas (y que rechaza las peligrosas o mal escritas), la plantilla de acción igual que antes, un mundo con reglas propias (estadísticas, recursos, curva de EXP, daño, ranuras, habilidades), la conversión entre mundos, los errores claros para el creador y que los mundos incluidos sigan siendo válidos (51 casos) |
| `prueba_eventos.gd` | Eventos: el mundo de ejemplo es válido, 26 errores del creador que se explican (disparadores, zonas, enemigos, objetos, NPC, variables, bloques, fórmulas, límites, logros y pasaporte) y lo que sí se permite (30 casos) |
| `prueba_entidades.gd` | Entidades por componentes: los 74 casos de `especificacion/casos_entidades.json` (los mismos que prueba el Cardinal de Rust): mundos válidos y cada error del creador con su mensaje exacto (también nombres y componentes propios), cómo se combinan los componentes, qué cambió (lo que va por la red) y los errores de `cambiar_entidad` |
| `prueba_entidades_red.sh` | Entidades con servidores reales (Godot y Rust): aparecen en el cliente, el cofre se rompe a golpes, da experiencia, suelta su poción y reaparece; la moneda se recoge; el muro sólido para a quien camina |
| `prueba_red_entidades.sh` | Red general (S17) con servidores reales (Godot y Rust): un cliente de Python (`pruebas/cliente_entidades_red.py`) revisa que llegan solo los componentes propios y solo los campos que cambiaron (evento `cambiar_entidad`, golpes), y el interés por zonas caminando (el faro con `red` se ve de lejos; el poste lejano aparece y desaparece); un bot de Godot vuelve a armar la señal cuando cambia |
| `prueba_codigo.gd` | Código de los eventos y de las entidades: los 86 casos de `especificacion/casos_codigo.json` (si/sino, bucles, locales, acciones, esperar, topes de pasos y acciones, código por entidad con `entidad.*`, `memoria`, `cambiar`, `crear_entidad`, `borrar`, y 50 errores que se explican con su línea), los mismos que prueba el Cardinal de Rust; también que «Pasar a código» da lo mismo que los bloques |
| `prueba_codigo_entidades.sh` | Código por entidad (S18) con servidores reales (Godot y Rust): un cliente de Python (`pruebas/cliente_codigo_entidades.py`) usa un botón, pisa una placa que crea monedas, golpea una diana, pulsa una tecla de acción y espera los temporizadores; revisa los cambios, las entidades creadas y borradas y el tope de 100 entidades creadas por código |
| `prueba_partida_red.sh` | La partida (S19, `especificacion/partida.md`) con servidores reales (Godot y Rust): dos clientes en dos equipos, rondas que se ganan por puntos y por tiempo (empate), los mensajes `partida` y `anuncio`, el HUD que arma el cliente (equipo, puntos, variable del mundo, marcador) y los eventos `ronda_empieza` y `ronda_termina` |
| `prueba_partida.gd` | La revisión de `partida` en el `.seed`, el reparto de equipos, quién gana y los textos del HUD (casos compartidos con Rust en `especificacion/casos_partida.json`), y el estado de la partida en el servidor |
| `prueba_wasm.gd` | El intérprete de WebAssembly (`core/wasm.gd`) con los 18 módulos y 4976 llamadas de `especificacion/casos_wasm.json` (verificadas con wasmtime y compartidas con el Cardinal de Rust): resultados, trampas, pasos, funciones del servidor y errores al cargar; informa cuántos pasos por segundo da |
| `prueba_wasm_red.sh` | Código avanzado en WebAssembly (S20) con servidores reales (Godot y Rust): un módulo compilado desde Rust saluda según el nivel, cambia una variable del mundo que el código ve, las llamadas mal hechas solo se anotan y el módulo no se reparte a los jugadores |
| `prueba_fisica.gd` | La física general (`core/fisica.gd`) con los casos de `especificacion/casos_fisica.json`, que deben dar lo mismo que el Cardinal de Rust: caer, apoyarse, rebotar, frenar, chocar con paredes (también giradas) y no atravesar paredes finas |
| `prueba_fisica_red.sh` | La física general (S21) con servidores reales (Godot y Rust): un cliente de Python (`pruebas/cliente_fisica.py`) ve caer y rebotar una pelota, recibe el proyectil de una torreta con sensor (le baja la vida y desaparece), se sube a un carro, lo maneja, se baja y el sensor avisa que se fue; un bot de Godot ve las entidades moverse |
| `prueba_voxeles.gd` | Los mundos de cubos (`core/voxeles.gd`): la revisión del `.seed`, la generación y la mezcla de enteros con los casos de `especificacion/casos_voxeles.json` (iguales que en Rust), cambios, cajas de choque, las caras de un trozo y el rayo con que el cliente elige el cubo que mira |
| `prueba_voxeles_red.sh` | Los mundos de cubos (S22) con servidores reales (Godot y Rust): un cliente de Python (`pruebas/cliente_voxeles.py`) se para sobre los cubos, rompe y pone (y el servidor rechaza la piedra dura, ponerlo donde está, lejos y un material no colocable), los eventos de cubos, un bot de Godot recibe los cambios y, al reiniciar el servidor, los cambios vuelven |
| `prueba_prediccion_red.sh` | La predicción en el cliente (S23) con servidores reales (Godot y Rust): un cliente de Python (`pruebas/cliente_prediccion.py`) manda entradas numeradas y revisa los mensajes `yo` (número, posición, velocidad), y un bot de Godot que camina se mueve por su cuenta y el servidor le va confirmando las entradas |
| `prueba_retroceso_red.sh` | La compensación del retraso al atacar (Godot y Rust): dos dianas pasan a 16 m/s; atacadas 0,25 s después de verlas, la que lleva `visto` recibe el golpe y la otra no |
| `prueba_generos_red.sh` | Los mundos de prueba de seis géneros (S26, `pruebas/generos/`): un cliente de Python (`pruebas/cliente_generos.py`) juega construcción, disparos, carreras, plataformas, cartas y rol contra los dos servidores, y el pasaporte lleva al héroe del mundo de rol al de plataformas |
| `prueba_retos.gd` | Los retos del Cardinal (S27) con los casos compartidos de `especificacion/casos_retos.json` (los mismos que `cargo test retos`) |
| `prueba_autonomia_red.sh` | El Cardinal autónomo (S27) con servidores reales (Godot y Rust): un cliente de Python (`pruebas/cliente_autonomia.py`) cumple el reto que propone el Cardinal, intenta acciones imposibles (sospecha de trampa) y queda atrapado en una jaula (la vigilancia lo saca por arriba); se revisan el registro y `informe.md` |
| `prueba_conversion.gd` | La conversión entre mundos (S28) con los casos compartidos de `especificacion/casos_conversion.json` (los mismos que `cargo test conversion`) |
| `prueba_conversion_red.sh` | La conversión entre mundos con servidores reales (Godot y Rust): un personaje sube de nivel y consigue la espada solar en un mundo, y en otro (nivel hasta 3, la espada cuenta como de madera, sin avatares propios) se revisan los avisos, sus estadísticas y que su nivel e inventario no cambiaron |
| `prueba_red_semilla.sh` | La red de la Semilla (S29): un Nexus índice, dos Semillas que no se conocen se anuncian solas, una falsa con el mismo id no las reemplaza, la reputación baja cuando una se apaga, un reporte, y el juego explora la red y entra a un mundo con el certificado que da |
| `prueba_viaje_abierto.sh` | Viajes abiertos por la red: dos Semillas sin claves de par se mandan una jugadora ida y vuelta (con su pasaporte), comprobando un boleto de un solo uso con el Nexus de origen; un boleto inventado, una Semilla fuera de la red y un boleto ajeno se rechazan |
| `prueba_sentidos.gd` | Las capas de entrada y sentidos (S30): fuentes que se suman, acciones sueltas y estímulos a las salidas |
| `prueba_sentidos_red.sh` | El puente de sentidos con servidores reales: un dispositivo de mentira (`pruebas/dispositivo_falso.py`) se conecta por UDP, mueve al jugador hasta la lava, pide atacar y siente los golpes, la vida, la posición y los mensajes |
| `prueba_encargos.gd` | Encargos del Cardinal: solo usan enemigos y objetos que hay en el mundo, pasan la revisión de las misiones, el texto de la IA se revisa, el NPC los ofrece tras sus misiones, nadie repite uno entregado, se guardan y se recuperan al reiniciar y los viejos que nadie hace se retiran (lo mismo que prueban `encargos.rs` y `juego.rs`) |
| `prueba_recursos.gd` | Contenido propio con archivos creados por código (`pruebas/recursos_de_prueba.gd`): construir un modelo, una textura y un sonido; rechazar archivos dañados, cambiados de tipo, gigantes o demasiado pesados; los errores del creador (archivos fuera de la carpeta, extensiones, recursos que no existen o de otro tipo) y que el servidor diga qué archivo falta o está dañado (23 casos) |
| `prueba_kit.gd` | Kit del creador: las plantillas son válidas, crear un mundo desde una plantilla (sin sobrescribir), revisar (errores y avisos), empaquetar e instalar con recursos idénticos, y rechazar paquetes peligrosos o dañados (rutas con `..`, subcarpetas, código, archivos sin declarar, ids raros, recursos falsos o cambiados) sin dejar nada instalado (34 casos) |
| `prueba_motor.sh` | Lo propio del motor con servidores reales: avatares VRM (subir, validar, repartir, descargas idénticas y viajar con ellos), reglas por mundo (un mundo de magia con hechizos, maná, curva de EXP y ranuras propias; y la conversión al viajar a la arena de acción) y eventos (zonas, puerta que se abre y se mueve, temporizador, enemigos que aparecen, trampa, marcas guardadas en el Nexus y quien llega tarde ve el estado actual) y contenido propio (el servidor revisa y reparte un castillo con modelos, textura y sonido; el jugador los descarga idénticos, los ve y oye, un evento hace sonar un sonido, y al volver los usa desde su caché) y pasaporte universal (logros, otro mundo que reconoce una marca, las visitas y los logros, `/pasaporte`, y quien no estuvo allí no tiene la llave) (51 comprobaciones) |
| `prueba_vr_menu.gd` | El menú de la muñeca en VR sin visor: pestañas, chat (últimos mensajes, canal, cortes), inventario (elegir, equipar, usar, objetos de otro mundo, listas largas), frases rápidas, teclado virtual (moverse, Mayús, Borrar, espacios, Enviar, límite de 140), apuntar con el rayo del mando (fila o tecla exacta, rayos que no tocan el panel), qué hacen el stick y el gatillo derecho en cada pestaña y el diálogo que flota delante |
| `prueba_vr.sh` | Realidad virtual: sin visor avisa y juega en la pantalla; con un visor simulado (Monado) entra en modo VR, recibe la posición de la cabeza y entra en un servidor normal |
| `prueba_red.sh` | Servidores reales y clientes bot: conexión, combate, subida de nivel, replicación, objetos (botín, equipar, pociones, objetos que viajan y se convierten), viaje de ida y vuelta entre dos mundos, guardar y reconectar, NPCs y misiones (aceptar, progreso, entregar, recolectar, recompensa), chat y grupos (canales, privados, anti-spam, invitar, EXP compartida), NPCs con IA usando un Ollama falso (`pruebas/ollama_falso.gd`: personalidad y misiones en el prompt, historial, límite, y diálogo fijo si la IA tarda, no existe o está apagada), Nexus en red por HTTPS (servicio, dos mundos que lo comparten, viaje, contraseñas, clave y certificado del Nexus), seguridad (TLS, un cliente con otro certificado no entra, un personaje no entra en dos mundos a la vez), un cliente escrito en Python sin Godot que entra, chatea, camina y ataca y que no haya errores de script (66 comprobaciones) |
| `prueba_ia_cadena.sh` | La cadena de IA sin claves ni internet: dos proveedores falsos compatibles con OpenAI (uno sin cupo, otro que contesta), en el servidor de Godot y en el de Rust, y el diálogo fijo si ninguno contesta |
| `prueba_confianza.sh` | Certificados automáticos: un mundo desconocido pregunta y muestra la huella sin mandar la contraseña, al confiar se recuerda, la segunda vez entra directo, si el certificado cambia avisa (Godot y Rust) |
| `prueba_cardinal_rust.sh` | Cardinal en Rust (`servidor/`, sin Godot) con jugadores de Godot: combate, objetos, niveles, chat y grupos, NPC y misiones, eventos, pasaporte, contenido propio, avatares VRM, NPC con IA (Ollama falso), viajes entre mundos de Rust, viaje mixto Godot ↔ Rust con el mismo Nexus (también en red por HTTPS), guardar y volver, contraseñas, un personaje en un solo mundo y el cliente en Python |

Todas terminan con `RESULTADO: TODO BIEN`. Los mundos `pruebas/arena_a.seed` y `arena_b.seed` existen solo para estas pruebas.
Si `godot` no es el comando de tu PC, indica la ruta: `GODOT=/ruta/a/godot bash pruebas/prueba_red.sh`.

## Crear un mundo a mano (formato .seed v2)
También puedes copiar `mundos/inicio.seed`, cambiarle el nombre y editarlo como texto.

```json
{
  "formato": "semilla-mundo",
  "version": 2,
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
| `formato`, `version` | sí | Siempre `"semilla-mundo"` y `2` (los mundos `1` siguen funcionando, sin `reglas`) |
| `nombre` | sí | Nombre que ven los jugadores |
| `bloques` | sí | Cajas sólidas: `pos` (centro x,y,z), `tam` (ancho, alto, fondo), `color`, `giro` (grados en Y) e `id` (opcional, para que los eventos lo muevan, oculten o muestren) |
| `cielo` | no | Colores del cielo |
| `sol` | no | Dirección (grados), color e intensidad de la luz |
| `aparicion` | no | Dónde aparecen los jugadores (centro y radio aleatorio) |
| `limite_caida` | no | Altura a la que Cardinal reaparece a quien cae |
| `reglas` | no | **Las reglas del juego de este mundo** (ver [Reglas del mundo](#reglas-del-mundo-el-juego-lo-define-cada-mundo)). Sin ellas se usa la plantilla de acción |
| `jugador` | no | (v1, con la plantilla de acción) estadísticas en nivel 1 (`vida`, `ataque`, `defensa`) y cuánto suben por nivel (`por_nivel`) |
| `objetos` | no | Objetos propios del mundo, o cambios a los del catálogo base (ver abajo) |
| `objetos_en_suelo` | no | Objetos colocados: `{ "objeto": "pocion", "pos": [x, y, z], "reaparicion": 45 }` |
| `npcs` | no | Personajes con diálogo y misiones (ver abajo) |
| `misiones` | no | Misiones que ofrecen los NPC (ver abajo) |
| `portales` | no | Puertas a otros mundos: `{ "pos": [x, y, z], "destino": "desierto", "nombre": "Desierto Carmesí", "color": "#ff9a4d", "radio": 1.5 }` |
| `tipos_enemigo` | no | Catálogo de enemigos (ver abajo) |
| `variables`, `zonas`, `eventos` | no | La lógica del mundo (ver [Eventos](#eventos-la-lógica-de-cada-mundo)) |
| `recursos`, `modelos`, `musica` | no | Contenido propio: modelos, texturas y sonidos (ver [Contenido propio](#contenido-propio-modelos-texturas-y-sonidos)) |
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
Las estadísticas del enemigo son las **del mundo**: si tus reglas usan `poder` y `aguante`, el enemigo lleva
`"poder": 8, "aguante": 2` (las que falten valen 0; la vida, 30). Opcionales: `nivel`, `alcance_ataque` (metros) y
`espera_ataque` (segundos entre golpes).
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
Con reglas propias, el `tipo` de un objeto es `consumible` o una de las **ranuras** del mundo, los bonos van en
`"bonos": { "poder": 4 }` y lo que restaura un consumible en `"restaura": { "mana": 30 }`:
```json
"baston_roble": { "nombre": "Bastón de roble", "tipo": "baston", "bonos": { "poder": 4 } },
"eter": { "nombre": "Éter", "tipo": "consumible", "restaura": { "mana": 30 } }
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

## Reglas del mundo: el juego lo define cada mundo
La Semilla es un **motor**: no decide cómo se juega. Cada mundo trae en su `.seed` una sección `reglas` y
Cardinal (el servidor) las aplica. Ejemplo completo: `pruebas/arena_magia.seed` (un mundo de magia).

```json
"reglas": {
  "estadisticas": {
    "vida":    { "nombre": "Vida", "base": 60, "por_nivel": 8 },
    "mana":    { "nombre": "Maná", "base": 40, "por_nivel": 6, "recurso": true, "regenera": 4 },
    "poder":   { "nombre": "Poder", "formula": "6 + nivel * 3" },
    "aguante": { "nombre": "Aguante", "base": 1, "por_nivel": 0.5 }
  },
  "formulas": {
    "danio": "max(1, atacante.poder - objetivo.aguante)",
    "experiencia_para_subir": "redondear(15 * nivel ^ 1.5)"
  },
  "ataque_basico": { "alcance": 1.8, "espera": 1.0 },
  "movimiento":    { "velocidad": 7, "salto": 6 },
  "ranuras":       [ "baston", "anillo" ],
  "habilidades": {
    "chispa":  { "nombre": "Chispa", "objetivo": "enemigo", "alcance": 8, "espera": 1,
                 "coste": { "mana": 5 }, "danio": "atacante.poder * 2", "color": "#ffd040" },
    "nova":    { "nombre": "Nova", "objetivo": "area", "alcance": 5, "espera": 4, "nivel_minimo": 2,
                 "coste": { "mana": 15 }, "danio": "atacante.poder * 1.5 + 5" },
    "meditar": { "nombre": "Meditar", "objetivo": "propio", "espera": 6,
                 "restaura": { "vida": "5 + atacante.nivel * 2" } }
  }
}
```

| Parte | Qué decide |
|---|---|
| `estadisticas` | Qué tiene un personaje en este mundo (hasta 12; `vida` es obligatoria). Cada una vale `base + (nivel − 1) × por_nivel`, o lo que diga su `formula` (que solo puede usar `nivel`). Con `"recurso": true` se gasta y se recupera (maná, energía, munición…) y `regenera` es cuánto vuelve por segundo. `maximo` pone un tope |
| `formulas.danio` | El daño de cada golpe (también el de los enemigos). Puede usar `atacante.X` y `objetivo.X` (X = cualquier estadística, su máximo con equipo), `atacante.X_actual` para los recursos (por ejemplo `objetivo.vida_actual`) y `atacante.nivel` |
| `formulas.experiencia_para_subir` | EXP que hace falta para pasar de `nivel` al siguiente |
| `ataque_basico` | `alcance` (metros) y `espera` (segundos) del ataque normal (J o clic) |
| `movimiento` | `velocidad` (metros por segundo) y `salto` |
| `ranuras` | Dónde se equipan los objetos (`arma`, `armadura`, `anillo`, `baston`…): un objeto con ese `tipo` va ahí |
| `habilidades` | Hasta 8. `objetivo`: `enemigo` (el más cercano), `area` (todos los cercanos) o `propio` (uno mismo, con `restaura`). Además `tecla` (2-9; si no, la siguiente libre), `coste` (en recursos), `espera`, `alcance`, `nivel_minimo`, `danio` (fórmula; si no, la de `formulas.danio`) y `color` |

**Fórmulas.** Las escribe el creador como texto: números, `+ - * / % ^`, paréntesis, comparaciones
(`< > <= >= == !=`), `y`, `o`, `no`, y las funciones `min`, `max`, `abs`, `redondear`, `piso`, `techo`, `raiz`,
`limitar(x, mín, máx)`, `si(condición, entonces, si_no)`, `aleatorio(a, b)` (entero) y `azar()` (entre 0 y 1).
Son solo cuentas: no pueden tocar archivos ni la red (no se usa `Expression` de Godot), y dividir entre 0 da 0.

**Errores claros.** Si algo está mal, el mundo no carga y la consola dice qué: por ejemplo
`reglas: fórmula 'danio': no existe la variable 'atacante.fuerzza' (se puede usar: ...)`.

**La conversión.** El nivel y la experiencia del personaje son **universales** (viajan entre mundos en el Nexus);
cada mundo decide qué significan con sus fórmulas. Un personaje de nivel 7 tiene ataque y defensa en la arena y
poder, aguante y maná en el mundo de magia. Los objetos viajan con él: en cada mundo cuentan los bonos de las
estadísticas que ese mundo conoce, y un objeto cuya ranura no existe allí se guarda pero no se equipa.

**Sin `reglas`** (o en mundos v1) se usa la **plantilla de acción**: vida, ataque y defensa;
daño = ataque − defensa (de −1 a +2), mínimo 1; 20 × nivel de EXP para subir; ranuras `arma` y `armadura`.
En todos los mundos, subir de nivel llena la vida y los recursos, y al morir se reaparece con todo lleno y 2
segundos de invulnerabilidad.

## Entidades: las cosas que inventa el creador

Además de jugadores, enemigos, NPC y objetos, cada mundo puede tener **sus propias cosas**: un cofre que se rompe y
suelta oro, una moneda que se recoge, un muro, un cartel, un cristal que gira. Se definen una vez en `tipos_entidad`,
armadas con **componentes**, y se ponen en el mundo en `entidades`:

```json
"tipos_entidad": {
  "cofre": {"nombre": "Cofre viejo", "componentes": {
    "modelo": {"forma": "caja", "tamano": [0.8, 0.6, 0.6], "color": "#8a5a2b"},
    "vida": {"max": 12, "soltar": [{"objeto": "pocion", "probabilidad": 1}], "experiencia": 7, "reaparecer": 30},
    "etiqueta": {"texto": "Cofre viejo"}}},
  "moneda": {"componentes": {
    "modelo": {"forma": "cilindro", "tamano": [0.5, 0.08, 0.5], "color": "#ffd23f", "brillo": true},
    "movimiento": {"tipo": "girar", "velocidad": 2},
    "recogible": {"objeto": "moneda_oro", "cantidad": 2}}}
},
"entidades": [{"tipo": "cofre", "pos": [0, 0.4, -1]}, {"tipo": "moneda", "pos": [0, 0.5, 0.7]}]
```

| Componente | Qué hace |
|---|---|
| `modelo` | Cómo se ve: `forma` (caja, esfera, cilindro), `tamano`, `color`, `brillo`; o un `recurso` (modelo del mundo) con `escala` |
| `colision` | Los jugadores y enemigos chocan con ella (la caja del modelo) |
| `vida` | Se rompe a golpes (ataque básico y habilidades): da `experiencia`, `soltar` sus objetos y puede `reaparecer` |
| `recogible` | Al tocarla se recibe el objeto (`cantidad`); dispara el evento `recoger` |
| `movimiento` | `girar` o `flotar` (solo visual) |
| `etiqueta` | Un letrero encima |
| `red` | Desde qué distancia la ve cada jugador (`distancia` en metros; 0 = desde todo el mundo, como un faro). Sin él, la del mundo (`juego.interes`) |

Cada entidad puesta puede tener un **nombre** (`id`, único) y **componentes propios** que se suman, campo por campo,
a los de su tipo (por ejemplo, un cofre con otro letrero y otro color):

```json
{"tipo": "cofre", "pos": [4, 0.4, 2], "id": "cofre_dorado",
 "componentes": {"etiqueta": {"texto": "Cofre de oro"}, "modelo": {"color": "#ffd23f"}}}
```

Con el nombre, un evento la cambia mientras se juega (`cambiar_entidad`, ver [Eventos](#eventos-la-lógica-de-cada-mundo)):
los jugadores reciben **solo lo que cambió** y la ven cambiar al momento; si se rompe y reaparece, vuelve ya cambiada.

**En el editor**: «Juego del mundo → **Entidades**» crea y cambia los tipos (cómo se ven, si son sólidas, su vida, si
se recogen, su movimiento, su letrero y desde dónde se ven); la herramienta **Entidad** (tecla **0**) las pone con un
clic (**R** gira 15°); el **Inspector** cambia el tipo, el nombre, la posición, el giro y el letrero y color propios
de cada una, y la **Jerarquía** las lista. Se mueven, duplican, copian, borran y deshacen como todo lo demás.

Hasta 200 tipos y 2000 entidades. Si algo está mal escrito, el mundo no carga y el error dice qué arreglar (los
mismos mensajes en los dos servidores). Detalle completo en [`especificacion/entidades.md`](../especificacion/entidades.md);
mundos de prueba: `pruebas/arena_entidades.seed` y `pruebas/arena_red_entidades.seed`. Cada tipo puede tener su propio
código: ver [Código por entidad](#código-por-entidad).

## Eventos: la lógica de cada mundo
Con eventos el creador programa su mundo **sin escribir código**: «**cuando** pasa algo, **si** se cumple una
condición, **haz** estas cosas». Cardinal los ejecuta en el servidor. Ejemplo completo: `pruebas/arena_eventos.seed`.

```json
"variables": { "derrotas": 0 },
"zonas": {
  "entrada": { "centro": [0, 0, 0], "radio": 2 },
  "trampa":  { "pos": [7, 1, 0], "tam": [2, 4, 6] }
},
"bloques": [ { "id": "puerta", "pos": [0, 1, -5], "tam": [3, 2, 0.5], "color": "#a05030" } ],
"eventos": [
  { "cuando": "entrar_mundo", "hacer": [
      { "marca": "visitas", "valor": "marca.visitas + 1" },
      { "mensaje": "Hola {jugador}: es tu visita número {marca.visitas}." } ] },
  { "cuando": "derrotar", "enemigo": "limo", "hacer": [ { "variable": "derrotas", "valor": "mundo.derrotas + 1" } ] },
  { "cuando": "derrotar", "enemigo": "limo", "si": "mundo.derrotas >= 2", "una_vez": true, "hacer": [
      { "ocultar_bloque": "puerta" },
      { "mensaje": "¡{jugador} abrió la puerta!", "a": "todos" },
      { "esperar": 3 }, { "mostrar_bloque": "puerta" } ] },
  { "cuando": "entrar_zona", "zona": "trampa", "hacer": [ { "danio": "3" }, { "teletransportar": [0, 1, 0] } ] }
]
```

**Cuándo** (`cuando`): `entrar_mundo`, `entrar_zona` / `salir_zona` (con `zona`), `derrotar` (con `enemigo`, opcional),
`recoger` (con `objeto`, opcional), `hablar` (con `npc`, opcional), `morir`, `cada` (con `segundos`, mínimo 1) e
`inicio` (al arrancar el mundo). Opciones: `una_vez` (en todo el mundo), `una_vez_por_jugador` y `espera` (segundos
antes de que el mismo jugador pueda volver a dispararlo).

**Condición** (`si`, opcional): una fórmula (como las de las reglas) que puede usar `jugador.nivel`,
`jugador.X` y `jugador.X_actual` (sus estadísticas), `objeto.ID` (cuántos tiene), `marca.NOMBRE`, `mundo.NOMBRE`,
`jugadores` (cuántos hay en el mundo) y el **pasaporte**: `pasaporte.MUNDO.MARCA`, `visitado.MUNDO`,
`logro.MUNDO.ID` y `jugador.logros` (ver «Pasaporte universal»).

**Acciones** (`hacer`, de 1 a 20, en orden; una por objeto):

| Acción | Qué hace |
|---|---|
| `{ "mensaje": "texto", "a": "todos" }` | Aviso en pantalla (al jugador, o a todos). `{jugador}`, `{mundo.X}`, `{marca.X}`… se rellenan |
| `{ "dar_objeto": "pocion", "cantidad": 2 }` / `{ "quitar_objeto": "llave" }` | Inventario del jugador |
| `{ "dar_experiencia": "5 * jugador.nivel" }` | Experiencia (fórmula) |
| `{ "restaurar": { "vida": "20" } }` / `{ "danio": "3" }` | Curar recursos o hacer daño (fórmulas) |
| `{ "teletransportar": [x, y, z] }` | Lleva al jugador a otro sitio |
| `{ "variable": "nombre", "valor": "fórmula" }` | Cambia una variable del mundo (declarada en `variables`; en memoria) |
| `{ "marca": "nombre", "valor": "fórmula" }` | Cambia una marca del jugador (empieza en 0 y **se guarda en el Nexus**, separada por mundo) |
| `{ "ocultar_bloque": "id" }` / `{ "mostrar_bloque": "id" }` | Puertas, puentes, muros: oculta o muestra un bloque (con su choque) en todas las máquinas |
| `{ "mover_bloque": "id", "a": [x, y, z], "duracion": 2 }` | Mueve un bloque con suavidad (plataformas, ascensores) |
| `{ "aparecer_enemigo": "limo", "pos": [x, y, z] }` | Hace aparecer un enemigo (estos no reaparecen solos; máximo 50 a la vez) |
| `{ "sonido": "campana", "a": "todos" }` | Hace sonar un sonido del mundo (ver «Contenido propio») |
| `{ "logro": "heroe", "nombre": "Héroe del templo" }` | Da un logro (una sola vez; se guarda en el pasaporte del personaje) |
| `{ "esperar": 3 }` | Pausa esta secuencia (hasta 300 s); el resto del mundo sigue |
| `{ "cambiar_entidad": "faro", "componentes": {"etiqueta": {"texto": "¡Encendido!"}, "modelo": {"color": "#ffcc00"}} }` | Cambia componentes de la entidad con ese `id` (campo por campo; se revisa al cargar el mundo). En código: `cambiar_entidad("faro", "etiqueta.texto", "¡Encendido!")` |
| `{ "crear_entidad": "moneda", "pos": [0, 1, "4 + mundo.ronda"] }` | Crea una entidad de ese tipo (las coordenadas pueden ser fórmulas; hasta 100 vivas creadas así, no reaparecen) |
| `{ "borrar_entidad": "faro" }` | Quita la entidad con ese `id` (sin soltar nada; no vuelve) |

- `inicio` y `cada` no tienen jugador: solo pueden avisar a todos, cambiar variables, bloques y enemigos.
- Quien entra tarde ve los bloques como estén en ese momento.
- **Límites** para que un mundo no pueda colgar el servidor: 200 eventos, 20 acciones por evento, 100 secuencias a la
  vez, 400 acciones por segundo, sin bucles ni acceso al motor. Las marcas y variables son solo números.
- Si algo está mal, el mundo no carga y la consola dice qué: `eventos: el evento 'abrir', acción 1: no hay ningún
  bloque con "id": "puertaa"`.

### Eventos con código
Cuando la lista `hacer` se queda corta (repetir algo, decidir entre varios caminos, llevar cuentas), un evento puede
llevar **`codigo`** en su lugar: un lenguaje pequeño en español, una instrucción por línea. Usa las mismas fórmulas y
las mismas acciones (escritas como funciones). Lo ejecutan igual los dos servidores (Godot y Rust).
Referencia completa: [especificacion/codigo.md](../especificacion/codigo.md).

```
# "codigo" de un evento "entrar_zona" en la zona de la puerta
si objeto.llave >= 1 entonces
  ocultar_bloque("reja")
  quedan = 3
  repetir 3 veces
    mensaje("La reja se cierra en {quedan}...", "todos")
    quedan = quedan - 1
    esperar(1)
  fin
  mostrar_bloque("reja")
sino si marca.intentos >= 3 entonces
  mensaje("Ya te lo dije: busca la llave en la cueva.")
sino
  marca.intentos = marca.intentos + 1
  mensaje("Está cerrada.")
fin
```

| Escribes | Qué hace |
|---|---|
| `si CONDICIÓN entonces` … `sino si …` … `sino` … `fin` | Elige un camino |
| `mientras CONDICIÓN hacer` … `fin` / `repetir N veces` … `fin` | Repite |
| `nombre = fórmula` | Variable local (solo en esta ejecución); `{nombre}` se rellena en los mensajes |
| `mundo.V = fórmula` / `marca.M = fórmula` | Cambia una variable del mundo o una marca del jugador |
| `mensaje("…")`, `dar_objeto("id", 2)`, `ocultar_bloque("id")`, `teletransportar(x, y, z)`… | Las acciones de siempre |
| `esperar(segundos)` / `parar` | Pausa solo este código / termina |
| `# comentario` | Se ignora hasta el final de la línea |

- En el `.seed` va como un texto JSON (los saltos de línea son `\n`); el editor de código lo escribe por ti.
- **Seguro**: no puede tocar archivos ni la red, y se corta solo si da más de 10 000 pasos o 100 acciones.
- Los errores dicen la línea: `eventos: el evento 'puerta', código, línea 3: falta 'entonces' al final`.
- Ejemplos: `pruebas/templo_codigo.seed` (todo en código: saludos que cambian con las visitas, una llave, una reja con
  cuenta regresiva, oleadas de guardianes con bucles anidados y un logro) y `pruebas/arena_eventos.seed` (mezcla
  bloques y código). Para jugarlo: `godot --path . -- --host --mundo=pruebas/templo_codigo.seed` (o ábrelo en el editor).

### Código por entidad
Cada tipo de entidad puede llevar `codigo`: un texto de Código Semilla por cada cosa que le puede pasar.

```json
"palanca": {
  "componentes": {"modelo": {"forma": "caja", "tamano": [0.3, 1, 0.3]}, "etiqueta": {"texto": "Palanca"}},
  "codigo": {
    "usar": "memoria.usos = memoria.usos + 1\ncambiar(\"etiqueta.texto\", \"Usada {memoria.usos} veces\")\ncambiar_entidad(\"puerta\", \"colision.solida\", falso)",
    "cada": {"segundos": 10, "codigo": "cambiar_entidad(\"puerta\", \"colision.solida\", verdadero)"}
  }
}
```

| Suceso | Cuándo |
|---|---|
| `usar` | Un jugador pulsa **E** cerca (a menos de 4 m) |
| `tocar` | Un jugador empieza a tocarla |
| `danio` | Le pegan (necesita `vida`); `danio_recibido` dice cuánto |
| `tecla` | Un jugador a menos de 10 m pulsa una tecla de acción; `tecla` dice cuál (1 a 4) |
| `cada` | Cada `segundos` (1 a 3600), en todas las de ese tipo; sin jugador |

| Escribes | Qué hace |
|---|---|
| `entidad.x`, `entidad.y`, `entidad.z`, `entidad.giro`, `entidad.vida`, `entidad.vida_max` | Lee su entidad |
| `memoria.N = fórmula` | Guarda un número en esta entidad (empieza en 0, hasta 20) |
| `cambiar("etiqueta.texto", "Hola {jugador}")` | Cambia un campo de esta entidad (texto, número, `verdadero`/`falso` o fórmula) |
| `cambiar_entidad("puerta", "colision.solida", falso)` | Cambia un campo de otra entidad con `id` |
| `crear_entidad("moneda", entidad.x, entidad.y + 1, entidad.z)` | Crea una entidad (hasta 100 creadas por código a la vez) |
| `borrar()` / `borrar_entidad("id")` | Quita esta entidad / otra (no vuelve) |

En el editor: «Juego del mundo → Entidades» tiene un recuadro de código por suceso (también los de física:
entrar, salir, chocar, subir, bajar) y los campos de física, sensor y vehículo; **Revisar el código** marca en
rojo la línea del error y **Ensayar el código** lo corre ahí mismo, sin abrir el juego, mostrando paso a paso lo
que haría con los valores que escribas (`jugador.nivel = 5, choque_fuerza = 8`).

**Piezas compartidas**: «Guardar como pieza» guarda un tipo de entidad con todo lo que usa (objetos, variables,
modelos, módulos wasm, con sus archivos) en un archivo `.pieza`; aparece en la Biblioteca, «Mis piezas», y con un
clic entra en cualquier otro mundo (lo que ya hay igual se comparte; lo distinto entra con otro nombre). Para
dárselo a otra persona: «Abrir la carpeta» y pasarle el archivo; ella lo mete con «Importar pieza…». Referencia:
[especificacion/piezas.md](../especificacion/piezas.md). Ejemplo que prueba todo: `pruebas/arena_codigo_entidades.seed`. Referencia completa:
[especificacion/codigo.md](../especificacion/codigo.md#código-por-entidad-s18).

## Pasaporte universal: lo que hiciste en otros mundos
El personaje es el mismo en toda la Semilla, y el Nexus guarda su **pasaporte**: los mundos que visitó (cuántas
veces y desde cuándo), sus **logros** y sus **marcas** de cada mundo. Así un mundo puede reaccionar a lo que hiciste
en otro. Ejemplo: `pruebas/pasaporte_a.seed` (el Valle da una llave) y `pruebas/pasaporte_b.seed` (la Ciudad la
reconoce).

```json
"eventos": [
  { "cuando": "entrar_mundo", "si": "pasaporte.valle.llave_antigua >= 1", "hacer": [
      { "mensaje": "La puerta reconoce tu llave del valle." },
      { "logro": "viajero", "nombre": "Viajero entre mundos" } ] },
  { "cuando": "entrar_mundo", "si": "visitado.desierto == 0", "hacer": [
      { "mensaje": "Nunca has visto el desierto. Cruza el portal del sur." } ] }
]
```

| En las condiciones de los eventos | Vale |
|---|---|
| `pasaporte.MUNDO.MARCA` | La marca `MARCA` que el jugador tiene en el mundo `MUNDO` (0 si no la tiene) |
| `visitado.MUNDO` | Cuántas veces entró en ese mundo (0 si nunca) |
| `logro.MUNDO.ID` | 1 si consiguió ese logro en ese mundo |
| `jugador.logros` | Cuántos logros tiene en total |

- Un mundo **lee** el pasaporte, pero solo **escribe** sus propias marcas y logros: ningún mundo puede cambiar lo que
  pasó en otro.
- **`/pasaporte`** en el chat muestra los mundos visitados y los logros del personaje.
- Las marcas, visitas y logros se guardan en el Nexus con límites (solo números en las marcas, nombres de hasta 60
  caracteres en los logros).

## Contenido propio: modelos, texturas y sonidos
Cada mundo puede traer sus propios archivos. Un mundo `castillo.seed` los guarda en la carpeta `castillo/`, al
lado (en tu PC, los mundos del editor están en la carpeta de la Semilla, `mundos/`). Se declaran en el `.seed` y se
usan por su nombre. Ejemplo: `pruebas/recursos_de_prueba.gd` crea el castillo de prueba.

```json
"recursos": {
  "torre":  { "tipo": "modelo",  "archivo": "torre.glb" },
  "piedra": { "tipo": "textura", "archivo": "piedra.png" },
  "tema":   { "tipo": "sonido",  "archivo": "tema.ogg" }
},
"musica": "tema",
"bloques": [ { "pos": [0, -0.5, 0], "tam": [30, 1, 30], "textura": "piedra", "escala_textura": 2 } ],
"modelos": [
  { "recurso": "torre", "pos": [-6, 0, -6], "giro": 45, "solido": true },
  { "recurso": "torre", "pos": [6, 0, -6], "escala": 0.5 }
],
"tipos_enemigo": { "guardia": { "modelo": "torre", "tamano": 0.6, "vida": 30 } },
"npcs": [ { "id": "vigia", "nombre": "Vigía", "pos": [-3, 0, 3], "modelo": "torre", "escala": 0.4 } ]
```

| Dónde | Qué hace |
|---|---|
| `recursos` | Hasta 64 archivos: `modelo` (`.glb`), `textura` (`.png`, `.jpg`) o `sonido` (`.ogg`, `.wav`, `.mp3`). `archivo` es solo el nombre, sin carpetas |
| `textura` en un bloque | La imagen cubre el bloque y se repite cada `escala_textura` metros (por defecto 1); el `color` la tiñe |
| `modelos` | Modelos colocados en el mundo (hasta 500): `pos`, `giro`, `escala` (número o `[x, y, z]`) y `solido` (con `true` se choca con él: una caja de su tamaño) |
| `modelo` en un tipo de enemigo o un NPC | Se ve con ese modelo (el enemigo, a su `tamano`; el NPC, a su `escala`); el choque no cambia |
| `musica` | Un sonido que suena en bucle en el mundo (`volumen_musica` en decibelios, por defecto −8) |
| Acción `sonido` en un evento | Hace sonar un sonido al jugador o a todos |

- **Cómo llega a los jugadores:** el servidor lee y **revisa** los archivos al arrancar (si falta uno o está dañado,
  no arranca y dice cuál). Al entrar, el jugador descarga los que no tenga (quedan en su caché por su huella
  SHA-256, así no se vuelven a descargar), los **revisa otra vez** y el mundo se completa: mientras tanto se ve con
  sus colores normales. El servidor solo entrega los archivos de su mundo.
- **Límites:** 16 MB por modelo, 8 MB por textura o sonido, 64 MB en total por mundo; texturas de hasta 2048 píxeles
  de lado; los modelos con las mismas reglas que los avatares (sin enlaces a archivos externos, límites de nodos,
  mallas, vértices e imágenes).
- **Animaciones y colisión:** si el `.glb` trae animaciones, se reproduce en bucle la primera (o la que diga
  `"animacion"`), también en los modelos de NPC y enemigos. Un modelo `"solido"` choca con una caja que lo contiene
  entero o, con `"colision": "piezas"`, con una caja por cada malla (un arco deja pasar por el hueco); el servidor de
  Rust calcula las mismas cajas.
- **Limitaciones:** la colisión por piezas son cajas, no la malla exacta. (El editor sí coloca modelos con el
  ratón, propios o de la Biblioteca, y muestra las texturas de los bloques.)
- **Ejecutables:** la exportación incluye las carpetas `mundos/*/` del proyecto. No se ha probado todavía con un
  ejecutable exportado.

## Después de los 5 hitos: ideas para seguir
- **Avatares**: ojos que miran con blend shapes (para VRM sin huesos de ojos) y UV animadas de MToon.
- **Realidad virtual**: tomar objetos con las manos y versión para Quest sin PC.
