extends SceneTree
## Prueba del contenido propio de los mundos (Fase F, parte 3): modelos, texturas
## y sonidos. Sin red ni ventana (el reparto por la red está en prueba_motor.sh).
## Uso (desde la carpeta semilla):
##   godot --headless --path . -s res://pruebas/prueba_recursos.gd

const Recursos = preload("res://core/recursos.gd")
const Mundo = preload("res://core/mundo.gd")
const RecursosDePrueba = preload("res://pruebas/recursos_de_prueba.gd")

var _fallos := 0


func _init() -> void:
	print("Prueba del contenido propio de los mundos")
	var carpeta := "user://prueba_recursos_%d" % Time.get_ticks_usec()
	var ruta := RecursosDePrueba.crear_en(carpeta)
	var datos := Mundo.cargar(ruta)
	_comprobar(not datos.is_empty(), "el mundo de prueba (castillo) es válido")
	var leidos := Recursos.leer_del_mundo(ruta, datos)
	_comprobar(leidos["ok"] and leidos["recursos"].size() == 3, "el servidor lee y revisa sus 3 recursos")

	print("Construir:")
	var torre := RecursosDePrueba.torre_glb()
	var png := RecursosDePrueba.piedra_png()
	var wav := RecursosDePrueba.pitido_wav()
	var modelo: Variant = Recursos.construir("modelo", "glb", torre)
	_comprobar(modelo is Node3D and (modelo as Node).find_children("*", "MeshInstance3D", true, false).size() == 2,
		"un modelo .glb se construye con sus mallas")
	if modelo is Node:
		(modelo as Node).free()
	# Colisión por piezas y animaciones del modelo.
	var arco: Variant = Recursos.construir("modelo", "glb", RecursosDePrueba.arco_glb())
	if arco is Node3D:
		var piezas := Mundo.cajas_modelo(arco, true)
		var entera := Mundo.cajas_modelo(arco, false)
		var tapa := func(c: AABB) -> bool: return c.grow(-0.01).has_point(Vector3(0, 1, 0))
		_comprobar(piezas.size() == 3 and not piezas.any(tapa), "colisión por piezas: 3 cajas y el hueco del arco queda libre")
		_comprobar(entera.size() == 1 and tapa.call(entera[0]), "colisión de caja: una sola que tapa el hueco")
		var reproductores := (arco as Node).find_children("*", "AnimationPlayer", true, false)
		_comprobar(reproductores.size() == 1 and (reproductores[0] as AnimationPlayer).has_animation("mecerse"),
			"el modelo trae su animación «mecerse»")
		(arco as Node).free()
	else:
		_comprobar(false, "el arco .glb se construye")
	_comprobar(Recursos.construir("textura", "png", png) is Texture2D, "una textura .png se construye")
	_comprobar(Recursos.construir("sonido", "wav", wav) is AudioStreamWAV, "un sonido .wav se construye")

	print("Archivos rechazados:")
	_rechaza("modelo", "glb", torre.slice(0, 200), "incompleto", "un modelo cortado a medias")
	_rechaza("modelo", "glb", png, "No es un archivo glTF", "una imagen con nombre de modelo")
	_rechaza("textura", "png", wav, "no es una imagen PNG", "un sonido con nombre de imagen")
	_rechaza("textura", "png", _png_falso(5000, 16), "5000 píxeles", "una textura gigante (bomba de memoria)")
	_rechaza("sonido", "ogg", wav, "no es un sonido OGG", "un WAV con nombre de OGG")
	_rechaza("sonido", "wav", png, "no es un sonido WAV", "una imagen con nombre de sonido")
	var enorme := PackedByteArray()
	enorme.resize(int(Recursos.MAX_BYTES["sonido"]) + 1)
	_rechaza("sonido", "wav", enorme, "pesa", "un sonido de más de 8 MB")
	_comprobar(Recursos.construir("textura", "png", wav) == null, "lo que no pasa la revisión no se construye")

	print("Errores que el creador ve al cargar su mundo:")
	_error({"recursos": {"torre": {"tipo": "modelo", "archivo": "../../secretos.glb"}}}, "sin carpetas",
		"un archivo fuera de la carpeta del mundo")
	_error({"recursos": {"torre": {"tipo": "modelo", "archivo": "torre.png"}}}, "debe ser glb", "una extensión que no corresponde")
	_error({"recursos": {"x": {"tipo": "video", "archivo": "x.mp4"}}}, "necesita 'tipo'", "un tipo que no existe")
	_error({"modelos": [{"recurso": "nada", "pos": [0, 0, 0]}]}, "el recurso 'nada'", "un modelo que no está en 'recursos'")
	_error({"recursos": {"p": {"tipo": "textura", "archivo": "p.png"}}, "modelos": [{"recurso": "p", "pos": [0, 0, 0]}]},
		"no es un modelo", "usar una textura como modelo")
	_error({"musica": "nada"}, "'musica'", "una música que no existe")
	var con_bloque := {"bloques": [{"pos": [0, 0, 0], "tam": [1, 1, 1], "textura": "nada"}]}
	_error(con_bloque, "el bloque 0", "una textura de bloque que no existe")
	_error({"eventos": [{"cuando": "entrar_mundo", "hacer": [{"sonido": "nada"}]}]}, "el recurso 'nada'",
		"un sonido de evento que no existe")
	# Falta un archivo en la carpeta: el servidor no arranca y dice cuál.
	DirAccess.remove_absolute(carpeta + "/castillo/pitido.wav")
	var sin_archivo := Recursos.leer_del_mundo(ruta, datos)
	_comprobar(not sin_archivo["ok"] and str(sin_archivo["motivo"]).contains("falta el archivo del recurso 'pitido'"),
		"si falta un archivo, el servidor dice cuál")
	# Un archivo dañado en la carpeta: tampoco arranca.
	var archivo := FileAccess.open(carpeta + "/castillo/pitido.wav", FileAccess.WRITE)
	archivo.store_buffer(png)
	archivo.close()
	var danado := Recursos.leer_del_mundo(ruta, datos)
	_comprobar(not danado["ok"] and str(danado["motivo"]).contains("no es un sonido WAV"), "si un archivo está dañado, el servidor lo dice")

	_borrar(carpeta)
	print("RESULTADO: %s (%d fallos)" % ["TODO BIEN" if _fallos == 0 else "HAY FALLOS", _fallos])
	quit(_fallos)


func _rechaza(tipo: String, extension: String, bytes: PackedByteArray, motivo: String, descripcion: String) -> void:
	var r := Recursos.validar(tipo, extension, bytes)
	_comprobar(not r["ok"] and str(r.get("motivo", "")).contains(motivo), "se rechaza %s" % descripcion)
	if r["ok"] or not str(r.get("motivo", "")).contains(motivo):
		print("        resultado: %s" % r)


func _error(extra: Dictionary, contiene: String, descripcion: String) -> void:
	var mundo := {"formato": "semilla-mundo", "version": 2, "nombre": "Prueba",
		"bloques": [{"pos": [0, 0, 0], "tam": [1, 1, 1]}], "zonas": {}}
	mundo.merge(extra, true)
	var error := Mundo.validar(mundo)
	_comprobar(error.contains(contiene), "avisa: %s" % descripcion)
	if not error.contains(contiene):
		print("        mensaje recibido: «%s»" % error)


## Solo la cabecera de un PNG de ancho × alto.
func _png_falso(ancho: int, alto: int) -> PackedByteArray:
	var p := PackedByteArray([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0, 0, 0, 13, 0x49, 0x48, 0x44, 0x52])
	for v in [ancho, alto]:
		p.append_array(PackedByteArray([(v >> 24) & 255, (v >> 16) & 255, (v >> 8) & 255, v & 255]))
	p.append_array(PackedByteArray([8, 6, 0, 0, 0, 0, 0, 0, 0]))
	return p


func _comprobar(condicion: bool, descripcion: String) -> void:
	if condicion:
		print("  OK    " + descripcion)
	else:
		print("  FALLO " + descripcion)
		_fallos += 1


func _borrar(ruta: String) -> void:
	var dir := DirAccess.open(ruta)
	if dir == null:
		return
	for sub in dir.get_directories():
		_borrar(ruta + "/" + sub)
	for f in dir.get_files():
		dir.remove(f)
	DirAccess.remove_absolute(ruta)
