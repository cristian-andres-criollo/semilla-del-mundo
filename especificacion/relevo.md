# Relevo (versión 1)

Para entrar al mundo de un amigo con un **código corto** (`SEMILLA-4F7K`) cuando su router no deja abrir puertos
(ni a mano ni con UPnP). Implementación de referencia: `servidor/relevo` (`semilla-relevo`); puentes del juego:
`semilla/red/relevo.gd`. Prueba: `semilla/pruebas/prueba_relevo.sh`.

## Idea

El anfitrión (quien publica) abre una **conexión de control** hacia el relevo y recibe un código. Cuando un jugador
llega con ese código, el relevo le pide al anfitrión una **conexión de datos** y une las dos. Por dentro viaja el
protocolo de siempre (`protocolo.md`: TLS + WebSocket) **de punta a punta** entre el jugador y el mundo: el relevo
solo copia bytes. No puede leerlos; si intentara hacerse pasar por el mundo, la huella del certificado no
coincidiría (el jugador la confirma la primera vez y el juego la recuerda **por código**).

## Mensajes

Todo por un solo puerto TCP (7790 por defecto). Cada conexión empieza con **una línea de texto** (UTF-8, terminada
en `\n`, como mucho 200 bytes, en menos de 10 s):

| Quién | Línea | Respuesta |
|---|---|---|
| Anfitrión (control) | `ANFITRION 1 <publico 0\|1> <nombre>` | `CODIGO SEMILLA-XXXX <ficha>`; después, `NUEVA <n>` por cada jugador que llega y `LATIDO` cada 20 s |
| Anfitrión (datos) | `DATOS <ficha> <n>` | (nada: la conexión se une con la del jugador `n`) |
| Jugador | `ENTRAR SEMILLA-XXXX` | `OK` y, a continuación, los bytes del mundo; o `ERROR <motivo>` |
| Cualquiera | `GET /mundos HTTP/1.1` | JSON `{"formato": "semilla-relevo", "version": 1, "mundos": [{codigo, nombre, conexiones, segundos}]}` con los públicos |

- El **código** es `SEMILLA-` y 4 caracteres de `23456789ABCDEFGHJKMNPQRSTUVWXYZ` (sin 0/O ni 1/I/L, para dictarlo
  sin confusiones). Vale mientras la conexión de control siga abierta.
- La **ficha** (32 hexadecimales) solo la conoce el anfitrión: nadie más puede ofrecer conexiones de datos.
- Si el anfitrión no responde a `NUEVA` en 10 s, el jugador recibe `ERROR el anfitrion no respondio`.
- Límites: 1000 mundos a la vez (`--max-anfitriones`), 256 conexiones por código.

## Lo que no hace

- No guarda nada: si se reinicia, los anfitriones vuelven a registrarse (con otro código).
- No limita el ancho de banda: un relevo público debería ir detrás de un límite por IP.
- Para el mundo, todos los jugadores que llegan por el relevo vienen de `127.0.0.1` (el puente del anfitrión).
