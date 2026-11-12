# Semilla del Mundo

Framework sobre Godot inspirado en "La Semilla" de SAO: una base común para crear
mundos multijugador, administrados por un servidor autoritativo ("Cardinal").

## Estado
- **Hito 1 ✅ Servidor y clientes en red**: servidor dedicado o anfitrión; los clientes solo envían su entrada y el servidor simula, valida y replica.
- **Hito 2 ✅ El mundo como datos**: los mundos son archivos `.seed` (JSON). El servidor carga uno y **se lo envía a cada cliente**, así los jugadores no necesitan tenerlo instalado.

## Estructura
```
semilla/
├── project.godot
├── main.tscn          # escena principal (todo se arma por código)
├── red/red.gd         # autoload "Red": crea servidor / cliente ENet
├── cardinal/          # lógica que SOLO corre en el servidor (entradas, salidas, reglas)
├── core/jugador.gd    # jugador con movimiento autoritativo
├── core/mundo.gd      # lee, valida y construye mundos .seed
├── mundos/            # inicio.seed, desierto.seed, ...
└── cliente/main.gd    # menú, modos de arranque y envío del mundo
```

## Cómo ejecutarlo
Los comandos asumen que la terminal está **dentro de la carpeta `semilla`** (por eso `--path .`).

| Qué | Comando |
|---|---|
| Servidor dedicado | `godot --path . --headless -- --server` |
| Servidor con otro mundo | `godot --path . --headless -- --server --mundo=desierto` |
| Cliente con ventana | `godot --path . -- --join=127.0.0.1` |
| Servidor + jugar (anfitrión) | `godot --path . -- --host --mundo=desierto` |
| Menú (elige mundo, crea o únete) | `godot --path .` |

Opciones extra (después de `--`):
- `--mundo=NOMBRE`: mundo de `mundos/` (por defecto `inicio`), o la ruta a un archivo `.seed`.
- `--puerto=N`: puerto UDP (por defecto 7777).
- `--bot`: el jugador camina solo (sirve para pruebas).
- `--diagnostico`: imprime cada segundo lo que ve esa máquina.

Controles: WASD o flechas para moverte, Espacio para saltar.
Para detener: cierra la ventana o pulsa Ctrl + C en la terminal.

Para jugar con otra PC en la misma red, usa la IP local del servidor (`ipconfig`) y abre el puerto UDP 7777 en el firewall.

## Crear un mundo (formato .seed v1)
Copia `mundos/inicio.seed`, cámbiale el nombre y edítalo. No hace falta programar.

```json
{
  "formato": "semilla-mundo",
  "version": 1,
  "nombre": "Mi mundo",
  "cielo": { "arriba": "#3a6fb5", "horizonte": "#b7d3ee", "suelo": "#3b4a2f" },
  "sol": { "rotacion": [-50, -30, 0], "color": "#fff6e0", "energia": 1.0 },
  "aparicion": { "centro": [0, 1, 0], "radio": 4 },
  "limite_caida": -20,
  "bloques": [
    { "pos": [0, -0.5, 0], "tam": [40, 1, 40], "color": "#598c4d" },
    { "pos": [5, 0.5, -5], "tam": [2, 1, 2], "color": "#9a7f66", "giro": 45 }
  ]
}
```

| Campo | Obligatorio | Significado |
|---|---|---|
| `formato`, `version` | sí | Siempre `"semilla-mundo"` y `1` |
| `nombre` | sí | Nombre que ven los jugadores |
| `bloques` | sí | Cajas sólidas: `pos` (centro x,y,z), `tam` (ancho, alto, fondo), `color`, `giro` (grados en Y) |
| `cielo` | no | Colores del cielo |
| `sol` | no | Dirección (grados), color e intensidad de la luz |
| `aparicion` | no | Dónde aparecen los jugadores (centro y radio aleatorio) |
| `limite_caida` | no | Altura a la que Cardinal reaparece a quien cae |

Datos útiles: un jugador mide 1.8 de alto y salta unos 1.2, así que los escalones de 1 se suben saltando.
Si el archivo tiene un error, la consola dice exactamente cuál (por ejemplo: `el bloque 3 necesita 'pos' y 'tam' como [x, y, z]`).

## Próximo: Hito 3, combate y estadísticas validadas por Cardinal
Vida, ataque y enemigos simples definidos en el `.seed`. El servidor decide los golpes y el daño.
