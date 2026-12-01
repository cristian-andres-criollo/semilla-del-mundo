extends SceneTree
## Saca una foto de un mundo sin red (para comparar el aspecto).
## godot --path . -s herramientas/foto_mundo.gd -- --mundo=inicio --salida=/ruta.png [--cam=x,y,z] [--mira=x,y,z]

const Mundo = preload("res://core/mundo.gd")

var _cuadros := 0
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
	var camara := Camera3D.new()
	root.add_child(camara)
	camara.look_at_from_position(cam, mira)
	camara.current = true
	root.size = Vector2i(1280, 720)


func _process(_delta: float) -> bool:
	_cuadros += 1
	if _cuadros == 30:
		root.get_texture().get_image().save_png(_salida)
		print("Foto: ", _salida)
		return true
	return false
