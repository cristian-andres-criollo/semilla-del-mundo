extends RefCounted
## Revisión de archivos glTF binarios (.glb y .vrm) que llegan de fuera: avatares
## de los jugadores (core/avatar.gd) y modelos de los mundos (core/recursos.gd).
##
## NUNCA se confía en ellos: antes de que Godot los lea se revisa el tamaño, la
## estructura, los límites (nodos, mallas, vértices, imágenes) y que no apunten
## a archivos externos (un glTF podría pedir leer otros archivos del disco).

const MAX_NODOS := 2000
const MAX_MALLAS := 200
const MAX_MATERIALES := 200
const MAX_IMAGENES := 64
const MAX_VERTICES := 600000
const MAX_LADO_IMAGEN := 4096

const _GLTF := 0x46546C67  # "glTF"
const _JSON := 0x4E4F534A
const _BIN := 0x004E4942


## Huella SHA-256 (en hexadecimal): identifica un archivo en la red y en las cachés.
static func huella(bytes: PackedByteArray) -> String:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(bytes)
	return ctx.finish().hex_encode()


## Revisa un glTF binario. "quien" es la palabra de los mensajes ("avatar", "modelo").
## Devuelve {ok: true, json} o {ok: false, motivo}.
static func validar(bytes: PackedByteArray, quien: String, max_bytes: int) -> Dictionary:
	if bytes.size() > max_bytes:
		return _error("El %s pesa %.1f MB (máximo %d MB)." % [quien, bytes.size() / 1048576.0, max_bytes / 1048576])
	if bytes.size() < 20 or bytes.decode_u32(0) != _GLTF or bytes.decode_u32(4) != 2:
		return _error("No es un archivo glTF binario (.glb/.vrm versión 2).")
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
		return _error("La descripción JSON del %s no es válida." % quien)

	# Nada de archivos externos: un .vrm debe traerlo todo dentro.
	for lista in ["buffers", "images"]:
		for elemento in _lista(json, lista):
			if not elemento is Dictionary:
				return _error("Estructura inválida en '%s'." % lista)
			if elemento.has("uri"):
				return _error("El %s apunta a archivos externos (no permitido)." % quien)
	# Límites para que nadie tumbe a los demás con un modelo gigante.
	if _lista(json, "nodes").size() > MAX_NODOS or _lista(json, "meshes").size() > MAX_MALLAS \
			or _lista(json, "materials").size() > MAX_MATERIALES or _lista(json, "images").size() > MAX_IMAGENES:
		return _error("El %s tiene demasiadas piezas (nodos, mallas, materiales o imágenes)." % quien)
	var vertices := 0
	for malla in _lista(json, "meshes"):
		for primitiva in (malla.get("primitives", []) if malla is Dictionary else []):
			var atributos: Variant = primitiva.get("attributes", {}) if primitiva is Dictionary else {}
			if atributos is Dictionary and atributos.has("POSITION"):
				var accesor: Variant = _elemento(json, "accessors", atributos["POSITION"])
				vertices += int(accesor.get("count", 0)) if accesor is Dictionary else 0
	if vertices > MAX_VERTICES:
		return _error("El %s tiene demasiados vértices (%d; máximo %d)." % [quien, vertices, MAX_VERTICES])
	# Imágenes: solo PNG o JPEG, y de tamaño razonable (una imagen pequeña en
	# disco puede ocupar muchísima memoria al abrirla).
	for imagen in _lista(json, "images"):
		var tipo := str(imagen.get("mimeType", ""))
		if tipo != "image/png" and tipo != "image/jpeg":
			return _error("Formato de imagen no admitido en el %s (%s)." % [quien, tipo])
		var vista: Variant = _elemento(json, "bufferViews", imagen.get("bufferView", -1))
		if not vista is Dictionary or bin_inicio < 0:
			return _error("Imagen del %s sin datos." % quien)
		var inicio := bin_inicio + int(vista.get("byteOffset", 0))
		var largo := int(vista.get("byteLength", 0))
		if inicio < bin_inicio or largo <= 0 or inicio + largo > bin_inicio + bin_largo:
			return _error("Imagen del %s fuera de los datos." % quien)
		var lado := lado_imagen(bytes, inicio, largo, tipo)
		if lado <= 0 or lado > MAX_LADO_IMAGEN:
			return _error("Una imagen del %s es demasiado grande o está dañada (máximo %d píxeles de lado)." % [quien, MAX_LADO_IMAGEN])

	return {"ok": true, "json": json}


## Lado mayor de una imagen PNG o JPEG leyendo solo su cabecera (0 si no se entiende).
static func lado_imagen(bytes: PackedByteArray, inicio: int, largo: int, tipo: String) -> int:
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
