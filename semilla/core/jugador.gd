extends CharacterBody3D
## Jugador con servidor autoritativo:
## - El cliente dueño SOLO envía su entrada (teclas) y sus pedidos de ataque.
## - El servidor simula el movimiento, valida los ataques y calcula el daño.
## - Posición y estadísticas se replican a todos.
## Así un cliente no puede teletransportarse ni hacer daño infinito.

const Combate = preload("res://cardinal/combate.gd")
const Efectos = preload("res://core/efectos.gd")
const Sincronia = preload("res://red/sincronia.gd")

signal murio(jugador: Node)
signal subio_nivel(jugador: Node)

const VELOCIDAD := 6.0
const FUERZA_SALTO := 5.0
const ALCANCE_ATAQUE := 2.2
const ESPERA_ATAQUE_MS := 500
const INVULNERABLE_AL_REVIVIR_MS := 2000

var peer_id: int = 1
var nombre := "Jugador"
var tono := 0.5  # color del personaje (viene del Nexus, igual en todos los mundos)

# Estadísticas: solo el servidor las cambia; se replican a todos.
var nivel: int = 1
var experiencia: int = 0
var vida: int = 100
var vida_max: int = 100
var ataque: int = 10
var defensa: int = 2

var _entrada := Vector2.ZERO
var _saltar := false
var _gravedad: float = ProjectSettings.get_setting("physics/3d/default_gravity")
var _ultimo_ataque_ms := -100000
var _invulnerable_hasta_ms := 0
var _color: Color
var _malla: MeshInstance3D
var _etiqueta: Label3D
var _hud: Label
var _modo_bot := ""
var _espera_bot := 0.0
var _reglas: Dictionary = {}


## Datos que manda Cardinal al crear el jugador (se usan igual en servidor y clientes):
## id, pos, nombre, tono, nivel y experiencia universales, y las reglas de ESTE mundo.
func configurar(d: Dictionary) -> void:
	peer_id = int(d["id"])
	name = str(peer_id)
	position = d["pos"]
	nombre = str(d.get("nombre", "Jugador"))
	tono = float(d.get("tono", 0.5))
	nivel = maxi(1, int(d.get("nivel", 1)))
	experiencia = maxi(0, int(d.get("experiencia", 0)))
	_reglas = d.get("reglas", {})
	_aplicar_reglas()
	vida = vida_max


## Convierte el nivel universal en estadísticas según las reglas del mundo actual.
func _aplicar_reglas() -> void:
	var stats := Combate.stats_para_nivel(_reglas, nivel)
	vida_max = stats["vida"]
	ataque = stats["ataque"]
	defensa = stats["defensa"]


func _ready() -> void:
	add_to_group("jugadores")
	_color = Color.from_hsv(tono, 0.7, 0.95)
	_construir_cuerpo()
	add_child(Sincronia.crear(
		["position"],
		["vida", "vida_max", "nivel", "experiencia", "ataque", "defensa"]))
	if _es_local():
		_crear_camara()
		_crear_hud()
		for arg in OS.get_cmdline_user_args():
			if arg == "--bot":
				_modo_bot = "caminar"
			elif arg == "--bot=quieto":
				_modo_bot = "quieto"
			elif arg == "--bot=portal":
				_modo_bot = "portal"


func _process(_delta: float) -> void:
	_etiqueta.text = "%s · Nv %d\nHP %d/%d" % [nombre, nivel, vida, vida_max]
	if _hud:
		_hud.text = "%s — Nivel %d    EXP %d/%d\nVida %d/%d    Ataque %d    Defensa %d\n[J] o clic izquierdo: atacar · Entra en un portal para viajar" % [
			nombre, nivel, experiencia, Combate.exp_para_subir(nivel), vida, vida_max, ataque, defensa]


func _physics_process(delta: float) -> void:
	if _es_local():
		_enviar_entrada(delta)
	if multiplayer.is_server():
		_simular(delta)


# --- Cliente -----------------------------------------------------------------

func _es_local() -> bool:
	return peer_id == multiplayer.get_unique_id()


func _enviar_entrada(delta: float) -> void:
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

	# Bots de prueba: "caminar" va a la derecha, "portal" va al primer portal;
	# todos atacan sin parar.
	if _modo_bot != "":
		dir = Vector2.ZERO
		if _modo_bot == "caminar":
			dir = Vector2(1.0, 0.0)
		elif _modo_bot == "portal":
			dir = _direccion_al_portal()
		_espera_bot -= delta
		if _espera_bot <= 0.0:
			_espera_bot = 0.6
			pedir_ataque.rpc_id(1)

	recibir_entrada.rpc_id(1, dir, salto)


func _direccion_al_portal() -> Vector2:
	var mundo := get_node_or_null("../../Mundo")
	if mundo == null or mundo.portales().is_empty():
		return Vector2.ZERO
	var p: Array = mundo.portales()[0]["pos"]
	var hacia := Vector2(float(p[0]) - position.x, float(p[2]) - position.z)
	return hacia.normalized() if hacia.length() > 0.2 else Vector2.ZERO


func _unhandled_input(event: InputEvent) -> void:
	if not _es_local():
		return
	var atacar := false
	if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_J:
		atacar = true
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		atacar = true
	if atacar:
		pedir_ataque.rpc_id(1)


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


@rpc("any_peer", "call_local", "reliable")
func pedir_ataque() -> void:
	if not multiplayer.is_server():
		return
	if multiplayer.get_remote_sender_id() != peer_id or vida <= 0:
		return
	# Validación: no se puede atacar más rápido que ESPERA_ATAQUE_MS.
	var ahora := Time.get_ticks_msec()
	if ahora - _ultimo_ataque_ms < ESPERA_ATAQUE_MS:
		return
	_ultimo_ataque_ms = ahora
	mostrar_ataque.rpc()
	# Validación: solo se golpea a quien está realmente cerca (según el servidor).
	for enemigo in get_tree().get_nodes_in_group("enemigos"):
		if enemigo.esta_vivo() and enemigo.position.distance_to(position) <= ALCANCE_ATAQUE:
			enemigo.recibir_danio(Combate.calcular_danio(ataque, enemigo.defensa), self)


func _simular(delta: float) -> void:
	if not is_on_floor():
		velocity.y -= _gravedad * delta
	elif _saltar:
		velocity.y = FUERZA_SALTO
	velocity.x = _entrada.x * VELOCIDAD
	velocity.z = _entrada.y * VELOCIDAD
	move_and_slide()


## Servidor: aplica daño ya calculado por las reglas de combate.
func recibir_danio(cantidad: int, _atacante: Node) -> void:
	if vida <= 0 or Time.get_ticks_msec() < _invulnerable_hasta_ms:
		return
	vida = maxi(vida - cantidad, 0)
	mostrar_golpe.rpc(cantidad)
	if vida == 0:
		murio.emit(self)


## Servidor: suma experiencia y sube de nivel si corresponde.
func ganar_experiencia(cantidad: int) -> void:
	experiencia += cantidad
	while experiencia >= Combate.exp_para_subir(nivel):
		experiencia -= Combate.exp_para_subir(nivel)
		nivel += 1
		_aplicar_reglas()
		vida = vida_max
		print("[Cardinal] %s subió a nivel %d." % [nombre, nivel])
		mostrar_subida.rpc(nivel)
		subio_nivel.emit(self)


## Servidor: vuelve a la vida con la vida llena en otra posición,
## con unos segundos de invulnerabilidad para no morir en bucle.
func revivir(posicion: Vector3) -> void:
	_invulnerable_hasta_ms = Time.get_ticks_msec() + INVULNERABLE_AL_REVIVIR_MS
	vida = vida_max
	position = posicion
	velocity = Vector3.ZERO


# --- Efectos (los envía el servidor a todos) ---------------------------------

@rpc("authority", "call_local", "reliable")
func mostrar_golpe(cantidad: int) -> void:
	Efectos.numero(self, "-%d" % cantidad, Color(1.0, 0.35, 0.35))
	Efectos.parpadeo(_malla, _color)


@rpc("authority", "call_local", "unreliable")
func mostrar_ataque() -> void:
	Efectos.onda(self, ALCANCE_ATAQUE, _color)


@rpc("authority", "call_local", "reliable")
func mostrar_subida(nuevo_nivel: int) -> void:
	Efectos.numero(self, "¡Nivel %d!" % nuevo_nivel, Color(1.0, 0.85, 0.2))


# --- Construcción ------------------------------------------------------------

func _construir_cuerpo() -> void:
	_malla = MeshInstance3D.new()
	var capsula := CapsuleMesh.new()
	capsula.radius = 0.4
	capsula.height = 1.8
	_malla.mesh = capsula
	_malla.position.y = 0.9
	var material := StandardMaterial3D.new()
	material.albedo_color = _color
	_malla.material_override = material
	add_child(_malla)

	var colision := CollisionShape3D.new()
	var forma := CapsuleShape3D.new()
	forma.radius = 0.4
	forma.height = 1.8
	colision.shape = forma
	colision.position.y = 0.9
	add_child(colision)

	_etiqueta = Label3D.new()
	_etiqueta.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_etiqueta.position.y = 2.4
	_etiqueta.modulate = _color
	_etiqueta.outline_size = 6
	add_child(_etiqueta)


func _crear_camara() -> void:
	var camara := Camera3D.new()
	camara.position = Vector3(0.0, 5.0, 7.0)
	camara.rotation_degrees.x = -32.0
	add_child(camara)
	camara.make_current()


func _crear_hud() -> void:
	var capa := CanvasLayer.new()
	add_child(capa)
	_hud = Label.new()
	_hud.position = Vector2(16, 16)
	_hud.add_theme_font_size_override("font_size", 18)
	_hud.add_theme_color_override("font_outline_color", Color.BLACK)
	_hud.add_theme_constant_override("outline_size", 6)
	capa.add_child(_hud)
