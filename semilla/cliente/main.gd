extends Node3D
## Escena principal. Arma el mundo, la interfaz y decide el modo:
##   --server        servidor dedicado (sin jugador), ideal con --headless
##   --host          servidor + jugador local
##   --join=IP       cliente que se conecta a IP
## Sin argumentos muestra el menú.
##
## Ejemplos:
##   godot --path semilla --headless -- --server
##   godot --path semilla -- --join=127.0.0.1

const Jugador = preload("res://core/jugador.gd")
const Cardinal = preload("res://cardinal/cardinal.gd")

var _jugadores: Node3D
var _spawner: MultiplayerSpawner
var _menu: Control
var _campo_ip: LineEdit
var _estado: Label


func _ready() -> void:
	_construir_mundo()
	_construir_red_de_escena()
	multiplayer.connected_to_server.connect(_on_conectado)
	multiplayer.connection_failed.connect(_on_fallo_conexion)
	multiplayer.server_disconnected.connect(_on_servidor_perdido)

	var args := OS.get_cmdline_user_args()
	var es_headless := DisplayServer.get_name() == "headless"
	if not es_headless:
		_construir_menu()

	var ip_destino := ""
	for arg in args:
		if arg.begins_with("--join="):
			ip_destino = arg.trim_prefix("--join=")

	if not ip_destino.is_empty():
		_unirse(ip_destino)
	elif args.has("--host"):
		_iniciar_servidor(true)
	elif args.has("--server") or es_headless:
		_iniciar_servidor(false)

	if args.has("--diagnostico"):
		var reloj := Timer.new()
		reloj.wait_time = 1.0
		reloj.autostart = true
		reloj.timeout.connect(_imprimir_diagnostico)
		add_child(reloj)


func _imprimir_diagnostico() -> void:
	var quien := "Servidor" if multiplayer.is_server() else "Cliente %d" % multiplayer.get_unique_id()
	var partes: PackedStringArray = []
	for jugador in _jugadores.get_children():
		partes.append("%s(%.1f, %.1f)" % [jugador.name, jugador.position.x, jugador.position.z])
	print("[Diag] %s ve %d jugadores: %s" % [quien, _jugadores.get_child_count(), ", ".join(partes)])


# --- Modos -------------------------------------------------------------------

func _iniciar_servidor(anfitrion_juega: bool) -> void:
	if Red.iniciar_servidor() != OK:
		_poner_estado("No se pudo crear el servidor (¿puerto ocupado?).")
		return
	var cardinal := Cardinal.new()
	cardinal.configurar(_spawner, _jugadores, anfitrion_juega)
	add_child(cardinal)
	_ocultar_menu()
	if not anfitrion_juega:
		get_window().title = "Semilla — Servidor (Cardinal)"


func _unirse(ip: String) -> void:
	if ip.strip_edges().is_empty():
		ip = "127.0.0.1"
	if Red.unirse(ip.strip_edges()) != OK:
		_poner_estado("No se pudo iniciar la conexión.")
		return
	_poner_estado("Conectando a %s ..." % ip)


func _on_conectado() -> void:
	print("[Cliente] Conectado. Mi id es %d" % multiplayer.get_unique_id())
	get_window().title = "Semilla — Jugador %d" % multiplayer.get_unique_id()
	_ocultar_menu()


func _on_fallo_conexion() -> void:
	Red.cerrar()
	_poner_estado("No se pudo conectar. ¿Está el servidor encendido?")


func _on_servidor_perdido() -> void:
	print("[Cliente] Se perdió la conexión con el servidor.")
	Red.cerrar()
	get_tree().reload_current_scene()


# --- Replicación de jugadores ------------------------------------------------

func _construir_red_de_escena() -> void:
	_jugadores = Node3D.new()
	_jugadores.name = "Jugadores"
	add_child(_jugadores)

	_spawner = MultiplayerSpawner.new()
	_spawner.name = "Spawner"
	_spawner.spawn_function = _crear_jugador
	add_child(_spawner)
	_spawner.spawn_path = _spawner.get_path_to(_jugadores)


## Se ejecuta en el servidor Y en cada cliente con los mismos datos.
func _crear_jugador(datos: Variant) -> Node:
	var jugador := Jugador.new()
	jugador.peer_id = datos["id"]
	jugador.name = str(datos["id"])
	jugador.position = datos["pos"]
	return jugador


# --- Mundo -------------------------------------------------------------------

func _construir_mundo() -> void:
	var entorno := WorldEnvironment.new()
	var env := Environment.new()
	var cielo := Sky.new()
	cielo.sky_material = ProceduralSkyMaterial.new()
	env.background_mode = Environment.BG_SKY
	env.sky = cielo
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	entorno.environment = env
	add_child(entorno)

	var sol := DirectionalLight3D.new()
	sol.rotation_degrees = Vector3(-50.0, -30.0, 0.0)
	sol.shadow_enabled = true
	add_child(sol)

	_crear_bloque(Vector3(0.0, -0.5, 0.0), Vector3(40.0, 1.0, 40.0), Color(0.35, 0.55, 0.3))
	_crear_bloque(Vector3(5.0, 0.5, -5.0), Vector3(2.0, 1.0, 2.0), Color(0.6, 0.5, 0.4))
	_crear_bloque(Vector3(-6.0, 1.0, -3.0), Vector3(3.0, 2.0, 3.0), Color(0.6, 0.5, 0.4))
	_crear_bloque(Vector3(0.0, 0.25, -10.0), Vector3(8.0, 0.5, 2.0), Color(0.5, 0.5, 0.6))

	# Cámara de vista general (antes de entrar al mundo o en el servidor).
	var camara := Camera3D.new()
	camara.position = Vector3(0.0, 14.0, 16.0)
	camara.rotation_degrees.x = -40.0
	add_child(camara)


func _crear_bloque(centro: Vector3, tamano: Vector3, color: Color) -> void:
	var cuerpo := StaticBody3D.new()
	cuerpo.position = centro
	var colision := CollisionShape3D.new()
	var forma := BoxShape3D.new()
	forma.size = tamano
	colision.shape = forma
	cuerpo.add_child(colision)
	var malla := MeshInstance3D.new()
	var caja := BoxMesh.new()
	caja.size = tamano
	malla.mesh = caja
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	malla.material_override = material
	cuerpo.add_child(malla)
	add_child(cuerpo)


# --- Interfaz ----------------------------------------------------------------

func _construir_menu() -> void:
	var capa := CanvasLayer.new()
	add_child(capa)

	var panel := PanelContainer.new()
	panel.position = Vector2(24, 24)
	capa.add_child(panel)
	_menu = panel

	var caja := VBoxContainer.new()
	caja.add_theme_constant_override("separation", 8)
	panel.add_child(caja)

	var titulo := Label.new()
	titulo.text = "Semilla del Mundo — Hito 1"
	caja.add_child(titulo)

	var boton_host := Button.new()
	boton_host.text = "Crear mundo (servidor + jugar)"
	boton_host.pressed.connect(_iniciar_servidor.bind(true))
	caja.add_child(boton_host)

	_campo_ip = LineEdit.new()
	_campo_ip.placeholder_text = "IP del servidor (127.0.0.1)"
	_campo_ip.custom_minimum_size.x = 260
	caja.add_child(_campo_ip)

	var boton_unirse := Button.new()
	boton_unirse.text = "Unirse a un mundo"
	boton_unirse.pressed.connect(func() -> void: _unirse(_campo_ip.text))
	caja.add_child(boton_unirse)

	_estado = Label.new()
	caja.add_child(_estado)


func _ocultar_menu() -> void:
	if _menu:
		_menu.visible = false


func _poner_estado(texto: String) -> void:
	print("[Menú] " + texto)
	if _estado:
		_estado.text = texto
