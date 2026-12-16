extends SceneTree
## Prueba de la partida (core/partida.gd) con los casos compartidos de especificacion/casos_partida.json
## (los mismos que prueba el Cardinal de Rust, salvo rellenar el HUD, que solo hace el cliente).
## Uso (desde la carpeta semilla):
##   godot --headless --path . -s res://pruebas/prueba_partida.gd

const Partida = preload("res://core/partida.gd")

var _fallos := 0


func _init() -> void:
	print("Prueba de la partida: equipos, rondas y HUD (Godot)")
	var ruta := ProjectSettings.globalize_path("res://").path_join("../especificacion/casos_partida.json")
	var casos: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(ruta))
	print("Revisión del .seed:")
	for c in casos["validar"]:
		var error := Partida.validar(c["mundo"])
		_comprobar(error == c["error"], "%s%s" % [c["nombre"], "" if error == c["error"] else " (dio «%s»)" % error])
	print("A qué equipo va quien entra:")
	for c in casos["reparto"]:
		var r := Partida.reparto(c["equipos"], c["conteo"])
		_comprobar(r == c["resultado"], "%s con %s → %s%s" % [c["equipos"], c["conteo"], c["resultado"], "" if r == c["resultado"] else " (dio %s)" % r])
	print("Quién gana:")
	for c in casos["ganador"]:
		var g := Partida.ganador(c["puntos"])
		_comprobar(g == c["resultado"], "%s → %s%s" % [c["puntos"], c["resultado"], "" if g == c["resultado"] else " (dio %s)" % g])
	print("Textos del HUD:")
	for c in casos["texto"]:
		var t := Partida.rellenar(c["texto"], c["valores"])
		_comprobar(t == c["resultado"], "«%s» → «%s»%s" % [c["texto"], c["resultado"], "" if t == c["resultado"] else " (dio «%s»)" % t])
	var d: Dictionary = casos["validar"][1]["mundo"]
	_comprobar(Partida.variables_del_hud(d) == PackedStringArray(["monedas"]), "el servidor sabe qué variables del mundo mostrar")
	print("\nRESULTADO: %s (%d fallos)" % ["TODO BIEN" if _fallos == 0 else "HAY FALLOS", _fallos])
	quit(_fallos)


func _comprobar(ok: bool, texto: String) -> void:
	print("  %s %s" % ["OK   " if ok else "FALLO", texto])
	if not ok:
		_fallos += 1
