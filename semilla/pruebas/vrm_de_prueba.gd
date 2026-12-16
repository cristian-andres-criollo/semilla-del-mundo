extends SceneTree
## Crea un avatar VRM 1.0 pequeño para las pruebas (sin depender de modelos
## ajenos): un esqueleto humanoide en pose T con una caja por hueso.
##
## Como script:  godot --headless --path . -s res://pruebas/vrm_de_prueba.gd -- RUTA.vrm [titulo]
## Desde otra prueba: VrmDePrueba.crear("Título") devuelve los bytes del .vrm.

## hueso -> [padre, posición (del modelo, mira a +Z como VRM 1.0)]
const HUESOS := {
	"hips": ["", Vector3(0, 0.95, 0)],
	"spine": ["hips", Vector3(0, 1.1, 0)],
	"chest": ["spine", Vector3(0, 1.25, 0)],
	"neck": ["chest", Vector3(0, 1.45, 0)],
	"head": ["neck", Vector3(0, 1.55, 0)],
	"leftEye": ["head", Vector3(0.04, 1.62, -0.06)],
	"rightEye": ["head", Vector3(-0.04, 1.62, -0.06)],
	"leftUpperArm": ["chest", Vector3(0.18, 1.4, 0)],
	"leftLowerArm": ["leftUpperArm", Vector3(0.45, 1.4, 0)],
	"leftHand": ["leftLowerArm", Vector3(0.7, 1.4, 0)],
	"rightUpperArm": ["chest", Vector3(-0.18, 1.4, 0)],
	"rightLowerArm": ["rightUpperArm", Vector3(-0.45, 1.4, 0)],
	"rightHand": ["rightLowerArm", Vector3(-0.7, 1.4, 0)],
	"leftUpperLeg": ["hips", Vector3(0.1, 0.9, 0)],
	"leftLowerLeg": ["leftUpperLeg", Vector3(0.1, 0.5, 0)],
	"leftFoot": ["leftLowerLeg", Vector3(0.1, 0.08, 0)],
	"rightUpperLeg": ["hips", Vector3(-0.1, 0.9, 0)],
	"rightLowerLeg": ["rightUpperLeg", Vector3(-0.1, 0.5, 0)],
	"rightFoot": ["rightLowerLeg", Vector3(-0.1, 0.08, 0)],
	# Un mechón de pelo (no es del humanoide): cadena elástica de VRMC_springBone.
	"pelo1": ["head", Vector3(0, 1.62, -0.1)],
	"pelo2": ["pelo1", Vector3(0, 1.45, -0.16)],
	"pelo3": ["pelo2", Vector3(0, 1.28, -0.2)],
}
const ELASTICOS := ["pelo1", "pelo2", "pelo3"]


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	if args.is_empty():
		print("Uso: -s res://pruebas/vrm_de_prueba.gd -- RUTA.vrm [titulo]")
		quit(1)
		return
	var bytes := crear(args[1] if args.size() > 1 else "Avatar de prueba")
	var archivo := FileAccess.open(args[0], FileAccess.WRITE)
	archivo.store_buffer(bytes)
	archivo.close()
	print("[Prueba] VRM de prueba creado en %s (%d bytes)." % [args[0], bytes.size()])
	quit(0)


## Bytes de un .vrm (glb + extensión VRMC_vrm). "titulo" va en sus metadatos.
static func crear(titulo: String, variar := 0.0) -> PackedByteArray:
	var raiz := Node3D.new()
	raiz.name = "Avatar"
	var esqueleto := Skeleton3D.new()
	esqueleto.name = "Esqueleto"
	raiz.add_child(esqueleto)
	for nombre in HUESOS:
		var i := esqueleto.add_bone(nombre)
		var padre := str(HUESOS[nombre][0])
		var posicion: Vector3 = HUESOS[nombre][1]
		if padre != "":
			esqueleto.set_bone_parent(i, esqueleto.find_bone(padre))
			posicion -= HUESOS[padre][1]
		esqueleto.set_bone_rest(i, Transform3D(Basis.IDENTITY, posicion))
	esqueleto.reset_bone_poses()

	# Una caja por hueso, pegada a él (piel con peso 1).
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var caja := BoxMesh.new()
	caja.size = Vector3(0.12, 0.12, 0.12) * (1.0 + variar)
	var datos := caja.get_mesh_arrays()
	var vertices: PackedVector3Array = datos[Mesh.ARRAY_VERTEX]
	var normales: PackedVector3Array = datos[Mesh.ARRAY_NORMAL]
	var indices: PackedInt32Array = datos[Mesh.ARRAY_INDEX]
	for nombre in HUESOS:
		var b := esqueleto.find_bone(nombre)
		var centro: Vector3 = HUESOS[nombre][1]
		for k in indices:
			st.set_bones(PackedInt32Array([b, 0, 0, 0]))
			st.set_weights(PackedFloat32Array([1.0, 0.0, 0.0, 0.0]))
			st.set_normal(normales[k])
			st.add_vertex(vertices[k] + centro)
	var malla := MeshInstance3D.new()
	malla.name = "Cuerpo"
	malla.mesh = _con_expresiones(st.commit(), esqueleto.find_bone("head"))
	var piel := StandardMaterial3D.new()
	piel.resource_name = "Piel"
	piel.albedo_color = Color(1.0, 0.8, 0.6)
	var dibujo := Image.create(4, 4, false, Image.FORMAT_RGBA8)
	dibujo.fill(Color(0.9, 0.9, 0.9))
	piel.albedo_texture = ImageTexture.create_from_image(dibujo)
	malla.mesh.surface_set_material(0, piel)
	esqueleto.add_child(malla)
	malla.skeleton = NodePath("..")
	malla.skin = esqueleto.create_skin_from_rest_transforms()

	var documento := GLTFDocument.new()
	var estado := GLTFState.new()
	documento.append_from_scene(raiz, estado)
	var glb := documento.generate_buffer(estado)
	raiz.free()
	return _con_vrm(glb, titulo)


## Dos expresiones en la malla (blend shapes): «parpadeo» achata la caja de la cabeza y «boca» la estira.
static func _con_expresiones(base: ArrayMesh, hueso_cabeza: int) -> ArrayMesh:
	var arrays := base.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var huesos: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
	var formas := []
	for cambio in [Vector3(0, -0.04, 0), Vector3(0, 0.04, 0), Vector3(0.03, 0, 0), Vector3(-0.03, 0, 0), Vector3(0, 0, 0.03)]:
		var movidos := vertices.duplicate()
		for i in movidos.size():
			if huesos[i * 4] == hueso_cabeza and movidos[i].y > HUESOS["head"][1].y:
				movidos[i] += cambio
		var forma := []
		forma.resize(Mesh.ARRAY_MAX)
		forma[Mesh.ARRAY_VERTEX] = movidos
		forma[Mesh.ARRAY_NORMAL] = arrays[Mesh.ARRAY_NORMAL]
		formas.append(forma)
	var malla := ArrayMesh.new()
	malla.add_blend_shape("parpadeo")
	malla.add_blend_shape("boca")
	malla.add_blend_shape("alegria")
	malla.add_blend_shape("tristeza")
	malla.add_blend_shape("o")
	malla.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, formas)
	return malla


## Añade la extensión VRMC_vrm (humanoide y metadatos) al JSON del .glb.
static func _con_vrm(glb: PackedByteArray, titulo: String) -> PackedByteArray:
	var largo_json := glb.decode_u32(12)
	var json: Dictionary = JSON.parse_string(glb.slice(20, 20 + largo_json).get_string_from_utf8())
	var huesos := {}
	var indices := {}
	var nodos: Array = json.get("nodes", [])
	for i in nodos.size():
		var nombre := str(nodos[i].get("name", ""))
		indices[nombre] = i
		if HUESOS.has(nombre) and not nombre in ELASTICOS:
			huesos[nombre] = {"node": i}
	var extensiones: Dictionary = json.get("extensions", {})
	extensiones["VRMC_vrm"] = {
		"specVersion": "1.0",
		"meta": {"name": titulo, "authors": ["Semilla"], "licenseUrl": "https://vrm.dev/licenses/1.0/"},
		"humanoid": {"humanBones": huesos},
		"expressions": {"preset": {
			"blink": {"morphTargetBinds": [{"node": indices["Cuerpo"], "index": 0, "weight": 1.0}]},
			"aa": {"morphTargetBinds": [{"node": indices["Cuerpo"], "index": 1, "weight": 1.0}]},
			"happy": {"morphTargetBinds": [{"node": indices["Cuerpo"], "index": 2, "weight": 1.0}]},
			"sad": {"morphTargetBinds": [{"node": indices["Cuerpo"], "index": 3, "weight": 0.8}]},
			"oh": {"morphTargetBinds": [{"node": indices["Cuerpo"], "index": 4, "weight": 1.0}]},
		}},
	}
	# El mechón de pelo cuelga y se mueve; la cabeza es una esfera con la que choca.
	var juntas := []
	for nombre in ELASTICOS:
		juntas.append({"node": indices[nombre], "hitRadius": 0.03, "stiffness": 0.8, "gravityPower": 0.4,
			"gravityDir": [0, -1, 0], "dragForce": 0.4})
	extensiones["VRMC_springBone"] = {
		"specVersion": "1.0",
		"colliders": [{"node": indices["head"], "shape": {"sphere": {"offset": [0, 0.05, 0], "radius": 0.12}}}],
		"colliderGroups": [{"name": "cabeza", "colliders": [0]}],
		"springs": [{"name": "pelo", "joints": juntas, "colliderGroups": [0]}],
	}
	json["extensions"] = extensiones
	# El material es MToon: sombra rosada, borde suave y contorno de 3 mm.
	for m in json.get("materials", []):
		m["extensions"] = {"VRMC_materials_mtoon": {"specVersion": "1.0", "shadeColorFactor": [0.8, 0.5, 0.5],
			"shadingToonyFactor": 0.95, "shadingShiftFactor": -0.1, "parametricRimColorFactor": [0.2, 0.2, 0.3],
			"outlineWidthMode": "worldCoordinates", "outlineWidthFactor": 0.003, "outlineColorFactor": [0.1, 0.05, 0.05],
			"shadeMultiplyTexture": {"index": 0}, "matcapTexture": {"index": 0}, "matcapFactor": [0.5, 0.5, 0.5]}}
	var usadas: Array = json.get("extensionsUsed", [])
	usadas.append("VRMC_vrm")
	usadas.append("VRMC_springBone")
	usadas.append("VRMC_materials_mtoon")
	json["extensionsUsed"] = usadas
	var texto := JSON.stringify(json).to_utf8_buffer()
	while texto.size() % 4 != 0:
		texto.append(0x20)  # el JSON de un .glb se rellena con espacios
	var resto := glb.slice(20 + largo_json)  # el trozo BIN, tal cual
	var salida := PackedByteArray()
	salida.resize(20)
	salida.encode_u32(0, 0x46546C67)
	salida.encode_u32(4, 2)
	salida.encode_u32(8, 20 + texto.size() + resto.size())
	salida.encode_u32(12, texto.size())
	salida.encode_u32(16, 0x4E4F534A)
	return salida + texto + resto
