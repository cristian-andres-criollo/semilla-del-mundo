extends RefCounted
## Avatares VRM (Fase D): leer, validar y construir el avatar 3D de un jugador.
##
## Un .vrm es un glTF binario (.glb) con una extensión que dice qué hueso es
## cada parte del cuerpo ("humanoide"). Se admiten VRM 0.x (extensión "VRM")
## y VRM 1.0 ("VRMC_vrm"). No hace falta ningún complemento: Godot lee el glTF
## y aquí se lee la extensión a mano. Los materiales MToon se ven como
## materiales normales (con su textura y color base).
##
## Los archivos llegan de otros jugadores por la red, así que NUNCA se confía
## en ellos: validar() revisa tamaño, estructura, límites y que no apunten a
## archivos externos ANTES de que Godot los lea. El servidor valida al recibir
## y cada cliente vuelve a validar antes de cargar.

const AnimadorAvatar = preload("res://core/avatar_animador.gd")
const Glb = preload("res://core/glb.gd")

const MAX_BYTES := 32 * 1024 * 1024
const ALTURA_MIN := 1.3   # el avatar se escala para quedar entre estas alturas (m)
const ALTURA_MAX := 2.0

## Huesos sin los que no se puede animar (nombres de VRM 1.0).
const HUESOS_NECESARIOS := ["hips", "spine", "head",
	"leftUpperArm", "leftLowerArm", "rightUpperArm", "rightLowerArm",
	"leftUpperLeg", "leftLowerLeg", "rightUpperLeg", "rightLowerLeg"]


## Huella SHA-256 (en hexadecimal): identifica el avatar en la red y en la caché.
static func huella(bytes: PackedByteArray) -> String:
	return Glb.huella(bytes)


static func huella_valida(texto: String) -> bool:
	return texto.length() == 64 and texto.is_valid_hex_number()


## Revisa un .vrm sin cargarlo. Devuelve:
##   {ok: true, version: 0|1, titulo, huesos: {hueso_humanoide: índice_de_nodo}}
##   {ok: false, motivo}
static func validar(bytes: PackedByteArray) -> Dictionary:
	var base := Glb.validar(bytes, "avatar", MAX_BYTES)
	if not base["ok"]:
		return base
	var json: Dictionary = base["json"]

	# El humanoide de VRM 1.0 o 0.x.
	var extensiones: Variant = json.get("extensions", {})
	if not extensiones is Dictionary:
		return _error("No es un avatar VRM (sin extensiones).")
	var huesos := {}
	var version := -1
	var titulo := ""
	if extensiones.get("VRMC_vrm") is Dictionary:
		version = 1
		var vrm: Dictionary = extensiones["VRMC_vrm"]
		var meta: Variant = vrm.get("meta", {})
		titulo = str(meta.get("name", "")) if meta is Dictionary else ""
		var humanoide: Variant = vrm.get("humanoid", {})
		var lista: Variant = humanoide.get("humanBones", {}) if humanoide is Dictionary else {}
		if lista is Dictionary:
			for nombre in lista:
				if lista[nombre] is Dictionary:
					huesos[str(nombre)] = int(lista[nombre].get("node", -1))
	elif extensiones.get("VRM") is Dictionary:
		version = 0
		var vrm: Dictionary = extensiones["VRM"]
		var meta: Variant = vrm.get("meta", {})
		titulo = str(meta.get("title", "")) if meta is Dictionary else ""
		var humanoide: Variant = vrm.get("humanoid", {})
		var lista: Variant = humanoide.get("humanBones", []) if humanoide is Dictionary else []
		if lista is Array:
			for b in lista:
				if b is Dictionary:
					huesos[str(b.get("bone", ""))] = int(b.get("node", -1))
	else:
		return _error("No es un avatar VRM (falta la extensión VRM o VRMC_vrm).")
	var nodos := _lista(json, "nodes").size()
	for nombre in HUESOS_NECESARIOS:
		if not huesos.has(nombre) or huesos[nombre] < 0 or huesos[nombre] >= nodos:
			return _error("Al avatar le falta el hueso '%s'." % nombre)
	return {"ok": true, "version": version, "titulo": titulo.left(80), "huesos": huesos}


## Construye el avatar listo para ponerlo en la escena: mira hacia -Z (como
## los jugadores), con los pies en y = 0, escalado a una altura razonable y
## con un AnimadorAvatar dentro. Devuelve null si no se puede (motivo en consola).
## Tarda unas décimas de segundo: se puede llamar desde un hilo.
static func construir(bytes: PackedByteArray) -> Node3D:
	var info := validar(bytes)
	if not info["ok"]:
		push_warning("[Avatar] " + str(info["motivo"]))
		return null
	var documento := GLTFDocument.new()
	var estado := GLTFState.new()
	if documento.append_from_buffer(bytes, "", estado) != OK:
		push_warning("[Avatar] Godot no pudo leer el avatar.")
		return null
	var modelo := documento.generate_scene(estado) as Node3D
	if modelo == null:
		return null
	var esqueletos := modelo.find_children("*", "Skeleton3D", true, false)
	if esqueletos.size() != 1:
		push_warning("[Avatar] El avatar debe tener exactamente un esqueleto (tiene %d)." % esqueletos.size())
		modelo.free()
		return null
	var esqueleto: Skeleton3D = esqueletos[0]
	# Hueso humanoide -> índice de hueso del esqueleto (por el nombre del nodo glTF).
	var nodos := estado.get_nodes()
	var mapa := {}
	for nombre in info["huesos"]:
		var gltf: GLTFNode = nodos[int(info["huesos"][nombre])]
		var hueso := esqueleto.find_bone(gltf.resource_name)
		if hueso >= 0:
			mapa[nombre] = hueso
	for nombre in HUESOS_NECESARIOS:
		if not mapa.has(nombre):
			push_warning("[Avatar] El hueso '%s' no está en el esqueleto." % nombre)
			modelo.free()
			return null

	var raiz := Node3D.new()
	raiz.name = "Avatar"
	raiz.add_child(modelo)
	# VRM 1.0 mira hacia +Z y VRM 0.x hacia -Z; los jugadores, hacia -Z.
	if int(info["version"]) == 1:
		modelo.rotation.y = PI
	# Altura: lo más alto de sus mallas (o la cabeza, si las mallas no lo dicen bien).
	var altura := (_transformacion_en(modelo, esqueleto) * esqueleto.get_bone_global_rest(mapa["head"]).origin).y * 1.1
	for malla in modelo.find_children("*", "MeshInstance3D", true, false):
		var caja: AABB = _transformacion_en(modelo, malla) * (malla as MeshInstance3D).get_aabb()
		altura = maxf(altura, caja.end.y)
	altura = maxf(altura, 0.01)
	var escala := clampf(altura, ALTURA_MIN, ALTURA_MAX) / altura
	modelo.scale = Vector3.ONE * escala

	# El animador se prepara solo al entrar en la escena (también en las copias).
	var animador := AnimadorAvatar.new()
	animador.name = "Animador"
	raiz.add_child(animador)
	raiz.set_meta("huesos", mapa)
	raiz.set_meta("version", int(info["version"]))
	raiz.set_meta("titulo", info["titulo"])
	raiz.set_meta("altura", altura * escala)
	return raiz


static func _transformacion_en(raiz: Node3D, nodo: Node3D) -> Transform3D:
	# Transformación de "nodo" relativa a "raiz" (sin estar en el árbol de escena).
	var t := Transform3D.IDENTITY
	var actual: Node = nodo
	while actual != null and actual != raiz:
		if actual is Node3D:
			t = (actual as Node3D).transform * t
		actual = actual.get_parent()
	return t


static func _lista(json: Dictionary, clave: String) -> Array:
	var v: Variant = json.get(clave, [])
	return v if v is Array else []


static func _error(motivo: String) -> Dictionary:
	return {"ok": false, "motivo": motivo}
