extends SceneTree
## Prueba de la moderación automática del Cardinal de Godot (cardinal/moderacion.gd) con los
## casos compartidos de especificacion/casos_moderacion.json (los mismos que prueba el de Rust),
## más lo que se guarda en la carpeta del Cardinal y las órdenes del dueño.
## Uso (desde la carpeta semilla):
##   godot --headless --path . -s res://pruebas/prueba_moderacion.gd

const Moderacion = preload("res://cardinal/moderacion.gd")

var _fallos := 0


func _init() -> void:
	print("Prueba de la moderación automática (Godot)")
	var ruta := ProjectSettings.globalize_path("res://").path_join("../especificacion/casos_moderacion.json")
	var casos: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(ruta))
	print("Lenguaje ofensivo:")
	var m := Moderacion.new()
	for c in casos["filtrar"]:
		var r: Array = m.filtrar(c[0])
		_comprobar(r[0] == c[1] and r[1] == c[2], "«%s» → «%s»%s" % [c[0], c[1], "" if r[0] == c[1] else " (dio «%s»)" % r[0]])
	print("Faltas y sanciones:")
	for caso in casos["faltas"]:
		var mod := Moderacion.new()
		var jugador: String = caso["jugador"]
		var obtenidas := []
		for f in caso["faltas"]:
			var medida := mod.falta(jugador, f[1], float(f[0]))
			obtenidas.append("aviso:" + medida["texto"] if medida["tipo"] == "aviso" else "%s:%d" % [medida["tipo"], medida["segundos"]])
		_comprobar(obtenidas == caso["medidas"], "%s: %s" % [jugador, ", ".join(obtenidas.map(func(x: String) -> String: return x.get_slice(":", 0)))])
		for par in caso.get("silenciado", []):
			_comprobar((mod.silenciado(jugador, float(par[0])) >= 0.0) == par[1], "%s silenciado a los %d s: %s" % [jugador, par[0], par[1]])
		for par in caso.get("expulsado", []):
			_comprobar((not mod.expulsado(jugador, float(par[0])).is_empty()) == par[1], "%s expulsado a los %d s: %s" % [jugador, par[0], par[1]])
	print("Reportes:")
	var rep := Moderacion.new()
	for r in casos["reportes"]:
		var res := rep.reportar(r["de"], r["a"], "x", float(r["ahora"]))
		var texto: String = ("error:" + res["motivo"]) if not res["ok"] else ("ok" if res["medida"].is_empty() else "%s:%d" % [res["medida"]["tipo"], res["medida"]["segundos"]])
		_comprobar(texto == r["resultado"], "%s reporta a %s → %s" % [r["de"], r["a"], texto])

	print("Carpeta del Cardinal y órdenes del dueño:")
	var carpeta := ProjectSettings.globalize_path("user://prueba_moderacion_%d" % Time.get_ticks_usec())
	DirAccess.make_dir_recursive_absolute(carpeta)
	var f := FileAccess.open(carpeta.path_join("moderacion.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify({"palabras": ["Tonto"], "sin_lista_por_defecto": true}))
	f.close()
	var ahora := Time.get_unix_time_from_system()
	var cm := Moderacion.new(carpeta, "prueba")
	_comprobar(cm.cantidad_de_palabras() == 1 and cm.filtrar("tonto y mierda")[0] == "***** y mierda", "el dueño pone sus palabras (y puede quitar las de siempre)")
	for i in 5:
		cm.falta("Beto", "spam", ahora)
	cm.recordar("Caro", "algo feo")
	cm.reportar("Ana", "Caro", "acoso", ahora)
	var otra := Moderacion.new(carpeta, "prueba")
	_comprobar(not otra.expulsado("Beto", ahora + 10.0).is_empty(), "las sanciones siguen al reiniciar el servidor")
	_comprobar(FileAccess.get_file_as_string(carpeta.path_join("reportes.jsonl")).contains("\"ultimas_frases\":[\"algo feo\"]"),
		"el reporte guarda las últimas frases del reportado")
	_comprobar(FileAccess.get_file_as_string(carpeta.path_join("registro.jsonl")).split("\n", false).size() == 5, "el registro guarda cada medida")
	var o := FileAccess.open(carpeta.path_join("ordenes.jsonl"), FileAccess.WRITE)
	o.store_string("{\"orden\": \"vetar\", \"jugador\": \"Dani\"}\n{\"orden\": \"perdonar\", \"jugador\": \"beto\"}\nbasura\n")
	o.close()
	_comprobar(otra.atender_ordenes(ahora) == ["Dani"] and otra.vetado("DANI") and otra.expulsado("Beto", ahora + 10.0).is_empty()
		and not FileAccess.file_exists(carpeta.path_join("ordenes.jsonl")), "el dueño veta y perdona (las órdenes se consumen)")
	_comprobar(Moderacion.new(carpeta, "prueba").vetado("dani") and FileAccess.get_file_as_string(carpeta.path_join("moderacion.json")).contains("Tonto"),
		"el veto se guarda sin perder las palabras del dueño")
	for archivo in DirAccess.get_files_at(carpeta):
		DirAccess.remove_absolute(carpeta.path_join(archivo))
	DirAccess.remove_absolute(carpeta)

	print("RESULTADO: %s (%d fallos)" % ["TODO BIEN" if _fallos == 0 else "HAY FALLOS", _fallos])
	quit(_fallos)


func _comprobar(condicion: bool, descripcion: String) -> void:
	if condicion:
		print("  OK    " + descripcion)
	else:
		_fallos += 1
		print("  FALLO " + descripcion)
