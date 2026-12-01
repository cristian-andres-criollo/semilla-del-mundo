extends SceneTree
## Pruebas del inicio nuevo: nombres de mundo y teclas reasignables.
## godot --headless --path . -s pruebas/prueba_inicio.gd

const Kit = preload("res://core/kit.gd")
const Controles = preload("res://cliente/controles.gd")
const Aspecto = preload("res://core/aspecto.gd")

var _fallos := 0


func _init() -> void:
	_comprobar(Kit.id_desde_nombre("El Valle Perdido") == "el_valle_perdido", "nombre con espacios → id")
	_comprobar(Kit.id_desde_nombre("  Montaña Ñandú!! ") == "montana_nandu", "tildes y ñ se quitan, signos fuera")
	_comprobar(Kit.id_desde_nombre("¿?") == "", "un nombre sin letras no da id")
	Controles.restablecer()
	_comprobar(Controles.tecla("hablar") == KEY_E, "teclas de siempre")
	_comprobar(Controles.asignar("hablar", KEY_F) == "", "se puede cambiar una tecla")
	_comprobar(Controles.tecla("hablar") == KEY_F, "la tecla nueva queda puesta")
	_comprobar(Controles.asignar("hablar", KEY_W) == "" and Controles.tecla("adelante") == KEY_F,
		"si la tecla estaba ocupada, las dos acciones se intercambian")
	_comprobar(Controles.asignar("saltar", KEY_F1) != "", "F1 está reservada")
	_comprobar(Controles.asignar("saltar", KEY_3) != "", "2-9 son de las habilidades")
	Controles.restablecer()
	_comprobar(Controles.tecla("adelante") == KEY_W and Controles.tecla("hablar") == KEY_E, "restablecer vuelve a lo de siempre")
	# Calidad gráfica (Ajustes): cambia los efectos del ambiente y se recuerda.
	var antes := Aspecto.calidad()
	Aspecto.guardar_calidad("baja")
	var env := Aspecto.entorno(Color.BLUE, Color.WHITE, Color.GREEN)
	_comprobar(not env.glow_enabled and not env.ssao_enabled and env.fog_enabled, "calidad baja: sin brillo ni SSAO, con niebla")
	Aspecto.guardar_calidad("alta")
	env = Aspecto.entorno(Color.BLUE, Color.WHITE, Color.GREEN)
	_comprobar(env.glow_enabled and env.ssao_enabled, "calidad alta: brillo y SSAO")
	var cfg := ConfigFile.new()
	cfg.load(Aspecto.ARCHIVO)
	_comprobar(cfg.get_value("ajustes", "calidad") == "alta", "la calidad queda guardada")
	Aspecto.guardar_calidad("ultra")
	_comprobar(Aspecto.calidad() == "alta", "una calidad que no existe se ignora")
	var m := Aspecto.material(Color.RED)
	_comprobar(m.albedo_texture != null and m.uv1_world_triplanar and m.normal_texture != null, "material con textura y relieve")
	Aspecto.guardar_calidad(antes)
	print("RESULTADO: %s (%d fallos)" % ["TODO BIEN" if _fallos == 0 else "HAY FALLOS", _fallos])
	quit(0 if _fallos == 0 else 1)


func _comprobar(condicion: bool, texto: String) -> void:
	print(("  OK    " if condicion else "  FALLA ") + texto)
	if not condicion:
		_fallos += 1
