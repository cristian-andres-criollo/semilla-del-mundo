extends HSplitContainer
## «Lógica»: los eventos del mundo armados con bloques de colores, sin formularios.
##   [CUANDO un jugador entra en la zona «plaza»]   (amarillo)
##   [SOLO SI jugador.nivel >= 3]                     (azul, opcional)
##   [HACER Mostrar mensaje «¡Hola!»]                 (verde, en orden)
## A la izquierda, la paleta: se arrastra un bloque al lienzo (o se hace clic). Los bloques de
## «hacer» se reordenan arrastrándolos o con ▲ ▼. Se guarda en la sección "eventos" del .seed
## (cardinal/eventos.gd), así que se revisa con las mismas reglas y vale en los dos servidores.

const PanelJuego = preload("res://editor/panel_juego.gd")

const CUANDO := {
	"entrar_mundo": "un jugador entra al mundo", "entrar_zona": "un jugador entra en la zona",
	"salir_zona": "un jugador sale de la zona", "derrotar": "un jugador derrota a", "recoger": "un jugador recoge",
	"hablar": "un jugador habla con", "morir": "un jugador muere", "inicio": "el mundo arranca", "cada": "cada (segundos)",
}
const FILTRO := {"entrar_zona": "zona", "salir_zona": "zona", "derrotar": "enemigo", "recoger": "objeto", "hablar": "npc", "cada": "segundos"}
const HACER := {
	"mensaje": "Mostrar mensaje", "dar_objeto": "Dar objeto", "quitar_objeto": "Quitar objeto",
	"dar_experiencia": "Dar experiencia", "restaurar": "Curar vida", "danio": "Hacer daño",
	"teletransportar": "Llevar a (x, y, z)", "variable": "Cambiar variable del mundo", "marca": "Marcar al jugador",
	"logro": "Dar un logro", "ocultar_bloque": "Ocultar bloque", "mostrar_bloque": "Mostrar bloque",
	"mover_bloque": "Mover bloque", "aparecer_enemigo": "Hacer aparecer enemigo", "sonido": "Tocar sonido", "esperar": "Esperar (s)",
}
const COLOR_CUANDO := Color("#d9a51e")
const COLOR_SI := Color("#3b7dd8")
const COLOR_HACER := Color("#3aa35c")
## Condiciones listas para usar (se pueden escribir otras: cualquier fórmula de las reglas).
const CONDICIONES := ["jugador.nivel >= 3", "objeto.llave >= 1", "marca.visitas >= 2", "mundo.derrotas >= 5", "jugador.vida_actual < 50"]

var panel: Window          # editor/panel_juego.gd (para guardar y avisar)
var programas: Array = []  # los eventos, tal como van al .seed
var elegido := -1          # el programa al que van los clics de la paleta
var _lienzo: VBoxContainer
var _aviso: Label


func _ready() -> void:
	name = "Lógica"
	split_offset = 200
	var paleta_desplazar := ScrollContainer.new()
	paleta_desplazar.custom_minimum_size.x = 200
	paleta_desplazar.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(paleta_desplazar)
	var paleta := VBoxContainer.new()
	paleta.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	paleta_desplazar.add_child(paleta)
	_titulo(paleta, "Cuando…")
	for k in CUANDO:
		_bloque_paleta(paleta, "cuando", k, CUANDO[k], COLOR_CUANDO)
	_titulo(paleta, "Condición")
	_bloque_paleta(paleta, "si", "si", "Solo si…", COLOR_SI)
	_titulo(paleta, "Hacer…")
	for k in HACER:
		_bloque_paleta(paleta, "hacer", k, HACER[k], COLOR_HACER)

	var derecha := VBoxContainer.new()
	derecha.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(derecha)
	var ayuda := Label.new()
	ayuda.text = "Arrastra un bloque «Cuando…» aquí para empezar; luego suelta encima bloques «Hacer…». También puedes hacer clic en la paleta."
	ayuda.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ayuda.modulate = Color(1, 1, 1, 0.7)
	derecha.add_child(ayuda)
	var desplazar := ScrollContainer.new()
	desplazar.size_flags_vertical = Control.SIZE_EXPAND_FILL
	desplazar.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	derecha.add_child(desplazar)
	_lienzo = VBoxContainer.new()
	_lienzo.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_lienzo.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_lienzo.custom_minimum_size.y = 300
	_lienzo.add_theme_constant_override("separation", 12)
	desplazar.add_child(_lienzo)
	_lienzo.set_drag_forwarding(Callable(), _puede_soltar_lienzo, _soltar_lienzo)
	var fila := HBoxContainer.new()
	derecha.add_child(fila)
	var guardar_b := Button.new()
	guardar_b.text = "Guardar lógica"
	guardar_b.pressed.connect(guardar)
	fila.add_child(guardar_b)
	_aviso = Label.new()
	_aviso.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_aviso.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fila.add_child(_aviso)


# --- El modelo (lo que se guarda) -------------------------------------------------------

func cargar(eventos: Array) -> void:
	programas = eventos.duplicate(true).filter(func(e: Variant) -> bool: return e is Dictionary)
	elegido = programas.size() - 1
	_redibujar()


func nuevo_programa(cuando: String) -> int:
	var p := {"cuando": cuando, "hacer": []}
	match FILTRO.get(cuando, ""):
		"segundos":
			p["segundos"] = 10.0
		"zona", "enemigo", "objeto", "npc":
			var opciones := _opciones(FILTRO[cuando])
			if opciones.size() > 1:
				p[FILTRO[cuando]] = opciones[1]
	programas.append(p)
	elegido = programas.size() - 1
	_redibujar()
	return elegido


func agregar_accion(p: int, tipo: String, en := -1) -> void:
	if p < 0 or p >= programas.size():
		return
	var a := PanelJuego.accion_de(tipo, _valor_inicial(tipo), "")
	var hacer: Array = programas[p]["hacer"]
	hacer.insert(clampi(en, 0, hacer.size()) if en >= 0 else hacer.size(), a)
	elegido = p
	_redibujar()


func poner_condicion(p: int, formula: String) -> void:
	if p < 0 or p >= programas.size():
		return
	if formula.strip_edges() == "":
		programas[p].erase("si")
	else:
		programas[p]["si"] = formula.strip_edges()
	_redibujar()


func mover_accion(p: int, desde: int, hacia: int) -> void:
	var hacer: Array = programas[p]["hacer"]
	if desde < 0 or desde >= hacer.size():
		return
	var a: Variant = hacer.pop_at(desde)
	hacer.insert(clampi(hacia, 0, hacer.size()), a)
	_redibujar()


func quitar_accion(p: int, i: int) -> void:
	(programas[p]["hacer"] as Array).remove_at(i)
	_redibujar()


func quitar_programa(p: int) -> void:
	programas.remove_at(p)
	elegido = mini(elegido, programas.size() - 1)
	_redibujar()


func poner_campo(p: int, campo: String, valor: Variant) -> void:
	if valor == null or (valor is String and valor == "") or (valor is bool and not valor):
		programas[p].erase(campo)
	else:
		programas[p][campo] = valor
	if campo == "cuando":
		for f in ["zona", "enemigo", "objeto", "npc", "segundos"]:
			if f != FILTRO.get(valor, ""):
				programas[p].erase(f)
		if FILTRO.get(valor, "") == "segundos" and not programas[p].has("segundos"):
			programas[p]["segundos"] = 10.0
	_redibujar()


func poner_accion(p: int, i: int, v1: String, v2: String) -> void:
	var a: Dictionary = programas[p]["hacer"][i]
	programas[p]["hacer"][i] = PanelJuego.accion_de(tipo_de(a), v1, v2)


## Guarda en el mundo (se revisa con las mismas reglas que el juego).
func guardar() -> bool:
	for p in programas:
		if (p["hacer"] as Array).is_empty():
			return _avisar("Cada bloque «Cuando…» necesita al menos un bloque «Hacer…».")
	if panel and panel.has_method("poner_logica"):
		var ok: bool = panel.poner_logica(programas.duplicate(true))
		_avisar("Lógica guardada." if ok else "No se guardó: " + str(panel.editor.ultimo_error), ok)
		return ok
	return false


static func tipo_de(a: Dictionary) -> String:
	for t in HACER:
		if a.has(t):
			return t
	return "mensaje"


func _valor_inicial(tipo: String) -> String:
	match tipo:
		"mensaje":
			return "¡Hola, {jugador}!"
		"dar_objeto", "quitar_objeto":
			var objetos := _opciones("objeto")
			return objetos[1] if objetos.size() > 1 else "pocion"
		"dar_experiencia", "danio", "restaurar":
			return "10"
		"esperar":
			return "1"
		"teletransportar":
			return "0, 1, 0"
		"variable":
			var vars: Array = panel.editor.datos.get("variables", {}).keys() if panel and panel.editor else []
			return str(vars[0]) if not vars.is_empty() else "contador"
		"marca":
			return "visitas"
		"logro":
			return "logro_1"
		"aparecer_enemigo":
			var tipos := _opciones("enemigo")
			return tipos[1] if tipos.size() > 1 else "limo"
	return ""


func _opciones(campo: String) -> Array:
	if panel == null or not panel.has_method("_opciones_evento"):
		return [""]
	return panel._opciones_evento(campo)


func _avisar(texto: String, ok := false) -> bool:
	if _aviso:
		_aviso.text = texto
		_aviso.modulate = Color("#9fffa0") if ok else Color("#ffb3a0")
	return ok


# --- Dibujar los bloques ----------------------------------------------------------------

func _redibujar() -> void:
	if _lienzo == null:
		return
	for h in _lienzo.get_children():
		_lienzo.remove_child(h)
		h.queue_free()
	if programas.is_empty():
		var vacio := Label.new()
		vacio.text = "(vacío: arrastra aquí un bloque «Cuando…»)"
		vacio.modulate = Color(1, 1, 1, 0.5)
		_lienzo.add_child(vacio)
	for p in programas.size():
		_lienzo.add_child(_programa(p))


func _programa(p: int) -> Control:
	var e: Dictionary = programas[p]
	var marco := PanelContainer.new()
	marco.add_theme_stylebox_override("panel", _caja(Color(0.12, 0.14, 0.17), Color(1, 0.85, 0.3) if p == elegido else Color(0.3, 0.33, 0.38)))
	marco.set_drag_forwarding(Callable(), _puede_soltar_programa.bind(p), _soltar_programa.bind(p))
	marco.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventMouseButton and ev.pressed:
			elegido = p
			_redibujar())
	var caja := VBoxContainer.new()
	marco.add_child(caja)
	# CUANDO
	var cuando := _fila_bloque(caja, "CUANDO", COLOR_CUANDO)
	var selector := OptionButton.new()
	for k in CUANDO:
		selector.add_item(CUANDO[k])
		selector.set_item_metadata(selector.item_count - 1, k)
		if k == e.get("cuando"):
			selector.select(selector.item_count - 1)
	selector.item_selected.connect(func(i: int) -> void: poner_campo(p, "cuando", selector.get_item_metadata(i)))
	cuando.add_child(selector)
	var filtro: String = FILTRO.get(str(e.get("cuando", "")), "")
	if filtro == "segundos":
		var s := SpinBox.new()
		s.min_value = 1
		s.max_value = 3600
		s.value = float(e.get("segundos", 10.0))
		s.value_changed.connect(func(v: float) -> void: programas[p]["segundos"] = v)
		cuando.add_child(s)
	elif filtro != "":
		var o := OptionButton.new()
		for v in _opciones(filtro):
			o.add_item(str(v) if str(v) != "" else "(elige)")
			o.set_item_metadata(o.item_count - 1, str(v))
			if str(v) == str(e.get(filtro, "")):
				o.select(o.item_count - 1)
		o.item_selected.connect(func(i: int) -> void: poner_campo(p, filtro, o.get_item_metadata(i)))
		cuando.add_child(o)
	var borrar := Button.new()
	borrar.text = "✕"
	borrar.tooltip_text = "Quitar este evento"
	borrar.pressed.connect(quitar_programa.bind(p))
	cuando.add_child(borrar)
	# SOLO SI
	if e.has("si"):
		var si := _fila_bloque(caja, "SOLO SI", COLOR_SI)
		var formula := LineEdit.new()
		formula.text = str(e["si"])
		formula.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		formula.text_changed.connect(func(t: String) -> void: programas[p]["si"] = t)
		si.add_child(formula)
		var ideas := OptionButton.new()
		ideas.add_item("ideas…")
		for c in CONDICIONES:
			ideas.add_item(c)
		ideas.item_selected.connect(func(i: int) -> void:
			if i > 0:
				poner_condicion(p, ideas.get_item_text(i)))
		si.add_child(ideas)
		var quitar_si := Button.new()
		quitar_si.text = "✕"
		quitar_si.pressed.connect(poner_condicion.bind(p, ""))
		si.add_child(quitar_si)
	# HACER
	var hacer: Array = e.get("hacer", [])
	for i in hacer.size():
		_bloque_accion(caja, p, i, hacer[i])
	var opciones := HBoxContainer.new()
	caja.add_child(opciones)
	for par in [["una_vez", "una sola vez"], ["una_vez_por_jugador", "una vez por jugador"]]:
		var c := CheckBox.new()
		c.text = par[1]
		c.button_pressed = e.get(par[0]) == true
		c.toggled.connect(func(v: bool) -> void: poner_campo(p, par[0], v))
		opciones.add_child(c)
	return marco


func _bloque_accion(caja: Control, p: int, i: int, a: Dictionary) -> void:
	var tipo := tipo_de(a)
	var fila := _fila_bloque(caja, "HACER", COLOR_HACER)
	(fila.get_parent() as Control).set_drag_forwarding(func(_pos: Vector2) -> Variant:
		var vista := Label.new()
		vista.text = "↕ " + HACER[tipo]
		set_drag_preview(vista)
		return {"mover": [p, i]}, Callable(), Callable())
	var nombre := Label.new()
	nombre.text = HACER[tipo]
	fila.add_child(nombre)
	var valores: Array = PanelJuego._valores_accion(a, tipo)
	var ayuda: Array = PanelJuego.AYUDA_ACCION.get(tipo, ["", ""])
	var v1 := LineEdit.new()
	v1.text = valores[0]
	v1.placeholder_text = ayuda[0]
	v1.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fila.add_child(v1)
	var v2 := LineEdit.new()
	v2.text = valores[1]
	v2.placeholder_text = ayuda[1]
	v2.custom_minimum_size.x = 90
	v2.visible = ayuda[1] != ""
	fila.add_child(v2)
	var cambiar := func(_t: String) -> void: poner_accion(p, i, v1.text, v2.text)
	v1.text_changed.connect(cambiar)
	v2.text_changed.connect(cambiar)
	for par in [["▲", -1], ["▼", 1]]:
		var b := Button.new()
		b.text = par[0]
		b.pressed.connect(mover_accion.bind(p, i, i + par[1]))
		fila.add_child(b)
	var x := Button.new()
	x.text = "✕"
	x.pressed.connect(quitar_accion.bind(p, i))
	fila.add_child(x)


func _fila_bloque(padre: Control, etiqueta: String, color: Color) -> HBoxContainer:
	var bloque := PanelContainer.new()
	bloque.add_theme_stylebox_override("panel", _caja(color.darkened(0.35), color, 6))
	padre.add_child(bloque)
	var fila := HBoxContainer.new()
	bloque.add_child(fila)
	var l := Label.new()
	l.text = etiqueta
	l.add_theme_font_size_override("font_size", 13)
	l.add_theme_color_override("font_color", color.lightened(0.6))
	fila.add_child(l)
	return fila


func _bloque_paleta(padre: Control, clase: String, tipo: String, texto: String, color: Color) -> void:
	var b := Button.new()
	b.text = texto
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.add_theme_stylebox_override("normal", _caja(color.darkened(0.3), color, 6))
	b.add_theme_stylebox_override("hover", _caja(color.darkened(0.1), color.lightened(0.3), 6))
	b.add_theme_color_override("font_color", Color.WHITE)
	b.tooltip_text = "Arrástralo al lienzo, o haz clic para agregarlo"
	b.set_drag_forwarding(func(_pos: Vector2) -> Variant:
		var vista := Label.new()
		vista.text = texto
		set_drag_preview(vista)
		return {"clase": clase, "tipo": tipo}, Callable(), Callable())
	b.pressed.connect(func() -> void: _usar(clase, tipo, elegido))
	padre.add_child(b)


func _usar(clase: String, tipo: String, p: int) -> void:
	match clase:
		"cuando":
			nuevo_programa(tipo)
		"si":
			if p >= 0:
				poner_condicion(p, CONDICIONES[0])
			else:
				_avisar("Primero agrega un bloque «Cuando…».")
		"hacer":
			if p >= 0:
				agregar_accion(p, tipo)
			else:
				_avisar("Primero agrega un bloque «Cuando…».")


# --- Arrastrar y soltar -------------------------------------------------------------------

func _puede_soltar_lienzo(_pos: Vector2, datos: Variant) -> bool:
	return datos is Dictionary and datos.get("clase") == "cuando"


func _soltar_lienzo(_pos: Vector2, datos: Variant) -> void:
	nuevo_programa(str(datos["tipo"]))


func _puede_soltar_programa(_pos: Vector2, datos: Variant, _p: int) -> bool:
	return datos is Dictionary and (datos.get("clase") in ["hacer", "si", "cuando"] or datos.has("mover"))


func _soltar_programa(pos: Vector2, datos: Variant, p: int) -> void:
	if datos.has("mover"):
		var desde: Array = datos["mover"]
		if int(desde[0]) == p:
			mover_accion(p, int(desde[1]), _indice_en(p, pos))
		return
	if datos.get("clase") == "hacer":
		agregar_accion(p, str(datos["tipo"]), _indice_en(p, pos))
	else:
		_usar(str(datos["clase"]), str(datos["tipo"]), p)


## Dónde cae una acción soltada a la altura `pos` del programa `p` (más o menos).
func _indice_en(p: int, pos: Vector2) -> int:
	var marco: Control = _lienzo.get_child(p) if p < _lienzo.get_child_count() else null
	var n := (programas[p]["hacer"] as Array).size()
	if marco == null or marco.size.y <= 0.0:
		return n
	return clampi(int(pos.y / marco.size.y * (n + 2)) - 1, 0, n)


func _titulo(padre: Control, texto: String) -> void:
	var l := Label.new()
	l.text = texto
	l.add_theme_color_override("font_color", Color("#9fd4ff"))
	padre.add_child(l)


static func _caja(fondo: Color, borde: Color, radio := 8) -> StyleBoxFlat:
	var c := StyleBoxFlat.new()
	c.bg_color = fondo
	c.border_color = borde
	c.set_border_width_all(2)
	c.set_corner_radius_all(radio)
	c.set_content_margin_all(6)
	return c
