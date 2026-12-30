extends Node
## El puente de sentidos (S30, especificacion/sentidos.md): un protocolo local por UDP para que cualquier
## dispositivo (un traje con vibración, un guante, una caminadora, un lector de señales del cuerpo… o un aparato de
## inmersión del futuro) mande lo que hace el jugador y reciba lo que debería sentir, sin tocar el motor. Solo
## acepta paquetes de esta misma máquina (127.0.0.1).
##
## Dispositivo → juego (JSON, un mensaje por paquete):
##   {"t": "hola", "dispositivo": "nombre", "quiere": ["golpe", "vida", ...]}     se presenta (y elige estímulos)
##   {"t": "mover", "x": -1..1, "y": -1..1, "mundo": false}  movimiento (y- = adelante; "mundo": true = ya en el mundo)
##   {"t": "saltar", "valor": true}                           sostener el salto
##   {"t": "accion", "nombre": "atacar"}                      una acción suelta (las de la capa de entrada)
##   {"t": "adios"}
## Juego → dispositivo: {"t": "hola", "version": 1, "estimulos": [...], "acciones": [...]} y luego cada estímulo
## {"t": "golpe", "cantidad": 7, "vida": 93, "vida_max": 100} … como los de la capa de sentidos.

const VERSION := 1
const PUERTO_POR_DEFECTO := 47800
const SIN_SENAL_S := 5.0   # sin paquetes en tanto tiempo, el movimiento vuelve a cero

var puerto := PUERTO_POR_DEFECTO
var _udp := PacketPeerUDP.new()
var _dispositivo := ""   # "ip:puerto" del dispositivo presentado
var _quiere: Array = []
var _mover := Vector2.ZERO
var _mundo := false
var _saltar := false
var _ultimo := 0.0
var entrada: Node        # la capa de entrada (para las acciones sueltas)
var nombre_dispositivo := ""


## Abre el puerto. Devuelve "" o el problema.
func abrir(p: int) -> String:
	puerto = p
	if _udp.bind(puerto, "127.0.0.1") != OK:
		return "no se pudo abrir el puerto %d del puente de sentidos" % puerto
	print("[Puente] Esperando dispositivos en 127.0.0.1:%d (especificacion/sentidos.md)." % puerto)
	return ""


func _process(_delta: float) -> void:
	while _udp.get_available_packet_count() > 0:
		var datos := _udp.get_packet()
		var ip := _udp.get_packet_ip()
		var origen := "%s:%d" % [ip, _udp.get_packet_port()]
		if ip != "127.0.0.1":
			continue
		var m: Variant = JSON.parse_string(datos.get_string_from_utf8())
		if m is Dictionary:
			_atender(m, ip, _udp.get_packet_port(), origen)
	if _ultimo > 0.0 and Time.get_ticks_msec() / 1000.0 - _ultimo > SIN_SENAL_S:
		_mover = Vector2.ZERO
		_saltar = false


func _atender(m: Dictionary, ip: String, p: int, origen: String) -> void:
	_ultimo = Time.get_ticks_msec() / 1000.0
	match str(m.get("t", "")):
		"hola":
			_dispositivo = origen
			nombre_dispositivo = str(m.get("dispositivo", "dispositivo")).left(40)
			var quiere: Variant = m.get("quiere")
			_quiere = quiere.filter(func(x: Variant) -> bool: return str(x) in Sentidos.ESTIMULOS) if quiere is Array else Sentidos.ESTIMULOS.duplicate()
			_udp.set_dest_address(ip, p)
			_enviar({"t": "hola", "version": VERSION, "estimulos": _quiere, "acciones": Entrada.ACCIONES})
			# Cómo está ahora (vida, nivel, posición), para empezar.
			if Sentidos.actual:
				for tipo in Sentidos.actual.ultimo:
					sentir(tipo, Sentidos.actual.ultimo[tipo])
			print("[Puente] Se conectó «%s» (%s); recibe: %s." % [nombre_dispositivo, origen, ", ".join(_quiere)])
		"mover":
			_mover = Vector2(clampf(float(m.get("x", 0.0)), -1.0, 1.0), clampf(float(m.get("y", 0.0)), -1.0, 1.0))
			_mundo = m.get("mundo", false) == true
		"saltar":
			_saltar = m.get("valor", true) == true
		"accion":
			if entrada:
				entrada.accion(str(m.get("nombre", "")))
		"adios":
			print("[Puente] Se desconectó «%s»." % nombre_dispositivo)
			_dispositivo = ""
			_mover = Vector2.ZERO
			_saltar = false


func _enviar(m: Dictionary) -> void:
	if _dispositivo != "":
		_udp.put_packet(JSON.stringify(m).to_utf8_buffer())


## Fuente de la capa de entrada.
func leer() -> Dictionary:
	if _dispositivo == "":
		return {}
	return {"mover_mundo" if _mundo else "mover": _mover, "saltar": _saltar}


## Salida de la capa de sentidos.
func sentir(tipo: String, datos: Dictionary) -> void:
	if _dispositivo == "" or not tipo in _quiere:
		return
	var m := datos.duplicate()
	m["t"] = tipo
	_enviar(m)


func _exit_tree() -> void:
	_udp.close()


const Sentidos = preload("res://cliente/sentidos/sentidos.gd")
const Entrada = preload("res://cliente/sentidos/entrada.gd")
