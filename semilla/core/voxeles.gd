extends RefCounted
## Mundos de cubos (especificacion/voxeles.md): la revisión del .seed, la generación con semilla y los
## cambios. Lo mismo que servidor/cardinal/src/voxeles.rs (casos compartidos en especificacion/casos_voxeles.json).
##
## No se guardan todos los cubos: el material de un cubo es el de su cambio (si alguien lo cambió) o el que
## da la generación, que se calcula al momento (con las alturas de las columnas guardadas al calcularlas).
## Uso: var v := Voxeles.desde(datos)   (null si el mundo no tiene «voxeles»)

const MAX_CAMBIOS := 200000
const MAX_MATERIALES := 64
const MASCARA := 0xFFFFFFFF

var tam := Vector3i.ZERO
var origen := Vector3i.ZERO
var materiales := {}       # número -> {nombre, color, duro}
var editable := true
var colocables: Array = []
var _colinas := false
var _semilla := 0
var _altura := 0
var _variacion := 0.0
var _escala := 24.0
var _capas: Array = []     # [material, grosor o -1]
var _alturas := {}         # Vector2i -> altura de la columna
var cambios := {}          # Vector3i -> material (los que cambiaron desde la generación)


static func _entero(v: Variant) -> Variant:
	if not (v is int or v is float):
		return null
	var x := float(v)
	if x != floorf(x) or absf(x) >= 1e9:
		return null
	return int(x)


static func _color_valido(v: Variant) -> bool:
	return v is String and v.length() == 7 and v.begins_with("#") and v.substr(1).is_valid_hex_number()


static func _texto(v: Variant) -> String:
	if (v is float or v is int) and float(v) == floorf(float(v)):
		return str(int(v))
	return str(v)


## "" si `voxeles` está bien (o no está); si no, el primer problema.
static func validar(d: Dictionary) -> String:
	if not d.has("voxeles"):
		return ""
	var v: Variant = d["voxeles"]
	if not v is Dictionary:
		return "'voxeles' debe ser un objeto { }"
	var t: Variant = v.get("tamano")
	var tam_bien: bool = t is Array and t.size() == 3
	if tam_bien:
		for k in 3:
			var n: Variant = _entero(t[k])
			var maximo := 128 if k == 1 else 512
			tam_bien = tam_bien and n != null and n >= 16 and n <= maximo and n % 16 == 0
	if not tam_bien:
		return "'voxeles.tamano' debe ser [x, y, z] con múltiplos de 16 (x y z de 16 a 512, y de 16 a 128)"
	if v.has("origen"):
		var o: Variant = v["origen"]
		var bien: bool = o is Array and o.size() == 3
		if bien:
			for x in o:
				bien = bien and _entero(x) != null
		if not bien:
			return "'voxeles.origen' debe ser [x, y, z] con números enteros"
	var mats: Variant = v.get("materiales", {})
	if not mats is Dictionary:
		return "'voxeles.materiales' debe ser un objeto { }"
	if mats.size() > MAX_MATERIALES:
		return "'voxeles.materiales' puede tener hasta %d" % MAX_MATERIALES
	var claves: Array = mats.keys()
	claves.sort()
	for k in claves:
		var m: Variant = mats[k]
		var ks := str(k)
		var bien: bool = ks.is_valid_int() and str(ks.to_int()) == ks and ks.to_int() >= 1 and ks.to_int() <= 255 \
			and m is Dictionary and m.get("nombre") is String and m["nombre"] != "" and m["nombre"].length() <= 30 \
			and _color_valido(m.get("color")) and (not m.has("duro") or m["duro"] is bool)
		if not bien:
			return "el material %s de 'voxeles' necesita un número de 1 a 255, 'nombre' (hasta 30 letras) y 'color' (\"#rrggbb\")" % ks
	var existe := func(n: Variant) -> bool:
		var e: Variant = _entero(n)
		return e != null and mats.has(str(e))
	if v.has("generar"):
		var g: Variant = v["generar"]
		if not g is Dictionary:
			return "'voxeles.generar' debe ser un objeto { }"
		if not str(g.get("forma", "")) in ["plano", "colinas"]:
			return "'voxeles.generar.forma' debe ser plano o colinas"
		var alto: int = _entero(t[1])
		for r in [["semilla", 0, 2147483647], ["altura", 0, alto], ["variacion", 0, 64], ["escala", 4, 256]]:
			if g.has(r[0]):
				var n: Variant = _entero(g[r[0]])
				if n == null or n < r[1] or n > r[2]:
					return "'voxeles.generar.%s' debe estar entre %d y %d" % r
		var capas: Variant = g.get("capas", [])
		if capas is Array:
			for i in capas.size():
				var mat: Variant = capas[i].get("material") if capas[i] is Dictionary else null
				if not existe.call(mat):
					return "la capa %d de 'voxeles' usa el material %s, que no está en 'materiales'" % [i + 1, _texto(mat)]
	var colocar: Variant = v.get("colocables", [])
	if colocar is Array:
		for m in colocar:
			if not existe.call(m):
				return "'voxeles.colocables' usa el material %s, que no está en 'materiales'" % _texto(m)
	return ""


# --- Generación ----------------------------------------------------------------------

## a × b con enteros de 32 bits sin signo (por partes: nunca pasa de 2⁴⁸).
static func _mul32(a: int, b: int) -> int:
	return (a * (b & 0xFFFF) + (((a * (b >> 16)) & 0xFFFF) << 16)) & MASCARA


## Mezcla de enteros de 32 bits (la misma en Rust).
static func azar(i: int, j: int, semilla: int) -> int:
	var h := (semilla ^ 0x9E3779B9) & MASCARA
	h = _mul32(h ^ (i & MASCARA), 0x85EBCA6B)
	h ^= h >> 13
	h = _mul32(h ^ (j & MASCARA), 0xC2B2AE35)
	h ^= h >> 16
	h = _mul32(h, 0x27D4EB2F)
	h ^= h >> 15
	return h


static func _valor(i: int, j: int, semilla: int) -> float:
	return float(azar(i, j, semilla)) / 4294967295.0 * 2.0 - 1.0


static func _suave(t: float) -> float:
	return t * t * (3.0 - 2.0 * t)


## Ruido de valores suave en (x, z), de -1 a 1.
static func ruido(x: float, z: float, semilla: int) -> float:
	var fi := floorf(x)
	var fj := floorf(z)
	var tx := _suave(x - fi)
	var tz := _suave(z - fj)
	var i := int(fi)
	var j := int(fj)
	var a := _valor(i, j, semilla) + (_valor(i + 1, j, semilla) - _valor(i, j, semilla)) * tx
	var b := _valor(i, j + 1, semilla) + (_valor(i + 1, j + 1, semilla) - _valor(i, j + 1, semilla)) * tx
	return a + (b - a) * tz


## Del .seed ya revisado; null si no tiene `voxeles`.
static func desde(d: Dictionary) -> RefCounted:
	if not d.get("voxeles") is Dictionary:
		return null
	var v: Dictionary = d["voxeles"]
	var r = load("res://core/voxeles.gd").new()
	r.tam = Vector3i(int(v["tamano"][0]), int(v["tamano"][1]), int(v["tamano"][2]))
	var g: Dictionary = v.get("generar", {}) if v.get("generar") is Dictionary else {}
	r._altura = int(g.get("altura", r.tam.y / 2)) if v.has("generar") else 0
	var o: Variant = v.get("origen")
	r.origen = Vector3i(int(o[0]), int(o[1]), int(o[2])) if o is Array else Vector3i(-r.tam.x / 2, -r._altura, -r.tam.z / 2)
	var claves: Array = (v.get("materiales", {}) as Dictionary).keys()
	claves.sort_custom(func(a: Variant, b: Variant) -> bool: return int(a) < int(b))
	for k in claves:
		var m: Dictionary = v["materiales"][k]
		r.materiales[int(k)] = {"nombre": str(m["nombre"]), "color": str(m["color"]), "duro": bool(m.get("duro", false))}
	for c in g.get("capas", []):
		r._capas.append([int(c.get("material", 1)), int(c["grosor"]) if c.has("grosor") else -1])
	if r._capas.is_empty() and not claves.is_empty():
		r._capas.append([int(claves[0]), -1])
	if v.get("colocables") is Array:
		for m in v["colocables"]:
			r.colocables.append(int(m))
	else:
		for k in r.materiales:
			if not r.materiales[k]["duro"]:
				r.colocables.append(k)
	r.editable = bool(v.get("editable", true))
	r._colinas = str(g.get("forma", "")) == "colinas"
	r._semilla = int(g.get("semilla", 0))
	r._variacion = float(int(g.get("variacion", 0)))
	r._escala = float(int(g.get("escala", 24)))
	return r


func dentro(x: int, y: int, z: int) -> bool:
	return x >= 0 and y >= 0 and z >= 0 and x < tam.x and y < tam.y and z < tam.z


## La altura del suelo generado en la columna (x, z): cuántos cubos llenos desde abajo.
func altura_columna(x: int, z: int) -> int:
	var k := Vector2i(x, z)
	if _alturas.has(k):
		return _alturas[k]
	var r := ruido(float(x) / _escala, float(z) / _escala, _semilla) if _colinas else 0.0
	var h := clampi(_altura + int(roundf(_variacion * r)), 0, tam.y)
	_alturas[k] = h
	return h


## El material que da la generación (0 = aire).
func generado(x: int, y: int, z: int) -> int:
	if not dentro(x, y, z):
		return 0
	var h := altura_columna(x, z)
	if y >= h:
		return 0
	var hondo := h - 1 - y
	var acumulado := 0
	for c in _capas:
		if c[1] < 0:
			return c[0]
		acumulado += c[1]
		if hondo < acumulado:
			return c[0]
	return 0


## El material de un cubo ahora (con los cambios).
func material(x: int, y: int, z: int) -> int:
	var k := Vector3i(x, y, z)
	if cambios.has(k):
		return cambios[k]
	return generado(x, y, z)


## Cambia un cubo (si lo deja como lo generó, se olvida el cambio).
func poner(x: int, y: int, z: int, m: int) -> void:
	if not dentro(x, y, z):
		return
	if generado(x, y, z) == m:
		cambios.erase(Vector3i(x, y, z))
	else:
		cambios[Vector3i(x, y, z)] = m


## El cubo que contiene el punto del mundo (x, y, z en números de 64 bits).
func celda(x: float, y: float, z: float) -> Vector3i:
	return Vector3i(int(floorf(x)) - origen.x, int(floorf(y)) - origen.y, int(floorf(z)) - origen.z)


## El centro de un cubo en el mundo.
func centro(x: int, y: int, z: int) -> Vector3:
	return Vector3(x + origen.x + 0.5, y + origen.y + 0.5, z + origen.z + 0.5)


## Cajas de choque (bloques de core/fisica.gd) de los cubos llenos alrededor de un cilindro con los pies en
## (px, py, pz), para el movimiento.
func cajas_cerca(px: float, py: float, pz: float, radio: float, alto: float) -> Array:
	var a := celda(px - radio - 1.0, py - 2.0, pz - radio - 1.0)
	var b := celda(px + radio + 1.0, py + alto + 1.0, pz + radio + 1.0)
	var cajas := []
	for y in range(maxi(a.y, 0), mini(b.y, tam.y - 1) + 1):
		for z in range(maxi(a.z, 0), mini(b.z, tam.z - 1) + 1):
			for x in range(maxi(a.x, 0), mini(b.x, tam.x - 1) + 1):
				if material(x, y, z) != 0:
					cajas.append({"cx": float(x + origen.x) + 0.5, "cy": float(y + origen.y) + 0.5, "cz": float(z + origen.z) + 0.5,
						"mx": 0.5, "my": 0.5, "mz": 0.5, "seno": 0.0, "coseno": 1.0})
	return cajas
