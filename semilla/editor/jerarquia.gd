extends VBoxContainer
## Jerarquía (como en Unity): la lista de todo lo que hay en el mundo, por grupos.
## Al elegir una fila se selecciona ese objeto en el editor (y al revés).
## Doble clic: la cámara va hacia él.

var editor: Node
var _arbol: Tree
var _filtro: LineEdit
var _plegados := {}      # grupo -> true si está plegado
var _refrescando := false

const GRUPOS := [
	["bloques", "Bloques"],
	["enemigos", "Enemigos"],
	["portales", "Portales"],
	["modelos", "Modelos 3D"],
	["entidades", "Entidades"],
	["npcs", "Personajes (NPC)"],
	["aparicion", "Aparición"],
]


func _ready() -> void:
	add_theme_constant_override("separation", 4)
	var titulo := Label.new()
	titulo.text = "Jerarquía"
	titulo.add_theme_font_size_override("font_size", 17)
	add_child(titulo)
	_filtro = LineEdit.new()
	_filtro.placeholder_text = "Buscar…"
	_filtro.clear_button_enabled = true
	_filtro.text_changed.connect(func(_t: String) -> void: refrescar())
	add_child(_filtro)
	_arbol = Tree.new()
	_arbol.hide_root = true
	_arbol.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_arbol.select_mode = Tree.SELECT_MULTI  # Ctrl+clic y Shift+clic eligen varios
	_arbol.multi_selected.connect(func(item: TreeItem, _columna: int, elegido: bool) -> void: _al_elegir(item if elegido else null))
	_arbol.item_activated.connect(func() -> void: editor.enfocar_seleccion())
	_arbol.item_collapsed.connect(func(item: TreeItem) -> void:
		if not _refrescando and item.get_metadata(0) is String:
			_plegados[item.get_metadata(0)] = item.collapsed)
	add_child(_arbol)
	editor.seleccion_cambiada.connect(_marcar_seleccion)


## Vuelve a llenar la lista con lo que hay en el mundo.
func refrescar() -> void:
	if _arbol == null:
		return
	_refrescando = true
	_arbol.clear()
	var raiz := _arbol.create_item()
	var buscar := _filtro.text.strip_edges().to_lower()
	for grupo in GRUPOS:
		var clave: String = grupo[0]
		var filas := _filas(clave)
		if buscar != "":
			filas = filas.filter(func(f: Array) -> bool: return str(f[1]).to_lower().contains(buscar))
		var item := _arbol.create_item(raiz)
		item.set_text(0, "%s (%d)" % [grupo[1], filas.size()])
		item.set_metadata(0, clave)
		item.set_selectable(0, false)
		item.set_custom_color(0, Color("#9fd4ff"))
		item.collapsed = _plegados.get(clave, clave == "bloques" and filas.size() > 30)
		for f in filas:
			var hijo := _arbol.create_item(item)
			hijo.set_text(0, f[1])
			hijo.set_metadata(0, [clave, f[0]])
	_refrescando = false
	_marcar_seleccion()


## [[id, texto], ...] de un grupo.
func _filas(clave: String) -> Array:
	var d: Dictionary = editor.datos
	var filas := []
	match clave:
		"bloques":
			var n := 0
			for b in d.get("bloques", []):
				n += 1
				var tam: Array = b.get("tam", [1, 1, 1])
				var nombre := str(b.get("id", "")) if b.get("id", "") != "" else "Bloque %d" % n
				filas.append([str(b.get("_id", "")), "%s  ·  %s×%s×%s" % [nombre, _num(tam[0]), _num(tam[1]), _num(tam[2])]])
		"enemigos":
			for e in d.get("enemigos", []):
				var tipo: Dictionary = d.get("tipos_enemigo", {}).get(str(e.get("tipo")), {})
				filas.append([str(e.get("_id", "")), str(tipo.get("nombre", e.get("tipo", "?")))])
		"modelos":
			for m in d.get("modelos", []):
				var escala: Variant = m.get("escala", 1.0)
				filas.append([str(m.get("_id", "")), str(m.get("recurso", "?")).capitalize()
					+ ("" if not (escala is float or escala is int) or float(escala) == 1.0 else "  ·  ×%s" % _num(escala))])
		"entidades":
			var tipos: Dictionary = d.get("tipos_entidad", {}) if d.get("tipos_entidad") is Dictionary else {}
			for e in d.get("entidades", []):
				if e is Dictionary:
					var def: Variant = tipos.get(str(e.get("tipo")), {})
					var nombre := str(def.get("nombre", e.get("tipo", "?"))) if def is Dictionary else str(e.get("tipo", "?"))
					filas.append([str(e.get("_id", "")), nombre + ("  ·  " + str(e["id"]) if e.has("id") else "")])
		"portales":
			for p in d.get("portales", []):
				filas.append([str(p.get("_id", "")), "%s → %s" % [p.get("nombre", ""), p.get("destino", "")]])
		"npcs":
			for n in d.get("npcs", []):
				if n is Dictionary:
					filas.append([str(n.get("id", "")), str(n.get("nombre", n.get("id", "")))])
		"aparicion":
			filas.append(["", "Punto de aparición"])
	return filas


static func _num(x: Variant) -> String:
	var f := float(x)
	return str(int(f)) if f == floorf(f) else str(snappedf(f, 0.01))


func _al_elegir(ultimo: TreeItem) -> void:
	if _refrescando:
		return
	var pares := []
	var item := _arbol.get_next_selected(null)
	while item:
		if item.get_metadata(0) is Array:
			pares.append({"lista": item.get_metadata(0)[0], "id": item.get_metadata(0)[1]})
		item = _arbol.get_next_selected(item)
	var principal := {}
	if ultimo and ultimo.get_metadata(0) is Array:
		principal = {"lista": ultimo.get_metadata(0)[0], "id": ultimo.get_metadata(0)[1]}
	if pares.size() == 1:
		editor.seleccionar(pares[0]["lista"], pares[0]["id"])
	else:
		editor.seleccionar_varios(pares, principal)


## Resalta en la lista lo que está seleccionado en el editor.
func _marcar_seleccion() -> void:
	if _arbol == null or _arbol.get_root() == null:
		return
	var todos: Array = editor.seleccionados()
	_refrescando = true
	_arbol.deselect_all()
	if not todos.is_empty():
		for grupo in _arbol.get_root().get_children():
			for item in grupo.get_children():
				var m: Variant = item.get_metadata(0)
				if m is Array and todos.has({"lista": m[0], "id": m[1]}):
					grupo.collapsed = false
					item.select(0)
					if m[0] == editor.seleccion["lista"] and m[1] == editor.seleccion["id"]:
						_arbol.scroll_to_item(item)
	_refrescando = false
