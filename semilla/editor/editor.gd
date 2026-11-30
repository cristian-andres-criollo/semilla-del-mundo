extends Node3D
## Editor de mundos dentro del juego.
## Crea o modifica un mundo .seed colocando bloques, enemigos, portales y el
## punto de aparición con el ratón, sin escribir JSON ni programar.
##
## Está dividido en dos partes:
##   1. API de edición (nuevo_mundo, colocar_*, borrar_en, deshacer, guardar):
##      cada cambio es una operación (editor/operaciones.gd) que cambia el
##      diccionario `datos` con el mismo formato que lee el juego.
##   2. Interacción (cámara, cursor, teclado e interfaz) que llama a esa API.
##
## En una sesión de edición en red (editor/colaboracion.gd) las operaciones
## no se aplican aquí directamente: las valida y reparte el anfitrión.

const Mundo = preload("res://core/mundo.gd")
const Kit = preload("res://core/kit.gd")
const Operaciones = preload("res://editor/operaciones.gd")
const Colaboracion = preload("res://editor/colaboracion.gd")
const RedScript = preload("res://red/red.gd")

const MAX_HISTORIAL := Operaciones.MAX_HISTORIAL
const PASO_REJILLA := 0.25
const COLOR_FANTASMA := Color(0.4, 0.8, 1.0, 0.45)
const COLOR_BORRAR := Color(1.0, 0.25, 0.25, 0.5)

## Enemigos listos para usar en cualquier mundo; al colocar uno se copia al .seed.
const CATALOGO_ENEMIGOS := Operaciones.CATALOGO_ENEMIGOS
## Autor de los cambios hechos en esta PC (1 = anfitrión o editor a solas).
const AUTOR_LOCAL := 1

enum Herramienta { BLOQUE, ENEMIGO, PORTAL, APARICION, BORRAR, NPC }
const NOMBRES_HERRAMIENTA := ["1 Bloque", "2 Enemigo", "3 Portal", "4 Aparición", "5 Borrar", "6 NPC"]
const PanelJuego = preload("res://editor/panel_juego.gd")

var datos: Dictionary = {}
var id_mundo := ""
## El motivo del último cambio rechazado (lo muestra el panel «Juego del mundo»).
var ultimo_error := ""
## Panel «Juego del mundo»: NPC, misiones, objetos, enemigos, reglas y eventos.
var panel_juego: Window
var herramienta: int = Herramienta.BLOQUE
var tamano_bloque := Vector3(2.0, 1.0, 2.0)
var color_bloque := Color("#9a7f66")
var giro := 0.0
var tipo_enemigo := "limo"
var destino_portal := ""
var nombre_portal := ""

## Valida y aplica las operaciones (a solas o como anfitrión) y guarda el historial.
var motor := Operaciones.new()
## Sesión de edición en red (inactiva si editas a solas).
var colab: Node
## Pruebas: si no es null, el cursor está fijo aquí (los bots no tienen ratón).
var cursor_fijo: Variant = null

var _mundo: Mundo
var _marcadores: Node3D
var _fantasma: MeshInstance3D
var _material_fantasma: StandardMaterial3D
var _regex_id := RegEx.create_from_string("^[a-z0-9_]{2,32}$")
var _reconstruir_pendiente := false
var _reloj_nombre: Timer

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
var _selector_plantilla: OptionButton  # plantilla para «Nuevo» (core/kit.gd)
var _estado: Label
var _botones_archivo := {}
# Interfaz de la sesión en red
var _campo_creador: LineEdit
var _campo_ip: LineEdit
var _spin_puerto: SpinBox
var _campo_clave: LineEdit
var _boton_abrir_sesion: Button
var _boton_unirse: Button
var _boton_salir_sesion: Button
var _lista_creadores: RichTextLabel
var _panel_creadores: PanelContainer


func _ready() -> void:
	_mundo = Mundo.new()
	_mundo.name = "Mundo"
	add_child(_mundo)
	_marcadores = Node3D.new()
	_marcadores.name = "Marcadores"
	add_child(_marcadores)
	colab = Colaboracion.new()
	colab.editor = self
	add_child(colab)
	_reloj_nombre = Timer.new()
	_reloj_nombre.one_shot = true
	_reloj_nombre.wait_time = 0.6
	_reloj_nombre.timeout.connect(_enviar_nombre)
	add_child(_reloj_nombre)
	_crear_camara()
	_crear_fantasma()
	_crear_interfaz()
	panel_juego = PanelJuego.new()
	panel_juego.editor = self
	add_child(panel_juego)

	var red := get_node_or_null("/root/Red")
	var opciones: Dictionary = red.opciones if red else {}
	# La sesión por argumentos se abre solo la primera vez (no al volver al editor).
	var sesion_por_argumentos := red != null and not red.has_meta("sesion_edicion_hecha") \
		and (opciones.has("editor-servidor") or opciones.has("editor-unirse"))
	var a_editar: String = red.editar_mundo if red else ""
	if sesion_por_argumentos and opciones.get("editor-servidor") is String:
		a_editar = opciones["editor-servidor"]
	if a_editar != "":
		abrir_mundo(a_editar)
	else:
		nuevo_mundo("mi_mundo")
	_elegir_herramienta(Herramienta.BLOQUE)
	if sesion_por_argumentos:
		red.set_meta("sesion_edicion_hecha", true)
		_iniciar_sesion_por_argumentos(opciones)


## --editor-servidor=MUNDO abre una sesión; --editor-unirse=IP se une a una.
## Usan también --puerto, --nombre y --clave-edicion. --bot-editor=GUION (pruebas).
func _iniciar_sesion_por_argumentos(opciones: Dictionary) -> void:
	var puerto := int(opciones.get("puerto", RedScript.PUERTO_POR_DEFECTO))
	var clave := str(opciones.get("clave-edicion", "")) if opciones.get("clave-edicion") is String else ""
	_spin_puerto.value = puerto
	_campo_clave.text = clave
	var error := ""
	if opciones.has("editor-servidor"):
		error = colab.abrir(puerto, _nombre_creador(), clave)
	else:
		var ip := str(opciones["editor-unirse"]) if opciones["editor-unirse"] is String else "127.0.0.1"
		_campo_ip.text = ip
		error = colab.unirse(ip, puerto, _nombre_creador(), clave)
	if error != "":
		poner_estado(error)
	if opciones.get("bot-editor") is String:
		# Bot de pruebas (pruebas/bot_editor.gd): no se incluye en los ejecutables.
		var guion: Script = load("res://pruebas/bot_editor.gd")
		if guion:
			var bot: Node = guion.new()
			bot.configurar(self, opciones["bot-editor"])
			add_child(bot)


# =============================================================================
# 1. API DE EDICIÓN
# =============================================================================

func nuevo_mundo(id: String, plantilla := "") -> void:
	if colab.activa:
		poner_estado("En una sesión de edición no se puede empezar otro mundo; sal de la sesión primero.")
		return
	id_mundo = id
	# Desde una plantilla del kit del creador (acción, magia, exploración...).
	var desde := Kit.plantilla(plantilla) if plantilla != "" else {}
	if not desde.is_empty():
		desde["nombre"] = "Mundo nuevo"
		_poner_datos(desde)
		poner_estado("Mundo nuevo desde la plantilla '%s'. Sus reglas y eventos están en el .seed." % plantilla)
		return
	_poner_datos({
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
	})
	poner_estado("Mundo nuevo. Coloca bloques con clic izquierdo.")


func abrir_mundo(nombre: String) -> bool:
	if colab.activa:
		poner_estado("En una sesión de edición no se puede abrir otro mundo; sal de la sesión primero.")
		return false
	var d := Mundo.cargar(nombre)
	if d.is_empty():
		nuevo_mundo(nombre.get_file().trim_suffix(".seed"))
		poner_estado("No se pudo abrir '%s'; empiezas uno nuevo con ese nombre." % nombre)
		return false
	id_mundo = nombre.get_file().trim_suffix(".seed")
	_poner_datos(d)
	poner_estado("Editando '%s' (%s)." % [datos["nombre"], Mundo.ruta_de(nombre)])
	return true


func _poner_datos(d: Dictionary) -> void:
	datos = d
	motor.reiniciar(datos)
	_reconstruir()
	_sincronizar_interfaz()
	if panel_juego:
		panel_juego.refrescar()


func colocar_bloque(centro: Vector3) -> bool:
	var bloque := {"pos": _a_lista(centro), "tam": _a_lista(tamano_bloque), "color": "#" + color_bloque.to_html(false)}
	if giro != 0.0:
		bloque["giro"] = giro
	return _enviar({"op": "agregar", "lista": "bloques", "elemento": bloque})


func colocar_enemigo(tipo: String, posicion: Vector3) -> bool:
	if not datos["tipos_enemigo"].has(tipo) and not CATALOGO_ENEMIGOS.has(tipo):
		poner_estado("No existe el tipo de enemigo '%s'." % tipo)
		return false
	return _enviar({"op": "agregar", "lista": "enemigos", "elemento": {"tipo": tipo, "pos": _a_lista(posicion)}})


func colocar_portal(posicion: Vector3, destino: String, nombre: String) -> bool:
	destino = destino.strip_edges().to_lower()
	if destino == "":
		poner_estado("Escribe el mundo de destino del portal (por ejemplo: inicio).")
		return false
	return _enviar({"op": "agregar", "lista": "portales",
		"elemento": {"pos": _a_lista(posicion), "destino": destino, "nombre": nombre}})


func poner_aparicion(posicion: Vector3) -> bool:
	return _enviar({"op": "aparicion", "centro": _a_lista(posicion + Vector3(0.0, 1.0, 0.0))})


## clave: "arriba", "horizonte" o "suelo".
func poner_cielo(clave: String, color: Color) -> bool:
	return _enviar({"op": "cielo", "clave": clave, "color": "#" + color.to_html(false)})


func poner_nombre(texto: String) -> bool:
	return _enviar({"op": "nombre", "texto": texto})


## Cambia una sección entera del juego (NPC, misiones, objetos, enemigos, reglas,
## eventos, zonas, variables): se revisa como todo lo demás. `valor` null la quita.
func poner_seccion(clave: String, valor: Variant) -> bool:
	ultimo_error = ""
	return _enviar({"op": "seccion", "clave": clave, "valor": valor})


## Coloca un NPC nuevo (se edita en el panel «Juego del mundo»).
func colocar_npc(posicion: Vector3) -> bool:
	var npcs: Array = datos.get("npcs", []).duplicate(true)
	var n := npcs.size() + 1
	var ids := npcs.map(func(x: Variant) -> String: return str(x.get("id", "")) if x is Dictionary else "")
	while ids.has("npc_%d" % n):
		n += 1
	npcs.append({"id": "npc_%d" % n, "nombre": "Aldeano %d" % n, "pos": _a_lista(posicion), "color": "#c9a0dc",
		"dialogo": ["¡Hola, viajero!"]})
	return poner_seccion("npcs", npcs)


## Borra el enemigo, portal o NPC más cercano al punto; si no hay, el bloque señalado.
## Devuelve qué se borró ("enemigo", "portal", "npc", "bloque") o "".
## (En una sesión como invitado, qué se pidió borrar: el anfitrión decide.)
func borrar_en(punto: Vector3, objeto: Object) -> String:
	for lista_nombre in ["enemigos", "portales"]:
		var lista: Array = datos[lista_nombre]
		for i in range(lista.size() - 1, -1, -1):
			var p := Mundo.vector(lista[i]["pos"])
			if Vector2(p.x - punto.x, p.z - punto.z).length() <= 1.5 and absf(p.y - punto.y) < 3.0:
				if _enviar({"op": "borrar", "lista": lista_nombre, "id": str(lista[i]["_id"])}):
					return "enemigo" if lista_nombre == "enemigos" else "portal"
				return ""
	var npcs: Array = datos.get("npcs", [])
	for i in range(npcs.size() - 1, -1, -1):
		var p := Mundo.vector(npcs[i].get("pos")) if npcs[i] is Dictionary else Vector3.INF
		if Vector2(p.x - punto.x, p.z - punto.z).length() <= 1.5 and absf(p.y - punto.y) < 3.0:
			var resto := npcs.duplicate(true)
			resto.remove_at(i)
			return "npc" if poner_seccion("npcs", resto if not resto.is_empty() else null) else ""
	if objeto and objeto.has_meta("id_bloque"):
		var id := str(objeto.get_meta("id_bloque"))
		if Operaciones.buscar(datos["bloques"], id) >= 0 and _enviar({"op": "borrar", "lista": "bloques", "id": id}):
			return "bloque"
	return ""


## Deshace tu último cambio (en una sesión, solo los tuyos, no los de los demás).
func deshacer() -> bool:
	if colab.activa:
		return colab.deshacer()
	var resultado := motor.deshacer(AUTOR_LOCAL)
	if resultado.has("error"):
		return false
	al_aplicar_operacion(resultado["op"], AUTOR_LOCAL)
	return true


## Manda una operación: a solas se aplica aquí; en una sesión la decide el anfitrión.
func _enviar(op: Dictionary) -> bool:
	if colab.activa:
		return colab.enviar(op)
	if colab.es_anfitrion or colab._conectando:
		poner_estado("Esperando a la sesión de edición...")
		return false
	var resultado := motor.procesar(op, AUTOR_LOCAL)
	if resultado.has("error"):
		al_rechazar(resultado["error"])
		return false
	al_aplicar_operacion(resultado["op"], AUTOR_LOCAL)
	return true


## Guarda el mundo. Devuelve "" si salió bien, o el motivo del error.
## en_proyecto: true → res://mundos (se sube a git); false → carpeta del usuario.
## En una sesión solo guarda el anfitrión (así hay un único archivo, el suyo).
func guardar(en_proyecto: bool) -> String:
	if colab.activa and not colab.es_anfitrion:
		return "En una sesión de edición solo guarda el anfitrión."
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
	var texto := Operaciones.texto_seed(datos)
	archivo.store_string(texto)
	archivo.close()
	# Una copia vieja en la carpeta del usuario taparía la versión del proyecto.
	var copia_usuario := "%s/%s.seed" % [Mundo.CARPETA_USUARIO, id_mundo]
	if en_proyecto and FileAccess.file_exists(copia_usuario):
		DirAccess.remove_absolute(copia_usuario)
	print("[Editor] Guardado %s (huella %s)" % [ProjectSettings.globalize_path(ruta), texto.md5_text()])
	colab.avisar_guardado(id_mundo, texto.md5_text())
	return ""


# --- Lo que avisa la sesión de edición ----------------------------------------

## Una operación ya aplicada a `datos` (por esta PC o por el anfitrión).
func al_aplicar_operacion(op: Dictionary, autor: int) -> void:
	if autor == AUTOR_LOCAL and not colab.activa:
		_reconstruir()
	else:
		_reconstruir_pendiente = true  # varios cambios en un mismo cuadro: una sola reconstrucción
	if op["op"] in ["cielo", "nombre", "seccion"] or op.has("definicion") or op.has("quitar_tipo"):
		_sincronizar_interfaz()
	if panel_juego and op["op"] in ["seccion", "agregar", "borrar"]:
		panel_juego.refrescar()


func al_rechazar(motivo: String) -> void:
	ultimo_error = motivo
	poner_estado("Cambio rechazado: " + motivo)


## Invitado: llegó el mundo completo del anfitrión (con sus "_id").
func recibir_mundo(d: Dictionary, id: String) -> void:
	datos = d
	id_mundo = id
	motor.datos = datos
	_reconstruir()
	_sincronizar_interfaz()
	if panel_juego:
		panel_juego.refrescar()


## Se abrió, cerró o perdió una sesión de edición.
func al_cambiar_sesion() -> void:
	if not colab.activa and not colab.es_anfitrion and not colab._conectando:
		motor.reiniciar(datos)  # sin sesión, la copia local se vuelve editable y propia
	_actualizar_botones_sesion()


func al_cambiar_creadores() -> void:
	_actualizar_botones_sesion()


## Dónde está el cursor (para mostrarlo a los demás creadores), o null.
func posicion_cursor() -> Variant:
	return _cursor_pos if _cursor_valido else null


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
	if _reconstruir_pendiente:
		_reconstruir_pendiente = false
		_reconstruir()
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
			poner_estado("Deshecho." if deshacer() else "No hay nada que deshacer.")
		elif event.ctrl_pressed and event.physical_keycode == KEY_S:
			_on_guardar()
		elif event.physical_keycode >= KEY_1 and event.physical_keycode <= KEY_6:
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
				poner_estado("Enemigo '%s' colocado." % tipo_enemigo)
		Herramienta.PORTAL:
			if colocar_portal(_cursor_pos.snapped(rejilla), destino_portal, nombre_portal):
				poner_estado("Portal hacia '%s' colocado." % destino_portal)
		Herramienta.APARICION:
			if poner_aparicion(_cursor_pos.snapped(rejilla)):
				poner_estado("Punto de aparición movido.")
		Herramienta.NPC:
			if colocar_npc(_cursor_pos.snapped(rejilla)):
				poner_estado("NPC colocado: ponle nombre, diálogo y misiones en «Juego del mundo».")
				if panel_juego:
					panel_juego.popup_centered()
		Herramienta.BORRAR:
			var borrado := borrar_en(_cursor_pos, _cursor_objeto)
			poner_estado("Borrado: %s." % borrado if borrado != "" else "No hay nada que borrar ahí.")


## Centro del bloque para que quede apoyado sobre la cara señalada.
func _posicion_bloque() -> Vector3:
	var n := _cursor_normal.round()
	var mitad := absf(n.x) * tamano_bloque.x * 0.5 + absf(n.y) * tamano_bloque.y * 0.5 + absf(n.z) * tamano_bloque.z * 0.5
	return (_cursor_pos + n * mitad).snapped(Vector3.ONE * PASO_REJILLA)


func _actualizar_cursor() -> void:
	if _camara == null or not is_inside_tree():
		return
	if cursor_fijo is Vector3:
		_cursor_valido = true
		_cursor_pos = cursor_fijo
		_cursor_normal = Vector3.UP
		_cursor_objeto = null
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
		if colab.activa:
			_reloj_nombre.start()  # en una sesión, se envía al dejar de escribir
		else:
			datos["nombre"] = t
		_actualizar_titulo())
	caja.add_child(_campo_nombre)

	_titulo(caja, "Herramienta")
	var rejilla := GridContainer.new()
	rejilla.columns = 2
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

	_titulo(caja, "El juego de este mundo")
	var boton_juego := Button.new()
	boton_juego.text = "NPC, misiones, objetos, enemigos, reglas y eventos…"
	boton_juego.tooltip_text = "Todo lo que hace de tu mundo un juego, con el ratón (sin escribir el .seed)."
	boton_juego.focus_mode = Control.FOCUS_NONE
	boton_juego.pressed.connect(func() -> void:
		panel_juego.refrescar()
		panel_juego.popup_centered())
	caja.add_child(boton_juego)

	_titulo(caja, "Cielo (arriba, horizonte, suelo)")
	var fila_cielo := HBoxContainer.new()
	caja.add_child(fila_cielo)
	for clave in ["arriba", "horizonte", "suelo"]:
		var boton := ColorPickerButton.new()
		boton.edit_alpha = false
		boton.custom_minimum_size = Vector2(60, 28)
		boton.color_changed.connect(func(c: Color) -> void:
			if not colab.activa:
				datos["cielo"][clave] = "#" + c.to_html(false)
				_reconstruir())
		# En una sesión se envía un solo cambio, al cerrar el selector de color.
		boton.popup_closed.connect(func() -> void:
			if colab.activa:
				poner_cielo(clave, boton.color))
		fila_cielo.add_child(boton)
		_botones_cielo.append(boton)

	_titulo(caja, "Archivo")
	_check_proyecto = CheckBox.new()
	_check_proyecto.text = "Guardar en el proyecto (res://mundos)"
	_check_proyecto.button_pressed = OS.has_feature("editor")
	_check_proyecto.tooltip_text = "Marcado: se guarda junto al código y se sube a git.\nDesmarcado: se guarda en la carpeta del usuario."
	caja.add_child(_check_proyecto)
	# Plantilla para «Nuevo» (kit del creador: acción, magia, exploración...).
	var fila_plantilla := HBoxContainer.new()
	caja.add_child(fila_plantilla)
	var etiqueta_plantilla := Label.new()
	etiqueta_plantilla.text = "Plantilla de «Nuevo»:"
	fila_plantilla.add_child(etiqueta_plantilla)
	_selector_plantilla = OptionButton.new()
	_selector_plantilla.add_item("(vacío)")
	for p in Kit.plantillas():
		_selector_plantilla.add_item(p)
	_selector_plantilla.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fila_plantilla.add_child(_selector_plantilla)
	var botones := HBoxContainer.new()
	caja.add_child(botones)
	for par in [["Nuevo", _on_nuevo], ["Guardar", _on_guardar], ["Probar", _on_probar], ["Salir", _on_salir]]:
		var boton := Button.new()
		boton.text = par[0]
		boton.focus_mode = Control.FOCUS_NONE
		boton.pressed.connect(par[1])
		botones.add_child(boton)
		_botones_archivo[par[0]] = boton

	_crear_interfaz_sesion(caja, capa)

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
	if not _campo_nombre.has_focus():  # no pisar lo que estás escribiendo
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


func poner_estado(texto: String) -> void:
	print("[Editor] " + texto)
	if _estado:
		_estado.text = texto


# --- Botones -----------------------------------------------------------------

func _on_nuevo() -> void:
	var plantilla := ""
	if _selector_plantilla and _selector_plantilla.selected > 0:
		plantilla = _selector_plantilla.get_item_text(_selector_plantilla.selected)
	nuevo_mundo("mi_mundo", plantilla)


func _on_guardar() -> bool:
	var error := guardar(_check_proyecto.button_pressed)
	if error != "":
		poner_estado(error)
		return false
	poner_estado("Guardado como '%s'." % id_mundo)
	return true


## Guarda y abre el mundo en modo anfitrión para jugarlo. F5 vuelve aquí.
func _on_probar() -> void:
	if colab.activa:
		poner_estado("Sal de la sesión de edición para probar el mundo.")
		return
	if not _on_guardar():
		return
	var red := get_node_or_null("/root/Red")
	red.editar_mundo = id_mundo
	red.mundo_en_prueba = id_mundo
	get_tree().change_scene_to_file("res://main.tscn")


func _on_salir() -> void:
	colab.cerrar()
	var red := get_node_or_null("/root/Red")
	if red:
		red.editar_mundo = ""
	get_tree().change_scene_to_file("res://main.tscn")



# --- Sesión de edición en red ------------------------------------------------

func _crear_interfaz_sesion(caja: VBoxContainer, capa: CanvasLayer) -> void:
	_titulo(caja, "Editar en red (con otros)")
	var fila := HBoxContainer.new()
	caja.add_child(fila)
	fila.add_child(_texto("Tu nombre:"))
	_campo_creador = LineEdit.new()
	_campo_creador.text = _nombre_creador()
	_campo_creador.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fila.add_child(_campo_creador)
	fila = HBoxContainer.new()
	caja.add_child(fila)
	_campo_ip = LineEdit.new()
	_campo_ip.placeholder_text = "IP del anfitrión (127.0.0.1)"
	_campo_ip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fila.add_child(_campo_ip)
	_spin_puerto = SpinBox.new()
	_spin_puerto.min_value = 1024
	_spin_puerto.max_value = 65535
	_spin_puerto.value = RedScript.PUERTO_POR_DEFECTO
	_spin_puerto.tooltip_text = "Puerto de la sesión de edición"
	fila.add_child(_spin_puerto)
	_campo_clave = LineEdit.new()
	_campo_clave.placeholder_text = "Clave de la sesión (opcional)"
	_campo_clave.secret = true
	caja.add_child(_campo_clave)
	fila = HBoxContainer.new()
	caja.add_child(fila)
	_boton_abrir_sesion = Button.new()
	_boton_abrir_sesion.text = "Abrir sesión"
	_boton_abrir_sesion.tooltip_text = "Eres el anfitrión: otros se unen a editar este mundo y tú lo guardas."
	_boton_abrir_sesion.pressed.connect(func() -> void:
		var error: String = colab.abrir(int(_spin_puerto.value), _campo_creador.text.strip_edges(), _campo_clave.text)
		if error != "":
			poner_estado(error))
	fila.add_child(_boton_abrir_sesion)
	_boton_unirse = Button.new()
	_boton_unirse.text = "Unirse"
	_boton_unirse.tooltip_text = "Edita el mundo del anfitrión (reemplaza lo que tienes abierto)."
	_boton_unirse.pressed.connect(func() -> void:
		var error: String = colab.unirse(_campo_ip.text, int(_spin_puerto.value), _campo_creador.text.strip_edges(), _campo_clave.text)
		poner_estado(error if error != "" else "Uniéndote a la sesión..."))
	fila.add_child(_boton_unirse)
	_boton_salir_sesion = Button.new()
	_boton_salir_sesion.text = "Salir de la sesión"
	_boton_salir_sesion.pressed.connect(func() -> void: colab.cerrar("Saliste de la sesión de edición."))
	fila.add_child(_boton_salir_sesion)
	for boton in [_boton_abrir_sesion, _boton_unirse, _boton_salir_sesion]:
		boton.focus_mode = Control.FOCUS_NONE
	# Quién edita: recuadro fijo arriba a la derecha (visible solo en una sesión).
	_panel_creadores = PanelContainer.new()
	_panel_creadores.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_panel_creadores.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_panel_creadores.position += Vector2(-12, 12)
	capa.add_child(_panel_creadores)
	_lista_creadores = RichTextLabel.new()
	_lista_creadores.bbcode_enabled = true
	_lista_creadores.fit_content = true
	_lista_creadores.scroll_active = false
	_lista_creadores.autowrap_mode = TextServer.AUTOWRAP_OFF
	_lista_creadores.custom_minimum_size.x = 230
	_panel_creadores.add_child(_lista_creadores)
	_actualizar_botones_sesion()


## Activa o desactiva botones según el papel en la sesión.
func _actualizar_botones_sesion() -> void:
	if _boton_abrir_sesion == null:
		return
	var en_sesion: bool = colab.activa or colab.es_anfitrion or colab._conectando
	var invitado: bool = en_sesion and not colab.es_anfitrion
	_boton_abrir_sesion.disabled = en_sesion
	_boton_unirse.disabled = en_sesion
	_boton_salir_sesion.disabled = not en_sesion
	for campo in [_campo_creador, _campo_ip, _campo_clave]:
		campo.editable = not en_sesion
	_spin_puerto.editable = not en_sesion
	_campo_id.editable = not invitado
	_check_proyecto.disabled = invitado
	_botones_archivo["Nuevo"].disabled = en_sesion
	_botones_archivo["Probar"].disabled = en_sesion
	_botones_archivo["Guardar"].disabled = invitado
	_botones_archivo["Guardar"].tooltip_text = "En una sesión solo guarda el anfitrión." if invitado else ""
	_panel_creadores.visible = en_sesion
	if colab.activa:
		_lista_creadores.text = "[color=#9fd4ff]Editando en red (%d)[/color]\n%s" % [
			colab.creadores.size(), colab.texto_creadores()]
	else:
		_lista_creadores.text = "Conectando..."


func _enviar_nombre() -> void:
	var texto := _campo_nombre.text
	if colab.activa and texto != str(datos.get("nombre", "")):
		poner_nombre(texto)


func _nombre_creador() -> String:
	var red := get_node_or_null("/root/Red")
	return str(red.nombre_jugador) if red else "Creador"
