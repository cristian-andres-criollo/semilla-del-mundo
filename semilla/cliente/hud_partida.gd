extends CanvasLayer
## La pantalla de la partida en el cliente (especificacion/partida.md): los textos del `hud` del mundo
## con sus marcas rellenadas, el marcador y el letrero grande de los anuncios. El servidor manda el
## mensaje «partida» cuando algo cambia; el reloj lo descuenta el cliente.

const Partida = preload("res://core/partida.gd")

const ESQUINAS := {
	"arriba_izquierda": [Control.PRESET_TOP_LEFT, HORIZONTAL_ALIGNMENT_LEFT],
	"arriba": [Control.PRESET_CENTER_TOP, HORIZONTAL_ALIGNMENT_CENTER],
	"arriba_derecha": [Control.PRESET_TOP_RIGHT, HORIZONTAL_ALIGNMENT_RIGHT],
	"abajo_izquierda": [Control.PRESET_BOTTOM_LEFT, HORIZONTAL_ALIGNMENT_LEFT],
	"abajo": [Control.PRESET_CENTER_BOTTOM, HORIZONTAL_ALIGNMENT_CENTER],
	"abajo_derecha": [Control.PRESET_BOTTOM_RIGHT, HORIZONTAL_ALIGNMENT_RIGHT],
}
const LETRA := {"chico": 14, "normal": 18, "grande": 26}
const MARGEN := 16.0
const ARRIBA := 150.0   # los textos de arriba a la izquierda van debajo de la barra de vida
const MAX_MARCADOR := 8

var mi_nombre := ""
var _def := {}                 # «partida» del mundo
var _estado := {}              # el último mensaje «partida»
var _recibido_ms := 0
var _elementos := []           # [{item, etiqueta}]
var _anuncio: Label
var _cada := 0.0


func preparar(def: Dictionary, nombre: String) -> void:
	name = "HudPartida"
	layer = 3
	_def = def
	mi_nombre = nombre
	var cajas := {}
	for item in def.get("hud", []):
		var lugar := str(item.get("lugar", "arriba_izquierda"))
		if not cajas.has(lugar):
			var caja := VBoxContainer.new()
			var esquina: Array = ESQUINAS[lugar]
			caja.set_anchors_and_offsets_preset(esquina[0], Control.PRESET_MODE_MINSIZE, int(MARGEN))
			caja.grow_horizontal = Control.GROW_DIRECTION_BOTH if lugar in ["arriba", "abajo"] \
				else (Control.GROW_DIRECTION_BEGIN if lugar.ends_with("derecha") else Control.GROW_DIRECTION_END)
			caja.grow_vertical = Control.GROW_DIRECTION_BEGIN if lugar.begins_with("abajo") else Control.GROW_DIRECTION_END
			if lugar == "arriba_izquierda":
				caja.position.y += ARRIBA
			caja.mouse_filter = Control.MOUSE_FILTER_IGNORE
			add_child(caja)
			cajas[lugar] = caja
		var etiqueta := Label.new()
		etiqueta.horizontal_alignment = ESQUINAS[lugar][1]
		etiqueta.add_theme_font_size_override("font_size", LETRA[str(item.get("tamano", "normal"))])
		etiqueta.add_theme_color_override("font_outline_color", Color.BLACK)
		etiqueta.add_theme_constant_override("outline_size", 6)
		cajas[lugar].add_child(etiqueta)
		_elementos.append({"item": item, "etiqueta": etiqueta})
	_anuncio = Label.new()
	_anuncio.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_anuncio.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_anuncio.grow_vertical = Control.GROW_DIRECTION_BOTH
	_anuncio.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_anuncio.add_theme_font_size_override("font_size", 44)
	_anuncio.add_theme_color_override("font_outline_color", Color.BLACK)
	_anuncio.add_theme_constant_override("outline_size", 12)
	_anuncio.modulate.a = 0.0
	add_child(_anuncio)
	_refrescar()


func actualizar(estado: Dictionary) -> void:
	_estado = estado
	_recibido_ms = Time.get_ticks_msec()
	_refrescar()


func anunciar(texto: String) -> void:
	if _anuncio == null:
		return
	_anuncio.text = texto
	_anuncio.modulate.a = 1.0
	var tween := _anuncio.create_tween()
	tween.tween_interval(3.0)
	tween.tween_property(_anuncio, "modulate:a", 0.0, 0.6)


func _process(delta: float) -> void:
	_cada -= delta
	if _cada <= 0.0:
		_cada = 0.25
		_refrescar()


## Los valores de las marcas para quien mira la pantalla.
func valores() -> Dictionary:
	var mi_equipo := ""
	var mis_puntos := 0
	for fila in _estado.get("tabla", []):
		if fila is Array and fila.size() >= 3 and str(fila[0]) == mi_nombre:
			mi_equipo = str(fila[1])
			mis_puntos = int(fila[2])
	var equipos: Dictionary = _estado.get("equipos", {})
	var v := {"puntos": mis_puntos, "equipo": _nombre_equipo(mi_equipo),
		"puntos_equipo": int(equipos.get(mi_equipo, 0)), "ronda": int(_estado.get("ronda", 1)),
		"tiempo": tiempo(), "jugadores": int(_estado.get("jugadores", 0))}
	for id in equipos:
		v["equipo." + str(id)] = int(equipos[id])
	var variables: Dictionary = _estado.get("variables", {})
	for n in variables:
		v["mundo." + str(n)] = variables[n]
	return v


## Segundos que quedan (-1 = sin tiempo), descontando lo que pasó desde el último mensaje.
func tiempo() -> float:
	var queda := float(_estado.get("queda", -1.0))
	if queda < 0.0:
		return -1.0
	return maxf(0.0, queda - (Time.get_ticks_msec() - _recibido_ms) / 1000.0)


## Lo que se ve ahora, en orden (para las pruebas y el diagnóstico).
func textos() -> PackedStringArray:
	var salida := PackedStringArray()
	for e in _elementos:
		salida.append((e["etiqueta"] as Label).text)
	return salida


func _refrescar() -> void:
	var v := valores()
	for e in _elementos:
		var item: Dictionary = e["item"]
		var etiqueta: Label = e["etiqueta"]
		etiqueta.text = _marcador() if item.get("marcador", false) else Partida.rellenar(str(item.get("texto", "")), v)


func _marcador() -> String:
	var lineas := PackedStringArray()
	var equipos: Dictionary = _estado.get("equipos", {})
	if not _def.get("equipos", []).is_empty():
		for e in _def["equipos"]:
			lineas.append("%s: %d" % [e["nombre"], int(equipos.get(str(e["id"]), 0))])
	else:
		for fila in _estado.get("tabla", []).slice(0, MAX_MARCADOR):
			lineas.append("%s: %d" % [fila[0], int(fila[2])])
	if _estado.get("estado", "") == "fin":
		var g := str(_estado.get("ganador", ""))
		lineas.append("¡Empate!" if g == "empate" else "Gana: " + (_nombre_equipo(g) if _nombre_equipo(g) != "" else g))
	return "\n".join(lineas)


func _nombre_equipo(id: String) -> String:
	for e in _def.get("equipos", []):
		if str(e["id"]) == id:
			return str(e["nombre"])
	return ""
