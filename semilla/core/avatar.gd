extends RefCounted
## Avatares VRM (Fase D): leer, validar y construir el avatar 3D de un jugador.
##
## Un .vrm es un glTF binario (.glb) con una extensión que dice qué hueso es
## cada parte del cuerpo ("humanoide"). Se admiten VRM 0.x (extensión "VRM")
## y VRM 1.0 ("VRMC_vrm"). No hace falta ningún complemento: Godot lee el glTF
## y aquí se lee la extensión a mano. Los materiales MToon se dibujan con su
## sombreado de dibujo animado, su color de sombra y su contorno (core/mtoon.gd).
##
## Huesos elásticos: las cadenas de pelo, ropa y accesorios (VRMC_springBone en 1.0,
## secondaryAnimation en 0.x) se mueven con el SpringBoneSimulator3D del motor, y chocan con
## las esferas del avatar. En calidad baja no se simulan (ahorra CPU).
## Expresiones: el parpadeo y la boca abierta del VRM (blend shapes) los usa el animador:
## parpadea solo y mueve la boca cuando el jugador habla en el chat; y pone cara de alegría al
## subir de nivel, de enojo al atacar, de sorpresa al recibir un golpe y triste al caer.
##
## Los archivos llegan de otros jugadores por la red, así que NUNCA se confía
## en ellos: validar() revisa tamaño, estructura, límites y que no apunten a
## archivos externos ANTES de que Godot los lea. El servidor valida al recibir
## y cada cliente vuelve a validar antes de cargar.

const AnimadorAvatar = preload("res://core/avatar_animador.gd")
const Glb = preload("res://core/glb.gd")
const Aspecto = preload("res://core/aspecto.gd")
const Mtoon = preload("res://core/mtoon.gd")

const MAX_BYTES := 32 * 1024 * 1024
const ALTURA_MIN := 1.3   # el avatar se escala para quedar entre estas alturas (m)
const ALTURA_MAX := 2.0
const MAX_CADENAS := 64          # huesos elásticos: como mucho estas cadenas…
const MAX_JUNTAS := 256          # …y estas juntas en total
const MAX_CHOQUES := 32          # esferas con las que chocan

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
	var elasticos := _elasticos(json, extensiones, version)
	return {"ok": true, "version": version, "titulo": titulo.left(80), "huesos": huesos,
		"cadenas": elasticos["cadenas"], "choques": elasticos["choques"], "expresiones": _expresiones(json, extensiones, version),
		"mtoon": Mtoon.leer(json, extensiones, version)}


## Las expresiones de la cara: {parpadeo: [[nodo, índice de blend shape, peso 0-1]], boca, alegria,
## enojo, tristeza, sorpresa: [...]} (en 0.x no hay «sorpresa»).
static func _expresiones(json: Dictionary, extensiones: Dictionary, version: int) -> Dictionary:
	var nodos := _lista(json, "nodes")
	var r := {"parpadeo": [], "boca": [], "i": [], "u": [], "e": [], "o": [], "alegria": [], "enojo": [], "tristeza": [],
		"sorpresa": []}
	if version == 1:
		var preset: Variant = extensiones["VRMC_vrm"].get("expressions", {})
		preset = preset.get("preset", {}) if preset is Dictionary else {}
		if not preset is Dictionary:
			return r
		for par in [["parpadeo", "blink"], ["boca", "aa"], ["i", "ih"], ["u", "ou"], ["e", "ee"], ["o", "oh"], ["alegria", "happy"], ["enojo", "angry"], ["tristeza", "sad"],
				["sorpresa", "surprised"]]:
			var e: Variant = preset.get(par[1], {})
			var binds: Variant = e.get("morphTargetBinds", []) if e is Dictionary else []
			for b in binds if binds is Array else []:
				if b is Dictionary and (b.get("node") is int or b.get("node") is float) and int(b["node"]) >= 0 and int(b["node"]) < nodos.size() \
						and (b.get("index") is int or b.get("index") is float) and r[par[0]].size() < 16:
					r[par[0]].append([int(b["node"]), int(b["index"]), clampf(float(b.get("weight", 1.0)), 0.0, 1.0)])
	else:
		# 0.x: los grupos dicen la malla (no el nodo) y el peso va de 0 a 100.
		var maestro: Variant = extensiones["VRM"].get("blendShapeMaster", {})
		var grupos: Variant = maestro.get("blendShapeGroups", []) if maestro is Dictionary else []
		for g in grupos if grupos is Array else []:
			if not g is Dictionary:
				continue
			var cual: String = {"blink": "parpadeo", "a": "boca", "i": "i", "u": "u", "e": "e", "o": "o", "joy": "alegria", "angry": "enojo", "sorrow": "tristeza"}.get(
				str(g.get("presetName", "")).to_lower(), "")
			if cual == "" or not g.get("binds") is Array:
				continue
			for b in g["binds"]:
				if not b is Dictionary or not (b.get("mesh") is int or b.get("mesh") is float):
					continue
				for n in nodos.size():
					if nodos[n] is Dictionary and nodos[n].get("mesh") != null and int(nodos[n]["mesh"]) == int(b["mesh"]) and r[cual].size() < 16:
						r[cual].append([n, int(b.get("index", 0)), clampf(float(b.get("weight", 100.0)) / 100.0, 0.0, 1.0)])
	return r


## Las cadenas elásticas del avatar: {cadenas: [{nodos, rigidez, arrastre, gravedad, direccion,
## radio}], choques: [{nodo, centro, radio}]}. Lo que esté mal escrito se ignora (no impide usar
## el avatar) y se respetan los límites.
static func _elasticos(json: Dictionary, extensiones: Dictionary, version: int) -> Dictionary:
	var nodos := _lista(json, "nodes")
	var valido := func(n: Variant) -> bool: return (n is int or n is float) and int(n) >= 0 and int(n) < nodos.size()
	var num := func(d: Variant, clave: String, defecto: float) -> float:
		var v: Variant = d.get(clave, defecto) if d is Dictionary else defecto
		return clampf(float(v), 0.0, 10.0) if (v is int or v is float) else defecto
	var cadenas := []
	var choques := []
	var juntas := 0
	if version == 1 and extensiones.get("VRMC_springBone") is Dictionary:
		var sb: Dictionary = extensiones["VRMC_springBone"]
		for c in sb.get("colliders", []) if sb.get("colliders") is Array else []:
			if choques.size() >= MAX_CHOQUES or not c is Dictionary or not valido.call(c.get("node")):
				continue
			var forma: Variant = c.get("shape", {})
			var esfera: Variant = forma.get("sphere", forma.get("capsule")) if forma is Dictionary else null
			if esfera is Dictionary:
				choques.append({"nodo": int(c["node"]), "centro": _v3(esfera.get("offset")), "radio": num.call(esfera, "radius", 0.0)})
		for r in sb.get("springs", []) if sb.get("springs") is Array else []:
			if cadenas.size() >= MAX_CADENAS or not r is Dictionary or not r.get("joints") is Array:
				continue
			var lista := (r["joints"] as Array).filter(func(j: Variant) -> bool: return j is Dictionary and valido.call(j.get("node")))
			if lista.is_empty() or juntas + lista.size() > MAX_JUNTAS:
				continue
			juntas += lista.size()
			var j0: Dictionary = lista[0]
			var dir := _v3(j0.get("gravityDir"), Vector3.DOWN)
			cadenas.append({"nodos": lista.map(func(j: Dictionary) -> int: return int(j["node"])),
				"rigidez": num.call(j0, "stiffness", 1.0), "arrastre": num.call(j0, "dragForce", 0.4),
				"gravedad": num.call(j0, "gravityPower", 0.0), "direccion": dir, "radio": num.call(j0, "hitRadius", 0.02)})
	elif version == 0 and extensiones["VRM"].get("secondaryAnimation") is Dictionary:
		var sa: Dictionary = extensiones["VRM"]["secondaryAnimation"]
		for g in sa.get("colliderGroups", []) if sa.get("colliderGroups") is Array else []:
			if not g is Dictionary or not valido.call(g.get("node")):
				continue
			for c in g.get("colliders", []) if g.get("colliders") is Array else []:
				if choques.size() < MAX_CHOQUES and c is Dictionary:
					var o: Variant = c.get("offset", {})
					var centro := Vector3(float(o.get("x", 0)), float(o.get("y", 0)), float(o.get("z", 0))) if o is Dictionary else Vector3.ZERO
					choques.append({"nodo": int(g["node"]), "centro": centro, "radio": num.call(c, "radius", 0.0)})
		for g in sa.get("boneGroups", []) if sa.get("boneGroups") is Array else []:
			if not g is Dictionary or not g.get("bones") is Array:
				continue
			var d: Variant = g.get("gravityDir", {})
			var dir := Vector3(float(d.get("x", 0)), float(d.get("y", -1)), float(d.get("z", 0))) if d is Dictionary else Vector3.DOWN
			for raiz in g["bones"]:
				if cadenas.size() >= MAX_CADENAS or not valido.call(raiz):
					continue
				# En 0.x cada hueso es el comienzo de una cadena que baja por su primer hijo.
				var lista := [int(raiz)]
				while lista.size() < 32:
					var hijos: Variant = nodos[lista[-1]].get("children", []) if nodos[lista[-1]] is Dictionary else []
					if not hijos is Array or hijos.is_empty() or not valido.call(hijos[0]) or int(hijos[0]) in lista:
						break
					lista.append(int(hijos[0]))
				if juntas + lista.size() > MAX_JUNTAS:
					continue
				juntas += lista.size()
				cadenas.append({"nodos": lista, "rigidez": num.call(g, "stiffiness", num.call(g, "stiffness", 1.0)),
					"arrastre": num.call(g, "dragForce", 0.4), "gravedad": num.call(g, "gravityPower", 0.0),
					"direccion": dir, "radio": num.call(g, "hitRadius", 0.02)})
	return {"cadenas": cadenas, "choques": choques}


static func _v3(v: Variant, defecto := Vector3.ZERO) -> Vector3:
	if v is Array and v.size() == 3 and v.all(func(x: Variant) -> bool: return x is int or x is float):
		return Vector3(v[0], v[1], v[2])
	return defecto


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

	var simulador := _simular_elasticos(info, estado, esqueleto)
	var con_mtoon := _aplicar_mtoon(modelo, estado, info.get("mtoon", []))
	# Expresiones: [ruta de la malla desde la raíz, índice de blend shape, peso] (las usa el animador).
	var expresiones := {}
	for cual in info.get("expresiones", {}):
		var lista := []
		for b in info["expresiones"][cual]:
			var malla := modelo.find_child((nodos[int(b[0])] as GLTFNode).resource_name, true, false) as MeshInstance3D
			if malla and malla.mesh and int(b[1]) < malla.mesh.get_blend_shape_count():
				lista.append([raiz.get_path_to(malla), int(b[1]), float(b[2])])
		expresiones[cual] = lista

	# El animador se prepara solo al entrar en la escena (también en las copias).
	var animador := AnimadorAvatar.new()
	animador.name = "Animador"
	raiz.add_child(animador)
	raiz.set_meta("huesos", mapa)
	raiz.set_meta("version", int(info["version"]))
	raiz.set_meta("titulo", info["titulo"])
	raiz.set_meta("altura", altura * escala)
	raiz.set_meta("cadenas", simulador.get_setting_count() if simulador else 0)
	raiz.set_meta("expresiones", expresiones)
	raiz.set_meta("mtoon", con_mtoon)
	return raiz


## Cambia los materiales MToon del glTF por su versión de dibujo animado. Devuelve cuántas
## superficies cambió. En calidad baja, sin contorno (es una pasada más por malla).
static func _aplicar_mtoon(modelo: Node3D, estado: GLTFState, mtoon: Array) -> int:
	if mtoon.is_empty():
		return 0
	var materiales := estado.get_materials()
	var cambios := {}   # material original -> MToon
	var por_nombre := {}
	for p in mtoon:
		var i := int(p["material"])
		if i < 0 or i >= materiales.size() or materiales[i] == null:
			continue
		var nuevo := Mtoon.material(materiales[i], p, Aspecto.calidad() != "baja", _textura(estado, int(p.get("textura_sombra", -1))),
			_textura(estado, int(p.get("textura_matcap", -1))))
		cambios[materiales[i]] = nuevo
		if materiales[i].resource_name != "":
			por_nombre[materiales[i].resource_name] = nuevo
	var cuantas := 0
	for malla in modelo.find_children("*", "MeshInstance3D", true, false):
		var mesh := (malla as MeshInstance3D).mesh
		if mesh == null:
			continue
		for s in mesh.get_surface_count():
			var actual := mesh.surface_get_material(s)
			var nuevo: Material = cambios.get(actual, por_nombre.get(actual.resource_name if actual else "", null))
			if nuevo:
				mesh.surface_set_material(s, nuevo)
				cuantas += 1
	return cuantas


## Los huesos elásticos con el SpringBoneSimulator3D del motor (null si no hay o si no se simulan).
static func _simular_elasticos(info: Dictionary, estado: GLTFState, esqueleto: Skeleton3D) -> SpringBoneSimulator3D:
	var cadenas: Array = info.get("cadenas", [])
	# Un servidor sin pantalla no dibuja: no hace falta simular (las pruebas lo piden con un meta).
	if cadenas.is_empty() or (DisplayServer.get_name() == "headless" and not Engine.has_meta("simular_elasticos")):
		return null
	if Aspecto.calidad() == "baja":
		return null   # en calidad baja, pelo y ropa quietos: ahorra CPU
	var nodos := estado.get_nodes()
	var hueso := func(n: int) -> int:
		return esqueleto.find_bone((nodos[n] as GLTFNode).resource_name) if n >= 0 and n < nodos.size() else -1
	var simulador := SpringBoneSimulator3D.new()
	simulador.name = "HuesosElasticos"
	var validas := []
	for c in cadenas:
		var lista: Array = (c["nodos"] as Array).map(func(n: int) -> int: return hueso.call(n))
		if lista.has(-1):
			continue
		validas.append([c, lista])
	if validas.is_empty():
		return null
	simulador.setting_count = validas.size()
	for i in validas.size():
		var c: Dictionary = validas[i][0]
		var lista: Array = validas[i][1]
		simulador.set_root_bone(i, lista[0])
		simulador.set_end_bone(i, lista[-1])
		# Una cadena de un hueso, o la punta de una cadena de 0.x, se alarga un poco para que se mueva.
		simulador.set_extend_end_bone(i, lista.size() == 1 or int(info.get("version", 1)) == 0)
		simulador.set_stiffness(i, float(c["rigidez"]))
		simulador.set_drag(i, float(c["arrastre"]))
		simulador.set_gravity(i, float(c["gravedad"]))
		simulador.set_gravity_direction(i, c["direccion"] if (c["direccion"] as Vector3).length() > 0.0 else Vector3.DOWN)
		simulador.set_radius(i, float(c["radio"]))
		simulador.set_enable_all_child_collisions(i, true)
	for ch in info.get("choques", []):
		var b: int = hueso.call(int(ch["nodo"]))
		if b < 0 or float(ch["radio"]) <= 0.0:
			continue
		var esfera := SpringBoneCollisionSphere3D.new()
		esfera.bone = b
		esfera.position_offset = ch["centro"]
		esfera.radius = float(ch["radio"])
		simulador.add_child(esfera)
	esqueleto.add_child(simulador)
	return simulador


## La textura número `i` del glTF ya cargada por Godot (null si no hay).
static func _textura(estado: GLTFState, i: int) -> Texture2D:
	var texturas := estado.get_textures()
	if i < 0 or i >= texturas.size():
		return null
	var imagen := (texturas[i] as GLTFTexture).src_image
	var imagenes := estado.get_images()
	return imagenes[imagen] if imagen >= 0 and imagen < imagenes.size() else null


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
