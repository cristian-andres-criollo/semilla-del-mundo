extends CanvasLayer
## Tutorial del editor, paso a paso, la primera vez (o desde «Ayuda → Tutorial»).
## Cada paso explica algo y, cuando se puede, espera a que el creador lo haga de verdad
## (poner una pieza, elegirla, ponerle una mecánica...). Se puede saltar en cualquier momento.

const ARCHIVO := "user://inicio.cfg"

## [título, texto, condición para avanzar sola ("" = botón Siguiente), qué resaltar]
const PASOS := [
	["¡Bienvenido al editor!", "Aquí construyes tu mundo. Te muestro lo básico en unos pasos (puedes saltarlo cuando quieras).", "", ""],
	["Mira alrededor", "Gira la cámara manteniendo el clic derecho y muévete con W, A, S y D. La rueda acerca y aleja.", "", "vista"],
	["Elige una pieza", "Abajo está la Biblioteca. Elige «Suelo» o cualquier pieza de «Construir».", "herramienta_bloque", "biblioteca"],
	["Ponla en el mundo", "Haz clic en el mundo para ponerla. Con R la giras antes de ponerla.", "bloque_nuevo", "vista"],
	["Elige y mueve", "Con «Seleccionar» (arriba), haz clic en una pieza. Arrastra las flechas de colores para moverla.", "seleccion", "barra"],
	["Cámbiala", "A la derecha, el Inspector muestra sus datos: tamaño, color, giro... Pruébalo. Ctrl+Z deshace.", "", "inspector"],
	["Ponle una mecánica", "En la Biblioteca, el grupo «Mecánicas» trae agua, lava, hielo, trampolín, viento... Pon una.", "mecanica", "biblioteca"],
	["Haz que pase algo", "Abre «Juego del mundo…» (arriba). En «Lógica» armas con bloques lo que pasa: cuando entras en una zona, al derrotar un enemigo...", "panel_juego", "barra"],
	["¡Pruébalo!", "Pulsa «Probar» para jugar tu mundo (F5 vuelve aquí) y Ctrl+S para guardar. ¡Eso es todo, a crear!", "", "barra"],
]

var editor: Node
var paso := -1
var _panel: PanelContainer
var _titulo: Label
var _texto: Label
var _siguiente: Button
var _marco: Panel
var _inicial := {}   # lo que había al empezar el paso (para ver si el creador lo hizo)


## Si es la primera vez (o `forzar`), empieza.
func iniciar(forzar := false) -> bool:
	var cfg := ConfigFile.new()
	cfg.load(ARCHIVO)
	if not forzar and bool(cfg.get_value("editor", "tutorial_visto", false)):
		return false
	if _panel == null:
		_construir()
	_ir(0)
	return true


func _construir() -> void:
	layer = 20
	_marco = Panel.new()
	var estilo := StyleBoxFlat.new()
	estilo.draw_center = false
	estilo.border_color = Color(1.0, 0.82, 0.25)
	estilo.set_border_width_all(3)
	estilo.set_corner_radius_all(8)
	_marco.add_theme_stylebox_override("panel", estilo)
	_marco.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_marco)
	_panel = PanelContainer.new()
	_panel.theme = preload("res://cliente/tema.gd").tema()
	_panel.custom_minimum_size = Vector2(380, 0)
	_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_panel.offset_top = 70
	_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	add_child(_panel)
	var caja := VBoxContainer.new()
	_panel.add_child(caja)
	_titulo = Label.new()
	_titulo.add_theme_font_size_override("font_size", 20)
	_titulo.add_theme_color_override("font_color", Color(1.0, 0.85, 0.4))
	caja.add_child(_titulo)
	_texto = Label.new()
	_texto.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_texto.custom_minimum_size.x = 360
	caja.add_child(_texto)
	var fila := HBoxContainer.new()
	fila.alignment = BoxContainer.ALIGNMENT_END
	caja.add_child(fila)
	var saltar := Button.new()
	saltar.text = "Saltar tutorial"
	saltar.pressed.connect(terminar)
	fila.add_child(saltar)
	_siguiente = Button.new()
	_siguiente.text = "Siguiente"
	_siguiente.pressed.connect(func() -> void: _ir(paso + 1))
	fila.add_child(_siguiente)


func _ir(n: int) -> void:
	if n >= PASOS.size():
		terminar()
		return
	paso = n
	var p: Array = PASOS[n]
	_titulo.text = "%s  (%d/%d)" % [p[0], n + 1, PASOS.size()]
	_texto.text = p[1]
	_siguiente.text = "Terminar" if n == PASOS.size() - 1 else ("Siguiente" if p[2] == "" else "Saltar este paso")
	_inicial = _foto()
	_panel.visible = true


func terminar() -> void:
	paso = -1
	if _panel:
		_panel.visible = false
		_marco.visible = false
	var cfg := ConfigFile.new()
	cfg.load(ARCHIVO)
	cfg.set_value("editor", "tutorial_visto", true)
	cfg.save(ARCHIVO)


func activo() -> bool:
	return paso >= 0


func _foto() -> Dictionary:
	if editor == null:
		return {}
	var bloques: Array = editor.datos.get("bloques", [])
	return {"bloques": bloques.size(),
		"mecanicas": bloques.filter(func(b: Variant) -> bool: return b is Dictionary and b.has("mecanica")).size()}


## Si el creador ya hizo lo que pide el paso.
func cumplido() -> bool:
	if paso < 0 or editor == null:
		return false
	var ahora := _foto()
	match str(PASOS[paso][2]):
		"herramienta_bloque":
			return editor.herramienta == 1   # Herramienta.BLOQUE
		"bloque_nuevo":
			return int(ahora["bloques"]) > int(_inicial.get("bloques", 0))
		"seleccion":
			return not editor.seleccion.is_empty()
		"mecanica":
			return int(ahora["mecanicas"]) > int(_inicial.get("mecanicas", 0))
		"panel_juego":
			return editor.panel_juego != null and editor.panel_juego.visible
	return false


func _process(_delta: float) -> void:
	if paso < 0:
		return
	if str(PASOS[paso][2]) != "" and cumplido():
		_ir(paso + 1)
		return
	_resaltar(str(PASOS[paso][3]))


func _resaltar(que: String) -> void:
	var objetivo: Control = editor.zona_tutorial(que) if editor and editor.has_method("zona_tutorial") else null
	_marco.visible = objetivo != null and objetivo.is_visible_in_tree()
	if _marco.visible:
		var r := objetivo.get_global_rect().grow(4)
		_marco.position = r.position
		_marco.size = r.size
