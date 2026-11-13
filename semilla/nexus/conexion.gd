extends Node
## Cómo habla Cardinal con el Nexus. Dos modos con las mismas funciones:
##   - Local  (--nexus=CARPETA o nada): lee y escribe la carpeta directamente.
##   - Remoto (--nexus=http://IP:7800): habla con el servicio del Nexus
##     (nexus/servicio.gd) por HTTP, con la clave --nexus-clave=CLAVE.
## Así los mundos pueden correr en PCs distintas y compartir los personajes.
##
## Las funciones que esperan respuesta son corrutinas: se llaman con "await".

const Nexus = preload("res://nexus/nexus.gd")

const ESPERA_MAXIMA_S := 6.0

var _url := ""
var _clave := ""
var _mundos := {}   # remoto: mundos en línea según el último latido


func _init(url: String = "", clave: String = "") -> void:
	name = "ConexionNexus"
	_url = url.trim_suffix("/")
	_clave = clave


func es_remoto() -> bool:
	return _url != ""


func descripcion() -> String:
	return _url if es_remoto() else ProjectSettings.globalize_path(Nexus.raiz)


## Un jugador quiere entrar. Devuelve {ok, personaje, nuevo} o {ok: false, motivo}.
func entrar(nombre: String, contrasena: String, confiar := false) -> Dictionary:
	if not es_remoto():
		return Nexus.entrar(nombre, contrasena, confiar)
	var r := await _pedir("/entrar", {"nombre": nombre, "contrasena": contrasena, "confiar": confiar})
	if r.get("ok", false):
		var personaje := Nexus.sanear(r.get("personaje", {}) if r.get("personaje") is Dictionary else {})
		if personaje.is_empty():
			return {"ok": false, "motivo": "El Nexus envió un personaje inválido."}
		r["personaje"] = personaje
	return r


## Guarda el progreso. Devuelve true si quedó guardado (útil antes de viajar).
func guardar(personaje: Dictionary) -> bool:
	if not es_remoto():
		Nexus.guardar_personaje(personaje)
		return true
	var r := await _pedir("/guardar", {"personaje": personaje})
	return bool(r.get("ok", false))


## Anuncia el mundo y, en modo remoto, trae la lista de mundos en línea.
func latido(id: String, nombre: String, ip: String, puerto: int) -> void:
	if not es_remoto():
		Nexus.registrar_mundo(id, nombre, ip, puerto)
		return
	var r := await _pedir("/latido", {"id": id, "nombre": nombre, "ip": ip, "puerto": puerto})
	if r.get("ok", false) and r.get("mundos") is Dictionary:
		_mundos = r["mundos"]


func quitar_mundo(id: String) -> void:
	if not es_remoto():
		Nexus.quitar_mundo(id)
		return
	_pedir("/quitar", {"id": id})


## {ip, puerto, nombre} del servidor de ese mundo, o {} si no está en línea.
func buscar_mundo(id: String) -> Dictionary:
	if not es_remoto():
		return Nexus.buscar_mundo(id)
	var d: Variant = _mundos.get(id, {})
	return d if d is Dictionary else {}


func _pedir(ruta: String, datos: Dictionary) -> Dictionary:
	var http := HTTPRequest.new()
	http.timeout = ESPERA_MAXIMA_S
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
		return {"ok": false, "motivo": "El Nexus no responde. Inténtalo de nuevo en un momento."}
	var v: Variant = JSON.parse_string((r[3] as PackedByteArray).get_string_from_utf8())
	if not v is Dictionary:
		return {"ok": false, "motivo": "El Nexus respondió algo inválido (código %d)." % int(r[1])}
	return v
