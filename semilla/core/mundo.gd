extends Node3D
## Constructor de mundos: convierte datos de un archivo .seed en un mundo 3D.
## El mismo código construye CUALQUIER mundo; lo que cambia son los datos.
## Así crear un mundo nuevo no requiere programar (la idea central de la Semilla).

const FORMATO := "semilla-mundo"
const VERSION := 1
const MAX_BLOQUES := 5000

var datos: Dictionary = {}


# --- Carga y validación ------------------------------------------------------

## Lee un mundo por nombre ("desierto") o por ruta ("res://mundos/desierto.seed").
static func cargar(nombre_o_ruta: String) -> Dictionary:
	var ruta := nombre_o_ruta
	if not ruta.ends_with(".seed"):
		ruta = "res://mundos/%s.seed" % nombre_o_ruta
	if not FileAccess.file_exists(ruta):
		push_error("[Mundo] No existe el archivo %s" % ruta)
		return {}
	return desde_texto(FileAccess.get_file_as_string(ruta))


static func desde_texto(texto: String) -> Dictionary:
	var d: Variant = JSON.parse_string(texto)
	if not d is Dictionary:
		push_error("[Mundo] El archivo no es un JSON válido.")
		return {}
	var error := validar(d)
	if error != "":
		push_error("[Mundo] " + error)
		return {}
	return d


## Devuelve "" si el mundo es válido, o un mensaje que explica el problema.
static func validar(d: Dictionary) -> String:
	if str(d.get("formato", "")) != FORMATO:
		return "'formato' debe ser \"%s\"" % FORMATO
	if int(d.get("version", 0)) < 1 or int(d.get("version", 0)) > VERSION:
		return "'version' no soportada (esta Semilla lee hasta la %d)" % VERSION
	if not d.get("nombre") is String:
		return "falta 'nombre'"
	var bloques: Variant = d.get("bloques")
	if not bloques is Array:
		return "falta la lista 'bloques'"
	if bloques.size() > MAX_BLOQUES:
		return "demasiados bloques (%d, máximo %d)" % [bloques.size(), MAX_BLOQUES]
	for i in bloques.size():
		var b: Variant = bloques[i]
		if not b is Dictionary:
			return "el bloque %d no es un objeto { }" % i
		if not _es_v3(b.get("pos")) or not _es_v3(b.get("tam")):
			return "el bloque %d necesita 'pos' y 'tam' como [x, y, z]" % i
	return ""


static func _es_v3(v: Variant) -> bool:
	if not v is Array or v.size() != 3:
		return false
	for x in v:
		if not (x is float or x is int):
			return false
	return true


static func _v3(v: Variant, defecto: Vector3) -> Vector3:
	if not _es_v3(v):
		return defecto
	return Vector3(float(v[0]), float(v[1]), float(v[2]))


static func _color(v: Variant, defecto: Color) -> Color:
	if v == null:
		return defecto
	return Color.from_string(str(v), defecto)


# --- Consultas que usa Cardinal ----------------------------------------------

func nombre() -> String:
	return str(datos.get("nombre", "Mundo sin nombre"))


func punto_aparicion() -> Vector3:
	var aparicion: Dictionary = datos.get("aparicion", {})
	var centro := _v3(aparicion.get("centro"), Vector3(0.0, 1.0, 0.0))
	var radio := float(aparicion.get("radio", 3.0))
	return centro + Vector3(randf_range(-radio, radio), 0.0, randf_range(-radio, radio))


func limite_caida() -> float:
	return float(datos.get("limite_caida", -20.0))


# --- Construcción ------------------------------------------------------------

func construir(d: Dictionary) -> void:
	for hijo in get_children():
		hijo.queue_free()
	datos = d
	_construir_cielo(d.get("cielo", {}))
	_construir_sol(d.get("sol", {}))
	for b in d["bloques"]:
		_construir_bloque(b)
	print("[Mundo] Construido '%s' con %d bloques." % [nombre(), d["bloques"].size()])


func _construir_cielo(c: Dictionary) -> void:
	var material := ProceduralSkyMaterial.new()
	material.sky_top_color = _color(c.get("arriba"), Color("#3a6fb5"))
	material.sky_horizon_color = _color(c.get("horizonte"), Color("#a9c8e8"))
	material.ground_horizon_color = material.sky_horizon_color
	material.ground_bottom_color = _color(c.get("suelo"), Color("#3b4a2f"))
	var cielo := Sky.new()
	cielo.sky_material = material
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = cielo
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	var entorno := WorldEnvironment.new()
	entorno.environment = env
	add_child(entorno)


func _construir_sol(s: Dictionary) -> void:
	var sol := DirectionalLight3D.new()
	sol.rotation_degrees = _v3(s.get("rotacion"), Vector3(-50.0, -30.0, 0.0))
	sol.light_color = _color(s.get("color"), Color.WHITE)
	sol.light_energy = float(s.get("energia", 1.0))
	sol.shadow_enabled = true
	add_child(sol)


func _construir_bloque(b: Dictionary) -> void:
	var tamano := _v3(b.get("tam"), Vector3.ONE)
	var cuerpo := StaticBody3D.new()
	cuerpo.position = _v3(b.get("pos"), Vector3.ZERO)
	cuerpo.rotation_degrees.y = float(b.get("giro", 0.0))

	var colision := CollisionShape3D.new()
	var forma := BoxShape3D.new()
	forma.size = tamano
	colision.shape = forma
	cuerpo.add_child(colision)

	var malla := MeshInstance3D.new()
	var caja := BoxMesh.new()
	caja.size = tamano
	malla.mesh = caja
	var material := StandardMaterial3D.new()
	material.albedo_color = _color(b.get("color"), Color(0.6, 0.6, 0.6))
	malla.material_override = material
	cuerpo.add_child(malla)

	add_child(cuerpo)
