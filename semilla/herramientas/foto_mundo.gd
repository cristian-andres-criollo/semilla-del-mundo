extends SceneTree
## Saca una foto de un mundo sin red (para comparar el aspecto).
## godot --path . -s herramientas/foto_mundo.gd -- --mundo=inicio --salida=/ruta.png [--cam=x,y,z] [--mira=x,y,z]

const Mundo = preload("res://core/mundo.gd")
const Muneco = preload("res://core/muneco.gd")

var _cuadros := 0
var _tiempo := 0.0
var _atacante: Node3D
var _salida := "user://foto.png"


func _initialize() -> void:
	var nombre := "inicio"
	var cam := Vector3(14, 9, 18)
	var mira := Vector3(0, 1, 0)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--mundo="):
			nombre = a.substr(8)
		elif a.begins_with("--salida="):
			_salida = a.substr(9)
		elif a.begins_with("--cam="):
			var p := a.substr(6).split(",")
			cam = Vector3(float(p[0]), float(p[1]), float(p[2]))
		elif a.begins_with("--mira="):
			var p := a.substr(7).split(",")
			mira = Vector3(float(p[0]), float(p[1]), float(p[2]))
	var mundo: Node3D = Mundo.new()
	root.add_child(mundo)
	mundo.construir(Mundo.cargar(nombre))
	if "--personajes" in OS.get_cmdline_user_args():
		# Tres jugadores de muestra delante de la cámara: quieto, caminando y atacando.
		var colores := [Color("#3d7bd9"), Color("#c94a4a"), Color("#4aa86a")]
		for i in 3:
			var m := Muneco.crear(colores[i])
			m.position = Vector3(mira.x + (i - 1) * 1.6, 0.0, mira.z)
			m.rotation.y = atan2(cam.x - m.position.x, cam.z - m.position.z) + PI
			root.add_child(m)
			if i == 1:
				m.velocidad = 5.0
			if i == 2:
				_atacante = m
		var tipos: Dictionary = mundo.tipos_enemigo()
		var k := 0
		for t in tipos:
			var e: CharacterBody3D = load("res://core/enemigo.gd").new()
			e.configurar(t, tipos[t], Vector3(mira.x - 2.0 + k * 2.2, 0.0, mira.z - 2.5))
			root.add_child(e)
			k += 1
			if k == 3:
				break
	var camara := Camera3D.new()
	root.add_child(camara)
	camara.look_at_from_position(cam, mira)
	camara.current = true
	root.size = Vector2i(1280, 720)


func _process(delta: float) -> bool:
	_cuadros += 1
	_tiempo += delta
	if _atacante and _tiempo > 1.0 and not _atacante.has_meta("ya"):
		_atacante.set_meta("ya", true)
		_atacante.atacar()
	if _cuadros >= 30 and _tiempo > 1.12:
		root.get_texture().get_image().save_png(_salida)
		print("Foto: ", _salida)
		return true
	return false
