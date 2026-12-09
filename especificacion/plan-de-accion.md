# Plan de acción después de la v0.2.0

> **Desde S16 (2026-12-09) el plan es el de la [hoja de ruta](hoja-de-ruta.md#el-giro-un-motor-para-cualquier-género-decidido-el-2026-12-09):**
> convertir la Semilla en un motor para juegos de cualquier género (entidades por componentes, código por entidad,
> red general, física, mundos de cubos, herramientas). Lo de abajo es el plan anterior, ya hecho en su mayoría;
> las betas las decide el dueño.

Estado: **prototipo funcional (alfa)**. El recorrido completo funciona (instalar → crear → editar → probar →
publicar → otros entran, con Cardinal cuidando el mundo), pero falta probarlo con personas reales y en Windows, y
quitar las barreras que hoy impedirían a alguien común usarlo. Orden de prioridad: primero **escuchar a quien lo usa**,
después **quitar barreras**, luego **facilitar la creación**, y al final **rendimiento y aspecto**.

Ritmo: una beta cerrada cada 4 a 6 semanas (v0.2.x con correcciones, v0.3, v0.4…).

## 0. Pulido antes de la primera beta cerrada (hecho)

- **Mundo**: cielo y niebla del color del horizonte (el borde del mundo se funde), película (tonemap), brillo, sombras
  suaves, oclusión ambiental en calidad alta; bloques y terreno con textura y relieve generados por código
  (`core/aspecto.gd`).
- **Personajes**: jugadores y NPC con cuerpo de piezas animado (caminar, respirar, golpear; `core/muneco.gd`);
  enemigos (limos) brillantes, con pupilas, que rebotan al moverse.
- **Menú**: un mundo vivo de fondo (cámara que gira, personajes paseando), panel a la izquierda, botones con
  descripción, logo y versión.
- **Sonido y efectos**: golpes, ataques, recoger, misión, subir de nivel, derrota y clics, sintetizados sin archivos
  (`core/sonidos.gd`); chispas al golpear y columna de luz al subir de nivel.
- **Ajustes**: calidad gráfica (Baja/Media/Alta), pantalla completa y volumen de efectos.

## 0b. Crear desde cero con el tipo de juego (hecho)

- **Tipo de juego** por mundo: 2D, 2.5D o 3D; cámaras; mapa abierto o cerrado; un jugador, cooperativo, MMORPG o
  JcJ; gravedad, doble salto, control en el aire; día y noche (`core/tipo_juego.gd` y `tipo_juego.rs`, mismas cuentas).
- **Mecánicas** en bloques: agua, lava, hielo, trampolín, viento, gravedad, escalera, curación.
- **Crear → Desde cero**: un asistente arma el mundo base según lo elegido; el editor trae las piezas de mecánica, el
  campo Mecánica en el Inspector y la pestaña «Tipo de juego».
- Las pruebas que fallaban a veces en GitHub (puerta de eventos y persistencia) esperan ahora a que el servidor
  confirme cada paso, en vez de un tiempo fijo.

## 1. Beta cerrada de la v0.2.0 (semanas 1 a 3)

| Quién | Qué |
|---|---|
| Dueño del proyecto | Instalar la v0.2.0 en Windows y recorrer la lista de prueba de abajo. Invitar a 3 a 5 personas y pedirles que anoten todo lo que confunda o falle. |
| Desarrollo | ✅ Plantillas «Reportar un error» e «Idea o algo confuso» en GitHub. ✅ «F1 → Guardar informe»: un `.zip` en el Escritorio con los registros (sin contraseñas ni claves) para adjuntar. Corregir lo reportado → v0.2.1, v0.2.2. Volver estables las pruebas que fallan a veces en GitHub por los tiempos (eventos y persistencia con el Nexus en Rust). |

**Lista de prueba (Windows):** instalar · primera vez (bienvenida, nombre) · F1 · cambiar una tecla · Jugar en mi
computador · hablar con un NPC y aceptar una misión · Crear un mundo desde plantilla · editor: poner piezas y modelos,
seleccionar, flechas 3D, Ctrl+Z/Ctrl+Y, varios a la vez, copiar/pegar, terreno · Probar y volver con F5 · guardar ·
Publicar · que otra persona entre por IP (en la misma red) y confirme la huella · poner una clave de Groq y conversar
con un NPC · desinstalar.

## Avance de los puntos 2, 3 y 4 (hecho)

- **2.** UPnP propio al publicar (abre el puerto y muestra la IP pública); **relevo** con código corto
  (`semilla-relevo`, TLS de punta a punta) y **lista de mundos públicos** del relevo. Falta: montar un relevo
  oficial en un servidor (decisión de costo del dueño).
- **3.** **Lógica con bloques** (Juego del mundo → Lógica); **tutorial** del editor la primera vez; **autoguardado**
  con recuperación; **biblioteca**: 8 acabados, 28 modelos, 4 estilos de NPC.
- **4.** **Prueba de carga** (150 bots en Rust); **interés por zonas** en los dos servidores (−73 % de tráfico con
  100 jugadores) y sin datos privados de otros; cupo de conexiones según el modo; **cuentas**: código de
  recuperación, cambiar la contraseña, perfil.

## 2. Publicar sin abrir puertos (meses 1 y 2)

Hoy, para que entren desde internet hay que abrir un puerto en el router: es la barrera más grande.

1. **UPnP automático** al publicar: el juego le pide al router que abra el puerto y muestra la IP pública.
2. **Relevo en la nube** para cuando el router no deja: un servicio pequeño (Rust) en un servidor barato; los amigos
   entran con un **código corto** (por ejemplo `SEMILLA-4F7K`) en vez de una IP.
3. **Directorio público oficial** de mundos, para «Buscar mundos» sin escribir direcciones.

## 3. Que crear sea fácil (meses 2 a 4)

1. **Lógica con bloques** («cuando pasa → si se cumple → haz esto») en lugar de los formularios de eventos.
2. **Tutorial dentro del editor**, paso a paso, la primera vez.
3. **Autoguardado** y recuperación si el programa se cierra de golpe.
4. **Biblioteca más grande**: materiales y texturas, más modelos, personajes con animaciones.

## 4. Que aguante (meses 3 a 5)

1. **Prueba de carga** con 50 a 100 jugadores bot; medir y corregir.
2. **Enviar a cada jugador solo lo que tiene cerca** (interés por zonas), para que un mundo grande no sature la red.
3. **Cuentas más sólidas** en el Nexus (recuperar la contraseña, perfiles).

## 5. Que se vea y se oiga bien (meses 4 a 8)

1. Iluminación, sombras, agua, cielo y efectos.
2. Sonido ambiente, música y efectos de combate.
3. Animaciones de personajes y enemigos.
4. **Firma de código en Windows** (tiene costo anual): quita el aviso «Windows protegió su PC». Es una decisión de
   presupuesto del dueño.

## Cómo saber que vamos bien

- Una persona nueva instala, crea un mundo y se lo comparte a un amigo **sin ayuda** en menos de 30 minutos.
- Ningún reporte de beta queda sin respuesta en la siguiente versión.
- Las pruebas automáticas pasan siempre (sin fallos intermitentes).
