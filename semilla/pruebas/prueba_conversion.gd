extends SceneTree
## Prueba de la conversión de personajes entre mundos (S28, core/conversion.gd) con los casos compartidos de
## especificacion/casos_conversion.json (los mismos que prueba el Cardinal de Rust en conversion.rs).
##   godot --headless --path . -s res://pruebas/prueba_conversion.gd

const Conversion = preload("res://core/conversion.gd")
const Objetos = preload("res://core/objetos.gd")
const Mundo = preload("res://core/mundo.gd")

var _fallos := 0


func _comprobar(condicion: bool, descripcion: String) -> void:
	print(("  OK    " if condicion else "  FALLO ") + descripcion)
	if not condicion:
		_fallos += 1


func _initialize() -> void:
	var casos: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(
		ProjectSettings.globalize_path("res://").path_join("../especificacion/casos_conversion.json")))
	print("Conversión (%d casos compartidos):" % casos["casos"].size())
	for c in casos["casos"]:
		var catalogo := Objetos.catalogo(c["mundo"])
		var r := Conversion.leer(c["mundo"], catalogo)
		var obtenido: Dictionary
		if not r["ok"]:
			obtenido = {"error": r["motivo"]}
		else:
			var niveles := {}
			for n in [1, 5, 10, 30, 200]:
				niveles[str(n)] = Conversion.nivel(r, n)
			var ampliado := catalogo.duplicate(true)
			Conversion.ampliar(r, ampliado)
			var agregados := {}
			for k in ampliado:
				if not catalogo.has(k):
					agregados[k] = ampliado[k]
			obtenido = {"error": "", "niveles": niveles, "agregados": agregados, "avatares": r["avatares"]}
		var a := JSON.stringify(JSON.parse_string(JSON.stringify(obtenido)), "", true)
		var b := JSON.stringify(c["esperado"], "", true)
		_comprobar(a == b, str(c["nombre"]) + ("" if a == b else "\n    obtenido: %s\n    esperado: %s" % [a, b]))
	# En un mundo entero: Mundo.validar revisa la sección.
	var d := {"formato": "semilla-mundo", "version": 1, "nombre": "x", "aparicion": {"centro": [0, 1, 0], "radio": 0},
		"bloques": [], "conversion": {"nivel": "min(nivel, 10)", "objetos": {"espada_solar": "espada_hierro"}}}
	_comprobar(Mundo.validar(d) == "", "un mundo con conversión es válido")
	d["conversion"]["objetos"]["x"] = "nada"
	_comprobar(Mundo.validar(d).contains("se convierte en 'nada'"), "y si está mal, el mundo no carga: " + Mundo.validar(d))
	print("RESULTADO: %s (%d fallos)" % ["TODO BIEN" if _fallos == 0 else "HAY FALLOS", _fallos])
	quit(_fallos)
