extends SceneTree
## Pruebas del tipo de juego y las mecánicas (core/tipo_juego.gd).
## Los mismos casos están en servidor/cardinal/src/tipo_juego.rs: los dos servidores deben
## dar los mismos números.
## godot --headless --path . -s pruebas/prueba_tipo_juego.gd

const T = preload("res://core/tipo_juego.gd")
const Mundo = preload("res://core/mundo.gd")
const Aspecto = preload("res://core/aspecto.gd")

var _fallos := 0


func _init() -> void:
	# --- Lectura y valores por defecto ---
	var t := T.leer({})
	_comprobar(t["vista"] == "3d" and t["camara"] == "tercera_persona" and t["mapa"] == "abierto" and t["modo"] == "mmorpg",
		"sin sección 'juego': 3D, tercera persona, mapa abierto, MMORPG")
	_comprobar(is_equal_approx(t["gravedad"], 9.8) and not t["doble_salto"] and t["max_jugadores"] == 200, "gravedad 9.8 y 200 jugadores")
	t = T.leer({"juego": {"vista": "2d", "camara": "isometrica"}})
	_comprobar(t["camara"] == "lateral", "en 2D la cámara siempre es lateral")
	_comprobar(T.leer({"juego": {"vista": "2.5d"}})["camara"] == "isometrica", "2.5D usa cámara isométrica")
	_comprobar(T.leer({})["dibujo"] == "normal" and T.leer({"juego": {"vista": "2d", "dibujo": "plano"}})["dibujo"] == "plano",
		"dibujo: normal por defecto, plano si se pide")
	_comprobar(T.validar({"juego": {"dibujo": "acuarela"}}) != "" and T.validar({"juego": {"dibujo": "plano"}}) == "",
		"un dibujo desconocido no se acepta")
	var normal := StandardMaterial3D.new()
	normal.albedo_color = Color(0.2, 0.5, 0.8)
	var mat_plano: Variant = Aspecto.material_plano(normal, Vector3(1, 0.5, 1))
	_comprobar(mat_plano is ShaderMaterial and mat_plano.get_shader_parameter("color") == normal.albedo_color
		and mat_plano.get_shader_parameter("medio") == Vector3(1, 0.5, 1), "dibujo plano: mismo color y contorno de caja")
	var olas := ShaderMaterial.new()
	_comprobar(Aspecto.material_plano(olas) == olas, "dibujo plano: el agua con olas se queda igual")
	_comprobar(T.leer({"juego": {"modo": "un_jugador"}})["max_jugadores"] == 1, "un jugador: cupo 1")
	_comprobar(T.leer({"juego": {"modo": "jcj"}})["jcj"], "JcJ activa el combate entre jugadores")
	_comprobar(T.leer({"juego": {"fisica": {"gravedad": 500}}})["gravedad"] == 40.0, "la gravedad se limita a 40")

	# --- Validación ---
	_comprobar(is_equal_approx(T.leer({"aparicion": {"centro": [1, 2, 3]}})["plano_z"], 3.0), "el plano 2D es la z del punto de aparición")
	_comprobar(T.validar({"juego": {"vista": "4d"}}) != "", "vista desconocida: error")
	_comprobar(T.validar({"juego": {"mapa": {"tipo": "redondo"}}}) != "", "mapa desconocido: error")
	_comprobar(T.validar({"juego": {"fisica": {"gravedad": 0}}}) != "", "gravedad 0: error")
	_comprobar(T.validar({"bloques": [{"pos": [0, 0, 0], "tam": [1, 1, 1], "mecanica": "magma"}]}) != "", "mecánica desconocida: error")
	_comprobar(T.validar({"bloques": [{"pos": [0, 0, 0], "tam": [1, 1, 1], "mecanica": "lava", "danio": 5000}]}) != "", "daño de lava fuera de rango: error")
	_comprobar(T.validar({"bloques": [{"pos": [0, 0, 0], "tam": [1, 1, 1], "mecanica": "viento", "empuje": [1, 2]}]}) != "", "empuje sin 3 números: error")
	_comprobar(T.validar({"juego": {"vista": "2d", "modo": "jcj", "mapa": {"tipo": "cerrado", "tamano": [40, 10]},
		"fisica": {"gravedad": 20, "doble_salto": true}, "luz": {"ciclo": true}},
		"bloques": [{"pos": [0, 0, 0], "tam": [1, 1, 1], "mecanica": "viento", "empuje": [0, 20, 0]}]}) == "", "un juego completo es válido")
	var arena: Dictionary = Mundo.cargar("res://pruebas/arena_mecanicas.seed")
	_comprobar(Mundo.validar(arena) == "", "el mundo de prueba de mecánicas es válido: " + Mundo.validar(arena))

	# --- Zonas ---
	var zs := T.zonas({"bloques": [
		{"pos": [0, 1, 0], "tam": [4, 2, 4], "mecanica": "agua"},
		{"pos": [10, 0, 0], "tam": [4, 1, 4], "mecanica": "hielo"},
		{"pos": [20, 0, 0], "tam": [2, 1, 2], "mecanica": "trampolin", "fuerza": 20},
		{"pos": [30, 2, 0], "tam": [2, 4, 2], "mecanica": "viento", "empuje": [3, 10, 0]},
		{"pos": [40, 2, 0], "tam": [2, 4, 2], "mecanica": "gravedad", "factor": 0.5},
		{"pos": [50, 2, 0], "tam": [2, 4, 2], "mecanica": "escalera"},
		{"pos": [60, 1, 0], "tam": [2, 2, 2], "mecanica": "lava", "danio": 20},
		{"pos": [70, 1, 0], "tam": [2, 2, 2], "mecanica": "curacion"},
		{"pos": [80, 1, 0], "tam": [8, 2, 1], "giro": 90, "mecanica": "agua"},
		{"pos": [90, 0, 0], "tam": [2, 1, 2]}]})
	_comprobar(zs.size() == 9, "solo los bloques con mecánica son zonas")
	_comprobar(T.sentir(zs, Vector3(0, 0, 0), 0.4)["fluido"], "dentro del agua")
	_comprobar(not T.sentir(zs, Vector3(5, 0, 0), 0.4)["fluido"], "fuera del agua")
	_comprobar(T.sentir(zs, Vector3(10, 0.5, 0), 0.4)["superficie"] == "hielo", "parado sobre hielo")
	_comprobar(T.sentir(zs, Vector3(10, 2.0, 0), 0.4)["superficie"] == "", "saltando sobre el hielo ya no es hielo")
	var tr := T.sentir(zs, Vector3(20, 0.5, 0), 0.4)
	_comprobar(tr["superficie"] == "trampolin" and is_equal_approx(tr["fuerza"], 20.0), "trampolín con su fuerza")
	_comprobar(T.sentir(zs, Vector3(30, 1, 0), 0.4)["empuje"].is_equal_approx(Vector3(3, 10, 0)), "viento con su empuje")
	_comprobar(is_equal_approx(T.sentir(zs, Vector3(40, 1, 0), 0.4)["factor"], 0.5), "zona de gravedad 0.5")
	_comprobar(T.sentir(zs, Vector3(50, 1, 0), 0.4)["escalera"], "en la escalera")
	var lava := T.sentir(zs, Vector3(60, 0, 0), 0.4)
	_comprobar(lava["fluido"] and is_equal_approx(lava["danio"], 20.0), "lava: fluido y daño 20/s")
	_comprobar(is_equal_approx(T.sentir(zs, Vector3(70, 0, 0), 0.4)["cura"], 10.0), "curación 10/s por defecto")
	_comprobar(T.sentir(zs, Vector3(80, 0, 3.5), 0.4)["fluido"] and not T.sentir(zs, Vector3(83.5, 0, 0), 0.4)["fluido"],
		"una zona girada 90° cubre a lo largo de Z, no de X")

	# --- Física del jugador (dt = 0.1) ---
	var base := T.leer({})
	var nada := T.sentir([], Vector3.ZERO, 0.4)
	var e := {}
	var v := T.velocidad_jugador(base, nada, Vector3.ZERO, false, Vector2.ZERO, false, e, 5.0, 6.5, 0.1)
	_comprobar(is_equal_approx(v.y, -0.98), "cae con la gravedad del mundo (9.8 × 0.1)")
	var luna := T.leer({"juego": {"fisica": {"gravedad": 1.6}}})
	v = T.velocidad_jugador(luna, nada, Vector3.ZERO, false, Vector2.ZERO, false, {}, 5.0, 6.5, 0.1)
	_comprobar(is_equal_approx(v.y, -0.16), "gravedad lunar 1.6")
	v = T.velocidad_jugador(base, nada, Vector3.ZERO, true, Vector2(1, 0), true, {}, 5.0, 6.5, 0.1)
	_comprobar(is_equal_approx(v.y, 6.5) and is_equal_approx(v.x, 5.0), "salta y avanza a su velocidad")
	# Doble salto: en el aire, soltar y volver a pulsar.
	var doble := T.leer({"juego": {"fisica": {"doble_salto": true}}})
	e = {}
	v = T.velocidad_jugador(doble, nada, Vector3(0, 6.5, 0), true, Vector2.ZERO, true, e, 5.0, 6.5, 0.1)
	v = T.velocidad_jugador(doble, nada, Vector3(0, 2, 0), false, Vector2.ZERO, false, e, 5.0, 6.5, 0.1)
	v = T.velocidad_jugador(doble, nada, Vector3(0, 1, 0), false, Vector2.ZERO, true, e, 5.0, 6.5, 0.1)
	_comprobar(is_equal_approx(v.y, 6.5), "doble salto en el aire")
	v = T.velocidad_jugador(doble, nada, Vector3(0, 1, 0), false, Vector2.ZERO, false, e, 5.0, 6.5, 0.1)
	v = T.velocidad_jugador(doble, nada, Vector3(0, 1, 0), false, Vector2.ZERO, true, e, 5.0, 6.5, 0.1)
	_comprobar(v.y < 1.0, "pero no un tercer salto")
	v = T.velocidad_jugador(base, nada, Vector3(0, 1, 0), false, Vector2.ZERO, true, {"saltar_antes": false}, 5.0, 6.5, 0.1)
	_comprobar(v.y < 1.0, "sin doble salto no se salta en el aire")
	# Agua.
	var agua := T.sentir(zs, Vector3(0, 0, 0), 0.4)
	v = T.velocidad_jugador(base, agua, Vector3(0, -10, 0), false, Vector2(1, 0), false, {}, 5.0, 6.5, 0.1)
	_comprobar(is_equal_approx(v.y, -2.5) and is_equal_approx(v.x, 2.75), "en el agua se hunde despacio y avanza más lento")
	v = T.velocidad_jugador(base, agua, Vector3(0, -1, 0), false, Vector2.ZERO, true, {}, 5.0, 6.5, 0.1)
	_comprobar(is_equal_approx(v.y, 3.5), "en el agua, salto = nadar hacia arriba")
	# Hielo: no frena de golpe.
	var hielo := T.sentir(zs, Vector3(10, 0.5, 0), 0.4)
	v = T.velocidad_jugador(base, hielo, Vector3(5, 0, 0), true, Vector2.ZERO, false, {}, 5.0, 6.5, 0.1)
	_comprobar(v.x > 4.0, "en el hielo se sigue deslizando (%.2f)" % v.x)
	v = T.velocidad_jugador(base, nada, Vector3(5, 0, 0), true, Vector2.ZERO, false, {}, 5.0, 6.5, 0.1)
	_comprobar(is_equal_approx(v.x, 0.0), "en suelo normal frena en seco")
	# Trampolín.
	v = T.velocidad_jugador(base, tr, Vector3(0, -3, 0), true, Vector2.ZERO, false, {}, 5.0, 6.5, 0.1)
	_comprobar(is_equal_approx(v.y, 20.0), "el trampolín lanza hacia arriba")
	# Viento: empuja, y el lateral no se acumula paso a paso.
	var viento := T.sentir(zs, Vector3(30, 1, 0), 0.4)
	e = {}
	v = T.velocidad_jugador(base, viento, Vector3.ZERO, true, Vector2.ZERO, false, e, 5.0, 6.5, 0.1)
	v = T.velocidad_jugador(base, viento, v, true, Vector2.ZERO, false, e, 5.0, 6.5, 0.1)
	v = T.velocidad_jugador(base, viento, v, true, Vector2.ZERO, false, e, 5.0, 6.5, 0.1)
	_comprobar(is_equal_approx(v.x, 3.0), "el viento empuja de lado a 3 m/s sin acumularse")
	v = T.velocidad_jugador(base, viento, Vector3.ZERO, false, Vector2.ZERO, false, {}, 5.0, 6.5, 0.1)
	_comprobar(v.y > 0.0, "corriente hacia arriba vence la gravedad (%.2f)" % v.y)
	# Zona de gravedad, escalera.
	v = T.velocidad_jugador(base, T.sentir(zs, Vector3(40, 1, 0), 0.4), Vector3.ZERO, false, Vector2.ZERO, false, {}, 5.0, 6.5, 0.1)
	_comprobar(is_equal_approx(v.y, -0.49), "media gravedad en la zona")
	var escalera := T.sentir(zs, Vector3(50, 1, 0), 0.4)
	_comprobar(is_equal_approx(T.velocidad_jugador(base, escalera, Vector3.ZERO, false, Vector2(0, -1), false, {}, 5.0, 6.5, 0.1).y, 3.0),
		"en la escalera se trepa avanzando")
	_comprobar(is_equal_approx(T.velocidad_jugador(base, escalera, Vector3.ZERO, false, Vector2.ZERO, false, {}, 5.0, 6.5, 0.1).y, -1.0),
		"y se baja despacio sin pulsar nada")
	# Control en el aire.
	var resbaloso := T.leer({"juego": {"fisica": {"control_aire": 0.2}}})
	v = T.velocidad_jugador(resbaloso, nada, Vector3.ZERO, false, Vector2(1, 0), false, {}, 5.0, 6.5, 0.1)
	_comprobar(v.x > 0.0 and v.x < 5.0, "con poco control en el aire cuesta cambiar de dirección")
	# 2D.
	var plano := T.leer({"juego": {"vista": "2d"}})
	v = T.velocidad_jugador(plano, nada, Vector3.ZERO, true, Vector2(1, -1), false, {}, 5.0, 6.5, 0.1)
	_comprobar(is_equal_approx(v.x, 5.0) and is_equal_approx(v.z, 0.0), "en 2D no hay profundidad")
	_comprobar(is_equal_approx(T.limitar(plano, Vector3(3, 0, 7), 2.0, 0.4).z, 2.0), "en 2D se vuelve al plano")
	# Mapa cerrado.
	var cerrado := T.leer({"juego": {"mapa": {"tipo": "cerrado", "tamano": [20, 10]}}})
	var p := T.limitar(cerrado, Vector3(50, 0, -50), 0.0, 0.4)
	_comprobar(is_equal_approx(p.x, 9.6) and is_equal_approx(p.z, -4.6), "mapa cerrado: muros invisibles en el borde")
	_comprobar(T.limitar(T.leer({}), Vector3(500, 0, 0), 0.0, 0.4).x == 500.0, "mapa abierto: sin muros")
	# Enemigos.
	v = T.velocidad_enemigo(plano, agua, Vector3(2, -5, 3), false, 0.1)
	_comprobar(is_equal_approx(v.z, 0.0) and is_equal_approx(v.x, 1.1) and is_equal_approx(v.y, -2.5), "enemigo en 2D y en el agua")
	# Luz.
	_comprobar(is_equal_approx(T.hora(T.leer({"juego": {"luz": {"hora": 20}}}), 12345.0), 20.0), "sin ciclo: hora fija")
	var ciclo := T.leer({"juego": {"luz": {"ciclo": true, "duracion": 100, "hora": 6}}})
	_comprobar(is_equal_approx(T.hora(ciclo, 1050.0), 18.0), "con ciclo: la mitad del día después, 18 h")

	# Biblioteca: acabados de los bloques y estilos de los NPC (se revisan como el resto del mundo).
	var base_mundo := {"formato": "semilla-mundo", "version": 2, "nombre": "x", "bloques": [{"pos": [0, 0, 0], "tam": [1, 1, 1], "acabado": "ladrillo"}],
		"npcs": [{"id": "g", "nombre": "Guardia", "pos": [0, 0, 0], "estilo": "guardia", "dialogo": ["¡Alto!"]}]}
	_comprobar(Mundo.validar(base_mundo) == "", "un bloque de ladrillo y un NPC guardia son válidos")
	var malo := base_mundo.duplicate(true)
	malo["bloques"][0]["acabado"] = "oro"
	_comprobar(Mundo.validar(malo).contains("acabado desconocido"), "un acabado que no existe se explica")
	malo = base_mundo.duplicate(true)
	malo["npcs"][0]["estilo"] = "dragon"
	_comprobar(Mundo.validar(malo).contains("estilo desconocido"), "un estilo de NPC que no existe se explica")
	for a in Aspecto.ACABADOS:
		var img: Image = Aspecto.imagen_acabado(a)
		if img.get_width() != 128 or absf(img.get_pixel(0, 64).r - img.get_pixel(127, 64).r) > 0.25:
			_comprobar(false, "la textura de «%s» se genera y se repite" % a)
	_comprobar(true, "las %d texturas de acabado se generan (sin archivos)" % Aspecto.ACABADOS.size())
	print("RESULTADO: %s (%d fallos)" % ["TODO BIEN" if _fallos == 0 else "HAY FALLOS", _fallos])
	quit(0 if _fallos == 0 else 1)


func _comprobar(condicion: bool, texto: String) -> void:
	print(("  OK    " if condicion else "  FALLA ") + texto)
	if not condicion:
		_fallos += 1
