extends Node
## Cardinal: la autoridad del mundo. Solo existe en el servidor.
## Hito 1: decide quién entra, dónde aparece y quién sale.
## Hito 2: usa las reglas del mundo cargado (punto de aparición, límite de caída).
## En hitos futuros: validar combate, guardar el mundo, balance y misiones.

const Mundo = preload("res://core/mundo.gd")

var _spawner: MultiplayerSpawner
var _jugadores: Node
var _mundo: Mundo
var _anfitrion_juega: bool


## spawner: crea los jugadores en todas las máquinas.
## jugadores: nodo contenedor de los jugadores.
## mundo: el mundo cargado, con sus reglas.
## anfitrion_juega: true si el servidor también es un jugador (modo "host").
func configurar(spawner: MultiplayerSpawner, jugadores: Node, mundo: Mundo, anfitrion_juega: bool) -> void:
	_spawner = spawner
	_jugadores = jugadores
	_mundo = mundo
	_anfitrion_juega = anfitrion_juega


func _ready() -> void:
	name = "Cardinal"
	multiplayer.peer_connected.connect(_on_jugador_conectado)
	multiplayer.peer_disconnected.connect(_on_jugador_desconectado)
	if _anfitrion_juega:
		_crear_jugador(multiplayer.get_unique_id())
	print("[Cardinal] Mundo '%s' en línea." % _mundo.nombre())


func _physics_process(_delta: float) -> void:
	# Regla del mundo: quien cae por debajo del límite reaparece.
	for jugador in _jugadores.get_children():
		if jugador.position.y < _mundo.limite_caida():
			jugador.position = _mundo.punto_aparicion()
			jugador.velocity = Vector3.ZERO
			print("[Cardinal] Jugador %s cayó y reapareció." % jugador.name)


func _on_jugador_conectado(id: int) -> void:
	print("[Cardinal] Jugador %d entró al mundo." % id)
	_crear_jugador(id)


func _on_jugador_desconectado(id: int) -> void:
	print("[Cardinal] Jugador %d salió del mundo." % id)
	var jugador := _jugadores.get_node_or_null(str(id))
	if jugador:
		jugador.queue_free()


func _crear_jugador(id: int) -> void:
	# Los datos viajan a todos los clientes; cada uno construye el mismo jugador.
	_spawner.spawn({"id": id, "pos": _mundo.punto_aparicion()})
