extends SceneTree
## Prueba de las entidades por componentes (core/entidades.gd) con los casos compartidos de
## especificacion/casos_entidades.json (los mismos que prueba el Cardinal de Rust).
## Uso (desde la carpeta semilla):
##   godot --headless --path . -s res://pruebas/prueba_entidades.gd

const Entidades = preload("res://core/entidades.gd")
const Eventos = preload("res://cardinal/eventos.gd")

var _fallos := 0


func _init() -> void:
	print("Prueba de las entidades por componentes (Godot)")
	var ruta := ProjectSettings.globalize_path("res://").path_join("../especificacion/casos_entidades.json")
	var casos: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(ruta))
	print("Validación (casos compartidos con Rust):")
	for c in casos["validar"]:
		var error := Entidades.validar(c["mundo"], casos["catalogo"])
		_comprobar(error == c["error"], "%s%s" % [c["nombre"], "" if error == c["error"] else " (dio «%s»)" % error])
	print("Combinar (componentes con cambios encima):")
	for c in casos["combinar"]:
		var r := Entidades.combinar(c["base"], c["cambios"])
		_comprobar(_igual(r, c["resultado"]), "%s%s" % [c["nombre"], "" if _igual(r, c["resultado"]) else " (dio %s)" % JSON.stringify(r)])
	print("Diferencia (lo que se manda por la red):")
	for c in casos["diferencia"]:
		var r := Entidades.diferencia(c["antes"], c["ahora"])
		_comprobar(_igual(r, c["resultado"]), "%s%s" % [c["nombre"], "" if _igual(r, c["resultado"]) else " (dio %s)" % JSON.stringify(r)])
		# Y al revés: combinar lo de antes con la diferencia da lo de ahora.
		_comprobar(_igual(Entidades.combinar(c["antes"], r), c["ahora"]), "%s: antes + diferencia = ahora" % c["nombre"])
	print("La acción cambiar_entidad de los eventos:")
	for c in casos["eventos"]:
		var error := Eventos.validar(c["mundo"], casos["catalogo"], ["vida", "ataque", "defensa"])
		_comprobar(error == c["error"], "%s%s" % [c["nombre"], "" if error == c["error"] else " (dio «%s»)" % error])
	print("\nRESULTADO: %s (%d fallos)" % ["TODO BIEN" if _fallos == 0 else "HAY FALLOS", _fallos])
	quit(_fallos)


## Igualdad de JSON (los números enteros y decimales valen lo mismo).
static func _igual(a: Variant, b: Variant) -> bool:
	if (a is int or a is float) and (b is int or b is float):
		return float(a) == float(b)
	if a is Dictionary and b is Dictionary:
		return a.size() == b.size() and a.keys().all(func(k: Variant) -> bool: return b.has(k) and _igual(a[k], b[k]))
	if a is Array and b is Array:
		return a.size() == b.size() and range(a.size()).all(func(i: int) -> bool: return _igual(a[i], b[i]))
	return typeof(a) == typeof(b) and a == b


func _comprobar(ok: bool, texto: String) -> void:
	print("  %s %s" % ["OK   " if ok else "FALLO", texto])
	if not ok:
		_fallos += 1
