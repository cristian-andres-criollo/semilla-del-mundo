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
const Sonidos = preload("res://core/sonidos.gd")
const Efectos = preload("res://core/efectos.gd")
const Aspecto = preload("res://core/aspecto.gd")
const Botin = preload("res://core/botin.gd")
const Entidad = preload("res://core/entidad.gd")
const ServicioNexus = preload("res://nexus/servicio.gd")
const Certificados = preload("res://red/certificados.gd")
const Avatares = preload("res://red/avatares.gd")
const Entrada = preload("res://cliente/sentidos/entrada.gd")
const Fuentes = preload("res://cliente/sentidos/fuentes.gd")
const Sentidos = preload("res://cliente/sentidos/sentidos.gd")
const Puente = preload("res://cliente/sentidos/puente.gd")
const RecursosRed = preload("res://red/recursos_red.gd")
const Recursos = preload("res://core/recursos.gd")
const Kit = preload("res://core/kit.gd")
const VR = preload("res://cliente/vr.gd")
const Reglas = preload("res://core/reglas.gd")
const Protocolo = preload("res://red/protocolo.gd")
const Aparecedor = preload("res://red/aparecedor.gd")
const Directorio = preload("res://cliente/directorio.gd")
const Inicio = preload("res://cliente/inicio.gd")
const Ayuda = preload("res://cliente/ayuda.gd")
const HudPartida = preload("res://cliente/hud_partida.gd")
const VoxelesVista = preload("res://cliente/voxeles_vista.gd")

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
var _entidades: Node3D
var _spawner_entidades: Aparecedor
var _menu: Control
var _inicio: Inicio
var _comprobando_cambio := false
var _estado: Label
var _aviso: Label
var _hud_partida: HudPartida
var _partida_pendiente := {}   # el último «partida», si llegó antes que el mundo
var _vista_voxeles: VoxelesVista
var _voxeles_pendientes := []  # cambios de cubos que llegaron antes que el mundo
var _puerto := Red.PUERTO_POR_DEFECTO
var _directorio: Node


## La red de esta escena habla el protocolo propio de la Semilla (red/protocolo.gd).
## Se instala antes de que los hijos se preparen, para que todos lo usen.
func _enter_tree() -> void:
	Red.protocolo = Protocolo.new(self)
	get_tree().set_multiplayer(Red.protocolo, get_path())


func _exit_tree() -> void:
	if Red.protocolo and Red.protocolo.raiz == self:
		Red.protocolo.cerrar()
		Red.protocolo = null


## Con la ventana en segundo plano (otra aplicación delante) el juego baja a pocos cuadros por
## segundo: no se ve, así que no tiene sentido gastar CPU ni gráfica en dibujarlo.
func _notification(que: int) -> void:
	if DisplayServer.get_name() == "headless" or Red.vr_activo:
		return
	if que == NOTIFICATION_APPLICATION_FOCUS_OUT:
		var sirve := multiplayer.has_multiplayer_peer() and multiplayer.is_server() and not multiplayer.get_peers().is_empty()
		Engine.max_fps = Aspecto.FPS_SEGUNDO_PLANO_SERVIDOR if sirve else Aspecto.FPS_SEGUNDO_PLANO
	elif que == NOTIFICATION_APPLICATION_FOCUS_IN:
		Engine.max_fps = Aspecto.limite_fps()


## Las capas de entrada y sentidos (S30, especificacion/sentidos.md): el mando siempre; el puente para
## dispositivos externos con --puente[=PUERTO].
func _crear_entrada_y_sentidos() -> void:
	var entrada := Entrada.new()
	entrada.name = "Entrada"
	add_child(entrada)
	var sentidos := Sentidos.new()
	sentidos.name = "Sentidos"
	add_child(sentidos)
	var mando := Fuentes.Mando.new()
	mando.entrada = entrada
	entrada.enchufar("mando", mando)
	sentidos.enchufar("mando", Sentidos.VibracionMando.new())
	if Red.opciones.has("puente"):
		var puente := Puente.new()
		puente.name = "Puente"
		puente.entrada = entrada
		add_child(puente)
		var p := int(Red.opciones["puente"]) if str(Red.opciones["puente"]).is_valid_int() else Puente.PUERTO_POR_DEFECTO
		var error := puente.abrir(p)
		if error != "":
			push_warning("[Puente] " + error)
		else:
			entrada.enchufar("puente", puente)
			sentidos.enchufar("puente", puente)


func _ready() -> void:
	_mundo = Mundo.new()
	_mundo.name = "Mundo"
	add_child(_mundo)
	_construir_red_de_escena()
	_crear_entrada_y_sentidos()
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
	Red.confirmar_certificado.connect(_al_confirmar_certificado)
	multiplayer.server_disconnected.connect(_on_servidor_perdido)

	var opciones := Red.opciones
	_puerto = int(opciones.get("puerto", Red.PUERTO_POR_DEFECTO))
	var es_headless := DisplayServer.get_name() == "headless"
	if es_headless:
		# Sin pantalla no hay vsync: sin este límite un servidor gastaría
		# un núcleo entero dando miles de vueltas por segundo.
		Engine.max_fps = 60
	else:
		Aspecto.aplicar_ventana(get_viewport())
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
	if anfitrion_juega:
		_preparar_vista_voxeles.call_deferred()
	# Los clientes reciben el mundo con la lista de recursos (nombre, tipo y huella).
	var para_enviar := datos.duplicate()
	# El código avanzado (recursos «wasm») es solo del servidor: no se reparte a los jugadores.
	var repartir := {}
	var bytes_wasm := {}
	for nombre in leidos["recursos"]:
		var r: Dictionary = leidos["recursos"][nombre]
		if r["tipo"] == "wasm":
			bytes_wasm[nombre] = r["bytes"]
		else:
			repartir[nombre] = r
	para_enviar["_recursos"] = $RecursosMundo.preparar_servidor(_mundo, repartir)
	_texto_mundo = JSON.stringify(para_enviar)
	multiplayer.peer_connected.connect(_enviar_mundo)

	_cardinal = Cardinal.new()
	_cardinal.bytes_wasm = bytes_wasm
	_cardinal.configurar(self, _spawner, _jugadores, _spawner_enemigos, _mundo, _id_mundo, anfitrion_juega)
	_cardinal.configurar_botines(_spawner_botin, _botines)
	_cardinal.configurar_entidades(_spawner_entidades, _entidades)
	add_child(_cardinal)
	if anfitrion_juega:
		$Avatares.ofrecer_mio(Red.avatar)
	_ocultar_menu()
	if not anfitrion_juega:
		get_window().title = "Semilla — Servidor: %s" % _mundo.nombre()


func _unirse(ip: String) -> void:
	ip = ip.strip_edges()
	if ip.is_empty():
		ip = "127.0.0.1"
	var err := Red.unirse(ip, _puerto)
	if err == OK and Red.protocolo.sondeo:
		_poner_estado("Conociendo el mundo %s:%d ..." % [ip, _puerto])
		return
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
		Red.prueba_aparecer = null
		Red.cerrar()
		get_tree().change_scene_to_file("res://editor/editor.tscn")


func _on_conectado() -> void:
	print("[Cliente] Conectado como '%s' (id %d)." % [Red.nombre_jugador, multiplayer.get_unique_id()])
	presentarse.rpc_id(1, Red.nombre_jugador, Red.contrasena, Red.pase_viaje, Red.cuenta_pedido)
	Red.cuenta_pedido = ""   # cambiar la contraseña o recuperarla: se pide una sola vez
	Red.pase_viaje = ""  # se usa una sola vez
	$Avatares.ofrecer_mio(Red.avatar)
	_ocultar_menu()


func _on_fallo_conexion() -> void:
	Red.cerrar()
	var destino: Dictionary = Red.ultimo_destino
	# Un mundo conocido que no deja entrar: ¿cambió su certificado?
	if Red.cifrado and destino.get("conocido", false) and not _comprobando_cambio:
		_comprobando_cambio = true
		if Red.sondear(destino["ip"], destino["puerto"], true) == OK:
			return
	_comprobando_cambio = false
	_poner_estado("No se pudo conectar. Revisa que el mundo esté encendido, la IP y el puerto, y que tu internet funcione.")


## Respuesta de la conexión de prueba: preguntar si se confía en el mundo.
func _al_confirmar_certificado(ip: String, puerto: int, huella: String, pem: String, cambio: bool) -> void:
	_comprobando_cambio = false
	Red.cerrar()
	if pem == "":
		if Red.ultimo_destino.get("conocido", false):
			_poner_estado("No se pudo conectar. Revisa que el mundo esté encendido, la IP y el puerto, y que tu internet funcione.")
		else:
			_poner_estado("Ese mundo usa una versión antigua de la Semilla y no envía su certificado: pídele el archivo .crt al dueño.")
		return
	print("[TLS] %s %s:%d (huella %s)." % ["El certificado CAMBIÓ en" if cambio else "Mundo nuevo:", ip, puerto, huella])
	var opciones := Red.opciones
	if opciones.has("confiar-siempre"):  # pruebas automáticas
		_confiar_y_entrar(ip, puerto, pem)
		return
	var dialogo := ConfirmationDialog.new()
	dialogo.title = "¡El certificado cambió!" if cambio else "¿Confías en este mundo?"
	var texto := ""
	if cambio:
		texto = "El mundo %s:%d tiene un certificado DISTINTO al de la última vez.\n\n" % [ip, puerto]
		texto += "Puede ser que su dueño lo cambió (reinstaló la Semilla o cambió de computador),\no que otro servidor se esté haciendo pasar por él.\n"
		texto += "Si no estás seguro, pregúntale al dueño antes de entrar.\n\n"
	else:
		texto = "Es la primera vez que entras a %s:%d.\n\n" % [ip, puerto]
		texto += "Su huella es la que ves abajo. Si quieres estar seguro, compárala con la\nque el dueño ve en su pantalla al publicar. Solo se pregunta esta vez.\n\n"
	texto += "Huella: %s\n%s" % [huella.left(47), huella.substr(48)]
	dialogo.dialog_text = texto
	dialogo.ok_button_text = "Confiar y entrar"
	dialogo.cancel_button_text = "No entrar"
	add_child(dialogo)
	dialogo.confirmed.connect(func() -> void:
		_confiar_y_entrar(ip, puerto, pem)
		dialogo.queue_free())
	dialogo.canceled.connect(func() -> void:
		_poner_estado("No entraste a %s:%d." % [ip, puerto])
		dialogo.queue_free())
	dialogo.popup_centered()


func _confiar_y_entrar(ip: String, puerto: int, pem: String) -> void:
	Certificados.recordar(ip, puerto, pem)
	print("[TLS] Confías en %s:%d (huella %s)." % [ip, puerto, Certificados.huella_pem(pem)])
	_puerto = puerto
	_unirse(ip)


func _on_servidor_perdido() -> void:
	print("[Cliente] Se perdió la conexión con el servidor.")
	Red.cerrar()
	get_tree().reload_current_scene()


# --- Mensajes entre cliente y servidor ---------------------------------------

## Cliente → servidor: "soy este personaje" (con su contraseña, o el pase de un viaje).
## El servidor de referencia (Godot) no usa el pase: lo usan los servidores de Rust.
@rpc("any_peer", "call_remote", "reliable")
func presentarse(nombre: String, contrasena: String, _pase := "", cuenta := "") -> void:
	if multiplayer.is_server() and _cardinal:
		_cardinal.presentar_jugador(multiplayer.get_remote_sender_id(), nombre.left(32), contrasena.left(128), cuenta.left(400))


## El código de recuperación queda anotado en este computador (se muestra en «Mi cuenta»).
func _recordar_codigo(texto: String) -> void:
	if texto == "Contraseña cambiada." and Red.contrasena_pendiente != "":
		Red.contrasena = Red.contrasena_pendiente   # para los viajes y el próximo ingreso
		Red.contrasena_pendiente = ""
	var m := RegEx.create_from_string("código de recuperación es ([2-9A-Z]{4}-[2-9A-Z]{4}-[2-9A-Z]{4})").search(texto)
	if m == null:
		return
	var cfg := ConfigFile.new()
	cfg.load("user://inicio.cfg")
	cfg.set_value("cuenta", "recuperacion_" + Red.nombre_jugador.to_lower(), m.get_string(1))
	cfg.save("user://inicio.cfg")


## Servidor → cliente: aviso en pantalla.
@rpc("authority", "call_local", "reliable")
func mostrar_mensaje(texto: String) -> void:
	print("[Aviso] " + texto)
	Sentidos.sentir("mensaje", {"texto": texto})
	Red.ultimo_aviso = texto
	_recordar_codigo(texto)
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
	Sonidos.tocar("derrota")


## Servidor → cliente: "ve a este otro servidor" (portal entre mundos).
## Con `pase` entra en el destino sin la contraseña; con `cert`, confía en ese
## certificado (un mundo de otra Semilla).
@rpc("authority", "call_remote", "reliable")
func viajar(ip: String, puerto: int, nombre_destino: String, pase := "", cert := "") -> void:
	print("[Cliente] Viajando a '%s' (%s:%d)%s..." % [nombre_destino, ip, puerto,
		" con su certificado" if cert.contains("BEGIN CERTIFICATE") else ""])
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
		_cardinal.enviar_misiones(id)        # los encargos que creó el Cardinal


## Servidor → jugador: un evento del mundo hace sonar uno de sus sonidos.
@rpc("authority", "call_local", "reliable")
func reproducir_sonido(nombre_recurso: String) -> void:
	_mundo.reproducir_sonido(nombre_recurso)


## Servidor → todos: un evento del mundo mostró, ocultó o movió un bloque con "id".
@rpc("authority", "call_local", "reliable")
func cambiar_bloque(id: String, visible: bool, posicion: Vector3, duracion: float) -> void:
	_mundo.aplicar_estado_bloque(id, visible, posicion, duracion)


## Servidor → jugador: cómo va la partida (especificacion/partida.md). El HUD se arma con el «hud» del
## mundo; el reloj lo descuenta el cliente.
@rpc("authority", "call_local", "reliable")
func actualizar_partida(estado: String, ronda: int, queda: float, jugadores: int, equipos: Dictionary,
		tabla: Array, ganador: String, variables: Dictionary) -> void:
	var m := {"estado": estado, "ronda": ronda, "queda": queda, "jugadores": jugadores, "equipos": equipos,
		"tabla": tabla.slice(0, 20), "ganador": ganador, "variables": variables}
	_partida_pendiente = m
	var hud := _hud()
	if hud:
		hud.actualizar(m)
	print("[Partida] %s | %s ronda %d | equipos %s | tabla %s | hud %s" % [Red.nombre_jugador, estado, ronda,
		JSON.stringify(equipos), JSON.stringify(m["tabla"]), JSON.stringify(hud.textos() if hud else [])])


## Servidor → jugador: el letrero grande en el centro de la pantalla.
@rpc("authority", "call_local", "reliable")
func mostrar_anuncio(texto: String) -> void:
	print("[Anuncio] %s | %s" % [Red.nombre_jugador, texto])
	Sentidos.sentir("anuncio", {"texto": texto})
	var hud := _hud()
	if hud:
		hud.anunciar(texto)
	else:
		mostrar_mensaje(texto)


## Servidor → todos: alguien rompió o puso un cubo (especificacion/voxeles.md).
@rpc("authority", "call_local", "reliable")
func cambiar_voxel(pos: Vector3, m: int) -> void:
	var v = _mundo.voxeles if _mundo else null
	if v == null:
		_voxeles_pendientes.append([pos.x, pos.y, pos.z, m])
		return
	var p := Vector3i(roundi(pos.x), roundi(pos.y), roundi(pos.z))
	v.poner(p.x, p.y, p.z, m)
	print("[Voxel] %s | %d,%d,%d = %d" % [Red.nombre_jugador, p.x, p.y, p.z, m])
	if _vista_voxeles:
		_vista_voxeles.actualizar(p)


## Servidor → quien entra: los cubos que cambiaron desde la generación.
@rpc("authority", "call_remote", "reliable")
func recibir_voxeles(cambios: Array) -> void:
	var v = _mundo.voxeles if _mundo else null
	if v == null:
		_voxeles_pendientes.append_array(cambios)
		return
	for c in cambios:
		if c is Array and c.size() == 4:
			v.poner(int(c[0]), int(c[1]), int(c[2]), int(c[3]))
	print("[Voxeles] %s | %d cambios recibidos" % [Red.nombre_jugador, cambios.size()])
	if _vista_voxeles:
		for c in cambios:
			_vista_voxeles.actualizar(Vector3i(int(c[0]), int(c[1]), int(c[2])))


## La vista de los cubos (solo con pantalla y si el mundo es de cubos).
func _preparar_vista_voxeles() -> void:
	if _vista_voxeles != null or _mundo == null or _mundo.voxeles == null or DisplayServer.get_name() == "headless":
		return
	_vista_voxeles = VoxelesVista.new()
	_vista_voxeles.con_choque = bool(_mundo.tipo.get("prediccion", false)) and not multiplayer.is_server()
	add_child(_vista_voxeles)
	_vista_voxeles.preparar(_mundo.voxeles, func() -> Node:
		return _jugadores.get_node_or_null(str(multiplayer.get_unique_id())) if _jugadores else null)


## El HUD de la partida (se arma la primera vez que hace falta, con el mundo ya recibido).
func _hud() -> HudPartida:
	if _hud_partida == null and _mundo and _mundo.datos.get("partida") is Dictionary:
		_hud_partida = HudPartida.new()
		add_child(_hud_partida)
		_hud_partida.preparar(_mundo.datos["partida"], Red.nombre_jugador)
	return _hud_partida


## Servidor → todos: cambiaron las misiones del mundo (el Cardinal creó o retiró encargos).
## `misiones` son todas las del mundo; `ofrece`, qué misiones ofrece cada NPC.
@rpc("authority", "call_local", "reliable")
func actualizar_misiones(misiones: Dictionary, ofrece: Dictionary) -> void:
	if multiplayer.is_server():
		return   # el servidor ya tiene su mundo al día
	var limpias := {}
	for mid in misiones:
		if misiones[mid] is Dictionary and limpias.size() < 500:
			limpias[str(mid)] = misiones[mid]
	_mundo.datos["misiones"] = limpias
	for n in _mundo.npcs():
		var lista: Variant = ofrece.get(str(n.get("id", "")))
		if n is Dictionary and lista is Array:
			n["misiones"] = lista.filter(func(m: Variant) -> bool: return limpias.has(str(m))).map(func(m: Variant) -> String: return str(m))
	for j in get_tree().get_nodes_in_group("jugadores"):
		j.set("_misiones_def", limpias)
	print("[Cliente] Misiones del mundo al día (%d)." % limpias.size())


## Cliente: valida y construye el mundo que mandó el servidor.
@rpc("authority", "call_remote", "reliable")
func recibir_mundo(texto: String) -> void:
	var datos := Mundo.desde_texto(texto)
	if datos.is_empty():
		push_error("[Cliente] El servidor envió un mundo inválido.")
		return
	_mundo.construir(datos)
	$RecursosMundo.preparar_cliente(_mundo, datos.get("_recursos", {}))
	if not _partida_pendiente.is_empty() and _hud() != null:
		_hud_partida.actualizar(_partida_pendiente)
	if not _voxeles_pendientes.is_empty():
		recibir_voxeles(_voxeles_pendientes)
		_voxeles_pendientes = []
	_preparar_vista_voxeles()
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

	_entidades = Node3D.new()
	_entidades.name = "Entidades"
	add_child(_entidades)

	_spawner_entidades = Aparecedor.new()
	_spawner_entidades.name = "SpawnerEntidades"
	_spawner_entidades.clase = "entidad"
	_spawner_entidades.spawn_function = _crear_entidad
	add_child(_spawner_entidades)
	_spawner_entidades.spawn_path = _spawner_entidades.get_path_to(_entidades)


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


## Una entidad del creador (core/entidad.gd, especificacion/entidades.md).
func _crear_entidad(datos: Variant) -> Node:
	var entidad := Entidad.new()
	entidad.name = "Entidad_%d" % datos["n"]
	entidad.configurar(datos)
	return entidad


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
		partes.append("%s Nv%d HP%d/%d ATK%d DEF%d EXP%d INV%s EQ%s ST%s REC%s POS(%.2f,%.2f,%.2f)" % [jugador.nombre, jugador.nivel,
			jugador.vida, jugador.vida_max, int(jugador.stats.get("ataque", 0)), int(jugador.stats.get("defensa", 0)),
			jugador.experiencia, JSON.stringify(jugador.inventario), JSON.stringify(jugador.equipo),
			JSON.stringify(jugador.stats), JSON.stringify(jugador.recursos),
			jugador.position.x, jugador.position.y, jugador.position.z])
	var propio := _jugadores.get_node_or_null(str(multiplayer.get_unique_id()))
	if propio and not multiplayer.is_server() and bool(_mundo.tipo.get("prediccion", false)):
		print("[Prediccion] %s | correcciones %d | sin confirmar %d | POS(%.2f,%.2f,%.2f)" % [Red.nombre_jugador,
			propio.correcciones, propio._historial.size(), propio.position.x, propio.position.y, propio.position.z])
	var vivos := 0
	for enemigo in _enemigos.get_children():
		if enemigo.esta_vivo():
			vivos += 1
	print("[Diag] %s | '%s' | enemigos vivos %d | entidades %d | jugadores: %s" % [
		quien, _mundo.nombre(), vivos, _entidades.get_child_count() if _entidades else 0, ", ".join(partes)])
	if _entidades and _entidades.get_child_count() > 0:
		var resumenes: Array = _entidades.get_children().filter(func(e: Node) -> bool: return e.has_method("resumen")) \
			.map(func(e: Node) -> String: return e.resumen())
		resumenes.sort()
		print("[DiagEnt] %s | %s" % [quien, " ".join(resumenes)])


# --- Interfaz ----------------------------------------------------------------

func _construir_menu(mundo_inicial: String) -> void:
	var capa := CanvasLayer.new()
	add_child(capa)
	var ayuda := Ayuda.new()
	ayuda.name = "Ayuda"
	add_child(ayuda)
	_inicio = Inicio.new()
	_inicio.principal = self
	_inicio.elegir_mundo(mundo_inicial)
	capa.add_child(_inicio)
	_menu = _inicio
	_estado = _inicio.estado


## «Publicar mi mundo»: arranca el servidor de Rust que viene con el juego y entra.
func _publicar(nombre_mundo: String) -> void:
	var publicador: Node = Red.publicador
	if not publicador.estado.is_connected(_poner_estado):
		publicador.estado.connect(_poner_estado)
	var error: String = publicador.publicar(nombre_mundo, _puerto, Red.opciones)
	if error != "":
		_poner_estado(error)
		return
	publicador.listo.connect(_al_publicar, CONNECT_ONE_SHOT)


func _al_publicar(info: Dictionary) -> void:
	_puerto = int(info["puerto"])
	Certificados.recordar("127.0.0.1", _puerto, FileAccess.get_file_as_string(info["cert"]))
	_unirse("127.0.0.1")
	var texto := "Tu mundo está publicado. Tus amigos entran con «Jugar → Avanzado» y la dirección %s, puerto %d. La primera vez les pedirá confirmar esta huella: %s" % [
		info["ip"], info["puerto"], Certificados.huella(info["cert"]).left(23) + "…"]
	_poner_estado(texto)
	await get_tree().create_timer(5.0).timeout
	if is_instance_valid(self):
		var codigo: String = Red.publicador.codigo
		if codigo != "":
			texto = "Tu mundo está publicado. Tus amigos entran con «Jugar → Con un código»: %s (la primera vez confirman la huella %s)." % [
				codigo, Certificados.huella(info["cert"]).left(23) + "…"]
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
	var lista: VBoxContainer = _inicio.lista_mundos if _inicio else null
	if not is_instance_valid(lista):
		return
	for hijo in lista.get_children():
		hijo.queue_free()
	if mundos.is_empty():
		_poner_estado("No hay mundos en línea en esa Semilla ni en sus amigas.")
		return
	lista.get_parent().custom_minimum_size.y = mini(220, 36 * mundos.size())
	for m in mundos:
		var boton := Button.new()
		boton.text = "%s — %s (%d %s)%s" % [m["nombre"], m["nombre_semilla"], m["jugadores"], "jugador" if m["jugadores"] == 1 else "jugadores",
			" · reputación %d/100" % m["reputacion"] if int(m.get("reputacion", -1)) >= 0 else ""]
		boton.tooltip_text = "%s · %s:%d" % [m["destino"], m["ip"], m["puerto"]]
		boton.alignment = HORIZONTAL_ALIGNMENT_LEFT
		boton.clip_text = true
		boton.pressed.connect(_entrar_desde_directorio.bind(m))
		lista.add_child(boton)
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
