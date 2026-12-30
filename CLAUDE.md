# Memoria del proyecto: La Semilla del Mundo

Este archivo se carga solo al empezar cada sesión de Claude Code en este repositorio. Es la memoria del proyecto:
qué es, cómo se trabaja, qué decidió el dueño y en qué va el plan. **Mantenerlo al día** cuando cambie algo
importante (una decisión, una fase terminada, una regla nueva).

## Qué es

Un motor y una app al estilo de «La Semilla» (The Seed) de SAO: cualquiera instala, crea un mundo (un juego
completo), lo publica en internet y otros entran; el **Cardinal** (con IA opcional) lo cuida solo.

- `semilla/`: el juego y el editor en GDScript, sobre el **motor propio «Semilla»** (fork de Godot 4.7.2,
  repo `cristian-andres-criollo/Godot-semilla`, versión en `SEMILLA_VERSION` de `.github/workflows/pruebas.yml`).
- `servidor/`: servidores en Rust: `semilla-cardinal` (el mundo; el que usa «Publicar»), `semilla-nexus`
  (cuentas, viajes, federación) y `semilla-relevo` (entrar con código corto sin abrir puertos).
- `especificacion/`: formato `.seed`, protocolo (WebSocket + TLS + JSON), Cardinal, Nexus, federación,
  **hoja de ruta (`hoja-de-ruta.md`) y plan de acción (`plan-de-accion.md`)**.
- `investigacion/`: mediciones e informes (acoplamiento, fallos, carga, CPU) y el **tablero de avance**.

## Reglas del dueño (respetarlas siempre)

- **Responder siempre en español**, claro y sin jerga innecesaria.
- **Commits autorizados**: «tienes autorización para subir los commits; no me estés preguntando, subes un commit y
  sigues con la siguiente tarea». Rama de trabajo: la que indique la sesión (la última fue `claude/stoic-meitner-xn86m1`).
- **Trabajo seguido (pedido del dueño, 2026-12-24)**: «terminas una jornada, la subes sin preguntarme; si ves que
  todo bien, la subes, y continúas con la siguiente jornada, con la siguiente fase del plan». Al cerrar un sprint
  (pruebas en local bien), subir los commits, actualizar el tablero y seguir con el siguiente sprint sin preguntar.
- **No** publicar releases, **no** fusionar PRs, **no** lanzar la beta sin que el dueño lo pida.
- **La tesis está en pausa**: «no hagas nada de la tesis por ahora, solo del proyecto».
- **Solo el programa y el motor**: nada de plantillas de juego por ahora.
- **La beta cerrada la decide el dueño**: no insistir con eso. Plan del dueño (2026-12-25): beta cerrada de **junio a
  diciembre de 2028** (6 meses), con gente de foros que prueba por gusto; quien participa se queda con el programa.
- **Modelo**: el programa es **100 % gratuito**, con «dos o tres cositas» limitadas para cubrir dominio, descargas y
  servidores en línea; cuáles, las decide el dueño (por definir). No elegirlas por él.
- **Decisiones de presupuesto del dueño**: firma de código en Windows, relevo y directorio oficiales en la nube.
- El dueño trabaja en una **laptop Intel Core i5 con 16 GB de RAM**: todo debe correr fluido ahí.
- Zona horaria del dueño: **Colombia (America/Bogota)**. Plan de Claude: **Pro** (el cupo se recarga en bloques
  de ~5 horas).

## Cómo se trabaja

- Lo mismo se implementa **en los dos servidores** (Godot y Rust) con los mismos resultados, y se prueba en los dos.
- Cada cambio va con pruebas (`semilla/pruebas/`) y documentación (README, `especificacion/`).
- Motor para probar en local: `bash .github/scripts/descargar_motor.sh` (deja el binario en `/tmp/motor-semilla/`),
  y `GODOT=<ese binario>`. Pruebas GDScript: `$GODOT --headless --path semilla -s res://pruebas/prueba_X.gd`;
  pruebas de red: `bash semilla/pruebas/prueba_X.sh`; Rust: `cd servidor && cargo test`.
- Correr las pruebas **en headless**, como el CI. Con ventana (xvfb), 3 casos de copiar/pegar del editor fallan
  porque usan el portapapeles real: no es un error.
- Antes de medir rendimiento o correr pruebas de red, **cerrar los procesos viejos** (bots, servidores): si no,
  la máquina se satura y las pruebas fallan por tiempos.
- La máquina de la nube no tiene GPU: los FPS no sirven; medir **conteos** (llamadas de dibujo, objetos, triángulos).
- **GitHub Actions**: del 2026-12-09 al 15 la cuenta estuvo sin cupo (límite de gasto) y GitHub no arrancaba los
  trabajos. El **2026-12-16 el dueño hizo público el repositorio** y en repositorios públicos Actions es gratis: las
  pruebas vuelven a correr en GitHub. Igual conviene correr en local las pruebas afectadas antes de cada commit. La
  compilación para macOS sigue apagada (`if: false` en `.github/workflows/publicar.yml`) por decisión del dueño.

## Tablero de avance

- Publicado en https://claude.ai/artifact/F9sQHJmRzSatq5j1J58r7Y (pestañas Jornada y Proyecto).
- Fuente: `investigacion/tablero/tablero.html` + `investigacion/tablero/datos.json`. La página relee `datos.json`
  cada minuto. Para actualizarlo: editar `datos.json` (estados, avance, burndown, commits, cifras) y volver a
  publicar el Artifact con esa URL, pasando `datos.json` en `files`.
- El plan general **no muestra fechas ni duración**: se mide en sprints (S1, S2…).
- **Jornada automática (pedido del dueño, 2026-12-15)**: cada día hay una jornada nueva y, si se cumplen todas las
  metas antes de que acabe el día, se reemplazan por las del día siguiente (las cumplidas quedan en «cumplidas»).
  La página lo hace sola con la hora de Bogotá aunque `datos.json` sea viejo, y `actualizar.py` lo guarda: cualquier
  orden en un día nuevo archiva la jornada anterior (`jornadas_anteriores`) y abre la de hoy; `terminar` de la
  última meta trae las siguientes; `empezar` de una tarea del plan que no estaba la agrega; `agregar` y `nueva`
  existen. Las próximas metas salen de `proximas_jornadas` (lista de `{titulo, tareas}`) o, si está vacía, de las
  tareas «por hacer» del plan en orden de sprint (2 por día).

## El giro: motor para cualquier género (decidido por el dueño el 2026-12-09)

La Semilla de SAO era un motor con el que se hicieron juegos de muchos géneros; la nuestra debe servir igual, no
ser un juego de rol configurable. Plan en `especificacion/hoja-de-ruta.md` («El giro»), por sprints:
**A** núcleo general (S16 entidades por componentes, S17 red general, S18 código por entidad) · **B** juego
programable (S19 HUD/puntos/equipos/rondas, S20 WASM) · **C** mundos y física (S21 física, S22 vóxeles por
trozos, S23 predicción) · **D** herramientas (S24 editor de entidades, S25 biblioteca) · **E** S26 mundos de
prueba de seis géneros. Código del creador en dos capas: Código Semilla (común) y WASM (avanzado). El rol actual
pasa al núcleo nuevo sin perder nada. Los mundos de cada género son **pruebas del motor**, no plantillas.

- **S16 ✅ (2026-12-09)**: entidades por componentes (`especificacion/entidades.md`, `tipos_entidad` + `entidades`
  en el `.seed`; componentes modelo, colision, vida, recogible, movimiento, etiqueta). Godot: `core/entidades.gd`
  (validación), `core/entidad.gd` (nodo), clase de red `entidad`; Rust: `entidades.rs` + `juego.rs`. 44 casos
  compartidos en `especificacion/casos_entidades.json`; prueba de red en los dos servidores
  (`pruebas/prueba_entidades_red.sh`, mundo `pruebas/arena_entidades.seed`).
- **S17 ✅ (2026-12-15)**: red general. Las entidades viajan por componentes (`comps`: en `aparecer` solo lo que
  difiere del tipo, en `cambio` solo los campos cambiados, `null` quita); `entidades[].id` y `componentes` propios;
  componente `red {distancia}` (0 = la ven todos); acción de evento `cambiar_entidad` (aún no en Código Semilla:
  llega con S18); rejilla de interés en Godot (`red/protocolo.gd`) y Rust (`juego.rs`). Editor: herramienta Entidad
  (tecla 0), «Juego del mundo → Entidades», Inspector y Jerarquía. Casos compartidos en `casos_entidades.json`
  (validar, combinar, diferencia, eventos); prueba de red `pruebas/prueba_red_entidades.sh`.
- **S18 ✅ (2026-12-15)**: código por entidad. `tipos_entidad.X.codigo` con sucesos `usar` (E), `tocar`, `danio`,
  `tecla` (teclas de acción Z, X, C, V; mensajes `usar_entidad` y `tecla` del protocolo) y `cada`
  `{segundos, codigo}`; variables `entidad.*` y `memoria.N`; acciones `cambiar`, `cambiar_entidad` (también en el
  código de los eventos), `crear_entidad`, `borrar`, `borrar_entidad`; topes: 100 entidades creadas por código,
  200 ejecuciones por segundo. Godot: `cardinal/eventos.gd` + `cardinal/cardinal.gd`; Rust: `eventos.rs` +
  `juego.rs`. Casos en `casos_codigo.json`; prueba de red `pruebas/prueba_codigo_entidades.sh`; editor:
  «Juego del mundo → Entidades» con código por suceso y «Revisar el código».
- **S19 ✅ (2026-12-15)**: la partida (`especificacion/partida.md`, sección `partida` del `.seed`): equipos (2-8,
  reparto al de menos jugadores), rondas (`duracion`, `puntos_para_ganar`, `espera`, `reiniciar`), HUD (textos con
  `{puntos}`, `{equipo}`, `{tiempo}`, `{mundo.V}`…, marcador, 6 lugares) y anuncios; acciones `sumar_puntos`,
  `poner_equipo`, `terminar_ronda`, `anunciar`; eventos `ronda_empieza`/`ronda_termina` (`ganador_equipo`);
  mensajes `partida` y `anuncio`; en jcj los del mismo equipo no se dañan. Godot: `core/partida.gd`,
  `cardinal/partida.gd`, `cliente/hud_partida.gd`; Rust: `partida.rs` + `juego.rs`. Casos en `casos_partida.json`
  y `casos_codigo.json`; prueba de red `pruebas/prueba_partida_red.sh`.
- **S20 ✅ (2026-12-24)**: código avanzado en WebAssembly (`especificacion/wasm.md`): recurso `"tipo": "wasm"`
  (solo del servidor, no se reparte) y acción `wasm("modulo", "funcion", F…)` en Código Semilla. Intérprete propio
  igual en los dos: `semilla/core/wasm.gd` y `servidor/cardinal/src/wasm.rs` (revisión de tipos, sin recursión,
  100 000 pasos por llamada, 300 000 por segundo en el mundo, 32 páginas, 200 llamadas anidadas). Importaciones del
  módulo `semilla`: mensaje, anunciar, leer, cambiar, sumar_puntos, dar_objeto, registrar (se aplican al terminar).
  Casos: `casos_wasm.json` (4976 llamadas, regenerar con `pip install wasmtime` y
  `python3 especificacion/generar_casos_wasm.py`); ejemplo en Rust `especificacion/wasm_ejemplo/` (compilar con
  `rustup target add wasm32-unknown-unknown`). Pruebas: `prueba_wasm.gd`, `cargo test wasm`,
  `pruebas/prueba_wasm_red.sh`. GDScript da ~1,4 M pasos/s.
- **S21 ✅ (2026-12-24)**: física general (`especificacion/fisica.md`): componentes `fisica` (rigido/proyectil:
  gravedad, rebote, friccion, velocidad, vida_s, empujable), `sensor` (`entrar`/`salir`) y `vehiculo` (E para subir y
  bajar; va hacia donde apuntan las teclas); acciones `empujar`, `empujar_entidad`, `lanzar`; sucesos `chocar`
  (`choque_x/y/z/fuerza`), `subir`, `bajar`; variables `entidad.vx/vy/vz`. Mismo motor: `Cuerpo::paso_fisico`
  (fisica.rs) y `core/fisica.gd` (en GDScript con floats de 64 bits: los Vector3 de Godot son de 32), pasos de
  1/30 s; casos `casos_fisica.json` (regenerar con `GENERAR_CASOS_FISICA=1 cargo test fisica`). Godot arma los
  bloques desde las cajas de la escena (`Fisica.bloques_de`). Las entidades que se mueven mandan `estado` y cuentan
  como móviles para el interés. Pruebas: `prueba_fisica.gd`, `pruebas/prueba_fisica_red.sh` (cliente
  `pruebas/cliente_fisica.py`).
- **S22 ✅ (2026-12-24)**: mundos de cubos (`especificacion/voxeles.md`, sección `voxeles`): materiales, generación
  con semilla (ruido de valores con enteros de 32 bits, igual en `voxeles.rs` y `core/voxeles.gd`; casos
  `casos_voxeles.json`, regenerar con `GENERAR_CASOS_VOXELES=1 cargo test voxeles`). No se guardan todos los cubos:
  material = cambio o generación. El cliente genera el mundo y arma los trozos de 16³ cercanos
  (`cliente/voxeles_vista.gd`, caras en `core/voxeles_malla.gd`); teclas Q (romper), F (poner), R (material) en
  `cliente/controles.gd`. Mensajes `voxel` (C→S y S→C) y `voxeles` (al entrar). Rust: choques con
  `Cuerpo::mover_con` + `cajas_cerca`; Godot: cajas para la física general y `ConcavePolygonShape3D` por trozo
  cerca de jugadores y enemigos. Eventos `romper_voxel`/`poner_voxel`, acciones `poner_voxel`/`quitar_voxel`,
  guardado en `voxeles.json` del Cardinal. Pruebas: `prueba_voxeles.gd`, `pruebas/prueba_voxeles_red.sh`.
- **S23 ✅ (2026-12-24)**: predicción en el cliente (`especificacion/prediccion.md`), opcional con
  `"juego": {"prediccion": true}`: el jugador local se mueve con `_mover()` (el mismo de `_simular` del servidor de
  Godot), guarda un historial de entradas numeradas (`entrada.n`) y se corrige con `yo` (n, pos, vel; 30/s, solo al
  dueño) reaplicando las pendientes. Rust: `Jugador.n_entrada` y `yo` en `replicar`; Godot: `jugador.confirmar` desde
  el Cardinal. En mundos de cubos, el cliente con predicción también arma el choque de los trozos cercanos. Prueba:
  `pruebas/prueba_prediccion_red.sh` (cliente `pruebas/cliente_prediccion.py`).
- **S24 ✅ (2026-12-25)**: editor de entidades (`editor/panel_juego.gd`): campos de `fisica`, `sensor` y `vehiculo` y
  código de entrar/salir/chocar/subir/bajar; **Ensayar el código** (depurador: `Eventos.ensayar` vía
  `Mundo.ensayar_codigo`, anota las acciones sin hacerlas); **▶ Probar aquí** (`Red.prueba_aparecer`,
  `Red.camara_editor`; el Cardinal de Godot aparece ahí). Pruebas: `prueba_editor.gd`, `prueba_probar_aqui.gd`.
- **S25 ✅ (2026-12-25)**: piezas compartidas (`especificacion/piezas.md`, `core/piezas.gd`): archivo `.pieza`
  (tipos de entidad + objetos, variables, eventos y recursos con sus archivos en base64); `exportar` sigue
  `crear_entidad`, `objeto.X`, `mundo.X`, `wasm("X")`, `modelo.recurso`; `importar` comparte lo igual y renombra lo
  distinto (`nombre_2`, ajusta código y componentes) y revisa con `Mundo.validar`. Editor: «Guardar como pieza»
  (Entidades), Biblioteca «Mis piezas» / «Importar pieza…» (`user://piezas`), todo en un lote (un Ctrl+Z). Solo del
  editor: los servidores no cambian. Prueba: `prueba_piezas.gd`.
- **S26 ✅ (2026-12-25)**: mundos de prueba de seis géneros en `semilla/pruebas/generos/` (construcción, disparos,
  carreras, plataformas, cartas, rol; tabla en su `README.md`), jugados por `pruebas/cliente_generos.py` contra los
  dos servidores en `pruebas/prueba_generos_red.sh`; el pasaporte lleva `marca.heroe` del de rol al de plataformas.
  **El giro (fases A–E) está completo. Siguiente: fase F desde el 1 de enero de 2027 (S27 Cardinal autónomo).**

- **S27 ✅ (2026-12-25, adelantado a pedido del dueño)**: Cardinal autónomo (`especificacion/cardinal.md` §2, §6, §7):
  retos para cualquier género (`cardinal/retos.gd` = `retos.rs`, casos `casos_retos.json`, regenerar con
  `GENERAR_CASOS_RETOS=1 cargo test retos`; `--retos-cada=MINUTOS` con decimales, `--sin-retos`; avance con
  `progreso_reto` en voxel, usar, romper, sensor, derrotar, sumar_puntos), atrapados (`solido_en`, 3 revisiones,
  sale por arriba), sospechas (`accion_imposible`, 10 en un minuto) e `informe.md` (`escribir_informe` en
  moderación). Pruebas: `prueba_retos.gd`, `pruebas/prueba_autonomia_red.sh` (mundo `arena_autonomia.seed`).
- **S28 ✅ (2026-12-25)**: conversión entre mundos (`especificacion/mundo.md` «La conversión»): sección `conversion`
  {`nivel` (fórmula con `nivel`), `objetos` (equivalencias que entran al catálogo con `equivale_a`), `avatares`};
  `core/conversion.gd` = `conversion.rs` (casos `casos_conversion.json`, `GENERAR_CASOS_CONVERSION=1 cargo test
  conversion`); estadísticas con el nivel convertido, avisos al entrar (`textos_conversion`), avatares bloqueados
  (`Avatares.permitidos`, `poner_avatar`). Pruebas: `prueba_conversion.gd`, `pruebas/prueba_conversion_red.sh`.
- **S29 ✅ (2026-12-25)**: la red de la Semilla (`especificacion/red.md`): Nexus índice `--indice` (`nexus/src/red.rs`:
  `GET /red`, `POST /red/anunciar` {url, cert} verificando con ESE certificado, `POST /red/reportar`; reputación
  = respuestas × antigüedad − reportes; `--red-cada`), la Semilla se anuncia sola con `"red"` en `federacion.json`
  (`anunciarse_en_la_red`), `ClienteHttp::nuevo_pem`; el juego («Explorar mundos», `directorio.gd`) pide `/red` y si no
  `/directorio`. Prueba: `pruebas/prueba_red_semilla.sh`. Viajes abiertos (2026-12-30, `red.md` §5): entre Semillas
  de la red sin clave de par, con boleto de un solo uso que el destino comprueba con el Nexus de origen
  (`/federacion/abierta/{llegada,devolver,boleto}`, `buscar_en_red`, `verificar_boleto`); prueba
  `pruebas/prueba_viaje_abierto.sh`.
- **S30 ✅ (2026-12-25)**: capa de entrada y sentidos (`especificacion/sentidos.md`, `cliente/sentidos/`): `Entrada`
  (fuentes Teclado, Mando, Visor y Puente; `leer()` → mover/mover_mundo/saltar; acciones sueltas → `jugador._hacer_accion`),
  `Sentidos` (golpe, vida, nivel, mensaje, anuncio, posicion → salidas VibracionMando, VibracionVisor, Puente; `ultimo`
  para quien llega tarde), puente UDP local `--puente[=47800]`. Pruebas: `prueba_sentidos.gd`,
  `pruebas/prueba_sentidos_red.sh` (`pruebas/dispositivo_falso.py`). **La fase F está completa.**

- **Fase F (decidida el 2026-12-25, lo primero desde el 1 de enero de 2027; el dueño pidió adelantarla)**: S27 Cardinal autónomo de verdad,
  S28 conversión de personajes entre mundos, S29 el Nexus de la Semilla (red de todos los mundos, publicar con un
  clic), S30 capa de entrada y sentidos enchufable. Solo software. S24–S26 ya están hechos. Calendario por años en
  `especificacion/hoja-de-ruta.md` («Calendario por años»: 2026 año 1 … 2030 publicación, 2031–2045 mejora).

## Estado del plan (actualizado el 2026-12-15)

Hoja de ruta: 5 años de desarrollo con betas cerradas y publicación al público al final del año 5; luego 15 años de
mejora continua.

| Bloque | Estado |
|---|---|
| Año 1: interfaz nueva, F1, teclas reasignables, tutorial, certificados automáticos, publicar en un paso, IA en cadena | ✅ Hecho |
| Años 2-3: editor estilo Unity, biblioteca, lógica con bloques, supervisor de fallos | ✅ Hecho |
| Lógica **con código** (`codigo` en los eventos, Godot y Rust, editor con colores) | ✅ Hecho el 2026-12-09 (`especificacion/codigo.md`, 51 casos compartidos en `especificacion/casos_codigo.json`) |
| Gráficos, sonido, animación, VRM, 2D plano | 🟡 Primera versión. VRM: pelo elástico, expresiones (parpadeo, vocales al hablar, alegría/enojo/tristeza/sorpresa), miran a quien habla (cabeza y ojos), MToon (sombra de color y con textura, MatCap, contorno). VR: menú de muñeca (datos, chat, inventario, frases, teclado), rayo del mando, manos con dedos. Sin probar con visor real |
| Red con cientos de jugadores | 🟡 150 bots en Rust; falta con personas reales |
| Moderación | 🟡 Automática en el Cardinal de Rust (filtro, avisos → silencio → expulsión, `/reportar`, `/bloquear`) y panel del dueño en la app (Publicar → Moderación: vetar, perdonar, quitar veto vía `ordenes.jsonl`); el servidor de Godot también modera igual (filtro, sanciones, `/reportar`, `/bloquear`, vetos; casos compartidos en `especificacion/casos_moderacion.json`), y también tiene la vigilancia, el equilibrio automático y los encargos (`cardinal/encargos.gd`) como el de Rust. Los encargos nuevos llegan al jugador con el mensaje `misiones` del protocolo |
| Rendimiento en laptops i5 | ✅ Partes 1 y 2 hechas (fusión de muñecos, LOD lejano, MultiMesh de bloques, modo liviano Mobile, prueba de rendimiento con un clic); falta medir en una laptop real |
| Cobertura de pruebas ≥ 60 % | 🟡 Rust: 65,9 % de las líneas solo con `cargo test` (`investigacion/cobertura.sh`, informe `investigacion/informes/cobertura-2026-12-09.md`); GDScript sin herramienta para medirlo |
| Investigación: líneas 1 y 3 | 🟡 Primera versión (la tesis está en pausa) |
| Investigación: líneas 2 (ECS) y 4 (comparar motores) | ❌ Pendiente |
| Betas cerradas, firma de código, relevo oficial, publicación | ⏸️ Las decide el dueño |

Sprints cerrados (S1-S12): avatares y VR · reglas · eventos · contenido propio · motor propio y Rust · editor estilo
Unity · editor avanzado · robustez y aspecto · tipo de juego y mecánicas · publicar y aguantar · crear fácil ·
pulido y rendimiento · scripts con código (S13) · rendimiento 2 (S14) · Cardinal en Godot, avatares y VR (S15: SEM-61..90).

## Rendimiento en el i5 del dueño

Informe: `investigacion/informes/cpu-i5-2026-12-07.md`.

- Hecho: muñecos fusionados (de ~20 mallas a 7-8), detalle según la calidad, límite de FPS (30/60/sin límite),
  12 FPS en segundo plano, calidad baja con 3D al 75 % y FSR, nombres con distancia máxima.
- Parte 2 (hecha el 2026-12-09): personajes lejanos como una malla sin sombra (−23 % dibujos en baja), bloques
  repetidos en MultiMesh (400 bloques: 847 → 51 dibujos), Ajustes → Modo de dibujo → Liviano (renderizador Mobile
  vía override.cfg, al reiniciar; +60 % FPS en baja con llvmpipe) y Ajustes → «Probar el rendimiento» (informe en
  el Escritorio). Siguiente: que el dueño corra la prueba en su laptop en modo normal y liviano.
- Para jugar en el i5: calidad baja si la gráfica es integrada, límite de 30 FPS en batería; para publicar,
  el Cardinal de Rust (4× menos CPU y 13× menos memoria que el servidor de Godot).
