extends CanvasLayer
## Ayuda que se abre y cierra con F1 (o con el botón «?» del inicio):
## qué hace cada parte de la Semilla y los controles actuales.

const Controles = preload("res://cliente/controles.gd")
const Informe = preload("res://cliente/informe.gd")

var _panel: PanelContainer
var _oscuro: ColorRect
var _texto: RichTextLabel
var _estado: Label


func _ready() -> void:
	layer = 10
	_oscuro = ColorRect.new()
	_oscuro.color = Color(0, 0, 0, 0.6)
	_oscuro.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_oscuro.visible = false
	add_child(_oscuro)
	var Tema := preload("res://cliente/tema.gd")
	_panel = PanelContainer.new()
	_panel.theme = Tema.tema()
	_panel.add_theme_stylebox_override("panel", Tema._caja(Color(0.09, 0.11, 0.13), Color(0.3, 0.6, 0.4), 12, 28))
	_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_panel.custom_minimum_size = Vector2(620, 480)
	_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	_panel.visible = false
	add_child(_panel)
	var caja := VBoxContainer.new()
	_panel.add_child(caja)
	_texto = RichTextLabel.new()
	_texto.bbcode_enabled = true
	_texto.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_texto.add_theme_font_size_override("normal_font_size", 17)
	caja.add_child(_texto)
	var fila := HBoxContainer.new()
	fila.add_theme_constant_override("separation", 8)
	caja.add_child(fila)
	# Beta: un .zip con los registros (sin contraseñas ni claves) para adjuntar a un reporte.
	var informe := Button.new()
	informe.text = "Guardar informe para reportar un error"
	informe.tooltip_text = "Crea un .zip con los registros y datos del equipo, sin contraseñas ni claves."
	informe.pressed.connect(func() -> void:
		var r := Informe.guardar()
		_estado.text = ("Informe guardado en %s. Adjúntalo al reporte en GitHub." % r["ruta"]) if r["ok"] else str(r["motivo"]))
	fila.add_child(informe)
	var cerrar := Button.new()
	cerrar.text = "Cerrar (F1)"
	cerrar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cerrar.pressed.connect(alternar)
	fila.add_child(cerrar)
	_estado = Label.new()
	_estado.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_estado.add_theme_color_override("font_color", Color(0.6, 0.9, 0.7))
	caja.add_child(_estado)


func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_F1:
		alternar()
		get_viewport().set_input_as_handled()
	elif _panel.visible and event is InputEventKey and event.pressed and event.physical_keycode == KEY_ESCAPE:
		alternar()
		get_viewport().set_input_as_handled()


func alternar() -> void:
	if not _panel.visible:
		_texto.text = texto()
	_panel.visible = not _panel.visible
	_oscuro.visible = _panel.visible


func visible_ahora() -> bool:
	return _panel.visible


## El texto de ayuda, con las teclas que la persona tiene asignadas.
static func texto() -> String:
	var t := "[font_size=24][b]Cómo se usa la Semilla del Mundo[/b][/font_size]\n\n"
	t += "[b]Jugar[/b]: entra a tu mundo o busca mundos de otras personas en internet.\n"
	t += "[b]Crear[/b]: haz un mundo nuevo desde una plantilla y edítalo (terreno, personajes, misiones, enemigos, reglas).\n"
	t += "[b]Publicar[/b]: pon tu mundo en línea para que otros entren. Cardinal lo cuida solo.\n"
	t += "[b]Mi cuenta[/b]: tu nombre, tu contraseña y tu avatar.\n"
	t += "[b]Ajustes[/b]: cambia las teclas.\n\n"
	t += "[font_size=20][b]Controles en el juego[/b][/font_size]\n"
	for accion in Controles.ACCIONES:
		t += "  [b][%s][/b]  %s\n" % [Controles.nombre_tecla(accion), Controles.ACCIONES[accion][0]]
	t += "  [b][Flechas][/b]  Moverse (siempre funcionan)\n"
	t += "  [b][2]–[9][/b]  Habilidades del mundo (si tiene)\n"
	t += "  [b][Clic derecho + mover el ratón][/b]  Girar la cámara\n"
	t += "  [b][Rueda del ratón][/b]  Acercar o alejar la cámara\n"
	t += "  [b][Enter][/b]  Chat (escribe /ayuda para ver los comandos)\n"
	t += "  [b][F1][/b]  Esta ayuda\n"
	return t
