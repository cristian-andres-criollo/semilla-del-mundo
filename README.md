# Semilla del Mundo 🌱

Proyecto de investigación y desarrollo inspirado en **"La Semilla" (The Seed)** del anime
*Sword Art Online*: un paquete que permite a cualquier persona crear su propio mundo
multijugador, administrado automáticamente por un sistema llamado **Cardinal**.

La Semilla es un **motor**: no trae un juego fijo, sino lo necesario para que cualquiera cree los suyos. Su
**especificación** ([`especificacion/`](especificacion/README.md)) describe el formato de los mundos, las reglas, los
eventos, el Nexus y el protocolo de red **sin depender de ningún programa externo**. La implementación de
referencia está hecha sobre **Godot 4** (GDScript):

- **Servidor autoritativo (Cardinal):** el servidor decide qué pasa en el mundo y valida lo que hacen los jugadores.
- **Mundos como datos:** un mundo es un archivo `.seed` (JSON). Crear un mundo nuevo no requiere programar.
- **Mundos compartidos:** el servidor envía el mundo a cada jugador al conectarse.
- **Combate validado:** vida, niveles y enemigos con inteligencia en el servidor; el cliente no puede hacer trampa.
- **Viaje entre mundos:** cada mundo es un servidor; tu personaje viaja por portales y su nivel se **convierte** a las reglas de cada mundo (registro compartido: el **Nexus**).
- **Editor de mundos:** crea mundos con el ratón dentro del juego, pruébalos y publícalos.
- **Vida en el mundo:** objetos e inventario que viajan entre mundos, NPCs con misiones, chat y grupos.
- **Nexus en red y cuentas:** mundos en varias PCs compartiendo personajes con contraseña; Docker y ejecutables.
- **Cada mundo, su juego:** reglas propias (estadísticas, fórmulas, habilidades), eventos sin código, modelos, texturas y sonidos propios, kit del creador y un pasaporte universal entre mundos.
- **Sin depender de Godot:** jugadores, mundos y el editor colaborativo hablan un **protocolo abierto** propio ([WebSocket + TLS + JSON](especificacion/protocolo.md)) que cualquier lenguaje puede usar; el Nexus y el servidor de los mundos (Cardinal) están escritos en Rust ([`servidor/`](servidor/README.md)); y el juego usa el motor gráfico propio **«Semilla»**, que parte de Godot con licencia MIT ([Godot-semilla](https://github.com/cristian-andres-criollo/Godot-semilla)).
- **Cardinal autónomo:** cuida el mundo sin personal humano: moderación automática, vigilancia, equilibrio de la dificultad y el botín, encargos que inventa para los NPC (con la voz que les da la IA), copias de seguridad y reparación ([cardinal.md](especificacion/cardinal.md)).
- **Seed Nexus:** Semillas de dueños distintos conectadas: un portal lleva a un mundo de otra Semilla y el directorio público permite **explorar mundos** desde el juego ([federacion.md](especificacion/federacion.md)).
- **Se ve y se oye bien:** agua con olas y reflejos y lava que fluye (shader propio), personajes que caminan, saltan, caen y se desploman al morir, y viento, pájaros de día, grillos de noche y música de fondo, todo sintetizado sin archivos (volumen aparte en Ajustes).
- **Paquete único:** el juego trae el editor y los servidores; **«Publicar mi mundo»** arranca el servidor de tu mundo sin tocar comandos.

## Hoja de ruta
| Hito | Descripción | Estado |
|---|---|---|
| 1 | Servidor autoritativo y clientes en red | ✅ |
| 2 | El mundo como datos (`.seed`) | ✅ |
| 3 | Combate y estadísticas validadas por Cardinal | ✅ |
| 4 | Viajar entre mundos con conversión de personaje (Nexus y portales) | ✅ |
| 5 | Editor de mundos dentro del juego | ✅ |
| Fase A | Pulido: movimiento fluido, cámara, animaciones, pruebas automáticas | ✅ |
| Fase B | Objetos e inventario, NPCs y misiones, chat y grupos | ✅ |
| Fase C | Nexus en red, cuentas con contraseña, Docker y ejecutables | ✅ |
| Fase D | Cardinal con IA, avatares VRM, realidad virtual, edición colaborativa | ✅ |
| Fase E | Seguridad: cifrado (TLS y HTTPS) y un personaje en un solo mundo | ✅ |
| Fase F | La Semilla como motor: reglas, eventos y contenido de cada mundo, kit del creador, pasaporte | ✅ |
| Fase G | Independencia: especificación propia, protocolo abierto, servidor sin Godot y motor propio «Semilla» | ✅ |
| Fase H | La Semilla de SAO: Cardinal autónomo, Semillas federadas, directorio de mundos y paquete único | ✅ |

## Ramas del repositorio
| Rama | Contenido |
|---|---|
| `main` | Rama principal: presentación y código estable del proyecto Godot (carpeta `semilla/`) |
| `feature/codigo` | Rama de trabajo del código; los avances se fusionan a `main` |
| `feature/documentos` | Documentos de planificación y cronograma (.docx) |

## Probarlo
**Instalar la app** (de las versiones publicadas de este repositorio, o de la pestaña Actions):

| Sistema | Descarga | Cómo se instala |
|---|---|---|
| Windows | `SemillaDelMundo-Windows-Instalador.exe` | Ábrelo y sigue los pasos: queda en el menú Inicio y en el escritorio, y se quita desde «Agregar o quitar programas». Como la app aún no está firmada, Windows puede avisar: «Más información» → «Ejecutar de todas formas». También hay una versión portátil (`.zip`). |
| macOS (Apple Silicon e Intel) | `SemillaDelMundo-macOS.dmg` | Ábrelo y arrastra «Semilla del Mundo» a Aplicaciones. La primera vez: clic derecho en la app → «Abrir» (no está firmada con una cuenta de Apple). |
| Linux (Ubuntu, Debian, Mint…) | `semilla-del-mundo_X.Y.Z_amd64.deb` | Doble clic, o `sudo apt install ./semilla-del-mundo_*.deb`. Queda en el menú de aplicaciones. |
| Linux (cualquiera) | `semilla-del-mundo-linux.tar.gz` | Descomprímelo y ejecuta `./instalar.sh` (sin permisos de administrador; `./desinstalar.sh` la quita). |

La app trae el juego, el editor de mundos y los servidores. En Windows y Linux trae además las **herramientas para
desarrolladores** (en Windows, una parte opcional del instalador): el **«Editor de la Semilla»**, el editor del motor
con el proyecto del juego, para cambiar cómo funciona por dentro. El proyecto se copia a tu carpeta
(`Documentos\Semilla\Proyecto` en Windows, `~/Semilla/Proyecto` en Linux), donde puedes modificarlo, y no se borra al
desinstalar. (En macOS llegará cuando el motor tenga su editor para Mac.) Ábrela y elige **Jugar**, **Crear**,
**Publicar** o **Mi cuenta** (F1 muestra la ayuda y los controles, que se pueden cambiar en Ajustes). **Publicar**
arranca el servidor de tu mundo y entras a jugar; tus amigos entran con **Jugar → Avanzado**, tu IP y el puerto.
La primera vez el juego les muestra la *huella* de tu mundo y les pregunta si confían (como SSH); después entra
directo, y si el certificado cambia avisa, por si otro servidor se hace pasar por el tuyo. Tus mundos y personajes se
guardan aparte y no se borran al desinstalar.

**Publicar en internet** (que entren desde fuera de tu casa):
- **Desde tu computador:** abre el puerto del mundo (7777, TCP) en tu router y comparte tu IP pública. El mundo
  está en línea mientras tengas el juego abierto.
- **En un servidor en la nube** (siempre en línea): en un VPS con Linux y Docker, clona este repositorio, copia
  `.env.ejemplo` a `.env` (cambia `NEXUS_CLAVE` y pon en `IP_PUBLICA` la IP del VPS), ejecuta
  `docker compose up -d --build` y abre el puerto 7777 en el cortafuegos del VPS. Los jugadores entran con esa IP.

**Desarrollar:** descarga el motor propio **«Semilla»** de sus [versiones publicadas](https://github.com/cristian-andres-criollo/Godot-semilla/releases)
(`semilla-linuxbsd-editor.zip` o `semilla-windows-editor.zip`; también funciona [Godot 4.7](https://godotengine.org/), del
que parte) y sigue el README de la carpeta [`semilla/`](semilla/README.md): donde ponga `godot`, usa el programa del
motor Semilla. Las pruebas automáticas y los ejecutables publicados ya usan el motor Semilla.
Para un servidor completo (Nexus + mundos) con Docker: `docker compose up -d --build`, con los servidores de Rust y sin Godot (ver el mismo README).
