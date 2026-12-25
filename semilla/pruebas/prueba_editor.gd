extends SceneTree
## Prueba automática del editor de mundos (sin ventana):
##   godot --path . --headless -s res://pruebas/prueba_editor.gd
## Crea un mundo con la API del editor, lo guarda en la carpeta del usuario,
## lo vuelve a cargar con el mismo código que usa el juego y revisa el resultado.
## También prueba las operaciones de la edición colaborativa (editor/operaciones.gd):
## deshacer por creador, rechazo de operaciones inválidas y copias idénticas.

const Editor = preload("res://editor/editor.gd")
const Mundo = preload("res://core/mundo.gd")
const Codigo = preload("res://core/codigo.gd")
const Operaciones = preload("res://editor/operaciones.gd")

const ID := "prueba_editor"

const TerrenoMundo = preload("res://core/terreno.gd")
var _fallos := 0


func _initialize() -> void:
	_probar.call_deferred()


func _comprobar(condicion: bool, descripcion: String) -> void:
	print(("  OK    " if condicion else "  FALLO ") + descripcion)
	if not condicion:
		_fallos += 1


func _probar() -> void:
	var editor := Editor.new()
	root.add_child(editor)
	await process_frame

	editor.nuevo_mundo(ID)
	_comprobar(editor.datos["bloques"].size() == 1, "un mundo nuevo trae el suelo")

	editor.colocar_bloque(Vector3(2, 0.5, 2))
	editor.tamano_bloque = Vector3(1, 3, 1)
	editor.giro = 45.0
	editor.colocar_bloque(Vector3(-4, 1.5, 0))
	_comprobar(editor.datos["bloques"].size() == 3, "colocar dos bloques")
	_comprobar(editor.datos["bloques"][2]["tam"] == [1.0, 3.0, 1.0] and editor.datos["bloques"][2]["giro"] == 45.0,
		"el bloque guarda tamaño y giro")

	_comprobar(editor.deshacer() and editor.datos["bloques"].size() == 2, "Ctrl+Z deshace el último bloque")

	_comprobar(editor.colocar_enemigo("lobo", Vector3(5, 1, 5)), "colocar un enemigo del catálogo")
	_comprobar(editor.datos["tipos_enemigo"].has("lobo"), "el tipo 'lobo' se copia al mundo")
	_comprobar(not editor.colocar_enemigo("dragon_inexistente", Vector3.ZERO), "rechaza un tipo inexistente")
	editor.colocar_enemigo("limo", Vector3(-6, 1, 6))

	_comprobar(not editor.colocar_portal(Vector3(0, 0, 12), "", ""), "rechaza un portal sin destino")
	_comprobar(editor.colocar_portal(Vector3(0, 0, 12), "Inicio", "Volver a la pradera"), "colocar un portal")
	_comprobar(editor.datos["portales"][0]["destino"] == "inicio", "el destino se guarda en minúsculas")

	editor.poner_aparicion(Vector3(-3, 0, -3))
	_comprobar(editor.datos["aparicion"]["centro"] == [-3.0, 1.0, -3.0], "mover el punto de aparición")

	_comprobar(editor.borrar_en(Vector3(-6, 1, 6), null) == "enemigo", "borrar el enemigo bajo el cursor")
	_comprobar(editor.datos["enemigos"].size() == 1, "queda un enemigo")
	_comprobar(editor.borrar_en(Vector3(50, 0, 50), null) == "", "borrar en un lugar vacío no hace nada")

	await _probar_panel_juego(editor)

	editor.id_mundo = "Nombre Malo"
	_comprobar(editor.guardar(false) != "", "rechaza un nombre de archivo con espacios")
	editor.id_mundo = ID
	editor.datos["nombre"] = "Mundo de prueba del editor"
	var error: String = editor.guardar(false)
	_comprobar(error == "", "guardar en la carpeta del usuario " + error)

	var texto := FileAccess.get_file_as_string(Mundo.ruta_de(ID))
	_comprobar(texto.contains("\"version\": %d," % Mundo.VERSION) and not texto.contains("30.0"),
		"los números enteros se guardan sin decimales")

	var cargado := Mundo.cargar(ID)
	_comprobar(not cargado.is_empty(), "el juego puede cargar el mundo guardado")
	_comprobar(cargado.get("nombre") == "Mundo de prueba del editor", "conserva el nombre")
	_comprobar(cargado["bloques"].size() == 2 and cargado["enemigos"].size() == 1 and cargado["portales"].size() == 1,
		"conserva bloques, enemigos y portales")
	_comprobar(Mundo.listar().has(ID), "aparece en la lista de mundos del menú")
	_comprobar(not texto.contains("_id"), "los identificadores de edición no se guardan en el .seed")
	_comprobar(cargado.get("misiones", {}).get("mision_1", {}).get("nombre") == "Cazar lobos"
		and cargado.get("npcs", []).size() == 1 and cargado["npcs"][0].get("misiones") == ["mision_1"]
		and cargado.get("reglas", {}).get("movimiento", {}).get("velocidad") == 8
		and cargado.get("eventos", []).size() == 1 and cargado.get("objetos", {}).has("objeto_1"),
		"guarda lo hecho en el panel (NPC, misión, objeto, reglas y evento)")

	_probar_operaciones()
	await _probar_seleccion()
	await _probar_modelos()
	await _probar_rehacer_y_lotes()
	await _probar_gizmo()
	await _probar_varios()
	await _probar_terreno()
	await _probar_mecanicas()
	await _probar_autoguardado()
	await _probar_tutorial()
	await _probar_logica()
	await _probar_entidades()
	await _probar_codigo_entidad()
	await _probar_editor_entidades_s24()

	print("RESULTADO: %s (%d fallos)" % ["TODO BIEN" if _fallos == 0 else "HAY FALLOS", _fallos])
	quit(_fallos)


## Herramienta Seleccionar, Jerarquía e Inspector: elegir, cambiar, mover,
## duplicar y borrar objetos ya colocados (con deshacer).
func _probar_seleccion() -> void:
	var editor := Editor.new()
	root.add_child(editor)
	await process_frame
	editor.nuevo_mundo("prueba_seleccion")
	editor.tamano_bloque = Vector3(2, 1, 2)
	editor.giro = 0.0
	editor.colocar_bloque(Vector3(4, 0.5, 0))
	editor.colocar_enemigo("limo", Vector3(-4, 1, 0))
	editor.colocar_npc(Vector3(0, 0, 6))
	var bloque: Dictionary = editor.datos["bloques"][1]
	var cual: Dictionary = editor.buscar_en(Vector3(-4, 0.5, 0), null)
	_comprobar(cual.get("lista") == "enemigos", "buscar_en encuentra el enemigo bajo el cursor")
	_comprobar(editor.buscar_en(Vector3(0, 0, 6), null).get("lista") == "npcs", "y el NPC")
	_comprobar(editor.seleccionar("bloques", str(bloque["_id"])), "seleccionar un bloque")
	_comprobar(editor.elemento_seleccionado().get("tam") == [2.0, 1.0, 2.0] and not editor.elemento_seleccionado().has("_id"),
		"el Inspector ve sus datos (sin el _id de edición)")
	_comprobar(editor.cambiar_seleccion({"color": "#ff0000", "tam": [3, 2, 3], "id": "puerta"}), "cambiar color, tamaño y nombre")
	bloque = editor.datos["bloques"][1]
	_comprobar(bloque["color"] == "#ff0000" and bloque["tam"] == [3.0, 2.0, 3.0] and bloque.get("id") == "puerta",
		"el bloque cambia en su sitio (y conserva su nombre para los eventos)")
	_comprobar(not editor.cambiar_seleccion({"tam": [0, 1, 1]}) and editor.ultimo_error != "", "rechaza un tamaño imposible")
	_comprobar(editor.mover_seleccion(Vector3(1, 0, -2)) and editor.datos["bloques"][1]["pos"] == [5.0, 0.5, -2.0], "mover lo seleccionado")
	_comprobar(editor.deshacer() and editor.datos["bloques"][1]["pos"] == [4.0, 0.5, 0.0], "deshacer el movimiento")
	_comprobar(editor.duplicar_seleccion() and editor.datos["bloques"].size() == 3, "duplicar el bloque")
	var copia: Dictionary = editor.datos["bloques"][2]
	_comprobar(copia["pos"] == [7.0, 0.5, 0.0] and copia["color"] == "#ff0000" and not copia.has("id"),
		"la copia queda al lado, igual pero sin el nombre único")
	_comprobar(editor.seleccion.get("id") == str(copia["_id"]), "y queda seleccionada")
	_comprobar(editor.borrar_seleccion() and editor.datos["bloques"].size() == 2 and editor.seleccion.is_empty(), "borrar lo seleccionado")
	var enemigo: Dictionary = editor.datos["enemigos"][0]
	editor.seleccionar("enemigos", str(enemigo["_id"]))
	_comprobar(editor.cambiar_seleccion({"tipo": "golem"}) and editor.datos["tipos_enemigo"].has("golem"),
		"cambiar el tipo de un enemigo trae el tipo nuevo del catálogo")
	_comprobar(editor.deshacer() and editor.datos["enemigos"][0]["tipo"] == "limo" and not editor.datos["tipos_enemigo"].has("golem"),
		"y deshacerlo lo quita")
	_comprobar(editor.seleccionar("npcs", "npc_1") and editor.cambiar_seleccion({"nombre": "Herrera", "pos": [1, 0, 6]}),
		"cambiar un NPC desde el Inspector")
	_comprobar(editor.datos["npcs"][0]["nombre"] == "Herrera" and editor.datos["npcs"][0]["pos"] == [1.0, 0.0, 6.0], "el NPC cambia")
	_comprobar(editor.seleccionar("aparicion", "") and editor.mover_seleccion(Vector3(2, 0, 0))
		and editor.datos["aparicion"]["centro"] == [2.0, 1.0, 0.0], "mover la aparición")
	_comprobar(not editor.seleccionar("bloques", "no_existe") and editor.seleccion.is_empty(), "no selecciona algo que no existe")
	editor.seleccionar("bloques", str(editor.datos["bloques"][1]["_id"]))
	editor.deshacer()  # aparición
	editor.deshacer()  # NPC
	editor.deshacer()  # borrar la copia
	editor.deshacer()  # duplicar
	editor.deshacer()  # cambiar color/tamaño/nombre
	editor.deshacer()  # colocar NPC
	editor.deshacer()  # colocar enemigo
	editor.deshacer()  # colocar bloque
	_comprobar(editor.datos["bloques"].size() == 1 and editor.seleccion.is_empty(),
		"al deshacer hasta borrar lo seleccionado, la selección se vacía")
	editor.queue_free()


## Biblioteca de modelos 3D y modelos propios (.glb): ponerlos, cambiarlos, guardarlos.
func _probar_modelos() -> void:
	const ModelosBiblioteca = preload("res://editor/modelos_biblioteca.gd")
	const Recursos = preload("res://core/recursos.gd")
	var id := "prueba_modelos_" + str(Time.get_ticks_usec() % 100000)
	var editor := Editor.new()
	root.add_child(editor)
	await process_frame
	editor._check_proyecto.button_pressed = false  # en la carpeta del usuario, no en el proyecto
	editor.nuevo_mundo(id)
	var carpeta: String = editor.carpeta_recursos()
	for modelo in ModelosBiblioteca.CATALOGO:
		var bytes := ModelosBiblioteca.a_glb(modelo)
		if not Recursos.validar("modelo", "glb", bytes)["ok"]:
			_comprobar(false, "el modelo «%s» de la Biblioteca pasa la revisión" % modelo)
	_comprobar(true, "los %d modelos de la Biblioteca se generan y pasan la revisión del servidor" % ModelosBiblioteca.CATALOGO.size())
	_comprobar(editor.colocar_modelo("biblioteca:pino", Vector3(3, 0, 3)), "poner un pino de la Biblioteca")
	_comprobar(editor.datos.get("recursos", {}).get("pino", {}).get("archivo") == "pino.glb"
		and FileAccess.file_exists(carpeta + "/pino.glb"), "su .glb queda en la carpeta del mundo y se declara")
	editor.giro = 90.0
	editor.escala_modelo = 2.0
	_comprobar(editor.colocar_modelo("biblioteca:pino", Vector3(-3, 0, 3)) and editor.datos["recursos"].size() == 1,
		"un segundo pino reutiliza el mismo archivo")
	var segundo: Dictionary = editor.datos["modelos"][1]
	_comprobar(segundo.get("giro") == 90.0 and segundo.get("escala") == 2.0 and segundo.get("solido") == true, "con su giro, escala y sólido")
	editor.giro = 0.0
	editor.escala_modelo = 1.0
	var ajeno := "user://prueba_modelo_propio.glb"
	var f := FileAccess.open(ajeno, FileAccess.WRITE)
	f.store_buffer(ModelosBiblioteca.a_glb("casa"))
	f.close()
	var nombre: String = editor.importar_modelo(ProjectSettings.globalize_path(ajeno))
	_comprobar(nombre == "prueba_modelo_propio" and FileAccess.file_exists(carpeta + "/prueba_modelo_propio.glb"), "importar un .glb propio")
	f = FileAccess.open(ajeno, FileAccess.WRITE)
	f.store_string("esto no es un modelo")
	f.close()
	_comprobar(editor.importar_modelo(ProjectSettings.globalize_path(ajeno)) == "", "rechaza un archivo que no es un modelo válido")
	DirAccess.remove_absolute(ajeno)
	_comprobar(editor.colocar_modelo(nombre, Vector3(0, 0, -6)), "poner el modelo importado")
	_comprobar(editor.seleccionar("modelos", str(editor.datos["modelos"][2]["_id"]))
		and editor.cambiar_seleccion({"escala": 1.5, "solido": null}), "cambiar un modelo desde el Inspector")
	_comprobar(editor.datos["modelos"][2].get("escala") == 1.5 and not editor.datos["modelos"][2].has("solido"), "el modelo cambia")
	_comprobar(not editor.cambiar_seleccion({"recurso": "no_existe"}), "no deja usar un recurso que no existe")
	_comprobar(editor.duplicar_seleccion() and editor.datos["modelos"].size() == 4, "duplicar un modelo")
	_comprobar(editor.modelos_del_mundo().size() == 2, "la Biblioteca lista los modelos del mundo")
	var error: String = editor.guardar(false)
	_comprobar(error == "", "guardar el mundo con modelos " + error)
	var ruta := Mundo.ruta_de(id)
	var leidos := Recursos.leer_del_mundo(ruta, Mundo.cargar(id))
	_comprobar(leidos["ok"] and leidos["recursos"].size() == 2, "el servidor lee y acepta sus modelos")
	_comprobar(not FileAccess.get_file_as_string(ruta).contains("\"modelos\": []"), "el .seed no lleva listas vacías")
	editor.queue_free()
	for archivo in DirAccess.get_files_at(carpeta):
		DirAccess.remove_absolute(carpeta + "/" + archivo)
	DirAccess.remove_absolute(carpeta)
	DirAccess.remove_absolute(ruta)


## Rehacer (Ctrl+Y) y la operación «lote» (varios cambios que se deshacen de una vez).
func _probar_rehacer_y_lotes() -> void:
	var editor := Editor.new()
	root.add_child(editor)
	await process_frame
	editor.nuevo_mundo("prueba_rehacer")
	editor.tamano_bloque = Vector3(1, 1, 1)
	editor.giro = 0.0
	editor.colocar_bloque(Vector3(1, 0.5, 0))
	editor.colocar_bloque(Vector3(2, 0.5, 0))
	_comprobar(not editor.rehacer(), "sin nada deshecho, Rehacer no hace nada")
	editor.deshacer()
	editor.deshacer()
	_comprobar(editor.datos["bloques"].size() == 1, "deshacer dos bloques")
	_comprobar(editor.rehacer() and editor.rehacer() and editor.datos["bloques"].size() == 3, "rehacer los dos")
	_comprobar(editor.datos["bloques"][2]["pos"] == [2.0, 0.5, 0.0], "en su orden y lugar")
	editor.deshacer()
	editor.colocar_bloque(Vector3(5, 0.5, 0))
	_comprobar(not editor.rehacer(), "un cambio nuevo borra lo que se podía rehacer")
	var b1: String = editor.datos["bloques"][1]["_id"]
	var b2: String = editor.datos["bloques"][2]["_id"]
	var lote := {"op": "lote", "ops": [
		{"op": "cambiar", "lista": "bloques", "id": b1, "elemento": {"pos": [1, 3, 0], "tam": [1, 1, 1], "color": "#ff0000"}},
		{"op": "cambiar", "lista": "bloques", "id": b2, "elemento": {"pos": [5, 3, 0], "tam": [1, 1, 1], "color": "#ff0000"}},
		{"op": "agregar", "lista": "enemigos", "elemento": {"tipo": "lobo", "pos": [0, 1, 4]}}]}
	_comprobar(editor._enviar(lote), "aplicar un lote de tres cambios")
	_comprobar(editor.datos["bloques"][1]["pos"] == [1.0, 3.0, 0.0] and editor.datos["bloques"][2]["pos"] == [5.0, 3.0, 0.0]
		and editor.datos["enemigos"].size() == 1 and editor.datos["tipos_enemigo"].has("lobo"), "los tres cambios quedan hechos")
	_comprobar(editor.deshacer() and editor.datos["bloques"][1]["pos"] == [1.0, 0.5, 0.0] and editor.datos["enemigos"].is_empty()
		and not editor.datos["tipos_enemigo"].has("lobo"), "un solo Ctrl+Z deshace el lote entero")
	_comprobar(editor.rehacer() and editor.datos["enemigos"].size() == 1, "y Ctrl+Y lo rehace entero")
	var malo := {"op": "lote", "ops": [
		{"op": "cambiar", "lista": "bloques", "id": b1, "elemento": {"pos": [9, 9, 9], "tam": [1, 1, 1], "color": "#00ff00"}},
		{"op": "borrar", "lista": "bloques", "id": "no_existe"}]}
	_comprobar(not editor._enviar(malo) and editor.datos["bloques"][1]["pos"] == [1.0, 3.0, 0.0],
		"un lote con una parte imposible no cambia nada")
	_comprobar(not editor._enviar({"op": "lote", "ops": [{"op": "lote", "ops": []}]}), "no deja meter un lote dentro de otro")
	editor.queue_free()


## Flechas 3D: apuntar a un asa (con un rayo, como el ratón) y arrastrarla.
func _probar_gizmo() -> void:
	var editor := Editor.new()
	root.add_child(editor)
	await process_frame
	editor.nuevo_mundo("prueba_gizmo")
	editor.tamano_bloque = Vector3(2, 2, 2)
	editor.giro = 0.0
	editor.colocar_bloque(Vector3(0, 1, 0))
	editor.seleccionar("bloques", str(editor.datos["bloques"][1]["_id"]))
	editor._pivote.position = Vector3.ZERO
	await process_frame
	await process_frame
	var gizmo: Node3D = editor._gizmo
	var camara: Camera3D = editor._camara
	var ojo := camara.global_position
	var arrastrar := func(desde: Vector3, hasta: Vector3) -> String:
		var asa: String = gizmo.asa_bajo(ojo, (desde - ojo).normalized())
		if asa == "":
			return ""
		gizmo.empezar(asa, editor._valores_gizmo(), ojo, (desde - ojo).normalized())
		editor._vista_gizmo = gizmo.mover(ojo, (hasta - ojo).normalized(), false)
		editor._soltar_gizmo()
		return asa
	_comprobar(gizmo.visible, "con algo seleccionado se ven las flechas")
	var c := gizmo.global_position
	var s := gizmo.scale.x
	_comprobar(arrastrar.call(c + Vector3.RIGHT * 0.8 * s, c + Vector3.RIGHT * (0.8 * s + 3.0)) == "x"
		and editor.datos["bloques"][1]["pos"] == [3.0, 1.0, 0.0], "arrastrar la flecha roja mueve en X (en pasos de 0,25)")
	await process_frame
	c = gizmo.global_position
	s = gizmo.scale.x
	_comprobar(arrastrar.call(c + Vector3.UP * 0.8 * s, c + Vector3.UP * (0.8 * s + 1.0)) == "y"
		and editor.datos["bloques"][1]["pos"] == [3.0, 2.0, 0.0], "la flecha verde sube")
	editor.poner_modo_gizmo("girar")
	await process_frame
	c = gizmo.global_position
	s = gizmo.scale.x
	_comprobar(arrastrar.call(c + Vector3.BACK * 0.95 * s, c + Vector3.RIGHT * 0.95 * s) == "anillo"
		and editor.datos["bloques"][1].get("giro") == 90.0, "el anillo gira 90°")
	editor.poner_modo_gizmo("escalar")
	await process_frame
	c = gizmo.global_position
	s = gizmo.scale.x
	var eje: Vector3 = gizmo.global_transform.basis.orthonormalized() * Vector3.BACK
	_comprobar(arrastrar.call(c + eje * 0.88 * s, c + eje * (0.88 * s + 0.5)) == "z_escala"
		and editor.datos["bloques"][1]["tam"] == [2.0, 2.0, 3.0], "el cubo azul agranda el bloque en su eje (a los dos lados)")
	_comprobar(editor.deshacer() and editor.deshacer() and editor.deshacer() and editor.deshacer()
		and editor.datos["bloques"][1]["pos"] == [0.0, 1.0, 0.0] and editor.datos["bloques"][1]["tam"] == [2.0, 2.0, 2.0],
		"cada arrastre es un paso de Ctrl+Z")
	_comprobar(gizmo.asa_bajo(ojo, (c + Vector3(40, 0, 40) - ojo).normalized()) == "", "apuntar lejos no toma ninguna flecha")
	editor.seleccionar("", "")
	await process_frame
	_comprobar(not gizmo.visible, "sin selección no hay flechas")
	editor.queue_free()


## Selección múltiple (Shift+clic), mover y duplicar en grupo, copiar, cortar y pegar.
func _probar_varios() -> void:
	var editor := Editor.new()
	root.add_child(editor)
	await process_frame
	editor.nuevo_mundo("prueba_varios")
	editor.tamano_bloque = Vector3(1, 1, 1)
	editor.giro = 0.0
	editor.colocar_bloque(Vector3(0, 0.5, 0))
	editor.colocar_bloque(Vector3(2, 0.5, 0))
	editor.colocar_enemigo("limo", Vector3(4, 1, 0))
	var b1: String = editor.datos["bloques"][1]["_id"]
	var b2: String = editor.datos["bloques"][2]["_id"]
	var en: String = editor.datos["enemigos"][0]["_id"]
	editor.seleccionar("bloques", b1)
	editor.alternar_seleccion("bloques", b2)
	editor.alternar_seleccion("enemigos", en)
	_comprobar(editor.seleccionados().size() == 3 and editor.seleccion == {"lista": "enemigos", "id": en},
		"Shift+clic agrega objetos (el último queda como principal)")
	editor.alternar_seleccion("bloques", b2)
	_comprobar(editor.seleccionados().size() == 2, "Shift+clic sobre uno ya elegido lo quita")
	editor.alternar_seleccion("bloques", b2)
	_comprobar(editor.mover_seleccion(Vector3(0, 0, 3)), "mover los tres juntos")
	_comprobar(editor.datos["bloques"][1]["pos"] == [0.0, 0.5, 3.0] and editor.datos["bloques"][2]["pos"] == [2.0, 0.5, 3.0]
		and editor.datos["enemigos"][0]["pos"] == [4.0, 1.0, 3.0], "los tres se movieron")
	_comprobar(editor.deshacer() and editor.datos["bloques"][1]["pos"] == [0.0, 0.5, 0.0]
		and editor.datos["enemigos"][0]["pos"] == [4.0, 1.0, 0.0], "un solo Ctrl+Z los devuelve a todos")
	_comprobar(editor.duplicar_seleccion() and editor.datos["bloques"].size() == 5 and editor.datos["enemigos"].size() == 2,
		"Ctrl+D duplica el grupo entero")
	_comprobar(editor.seleccionados().size() == 3 and editor.datos["bloques"][3]["pos"][0] > 4.0, "la copia queda al lado y seleccionada")
	_comprobar(editor.deshacer() and editor.datos["bloques"].size() == 3, "y se deshace de una vez")
	editor.seleccionar("bloques", b1)
	editor.alternar_seleccion("bloques", b2)
	_comprobar(editor.copiar() == 2, "Ctrl+C copia dos bloques")
	editor.cursor_fijo = Vector3(10, 0, 10)
	editor._actualizar_cursor()
	_comprobar(editor.pegar() and editor.datos["bloques"].size() == 5, "Ctrl+V los pega")
	var pegados := [editor.datos["bloques"][3]["pos"], editor.datos["bloques"][4]["pos"]]
	_comprobar(pegados.has([9.0, 0.5, 10.0]) and pegados.has([11.0, 0.5, 10.0]),
		"centrados donde está el ratón y a la misma altura")
	_comprobar(editor.cortar() and editor.datos["bloques"].size() == 3, "Ctrl+X corta lo pegado")
	_comprobar(editor.pegar() and editor.datos["bloques"].size() == 5, "y se puede volver a pegar")
	# Pegar en otro mundo: un modelo cuyo archivo ese mundo no tiene, no se pega.
	editor._portapapeles = {"semilla_portapapeles": 1, "elementos": [
		{"lista": "modelos", "elemento": {"recurso": "no_esta", "pos": [0, 0, 0]}},
		{"lista": "bloques", "elemento": {"pos": [0, 0.5, 0], "tam": [1, 1, 1], "color": "#123456"}}]}
	_comprobar(editor.pegar() and editor.datos["bloques"].size() == 6 and editor.datos.get("modelos", []).is_empty(),
		"al pegar de otro mundo, los modelos que este no tiene se omiten")
	editor.cursor_fijo = null
	editor.seleccionar("bloques", b1)
	editor.alternar_seleccion("bloques", b2)
	_comprobar(editor.borrar_seleccion() and editor.datos["bloques"].size() == 4 and editor.seleccionados().is_empty(),
		"Supr borra todos los seleccionados")
	_comprobar(editor.deshacer() and editor.datos["bloques"].size() == 6, "y se recuperan con un Ctrl+Z")
	editor.seleccionar_varios([{"lista": "bloques", "id": b1}, {"lista": "aparicion", "id": ""}])
	_comprobar(editor.seleccionados() == [{"lista": "bloques", "id": b1}], "la aparición no entra en una selección de varios")
	editor.queue_free()


## Terreno: crearlo, esculpirlo con los pinceles (un trazo = un Ctrl+Z) y quitarlo.
func _probar_terreno() -> void:
	var editor := Editor.new()
	root.add_child(editor)
	await process_frame
	editor.nuevo_mundo("prueba_terreno")
	_comprobar(not editor.pintar_trazo(Vector3.ZERO, 0.5), "sin terreno no se puede esculpir")
	_comprobar(editor.crear_terreno(32, 1.0) and editor.datos["terreno"]["celdas"] == 32, "crear un terreno plano de 32 × 32 m")
	var t: Dictionary = editor.datos["terreno"]
	var altura := func(x: float, z: float) -> float: return TerrenoMundo.altura_en(t, TerrenoMundo.alturas_de(t), x, z)
	editor.pincel = "subir"
	editor.radio_pincel = 4.0
	editor.fuerza_pincel = 4.0
	_comprobar(editor.pintar_trazo(Vector3(2, 0, 2), 1.0), "un trazo de «Subir»")
	_comprobar(altura.call(2, 2) > 3.5 and altura.call(2, 2) <= 4.01 and altura.call(5, 2) > 0.0 and altura.call(5, 2) < altura.call(2, 2)
		and altura.call(10, 10) == 0.0, "sube más en el centro que en el borde, y nada fuera del radio")
	_comprobar(editor.deshacer() and altura.call(2, 2) == 0.0, "un Ctrl+Z deshace el trazo entero")
	_comprobar(editor.rehacer() and altura.call(2, 2) > 3.5, "y Ctrl+Y lo rehace")
	editor.pincel = "suavizar"
	var antes: float = altura.call(2, 2)
	editor.pintar_trazo(Vector3(2, 0, 2), 1.0)
	_comprobar(altura.call(2, 2) < antes, "«Suavizar» baja los picos")
	editor.pincel = "aplanar"
	editor.radio_pincel = 2.0
	editor.pintar_trazo(Vector3(-8, 0, -8), 2.0)
	_comprobar(absf(altura.call(-8, -8)) < 0.01, "«Aplanar» deja la altura de donde empezó el trazo")
	editor.pincel = "bajar"
	editor.pintar_trazo(Vector3(-10, 0, 8), 0.5)
	_comprobar(altura.call(-10, 8) < 0.0, "«Bajar» hace un pozo")
	_comprobar(Mundo.validar(editor.datos) == "", "el mundo con terreno es válido")
	_comprobar(not editor._enviar({"op": "alturas", "cambios": [[99999, 1.0]]}), "rechaza un punto fuera del terreno")
	_comprobar(not editor._enviar({"op": "alturas", "cambios": [[0, 500.0]]}), "rechaza una altura imposible")
	_comprobar(editor.quitar_terreno() and not editor.datos.has("terreno"), "quitar el terreno")
	_comprobar(editor.deshacer() and editor.datos.get("terreno", {}).get("alturas", []).size() == 33 * 33, "y Ctrl+Z lo devuelve esculpido")
	editor.queue_free()


## El motor de operaciones que usa el anfitrión de una sesión de edición.
## Panel «Juego del mundo»: lo que hace de un mundo un juego, con el ratón.
func _campo(panel: Node, clave: String, id: String) -> Control:
	for c in panel._secciones[clave]["campos"]:
		if c["id"] == id:
			return c["control"]
	return null


func _probar_panel_juego(editor: Node) -> void:
	var panel: Node = editor.panel_juego
	_comprobar(panel != null, "el editor tiene el panel «Juego del mundo»")
	_comprobar(editor.colocar_npc(Vector3(2, 0, 2)) and editor.datos["npcs"].size() == 1, "colocar un NPC con la herramienta")
	_comprobar(panel.nueva_entrada("misiones") and editor.datos["misiones"].has("mision_1"), "crear una misión nueva")
	_campo(panel, "misiones", "nombre").text = "Cazar lobos"
	_campo(panel, "misiones", "cantidad").value = 5
	_comprobar(panel.guardar_entrada("misiones"), "guardar la misión editada")
	var m: Dictionary = editor.datos["misiones"]["mision_1"]
	_comprobar(m["nombre"] == "Cazar lobos" and int(m["cantidad"]) == 5 and m["tipo"] == "derrotar"
		and editor.datos["tipos_enemigo"].has(m["objetivo"]), "la misión pide derrotar a un enemigo del mundo")
	panel.refrescar()
	(panel._secciones["npcs"]["lista"] as ItemList).select(0)
	panel._mostrar("npcs")
	_campo(panel, "npcs", "nombre").text = "Anciana Kaede"
	_campo(panel, "npcs", "dialogo").text = "¡Hola!\nLos lobos rondan el bosque."
	for caja in _campo(panel, "npcs", "misiones").get_children():
		if caja is CheckBox and caja.text == "mision_1":
			caja.button_pressed = true
	_comprobar(panel.guardar_entrada("npcs"), "guardar el NPC")
	var npc: Dictionary = editor.datos["npcs"][0]
	_comprobar(npc["nombre"] == "Anciana Kaede" and npc["dialogo"].size() == 2 and npc["misiones"] == ["mision_1"]
		and npc.has("pos"), "el NPC da la misión y conserva su sitio")
	_comprobar(panel.nueva_entrada("objetos") and editor.datos["objetos"].has("objeto_1"), "crear un objeto propio")
	panel._reglas["movimiento.velocidad"].value = 8
	_comprobar(panel.guardar_reglas() and editor.datos["reglas"]["movimiento"]["velocidad"] == 8
		and int(editor.datos["version"]) == 2, "cambiar las reglas (el mundo pasa a la versión 2)")
	panel._reglas["formulas.danio"].text = "atacante.ataque +"
	_comprobar(not panel.guardar_reglas() and editor.ultimo_error != "", "una fórmula mal escrita se rechaza y se dice por qué")
	panel._reglas["formulas.danio"].text = "max(1, atacante.ataque - objetivo.defensa)"
	_comprobar(panel.nuevo_evento() and editor.datos["eventos"].size() == 1, "crear un evento")
	_comprobar(panel.accion_de("dar_objeto", "pocion", "2") == {"dar_objeto": "pocion", "cantidad": 2}
		and panel.accion_de("teletransportar", "1, 2, 3", "") == {"teletransportar": [1.0, 2.0, 3.0]},
		"las acciones del evento se arman desde sus casillas")
	editor.datos["misiones"]["mision_1"]["objetivo"] = "lobo"
	_comprobar(editor.poner_seccion("misiones", {"rota": {"tipo": "derrotar", "objetivo": "dragon"}}) == false,
		"una misión imposible no se aplica (revisión del mundo)")
	var antes: int = editor.datos["eventos"].size()
	editor.poner_seccion("eventos", null)
	_comprobar(not editor.datos.has("eventos") and editor.deshacer() and editor.datos["eventos"].size() == antes,
		"Ctrl+Z deshace un cambio del panel")


func _probar_operaciones() -> void:
	print("Operaciones de edición colaborativa:")
	var inicial := Mundo.cargar("res://pruebas/arena_a.seed")
	var motor := Operaciones.new()
	motor.reiniciar(inicial.duplicate(true))
	# Un invitado arranca con la copia que manda el anfitrión (con sus "_id").
	var invitado: Dictionary = motor.datos.duplicate(true)
	var repartidas := []
	var procesar := func(op: Dictionary, autor: int) -> Dictionary:
		var r: Dictionary = motor.procesar(op, autor)
		if r.has("op"):
			repartidas.append(r["op"])
		return r
	var deshacer := func(autor: int) -> Dictionary:
		var r: Dictionary = motor.deshacer(autor)
		if r.has("op"):
			repartidas.append(r["op"])
		return r
	var bloques_al_inicio: int = motor.datos["bloques"].size()
	var bloque := func(x: float) -> Dictionary:
		return {"op": "agregar", "lista": "bloques", "elemento": {"pos": [x, 0.5, 5], "tam": [1, 1, 1], "color": "#ff0000"}}

	procesar.call(bloque.call(1.0), 1)
	procesar.call(bloque.call(2.0), 2)
	procesar.call(bloque.call(3.0), 1)
	_comprobar(motor.datos["bloques"].size() == bloques_al_inicio + 3, "dos creadores agregan bloques")
	deshacer.call(2)
	var xs: Array = motor.datos["bloques"].map(func(b: Dictionary) -> float: return b["pos"][0])
	_comprobar(xs.has(1.0) and xs.has(3.0) and not xs.has(2.0), "cada creador deshace solo lo suyo")
	_comprobar(deshacer.call(2).has("error"), "sin cambios propios no hay nada que deshacer")

	# Ana pone un bloque, Beto lo borra: Ana ya no puede deshacer ese bloque.
	var r: Dictionary = procesar.call(bloque.call(9.0), 3)
	var id: String = r["op"]["elemento"]["_id"]
	_comprobar(procesar.call({"op": "borrar", "lista": "bloques", "id": id}, 4).has("op"), "un creador borra el bloque de otro")
	_comprobar(procesar.call({"op": "borrar", "lista": "bloques", "id": id}, 4).has("error"), "borrar dos veces lo mismo se rechaza")
	_comprobar(deshacer.call(3).has("error"), "deshacer algo que otro ya borró se salta")
	# Beto deshace su borrado: el bloque vuelve al mismo lugar de la lista.
	deshacer.call(4)
	_comprobar(Operaciones.buscar(motor.datos["bloques"], id) == bloques_al_inicio + 2, "deshacer un borrado lo devuelve a su lugar")

	r = procesar.call({"op": "agregar", "lista": "enemigos", "elemento": {"tipo": "golem", "pos": [4, 1, 4]}}, 2)
	_comprobar(r.has("op") and motor.datos["tipos_enemigo"].has("golem"), "un enemigo del catálogo trae su tipo")
	deshacer.call(2)
	_comprobar(not motor.datos["tipos_enemigo"].has("golem"), "deshacerlo quita también el tipo que ya nadie usa")
	procesar.call({"op": "cielo", "clave": "arriba", "color": "#112233"}, 1)
	procesar.call({"op": "aparicion", "centro": [5, 1, 5]}, 2)
	procesar.call({"op": "nombre", "texto": "Arena editada"}, 1)

	var invalidas := {
		"posición mal escrita": {"op": "agregar", "lista": "bloques", "elemento": {"pos": [1, 2], "tam": [1, 1, 1]}},
		"posición fuera de los límites": {"op": "agregar", "lista": "bloques", "elemento": {"pos": [1e9, 0, 0], "tam": [1, 1, 1]}},
		"tamaño cero": {"op": "agregar", "lista": "bloques", "elemento": {"pos": [0, 0, 0], "tam": [0, 1, 1]}},
		"color que no es color": {"op": "agregar", "lista": "bloques", "elemento": {"pos": [0, 0, 0], "tam": [1, 1, 1], "color": "rojo"}},
		"tipo de enemigo inexistente": {"op": "agregar", "lista": "enemigos", "elemento": {"tipo": "dragon", "pos": [0, 1, 0]}},
		"portal sin destino válido": {"op": "agregar", "lista": "portales", "elemento": {"pos": [0, 0, 0], "destino": "../../x"}},
		"lista desconocida": {"op": "agregar", "lista": "npcs", "elemento": {"pos": [0, 0, 0]}},
		"operación desconocida": {"op": "borrar_todo"},
		"no es un objeto": "hola",
	}
	var antes := Operaciones.huella(motor.datos)
	for descripcion in invalidas:
		_comprobar(motor.procesar(invalidas[descripcion], 2).has("error"), "se rechaza: " + descripcion)
	_comprobar(Operaciones.huella(motor.datos) == antes, "las operaciones rechazadas no cambian nada")
	var limpia: Dictionary = Operaciones.sanear({"op": "agregar", "lista": "bloques", "elemento":
		{"pos": [0, 0, 0], "tam": [1, 1, 1], "_id": "trampa", "script": "x"}})["op"]
	_comprobar(not limpia["elemento"].has("_id") and not limpia["elemento"].has("script"), "se descartan los campos desconocidos")

	# Si el mundo dejara de ser válido (Mundo.validar), se revierte y se rechaza.
	var lleno := Operaciones.new()
	var datos_llenos: Dictionary = inicial.duplicate(true)
	while datos_llenos["bloques"].size() < Mundo.MAX_BLOQUES:
		datos_llenos["bloques"].append({"pos": [0, 0, 0], "tam": [1, 1, 1]})
	lleno.reiniciar(datos_llenos)
	var resultado := lleno.procesar(bloque.call(1.0), 1)
	_comprobar(resultado.has("error") and str(resultado["error"]).contains("demasiados bloques")
		and lleno.datos["bloques"].size() == Mundo.MAX_BLOQUES, "pasar el máximo de bloques se rechaza y se revierte")

	# El invitado aplica en orden lo que repartió el anfitrión: misma copia exacta.
	var errores := 0
	for op in repartidas:
		if Operaciones.aplicar(invitado, op).has("error"):
			errores += 1
	_comprobar(errores == 0, "el invitado aplica los %d cambios repartidos sin errores" % repartidas.size())
	_comprobar(Operaciones.huella(invitado) == Operaciones.huella(motor.datos), "anfitrión e invitado terminan con el mismo mundo")
	_comprobar(Operaciones.texto_seed(invitado) == Operaciones.texto_seed(motor.datos), "y guardarían el mismo archivo")


## Mecánicas en el editor: piezas de la Biblioteca, el Inspector y «Tipo de juego».
func _probar_mecanicas() -> void:
	var editor := Editor.new()
	root.add_child(editor)
	await process_frame
	editor.nuevo_mundo("prueba_mecanicas")
	var antes: int = editor.datos["bloques"].size()
	editor.usar_pieza({"herramienta": "bloque", "tam": Vector3(4, 2, 4), "color": Color("#3a8fd9"), "mecanica": "agua"})
	_comprobar(editor.colocar_bloque(Vector3(20, 1, 20)), "poner una pieza de agua de la Biblioteca")
	var agua: Dictionary = editor.datos["bloques"][antes]
	_comprobar(agua.get("mecanica") == "agua", "el bloque guarda su mecánica")
	editor.usar_pieza({"herramienta": "bloque", "tam": Vector3(2, 1, 2), "color": Color.WHITE})
	editor.colocar_bloque(Vector3(30, 1, 30))
	_comprobar(not editor.datos["bloques"][antes + 1].has("mecanica"), "una pieza normal no tiene mecánica")
	editor.seleccionar("bloques", str(agua["_id"]))
	_comprobar(editor.cambiar_seleccion({"mecanica": "lava", "danio": 25}), "cambiar a lava con su daño")
	_comprobar(not editor.cambiar_seleccion({"mecanica": "lava", "danio": 99999}), "rechaza un daño fuera de rango")
	_comprobar(not editor.cambiar_seleccion({"mecanica": "magma"}), "rechaza una mecánica que no existe")
	_comprobar(editor.cambiar_seleccion({"mecanica": "viento", "danio": null, "empuje": [0, 20, 0]}), "cambiar a viento con su empuje")
	_comprobar(editor.cambiar_seleccion({"mecanica": null, "empuje": null}) and not editor.elemento_seleccionado().has("mecanica"),
		"quitar la mecánica (vuelve a ser un bloque normal)")
	_comprobar(editor.deshacer() and editor.elemento_seleccionado().get("mecanica") == "viento", "Ctrl+Z devuelve la mecánica")
	# Pestaña «Tipo de juego».
	var panel: Node = editor.panel_juego
	panel.refrescar()
	var vista: OptionButton = panel._juego["vista"]
	for i in vista.item_count:
		if vista.get_item_metadata(i) == "2d":
			vista.select(i)
	panel._juego["gravedad"].value = 3.7
	panel._juego["doble_salto"].button_pressed = true
	panel._juego["ciclo"].button_pressed = true
	_comprobar(panel.guardar_tipo_juego(), "guardar el tipo de juego desde el panel")
	var j: Dictionary = editor.datos.get("juego", {})
	_comprobar(j.get("vista") == "2d" and j.get("camara") == "lateral" and is_equal_approx(float(j["fisica"]["gravedad"]), 3.7)
		and j["fisica"]["doble_salto"] and j["luz"]["ciclo"], "el mundo queda 2D, cámara lateral, gravedad 3.7, doble salto y día y noche")
	_comprobar(editor.deshacer() and not editor.datos.has("juego"), "Ctrl+Z deshace el cambio de tipo de juego")
	_comprobar(not editor.poner_seccion("juego", {"vista": "4d"}), "rechaza un tipo de juego inválido")
	await process_frame


## Autoguardado: copia con cambios, se ofrece al reabrir, se borra al guardar.
func _probar_autoguardado() -> void:
	var id := "autoguardado_" + str(Time.get_ticks_usec() % 100000)
	var editor := Editor.new()
	root.add_child(editor)
	await process_frame
	editor.nuevo_mundo(id)
	_comprobar(not editor.autoguardar(), "sin cambios no se autoguarda")
	editor.colocar_bloque(Vector3(3, 1, 3))
	_comprobar(editor.autoguardar() and FileAccess.file_exists(editor.ruta_autoguardado()), "con cambios se guarda una copia automática")
	var bloques: int = editor.datos["bloques"].size()
	editor.queue_free()   # «el programa se cierra de golpe» sin guardar
	await process_frame
	var otro := Editor.new()
	root.add_child(otro)
	await process_frame
	otro.nuevo_mundo(id)
	_comprobar(not otro.hay_recuperacion().is_empty(), "al volver a abrir, se ofrece recuperar")
	_comprobar(otro.recuperar() and otro.datos["bloques"].size() == bloques and otro.cambios_sin_guardar > 0,
		"recuperar trae los cambios (como cambios sin guardar)")
	_comprobar(otro.guardar(false) == "" and not FileAccess.file_exists(otro.ruta_autoguardado()), "al guardar se borra la copia")
	otro.colocar_bloque(Vector3(5, 1, 5))
	otro.autoguardar()
	_comprobar(otro.abrir_mundo(id) and not otro.hay_recuperacion(Mundo.ruta_de(id)).is_empty(),
		"una copia más nueva que el archivo guardado se ofrece al abrir")
	otro.descartar_recuperacion()
	_comprobar(otro.hay_recuperacion().is_empty(), "descartar borra la copia")
	DirAccess.remove_absolute(Mundo.ruta_de(id))
	otro.queue_free()
	await process_frame


## Tutorial: avanza solo cuando el creador hace lo que pide cada paso.
func _probar_tutorial() -> void:
	var editor := Editor.new()
	root.add_child(editor)
	await process_frame
	editor.nuevo_mundo("prueba_tutorial")
	var t: Node = editor.tutorial
	_comprobar(t.iniciar(true) and t.paso == 0, "el tutorial empieza en el primer paso")
	t._ir(2)   # «Elige una pieza»
	_comprobar(not t.cumplido(), "sin elegir una pieza, no avanza")
	editor.usar_pieza({"herramienta": "bloque", "tam": Vector3(2, 1, 2), "color": Color.WHITE})
	t._process(0.0)
	_comprobar(t.paso == 3, "al elegir una pieza de la Biblioteca, pasa a «Ponla en el mundo»")
	editor.colocar_bloque(Vector3(4, 1, 4))
	t._process(0.0)
	_comprobar(t.paso == 4, "al ponerla, pasa a «Elige y mueve»")
	var b: Dictionary = editor.datos["bloques"][editor.datos["bloques"].size() - 1]
	editor.seleccionar("bloques", str(b["_id"]))
	t._process(0.0)
	_comprobar(t.paso == 5, "al elegirla, pasa a «Cámbiala»")
	t._ir(6)
	editor.usar_pieza({"herramienta": "bloque", "tam": Vector3(4, 2, 4), "color": Color.BLUE, "mecanica": "agua"})
	editor.colocar_bloque(Vector3(-6, 1, -6))
	t._process(0.0)
	_comprobar(t.paso == 7, "al poner una pieza con mecánica, pasa al paso de la lógica")
	_comprobar(t.zona_tutorial_valida() if t.has_method("zona_tutorial_valida") else editor.zona_tutorial("biblioteca") != null, "cada paso resalta una parte del editor")
	t.terminar()
	var cfg := ConfigFile.new()
	cfg.load("user://inicio.cfg")
	_comprobar(not t.activo() and bool(cfg.get_value("editor", "tutorial_visto", false)), "al terminar no vuelve a salir solo")
	_comprobar(not t.iniciar(), "la segunda vez no empieza solo")
	editor.queue_free()
	await process_frame


## Lógica con bloques: cuando → solo si → hacer, arrastrando, y se guarda como eventos válidos.
func _probar_logica() -> void:
	var editor := Editor.new()
	root.add_child(editor)
	await process_frame
	editor.nuevo_mundo("prueba_logica")
	editor.colocar_enemigo("limo", Vector3(3, 1, 3))
	var panel: Node = editor.panel_juego
	panel.refrescar()
	var l: Node = panel._logica
	_comprobar(l != null and l.programas.is_empty(), "la pestaña «Lógica» empieza vacía en un mundo nuevo")
	l._soltar_lienzo(Vector2.ZERO, {"clase": "cuando", "tipo": "derrotar"})   # arrastrar «Cuando…» al lienzo
	_comprobar(l.programas.size() == 1 and l.programas[0]["cuando"] == "derrotar" and l.programas[0].get("enemigo") == "limo",
		"soltar «Cuando derrota a» crea un evento (con el enemigo del mundo ya elegido)")
	l._soltar_programa(Vector2(0, 999), {"clase": "hacer", "tipo": "mensaje"}, 0)
	l._soltar_programa(Vector2(0, 999), {"clase": "hacer", "tipo": "dar_experiencia"}, 0)
	l.poner_accion(0, 0, "¡Bien hecho, {jugador}!", "")
	_comprobar(l.programas[0]["hacer"].size() == 2 and l.programas[0]["hacer"][0].get("mensaje") == "¡Bien hecho, {jugador}!",
		"soltar bloques «Hacer…» los agrega en orden, con lo que se escribe")
	l.mover_accion(0, 1, 0)
	_comprobar(l.programas[0]["hacer"][0].has("dar_experiencia"), "los bloques se reordenan (▲ ▼ o arrastrando)")
	l._soltar_programa(Vector2.ZERO, {"clase": "si", "tipo": "si"}, 0)
	l.poner_condicion(0, "jugador.nivel >= 2")
	_comprobar(l.programas[0].get("si") == "jugador.nivel >= 2", "un bloque «Solo si…» pone la condición")
	_comprobar(l.guardar(), "guardar la lógica")
	var ev: Dictionary = editor.datos["eventos"][0]
	_comprobar(ev["cuando"] == "derrotar" and ev["enemigo"] == "limo" and ev["si"] == "jugador.nivel >= 2"
		and ev["hacer"][1]["mensaje"] == "¡Bien hecho, {jugador}!", "queda en el mundo como un evento del .seed")
	_comprobar(Mundo.validar(editor.datos) == "", "y el mundo sigue siendo válido")
	l.nuevo_programa("cada")
	_comprobar(not l.guardar(), "un «Cuando…» sin bloques «Hacer…» no se guarda")
	l._usar("hacer", "esperar", 1)
	l.poner_condicion(1, "esto no es una formula (")
	_comprobar(not l.guardar() and editor.datos["eventos"].size() == 1, "una condición mal escrita se rechaza (con las reglas del juego)")
	l.quitar_programa(1)
	_comprobar(editor.deshacer() and editor.datos.get("eventos", []).is_empty(), "Ctrl+Z deshace la lógica guardada")
	# Pasar a código: los bloques se escriben como código, se edita con colores y los errores marcan la línea.
	l.cargar([{"cuando": "entrar_mundo", "hacer": [{"mensaje": "Hola {jugador}"}, {"dar_experiencia": "10"}]}])
	_comprobar(l.pasar_a_codigo(0) and l.programas[0]["codigo"] == "mensaje(\"Hola {jugador}\")\ndar_experiencia(10)"
		and not l.programas[0].has("hacer"), "«Pasar a código» escribe los bloques como código")
	var ed: CodeEdit = l._editores.get(0)
	_comprobar(ed != null and ed.text == l.programas[0]["codigo"] and ed.syntax_highlighter is CodeHighlighter,
		"el evento se muestra en un editor de código con colores")
	l._usar("hacer", "mostrar_bloque", 0)
	_comprobar(str(l.programas[0]["codigo"]).ends_with("mostrar_bloque(\"\")"), "un bloque de la paleta se escribe como una línea más")
	l.programas[0]["codigo"] = "repetir 3 veces\n  dar_experiencia(5)\nfin\nsi jugador.nivel > 2\n  mensaje(\"bien\")\nfin"
	l._redibujar()
	_comprobar(not l.guardar() and str(editor.ultimo_error).contains("línea 4: falta 'entonces'"),
		"un error de código se explica con su línea")
	ed = l._editores.get(0)
	_comprobar(ed != null and ed.get_line_background_color(3).a > 0.0 and ed.get_line_background_color(0).a == 0.0,
		"y la línea del error se marca en rojo")
	l.programas[0]["codigo"] = "repetir 3 veces\n  dar_experiencia(5)\nfin\nsi jugador.nivel > 2 entonces\n  mensaje(\"bien\")\nfin"
	l._redibujar()
	_comprobar(l.guardar() and editor.datos["eventos"][0].has("codigo") and Mundo.validar(editor.datos) == "",
		"corregido, se guarda en el .seed como código y el mundo es válido")
	editor.queue_free()
	await process_frame


## S17: crear tipos de entidad en el panel, ponerlas con la herramienta, editarlas en el
## Inspector (tipo, nombre, letrero y color propios), deshacer, guardar y que el juego las acepte.
func _probar_entidades() -> void:
	print("Entidades en el editor:")
	var id := "prueba_entidades_" + str(Time.get_ticks_usec() % 100000)
	var editor := Editor.new()
	root.add_child(editor)
	await process_frame
	editor._check_proyecto.button_pressed = false
	editor.nuevo_mundo(id)
	var panel: Node = editor.panel_juego
	_comprobar(not editor.colocar_entidad("", Vector3(1, 0, 1)), "sin tipos no se puede poner una entidad (y se explica)")
	_comprobar(panel.nueva_entrada("tipos_entidad") and editor.datos["tipos_entidad"].has("entidad_1"), "crear un tipo de entidad en el panel")
	_campo(panel, "tipos_entidad", "nombre").text = "Cofre"
	_campo(panel, "tipos_entidad", "tamano").text = "1, 0.8, 0.7"
	_campo(panel, "tipos_entidad", "vida").value = 30
	_campo(panel, "tipos_entidad", "experiencia").value = 5
	_campo(panel, "tipos_entidad", "reaparecer").value = 60
	_campo(panel, "tipos_entidad", "letrero").text = "Cofre viejo"
	_comprobar(panel.guardar_entrada("tipos_entidad"), "guardar el tipo con sus componentes")
	var comps: Dictionary = editor.datos["tipos_entidad"]["entidad_1"]["componentes"]
	_comprobar(comps.get("modelo", {}).get("tamano") == [1.0, 0.8, 0.7] and comps.has("colision")
		and int(comps.get("vida", {}).get("max", 0)) == 30 and float(comps["vida"].get("reaparecer", -1)) == 60.0
		and comps.get("etiqueta", {}).get("texto") == "Cofre viejo" and not comps.has("recogible"),
		"el tipo queda con modelo, colisión, vida y letrero: %s" % JSON.stringify(comps))
	panel.refrescar()
	(panel._secciones["tipos_entidad"]["lista"] as ItemList).select(0)
	panel._mostrar("tipos_entidad")
	(_campo(panel, "tipos_entidad", "forma") as OptionButton).select(0)   # invisible
	_comprobar(panel.guardar_entrada("tipos_entidad") and not editor.datos["tipos_entidad"]["entidad_1"]["componentes"].has("modelo")
		and not editor.datos["tipos_entidad"]["entidad_1"]["componentes"].has("colision"), "sin modelo, el tipo queda invisible y sin colisión")
	_comprobar(editor.deshacer() and editor.datos["tipos_entidad"]["entidad_1"]["componentes"].has("modelo"), "Ctrl+Z vuelve a ponerle el modelo")
	editor._sincronizar_interfaz()
	_comprobar(editor.tipo_entidad == "entidad_1", "la herramienta Entidad ofrece el tipo nuevo")
	editor.giro = 90.0
	_comprobar(editor.colocar_entidad(editor.tipo_entidad, Vector3(3, 0, -2)) and editor.datos["entidades"].size() == 1, "poner una entidad con la herramienta")
	editor.giro = 0.0
	var e: Dictionary = editor.datos["entidades"][0]
	_comprobar(e["tipo"] == "entidad_1" and e["pos"] == [3.0, 0.0, -2.0] and e.get("giro") == 90.0, "con su tipo, posición y giro")
	var vistas: Array = editor._marcadores.get_children().filter(func(n: Node) -> bool: return n.has_meta("id_entidad"))
	_comprobar(vistas.size() == 1 and vistas[0].comps.has("modelo"), "se ve en el mundo como en el juego")
	_comprobar(editor.buscar_en(Vector3(3.2, 0.5, -2), null) == {"lista": "entidades", "id": str(e["_id"])}, "un clic sobre ella la encuentra")
	_comprobar(editor.seleccionar("entidades", str(e["_id"])), "seleccionarla")
	_comprobar(editor.cambiar_seleccion({"id": "cofre_dorado", "componentes": {"etiqueta": {"texto": "Cofre de oro"}, "modelo": {"color": "#ffd23f"}}}),
		"darle un nombre y un letrero y color propios (Inspector)")
	e = editor.datos["entidades"][0]
	_comprobar(e.get("id") == "cofre_dorado" and editor.componentes_de_entidad(e)["etiqueta"]["texto"] == "Cofre de oro"
		and editor.componentes_de_entidad(e)["vida"]["max"] == 30, "lo propio se suma a lo de su tipo")
	_comprobar(not editor.cambiar_seleccion({"componentes": {"vida": {"max": -5}}}) and editor.ultimo_error.contains("vida"),
		"un componente propio inválido se rechaza y se dice por qué")
	_comprobar(not editor.cambiar_seleccion({"tipo": "no_existe"}), "no deja usar un tipo que no existe")
	_comprobar(editor.mover_seleccion(Vector3(1, 0, 0)) and editor.datos["entidades"][0]["pos"] == [4.0, 0.0, -2.0], "moverla con las flechas")
	_comprobar(editor.duplicar_seleccion() and editor.datos["entidades"].size() == 2, "duplicarla")
	_comprobar(editor.datos["entidades"].size() == 2 and not editor.datos["entidades"][1].has("id")
		and editor.datos["entidades"][1].has("componentes"), "la copia lleva sus componentes propios, pero no su nombre (es único)")
	_comprobar(editor.borrar_en(Vector3(6, 0.4, -2), null) == "entidad" and editor.datos["entidades"].size() == 1, "borrar la copia con la herramienta Borrar")
	_comprobar(not editor.poner_seccion("tipos_entidad", null) and editor.ultimo_error.contains("tipos_entidad"),
		"no deja borrar un tipo que usan las entidades del mundo")
	# Un evento que cambia la entidad, desde el panel de eventos.
	var accion: Dictionary = panel.accion_de("cambiar_entidad", "cofre_dorado", "etiqueta.texto = Abierto; modelo.color = #00ff00; red.distancia = 0")
	_comprobar(accion == {"cambiar_entidad": "cofre_dorado", "componentes": {"etiqueta": {"texto": "Abierto"}, "modelo": {"color": "#00ff00"}, "red": {"distancia": 0.0}}},
		"la acción «cambiar_entidad» se arma desde sus casillas")
	_comprobar(panel._valores_accion(accion, "cambiar_entidad")[1].contains("etiqueta.texto = Abierto"), "y se vuelve a mostrar igual")
	_comprobar(editor.poner_seccion("eventos", [{"cuando": "entrar_mundo", "hacer": [accion]}]), "un evento con cambiar_entidad es válido")
	var error: String = editor.guardar(false)
	_comprobar(error == "", "guardar el mundo con entidades " + error)
	var cargado := Mundo.cargar(id)
	_comprobar(Mundo.validar(cargado) == "" and cargado.get("entidades", []).size() >= 1 and cargado["entidades"][0].get("id") == "cofre_dorado"
		and not JSON.stringify(cargado).contains("_id"), "el juego lo carga y lo acepta (sin los _id del editor)")
	editor.queue_free()
	DirAccess.remove_absolute(Mundo.ruta_de(id))


## S24: física, sensor y vehículo en el formulario de un tipo de entidad, y «Ensayar el código».
func _probar_editor_entidades_s24() -> void:
	print("Editor de entidades (S24):")
	var id := "prueba_ent_s24_" + str(Time.get_ticks_usec() % 100000)
	var editor := Editor.new()
	root.add_child(editor)
	await process_frame
	editor._check_proyecto.button_pressed = false
	editor.nuevo_mundo(id)
	var panel: Node = editor.panel_juego
	_comprobar(panel.nueva_entrada("tipos_entidad"), "crear un tipo de entidad")
	(_campo(panel, "tipos_entidad", "forma") as OptionButton).select(2)   # esfera
	var fisica := _campo(panel, "tipos_entidad", "fisica") as OptionButton
	for i in fisica.item_count:
		if fisica.get_item_text(i) == "rigido":
			fisica.select(i)
	_campo(panel, "tipos_entidad", "fisica_rebote").value = 0.6
	_campo(panel, "tipos_entidad", "sensor").value = 3
	_campo(panel, "tipos_entidad", "solida").button_pressed = true   # con física no puede ser sólida: se quita
	(_campo(panel, "tipos_entidad", "codigo_chocar") as CodeEdit).text = "si choque_fuerza > 5 entonces\n  memoria.golpes = memoria.golpes + 1\nfin"
	(_campo(panel, "tipos_entidad", "codigo_entrar") as CodeEdit).text = "mensaje(\"Cuidado, {jugador}\")"
	_comprobar(panel.guardar_entrada("tipos_entidad"), "guardar un tipo con física, sensor y códigos de chocar y entrar " + str(editor.ultimo_error))
	var t: Dictionary = editor.datos["tipos_entidad"]["entidad_1"]
	var comps: Dictionary = t["componentes"]
	_comprobar(comps.get("fisica") == {"rebote": 0.6} and comps.get("sensor") == {"radio": 3.0} and not comps.has("colision"),
		"la física guarda solo lo que cambió, el sensor su radio, y sin colisión sólida: " + JSON.stringify(comps))
	_comprobar(t.get("codigo", {}).has("chocar") and t.get("codigo", {}).has("entrar"), "los sucesos nuevos se guardan")
	# Ensayar el código, sin guardar y sin abrir el juego.
	var r: Dictionary = panel.ensayar_codigo_entidad("chocar", "choque_fuerza = 8")
	_comprobar(r["ok"] and r["pasos"] == ["memoria.golpes = 1"], "ensayar «chocar» fuerte: " + str(r.get("pasos", r.get("motivo"))))
	r = panel.ensayar_codigo_entidad("chocar", "choque_fuerza = 2")
	_comprobar(r["ok"] and r["pasos"].is_empty(), "ensayar «chocar» suave no hace nada")
	r = panel.ensayar_codigo_entidad("entrar", "")
	_comprobar(r["ok"] and r["pasos"] == ["mensaje «Cuidado, {jugador}»"], "ensayar «entrar»: " + str(r.get("pasos")))
	_comprobar(panel._ensayo_resultado.text.begins_with("1. mensaje"), "el resultado se ve en el panel")
	r = panel.ensayar_codigo_entidad("usar", "")
	_comprobar(not r["ok"] and str(r["motivo"]).contains("no tiene código para 'usar'"), "un suceso sin código lo dice")
	r = panel.ensayar_codigo_entidad("chocar", "choque_fuerza 8")
	_comprobar(not r["ok"] and str(r["motivo"]).contains("nombre = número"), "valores mal escritos se explican")
	(_campo(panel, "tipos_entidad", "codigo_usar") as CodeEdit).text = "mundo.x = 1"
	r = panel.ensayar_codigo_entidad("usar", "")
	_comprobar(not r["ok"] and str(r["motivo"]).contains("línea 1"), "un código con error no se ensaya, y dice la línea")
	(_campo(panel, "tipos_entidad", "codigo_usar") as CodeEdit).text = "i = 0\nmientras i < 3 hacer\n  i = i + 1\n  esperar(1)\nfin\nmensaje(\"Listo tras {i}\")"
	r = panel.ensayar_codigo_entidad("usar", "")
	_comprobar(r["ok"] and r["pasos"].size() == 4 and r["pasos"][2] == "espera 1 s (van 3 s)" and r["pasos"][3] == "mensaje «Listo tras 3»"
		and r["locales"].get("i") == 3.0, "los «esperar» se anotan sin esperar y se ven las locales: " + str(r.get("pasos", r.get("motivo"))))
	_comprobar(not editor.datos["tipos_entidad"]["entidad_1"].get("codigo", {}).has("usar"), "ensayar no guarda nada")
	# Un vehículo.
	_campo(panel, "tipos_entidad", "vehiculo").button_pressed = true
	_campo(panel, "tipos_entidad", "vehiculo_velocidad").value = 20
	(_campo(panel, "tipos_entidad", "codigo_usar") as CodeEdit).text = ""
	_comprobar(panel.guardar_entrada("tipos_entidad") and editor.datos["tipos_entidad"]["entidad_1"]["componentes"].get("vehiculo") == {"velocidad": 20.0},
		"marcar «vehículo» con su velocidad " + str(editor.ultimo_error))
	(_campo(panel, "tipos_entidad", "fisica") as OptionButton).select(0)
	_campo(panel, "tipos_entidad", "sensor").value = 0
	_campo(panel, "tipos_entidad", "vehiculo").button_pressed = false
	_comprobar(panel.guardar_entrada("tipos_entidad") and editor.datos["tipos_entidad"]["entidad_1"]["componentes"].keys() == ["modelo"],
		"quitar física, sensor y vehículo: " + JSON.stringify(editor.datos["tipos_entidad"]["entidad_1"]["componentes"]))
	editor.queue_free()
	DirAccess.remove_absolute(Mundo.ruta_de(id))


## S18: el código de cada tipo de entidad se escribe y se revisa en «Juego del mundo → Entidades».
func _probar_codigo_entidad() -> void:
	print("Código por entidad en el editor:")
	var id := "prueba_codigo_ent_" + str(Time.get_ticks_usec() % 100000)
	var editor := Editor.new()
	root.add_child(editor)
	await process_frame
	editor._check_proyecto.button_pressed = false
	editor.nuevo_mundo(id)
	var panel: Node = editor.panel_juego
	_comprobar(panel.nueva_entrada("tipos_entidad"), "crear un tipo de entidad")
	_comprobar(_campo(panel, "tipos_entidad", "codigo_usar") is CodeEdit, "cada suceso tiene su editor de código con colores")
	(_campo(panel, "tipos_entidad", "codigo_usar") as CodeEdit).text = "cambiar(\"etiqueta.texto\", \"Usado\")\nmemoria.veces = memoria.veces + 1"
	_comprobar(panel.revisar_codigo_entidad() == "", "«Revisar el código» acepta un código bien escrito")
	_comprobar(not editor.datos["tipos_entidad"]["entidad_1"].has("codigo"), "revisar no guarda nada")
	(_campo(panel, "tipos_entidad", "codigo_tocar") as CodeEdit).text = "mensaje(\"hola\")\ncambiar(\"modelo.colr\", \"#ff0000\")"
	var error: String = panel.revisar_codigo_entidad()
	_comprobar(error.contains("código 'tocar', línea 2") and error.contains("no es un campo que se pueda cambiar"),
		"un error se explica con su suceso y su línea: " + error)
	var ed: CodeEdit = _campo(panel, "tipos_entidad", "codigo_tocar")
	_comprobar(ed.get_line_background_color(1).a > 0.0 and ed.get_line_background_color(0).a == 0.0, "y su línea se marca en rojo")
	_comprobar(not panel.guardar_entrada("tipos_entidad"), "no deja guardar un código con errores")
	ed.text = "mensaje(\"hola {jugador}\")"
	(_campo(panel, "tipos_entidad", "codigo_cada") as CodeEdit).text = "memoria.on = 1 - memoria.on"
	(_campo(panel, "tipos_entidad", "cada_segundos") as SpinBox).value = 3
	_comprobar(panel.guardar_entrada("tipos_entidad"), "guardar el tipo con su código")
	var codigo: Dictionary = editor.datos["tipos_entidad"]["entidad_1"].get("codigo", {})
	_comprobar(codigo.get("usar", "").begins_with("cambiar(") and codigo.get("tocar") == "mensaje(\"hola {jugador}\")"
		and codigo.get("cada") == {"segundos": 3.0, "codigo": "memoria.on = 1 - memoria.on"} and not codigo.has("tecla"),
		"se guarda un código por suceso, y «cada» con sus segundos: " + JSON.stringify(codigo))
	panel.refrescar()
	(panel._secciones["tipos_entidad"]["lista"] as ItemList).select(0)
	panel._mostrar("tipos_entidad")
	_comprobar((_campo(panel, "tipos_entidad", "codigo_cada") as CodeEdit).text == "memoria.on = 1 - memoria.on", "al volver a abrir el tipo se ve su código")
	(_campo(panel, "tipos_entidad", "codigo_usar") as CodeEdit).text = ""
	(_campo(panel, "tipos_entidad", "codigo_tocar") as CodeEdit).text = ""
	(_campo(panel, "tipos_entidad", "codigo_cada") as CodeEdit).text = ""
	_comprobar(panel.guardar_entrada("tipos_entidad") and not editor.datos["tipos_entidad"]["entidad_1"].has("codigo"),
		"vaciar todos los códigos quita el 'codigo' del tipo")
	_comprobar(editor.deshacer() and editor.datos["tipos_entidad"]["entidad_1"].has("codigo"), "Ctrl+Z lo devuelve")
	# Un evento puede escribir cambiar_entidad en código (lo que quedó pendiente de S17).
	var bloques := [{"cambiar_entidad": "cofre", "componentes": {"etiqueta": {"texto": "Abierto"}, "colision": {"solida": false}}}]
	var r: Dictionary = Codigo.desde_hacer(bloques)
	_comprobar(r["ok"] and r["codigo"] == "cambiar_entidad(\"cofre\", \"etiqueta.texto\", \"Abierto\")\ncambiar_entidad(\"cofre\", \"colision.solida\", falso)",
		"«Pasar a código» escribe cambiar_entidad campo por campo: " + str(r.get("codigo", r.get("motivo"))))
	var error_guardar: String = editor.guardar(false)
	var cargado := Mundo.cargar(id)
	_comprobar(error_guardar == "" and Mundo.validar(cargado) == "" and cargado["tipos_entidad"]["entidad_1"].has("codigo"),
		"guardar el mundo con código por entidad y volver a cargarlo")
	editor.queue_free()
	DirAccess.remove_absolute(Mundo.ruta_de(id))
