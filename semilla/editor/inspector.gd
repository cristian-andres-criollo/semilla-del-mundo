extends VBoxContainer
## Inspector (como en Unity): los datos del objeto seleccionado, para cambiarlos
## con el ratón. Cada cambio es una operación del editor (se puede deshacer y
## funciona en la edición en grupo). Sin nada seleccionado no muestra nada
## (el editor enseña entonces los ajustes del mundo).

const Operaciones = preload("res://editor/operaciones.gd")
const Mundo = preload("res://core/mundo.gd")
const TipoJuego = preload("res://core/tipo_juego.gd")
const Aspecto = preload("res://core/aspecto.gd")

var editor: Node
## Para refrescar los valores sin volver a crear los campos: clave -> Callable(valor)
var _poner := {}
var _mostrando := {}  # la selección para la que se armaron los campos


func _ready() -> void:
	add_theme_constant_override("separation", 6)
	editor.seleccion_cambiada.connect(mostrar)


## Arma (o refresca) los campos de lo seleccionado.
func mostrar() -> void:
	if editor.varios_seleccionados():
		_mostrar_varios()
		return
	var sel: Dictionary = editor.seleccion
	var e: Dictionary = editor.elemento_seleccionado()
	visible = not e.is_empty()
	if e.is_empty():
		_mostrando = {}
		return
	if sel == _mostrando:
		for clave in _poner:
			_poner[clave].call(e)
		return
	_mostrando = sel.duplicate()
	for hijo in get_children():
		hijo.queue_free()
	_poner.clear()
	match sel["lista"]:
		"bloques":
			_titulo("Bloque")
			_texto_campo("id", "Nombre (para los eventos)", "ninguno", "Con nombre, un evento puede ocultarlo, mostrarlo o moverlo.")
			_vector("pos", "Posición", 0.25)
			_vector("tam", "Tamaño", 0.25, Operaciones.MIN_TAMANO)
			_numero("giro", "Giro (grados)", 15.0, 0.0, 360.0)
			_color("color", "Color")
			_texto_campo("textura", "Textura (archivo del mundo)", "ninguna", "Una imagen de la carpeta del mundo, por ejemplo piedra.png.")
			_acabado()
			_mecanica()
		"enemigos":
			_titulo("Enemigo")
			_tipo_enemigo()
			_vector("pos", "Posición", 0.25)
			_nota("Su vida, ataque, botín y aspecto se cambian en «Juego del mundo → Enemigos».")
		"portales":
			_titulo("Portal")
			_texto_campo("destino", "Mundo de destino", "inicio", "Archivo del mundo, o «mundo@semilla» si es de otra Semilla.")
			_texto_campo("nombre", "Texto del portal", "", "")
			_vector("pos", "Posición", 0.25)
			_color("color", "Color", "#7a5cff")
			_numero("radio", "Radio para entrar", 0.25, 0.25, 20.0, 1.5)
		"npcs":
			_titulo("Personaje (NPC)")
			_texto_campo("nombre", "Nombre", "", "")
			_texto_campo("id", "Identificador", "", "Lo usan las misiones y los eventos (minúsculas, números o _).")
			_vector("pos", "Posición", 0.25)
			_numero("giro", "Giro (grados)", 15.0, 0.0, 360.0)
			_color("color", "Color", "#c9a0dc")
			_estilo_npc()
			_lista_modelos("modelo", "Modelo 3D (en vez del personaje de siempre)", true)
			_numero("escala", "Escala del modelo", 0.25, 0.05, 20.0, 1.0)
			_lineas("dialogo", "Diálogo (una frase por línea)")
			_texto_largo("personalidad", "Personalidad (para conversar con IA)")
			var boton := Button.new()
			boton.text = "Misiones y más en «Juego del mundo»…"
			boton.pressed.connect(func() -> void:
				editor.panel_juego.refrescar()
				editor.panel_juego.popup_centered())
			add_child(boton)
		"modelos":
			_titulo("Modelo 3D")
			_lista_modelos("recurso", "Modelo", false)
			_vector("pos", "Posición", 0.25)
			_numero("giro", "Giro (grados)", 15.0, 0.0, 360.0)
			_numero("escala", "Escala", 0.25, 0.05, 100.0, 1.0)
			_casilla("solido", "Sólido (no se puede atravesar)")
		"entidades":
			_titulo("Entidad")
			_tipo_entidad()
			_texto_campo("id", "Nombre (para los eventos)", "ninguno", "Con nombre, un evento puede cambiarla (acción «cambiar_entidad»).")
			_vector("pos", "Posición", 0.25)
			_numero("giro", "Giro (grados)", 15.0, 0.0, 360.0)
			_etiqueta("Solo esta (cambia sus componentes, no los de su tipo):")
			_propio_texto("etiqueta", "texto", "Letrero propio", "el de su tipo")
			_propio_color("modelo", "color", "Color propio")
			var boton_tipo := Button.new()
			boton_tipo.text = "Cambiar su tipo en «Juego del mundo → Entidades»…"
			boton_tipo.pressed.connect(func() -> void: editor.abrir_tipos_entidad())
			add_child(boton_tipo)
		"aparicion":
			_titulo("Punto de aparición")
			_vector("centro", "Centro", 0.25)
			_nota("Aquí aparecen los jugadores al entrar al mundo.")
	var botones := HFlowContainer.new()
	add_child(botones)
	if sel["lista"] != "aparicion":
		_boton(botones, "Duplicar (Ctrl+D)", func() -> void: editor.duplicar_seleccion())
		_boton(botones, "Borrar (Supr)", func() -> void: editor.borrar_seleccion())
	_boton(botones, "Ver (F)", func() -> void: editor.enfocar_seleccion())


## Varios seleccionados: cuántos de cada cosa y lo que se puede hacer con todos.
func _mostrar_varios() -> void:
	var todos: Array = editor.seleccionados()
	var clave := {"varios": todos.size(), "principal": editor.seleccion}
	visible = true
	if _mostrando == clave:
		return
	_mostrando = clave
	for hijo in get_children():
		hijo.queue_free()
	_poner.clear()
	_titulo("%d objetos seleccionados" % todos.size())
	var cuentas := {}
	for par in todos:
		cuentas[par["lista"]] = int(cuentas.get(par["lista"], 0)) + 1
	var nombres := {"bloques": "bloques", "enemigos": "enemigos", "portales": "portales", "modelos": "modelos 3D", "entidades": "entidades"}
	var partes := PackedStringArray()
	for lista in cuentas:
		partes.append("%d %s" % [cuentas[lista], nombres.get(lista, lista)])
	_nota(", ".join(partes))
	_nota("Shift+clic agrega o quita uno. Las flechas del teclado, el arrastre y las flechas 3D los mueven a todos juntos.")
	var botones := HFlowContainer.new()
	add_child(botones)
	_boton(botones, "Copiar (Ctrl+C)", func() -> void: editor.copiar())
	_boton(botones, "Duplicar (Ctrl+D)", func() -> void: editor.duplicar_seleccion())
	_boton(botones, "Borrar (Supr)", func() -> void: editor.borrar_seleccion())


func _cambiar(campos: Dictionary) -> void:
	if not editor.cambiar_seleccion(campos):
		mostrar()  # rechazado: vuelve a enseñar los valores de verdad
		if editor.ultimo_error != "":
			editor.poner_estado("No se pudo: " + editor.ultimo_error)


# --- Campos --------------------------------------------------------------------

func _titulo(texto: String) -> void:
	var l := Label.new()
	l.text = texto
	l.add_theme_font_size_override("font_size", 19)
	l.add_theme_color_override("font_color", Color("#ffb347"))
	add_child(l)


func _etiqueta(texto: String, ayuda := "") -> void:
	var l := Label.new()
	l.text = texto
	l.tooltip_text = ayuda
	l.mouse_filter = Control.MOUSE_FILTER_PASS
	l.modulate = Color(1, 1, 1, 0.8)
	add_child(l)


func _nota(texto: String) -> void:
	var l := Label.new()
	l.text = texto
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size.x = 200
	l.modulate = Color(1, 1, 1, 0.6)
	add_child(l)


func _boton(padre: Control, texto: String, al_pulsar: Callable) -> void:
	var b := Button.new()
	b.text = texto
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(al_pulsar)
	padre.add_child(b)


func _spin(paso: float, minimo: float, maximo: float) -> SpinBox:
	var s := SpinBox.new()
	s.step = paso
	s.min_value = minimo
	s.max_value = maximo
	s.allow_greater = false
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.custom_minimum_size.x = 70
	return s


func _vector(clave: String, texto: String, paso: float, minimo := -Operaciones.LIMITE_COORDENADA) -> void:
	_etiqueta(texto + "  (x, y, z)")
	var fila := HBoxContainer.new()
	add_child(fila)
	var spins: Array[SpinBox] = []
	for eje in 3:
		var s := _spin(paso, minimo, Operaciones.MAX_TAMANO if minimo > 0.0 else Operaciones.LIMITE_COORDENADA)
		s.step = 0.01
		s.custom_arrow_step = paso
		fila.add_child(s)
		spins.append(s)
	for eje in 3:
		spins[eje].value_changed.connect(func(_v: float) -> void:
			_cambiar({clave: [spins[0].value, spins[1].value, spins[2].value]}))
	_poner[clave] = func(e: Dictionary) -> void:
		var v: Array = e.get(clave, [0, 0, 0])
		for eje in 3:
			if not spins[eje].get_line_edit().has_focus():
				spins[eje].set_value_no_signal(float(v[eje]))
	_poner[clave].call(editor.elemento_seleccionado())


func _numero(clave: String, texto: String, paso: float, minimo: float, maximo: float, por_defecto := 0.0) -> void:
	_etiqueta(texto)
	var s := _spin(0.01, minimo, maximo)
	s.custom_arrow_step = paso
	add_child(s)
	s.value_changed.connect(func(v: float) -> void:
		_cambiar({clave: v if v != por_defecto else null}))
	_poner[clave] = func(e: Dictionary) -> void:
		if not s.get_line_edit().has_focus():
			s.set_value_no_signal(float(e.get(clave, por_defecto)))
	_poner[clave].call(editor.elemento_seleccionado())


func _color(clave: String, texto: String, por_defecto := "#9a7f66") -> void:
	var fila := HBoxContainer.new()
	add_child(fila)
	var l := Label.new()
	l.text = texto
	fila.add_child(l)
	var b := ColorPickerButton.new()
	b.edit_alpha = false
	b.custom_minimum_size = Vector2(80, 28)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fila.add_child(b)
	# Un solo cambio al cerrar el selector (no uno por cada movimiento del ratón).
	b.popup_closed.connect(func() -> void: _cambiar({clave: "#" + b.color.to_html(false)}))
	_poner[clave] = func(e: Dictionary) -> void:
		b.color = Color.from_string(str(e.get(clave, por_defecto)), Color(por_defecto))
	_poner[clave].call(editor.elemento_seleccionado())


func _texto_campo(clave: String, texto: String, vacio: String, ayuda: String) -> void:
	_etiqueta(texto, ayuda)
	var campo := LineEdit.new()
	campo.placeholder_text = vacio
	campo.tooltip_text = ayuda
	add_child(campo)
	var enviar := func() -> void:
		var valor := campo.text.strip_edges()
		if valor != str(editor.elemento_seleccionado().get(clave, "")):
			_cambiar({clave: valor if valor != "" else null})
	campo.text_submitted.connect(func(_t: String) -> void: enviar.call())
	campo.focus_exited.connect(enviar)
	_poner[clave] = func(e: Dictionary) -> void:
		if not campo.has_focus():
			campo.text = str(e.get(clave, ""))
	_poner[clave].call(editor.elemento_seleccionado())


func _lineas(clave: String, texto: String) -> void:
	_etiqueta(texto)
	var caja := TextEdit.new()
	caja.custom_minimum_size.y = 80
	caja.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	add_child(caja)
	caja.focus_exited.connect(func() -> void:
		var lineas := Array(caja.text.split("\n")).map(func(x: String) -> String: return x.strip_edges()) \
			.filter(func(x: String) -> bool: return x != "")
		if lineas != editor.elemento_seleccionado().get(clave, []):
			_cambiar({clave: lineas if not lineas.is_empty() else null}))
	_poner[clave] = func(e: Dictionary) -> void:
		if not caja.has_focus():
			caja.text = "\n".join(PackedStringArray(e.get(clave, [])))
	_poner[clave].call(editor.elemento_seleccionado())


func _texto_largo(clave: String, texto: String) -> void:
	_etiqueta(texto)
	var caja := TextEdit.new()
	caja.custom_minimum_size.y = 80
	caja.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	add_child(caja)
	caja.focus_exited.connect(func() -> void:
		var valor := caja.text.strip_edges()
		if valor != str(editor.elemento_seleccionado().get(clave, "")):
			_cambiar({clave: valor if valor != "" else null}))
	_poner[clave] = func(e: Dictionary) -> void:
		if not caja.has_focus():
			caja.text = str(e.get(clave, ""))
	_poner[clave].call(editor.elemento_seleccionado())


func _casilla(clave: String, texto: String) -> void:
	var c := CheckBox.new()
	c.text = texto
	add_child(c)
	c.toggled.connect(func(v: bool) -> void: _cambiar({clave: true if v else null}))
	_poner[clave] = func(e: Dictionary) -> void: c.set_pressed_no_signal(bool(e.get(clave, false)))
	_poner[clave].call(editor.elemento_seleccionado())


## Elegir uno de los modelos del mundo (los de la Biblioteca que ya pusiste y los importados).
func _lista_modelos(clave: String, texto: String, con_ninguno: bool) -> void:
	_etiqueta(texto)
	var selector := OptionButton.new()
	add_child(selector)
	if con_ninguno:
		selector.add_item("(ninguno)")
		selector.set_item_metadata(0, "")
	for nombre in editor.modelos_del_mundo():
		selector.add_item(str(nombre).capitalize())
		selector.set_item_metadata(selector.item_count - 1, nombre)
	selector.item_selected.connect(func(i: int) -> void:
		var valor: String = selector.get_item_metadata(i)
		_cambiar({clave: valor if valor != "" else null}))
	_poner[clave] = func(e: Dictionary) -> void:
		for i in selector.item_count:
			if selector.get_item_metadata(i) == str(e.get(clave, "")):
				selector.select(i)
	_poner[clave].call(editor.elemento_seleccionado())


## Cómo se ve un NPC: aldeano, mago, guardia, comerciante.
func _estilo_npc() -> void:
	_etiqueta("Estilo")
	var selector := OptionButton.new()
	add_child(selector)
	var actual := str(editor.elemento_seleccionado().get("estilo", "npc"))
	var Muneco := preload("res://core/muneco.gd")
	for k in Muneco.ESTILOS_NPC:
		selector.add_item(Muneco.ESTILOS_NPC[k])
		selector.set_item_metadata(selector.item_count - 1, k)
		if k == actual:
			selector.select(selector.item_count - 1)
	selector.item_selected.connect(func(i: int) -> void:
		var v: String = selector.get_item_metadata(i)
		_cambiar({"estilo": v if v != "npc" else null}))


## Acabado del bloque: piedra, ladrillo, madera, metal...
func _acabado() -> void:
	_etiqueta("Acabado")
	var selector := OptionButton.new()
	add_child(selector)
	selector.add_item("(el de siempre)")
	selector.set_item_metadata(0, "")
	var actual := str(editor.elemento_seleccionado().get("acabado", ""))
	for k in Aspecto.ACABADOS:
		selector.add_item(str(Aspecto.ACABADOS[k][0]))
		selector.set_item_metadata(selector.item_count - 1, k)
		if k == actual:
			selector.select(selector.item_count - 1)
	selector.item_selected.connect(func(i: int) -> void:
		var v: String = selector.get_item_metadata(i)
		_cambiar({"acabado": v if v != "" else null}))


## Mecánica del bloque (agua, lava, hielo...) y sus parámetros.
func _mecanica() -> void:
	_etiqueta("Mecánica")
	var selector := OptionButton.new()
	add_child(selector)
	selector.add_item("(ninguna: bloque normal)")
	selector.set_item_metadata(0, "")
	for m in TipoJuego.MECANICAS:
		selector.add_item(str(TipoJuego.MECANICAS[m]["nombre"]))
		selector.set_item_metadata(selector.item_count - 1, m)
	var e: Dictionary = editor.elemento_seleccionado()
	var actual := str(e.get("mecanica", ""))
	for i in selector.item_count:
		if selector.get_item_metadata(i) == actual:
			selector.select(i)
	selector.item_selected.connect(func(i: int) -> void:
		var m: String = selector.get_item_metadata(i)
		var campos := {"mecanica": m if m != "" else null}
		# Fuera los parámetros de la mecánica anterior; los de la nueva con su valor de siempre.
		for otra in TipoJuego.MECANICAS:
			for p in TipoJuego.MECANICAS[otra]:
				if TipoJuego.MECANICAS[otra][p] is Array:
					campos[p] = null
		if m != "":
			for p in TipoJuego.MECANICAS[m]:
				var def: Variant = TipoJuego.MECANICAS[m][p]
				if def is Array:
					campos[p] = def[0]
			campos["color"] = TipoJuego.MECANICAS[m]["color"]
		_cambiar(campos)
		mostrar.call_deferred())
	if actual == "" or not TipoJuego.MECANICAS.has(actual):
		return
	var def: Dictionary = TipoJuego.MECANICAS[actual]
	_nota(str(def["ayuda"]))
	var nombres := {"danio": "Daño por segundo", "fuerza": "Fuerza del rebote", "factor": "Gravedad (1 = normal)",
		"cura": "Vida por segundo", "empuje": "Empuje del viento"}
	for p in def:
		if not def[p] is Array:
			continue
		if def[p][0] is Array:
			_vector(p, nombres.get(p, p), 1.0)
		else:
			_numero(p, nombres.get(p, p), 0.25 if p == "factor" else 1.0, def[p][1], def[p][2], def[p][0])


func _tipo_enemigo() -> void:
	_etiqueta("Tipo")
	var selector := OptionButton.new()
	add_child(selector)
	var tipos: Array = editor.datos["tipos_enemigo"].keys()
	for tipo in Operaciones.CATALOGO_ENEMIGOS:
		if not tipos.has(tipo):
			tipos.append(tipo)
	for tipo in tipos:
		var def: Dictionary = editor.datos["tipos_enemigo"].get(tipo, Operaciones.CATALOGO_ENEMIGOS.get(tipo, {}))
		selector.add_item(str(def.get("nombre", tipo)))
		selector.set_item_metadata(selector.item_count - 1, tipo)
	selector.item_selected.connect(func(i: int) -> void: _cambiar({"tipo": selector.get_item_metadata(i)}))
	_poner["tipo"] = func(e: Dictionary) -> void:
		for i in selector.item_count:
			if selector.get_item_metadata(i) == e.get("tipo"):
				selector.select(i)
	_poner["tipo"].call(editor.elemento_seleccionado())


func _tipo_entidad() -> void:
	_etiqueta("Tipo")
	var selector := OptionButton.new()
	add_child(selector)
	var tipos: Dictionary = editor.datos.get("tipos_entidad", {})
	for tipo in tipos:
		selector.add_item(str(tipos[tipo].get("nombre", tipo)) if tipos[tipo] is Dictionary else str(tipo))
		selector.set_item_metadata(selector.item_count - 1, tipo)
	selector.item_selected.connect(func(i: int) -> void: _cambiar({"tipo": selector.get_item_metadata(i)}))
	_poner["tipo"] = func(e: Dictionary) -> void:
		for i in selector.item_count:
			if selector.get_item_metadata(i) == e.get("tipo"):
				selector.select(i)
	_poner["tipo"].call(editor.elemento_seleccionado())


## Los componentes propios de la entidad con un campo cambiado (null lo quita; si un componente
## queda vacío, se quita; si no queda ninguno, null).
func _propios_con(e: Dictionary, comp: String, campo: String, valor: Variant) -> Variant:
	var propios: Dictionary = (e.get("componentes", {}) as Dictionary).duplicate(true) if e.get("componentes") is Dictionary else {}
	var p: Dictionary = propios.get(comp, {}) if propios.get(comp) is Dictionary else {}
	if valor == null:
		p.erase(campo)
	else:
		p[campo] = valor
	if p.is_empty():
		propios.erase(comp)
	else:
		propios[comp] = p
	return propios if not propios.is_empty() else null


func _propio(e: Dictionary, comp: String, campo: String) -> Variant:
	var propios: Variant = e.get("componentes")
	return propios[comp].get(campo) if propios is Dictionary and propios.get(comp) is Dictionary else null


func _propio_texto(comp: String, campo: String, texto: String, vacio: String) -> void:
	_etiqueta(texto)
	var linea := LineEdit.new()
	linea.placeholder_text = vacio
	add_child(linea)
	var enviar := func() -> void:
		var e: Dictionary = editor.elemento_seleccionado()
		var valor := linea.text.strip_edges()
		if valor != str(_propio(e, comp, campo) if _propio(e, comp, campo) != null else ""):
			_cambiar({"componentes": _propios_con(e, comp, campo, valor if valor != "" else null)})
	linea.text_submitted.connect(func(_t: String) -> void: enviar.call())
	linea.focus_exited.connect(enviar)
	_poner[comp + "." + campo] = func(e: Dictionary) -> void:
		if not linea.has_focus():
			var v: Variant = _propio(e, comp, campo)
			linea.text = str(v) if v != null else ""
	_poner[comp + "." + campo].call(editor.elemento_seleccionado())


func _propio_color(comp: String, campo: String, texto: String) -> void:
	var fila := HBoxContainer.new()
	add_child(fila)
	var l := Label.new()
	l.text = texto
	fila.add_child(l)
	var b := ColorPickerButton.new()
	b.edit_alpha = false
	b.custom_minimum_size = Vector2(80, 28)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fila.add_child(b)
	b.popup_closed.connect(func() -> void:
		_cambiar({"componentes": _propios_con(editor.elemento_seleccionado(), comp, campo, "#" + b.color.to_html(false))}))
	var quitar := Button.new()
	quitar.text = "Quitar"
	quitar.tooltip_text = "Vuelve al color de su tipo"
	quitar.pressed.connect(func() -> void:
		_cambiar({"componentes": _propios_con(editor.elemento_seleccionado(), comp, campo, null)}))
	fila.add_child(quitar)
	_poner[comp + "." + campo] = func(e: Dictionary) -> void:
		var comps: Dictionary = editor.componentes_de_entidad(e)
		b.color = Color.from_string(str(comps.get(comp, {}).get(campo, "#cccccc")), Color("#cccccc"))
		quitar.disabled = _propio(e, comp, campo) == null
	_poner[comp + "." + campo].call(editor.elemento_seleccionado())
