# Capa de entrada y sentidos (S30)

Para que el día que exista un aparato de inmersión (o cualquier dispositivo nuevo: un traje que vibra, guantes, una
caminadora, un lector de señales del cuerpo) **solo haya que conectarlo**, el juego no lee los controles ni produce
las sensaciones directamente: pasa todo por dos capas con **enchufes**. Es solo del cliente (el juego); los
servidores no cambian. Código: `semilla/cliente/sentidos/`.

## 1. La capa de entrada (`entrada.gd`)

Junta lo que mandan las **fuentes** en una sola **intención** que usa el jugador, sin saber de dónde vino:

| Intención | Qué es |
|---|---|
| `mover` | Hacia dónde ir, relativo a la cámara (`y` negativo = adelante), largo hasta 1 |
| `mover_mundo` | Hacia dónde ir ya en el mundo (como el stick del visor); si hay, manda sobre `mover` |
| `saltar` | Si alguna fuente pide saltar |
| acciones sueltas | `atacar`, `hablar`, `pocion`, `inventario`, `accion_1` a `accion_4`, `romper`, `poner`, `material`, `habilidad_2` a `habilidad_9` (las demás se ignoran) |

Las fuentes que vienen con el juego: **teclado** (las teclas de Ajustes y las flechas), **mando** (stick izquierdo;
A salta, X ataca, Y habla o usa, B poción, LB/RB acciones 1 y 2, Select inventario), **visor** de realidad virtual y
el **puente**. Varias a la vez se suman. Una fuente nueva es cualquier objeto con `leer() -> {mover, mover_mundo,
saltar}` que se enchufa con `Entrada.actual.enchufar("nombre", fuente)` y empuja acciones con `accion("atacar")`.

## 2. La capa de sentidos (`sentidos.gd`)

Lo que el jugador debería **sentir** se reparte a las **salidas** enchufadas (la imagen y el sonido los sigue dando
el motor; esto es lo demás):

| Estímulo | Datos | Cuándo |
|---|---|---|
| `golpe` | `cantidad`, `vida`, `vida_max` | Pierde vida |
| `vida` | `vida`, `vida_max` | Cambia su vida |
| `nivel` | `nivel` | Cambia su nivel |
| `mensaje` | `texto` | Un aviso en pantalla |
| `anuncio` | `texto` | Un letrero grande |
| `posicion` | `pos` `[x, y, z]`, `giro` (grados) | 5 veces por segundo |

Salidas que vienen con el juego: **vibración del mando** (los golpes, según su fuerza), **vibración de los mandos del
visor** (golpes y subir de nivel) y el **puente**. Una salida nueva es cualquier objeto con
`sentir(tipo, datos)`. La capa recuerda el último estado (vida, nivel, posición) para quien se conecta tarde.

## 3. El puente (`puente.gd`): dispositivos externos sin tocar el motor

Con `--puente` (puerto 47800) o `--puente=PUERTO`, el juego escucha **UDP en 127.0.0.1** (solo esta máquina). Un
programa pequeño para el dispositivo —en el lenguaje que sea— habla con él en JSON, un mensaje por paquete:

| Dispositivo → juego | Qué hace |
|---|---|
| `{"t": "hola", "dispositivo": "nombre", "quiere": ["golpe", "vida", …]}` | Se presenta y elige los estímulos (sin `quiere`, todos) |
| `{"t": "mover", "x": -1…1, "y": -1…1, "mundo": false}` | Movimiento (`"mundo": true`: ya en el mundo, `x` = este, `y` = sur) |
| `{"t": "saltar", "valor": true}` | Sostener (o soltar) el salto |
| `{"t": "accion", "nombre": "atacar"}` | Una acción suelta |
| `{"t": "adios"}` | Se desconecta |

El juego responde al saludo con `{"t": "hola", "version": 1, "estimulos": […], "acciones": […]}`, le manda en seguida
cómo está (vida, nivel, posición) y después cada estímulo que pidió, como `{"t": "golpe", "cantidad": 7, "vida": 93,
"vida_max": 100}`. Si el dispositivo deja de mandar paquetes 5 s, su movimiento vuelve a cero. Prueba con un
dispositivo de mentira: `semilla/pruebas/prueba_sentidos_red.sh` (`pruebas/dispositivo_falso.py`).
