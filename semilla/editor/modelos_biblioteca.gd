extends RefCounted
## Biblioteca de modelos 3D de la Semilla: árboles, rocas, casas, torres, vallas…
## No vienen de internet: se generan aquí con piezas geométricas (estilo «low
## poly»), así son libres (CC0) y no ocupan espacio en el juego. Al ponerlos en un
## mundo se guardan como un archivo .glb en la carpeta del mundo, igual que un
## modelo propio: el servidor los revisa y los jugadores los descargan.

## id -> [nombre, categoría, color de muestra, sólido por defecto]
const CATALOGO := {
	"pino": ["Pino", "Naturaleza", "#2f6b3a", true],
	"arbol": ["Árbol", "Naturaleza", "#4e9a3e", true],
	"arbusto": ["Arbusto", "Naturaleza", "#5aa848", false],
	"roca": ["Roca", "Naturaleza", "#8a8a85", true],
	"tronco": ["Tronco caído", "Naturaleza", "#7a5232", true],
	"flores": ["Flores", "Naturaleza", "#e06aa0", false],
	"casa": ["Casa", "Construcción", "#e8d9b5", true],
	"torre": ["Torre", "Construcción", "#a7a39a", true],
	"pozo": ["Pozo", "Construcción", "#9a958a", true],
	"valla": ["Valla", "Construcción", "#a0703c", true],
	"puente": ["Puente", "Construcción", "#8a6a45", true],
	"barril": ["Barril", "Objetos", "#8b5a2b", true],
	"cofre": ["Cofre", "Objetos", "#9b6b33", true],
	"farola": ["Farola", "Objetos", "#ffd76a", true],
	"cartel": ["Cartel", "Objetos", "#b08850", false],
	"banco": ["Banco", "Objetos", "#9a7046", true],
	"palmera": ["Palmera", "Naturaleza", "#3f9a4a", true],
	"cactus": ["Cactus", "Naturaleza", "#4f8f3a", true],
	"hongo": ["Hongo gigante", "Naturaleza", "#d24a3a", true],
	"cristal": ["Cristal", "Naturaleza", "#7fd4ff", true],
	"arco": ["Arco de piedra", "Construcción", "#9a958a", true],
	"estatua": ["Estatua", "Construcción", "#c9c2b0", true],
	"fuente": ["Fuente", "Construcción", "#a7a39a", true],
	"tienda": ["Tienda de mercado", "Construcción", "#d24a3a", true],
	"mesa": ["Mesa", "Objetos", "#9a7046", true],
	"silla": ["Silla", "Objetos", "#9a7046", true],
	"hoguera": ["Hoguera", "Objetos", "#ff8a3a", false],
	"lapida": ["Lápida", "Objetos", "#8a8a85", true],
}


## El modelo como escena (para verlo en el editor), o null si no existe.
static func construir(id: String) -> Node3D:
	if not CATALOGO.has(id):
		return null
	var raiz := Node3D.new()
	raiz.name = id.capitalize().replace(" ", "")
	match id:
		"pino":
			_tronco(raiz, 0.18, 1.2)
			for i in 3:
				_cono(raiz, 1.1 - i * 0.25, 1.4 - i * 0.2, Vector3(0, 1.5 + i * 0.65, 0), ["#2f6b3a", "#367a42", "#3d874a"][i])
		"arbol":
			_tronco(raiz, 0.2, 1.7)
			_esfera(raiz, 1.25, Vector3(0, 2.5, 0), "#4e9a3e")
			_esfera(raiz, 0.85, Vector3(0.7, 2.1, 0.3), "#5aab48")
			_esfera(raiz, 0.75, Vector3(-0.6, 2.2, -0.4), "#458f37")
		"arbusto":
			_esfera(raiz, 0.6, Vector3(0, 0.45, 0), "#5aa848")
			_esfera(raiz, 0.45, Vector3(0.5, 0.35, 0.2), "#4e9a3e")
			_esfera(raiz, 0.4, Vector3(-0.45, 0.3, -0.15), "#63b552")
		"roca":
			_roca(raiz, Vector3(1.4, 0.8, 1.1), Vector3(0, 0.35, 0), "#8a8a85")
			_roca(raiz, Vector3(0.6, 0.45, 0.6), Vector3(0.9, 0.2, 0.4), "#7c7c77")
		"tronco":
			_parte(raiz, _cilindro(0.3, 0.3, 2.6, 10), "#7a5232", Vector3(0, 0.3, 0), Vector3(0, 0, 90))
			_parte(raiz, _cilindro(0.26, 0.26, 0.02, 10), "#c9a36b", Vector3(1.31, 0.3, 0), Vector3(0, 0, 90))
		"flores":
			var colores := ["#e06aa0", "#f2d14b", "#9b6be0", "#f08a4b", "#e8e8f0"]
			for i in 7:
				var angulo := i * TAU / 7.0
				var p := Vector3(cos(angulo), 0, sin(angulo)) * (0.25 + 0.2 * (i % 3))
				_parte(raiz, _cilindro(0.02, 0.02, 0.4, 5), "#3f8a3a", p + Vector3(0, 0.2, 0))
				_esfera(raiz, 0.09, p + Vector3(0, 0.42, 0), colores[i % colores.size()])
		"casa":
			_caja(raiz, Vector3(4, 2.6, 3.6), Vector3(0, 1.3, 0), "#e8d9b5")
			_caja(raiz, Vector3(4.2, 0.3, 3.8), Vector3(0, 0.15, 0), "#8a8578")
			var techo := PrismMesh.new()
			techo.size = Vector3(4.7, 1.7, 4.2)
			_parte(raiz, techo, "#a8452f", Vector3(0, 3.45, 0))
			_caja(raiz, Vector3(0.95, 1.7, 0.08), Vector3(0, 0.85, 1.81), "#6b4423")
			for x in [-1.25, 1.25]:
				_caja(raiz, Vector3(0.7, 0.6, 0.08), Vector3(x, 1.6, 1.81), "#9fd4ff", true)
				_caja(raiz, Vector3(0.85, 0.08, 0.12), Vector3(x, 1.25, 1.83), "#8a6a45")
			_caja(raiz, Vector3(0.5, 1.4, 0.5), Vector3(1.2, 3.9, -0.8), "#8a5a44")
		"torre":
			_parte(raiz, _cilindro(1.5, 1.65, 6.0, 12), "#a7a39a", Vector3(0, 3.0, 0))
			_parte(raiz, _cilindro(1.75, 1.75, 0.5, 12), "#938f86", Vector3(0, 6.25, 0))
			_cono(raiz, 1.9, 2.6, Vector3(0, 7.8, 0), "#4a5a8a")
			_caja(raiz, Vector3(0.9, 1.8, 0.2), Vector3(0, 0.9, 1.55), "#5a3b20")
			for y in [3.0, 4.8]:
				_caja(raiz, Vector3(0.4, 0.7, 0.2), Vector3(0, y, 1.6), "#2a2f3a")
		"pozo":
			_parte(raiz, _cilindro(1.0, 1.05, 0.9, 12), "#9a958a", Vector3(0, 0.45, 0))
			_parte(raiz, _cilindro(0.8, 0.8, 0.02, 12), "#2b5f9e", Vector3(0, 0.75, 0))
			for x in [-0.95, 0.95]:
				_caja(raiz, Vector3(0.15, 1.8, 0.15), Vector3(x, 1.4, 0), "#7a5232")
			var techo_pozo := PrismMesh.new()
			techo_pozo.size = Vector3(2.4, 0.7, 1.6)
			_parte(raiz, techo_pozo, "#a8452f", Vector3(0, 2.6, 0))
		"valla":
			for x in [-1.4, 0.0, 1.4]:
				_caja(raiz, Vector3(0.15, 1.1, 0.15), Vector3(x, 0.55, 0), "#8a6a45")
			for y in [0.45, 0.85]:
				_caja(raiz, Vector3(3.0, 0.12, 0.06), Vector3(0, y, 0.08), "#a0703c")
		"puente":
			for i in 9:
				_caja(raiz, Vector3(0.6, 0.15, 2.2), Vector3(-2.6 + i * 0.65, 0.3, 0), ["#8a6a45", "#7d5e3c"][i % 2])
			for z in [-1.05, 1.05]:
				for x in [-2.7, 0.0, 2.7]:
					_caja(raiz, Vector3(0.15, 1.0, 0.15), Vector3(x, 0.8, z), "#6b4f33")
				_caja(raiz, Vector3(5.6, 0.1, 0.1), Vector3(0, 1.25, z), "#7a5232")
		"barril":
			_parte(raiz, _cilindro(0.42, 0.42, 1.1, 12), "#8b5a2b", Vector3(0, 0.55, 0))
			for y in [0.2, 0.9]:
				_parte(raiz, _cilindro(0.445, 0.445, 0.08, 12), "#3d3d3d", Vector3(0, y, 0))
		"cofre":
			_caja(raiz, Vector3(1.0, 0.55, 0.65), Vector3(0, 0.275, 0), "#9b6b33")
			_caja(raiz, Vector3(1.04, 0.22, 0.69), Vector3(0, 0.66, 0), "#86592a")
			_caja(raiz, Vector3(1.06, 0.06, 0.71), Vector3(0, 0.55, 0), "#d4af37")
			_caja(raiz, Vector3(0.14, 0.18, 0.04), Vector3(0, 0.5, 0.35), "#d4af37")
		"farola":
			_parte(raiz, _cilindro(0.2, 0.25, 0.3, 8), "#2e2e33", Vector3(0, 0.15, 0))
			_parte(raiz, _cilindro(0.06, 0.06, 2.8, 8), "#2e2e33", Vector3(0, 1.6, 0))
			_esfera(raiz, 0.25, Vector3(0, 3.15, 0), "#ffd76a", true)
			_cono(raiz, 0.35, 0.3, Vector3(0, 3.5, 0), "#2e2e33")
		"cartel":
			_caja(raiz, Vector3(0.12, 1.5, 0.12), Vector3(0, 0.75, 0), "#7a5232")
			_caja(raiz, Vector3(1.3, 0.6, 0.08), Vector3(0, 1.35, 0.08), "#b08850")
		"banco":
			_caja(raiz, Vector3(1.8, 0.1, 0.5), Vector3(0, 0.45, 0), "#9a7046")
			_caja(raiz, Vector3(1.8, 0.4, 0.08), Vector3(0, 0.75, -0.22), "#9a7046")
			for x in [-0.75, 0.75]:
				_caja(raiz, Vector3(0.1, 0.45, 0.45), Vector3(x, 0.22, 0), "#3d3d3d")
		"palmera":
			for i in 6:
				var inclinado := Vector3(i * 0.06, i * 0.6 + 0.3, 0)
				_parte(raiz, _cilindro(0.16 - i * 0.012, 0.18 - i * 0.012, 0.62, 8), ["#8a6a45", "#7d5e3c"][i % 2], inclinado)
			for i in 6:
				var a := i * TAU / 6.0
				_caja(raiz, Vector3(1.8, 0.06, 0.45), Vector3(0.36 + cos(a) * 0.8, 3.75, sin(a) * 0.8), "#3f9a4a")
				raiz.get_child(raiz.get_child_count() - 1).rotation = Vector3(0, -a, -0.35)
			_esfera(raiz, 0.16, Vector3(0.36, 3.55, 0.15), "#6b4423")
		"cactus":
			_parte(raiz, _cilindro(0.28, 0.32, 2.2, 10), "#4f8f3a", Vector3(0, 1.1, 0))
			_esfera(raiz, 0.28, Vector3(0, 2.2, 0), "#4f8f3a")
			for lado in [-1, 1]:
				_parte(raiz, _cilindro(0.16, 0.16, 0.5, 8), "#4f8f3a", Vector3(lado * 0.42, 1.0, 0), Vector3(0, 0, 90))
				_parte(raiz, _cilindro(0.16, 0.16, 0.7, 8), "#4f8f3a", Vector3(lado * 0.62, 1.3, 0))
		"hongo":
			_parte(raiz, _cilindro(0.3, 0.38, 1.6, 10), "#e8dcc0", Vector3(0, 0.8, 0))
			var sombrero := SphereMesh.new()
			sombrero.radius = 1.1
			sombrero.height = 1.1
			sombrero.is_hemisphere = true
			_parte(raiz, sombrero, "#d24a3a", Vector3(0, 1.55, 0))
			for i in 5:
				var a := i * TAU / 5.0
				_esfera(raiz, 0.13, Vector3(cos(a) * 0.65, 1.95, sin(a) * 0.65), "#f2ead8")
		"cristal":
			for i in 4:
				var a := i * TAU / 4.0 + 0.4
				var alto := 1.6 - i * 0.25
				_parte(raiz, _cilindro(0.0, 0.25, alto, 6), "#7fd4ff", Vector3(cos(a) * 0.3, alto / 2.0, sin(a) * 0.3), Vector3(cos(a) * 12, 0, sin(a) * 12), true)
		"arco":
			for x in [-1.5, 1.5]:
				_caja(raiz, Vector3(0.7, 3.2, 0.8), Vector3(x, 1.6, 0), "#9a958a")
			_caja(raiz, Vector3(3.9, 0.7, 0.9), Vector3(0, 3.55, 0), "#8a8578")
			_caja(raiz, Vector3(1.0, 0.5, 0.95), Vector3(0, 4.1, 0), "#a7a39a")
		"estatua":
			_caja(raiz, Vector3(1.2, 1.0, 1.2), Vector3(0, 0.5, 0), "#8a8578")
			_parte(raiz, _cilindro(0.3, 0.38, 1.4, 10), "#c9c2b0", Vector3(0, 1.7, 0))
			_esfera(raiz, 0.28, Vector3(0, 2.65, 0), "#c9c2b0")
			_parte(raiz, _cilindro(0.08, 0.08, 1.2, 6), "#c9c2b0", Vector3(0.45, 2.2, 0), Vector3(0, 0, -25))
		"fuente":
			_parte(raiz, _cilindro(1.6, 1.7, 0.6, 16), "#a7a39a", Vector3(0, 0.3, 0))
			_parte(raiz, _cilindro(1.4, 1.4, 0.05, 16), "#3f8fd9", Vector3(0, 0.55, 0), Vector3.ZERO, true)
			_parte(raiz, _cilindro(0.2, 0.25, 1.4, 10), "#a7a39a", Vector3(0, 1.0, 0))
			_parte(raiz, _cilindro(0.7, 0.5, 0.25, 14), "#a7a39a", Vector3(0, 1.75, 0))
			_esfera(raiz, 0.25, Vector3(0, 2.05, 0), "#7fc4ff", true)
		"tienda":
			for x in [-1.2, 1.2]:
				for z in [-0.9, 0.9]:
					_caja(raiz, Vector3(0.12, 2.2, 0.12), Vector3(x, 1.1, z), "#7a5232")
			_caja(raiz, Vector3(2.4, 0.9, 1.0), Vector3(0, 0.45, 0.6), "#a0703c")
			var toldo := PrismMesh.new()
			toldo.size = Vector3(2.8, 0.7, 2.2)
			_parte(raiz, toldo, "#d24a3a", Vector3(0, 2.5, 0))
			for i in 3:
				_esfera(raiz, 0.16, Vector3(-0.6 + i * 0.6, 1.05, 0.6), ["#e0503a", "#f2d14b", "#5aab48"][i])
		"mesa":
			_caja(raiz, Vector3(1.6, 0.1, 0.9), Vector3(0, 0.8, 0), "#9a7046")
			for x in [-0.7, 0.7]:
				for z in [-0.35, 0.35]:
					_caja(raiz, Vector3(0.1, 0.8, 0.1), Vector3(x, 0.4, z), "#7a5232")
		"silla":
			_caja(raiz, Vector3(0.5, 0.08, 0.5), Vector3(0, 0.48, 0), "#9a7046")
			_caja(raiz, Vector3(0.5, 0.55, 0.07), Vector3(0, 0.78, -0.22), "#9a7046")
			for x in [-0.2, 0.2]:
				for z in [-0.2, 0.2]:
					_caja(raiz, Vector3(0.06, 0.48, 0.06), Vector3(x, 0.24, z), "#7a5232")
		"hoguera":
			for i in 5:
				var a := i * TAU / 5.0
				_parte(raiz, _cilindro(0.08, 0.08, 0.9, 6), "#6b4423", Vector3(cos(a) * 0.25, 0.25, sin(a) * 0.25), Vector3(cos(a) * 50, 0, sin(a) * 50))
			for i in 5:
				var a := i * TAU / 5.0
				_roca(raiz, Vector3(0.3, 0.2, 0.3), Vector3(cos(a) * 0.6, 0.08, sin(a) * 0.6), "#7c7c77")
			_cono(raiz, 0.3, 0.8, Vector3(0, 0.55, 0), "#ff8a3a")
			raiz.get_child(raiz.get_child_count() - 1).get("mesh").surface_set_material(0, _material("#ff8a3a", true))
			_cono(raiz, 0.18, 0.6, Vector3(0.08, 0.6, 0.05), "#ffd76a")
			raiz.get_child(raiz.get_child_count() - 1).get("mesh").surface_set_material(0, _material("#ffd76a", true))
		"lapida":
			_caja(raiz, Vector3(0.8, 1.0, 0.2), Vector3(0, 0.5, 0), "#8a8a85")
			_parte(raiz, _cilindro(0.4, 0.4, 0.2, 12), "#8a8a85", Vector3(0, 1.0, 0), Vector3(90, 0, 0))
			_caja(raiz, Vector3(1.0, 0.12, 0.5), Vector3(0, 0.06, 0.1), "#6b6b66")
	return raiz


## El modelo como archivo .glb (glTF binario), o [] si falla.
static func a_glb(id: String) -> PackedByteArray:
	var raiz := construir(id)
	if raiz == null:
		return PackedByteArray()
	var documento := GLTFDocument.new()
	var estado := GLTFState.new()
	var err := documento.append_from_scene(raiz, estado)
	var bytes := documento.generate_buffer(estado) if err == OK else PackedByteArray()
	raiz.free()
	return bytes


# --- Piezas ----------------------------------------------------------------------

static func _material(color: String, brilla := false) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(color)
	m.roughness = 0.85
	if brilla:
		m.emission_enabled = true
		m.emission = Color(color)
		m.emission_energy_multiplier = 1.5
	return m


## Una malla primitiva convertida a ArrayMesh (lo que guarda un .glb), con su color.
static func _parte(raiz: Node3D, primitiva: PrimitiveMesh, color: String, pos: Vector3, giro := Vector3.ZERO, brilla := false) -> void:
	var malla := ArrayMesh.new()
	malla.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, primitiva.get_mesh_arrays())
	malla.surface_set_material(0, _material(color, brilla))
	var instancia := MeshInstance3D.new()
	instancia.mesh = malla
	instancia.position = pos
	instancia.rotation_degrees = giro
	instancia.name = "Parte%d" % raiz.get_child_count()
	raiz.add_child(instancia)


static func _caja(raiz: Node3D, tam: Vector3, pos: Vector3, color: String, brilla := false) -> void:
	var c := BoxMesh.new()
	c.size = tam
	_parte(raiz, c, color, pos, Vector3.ZERO, brilla)


static func _cilindro(arriba: float, abajo: float, alto: float, lados: int) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = arriba
	c.bottom_radius = abajo
	c.height = alto
	c.radial_segments = lados
	c.rings = 1
	return c


static func _cono(raiz: Node3D, radio: float, alto: float, pos: Vector3, color: String) -> void:
	_parte(raiz, _cilindro(0.0, radio, alto, 9), color, pos)


static func _tronco(raiz: Node3D, radio: float, alto: float) -> void:
	_parte(raiz, _cilindro(radio * 0.8, radio, alto, 8), "#6b4423", Vector3(0, alto / 2.0, 0))


static func _esfera(raiz: Node3D, radio: float, pos: Vector3, color: String, brilla := false) -> void:
	var e := SphereMesh.new()
	e.radius = radio
	e.height = radio * 2.0
	e.radial_segments = 10
	e.rings = 6
	_parte(raiz, e, color, pos, Vector3.ZERO, brilla)


static func _roca(raiz: Node3D, tam: Vector3, pos: Vector3, color: String) -> void:
	var e := SphereMesh.new()
	e.radius = 0.5
	e.height = 1.0
	e.radial_segments = 6
	e.rings = 3
	var malla := ArrayMesh.new()
	malla.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, e.get_mesh_arrays())
	malla.surface_set_material(0, _material(color))
	var instancia := MeshInstance3D.new()
	instancia.mesh = malla
	instancia.position = pos
	instancia.scale = tam
	instancia.rotation_degrees.y = 25.0
	instancia.name = "Parte%d" % raiz.get_child_count()
	raiz.add_child(instancia)
