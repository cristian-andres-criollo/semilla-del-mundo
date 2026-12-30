extends SceneTree
## Crea un mundo de prueba con contenido propio (sin archivos ajenos):
##   CARPETA/castillo.seed y CARPETA/castillo/ con torre.glb, piedra.png y pitido.wav.
## Uso:  godot --headless --path . -s res://pruebas/recursos_de_prueba.gd -- CARPETA
## Desde otra prueba: RecursosDePrueba.crear_en("user://...") devuelve la ruta del .seed.


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	if args.is_empty():
		print("Uso: -s res://pruebas/recursos_de_prueba.gd -- CARPETA")
		quit(1)
		return
	var ruta := crear_en(args[0])
	print("[Prueba] Mundo con recursos creado en %s" % ruta)
	quit(0)


static func crear_en(carpeta: String, id := "castillo") -> String:
	var dir := carpeta + "/" + id
	DirAccess.make_dir_recursive_absolute(dir)
	_guardar(dir + "/torre.glb", torre_glb())
	_guardar(dir + "/piedra.png", piedra_png())
	_guardar(dir + "/pitido.wav", pitido_wav())
	var mundo := {
		"formato": "semilla-mundo", "version": 2, "nombre": "Castillo de prueba",
		"descripcion": "Mundo de pruebas con modelos, texturas y sonidos propios.",
		"aparicion": {"centro": [0, 1, 0], "radio": 0},
		"limite_caida": -20,
		"recursos": {
			"torre": {"tipo": "modelo", "archivo": "torre.glb"},
			"piedra": {"tipo": "textura", "archivo": "piedra.png"},
			"pitido": {"tipo": "sonido", "archivo": "pitido.wav"},
		},
		"musica": "pitido",
		"bloques": [
			{"pos": [0, -0.5, 0], "tam": [30, 1, 30], "color": "#c8c8c8", "textura": "piedra", "escala_textura": 2},
			{"pos": [6, 1, 6], "tam": [2, 2, 2], "textura": "piedra"},
		],
		"modelos": [
			{"recurso": "torre", "pos": [-6, 0, -6], "giro": 45, "solido": true},
			{"recurso": "torre", "pos": [6, 0, -6], "escala": 0.5},
		],
		"zonas": {"campana": {"centro": [0, 0, 0], "radio": 2}},
		"eventos": [
			{"id": "bienvenida", "cuando": "entrar_zona", "zona": "campana", "una_vez_por_jugador": true,
				"hacer": [{"sonido": "pitido"}, {"mensaje": "Entras en el patio del castillo."}]},
			{"id": "campana", "cuando": "cada", "segundos": 4, "si": "jugadores > 0",
				"hacer": [{"sonido": "pitido"}, {"mensaje": "Suena la campana del castillo."}]},
		],
		"tipos_enemigo": {
			"guardia": {"nombre": "Guardia de piedra", "modelo": "torre", "tamano": 0.6, "vida": 30,
				"ataque": 1, "defensa": 0, "velocidad": 0, "vision": 4, "experiencia": 5, "reaparicion": 5},
		},
		"enemigos": [{"tipo": "guardia", "pos": [3, 1, 3]}],
		"npcs": [{"id": "vigia", "nombre": "Vigía", "pos": [-3, 0, 3], "modelo": "torre", "escala": 0.4,
			"dialogo": ["Bienvenido al castillo."]}],
	}
	var ruta := carpeta + "/%s.seed" % id
	var archivo := FileAccess.open(ruta, FileAccess.WRITE)
	archivo.store_string(JSON.stringify(mundo, "\t"))
	archivo.close()
	return ruta


## Una torre: un cilindro con un cono encima, exportada a glTF binario.
static func torre_glb() -> PackedByteArray:
	var raiz := Node3D.new()
	raiz.name = "Torre"
	var cuerpo := MeshInstance3D.new()
	cuerpo.name = "Cuerpo"
	var cilindro := CylinderMesh.new()
	cilindro.height = 3.0
	cilindro.top_radius = 0.8
	cilindro.bottom_radius = 1.0
	cuerpo.mesh = cilindro
	cuerpo.position.y = 1.5
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.6, 0.55, 0.5)
	cuerpo.material_override = material
	raiz.add_child(cuerpo)
	var techo := MeshInstance3D.new()
	techo.name = "Techo"
	var cono := CylinderMesh.new()
	cono.top_radius = 0.0
	cono.bottom_radius = 1.1
	cono.height = 1.2
	techo.mesh = cono
	techo.position.y = 3.6
	var material_techo := StandardMaterial3D.new()
	material_techo.albedo_color = Color(0.7, 0.2, 0.2)
	techo.material_override = material_techo
	raiz.add_child(techo)
	var documento := GLTFDocument.new()
	var estado := GLTFState.new()
	documento.append_from_scene(raiz, estado)
	var bytes := documento.generate_buffer(estado)
	raiz.free()
	return bytes


## Un arco: dos pilares y un dintel encima (para la colisión por piezas), con una animación
## «mecerse» que inclina el dintel (para las animaciones de los modelos).
static func arco_glb() -> PackedByteArray:
	var raiz := Node3D.new()
	raiz.name = "Arco"
	for i in 3:
		var pieza := MeshInstance3D.new()
		pieza.name = ["PilarIzq", "PilarDer", "Dintel"][i]
		var caja := BoxMesh.new()
		caja.size = Vector3(5, 1, 1) if i == 2 else Vector3(1, 2, 1)
		pieza.mesh = caja
		pieza.position = [Vector3(-2, 1, 0), Vector3(2, 1, 0), Vector3(0, 3, 0)][i]
		raiz.add_child(pieza)
		pieza.owner = raiz
	var reproductor := AnimationPlayer.new()
	reproductor.name = "Animaciones"
	raiz.add_child(reproductor)
	reproductor.owner = raiz
	var anim := Animation.new()
	anim.length = 2.0
	var pista := anim.add_track(Animation.TYPE_ROTATION_3D)
	anim.track_set_path(pista, NodePath("Dintel"))
	anim.rotation_track_insert_key(pista, 0.0, Quaternion.IDENTITY)
	anim.rotation_track_insert_key(pista, 1.0, Quaternion(Vector3.BACK, 0.1))
	anim.rotation_track_insert_key(pista, 2.0, Quaternion.IDENTITY)
	var biblioteca := AnimationLibrary.new()
	biblioteca.add_animation("mecerse", anim)
	reproductor.add_animation_library("", biblioteca)
	var documento := GLTFDocument.new()
	var estado := GLTFState.new()
	documento.append_from_scene(raiz, estado)
	var bytes := documento.generate_buffer(estado)
	raiz.free()
	return bytes


## Una textura de piedra: un damero gris de 64 × 64.
static func piedra_png() -> PackedByteArray:
	var imagen := Image.create(64, 64, false, Image.FORMAT_RGB8)
	for y in 64:
		for x in 64:
			var claro := ((x / 16) + (y / 16)) % 2 == 0
			var v := 0.62 if claro else 0.45
			imagen.set_pixel(x, y, Color(v, v, v * 0.95))
	return imagen.save_png_to_buffer()


## Un pitido corto (0,2 s de una nota La) en WAV de 16 bits.
static func pitido_wav() -> PackedByteArray:
	var muestras := 8820
	var datos := PackedByteArray()
	datos.resize(muestras * 2)
	for i in muestras:
		var valor := int(sin(TAU * 440.0 * i / 44100.0) * 8000.0 * (1.0 - float(i) / muestras))
		datos.encode_s16(i * 2, valor)
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = 44100
	wav.stereo = false
	wav.data = datos
	var temporal := OS.get_user_data_dir() + "/pitido_%d.wav" % Time.get_ticks_usec()
	wav.save_to_wav(temporal)
	var bytes := FileAccess.get_file_as_bytes(temporal)
	DirAccess.remove_absolute(temporal)
	return bytes


static func _guardar(ruta: String, bytes: PackedByteArray) -> void:
	var archivo := FileAccess.open(ruta, FileAccess.WRITE)
	archivo.store_buffer(bytes)
	archivo.close()
