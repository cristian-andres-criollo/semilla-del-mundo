extends Node
## Cómo habla Cardinal con el Nexus. Dos modos con las mismas funciones:
##   - Local  (--nexus=CARPETA o nada): lee y escribe la carpeta directamente.
##   - Remoto (--nexus=https://IP:7800): habla con el servicio del Nexus
##     (nexus/servicio.gd) por HTTPS, con la clave --nexus-clave=CLAVE.
##     --nexus-cert=nexus.crt: solo se acepta un Nexus con ese certificado
##     (el que el servicio crea en su carpeta tls/). Sin él, se exige un
##     certificado reconocido (por ejemplo, de Let's Encrypt).
## Así los mundos pueden correr en PCs distintas y compartir los personajes.
##
## Fase E: cada conexión sabe de qué mundo es (id_mundo). El Nexus usa ese dato
## para que un personaje juegue en un solo mundo a la vez (ver Nexus.sesion).
##
## Las funciones que esperan respuesta son corrutinas: se llaman con "await".

const Nexus = preload("res://nexus/nexus.gd")
const Certificados = preload("res://red/certificados.gd")

const ESPERA_MAXIMA_S := 6.0

var _url := ""
var _clave := ""
var _id_mundo := ""
var _tls: TLSOptions  # remoto con https://
var _ruta_cert := ""  # --nexus-cert pendiente de leer (puede no existir aún)
var _mundos := {}   # remoto: mundos en línea según el último latido


func _init(id_mundo: String, url: String = "", clave: String = "", ruta_cert := "") -> void:
	name = "ConexionNexus"
	_id_mundo = id_mundo
	_url = url.trim_suffix("/")
	_clave = clave
	if _url.begins_with("https://"):
		if ruta_cert != "":
			_ruta_cert = ruta_cert
			_cargar_cert()
		else:
			_tls = TLSOptions.client()
	elif _url != "":
		push_warning("[Nexus] La conexión con %s va SIN CIFRAR: la clave del Nexus y las contraseñas viajan a la vista. Usa https://." % _url)


## El certificado del Nexus puede no existir todavía (si el Nexus y los mundos
## arrancan a la vez, el Nexus lo crea al arrancar): se vuelve a buscar en
## cada pedido hasta encontrarlo.
func _cargar_cert() -> void:
	if not FileAccess.file_exists(_ruta_cert):
		return
	var cert := Certificados.cargar_cert(_ruta_cert)
	if cert:
		_tls = TLSOptions.client(cert, Certificados.NOMBRE_COMUN)
		_ruta_cert = ""


func es_remoto() -> bool:
	return _url != ""


func descripcion() -> String:
	return _url if es_remoto() else ProjectSettings.globalize_path(Nexus.raiz)


## Un jugador quiere entrar. Devuelve {ok, personaje, nuevo} o {ok: false, motivo}.
func entrar(nombre: String, contrasena: String, confiar := false, cuenta := "") -> Dictionary:
	if not es_remoto():
		return Nexus.entrar(nombre, contrasena, confiar, _id_mundo, cuenta)
	var r := await _pedir("/entrar", {"nombre": nombre, "contrasena": contrasena, "confiar": confiar, "mundo": _id_mundo, "cuenta": cuenta})
	if r.get("ok", false):
		var personaje := Nexus.sanear(r.get("personaje", {}) if r.get("personaje") is Dictionary else {})
		if personaje.is_empty():
			return {"ok": false, "motivo": "El Nexus envió un personaje inválido."}
		r["personaje"] = personaje
	return r


## Guarda el progreso. Devuelve true si quedó guardado (útil antes de viajar).
## Si el personaje ya juega en otro mundo, el Nexus no lo guarda (false).
func guardar(personaje: Dictionary) -> bool:
	if not es_remoto():
		return Nexus.guardar_personaje(personaje, _id_mundo)
	var r := await _pedir("/guardar", {"personaje": personaje, "mundo": _id_mundo})
	return bool(r.get("ok", false))


## El personaje sale de este mundo: guarda y libera su sesión en un solo paso.
## hacia = mundo de destino si viaja (la sesión pasa a ese mundo).
func salir(personaje: Dictionary, hacia := "") -> bool:
	if not es_remoto():
		return Nexus.salir(personaje, _id_mundo, hacia)
	var r := await _pedir("/salir", {"personaje": personaje, "mundo": _id_mundo, "hacia": hacia})
	return bool(r.get("ok", false))


## Anuncia el mundo, renueva las sesiones de sus jugadores y, en modo remoto,
## trae la lista de mundos en línea.
func latido(nombre: String, ip: String, puerto: int, jugadores: Array) -> void:
	# Su certificado público va en el latido: quien viaje aquí lo recibe del Nexus.
	var cert := str(Red.protocolo.get("cert_publico")) if Red.protocolo and Red.protocolo.get("cert_publico") != null else ""
	if not es_remoto():
		Nexus.registrar_mundo(_id_mundo, nombre, ip, puerto, "127.0.0.1", cert)
		Nexus.renovar_sesiones(_id_mundo, jugadores)
		return
	var r := await _pedir("/latido", {"id": _id_mundo, "nombre": nombre, "ip": ip, "puerto": puerto, "jugadores": jugadores, "cert": cert})
	if r.get("ok", false) and r.get("mundos") is Dictionary:
		_mundos = r["mundos"]


func quitar_mundo() -> void:
	if not es_remoto():
		Nexus.quitar_mundo(_id_mundo)
		return
	_pedir("/quitar", {"id": _id_mundo})


## {ip, puerto, nombre} del servidor de ese mundo, o {} si no está en línea.
func buscar_mundo(id: String) -> Dictionary:
	if not es_remoto():
		return Nexus.buscar_mundo(id)
	var d: Variant = _mundos.get(id, {})
	return d if d is Dictionary else {}


func _pedir(ruta: String, datos: Dictionary) -> Dictionary:
	var http := HTTPRequest.new()
	http.timeout = ESPERA_MAXIMA_S
	if _ruta_cert != "":
		_cargar_cert()
		if _ruta_cert != "":
			return {"ok": false, "motivo": "Aún no está el certificado del Nexus (%s)." % _ruta_cert}
	if _tls:
		http.set_tls_options(_tls)
	add_child(http)
	var cabeceras := PackedStringArray(["Content-Type: application/json", "X-Clave-Nexus: " + _clave])
	var err := http.request(_url + ruta, cabeceras, HTTPClient.METHOD_POST, JSON.stringify(datos))
	if err != OK:
		http.queue_free()
		return {"ok": false, "motivo": "No se pudo contactar con el Nexus (%s)." % _url}
	var r: Array = await http.request_completed  # [resultado, código, cabeceras, cuerpo]
	http.queue_free()
	if int(r[0]) != HTTPRequest.RESULT_SUCCESS:
		push_warning("[Nexus] Sin respuesta de %s%s (resultado %d)." % [_url, ruta, int(r[0])])
		if int(r[0]) == HTTPRequest.RESULT_TLS_HANDSHAKE_ERROR:
			push_warning("[Nexus] El certificado del Nexus no es el esperado. ¿Falta --nexus-cert=nexus.crt o es de otro Nexus?")
		return {"ok": false, "motivo": "El Nexus no responde. Inténtalo de nuevo en un momento."}
	var v: Variant = JSON.parse_string((r[3] as PackedByteArray).get_string_from_utf8())
	if not v is Dictionary:
		return {"ok": false, "motivo": "El Nexus respondió algo inválido (código %d)." % int(r[1])}
	return v
