# Investigación: acoplamiento y resiliencia medidos en un motor real

Esta carpeta sostiene la tesis de maestría que adapta el tratado *Evaluación de resiliencia y acoplamiento en
arquitecturas de motores (MVJM)* a la Semilla. El tratado aplica un marco de cuatro criterios (acoplamiento
estructural, deuda técnica, localidad de caché / costo de CPU y resiliencia dual) sobre **diagramas**, y reconoce su
límite principal: **no había un prototipo ejecutable** (IV.6, V.4). La Semilla es ese banco de pruebas: el marco se
aplica aquí a **código que existe y corre**.

La Semilla **no es el MVJM**: es un motor distinto (parte de Godot, con servidores en Rust). Sirve para validar el
marco sobre código real y para implementar y medir, dentro de ella, las decisiones de diseño que el MVJM propone.

## Líneas de investigación (tratado, V.4)

| Línea | Estado | Dónde |
|---|---|---|
| 1. Acoplamiento dinámico frente al estático (Event Bus, Singleton, Service Locator) | ✅ Primera versión | `acoplamiento.py`, `semilla/herramientas/sonda_acoplamiento.gd`, `medir.sh` |
| 2. Disposición en memoria (ECS por tipo frente a polimórfico) | Pendiente | — |
| 3. Aislamiento de fallos (supervisor de subsistemas) | ✅ Primera versión | `servidor/cardinal/src/supervisor.rs`, `fallos.sh`, `analizar_fallos.py` |
| 4. Comparación de rendimiento controlada | Pendiente | — |

## Línea 1: cómo se mide

`acoplamiento.py` lee el código propio de la Semilla (GDScript de `semilla/` y Rust de `servidor/`) y calcula las
métricas de Martin (2003): **Ca**, **Ce**, **I = Ce/(Ca+Ce)**, **A** (abstractos/tipos) y **D = |A+I−1|**, por
componente (carpeta en GDScript, módulo en Rust) y por archivo, en tres vistas:

| Vista | Qué incluye | Pregunta del tratado |
|---|---|---|
| **Estática** | Lo declarado: `preload`, `load`, `extends`; `use`/`crate::` en Rust | El grafo «de diagrama» |
| **Con acoplamiento oculto** | + el objeto global `Red` (autoload: Singleton / Service Locator), los grupos de nodos y las rutas absolutas | IV.4: ¿cuánto acoplamiento esconden el Singleton y el Service Locator? |
| **Dinámica** | + las conexiones de señales (publicar/suscribir) que existieron mientras el motor corría | IV.3.3: ¿cuánto acoplamiento esconde el Event Bus / Observer? |

La vista dinámica la aporta la **sonda** (`--sonda=ARCHIVO.json`): cada segundo recorre la escena y anota cada
conexión de señal real (script emisor, señal, script receptor, método). `medir.sh` corre un escenario fijo (un
servidor, dos jugadores bot y el editor) con la sonda y genera el informe.

```bash
bash investigacion/medir.sh            # mide y guarda investigacion/informes/FECHA-COMMIT.md y .json
python3 investigacion/acoplamiento.py  # solo la parte estática, en la consola
python3 investigacion/probar_acoplamiento.py   # pruebas del medidor
```

Cada informe lleva la fecha y el commit medido: repetir la medición en cada versión permite seguir la **evolución de
la deuda técnica** a lo largo de los años del proyecto, un dato que casi ningún motor publica.

## Límites de la línea 1 (se repiten en cada informe)

- GDScript no tiene interfaces: A se mide con `@abstract`, que la Semilla no usa, así que A = 0 y D = 1 − I. Los
  puntos de extensión de la Semilla son **datos** (el `.seed`), no clases abstractas; la métrica A no los ve. Esta
  diferencia con el MVJM (que se extiende con clases `Componente` y `Sistema`) es en sí un resultado para discutir.
- Las llamadas por nombre (`call`, `has_method`, `rpc`) y las referencias sin tipo (`var editor: Node`) no son
  aristas estáticas; las segundas se ven en la vista dinámica solo si pasan por una señal.
- El motor (Godot) y las bibliotecas de Rust no se miden: solo el código propio.
- La vista dinámica depende del escenario ejecutado; por eso `medir.sh` lo fija.

## Línea 3: cómo se mide (los límites están en cada informe de fallos)

El tratado concluye que la resiliencia del MVJM es **asimétrica**: favorece la evolución y casi no documenta
tolerancia a fallos en tiempo de ejecución (IV.5). La Semilla tenía la misma asimetría: ante cualquier fallo, el
servidor guardaba a todos y se reiniciaba entero. `servidor/cardinal/src/supervisor.rs` aísla cada subsistema (IA,
eventos, encargos, equilibrio, vigilancia, reparto de archivos y mensajes de los jugadores) con reintentos de espera
creciente y un cortacircuitos.

`fallos.sh` provoca fallos en cada subsistema mientras un jugador bot juega 30 s: **persistentes** (cada 4 s, con
supervisor: debe saltar el cortacircuitos), **transitorios** (cada 12 s, con supervisor: debe recuperarse solo) y
**sin supervisor** (`--sin-supervisor`, el comportamiento anterior); `analizar_fallos.py` escribe el informe
(`informes/fallos-FECHA-COMMIT.md`): si el servidor siguió en línea, si el jugador se desconectó, cuántos fallos y
reinicios hubo y cuánto tiempo estuvo detenido cada subsistema.

```bash
bash investigacion/fallos.sh
```
