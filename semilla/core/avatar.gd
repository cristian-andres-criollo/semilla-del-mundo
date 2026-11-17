extends RefCounted
## Avatares VRM (Fase D): leer, validar y construir el avatar 3D de un jugador.
##
## Un .vrm es un glTF binario (.glb) con una extensión que dice qué hueso es
## cada parte del cuerpo ("humanoide"). Se admiten VRM 0.x (extensión "VRM")
## y VRM 1.0 ("VRMC_vrm"). No hace falta ningún complemento: Godot lee el glTF
## y aquí se lee la extensión a mano. Los materiales MToon se ven como
## materiales normales (con su textura y color base).
##
## Los archivos llegan de otros jugadores por la red, así que NUNCA se confía
## en ellos: validar() revisa tamaño, estructura, límites y que no apunten a
## archivos externos ANTES de que Godot los lea. El servidor valida al recibir
## y cada cliente vuelve a validar antes de cargar.

const AnimadorAvatar = preload("res://core/avatar_animador.gd")

const MAX_BYTES := 32 * 1024 * 1024
const MAX_NODOS := 2000
const MAX_MALLAS := 200
const MAX_MATERIALES := 200
const MAX_IMAGENES := 64
const MAX_VERTICES := 600000
const MAX_LADO_IMAGEN := 4096
const ALTURA_MIN := 1.3   # el avatar se escala para quedar entre estas alturas (m)
const ALTURA_MAX := 2.0

## Huesos sin los que no se puede animar (nombres de VRM 1.0).
const HUESOS_NECESARIOS := ["hips", "spine", "head",
	"leftUpperArm", "leftLowerArm", "rightUpperArm", "rightLowerArm",
	"leftUpperLeg", "leftLowerLeg", "rightUpperLeg", "rightLowerLeg"]

const _GLTF := 0x46546C67  # "glTF"
const _JSON := 0x4E4F534A
const _BIN := 0x004E4942


## Huella SHA-256 (en hexadecimal): identifica el avatar en la red y en la caché.
static func huella(bytes: PackedByteArray) -> String:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(bytes)
	return ctx.finish().hex_encode()


static func huella_valida(texto: String) -> bool:
	return texto.length() == 64 and texto.is_valid_hex_number()


## Revisa un .vrm sin cargarlo. Devuelve:
##   {ok: true, version: 0|1, titulo, huesos: {hueso_humanoide: índice_de_nodo}}
##   {ok: false, motivo}
static func validar(bytes: PackedByteArray) -> Dictionary:
	if bytes.size() > MAX_BYTES:
		return _error("El avatar pesa %.1f MB (máximo %d MB)." % [bytes.size() / 1048576.0, MAX_BYTES / 1048576])
	if bytes.size() < 20 or bytes.decode_u32(0) != _GLTF or bytes.decode_u32(4) != 2:
		return _error("No es un archivo .vrm (glTF binario versión 2).")
	if bytes.decode_u32(8) != bytes.size():
		return _error("El archivo está incompleto o dañado.")
	# Trozos: JSON (obligatorio, el primero) y BIN (opcional).
	var largo_json := bytes.decode_u32(12)
	if bytes.decode_u32(16) != _JSON or 20 + largo_json > bytes.size():
		return _error("El archivo está dañado (falta la descripción JSON).")
	var bin_inicio := -1
	var bin_largo := 0
	var desde := 20 + largo_json
	if desde + 8 <= bytes.size():
		bin_largo = bytes.decode_u32(desde)
		if bytes.decode_u32(desde + 4) != _BIN or desde + 8 + bin_largo > bytes.size():
			return _error("El archivo está dañado (datos binarios).")
		bin_inicio = desde + 8
	var json: Variant = JSON.parse_string(bytes.slice(20, 20 + largo_json).get_string_from_utf8())
	if not json is Dictionary:
		return _error("La descripción JSON del avatar no es válida.")

	# Nada de archivos externos: un .vrm debe traerlo todo dentro.
	for lista in ["buffers", "images"]:
		for elemento in _lista(json, lista):
			if not elemento is Dictionary:
				return _error("Estructura inválida en '%s'." % lista)
			if elemento.has("uri"):
				return _error("El avatar apunta a archivos externos (no permitido).")
	# Límites para que nadie tumbe a los demás con un modelo gigante.
	if _lista(json, "nodes").size() > MAX_NODOS or _lista(json, "meshes").size() > MAX_MALLAS \
			or _lista(json, "materials").size() > MAX_MATERIALES or _lista(json, "images").size() > MAX_IMAGENES:
		return _error("El avatar tiene demasiadas piezas (nodos, mallas, materiales o imágenes).")
	var vertices := 0
	for malla in _lista(json, "meshes"):
		for primitiva in (malla.get("primitives", []) if malla is Dictionary else []):
			var atributos: Variant = primitiva.get("attributes", {}) if primitiva is Dictionary else {}
			if atributos is Dictionary and atributos.has("POSITION"):
				var accesor: Variant = _elemento(json, "accessors", atributos["POSITION"])
				vertices += int(accesor.get("count", 0)) if accesor is Dictionary else 0
	if vertices > MAX_VERTICES:
		return _error("El avatar tiene demasiados vértices (%d; máximo %d)." % [vertices, MAX_VERTICES])
	# Imágenes: solo PNG o JPEG, y de tamaño razonable (una imagen pequeña en
	# disco puede ocupar muchísima memoria al abrirla).
	for imagen in _lista(json, "images"):
		var tipo := str(imagen.get("mimeType", ""))
		if tipo != "image/png" and tipo != "image/jpeg":
			return _error("Formato de imagen no admitido en el avatar (%s)." % tipo)
		var vista: Variant = _elemento(json, "bufferViews", imagen.get("bufferView", -1))
		if not vista is Dictionary or bin_inicio < 0:
			return _error("Imagen del avatar sin datos.")
		var inicio := bin_inicio + int(vista.get("byteOffset", 0))
		var largo := int(vista.get("byteLength", 0))
		if inicio < bin_inicio or largo <= 0 or inicio + largo > bin_inicio + bin_largo:
			return _error("Imagen del avatar fuera de los datos.")
		var lado := _lado_imagen(bytes, inicio, largo, tipo)
		if lado <= 0 or lado > MAX_LADO_IMAGEN:
			return _error("Una imagen del avatar es demasiado grande o está dañada (máximo %d píxeles de lado)." % MAX_LADO_IMAGEN)

	# El humanoide de VRM 1.0 o 0.x.
	var extensiones: Variant = json.get("extensions", {})
	if not extensiones is Dictionary:
		return _error("No es un avatar VRM (sin extensiones).")
	var huesos := {}
	var version := -1
	var titulo := ""
	if extensiones.get("VRMC_vrm") is Dictionary:
		version = 1
		var vrm: Dictionary = extensiones["VRMC_vrm"]
		var meta: Variant = vrm.get("meta", {})
		titulo = str(meta.get("name", "")) if meta is Dictionary else ""
		var humanoide: Variant = vrm.get("humanoid", {})
		var lista: Variant = humanoide.get("humanBones", {}) if humanoide is Dictionary else {}
		if lista is Dictionary:
			for nombre in lista:
				if lista[nombre] is Dictionary:
					huesos[str(nombre)] = int(lista[nombre].get("node", -1))
	elif extensiones.get("VRM") is Dictionary:
		version = 0
		var vrm: Dictionary = extensiones["VRM"]
		var meta: Variant = vrm.get("meta", {})
		titulo = str(meta.get("title", "")) if meta is Dictionary else ""
		var humanoide: Variant = vrm.get("humanoid", {})
		var lista: Variant = humanoide.get("humanBones", []) if humanoide is Dictionary else []
		if lista is Array:
			for b in lista:
				if b is Dictionary:
					huesos[str(b.get("bone", ""))] = int(b.get("node", -1))
	else:
		return _error("No es un avatar VRM (falta la extensión VRM o VRMC_vrm).")
	var nodos := _lista(json, "nodes").size()
	for nombre in HUESOS_NECESARIOS:
		if not huesos.has(nombre) or huesos[nombre] < 0 or huesos[nombre] >= nodos:
			return _error("Al avatar le falta el hueso '%s'." % nombre)
	return {"ok": true, "version": version, "titulo": titulo.left(80), "huesos": huesos}


## Construye el avatar listo para ponerlo en la escena: mira hacia -Z (como
## los jugadores), con los pies en y = 0, escalado a una altura razonable y
## con un AnimadorAvatar dentro. Devuelve null si no se puede (motivo en consola).
## Tarda unas décimas de segundo: se puede llamar desde un hilo.
static func construir(bytes: PackedByteArray) -> Node3D:
	var info := validar(bytes)
	if not info["ok"]:
		push_warning("[Avatar] " + str(info["motivo"]))
		return null
	var documento := GLTFDocument.new()
	var estado := GLTFState.new()
	if documento.append_from_buffer(bytes, "", estado) != OK:
		push_warning("[Avatar] Godot no pudo leer el avatar.")
		return null
	var modelo := documento.generate_scene(estado) as Node3D
	if modelo == null:
		return null
	var esqueletos := modelo.find_children("*", "Skeleton3D", true, false)
	if esqueletos.size() != 1:
		push_warning("[Avatar] El avatar debe tener exactamente un esqueleto (tiene %d)." % esqueletos.size())
		modelo.free()
		return null
	var esqueleto: Skeleton3D = esqueletos[0]
	# Hueso humanoide -> índice de hueso del esqueleto (por el nombre del nodo glTF).
	var nodos := estado.get_nodes()
	var mapa := {}
	for nombre in info["huesos"]:
		var gltf: GLTFNode = nodos[int(info["huesos"][nombre])]
		var hueso := esqueleto.find_bone(gltf.resource_name)
		if hueso >= 0:
			mapa[nombre] = hueso
	for nombre in HUESOS_NECESARIOS:
		if not mapa.has(nombre):
			push_warning("[Avatar] El hueso '%s' no está en el esqueleto." % nombre)
			modelo.free()
			return null

	var raiz := Node3D.new()
	raiz.name = "Avatar"
	raiz.add_child(modelo)
	# VRM 1.0 mira hacia +Z y VRM 0.x hacia -Z; los jugadores, hacia -Z.
	if int(info["version"]) == 1:
		modelo.rotation.y = PI
	# Altura: lo más alto de sus mallas (o la cabeza, si las mallas no lo dicen bien).
	var altura := (_transformacion_en(modelo, esqueleto) * esqueleto.get_bone_global_rest(mapa["head"]).origin).y * 1.1
	for malla in modelo.find_children("*", "MeshInstance3D", true, false):
		var caja: AABB = _transformacion_en(modelo, malla) * (malla as MeshInstance3D).get_aabb()
		altura = maxf(altura, caja.end.y)
	altura = maxf(altura, 0.01)
	var escala := clampf(altura, ALTURA_MIN, ALTURA_MAX) / altura
	modelo.scale = Vector3.ONE * escala

	# El animador se prepara solo al entrar en la escena (también en las copias).
	var animador := AnimadorAvatar.new()
	animador.name = "Animador"
	raiz.add_child(animador)
	raiz.set_meta("huesos", mapa)
	raiz.set_meta("version", int(info["version"]))
	raiz.set_meta("titulo", info["titulo"])
	raiz.set_meta("altura", altura * escala)
	return raiz


static func _transformacion_en(raiz: Node3D, nodo: Node3D) -> Transform3D:
	# Transformación de "nodo" relativa a "raiz" (sin estar en el árbol de escena).
	var t := Transform3D.IDENTITY
	var actual: Node = nodo
	while actual != null and actual != raiz:
		if actual is Node3D:
			t = (actual as Node3D).transform * t
		actual = actual.get_parent()
	return t


## Lado mayor de una imagen PNG o JPEG leyendo solo su cabecera (0 si no se entiende).
static func _lado_imagen(bytes: PackedByteArray, inicio: int, largo: int, tipo: String) -> int:
	if tipo == "image/png":
		if largo < 24 or bytes.decode_u32(inicio) != 0x474E5089:  # "\x89PNG" leído al revés
			return 0
		return maxi(_u32_be(bytes, inicio + 16), _u32_be(bytes, inicio + 20))
	# JPEG: buscar el marcador SOF (C0-C3, C5-C7, C9-CB, CD-CF), que lleva el tamaño.
	if largo < 4 or bytes[inicio] != 0xFF or bytes[inicio + 1] != 0xD8:
		return 0
	var i := inicio + 2
	var fin := inicio + largo
	while i + 9 < fin:
		if bytes[i] != 0xFF:
			return 0
		var marcador := bytes[i + 1]
		var tramo := (bytes[i + 2] << 8) | bytes[i + 3]
		if marcador >= 0xC0 and marcador <= 0xCF and marcador not in [0xC4, 0xC8, 0xCC]:
			var alto := (bytes[i + 5] << 8) | bytes[i + 6]
			var ancho := (bytes[i + 7] << 8) | bytes[i + 8]
			return maxi(alto, ancho)
		if tramo < 2:
			return 0
		i += 2 + tramo
	return 0


static func _u32_be(bytes: PackedByteArray, i: int) -> int:
	return (bytes[i] << 24) | (bytes[i + 1] << 16) | (bytes[i + 2] << 8) | bytes[i + 3]


static func _lista(json: Dictionary, clave: String) -> Array:
	var v: Variant = json.get(clave, [])
	return v if v is Array else []


static func _elemento(json: Dictionary, clave: String, indice: Variant) -> Variant:
	var lista := _lista(json, clave)
	var i := int(indice) if (indice is int or indice is float) else -1
	return lista[i] if i >= 0 and i < lista.size() else null


static func _error(motivo: String) -> Dictionary:
	return {"ok": false, "motivo": motivo}
