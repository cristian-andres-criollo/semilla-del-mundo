extends Node
## Servicio del Nexus en red: un pequeño servidor HTTP (sin dependencias) que
## guarda los personajes y el registro de mundos en una carpeta, para que los
## mundos de VARIAS PCs compartan los mismos personajes.
##
##   godot --headless --path . -- --nexus-servicio --nexus-clave=CLAVE \
##         [--puerto-nexus=7800] [--nexus=CARPETA]
##
## Solo los servidores de mundo hablan con él, y deben enviar la clave en la
## cabecera X-Clave-Nexus. Los jugadores nunca se conectan aquí directamente.
##
## Rutas (todas POST con JSON, salvo /salud):
##   GET  /salud     → {ok, servicio}           (sin clave: para comprobar que vive)
##   POST /entrar    {nombre, contrasena, confiar} → {ok, personaje, nuevo} | {ok:false, motivo}
##   POST /guardar   {personaje}                → {ok}
##   POST /latido    {id, nombre, ip, puerto}   → {ok, mundos}
##   POST /quitar    {id}                       → {ok}

const Nexus = preload("res://nexus/nexus.gd")

const PUERTO_POR_DEFECTO := 7800
const MAX_CUERPO := 256 * 1024
const ESPERA_CONEXION_MS := 10000

var _tcp := TCPServer.new()
var _clave := ""
var _conexiones: Array = []  # [{peer, datos, desde}]


func iniciar(puerto: int, clave: String) -> Error:
	name = "ServicioNexus"
	_clave = clave
	if _clave.length() < 8:
		push_error("[Nexus] Falta --nexus-clave=CLAVE (al menos 8 caracteres). Los mundos la usan para entrar.")
		return ERR_UNAUTHORIZED
	var err := _tcp.listen(puerto, "*")
	if err != OK:
		push_error("[Nexus] No se pudo abrir el puerto %d (error %d)." % [puerto, err])
		return err
	print("[Nexus] Servicio en el puerto %d. Datos en %s" % [puerto, ProjectSettings.globalize_path(Nexus.raiz)])
	return OK


func _process(_delta: float) -> void:
	while _tcp.is_connection_available():
		_conexiones.append({"peer": _tcp.take_connection(), "datos": PackedByteArray(), "desde": Time.get_ticks_msec()})
	for c in _conexiones.duplicate():
		var peer: StreamPeerTCP = c["peer"]
		peer.poll()
		var estado := peer.get_status()
		if estado != StreamPeerTCP.STATUS_CONNECTED or Time.get_ticks_msec() - int(c["desde"]) > ESPERA_CONEXION_MS:
			peer.disconnect_from_host()
			_conexiones.erase(c)
			continue
		var disponibles := peer.get_available_bytes()
		if disponibles > 0:
			var r := peer.get_partial_data(disponibles)
			if r[0] == OK:
				c["datos"] = (c["datos"] as PackedByteArray) + (r[1] as PackedByteArray)
		var pedido := _leer_pedido(c["datos"])
		if pedido.is_empty():
			if (c["datos"] as PackedByteArray).size() > MAX_CUERPO + 8192:
				_responder(peer, 413, {"ok": false, "motivo": "Pedido demasiado grande."})
				_conexiones.erase(c)
			continue
		var respuesta := _atender(pedido)
		_responder(peer, int(respuesta[0]), respuesta[1])
		_conexiones.erase(c)


## Devuelve {metodo, ruta, cabeceras, cuerpo} cuando el pedido llegó completo, o {}.
func _leer_pedido(datos: PackedByteArray) -> Dictionary:
	var texto := datos.get_string_from_utf8()
	var fin := texto.find("\r\n\r\n")
	if fin < 0:
		return {}
	var lineas := texto.substr(0, fin).split("\r\n")
	var primera := lineas[0].split(" ")
	if primera.size() < 2:
		return {"metodo": "", "ruta": "", "cabeceras": {}, "cuerpo": ""}
	var cabeceras := {}
	for i in range(1, lineas.size()):
		var dos_puntos := lineas[i].find(":")
		if dos_puntos > 0:
			cabeceras[lineas[i].substr(0, dos_puntos).strip_edges().to_lower()] = lineas[i].substr(dos_puntos + 1).strip_edges()
	var largo := int(cabeceras.get("content-length", "0"))
	if largo > MAX_CUERPO:
		return {"metodo": "", "ruta": "", "cabeceras": {}, "cuerpo": "", "grande": true}
	# El largo está en bytes: se cuenta sobre los bytes, no sobre el texto.
	var inicio_cuerpo := texto.substr(0, fin + 4).to_utf8_buffer().size()
	if datos.size() - inicio_cuerpo < largo:
		return {}
	var cuerpo := datos.slice(inicio_cuerpo, inicio_cuerpo + largo).get_string_from_utf8()
	return {"metodo": primera[0], "ruta": primera[1], "cabeceras": cabeceras, "cuerpo": cuerpo}


## Devuelve [código HTTP, respuesta].
func _atender(p: Dictionary) -> Array:
	if p.get("grande", false):
		return [413, {"ok": false, "motivo": "Pedido demasiado grande."}]
	if p["metodo"] == "GET" and p["ruta"] == "/salud":
		return [200, {"ok": true, "servicio": "nexus"}]
	if p["metodo"] != "POST":
		return [405, {"ok": false, "motivo": "Usa POST."}]
	if str(p["cabeceras"].get("x-clave-nexus", "")) != _clave:
		print("[Nexus] Pedido rechazado a %s: clave incorrecta." % p["ruta"])
		return [401, {"ok": false, "motivo": "Clave del Nexus incorrecta: este servidor de mundo no está autorizado."}]
	var d: Variant = JSON.parse_string(str(p["cuerpo"]))
	if not d is Dictionary:
		return [400, {"ok": false, "motivo": "Se esperaba un objeto JSON."}]
	match p["ruta"]:
		"/entrar":
			var r := Nexus.entrar(str(d.get("nombre", "")), str(d.get("contrasena", "")), bool(d.get("confiar", false)))
			print("[Nexus] Entrada de '%s': %s" % [d.get("nombre", ""), "aceptada" if r["ok"] else r["motivo"]])
			return [200, r]
		"/guardar":
			var personaje: Variant = d.get("personaje")
			if not personaje is Dictionary or Nexus.sanear(personaje.duplicate(true)).is_empty() \
					or not Nexus.nombre_valido(str(personaje.get("nombre", ""))):
				return [400, {"ok": false, "motivo": "Personaje inválido."}]
			Nexus.guardar_personaje(Nexus.sanear(personaje.duplicate(true)))
			return [200, {"ok": true}]
		"/latido":
			var id := str(d.get("id", ""))
			if not Nexus.mundo_valido(id):
				return [400, {"ok": false, "motivo": "Id de mundo inválido."}]
			Nexus.registrar_mundo(id, str(d.get("nombre", id)).left(80), str(d.get("ip", "")).left(64), int(d.get("puerto", 0)))
			return [200, {"ok": true, "mundos": Nexus.mundos_en_linea()}]
		"/quitar":
			Nexus.quitar_mundo(str(d.get("id", "")))
			return [200, {"ok": true}]
	return [404, {"ok": false, "motivo": "Ruta desconocida."}]


func _responder(peer: StreamPeerTCP, codigo: int, datos: Dictionary) -> void:
	var cuerpo := JSON.stringify(datos).to_utf8_buffer()
	var textos := {200: "OK", 400: "Bad Request", 401: "Unauthorized", 404: "Not Found", 405: "Method Not Allowed", 413: "Payload Too Large"}
	var cabecera := "HTTP/1.1 %d %s\r\nContent-Type: application/json; charset=utf-8\r\nContent-Length: %d\r\nConnection: close\r\n\r\n" % [
		codigo, textos.get(codigo, "OK"), cuerpo.size()]
	peer.put_data(cabecera.to_utf8_buffer() + cuerpo)
	peer.disconnect_from_host()
