extends Node3D
## Escena principal. Arma la interfaz y decide el modo de arranque:
##   --server          servidor dedicado (sin jugador), ideal con --headless
##   --host            servidor + jugador local
##   --join=IP         cliente que se conecta a IP
##   --mundo=NOMBRE    mundo que carga el servidor (por defecto "inicio")
##   --puerto=N        puerto de red (por defecto 7777)
##   --bot             el jugador local camina solo (pruebas)
##   --diagnostico     imprime cada segundo lo que ve esta máquina
## Sin argumentos muestra el menú.
##
## El mundo NO está en el código: el servidor lo lee de mundos/*.seed
## y se lo envía a cada cliente al conectarse.

const Jugador = preload("res://core/jugador.gd")
const Cardinal = preload("res://cardinal/cardinal.gd")
const Mundo = preload("res://core/mundo.gd")
const Enemigo = preload("res://core/enemigo.gd")

var _mundo: Mundo
var _texto_mundo := ""
var _jugadores: Node3D
var _spawner: MultiplayerSpawner
var _enemigos: Node3D
var _spawner_enemigos: MultiplayerSpawner
var _menu: Control
var _campo_ip: LineEdit
var _selector_mundo: OptionButton
var _estado: Label
var _puerto := Red.PUERTO_POR_DEFECTO


func _ready() -> void:
	_mundo = Mundo.new()
	_mundo.name = "Mundo"
	add_child(_mundo)
	_construir_red_de_escena()
	_construir_camara_general()
	multiplayer.connected_to_server.connect(_on_conectado)
	multiplayer.connection_failed.connect(_on_fallo_conexion)
	multiplayer.server_disconnected.connect(_on_servidor_perdido)

	var opciones := _leer_argumentos()
	_puerto = int(opciones.get("puerto", Red.PUERTO_POR_DEFECTO))
	var es_headless := DisplayServer.get_name() == "headless"
	if not es_headless:
		_construir_menu(str(opciones.get("mundo", "inicio")))

	if opciones.has("join"):
		_unirse(str(opciones["join"]))
	elif opciones.has("host"):
		_iniciar_servidor(true, str(opciones.get("mundo", "inicio")))
	elif opciones.has("server") or es_headless:
		_iniciar_servidor(false, str(opciones.get("mundo", "inicio")))

	if opciones.has("diagnostico"):
		var reloj := Timer.new()
		reloj.wait_time = 1.0
		reloj.autostart = true
		reloj.timeout.connect(_imprimir_diagnostico)
		add_child(reloj)


## Convierte "--clave=valor" y "--bandera" en un diccionario.
func _leer_argumentos() -> Dictionary:
	var opciones := {}
	for arg in OS.get_cmdline_user_args():
		if not arg.begins_with("--"):
			continue
		var partes := arg.trim_prefix("--").split("=", true, 1)
		opciones[partes[0]] = partes[1] if partes.size() > 1 else true
	return opciones


# --- Modos -------------------------------------------------------------------

func _iniciar_servidor(anfitrion_juega: bool, nombre_mundo: String) -> void:
	var datos := Mundo.cargar(nombre_mundo)
	if datos.is_empty():
		_poner_estado("No se pudo cargar el mundo '%s'. Revisa la consola." % nombre_mundo)
		return
	if Red.iniciar_servidor(_puerto) != OK:
		_poner_estado("No se pudo crear el servidor (¿puerto ocupado?).")
		return
	_mundo.construir(datos)
	_texto_mundo = JSON.stringify(datos)
	multiplayer.peer_connected.connect(_enviar_mundo)

	var cardinal := Cardinal.new()
	cardinal.configurar(_spawner, _jugadores, _spawner_enemigos, _mundo, anfitrion_juega)
	add_child(cardinal)
	_ocultar_menu()
	if not anfitrion_juega:
		get_window().title = "Semilla — Servidor: %s" % _mundo.nombre()


func _unirse(ip: String) -> void:
	ip = ip.strip_edges()
	if ip.is_empty():
		ip = "127.0.0.1"
	if Red.unirse(ip, _puerto) != OK:
		_poner_estado("No se pudo iniciar la conexión.")
		return
	_poner_estado("Conectando a %s ..." % ip)


func _on_conectado() -> void:
	print("[Cliente] Conectado. Mi id es %d" % multiplayer.get_unique_id())
	_ocultar_menu()


func _on_fallo_conexion() -> void:
	Red.cerrar()
	_poner_estado("No se pudo conectar. ¿Está el servidor encendido?")


func _on_servidor_perdido() -> void:
	print("[Cliente] Se perdió la conexión con el servidor.")
	Red.cerrar()
	get_tree().reload_current_scene()


# --- Envío del mundo ---------------------------------------------------------

## Servidor: cada jugador nuevo recibe el mundo completo como texto.
func _enviar_mundo(id: int) -> void:
	recibir_mundo.rpc_id(id, _texto_mundo)


## Cliente: valida y construye el mundo que mandó el servidor.
@rpc("authority", "call_remote", "reliable")
func recibir_mundo(texto: String) -> void:
	var datos := Mundo.desde_texto(texto)
	if datos.is_empty():
		push_error("[Cliente] El servidor envió un mundo inválido.")
		return
	_mundo.construir(datos)
	get_window().title = "Semilla — %s — Jugador %d" % [_mundo.nombre(), multiplayer.get_unique_id()]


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

	_enemigos = Node3D.new()
	_enemigos.name = "Enemigos"
	add_child(_enemigos)

	_spawner_enemigos = MultiplayerSpawner.new()
	_spawner_enemigos.name = "SpawnerEnemigos"
	_spawner_enemigos.spawn_function = _crear_enemigo
	add_child(_spawner_enemigos)
	_spawner_enemigos.spawn_path = _spawner_enemigos.get_path_to(_enemigos)


## Se ejecuta en el servidor Y en cada cliente con los mismos datos.
func _crear_jugador(datos: Variant) -> Node:
	var jugador := Jugador.new()
	jugador.peer_id = datos["id"]
	jugador.name = str(datos["id"])
	jugador.position = datos["pos"]
	jugador.configurar_estadisticas(datos.get("stats", {}))
	return jugador


func _crear_enemigo(datos: Variant) -> Node:
	var enemigo := Enemigo.new()
	enemigo.name = "Enemigo_%d" % datos["n"]
	enemigo.configurar(datos["tipo"], datos["def"], datos["pos"])
	return enemigo


func _construir_camara_general() -> void:
	# Vista general (antes de entrar al mundo o en el servidor).
	var camara := Camera3D.new()
	camara.position = Vector3(0.0, 14.0, 16.0)
	camara.rotation_degrees.x = -40.0
	add_child(camara)


func _imprimir_diagnostico() -> void:
	var quien := "Servidor" if multiplayer.is_server() else "Cliente %d" % multiplayer.get_unique_id()
	var partes: PackedStringArray = []
	for jugador in _jugadores.get_children():
		partes.append("%s Nv%d HP%d/%d EXP%d" % [jugador.name, jugador.nivel, jugador.vida, jugador.vida_max, jugador.experiencia])
	var vivos := 0
	for enemigo in _enemigos.get_children():
		if enemigo.esta_vivo():
			vivos += 1
	print("[Diag] %s | '%s' | enemigos vivos %d | jugadores: %s" % [
		quien, _mundo.nombre(), vivos, ", ".join(partes)])


# --- Interfaz ----------------------------------------------------------------

func _construir_menu(mundo_inicial: String) -> void:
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
	titulo.text = "Semilla del Mundo"
	caja.add_child(titulo)

	_selector_mundo = OptionButton.new()
	for archivo in DirAccess.get_files_at("res://mundos"):
		if archivo.ends_with(".seed"):
			_selector_mundo.add_item(archivo.trim_suffix(".seed"))
			if archivo.trim_suffix(".seed") == mundo_inicial:
				_selector_mundo.select(_selector_mundo.item_count - 1)
	caja.add_child(_selector_mundo)

	var boton_host := Button.new()
	boton_host.text = "Crear mundo (servidor + jugar)"
	boton_host.pressed.connect(func() -> void:
		_iniciar_servidor(true, _selector_mundo.get_item_text(_selector_mundo.selected)))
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
