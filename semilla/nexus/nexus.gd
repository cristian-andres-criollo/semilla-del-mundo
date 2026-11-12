extends RefCounted
## Nexus: el registro compartido entre todos los mundos de la Semilla.
##   - Personajes: nombre, nivel y experiencia UNIVERSALES (sirven en cualquier mundo).
##   - Mundos en línea: qué servidor atiende cada mundo y en qué dirección.
##
## Versión actual: una carpeta (user://nexus) compartida por los servidores de la
## misma PC. Solo los SERVIDORES usan este módulo; los clientes nunca tocan sus datos,
## así nadie puede editar su propio nivel.
## Para varias PCs, se reemplaza este archivo por un servicio en red con las
## mismas funciones, sin cambiar el resto del proyecto.

## Carpeta del Nexus. Se puede cambiar con --nexus=RUTA (las pruebas usan una aparte).
static var raiz := "user://nexus"
const CADUCIDAD_MUNDO_S := 15.0  # un mundo sin latido en este tiempo se considera apagado

static var _regex_nombre := RegEx.create_from_string("^[A-Za-z0-9_]{3,16}$")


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


## Devuelve {} si el personaje no existe todavía.
static func cargar_personaje(nombre: String) -> Dictionary:
	var d := _leer(_ruta_personaje(nombre))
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


static func guardar_personaje(personaje: Dictionary) -> void:
	_escribir(_ruta_personaje(str(personaje["nombre"])), personaje)


static func _ruta_personaje(nombre: String) -> String:
	return "%s/personajes/%s.json" % [raiz, nombre.to_lower()]


# --- Mundos en línea ---------------------------------------------------------

## Cada servidor llama a esto al arrancar y luego cada pocos segundos ("latido").
static func registrar_mundo(id: String, nombre: String, ip: String, puerto: int) -> void:
	_escribir(_ruta_mundo(id), {
		"id": id,
		"nombre": nombre,
		"ip": ip,
		"puerto": puerto,
		"latido": Time.get_unix_time_from_system(),
	})


static func quitar_mundo(id: String) -> void:
	if FileAccess.file_exists(_ruta_mundo(id)):
		DirAccess.remove_absolute(_ruta_mundo(id))


## Devuelve {ip, puerto, nombre} del servidor del mundo, o {} si no está en línea.
static func buscar_mundo(id: String) -> Dictionary:
	var d := _leer(_ruta_mundo(id))
	if d.is_empty():
		return {}
	if Time.get_unix_time_from_system() - float(d.get("latido", 0.0)) > CADUCIDAD_MUNDO_S:
		return {}
	return d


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
