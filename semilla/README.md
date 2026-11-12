# Semilla del Mundo

Framework sobre Godot inspirado en "La Semilla" de SAO: una base común para crear
mundos multijugador, administrados por un servidor autoritativo ("Cardinal").

## Estado: Hito 1 ✅ — servidor y clientes en red
- Servidor dedicado sin ventana (headless) o modo anfitrión (servidor + jugador).
- Los clientes solo envían su entrada; el servidor simula y replica posiciones.
- Validación básica en Cardinal: nadie mueve a otro jugador ni va más rápido de lo permitido.
- Entrar y salir del mundo en cualquier momento.

## Estructura
```
semilla/
├── project.godot
├── main.tscn          # escena principal (todo se arma por código)
├── red/red.gd         # autoload "Red": crea servidor / cliente ENet
├── cardinal/          # lógica que SOLO corre en el servidor
├── core/jugador.gd    # jugador con movimiento autoritativo
└── cliente/main.gd    # mundo, menú y modos de arranque
```

## Cómo ejecutarlo
Abrir en el editor: `godot --path semilla --editor`, o abrir `project.godot` desde Godot.

Desde la carpeta raíz del proyecto:

| Qué | Comando |
|---|---|
| Servidor dedicado | `godot --path semilla --headless -- --server` |
| Cliente con ventana | `godot --path semilla -- --join=127.0.0.1` |
| Servidor + jugar (anfitrión) | `godot --path semilla -- --host` |
| Menú | `godot --path semilla` |

Opciones extra (después de `--`):
- `--bot`: el jugador camina solo (sirve para pruebas).
- `--diagnostico`: imprime cada segundo los jugadores que ve esa máquina.

Controles: WASD o flechas para moverte, Espacio para saltar.

Para jugar con otra PC en la misma red, usa la IP local del servidor (`ipconfig`) y abre el puerto UDP 7777 en el firewall.

## Próximo: Hito 2 — el mundo como datos
El mapa, los objetos y los enemigos se cargan desde un archivo `.seed` (JSON) en vez de estar en el código.
