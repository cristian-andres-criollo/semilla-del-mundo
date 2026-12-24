# Física general (S21)

Las entidades ([entidades.md](entidades.md)) pueden moverse con física: caer, rebotar, deslizarse, ser empujadas
y lanzadas. También hay sensores (avisan cuando alguien entra o sale de una zona alrededor de la entidad) y
vehículos (un jugador se sube y lo maneja). Con esto se arman juegos de bolos, de fútbol, de disparos, de carreras.

La simulación es **la misma en los dos servidores**: `semilla/core/fisica.gd` y `servidor/cardinal/src/fisica.rs`,
con pasos fijos de 1/30 s. Casos compartidos en [`casos_fisica.json`](casos_fisica.json) (posición y velocidad
después de N pasos, con una tolerancia de una millonésima).

## Componentes nuevos

```json
"pelota": {"componentes": {
  "modelo": {"forma": "esfera", "tamano": [0.6, 0.6, 0.6], "color": "#ffffff"},
  "fisica": {"rebote": 0.6, "friccion": 0.3},
  "sensor": {"radio": 2}
}}
```

| Componente | Campos | Qué hace |
|---|---|---|
| `fisica` | `tipo`: `rigido` (por defecto) o `proyectil`; `gravedad` (0 a 5, por defecto 1 = 9,8 m/s²); `rebote` (0 a 1, por defecto 0,3; en proyectil 0); `friccion` (0 a 1, por defecto 0,5); `velocidad` ([x, y, z], la de salida, por defecto quieta); `vida_s` (segundos hasta desaparecer: 0 = nunca; en proyectil, por defecto 10); `empujable` (si los jugadores la empujan al caminar contra ella; por defecto sí en `rigido`) | La entidad se mueve: cae con la gravedad, choca con los bloques sólidos y el terreno, rebota y frena por el roce con el suelo. Su cuerpo es un cilindro del tamaño de su `modelo` (radio = la mitad del mayor de ancho y fondo, alto = su alto). Un `proyectil` desaparece al chocar con algo (y antes corre su código `chocar`) |
| `sensor` | `radio` (0,5 a 50) | Cuando un jugador entra o sale de ese radio alrededor de la entidad corre su código `entrar` o `salir` |
| `vehiculo` | `velocidad` (1 a 40, por defecto 10); `altura` (dónde va el jugador, 0 a 5, por defecto 1) | Un jugador cerca pulsa **E** (usar) y se sube; mientras va arriba, el vehículo va hacia donde apunten sus teclas de movimiento, a su `velocidad`, mirando hacia allá, y el jugador va encima. **E** otra vez: se baja (también al morir o salir). Uno por vehículo. Un vehículo siempre se mueve con física (sin `fisica`, con los valores de siempre y sin que lo empujen) |

Un tipo no puede tener `fisica` y `colision.solida` a la vez (la caja sólida no se mueve).

## Cómo se mueve un cuerpo (cada paso de 1/30 s)

1. Gravedad: `vel.y -= 9,8 × gravedad × dt`.
2. Se mueve con el mismo cilindro que los jugadores del Cardinal de Rust (`Cuerpo::mover_en`): primero en vertical
   (se apoya en el bloque de abajo o se para en el de arriba), después en horizontal (las paredes lo empujan
   afuera, se desliza), y el terreno no lo deja quedar debajo. Para no atravesar paredes, si en un paso avanzaría
   más que su radio, el paso se parte en trozos (hasta 8).
3. Rebote: al tocar el suelo bajando a más de 1 m/s, `vel.y = −vel.y × rebote`; si no, se queda en 0. Contra una
   pared, la parte de la velocidad que va hacia la pared se invierte y se multiplica por `rebote`.
4. Roce: apoyado en el suelo, la velocidad horizontal se multiplica por `max(0, 1 − friccion × 4 × dt)`; si queda
   por debajo de 0,05 m/s, se para.
5. Se duerme (deja de simularse y de mandarse) cuando está apoyado y quieto; despierta cuando lo empujan, lo lanzan
   o cambia algo debajo.
6. Si cae por debajo del `limite_caida` del mundo, desaparece (y, si es una entidad del `.seed`, reaparece en su
   lugar a los 5 s).

## En el código (Código Semilla)

| Código | Acción en JSON | Qué hace |
|---|---|---|
| `empujar(VX, VY, VZ)` | `{"empujar_entidad": "", "velocidad": ["VX", "VY", "VZ"]}` | Suma esa velocidad a la entidad que corre el código (en m/s) |
| `empujar_entidad("id", VX, VY, VZ)` | `{"empujar_entidad": "id", "velocidad": [...]}` | Igual, a la entidad con ese `id` |
| `lanzar("tipo", X, Y, Z, VX, VY, VZ)` | `{"lanzar": "tipo", "pos": [...], "velocidad": [...]}` | Crea una entidad de un tipo con `fisica` en (X, Y, Z) con esa velocidad. Cuenta para el tope de entidades creadas por código (100) |

Todas son fórmulas. Sucesos nuevos del código por entidad: `entrar` y `salir` (sensor; con jugador), `chocar`
(proyectil o cuerpo; con jugador si chocó con uno) y `subir`/`bajar` (vehículo; con jugador). En `chocar` valen
`choque_x`, `choque_y`, `choque_z` (dónde) y `choque_fuerza` (la velocidad con que chocó). Variables nuevas de la
entidad: `entidad.vx`, `entidad.vy`, `entidad.vz`.

Un proyectil choca con un jugador o con una entidad con `vida` cuando sus cilindros se tocan; no choca con quien lo
lanzó en su primer medio segundo (si lo lanzó el código de una entidad, con esa entidad).

## En la red

Las entidades con `fisica` o `vehiculo` mandan su posición como los jugadores y los enemigos (mensaje `estado`) y el
cliente las mueve suave hacia ella. Para el interés por zonas cuentan como móviles.

## Errores al cargar (los mismos en Godot y Rust)

| Cuándo | Mensaje |
|---|---|
| `fisica.tipo` mal | `la 'fisica' de 'X' debe ser rigido o proyectil` |
| Un número fuera de rango | `el campo 'C' de la 'fisica' de 'X' debe estar entre A y B` |
| `velocidad` mal | `la 'velocidad' de la 'fisica' de 'X' debe ser [x, y, z]` |
| `fisica` con `colision.solida` | `'X' no puede tener 'fisica' y 'colision.solida' a la vez` |
| `sensor.radio` mal | `el 'radio' del 'sensor' de 'X' debe estar entre 0.5 y 50` |
| `vehiculo` mal | `el campo 'C' del 'vehiculo' de 'X' debe estar entre A y B` |
| `lanzar` de un tipo sin `fisica` | `…: el tipo de entidad 'T' no tiene 'fisica'` |
