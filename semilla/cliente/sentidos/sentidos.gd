extends Node
## La capa de sentidos (S30, especificacion/sentidos.md): lo que pasa en el juego y el jugador debería **sentir**
## (un golpe, la vida que baja, subir de nivel, un aviso, dónde está) se reparte a las salidas enchufadas —la
## vibración del mando, la de los mandos del visor, el puente para dispositivos externos— sin que el juego sepa
## cuáles hay. La imagen y el sonido los sigue dando el motor; esto es lo demás.
##
## Una salida es cualquier objeto con:
##   func sentir(tipo: String, datos: Dictionary) -> void
## Estímulos: golpe {cantidad, vida, vida_max}, vida {vida, vida_max}, nivel {nivel}, mensaje {texto},
## anuncio {texto}, posicion {pos: [x, y, z], giro} (5 por segundo).

const ESTIMULOS := ["golpe", "vida", "nivel", "mensaje", "anuncio", "posicion"]

static var actual: Node = null

var _salidas := {}
var cuantos := {}   # estímulo -> cuántas veces se emitió (para las pruebas)
## El último valor de los estímulos que son un estado (vida, nivel, posición): una salida que llega tarde
## (un dispositivo que se conecta al puente) los recibe al empezar.
var ultimo := {}
const ESTADOS := ["vida", "nivel", "posicion"]


func _enter_tree() -> void:
	actual = self


func _exit_tree() -> void:
	if actual == self:
		actual = null


func enchufar(nombre: String, salida: Object) -> void:
	_salidas[nombre] = salida


func desenchufar(nombre: String) -> void:
	_salidas.erase(nombre)


func salidas() -> Array:
	return _salidas.keys()


## Reparte un estímulo a todas las salidas.
func emitir(tipo: String, datos := {}) -> void:
	if not tipo in ESTIMULOS:
		return
	cuantos[tipo] = int(cuantos.get(tipo, 0)) + 1
	if tipo in ESTADOS:
		ultimo[tipo] = datos.duplicate()
	for nombre in _salidas:
		var s: Object = _salidas[nombre]
		if s != null and is_instance_valid(s) and s.has_method("sentir"):
			s.sentir(tipo, datos)


## Atajo para el resto del juego: emite si la capa existe (en el servidor no existe).
static func sentir(tipo: String, datos := {}) -> void:
	if actual != null:
		actual.emitir(tipo, datos)


## Vibración del mando: un golpe sacude según su fuerza.
class VibracionMando extends RefCounted:
	func sentir(tipo: String, datos: Dictionary) -> void:
		if tipo != "golpe" or Input.get_connected_joypads().is_empty():
			return
		var fuerza := clampf(float(datos.get("cantidad", 0)) / maxf(1.0, float(datos.get("vida_max", 100))) * 4.0, 0.2, 1.0)
		Input.start_joy_vibration(Input.get_connected_joypads()[0], fuerza * 0.6, fuerza, 0.25)


## Vibración de los mandos del visor (cliente/vr.gd).
class VibracionVisor extends RefCounted:
	var vr: Node

	func sentir(tipo: String, datos: Dictionary) -> void:
		if vr == null or not is_instance_valid(vr) or not vr.has_method("vibrar"):
			return
		if tipo == "golpe":
			vr.vibrar(clampf(float(datos.get("cantidad", 0)) / maxf(1.0, float(datos.get("vida_max", 100))) * 4.0, 0.2, 1.0), 0.2)
		elif tipo == "nivel":
			vr.vibrar(0.5, 0.5)
