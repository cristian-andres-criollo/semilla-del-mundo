extends SceneTree
## La física general (core/fisica.gd, especificacion/fisica.md) con los casos compartidos con el
## Cardinal de Rust (especificacion/casos_fisica.json).
## Uso: godot --headless --path semilla -s res://pruebas/prueba_fisica.gd

const Fisica = preload("res://core/fisica.gd")

var _fallos := 0


func _init() -> void:
	var casos: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://../especificacion/casos_fisica.json"))
	print("Física general (casos compartidos con Rust):")
	for c in casos["casos"]:
		var bloques := []
		for b in c["bloques"]:
			bloques.append(Fisica.bloque(b["pos"], b["tam"], deg_to_rad(float(b.get("giro", 0.0)))))
		var cuerpo := Fisica.cuerpo(c["pos"], c["radio"], c["alto"], c["vel"])
		var choques := 0
		for _k in int(c["pasos"]):
			if Fisica.paso(cuerpo, c["material"], bloques, null) > 0.0:
				choques += 1
		var fin: Dictionary = c["fin"]
		var pos := [cuerpo["px"], cuerpo["py"], cuerpo["pz"]]
		var vel := [cuerpo["vx"], cuerpo["vy"], cuerpo["vz"]]
		var bien: bool = choques == int(fin["choques"]) and cuerpo["en_suelo"] == fin["en_suelo"] \
			and Fisica.dormido(cuerpo) == fin["dormido"]
		for k in 3:
			bien = bien and absf(pos[k] - float(fin["pos"][k])) < 1e-6 and absf(vel[k] - float(fin["vel"][k])) < 1e-6
		_comprobar(bien, "%s%s" % [c["nombre"], "" if bien else " (dio pos %s vel %s choques %d; Rust: %s)" % [pos, vel, choques, fin]])
	print("\nRESULTADO: %s (%d fallos)" % ["TODO BIEN" if _fallos == 0 else "HAY FALLOS", _fallos])
	quit(_fallos)


func _comprobar(ok: bool, texto: String) -> void:
	print("  %s %s" % ["OK   " if ok else "FALLO", texto])
	if not ok:
		_fallos += 1
