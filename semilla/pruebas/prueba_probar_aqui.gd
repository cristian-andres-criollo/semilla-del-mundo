extends SceneTree
## Prueba de «▶ Probar aquí» (S24): desde el editor, guarda el mundo, lo abre como anfitrión con el jugador
## donde miraba la cámara del editor, y con F5 vuelve al editor con la cámara como estaba.
##   godot --headless --path . -s res://pruebas/prueba_probar_aqui.gd

const Editor = preload("res://editor/editor.gd")
const Mundo = preload("res://core/mundo.gd")

var _fallos := 0


func _initialize() -> void:
	_probar.call_deferred()


func _comprobar(condicion: bool, descripcion: String) -> void:
	print(("  OK    " if condicion else "  FALLO ") + descripcion)
	if not condicion:
		_fallos += 1


func _probar() -> void:
	print("Probar aquí desde el editor:")
	var id := "prueba_probar_aqui_" + str(Time.get_ticks_usec() % 100000)
	var red: Node = root.get_node("Red")
	red.editar_mundo = id
	change_scene_to_file("res://editor/editor.tscn")
	for i in 10:
		await process_frame
	var editor: Node = current_scene
	_comprobar(editor != null and editor.id_mundo == id, "el editor abre el mundo nuevo")
	editor._check_proyecto.button_pressed = false
	editor._pivote.position = Vector3(6, 0, -5)
	editor._yaw = 40.0
	editor._distancia = 18.0
	for i in 3:
		await physics_frame
	var punto: Vector3 = editor.punto_para_probar()
	_comprobar(absf(punto.x - 6.0) < 0.01 and absf(punto.z + 5.0) < 0.01 and punto.y > 0.5 and punto.y < 3.0,
		"el punto para probar queda sobre el suelo, bajo la cámara: %s" % punto)
	editor._on_probar(true)
	_comprobar(red.mundo_en_prueba == id and red.prueba_aparecer is Vector3, "«Probar aquí» guarda y prepara la prueba")
	var jugador: Node = null
	for i in 600:
		await process_frame
		var main: Node = current_scene
		if main and main.get("_jugadores") and main._jugadores.get_child_count() > 0:
			jugador = main._jugadores.get_child(0)
			break
	_comprobar(jugador != null, "el juego arranca como anfitrión con un jugador")
	if jugador:
		for i in 10:
			await physics_frame
		var p: Vector3 = jugador.position
		_comprobar(Vector2(p.x, p.z).distance_to(Vector2(6, -5)) < 1.5, "el jugador aparece donde miraba la cámara: %s" % p)
	var f5 := InputEventKey.new()
	f5.physical_keycode = KEY_F5
	f5.pressed = true
	Input.parse_input_event(f5)
	var vuelta: Node = null
	for i in 600:
		await process_frame
		if current_scene and current_scene.get("_pivote") != null and current_scene.get("id_mundo") == id:
			vuelta = current_scene
			break
	_comprobar(vuelta != null and red.mundo_en_prueba == "" and red.prueba_aparecer == null, "F5 vuelve al editor")
	if vuelta:
		await process_frame
		_comprobar(vuelta._pivote.position.distance_to(Vector3(6, 0, -5)) < 0.01 and is_equal_approx(vuelta._yaw, 40.0)
			and is_equal_approx(vuelta._distancia, 18.0), "con la cámara donde estaba")
	DirAccess.remove_absolute(Mundo.ruta_de(id))
	print("RESULTADO: %s (%d fallos)" % ["TODO BIEN" if _fallos == 0 else "HAY FALLOS", _fallos])
	quit(_fallos)
