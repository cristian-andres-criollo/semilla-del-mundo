extends SceneTree
## Prueba de los avatares VRM (sin red ni ventana): validar, rechazar archivos
## peligrosos o dañados, construir, animar y elegir el avatar propio.
## Uso (desde la carpeta semilla):
##   godot --headless --path . -s res://pruebas/prueba_avatares.gd

const Avatar = preload("res://core/avatar.gd")
const Avatares = preload("res://red/avatares.gd")
const VrmDePrueba = preload("res://pruebas/vrm_de_prueba.gd")
const Muneco = preload("res://core/muneco.gd")
const Aspecto = preload("res://core/aspecto.gd")

var _fallos := 0


func _init() -> void:
	print("Prueba de avatares VRM")
	var bytes := VrmDePrueba.crear("Cubo valiente")

	var info := Avatar.validar(bytes)
	_comprobar(info["ok"] and info["version"] == 1 and info["titulo"] == "Cubo valiente", "un VRM 1.0 válido pasa la revisión")
	_comprobar(info["ok"] and info["huesos"].has("leftUpperArm"), "se leen los huesos del humanoide")
	_comprobar(Avatar.huella_valida(Avatar.huella(bytes)) and Avatar.huella(bytes) != Avatar.huella(VrmDePrueba.crear("Otro")),
		"la huella SHA-256 identifica cada archivo")

	print("Rechazos:")
	_rechaza(PackedByteArray([1, 2, 3]), "No es un archivo", "un archivo que no es glTF")
	_rechaza(bytes.slice(0, bytes.size() - 100), "incompleto", "un archivo cortado a medias")
	_rechaza(_con_json(bytes, func(j: Dictionary) -> void: j["extensions"].erase("VRMC_vrm")), "No es un avatar VRM",
		"un glTF sin la extensión VRM")
	_rechaza(_con_json(bytes, func(j: Dictionary) -> void: j["extensions"]["VRMC_vrm"]["humanoid"]["humanBones"].erase("head")),
		"falta el hueso 'head'", "un humanoide sin cabeza")
	_rechaza(_con_json(bytes, func(j: Dictionary) -> void: j["buffers"][0]["uri"] = "../../secretos.bin"),
		"archivos externos", "un buffer que apunta a un archivo externo")
	_rechaza(_con_json(bytes, func(j: Dictionary) -> void: j["images"] = [{"uri": "file:///etc/passwd"}]),
		"archivos externos", "una imagen que apunta a un archivo externo")
	_rechaza(_con_json(bytes, func(j: Dictionary) -> void: j["accessors"][j["meshes"][0]["primitives"][0]["attributes"]["POSITION"]]["count"] = 10000000),
		"demasiados vértices", "un modelo con demasiados vértices")
	_rechaza(_con_imagen(bytes, "image/png", _png(10000, 16)), "demasiado grande", "una imagen PNG gigante (bomba de memoria)")
	_rechaza(_con_imagen(bytes, "image/webp", _png(16, 16)), "Formato de imagen", "un formato de imagen no admitido")
	_comprobar(Avatar.validar(_con_imagen(bytes, "image/png", _png(512, 512)))["ok"], "una imagen PNG normal se acepta")
	var enorme := PackedByteArray()
	enorme.resize(Avatar.MAX_BYTES + 1)
	_rechaza(enorme, "pesa", "un archivo de más de 32 MB")

	print("Construir y animar:")
	var avatar := Avatar.construir(bytes)
	_comprobar(avatar != null and avatar.get_node_or_null("Animador") != null, "se construye el avatar con su animador")
	var altura: float = avatar.get_meta("altura", 0.0) if avatar else 0.0
	_comprobar(altura >= Avatar.ALTURA_MIN and altura <= Avatar.ALTURA_MAX, "queda de una altura razonable (%.2f m)" % altura)
	_comprobar(avatar != null and absf((avatar.get_child(0) as Node3D).rotation.y - PI) < 0.01, "un VRM 1.0 se gira para mirar hacia -Z")
	_comprobar(Avatar.construir(bytes.slice(0, 50)) == null, "un archivo inválido no se construye")
	if avatar:
		root.add_child(avatar)  # el animador se prepara al entrar en la escena
		await process_frame
		var animador: Node = avatar.get_node("Animador")
		var esqueleto: Skeleton3D = avatar.find_children("*", "Skeleton3D", true, false)[0]
		var brazo := _direccion(esqueleto, "leftUpperArm", "leftLowerArm")
		_comprobar(brazo.y < -0.8, "baja los brazos desde la pose T (dirección %s)" % brazo.snapped(Vector3.ONE * 0.01))
		var pierna_quieta := _direccion(esqueleto, "leftUpperLeg", "leftLowerLeg")
		animador.velocidad = 6.0
		for i in 12:
			animador._aplicar(0.05)
		var pierna := _direccion(esqueleto, "leftUpperLeg", "leftLowerLeg")
		_comprobar(pierna.distance_to(pierna_quieta) > 0.1, "al caminar mueve las piernas")
		animador.velocidad = 0.0
		for i in 40:
			animador._aplicar(0.05)
		var mano_antes := _direccion(esqueleto, "rightUpperArm", "rightLowerArm")
		animador.atacar()
		animador._aplicar(0.17)
		var mano := _direccion(esqueleto, "rightUpperArm", "rightLowerArm")
		_comprobar(mano.y > mano_antes.y + 0.5, "al atacar levanta el brazo derecho")
		# Salta, cae y muere.
		for i in 20:
			animador._aplicar(0.05)
		var muslo_quieto := _direccion(esqueleto, "leftUpperLeg", "leftLowerLeg")
		animador.velocidad_vertical = 5.0
		for i in 20:
			animador._aplicar(0.05)
		_comprobar(_direccion(esqueleto, "leftUpperLeg", "leftLowerLeg").distance_to(muslo_quieto) > 0.3, "al saltar encoge una pierna")
		animador.velocidad_vertical = -8.0
		for i in 20:
			animador._aplicar(0.05)
		_comprobar(absf(_direccion(esqueleto, "leftUpperArm", "leftLowerArm").y) < 0.6, "al caer abre los brazos")
		animador.velocidad_vertical = 0.0
		var de_pie := avatar.transform
		animador.muerto = true
		for i in 30:
			animador._aplicar(0.05)
		_comprobar(avatar.transform.basis.y.dot(Vector3.UP) < 0.1, "al morir queda tumbado")
		animador.muerto = false
		for i in 20:
			animador._aplicar(0.05)
		_comprobar(avatar.transform.is_equal_approx(de_pie), "al revivir se levanta como estaba")
		var copia := avatar.duplicate() as Node3D
		root.add_child(copia)
		await process_frame
		_comprobar(copia.get_node("Animador")._esqueleto != null, "una copia del avatar también se anima")
		copia.free()
		avatar.free()

	print("Huesos elásticos (pelo, ropa):")
	var info_pelo := Avatar.validar(bytes)
	_comprobar(info_pelo["cadenas"].size() == 1 and info_pelo["cadenas"][0]["nodos"].size() == 3
		and is_equal_approx(info_pelo["cadenas"][0]["rigidez"], 0.8) and info_pelo["choques"].size() == 1,
		"se leen las cadenas elásticas (VRMC_springBone) y las esferas de choque")
	Engine.set_meta("simular_elasticos", true)
	var calidad_av := Aspecto.calidad()
	Aspecto._calidad = "media"
	var con_pelo := Avatar.construir(bytes)
	var simulador: Node = con_pelo.find_child("HuesosElasticos", true, false) if con_pelo else null
	_comprobar(simulador is SpringBoneSimulator3D and simulador.get_setting_count() == 1
		and simulador.get_child_count() == 1 and con_pelo.get_meta("cadenas") == 1,
		"el pelo se mueve con el simulador del motor y choca con la cabeza")
	if simulador:
		root.add_child(con_pelo)
		var esqueleto_pelo: Skeleton3D = simulador.get_parent()
		var punta := esqueleto_pelo.find_bone("pelo3")
		# La pose con el pelo ya movido se lee cuando el esqueleto termina de actualizarse.
		var poses_pelo := []
		esqueleto_pelo.skeleton_updated.connect(func() -> void: poses_pelo.append(esqueleto_pelo.get_bone_global_pose(punta).origin))
		for i in 20:   # el avatar corre hacia un lado: el pelo se queda atrás
			con_pelo.position.x += 0.3
			await process_frame
		var desvio := 0.0
		for p in poses_pelo:
			desvio = maxf(desvio, (p as Vector3).distance_to(poses_pelo[0]))
		_comprobar(desvio > 0.01, "al moverse, el mechón se balancea (%.2f m)" % desvio)
		con_pelo.free()
	elif con_pelo:
		con_pelo.free()
	Aspecto._calidad = "baja"
	var sin_pelo := Avatar.construir(bytes)
	_comprobar(sin_pelo != null and sin_pelo.find_child("HuesosElasticos", true, false) == null, "en calidad baja no se simula (ahorra CPU)")
	if sin_pelo:
		sin_pelo.free()
	Aspecto._calidad = calidad_av
	Engine.remove_meta("simular_elasticos")
	var raro := VrmDePrueba.crear("Raro")
	var estropear := func(j: Dictionary) -> void:
		j["extensions"]["VRMC_springBone"]["springs"] = [{"joints": [{"node": 99999}, "basura"]}, "x"]
		j["extensions"]["VRMC_springBone"]["colliders"] = "no"
	var info_raro := Avatar.validar(_con_json(raro, estropear))
	_comprobar(info_raro["ok"] and info_raro["cadenas"].is_empty(), "unas cadenas mal escritas se ignoran (el avatar sigue sirviendo)")

	print("Expresiones de la cara:")
	var info_cara := Avatar.validar(bytes)
	_comprobar(info_cara["expresiones"]["parpadeo"].size() == 1 and info_cara["expresiones"]["boca"].size() == 1,
		"se leen el parpadeo y la boca del VRM")
	var con_cara := Avatar.construir(bytes)
	root.add_child(con_cara)
	await process_frame
	var animador_cara: Node = con_cara.get_node("Animador")
	animador_cara._proximo_parpadeo = 0.0
	var ojos_max := 0.0
	for i in 12:
		await process_frame
		ojos_max = maxf(ojos_max, animador_cara.expresion("parpadeo"))
	_comprobar(ojos_max > 0.5, "parpadea solo (%.2f)" % ojos_max)
	animador_cara.hablar(2.0)
	var boca_max := 0.0
	for i in 20:
		await process_frame
		boca_max = maxf(boca_max, animador_cara.expresion("boca"))
	_comprobar(boca_max > 0.3, "al hablar en el chat mueve la boca (%.2f)" % boca_max)
	animador_cara.muerto = true
	await process_frame
	_comprobar(animador_cara.expresion("parpadeo") > 0.99, "al morir cierra los ojos")
	con_cara.free()

	print("Elegir el avatar propio:")
	Avatares.carpeta = "user://prueba_avatares_%d" % Time.get_ticks_usec()
	var ruta := Avatares.carpeta + "_origen.vrm"
	var archivo := FileAccess.open(ruta, FileAccess.WRITE)
	archivo.store_buffer(bytes)
	archivo.close()
	var r := Avatares.elegir(ruta)
	_comprobar(r["ok"] and r["huella"] == Avatar.huella(bytes) and Avatares.elegido() == r["huella"],
		"elegir un .vrm lo guarda en la caché y se recuerda")
	archivo = FileAccess.open(ruta, FileAccess.WRITE)
	archivo.store_buffer(bytes.slice(0, 200))
	archivo.close()
	_comprobar(not Avatares.elegir(ruta)["ok"] and Avatares.elegido() == r["huella"], "elegir un archivo dañado no cambia el avatar")
	Avatares.quitar()
	_comprobar(Avatares.elegido() == "", "quitar el avatar vuelve a la cápsula")
	DirAccess.remove_absolute(ruta)
	_borrar(Avatares.carpeta)

	print("Rendimiento de los personajes:")
	for estilo in ["jugador"] + Muneco.ESTILOS_NPC.keys():
		var m := Muneco.crear(Color.RED, estilo)
		root.add_child(m)
		var mallas := m.find_children("*", "MeshInstance3D", true, false).size()
		_comprobar(mallas <= 12, "un muñeco «%s» se dibuja con pocas mallas (%d)" % [estilo, mallas])
		m.free()
	var con_lod := Muneco.crear(Color.RED, "guardia")
	var lejano: MeshInstance3D = con_lod.get_node_or_null("Lejano")
	var cercanas := con_lod.find_children("*", "MeshInstance3D", true, false).filter(func(m: Node) -> bool: return m != lejano)
	_comprobar(lejano != null and lejano.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		and lejano.visibility_range_begin > 0.0 and cercanas.all(func(m: Node) -> bool:
			return is_equal_approx((m as MeshInstance3D).visibility_range_end, lejano.visibility_range_begin)),
		"lejos de la cámara, el muñeco es una sola malla sin sombra (desde %.0f m)" % (lejano.visibility_range_begin if lejano else 0.0))
	con_lod.free()
	var triangulos := {}
	var calidad_antes := Aspecto.calidad()
	for q in ["baja", "alta"]:
		Aspecto._calidad = q
		var m := Muneco.crear(Color.RED)
		var t := 0
		for mi in m.find_children("*", "MeshInstance3D", true, false):
			t += (mi as MeshInstance3D).mesh.get_faces().size() / 3
		triangulos[q] = t
		m.free()
	Aspecto._calidad = calidad_antes
	_comprobar(triangulos["baja"] * 2 < triangulos["alta"],
		"en calidad baja el muñeco tiene menos de la mitad de triángulos (%d contra %d)" % [triangulos["baja"], triangulos["alta"]])
	var fps_antes := Aspecto.limite_fps()
	Aspecto.guardar_limite_fps(30)
	_comprobar(Aspecto.limite_fps() == 30, "el límite de FPS elegido se recuerda")
	Aspecto.guardar_limite_fps(7)
	_comprobar(Aspecto.limite_fps() == 60, "un límite de FPS raro vuelve a 60")
	Aspecto.guardar_limite_fps(fps_antes)

	print("RESULTADO: %s (%d fallos)" % ["TODO BIEN" if _fallos == 0 else "HAY FALLOS", _fallos])
	quit(_fallos)


func _rechaza(bytes: PackedByteArray, motivo: String, descripcion: String) -> void:
	var r := Avatar.validar(bytes)
	_comprobar(not r["ok"] and str(r.get("motivo", "")).contains(motivo),
		"se rechaza %s%s" % [descripcion, "" if not r["ok"] else " (¡lo aceptó!)"])
	if not r["ok"] and not str(r.get("motivo", "")).contains(motivo):
		print("        motivo recibido: " + str(r["motivo"]))


## Dirección (en el espacio del esqueleto) de un hueso hacia el siguiente, con la pose actual.
func _direccion(esqueleto: Skeleton3D, desde: String, hasta: String) -> Vector3:
	var a := esqueleto.get_bone_global_pose(esqueleto.find_bone(desde)).origin
	var b := esqueleto.get_bone_global_pose(esqueleto.find_bone(hasta)).origin
	return (b - a).normalized()


## Copia del .vrm con el JSON cambiado por "cambio".
func _con_json(bytes: PackedByteArray, cambio: Callable, bin_extra := PackedByteArray()) -> PackedByteArray:
	var largo_json := bytes.decode_u32(12)
	var json: Dictionary = JSON.parse_string(bytes.slice(20, 20 + largo_json).get_string_from_utf8())
	cambio.call(json)
	var bin := bytes.slice(20 + largo_json + 8)
	bin.append_array(bin_extra)
	while bin.size() % 4 != 0:
		bin.append(0)
	if json.has("buffers"):
		json["buffers"][0]["byteLength"] = bin.size()
	var texto := JSON.stringify(json).to_utf8_buffer()
	while texto.size() % 4 != 0:
		texto.append(0x20)
	var salida := PackedByteArray()
	salida.resize(28)
	salida.encode_u32(0, 0x46546C67)
	salida.encode_u32(4, 2)
	salida.encode_u32(8, 28 + texto.size() + bin.size())
	salida.encode_u32(12, texto.size())
	salida.encode_u32(16, 0x4E4F534A)
	var cabecera_bin := PackedByteArray()
	cabecera_bin.resize(8)
	cabecera_bin.encode_u32(0, bin.size())
	cabecera_bin.encode_u32(4, 0x004E4942)
	return salida.slice(0, 20) + texto + cabecera_bin + bin


## Copia del .vrm con una imagen nueva (sus bytes van al final de los datos binarios).
func _con_imagen(bytes: PackedByteArray, tipo: String, imagen: PackedByteArray) -> PackedByteArray:
	var largo_json := bytes.decode_u32(12)
	var bin_actual := bytes.decode_u32(20 + largo_json)
	return _con_json(bytes, func(j: Dictionary) -> void:
		var vistas: Array = j.get("bufferViews", [])
		vistas.append({"buffer": 0, "byteOffset": bin_actual, "byteLength": imagen.size()})
		j["bufferViews"] = vistas
		j["images"] = [{"mimeType": tipo, "bufferView": vistas.size() - 1}], imagen)


## Cabecera de un PNG de ancho x alto (no hace falta la imagen entera para la revisión).
func _png(ancho: int, alto: int) -> PackedByteArray:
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
	for archivo in dir.get_files():
		dir.remove(archivo)
	DirAccess.remove_absolute(ruta)
