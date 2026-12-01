extends Node
## Los recursos del mundo que se edita (modelos, texturas, sonidos), leídos de la
## carpeta del mundo y revisados con las mismas reglas que el servidor. El mundo
## (core/mundo.gd) los pide con obtener(), igual que en el juego.

const Recursos = preload("res://core/recursos.gd")

var editor: Node
var _cache := {}  # ruta -> [tamaño, valor]


## Carpetas donde puede estar un archivo del mundo, de la preferida a la última.
func carpetas() -> Array[String]:
	var lista: Array[String] = [editor.carpeta_recursos()]
	for base in ["user://mundos", "res://mundos"]:
		var c: String = "%s/%s" % [base, editor.id_mundo]
		if not lista.has(c):
			lista.append(c)
	return lista


## Ruta del archivo de un recurso (la primera carpeta que lo tiene), o "".
func ruta_de(nombre: String) -> String:
	var r: Variant = editor.datos.get("recursos", {}).get(nombre)
	if not r is Dictionary:
		return ""
	for carpeta in carpetas():
		var ruta := "%s/%s" % [carpeta, r.get("archivo", "")]
		if FileAccess.file_exists(ruta):
			return ruta
	return ""


func obtener(nombre: String) -> Variant:
	var r: Variant = editor.datos.get("recursos", {}).get(nombre)
	var ruta := ruta_de(nombre)
	if ruta == "":
		return null
	var bytes := FileAccess.get_file_as_bytes(ruta)
	if _cache.has(ruta) and _cache[ruta][0] == bytes.size():
		return _cache[ruta][1]
	if _cache.has(ruta) and _cache[ruta][1] is Node:
		_cache[ruta][1].free()
	var valor: Variant = Recursos.construir(str(r.get("tipo", "")), ruta.get_extension().to_lower(), bytes)
	_cache[ruta] = [bytes.size(), valor]
	return valor


func _exit_tree() -> void:
	for ruta in _cache:
		if _cache[ruta][1] is Node:
			_cache[ruta][1].free()
	_cache.clear()
