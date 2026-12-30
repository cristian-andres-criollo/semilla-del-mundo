# Juegos rápidos: predicción en el cliente (S23)

En un juego de plataformas, de carreras o de disparos no se puede esperar a que el servidor conteste para ver
moverse al propio jugador. Con la **predicción**, el cliente mueve a su jugador **al instante** con el mismo
movimiento que usa el servidor, y el servidor sigue mandando: cada tanto le dice dónde está de verdad y el cliente
se corrige sin saltos visibles.

Se activa por mundo:

```json
"juego": {"prediccion": true}
```

Sin ella (por defecto), el cliente muestra a su jugador donde dice el servidor, suavizado, como siempre.

## Cómo funciona

1. Cada cuadro de física (60 por segundo), el cliente lee sus teclas, mueve a su jugador con ellas
   (`TipoJuego.velocidad_jugador` + `move_and_slide`, lo mismo que hace el servidor de Godot) y guarda la entrada
   con un número que sube (`n`) en su **historial**.
2. Manda la entrada al servidor con su número: `entrada` lleva `dir`, `salto` y `n`.
3. El servidor mueve al jugador con la última entrada que recibió y, 30 veces por segundo, le manda solo a él
   `yo`: el número de la última entrada que aplicó (`n`), su posición y su velocidad oficiales.
4. Al recibir `yo`, el cliente borra del historial las entradas hasta `n`, se pone en la posición y velocidad del
   servidor y vuelve a aplicar las entradas que quedan (las que el servidor todavía no vio). Si el resultado queda a
   menos de 2 cm de donde ya estaba, no toca nada (no hay nada que corregir); si queda a más de 3 m (un portal, una
   caída, una reaparición), salta directo.
5. Los demás jugadores y todo lo demás se siguen viendo como siempre (posiciones del servidor, suavizadas).

El historial guarda hasta 120 entradas (2 s). Con el Cardinal de Rust el movimiento del servidor es otro (el
cilindro de `fisica.rs`), así que habrá pequeñas correcciones; con el servidor de Godot coinciden casi siempre.

En un mundo de cubos ([voxeles.md](voxeles.md)), con predicción el cliente también arma el choque de los trozos que
tiene cerca (si no, su jugador predicho caería a través de ellos).

## En la red ([protocolo.md](protocolo.md))

| Mensaje | Dirección | Campos |
|---|---|---|
| `entrada` | C→S | `dir`, `salto` y, con predicción, `n` (entero que sube en cada entrada; sin él vale 0) |
| `yo` | S→C | `n` (la última entrada aplicada), `pos`, `vel`: solo al dueño, 30 por segundo, en mundos con predicción |

## En el `.seed`

| Campo | Qué es |
|---|---|
| `juego.prediccion` | `true` o `false` (por defecto). Error: `juego: 'prediccion' debe ser true o false` |

## Compensación del retraso al atacar

Quien ataca ve a los demás un poco en el pasado (lo que tarda la red más la interpolación). En los mundos con
predicción, el servidor juzga el golpe con **dónde estaba cada uno cuando el atacante lo vio**:

- el servidor guarda, 30 veces por segundo, el último segundo de posiciones de enemigos, entidades y jugadores;
- el cliente recuerda el `tic` del último `estado` que recibió y lo manda al atacar: `{"t": "atacar", "visto": tic}`;
- el servidor busca la foto más cercana a `ahora − mín(ahora − visto, 300 ms)` y mide el alcance con esas posiciones
  (como mucho 300 ms atrás, para que nadie pueda «atacar al pasado» lejano).

Sin `visto` (o en un mundo sin predicción) se juzga con las posiciones de ahora, como siempre. Igual en los dos
servidores (`pos_vista` en `juego.rs`, `core/retroceso.gd`). Prueba: `semilla/pruebas/prueba_retroceso_red.sh`: dos
dianas pasan a 16 m/s; atacada 0,25 s después de verla, la que lleva `visto` recibe el golpe y la otra no.

