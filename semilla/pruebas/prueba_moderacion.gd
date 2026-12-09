extends SceneTree
## Prueba de la moderación automática del Cardinal de Godot (cardinal/moderacion.gd) con los
## casos compartidos de especificacion/casos_moderacion.json (los mismos que prueba el de Rust),
## más lo que se guarda en la carpeta del Cardinal y las órdenes del dueño.
## Uso (desde la carpeta semilla):
##   godot --headless --path . -s res://pruebas/prueba_moderacion.gd

const Moderacion = preload("res://cardinal/moderacion.gd")
const Vigilancia = preload("res://cardinal/vigilancia.gd")
const Equilibrio = preload("res://cardinal/equilibrio.gd")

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

	print("Vigilancia (el segundo núcleo):")
	var guion_j := GDScript.new()
	guion_j.source_code = "extends CharacterBody3D\nvar vida := 100\nvar vida_max := 100\nvar nivel := 1\nvar experiencia := 0\nvar recursos := {}\nvar stats := {}\nvar inventario := {}\nvar equipo := {}\n"
	guion_j.reload()
	var j := CharacterBody3D.new()
	j.set_script(guion_j)
	j.position = Vector3(NAN, 0, 0)
	j.set("vida", 500)
	j.set("nivel", -2)
	j.set("stats", {"vida": 100, "mana": 50})
	j.set("recursos", {"mana": 80})
	j.set("inventario", {"pocion": 250, "espada": 0.5, "llave": 1})
	j.set("equipo", {"arma": "espada", "armadura": "llave"})
	var r := Vigilancia.revisar_jugador(j)
	_comprobar(r["revivir"] and j.get("vida") == 100 and j.get("nivel") == 1 and j.get("recursos")["mana"] == 50
		and j.get("inventario") == {"pocion": 99, "llave": 1} and j.get("equipo") == {"armadura": "llave"} and r["arreglos"].size() == 7,
		"corrige al jugador: posición, vida, nivel, recursos, inventario y equipo (%d arreglos)" % r["arreglos"].size())
	_comprobar("tenía más de 99 'pocion'" in r["arreglos"] and "llevaba equipado en 'arma' algo que no tiene" in r["arreglos"],
		"con los mismos textos que el Cardinal de Rust")
	_comprobar(Vigilancia.revisar_jugador(j)["arreglos"].size() == 1, "un jugador en regla no se toca (solo queda volver a aparecer)")
	j.free()
	var guion_e := GDScript.new()
	guion_e.source_code = "extends CharacterBody3D\nvar vida := 30\nvar vida_max := 30\nvar vision := 8.0\nvar casa := Vector3(5, 1, 5)\nvar nombre_visible := \"Limo\"\n"
	guion_e.reload()
	var e := CharacterBody3D.new()
	e.set_script(guion_e)
	e.position = Vector3(5, -50, 5)
	e.set("vida", 99)
	var re := Vigilancia.revisar_enemigo(e, -20.0)
	_comprobar(re.size() == 2 and e.position == Vector3(5, 1, 5) and e.get("vida") == 30, "un enemigo que cayó vuelve a su sitio y con su vida")
	e.position = Vector3(5, 1, 40)
	_comprobar(Vigilancia.revisar_enemigo(e, -20.0).is_empty(), "un enemigo cerca de su sitio no se toca")
	e.free()

	print("Equilibrio automático (casos compartidos con Rust):")
	var casos_eq: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(
		ProjectSettings.globalize_path("res://").path_join("../especificacion/casos_equilibrio.json")))
	for caso in casos_eq["casos"]:
		var dir_eq := ProjectSettings.globalize_path("user://prueba_equilibrio_%d" % Time.get_ticks_usec())
		DirAccess.make_dir_recursive_absolute(dir_eq)
		var fe := FileAccess.open(dir_eq.path_join("equilibrio.json"), FileAccess.WRITE)
		fe.store_string(JSON.stringify(caso["config"]))
		fe.close()
		var eq := Equilibrio.new(dir_eq)
		var bien := true
		var detalle := ""
		for ronda in caso["rondas"]:
			for vuelta in int(ronda.get("repetir", 1)):
				for de in ronda["derrotas"]:
					for k in int(de[2]):
						eq.derrota(de[0], float(de[1]))
				for mu in ronda["muertes"]:
					for k in int(mu[1]):
						eq.muerte(mu[0])
				eq.tiempo(float(ronda["tiempo"][0]), int(ronda["tiempo"][1]))
				eq.revisar()
			for tipo in ronda["esperado"]:
				var a := eq.ajuste(tipo)
				if not is_equal_approx(a[0], float(ronda["esperado"][tipo][0])) or not is_equal_approx(a[1], float(ronda["esperado"][tipo][1])):
					bien = false
					detalle = " (%s: %s, se esperaba %s)" % [tipo, a, ronda["esperado"][tipo]]
		_comprobar(bien, str(caso["nombre"]) + detalle)
		for archivo_eq in DirAccess.get_files_at(dir_eq):
			DirAccess.remove_absolute(dir_eq.path_join(archivo_eq))
		DirAccess.remove_absolute(dir_eq)

	print("RESULTADO: %s (%d fallos)" % ["TODO BIEN" if _fallos == 0 else "HAY FALLOS", _fallos])
	quit(_fallos)


func _comprobar(condicion: bool, descripcion: String) -> void:
	if condicion:
		print("  OK    " + descripcion)
	else:
		_fallos += 1
		print("  FALLO " + descripcion)
