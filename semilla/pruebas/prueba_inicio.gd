extends SceneTree
## Pruebas del inicio nuevo: nombres de mundo y teclas reasignables.
## godot --headless --path . -s pruebas/prueba_inicio.gd

const Kit = preload("res://core/kit.gd")
const Controles = preload("res://cliente/controles.gd")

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
	print("RESULTADO: %s (%d fallos)" % ["TODO BIEN" if _fallos == 0 else "HAY FALLOS", _fallos])
	quit(0 if _fallos == 0 else 1)


func _comprobar(condicion: bool, texto: String) -> void:
	print(("  OK    " if condicion else "  FALLA ") + texto)
	if not condicion:
		_fallos += 1
