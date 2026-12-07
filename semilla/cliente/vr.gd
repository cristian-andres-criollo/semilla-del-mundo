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
## En la mano izquierda llevas tus datos (nivel, vida, ataque, defensa).
##
## Solo cambia la cámara y los controles del jugador LOCAL: el servidor no
## sabe si juegas con visor. Los demás te ven con tu avatar o tu personaje de siempre.

const GIRO_GRADOS := 30.0
const ZONA_MUERTA := 0.15

signal atacar
signal hablar
signal beber

var _origen: XROrigin3D
var _camara: XRCamera3D
var _izquierda: XRController3D
var _derecha: XRController3D
var _datos: Label3D
var _giro_listo := true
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
			atacar.emit()
		elif boton == "by_button":
			hablar.emit()
		elif boton == "ax_button":
			_saltar = true)
	_derecha.button_released.connect(func(boton: String) -> void:
		if boton == "ax_button":
			_saltar = false)
	_izquierda.button_pressed.connect(func(boton: String) -> void:
		if boton == "trigger_click":
			beber.emit())
	_datos = Label3D.new()
	_datos.pixel_size = 0.0008
	_datos.font_size = 48
	_datos.outline_size = 8
	_datos.position = Vector3(0.0, 0.08, -0.05)
	_datos.rotation_degrees = Vector3(-50.0, 0.0, 0.0)
	_izquierda.add_child(_datos)
	print("[VR] Modo realidad virtual activo.")


func _crear_mano(rastreador: String, color: Color) -> XRController3D:
	var mano := XRController3D.new()
	mano.tracker = rastreador
	_origen.add_child(mano)
	var esfera := MeshInstance3D.new()
	var malla := SphereMesh.new()
	malla.radius = 0.04
	malla.height = 0.08
	esfera.mesh = malla
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	esfera.material_override = material
	mano.add_child(esfera)
	return mano


## Dirección de caminar en el mundo (x, z), relativa a hacia dónde mira la cabeza.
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


func mostrar_datos(texto: String) -> void:
	_datos.text = texto


func _process(_delta: float) -> void:
	# Diagnóstico (una vez): confirma que el visor ya envía la posición de la cabeza.
	if not _cabeza_avisada and _camara.position.y > 0.1:
		_cabeza_avisada = true
		print("[VR] Cabeza a %.2f m del suelo; mandos: %s / %s." % [_camara.position.y,
			"sí" if _izquierda.get_has_tracking_data() else "no", "sí" if _derecha.get_has_tracking_data() else "no"])
	# Giro por pasos (marea menos que girar suave).
	var x := _derecha.get_vector2("primary").x
	if absf(x) > 0.7 and _giro_listo:
		_giro_listo = false
		_origen.rotate_y(deg_to_rad(-GIRO_GRADOS * signf(x)))
	elif absf(x) < 0.3:
		_giro_listo = true
