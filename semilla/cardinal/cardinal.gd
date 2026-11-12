extends Node
## Cardinal: la autoridad del mundo. Solo existe en el servidor.
## Hito 1: decide quién entra, dónde aparece y quién sale.
## En hitos futuros: validar combate, guardar el mundo, balance y misiones.

var _spawner: MultiplayerSpawner
var _jugadores: Node
var _anfitrion_juega: bool


## spawner: crea los jugadores en todas las máquinas.
## jugadores: nodo contenedor de los jugadores.
## anfitrion_juega: true si el servidor también es un jugador (modo "host").
func configurar(spawner: MultiplayerSpawner, jugadores: Node, anfitrion_juega: bool) -> void:
	_spawner = spawner
	_jugadores = jugadores
	_anfitrion_juega = anfitrion_juega


func _ready() -> void:
	name = "Cardinal"
	multiplayer.peer_connected.connect(_on_jugador_conectado)
	multiplayer.peer_disconnected.connect(_on_jugador_desconectado)
	if _anfitrion_juega:
		_crear_jugador(multiplayer.get_unique_id())
	print("[Cardinal] Mundo en línea.")


func _on_jugador_conectado(id: int) -> void:
	print("[Cardinal] Jugador %d entró al mundo." % id)
	_crear_jugador(id)


func _on_jugador_desconectado(id: int) -> void:
	print("[Cardinal] Jugador %d salió del mundo." % id)
	var jugador := _jugadores.get_node_or_null(str(id))
	if jugador:
		jugador.queue_free()


func _crear_jugador(id: int) -> void:
	var posicion := Vector3(randf_range(-4.0, 4.0), 1.0, randf_range(-4.0, 4.0))
	# Los datos viajan a todos los clientes; cada uno construye el mismo jugador.
	_spawner.spawn({"id": id, "pos": posicion})
