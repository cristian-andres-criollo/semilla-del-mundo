extends Node
## UPnP propio (el motor Semilla no trae el módulo «upnp» de Godot): le pide al router de
## casa que abra el puerto del mundo, para que entren desde internet sin configurar nada.
##
##   1. SSDP: un M-SEARCH por UDP (multidifusión 239.255.255.250:1900) busca el router.
##   2. HTTP: lee la descripción del router y encuentra su servicio WANIPConnection.
##   3. SOAP: GetExternalIPAddress (la IP pública) y AddPortMapping (abre el puerto).
##   Al detener, DeletePortMapping lo cierra.
##
## Todo corre en un hilo (no congela el juego). Resultado por la señal `terminado`:
##   {ok: true, ip_publica, puerto, router} o {ok: false, motivo}.
## --upnp-ssdp=IP:PUERTO manda la búsqueda a esa dirección (pruebas con un router falso);
## --sin-upnp no lo intenta.

signal terminado(resultado: Dictionary)

const SSDP := "239.255.255.250:1900"
const BUSCAR := ["urn:schemas-upnp-org:device:InternetGatewayDevice:1", "urn:schemas-upnp-org:device:InternetGatewayDevice:2",
	"urn:schemas-upnp-org:service:WANIPConnection:1", "upnp:rootdevice"]
const SERVICIOS := ["urn:schemas-upnp-org:service:WANIPConnection:2", "urn:schemas-upnp-org:service:WANIPConnection:1",
	"urn:schemas-upnp-org:service:WANPPPConnection:1"]
const ESPERA_SSDP_MS := 3000
const ESPERA_HTTP_MS := 4000
const DESCRIPCION := "Semilla del Mundo"

var destino_ssdp := SSDP
var _hilo: Thread
var _abierto := {}   # {control, servicio, puerto} del puerto que abrimos (para cerrarlo)


## Empieza a abrir `puerto` (TCP) en el router. El resultado llega por `terminado`.
func abrir(puerto: int) -> void:
	if _hilo and _hilo.is_alive():
		return
	if _hilo:
		_hilo.wait_to_finish()
	_hilo = Thread.new()
	_hilo.start(_trabajo.bind(puerto))


func _trabajo(puerto: int) -> void:
	var r := abrir_ahora(puerto)
	_terminar.call_deferred(r)


func _terminar(r: Dictionary) -> void:
	if _hilo:
		_hilo.wait_to_finish()
		_hilo = null
	if r.get("ok", false):
		print("[UPnP] Puerto %d abierto en el router (%s). IP pública: %s" % [r["puerto"], r["router"], r["ip_publica"]])
	else:
		print("[UPnP] No se pudo abrir el puerto: %s" % r["motivo"])
	terminado.emit(r)


## Lo mismo, sin hilo (bloquea): para el hilo y para las pruebas.
func abrir_ahora(puerto: int) -> Dictionary:
	var ubicacion := descubrir()
	if ubicacion == "":
		return {"ok": false, "motivo": "no se encontró un router con UPnP (puede estar apagado en el router)"}
	var desc := _http("GET", ubicacion, "", {})
	if desc["codigo"] != 200:
		return {"ok": false, "motivo": "el router no entregó su descripción (%s)" % desc["codigo"]}
	var servicio := servicio_wan(desc["cuerpo"], ubicacion)
	if servicio.is_empty():
		return {"ok": false, "motivo": "el router no ofrece abrir puertos (sin WANIPConnection)"}
	var local := ip_hacia(_host_de(ubicacion))
	var r := soap(servicio, "AddPortMapping", [["NewRemoteHost", ""], ["NewExternalPort", str(puerto)],
		["NewProtocol", "TCP"], ["NewInternalPort", str(puerto)], ["NewInternalClient", local],
		["NewEnabled", "1"], ["NewPortMappingDescription", DESCRIPCION], ["NewLeaseDuration", "0"]])
	if r["codigo"] != 200:
		return {"ok": false, "motivo": "el router no quiso abrir el puerto %d (%s)" % [puerto, _error_soap(r)]}
	_abierto = {"servicio": servicio, "puerto": puerto}
	var ip := soap(servicio, "GetExternalIPAddress", [])
	var publica := _valor_xml(ip["cuerpo"], "NewExternalIPAddress") if ip["codigo"] == 200 else ""
	return {"ok": true, "puerto": puerto, "ip_publica": publica if publica != "" else "(desconocida)",
		"router": _host_de(ubicacion), "ip_local": local}


## Cierra el puerto que abrimos (al dejar de publicar).
func cerrar() -> void:
	if _hilo:
		_hilo.wait_to_finish()
		_hilo = null
	if _abierto.is_empty():
		return
	var r := soap(_abierto["servicio"], "DeletePortMapping", [["NewRemoteHost", ""],
		["NewExternalPort", str(_abierto["puerto"])], ["NewProtocol", "TCP"]])
	print("[UPnP] Puerto %d cerrado en el router%s." % [_abierto["puerto"], "" if r["codigo"] == 200 else " (el router no respondió)"])
	_abierto = {}


func _notification(que: int) -> void:
	if que == NOTIFICATION_PREDELETE:
		cerrar()


# --- Pasos ------------------------------------------------------------------------

## SSDP: devuelve la URL de la descripción del router (LOCATION) o "".
func descubrir() -> String:
	var udp := PacketPeerUDP.new()
	if udp.bind(0) != OK:
		return ""
	var partes := destino_ssdp.rsplit(":", true, 1)
	udp.set_broadcast_enabled(true)
	udp.set_dest_address(partes[0], int(partes[1]))
	for st in BUSCAR:
		var pedido := "M-SEARCH * HTTP/1.1\r\nHOST: 239.255.255.250:1900\r\nMAN: \"ssdp:discover\"\r\nMX: 2\r\nST: %s\r\n\r\n" % st
		udp.put_packet(pedido.to_utf8_buffer())
	var hasta := Time.get_ticks_msec() + ESPERA_SSDP_MS
	while Time.get_ticks_msec() < hasta:
		while udp.get_available_packet_count() > 0:
			var respuesta := udp.get_packet().get_string_from_utf8()
			var ubicacion := _cabecera(respuesta, "location")
			if ubicacion.begins_with("http://"):
				udp.close()
				return ubicacion
		OS.delay_msec(30)
	udp.close()
	return ""


## Del XML de descripción: {control (URL completa), tipo} del servicio para abrir puertos.
static func servicio_wan(xml: String, ubicacion: String) -> Dictionary:
	var base := _valor_xml(xml, "URLBase")
	if base == "":
		base = ubicacion.substr(0, ubicacion.find("/", 7)) if ubicacion.find("/", 7) > 0 else ubicacion
	for tipo in SERVICIOS:
		var i := xml.find("<serviceType>%s</serviceType>" % tipo)
		if i < 0:
			continue
		var fin := xml.find("</service>", i)
		var bloque := xml.substr(i, fin - i if fin > i else -1)
		var control := _valor_xml(bloque, "controlURL")
		if control == "":
			continue
		if not control.begins_with("http"):
			control = base.trim_suffix("/") + ("/" if not control.begins_with("/") else "") + control
		return {"control": control, "tipo": tipo}
	return {}


func soap(servicio: Dictionary, accion: String, argumentos: Array) -> Dictionary:
	var cuerpo := "<?xml version=\"1.0\"?>\r\n<s:Envelope xmlns:s=\"http://schemas.xmlsoap.org/soap/envelope/\" " + \
		"s:encodingStyle=\"http://schemas.xmlsoap.org/soap/encoding/\"><s:Body><u:%s xmlns:u=\"%s\">" % [accion, servicio["tipo"]]
	for a in argumentos:
		cuerpo += "<%s>%s</%s>" % [a[0], str(a[1]).xml_escape(), a[0]]
	cuerpo += "</u:%s></s:Body></s:Envelope>\r\n" % accion
	return _http("POST", servicio["control"], cuerpo, {
		"Content-Type": "text/xml; charset=\"utf-8\"", "SOAPAction": "\"%s#%s\"" % [servicio["tipo"], accion]})


## La IP de esta PC que llega a `host` (la de la misma red que el router).
static func ip_hacia(host: String) -> String:
	var mejor := ""
	var prefijo := host.substr(0, host.rfind("."))
	for ip in IP.get_local_addresses():
		if ip.contains(":"):
			continue
		if ip.begins_with(prefijo + "."):
			return ip
		if mejor == "" and not ip.begins_with("127."):
			mejor = ip
	return mejor if mejor != "" else "127.0.0.1"


# --- HTTP y XML mínimos ---------------------------------------------------------

func _http(metodo: String, url: String, cuerpo: String, cabeceras: Dictionary) -> Dictionary:
	var sin := url.trim_prefix("http://")
	var barra := sin.find("/")
	var anfitrion := sin.substr(0, barra) if barra >= 0 else sin
	var ruta := sin.substr(barra) if barra >= 0 else "/"
	var host := anfitrion
	var puerto := 80
	if anfitrion.contains(":"):
		host = anfitrion.split(":")[0]
		puerto = int(anfitrion.split(":")[1])
	var c := HTTPClient.new()
	if c.connect_to_host(host, puerto) != OK:
		return {"codigo": 0, "cuerpo": ""}
	var hasta := Time.get_ticks_msec() + ESPERA_HTTP_MS
	while c.get_status() in [HTTPClient.STATUS_CONNECTING, HTTPClient.STATUS_RESOLVING]:
		c.poll()
		if Time.get_ticks_msec() > hasta:
			return {"codigo": 0, "cuerpo": ""}
		OS.delay_msec(10)
	if c.get_status() != HTTPClient.STATUS_CONNECTED:
		return {"codigo": 0, "cuerpo": ""}
	var lista := PackedStringArray(["Host: " + anfitrion, "Connection: close"])
	for k in cabeceras:
		lista.append("%s: %s" % [k, cabeceras[k]])
	var m := HTTPClient.METHOD_POST if metodo == "POST" else HTTPClient.METHOD_GET
	if c.request(m, ruta, lista, cuerpo) != OK:
		return {"codigo": 0, "cuerpo": ""}
	while c.get_status() == HTTPClient.STATUS_REQUESTING:
		c.poll()
		if Time.get_ticks_msec() > hasta:
			return {"codigo": 0, "cuerpo": ""}
		OS.delay_msec(10)
	var datos := PackedByteArray()
	var codigo := c.get_response_code()
	while c.get_status() == HTTPClient.STATUS_BODY:
		c.poll()
		var trozo := c.read_response_body_chunk()
		if trozo.is_empty():
			OS.delay_msec(5)
		datos.append_array(trozo)
		if Time.get_ticks_msec() > hasta or datos.size() > 256 * 1024:
			break
	c.close()
	return {"codigo": codigo, "cuerpo": datos.get_string_from_utf8()}


static func _cabecera(texto: String, nombre: String) -> String:
	for linea in texto.split("\r\n"):
		var dos := linea.split(":", true, 1)
		if dos.size() == 2 and dos[0].strip_edges().to_lower() == nombre:
			return dos[1].strip_edges()
	return ""


static func _valor_xml(xml: String, etiqueta: String) -> String:
	var r := RegEx.create_from_string("<(?:[A-Za-z0-9_]+:)?%s>([^<]*)</(?:[A-Za-z0-9_]+:)?%s>" % [etiqueta, etiqueta])
	var m := r.search(xml)
	return m.get_string(1).strip_edges() if m else ""


static func _host_de(url: String) -> String:
	return url.trim_prefix("http://").split("/")[0].split(":")[0]


static func _error_soap(r: Dictionary) -> String:
	var desc := _valor_xml(r["cuerpo"], "errorDescription")
	var codigo := _valor_xml(r["cuerpo"], "errorCode")
	return ("error %s: %s" % [codigo, desc]) if codigo != "" else "código HTTP %d" % r["codigo"]
