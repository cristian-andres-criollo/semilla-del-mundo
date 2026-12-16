extends RefCounted
## La partida en el servidor (especificacion/partida.md): equipos, puntos y rondas. El Cardinal
## (cardinal/cardinal.gd) le avisa quién entra y sale, los puntos que dan los eventos y el paso del
## tiempo; ella decide cuándo empieza y termina cada ronda y quién gana. Es lo mismo que hace
## servidor/cardinal/src/juego.rs (casos compartidos en especificacion/casos_partida.json).

const Partida = preload("res://core/partida.gd")

var activa := false            # el mundo tiene «partida»
var equipos: Array = []        # ids, en orden
var nombres_equipo := {}       # id -> nombre
var duracion_s := 0.0          # 0 = sin tiempo
var objetivo := 0              # puntos_para_ganar (0 = sin objetivo)
var espera_s := 8.0
var reiniciar := true
var con_rondas := false

var ronda := 1
var estado := "jugando"        # o "fin"
var ganador := ""
var ganador_equipo := 0        # 1..8 (posición en equipos) o 0
var _fin_ms := -1              # cuándo termina la ronda (-1 = sin tiempo)
var _proxima_ms := -1          # cuándo empieza la siguiente (en «fin»)
var equipo_de := {}            # nombre del jugador -> id de equipo
var puntos := {}               # nombre -> puntos
var puntos_equipo := {}        # id -> puntos


func _init(datos: Dictionary) -> void:
	var p: Variant = datos.get("partida")
	if not p is Dictionary:
		return
	activa = true
	for e in p.get("equipos", []):
		equipos.append(str(e["id"]))
		nombres_equipo[str(e["id"])] = str(e["nombre"])
		puntos_equipo[str(e["id"])] = 0
	var r: Variant = p.get("rondas")
	if r is Dictionary:
		con_rondas = true
		duracion_s = float(r.get("duracion", 0.0))
		objetivo = int(r.get("puntos_para_ganar", 0))
		espera_s = float(r.get("espera", 8.0))
		reiniciar = bool(r.get("reiniciar", true))


## Arranca la primera ronda (el reloj empieza ahora).
func empezar(ahora_ms: int) -> void:
	estado = "jugando"
	ganador = ""
	ganador_equipo = 0
	_fin_ms = ahora_ms + int(duracion_s * 1000.0) if con_rondas and duracion_s > 0.0 else -1


## Un jugador entra: si hay equipos, va al que tiene menos jugadores.
func entrar(nombre: String) -> void:
	puntos[nombre] = int(puntos.get(nombre, 0))
	if not equipos.is_empty() and not equipo_de.has(nombre):
		var conteo := {}
		for n in equipo_de:
			conteo[equipo_de[n]] = int(conteo.get(equipo_de[n], 0)) + 1
		equipo_de[nombre] = Partida.reparto(equipos, conteo)


func salir(nombre: String) -> void:
	puntos.erase(nombre)
	equipo_de.erase(nombre)


func equipo(nombre: String) -> String:
	return str(equipo_de.get(nombre, ""))


func poner_equipo(nombre: String, id: String) -> void:
	if id in equipos:
		equipo_de[nombre] = id


## Suma puntos al jugador y a su equipo. Devuelve true si con eso se llegó al objetivo.
func sumar(nombre: String, cantidad: int) -> bool:
	if estado != "jugando":
		return false
	puntos[nombre] = int(puntos.get(nombre, 0)) + cantidad
	var e := equipo(nombre)
	if e != "":
		puntos_equipo[e] = int(puntos_equipo.get(e, 0)) + cantidad
	if objetivo <= 0 or not con_rondas:
		return false
	return (int(puntos_equipo.get(e, 0)) if e != "" else int(puntos[nombre])) >= objetivo


## Termina la ronda: decide quién gana. Devuelve false si no había ronda en juego.
func terminar(ahora_ms: int) -> bool:
	if estado != "jugando" or not con_rondas:
		return false
	estado = "fin"
	ganador = Partida.ganador(puntos_equipo if not equipos.is_empty() else puntos)
	ganador_equipo = equipos.find(ganador) + 1 if ganador in equipos else 0
	_proxima_ms = ahora_ms + int(espera_s * 1000.0)
	return true


## El paso del tiempo: "terminar" si se acabó el tiempo, "empezar" si toca la siguiente ronda, o "".
func tic(ahora_ms: int) -> String:
	if not con_rondas:
		return ""
	if estado == "jugando" and _fin_ms >= 0 and ahora_ms >= _fin_ms:
		return "terminar"
	if estado == "fin" and ahora_ms >= _proxima_ms:
		return "empezar"
	return ""


## La ronda siguiente: si «reiniciar», los puntos vuelven a 0.
func siguiente(ahora_ms: int) -> void:
	ronda += 1
	if reiniciar:
		for n in puntos:
			puntos[n] = 0
		for e in puntos_equipo:
			puntos_equipo[e] = 0
	empezar(ahora_ms)


## Segundos que quedan de la ronda (-1 = sin tiempo).
func queda(ahora_ms: int) -> float:
	if estado == "fin":
		return maxf(0.0, (_proxima_ms - ahora_ms) / 1000.0)
	return -1.0 if _fin_ms < 0 else maxf(0.0, (_fin_ms - ahora_ms) / 1000.0)


## Lo que se manda a los jugadores (mensaje «partida»), sin «queda» (que cambia siempre).
func mensaje(variables: Dictionary) -> Dictionary:
	var tabla := []
	for n in puntos:
		tabla.append([n, equipo(n), int(puntos[n])])
	tabla.sort_custom(func(a: Array, b: Array) -> bool: return a[2] > b[2] or (a[2] == b[2] and a[0] < b[0]))
	return {"estado": estado, "ronda": ronda, "equipos": puntos_equipo.duplicate(),
		"tabla": tabla.slice(0, Partida.MAX_TABLA), "ganador": ganador if estado == "fin" else "", "variables": variables}
