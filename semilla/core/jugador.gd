extends CharacterBody3D
## Jugador con servidor autoritativo:
## - El cliente dueño SOLO envía su entrada (teclas) al servidor.
## - El servidor simula el movimiento y la posición se replica a todos.
## Así un cliente no puede "teletransportarse" modificando su juego.

const VELOCIDAD := 6.0
const FUERZA_SALTO := 5.0
const LIMITE_CAIDA := -20.0

var peer_id: int = 1

var _entrada := Vector2.ZERO
var _saltar := false
var _gravedad: float = ProjectSettings.get_setting("physics/3d/default_gravity")


func _ready() -> void:
	_construir_cuerpo()
	_configurar_sincronizacion()
	if _es_local():
		_crear_camara()


func _physics_process(delta: float) -> void:
	if _es_local():
		_enviar_entrada()
	if multiplayer.is_server():
		_simular(delta)


# --- Cliente -----------------------------------------------------------------

func _es_local() -> bool:
	return peer_id == multiplayer.get_unique_id()


func _enviar_entrada() -> void:
	var dir := Vector2.ZERO
	if Input.is_physical_key_pressed(KEY_W) or Input.is_physical_key_pressed(KEY_UP):
		dir.y -= 1.0
	if Input.is_physical_key_pressed(KEY_S) or Input.is_physical_key_pressed(KEY_DOWN):
		dir.y += 1.0
	if Input.is_physical_key_pressed(KEY_A) or Input.is_physical_key_pressed(KEY_LEFT):
		dir.x -= 1.0
	if Input.is_physical_key_pressed(KEY_D) or Input.is_physical_key_pressed(KEY_RIGHT):
		dir.x += 1.0
	var salto := Input.is_physical_key_pressed(KEY_SPACE)
	if OS.get_cmdline_user_args().has("--bot"):
		dir = Vector2(1.0, 0.0)  # Bot de prueba: camina hacia la derecha.
	recibir_entrada.rpc_id(1, dir, salto)


# --- Servidor (Cardinal) -----------------------------------------------------

@rpc("any_peer", "call_local", "unreliable_ordered")
func recibir_entrada(dir: Vector2, salto: bool) -> void:
	if not multiplayer.is_server():
		return
	# Validación: solo el dueño puede mover a este jugador.
	if multiplayer.get_remote_sender_id() != peer_id:
		return
	# Validación: nadie puede ir más rápido de lo permitido.
	_entrada = dir.limit_length(1.0)
	_saltar = salto


func _simular(delta: float) -> void:
	if not is_on_floor():
		velocity.y -= _gravedad * delta
	elif _saltar:
		velocity.y = FUERZA_SALTO
	velocity.x = _entrada.x * VELOCIDAD
	velocity.z = _entrada.y * VELOCIDAD
	move_and_slide()
	if position.y < LIMITE_CAIDA:
		position = Vector3(0.0, 2.0, 0.0)
		velocity = Vector3.ZERO


# --- Construcción ------------------------------------------------------------

func _construir_cuerpo() -> void:
	var color := Color.from_hsv(fmod(peer_id * 0.618034, 1.0), 0.7, 0.95)

	var malla := MeshInstance3D.new()
	var capsula := CapsuleMesh.new()
	capsula.radius = 0.4
	capsula.height = 1.8
	malla.mesh = capsula
	malla.position.y = 0.9
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	malla.material_override = material
	add_child(malla)

	var colision := CollisionShape3D.new()
	var forma := CapsuleShape3D.new()
	forma.radius = 0.4
	forma.height = 1.8
	colision.shape = forma
	colision.position.y = 0.9
	add_child(colision)

	var etiqueta := Label3D.new()
	etiqueta.text = "Jugador %d" % peer_id
	etiqueta.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	etiqueta.position.y = 2.3
	etiqueta.modulate = color
	add_child(etiqueta)


func _configurar_sincronizacion() -> void:
	# El servidor es la autoridad (por defecto, peer 1) y replica la posición.
	var sincronizador := MultiplayerSynchronizer.new()
	sincronizador.name = "Sincronizador"
	var config := SceneReplicationConfig.new()
	config.add_property(NodePath(".:position"))
	sincronizador.replication_config = config
	add_child(sincronizador)


func _crear_camara() -> void:
	var camara := Camera3D.new()
	camara.position = Vector3(0.0, 5.0, 7.0)
	camara.rotation_degrees.x = -32.0
	add_child(camara)
	camara.make_current()
