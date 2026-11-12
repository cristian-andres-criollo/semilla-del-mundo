extends Node
## Cardinal: la autoridad del mundo. Solo existe en el servidor.
## Hito 1: decide quién entra, dónde aparece y quién sale.
## Hito 2: usa las reglas del mundo cargado (punto de aparición, límite de caída).
## Hito 3: hace aparecer enemigos, reparte experiencia y gestiona muertes y reapariciones.

const Mundo = preload("res://core/mundo.gd")

var _spawner_jugadores: MultiplayerSpawner
var _jugadores: Node
var _spawner_enemigos: MultiplayerSpawner
var _mundo: Mundo
var _anfitrion_juega: bool
var _contador_enemigos := 0


func configurar(spawner_jugadores: MultiplayerSpawner, jugadores: Node,
		spawner_enemigos: MultiplayerSpawner, mundo: Mundo, anfitrion_juega: bool) -> void:
	_spawner_jugadores = spawner_jugadores
	_jugadores = jugadores
	_spawner_enemigos = spawner_enemigos
	_mundo = mundo
	_anfitrion_juega = anfitrion_juega


func _ready() -> void:
	name = "Cardinal"
	multiplayer.peer_connected.connect(_on_jugador_conectado)
	multiplayer.peer_disconnected.connect(_on_jugador_desconectado)
	for e in _mundo.enemigos():
		_crear_enemigo(str(e["tipo"]), Mundo.vector(e["pos"]))
	if _anfitrion_juega:
		_crear_jugador(multiplayer.get_unique_id())
	print("[Cardinal] Mundo '%s' en línea con %d enemigos." % [_mundo.nombre(), _mundo.enemigos().size()])


func _physics_process(_delta: float) -> void:
	# Regla del mundo: quien cae por debajo del límite reaparece.
	for jugador in _jugadores.get_children():
		if jugador.position.y < _mundo.limite_caida():
			jugador.revivir(_mundo.punto_aparicion())
			print("[Cardinal] Jugador %s cayó y reapareció." % jugador.name)


# --- Jugadores ---------------------------------------------------------------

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
	var jugador := _spawner_jugadores.spawn({
		"id": id,
		"pos": _mundo.punto_aparicion(),
		"stats": _mundo.reglas_jugador(),
	})
	jugador.murio.connect(_on_jugador_murio)


func _on_jugador_murio(jugador: Node) -> void:
	print("[Cardinal] Jugador %s fue derrotado. Reaparece en el inicio." % jugador.name)
	jugador.revivir(_mundo.punto_aparicion())


# --- Enemigos ----------------------------------------------------------------

func _crear_enemigo(tipo: String, posicion: Vector3) -> void:
	_contador_enemigos += 1
	var enemigo := _spawner_enemigos.spawn({
		"n": _contador_enemigos,
		"tipo": tipo,
		"def": _mundo.tipos_enemigo()[tipo],
		"pos": posicion,
	})
	enemigo.murio.connect(_on_enemigo_murio)


func _on_enemigo_murio(enemigo: Node, atacante: Node) -> void:
	if is_instance_valid(atacante) and atacante.has_method("ganar_experiencia"):
		atacante.ganar_experiencia(enemigo.experiencia)
		print("[Cardinal] %s derrotó a %s (+%d EXP)." % [atacante.name, enemigo.nombre_visible, enemigo.experiencia])
	var tipo: String = enemigo.tipo
	var casa: Vector3 = enemigo.casa
	get_tree().create_timer(enemigo.reaparicion).timeout.connect(_crear_enemigo.bind(tipo, casa))
	enemigo.queue_free()
