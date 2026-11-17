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
}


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
	malla.mesh = st.commit()
	esqueleto.add_child(malla)
	malla.skeleton = NodePath("..")
	malla.skin = esqueleto.create_skin_from_rest_transforms()

	var documento := GLTFDocument.new()
	var estado := GLTFState.new()
	documento.append_from_scene(raiz, estado)
	var glb := documento.generate_buffer(estado)
	raiz.free()
	return _con_vrm(glb, titulo)


## Añade la extensión VRMC_vrm (humanoide y metadatos) al JSON del .glb.
static func _con_vrm(glb: PackedByteArray, titulo: String) -> PackedByteArray:
	var largo_json := glb.decode_u32(12)
	var json: Dictionary = JSON.parse_string(glb.slice(20, 20 + largo_json).get_string_from_utf8())
	var huesos := {}
	var nodos: Array = json.get("nodes", [])
	for i in nodos.size():
		var nombre := str(nodos[i].get("name", ""))
		if HUESOS.has(nombre):
			huesos[nombre] = {"node": i}
	var extensiones: Dictionary = json.get("extensions", {})
	extensiones["VRMC_vrm"] = {
		"specVersion": "1.0",
		"meta": {"name": titulo, "authors": ["Semilla"], "licenseUrl": "https://vrm.dev/licenses/1.0/"},
		"humanoid": {"humanBones": huesos},
	}
	json["extensions"] = extensiones
	var usadas: Array = json.get("extensionsUsed", [])
	usadas.append("VRMC_vrm")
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
