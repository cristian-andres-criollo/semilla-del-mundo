extends RefCounted
## Contenido propio de cada mundo (Fase F, parte 3): modelos 3D, texturas y sonidos.
##
## Un mundo "castillo.seed" guarda sus archivos en la carpeta "castillo/", al
## lado, y los declara en el .seed:
##   "recursos": {
##     "torre":  { "tipo": "modelo",  "archivo": "torre.glb" },
##     "piedra": { "tipo": "textura", "archivo": "piedra.png" },
##     "tema":   { "tipo": "sonido",  "archivo": "tema.ogg" }
##   }
## El servidor los lee y los revisa al arrancar; los jugadores los descargan
## (red/recursos_red.gd) y los vuelven a revisar antes de abrirlos. Ver el README.

const Glb = preload("res://core/glb.gd")
const Wasm = preload("res://core/wasm.gd")

const TIPOS := {
	"modelo": ["glb"],
	"textura": ["png", "jpg", "jpeg"],
	"sonido": ["ogg", "wav", "mp3"],
	"wasm": ["wasm"],  # código avanzado, solo del servidor (especificacion/wasm.md)
}
const MAX_BYTES := {"modelo": 16 * 1024 * 1024, "textura": 8 * 1024 * 1024, "sonido": 8 * 1024 * 1024,
	"wasm": Wasm.MAX_BYTES}
const MAX_RECURSOS := 64
const MAX_TOTAL := 64 * 1024 * 1024
const MAX_LADO_TEXTURA := 2048

static var _regex_nombre := RegEx.create_from_string("^[a-z_][a-z0-9_]{0,29}$")
static var _regex_archivo := RegEx.create_from_string("^[A-Za-z0-9_-][A-Za-z0-9_.-]{0,63}$")


## Carpeta de los recursos de un mundo: "res://mundos/castillo.seed" -> "res://mundos/castillo".
static func carpeta_de(ruta_seed: String) -> String:
	return ruta_seed.get_basename()


## Revisa la sección "recursos" del .seed (sin leer archivos). "" si está bien.
static func validar_declaracion(d: Dictionary) -> String:
	var recursos: Variant = d.get("recursos", {})
	if not recursos is Dictionary or recursos.size() > MAX_RECURSOS:
		return "'recursos' debe ser un objeto con hasta %d recursos" % MAX_RECURSOS
	for nombre in recursos:
		var r: Variant = recursos[nombre]
		if not _regex_nombre.search(str(nombre)) or not r is Dictionary:
			return "el recurso '%s' debe tener un nombre en minúsculas y ser un objeto { }" % nombre
		var tipo := str(r.get("tipo", ""))
		if not TIPOS.has(tipo):
			return "el recurso '%s' necesita 'tipo': uno de %s" % [nombre, ", ".join(TIPOS.keys())]
		var archivo := str(r.get("archivo", ""))
		# Solo un nombre de archivo, sin carpetas: nadie puede leer fuera de la carpeta del mundo.
		if not _regex_archivo.search(archivo) or archivo.contains(".."):
			return "el recurso '%s' necesita 'archivo': solo el nombre (sin carpetas), por ejemplo \"torre.glb\"" % nombre
		if not archivo.get_extension().to_lower() in TIPOS[tipo]:
			return "el archivo del recurso '%s' debe ser %s" % [nombre, " o ".join(TIPOS[tipo])]
	return ""


## "" si un recurso con ese nombre existe y es de ese tipo; si no, el problema.
static func comprobar_uso(d: Dictionary, nombre: Variant, tipo: String, donde: String) -> String:
	var recursos: Dictionary = d.get("recursos", {}) if d.get("recursos") is Dictionary else {}
	if not recursos.has(str(nombre)):
		return "%s usa el recurso '%s', que no está en 'recursos'" % [donde, nombre]
	if str(recursos[str(nombre)].get("tipo", "")) != tipo:
		return "%s usa el recurso '%s', que no es un %s" % [donde, nombre, tipo]
	return ""


## Servidor: lee y revisa todos los archivos del mundo. Devuelve
##   {ok: true, recursos: {nombre: {tipo, extension, huella, bytes}}} o {ok: false, motivo}.
static func leer_del_mundo(ruta_seed: String, d: Dictionary) -> Dictionary:
	var resultado := {}
	var total := 0
	var carpeta := carpeta_de(ruta_seed)
	var recursos: Dictionary = d.get("recursos", {}) if d.get("recursos") is Dictionary else {}
	for nombre in recursos:
		var r: Dictionary = recursos[nombre]
		var ruta := "%s/%s" % [carpeta, r["archivo"]]
		if not FileAccess.file_exists(ruta):
			return {"ok": false, "motivo": "falta el archivo del recurso '%s': %s" % [nombre, ProjectSettings.globalize_path(ruta)]}
		var bytes := FileAccess.get_file_as_bytes(ruta)
		var extension := str(r["archivo"]).get_extension().to_lower()
		var revision := validar(str(r["tipo"]), extension, bytes)
		if not revision["ok"]:
			return {"ok": false, "motivo": "el recurso '%s' (%s): %s" % [nombre, r["archivo"], revision["motivo"]]}
		total += bytes.size()
		if total > MAX_TOTAL:
			return {"ok": false, "motivo": "los recursos del mundo pesan más de %d MB en total" % (MAX_TOTAL / 1048576)}
		resultado[nombre] = {"tipo": r["tipo"], "extension": extension, "huella": Glb.huella(bytes), "bytes": bytes}
	return {"ok": true, "recursos": resultado}


## Revisa el contenido de un archivo antes de abrirlo. {ok} o {ok: false, motivo}.
static func validar(tipo: String, extension: String, bytes: PackedByteArray) -> Dictionary:
	if not TIPOS.has(tipo) or not extension in TIPOS[tipo]:
		return _error("tipo de archivo no admitido")
	if bytes.size() > int(MAX_BYTES[tipo]):
		return _error("pesa %.1f MB (máximo %d MB para un %s)" % [bytes.size() / 1048576.0, int(MAX_BYTES[tipo]) / 1048576, tipo])
	match tipo:
		"modelo":
			var r := Glb.validar(bytes, "modelo", int(MAX_BYTES[tipo]))
			return r if not r["ok"] else {"ok": true}
		"wasm":
			# Se carga de verdad para revisarlo (y correr su «start»).
			var w := Wasm.cargar(bytes, {"variables": {}, "pedidos": []})
			return {"ok": true} if w["ok"] else _error(w["motivo"])
		"textura":
			var mime := "image/png" if extension == "png" else "image/jpeg"
			var lado := Glb.lado_imagen(bytes, 0, bytes.size(), mime)
			if lado <= 0:
				return _error("no es una imagen %s válida" % extension.to_upper())
			if lado > MAX_LADO_TEXTURA:
				return _error("la imagen mide %d píxeles de lado (máximo %d)" % [lado, MAX_LADO_TEXTURA])
		"sonido":
			var bien := false
			match extension:
				"ogg": bien = bytes.size() > 4 and bytes.slice(0, 4).get_string_from_ascii() == "OggS"
				"wav": bien = bytes.size() > 12 and bytes.slice(0, 4).get_string_from_ascii() == "RIFF" \
					and bytes.slice(8, 12).get_string_from_ascii() == "WAVE"
				"mp3": bien = bytes.size() > 3 and (bytes.slice(0, 3).get_string_from_ascii() == "ID3" \
					or (bytes[0] == 0xFF and (bytes[1] & 0xE0) == 0xE0))
			if not bien:
				return _error("no es un sonido %s válido" % extension.to_upper())
	return {"ok": true}


## Construye lo que se usa en la escena (después de validar):
##   modelo -> Node3D (plantilla para duplicar), textura -> Texture2D, sonido -> AudioStream.
## Devuelve null si Godot no puede abrirlo.
static func construir(tipo: String, extension: String, bytes: PackedByteArray) -> Variant:
	if not validar(tipo, extension, bytes)["ok"]:
		return null
	match tipo:
		"modelo":
			var documento := GLTFDocument.new()
			var estado := GLTFState.new()
			if documento.append_from_buffer(bytes, "", estado) != OK:
				return null
			return documento.generate_scene(estado)
		"textura":
			var imagen := Image.new()
			var err := imagen.load_png_from_buffer(bytes) if extension == "png" else imagen.load_jpg_from_buffer(bytes)
			if err != OK:
				return null
			imagen.generate_mipmaps()
			return ImageTexture.create_from_image(imagen)
		"sonido":
			match extension:
				"ogg":
					return AudioStreamOggVorbis.load_from_buffer(bytes)
				"wav":
					return AudioStreamWAV.load_from_buffer(bytes)
				"mp3":
					var mp3 := AudioStreamMP3.new()
					mp3.data = bytes
					return mp3
	return null


static func _error(motivo: String) -> Dictionary:
	return {"ok": false, "motivo": motivo}
