extends SceneTree
## Prueba de las piezas compartidas (S25, core/piezas.gd, especificacion/piezas.md): exportar tipos de entidad con
## todo lo que usan, revisarlas, importarlas en otro mundo (compartiendo lo igual y renombrando lo distinto) y la
## biblioteca de piezas de esta PC.
##   godot --headless --path . -s res://pruebas/prueba_piezas.gd

const Piezas = preload("res://core/piezas.gd")
const Mundo = preload("res://core/mundo.gd")
const ModelosBiblioteca = preload("res://editor/modelos_biblioteca.gd")
const Editor = preload("res://editor/editor.gd")

var _fallos := 0


func _initialize() -> void:
	_probar.call_deferred()


func _comprobar(condicion: bool, descripcion: String) -> void:
	print(("  OK    " if condicion else "  FALLO ") + descripcion)
	if not condicion:
		_fallos += 1


func _mundo_base() -> Dictionary:
	return {"formato": "semilla-mundo", "version": 1, "nombre": "x", "aparicion": {"centro": [0, 1, 0], "radio": 0},
		"bloques": [{"pos": [0, -0.5, 0], "tam": [20, 1, 20], "color": "#556655"}]}


func _probar() -> void:
	var glb := ModelosBiblioteca.a_glb("pino")
	var wasm := FileAccess.get_file_as_bytes(ProjectSettings.globalize_path("res://").path_join("../especificacion/wasm_ejemplo/ejemplo.wasm"))
	_comprobar(not glb.is_empty() and not wasm.is_empty(), "hay un modelo y un módulo wasm para la prueba")
	var origen := _mundo_base()
	origen["variables"] = {"abiertos": 0, "otra": 5}
	origen["objetos"] = {"llave_dorada": {"nombre": "Llave dorada", "tipo": "consumible", "cura": 1, "color": "#ffd34d"},
		"sobra": {"nombre": "Sobra", "tipo": "consumible", "cura": 1}}
	origen["recursos"] = {"arbolito": {"tipo": "modelo", "archivo": "arbolito.glb"}, "calc": {"tipo": "wasm", "archivo": "calc.wasm"},
		"no_se_usa": {"tipo": "modelo", "archivo": "otro.glb"}}
	origen["tipos_entidad"] = {
		"cofre": {"componentes": {"modelo": {"recurso": "arbolito"}, "vida": {"max": 10, "soltar": [{"objeto": "llave_dorada"}]}},
			"codigo": {"usar": "si objeto.llave_dorada >= 1 entonces\n  mundo.abiertos = mundo.abiertos + 1\n  crear_entidad(\"moneda\", entidad.x, entidad.y + 1, entidad.z)\n  wasm(\"calc\", \"fib\", 10)\nfin"}},
		"moneda": {"componentes": {"modelo": {"forma": "esfera", "color": "#ffcc00"}, "recogible": {"objeto": "llave_dorada"}}},
		"suelto": {"componentes": {"modelo": {"forma": "caja"}}}}
	_comprobar(Mundo.validar(origen) == "", "el mundo de origen es válido: " + Mundo.validar(origen))
	var leer_origen := func(nombre: String) -> PackedByteArray:
		return {"arbolito": glb, "calc": wasm}.get(nombre, PackedByteArray())
	print("Exportar:")
	var r := Piezas.exportar(origen, ["cofre"], {"nombre": "Cofre con llave", "autor": "Prueba", "descripcion": "Un cofre que suelta llaves"}, leer_origen)
	_comprobar(r["ok"], "exportar el cofre " + str(r.get("motivo", "")))
	var pieza: Dictionary = r.get("pieza", {})
	_comprobar(pieza.get("tipos_entidad", {}).keys().size() == 2 and pieza["tipos_entidad"].has("moneda"),
		"se lleva también el tipo que crea con crear_entidad: " + str(pieza.get("tipos_entidad", {}).keys()))
	_comprobar(pieza.get("objetos", {}).keys() == ["llave_dorada"], "solo los objetos propios que usa: " + str(pieza.get("objetos", {}).keys()))
	_comprobar(pieza.get("variables", {}) == {"abiertos": 0}, "solo las variables que usa")
	var recursos: Dictionary = pieza.get("recursos", {})
	_comprobar(recursos.keys().size() == 2 and recursos.has("arbolito") and recursos.has("calc")
		and Marshalls.base64_to_raw(recursos["arbolito"]["datos"]) == glb, "el modelo y el wasm van con sus archivos dentro")
	_comprobar(pieza.get("autor") == "Prueba" and pieza.get("formato") == "semilla-pieza", "con su nombre, autor y formato")
	_comprobar(not Piezas.exportar(origen, ["nada"], {}, leer_origen)["ok"], "un tipo que no existe no se exporta")
	var sin_archivo := Piezas.exportar(origen, ["cofre"], {}, func(_n: String) -> PackedByteArray: return PackedByteArray())
	_comprobar(not sin_archivo["ok"] and str(sin_archivo["motivo"]).contains("falta el archivo"), "sin el archivo de un recurso, lo dice")
	print("Revisar:")
	_comprobar(Piezas.validar(pieza) == "", "la pieza exportada es válida")
	var mala := pieza.duplicate(true)
	mala["formato"] = "otra"
	_comprobar(Piezas.validar(mala).contains("no es una pieza"), "otro formato no es una pieza")
	mala = pieza.duplicate(true)
	mala["virus"] = 1
	_comprobar(Piezas.validar(mala).contains("sección desconocida"), "una sección desconocida se rechaza")
	mala = pieza.duplicate(true)
	mala["recursos"]["arbolito"]["datos"] = Marshalls.raw_to_base64("no soy un glb".to_utf8_buffer())
	_comprobar(Piezas.validar(mala).contains("el recurso 'arbolito'"), "un archivo dañado se revisa como en el servidor: " + Piezas.validar(mala))
	mala = pieza.duplicate(true)
	mala["tipos_entidad"] = {"Malo": {}}
	_comprobar(Piezas.validar(mala).contains("no es válido"), "nombres inválidos se rechazan")
	print("Importar:")
	var vacio := func(_a: String) -> PackedByteArray: return PackedByteArray()
	var i := Piezas.importar(_mundo_base(), pieza, vacio)
	_comprobar(i["ok"] and i["renombrados"].is_empty(), "en un mundo vacío entra tal cual " + str(i.get("motivo", "")))
	var d: Dictionary = i.get("datos", {})
	_comprobar(d.get("tipos_entidad", {}).has("cofre") and d.get("objetos", {}).has("llave_dorada") and d.get("variables", {}) == {"abiertos": 0}
		and d.get("recursos", {}).has("calc") and i["archivos"].has("arbolito.glb") and i["archivos"]["calc.wasm"] == wasm,
		"con sus tipos, objetos, variables, recursos y archivos")
	_comprobar(Mundo.validar(d) == "" and i["tipos"].has("cofre"), "y el mundo queda válido")
	# Otro mundo que ya tiene un «cofre» distinto, otra «llave_dorada» y el mismo modelo «arbolito».
	var otro := _mundo_base()
	otro["tipos_entidad"] = {"cofre": {"componentes": {"modelo": {"forma": "caja", "color": "#000000"}}}}
	otro["objetos"] = {"llave_dorada": {"nombre": "Otra llave", "tipo": "consumible", "cura": 5}}
	otro["recursos"] = {"arbolito": {"tipo": "modelo", "archivo": "arbolito.glb"}}
	otro["variables"] = {"abiertos": 7}
	var leer_otro := func(a: String) -> PackedByteArray: return glb if a == "arbolito.glb" else PackedByteArray()
	i = Piezas.importar(otro, pieza, leer_otro)
	_comprobar(i["ok"], "importar donde ya hay nombres iguales " + str(i.get("motivo", "")))
	d = i.get("datos", {})
	var ren: Dictionary = i.get("renombrados", {})
	_comprobar(ren.get("tipo:cofre") == "cofre_2" and not ren.has("tipo:moneda"), "el cofre distinto entra como cofre_2: " + str(ren))
	_comprobar(ren.get("objeto:llave_dorada") == "llave_dorada_2" and d["objetos"]["llave_dorada"]["nombre"] == "Otra llave",
		"la llave distinta entra como llave_dorada_2 y la del mundo no cambia")
	_comprobar(not ren.has("recurso:arbolito") and not i["archivos"].has("arbolito.glb") and i["archivos"].has("calc.wasm"),
		"el modelo igual se comparte (no se copia de nuevo)")
	_comprobar(d["variables"]["abiertos"] == 7, "una variable con el mismo nombre se comparte con su valor del mundo")
	var cofre2: Dictionary = d["tipos_entidad"].get("cofre_2", {})
	var codigo: String = cofre2.get("codigo", {}).get("usar", "")
	_comprobar(codigo.contains("objeto.llave_dorada_2 >= 1") and codigo.contains("crear_entidad(\"moneda\""),
		"el código de la pieza usa los nombres nuevos: " + codigo.replace("\n", " | "))
	_comprobar(cofre2["componentes"]["vida"]["soltar"][0]["objeto"] == "llave_dorada_2"
		and d["tipos_entidad"]["moneda"]["componentes"]["recogible"]["objeto"] == "llave_dorada_2", "y sus componentes también")
	_comprobar(d["tipos_entidad"]["cofre"]["componentes"]["modelo"]["forma"] == "caja" and Mundo.validar(d) == "",
		"el cofre del mundo sigue igual y el mundo queda válido")
	# La misma pieza otra vez: lo igual se comparte.
	var otra_vez := Piezas.importar(i["datos"], pieza, func(a: String) -> PackedByteArray:
		return glb if a == "arbolito.glb" else (wasm if a == "calc.wasm" else PackedByteArray()))
	_comprobar(otra_vez["ok"] and otra_vez["datos"]["tipos_entidad"].size() == 3, "importarla otra vez no duplica nada: " + str(otra_vez.get("datos", {}).get("tipos_entidad", {}).keys()))
	# Un archivo con el mismo nombre pero distinto: va con otro nombre.
	var choca := _mundo_base()
	var leer_choca := func(a: String) -> PackedByteArray: return "otro".to_utf8_buffer() if a == "calc.wasm" else PackedByteArray()
	i = Piezas.importar(choca, pieza, leer_choca)
	_comprobar(i["ok"] and i["archivos"].has("calc_2.wasm") and i["datos"]["recursos"]["calc"]["archivo"] == "calc_2.wasm",
		"un archivo distinto con el mismo nombre se guarda con otro nombre")
	print("Biblioteca:")
	var carpeta := "user://prueba_piezas_%d" % (Time.get_ticks_usec() % 100000)
	var ruta := Piezas.guardar(pieza, "Cofre con llave", carpeta)
	_comprobar(ruta.ends_with("/cofre_con_llave.pieza"), "guardar en la biblioteca: " + ruta)
	var leida := Piezas.leer(ruta)
	_comprobar(leida["ok"] and leida["pieza"] == JSON.parse_string(JSON.stringify(pieza)), "leerla de nuevo")
	var lista := Piezas.listar(carpeta)
	_comprobar(lista.size() == 1 and lista[0]["nombre"] == "Cofre con llave" and lista[0]["tipos"].has("cofre"), "aparece en la lista de la biblioteca")
	var f := FileAccess.open(carpeta + "/rota.pieza", FileAccess.WRITE)
	f.store_string("{no es json")
	f.close()
	_comprobar(Piezas.listar(carpeta).size() == 1 and not Piezas.leer(carpeta + "/rota.pieza")["ok"], "una pieza rota no aparece")
	for a in DirAccess.get_files_at(carpeta):
		DirAccess.remove_absolute(carpeta + "/" + a)
	DirAccess.remove_absolute(carpeta)
	await _probar_editor()
	print("RESULTADO: %s (%d fallos)" % ["TODO BIEN" if _fallos == 0 else "HAY FALLOS", _fallos])
	quit(_fallos)


## En el editor: «Guardar como pieza» en un mundo y la Biblioteca la mete en otro (con su modelo), en un paso.
func _probar_editor() -> void:
	print("En el editor:")
	var sufijo := str(Time.get_ticks_usec() % 100000)
	var editor := Editor.new()
	root.add_child(editor)
	await process_frame
	editor._check_proyecto.button_pressed = false
	editor.carpeta_piezas = "user://prueba_piezas_editor_" + sufijo
	editor.nuevo_mundo("piezas_a_" + sufijo)
	var recurso: String = editor.recurso_de_biblioteca("pino")
	_comprobar(recurso != "", "el mundo A tiene un modelo propio")
	_comprobar(editor.poner_seccion("tipos_entidad", {"arbol_magico": {"nombre": "Árbol mágico",
		"componentes": {"modelo": {"recurso": recurso}}, "codigo": {"usar": "mensaje(\"Brilla\")"}}}), "y un tipo de entidad que lo usa")
	var panel: Node = editor.panel_juego
	panel.refrescar()
	(panel._secciones["tipos_entidad"]["lista"] as ItemList).select(0)
	panel._mostrar("tipos_entidad")
	var ruta: String = panel.guardar_como_pieza()
	_comprobar(ruta != "" and FileAccess.file_exists(ruta), "«Guardar como pieza» escribe el archivo: " + ruta)
	_comprobar(Piezas.listar(editor.carpeta_piezas).size() == 1, "y aparece en «Mis piezas»")
	editor.nuevo_mundo("piezas_b_" + sufijo)
	_comprobar(not editor.datos.has("tipos_entidad"), "el mundo B empieza sin tipos")
	var tipos: Array = editor.importar_pieza(ruta)
	_comprobar(tipos == ["arbol_magico"] and editor.datos["tipos_entidad"]["arbol_magico"]["nombre"] == "Árbol mágico",
		"importarla trae el tipo " + str(editor.ultimo_error))
	var archivo: String = editor.datos.get("recursos", {}).get(recurso, {}).get("archivo", "")
	_comprobar(archivo != "" and FileAccess.file_exists("%s/%s" % [editor.carpeta_recursos(), archivo]), "y el modelo, con su archivo")
	_comprobar(editor.tipo_entidad == "arbol_magico" and editor.herramienta == Editor.Herramienta.ENTIDAD, "y deja lista la herramienta Entidad")
	_comprobar(editor.colocar_entidad("arbol_magico", Vector3(2, 0, 2)), "se puede poner en el mundo")
	_comprobar(editor.guardar(false) == "" and Mundo.validar(Mundo.cargar("piezas_b_" + sufijo)) == "", "el mundo B se guarda y es válido")
	editor.deshacer()
	_comprobar(editor.deshacer() and not editor.datos.has("tipos_entidad") and not editor.datos.has("recursos"), "Ctrl+Z quita toda la pieza de una vez")
	var mala := editor.carpeta_piezas + "/mala.pieza"
	var f := FileAccess.open(mala, FileAccess.WRITE)
	f.store_string("{\"formato\": \"otra\"}")
	f.close()
	_comprobar(editor.importar_pieza(mala).is_empty() and str(editor.ultimo_error).contains("no es una pieza"), "un archivo que no es pieza se rechaza")
	editor.queue_free()
	var carpeta_piezas: String = editor.carpeta_piezas
	for id: String in ["piezas_a_" + sufijo, "piezas_b_" + sufijo]:
		DirAccess.remove_absolute(Mundo.ruta_de(id))
		var carpeta: String = "user://mundos/" + id
		for a in DirAccess.get_files_at(carpeta):
			DirAccess.remove_absolute(carpeta + "/" + a)
		DirAccess.remove_absolute(carpeta)
	for a in DirAccess.get_files_at(carpeta_piezas):
		DirAccess.remove_absolute(carpeta_piezas + "/" + a)
	DirAccess.remove_absolute(carpeta_piezas)
