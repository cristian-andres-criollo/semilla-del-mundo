extends VBoxContainer
## Biblioteca (como la ventana «Project» de Unity): piezas listas para colocar.
## Al elegir una, el editor cambia a la herramienta que la coloca, con sus
## medidas y su color; luego se pone con clic en el mundo.

const Operaciones = preload("res://editor/operaciones.gd")
const ModelosBiblioteca = preload("res://editor/modelos_biblioteca.gd")
const TipoJuego = preload("res://core/tipo_juego.gd")

## Piezas de construcción: [nombre, tamaño, color, acabado]
const BLOQUES := [
	["Suelo", Vector3(10, 1, 10), "#5f8f52", "cesped"],
	["Camino", Vector3(2, 0.25, 6), "#b59b6a", "arena"],
	["Muro", Vector3(6, 3, 0.5), "#8a8578", "piedra"],
	["Muro de ladrillo", Vector3(6, 3, 0.5), "#b0553a", "ladrillo"],
	["Columna", Vector3(1, 4, 1), "#c9c2b0", "piedra"],
	["Escalón", Vector3(2, 0.5, 1), "#9a7f66", "piedra"],
	["Plataforma", Vector3(4, 0.5, 4), "#6f7f99", "metal"],
	["Piso", Vector3(6, 0.2, 6), "#d8d2c4", "baldosa"],
	["Tablas", Vector3(4, 0.2, 4), "#a0703c", "madera"],
	["Caja", Vector3(1, 1, 1), "#a0703c", "madera"],
	["Techo", Vector3(6, 0.3, 6), "#7a3b2e", "baldosa"],
	["Nieve", Vector3(10, 1, 10), "#f2f6fa", "nieve"],
]
## Piezas con mecánica (core/tipo_juego.gd): [nombre, tamaño, mecánica]. El color sale de la mecánica.
const MECANICAS := [
	["Agua", Vector3(8, 2, 8), "agua"],
	["Lava", Vector3(4, 1, 4), "lava"],
	["Hielo", Vector3(6, 0.3, 6), "hielo"],
	["Trampolín", Vector3(2, 0.4, 2), "trampolin"],
	["Viento", Vector3(3, 10, 3), "viento"],
	["Gravedad", Vector3(8, 8, 8), "gravedad"],
	["Escalera", Vector3(1, 6, 0.4), "escalera"],
	["Curación", Vector3(4, 3, 4), "curacion"],
]

const Piezas = preload("res://core/piezas.gd")

var editor: Node
var _filas: HBoxContainer
var _dialogo: FileDialog
var _dialogo_pieza: FileDialog


func _ready() -> void:
	var cabecera := HBoxContainer.new()
	add_child(cabecera)
	var titulo := Label.new()
	titulo.text = "Biblioteca"
	titulo.add_theme_font_size_override("font_size", 17)
	cabecera.add_child(titulo)
	var nota := Label.new()
	nota.text = "  Elige una pieza y haz clic en el mundo para ponerla."
	nota.modulate = Color(1, 1, 1, 0.6)
	cabecera.add_child(nota)
	var desplazar := ScrollContainer.new()
	desplazar.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	desplazar.custom_minimum_size.y = 74
	desplazar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(desplazar)
	_filas = HBoxContainer.new()
	desplazar.add_child(_filas)
	_dialogo = FileDialog.new()
	_dialogo.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	_dialogo.access = FileDialog.ACCESS_FILESYSTEM
	_dialogo.filters = PackedStringArray(["*.glb ; Modelo 3D (glTF binario)"])
	_dialogo.title = "Importar un modelo 3D (.glb)"
	_dialogo.use_native_dialog = true
	_dialogo.file_selected.connect(func(ruta: String) -> void:
		var nombre: String = editor.importar_modelo(ruta)
		if nombre != "":
			editor.usar_pieza({"herramienta": "modelo", "modelo": nombre}))
	add_child(_dialogo)
	_dialogo_pieza = FileDialog.new()
	_dialogo_pieza.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	_dialogo_pieza.access = FileDialog.ACCESS_FILESYSTEM
	_dialogo_pieza.filters = PackedStringArray(["*.pieza ; Pieza de la Semilla"])
	_dialogo_pieza.title = "Importar una pieza (.pieza)"
	_dialogo_pieza.use_native_dialog = true
	_dialogo_pieza.file_selected.connect(func(ruta: String) -> void: editor.importar_pieza(ruta))
	add_child(_dialogo_pieza)
	refrescar()


func refrescar() -> void:
	for hijo in _filas.get_children():
		hijo.queue_free()
	_grupo("Construir")
	for b in BLOQUES:
		_pieza(b[0], Color(b[2]), func() -> void: editor.usar_pieza({"herramienta": "bloque", "tam": b[1], "color": Color(b[2]), "acabado": b[3]}))
	_grupo("Mecánicas")
	for m in MECANICAS:
		var color := Color(TipoJuego.MECANICAS[m[2]]["color"])
		var boton := _pieza(m[0], color, func() -> void:
			editor.usar_pieza({"herramienta": "bloque", "tam": m[1], "color": color, "mecanica": m[2]}))
		if boton:
			boton.tooltip_text = str(TipoJuego.MECANICAS[m[2]]["ayuda"])
	_grupo("Modelos")
	for id in ModelosBiblioteca.CATALOGO:
		var m: Array = ModelosBiblioteca.CATALOGO[id]
		_pieza(m[0], Color(m[2]), func() -> void: editor.usar_pieza({"herramienta": "modelo", "modelo": "biblioteca:" + id}))
	var propios: Array = editor.modelos_del_mundo().filter(func(n: String) -> bool: return not ModelosBiblioteca.CATALOGO.has(n))
	_grupo("Mis modelos")
	for nombre in propios:
		_pieza(str(nombre).capitalize(), Color("#c0c8d0"), func() -> void: editor.usar_pieza({"herramienta": "modelo", "modelo": nombre}))
	_pieza("Importar .glb…", Color("#3a4450"), func() -> void: _dialogo.popup_centered_ratio(0.7))
	# Piezas compartidas (S25): tipos de entidad con todo lo que usan, de esta PC o de otras personas.
	_grupo("Mis piezas")
	for p in Piezas.listar(editor.carpeta_piezas):
		var boton := _pieza(str(p["nombre"]), Color("#e0b050"), func() -> void: editor.importar_pieza(p["ruta"]))
		boton.tooltip_text = "%s\n%s\nTrae: %s" % [p["nombre"], p["descripcion"], ", ".join(p["tipos"])]
	_pieza("Importar pieza…", Color("#3a4450"), func() -> void: _dialogo_pieza.popup_centered_ratio(0.7))
	_pieza("Abrir la carpeta", Color("#3a4450"), func() -> void:
		DirAccess.make_dir_recursive_absolute(editor.carpeta_piezas)
		OS.shell_open(ProjectSettings.globalize_path(editor.carpeta_piezas)))
	_grupo("Enemigos")
	var tipos: Array = editor.datos.get("tipos_enemigo", {}).keys()
	for tipo in Operaciones.CATALOGO_ENEMIGOS:
		if not tipos.has(tipo):
			tipos.append(tipo)
	for tipo in tipos:
		var def: Dictionary = editor.datos.get("tipos_enemigo", {}).get(tipo, Operaciones.CATALOGO_ENEMIGOS.get(tipo, {}))
		_pieza(str(def.get("nombre", tipo)), Color.from_string(str(def.get("color", "")), Color(0.8, 0.3, 0.3)),
			func() -> void: editor.usar_pieza({"herramienta": "enemigo", "tipo": tipo}))
	_grupo("Mundo")
	_pieza("Portal", Color("#7a5cff"), func() -> void: editor.usar_pieza({"herramienta": "portal"}))
	_pieza("Personaje", Color("#c9a0dc"), func() -> void: editor.usar_pieza({"herramienta": "npc"}))
	_pieza("Aparición", Color("#4fd06a"), func() -> void: editor.usar_pieza({"herramienta": "aparicion"}))


func _grupo(texto: String) -> void:
	if _filas.get_child_count() > 0:
		_filas.add_child(VSeparator.new())
	var l := Label.new()
	l.text = texto
	l.add_theme_color_override("font_color", Color("#9fd4ff"))
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_filas.add_child(l)


## Un botón con una muestra de color y el nombre de la pieza.
func _pieza(texto: String, color: Color, al_pulsar: Callable) -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2(86, 64)
	b.focus_mode = Control.FOCUS_NONE
	b.tooltip_text = texto
	b.pressed.connect(al_pulsar)
	var caja := VBoxContainer.new()
	caja.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 6)
	caja.mouse_filter = Control.MOUSE_FILTER_IGNORE
	caja.alignment = BoxContainer.ALIGNMENT_CENTER
	b.add_child(caja)
	var muestra := ColorRect.new()
	muestra.color = color
	muestra.custom_minimum_size = Vector2(36, 26)
	muestra.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	muestra.mouse_filter = Control.MOUSE_FILTER_IGNORE
	caja.add_child(muestra)
	var l := Label.new()
	l.text = texto
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", 13)
	l.clip_text = true
	l.custom_minimum_size.x = 76
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	caja.add_child(l)
	_filas.add_child(b)
	return b
