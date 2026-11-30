extends SceneTree
## Dibuja el icono de la app (res://icono.svg) en PNG del tamaño pedido, para los
## paquetes de escritorio (AppImage de Linux, instalador de Windows):
##   godot --headless --path . -s res://herramientas/icono_png.gd -- salida.png [TAMAÑO]

func _init() -> void:
	var args := OS.get_cmdline_user_args()
	if args.is_empty():
		printerr("Uso: -s res://herramientas/icono_png.gd -- salida.png [TAMAÑO]")
		quit(1)
		return
	var tamano := int(args[1]) if args.size() > 1 else 256
	var imagen := Image.new()
	var error := imagen.load_svg_from_string(FileAccess.get_file_as_string("res://icono.svg"), tamano / 256.0)
	if error != OK or imagen.save_png(args[0]) != OK:
		printerr("No se pudo dibujar el icono (error %d)." % error)
		quit(1)
		return
	print("Icono de %dx%d guardado en %s" % [imagen.get_width(), imagen.get_height(), args[0]])
	quit(0)
