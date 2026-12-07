extends SubViewportContainer
## Fondo del menú de inicio: un mundo de verdad visto desde una cámara que gira despacio,
## con algunos personajes paseando. Corre en su propio mundo 3D (no toca el juego) y
## no se crea sin pantalla (servidores y pruebas).

const Mundo = preload("res://core/mundo.gd")
const Muneco = preload("res://core/muneco.gd")

const RADIO := 19.0
const ALTURA := 7.5
const VUELTA_SEGUNDOS := 150.0

var _vista: SubViewport
var _camara: Camera3D
var _centro := Vector3.ZERO
var _angulo := 0.6
var _paseantes := []   # [muñeco, centro, radio, velocidad angular, ángulo]


static func crear(nombre_mundo := "inicio") -> Control:
	if DisplayServer.get_name() == "headless":
		return null
	# Si el programa arranca directo en un mundo, el editor, en realidad virtual o como bot de
	# prueba, el menú no se ve: dibujar otro mundo detrás solo gastaría la tarjeta gráfica.
	var args := OS.get_cmdline_args() + OS.get_cmdline_user_args()
	for a in args:
		for directo in ["--join", "--host", "--server", "--editor", "--bot", "--publicar", "--xr-mode"]:
			if a.begins_with(directo):
				return null
	var datos: Dictionary = Mundo.cargar(nombre_mundo)
	if datos.is_empty() or Mundo.validar(datos) != "":
		return null
	var fondo: SubViewportContainer = load("res://cliente/fondo_menu.gd").new()
	fondo._armar(datos)
	return fondo


func _armar(datos: Dictionary) -> void:
	name = "FondoMenu"
	stretch = true
	stretch_shrink = 1
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_vista = SubViewport.new()
	_vista.own_world_3d = true
	_vista.msaa_3d = Viewport.MSAA_2X
	_vista.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA
	add_child(_vista)

	var mundo: Node3D = Mundo.new()
	mundo.name = "Mundo"
	_vista.add_child(mundo)
	mundo.construir(datos, false)
	mundo.remove_from_group("mundo_actual")  # el juego busca su mundo por este grupo
	_centro = mundo.punto_aparicion()
	_centro.y = 0.0

	# Unos paseantes en círculos alrededor del centro.
	var colores := [Color("#3d7bd9"), Color("#c94a4a"), Color("#e0a63a"), Color("#4aa86a")]
	for i in colores.size():
		var m := Muneco.crear(colores[i], "jugador", Color("#e0b48f").darkened(0.12 * (i % 3)),
			[Color("#3b2a20"), Color("#d9b26a"), Color("#1d1b1a"), Color("#7a3b20")][i])
		m.velocidad = 2.2
		_vista.add_child(m)
		_paseantes.append([m, _centro + Vector3(randf_range(-4, 4), 0, randf_range(-4, 4)),
			randf_range(3.0, 7.0), randf_range(0.18, 0.3) * (1.0 if i % 2 == 0 else -1.0), randf() * TAU])

	_camara = Camera3D.new()
	_camara.fov = 55.0
	_vista.add_child(_camara)
	_camara.current = true
	_mover(0.0)


func _process(delta: float) -> void:
	# Oculto (ya se está jugando o editando): no se dibuja ni se mueve.
	var se_ve := is_visible_in_tree()
	_vista.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE if se_ve else SubViewport.UPDATE_DISABLED
	if se_ve:
		_mover(delta)


func _mover(delta: float) -> void:
	_angulo += delta * TAU / VUELTA_SEGUNDOS
	var pos := _centro + Vector3(cos(_angulo) * RADIO, ALTURA + sin(_angulo * 0.7) * 1.2, sin(_angulo) * RADIO)
	_camara.look_at_from_position(pos, _centro + Vector3(0, 1.5, 0))
	for p in _paseantes:
		var m: Node3D = p[0]
		p[4] += p[3] * delta
		var antes := m.position
		m.position = p[1] + Vector3(cos(p[4]), 0.0, sin(p[4])) * float(p[2])
		var dir := m.position - antes
		if dir.length() > 0.0001:
			m.rotation.y = atan2(-dir.x, -dir.z)
		m.velocidad = dir.length() / maxf(delta, 0.0001) if delta > 0.0 else 2.0
