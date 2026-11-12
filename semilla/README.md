# Semilla del Mundo

Framework sobre Godot inspirado en "La Semilla" de SAO: una base común para crear
mundos multijugador, administrados por un servidor autoritativo ("Cardinal").

## Estado
- **Hito 1 ✅ Servidor y clientes en red**: servidor dedicado o anfitrión; los clientes solo envían su entrada y el servidor simula, valida y replica.
- **Hito 2 ✅ El mundo como datos**: los mundos son archivos `.seed` (JSON). El servidor carga uno y **se lo envía a cada cliente**, así los jugadores no necesitan tenerlo instalado.
- **Hito 3 ✅ Combate validado por Cardinal**: vida, ataque, defensa, experiencia y niveles. Los enemigos se definen en el `.seed` y su IA corre en el servidor. El cliente solo *pide* atacar: el servidor valida distancia y ritmo, y calcula el daño.

## Estructura
```
semilla/
├── project.godot
├── main.tscn          # escena principal (todo se arma por código)
├── red/red.gd         # autoload "Red": crea servidor / cliente ENet
├── red/sincronia.gd   # ayuda para replicar propiedades
├── cardinal/          # lógica que SOLO corre en el servidor
│   ├── cardinal.gd    #   entradas, salidas, muertes, experiencia, reapariciones
│   └── combate.gd     #   fórmulas de daño y niveles (el balance del juego)
├── core/jugador.gd    # jugador: movimiento, ataque y estadísticas autoritativas
├── core/enemigo.gd    # enemigo definido por datos, con IA en el servidor
├── core/efectos.gd    # números de daño, destellos y ondas (solo visual)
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
- `--bot`: el jugador camina solo y ataca sin parar (pruebas).
- `--bot=quieto`: el jugador se queda quieto y ataca sin parar.
- `--diagnostico`: imprime cada segundo lo que ve esa máquina (vida, nivel, enemigos vivos).

Controles: WASD o flechas para moverte, Espacio para saltar, **J o clic izquierdo para atacar**
(ataque en área a tu alrededor, una vez cada medio segundo).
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
| `jugador` | no | Estadísticas iniciales: `vida`, `ataque`, `defensa` |
| `tipos_enemigo` | no | Catálogo de enemigos (ver abajo) |
| `enemigos` | no | Dónde aparece cada uno: `{ "tipo": "limo", "pos": [x, y, z] }` |

Datos útiles: un jugador mide 1.8 de alto y salta unos 1.2, así que los escalones de 1 se suben saltando.
Si el archivo tiene un error, la consola dice exactamente cuál (por ejemplo: `el enemigo 2 usa el tipo 'lobo', que no está en 'tipos_enemigo'`).

### Enemigos
```json
"tipos_enemigo": {
  "limo": {
    "nombre": "Limo", "color": "#4fc36a", "tamano": 1.0,
    "vida": 30, "ataque": 6, "defensa": 0,
    "velocidad": 2.5, "vision": 9, "experiencia": 10, "reaparicion": 8
  }
},
"enemigos": [ { "tipo": "limo", "pos": [6, 1, 6] } ]
```
`vision` = distancia a la que te detecta · `experiencia` = EXP que da al morir · `reaparicion` = segundos hasta que vuelve.
Si un enemigo se aleja más del doble de su visión desde donde apareció, deja de perseguir y regresa.

### Reglas de combate (cardinal/combate.gd)
- Daño = ataque − defensa (±1), mínimo 1.
- Para subir de nivel se necesitan 20 × nivel de EXP. Cada nivel da +10 vida, +2 ataque, +1 defensa y cura por completo.
- Al morir reapareces en el punto de inicio con la vida llena y 2 segundos de invulnerabilidad.

## Próximo: Hito 4, viajar entre mundos con el mismo personaje
Dos mundos con reglas distintas y un personaje que conserva su progreso al cambiar de uno a otro (la "conversión" de la Semilla).
