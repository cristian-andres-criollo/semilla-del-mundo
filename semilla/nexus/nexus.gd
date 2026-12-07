extends RefCounted
## Nexus: el registro compartido entre todos los mundos de la Semilla.
##   - Personajes: nombre, nivel y experiencia UNIVERSALES (sirven en cualquier mundo).
##   - Mundos en línea: qué servidor atiende cada mundo y en qué dirección.
##
##   - Cuentas: cada personaje tiene una contraseña (guardada con sal y hash).
##   - Sesiones (Fase E): en qué mundo está jugando cada personaje. Un personaje
##     solo puede estar en UN mundo a la vez, y solo ese mundo puede guardarlo.
##
## Este archivo guarda todo en una carpeta. La usan:
##   - los servidores de la misma PC directamente (--nexus=CARPETA), o
##   - el servicio en red (nexus/servicio.gd), al que se conectan los mundos de
##     varias PCs con --nexus=http://IP:7800 (ver nexus/conexion.gd).
## Los clientes nunca tocan estos datos: así nadie puede editar su propio nivel.

## Carpeta del Nexus. Se puede cambiar con --nexus=RUTA (las pruebas usan una aparte).
static var raiz := "user://nexus"
const CADUCIDAD_MUNDO_S := 15.0  # un mundo sin latido en este tiempo se considera apagado
## Un mundo que se saltó un latido (late cada 5 s) se comprueba: si su puerto rechaza la
## conexión, se apagó de golpe y deja de estar en línea enseguida (y sus sesiones también).
const LATIDO_ATRASADO_S := 6.5

const MIN_CONTRASENA := 6
const MAX_CONTRASENA := 64
const ITERACIONES_HASH := 10000   # hace lento probar contraseñas a ciegas
const MAX_FALLOS := 5              # intentos fallidos antes de bloquear un rato
const BLOQUEO_MS := 30000
## Una sesión sin renovar en este tiempo (el mundo se apagó de golpe) caduca.
## Los mundos la renuevan en cada latido (cada 5 s). Variable para las pruebas.
static var caducidad_sesion_s := 20.0

static var _regex_nombre := RegEx.create_from_string("^[A-Za-z0-9_]{3,16}$")
static var _regex_mundo := RegEx.create_from_string("^[A-Za-z0-9_-]{1,40}$")
static var _regex_ranura := RegEx.create_from_string("^[a-z_][a-z0-9_]{0,19}$")
static var _fallos := {}  # nombre -> [intentos fallidos, ms del último]
## Código de recuperación: 3 grupos de 4 (sin 0/O ni 1/I/L), p. ej. «K7QM-2XPA-9HTB».
const LETRAS_CODIGO := "23456789ABCDEFGHJKMNPQRSTUVWXYZ"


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
	# Equipo: cada mundo define sus ranuras (core/reglas.gd), así que se guarda
	# cualquier ranura con nombre válido, si el objeto sigue en el inventario.
	var equipo := {}
	var equipado: Variant = d.get("equipo", {})
	if equipado is Dictionary:
		for ranura in equipado:
			var id := str(equipado[ranura])
			if equipo.size() < 8 and _regex_ranura.search(str(ranura)) and id != "" and inventario.has(id):
				equipo[str(ranura)] = id
	d["equipo"] = equipo
	var misiones: Variant = d.get("misiones", {})
	d["misiones"] = misiones if misiones is Dictionary else {}
	# Marcas de los eventos de cada mundo: "mundo/nombre" -> número (con límites).
	var marcas := {}
	var guardadas: Variant = d.get("marcas", {})
	if guardadas is Dictionary:
		for clave in guardadas:
			var v: Variant = guardadas[clave]
			if marcas.size() < 500 and str(clave).length() <= 72 and (v is int or v is float):
				marcas[str(clave)] = clampf(float(v), -1.0e9, 1.0e9)
	d["marcas"] = marcas
	# Pasaporte: mundos visitados y logros (los escribe Cardinal, con límites).
	var visitados := {}
	var guardados_v: Variant = d.get("visitados", {})
	if guardados_v is Dictionary:
		for mundo in guardados_v:
			var v: Variant = guardados_v[mundo]
			if visitados.size() < 200 and mundo_valido(str(mundo)) and v is Dictionary:
				visitados[str(mundo)] = {"primera": str(v.get("primera", "")).left(25), "veces": clampi(int(v.get("veces", 1)), 1, 1000000)}
	d["visitados"] = visitados
	var logros := {}
	var guardados_l: Variant = d.get("logros", {})
	if guardados_l is Dictionary:
		for clave in guardados_l:
			var l: Variant = guardados_l[clave]
			if logros.size() < 500 and str(clave).length() <= 72 and str(clave).contains("/") and l is Dictionary:
				logros[str(clave)] = {"nombre": str(l.get("nombre", "")).left(60), "fecha": str(l.get("fecha", "")).left(25)}
	d["logros"] = logros
	# Personas bloqueadas (Cardinal autónomo): nombres válidos, sin repetir, hasta 100.
	var bloqueados: Array = []
	var guardados_b: Variant = d.get("bloqueados", [])
	if guardados_b is Array:
		var regex := RegEx.create_from_string("^[A-Za-z0-9_]{3,16}$")
		for b in guardados_b:
			if bloqueados.size() < 100 and b is String and regex.search(b) != null \
					and not bloqueados.any(func(x: String) -> bool: return x.to_lower() == b.to_lower()):
				bloqueados.append(b)
	d["bloqueados"] = bloqueados
	# Perfil: una frase propia (hasta 120 caracteres, sin saltos ni caracteres de control).
	var lema := ""
	if d.get("perfil") is Dictionary:
		for c in str(d["perfil"].get("lema", "")):
			if c.unicode_at(0) >= 32 and lema.length() < 120:
				lema += c
	if lema.strip_edges() != "":
		d["perfil"] = {"lema": lema.strip_edges()}
	else:
		d.erase("perfil")
	return d


## Guarda el progreso. La cuenta (contraseña) NO se puede cambiar por aquí:
## se conserva la que ya estaba guardada.
##   mundo: el mundo que guarda. Si se indica y el personaje está jugando en
## OTRO mundo, no se guarda (un mundo viejo no pisa el progreso nuevo).
## Devuelve true si quedó guardado.
static func guardar_personaje(personaje: Dictionary, mundo := "") -> bool:
	var nombre := str(personaje.get("nombre", ""))
	if not nombre_valido(nombre):
		return false
	if mundo != "":
		var actual := sesion(nombre)
		if not actual.is_empty() and str(actual["mundo"]) != mundo:
			print("[Nexus] Guardado de '%s' desde '%s' rechazado: ahora juega en '%s'." % [nombre, mundo, actual["mundo"]])
			return false
	var datos := personaje.duplicate(true)
	datos.erase("cuenta")
	var anterior := _leer(_ruta_personaje(nombre))
	if anterior.get("cuenta") is Dictionary:
		datos["cuenta"] = anterior["cuenta"]
	return _escribir(_ruta_personaje(nombre), datos)


# --- Sesiones (un personaje, un mundo) ----------------------------------------

## {mundo, latido} del mundo donde juega el personaje, o {} si no juega en ninguno.
static func sesion(nombre: String) -> Dictionary:
	if not nombre_valido(nombre):
		return {}
	var d := _leer(_ruta_sesion(nombre))
	var edad := Time.get_unix_time_from_system() - float(d.get("latido", 0.0))
	if d.is_empty() or edad > caducidad_sesion_s:
		return {}
	# Sin renovar en un latido y su mundo ya no está: el mundo se cayó, la sesión también.
	if edad > LATIDO_ATRASADO_S and mundo_valido(str(d.get("mundo", ""))) and buscar_mundo(str(d.get("mundo", ""))).is_empty():
		return {}
	return d


## El personaje sale del mundo: guarda su progreso y libera la sesión.
##   hacia: si viaja, la sesión pasa directamente al mundo de destino (nadie
## más puede entrar con él mientras viaja).
## Devuelve true si se guardó (false si el personaje ya juega en otro mundo).
static func salir(personaje: Dictionary, mundo: String, hacia := "") -> bool:
	var nombre := str(personaje.get("nombre", ""))
	if not guardar_personaje(personaje, mundo):
		return false
	var actual := sesion(nombre)
	if actual.is_empty() or str(actual["mundo"]) == mundo:
		if hacia != "":
			_escribir_sesion(nombre, hacia)
		elif FileAccess.file_exists(_ruta_sesion(nombre)):
			DirAccess.remove_absolute(_ruta_sesion(nombre))
	return true


## Cada latido, el mundo renueva las sesiones de quienes siguen en él.
static func renovar_sesiones(mundo: String, nombres: Array) -> void:
	for nombre in nombres:
		var actual := sesion(str(nombre))
		if not actual.is_empty() and str(actual["mundo"]) == mundo:
			_escribir_sesion(str(nombre), mundo)


static func _escribir_sesion(nombre: String, mundo: String) -> void:
	_escribir(_ruta_sesion(nombre), {"mundo": mundo, "latido": Time.get_unix_time_from_system()})


static func _ruta_sesion(nombre: String) -> String:
	return "%s/sesiones/%s.json" % [raiz, nombre.to_lower()]


# --- Cuentas -----------------------------------------------------------------

## Un jugador quiere entrar con su personaje.
##   confiar = true: lo pide el anfitrión de un mundo (su PC ES el servidor), sin contraseña.
## Si el personaje no existe se crea con esa contraseña. Si existe pero aún no tenía
## contraseña (personajes de versiones anteriores), la primera que se use queda guardada.
##   mundo: el mundo que lo pide. Si se indica, el personaje queda "jugando" en
## ese mundo (sesión) y se rechaza si ya está jugando en otro.
## Devuelve {ok: true, personaje, nuevo} o {ok: false, motivo}.
##   cuenta (JSON, opcional): {"nueva": "otra contraseña"} la cambia (con la actual en
## `contrasena`); {"recuperacion": "K7QM-2XPA-9HTB"} pone `contrasena` como nueva contraseña
## si el código es el de la cuenta. La respuesta trae "recuperacion" (un código nuevo, que el
## jugador debe guardar: se muestra una sola vez) y "aviso" cuando corresponde.
static func entrar(nombre: String, contrasena: String, confiar := false, mundo := "", cuenta_json := "") -> Dictionary:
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
	var pedido: Variant = JSON.parse_string(cuenta_json) if cuenta_json.strip_edges().begins_with("{") else {}
	if not pedido is Dictionary:
		pedido = {}
	var recuperar := normalizar_codigo(str(pedido.get("recuperacion", "")))
	var nueva := str(pedido.get("nueva", ""))
	var codigo_nuevo := ""
	var aviso := ""
	if not confiar:
		if contrasena.length() < MIN_CONTRASENA or contrasena.length() > MAX_CONTRASENA:
			return {"ok": false, "motivo": "La contraseña debe tener de %d a %d caracteres." % [MIN_CONTRASENA, MAX_CONTRASENA]}
		var cuenta: Variant = personaje.get("cuenta")
		if cuenta is Dictionary and cuenta.has("sal") and cuenta.has("hash"):
			if recuperar != "":
				# Olvidó la contraseña: el código de recuperación pone `contrasena` como la nueva.
				if not cuenta.has("recuperacion") or _hash(str(cuenta["sal"]), recuperar) != str(cuenta["recuperacion"]):
					_fallos[clave_fallos] = [int(fallos[0]) + 1, ahora]
					return {"ok": false, "motivo": "El código de recuperación no es el de '%s'." % nombre}
				cuenta["hash"] = _hash(str(cuenta["sal"]), contrasena)
				codigo_nuevo = _poner_recuperacion(cuenta)   # el código se gasta: hay uno nuevo
				aviso = "Contraseña cambiada con tu código de recuperación."
				escribir = true
			elif _hash(str(cuenta["sal"]), contrasena) != str(cuenta["hash"]):
				_fallos[clave_fallos] = [int(fallos[0]) + 1, ahora]
				return {"ok": false, "motivo": "Contraseña incorrecta para '%s'." % nombre}
			elif nueva != "":
				if nueva.length() < MIN_CONTRASENA or nueva.length() > MAX_CONTRASENA:
					return {"ok": false, "motivo": "La contraseña nueva debe tener de %d a %d caracteres." % [MIN_CONTRASENA, MAX_CONTRASENA]}
				cuenta["hash"] = _hash(str(cuenta["sal"]), nueva)
				aviso = "Contraseña cambiada."
				escribir = true
			if not cuenta.has("recuperacion"):
				codigo_nuevo = _poner_recuperacion(cuenta)   # cuentas de antes: reciben su código
				escribir = true
		else:
			var sal := Crypto.new().generate_random_bytes(16).hex_encode()
			personaje["cuenta"] = {"sal": sal, "hash": _hash(sal, contrasena)}
			codigo_nuevo = _poner_recuperacion(personaje["cuenta"])
			escribir = true  # personaje nuevo o antiguo sin contraseña: queda guardada
	_fallos.erase(clave_fallos)
	# Se comprueba DESPUÉS de la contraseña: así nadie averigua dónde juega otro.
	if mundo != "":
		var actual := sesion(nombre)
		if not actual.is_empty() and str(actual["mundo"]) != mundo:
			return {"ok": false, "motivo": "'%s' ya está jugando en otro mundo (%s). Sal de allí primero o espera unos segundos." % [
				nombre, actual["mundo"]]}
		_escribir_sesion(nombre, mundo)
	if escribir:
		_escribir(_ruta_personaje(nombre), personaje)
	var publico := personaje.duplicate(true)
	publico.erase("cuenta")
	var r := {"ok": true, "personaje": publico, "nuevo": nuevo}
	if codigo_nuevo != "":
		r["recuperacion"] = codigo_nuevo
	if aviso != "":
		r["aviso"] = aviso
	return r


## Un código de recuperación nuevo: guarda su hash en la cuenta y lo devuelve (en claro, una vez).
static func _poner_recuperacion(cuenta: Dictionary) -> String:
	var bytes := Crypto.new().generate_random_bytes(12)
	var codigo := ""
	for i in 12:
		codigo += LETRAS_CODIGO[bytes[i] % LETRAS_CODIGO.length()]
		if i == 3 or i == 7:
			codigo += "-"
	cuenta["recuperacion"] = _hash(str(cuenta["sal"]), normalizar_codigo(codigo))
	return codigo


## «k7qm 2xpa-9htb» → «K7QM2XPA9HTB» (se compara sin guiones, espacios ni minúsculas).
static func normalizar_codigo(codigo: String) -> String:
	return codigo.to_upper().replace("-", "").replace(" ", "").strip_edges()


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


## origen: la IP desde la que llegó el latido (con ella se comprueba si sigue vivo).
## cert: su certificado público (PEM), para que los viajeros lo verifiquen sin preguntar.
static func registrar_mundo(id: String, nombre: String, ip: String, puerto: int, origen := "127.0.0.1", cert := "") -> void:
	if not mundo_valido(id):
		return
	_escribir(_ruta_mundo(id), {
		"id": id,
		"nombre": nombre,
		"ip": ip,
		"puerto": puerto,
		"latido": Time.get_unix_time_from_system(),
		"origen": origen,
		"cert": cert if cert.length() <= 8192 and cert.contains("BEGIN CERTIFICATE") else "",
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
	var edad := Time.get_unix_time_from_system() - float(d.get("latido", 0.0))
	if edad > CADUCIDAD_MUNDO_S:
		return {}
	if edad > LATIDO_ATRASADO_S and _apagado(d):
		DirAccess.remove_absolute(_ruta_mundo(id))   # se cerró de golpe: fuera de la lista ya
		return {}
	return d


## true si el puerto del mundo rechaza la conexión (nadie escucha). Si no contesta a
## tiempo no se sabe (red lenta, cortafuegos) y se le da por vivo.
static func _apagado(d: Dictionary) -> bool:
	var puerto := int(d.get("puerto", 0))
	var origen := str(d.get("origen", "127.0.0.1"))
	if puerto < 1 or puerto > 65535 or not origen.is_valid_ip_address():
		return false
	var tcp := StreamPeerTCP.new()
	if tcp.connect_to_host(origen, puerto) != OK:
		return false
	var limite := Time.get_ticks_msec() + 800
	while Time.get_ticks_msec() < limite:
		tcp.poll()
		match tcp.get_status():
			StreamPeerTCP.STATUS_CONNECTED:
				tcp.disconnect_from_host()
				return false
			StreamPeerTCP.STATUS_ERROR, StreamPeerTCP.STATUS_NONE:
				return true
		OS.delay_msec(5)
	tcp.disconnect_from_host()
	return false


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


static func _escribir(ruta: String, datos: Dictionary) -> bool:
	DirAccess.make_dir_recursive_absolute(ruta.get_base_dir())
	var archivo := FileAccess.open(ruta, FileAccess.WRITE)
	if archivo == null:
		push_error("[Nexus] No se pudo escribir %s" % ruta)
		return false
	archivo.store_string(JSON.stringify(datos, "\t"))
	archivo.close()
	return true
