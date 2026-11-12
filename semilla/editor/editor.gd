extends Node3D
## Editor de mundos dentro del juego.
## Crea o modifica un mundo .seed colocando bloques, enemigos, portales y el
## punto de aparición con el ratón, sin escribir JSON ni programar.
##
## Está dividido en dos partes:
##   1. API de edición (nuevo_mundo, colocar_*, borrar_en, deshacer, guardar):
##      cambia el diccionario `datos` con el mismo formato que lee el juego.
##   2. Interacción (cámara, cursor, teclado e interfaz) que llama a esa API.

const Mundo = preload("res://core/mundo.gd")

const MAX_HISTORIAL := 60
const PASO_REJILLA := 0.25
const COLOR_FANTASMA := Color(0.4, 0.8, 1.0, 0.45)
const COLOR_BORRAR := Color(1.0, 0.25, 0.25, 0.5)

## Enemigos listos para usar en cualquier mundo; al colocar uno se copia al .seed.
const CATALOGO_ENEMIGOS := {
	"limo": {"nombre": "Limo", "color": "#4fc36a", "tamano": 1.0, "vida": 30, "ataque": 6,
		"defensa": 0, "velocidad": 2.5, "vision": 9, "experiencia": 10, "reaparicion": 8},
	"limo_rojo": {"nombre": "Limo Rojo", "color": "#d24a3a", "tamano": 1.3, "vida": 55, "ataque": 10,
		"defensa": 1, "velocidad": 3.0, "vision": 9, "experiencia": 22, "reaparicion": 15},
	"lobo": {"nombre": "Lobo", "color": "#8a8f99", "tamano": 1.1, "vida": 45, "ataque": 12,
		"defensa": 2, "velocidad": 4.5, "vision": 12, "experiencia": 20, "reaparicion": 12},
	"escorpion": {"nombre": "Escorpión", "color": "#7a2a1a", "tamano": 1.2, "vida": 60, "ataque": 14,
		"defensa": 3, "velocidad": 3.5, "vision": 10, "experiencia": 25, "reaparicion": 12},
	"golem": {"nombre": "Gólem", "color": "#6b6b5a", "tamano": 2.0, "vida": 180, "ataque": 18,
		"defensa": 8, "velocidad": 1.5, "vision": 7, "experiencia": 80, "reaparicion": 40},
}

enum Herramienta { BLOQUE, ENEMIGO, PORTAL, APARICION, BORRAR }
const NOMBRES_HERRAMIENTA := ["1 Bloque", "2 Enemigo", "3 Portal", "4 Aparición", "5 Borrar"]

var datos: Dictionary = {}
var id_mundo := ""
var herramienta: int = Herramienta.BLOQUE
var tamano_bloque := Vector3(2.0, 1.0, 2.0)
var color_bloque := Color("#9a7f66")
var giro := 0.0
var tipo_enemigo := "limo"
var destino_portal := ""
var nombre_portal := ""

var _mundo: Mundo
var _marcadores: Node3D
var _fantasma: MeshInstance3D
var _material_fantasma: StandardMaterial3D
var _historial: Array[Dictionary] = []
var _regex_id := RegEx.create_from_string("^[a-z0-9_]{2,32}$")

var _cursor_valido := false
var _cursor_pos := Vector3.ZERO
var _cursor_normal := Vector3.UP
var _cursor_objeto: Object = null

var _pivote: Node3D
var _camara: Camera3D
var _yaw := 0.0
var _pitch := 55.0
var _distancia := 26.0

# Interfaz
var _campo_id: LineEdit
var _campo_nombre: LineEdit
var _botones_herramienta: Array[Button] = []
var _seccion_bloque: Control
var _spin_tamano: Array[SpinBox] = []
var _boton_color: ColorPickerButton
var _etiqueta_giro: Label
var _seccion_enemigo: Control
var _selector_enemigo: OptionButton
var _seccion_portal: Control
var _campo_destino: LineEdit
var _campo_nombre_portal: LineEdit
var _botones_cielo: Array[ColorPickerButton] = []
var _check_proyecto: CheckBox
var _estado: Label


func _ready() -> void:
	_mundo = Mundo.new()
	_mundo.name = "Mundo"
	add_child(_mundo)
	_marcadores = Node3D.new()
	_marcadores.name = "Marcadores"
	add_child(_marcadores)
	_crear_camara()
	_crear_fantasma()
	_crear_interfaz()

	var red := get_node_or_null("/root/Red")
	var a_editar: String = red.editar_mundo if red else ""
	if a_editar != "":
		abrir_mundo(a_editar)
	else:
		nuevo_mundo("mi_mundo")
	_elegir_herramienta(Herramienta.BLOQUE)


# =============================================================================
# 1. API DE EDICIÓN
# =============================================================================

func nuevo_mundo(id: String) -> void:
	id_mundo = id
	datos = {
		"formato": Mundo.FORMATO,
		"version": Mundo.VERSION,
		"nombre": "Mundo nuevo",
		"descripcion": "Creado con el editor de la Semilla.",
		"cielo": {"arriba": "#3a6fb5", "horizonte": "#b7d3ee", "suelo": "#3b4a2f"},
		"sol": {"rotacion": [-50, -30, 0], "color": "#fff6e0", "energia": 1.0},
		"aparicion": {"centro": [0, 1, 0], "radio": 3},
		"limite_caida": -20,
		"jugador": {"vida": 100, "ataque": 10, "defensa": 2,
			"por_nivel": {"vida": 10, "ataque": 2, "defensa": 1}},
		"tipos_enemigo": {},
		"enemigos": [],
		"portales": [],
		"bloques": [{"pos": [0, -0.5, 0], "tam": [30, 1, 30], "color": "#5f8f52"}],
	}
	_historial.clear()
	_reconstruir()
	_sincronizar_interfaz()
	_poner_estado("Mundo nuevo. Coloca bloques con clic izquierdo.")


func abrir_mundo(nombre: String) -> bool:
	var d := Mundo.cargar(nombre)
	if d.is_empty():
		nuevo_mundo(nombre.get_file().trim_suffix(".seed"))
		_poner_estado("No se pudo abrir '%s'; empiezas uno nuevo con ese nombre." % nombre)
		return false
	id_mundo = nombre.get_file().trim_suffix(".seed")
	datos = d
	for clave in ["tipos_enemigo", "enemigos", "portales"]:
		if not datos.has(clave):
			datos[clave] = {} if clave == "tipos_enemigo" else []
	_historial.clear()
	_reconstruir()
	_sincronizar_interfaz()
	_poner_estado("Editando '%s' (%s)." % [datos["nombre"], Mundo.ruta_de(nombre)])
	return true


func colocar_bloque(centro: Vector3) -> void:
	_guardar_historial()
	var bloque := {"pos": _a_lista(centro), "tam": _a_lista(tamano_bloque), "color": "#" + color_bloque.to_html(false)}
	if giro != 0.0:
		bloque["giro"] = giro
	datos["bloques"].append(bloque)
	_reconstruir()


func colocar_enemigo(tipo: String, posicion: Vector3) -> bool:
	if not datos["tipos_enemigo"].has(tipo):
		if not CATALOGO_ENEMIGOS.has(tipo):
			_poner_estado("No existe el tipo de enemigo '%s'." % tipo)
			return false
		datos["tipos_enemigo"][tipo] = CATALOGO_ENEMIGOS[tipo].duplicate(true)
		datos["tipos_enemigo"][tipo]["botin"] = [{"objeto": "pocion", "probabilidad": 0.3}]
	_guardar_historial()
	datos["enemigos"].append({"tipo": tipo, "pos": _a_lista(posicion)})
	_reconstruir()
	return true


func colocar_portal(posicion: Vector3, destino: String, nombre: String) -> bool:
	destino = destino.strip_edges().to_lower()
	if destino == "":
		_poner_estado("Escribe el mundo de destino del portal (por ejemplo: inicio).")
		return false
	_guardar_historial()
	var portal := {"pos": _a_lista(posicion), "destino": destino, "nombre": nombre.strip_edges() if nombre.strip_edges() != "" else destino}
	datos["portales"].append(portal)
	_reconstruir()
	return true


func poner_aparicion(posicion: Vector3) -> void:
	_guardar_historial()
	var aparicion: Dictionary = datos.get("aparicion", {"radio": 3})
	aparicion["centro"] = _a_lista(posicion + Vector3(0.0, 1.0, 0.0))
	datos["aparicion"] = aparicion
	_reconstruir()


## Borra el enemigo o portal más cercano al punto; si no hay, el bloque señalado.
## Devuelve qué se borró ("enemigo", "portal", "bloque") o "".
func borrar_en(punto: Vector3, objeto: Object) -> String:
	for lista_nombre in ["enemigos", "portales"]:
		var lista: Array = datos[lista_nombre]
		for i in range(lista.size() - 1, -1, -1):
			var p := Mundo.vector(lista[i]["pos"])
			if Vector2(p.x - punto.x, p.z - punto.z).length() <= 1.5 and absf(p.y - punto.y) < 3.0:
				_guardar_historial()
				lista.remove_at(i)
				_reconstruir()
				return "enemigo" if lista_nombre == "enemigos" else "portal"
	if objeto and objeto.has_meta("indice_bloque"):
		var indice: int = objeto.get_meta("indice_bloque")
		if indice < datos["bloques"].size():
			_guardar_historial()
			datos["bloques"].remove_at(indice)
			_reconstruir()
			return "bloque"
	return ""


func deshacer() -> bool:
	if _historial.is_empty():
		return false
	datos = _historial.pop_back()
	_reconstruir()
	_sincronizar_interfaz()
	return true


## Guarda el mundo. Devuelve "" si salió bien, o el motivo del error.
## en_proyecto: true → res://mundos (se sube a git); false → carpeta del usuario.
func guardar(en_proyecto: bool) -> String:
	if _regex_id.search(id_mundo) == null:
		return "El nombre de archivo debe tener de 2 a 32 letras minúsculas, números o _ (sin espacios)."
	var error := Mundo.validar(datos)
	if error != "":
		return "El mundo tiene un error: " + error
	var carpeta := Mundo.CARPETA_PROYECTO if en_proyecto else Mundo.CARPETA_USUARIO
	DirAccess.make_dir_recursive_absolute(carpeta)
	var ruta := "%s/%s.seed" % [carpeta, id_mundo]
	var archivo := FileAccess.open(ruta, FileAccess.WRITE)
	if archivo == null:
		return "No se pudo escribir %s" % ruta
	archivo.store_string(JSON.stringify(_sin_decimales_inutiles(datos), "\t", false))
	archivo.close()
	# Una copia vieja en la carpeta del usuario taparía la versión del proyecto.
	var copia_usuario := "%s/%s.seed" % [Mundo.CARPETA_USUARIO, id_mundo]
	if en_proyecto and FileAccess.file_exists(copia_usuario):
		DirAccess.remove_absolute(copia_usuario)
	print("[Editor] Guardado %s" % ruta)
	return ""


## JSON guarda todos los números como decimales (100.0). Para que el archivo
## se lea mejor, los que son enteros se escriben como enteros (100).
func _sin_decimales_inutiles(v: Variant) -> Variant:
	if v is float and is_finite(v) and v == floorf(v) and absf(v) < 1e12:
		return int(v)
	if v is Array:
		return v.map(_sin_decimales_inutiles)
	if v is Dictionary:
		var limpio := {}
		for clave in v:
			limpio[clave] = _sin_decimales_inutiles(v[clave])
		return limpio
	return v


func _guardar_historial() -> void:
	_historial.append(datos.duplicate(true))
	if _historial.size() > MAX_HISTORIAL:
		_historial.pop_front()


func _a_lista(v: Vector3) -> Array:
	return [snappedf(v.x, 0.01), snappedf(v.y, 0.01), snappedf(v.z, 0.01)]


## Vuelve a construir el mundo y los marcadores a partir de `datos`.
func _reconstruir() -> void:
	_mundo.construir(datos, false)
	for hijo in _marcadores.get_children():
		hijo.queue_free()
	for e in datos["enemigos"]:
		var tipo: Dictionary = datos["tipos_enemigo"].get(str(e["tipo"]), {})
		var tamano := float(tipo.get("tamano", 1.0))
		var color := Color.from_string(str(tipo.get("color", "")), Color(0.8, 0.3, 0.3))
		var esfera := SphereMesh.new()
		esfera.radius = tamano * 0.5
		esfera.height = tamano * 0.7
		_crear_marcador(Mundo.vector(e["pos"]), esfera, color, str(tipo.get("nombre", e["tipo"])), tamano * 0.35)
	var aparicion: Dictionary = datos.get("aparicion", {})
	var disco := CylinderMesh.new()
	disco.top_radius = maxf(float(aparicion.get("radio", 3.0)), 0.5)
	disco.bottom_radius = disco.top_radius
	disco.height = 0.08
	var centro := Mundo.vector(aparicion.get("centro", [0, 1, 0])) - Vector3(0.0, 1.0, 0.0)
	_crear_marcador(centro, disco, Color(0.3, 1.0, 0.4, 0.35), "Aparición", 0.05)
	_actualizar_titulo()


func _crear_marcador(posicion: Vector3, malla: Mesh, color: Color, texto: String, altura: float) -> void:
	var nodo := Node3D.new()
	nodo.position = posicion
	var instancia := MeshInstance3D.new()
	instancia.mesh = malla
	instancia.position.y = altura
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	if color.a < 1.0:
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	instancia.material_override = material
	nodo.add_child(instancia)
	var etiqueta := Label3D.new()
	etiqueta.text = texto
	etiqueta.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	etiqueta.position.y = altura * 2.0 + 0.9
	etiqueta.font_size = 64
	etiqueta.pixel_size = 0.012
	etiqueta.outline_size = 12
	etiqueta.no_depth_test = true
	nodo.add_child(etiqueta)
	_marcadores.add_child(nodo)


# =============================================================================
# 2. INTERACCIÓN
# =============================================================================

func _physics_process(_delta: float) -> void:
	_actualizar_cursor()


func _process(delta: float) -> void:
	_mover_camara(delta)
	_actualizar_fantasma()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		match event.button_index:
			MOUSE_BUTTON_LEFT:
				_aplicar_herramienta()
			MOUSE_BUTTON_WHEEL_UP:
				_distancia = clampf(_distancia * 0.9, 4.0, 90.0)
			MOUSE_BUTTON_WHEEL_DOWN:
				_distancia = clampf(_distancia * 1.1, 4.0, 90.0)
	elif event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_RIGHT:
		_yaw -= event.relative.x * 0.3
		_pitch = clampf(_pitch + event.relative.y * 0.3, 10.0, 89.0)
	elif event is InputEventKey and event.pressed and not event.echo:
		if event.ctrl_pressed and event.physical_keycode == KEY_Z:
			_poner_estado("Deshecho." if deshacer() else "No hay nada que deshacer.")
		elif event.ctrl_pressed and event.physical_keycode == KEY_S:
			_on_guardar()
		elif event.physical_keycode >= KEY_1 and event.physical_keycode <= KEY_5:
			_elegir_herramienta(event.physical_keycode - KEY_1)
		elif event.physical_keycode == KEY_R:
			giro = fmod(giro + 15.0, 360.0)
			_actualizar_etiqueta_giro()


func _aplicar_herramienta() -> void:
	if not _cursor_valido:
		return
	var rejilla := Vector3.ONE * PASO_REJILLA
	match herramienta:
		Herramienta.BLOQUE:
			colocar_bloque(_posicion_bloque())
		Herramienta.ENEMIGO:
			if colocar_enemigo(tipo_enemigo, (_cursor_pos + Vector3(0.0, 0.5, 0.0)).snapped(rejilla)):
				_poner_estado("Enemigo '%s' colocado." % tipo_enemigo)
		Herramienta.PORTAL:
			if colocar_portal(_cursor_pos.snapped(rejilla), destino_portal, nombre_portal):
				_poner_estado("Portal hacia '%s' colocado." % destino_portal)
		Herramienta.APARICION:
			poner_aparicion(_cursor_pos.snapped(rejilla))
			_poner_estado("Punto de aparición movido.")
		Herramienta.BORRAR:
			var borrado := borrar_en(_cursor_pos, _cursor_objeto)
			_poner_estado("Borrado: %s." % borrado if borrado != "" else "No hay nada que borrar ahí.")


## Centro del bloque para que quede apoyado sobre la cara señalada.
func _posicion_bloque() -> Vector3:
	var n := _cursor_normal.round()
	var mitad := absf(n.x) * tamano_bloque.x * 0.5 + absf(n.y) * tamano_bloque.y * 0.5 + absf(n.z) * tamano_bloque.z * 0.5
	return (_cursor_pos + n * mitad).snapped(Vector3.ONE * PASO_REJILLA)


func _actualizar_cursor() -> void:
	if _camara == null or not is_inside_tree():
		return
	var raton := get_viewport().get_mouse_position()
	var origen := _camara.project_ray_origin(raton)
	var direccion := _camara.project_ray_normal(raton)
	var consulta := PhysicsRayQueryParameters3D.create(origen, origen + direccion * 500.0)
	var resultado := get_world_3d().direct_space_state.intersect_ray(consulta)
	if not resultado.is_empty():
		_cursor_valido = true
		_cursor_pos = resultado["position"]
		_cursor_normal = resultado["normal"]
		_cursor_objeto = resultado["collider"]
		return
	# Sin bloques debajo: usa el plano del suelo (y = 0).
	var en_plano: Variant = Plane(Vector3.UP, 0.0).intersects_ray(origen, direccion)
	_cursor_valido = en_plano != null
	if _cursor_valido:
		_cursor_pos = en_plano
		_cursor_normal = Vector3.UP
		_cursor_objeto = null


func _actualizar_fantasma() -> void:
	_fantasma.visible = _cursor_valido
	if not _cursor_valido:
		return
	_fantasma.rotation_degrees = Vector3.ZERO
	_fantasma.scale = Vector3.ONE
	_material_fantasma.albedo_color = COLOR_FANTASMA
	var rejilla := Vector3.ONE * PASO_REJILLA
	match herramienta:
		Herramienta.BLOQUE:
			_fantasma.mesh = _malla_caja
			_fantasma.scale = tamano_bloque
			_fantasma.rotation_degrees.y = giro
			_fantasma.position = _posicion_bloque()
		Herramienta.ENEMIGO:
			_fantasma.mesh = _malla_esfera
			_fantasma.position = (_cursor_pos + Vector3(0.0, 0.5, 0.0)).snapped(rejilla)
		Herramienta.PORTAL:
			_fantasma.mesh = _malla_toro
			_fantasma.rotation_degrees.x = 90.0
			_fantasma.position = _cursor_pos.snapped(rejilla) + Vector3(0.0, 1.6, 0.0)
		Herramienta.APARICION:
			_fantasma.mesh = _malla_disco
			_fantasma.position = _cursor_pos.snapped(rejilla) + Vector3(0.0, 0.05, 0.0)
		Herramienta.BORRAR:
			_fantasma.mesh = _malla_caja
			_fantasma.scale = Vector3.ONE * 0.6
			_fantasma.position = _cursor_pos
			_material_fantasma.albedo_color = COLOR_BORRAR


# --- Cámara ------------------------------------------------------------------

func _crear_camara() -> void:
	_pivote = Node3D.new()
	add_child(_pivote)
	_camara = Camera3D.new()
	_pivote.add_child(_camara)
	_camara.make_current()


func _mover_camara(delta: float) -> void:
	var escribiendo := get_viewport().gui_get_focus_owner() is LineEdit
	if not escribiendo:
		var mover := Vector3.ZERO
		if Input.is_physical_key_pressed(KEY_W):
			mover.z -= 1.0
		if Input.is_physical_key_pressed(KEY_S) and not Input.is_physical_key_pressed(KEY_CTRL):
			mover.z += 1.0
		if Input.is_physical_key_pressed(KEY_A):
			mover.x -= 1.0
		if Input.is_physical_key_pressed(KEY_D):
			mover.x += 1.0
		if Input.is_physical_key_pressed(KEY_E):
			mover.y += 1.0
		if Input.is_physical_key_pressed(KEY_Q):
			mover.y -= 1.0
		var rapidez := _distancia * 0.8 * (2.5 if Input.is_physical_key_pressed(KEY_SHIFT) else 1.0)
		_pivote.position += Basis(Vector3.UP, deg_to_rad(_yaw)) * mover * rapidez * delta
	_pivote.rotation_degrees.y = _yaw
	var p := deg_to_rad(_pitch)
	_camara.position = Vector3(0.0, sin(p), cos(p)) * _distancia
	_camara.look_at(_pivote.global_position)


# --- Vista previa ("fantasma") -----------------------------------------------

var _malla_caja := BoxMesh.new()
var _malla_esfera := SphereMesh.new()
var _malla_toro := TorusMesh.new()
var _malla_disco := CylinderMesh.new()


func _crear_fantasma() -> void:
	_malla_toro.inner_radius = 1.275
	_malla_toro.outer_radius = 1.5
	_malla_disco.top_radius = 1.0
	_malla_disco.bottom_radius = 1.0
	_malla_disco.height = 0.1
	_material_fantasma = StandardMaterial3D.new()
	_material_fantasma.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_material_fantasma.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_material_fantasma.albedo_color = COLOR_FANTASMA
	_fantasma = MeshInstance3D.new()
	_fantasma.mesh = _malla_caja
	_fantasma.material_override = _material_fantasma
	_fantasma.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_fantasma)


# --- Interfaz ----------------------------------------------------------------

func _crear_interfaz() -> void:
	var capa := CanvasLayer.new()
	add_child(capa)

	var panel := PanelContainer.new()
	panel.position = Vector2(12, 12)
	capa.add_child(panel)
	var desplazable := ScrollContainer.new()
	desplazable.custom_minimum_size = Vector2(300, 600)
	desplazable.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	panel.add_child(desplazable)
	var caja := VBoxContainer.new()
	caja.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	caja.add_theme_constant_override("separation", 6)
	desplazable.add_child(caja)

	_titulo(caja, "Editor de mundos")
	caja.add_child(_texto("Archivo (minúsculas, sin espacios):"))
	_campo_id = LineEdit.new()
	_campo_id.text_changed.connect(func(t: String) -> void: id_mundo = t.strip_edges().to_lower())
	caja.add_child(_campo_id)
	caja.add_child(_texto("Nombre visible del mundo:"))
	_campo_nombre = LineEdit.new()
	_campo_nombre.text_changed.connect(func(t: String) -> void:
		datos["nombre"] = t
		_actualizar_titulo())
	caja.add_child(_campo_nombre)

	_titulo(caja, "Herramienta")
	var rejilla := GridContainer.new()
	rejilla.columns = 3
	caja.add_child(rejilla)
	var grupo := ButtonGroup.new()
	for i in NOMBRES_HERRAMIENTA.size():
		var boton := Button.new()
		boton.text = NOMBRES_HERRAMIENTA[i]
		boton.toggle_mode = true
		boton.button_group = grupo
		boton.focus_mode = Control.FOCUS_NONE
		boton.pressed.connect(_elegir_herramienta.bind(i))
		rejilla.add_child(boton)
		_botones_herramienta.append(boton)

	# Bloque
	var seccion := VBoxContainer.new()
	_seccion_bloque = seccion
	caja.add_child(seccion)
	seccion.add_child(_texto("Tamaño (ancho, alto, fondo):"))
	var fila := HBoxContainer.new()
	seccion.add_child(fila)
	for eje in 3:
		var spin := SpinBox.new()
		spin.min_value = 0.25
		spin.max_value = 200.0
		spin.step = 0.25
		spin.value = tamano_bloque[eje]
		spin.custom_minimum_size.x = 90
		spin.value_changed.connect(func(v: float) -> void: tamano_bloque[eje] = v)
		fila.add_child(spin)
		_spin_tamano.append(spin)
	var fila_color := HBoxContainer.new()
	seccion.add_child(fila_color)
	fila_color.add_child(_texto("Color:"))
	_boton_color = ColorPickerButton.new()
	_boton_color.color = color_bloque
	_boton_color.edit_alpha = false
	_boton_color.custom_minimum_size = Vector2(60, 28)
	_boton_color.color_changed.connect(func(c: Color) -> void: color_bloque = c)
	fila_color.add_child(_boton_color)
	_etiqueta_giro = _texto("")
	fila_color.add_child(_etiqueta_giro)
	_actualizar_etiqueta_giro()

	# Enemigo
	seccion = VBoxContainer.new()
	_seccion_enemigo = seccion
	caja.add_child(seccion)
	seccion.add_child(_texto("Tipo de enemigo:"))
	_selector_enemigo = OptionButton.new()
	_selector_enemigo.item_selected.connect(func(i: int) -> void: tipo_enemigo = _selector_enemigo.get_item_text(i))
	seccion.add_child(_selector_enemigo)

	# Portal
	seccion = VBoxContainer.new()
	_seccion_portal = seccion
	caja.add_child(seccion)
	seccion.add_child(_texto("Mundo de destino (archivo):"))
	_campo_destino = LineEdit.new()
	_campo_destino.placeholder_text = "inicio"
	_campo_destino.text_changed.connect(func(t: String) -> void: destino_portal = t)
	seccion.add_child(_campo_destino)
	seccion.add_child(_texto("Texto del portal:"))
	_campo_nombre_portal = LineEdit.new()
	_campo_nombre_portal.placeholder_text = "Pradera de Inicio"
	_campo_nombre_portal.text_changed.connect(func(t: String) -> void: nombre_portal = t)
	seccion.add_child(_campo_nombre_portal)

	_titulo(caja, "Cielo (arriba, horizonte, suelo)")
	var fila_cielo := HBoxContainer.new()
	caja.add_child(fila_cielo)
	for clave in ["arriba", "horizonte", "suelo"]:
		var boton := ColorPickerButton.new()
		boton.edit_alpha = false
		boton.custom_minimum_size = Vector2(60, 28)
		boton.color_changed.connect(func(c: Color) -> void:
			datos["cielo"][clave] = "#" + c.to_html(false)
			_reconstruir())
		fila_cielo.add_child(boton)
		_botones_cielo.append(boton)

	_titulo(caja, "Archivo")
	_check_proyecto = CheckBox.new()
	_check_proyecto.text = "Guardar en el proyecto (res://mundos)"
	_check_proyecto.button_pressed = OS.has_feature("editor")
	_check_proyecto.tooltip_text = "Marcado: se guarda junto al código y se sube a git.\nDesmarcado: se guarda en la carpeta del usuario."
	caja.add_child(_check_proyecto)
	var botones := HBoxContainer.new()
	caja.add_child(botones)
	for par in [["Nuevo", _on_nuevo], ["Guardar", _on_guardar], ["Probar", _on_probar], ["Salir", _on_salir]]:
		var boton := Button.new()
		boton.text = par[0]
		boton.focus_mode = Control.FOCUS_NONE
		boton.pressed.connect(par[1])
		botones.add_child(boton)

	_estado = _texto("")
	_estado.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	caja.add_child(_estado)

	var ayuda := Label.new()
	ayuda.text = "WASD mover · Q/E bajar/subir · Shift rápido · Clic derecho + arrastrar: girar vista · Rueda: zoom\nClic izquierdo: usar herramienta · R: girar bloque 15° · Ctrl+Z: deshacer · Ctrl+S: guardar"
	ayuda.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	ayuda.position = Vector2(330, -52)
	ayuda.grow_vertical = Control.GROW_DIRECTION_BEGIN
	ayuda.add_theme_color_override("font_outline_color", Color.BLACK)
	ayuda.add_theme_constant_override("outline_size", 6)
	capa.add_child(ayuda)


func _titulo(padre: Control, texto: String) -> void:
	var etiqueta := Label.new()
	etiqueta.text = texto
	etiqueta.add_theme_font_size_override("font_size", 17)
	etiqueta.add_theme_color_override("font_color", Color("#9fd4ff"))
	padre.add_child(etiqueta)


func _texto(texto: String) -> Label:
	var etiqueta := Label.new()
	etiqueta.text = texto
	return etiqueta


func _elegir_herramienta(h: int) -> void:
	herramienta = h
	if h < _botones_herramienta.size():
		_botones_herramienta[h].button_pressed = true
	_seccion_bloque.visible = h == Herramienta.BLOQUE
	_seccion_enemigo.visible = h == Herramienta.ENEMIGO
	_seccion_portal.visible = h == Herramienta.PORTAL


func _actualizar_etiqueta_giro() -> void:
	_etiqueta_giro.text = "   Giro: %d° (R)" % int(giro)


## Copia los datos del mundo a los campos de la interfaz.
func _sincronizar_interfaz() -> void:
	_campo_id.text = id_mundo
	_campo_nombre.text = str(datos.get("nombre", ""))
	var cielo: Dictionary = datos.get("cielo", {})
	if datos.has("cielo") == false:
		datos["cielo"] = cielo
	var por_defecto := ["#3a6fb5", "#b7d3ee", "#3b4a2f"]
	var claves := ["arriba", "horizonte", "suelo"]
	for i in 3:
		_botones_cielo[i].color = Color.from_string(str(cielo.get(claves[i], por_defecto[i])), Color(por_defecto[i]))
	_selector_enemigo.clear()
	var tipos: Array = datos["tipos_enemigo"].keys()
	for tipo in CATALOGO_ENEMIGOS:
		if not tipos.has(tipo):
			tipos.append(tipo)
	for tipo in tipos:
		_selector_enemigo.add_item(str(tipo))
		if str(tipo) == tipo_enemigo:
			_selector_enemigo.select(_selector_enemigo.item_count - 1)
	if _selector_enemigo.selected >= 0:
		tipo_enemigo = _selector_enemigo.get_item_text(_selector_enemigo.selected)
	_actualizar_titulo()


func _actualizar_titulo() -> void:
	if is_inside_tree() and DisplayServer.get_name() != "headless":
		get_window().title = "Semilla — Editor: %s (%s.seed) — %d bloques, %d enemigos, %d portales" % [
			datos.get("nombre", ""), id_mundo, datos["bloques"].size(), datos["enemigos"].size(), datos["portales"].size()]


func _poner_estado(texto: String) -> void:
	print("[Editor] " + texto)
	if _estado:
		_estado.text = texto


# --- Botones -----------------------------------------------------------------

func _on_nuevo() -> void:
	nuevo_mundo("mi_mundo")


func _on_guardar() -> bool:
	var error := guardar(_check_proyecto.button_pressed)
	if error != "":
		_poner_estado(error)
		return false
	_poner_estado("Guardado como '%s'." % id_mundo)
	return true


## Guarda y abre el mundo en modo anfitrión para jugarlo. F5 vuelve aquí.
func _on_probar() -> void:
	if not _on_guardar():
		return
	var red := get_node_or_null("/root/Red")
	red.editar_mundo = id_mundo
	red.mundo_en_prueba = id_mundo
	get_tree().change_scene_to_file("res://main.tscn")


func _on_salir() -> void:
	var red := get_node_or_null("/root/Red")
	if red:
		red.editar_mundo = ""
	get_tree().change_scene_to_file("res://main.tscn")

