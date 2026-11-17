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
const Chat = preload("res://cliente/chat.gd")
const VR = preload("res://cliente/vr.gd")

signal murio(jugador: Node)
signal subio_nivel(jugador: Node)
signal quiere_hablar(jugador: Node, npc_id: String)
signal quiere_chatear(jugador: Node, texto: String)

const VELOCIDAD := 6.0
const FUERZA_SALTO := 5.0
const ALCANCE_ATAQUE := 2.2
const ESPERA_ATAQUE_MS := 500
const INVULNERABLE_AL_REVIVIR_MS := 2000
const SUAVIZADO := 14.0           # qué tan rápido se alcanza la posición oficial
const DISTANCIA_TELETRANSPORTE := 4.0  # más lejos que esto: saltar sin deslizar
const SENSIBILIDAD_RATON := 0.3
const DISTANCIA_HABLAR := 3.5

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
# Misiones: "mundo/mision" -> {estado, progreso}. Las decide Cardinal.
var misiones: Dictionary = {}
var id_mundo := ""
var _misiones_def: Dictionary = {}  # misiones de este mundo (para el HUD)

var _catalogo: Dictionary = {}   # objetos válidos en este mundo
var _entrada := Vector2.ZERO
var _saltar := false
var _gravedad: float = ProjectSettings.get_setting("physics/3d/default_gravity")
var _ultimo_ataque_ms := -100000
var _invulnerable_hasta_ms := 0
var _color: Color
var _visual: Node3D        # todo lo que gira y se anima (no afecta la física)
var _malla: MeshInstance3D
var _visor: MeshInstance3D
## Avatar VRM (Fase D): lo pone red/avatares.gd. Sin avatar se ve la cápsula.
var avatar_huella := ""
var _avatar: Node3D
var _animador: Node
var _pos_anterior := Vector3.ZERO
var _vr: Node3D  # realidad virtual (solo el jugador local, con visor): cliente/vr.gd
var _etiqueta: Label3D
var _hud: Label
var _modo_bot := ""
var _espera_bot := 0.0
var _reglas: Dictionary = {}
var _chat: Chat                # chat y panel de grupo (solo el jugador local)
var _grupo := PackedStringArray()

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
	misiones = d.get("misiones", {}).duplicate(true)
	id_mundo = str(d.get("id_mundo", ""))
	_misiones_def = d.get("misiones_def", {})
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
		["vida", "vida_max", "nivel", "experiencia", "ataque", "defensa", "inventario", "equipo", "misiones"]))
	# Si ya se sabe qué avatar usa, ponérselo (red/avatares.gd).
	var avatares := get_tree().get_first_node_in_group("avatares")
	if avatares:
		avatares.jugador_aparecio.call_deferred(self)
	if _es_local():
		if Red.vr_activo:
			_crear_vr()
		else:
			_crear_camara()
		_crear_hud()
		_crear_panel_inventario()
		_crear_panel_dialogo()
		_chat = Chat.new()
		add_child(_chat)
		_chat.enviar.connect(func(texto: String) -> void:
			# Con el diálogo de un NPC abierto, lo que escribes se lo dices a él.
			if _panel_dialogo.visible and not texto.begins_with("/"):
				texto = "/decir " + texto
			enviar_chat.rpc_id(1, texto))
		for arg in OS.get_cmdline_user_args():
			if arg == "--bot":
				_modo_bot = "caminar"
			elif arg == "--bot=quieto":
				_modo_bot = "quieto"
			elif arg == "--bot=portal":
				_modo_bot = "portal"
			elif arg == "--bot=npc":
				_modo_bot = "npc"
			elif arg == "--bot=grupo":
				_modo_bot = "grupo"
			elif arg == "--bot=ia":
				_modo_bot = "ia"


func _process(delta: float) -> void:
	# Interpolación: los clientes se deslizan hacia la posición oficial.
	if not multiplayer.is_server():
		if position.distance_to(pos_red) > DISTANCIA_TELETRANSPORTE:
			position = pos_red
		else:
			position = position.lerp(pos_red, 1.0 - exp(-SUAVIZADO * delta))
	_visual.rotation.y = lerp_angle(_visual.rotation.y, orientacion, 1.0 - exp(-12.0 * delta))
	if _animador and delta > 0.0:
		var paso := position - _pos_anterior
		_animador.velocidad = lerpf(_animador.velocidad, Vector2(paso.x, paso.z).length() / delta, 1.0 - exp(-10.0 * delta))
	_pos_anterior = position

	_etiqueta.text = "%s · Nv %d\nHP %d/%d" % [nombre, nivel, vida, vida_max]
	if _hud:
		_hud.text = "%s — Nivel %d    EXP %d/%d\nVida %d/%d    Ataque %d    Defensa %d\nArma: %s    Armadura: %s    Pociones: %d\n[J]/clic: atacar · [1]: beber poción · [I]: inventario · [E]: hablar · [Enter]: chat · Clic derecho: girar cámara%s" % [
			nombre, nivel, experiencia, Combate.exp_para_subir(nivel), vida, vida_max, ataque, defensa,
			_nombre_objeto(equipo.get("arma", "")), _nombre_objeto(equipo.get("armadura", "")), _contar_consumibles(),
			_texto_seguimiento_misiones()]
		_actualizar_panel_inventario()
		_actualizar_interaccion(delta)
	if _pivote_camara:
		_pivote_camara.rotation_degrees = Vector3(_pitch_camara, _yaw_camara, 0.0)
	if _vr:
		_vr.mostrar_datos("%s · Nv %d\nVida %d/%d\nATK %d  DEF %d" % [nombre, nivel, vida, vida_max, ataque, defensa])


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
	if _chat and _chat.escribiendo():
		dir = Vector2.ZERO  # mientras se escribe, las teclas son para el chat
		salto = false

	# "Adelante" es hacia donde mira la cámara.
	if dir != Vector2.ZERO:
		var en_mundo := Basis(Vector3.UP, deg_to_rad(_yaw_camara)) * Vector3(dir.x, 0.0, dir.y)
		dir = Vector2(en_mundo.x, en_mundo.z)
	# Con visor, el stick izquierdo ya da la dirección en el mundo.
	if _vr:
		var con_visor: Vector2 = _vr.direccion()
		if con_visor != Vector2.ZERO:
			dir = con_visor
		salto = salto or _vr.saltando()

	# Bots de prueba: "caminar" va a +X, "portal" va al primer portal;
	# todos atacan sin parar.
	if _modo_bot != "":
		dir = Vector2.ZERO
		if _modo_bot == "caminar":
			dir = Vector2(1.0, 0.0)
		elif _modo_bot == "portal":
			dir = _direccion_al_portal()
		elif _modo_bot == "npc":
			dir = _bot_ir_al_npc(delta)
		elif _modo_bot == "grupo":
			_bot_social(delta)
		elif _modo_bot == "ia":
			dir = _bot_ir_al_npc(delta, true)
		_espera_bot -= delta
		if _espera_bot <= 0.0 and _modo_bot != "ia":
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
	elif event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_E:
		_hablar_o_cerrar()
	elif event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_I:
		_panel_inventario.visible = not _panel_inventario.visible
	elif event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_J:
		pedir_ataque.rpc_id(1)
	elif event is InputEventMouseButton and event.pressed:
		match event.button_index:
			MOUSE_BUTTON_LEFT:
				pedir_ataque.rpc_id(1)
			MOUSE_BUTTON_WHEEL_UP:
				if _brazo:
					_brazo.spring_length = clampf(_brazo.spring_length - 0.6, 2.5, 16.0)
			MOUSE_BUTTON_WHEEL_DOWN:
				if _brazo:
					_brazo.spring_length = clampf(_brazo.spring_length + 0.6, 2.5, 16.0)
	elif event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_RIGHT:
		_yaw_camara -= event.relative.x * SENSIBILIDAD_RATON
		_pitch_camara = clampf(_pitch_camara - event.relative.y * SENSIBILIDAD_RATON, -75.0, 10.0)


## Tecla E (o botón B del visor): habla con el NPC cercano, o cierra el diálogo.
func _hablar_o_cerrar() -> void:
	if _panel_dialogo.visible:
		_panel_dialogo.visible = false
	else:
		var cercano := _npc_cercano()
		if not cercano.is_empty():
			hablar.rpc_id(1, str(cercano["id"]))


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

## Servidor: quita objetos (por ejemplo, al entregar una misión de recolectar).
## Si se queda sin un objeto que tenía equipado, se lo quita del equipo.
func quitar_objeto(id: String, cantidad: int = 1) -> bool:
	var actual := int(inventario.get(id, 0))
	if actual < cantidad:
		return false
	var nuevo := inventario.duplicate()
	nuevo[id] = actual - cantidad
	if nuevo[id] <= 0:
		nuevo.erase(id)
	inventario = nuevo
	if not nuevo.has(id) and equipo.values().has(id):
		var nuevo_equipo := equipo.duplicate()
		for ranura in nuevo_equipo.keys():
			if nuevo_equipo[ranura] == id:
				nuevo_equipo.erase(ranura)
		equipo = nuevo_equipo
		_aplicar_reglas()
	return true


## Cliente → servidor: "quiero hablar con este NPC". Cardinal comprueba la distancia.
@rpc("any_peer", "call_local", "reliable")
func hablar(npc_id: String) -> void:
	if not multiplayer.is_server():
		return
	if multiplayer.get_remote_sender_id() != peer_id or vida <= 0:
		return
	quiere_hablar.emit(self, npc_id)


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
	if _animador:
		_animador.golpe()


@rpc("authority", "call_local", "unreliable")
func mostrar_ataque() -> void:
	Efectos.onda(self, ALCANCE_ATAQUE, _color)
	Efectos.embestida(_visual)
	if _animador:
		_animador.atacar()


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
	_visor = visor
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


## Pone (o quita, con null) el avatar VRM. Solo cambia cómo se ve: la
## colisión sigue siendo la misma cápsula, así nadie gana ventaja con un
## avatar más pequeño o más grande.
func poner_avatar(avatar: Node3D, huella: String) -> void:
	if _avatar:
		_avatar.queue_free()
	_avatar = avatar
	_animador = avatar.get_node_or_null("Animador") if avatar else null
	avatar_huella = huella
	_malla.visible = avatar == null
	_visor.visible = avatar == null
	if avatar:
		_visual.add_child(avatar)
		print("[Avatares] %s ahora usa su avatar '%s'." % [nombre, avatar.get_meta("titulo", "")])


## Realidad virtual: cámara en primera persona en la cabeza del visor y
## controles con los mandos (ver cliente/vr.gd). El propio cuerpo no se dibuja
## (lo verías por dentro); los demás sí lo ven.
func _crear_vr() -> void:
	_vr = VR.new()
	add_child(_vr)
	_visual.visible = false
	_vr.atacar.connect(func() -> void: pedir_ataque.rpc_id(1))
	_vr.hablar.connect(_hablar_o_cerrar)
	_vr.beber.connect(_beber_pocion)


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


# --- Chat y grupos -----------------------------------------------------------

## Cliente → servidor: una línea de chat. Cardinal la valida y la reparte.
@rpc("any_peer", "call_local", "reliable")
func enviar_chat(texto: String) -> void:
	if not multiplayer.is_server():
		return
	if multiplayer.get_remote_sender_id() != peer_id:
		return
	quiere_chatear.emit(self, texto.left(500))


## Servidor → dueño: un mensaje del chat.
@rpc("authority", "call_local", "reliable")
func recibir_chat(canal: String, autor: String, texto: String) -> void:
	print("[Chat] %s %s: %s" % [canal, autor, texto])
	if _chat:
		_chat.agregar(canal, autor, texto)
	if _modo_bot == "grupo":
		_bot_leer_chat(canal, texto)


## Servidor → dueño: quiénes forman su grupo (vacío = sin grupo).
@rpc("authority", "call_local", "reliable")
func recibir_grupo(nombres: PackedStringArray, lider: String) -> void:
	_grupo = nombres
	print("[Grupo] %s (líder: %s)" % [", ".join(nombres) if not nombres.is_empty() else "sin grupo", lider])
	if _chat:
		_chat.poner_grupo(nombres, lider)


# Bot de pruebas "grupo": saluda, invita al otro jugador, acepta invitaciones
# y, ya en grupo, habla por el canal del grupo y por privado.
var _bot_tiempo := 0.0
var _bot_pasos := {}
var _bot_invitado := false


func _bot_social(delta: float) -> void:
	_bot_tiempo += delta
	var otro := ""
	for j in get_tree().get_nodes_in_group("jugadores"):
		if j != self:
			otro = str(j.nombre)
	if _bot_tiempo > 1.5 and not _bot_pasos.has("hola"):
		_bot_pasos["hola"] = true
		enviar_chat.rpc_id(1, "Hola a todos, soy %s" % nombre)
	if _bot_tiempo > 2.5 and not _bot_pasos.has("nadie"):
		_bot_pasos["nadie"] = true
		enviar_chat.rpc_id(1, "/p Fantasma hola?")
	# El de nombre "menor" prueba también el límite anti-spam (una ráfaga larga).
	if _bot_tiempo > 12.0 and otro != "" and nombre < otro and not _bot_pasos.has("spam"):
		_bot_pasos["spam"] = true
		for i in 8:
			enviar_chat.rpc_id(1, "spam %d" % i)
	# Solo invita el de nombre "menor", así uno invita y el otro acepta.
	if _bot_tiempo > 3.5 and otro != "" and nombre < otro and _grupo.is_empty() and not _bot_invitado:
		_bot_invitado = true
		enviar_chat.rpc_id(1, "/invitar " + otro)
	if not _grupo.is_empty() and not _bot_pasos.has("grupo"):
		_bot_pasos["grupo"] = true
		get_tree().create_timer(1.0).timeout.connect(func() -> void:
			enviar_chat.rpc_id(1, "/g Listos para cazar"))
		get_tree().create_timer(2.0).timeout.connect(func() -> void:
			if otro != "":
				enviar_chat.rpc_id(1, "/p %s Te cubro la espalda" % otro))


func _bot_leer_chat(canal: String, texto: String) -> void:
	if canal == "sistema" and texto.contains("te invita a su grupo"):
		enviar_chat.rpc_id(1, "/aceptar")


# --- NPCs, diálogo y misiones (jugador local) --------------------------------

var _panel_dialogo: PanelContainer
var _titulo_dialogo: Label
var _cuerpo_dialogo: Label
var _mision_dialogo: Label
var _pista: Label
var _pos_dialogo := Vector3.ZERO
var _espera_marcadores := 0.0
var _espera_hablar_bot := 0.0


## Servidor → dueño: muestra lo que dice el NPC y el estado de la misión.
@rpc("authority", "call_local", "reliable")
func mostrar_dialogo(titulo: String, lineas: PackedStringArray, texto_mision: String) -> void:
	print("[Diálogo] %s: %s | %s" % [titulo, " / ".join(lineas), texto_mision.replace("\n", " — ")])
	if _panel_dialogo == null:
		return
	_titulo_dialogo.text = titulo
	_cuerpo_dialogo.text = "\n".join(lineas)
	_cuerpo_dialogo.visible = not lineas.is_empty()
	_mision_dialogo.text = texto_mision
	_panel_dialogo.visible = true
	_pos_dialogo = position


func _mundo() -> Node:
	return get_node_or_null("../../Mundo")


## El NPC más cercano dentro de la distancia para hablar, o {}.
func _npc_cercano() -> Dictionary:
	var mundo := _mundo()
	if mundo == null:
		return {}
	var mejor := {}
	var mejor_distancia := DISTANCIA_HABLAR
	for n in mundo.npcs():
		var distancia := position.distance_to(mundo.vector(n["pos"]))
		if distancia <= mejor_distancia:
			mejor = n
			mejor_distancia = distancia
	return mejor


## Progreso que el cliente puede mostrar (el servidor decide de verdad al entregar).
func _progreso_local(def: Dictionary, estado: Dictionary) -> int:
	var cantidad := int(def.get("cantidad", 1))
	if def.get("tipo") == "recolectar":
		return mini(int(inventario.get(str(def.get("objetivo")), 0)), cantidad)
	return mini(int(estado.get("progreso", 0)), cantidad)


## Líneas del HUD con las misiones activas de este mundo.
func _texto_seguimiento_misiones() -> String:
	var lineas := ""
	for mid in _misiones_def:
		var estado: Dictionary = misiones.get(id_mundo + "/" + mid, {})
		if estado.get("estado") != "activa":
			continue
		var def: Dictionary = _misiones_def[mid]
		var cantidad := int(def.get("cantidad", 1))
		var hecho := _progreso_local(def, estado)
		lineas += "\n◆ %s: %d/%d%s" % [def.get("nombre", mid), hecho, cantidad,
			"  (¡vuelve a entregarla!)" if hecho >= cantidad else ""]
	return lineas


## Símbolo sobre un NPC: "!" misión nueva, "?" lista para entregar, "…" en curso.
func _simbolo_npc(n: Dictionary) -> String:
	for mid in n.get("misiones", []):
		var def: Dictionary = _misiones_def.get(str(mid), {})
		var estado: Dictionary = misiones.get(id_mundo + "/" + str(mid), {})
		if estado.is_empty():
			return "!"
		if estado.get("estado") == "activa":
			return "?" if _progreso_local(def, estado) >= int(def.get("cantidad", 1)) else "…"
	return ""


func _actualizar_interaccion(delta: float) -> void:
	var cercano := _npc_cercano()
	_pista.text = "" if cercano.is_empty() or _panel_dialogo.visible else "[E] Hablar con %s" % cercano.get("nombre", "")
	if _panel_dialogo.visible and position.distance_to(_pos_dialogo) > 6.0:
		_panel_dialogo.visible = false
	_espera_marcadores -= delta
	if _espera_marcadores > 0.0:
		return
	_espera_marcadores = 0.4
	var mundo := _mundo()
	if mundo == null:
		return
	for n in mundo.npcs():
		var marcador: Label3D = mundo.marcadores_npc.get(str(n["id"]))
		if marcador:
			marcador.text = _simbolo_npc(n)


## Bot de pruebas: camina hacia el primer NPC y le habla cada poco tiempo
## (con_ia: en vez de pulsar E, le escribe con /decir; ver _bot_conversar).
func _bot_ir_al_npc(delta: float, con_ia := false) -> Vector2:
	var mundo := _mundo()
	if mundo == null or mundo.npcs().is_empty():
		return Vector2.ZERO
	var n: Dictionary = mundo.npcs()[0]
	var p: Vector3 = mundo.vector(n["pos"])
	var hacia := Vector2(p.x - position.x, p.z - position.z)
	_espera_hablar_bot -= delta
	if con_ia:
		if hacia.length() <= DISTANCIA_HABLAR - 0.5:
			_bot_conversar(delta)
	elif hacia.length() <= DISTANCIA_HABLAR - 0.5 and _espera_hablar_bot <= 0.0:
		_espera_hablar_bot = 1.5
		hablar.rpc_id(1, str(n["id"]))
	return hacia.normalized() if hacia.length() > 2.0 else Vector2.ZERO


# Bot de pruebas "ia": ya junto al NPC, le habla, insiste enseguida (el límite
# debe frenarlo) y luego pide algo "lento" (el Ollama falso de las pruebas no
# contesta, así se prueba el respaldo por tiempo).
var _bot_charla := -1.0


func _bot_conversar(delta: float) -> void:
	if _bot_charla < 0.0:
		_bot_charla = 0.0
		enviar_chat.rpc_id(1, "/decir Hola, ¿quién eres?")
		enviar_chat.rpc_id(1, "/decir ¿Sigues ahí?")
		return
	var antes := _bot_charla
	_bot_charla += delta
	if antes < 5.0 and _bot_charla >= 5.0:
		enviar_chat.rpc_id(1, "/decir Cuéntame algo lento")


func _crear_panel_dialogo() -> void:
	var capa := CanvasLayer.new()
	add_child(capa)
	_panel_dialogo = PanelContainer.new()
	_panel_dialogo.visible = false
	_panel_dialogo.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_panel_dialogo.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_panel_dialogo.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_panel_dialogo.offset_bottom = -24
	_panel_dialogo.custom_minimum_size = Vector2(560, 0)
	capa.add_child(_panel_dialogo)
	var caja := VBoxContainer.new()
	caja.add_theme_constant_override("separation", 6)
	_panel_dialogo.add_child(caja)
	_titulo_dialogo = Label.new()
	_titulo_dialogo.add_theme_font_size_override("font_size", 20)
	_titulo_dialogo.add_theme_color_override("font_color", Color("#ffd98a"))
	caja.add_child(_titulo_dialogo)
	_cuerpo_dialogo = Label.new()
	_cuerpo_dialogo.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	caja.add_child(_cuerpo_dialogo)
	_mision_dialogo = Label.new()
	_mision_dialogo.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_mision_dialogo.add_theme_color_override("font_color", Color("#9fe08a"))
	caja.add_child(_mision_dialogo)
	var pie := Label.new()
	pie.text = "[Enter] responder · [E] cerrar"
	pie.add_theme_color_override("font_color", Color(1, 1, 1, 0.6))
	pie.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	caja.add_child(pie)

	_pista = Label.new()
	_pista.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_pista.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_pista.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_pista.offset_bottom = -40
	_pista.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_pista.add_theme_font_size_override("font_size", 20)
	_pista.add_theme_color_override("font_outline_color", Color.BLACK)
	_pista.add_theme_constant_override("outline_size", 8)
	capa.add_child(_pista)
