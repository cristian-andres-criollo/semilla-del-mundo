extends Node
## Bot de pruebas para la edición colaborativa (lo usa pruebas/prueba_colaboracion.sh).
## Se activa con --bot-editor=GUION y edita con la misma API que usa el ratón:
##   ana   anfitriona: espera a Beto y Caro, pone bloques, deshace, pone un enemigo
##         y un portal, cambia el cielo, intenta algo inválido y al final guarda.
##   beto  invitado: pone bloques a la vez que Caro, deshace lo suyo, mueve la
##         aparición y envía una operación mal formada.
##   caro  invitada: pone bloques, borra uno suyo dos veces (la segunda se
##         rechaza), pide un enemigo inexistente y hace una ráfaga (anti-spam).
##   dani  llega tarde: debe recibir el mundo completo y poner un bloque.
## Beto y Caro, al ver el cielo nuevo de Ana, intentan borrar el mismo bloque
## de Ana a la vez: solo uno lo consigue. Al final cada bot imprime un resumen
## del mundo y su huella; la prueba comprueba que todas coinciden.

const Operaciones = preload("res://editor/operaciones.gd")

const CIELO_SENAL := "#112233"
const FILAS := {"ana": -12.0, "beto": 10.0, "caro": 14.0, "dani": 20.0}

var editor: Node
var guion := ""
var _carrera_hecha := false


func configurar(editor_: Node, guion_: String) -> void:
	editor = editor_
	guion = guion_


func _ready() -> void:
	_correr()


func _process(_delta: float) -> void:
	# Carrera: en cuanto llega el cielo nuevo de Ana, borrar su primer bloque.
	if _carrera_hecha or not guion in ["beto", "caro"] or not editor.colab.activa:
		return
	if str(editor.datos.get("cielo", {}).get("arriba", "")) == CIELO_SENAL:
		_carrera_hecha = true
		var id := _id_bloque(-12.0, FILAS["ana"])
		print("[BotEditor] Intento borrar el bloque de Ana (%s)." % id)
		editor.colab.enviar({"op": "borrar", "lista": "bloques", "id": id})


func _correr() -> void:
	while not editor.colab.activa:
		await _esperar(0.1)
	print("[BotEditor] %s en la sesión con %d creadores." % [guion, editor.colab.creadores.size()])
	match guion:
		"ana":
			await _ana()
		"beto":
			await _beto()
		"caro":
			await _caro()
		"dani":
			await _poner_bloques(1, 0.0)
	if guion != "ana":
		editor.colab.guardado_recibido.connect(func(_h: String, _c: bool) -> void: _resumen())


func _ana() -> void:
	var limite := Time.get_ticks_msec() + 10000
	while editor.colab.creadores.size() < 3 and Time.get_ticks_msec() < limite:
		await _esperar(0.1)
	await _poner_bloques(5, 0.15)
	print("[BotEditor] Ana deshace: %s" % editor.deshacer())
	editor.colocar_enemigo("lobo", Vector3(6, 1, 6))
	editor.colocar_portal(Vector3(8, 0, 8), "arena_b", "A la arena B")
	editor.colab.enviar({"op": "agregar", "lista": "enemigos", "elemento": {"tipo": "dragon", "pos": [0, 1, 0]}})
	await _esperar(3.0)
	editor.poner_cielo("arriba", Color(CIELO_SENAL))
	await _esperar(8.0)
	editor.id_mundo = "prueba_colaboracion"
	var error: String = editor.guardar(false)
	print("[BotEditor] Ana guarda: %s" % ("bien" if error == "" else error))
	_resumen()


func _beto() -> void:
	await _poner_bloques(6, 0.12)
	await _esperar(1.0)
	# Deshacer, rehacer y volver a deshacer: al final, un bloque menos (si Rehacer
	# fallara, el segundo deshacer quitaría otro y no cuadraría la cuenta).
	editor.deshacer()
	await _esperar(0.5)
	editor.rehacer()
	await _esperar(0.5)
	editor.deshacer()
	await _esperar(0.5)
	editor.poner_aparicion(Vector3(3, 0, 3))
	editor.colab.enviar({"op": "agregar", "lista": "bloques", "elemento": {"pos": [1, 2], "tam": [1, 1, 1]}})


func _caro() -> void:
	await _poner_bloques(6, 0.12)
	await _esperar(1.0)
	var id := _id_bloque(-10.0 + 2.0 * 5, FILAS["caro"])
	for i in 2:
		editor.colab.enviar({"op": "borrar", "lista": "bloques", "id": id})
	editor.colab.enviar({"op": "agregar", "lista": "enemigos", "elemento": {"tipo": "dragon", "pos": [0, 1, 0]}})
	editor.colab.enviar({"op": "agregar", "lista": "bloques", "elemento": {"pos": [1e9, 0, 0], "tam": [1, 1, 1]}})
	await _esperar(5.0)
	# Ráfaga de pedidos inútiles: el anti-spam del anfitrión debe frenarla.
	for i in 60:
		editor.colab.enviar({"op": "borrar", "lista": "bloques", "id": "nada"})


## Pone `cantidad` bloques en la fila del bot, moviendo el cursor encima.
func _poner_bloques(cantidad: int, pausa: float) -> void:
	var z: float = FILAS[guion]
	for i in cantidad:
		var x := -12.0 + 2.0 * i if guion == "ana" else -10.0 + 2.0 * i
		editor.cursor_fijo = Vector3(x, 0.0, z)
		editor.colocar_bloque(Vector3(x, 0.5, z))
		await _esperar(pausa)


func _id_bloque(x: float, z: float) -> String:
	for b in editor.datos["bloques"]:
		if is_equal_approx(float(b["pos"][0]), x) and is_equal_approx(float(b["pos"][2]), z):
			return str(b["_id"])
	return "no_encontrado"


func _resumen() -> void:
	var partes := ["bloques=%d" % editor.datos["bloques"].size()]
	for quien in FILAS:
		var n := 0
		for b in editor.datos["bloques"]:
			if is_equal_approx(float(b["pos"][2]), FILAS[quien]):
				n += 1
		partes.append("%s=%d" % [quien, n])
	partes.append("enemigos=%d" % editor.datos["enemigos"].size())
	partes.append("portales=%d" % editor.datos["portales"].size())
	partes.append("aparicion=%s" % JSON.stringify(editor.datos["aparicion"]["centro"]))
	print("[BotEditor] Final %s: %s huella=%s" % [guion, " ".join(partes), Operaciones.huella(editor.datos)])


func _esperar(segundos: float) -> void:
	await get_tree().create_timer(segundos).timeout
