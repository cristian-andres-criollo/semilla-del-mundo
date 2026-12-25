# Mundos de prueba de seis géneros (S26)

Estos mundos **no son plantillas**: son pruebas del motor. Cada uno es un juego de un género distinto hecho solo
con lo que tiene cualquier creador (el `.seed`, componentes, Código Semilla, la partida), sin nada especial en el
motor para ese género. Los juega `pruebas/cliente_generos.py` contra los dos servidores (Godot y Rust) en
`pruebas/prueba_generos_red.sh`.

| Mundo | Género | Qué del motor usa | Qué comprueba la prueba |
|---|---|---|---|
| `construccion.seed` | Construcción | Cubos generados (`voxeles`), eventos `romper_voxel`/`poner_voxel`, puntos en el HUD, predicción | Picar tierra da un punto; construir con madera |
| `disparos.seed` | Disparos | Dos equipos, `jcj`, una torreta que `lanzar` balas con física (`proyectil`) con la tecla Z, una diana con `vida` y código `danio`, predicción | La bala sale; cada golpe a la diana suma al jugador y a su equipo |
| `carreras.seed` | Carreras | Un carro (`vehiculo`), una meta con `sensor` y código `entrar`, predicción | Subir al carro, manejar 16 m y cruzar la meta (10 puntos) |
| `plataformas.seed` | Plataformas | Vista lateral (`vista: 2d`), un escalón, un trampolín, una bandera con `sensor`, el **pasaporte** | Correr y saltar hasta la bandera sin salir del plano; reconoce (o no) al héroe del mundo de rol |
| `cartas.seed` | Cartas (al 21) | Variables del mundo, `aleatorio`, `si`/`sino` en el código, letreros que cambian, HUD con `{mundo.total}` | Cuatro cartas bien sumadas (y «te pasaste» si pasa de 21); plantarse suma el total a los puntos |
| `rol.seed` | Rol | Enemigos, NPC con misión, objeto propio, un cofre con código que da la espada, **marca** y **logro** | Abrir el cofre da la espada; la segunda vez recuerda (marca del personaje) |

**El personaje viaja entre géneros**: la prueba usa la misma cuenta en todos (el mismo Nexus). Entra a
plataformas sin ser héroe, se hace héroe en el mundo de rol (`marca.heroe`), y al volver a plataformas su evento
`entrar_mundo` lee `pasaporte.rol.heroe` y le da el logro «Viajero entre géneros».
