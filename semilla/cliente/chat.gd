extends CanvasLayer
## Interfaz de chat y grupo del jugador local.
##   [Enter]  abre el cuadro para escribir (Enter envía, Esc cancela).
##   El historial muestra cada canal con su color.
##   El panel de grupo muestra a los compañeros con su nivel y su vida.
## No decide nada: solo envía el texto (señal "enviar") y muestra lo que
## Cardinal le manda.

signal enviar(texto: String)

const MAX_LINEAS := 60
const COLORES := {
	"general": Color("#ffffff"),
	"grupo": Color("#7fd4ff"),
	"privado_de": Color("#e7a6ff"),
	"privado_a": Color("#e7a6ff"),
	"sistema": Color("#ffd98a"),
}

var _historial: RichTextLabel
var _entrada: LineEdit
var _panel_grupo: PanelContainer
var _lista_grupo: Label
var _grupo := PackedStringArray()
var _lider := ""
var _espera_grupo := 0.0
var _fondo: PanelContainer
var _quieto := 0.0   # segundos sin mensajes nuevos ni escribir (el chat se desvanece)


func _ready() -> void:
	var fondo := PanelContainer.new()
	_fondo = fondo
	fondo.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	fondo.grow_vertical = Control.GROW_DIRECTION_BEGIN
	fondo.offset_left = 16
	fondo.offset_bottom = -16
	fondo.custom_minimum_size = Vector2(440, 0)
	fondo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var estilo := StyleBoxFlat.new()
	estilo.bg_color = Color(0.02, 0.04, 0.05, 0.45)
	estilo.set_content_margin_all(8)
	estilo.set_corner_radius_all(6)
	fondo.add_theme_stylebox_override("panel", estilo)
	add_child(fondo)
	var caja := VBoxContainer.new()
	caja.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fondo.add_child(caja)

	_historial = RichTextLabel.new()
	_historial.custom_minimum_size = Vector2(424, 130)
	_historial.scroll_following = true
	_historial.bbcode_enabled = false  # lo que escriben los jugadores nunca se interpreta
	_historial.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_historial.add_theme_color_override("font_outline_color", Color.BLACK)
	_historial.add_theme_constant_override("outline_size", 4)
	caja.add_child(_historial)

	_entrada = LineEdit.new()
	_entrada.placeholder_text = "[Enter] para chatear · /ayuda para ver los comandos"
	_entrada.max_length = 140
	_entrada.focus_mode = Control.FOCUS_CLICK
	_entrada.text_submitted.connect(_on_enviado)
	caja.add_child(_entrada)

	_panel_grupo = PanelContainer.new()
	_panel_grupo.visible = false
	_panel_grupo.set_anchors_preset(Control.PRESET_CENTER_LEFT)
	_panel_grupo.offset_left = 16
	_panel_grupo.custom_minimum_size = Vector2(240, 0)
	add_child(_panel_grupo)
	_lista_grupo = Label.new()
	_panel_grupo.add_child(_lista_grupo)

	agregar("sistema", "", "Pulsa Enter para chatear. Escribe /ayuda para ver los comandos.")


func escribiendo() -> bool:
	return _entrada.has_focus()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo \
			and event.physical_keycode in [KEY_ENTER, KEY_KP_ENTER] and not _entrada.has_focus():
		_entrada.grab_focus()
		get_viewport().set_input_as_handled()


func _input(event: InputEvent) -> void:
	if _entrada.has_focus() and event is InputEventKey and event.pressed \
			and event.physical_keycode == KEY_ESCAPE:
		_entrada.clear()
		_entrada.release_focus()
		get_viewport().set_input_as_handled()


func _on_enviado(texto: String) -> void:
	_entrada.clear()
	_entrada.release_focus()
	texto = texto.strip_edges()
	if texto != "":
		enviar.emit(texto)


## Muestra una línea en el historial.
func agregar(canal: String, autor: String, texto: String) -> void:
	_quieto = 0.0
	var prefijo := ""
	match canal:
		"general": prefijo = "%s: " % autor
		"grupo": prefijo = "[Grupo] %s: " % autor
		"privado_de": prefijo = "[De %s] " % autor
		"privado_a": prefijo = "[A %s] " % autor
	_historial.push_color(COLORES.get(canal, Color.WHITE))
	_historial.add_text(prefijo + texto)
	_historial.pop()
	_historial.newline()
	while _historial.get_paragraph_count() > MAX_LINEAS:
		_historial.remove_paragraph(0)


func poner_grupo(nombres: PackedStringArray, lider: String) -> void:
	_grupo = nombres
	_lider = lider
	_panel_grupo.visible = not nombres.is_empty()
	_espera_grupo = 0.0


func _process(delta: float) -> void:
	# Sin actividad, el chat se vuelve casi transparente para no tapar el mundo.
	_quieto = 0.0 if _entrada.has_focus() else _quieto + delta
	var objetivo := 1.0 if _quieto < 8.0 else 0.3
	_fondo.modulate.a = lerpf(_fondo.modulate.a, objetivo, 1.0 - exp(-4.0 * delta))
	if not _panel_grupo.visible:
		return
	_espera_grupo -= delta
	if _espera_grupo > 0.0:
		return
	_espera_grupo = 0.25
	# La vida y el nivel de cada compañero se leen de su nodo de jugador,
	# que ya se replica a todos los clientes del mundo.
	var por_nombre := {}
	for j in get_tree().get_nodes_in_group("jugadores"):
		por_nombre[str(j.nombre)] = j
	var texto := "Grupo  (/g para hablar · /salir)"
	for n in _grupo:
		var j: Node = por_nombre.get(n)
		var marca := "★ " if n == _lider else "   "
		if j:
			texto += "\n%s%s  Nv %d  %s %d/%d" % [marca, n, j.nivel, _barra(j.vida, j.vida_max), j.vida, j.vida_max]
		else:
			texto += "\n%s%s" % [marca, n]
	_lista_grupo.text = texto


func _barra(valor: int, maximo: int) -> String:
	var llenas := clampi(roundi(8.0 * valor / maxf(1.0, maximo)), 0, 8)
	return "▮".repeat(llenas) + "▯".repeat(8 - llenas)
