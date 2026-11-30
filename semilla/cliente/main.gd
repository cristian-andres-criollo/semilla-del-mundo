extends Node3D
## Escena principal. Arma la interfaz y decide el modo de arranque:
##   --server            servidor dedicado (sin jugador), ideal con --headless
##   --host              servidor + jugador local
##   --join=IP           cliente que se conecta a IP
##   --nombre=NOMBRE     nombre del personaje (3-16 letras, números o _)
##   --contrasena=CLAVE  contraseña del personaje (6-64 caracteres)
##   --nexus-servicio    arranca el servicio del Nexus en red (ver nexus/servicio.gd)
##   --mundo=NOMBRE      mundo que carga el servidor (por defecto "inicio")
##   --puerto=N          puerto de red (por defecto 7777)
##   --ip-publica=IP     dirección que el servidor anuncia en el Nexus (por defecto 127.0.0.1)
##   --bot / --bot=quieto / --bot=portal   jugador automático para pruebas
##   --diagnostico       imprime cada segundo lo que ve esta máquina
##   --editor[=NOMBRE]   abre el editor de mundos (vacío o con ese mundo)
##   --editor-servidor=NOMBRE / --editor-unirse=IP   edición colaborativa (editor/colaboracion.gd)
##   --avatar=RUTA.vrm / --sin-avatar   tu avatar VRM (se recuerda para la próxima vez)
##   --avatares=CARPETA         caché de avatares (por defecto user://avatares)
## Kit del creador (core/kit.gd); hacen su trabajo y salen:
##   --crear-mundo=ID [--plantilla=accion|magia|exploracion] [--nombre-mundo=TEXTO]
##   --revisar-mundo=ID_O_RUTA  informe de errores y avisos
##   --empaquetar=ID_O_RUTA [--destino=RUTA.semilla]   un solo archivo para compartir
##   --instalar=RUTA.semilla [--reemplazar]            revisa e instala un mundo recibido
##   --vr                       avisa si no hay visor (la realidad virtual se activa con
##                              "godot --xr-mode on", ver cliente/vr.gd)
## Seguridad (Fase E, ver red/red.gd y red/certificados.gd):
##   --cert=RUTA --llave=RUTA   certificado del servidor (por defecto se crea solo en user://tls)
##   --cert-servidor=RUTA       cliente: solo confía en ese certificado (si no, en user://tls/confianza.crt)
##   --sin-cifrado              sin TLS (servidor y clientes deben coincidir)
##   --crear-certificado[=BASE] crea BASE.crt y BASE.key (por defecto user://tls/mundo) y sale
## Sin argumentos muestra el menú.
##
## El mundo NO está en el código: el servidor lo lee de mundos/*.seed
## y se lo envía a cada cliente al conectarse.

const Jugador = preload("res://core/jugador.gd")
const Cardinal = preload("res://cardinal/cardinal.gd")
const Mundo = preload("res://core/mundo.gd")
const Enemigo = preload("res://core/enemigo.gd")
const Efectos = preload("res://core/efectos.gd")
const Botin = preload("res://core/botin.gd")
const ServicioNexus = preload("res://nexus/servicio.gd")
const Certificados = preload("res://red/certificados.gd")
const Avatares = preload("res://red/avatares.gd")
const RecursosRed = preload("res://red/recursos_red.gd")
const Recursos = preload("res://core/recursos.gd")
const Kit = preload("res://core/kit.gd")
const VR = preload("res://cliente/vr.gd")
const Reglas = preload("res://core/reglas.gd")
const Protocolo = preload("res://red/protocolo.gd")
const Aparecedor = preload("res://red/aparecedor.gd")
const Directorio = preload("res://cliente/directorio.gd")

var _mundo: Mundo
var _id_mundo := ""
var _texto_mundo := ""
var _cardinal: Node
var _jugadores: Node3D
var _spawner: Aparecedor
var _enemigos: Node3D
var _spawner_enemigos: Aparecedor
var _botines: Node3D
var _spawner_botin: Aparecedor
var _menu: Control
var _campo_nombre: LineEdit
var _campo_contrasena: LineEdit
var _campo_ip: LineEdit
var _selector_mundo: OptionButton
var _estado: Label
var _aviso: Label
var _puerto := Red.PUERTO_POR_DEFECTO
var _directorio: Node
var _campo_directorio: LineEdit
var _lista_mundos: VBoxContainer


## La red de esta escena habla el protocolo propio de la Semilla (red/protocolo.gd).
## Se instala antes de que los hijos se preparen, para que todos lo usen.
func _enter_tree() -> void:
	Red.protocolo = Protocolo.new(self)
	get_tree().set_multiplayer(Red.protocolo, get_path())


func _exit_tree() -> void:
	if Red.protocolo and Red.protocolo.raiz == self:
		Red.protocolo.cerrar()
		Red.protocolo = null


func _ready() -> void:
	_mundo = Mundo.new()
	_mundo.name = "Mundo"
	add_child(_mundo)
	_construir_red_de_escena()
	var avatares := Avatares.new()  # reparto de avatares VRM (mismo nombre en todas las máquinas)
	avatares.name = "Avatares"
	add_child(avatares)
	var recursos := RecursosRed.new()  # contenido propio del mundo (modelos, texturas, sonidos)
	recursos.name = "RecursosMundo"
	add_child(recursos)
	_construir_camara_general()
	_directorio = Directorio.new()
	_directorio.name = "Directorio"
	add_child(_directorio)
	_directorio.listo.connect(_al_recibir_directorio)
	_directorio.fallo.connect(_poner_estado)
	multiplayer.connected_to_server.connect(_on_conectado)
	multiplayer.connection_failed.connect(_on_fallo_conexion)
	multiplayer.server_disconnected.connect(_on_servidor_perdido)

	var opciones := Red.opciones
	_puerto = int(opciones.get("puerto", Red.PUERTO_POR_DEFECTO))
	var es_headless := DisplayServer.get_name() == "headless"
	if es_headless:
		# Sin pantalla no hay vsync: sin este límite un servidor gastaría
		# un núcleo entero dando miles de vueltas por segundo.
		Engine.max_fps = 60
	# Realidad virtual: con "--xr-mode on" (opción de Godot) y un visor conectado.
	if not es_headless and VR.activar(get_viewport()):
		Red.vr_activo = true
	elif opciones.has("vr") and not Red.arranque_hecho:
		print("[VR] No hay visor de realidad virtual: se juega en la pantalla. Arranca con \"godot --path . --xr-mode on -- ...\" y el visor conectado (SteamVR, Quest Link...).")
	for orden in ["crear-mundo", "revisar-mundo", "empaquetar", "instalar"]:
		if opciones.get(orden) is String:
			get_tree().quit(_kit(orden, opciones[orden], opciones))
			return
	if opciones.has("crear-certificado"):
		_crear_certificado(opciones["crear-certificado"])
		return
	if opciones.has("nexus-servicio"):
		var servicio := ServicioNexus.new()
		add_child(servicio)
		if servicio.iniciar(int(opciones.get("puerto-nexus", ServicioNexus.PUERTO_POR_DEFECTO)), Red.nexus_clave, opciones) != OK:
			get_tree().quit(1)
		return
	if not es_headless:
		_construir_menu(str(opciones.get("mundo", "inicio")))
		_construir_aviso()
		if Red.ultimo_aviso != "":
			_poner_estado(Red.ultimo_aviso)
			Red.ultimo_aviso = ""

	if opciones.has("diagnostico"):
		var reloj := Timer.new()
		reloj.wait_time = 1.0
		reloj.autostart = true
		reloj.timeout.connect(_imprimir_diagnostico)
		add_child(reloj)

	# Viaje entre mundos: la escena se recargó y hay que conectarse al nuevo servidor.
	if not Red.viaje_pendiente.is_empty():
		var viaje: Dictionary = Red.viaje_pendiente
		Red.viaje_pendiente = {}
		Red.pase_viaje = str(viaje.get("pase", ""))
		Red.cert_viaje = str(viaje.get("cert", ""))
		_puerto = int(viaje["puerto"])
		_unirse(str(viaje["ip"]))
		_poner_estado("Viajando a %s ..." % viaje["nombre"])
		return

	# Probar un mundo desde el editor: anfitrión de ese mundo.
	if Red.mundo_en_prueba != "":
		_iniciar_servidor(true, Red.mundo_en_prueba)
		mostrar_mensaje.call_deferred("Probando '%s'. Pulsa F5 para volver al editor." % Red.mundo_en_prueba)
		return

	# El modo de arranque por argumentos se aplica solo la primera vez.
	if Red.arranque_hecho:
		return
	Red.arranque_hecho = true
	if opciones.has("editor") or opciones.has("editor-servidor") or opciones.has("editor-unirse"):
		_abrir_editor(opciones["editor"] if opciones.get("editor") is String else "")
	elif opciones.get("publicar") is String:
		_publicar(opciones["publicar"])
	elif opciones.get("explorar") is String:
		# --explorar=https://IP:7800 [--explorar-entrar=mundo@semilla] [--directorio-cert=nexus.crt]
		_directorio.pedir(opciones["explorar"], str(opciones.get("directorio-cert", "")) if opciones.get("directorio-cert") is String else "")
	elif opciones.has("join"):
		_unirse(str(opciones["join"]))
	elif opciones.has("host"):
		_iniciar_servidor(true, str(opciones.get("mundo", "inicio")))
	elif opciones.has("server") or es_headless:
		_iniciar_servidor(false, str(opciones.get("mundo", "inicio")))


# --- Modos -------------------------------------------------------------------

func _iniciar_servidor(anfitrion_juega: bool, nombre_mundo: String) -> void:
	if _campo_nombre and _campo_nombre.text.strip_edges() != "":
		Red.nombre_jugador = _campo_nombre.text.strip_edges()
	var datos := Mundo.cargar(nombre_mundo)
	if datos.is_empty():
		_poner_estado("No se pudo cargar el mundo '%s'. Revisa la consola." % nombre_mundo)
		return
	# Contenido propio: los archivos de la carpeta del mundo, leídos y revisados.
	var leidos := Recursos.leer_del_mundo(Mundo.ruta_de(nombre_mundo), datos)
	if not leidos["ok"]:
		push_error("[Recursos] " + str(leidos["motivo"]))
		_poner_estado("El mundo '%s' tiene un problema con sus recursos: %s" % [nombre_mundo, leidos["motivo"]])
		return
	if Red.iniciar_servidor(_puerto) != OK:
		_poner_estado("No se pudo crear el servidor (¿puerto %d ocupado?)." % _puerto)
		return
	_id_mundo = nombre_mundo.get_file().trim_suffix(".seed")
	_mundo.construir(datos)
	# Los clientes reciben el mundo con la lista de recursos (nombre, tipo y huella).
	var para_enviar := datos.duplicate()
	para_enviar["_recursos"] = $RecursosMundo.preparar_servidor(_mundo, leidos["recursos"])
	_texto_mundo = JSON.stringify(para_enviar)
	multiplayer.peer_connected.connect(_enviar_mundo)

	_cardinal = Cardinal.new()
	_cardinal.configurar(self, _spawner, _jugadores, _spawner_enemigos, _mundo, _id_mundo, anfitrion_juega)
	_cardinal.configurar_botines(_spawner_botin, _botines)
	add_child(_cardinal)
	if anfitrion_juega:
		$Avatares.ofrecer_mio(Red.avatar)
	_ocultar_menu()
	if not anfitrion_juega:
		get_window().title = "Semilla — Servidor: %s" % _mundo.nombre()


func _unirse(ip: String) -> void:
	if _campo_nombre and _campo_nombre.text.strip_edges() != "":
		Red.nombre_jugador = _campo_nombre.text.strip_edges()
	if _campo_contrasena and _campo_contrasena.text != "":
		Red.contrasena = _campo_contrasena.text
	ip = ip.strip_edges()
	if ip.is_empty():
		ip = "127.0.0.1"
	var err := Red.unirse(ip, _puerto)
	if err == ERR_FILE_CANT_OPEN:
		_poner_estado("Falta el certificado del servidor: pídele el archivo .crt al dueño y cópialo a %s (o usa --cert-servidor=ARCHIVO)." % [
			ProjectSettings.globalize_path(Certificados.CONFIANZA)])
		return
	if err != OK:
		_poner_estado("No se pudo iniciar la conexión.")
		return
	_poner_estado("Conectando a %s:%d ..." % [ip, _puerto])


## Órdenes del kit del creador por consola. Devuelve el código de salida (0 = bien).
func _kit(orden: String, valor: String, opciones: Dictionary) -> int:
	match orden:
		"crear-mundo":
			var plantilla := str(opciones.get("plantilla", "accion"))
			var r := Kit.crear_desde_plantilla(valor, plantilla, str(opciones.get("nombre-mundo", "")))
			if not r["ok"]:
				print("[Kit] " + str(r["motivo"]))
				return 1
			print("[Kit] Mundo '%s' creado desde la plantilla '%s': %s" % [valor, plantilla, ProjectSettings.globalize_path(r["ruta"])])
			print("[Kit] Ábrelo con: godot --path . -- --editor=%s   (o edítalo como texto)" % valor)
		"revisar-mundo":
			var r := Kit.revisar(valor)
			if r["resumen"] != "":
				print("[Kit] " + r["resumen"])
			for e in r["errores"]:
				print("[Kit] ERROR: " + e)
			for a in r["avisos"]:
				print("[Kit] Aviso: " + a)
			print("[Kit] %s" % ("Listo para jugar y compartir." if r["ok"] else "Hay que corregir los errores."))
			return 0 if r["ok"] else 1
		"empaquetar":
			var r := Kit.empaquetar(valor, str(opciones.get("destino", "")))
			if not r["ok"]:
				print("[Kit] " + str(r["motivo"]))
				return 1
			print("[Kit] Paquete listo para compartir: %s (%.1f KB)" % [ProjectSettings.globalize_path(r["ruta"]),
				FileAccess.get_size(r["ruta"]) / 1024.0])
		"instalar":
			var r := Kit.instalar(valor, opciones.has("reemplazar"))
			if not r["ok"]:
				print("[Kit] No se instaló: " + str(r["motivo"]))
				return 1
			print("[Kit] Mundo '%s' (%s) instalado. Juégalo con: --host --mundo=%s" % [r["nombre"], r["id"], r["id"]])
	return 0


## --crear-certificado[=BASE]: crea BASE.crt (público) y BASE.key (secreta) para
## usar el mismo certificado en varios servidores. No sobrescribe nada.
func _crear_certificado(base: Variant) -> void:
	var ruta := str(base) if base is String else Certificados.BASE_MUNDO
	var err := Certificados.crear_par(ruta + ".crt", ruta + ".key")
	if err == ERR_ALREADY_EXISTS:
		print("[TLS] Ya existe %s.crt / .key: no se cambió nada." % ProjectSettings.globalize_path(ruta))
	elif err == OK:
		print("[TLS] Certificado creado: %s.crt (público: se puede compartir) y %s.key (secreta: solo en los servidores)." % [
			ProjectSettings.globalize_path(ruta), ProjectSettings.globalize_path(ruta)])
	if err == OK or err == ERR_ALREADY_EXISTS:
		print("[TLS] Huella SHA-256: %s" % Certificados.huella(ruta + ".crt"))
	get_tree().quit(0 if err == OK or err == ERR_ALREADY_EXISTS else 1)


func _abrir_editor(nombre_mundo: String) -> void:
	Red.editar_mundo = nombre_mundo
	get_tree().change_scene_to_file.call_deferred("res://editor/editor.tscn")


func _unhandled_input(event: InputEvent) -> void:
	# F5 durante una prueba desde el editor: volver al editor.
	if Red.mundo_en_prueba != "" and event is InputEventKey and event.pressed \
			and event.physical_keycode == KEY_F5:
		Red.mundo_en_prueba = ""
		Red.cerrar()
		get_tree().change_scene_to_file("res://editor/editor.tscn")


func _on_conectado() -> void:
	print("[Cliente] Conectado como '%s' (id %d)." % [Red.nombre_jugador, multiplayer.get_unique_id()])
	presentarse.rpc_id(1, Red.nombre_jugador, Red.contrasena, Red.pase_viaje)
	Red.pase_viaje = ""  # se usa una sola vez
	$Avatares.ofrecer_mio(Red.avatar)
	_ocultar_menu()


func _on_fallo_conexion() -> void:
	Red.cerrar()
	var texto := "No se pudo conectar. ¿Está el servidor encendido?"
	if Red.cifrado:
		texto += " ¿Tienes su certificado? (Y los dos con o sin --sin-cifrado.)"
	_poner_estado(texto)


func _on_servidor_perdido() -> void:
	print("[Cliente] Se perdió la conexión con el servidor.")
	Red.cerrar()
	get_tree().reload_current_scene()


# --- Mensajes entre cliente y servidor ---------------------------------------

## Cliente → servidor: "soy este personaje" (con su contraseña, o el pase de un viaje).
## El servidor de referencia (Godot) no usa el pase: lo usan los servidores de Rust.
@rpc("any_peer", "call_remote", "reliable")
func presentarse(nombre: String, contrasena: String, _pase := "") -> void:
	if multiplayer.is_server() and _cardinal:
		_cardinal.presentar_jugador(multiplayer.get_remote_sender_id(), nombre.left(32), contrasena.left(128))


## Servidor → cliente: aviso en pantalla.
@rpc("authority", "call_local", "reliable")
func mostrar_mensaje(texto: String) -> void:
	print("[Aviso] " + texto)
	Red.ultimo_aviso = texto
	if _aviso == null:
		return
	_aviso.text = texto
	_aviso.modulate.a = 1.0
	var tween := _aviso.create_tween()
	tween.tween_interval(4.0)
	tween.tween_property(_aviso, "modulate:a", 0.0, 1.0)


## Servidor → todos: efecto de enemigo derrotado. Va en la escena principal
## (no en el enemigo) porque el enemigo desaparece en ese mismo instante.
@rpc("authority", "call_local", "unreliable")
func mostrar_estallido(posicion: Vector3, color: Color) -> void:
	Efectos.estallido(self, posicion, color)


## Servidor → cliente: "ve a este otro servidor" (portal entre mundos).
## Con `pase` entra en el destino sin la contraseña; con `cert`, confía en ese
## certificado (un mundo de otra Semilla).
@rpc("authority", "call_remote", "reliable")
func viajar(ip: String, puerto: int, nombre_destino: String, pase := "", cert := "") -> void:
	print("[Cliente] Viajando a '%s' (%s:%d)%s..." % [nombre_destino, ip, puerto,
		" con certificado de otra Semilla" if cert.contains("BEGIN CERTIFICATE") else ""])
	Red.viaje_pendiente = {"ip": ip, "puerto": puerto, "nombre": nombre_destino, "pase": pase, "cert": cert}
	_cambiar_de_servidor.call_deferred()


func _cambiar_de_servidor() -> void:
	Red.cerrar()
	get_tree().reload_current_scene()


# --- Envío del mundo ---------------------------------------------------------

## Servidor: cada jugador nuevo recibe el mundo completo como texto.
func _enviar_mundo(id: int) -> void:
	recibir_mundo.rpc_id(id, _texto_mundo)
	if _cardinal:
		_cardinal.enviar_estado_bloques(id)  # puertas abiertas, bloques movidos...


## Servidor → jugador: un evento del mundo hace sonar uno de sus sonidos.
@rpc("authority", "call_local", "reliable")
func reproducir_sonido(nombre_recurso: String) -> void:
	_mundo.reproducir_sonido(nombre_recurso)


## Servidor → todos: un evento del mundo mostró, ocultó o movió un bloque con "id".
@rpc("authority", "call_local", "reliable")
func cambiar_bloque(id: String, visible: bool, posicion: Vector3, duracion: float) -> void:
	_mundo.aplicar_estado_bloque(id, visible, posicion, duracion)


## Cliente: valida y construye el mundo que mandó el servidor.
@rpc("authority", "call_remote", "reliable")
func recibir_mundo(texto: String) -> void:
	var datos := Mundo.desde_texto(texto)
	if datos.is_empty():
		push_error("[Cliente] El servidor envió un mundo inválido.")
		return
	_mundo.construir(datos)
	$RecursosMundo.preparar_cliente(_mundo, datos.get("_recursos", {}))
	get_window().title = "Semilla — %s — %s" % [_mundo.nombre(), Red.nombre_jugador]


# --- Replicación de jugadores y enemigos -------------------------------------

func _construir_red_de_escena() -> void:
	_jugadores = Node3D.new()
	_jugadores.name = "Jugadores"
	add_child(_jugadores)

	_spawner = Aparecedor.new()
	_spawner.name = "Spawner"
	_spawner.clase = "jugador"
	_spawner.spawn_function = _crear_jugador
	add_child(_spawner)
	_spawner.spawn_path = _spawner.get_path_to(_jugadores)

	_enemigos = Node3D.new()
	_enemigos.name = "Enemigos"
	add_child(_enemigos)

	_spawner_enemigos = Aparecedor.new()
	_spawner_enemigos.name = "SpawnerEnemigos"
	_spawner_enemigos.clase = "enemigo"
	_spawner_enemigos.spawn_function = _crear_enemigo
	add_child(_spawner_enemigos)
	_spawner_enemigos.spawn_path = _spawner_enemigos.get_path_to(_enemigos)

	_botines = Node3D.new()
	_botines.name = "Botines"
	add_child(_botines)

	_spawner_botin = Aparecedor.new()
	_spawner_botin.name = "SpawnerBotin"
	_spawner_botin.clase = "botin"
	_spawner_botin.spawn_function = _crear_botin
	add_child(_spawner_botin)
	_spawner_botin.spawn_path = _spawner_botin.get_path_to(_botines)


## Se ejecuta en el servidor Y en cada cliente con los mismos datos.
func _crear_jugador(datos: Variant) -> Node:
	var jugador := Jugador.new()
	jugador.reglas = Reglas.compartidas(datos.get("reglas", {}))  # las de ESTE mundo, iguales en todas las máquinas
	jugador.configurar(datos)
	return jugador


func _crear_enemigo(datos: Variant) -> Node:
	var enemigo := Enemigo.new()
	enemigo.name = "Enemigo_%d" % datos["n"]
	enemigo.reglas = Reglas.compartidas(datos.get("reglas", {}))
	enemigo.configurar(datos["tipo"], datos["def"], datos["pos"])
	return enemigo


func _crear_botin(datos: Variant) -> Node:
	var botin := Botin.new()
	botin.name = "Botin_%d" % datos["n"]
	botin.configurar(datos["objeto"], datos["def"], datos["pos"])
	return botin


func _construir_camara_general() -> void:
	# Vista general (antes de entrar al mundo o en el servidor).
	var camara := Camera3D.new()
	camara.position = Vector3(0.0, 14.0, 16.0)
	camara.rotation_degrees.x = -40.0
	add_child(camara)


func _imprimir_diagnostico() -> void:
	if multiplayer.multiplayer_peer == null:
		return  # sin conexión (por ejemplo, tras ser rechazado)
	var quien := "Servidor" if multiplayer.is_server() else "Cliente %s" % Red.nombre_jugador
	var partes: PackedStringArray = []
	for jugador in _jugadores.get_children():
		partes.append("%s Nv%d HP%d/%d ATK%d DEF%d EXP%d INV%s EQ%s ST%s REC%s" % [jugador.nombre, jugador.nivel,
			jugador.vida, jugador.vida_max, int(jugador.stats.get("ataque", 0)), int(jugador.stats.get("defensa", 0)),
			jugador.experiencia, JSON.stringify(jugador.inventario), JSON.stringify(jugador.equipo),
			JSON.stringify(jugador.stats), JSON.stringify(jugador.recursos)])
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

	_campo_nombre = LineEdit.new()
	_campo_nombre.placeholder_text = "Tu nombre (3-16 letras, números o _)"
	_campo_nombre.text = Red.nombre_jugador
	_campo_nombre.custom_minimum_size.x = 280
	caja.add_child(_campo_nombre)

	_campo_contrasena = LineEdit.new()
	_campo_contrasena.placeholder_text = "Contraseña (6 o más caracteres)"
	_campo_contrasena.secret = true
	_campo_contrasena.text = Red.contrasena
	caja.add_child(_campo_contrasena)

	# Avatar VRM: se elige un archivo y se recuerda para la próxima vez.
	var fila_avatar := HBoxContainer.new()
	caja.add_child(fila_avatar)
	var boton_avatar := Button.new()
	boton_avatar.text = "Elegir avatar (.vrm)"
	fila_avatar.add_child(boton_avatar)
	var boton_quitar := Button.new()
	boton_quitar.text = "Quitar"
	fila_avatar.add_child(boton_quitar)
	var etiqueta_avatar := Label.new()
	etiqueta_avatar.text = "Avatar: " + ("elegido" if Red.avatar != "" else "ninguno (cápsula)")
	caja.add_child(etiqueta_avatar)
	var dialogo := FileDialog.new()
	dialogo.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	dialogo.access = FileDialog.ACCESS_FILESYSTEM
	dialogo.filters = PackedStringArray(["*.vrm ; Avatar VRM"])
	dialogo.title = "Elige tu avatar VRM"
	dialogo.use_native_dialog = true
	capa.add_child(dialogo)
	boton_avatar.pressed.connect(func() -> void: dialogo.popup_centered_ratio(0.7))
	dialogo.file_selected.connect(func(ruta: String) -> void:
		var r := Avatares.elegir(ruta)
		if r["ok"]:
			Red.avatar = r["huella"]
			etiqueta_avatar.text = "Avatar: %s" % (r["titulo"] if r["titulo"] != "" else ruta.get_file())
		else:
			_poner_estado(str(r["motivo"])))
	boton_quitar.pressed.connect(func() -> void:
		Avatares.quitar()
		Red.avatar = ""
		etiqueta_avatar.text = "Avatar: ninguno (cápsula)")

	# Instalar un mundo que te compartieron (.semilla): se revisa antes de instalarlo.
	var boton_instalar := Button.new()
	boton_instalar.text = "Instalar mundo (.semilla)"
	caja.add_child(boton_instalar)
	var dialogo_paquete := FileDialog.new()
	dialogo_paquete.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	dialogo_paquete.access = FileDialog.ACCESS_FILESYSTEM
	dialogo_paquete.filters = PackedStringArray(["*.semilla ; Mundo de la Semilla"])
	dialogo_paquete.title = "Elige el mundo que te compartieron"
	dialogo_paquete.use_native_dialog = true
	capa.add_child(dialogo_paquete)
	boton_instalar.pressed.connect(func() -> void: dialogo_paquete.popup_centered_ratio(0.7))
	dialogo_paquete.file_selected.connect(func(ruta: String) -> void:
		var r := Kit.instalar(ruta)
		if r["ok"]:
			_poner_estado("Mundo '%s' instalado." % r["nombre"])
			if not r["id"] in Mundo.listar():
				return
			_selector_mundo.clear()
			for nombre_mundo in Mundo.listar():
				_selector_mundo.add_item(nombre_mundo)
				if nombre_mundo == r["id"]:
					_selector_mundo.select(_selector_mundo.item_count - 1)
		else:
			_poner_estado("No se instaló: " + str(r["motivo"])))

	_selector_mundo = OptionButton.new()
	for nombre_mundo in Mundo.listar():
		_selector_mundo.add_item(nombre_mundo)
		if nombre_mundo == mundo_inicial:
			_selector_mundo.select(_selector_mundo.item_count - 1)
	caja.add_child(_selector_mundo)

	var boton_editor := Button.new()
	boton_editor.text = "Editor de mundos (editar el elegido)"
	boton_editor.pressed.connect(func() -> void:
		_abrir_editor(_selector_mundo.get_item_text(_selector_mundo.selected)))
	caja.add_child(boton_editor)

	var boton_publicar := Button.new()
	boton_publicar.text = "Publicar mi mundo (el elegido)"
	boton_publicar.tooltip_text = "Arranca el servidor del mundo (Cardinal autónomo) y entras a jugar; tus amigos se unen con tu IP."
	boton_publicar.pressed.connect(func() -> void:
		_publicar(_selector_mundo.get_item_text(_selector_mundo.selected)))
	caja.add_child(boton_publicar)

	var boton_host := Button.new()
	boton_host.text = "Crear mundo (servidor + jugar)"
	boton_host.pressed.connect(func() -> void:
		_iniciar_servidor(true, _selector_mundo.get_item_text(_selector_mundo.selected)))
	caja.add_child(boton_host)

	_campo_ip = LineEdit.new()
	_campo_ip.placeholder_text = "IP del servidor (127.0.0.1)"
	caja.add_child(_campo_ip)

	var boton_unirse := Button.new()
	boton_unirse.text = "Unirse a un mundo"
	boton_unirse.pressed.connect(func() -> void: _unirse(_campo_ip.text))
	caja.add_child(boton_unirse)

	# Explorar mundos: el directorio público de una Semilla (y de sus Semillas amigas).
	_campo_directorio = LineEdit.new()
	_campo_directorio.placeholder_text = "Directorio: https://IP:7800 (el Nexus de una Semilla)"
	_campo_directorio.text = Directorio.recordado()
	caja.add_child(_campo_directorio)
	var boton_explorar := Button.new()
	boton_explorar.text = "Explorar mundos"
	boton_explorar.pressed.connect(func() -> void:
		_poner_estado("Buscando mundos...")
		_directorio.pedir(_campo_directorio.text))
	caja.add_child(boton_explorar)
	var desplazar := ScrollContainer.new()
	desplazar.custom_minimum_size = Vector2(280, 0)
	desplazar.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	caja.add_child(desplazar)
	_lista_mundos = VBoxContainer.new()
	_lista_mundos.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	desplazar.add_child(_lista_mundos)

	_estado = Label.new()
	_estado.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_estado.custom_minimum_size.x = 280
	caja.add_child(_estado)


## «Publicar mi mundo»: arranca el servidor de Rust que viene con el juego y entra.
func _publicar(nombre_mundo: String) -> void:
	if _campo_nombre and _campo_nombre.text.strip_edges() != "":
		Red.nombre_jugador = _campo_nombre.text.strip_edges()
	if _campo_contrasena and _campo_contrasena.text != "":
		Red.contrasena = _campo_contrasena.text
	var publicador: Node = Red.publicador
	if not publicador.estado.is_connected(_poner_estado):
		publicador.estado.connect(_poner_estado)
	var error: String = publicador.publicar(nombre_mundo, _puerto, Red.opciones)
	if error != "":
		_poner_estado(error)
		return
	publicador.listo.connect(_al_publicar, CONNECT_ONE_SHOT)


func _al_publicar(info: Dictionary) -> void:
	Red.cert_servidor = info["cert"]
	_puerto = int(info["puerto"])
	_unirse("127.0.0.1")
	var texto := "Tu mundo está publicado. Tus amigos se unen a %s:%d con el certificado mundo.crt (se abre su carpeta)." % [info["ip"], info["puerto"]]
	_poner_estado(texto)
	if DisplayServer.get_name() != "headless":
		OS.shell_open(info["carpeta"])
	await get_tree().create_timer(5.0).timeout
	if is_instance_valid(self):
		mostrar_mensaje(texto)


## Llegó el directorio: un botón por mundo (o, con --explorar-entrar, entra en ese).
func _al_recibir_directorio(mundos: Array) -> void:
	var elegido := str(Red.opciones.get("explorar-entrar", "")) if Red.opciones.get("explorar-entrar") is String else ""
	if elegido != "":
		for m in mundos:
			if m["destino"] == elegido:
				_entrar_desde_directorio(m)
				return
		_poner_estado("El mundo '%s' no está en el directorio." % elegido)
		return
	if _lista_mundos == null:
		return
	for hijo in _lista_mundos.get_children():
		hijo.queue_free()
	if mundos.is_empty():
		_poner_estado("No hay mundos en línea en esa Semilla ni en sus amigas.")
		return
	_lista_mundos.get_parent().custom_minimum_size.y = mini(220, 36 * mundos.size())
	for m in mundos:
		var boton := Button.new()
		boton.text = "%s — %s (%d %s)" % [m["nombre"], m["nombre_semilla"], m["jugadores"], "jugador" if m["jugadores"] == 1 else "jugadores"]
		boton.tooltip_text = "%s · %s:%d" % [m["destino"], m["ip"], m["puerto"]]
		boton.alignment = HORIZONTAL_ALIGNMENT_LEFT
		boton.clip_text = true
		boton.pressed.connect(_entrar_desde_directorio.bind(m))
		_lista_mundos.add_child(boton)
	_poner_estado("%d mundos en línea. Elige uno para entrar (con tu nombre y contraseña de esa Semilla)." % mundos.size())


## Entra en un mundo del directorio, confiando en el certificado que dio su Nexus.
func _entrar_desde_directorio(m: Dictionary) -> void:
	print("[Directorio] Entrando en '%s' (%s)." % [m["nombre"], m["destino"]])
	Red.cert_viaje = m["cert"]
	_puerto = int(m["puerto"])
	_unirse(m["ip"])


func _construir_aviso() -> void:
	var capa := CanvasLayer.new()
	capa.layer = 2
	add_child(capa)
	_aviso = Label.new()
	_aviso.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_aviso.position.y = 200  # debajo del HUD y del panel de inventario
	_aviso.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_aviso.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_aviso.add_theme_font_size_override("font_size", 22)
	_aviso.add_theme_color_override("font_outline_color", Color.BLACK)
	_aviso.add_theme_constant_override("outline_size", 8)
	capa.add_child(_aviso)


func _ocultar_menu() -> void:
	if _menu:
		_menu.visible = false


func _poner_estado(texto: String) -> void:
	print("[Menú] " + texto)
	if _estado:
		_estado.text = texto
