# Hoja de ruta (20 años) — Semilla del Mundo y la investigación MVJM

Horizonte: **5 años de desarrollo** con **betas cerradas** (amigos y compañeros, cuando
el dueño lo decida) y **publicación al público al terminar el año 5**; después, **15 años de
mejora continua**. El plan se mide en sprints (S1, S2…), sin fechas. Todo el plan sirve a dos fines a la vez:

1. **El motor** — algo como «La Semilla» de SAO: cualquiera instala, crea **un juego de
   cualquier género** (no un mapa ni una variante de un juego fijo), lo publica en internet y
   otros entran; Cardinal (IA) lo cuida solo; el personaje viaja entre juegos con su pasaporte.
2. **La investigación** — el tratado *Evaluación de resiliencia y acoplamiento en
   arquitecturas de motores (MVJM)* reconoce su límite principal: **no hay prototipo
   ejecutable** (IV.6, V.4). Semilla puede ser ese prototipo y medir de verdad lo
   que el tratado solo pudo estimar sobre diagramas.

## La tesis de maestría

El tratado MVJM se adapta para que la Semilla sea su caso de estudio:

- **Camino A — el marco aplicado a código real.** Las métricas de Martin (Ca, Ce, I, A,
  D), la deuda técnica de Fowler, la localidad de caché y la resiliencia dual se miden
  sobre el código de la Semilla (motor, cliente y servidores en Rust), no sobre
  diagramas. Godot, uno de los paradigmas del Capítulo III, sirve de línea base.
- **Camino B — el núcleo del MVJM dentro del motor.** Event Bus, ECS y Pool Allocator
  como módulo en C++ del motor Semilla, para responder con datos lo que el tratado
  dejó abierto (V.4).
- La Semilla **no se presenta como el MVJM**: es el banco de pruebas donde sus
  decisiones de diseño se implementan y se miden.

## Puente con el tratado: las cuatro líneas de investigación futura (V.4)

| Línea del tratado | Qué haremos en Semilla | Qué se mide |
|---|---|---|
| 1. Instrumentación del Event Bus | Bus de eventos propio con registro de quién publica y quién escucha, en tiempo de ejecución | Grafo de acoplamiento **dinámico** frente al estático (DIA-01); Ca, Ce, I, A, D de Martin sobre código real |
| 2. Layout de memoria del Pool Allocator | Núcleo ECS orientado a datos (Structure of Arrays, un arreglo por tipo de componente) frente a uno polimórfico | Fallos de caché, tiempo por sistema, entidades por fotograma (criterio 3, Acton) |
| 3. Pruebas de aislamiento de fallos | Supervisor de subsistemas: si Audio, IA o un script fallan, se reinician solos sin tumbar el mundo | Tasa de caídas, tiempo de recuperación (tolerancia a fallos, resiliencia dual II.4) |
| 4. Benchmarking comparativo controlado | Escenas de prueba iguales en Semilla, Godot y otros motores | FPS, latencia de actualización, cache misses |

Las mediciones quedan en `investigacion/` (datos crudos + scripts), para que cualquier
capítulo de la tesis se pueda reproducir.

## El giro: un motor para cualquier género (decidido el 2026-12-09)

La Semilla de SAO no era un juego: era un **motor general** con el que se hicieron juegos de todos los géneros, que
compartían el formato y el personaje. Hasta ahora nuestra Semilla era un **juego de rol muy configurable**: el
motor trae fijos el jugador, el enemigo, el NPC y el botín, y el creador solo cambia números, reglas y mapas.
Desde S16 el centro del plan es convertirla en un motor general. Lo que ya existe (rol, Cardinal, Nexus,
pasaporte universal, federación, publicar, avatares, VR) no se tira: se pasa al núcleo nuevo y el rol queda como
un juego más hecho con la Semilla.

Reglas que se mantienen: lo mismo en los dos servidores (Godot y Rust) con casos compartidos; todo con pruebas;
fluido en una laptop i5; **nada de plantillas para el usuario** (los mundos de cada género son pruebas del motor).

### Fase A — Núcleo general (S16–S18)
- **S16. Entidades por componentes**: el creador define sus propios tipos de cosas en el `.seed`
  (`tipos_entidad`) armados con componentes (modelo, colisión, cuerpo, vida, recogible…) y las pone en el mundo
  (`entidades`). Validación con casos compartidos Godot/Rust, aparecen y se replican por la red
  ([entidades.md](entidades.md)).
- **S17. Red general** ✅ (2026-12-15): cualquier componente se replica (no campos fijos); interés por zonas para las
  entidades; el editor las coloca y edita. Hecho: entidades con nombre (`id`) y componentes propios, componente
  `red` (distancia de interés propia), acción `cambiar_entidad`, `aparecer` solo con lo que difiere del tipo y
  `cambio` campo por campo, rejilla de interés en los dos servidores, herramienta Entidad y panel de tipos en el
  editor ([entidades.md](entidades.md)).
- **S18. Código por entidad** ✅ (2026-12-15): cada tipo de entidad puede tener código (Código Semilla) que reacciona a sucesos
  (tocar, usar, recibir daño, temporizador, tecla) y crea, cambia o borra entidades. Hecho: `tipos_entidad.X.codigo`
  con los sucesos `usar`, `tocar`, `danio`, `tecla` y `cada`; variables `entidad.*` y `memoria.N`; acciones
  `cambiar`, `cambiar_entidad` (ahora también en el código de los eventos), `crear_entidad`, `borrar` y
  `borrar_entidad`; tope de 100 entidades creadas por código y de 200 ejecuciones por segundo; mensajes
  `usar_entidad` y `tecla` del protocolo con las teclas de acción Z, X, C y V; el editor escribe y revisa el código
  de cada tipo ([codigo.md](codigo.md#código-por-entidad-s18)).

### Fase B — Juego programable (S19–S20)
- **S19. Pantalla y reglas del juego** ✅ (2026-12-15): sección `partida` del `.seed` ([partida.md](partida.md)):
  equipos, rondas con tiempo y objetivo de puntos, quién gana, HUD propio (textos con marcas, marcador, anuncios),
  acciones `sumar_puntos`, `poner_equipo`, `terminar_ronda`, `anunciar` y eventos `ronda_empieza`/`ronda_termina`,
  en los dos servidores. Los datos guardados del creador pasan a S20.
- **S20. Código avanzado en WebAssembly** ✅ (2026-12-24): recursos de tipo `wasm` que el mundo llama desde
  Código Semilla con `wasm("modulo", "funcion", …)` ([wasm.md](wasm.md)). Intérprete propio e igual en los dos
  servidores (WebAssembly 1.0 + lo que usan los compiladores actuales; revisión de tipos al cargar; límites de
  memoria, pasos y pila), funciones del servidor para avisos, anuncios, variables, puntos y objetos; 4976 llamadas
  compartidas verificadas con wasmtime y un ejemplo escrito en Rust. Los datos guardados del creador quedan para
  más adelante.

### Fase C — Mundos y física (S21–S23)
- **S21. Física general** ✅ (2026-12-24): componentes `fisica` (cuerpos rígidos y proyectiles: gravedad, rebote,
  roce, choque con bloques y terreno, empujes de los jugadores), `sensor` (sucesos `entrar` y `salir`) y `vehiculo`
  (subir con E y manejar), acciones `empujar`, `empujar_entidad` y `lanzar`, suceso `chocar` ([fisica.md](fisica.md)).
  El mismo motor en Godot y Rust (casos compartidos), las posiciones viajan como las de los jugadores.
- **S22. Mundos de cubos y terreno generado** ✅ (2026-12-24): sección `voxeles` ([voxeles.md](voxeles.md)) con
  materiales, generación con «semilla» (plano o colinas, por capas) igual en Godot y Rust; cada cliente genera el
  mundo y arma solo los trozos de 16³ cerca de su jugador; romper (Q) y poner (F) revisados por el servidor, eventos
  `romper_voxel`/`poner_voxel`, acciones `poner_voxel`/`quitar_voxel`, choques con jugadores, enemigos y cuerpos, y
  guardado de los cambios.
- **S23. Juegos rápidos** ✅ (2026-12-24): con `"juego": {"prediccion": true}` ([prediccion.md](prediccion.md)) el
  cliente mueve a su jugador al instante con el mismo movimiento del servidor, numera sus entradas, y el servidor le
  confirma 30 veces por segundo (`yo`) la última entrada aplicada y su posición; el cliente se corrige y vuelve a
  aplicar las entradas pendientes. En los dos servidores. Y el servidor compensa el retraso al atacar (juzga con dónde
  estaba el objetivo cuando el atacante lo vio, hasta 300 ms atrás; hecho el 2026-12-30).

### Fase D — Herramientas (S24–S25)
- **S24. Editor de entidades y componentes** ✅ (2026-12-25): «Juego del mundo → Entidades» arma un tipo con todos
  los componentes (también física, sensor y vehículo) y su código por suceso (también entrar, salir, chocar, subir,
  bajar); **Ensayar el código** es el depurador: corre un suceso con los valores que se escriban, sin guardar ni abrir
  el juego, y muestra paso a paso lo que haría ([codigo.md](codigo.md#en-el-editor)); **▶ Probar aquí** abre el
  juego con el jugador donde mira la cámara del editor y F5 vuelve con la cámara igual.
- **S25. Biblioteca de piezas compartidas** ✅ (2026-12-25): una pieza ([piezas.md](piezas.md)) es un archivo
  `.pieza` con tipos de entidad y todo lo que usan (objetos, variables, eventos, modelos y wasm con sus archivos
  dentro). «Guardar como pieza» en el editor, «Mis piezas» e «Importar pieza…» en la Biblioteca; al importar, lo
  igual se comparte y lo distinto entra con otro nombre (ajustando el código). Publicarlas en la red, con S29.

### Fase E — Comprobación (S26) ✅ (2026-12-25)
- Mundos de prueba de seis géneros (construcción, disparos, carreras, plataformas, cartas, rol) hechos solo con
  lo que tiene el creador, y el **pasaporte universal** llevando el personaje entre géneros distintos: están en
  `semilla/pruebas/generos/` ([qué usa y qué prueba cada uno](../semilla/pruebas/generos/README.md)); un cliente los
  juega contra los dos servidores (`pruebas/prueba_generos_red.sh`) y el héroe del mundo de rol es reconocido en
  el de plataformas. No hizo falta nada especial en el motor para ningún género.

### Fase F — La Semilla completa, como en SAO (S27–S30; primero en 2027, desde el 1 de enero)
Pedido del dueño (2026-12-25): todo a nivel de software (el hardware de inmersión total no está a nuestro
alcance), y que sea lo primero del 1 de enero de 2027, después de cerrar las fases D y E en 2026. Parte de esto ya
existe (Cardinal autónomo en los dos servidores, pasaporte con conversión de nivel, Nexus y federación, publicar en
un paso): la fase F lo completa hasta que funcione como la Semilla del anime.
- **S27. Cardinal autónomo de verdad** ✅ (2026-12-25, adelantado): retos del Cardinal para cualquier género (puntos,
  cubos, entidades que se usan, se rompen o tienen sensor, enemigos), igual en los dos servidores con casos
  compartidos; la vigilancia saca a los jugadores atrapados en algo sólido; las acciones imposibles repetidas quedan
  como sospecha de trampa; y `informe.md` resume todo para el dueño ([cardinal.md](cardinal.md)). La economía ya la
  ajusta el equilibrio (dificultad y botín), y el premio de cada tipo de reto sube o baja según cuántos lo cumplen
  (hecho el 2026-12-30). Lo que se pidió: genera misiones y retos para cualquier género (no solo de rol), equilibra
  la economía (precios, botín, recompensas) mirando lo que pasa, vigila trampas (velocidad, teletransporte,
  acciones imposibles) y arregla solo lo que se rompe (jugadores atrapados, entidades atascadas, cubos o bloques
  que encierran), sin que intervenga nadie; deja un informe para el dueño.
- **S28. Conversión de personajes entre mundos** ✅ (2026-12-25, adelantado): sección `conversion` del `.seed`
  ([mundo.md](mundo.md#la-conversión)): el nivel con que cuenta aquí (fórmula), equivalencias de objetos de otros
  mundos y si se ven los avatares propios; el personaje no cambia, y al llegar se le dice qué se convirtió. En los
  dos servidores con casos compartidos. Lo que se pidió: cada mundo declara cómo convierte lo que trae un personaje
  (nivel, estadísticas, objetos, apariencia, logros) a sus reglas y a su género; el pasaporte universal lleva todo
  y la conversión es la misma en los dos servidores (casos compartidos).
- **S29. El Nexus de la Semilla** ✅ (2026-12-25, adelantado): la red ([red.md](red.md)): un Nexus índice
  (`--indice`) donde cualquier Semilla pública se anuncia sola (prueba que es ella por TLS con su certificado; el id
  queda atado a ese certificado), revisión periódica y reputación (en línea, antigüedad, reportes), y «Explorar
  mundos» del juego lee la red. Viajes abiertos (2026-12-30): dos Semillas de la red se mandan jugadores sin acordar
  una clave, comprobando un boleto de un solo uso con el Nexus de origen. Falta: que «Publicar» anuncie solo (cuando
  exista el índice oficial, decisión del dueño). Lo que se pidió: la red que conecta todos los mundos de todas las personas — directorio público,
  viajes entre servidores de distintos dueños, federación abierta y publicar con un clic (con el relevo, sin abrir
  puertos), con confianza entre mundos (certificados y reputación).
- **S30. Capa de entrada y sentidos** ✅ (2026-12-25, adelantado): ([sentidos.md](sentidos.md)) el jugador ya no lee
  las teclas: usa la intención de la capa de entrada (teclado, mando, visor y el puente), y lo que debe sentir
  (golpes, vida, nivel, avisos, posición) va a la capa de sentidos (vibración del mando y del visor, puente). El
  puente es un protocolo UDP local en JSON para conectar cualquier dispositivo sin tocar el motor. Lo que se pidió: separar en una interfaz enchufable la entrada (teclado, mando, VR, voz y lo
  que venga) y lo que se siente (imagen, sonido, vibración y tacto), para que el día que exista un dispositivo de
  inmersión total solo haya que conectarlo, sin tocar el motor.

## Calendario por años

El plan se mide en sprints; esto solo dice en qué año cae cada parte (año 1 = 2026).

| Año | Qué |
|---|---|
| 2026 (año 1) | S1–S26 hechos (el giro completo, fases A a E, el 2026-12-25) |
| 2027 (año 2) | **Fase F** desde el 1 de enero (S27–S30); después, calidad: rendimiento medido en el i5, VR con visor real, red con personas reales, cobertura de pruebas |
| 2028 (año 3) | **Beta cerrada de junio a diciembre** (6 meses): con gente de foros que prueba juegos por gusto, como hacen los videojuegos; quien participa se queda con el programa. Antes: firma de código, relevo y directorio oficiales en la nube (decisiones de presupuesto del dueño) |
| 2029 (año 4) | Lo que salga de la beta, mundos de la comunidad, preparar la publicación |
| 2030 (año 5) | Preparación y **publicación al público** al terminar el año |
| 2031–2045 | 15 años de mejora continua |

**Modelo (decidido por el dueño, 2026-12-25)**: el programa es **100 % gratuito**. Para pagar lo que cuesta
tenerlo en línea (dominio, descargas, relevo, directorio) y seguir desarrollándolo, se van a limitar «dos o tres
cositas» en la versión gratuita; cuáles, lo decide el dueño (está por definir).

Los bloques «Año 1» y «Años 2–3» de abajo eran nombres de grupos de trabajo del plan anterior; se terminaron en
2026, antes de lo pensado.

## Lo ya hecho (S1–S15)

- **Año 1 — Que se entienda y se pueda publicar** ✅: interfaz nueva, F1, teclas reasignables, tutorial,
  certificados automáticos, publicar en un paso, IA del Cardinal en cadena.
- **Años 2–3 — El creador de juegos (estilo Unity)** ✅: editor estilo Unity, biblioteca, lógica con bloques y
  con código, supervisor de fallos.
- **Calidad** 🟡: gráficos, sonido, animación, avatares VRM, realidad virtual, 2D, rendimiento en i5,
  moderación y Cardinal autónomo en los dos servidores, cobertura de Rust ≥ 60 %.

## Después de la fase E

- **Calidad para publicar**: red con cientos de personas reales, betas cerradas (las decide el dueño),
  firma de código, publicación al público.
- **Investigación** (en pausa con la tesis): la fase A es justo la línea 2 (ECS); cuando la tesis vuelva, el
  núcleo de entidades se puede medir (fallos de caché, tiempo por sistema) y comparar con otros motores (línea 4).
- **Mejora continua**: versiones pequeñas y frecuentes; comunidad de mundos; federación entre servidores. Cada
  versión repite las mediciones para seguir la evolución de la arquitectura.
