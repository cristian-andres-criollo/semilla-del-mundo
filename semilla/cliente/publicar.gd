extends Node
## Publicar mi mundo: arranca el servidor de un mundo (el Cardinal de Rust que
## viene junto al juego) sin tocar comandos, para que otros se unan.
##
##   1. Copia el mundo (y su carpeta de recursos) a user://publicar/<mundo>/.
##   2. La primera vez crea su certificado (tls/mundo.crt + .key).
##   3. Arranca semilla-cardinal con el Nexus en una carpeta, el Cardinal
##      autónomo (moderación, equilibrio, encargos) y los avatares.
##   4. Cuando escucha, el juego entra como jugador (confiando en ese certificado).
##   5. Al cerrar el juego, el servidor se detiene en orden (guarda a todos).
##
## Vive en el autoload Red (sobrevive a los cambios de escena). Lo que escribe el
## servidor sale en la consola del juego como «[Servidor] ...».

signal estado(texto: String)
## El servidor escucha: {ip, puerto, cert, carpeta, nombre}.
signal listo(info: Dictionary)

const Certificados = preload("res://red/certificados.gd")
const ClavesIa = preload("res://cardinal/claves_ia.gd")
const CARPETA := "user://publicar"
const Upnp = preload("res://red/upnp.gd")
const Relevo = preload("res://red/relevo.gd")

var _proceso := {}   # {pid, stdio, stderr} del servidor en marcha
var _info := {}
var _esperando := false
var _resto := ""
var _opciones := {}
var _upnp: Node    # red/upnp.gd: abre el puerto en el router de casa
var _relevo: Node  # red/relevo.gd: el código corto para entrar sin abrir puertos
## El código del relevo (SEMILLA-XXXX) cuando lo hay.
var codigo := ""


func en_marcha() -> bool:
	return not _proceso.is_empty() and OS.is_process_running(int(_proceso["pid"]))


## Dónde están los servidores: --servidores=CARPETA o junto al ejecutable del juego.
static func carpeta_servidores(opciones: Dictionary) -> String:
	if opciones.get("servidores") is String:
		return ProjectSettings.globalize_path(opciones["servidores"])
	return OS.get_executable_path().get_base_dir()


static func programa(carpeta: String, nombre: String) -> String:
	return carpeta.path_join(nombre + (".exe" if OS.get_name() == "Windows" else ""))


## La IP de esta PC en la red de casa (la que deben usar los amigos de la misma red).
static func ip_local() -> String:
	for ip in IP.get_local_addresses():
		if ip.begins_with("192.168.") or ip.begins_with("10."):
			return ip
		var partes := ip.split(".")
		if partes.size() == 4 and partes[0] == "172" and int(partes[1]) >= 16 and int(partes[1]) <= 31:
			return ip
	return "127.0.0.1"


## Publica el mundo `nombre` en `puerto`. Devuelve "" si arrancó, o el motivo.
func publicar(nombre: String, puerto: int, opciones: Dictionary) -> String:
	if en_marcha():
		return "Ya hay un mundo publicado ('%s'). Cierra el juego para detenerlo." % _info.get("nombre", "")
	var origen: String = load("res://core/mundo.gd").ruta_de(nombre)
	if origen == "":
		return "No existe el mundo '%s'." % nombre
	var cardinal := programa(carpeta_servidores(opciones), "semilla-cardinal")
	if not FileAccess.file_exists(cardinal):
		return "No se encontró el servidor (%s). Viene junto al juego en la descarga completa; o usa --servidores=CARPETA." % cardinal
	var id := origen.get_file().trim_suffix(".seed")
	var base := ProjectSettings.globalize_path(CARPETA.path_join(id))
	DirAccess.make_dir_recursive_absolute(base.path_join("tls"))
	# El mundo y sus recursos, en una carpeta de verdad (los del juego van dentro del paquete).
	var copia := base.path_join(id + ".seed")
	var error := _copiar(origen, copia)
	if error == "" and DirAccess.dir_exists_absolute(origen.get_basename()):
		error = _copiar_carpeta(origen.get_basename(), copia.get_basename())
	if error != "":
		return error
	var cert := base.path_join("tls/mundo.crt")
	if not FileAccess.file_exists(cert):
		var salida := []
		if OS.execute(cardinal, ["--crear-certificado=" + base.path_join("tls/mundo")], salida, true) != 0:
			return "No se pudo crear el certificado: %s" % "".join(salida).strip_edges()
	var ip := str(opciones.get("ip-publica", ip_local()))
	var argumentos := PackedStringArray([
		"--mundo=" + copia, "--puerto=%d" % puerto, "--ip-publica=" + ip,
		"--nexus=" + base.path_join("nexus"), "--cardinal=" + base.path_join("cardinal-datos"),
		"--avatares=" + base.path_join("avatares"),
		"--cert=" + cert, "--llave=" + base.path_join("tls/mundo.key"),
	])
	ClavesIa.aplicar_entorno()  # las claves de IA de «Publicar → IA de Cardinal»
	_proceso = OS.execute_with_pipe(cardinal, argumentos, false)
	if _proceso.is_empty():
		return "No se pudo arrancar el servidor (%s)." % cardinal
	_info = {"ip": ip, "puerto": puerto, "cert": cert, "carpeta": base.path_join("tls"), "nombre": id}
	_opciones = opciones
	_esperando = true
	print("[Publicar] Arrancando el servidor de '%s' en el puerto %d (%s)." % [id, puerto, cardinal])
	estado.emit("Arrancando el servidor de '%s'..." % id)
	return ""


func _process(_delta: float) -> void:
	if _proceso.is_empty():
		return
	for flujo in [_proceso.get("stdio"), _proceso.get("stderr")]:
		if flujo == null:
			continue
		var f: FileAccess = flujo
		var trozo := f.get_buffer(65536)
		if trozo.is_empty():
			continue
		_resto += trozo.get_string_from_utf8()
		var lineas := _resto.split("\n")
		_resto = lineas[lineas.size() - 1]
		for i in lineas.size() - 1:
			_linea(lineas[i].strip_edges())
	if not OS.is_process_running(int(_proceso["pid"])):
		print("[Publicar] El servidor se detuvo.")
		if _esperando:
			estado.emit("El servidor se detuvo al arrancar. Mira la consola (¿puerto ocupado?).")
		_proceso = {}
		_esperando = false


func _linea(texto: String) -> void:
	if texto == "":
		return
	print("[Servidor] " + texto)
	if _esperando and texto.contains("Servidor escuchando en el puerto"):
		_esperando = false
		print("[Publicar] Tu mundo '%s' está publicado en %s:%d. Para que otros entren: tu IP y el puerto (la primera vez confirman la huella %s)." % [
			_info["nombre"], _info["ip"], _info["puerto"], Certificados.huella(_info["cert"])])
		listo.emit(_info)
		_abrir_puerto()
		_registrar_en_relevo()


## Relevo: un código corto para que entren sin IP ni puertos (si hay servidor de relevo).
func _registrar_en_relevo() -> void:
	var relevo: String = Red.direccion_relevo() if is_inside_tree() and get_node_or_null("/root/Red") else ""
	if relevo == "" or _opciones.has("sin-relevo"):
		return
	_relevo = Relevo.new()
	add_child(_relevo)
	_relevo.registrado.connect(func(c: String) -> void:
		codigo = c
		_info["codigo"] = c
		estado.emit("Código para entrar: %s (sin IP ni puertos)." % c))
	_relevo.fallo.connect(func(m: String) -> void: print("[Relevo] %s" % m))
	var nombre: String = load("res://core/mundo.gd").cargar(_info["nombre"]).get("nombre", _info["nombre"])
	_relevo.abrir_anfitrion(relevo, int(_info["puerto"]), nombre, _opciones.has("publico"))


## UPnP: pide al router que abra el puerto, para que entren desde internet sin tocar nada.
func _abrir_puerto() -> void:
	if _opciones.has("sin-upnp"):
		return
	if _upnp == null:
		_upnp = Upnp.new()
		add_child(_upnp)
		_upnp.terminado.connect(func(r: Dictionary) -> void:
			if r.get("ok", false):
				_info["ip_publica"] = r["ip_publica"]
				print("[Publicar] Desde internet entran con %s:%d (el router abrió el puerto solo)." % [r["ip_publica"], r["puerto"]])
				estado.emit("Listo: desde internet entran con %s:%d." % [r["ip_publica"], r["puerto"]])
			else:
				print("[Publicar] Desde internet: %s. Usa el relevo (código corto) o abre el puerto %d en el router." % [r["motivo"], _info["puerto"]])
				estado.emit("Tus amigos de la misma red entran con %s:%d. Para internet: abre el puerto %d en el router." % [
					_info["ip"], _info["puerto"], _info["puerto"]]))
	if _opciones.get("upnp-ssdp") is String:
		_upnp.destino_ssdp = _opciones["upnp-ssdp"]
	_upnp.abrir(int(_info["puerto"]))


## Detiene el servidor en orden (guarda a todos antes de salir).
func detener() -> void:
	if _proceso.is_empty():
		return
	var pid := int(_proceso["pid"])
	if OS.get_name() == "Windows":
		OS.kill(pid)
	else:
		OS.execute("kill", ["-TERM", str(pid)])
	print("[Publicar] Servidor detenido.")
	_proceso = {}
	if _upnp:
		_upnp.cerrar()
	if _relevo:
		_relevo.queue_free()
		_relevo = null
		codigo = ""


func _notification(que: int) -> void:
	if que == NOTIFICATION_PREDELETE or que == NOTIFICATION_WM_CLOSE_REQUEST:
		detener()


func _copiar(desde: String, hasta: String) -> String:
	var datos := FileAccess.get_file_as_bytes(desde)
	var f := FileAccess.open(hasta, FileAccess.WRITE)
	if f == null:
		return "No se pudo copiar el mundo a %s." % hasta
	f.store_buffer(datos)
	return ""


func _copiar_carpeta(desde: String, hasta: String) -> String:
	DirAccess.make_dir_recursive_absolute(hasta)
	for archivo in DirAccess.get_files_at(desde):
		if archivo.ends_with(".import") or archivo.ends_with(".uid"):
			continue
		var e := _copiar(desde.path_join(archivo), hasta.path_join(archivo))
		if e != "":
			return e
	for sub in DirAccess.get_directories_at(desde):
		var e := _copiar_carpeta(desde.path_join(sub), hasta.path_join(sub))
		if e != "":
			return e
	return ""
