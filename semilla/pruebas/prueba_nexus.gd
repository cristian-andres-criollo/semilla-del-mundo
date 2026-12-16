extends SceneTree
## Prueba de las cuentas, las sesiones y los certificados del Nexus (sin red ni ventana).
## Uso (desde la carpeta semilla):
##   godot --headless --path . -s res://pruebas/prueba_nexus.gd

const Nexus = preload("res://nexus/nexus.gd")
const Certificados = preload("res://red/certificados.gd")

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

	_probar_pasaporte()
	_probar_sesiones()
	_probar_certificados()
	_probar_recuperacion()

	_borrar(Nexus.raiz)
	print("RESULTADO: %s (%d fallos)" % ["TODO BIEN" if _fallos == 0 else "HAY FALLOS", _fallos])
	quit(_fallos)


## Fase F: el pasaporte (mundos visitados y logros) se guarda y se sanea.
func _probar_pasaporte() -> void:
	var p := Nexus.crear_personaje("Viajante")
	p["visitados"] = {"inicio": {"primera": "2026-01-01", "veces": 3}, "../malo": {"veces": 1}, "otro": "no es un objeto"}
	p["logros"] = {"inicio/heroe": {"nombre": "Héroe", "fecha": "2026"}, "sin_barra": {"nombre": "x"}, "inicio/largo": {"nombre": "x".repeat(200)}}
	p["marcas"] = {"inicio/llave": 1, "inicio/texto": "no es un número"}
	Nexus.guardar_personaje(p)
	var leido := Nexus.cargar_personaje("Viajante")
	_comprobar(leido["visitados"].keys() == ["inicio"] and int(leido["visitados"]["inicio"]["veces"]) == 3,
		"el pasaporte guarda los mundos visitados (y descarta ids de mundo raros)")
	_comprobar(leido["logros"].has("inicio/heroe") and not leido["logros"].has("sin_barra")
		and str(leido["logros"]["inicio/largo"]["nombre"]).length() == 60, "guarda los logros (con límites)")
	_comprobar(leido["marcas"].keys() == ["inicio/llave"], "las marcas solo pueden ser números")


## Fase E: un personaje juega en un solo mundo a la vez.
func _probar_sesiones() -> void:
	var r := Nexus.entrar("Yui", "corazon-1", false, "inicio")
	_comprobar(r["ok"] and str(Nexus.sesion("Yui").get("mundo", "")) == "inicio", "al entrar en un mundo queda jugando en él")
	r = Nexus.entrar("Yui", "corazon-1", false, "desierto")
	_comprobar(not r["ok"] and str(r["motivo"]).contains("ya está jugando en otro mundo"), "no puede entrar a la vez en otro mundo")
	r = Nexus.entrar("Yui", "mala-clave", false, "desierto")
	_comprobar(not r["ok"] and str(r["motivo"]).contains("Contraseña incorrecta"), "sin la contraseña no se revela dónde juega")
	r = Nexus.entrar("Yui", "corazon-1", false, "inicio")
	_comprobar(r["ok"], "volver a entrar en el MISMO mundo sí se permite (reconexión)")

	var personaje: Dictionary = r["personaje"]
	personaje["nivel"] = 9
	_comprobar(not Nexus.guardar_personaje(personaje, "desierto"), "otro mundo no puede guardar al personaje")
	_comprobar(int(Nexus.cargar_personaje("Yui")["nivel"]) == 1, "y su progreso queda intacto")
	_comprobar(Nexus.guardar_personaje(personaje, "inicio"), "el mundo donde juega sí lo guarda")

	_comprobar(Nexus.salir(personaje, "inicio", "desierto"), "al viajar, sale guardando")
	_comprobar(str(Nexus.sesion("Yui").get("mundo", "")) == "desierto", "y la sesión pasa al mundo de destino")
	_comprobar(not Nexus.entrar("Yui", "corazon-1", false, "inicio")["ok"], "mientras viaja, nadie entra con él en el origen")
	_comprobar(not Nexus.guardar_personaje(personaje, "inicio"), "el origen ya no puede guardarlo")
	_comprobar(Nexus.entrar("Yui", "corazon-1", false, "desierto")["ok"], "el destino lo recibe")
	_comprobar(not Nexus.salir(personaje, "inicio"), "el origen no puede liberar una sesión ajena")
	_comprobar(str(Nexus.sesion("Yui").get("mundo", "")) == "desierto", "y la sesión sigue en el destino")
	_comprobar(Nexus.salir(personaje, "desierto") and Nexus.sesion("Yui").is_empty(), "al salir del juego la sesión queda libre")
	_comprobar(Nexus.entrar("Yui", "corazon-1", false, "inicio")["ok"], "y ya puede entrar en cualquier mundo")

	# Un mundo que se apaga de golpe no avisa: su sesión caduca sola.
	Nexus.caducidad_sesion_s = 0.5
	OS.delay_msec(700)
	Nexus.renovar_sesiones("desierto", ["Yui"])  # otro mundo no puede renovarla
	_comprobar(Nexus.sesion("Yui").is_empty(), "una sesión sin latidos caduca")
	_comprobar(Nexus.entrar("Yui", "corazon-1", false, "desierto")["ok"], "tras caducar, entra en otro mundo")
	OS.delay_msec(300)
	Nexus.renovar_sesiones("desierto", ["Yui"])
	OS.delay_msec(300)
	_comprobar(not Nexus.sesion("Yui").is_empty(), "los latidos de su mundo la mantienen viva")
	Nexus.caducidad_sesion_s = 20.0

	# Un mundo que se cae de golpe se detecta en cuanto se salta un latido (su puerto ya no
	# contesta), sin esperar 15 s; su sesión se libera con él. Uno que sigue vivo, no.
	var vivo := TCPServer.new()
	vivo.listen(0, "127.0.0.1")
	var sondeo := TCPServer.new()
	sondeo.listen(0, "127.0.0.1")
	var puerto_caido := sondeo.get_local_port()
	sondeo.stop()
	Nexus.registrar_mundo("vivo", "Vivo", "203.0.113.5", vivo.get_local_port())
	Nexus.registrar_mundo("caido", "Caído", "203.0.113.5", puerto_caido)
	for id in ["vivo", "caido"]:
		var ruta := "%s/mundos/%s.json" % [Nexus.raiz, id]
		var m: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(ruta))
		m["latido"] = Time.get_unix_time_from_system() - 8.0
		FileAccess.open(ruta, FileAccess.WRITE).store_string(JSON.stringify(m))
	var f := FileAccess.open("%s/sesiones/asuna.json" % Nexus.raiz, FileAccess.WRITE)
	f.store_string(JSON.stringify({"mundo": "caido", "latido": Time.get_unix_time_from_system() - 8.0}))
	f.close()
	_comprobar(not Nexus.buscar_mundo("vivo").is_empty(), "un mundo atrasado cuyo puerto contesta sigue en línea")
	_comprobar(Nexus.sesion("Asuna").is_empty(), "la sesión en un mundo caído se libera enseguida")
	_comprobar(Nexus.buscar_mundo("caido").is_empty() and not FileAccess.file_exists("%s/mundos/caido.json" % Nexus.raiz),
		"el mundo caído sale de la lista sin esperar a que caduque")
	vivo.stop()
	_comprobar(Nexus.entrar("Kirito", "", true, "inicio")["ok"] and Nexus.sesion("Kirito").get("mundo") == "inicio",
		"el anfitrión también ocupa su sesión")


## Fase E: certificados para TLS (mundos) y HTTPS (Nexus).
func _probar_certificados() -> void:
	var base := Nexus.raiz + "/tls/prueba"
	var par := Certificados.cargar_o_crear(base + ".crt", base + ".key")
	_comprobar(not par.is_empty() and par["creado"], "se crea un certificado autofirmado")
	var huella := Certificados.huella(base + ".crt")
	var otra_vez := Certificados.cargar_o_crear(base + ".crt", base + ".key")
	_comprobar(not otra_vez["creado"] and Certificados.huella(base + ".crt") == huella,
		"al volver a arrancar se reutiliza el mismo")
	_comprobar(Certificados.crear_par(base + ".crt", base + ".key") == ERR_ALREADY_EXISTS, "nunca se sobrescribe uno existente")
	_comprobar(Certificados.huella(base + ".crt").length() == 95, "la huella SHA-256 tiene el formato AB:CD:...")
	_comprobar(Certificados.cargar_o_crear(base + "_no.crt", base + "_no.key", false).is_empty(),
		"si se pide uno propio que no existe, falla en vez de inventarlo")


## Código de recuperación, recuperar y cambiar la contraseña (los mismos casos en Rust).
func _probar_recuperacion() -> void:
	var r := Nexus.entrar("Lisbeth", "martillo1")
	var codigo := str(r.get("recuperacion", ""))
	_comprobar(r["ok"] and RegEx.create_from_string("^[2-9A-Z]{4}-[2-9A-Z]{4}-[2-9A-Z]{4}$").search(codigo) != null,
		"una cuenta nueva recibe su código de recuperación (%s)" % codigo)
	var texto := FileAccess.get_file_as_string("%s/personajes/lisbeth.json" % Nexus.raiz)
	_comprobar(not texto.contains(codigo) and not texto.contains(Nexus.normalizar_codigo(codigo)), "el código no se guarda en claro")
	_comprobar(not Nexus.entrar("Lisbeth", "martillo1").has("recuperacion"), "al volver a entrar no se repite")
	r = Nexus.entrar("Lisbeth", "olvidada-nueva", false, "", JSON.stringify({"recuperacion": "AAAA-BBBB-CCCC"}))
	_comprobar(not r["ok"] and str(r["motivo"]).contains("código de recuperación"), "un código equivocado no sirve")
	r = Nexus.entrar("Lisbeth", "olvidada-nueva", false, "", JSON.stringify({"recuperacion": codigo.to_lower().replace("-", " ")}))
	var codigo2 := str(r.get("recuperacion", ""))
	_comprobar(r["ok"] and codigo2 != "" and codigo2 != codigo and str(r.get("aviso", "")).contains("cambiada"),
		"con el código (sin importar guiones ni mayúsculas) se pone otra contraseña y llega un código nuevo")
	_comprobar(not Nexus.entrar("Lisbeth", "martillo1")["ok"] and Nexus.entrar("Lisbeth", "olvidada-nueva")["ok"],
		"la contraseña vieja ya no entra; la nueva sí")
	_comprobar(not Nexus.entrar("Lisbeth", "otra-mas", false, "", JSON.stringify({"recuperacion": codigo}))["ok"],
		"el código usado ya no vale (se gasta)")
	r = Nexus.entrar("Lisbeth", "olvidada-nueva", false, "", JSON.stringify({"nueva": "123"}))
	_comprobar(not r["ok"], "una contraseña nueva muy corta se rechaza")
	r = Nexus.entrar("Lisbeth", "olvidada-nueva", false, "", JSON.stringify({"nueva": "mas-segura-77"}))
	_comprobar(r["ok"] and str(r.get("aviso", "")) == "Contraseña cambiada." and Nexus.entrar("Lisbeth", "mas-segura-77")["ok"],
		"con la contraseña actual se cambia por otra")
	_comprobar(not Nexus.entrar("Lisbeth", "equivocada", false, "", JSON.stringify({"nueva": "hackeada-1"}))["ok"]
		and not Nexus.entrar("Lisbeth", "hackeada-1")["ok"], "sin la contraseña actual no se puede cambiar")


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
