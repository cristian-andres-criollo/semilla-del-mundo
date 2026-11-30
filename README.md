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
**Jugar y publicar tu mundo:** descarga el paquete de tu sistema (`semilla-windows.zip` o `semilla-linux.tar.gz`, en las
versiones publicadas de este repositorio o en la pestaña Actions). Trae el juego (`Semilla.exe`), el editor de mundos y
los servidores (`semilla-cardinal`, `semilla-nexus`). Ábrelo, elige un mundo y pulsa **«Publicar mi mundo»**: el juego
arranca el servidor, entras a jugar y se abre la carpeta con el certificado `mundo.crt`, que es lo que tus amigos
necesitan (junto con tu IP) para unirse. Para que entren desde fuera de tu casa, abre ese puerto (7777) en tu router.

**Desarrollar:** descarga el motor propio **«Semilla»** de sus [versiones publicadas](https://github.com/cristian-andres-criollo/Godot-semilla/releases)
(`semilla-linuxbsd-editor.zip` o `semilla-windows-editor.zip`; también funciona [Godot 4.7](https://godotengine.org/), del
que parte) y sigue el README de la carpeta [`semilla/`](semilla/README.md): donde ponga `godot`, usa el programa del
motor Semilla. Las pruebas automáticas y los ejecutables publicados ya usan el motor Semilla.
Para un servidor completo (Nexus + mundos) con Docker: `docker compose up -d --build`, con los servidores de Rust y sin Godot (ver el mismo README).
