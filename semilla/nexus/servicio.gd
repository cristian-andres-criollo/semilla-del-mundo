extends Node
## Servicio del Nexus en red: un pequeño servidor HTTP (sin dependencias) que
## guarda los personajes y el registro de mundos en una carpeta, para que los
## mundos de VARIAS PCs compartan los mismos personajes.
##
##   godot --headless --path . -- --nexus-servicio --nexus-clave=CLAVE \
##         [--puerto-nexus=7800] [--nexus=CARPETA] \
##         [--nexus-cert=RUTA.crt --nexus-llave=RUTA.key] [--nexus-sin-tls]
##
## Solo los servidores de mundo hablan con él, y deben enviar la clave en la
## cabecera X-Clave-Nexus. Los jugadores nunca se conectan aquí directamente.
##
## Fase E: habla HTTPS. Si no se da un certificado, crea uno autofirmado en
## CARPETA/tls/nexus.crt (y .key). Los mundos se conectan con
## --nexus=https://IP:7800 --nexus-cert=nexus.crt (una copia de ese .crt):
## así la clave del Nexus y las contraseñas viajan cifradas y ningún impostor
## puede hacerse pasar por el Nexus. --nexus-sin-tls vuelve al HTTP sin cifrar.
##
## Rutas (todas POST con JSON, salvo /salud):
##   GET  /salud     → {ok, servicio}           (sin clave: para comprobar que vive)
##   POST /entrar    {nombre, contrasena, confiar, mundo} → {ok, personaje, nuevo} | {ok:false, motivo}
##   POST /guardar   {personaje, mundo}         → {ok}  (ok:false si juega en otro mundo)
##   POST /salir     {personaje, mundo, hacia}  → {ok}  guarda y libera (o pasa) la sesión
##   POST /latido    {id, nombre, ip, puerto, jugadores} → {ok, mundos}
##   POST /quitar    {id}                       → {ok}

const Nexus = preload("res://nexus/nexus.gd")
const Certificados = preload("res://red/certificados.gd")

const PUERTO_POR_DEFECTO := 7800
const MAX_CUERPO := 256 * 1024
const ESPERA_CONEXION_MS := 10000

var _tcp := TCPServer.new()
var _clave := ""
var _tls: TLSOptions  # null = HTTP sin cifrar (--nexus-sin-tls)
var _conexiones: Array = []  # [{peer, datos, desde}]


## opciones: las de la línea de comandos (nexus-cert, nexus-llave, nexus-sin-tls).
func iniciar(puerto: int, clave: String, opciones := {}) -> Error:
	name = "ServicioNexus"
	_clave = clave
	if _clave.length() < 8:
		push_error("[Nexus] Falta --nexus-clave=CLAVE (al menos 8 caracteres). Los mundos la usan para entrar.")
		return ERR_UNAUTHORIZED
	var cifrado := "HTTP SIN CIFRAR (--nexus-sin-tls): úsalo solo en una red de confianza"
	if not opciones.has("nexus-sin-tls"):
		var propios := opciones.get("nexus-cert") is String or opciones.get("nexus-llave") is String
		var ruta_cert := str(opciones["nexus-cert"]) if opciones.get("nexus-cert") is String else Nexus.raiz + "/tls/nexus.crt"
		var ruta_llave := str(opciones["nexus-llave"]) if opciones.get("nexus-llave") is String else Nexus.raiz + "/tls/nexus.key"
		var par := Certificados.cargar_o_crear(ruta_cert, ruta_llave, not propios)
		if par.is_empty():
			return ERR_FILE_CANT_OPEN
		_tls = TLSOptions.server(par["llave"], par["cert"])
		cifrado = "HTTPS, certificado %s%s, huella %s" % [ProjectSettings.globalize_path(ruta_cert),
			" (recién creado)" if par["creado"] else "", Certificados.huella(ruta_cert)]
	var err := _tcp.listen(puerto, "*")
	if err != OK:
		push_error("[Nexus] No se pudo abrir el puerto %d (error %d)." % [puerto, err])
		return err
	print("[Nexus] Servicio en el puerto %d (%s). Datos en %s" % [puerto, cifrado, ProjectSettings.globalize_path(Nexus.raiz)])
	return OK


func _process(_delta: float) -> void:
	while _tcp.is_connection_available():
		var peer: StreamPeer = _tcp.take_connection()
		var origen := (peer as StreamPeerTCP).get_connected_host()
		if _tls:
			var cifrada := StreamPeerTLS.new()
			if cifrada.accept_stream(peer, _tls) != OK:
				(peer as StreamPeerTCP).disconnect_from_host()
				continue
			peer = cifrada
		_conexiones.append({"peer": peer, "datos": PackedByteArray(), "desde": Time.get_ticks_msec(), "origen": origen})
	for c in _conexiones.duplicate():
		var peer = c["peer"]  # StreamPeerTCP o StreamPeerTLS: mismas funciones
		peer.poll()
		var estado: int = peer.get_status()
		# STATUS_CONNECTED vale 2 en los dos; 1 es "conectando" / "negociando el cifrado".
		var esperando: bool = estado == 1 and Time.get_ticks_msec() - int(c["desde"]) <= ESPERA_CONEXION_MS
		if esperando:
			continue
		if estado != StreamPeerTCP.STATUS_CONNECTED or Time.get_ticks_msec() - int(c["desde"]) > ESPERA_CONEXION_MS:
			_cerrar(peer)
			_conexiones.erase(c)
			continue
		var disponibles: int = peer.get_available_bytes()
		if disponibles > 0:
			var r: Array = peer.get_partial_data(disponibles)
			if r[0] == OK:
				c["datos"] = (c["datos"] as PackedByteArray) + (r[1] as PackedByteArray)
		var pedido := _leer_pedido(c["datos"])
		if pedido.is_empty():
			if (c["datos"] as PackedByteArray).size() > MAX_CUERPO + 8192:
				_responder(peer, 413, {"ok": false, "motivo": "Pedido demasiado grande."})
				_conexiones.erase(c)
			continue
		pedido["origen"] = c.get("origen", "")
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
			var r := Nexus.entrar(str(d.get("nombre", "")), str(d.get("contrasena", "")), bool(d.get("confiar", false)),
				_mundo_pedido(d), str(d.get("cuenta", "")).left(400))
			print("[Nexus] Entrada de '%s': %s" % [d.get("nombre", ""), "aceptada" if r["ok"] else r["motivo"]])
			return [200, r]
		"/guardar", "/salir":
			var personaje: Variant = d.get("personaje")
			if not personaje is Dictionary or Nexus.sanear(personaje.duplicate(true)).is_empty() \
					or not Nexus.nombre_valido(str(personaje.get("nombre", ""))):
				return [400, {"ok": false, "motivo": "Personaje inválido."}]
			var limpio := Nexus.sanear(personaje.duplicate(true))
			var mundo := _mundo_pedido(d)
			if p["ruta"] == "/salir":
				var hacia := str(d.get("hacia", ""))
				if mundo == "" or (hacia != "" and not Nexus.mundo_valido(hacia)):
					return [400, {"ok": false, "motivo": "Mundo inválido."}]
				return [200, {"ok": Nexus.salir(limpio, mundo, hacia)}]
			return [200, {"ok": Nexus.guardar_personaje(limpio, mundo)}]
		"/latido":
			var id := str(d.get("id", ""))
			if not Nexus.mundo_valido(id):
				return [400, {"ok": false, "motivo": "Id de mundo inválido."}]
			Nexus.registrar_mundo(id, str(d.get("nombre", id)).left(80), str(d.get("ip", "")).left(64), int(d.get("puerto", 0)),
				str(p.get("origen", "127.0.0.1")), str(d.get("cert", "")))
			var jugadores: Variant = d.get("jugadores", [])
			if jugadores is Array and jugadores.size() <= 256:
				Nexus.renovar_sesiones(id, jugadores)
			return [200, {"ok": true, "mundos": Nexus.mundos_en_linea()}]
		"/quitar":
			Nexus.quitar_mundo(str(d.get("id", "")))
			return [200, {"ok": true}]
	return [404, {"ok": false, "motivo": "Ruta desconocida."}]


## Mundo que hace el pedido ("" si no lo dice o no es válido).
func _mundo_pedido(d: Dictionary) -> String:
	var mundo := str(d.get("mundo", ""))
	return mundo if Nexus.mundo_valido(mundo) else ""


func _responder(peer, codigo: int, datos: Dictionary) -> void:
	var cuerpo := JSON.stringify(datos).to_utf8_buffer()
	var textos := {200: "OK", 400: "Bad Request", 401: "Unauthorized", 404: "Not Found", 405: "Method Not Allowed", 413: "Payload Too Large"}
	var cabecera := "HTTP/1.1 %d %s\r\nContent-Type: application/json; charset=utf-8\r\nContent-Length: %d\r\nConnection: close\r\n\r\n" % [
		codigo, textos.get(codigo, "OK"), cuerpo.size()]
	peer.put_data(cabecera.to_utf8_buffer() + cuerpo)
	_cerrar(peer)


func _cerrar(peer) -> void:
	if peer is StreamPeerTLS:
		peer.disconnect_from_stream()
	else:
		peer.disconnect_from_host()
