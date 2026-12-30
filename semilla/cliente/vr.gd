extends Node3D
## Realidad virtual con OpenXR (Fase D): juega con un visor (Quest con Link
## o Air Link, Index, Vive, Windows MR... cualquier visor con OpenXR en PC).
##
##   godot --path . --xr-mode on -- --join=IP --nombre=TuNombre --contrasena=TuClave
##
## "--xr-mode on" es una opción de Godot (va ANTES de "--"): activa OpenXR al
## arrancar. Si no hay visor, Godot avisa y el juego sigue en la pantalla.
##
## Controles (mandos con el esquema estándar de OpenXR):
##   stick izquierdo   caminar (hacia donde miras)
##   stick derecho     girar de 30 en 30 grados
##   gatillo derecho   atacar
##   botón A           saltar
##   botón B           hablar con el NPC cercano
##   gatillo izquierdo beber una poción
##   botón X           cambiar la pestaña del menú de la muñeca
##   agarre (grip)     cierra la mano (las manos tienen dedos: cliente/vr_mano.gd)
## En la mano izquierda llevas un menú (cliente/vr_menu.gd) con tus datos, el chat,
## el inventario, frases rápidas y un teclado. En Inventario y Frases, el stick derecho
## arriba/abajo elige y el gatillo derecho usa el objeto o dice la frase; en el
## Teclado el stick se mueve por las teclas y el gatillo las pulsa. También se puede
## apuntar al menú con el mando derecho (sale un rayo): lo apuntado queda elegido.
## Lo que dicen los NPC (y «Hablar con…») flota delante de ti.
##
## Solo cambia la cámara y los controles del jugador LOCAL: el servidor no
## sabe si juegas con visor. Los demás te ven con tu avatar o tu personaje de siempre.

const Menu = preload("res://cliente/vr_menu.gd")
const Mano = preload("res://cliente/vr_mano.gd")

const GIRO_GRADOS := 30.0
const ZONA_MUERTA := 0.15
const DISTANCIA_DIALOGO := 1.4

signal atacar
signal hablar
signal beber
signal usar(id: String)
signal decir(frase: String)

var _origen: XROrigin3D
var _camara: XRCamera3D
var _izquierda: XRController3D
var _derecha: XRController3D
var _datos: Label3D
var _dialogo: Label3D
var menu := Menu.new()
var _texto_datos := ""
var _filas: Array = []
var _rayo: MeshInstance3D      # el rayo del mando derecho al apuntar al menú
const ALCANCE_RAYO := 1.2      # m: más lejos no se apunta al menú
var _giro_listo := true
var _eleccion_lista := true
var _saltar := false
var _cabeza_avisada := false


## true si OpenXR arrancó (con "--xr-mode on" y un visor conectado).
static func disponible() -> bool:
	var interfaz := XRServer.find_interface("OpenXR")
	return interfaz != null and interfaz.is_initialized()


## Pone la ventana en modo visor. Se llama una vez al arrancar.
static func activar(ventana: Viewport) -> bool:
	if not disponible():
		return false
	ventana.use_xr = true
	# El visor marca su propio ritmo (72-120 Hz): sin sincronía vertical de la pantalla.
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	return true


func _ready() -> void:
	name = "RealidadVirtual"
	_origen = XROrigin3D.new()
	add_child(_origen)
	_camara = XRCamera3D.new()
	_camara.near = 0.05
	_origen.add_child(_camara)
	_camara.make_current()
	_izquierda = _crear_mano("left_hand", Color(0.3, 0.6, 1.0))
	_derecha = _crear_mano("right_hand", Color(1.0, 0.5, 0.3))
	_derecha.button_pressed.connect(func(boton: String) -> void:
		if boton == "trigger_click":
			_gatillo_derecho()
		elif boton == "by_button":
			hablar.emit()
		elif boton == "ax_button":
			_saltar = true)
	_derecha.button_released.connect(func(boton: String) -> void:
		if boton == "ax_button":
			_saltar = false)
	_izquierda.button_pressed.connect(func(boton: String) -> void:
		if boton == "trigger_click":
			beber.emit()
		elif boton == "ax_button":
			menu.cambiar_pestana()
			_redibujar())
	_datos = Label3D.new()
	_datos.pixel_size = 0.0008
	_datos.font_size = 48
	_datos.outline_size = 8
	_datos.position = Vector3(0.0, 0.08, -0.05)
	_datos.rotation_degrees = Vector3(-50.0, 0.0, 0.0)
	_datos.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT   # listas y teclado se leen mejor así
	_izquierda.add_child(_datos)
	_rayo = MeshInstance3D.new()
	var cilindro := CylinderMesh.new()
	cilindro.top_radius = 0.002
	cilindro.bottom_radius = 0.002
	cilindro.height = 1.0
	_rayo.mesh = cilindro
	var luz := StandardMaterial3D.new()
	luz.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	luz.albedo_color = Color(0.6, 0.9, 1.0)
	_rayo.material_override = luz
	_rayo.visible = false
	_derecha.add_child(_rayo)
	_dialogo = Label3D.new()
	_dialogo.pixel_size = 0.0012
	_dialogo.font_size = 40
	_dialogo.outline_size = 10
	_dialogo.width = 900.0
	_dialogo.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_dialogo.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_dialogo.no_depth_test = true   # siempre legible, aunque haya una pared delante
	_dialogo.visible = false
	_origen.add_child(_dialogo)
	print("[VR] Modo realidad virtual activo.")


func _crear_mano(rastreador: String, color: Color) -> XRController3D:
	var mano := XRController3D.new()
	mano.tracker = rastreador
	_origen.add_child(mano)
	var forma := Mano.new()
	forma.izquierda = rastreador == "left_hand"
	forma.color = color
	mano.add_child(forma)
	return mano


## La mano dibujada de un mando (cliente/vr_mano.gd).
func mano(izquierda: bool) -> Node3D:
	return (_izquierda if izquierda else _derecha).get_node_or_null("Mano")


## Dirección de caminar en el mundo (x, z), relativa a hacia dónde mira la cabeza.
## Vibra los dos mandos (capa de sentidos, S30): fuerza de 0 a 1, duración en segundos.
func vibrar(fuerza: float, duracion: float) -> void:
	for mano in [_izquierda, _derecha]:
		if mano:
			mano.trigger_haptic_pulse("haptic", 0.0, clampf(fuerza, 0.0, 1.0), duracion, 0.0)


func direccion() -> Vector2:
	var stick := _izquierda.get_vector2("primary")
	if stick.length() < ZONA_MUERTA:
		return Vector2.ZERO
	var base := _camara.global_basis
	var adelante := Vector3(-base.z.x, 0.0, -base.z.z).normalized()
	var derecha := Vector3(base.x.x, 0.0, base.x.z).normalized()
	var en_mundo := derecha * stick.x + adelante * stick.y
	return Vector2(en_mundo.x, en_mundo.z).limit_length(1.0)


func saltando() -> bool:
	return _saltar


## Hacia dónde mira la cabeza (radianes, eje Y), para orientar al personaje.
func mirada() -> float:
	var z := _camara.global_basis.z
	return atan2(z.x, z.z)


## Lo que lleva la muñeca: el texto de la pestaña Datos y las filas del inventario
## ([{"id", "texto", "accion"}], como las arma el jugador).
func mostrar_datos(texto: String, filas: Array = []) -> void:
	if texto == _texto_datos and filas == _filas:
		return
	_texto_datos = texto
	_filas = filas
	_redibujar()


## Lo que dice el NPC (o la pista «Hablar con…»), flotando delante. "" lo oculta.
func mostrar_dialogo(texto: String) -> void:
	if texto == _dialogo.text and _dialogo.visible == (texto != ""):
		return
	if texto != "" and not _dialogo.visible:
		# Aparece delante de la cabeza, a la altura de los ojos, y se queda ahí.
		var base := _camara.transform.basis
		var adelante := Vector3(-base.z.x, 0.0, -base.z.z).normalized()
		_dialogo.position = _camara.position + adelante * DISTANCIA_DIALOGO + Vector3(0.0, -0.15, 0.0)
	_dialogo.text = texto
	_dialogo.visible = texto != ""


## Un mensaje nuevo del chat (se ve en la pestaña Chat).
func agregar_chat(canal: String, autor: String, texto: String) -> void:
	menu.agregar_chat(canal, autor, texto)
	if menu.nombre_pestana() == "Chat":
		_redibujar()


func _redibujar() -> void:
	_datos.text = menu.texto(_texto_datos, _filas)


func _gatillo_derecho() -> void:
	if not menu.usa_gatillo():
		atacar.emit()
		return
	var accion := menu.confirmar(_filas)
	if accion.has("usar"):
		usar.emit(accion["usar"])
	elif accion.has("decir"):
		decir.emit(accion["decir"])
	_redibujar()   # el teclado cambia con cada tecla


func _process(_delta: float) -> void:
	# Diagnóstico (una vez): confirma que el visor ya envía la posición de la cabeza.
	if not _cabeza_avisada and _camara.position.y > 0.1:
		_cabeza_avisada = true
		print("[VR] Cabeza a %.2f m del suelo; mandos: %s / %s." % [_camara.position.y,
			"sí" if _izquierda.get_has_tracking_data() else "no", "sí" if _derecha.get_has_tracking_data() else "no"])
	# Las manos se cierran con el agarre (grip) de cada mando.
	for izq in [true, false]:
		var m := mano(izq)
		if m:
			m.cerrar((_izquierda if izq else _derecha).get_float("grip"))
	var stick := _derecha.get_vector2("primary")
	_mover_con_stick(stick.x, stick.y)
	_apuntar_con_el_mando()


## Rayo desde el mando derecho: si toca el menú de la muñeca (en Inventario, Frases o
## Teclado), elige la fila o la tecla a la que apunta; el gatillo la confirma.
func _apuntar_con_el_mando() -> void:
	_rayo.visible = false
	if not menu.usa_gatillo() or not _derecha.get_has_tracking_data():
		return
	var desde := _derecha.global_position
	var hacia := -_derecha.global_basis.z.normalized()
	var golpe := tocar_panel(desde, hacia)
	if golpe.is_empty():
		return
	_rayo.visible = true
	_rayo.scale = Vector3(1.0, golpe["distancia"], 1.0)
	_rayo.position = Vector3(0.0, 0.0, -golpe["distancia"] / 2.0)
	_rayo.rotation_degrees = Vector3(90.0, 0.0, 0.0)
	var donde: Vector2i = golpe["donde"]
	if menu.apuntar(donde.x, donde.y, _filas.size()):
		_redibujar()


## Dónde toca un rayo (en coordenadas del mundo) el panel de la muñeca:
## {distancia, donde: Vector2i(línea, columna)} o {} si no lo toca.
func tocar_panel(desde: Vector3, hacia: Vector3) -> Dictionary:
	var plano := Plane(_datos.global_basis.z.normalized(), _datos.global_position)
	var punto: Variant = plano.intersects_ray(desde, hacia)
	if punto == null or desde.distance_to(punto) > ALCANCE_RAYO:
		return {}
	var local: Vector3 = _datos.global_transform.affine_inverse() * (punto as Vector3)
	var donde := que_hay_en(Vector2(local.x, local.y))
	if donde.x < 0:
		return {}
	return {"distancia": desde.distance_to(punto), "donde": donde}


## Medidas del texto del panel (como lo dibuja Label3D): alto de línea y ancho del bloque.
func _medidas() -> Dictionary:
	var fuente: Font = _datos.font if _datos.font else ThemeDB.fallback_font
	var lineas := _datos.text.split("\n")
	var ancho := 0.0
	for l in lineas:
		ancho = maxf(ancho, fuente.get_string_size(l, HORIZONTAL_ALIGNMENT_LEFT, -1, _datos.font_size).x)
	var alto := fuente.get_height(_datos.font_size) + _datos.line_spacing
	return {"fuente": fuente, "lineas": lineas, "ancho": ancho * _datos.pixel_size, "alto": alto * _datos.pixel_size}


## Línea y columna (tecla) en un punto del panel (coordenadas locales): Vector2i(-1, -1) fuera.
func que_hay_en(p: Vector2) -> Vector2i:
	var m := _medidas()
	var lineas: PackedStringArray = m["lineas"]
	var arriba: float = lineas.size() * float(m["alto"]) / 2.0
	var linea := floori((arriba - p.y) / float(m["alto"]))
	var izquierda := _borde_izquierdo(float(m["ancho"]))
	if linea < 0 or linea >= lineas.size() or p.x < izquierda or p.x > izquierda + float(m["ancho"]):
		return Vector2i(-1, -1)
	var columna := -1
	var y := linea - 2
	if menu.nombre_pestana() == "Teclado" and y >= 0 and y < Menu.TECLAS.size():
		var x := izquierda
		var segmentos := menu.segmentos_fila(y)
		for i in segmentos.size():
			x += (m["fuente"] as Font).get_string_size(segmentos[i], HORIZONTAL_ALIGNMENT_LEFT, -1, _datos.font_size).x * _datos.pixel_size
			if p.x <= x:
				columna = i
				break
	return Vector2i(linea, columna)


## Dónde empieza el texto: Label3D pone el borde izquierdo del texto alineado a la izquierda
## en su origen (centrado, la mitad a cada lado).
func _borde_izquierdo(ancho: float) -> float:
	match _datos.horizontal_alignment:
		HORIZONTAL_ALIGNMENT_LEFT:
			return 0.0
		HORIZONTAL_ALIGNMENT_RIGHT:
			return -ancho
	return -ancho / 2.0


## El centro de una línea (y de una tecla, si columna >= 0) en coordenadas locales del panel.
func posicion_de(linea: int, columna := -1) -> Vector2:
	var m := _medidas()
	var lineas: PackedStringArray = m["lineas"]
	var y: float = lineas.size() * float(m["alto"]) / 2.0 - (linea + 0.5) * float(m["alto"])
	var izquierda := _borde_izquierdo(float(m["ancho"]))
	if columna < 0 or menu.nombre_pestana() != "Teclado":
		return Vector2(izquierda + 0.01, y)
	var x := izquierda
	var segmentos := menu.segmentos_fila(linea - 2)
	for i in columna:
		x += (m["fuente"] as Font).get_string_size(segmentos[i], HORIZONTAL_ALIGNMENT_LEFT, -1, _datos.font_size).x * _datos.pixel_size
	var ancho_tecla := (m["fuente"] as Font).get_string_size(segmentos[columna], HORIZONTAL_ALIGNMENT_LEFT, -1, _datos.font_size).x * _datos.pixel_size
	return Vector2(x + ancho_tecla / 2.0, y)


## El stick derecho: gira por pasos (marea menos que girar suave) o, con el menú
## abierto en Inventario, Frases o Teclado, elige.
func _mover_con_stick(x: float, y: float) -> void:
	if absf(x) > 0.7 and _giro_listo:
		_giro_listo = false
		if menu.usa_stick_lateral():
			menu.mover_tecla(int(signf(x)), 0)
			_redibujar()
		else:
			_origen.rotate_y(deg_to_rad(-GIRO_GRADOS * signf(x)))
	elif absf(x) < 0.3:
		_giro_listo = true
	if menu.usa_gatillo() and absf(y) > 0.7 and _eleccion_lista:
		_eleccion_lista = false
		var paso := -1 if y > 0.0 else 1
		if menu.nombre_pestana() == "Teclado":
			menu.mover_tecla(0, paso)
		else:
			menu.mover(paso, _filas.size() if menu.nombre_pestana() == "Inventario" else Menu.FRASES.size())
		_redibujar()
	elif absf(y) < 0.3:
		_eleccion_lista = true
