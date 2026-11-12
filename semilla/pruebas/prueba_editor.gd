extends SceneTree
## Prueba automática del editor de mundos (sin ventana):
##   godot --path . --headless -s res://pruebas/prueba_editor.gd
## Crea un mundo con la API del editor, lo guarda en la carpeta del usuario,
## lo vuelve a cargar con el mismo código que usa el juego y revisa el resultado.

const Editor = preload("res://editor/editor.gd")
const Mundo = preload("res://core/mundo.gd")

const ID := "prueba_editor"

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

	editor.id_mundo = "Nombre Malo"
	_comprobar(editor.guardar(false) != "", "rechaza un nombre de archivo con espacios")
	editor.id_mundo = ID
	editor.datos["nombre"] = "Mundo de prueba del editor"
	var error: String = editor.guardar(false)
	_comprobar(error == "", "guardar en la carpeta del usuario " + error)

	var texto := FileAccess.get_file_as_string(Mundo.ruta_de(ID))
	_comprobar(texto.contains("\"version\": 1,") and not texto.contains("30.0"),
		"los números enteros se guardan sin decimales")

	var cargado := Mundo.cargar(ID)
	_comprobar(not cargado.is_empty(), "el juego puede cargar el mundo guardado")
	_comprobar(cargado.get("nombre") == "Mundo de prueba del editor", "conserva el nombre")
	_comprobar(cargado["bloques"].size() == 2 and cargado["enemigos"].size() == 1 and cargado["portales"].size() == 1,
		"conserva bloques, enemigos y portales")
	_comprobar(Mundo.listar().has(ID), "aparece en la lista de mundos del menú")

	print("RESULTADO: %s (%d fallos)" % ["TODO BIEN" if _fallos == 0 else "HAY FALLOS", _fallos])
	quit(_fallos)
