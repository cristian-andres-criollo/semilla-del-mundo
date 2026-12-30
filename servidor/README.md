# Servidores de la Semilla sin Godot

Aquí están los servidores de la Semilla escritos en **Rust**, sin Godot ni ningún otro motor. Siguen la
[especificación](../especificacion/) al pie de la letra: cualquier mundo, cliente o herramienta que la cumpla
puede hablar con ellos.

| Programa | Qué hace | Estado |
|---|---|---|
| [`nexus/`](nexus/) → `semilla-nexus` | Guarda los personajes (cuentas, sesiones, pasaporte) y sabe qué mundos están en línea. [`nexus.md`](../especificacion/nexus.md) | ✅ Completo |
| [`cardinal/`](cardinal/) → `semilla-cardinal` | El servidor de un mundo: lo simula, valida a los jugadores y guarda en el Nexus. [`mundo.md`](../especificacion/mundo.md), [`formulas.md`](../especificacion/formulas.md), [`protocolo.md`](../especificacion/protocolo.md) | ✅ Completo |

Hace falta [Rust](https://rustup.rs) (1.85 o más nuevo). Se compilan los dos a la vez:

```
cd servidor
cargo build --release      # target/release/semilla-nexus y target/release/semilla-cardinal
cargo test                 # pruebas propias de los dos
```

## Cardinal

El servidor de un mundo. Los jugadores de la Semilla (el juego de Godot), el cliente en Python de las pruebas o
cualquier programa que hable el [protocolo](../especificacion/protocolo.md) se conectan a él **igual que a un
mundo servido por Godot**.

```
./target/release/semilla-cardinal --mundo=../semilla/mundos/inicio.seed --puerto=7777 --nexus=datos-nexus
```

La primera vez crea su certificado en `tls/mundo.crt` (con su llave `tls/mundo.key`, que nunca se comparte); los
jugadores lo usan para verificar el servidor (`--cert-servidor=mundo.crt`). También acepta los certificados que crea
Godot (`--cert=… --llave=…`). `semilla-cardinal --ayuda` muestra todas las opciones; `--crear-certificado=BASE` crea un certificado para compartirlo
entre varios mundos.

**Mundos de Godot y de Rust juntos.** Si comparten el Nexus (la misma carpeta o el mismo servicio en red), un
jugador viaja por un portal de un mundo servido por Godot a otro servido por Rust y vuelve, con su nivel, su
inventario y su pasaporte. Las pruebas lo comprueban.

### Qué hace ya

- Lee y revisa el mundo (`.seed` v1 y v2): bloques (también girados), aparición, límite de caída, enemigos,
  objetos en el suelo y portales.
- **Las reglas del mundo**: estadísticas, fórmulas de daño y de experiencia (la misma calculadora segura que la
  referencia), ataque básico, movimiento, ranuras y habilidades (enemigo, área y sobre uno mismo, con coste y espera).
- Movimiento con gravedad, salto y choques contra los bloques; enemigos que persiguen y atacan; botín, inventario,
  equipo y consumibles; subir de nivel; morir y reaparecer; regeneración de recursos.
- **Eventos** (la lógica de cada mundo, sin código): zonas, variables del mundo, marcas del jugador, condiciones,
  `esperar`, puertas que se abren, bloques que se mueven (también en el servidor: chocan donde se ven), enemigos que
  aparecen, trampas, logros, mensajes y sonidos, con los mismos límites que la referencia.
- **Contenido propio**: lee y revisa los modelos (.glb), texturas y sonidos de la carpeta del mundo (los mismos
  límites que la referencia), los reparte por trozos con confirmación identificados por su huella SHA-256, y los
  modelos sólidos chocan (una caja del tamaño del modelo, calculada de su glTF).
- **Avatares VRM**: recibe el avatar de cada jugador por trozos, comprueba su huella y lo revisa (VRM 0.x o 1.0,
  los mismos límites que la referencia), lo guarda en su caché (`--avatares=CARPETA`) y lo reparte a quien no lo
  tenga; al viajar, el avatar viaja también.
- **NPC que conversan con IA** (opcional: cadena Groq → OpenRouter → Gemini → Ollama con las variables
  `GROQ_API_KEY`, `OPENROUTER_API_KEY`, `GEMINI_API_KEY` y `--ia[=URL]`, `--ia-orden`, `--ia-espera`): personalidad y
  misiones en las instrucciones, historial corto, límite por jugador, y el diálogo fijo si la IA tarda, falla o
  está apagada.
- **El Nexus como carpeta compartida o en red** (`--nexus=https://IP:7800 --nexus-clave=… --nexus-cert=nexus.crt`),
  el de Rust o el de Godot, con el certificado del Nexus fijado. Los pedidos van en segundo plano: el juego nunca
  se detiene esperando a la red.
- Cuentas y sesiones con el Nexus (un personaje en un solo mundo), guardado cada 5 s y al salir, viajes por
  portales y el **pasaporte** (marcas, mundos visitados y logros que otros mundos pueden leer).
- **NPC y misiones**: hablar con un NPC cercano, aceptar, avanzar (derrotar y recolectar), entregar y recibir
  la recompensa (objetos y experiencia), misiones repetibles. `/decir` responde con el diálogo fijo del NPC.
- **Chat y grupos**: canal general, privados (`/p`), grupos de hasta 4 (`/invitar`, `/aceptar`, `/rechazar`,
  `/salir`, `/g`) que comparten la experiencia y las misiones, `/decir`, `/pasaporte` y `/ayuda`, con anti-spam.
- El protocolo completo de conexión: WebSocket + TLS, `bienvenida`/`hola`, entidades (`aparecer`, `estado` 30 veces
  por segundo, `cambio`), efectos, avisos y latido.

### El Cardinal autónomo

Como el Cardinal de la novela, cuida el mundo **sin personal humano** ([cardinal.md](../especificacion/cardinal.md)):

- **Moderación automática**: tapa el lenguaje ofensivo (también disfrazado, como «m13rd4»), y las faltas suben solas
  de aviso a silencio y a expulsión; los jugadores pueden `/reportar` (con las últimas frases del reportado) y
  `/bloquear` a quien los moleste, en todos los mundos. El dueño revisa todo y veta o perdona desde la app
  (**Publicar → Moderación**), sin detener el mundo.
- **Vigilancia (el segundo núcleo)**: cada segundo revisa que todo cumpla las reglas y corrige lo imposible
  (posiciones, vida, inventario, enemigos perdidos).
- **Equilibrio automático**: cada 5 min ajusta la dificultad y el botín de cada tipo de enemigo según cómo se juega
  (si mata demasiado, si cae enseguida, si se «farmea»), dentro de los límites del dueño (`equilibrio.json`).
- **Encargos**: da a cada NPC misiones nuevas hechas con lo que hay en el mundo (las reglas las pone el Cardinal y
  se revisan como las del creador); con la IA activa, el NPC las escribe con su personalidad.
- **Auto-mantenimiento**: el Nexus hace copias de seguridad cada hora y repara solo un personaje dañado.
- **Aislamiento de fallos** (`supervisor.rs`): la IA, los eventos, los encargos, el equilibrio, la vigilancia, el
  reparto de archivos y cada mensaje de un jugador corren supervisados. Si uno falla, solo ese se detiene y se vuelve
  a intentar (1, 2, 4… hasta 30 s); con 5 fallos en un minuto se apaga y el mundo sigue sin él. Un mensaje que falla
  se descarta sin afectar a los demás. Solo si falla el núcleo (mover, combate, portales), el Cardinal guarda a todos
  y se reinicia. Para investigar: `--inyectar-fallo=ia:5` (provoca fallos), `--sin-supervisor` (comportamiento
  anterior) y `--estado-supervisor=RUTA.json` (estado de cada subsistema, cada segundo).
- Todo queda escrito para el dueño en `--cardinal=CARPETA` (`registro.jsonl`, `reportes.jsonl`, `sanciones.json`);
  las palabras propias van en `moderacion.json`.

### Lo que queda

Ya hace todo lo que hace el Cardinal de Godot, y son estos servidores los que se publican en Docker
(`docker compose up -d --build` en la raíz). El juego (el cliente) usa el motor propio «Semilla»
([Godot-semilla](https://github.com/cristian-andres-criollo/Godot-semilla)), no el Godot oficial.

### La federación: Semillas de dueños distintos conectadas

Con un `federacion.json` en su carpeta, el Nexus conecta su Semilla con las de otros dueños
([federacion.md](../especificacion/federacion.md)): un portal con destino `mundo@semilla` lleva a un mundo de otra
Semilla, donde el jugador entra como **visitante** con un pase de viaje (sin contraseña) y el certificado del mundo
de destino; al volver trae su pasaporte (o todo, si las dos Semillas se dan confianza completa). `GET /directorio`
publica los mundos en línea para que cualquiera los encuentre.

El juego lo muestra en «Explorar mundos»: un jugador que confía en un Nexus ve los mundos de esa Semilla y de sus
amigas (cada uno con su certificado) y entra con un clic.

## El Nexus

Es un reemplazo directo del servicio de Godot (`--nexus-servicio`). Usa las mismas opciones, la misma carpeta
de datos (con los mismos archivos) y las mismas respuestas, así que:

- los mundos se conectan a él igual que antes, sin cambiar nada;
- una carpeta del Nexus creada por Godot sirve tal cual (y al revés);
- las contraseñas guardadas por Godot siguen funcionando (el mismo hash con sal).

```
./target/release/semilla-nexus --nexus-clave=UNA-CLAVE-LARGA --nexus=datos-nexus
```

Al arrancar por primera vez crea su certificado en `datos-nexus/tls/nexus.crt`. Los mundos se conectan con
`--nexus=https://IP:7800 --nexus-cert=nexus.crt --nexus-clave=UNA-CLAVE-LARGA`. `semilla-nexus --ayuda` muestra
todas las opciones.

- **No necesita Godot**: un programa de unos 2 MB que funciona en cualquier servidor.
- **Atiende varios pedidos a la vez** (uno por hilo, hasta 256), con 10 s como máximo cada uno.
- **Escribe los archivos de forma segura**: primero en uno temporal y luego lo renombra, así un apagón nunca
  deja un personaje a medio escribir.
- **Se apaga enseguida y en orden** con `docker stop` o Ctrl+C: termina los pedidos en curso (como mucho 3 s) y
  sale sin dejar nada a medio escribir.
- Compara la clave del Nexus en tiempo constante y guarda la llave del certificado solo legible por su dueño.

## Pruebas

```
cd servidor && cargo test && cargo build --release
cd ../semilla
CARDINAL=../servidor/target/release/semilla-cardinal bash pruebas/prueba_cardinal_rust.sh
bash pruebas/prueba_cardinal_autonomo.sh
NEXUS_RUST=../servidor/target/release/semilla-nexus bash pruebas/prueba_red.sh
```

`prueba_cardinal_autonomo.sh` (sin Godot: el servidor de Rust, dos jugadores en Python y un Ollama falso) comprueba
la moderación, los bloqueos, los reportes, los encargos (con la voz que les da la IA), el equilibrio, el registro, las
copias de seguridad y la reparación de un personaje dañado.

`prueba_federacion.sh` conecta dos Semillas (dos Nexus con sus certificados y su clave del par) y un jugador de
Godot viaja de una a otra como visitante y vuelve con su pasaporte.

`prueba_cardinal_rust.sh` arranca mundos servidos por Cardinal en Rust y les conecta jugadores de Godot (combate,
objetos, niveles, chat y grupos, NPC y misiones, eventos, pasaporte, contenido propio, avatares, NPC con IA, viajes, el Nexus en red, guardar y volver, contraseñas, un personaje en un solo mundo), el cliente en
Python y un viaje mixto entre un mundo de Godot y uno de Rust. Todo se ejecuta en GitHub en cada cambio.
