extends SceneTree
## Prueba de las cuentas del Nexus (sin red ni ventana).
## Uso (desde la carpeta semilla):
##   godot --headless --path . -s res://pruebas/prueba_nexus.gd

const Nexus = preload("res://nexus/nexus.gd")

var _fallos := 0


func _init() -> void:
	Nexus.raiz = "user://prueba_nexus_%d" % Time.get_ticks_usec()
	print("Prueba de cuentas del Nexus (datos en %s)" % ProjectSettings.globalize_path(Nexus.raiz))

	var inicio := Time.get_ticks_msec()
	var r := Nexus.entrar("Asuna", "rayo-veloz")
	var ms := Time.get_ticks_msec() - inicio
	_comprobar(r["ok"] and r["nuevo"], "un personaje nuevo se crea con su contraseña")
	_comprobar(not r["personaje"].has("cuenta"), "la cuenta (hash) no sale del Nexus")
	print("        (comprobar una contraseña tarda %d ms)" % ms)

	var texto := FileAccess.get_file_as_string(Nexus.raiz + "/personajes/asuna.json")
	_comprobar(texto.contains("\"hash\"") and not texto.contains("rayo-veloz"), "se guarda el hash, nunca la contraseña")

	r = Nexus.entrar("asuna", "rayo-veloz")
	_comprobar(r["ok"] and not r["nuevo"], "la contraseña correcta entra (sin importar mayúsculas del nombre)")
	r = Nexus.entrar("Asuna", "otra-cosa")
	_comprobar(not r["ok"] and str(r["motivo"]).contains("incorrecta"), "una contraseña equivocada no entra")
	r = Nexus.entrar("Klein", "12345")
	_comprobar(not r["ok"] and not FileAccess.file_exists(Nexus.raiz + "/personajes/klein.json"),
		"una contraseña corta se rechaza sin crear el personaje")
	r = Nexus.entrar("../hack", "contrasena")
	_comprobar(not r["ok"], "un nombre con ruta se rechaza")

	# Guardar progreso no puede quitar ni cambiar la contraseña.
	var personaje: Dictionary = Nexus.entrar("Asuna", "rayo-veloz")["personaje"]
	personaje["nivel"] = 7
	personaje["cuenta"] = {"sal": "x", "hash": "falso"}
	Nexus.guardar_personaje(personaje)
	r = Nexus.entrar("Asuna", "rayo-veloz")
	_comprobar(r["ok"] and int(r["personaje"]["nivel"]) == 7, "guardar conserva la contraseña y el progreso")

	# Personaje de antes de las cuentas (sin contraseña): la primera la reclama.
	Nexus.guardar_personaje(Nexus.crear_personaje("Kirito"))
	r = Nexus.entrar("Kirito", "elucidator")
	_comprobar(r["ok"] and not r["nuevo"], "un personaje antiguo sin contraseña la recibe al entrar")
	r = Nexus.entrar("Kirito", "dark-repulser")
	_comprobar(not r["ok"], "desde entonces pide esa contraseña")

	# El anfitrión de un mundo entra sin contraseña (su PC es el servidor).
	r = Nexus.entrar("Kirito", "", true)
	_comprobar(r["ok"], "el anfitrión entra sin contraseña")

	# Demasiados intentos fallidos bloquean un rato, incluso con la correcta.
	for i in Nexus.MAX_FALLOS:
		Nexus.entrar("Asuna", "mal-clave-%d" % i)
	r = Nexus.entrar("Asuna", "rayo-veloz")
	_comprobar(not r["ok"] and str(r["motivo"]).contains("Demasiados"), "tras varios fallos se bloquea un rato")

	_comprobar(not Nexus.mundo_valido("../x") and Nexus.mundo_valido("desierto"), "los ids de mundo se validan")

	_borrar(Nexus.raiz)
	print("RESULTADO: %s (%d fallos)" % ["TODO BIEN" if _fallos == 0 else "HAY FALLOS", _fallos])
	quit(_fallos)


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
	for archivo in dir.get_files():
		dir.remove(archivo)
	DirAccess.remove_absolute(ruta)
