extends Node3D
## Constructor de mundos: convierte datos de un archivo .seed en un mundo 3D.
## El mismo código construye CUALQUIER mundo; lo que cambia son los datos.
## Así crear un mundo nuevo no requiere programar (la idea central de la Semilla).

const Objetos = preload("res://core/objetos.gd")
const Misiones = preload("res://cardinal/misiones.gd")
const Reglas = preload("res://core/reglas.gd")
const Eventos = preload("res://cardinal/eventos.gd")

const FORMATO := "semilla-mundo"
## v2 (Fase F): el mundo puede traer sus propias "reglas" (ver core/reglas.gd).
const VERSION := 2
const MAX_BLOQUES := 5000
const MAX_ENEMIGOS := 300
const MAX_PERSONALIDAD := 800
## Mundos incluidos en el proyecto (se suben a git).
const CARPETA_PROYECTO := "res://mundos"
## Mundos creados con el editor por el usuario (funciona también en juegos exportados).
const CARPETA_USUARIO := "user://mundos"

var datos: Dictionary = {}
## id de NPC -> Label3D sobre su cabeza ("!", "?", "…"); lo actualiza el jugador local.
var marcadores_npc := {}
var _reglas: RefCounted  # core/reglas.gd, calculadas una vez por mundo
var _bloques_por_id := {}  # "id" del .seed -> StaticBody3D (para los eventos)


# --- Carga y validación ------------------------------------------------------

## Lee un mundo por nombre ("desierto") o por ruta ("res://mundos/desierto.seed").
## Por nombre busca primero en los mundos del usuario y luego en los del proyecto.
static func cargar(nombre_o_ruta: String) -> Dictionary:
	var ruta := ruta_de(nombre_o_ruta)
	if ruta == "":
		push_error("[Mundo] No existe el mundo '%s'" % nombre_o_ruta)
		return {}
	return desde_texto(FileAccess.get_file_as_string(ruta))


## Devuelve la ruta del archivo de un mundo, o "" si no existe.
static func ruta_de(nombre_o_ruta: String) -> String:
	if nombre_o_ruta.ends_with(".seed"):
		return nombre_o_ruta if FileAccess.file_exists(nombre_o_ruta) else ""
	for carpeta in [CARPETA_USUARIO, CARPETA_PROYECTO]:
		var ruta := "%s/%s.seed" % [carpeta, nombre_o_ruta]
		if FileAccess.file_exists(ruta):
			return ruta
	return ""


## Nombres de todos los mundos disponibles (proyecto + usuario), sin repetir.
static func listar() -> PackedStringArray:
	var nombres: PackedStringArray = []
	for carpeta in [CARPETA_PROYECTO, CARPETA_USUARIO]:
		if not DirAccess.dir_exists_absolute(carpeta):
			continue
		for archivo in DirAccess.get_files_at(carpeta):
			var nombre := archivo.trim_suffix(".seed")
			if archivo.ends_with(".seed") and not nombres.has(nombre):
				nombres.append(nombre)
	nombres.sort()
	return nombres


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

	if d.has("jugador") and not d["jugador"] is Dictionary:
		return "'jugador' debe ser un objeto { }"
	if d.has("reglas") and int(d.get("version", 1)) < 2:
		return "un mundo con 'reglas' debe ser \"version\": 2"
	var reglas := Reglas.desde_mundo(d)
	if reglas.error != "":
		return "reglas: " + reglas.error

	var propios: Variant = d.get("objetos", {})
	if not propios is Dictionary:
		return "'objetos' debe ser un objeto { }"
	var catalogo := Objetos.catalogo(d)
	for id in propios:
		var error_objeto := Objetos.validar(str(id), catalogo[id], reglas.ranuras())
		if error_objeto != "":
			return error_objeto

	var tipos: Variant = d.get("tipos_enemigo", {})
	if not tipos is Dictionary:
		return "'tipos_enemigo' debe ser un objeto { }"
	for nombre_tipo in tipos:
		if not tipos[nombre_tipo] is Dictionary:
			return "el tipo de enemigo '%s' debe ser un objeto { }" % nombre_tipo
		var botin: Variant = tipos[nombre_tipo].get("botin", [])
		if not botin is Array:
			return "el 'botin' de '%s' debe ser una lista [ ]" % nombre_tipo
		for b in botin:
			if not b is Dictionary or not catalogo.has(str(b.get("objeto", ""))):
				return "el botín de '%s' usa un objeto que no existe: %s" % [nombre_tipo, b]

	var en_suelo: Variant = d.get("objetos_en_suelo", [])
	if not en_suelo is Array:
		return "'objetos_en_suelo' debe ser una lista [ ]"
	for i in en_suelo.size():
		var o: Variant = en_suelo[i]
		if not o is Dictionary or not _es_v3(o.get("pos")) or not catalogo.has(str(o.get("objeto", ""))):
			return "el objeto en el suelo %d necesita 'pos' y un 'objeto' que exista" % i
	var enemigos: Variant = d.get("enemigos", [])
	if not enemigos is Array:
		return "'enemigos' debe ser una lista [ ]"
	if enemigos.size() > MAX_ENEMIGOS:
		return "demasiados enemigos (%d, máximo %d)" % [enemigos.size(), MAX_ENEMIGOS]
	for i in enemigos.size():
		var e: Variant = enemigos[i]
		if not e is Dictionary or not _es_v3(e.get("pos")):
			return "el enemigo %d necesita 'tipo' y 'pos' como [x, y, z]" % i
		if not tipos.has(str(e.get("tipo", ""))):
			return "el enemigo %d usa el tipo '%s', que no está en 'tipos_enemigo'" % [i, e.get("tipo", "")]

	var portales: Variant = d.get("portales", [])
	if not portales is Array:
		return "'portales' debe ser una lista [ ]"
	for i in portales.size():
		var p: Variant = portales[i]
		if not p is Dictionary or not _es_v3(p.get("pos")) or str(p.get("destino", "")) == "":
			return "el portal %d necesita 'pos' como [x, y, z] y un 'destino'" % i
	var error_misiones := Misiones.validar(d, catalogo)
	if error_misiones != "":
		return error_misiones
	var error_eventos := Eventos.validar(d, catalogo, reglas.estadisticas())
	if error_eventos != "":
		return "eventos: " + error_eventos
	# "personalidad" (opcional): quién es el NPC, para conversar con IA (cardinal/ia.gd).
	for n in d.get("npcs", []):
		if n.has("personalidad"):
			var personalidad: Variant = n["personalidad"]
			if not personalidad is String:
				return "la 'personalidad' del NPC '%s' debe ser un texto" % n["id"]
			if personalidad.length() > MAX_PERSONALIDAD:
				return "la 'personalidad' del NPC '%s' es muy larga (%d caracteres, máximo %d)" % [
					n["id"], personalidad.length(), MAX_PERSONALIDAD]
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


## Las reglas de juego de este mundo (core/reglas.gd). Ya validadas al cargarlo.
func reglas() -> RefCounted:
	if _reglas == null:
		_reglas = Reglas.desde_mundo(datos)
	return _reglas


## Eventos: muestra u oculta (con su colisión) y mueve un bloque con "id".
func aplicar_estado_bloque(id: String, visible: bool, posicion: Vector3, duracion: float) -> void:
	var cuerpo: StaticBody3D = _bloques_por_id.get(id)
	if cuerpo == null or not is_instance_valid(cuerpo):
		return
	print("[Mundo] Bloque '%s' %s en %s." % [id, "visible" if visible else "oculto", posicion])
	cuerpo.visible = visible
	for hijo in cuerpo.get_children():
		if hijo is CollisionShape3D:
			hijo.set_deferred("disabled", not visible)
	if cuerpo.position.is_equal_approx(posicion):
		return
	if duracion <= 0.0 or not cuerpo.is_inside_tree():
		cuerpo.position = posicion
	else:
		cuerpo.create_tween().tween_property(cuerpo, "position", posicion, duracion) \
			.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)


## Solo la parte del .seed que define las reglas (para enviarla con cada jugador
## y enemigo: así no dependen de que el mundo haya llegado antes).
func datos_reglas() -> Dictionary:
	var d := {}
	for clave in ["reglas", "jugador"]:
		if datos.has(clave):
			d[clave] = datos[clave]
	return d


func tipos_enemigo() -> Dictionary:
	return datos.get("tipos_enemigo", {})


## Lista de {tipo, pos} con dónde aparece cada enemigo.
func enemigos() -> Array:
	return datos.get("enemigos", [])


## Objetos válidos en este mundo (catálogo base + los del .seed).
func catalogo_objetos() -> Dictionary:
	return Objetos.catalogo(datos)


## Lista de {objeto, pos, reaparicion}: objetos colocados en el suelo.
func objetos_en_suelo() -> Array:
	return datos.get("objetos_en_suelo", [])


## Personajes no jugadores: {id, nombre, pos, color, giro, dialogo[], misiones[], despedida}.
func npcs() -> Array:
	return datos.get("npcs", [])


func npc(id: String) -> Dictionary:
	for n in npcs():
		if str(n.get("id")) == id:
			return n
	return {}


## Definiciones de misiones de este mundo (id -> {nombre, tipo, objetivo, ...}).
func misiones() -> Dictionary:
	return datos.get("misiones", {})


## Lista de {pos, destino, nombre, radio, color}: puertas hacia otros mundos.
func portales() -> Array:
	return datos.get("portales", [])


static func vector(v: Variant) -> Vector3:
	return _v3(v, Vector3.ZERO)


# --- Construcción ------------------------------------------------------------

func construir(d: Dictionary, anunciar := true) -> void:
	for hijo in get_children():
		remove_child(hijo)
		hijo.queue_free()
	datos = d
	_reglas = null
	_bloques_por_id.clear()
	_construir_cielo(d.get("cielo", {}))
	_construir_sol(d.get("sol", {}))
	var bloques: Array = d["bloques"]
	for i in bloques.size():
		_construir_bloque(bloques[i], i)
	for p in d.get("portales", []):
		_construir_portal(p)
	marcadores_npc = {}
	for n in d.get("npcs", []):
		_construir_npc(n)
	if anunciar:
		print("[Mundo] Construido '%s' con %d bloques." % [nombre(), bloques.size()])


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


## Portal: un anillo brillante con el nombre del mundo de destino.
## Solo es visual; quien decide el viaje es Cardinal en el servidor.
func _construir_portal(p: Dictionary) -> void:
	var radio := float(p.get("radio", 1.5))
	var color := _color(p.get("color"), Color("#7fd4ff"))
	var base := Node3D.new()
	base.position = _v3(p.get("pos"), Vector3.ZERO)
	add_child(base)

	var anillo := MeshInstance3D.new()
	var toro := TorusMesh.new()
	toro.inner_radius = radio * 0.85
	toro.outer_radius = radio
	anillo.mesh = toro
	anillo.rotation_degrees.x = 90.0
	anillo.position.y = radio + 0.1
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.emission_enabled = true
	material.emission = color
	material.emission_energy_multiplier = 2.5
	anillo.material_override = material
	base.add_child(anillo)

	var etiqueta := Label3D.new()
	etiqueta.text = "→ " + str(p.get("nombre", p.get("destino", "")))
	etiqueta.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	etiqueta.position.y = radio * 2.0 + 0.6
	etiqueta.modulate = color
	etiqueta.font_size = 44
	etiqueta.outline_size = 10
	base.add_child(etiqueta)


## NPC: figura con sombrero, nombre y un marcador de misión encima.
## Es solo visual (sin colisión); hablar con él lo valida Cardinal.
func _construir_npc(n: Dictionary) -> void:
	var color := _color(n.get("color"), Color("#d9c27a"))
	var base := Node3D.new()
	base.position = _v3(n.get("pos"), Vector3.ZERO)
	base.rotation_degrees.y = float(n.get("giro", 0.0))
	add_child(base)

	var cuerpo := MeshInstance3D.new()
	var capsula := CapsuleMesh.new()
	capsula.radius = 0.42
	capsula.height = 1.8
	cuerpo.mesh = capsula
	cuerpo.position.y = 0.9
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	cuerpo.material_override = material
	base.add_child(cuerpo)

	var sombrero := MeshInstance3D.new()
	var cono := CylinderMesh.new()
	cono.top_radius = 0.04
	cono.bottom_radius = 0.55
	cono.height = 0.55
	sombrero.mesh = cono
	sombrero.position.y = 1.95
	var material_sombrero := StandardMaterial3D.new()
	material_sombrero.albedo_color = color.darkened(0.45)
	sombrero.material_override = material_sombrero
	base.add_child(sombrero)

	var etiqueta := Label3D.new()
	etiqueta.text = str(n.get("nombre", n.get("id", "")))
	etiqueta.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	etiqueta.position.y = 2.55
	etiqueta.modulate = color.lightened(0.35)
	etiqueta.font_size = 40
	etiqueta.pixel_size = 0.007
	etiqueta.outline_size = 10
	base.add_child(etiqueta)

	var marcador := Label3D.new()
	marcador.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	marcador.position.y = 3.15
	marcador.modulate = Color(1.0, 0.85, 0.2)
	marcador.font_size = 96
	marcador.pixel_size = 0.009
	marcador.outline_size = 18
	base.add_child(marcador)
	marcadores_npc[str(n.get("id"))] = marcador


func _construir_bloque(b: Dictionary, indice: int) -> void:
	var tamano := _v3(b.get("tam"), Vector3.ONE)
	var cuerpo := StaticBody3D.new()
	cuerpo.set_meta("indice_bloque", indice)
	cuerpo.set_meta("id_bloque", str(b.get("_id", "")))  # el editor lo usa para saber qué bloque borrar
	if b.get("id") is String:
		_bloques_por_id[b["id"]] = cuerpo  # los eventos lo ocultan, muestran o mueven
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
