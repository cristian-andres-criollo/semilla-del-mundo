extends RefCounted
## «Guardar informe» (Ayuda → Guardar informe): un .zip para adjuntar a un reporte de la
## beta. Trae los registros del programa, datos del equipo y los ajustes, SIN contraseñas,
## claves de IA, llaves de certificados ni personajes. Lo que no se sabe si es seguro, no va.
##
##   informe/sistema.txt     versión, sistema, tarjeta gráfica, pantalla, calidad elegida
##   informe/ajustes.cfg     user://inicio.cfg (nombre, teclas, calidad...)
##   informe/mundos.txt      los mundos del usuario (solo nombres y tamaños)
##   informe/registros/*.log los registros de user://logs, con las claves tapadas

const Aspecto = preload("res://core/aspecto.gd")
const MAX_REGISTRO := 2 * 1024 * 1024   # de cada registro, los últimos 2 MB
const MAX_REGISTROS := 6

## Lo que parece una clave o una contraseña se tapa con «***».
const PATRONES := [
	"gsk_[A-Za-z0-9]{8,}",                          # Groq
	"sk-[A-Za-z0-9_-]{8,}",                         # OpenRouter y parecidos
	"AIza[A-Za-z0-9_-]{8,}",                        # Google (Gemini)
	"(?i)(contrase(ñ|n)a|password|clave|token|api_key|key)(\"?\\s*[=:]\\s*\"?)[^\\s\",}]+",
	"-----BEGIN [A-Z ]*PRIVATE KEY-----[\\s\\S]*?-----END [A-Z ]*PRIVATE KEY-----",
]


## Guarda el informe y devuelve {ok, ruta} o {ok: false, motivo}.
## Por defecto en el Escritorio (o en Documentos, o en la carpeta de la Semilla).
static func guardar(carpeta := "") -> Dictionary:
	if carpeta == "":
		for d in [OS.SYSTEM_DIR_DESKTOP, OS.SYSTEM_DIR_DOCUMENTS]:
			var c := OS.get_system_dir(d)
			if c != "" and DirAccess.dir_exists_absolute(c):
				carpeta = c
				break
		if carpeta == "":
			carpeta = ProjectSettings.globalize_path("user://")
	var fecha := Time.get_datetime_string_from_system().replace(":", "-").replace("T", "_")
	var ruta := carpeta.path_join("informe-semilla-%s.zip" % fecha)
	var zip := ZIPPacker.new()
	if zip.open(ruta) != OK:
		return {"ok": false, "motivo": "No se pudo crear %s." % ruta}
	_agregar(zip, "informe/LEEME.txt", "Informe de la Semilla del Mundo para la beta.\n" +
		"No trae contraseñas, claves de IA, llaves de certificados ni personajes.\n" +
		"Adjúntalo al reporte en GitHub (Issues → «Reportar un error»).\n")
	_agregar(zip, "informe/sistema.txt", sistema())
	var cfg := FileAccess.get_file_as_string("user://inicio.cfg")
	if cfg != "":
		_agregar(zip, "informe/ajustes.cfg", tapar(cfg))
	_agregar(zip, "informe/mundos.txt", _mundos())
	for archivo in _registros():
		var texto := _final_de("user://logs/" + archivo)
		_agregar(zip, "informe/registros/" + archivo, tapar(texto))
	zip.close()
	return {"ok": true, "ruta": ruta}


static func sistema() -> String:
	var lineas := PackedStringArray()
	lineas.append("Semilla del Mundo %s" % ProjectSettings.get_setting("application/config/version", "?"))
	var v := Engine.get_version_info()
	lineas.append("Motor: %s" % v.get("string", "?"))
	lineas.append("Sistema: %s %s (%s)" % [OS.get_name(), OS.get_version(), Engine.get_architecture_name()])
	lineas.append("Procesador: %s, %d núcleos" % [OS.get_processor_name(), OS.get_processor_count()])
	lineas.append("Memoria: %.1f GB" % (float(OS.get_memory_info().get("physical", 0)) / 1073741824.0))
	lineas.append("Tarjeta gráfica: %s (%s)" % [RenderingServer.get_video_adapter_name(), RenderingServer.get_video_adapter_vendor()])
	lineas.append("Controlador: %s" % RenderingServer.get_video_adapter_api_version())
	lineas.append("Pantalla: %s, ventana %s" % [DisplayServer.screen_get_size(), DisplayServer.window_get_size()])
	lineas.append("Calidad gráfica: %s" % Aspecto.calidad())
	lineas.append("Idioma: %s" % OS.get_locale())
	lineas.append("Fecha: %s" % Time.get_datetime_string_from_system(true))
	return "\n".join(lineas) + "\n"


static func tapar(texto: String) -> String:
	for p in PATRONES:
		var r := RegEx.create_from_string(p)
		var salida := ""
		var desde := 0
		for m in r.search_all(texto):
			salida += texto.substr(desde, m.get_start() - desde)
			# Si el patrón tiene «nombre = valor», se deja el nombre y se tapa el valor.
			salida += (m.get_string(1) + m.get_string(3) + "***") if m.get_group_count() >= 3 and m.get_string(1) != "" else "***"
			desde = m.get_end()
		texto = salida + texto.substr(desde)
	return texto


static func _mundos() -> String:
	var lineas := PackedStringArray()
	var d := DirAccess.open("user://mundos")
	if d:
		for f in d.get_files():
			if f.ends_with(".seed"):
				var tam := FileAccess.get_file_as_bytes("user://mundos/" + f).size()
				lineas.append("%s (%d KB)" % [f, tam / 1024])
	return ("\n".join(lineas) if not lineas.is_empty() else "(ninguno)") + "\n"


## Los registros más recientes (godot.log y los anteriores con fecha).
static func _registros() -> PackedStringArray:
	var d := DirAccess.open("user://logs")
	if d == null:
		return PackedStringArray()
	var lista := Array(d.get_files()).filter(func(f: String) -> bool: return f.ends_with(".log"))
	lista.sort_custom(func(a: String, b: String) -> bool:
		return FileAccess.get_modified_time("user://logs/" + a) > FileAccess.get_modified_time("user://logs/" + b))
	return PackedStringArray(lista.slice(0, MAX_REGISTROS))


static func _final_de(ruta: String) -> String:
	var f := FileAccess.open(ruta, FileAccess.READ)
	if f == null:
		return ""
	var largo := f.get_length()
	if largo > MAX_REGISTRO:
		f.seek(largo - MAX_REGISTRO)
	return f.get_buffer(mini(largo, MAX_REGISTRO)).get_string_from_utf8()


static func _agregar(zip: ZIPPacker, nombre: String, texto: String) -> void:
	zip.start_file(nombre)
	zip.write_file(texto.to_utf8_buffer())
	zip.close_file()
