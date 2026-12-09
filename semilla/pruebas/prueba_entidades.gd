extends SceneTree
## Prueba de las entidades por componentes (core/entidades.gd) con los casos compartidos de
## especificacion/casos_entidades.json (los mismos que prueba el Cardinal de Rust).
## Uso (desde la carpeta semilla):
##   godot --headless --path . -s res://pruebas/prueba_entidades.gd

const Entidades = preload("res://core/entidades.gd")

var _fallos := 0


func _init() -> void:
	print("Prueba de las entidades por componentes (Godot)")
	var ruta := ProjectSettings.globalize_path("res://").path_join("../especificacion/casos_entidades.json")
	var casos: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(ruta))
	print("Validación (casos compartidos con Rust):")
	for c in casos["validar"]:
		var error := Entidades.validar(c["mundo"], casos["catalogo"])
		_comprobar(error == c["error"], "%s%s" % [c["nombre"], "" if error == c["error"] else " (dio «%s»)" % error])
	print("\nRESULTADO: %s (%d fallos)" % ["TODO BIEN" if _fallos == 0 else "HAY FALLOS", _fallos])
	quit(_fallos)


func _comprobar(ok: bool, texto: String) -> void:
	print("  %s %s" % ["OK   " if ok else "FALLO", texto])
	if not ok:
		_fallos += 1
