extends SceneTree
## Prueba del código de los eventos (core/codigo.gd) con los casos compartidos de
## especificacion/casos_codigo.json: los mismos que prueba el Cardinal de Rust.
## Compila cada código como lo hace el servidor (cardinal/eventos.gd) y lo ejecuta
## con un mundo de mentira que anota cada acción.
## Uso (desde la carpeta semilla):
##   godot --headless --path . -s res://pruebas/prueba_codigo.gd

const Eventos = preload("res://cardinal/eventos.gd")
const Codigo = preload("res://core/codigo.gd")
const Formula = preload("res://core/formula.gd")
const Mundo = preload("res://core/mundo.gd")
const Reglas = preload("res://core/reglas.gd")
const Objetos = preload("res://core/objetos.gd")

var _fallos := 0


func _init() -> void:
	print("Prueba del código de los eventos")
	var ruta := ProjectSettings.globalize_path("res://").path_join("../especificacion/casos_codigo.json")
	var datos: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(ruta))
	var mundo: Dictionary = datos["mundo"]
	for caso in datos["casos"]:
		_probar(caso, mundo)
	print("De bloques a código (todos los mundos incluidos):")
	var convertidos := 0
	for carpeta in ["res://mundos", "res://plantillas", "res://pruebas"]:
		for archivo in DirAccess.get_files_at(carpeta):
			if archivo.ends_with(".seed"):
				convertidos += _convertir_mundo(carpeta.path_join(archivo))
	_comprobar(convertidos >= 10, "%d eventos de bloques pasados a código hacen lo mismo" % convertidos)
	var templo: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://pruebas/templo_codigo.seed"))
	_comprobar(templo is Dictionary and Mundo.validar(templo) == "", "el mundo de ejemplo «Templo del código» es válido")
	var r := Codigo.desde_hacer([{"mensaje": "Dijo \"hola\""}])
	_comprobar(not r["ok"] and str(r["motivo"]).contains("comillas"), "un texto con comillas dobles no se convierte (y se explica)")
	print("RESULTADO: %s (%d fallos)" % ["TODO BIEN" if _fallos == 0 else "HAY FALLOS", _fallos])
	quit(_fallos)


func _probar(caso: Dictionary, mundo: Dictionary) -> void:
	# Código de un evento («cuando») o de un tipo de entidad («tipo_entidad» y «suceso»).
	var de_entidad: bool = caso.has("suceso")
	var ev := {"cuando": caso.get("cuando", ""), "codigo": caso["codigo"]}
	if caso.get("hacer_tambien", false):
		ev["hacer"] = [{"mensaje": "x"}]
	var tipos_entidad: Dictionary = mundo.get("tipos_entidad", {}).duplicate(true)
	if de_entidad:
		var t: Dictionary = tipos_entidad[caso["tipo_entidad"]]
		if caso.has("codigo_entidad"):
			t["codigo"] = caso["codigo_entidad"]
		elif caso["suceso"] == "cada":
			t["codigo"] = {"cada": {"segundos": 2, "codigo": caso["codigo"]}}
		else:
			t["codigo"] = {caso["suceso"]: caso["codigo"]}
	var bloques := []
	for id in mundo["bloques"]:
		bloques.append({"id": id, "pos": [0, 0, 0], "tam": [1, 1, 1]})
	var tipos := {}
	for t in mundo["tipos_enemigo"]:
		tipos[t] = {"vida": 10}
	var d := {"variables": mundo["variables"].duplicate(), "bloques": bloques, "tipos_enemigo": tipos,
		"eventos": [] if de_entidad else [ev], "tipos_entidad": tipos_entidad,
		"entidades": mundo.get("entidades", []).duplicate(true), "partida": mundo.get("partida", {}).duplicate(true),
		"recursos": mundo.get("recursos", {}).duplicate(true), "voxeles": mundo["voxeles"].duplicate(true)}
	var catalogo := {}
	for o in mundo["objetos"]:
		catalogo[o] = {}
	var r: Variant = Eventos._compilar(d, catalogo, mundo["estadisticas"])
	if caso.has("error"):
		_comprobar(r is String and str(r).contains(caso["error"]),
			"%s → error «%s»%s" % [caso["nombre"], caso["error"], "" if r is String and str(r).contains(caso["error"]) else " (dio: %s)" % str(r)])
		return
	if r is String:
		_comprobar(false, "%s (no compiló: %s)" % [caso["nombre"], r])
		return
	var programa: Array = r["codigos"][caso["tipo_entidad"]][caso["suceso"]]["programa"] if de_entidad else r["eventos"][0]["codigo"]
	var con_jugador: bool = caso["suceso"] != "cada" if de_entidad else not caso["cuando"] in ["inicio", "cada"]
	var vars := {"jugadores": 1}
	for nombre in mundo["variables"]:
		vars["mundo." + nombre] = float(mundo["variables"][nombre])
	for k in caso["variables"]:
		vars[k] = float(caso["variables"][k])
	var hechas := []
	var hacer := func(a: Dictionary, locales: Dictionary) -> bool:
		var v := vars.duplicate()
		v.merge(locales, true)
		hechas.append(_normalizar(a, v, mundo["jugador"] if con_jugador else ""))
		if a["tipo"] == "variable":
			vars["mundo." + a["nombre"]] = Formula.evaluar(a["valor"], v)
		elif a["tipo"] == "marca":
			vars["marca." + a["nombre"]] = Formula.evaluar(a["valor"], v)
		elif a["tipo"] == "memoria":
			vars["memoria." + a["nombre"]] = Formula.evaluar(a["valor"], v)
		return true
	var estado := Codigo.nuevo_estado()
	while true:
		var res := Codigo.avanzar(programa, estado, func() -> Dictionary: return vars.duplicate(), hacer)
		if res.has("esperar"):
			hechas.append({"tipo": "esperar", "segundos": res["esperar"]})
			continue
		if res.has("cortado"):
			hechas.append({"tipo": "cortado"})
		break
	if caso.has("cuenta"):
		_comprobar(hechas.size() == caso["cuenta"] and hechas[-1]["tipo"] == caso["ultima"],
			"%s (%d acciones, la última «%s»)" % [caso["nombre"], hechas.size(), hechas[-1]["tipo"] if not hechas.is_empty() else ""])
		return
	var bien := _igual(hechas, caso["acciones"])
	_comprobar(bien, caso["nombre"] + ("" if bien else "\n      esperado: %s\n      obtenido: %s" % [JSON.stringify(caso["acciones"]), JSON.stringify(hechas)]))


## Una acción ejecutada, con sus fórmulas ya calculadas (para comparar con lo esperado).
func _normalizar(a: Dictionary, v: Dictionary, jugador: String) -> Dictionary:
	var r := {"tipo": a["tipo"]}
	match a["tipo"]:
		"mensaje":
			var texto: String = a["texto"].replace("{jugador}", jugador)
			for clave in v:
				var numero: float = v[clave]
				texto = texto.replace("{%s}" % clave, str(int(numero)) if is_equal_approx(numero, roundf(numero)) else "%.1f" % numero)
			r["texto"] = texto
			r["a_todos"] = a["a_todos"]
		"dar_objeto", "quitar_objeto":
			r["objeto"] = a["objeto"]
			r["cantidad"] = a["cantidad"]
		"dar_experiencia", "danio":
			r["valor"] = maxi(0, roundi(Formula.evaluar(a["valor"], v)))
		"restaurar":
			var c := {}
			for recurso in a["restaura"]:
				c[recurso] = maxi(0, roundi(Formula.evaluar(a["restaura"][recurso], v)))
			r["restaura"] = c
		"variable", "marca":
			r["nombre"] = a["nombre"]
			r["valor"] = Formula.evaluar(a["valor"], v)
		"teletransportar":
			r["pos"] = _lista(a["pos"])
		"mover_bloque":
			r["bloque"] = a["bloque"]
			r["pos"] = _lista(a["pos"])
			r["duracion"] = a["duracion"]
		"ocultar_bloque", "mostrar_bloque":
			r["bloque"] = a["bloque"]
		"aparecer_enemigo":
			r["enemigo"] = a["enemigo"]
			r["pos"] = _lista(a["pos"])
		"logro":
			r["logro"] = a["logro"]
			r["nombre"] = a["nombre"]
		"sonido":
			r["sonido"] = a["sonido"]
			r["a_todos"] = a["a_todos"]
		"cambiar_entidad":
			var comps: Dictionary = a["componentes"].duplicate(true)
			for c in comps:
				for campo in comps[c]:
					if comps[c][campo] is String:
						comps[c][campo] = _rellenar(comps[c][campo], v, jugador)
			for f in a.get("formulas", []):
				var x := Formula.evaluar(f[2], v)
				if not comps.get(f[0]) is Dictionary:
					comps[f[0]] = {}
				comps[f[0]][f[1]] = x != 0.0 if "%s.%s" % [f[0], f[1]] in Eventos.BOOLEANOS else x
			r["entidad"] = a["entidad"]
			r["componentes"] = comps
		"crear_entidad":
			r["entidad"] = a["entidad_tipo"]
			r["pos"] = (a["pos"] as Array).map(func(f: Array) -> float: return Formula.evaluar(f, v))
		"borrar_entidad":
			r["entidad"] = a["entidad"]
		"memoria":
			r["nombre"] = a["nombre"]
			r["valor"] = Formula.evaluar(a["valor"], v)
		"sumar_puntos":
			r["valor"] = roundi(Formula.evaluar(a["valor"], v))
		"poner_equipo":
			r["equipo"] = a["equipo"]
		"anunciar":
			r["texto"] = _rellenar(a["texto"], v, jugador)
			r["a_todos"] = a["a_todos"]
		"empujar_entidad":
			r["entidad"] = a["entidad"]
			r["velocidad"] = (a["velocidad"] as Array).map(func(f: Variant) -> float: return Formula.evaluar(f, v))
		"poner_voxel":
			r["pos"] = (a["pos"] as Array).map(func(f: Variant) -> float: return Formula.evaluar(f, v))
			r["material"] = a["material"]
		"lanzar":
			r["entidad"] = a["entidad_tipo"]
			r["pos"] = (a["pos"] as Array).map(func(f: Variant) -> float: return Formula.evaluar(f, v))
			r["velocidad"] = (a["velocidad"] as Array).map(func(f: Variant) -> float: return Formula.evaluar(f, v))
		"wasm":
			r["modulo"] = a["modulo"]
			r["funcion"] = a["funcion"]
			r["args"] = (a["args"] as Array).map(func(f: Variant) -> float: return Formula.evaluar(f, v))
	return r


## Como el «mensaje»: {jugador} y {variable}.
func _rellenar(texto: String, v: Dictionary, jugador: String) -> String:
	var r := texto.replace("{jugador}", jugador)
	for clave in v:
		var numero: float = v[clave]
		r = r.replace("{%s}" % clave, str(int(numero)) if is_equal_approx(numero, roundf(numero)) else "%.1f" % numero)
	return r


func _lista(p: Vector3) -> Array:
	return [p.x, p.y, p.z]


func _igual(a: Variant, b: Variant) -> bool:
	if (a is int or a is float) and (b is int or b is float):
		return absf(float(a) - float(b)) < 0.0001
	if a is Array and b is Array:
		if a.size() != b.size():
			return false
		for i in a.size():
			if not _igual(a[i], b[i]):
				return false
		return true
	if a is Dictionary and b is Dictionary:
		if a.size() != b.size():
			return false
		for k in a:
			if not b.has(k) or not _igual(a[k], b[k]):
				return false
		return true
	return a == b


func _comprobar(condicion: bool, descripcion: String) -> void:
	if condicion:
		print("  OK    " + descripcion)
	else:
		_fallos += 1
		print("  FALLO " + descripcion)


## Pasa a código cada evento de bloques del mundo y comprueba que el mundo sigue siendo válido
## y que el código hace las mismas acciones, en el mismo orden. Devuelve cuántos convirtió.
func _convertir_mundo(ruta: String) -> int:
	var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(ruta))
	if not d is Dictionary or not d.get("eventos") is Array or Mundo.validar(d) != "":
		return 0
	var catalogo := Objetos.catalogo(d)
	var estadisticas: Array = Reglas.desde_mundo(d).estadisticas()
	var antes: Variant = Eventos._compilar(d, catalogo, estadisticas)
	var nuevo: Dictionary = d.duplicate(true)
	var cuantos := 0
	for e in nuevo["eventos"]:
		if e.has("hacer"):
			var r := Codigo.desde_hacer(e["hacer"])
			if not r["ok"]:
				_comprobar(false, "%s: no se pudo convertir: %s" % [ruta.get_file(), r["motivo"]])
				continue
			e.erase("hacer")
			e["codigo"] = r["codigo"]
			cuantos += 1
	var error := Mundo.validar(nuevo)
	if error != "":
		_comprobar(false, "%s con código no es válido: %s" % [ruta.get_file(), error])
		return 0
	var despues: Variant = Eventos._compilar(nuevo, catalogo, estadisticas)
	for i in antes["eventos"].size():
		var ev_antes: Dictionary = antes["eventos"][i]
		if not ev_antes.has("hacer") or not despues["eventos"][i].has("codigo"):
			continue
		var esperado := []
		for a in ev_antes["hacer"]:
			if a["tipo"] == "cambiar_entidad":
				# En código se cambia un campo por línea.
				for c in a["componentes"]:
					for campo in a["componentes"][c]:
						esperado.append({"tipo": "cambiar_entidad", "entidad": a["entidad"], "componentes": {c: {campo: a["componentes"][c][campo]}}})
				continue
			esperado.append({"tipo": "esperar", "segundos": a["segundos"]} if a["tipo"] == "esperar" else _normalizar(a, {}, "Ana"))
		var obtenido := []
		var estado := Codigo.nuevo_estado()
		var anotar := func(a: Dictionary, _locales: Dictionary) -> bool:
			obtenido.append(_normalizar(a, {}, "Ana"))
			return true
		while true:
			var res := Codigo.avanzar(despues["eventos"][i]["codigo"], estado, func() -> Dictionary: return {}, anotar)
			if res.has("esperar"):
				obtenido.append({"tipo": "esperar", "segundos": res["esperar"]})
				continue
			break
		if not _igual(obtenido, esperado):
			_comprobar(false, "%s, evento %d: el código no hace lo mismo\n      bloques: %s\n      código:  %s" % [
				ruta.get_file(), i + 1, JSON.stringify(esperado), JSON.stringify(obtenido)])
			cuantos -= 1
	return cuantos
