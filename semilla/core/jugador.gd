extends CharacterBody3D
## Jugador con servidor autoritativo:
## - El cliente dueño SOLO envía su entrada (teclas) y sus pedidos de ataque.
## - El servidor simula el movimiento, valida los ataques y calcula el daño.
## - Posición oficial, orientación y estadísticas se replican a todos.
## - Cada cliente se desliza suavemente hacia la posición oficial (interpolación).
## Así un cliente no puede teletransportarse ni hacer daño infinito.

const Combate = preload("res://cardinal/combate.gd")
const Efectos = preload("res://core/efectos.gd")
const Sincronia = preload("res://red/sincronia.gd")
const Objetos = preload("res://core/objetos.gd")

signal murio(jugador: Node)
signal subio_nivel(jugador: Node)

const VELOCIDAD := 6.0
const FUERZA_SALTO := 5.0
const ALCANCE_ATAQUE := 2.2
const ESPERA_ATAQUE_MS := 500
const INVULNERABLE_AL_REVIVIR_MS := 2000
const SUAVIZADO := 14.0           # qué tan rápido se alcanza la posición oficial
const DISTANCIA_TELETRANSPORTE := 4.0  # más lejos que esto: saltar sin deslizar
const SENSIBILIDAD_RATON := 0.3

var peer_id: int = 1
var nombre := "Jugador"
var tono := 0.5  # color del personaje (viene del Nexus, igual en todos los mundos)

# Replicado SIEMPRE (unas 30 veces por segundo): lo decide el servidor.
var pos_red := Vector3.ZERO   # posición oficial
var orientacion := 0.0        # hacia dónde mira (radianes, eje Y)

# Estadísticas: solo el servidor las cambia; se replican cuando cambian.
var nivel: int = 1
var experiencia: int = 0
var vida: int = 100
var vida_max: int = 100
var ataque: int = 10
var defensa: int = 2
# Inventario y equipo (viajan entre mundos). Siempre se REEMPLAZAN por un
# diccionario nuevo al cambiar, para que la red detecte el cambio.
var inventario: Dictionary = {}  # id -> cantidad
var equipo: Dictionary = {}      # "arma" / "armadura" -> id

var _catalogo: Dictionary = {}   # objetos válidos en este mundo
var _entrada := Vector2.ZERO
var _saltar := false
var _gravedad: float = ProjectSettings.get_setting("physics/3d/default_gravity")
var _ultimo_ataque_ms := -100000
var _invulnerable_hasta_ms := 0
var _color: Color
var _visual: Node3D        # todo lo que gira y se anima (no afecta la física)
var _malla: MeshInstance3D
var _etiqueta: Label3D
var _hud: Label
var _modo_bot := ""
var _espera_bot := 0.0
var _reglas: Dictionary = {}

# Cámara (solo el jugador local)
var _pivote_camara: Node3D
var _brazo: SpringArm3D
var _yaw_camara := 0.0
var _pitch_camara := -25.0


## Datos que manda Cardinal al crear el jugador (se usan igual en servidor y clientes):
## id, pos, nombre, tono, nivel y experiencia universales, y las reglas de ESTE mundo.
func configurar(d: Dictionary) -> void:
	peer_id = int(d["id"])
	name = str(peer_id)
	position = d["pos"]
	pos_red = position
	nombre = str(d.get("nombre", "Jugador"))
	tono = float(d.get("tono", 0.5))
	nivel = maxi(1, int(d.get("nivel", 1)))
	experiencia = maxi(0, int(d.get("experiencia", 0)))
	inventario = d.get("inventario", {}).duplicate()
	equipo = d.get("equipo", {}).duplicate()
	_catalogo = d.get("catalogo", {})
	_reglas = d.get("reglas", {})
	_aplicar_reglas()
	vida = vida_max


## Convierte el nivel universal en estadísticas según las reglas del mundo actual,
## y suma lo que da el equipo (según cómo ESTE mundo define cada objeto).
func _aplicar_reglas() -> void:
	var stats := Combate.stats_para_nivel(_reglas, nivel)
	vida_max = stats["vida"]
	ataque = stats["ataque"]
	defensa = stats["defensa"]
	for ranura in equipo:
		var objeto: Dictionary = _catalogo.get(equipo[ranura], {})
		ataque += int(objeto.get("ataque", 0))
		defensa += int(objeto.get("defensa", 0))
	vida = mini(vida, vida_max)


func _ready() -> void:
	add_to_group("jugadores")
	_color = Color.from_hsv(tono, 0.7, 0.95)
	_construir_cuerpo()
	add_child(Sincronia.crear(
		["pos_red", "orientacion"],
		["vida", "vida_max", "nivel", "experiencia", "ataque", "defensa", "inventario", "equipo"]))
	if _es_local():
		_crear_camara()
		_crear_hud()
		_crear_panel_inventario()
		for arg in OS.get_cmdline_user_args():
			if arg == "--bot":
				_modo_bot = "caminar"
			elif arg == "--bot=quieto":
				_modo_bot = "quieto"
			elif arg == "--bot=portal":
				_modo_bot = "portal"


func _process(delta: float) -> void:
	# Interpolación: los clientes se deslizan hacia la posición oficial.
	if not multiplayer.is_server():
		if position.distance_to(pos_red) > DISTANCIA_TELETRANSPORTE:
			position = pos_red
		else:
			position = position.lerp(pos_red, 1.0 - exp(-SUAVIZADO * delta))
	_visual.rotation.y = lerp_angle(_visual.rotation.y, orientacion, 1.0 - exp(-12.0 * delta))

	_etiqueta.text = "%s · Nv %d\nHP %d/%d" % [nombre, nivel, vida, vida_max]
	if _hud:
		_hud.text = "%s — Nivel %d    EXP %d/%d\nVida %d/%d    Ataque %d    Defensa %d\nArma: %s    Armadura: %s    Pociones: %d\n[J]/clic: atacar · [1]: beber poción · [I]: inventario · Clic derecho: girar cámara" % [
			nombre, nivel, experiencia, Combate.exp_para_subir(nivel), vida, vida_max, ataque, defensa,
			_nombre_objeto(equipo.get("arma", "")), _nombre_objeto(equipo.get("armadura", "")), _contar_consumibles()]
		_actualizar_panel_inventario()
	if _pivote_camara:
		_pivote_camara.rotation_degrees = Vector3(_pitch_camara, _yaw_camara, 0.0)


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

	# "Adelante" es hacia donde mira la cámara.
	if dir != Vector2.ZERO:
		var en_mundo := Basis(Vector3.UP, deg_to_rad(_yaw_camara)) * Vector3(dir.x, 0.0, dir.y)
		dir = Vector2(en_mundo.x, en_mundo.z)

	# Bots de prueba: "caminar" va a +X, "portal" va al primer portal;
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
			_bot_usar_inventario()

	recibir_entrada.rpc_id(1, dir, salto)


func _direccion_al_portal() -> Vector2:
	var mundo := get_node_or_null("../../Mundo")
	if mundo == null or mundo.portales().is_empty():
		return Vector2.ZERO
	var p: Array = mundo.portales()[0]["pos"]
	var hacia := Vector2(float(p[0]) - position.x, float(p[2]) - position.z)
	return hacia.normalized() if hacia.length() > 0.2 else Vector2.ZERO


## Bots de prueba: se equipan lo mejor que tengan y beben poción en cuanto
## reciben daño (así las pruebas cubren el uso de consumibles).
func _bot_usar_inventario() -> void:
	for ranura in ["arma", "armadura"]:
		var mejor := ""
		var valor := 0
		var stat := "ataque" if ranura == "arma" else "defensa"
		for id in inventario:
			var o: Dictionary = _catalogo.get(id, {})
			if o.get("tipo") == ranura and int(o.get(stat, 0)) > valor:
				mejor = id
				valor = int(o.get(stat, 0))
		if mejor != "" and equipo.get(ranura, "") != mejor:
			usar_objeto.rpc_id(1, mejor)
			return
	if vida < vida_max:
		_beber_pocion()


## Bebe la poción más pequeña que tenga (para no desperdiciar las grandes).
func _beber_pocion() -> void:
	var elegida := ""
	var menor := 1 << 30
	for id in inventario:
		var o: Dictionary = _catalogo.get(id, {})
		if o.get("tipo") == "consumible" and int(o.get("cura", 0)) < menor:
			elegida = id
			menor = int(o.get("cura", 0))
	if elegida != "":
		usar_objeto.rpc_id(1, elegida)


func _unhandled_input(event: InputEvent) -> void:
	if not _es_local():
		return
	if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_1:
		_beber_pocion()
	elif event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_I:
		_panel_inventario.visible = not _panel_inventario.visible
	elif event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_J:
		pedir_ataque.rpc_id(1)
	elif event is InputEventMouseButton and event.pressed:
		match event.button_index:
			MOUSE_BUTTON_LEFT:
				pedir_ataque.rpc_id(1)
			MOUSE_BUTTON_WHEEL_UP:
				_brazo.spring_length = clampf(_brazo.spring_length - 0.6, 2.5, 16.0)
			MOUSE_BUTTON_WHEEL_DOWN:
				_brazo.spring_length = clampf(_brazo.spring_length + 0.6, 2.5, 16.0)
	elif event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_RIGHT:
		_yaw_camara -= event.relative.x * SENSIBILIDAD_RATON
		_pitch_camara = clampf(_pitch_camara - event.relative.y * SENSIBILIDAD_RATON, -75.0, 10.0)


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
	pos_red = position
	if _entrada.length() > 0.1:
		orientacion = atan2(-_entrada.x, -_entrada.y)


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
	pos_red = posicion
	velocity = Vector3.ZERO


# --- Objetos (servidor) ------------------------------------------------------

## Servidor: añade un objeto al inventario. Devuelve false si ya está lleno.
func dar_objeto(id: String, cantidad: int = 1) -> bool:
	var actual := int(inventario.get(id, 0))
	if actual >= Objetos.MAX_POR_OBJETO:
		return false
	var nuevo := inventario.duplicate()
	nuevo[id] = mini(actual + cantidad, Objetos.MAX_POR_OBJETO)
	inventario = nuevo
	mostrar_texto.rpc("+" + Objetos.nombre(_catalogo, id), Color(0.6, 1.0, 0.6))
	return true


## Cliente → servidor: usar un consumible, o equipar/quitar un arma o armadura.
@rpc("any_peer", "call_local", "reliable")
func usar_objeto(id: String) -> void:
	if not multiplayer.is_server():
		return
	# Validación: es su personaje, está vivo, tiene el objeto y existe en este mundo.
	if multiplayer.get_remote_sender_id() != peer_id or vida <= 0:
		return
	if int(inventario.get(id, 0)) <= 0:
		return
	var objeto: Dictionary = _catalogo.get(id, {})
	if objeto.is_empty():
		mostrar_texto.rpc("Ese objeto no funciona en este mundo", Color(1.0, 0.7, 0.3))
		return
	match str(objeto.get("tipo")):
		"consumible":
			if vida >= vida_max:
				return
			var cura := int(objeto.get("cura", 0))
			vida = mini(vida + cura, vida_max)
			var nuevo := inventario.duplicate()
			nuevo[id] = int(nuevo[id]) - 1
			if nuevo[id] <= 0:
				nuevo.erase(id)
			inventario = nuevo
			print("[Cardinal] %s usó %s (+%d vida)." % [nombre, objeto.get("nombre", id), cura])
			mostrar_texto.rpc("+%d" % cura, Color(0.4, 1.0, 0.5))
		"arma", "armadura":
			var ranura := str(objeto["tipo"])
			var nuevo_equipo := equipo.duplicate()
			if nuevo_equipo.get(ranura, "") == id:
				nuevo_equipo.erase(ranura)
				print("[Cardinal] %s se quitó %s." % [nombre, objeto.get("nombre", id)])
			else:
				nuevo_equipo[ranura] = id
				print("[Cardinal] %s equipó %s." % [nombre, objeto.get("nombre", id)])
			equipo = nuevo_equipo
			_aplicar_reglas()


# --- Efectos (los envía el servidor a todos) ---------------------------------

@rpc("authority", "call_local", "reliable")
func mostrar_texto(texto: String, color: Color) -> void:
	Efectos.numero(self, texto, color)


@rpc("authority", "call_local", "reliable")
func mostrar_golpe(cantidad: int) -> void:
	Efectos.numero(self, "-%d" % cantidad, Color(1.0, 0.35, 0.35))
	Efectos.parpadeo(_malla, _color)
	Efectos.aplastar(_visual)


@rpc("authority", "call_local", "unreliable")
func mostrar_ataque() -> void:
	Efectos.onda(self, ALCANCE_ATAQUE, _color)
	Efectos.embestida(_visual)


@rpc("authority", "call_local", "reliable")
func mostrar_subida(nuevo_nivel: int) -> void:
	Efectos.numero(self, "¡Nivel %d!" % nuevo_nivel, Color(1.0, 0.85, 0.2))
	Efectos.onda(self, 3.5, Color(1.0, 0.85, 0.2))


# --- Construcción ------------------------------------------------------------

func _construir_cuerpo() -> void:
	_visual = Node3D.new()
	_visual.name = "Visual"
	add_child(_visual)

	_malla = MeshInstance3D.new()
	var capsula := CapsuleMesh.new()
	capsula.radius = 0.4
	capsula.height = 1.8
	_malla.mesh = capsula
	_malla.position.y = 0.9
	var material := StandardMaterial3D.new()
	material.albedo_color = _color
	_malla.material_override = material
	_visual.add_child(_malla)

	# Visor: marca el frente del personaje (mira hacia -Z).
	var visor := MeshInstance3D.new()
	var caja := BoxMesh.new()
	caja.size = Vector3(0.55, 0.16, 0.2)
	visor.mesh = caja
	visor.position = Vector3(0.0, 1.45, -0.33)
	var material_visor := StandardMaterial3D.new()
	material_visor.albedo_color = Color(0.08, 0.1, 0.16)
	material_visor.metallic = 0.6
	material_visor.roughness = 0.2
	visor.material_override = material_visor
	_visual.add_child(visor)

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


## Cámara en tercera persona que orbita al jugador. El SpringArm3D la acerca
## automáticamente si hay una pared entre ella y el personaje.
func _crear_camara() -> void:
	_pivote_camara = Node3D.new()
	_pivote_camara.position.y = 1.5
	add_child(_pivote_camara)
	_brazo = SpringArm3D.new()
	_brazo.spring_length = 7.0
	_brazo.margin = 0.2
	_brazo.add_excluded_object(get_rid())
	_pivote_camara.add_child(_brazo)
	var camara := Camera3D.new()
	_brazo.add_child(camara)
	camara.make_current()


# --- Inventario (interfaz del jugador local) ---------------------------------

var _panel_inventario: PanelContainer
var _lista_inventario: VBoxContainer
var _firma_inventario := ""  # para reconstruir la lista solo cuando cambia


func _nombre_objeto(id: String) -> String:
	return "—" if id == "" else Objetos.nombre(_catalogo, id)


func _contar_consumibles() -> int:
	var total := 0
	for id in inventario:
		if _catalogo.get(id, {}).get("tipo") == "consumible":
			total += int(inventario[id])
	return total


func _crear_panel_inventario() -> void:
	var capa := CanvasLayer.new()
	add_child(capa)
	_panel_inventario = PanelContainer.new()
	_panel_inventario.visible = OS.get_cmdline_user_args().has("--abrir-inventario")  # para capturas
	# Pegado a la esquina superior derecha y creciendo hacia la izquierda.
	_panel_inventario.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_panel_inventario.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_panel_inventario.offset_right = -16
	_panel_inventario.offset_top = 16
	_panel_inventario.custom_minimum_size = Vector2(360, 0)
	capa.add_child(_panel_inventario)
	var caja := VBoxContainer.new()
	_panel_inventario.add_child(caja)
	var titulo := Label.new()
	titulo.text = "Inventario  [I] cerrar"
	titulo.add_theme_color_override("font_color", Color("#9fd4ff"))
	caja.add_child(titulo)
	_lista_inventario = VBoxContainer.new()
	caja.add_child(_lista_inventario)


func _actualizar_panel_inventario() -> void:
	var firma := JSON.stringify([inventario, equipo])
	if firma == _firma_inventario:
		return
	_firma_inventario = firma
	for hijo in _lista_inventario.get_children():
		hijo.queue_free()
	if inventario.is_empty():
		var vacio := Label.new()
		vacio.text = "Vacío. Derrota enemigos o busca objetos en el suelo."
		_lista_inventario.add_child(vacio)
		return
	var ids := inventario.keys()
	ids.sort()
	for id in ids:
		var objeto: Dictionary = _catalogo.get(id, {})
		var fila := HBoxContainer.new()
		var etiqueta := Label.new()
		etiqueta.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var detalle := ""
		match str(objeto.get("tipo", "")):
			"consumible": detalle = "cura %d" % int(objeto.get("cura", 0))
			"arma": detalle = "+%d ataque" % int(objeto.get("ataque", 0))
			"armadura": detalle = "+%d defensa" % int(objeto.get("defensa", 0))
			_: detalle = "no funciona aquí"
		etiqueta.text = "%s x%d  (%s)" % [Objetos.nombre(_catalogo, id), int(inventario[id]), detalle]
		fila.add_child(etiqueta)
		if not objeto.is_empty():
			var boton := Button.new()
			boton.focus_mode = Control.FOCUS_NONE
			if objeto.get("tipo") == "consumible":
				boton.text = "Usar"
			else:
				boton.text = "Quitar" if equipo.values().has(id) else "Equipar"
			boton.pressed.connect(func() -> void: usar_objeto.rpc_id(1, id))
			fila.add_child(boton)
		_lista_inventario.add_child(fila)


func _crear_hud() -> void:
	var capa := CanvasLayer.new()
	add_child(capa)
	_hud = Label.new()
	_hud.position = Vector2(16, 16)
	_hud.add_theme_font_size_override("font_size", 18)
	_hud.add_theme_color_override("font_outline_color", Color.BLACK)
	_hud.add_theme_constant_override("outline_size", 6)
	capa.add_child(_hud)
