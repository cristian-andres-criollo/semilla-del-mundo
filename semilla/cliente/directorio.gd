extends Node
## Explorar mundos: pide la red de la Semilla a un índice (especificacion/red.md: todas las Semillas que se
## anunciaron, con su reputación) o, si ese Nexus no es un índice, el directorio público de esa Semilla
## (especificacion/federacion.md, «El directorio público»), y lo ordena para el menú.
##
## Solo hace falta confiar en UN Nexus: su directorio trae también los mundos de
## sus Semillas amigas, cada uno con su certificado, así el jugador puede entrar
## en cualquiera verificándolo. El certificado del Nexus es el de --directorio-cert
## o, si no, los de user://tls/confianza.crt (como los mundos).

const Certificados = preload("res://red/certificados.gd")

## Dónde se recuerda la última dirección del directorio.
const RECUERDO := "user://directorio.txt"
const ESPERA := 8.0
const MAX_MUNDOS := 200

## Llegó el directorio: lista de {destino, nombre, semilla, nombre_semilla, ip, puerto, jugadores, cert}.
signal listo(mundos: Array)
signal fallo(motivo: String)

var _http: HTTPRequest
var _url := ""
var _ruta := ""


## Pide el directorio a `url` (https://IP:PUERTO del Nexus).
func pedir(url: String, cert_nexus := "") -> void:
	url = url.strip_edges().trim_suffix("/")
	if not (url.begins_with("https://") or url.begins_with("http://")):
		fallo.emit("La dirección del directorio debe empezar por https:// (la del Nexus, p. ej. https://203.0.113.5:7800).")
		return
	recordar(url)
	if _http:
		_http.queue_free()
	_http = HTTPRequest.new()
	_http.timeout = ESPERA
	add_child(_http)
	if url.begins_with("https://"):
		var tls := _confianza(cert_nexus)
		if tls == null:
			fallo.emit("No hay certificado del Nexus: pídele el .crt a su dueño y cópialo a %s (o usa --directorio-cert)." % [
				ProjectSettings.globalize_path(Certificados.CONFIANZA)])
			return
		_http.set_tls_options(tls)
	_http.request_completed.connect(_al_responder)
	_url = url
	_pedir_ruta("/red")   # primero la red (si es un índice); si no, su directorio


func _pedir_ruta(ruta: String) -> void:
	_ruta = ruta
	print("[Directorio] Pidiendo %s a %s ..." % ["la red de la Semilla" if ruta == "/red" else "los mundos", _url])
	if _http.request(_url + ruta) != OK:
		fallo.emit("No se pudo pedir el directorio a %s." % _url)


func _confianza(cert_nexus: String) -> TLSOptions:
	var pem := ""
	var rutas := [cert_nexus] if cert_nexus != "" else [Certificados.CONFIANZA]
	for ruta in rutas:
		if FileAccess.file_exists(ruta):
			pem += FileAccess.get_file_as_string(ruta).strip_edges() + "\n"
	var cert := X509Certificate.new()
	if pem.strip_edges() == "" or cert.load_from_string(pem) != OK:
		return null
	return TLSOptions.client(cert, Certificados.NOMBRE_COMUN)


func _al_responder(resultado: int, codigo: int, _cabeceras: PackedStringArray, cuerpo: PackedByteArray) -> void:
	if resultado != HTTPRequest.RESULT_SUCCESS:
		fallo.emit("El Nexus no responde%s." % (" (¿certificado equivocado?)" if resultado == HTTPRequest.RESULT_TLS_HANDSHAKE_ERROR else ""))
		return
	if codigo == 404 and _ruta == "/red":
		_pedir_ruta("/directorio")   # no es un índice: su directorio
		return
	if codigo == 404:
		fallo.emit("Esa Semilla no tiene directorio público.")
		return
	var d: Variant = JSON.parse_string(cuerpo.get_string_from_utf8())
	if codigo != 200 or not d is Dictionary or not d.get("formato") in ["semilla-directorio", "semilla-red"]:
		fallo.emit("La respuesta no es un directorio de la Semilla.")
		return
	var mundos := leer(d)
	print("[Directorio] %d mundos en línea en %d Semillas." % [mundos.size(), _semillas(mundos)])
	for m in mundos:
		print("[Directorio]   %s (%s) en «%s», %s:%d, %d jugadores%s" % [m["nombre"], m["destino"], m["nombre_semilla"], m["ip"], m["puerto"],
			m["jugadores"], ", reputación %d/100" % m["reputacion"] if m["reputacion"] >= 0 else ""])
	listo.emit(mundos)


## Los mundos del directorio (los de la Semilla y los de sus amigas) o de la red (todas las Semillas, de la mejor
## reputación a la peor), revisados: lo que no tiene la forma esperada se descarta. En la red, cada mundo lleva la
## `reputacion` (0 a 100) de su Semilla; en un directorio, -1.
static func leer(d: Dictionary) -> Array:
	var mundos := []
	var es_red: bool = d.get("formato") == "semilla-red"
	var semillas: Array = [] if es_red else [d]
	if d.get("semillas") is Array:
		semillas.append_array(d["semillas"])
	for s in semillas:
		if not s is Dictionary or not s.get("mundos") is Array:
			continue
		var id_semilla := str(s.get("id", ""))
		for m in s["mundos"]:
			if mundos.size() >= MAX_MUNDOS:
				return mundos
			if not m is Dictionary or not m.get("ip") is String or not (m.get("puerto") is float or m.get("puerto") is int):
				continue
			var puerto := int(m["puerto"])
			if puerto < 1 or puerto > 65535 or str(m["ip"]).strip_edges() == "":
				continue
			var cert := str(m.get("cert", ""))
			mundos.append({
				"destino": str(m.get("destino", "%s@%s" % [m.get("id", ""), id_semilla])).left(70),
				"nombre": str(m.get("nombre", m.get("id", "?"))).left(80),
				"semilla": id_semilla.left(32),
				"nombre_semilla": str(s.get("nombre", id_semilla)).left(80),
				"ip": str(m["ip"]).strip_edges().left(64),
				"puerto": puerto,
				"jugadores": maxi(0, int(m.get("jugadores", 0))) if (m.get("jugadores") is float or m.get("jugadores") is int) else 0,
				"cert": cert if cert.length() <= 8192 and cert.contains("BEGIN CERTIFICATE") else "",
				"reputacion": clampi(int(s.get("reputacion", 0)), 0, 100) if es_red and (s.get("reputacion") is float or s.get("reputacion") is int) else -1,
			})
	return mundos


static func _semillas(mundos: Array) -> int:
	var vistas := {}
	for m in mundos:
		vistas[m["semilla"]] = true
	return vistas.size()


static func recordar(url: String) -> void:
	var f := FileAccess.open(RECUERDO, FileAccess.WRITE)
	if f:
		f.store_string(url)


static func recordado() -> String:
	return FileAccess.get_file_as_string(RECUERDO).strip_edges() if FileAccess.file_exists(RECUERDO) else ""
