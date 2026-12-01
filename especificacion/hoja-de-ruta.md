# Hoja de ruta (20 años) — Semilla del Mundo y la investigación MVJM

Horizonte: **5 años de desarrollo cerrado** (primera publicación al terminar el año 5)
y **15 años de mejora continua** después. Todo el plan sirve a dos fines a la vez:

1. **El motor** — algo como «La Semilla» de SAO: cualquiera instala, crea un mundo
   (un juego completo, no un mapa fijo), lo publica en internet y otros entran;
   Cardinal (IA) lo cuida solo.
2. **La investigación** — el tratado *Evaluación de resiliencia y acoplamiento en
   arquitecturas de motores (MVJM)* reconoce su límite principal: **no hay prototipo
   ejecutable** (IV.6, V.4). Semilla puede ser ese prototipo y medir de verdad lo
   que el tratado solo pudo estimar sobre diagramas.

## Puente con el tratado: las cuatro líneas de investigación futura (V.4)

| Línea del tratado | Qué haremos en Semilla | Qué se mide |
|---|---|---|
| 1. Instrumentación del Event Bus | Bus de eventos propio con registro de quién publica y quién escucha, en tiempo de ejecución | Grafo de acoplamiento **dinámico** frente al estático (DIA-01); Ca, Ce, I, A, D de Martin sobre código real |
| 2. Layout de memoria del Pool Allocator | Núcleo ECS orientado a datos (Structure of Arrays, un arreglo por tipo de componente) frente a uno polimórfico | Fallos de caché, tiempo por sistema, entidades por fotograma (criterio 3, Acton) |
| 3. Pruebas de aislamiento de fallos | Supervisor de subsistemas: si Audio, IA o un script fallan, se reinician solos sin tumbar el mundo | Tasa de caídas, tiempo de recuperación (tolerancia a fallos, resiliencia dual II.4) |
| 4. Benchmarking comparativo controlado | Escenas de prueba iguales en Semilla, Godot y otros motores | FPS, latencia de actualización, cache misses |

Las mediciones quedan en `investigacion/` (datos crudos + scripts), para que cualquier
capítulo de la tesis se pueda reproducir.

## Etapas

### Año 1 — Que se entienda y se pueda publicar
- **Fase 1. Interfaz nueva**: inicio con 4 botones grandes (Jugar, Crear, Publicar,
  Mi cuenta); lo técnico en «Avanzado»; tutorial la primera vez; ayuda con F1;
  controles reasignables; HUD más limpio.
- **Fase 1b. Certificados automáticos**: el directorio entrega el certificado del
  mundo; al entrar por IP se pregunta una vez «¿Confías en este mundo?» (TOFU).
  Publicar en internet en un paso (VPS / Docker).
- **Fase 2. Cardinal con IA abierta y respaldos**: cadena de proveedores
  Groq → OpenRouter (modelos gratis) → Gemini → Ollama local → diálogo fijo.
  Las claves viven solo en el servidor.
- **Investigación**: bus de eventos instrumentado (línea 1) y primer informe de
  métricas de acoplamiento sobre el código real.

### Años 2–3 — El creador de juegos (estilo Unity)
- Vista 3D, jerarquía, inspector, barra de herramientas, deshacer/rehacer.
- Biblioteca de recursos libres (CC0), plantillas de juego (rol, aventura, arena,
  novela visual — los módulos VN/M2D/M3D del MVJM).
- Scripts de lógica sin código (bloques) y con código.
- **Investigación**: ECS orientado a datos (línea 2) y supervisor de fallos (línea 3).

### Años 4–5 — Calidad para publicar
- Gráficos, animación, sonido, red con cientos de jugadores, moderación.
- Pruebas automáticas con cobertura ≥ 60 % (Documento 06 del MVJM).
- **Investigación**: benchmarking comparativo (línea 4) y artículo/tesis con datos reales.
- **Fin del año 5: primera publicación.**

### Años 6–20 — Mejora continua
- Versiones pequeñas y frecuentes; comunidad de mundos; federación entre servidores.
- Cada versión repite las mediciones para seguir la evolución de la arquitectura
  (deuda técnica a lo largo del tiempo: dato que casi ningún motor publica).
