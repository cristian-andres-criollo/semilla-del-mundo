extends RefCounted
## Las caras de un trozo de 16 × 16 × 16 cubos de un mundo de cubos (especificacion/voxeles.md): solo las
## que dan al aire. Sirven para dibujarlo (cliente: cliente/voxeles_vista.gd) y para que choquen los cuerpos
## de Godot (servidor: cardinal/cardinal.gd). Coordenadas locales al trozo (el nodo va en su esquina).

const LADO := 16

## Las seis caras: [dirección, 4 esquinas (en orden), luz].
const CARAS := [
	[Vector3i(1, 0, 0), [Vector3(1, 0, 0), Vector3(1, 1, 0), Vector3(1, 1, 1), Vector3(1, 0, 1)], 0.8],
	[Vector3i(-1, 0, 0), [Vector3(0, 0, 1), Vector3(0, 1, 1), Vector3(0, 1, 0), Vector3(0, 0, 0)], 0.8],
	[Vector3i(0, 1, 0), [Vector3(0, 1, 0), Vector3(0, 1, 1), Vector3(1, 1, 1), Vector3(1, 1, 0)], 1.0],
	[Vector3i(0, -1, 0), [Vector3(0, 0, 1), Vector3(0, 0, 0), Vector3(1, 0, 0), Vector3(1, 0, 1)], 0.55],
	[Vector3i(0, 0, 1), [Vector3(1, 0, 1), Vector3(1, 1, 1), Vector3(0, 1, 1), Vector3(0, 0, 1)], 0.7],
	[Vector3i(0, 0, -1), [Vector3(0, 0, 0), Vector3(0, 1, 0), Vector3(1, 1, 0), Vector3(1, 0, 0)], 0.7],
]


## {vertices, colores, normales} en triángulos (vacío si el trozo no tiene caras).
static func caras(v: RefCounted, trozo: Vector3i) -> Dictionary:
	var base := trozo * LADO
	# Los cubos del trozo y uno más alrededor (para saber qué caras dan al aire).
	var n := LADO + 2
	var celdas := PackedByteArray()
	celdas.resize(n * n * n)
	var hay := false
	for y in n:
		for z in n:
			for x in n:
				var m: int = v.material(base.x + x - 1, base.y + y - 1, base.z + z - 1)
				celdas[(y * n + z) * n + x] = m
				if m != 0 and x > 0 and y > 0 and z > 0 and x <= LADO and y <= LADO and z <= LADO:
					hay = true
	var vertices := PackedVector3Array()
	var colores := PackedColorArray()
	var normales := PackedVector3Array()
	if not hay:
		return {"vertices": vertices, "colores": colores, "normales": normales}
	var color_de := {}
	for k in v.materiales:
		color_de[k] = Color.html(v.materiales[k]["color"])
	for y in range(1, LADO + 1):
		for z in range(1, LADO + 1):
			for x in range(1, LADO + 1):
				var m := celdas[(y * n + z) * n + x]
				if m == 0:
					continue
				var c: Color = color_de.get(m, Color.MAGENTA)
				for cara in CARAS:
					var d: Vector3i = cara[0]
					if celdas[((y + d.y) * n + z + d.z) * n + x + d.x] != 0:
						continue
					var p := Vector3(x - 1, y - 1, z - 1)
					var e: Array = cara[1]
					var col := Color(c.r * cara[2], c.g * cara[2], c.b * cara[2])
					for i in [0, 1, 2, 0, 2, 3]:
						vertices.append(p + e[i])
						colores.append(col)
						normales.append(Vector3(d))
	return {"vertices": vertices, "colores": colores, "normales": normales}


## El trozo que contiene un cubo.
static func trozo_de(pos: Vector3i) -> Vector3i:
	return Vector3i(floori(pos.x / float(LADO)), floori(pos.y / float(LADO)), floori(pos.z / float(LADO)))
