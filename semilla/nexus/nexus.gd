extends RefCounted
## Nexus: el registro compartido entre todos los mundos de la Semilla.
##   - Personajes: nombre, nivel y experiencia UNIVERSALES (sirven en cualquier mundo).
##   - Mundos en línea: qué servidor atiende cada mundo y en qué dirección.
##
##   - Cuentas: cada personaje tiene una contraseña (guardada con sal y hash).
##
## Este archivo guarda todo en una carpeta. La usan:
##   - los servidores de la misma PC directamente (--nexus=CARPETA), o
##   - el servicio en red (nexus/servicio.gd), al que se conectan los mundos de
##     varias PCs con --nexus=http://IP:7800 (ver nexus/conexion.gd).
## Los clientes nunca tocan estos datos: así nadie puede editar su propio nivel.

## Carpeta del Nexus. Se puede cambiar con --nexus=RUTA (las pruebas usan una aparte).
static var raiz := "user://nexus"
const CADUCIDAD_MUNDO_S := 15.0  # un mundo sin latido en este tiempo se considera apagado

const MIN_CONTRASENA := 6
const MAX_CONTRASENA := 64
const ITERACIONES_HASH := 10000   # hace lento probar contraseñas a ciegas
const MAX_FALLOS := 5              # intentos fallidos antes de bloquear un rato
const BLOQUEO_MS := 30000

static var _regex_nombre := RegEx.create_from_string("^[A-Za-z0-9_]{3,16}$")
static var _regex_mundo := RegEx.create_from_string("^[A-Za-z0-9_-]{1,40}$")
static var _fallos := {}  # nombre -> [intentos fallidos, ms del último]


# --- Personajes --------------------------------------------------------------

static func nombre_valido(nombre: String) -> bool:
	return _regex_nombre.search(nombre) != null


static func crear_personaje(nombre: String) -> Dictionary:
	return {
		"formato": "semilla-personaje",
		"version": 1,
		"nombre": nombre,
		"nivel": 1,
		"experiencia": 0,
		"tono": randf(),  # color del personaje, igual en todos los mundos
		"inventario": {},  # id de objeto -> cantidad (viaja entre mundos)
		"equipo": {},      # "arma" / "armadura" -> id de objeto
		"misiones": {},    # "mundo/mision" -> {estado, progreso}
		"mundo": "",
		"creado": Time.get_datetime_string_from_system(),
	}


## Devuelve {} si el personaje no existe todavía. Incluye "cuenta" (sal y hash):
## solo para uso interno del Nexus, nunca se envía a los mundos.
static func cargar_personaje(nombre: String) -> Dictionary:
	if not nombre_valido(nombre):
		return {}
	return sanear(_leer(_ruta_personaje(nombre)))


## Corrige tipos y valores de un personaje leído de JSON (archivo o red).
static func sanear(d: Dictionary) -> Dictionary:
	if d.is_empty() or str(d.get("formato", "")) != "semilla-personaje":
		return {}
	d["nivel"] = maxi(1, int(d.get("nivel", 1)))
	d["experiencia"] = maxi(0, int(d.get("experiencia", 0)))
	d["tono"] = float(d.get("tono", 0.5))
	# Inventario: solo cantidades enteras positivas (JSON las lee como decimales).
	var inventario := {}
	var guardado: Variant = d.get("inventario", {})
	if guardado is Dictionary:
		for id in guardado:
			var cantidad := clampi(int(guardado[id]), 0, 99)
			if cantidad > 0:
				inventario[str(id)] = cantidad
	d["inventario"] = inventario
	var equipo := {}
	var equipado: Variant = d.get("equipo", {})
	if equipado is Dictionary:
		for ranura in ["arma", "armadura"]:
			var id := str(equipado.get(ranura, ""))
			if id != "" and inventario.has(id):
				equipo[ranura] = id
	d["equipo"] = equipo
	var misiones: Variant = d.get("misiones", {})
	d["misiones"] = misiones if misiones is Dictionary else {}
	return d


## Guarda el progreso. La cuenta (contraseña) NO se puede cambiar por aquí:
## se conserva la que ya estaba guardada.
static func guardar_personaje(personaje: Dictionary) -> void:
	var nombre := str(personaje.get("nombre", ""))
	if not nombre_valido(nombre):
		return
	var datos := personaje.duplicate(true)
	datos.erase("cuenta")
	var anterior := _leer(_ruta_personaje(nombre))
	if anterior.get("cuenta") is Dictionary:
		datos["cuenta"] = anterior["cuenta"]
	_escribir(_ruta_personaje(nombre), datos)


# --- Cuentas -----------------------------------------------------------------

## Un jugador quiere entrar con su personaje.
##   confiar = true: lo pide el anfitrión de un mundo (su PC ES el servidor), sin contraseña.
## Si el personaje no existe se crea con esa contraseña. Si existe pero aún no tenía
## contraseña (personajes de versiones anteriores), la primera que se use queda guardada.
## Devuelve {ok: true, personaje, nuevo} o {ok: false, motivo}.
static func entrar(nombre: String, contrasena: String, confiar := false) -> Dictionary:
	nombre = nombre.strip_edges()
	if not nombre_valido(nombre):
		return {"ok": false, "motivo": "Nombre no válido: usa de 3 a 16 letras, números o _ (sin espacios ni tildes)."}
	var clave_fallos := nombre.to_lower()
	var ahora := Time.get_ticks_msec()
	var fallos: Array = _fallos.get(clave_fallos, [0, 0])
	if int(fallos[0]) >= MAX_FALLOS and ahora - int(fallos[1]) < BLOQUEO_MS:
		return {"ok": false, "motivo": "Demasiados intentos fallidos con '%s'. Espera unos segundos." % nombre}

	var personaje := cargar_personaje(nombre)
	var nuevo := personaje.is_empty()
	var escribir := nuevo
	if nuevo:
		personaje = crear_personaje(nombre)
	if not confiar:
		if contrasena.length() < MIN_CONTRASENA or contrasena.length() > MAX_CONTRASENA:
			return {"ok": false, "motivo": "La contraseña debe tener de %d a %d caracteres." % [MIN_CONTRASENA, MAX_CONTRASENA]}
		var cuenta: Variant = personaje.get("cuenta")
		if cuenta is Dictionary and cuenta.has("sal") and cuenta.has("hash"):
			if _hash(str(cuenta["sal"]), contrasena) != str(cuenta["hash"]):
				_fallos[clave_fallos] = [int(fallos[0]) + 1, ahora]
				return {"ok": false, "motivo": "Contraseña incorrecta para '%s'." % nombre}
		else:
			var sal := Crypto.new().generate_random_bytes(16).hex_encode()
			personaje["cuenta"] = {"sal": sal, "hash": _hash(sal, contrasena)}
			escribir = true  # personaje nuevo o antiguo sin contraseña: queda guardada
	_fallos.erase(clave_fallos)
	if escribir:
		_escribir(_ruta_personaje(nombre), personaje)
	var publico := personaje.duplicate(true)
	publico.erase("cuenta")
	return {"ok": true, "personaje": publico, "nuevo": nuevo}


static func _hash(sal: String, contrasena: String) -> String:
	var datos := (sal + ":" + contrasena).to_utf8_buffer()
	for i in ITERACIONES_HASH:
		var ctx := HashingContext.new()
		ctx.start(HashingContext.HASH_SHA256)
		ctx.update(datos)
		datos = ctx.finish()
	return datos.hex_encode()


static func _ruta_personaje(nombre: String) -> String:
	return "%s/personajes/%s.json" % [raiz, nombre.to_lower()]


# --- Mundos en línea ---------------------------------------------------------

## Cada servidor llama a esto al arrancar y luego cada pocos segundos ("latido").
static func mundo_valido(id: String) -> bool:
	return _regex_mundo.search(id) != null


static func registrar_mundo(id: String, nombre: String, ip: String, puerto: int) -> void:
	if not mundo_valido(id):
		return
	_escribir(_ruta_mundo(id), {
		"id": id,
		"nombre": nombre,
		"ip": ip,
		"puerto": puerto,
		"latido": Time.get_unix_time_from_system(),
	})


static func quitar_mundo(id: String) -> void:
	if mundo_valido(id) and FileAccess.file_exists(_ruta_mundo(id)):
		DirAccess.remove_absolute(_ruta_mundo(id))


## Devuelve {ip, puerto, nombre} del servidor del mundo, o {} si no está en línea.
static func buscar_mundo(id: String) -> Dictionary:
	if not mundo_valido(id):
		return {}
	var d := _leer(_ruta_mundo(id))
	if d.is_empty():
		return {}
	if Time.get_unix_time_from_system() - float(d.get("latido", 0.0)) > CADUCIDAD_MUNDO_S:
		return {}
	return d


## Todos los mundos en línea: id -> {id, nombre, ip, puerto, latido}.
static func mundos_en_linea() -> Dictionary:
	var lista := {}
	var dir := DirAccess.open(raiz + "/mundos")
	if dir == null:
		return lista
	for archivo in dir.get_files():
		if archivo.ends_with(".json"):
			var d := buscar_mundo(archivo.trim_suffix(".json"))
			if not d.is_empty():
				lista[str(d["id"])] = d
	return lista


static func _ruta_mundo(id: String) -> String:
	return "%s/mundos/%s.json" % [raiz, id]


# --- Archivos ----------------------------------------------------------------

static func _leer(ruta: String) -> Dictionary:
	if not FileAccess.file_exists(ruta):
		return {}
	var v: Variant = JSON.parse_string(FileAccess.get_file_as_string(ruta))
	return v if v is Dictionary else {}


static func _escribir(ruta: String, datos: Dictionary) -> void:
	DirAccess.make_dir_recursive_absolute(ruta.get_base_dir())
	var archivo := FileAccess.open(ruta, FileAccess.WRITE)
	if archivo == null:
		push_error("[Nexus] No se pudo escribir %s" % ruta)
		return
	archivo.store_string(JSON.stringify(datos, "\t"))
	archivo.close()
