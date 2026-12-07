extends RefCounted
## Terreno de un mundo: una rejilla de alturas que se esculpe en el editor.
##
##   "terreno": {
##     "celdas": 64,            # cuadros por lado (de 2 a 128)
##     "paso": 1,               # metros por cuadro (de 0,25 a 8)
##     "centro": [0, 0, 0],     # centro del terreno (opcional)
##     "alturas": [ ... ],      # (celdas+1)² números, fila por fila (z, luego x); sin ella, plano
##     "color": "#5f8f52",      # color de lo bajo (opcional)
##     "color_alto": "#8a8578"  # color de lo alto (opcional)
##   }
## El servidor en Rust (servidor/cardinal/src/fisica.rs) calcula la misma altura
## (los mismos dos triángulos por cuadro) para que se camine igual.

const MAX_CELDAS := 128
const MIN_CELDAS := 2
const MIN_PASO := 0.25
const MAX_PASO := 8.0
const MIN_ALTURA := -100.0
const MAX_ALTURA := 200.0
const COLOR_BAJO := "#5f8f52"
const COLOR_ALTO := "#8a8578"


## "" si la sección está bien; si no, el problema.
static func validar(t: Variant) -> String:
	if not t is Dictionary:
		return "'terreno' debe ser un objeto { }"
	var celdas: Variant = t.get("celdas")
	if not (celdas is int or celdas is float) or int(celdas) != celdas or celdas < MIN_CELDAS or celdas > MAX_CELDAS:
		return "'terreno.celdas' debe ser un entero de %d a %d" % [MIN_CELDAS, MAX_CELDAS]
	var paso: Variant = t.get("paso", 1.0)
	if not (paso is int or paso is float) or not is_finite(paso) or paso < MIN_PASO or paso > MAX_PASO:
		return "'terreno.paso' debe estar entre %.2f y %d metros" % [MIN_PASO, MAX_PASO]
	if t.has("centro"):
		var c: Variant = t["centro"]
		if not c is Array or c.size() != 3 or c.any(func(x: Variant) -> bool: return not (x is int or x is float) or not is_finite(x) or absf(x) > 2000.0):
			return "'terreno.centro' debe ser [x, y, z]"
	if t.has("alturas"):
		var a: Variant = t["alturas"]
		var n := (int(celdas) + 1) * (int(celdas) + 1)
		if not a is Array or a.size() != n:
			return "'terreno.alturas' debe tener %d números ((celdas+1)²)" % n
		for h in a:
			if not (h is int or h is float) or not is_finite(h) or h < MIN_ALTURA or h > MAX_ALTURA:
				return "las alturas del terreno deben estar entre %d y %d" % [MIN_ALTURA, MAX_ALTURA]
	for clave in ["color", "color_alto"]:
		if t.has(clave) and (not t[clave] is String or not Color.html_is_valid(t[clave])):
			return "'terreno.%s' debe ser un color \"#rrggbb\"" % clave
	return ""


static func puntos_por_lado(t: Dictionary) -> int:
	return int(t["celdas"]) + 1


static func paso_de(t: Dictionary) -> float:
	return float(t.get("paso", 1.0))


static func centro_de(t: Dictionary) -> Vector3:
	var c: Array = t.get("centro", [0, 0, 0])
	return Vector3(float(c[0]), float(c[1]), float(c[2]))


## Las alturas (una por punto); si no hay, todo plano.
static func alturas_de(t: Dictionary) -> PackedFloat32Array:
	var n := puntos_por_lado(t)
	var a := PackedFloat32Array()
	a.resize(n * n)
	if t.get("alturas") is Array:
		for i in mini(a.size(), t["alturas"].size()):
			a[i] = float(t["alturas"][i])
	return a


## Esquina (x mínima, z mínima) del terreno en el mundo.
static func origen(t: Dictionary) -> Vector3:
	var lado := float(t["celdas"]) * paso_de(t)
	return centro_de(t) - Vector3(lado / 2.0, 0.0, lado / 2.0)


## Posición en el mundo del punto (i = columna en x, j = fila en z).
static func punto(t: Dictionary, alturas: PackedFloat32Array, i: int, j: int) -> Vector3:
	var o := origen(t)
	return Vector3(o.x + i * paso_de(t), o.y + alturas[j * puntos_por_lado(t) + i], o.z + j * paso_de(t))


## Altura del terreno en (x, z), o NAN si está fuera.
static func altura_en(t: Dictionary, alturas: PackedFloat32Array, x: float, z: float) -> float:
	var o := origen(t)
	var paso := paso_de(t)
	var celdas := int(t["celdas"])
	var fx := (x - o.x) / paso
	var fz := (z - o.z) / paso
	if fx < 0.0 or fz < 0.0 or fx > celdas or fz > celdas:
		return NAN
	var i := mini(int(fx), celdas - 1)
	var j := mini(int(fz), celdas - 1)
	var u := fx - i
	var v := fz - j
	var n := celdas + 1
	var h00 := alturas[j * n + i]
	var h10 := alturas[j * n + i + 1]
	var h01 := alturas[(j + 1) * n + i]
	var h11 := alturas[(j + 1) * n + i + 1]
	# Los mismos dos triángulos por cuadro que la malla y el choque de Godot
	# ((i,j),(i+1,j),(i,j+1)) y ((i+1,j),(i+1,j+1),(i,j+1)): la altura es exacta.
	if u + v <= 1.0:
		return o.y + h00 + (h10 - h00) * u + (h01 - h00) * v
	return o.y + h11 + (h01 - h11) * (1.0 - u) + (h10 - h11) * (1.0 - v)


## El terreno listo para la escena: malla con colores por altura y su choque.
static func construir(t: Dictionary) -> StaticBody3D:
	var n := puntos_por_lado(t)
	var alturas := alturas_de(t)
	var bajo := Color.from_string(str(t.get("color", COLOR_BAJO)), Color(COLOR_BAJO))
	var alto := Color.from_string(str(t.get("color_alto", COLOR_ALTO)), Color(COLOR_ALTO))
	var minimo := INF
	var maximo := -INF
	for h in alturas:
		minimo = minf(minimo, h)
		maximo = maxf(maximo, h)
	var rango := maxf(1.0, maximo - minimo)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for j in n - 1:
		for i in n - 1:
			var esquinas := [[i, j], [i + 1, j], [i, j + 1], [i + 1, j], [i + 1, j + 1], [i, j + 1]]
			for e in esquinas:
				var p := punto(t, alturas, e[0], e[1])
				st.set_color(bajo.lerp(alto, clampf((alturas[e[1] * n + e[0]] - minimo) / rango, 0.0, 1.0) if maximo > minimo + 0.5 else 0.0))
				st.set_uv(Vector2(e[0], e[1]) / float(n - 1))
				st.add_vertex(p)
	st.generate_normals()
	var malla := st.commit()
	var material: StandardMaterial3D = load("res://core/aspecto.gd").material(Color.WHITE, 0.35)
	material.vertex_color_use_as_albedo = true
	material.vertex_color_is_srgb = true  # los colores del .seed son como los de una imagen
	material.roughness = 0.95
	var instancia := MeshInstance3D.new()
	instancia.mesh = malla
	instancia.material_override = material
	instancia.name = "Malla"
	var cuerpo := StaticBody3D.new()
	cuerpo.name = "Terreno"
	cuerpo.set_meta("terreno", true)
	cuerpo.add_child(instancia)
	# El choque: un mapa de alturas con un punto por metro, escalado al paso del terreno.
	var forma := HeightMapShape3D.new()
	forma.map_width = n
	forma.map_depth = n
	var datos := PackedFloat32Array()
	datos.resize(n * n)
	var paso := paso_de(t)
	for k in alturas.size():
		datos[k] = alturas[k] / paso
	forma.map_data = datos
	var colision := CollisionShape3D.new()
	colision.shape = forma
	colision.scale = Vector3.ONE * paso
	colision.position = centro_de(t)
	cuerpo.add_child(colision)
	return cuerpo
