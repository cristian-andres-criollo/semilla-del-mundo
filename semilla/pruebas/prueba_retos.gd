extends SceneTree
## Prueba de los retos del Cardinal (S27, cardinal/retos.gd) con los casos compartidos de
## especificacion/casos_retos.json (los mismos que prueba el Cardinal de Rust en retos.rs).
##   godot --headless --path . -s res://pruebas/prueba_retos.gd

const Retos = preload("res://cardinal/retos.gd")

var _fallos := 0


func _initialize() -> void:
	var casos: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(
		ProjectSettings.globalize_path("res://").path_join("../especificacion/casos_retos.json")))
	print("Retos del Cardinal (%d casos compartidos):" % casos["casos"].size())
	for c in casos["casos"]:
		var obtenido := JSON.stringify(JSON.parse_string(JSON.stringify(Retos.candidatos(c["mundo"]))), "", true)
		var esperado := JSON.stringify(c["candidatos"], "", true)
		var bien := obtenido == esperado
		print(("  OK    " if bien else "  FALLO ") + str(c["nombre"]) + ("" if bien else "\n    obtenido: %s\n    esperado: %s" % [obtenido, esperado]))
		if not bien:
			_fallos += 1
	print("RESULTADO: %s (%d fallos)" % ["TODO BIEN" if _fallos == 0 else "HAY FALLOS", _fallos])
	quit(_fallos)
