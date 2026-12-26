extends RefCounted
## Código avanzado en WebAssembly (especificacion/wasm.md): un intérprete propio, el mismo que
## servidor/cardinal/src/wasm.rs, con los mismos límites, los mismos pasos contados y los mismos
## errores (casos compartidos en especificacion/casos_wasm.json).
##
## Los valores viven en una pila (Array): i32 como int de -2³¹ a 2³¹-1, i64 como int, f32 como float
## ya redondeado a 32 bits y f64 como float. La revisión de tipos al cargar garantiza que cada
## instrucción recibe lo que espera.
##
## Uso:
##   var r := Wasm.cargar(bytes, anfitrion)       # {ok, modulo} o {ok: false, motivo}
##   var s: Dictionary = r["modulo"].llamar("f", [1, 2.5], anfitrion)  # {ok, valores} o {ok: false, motivo}
## El anfitrión es un Dictionary {"variables": {nombre: número}, "pedidos": []}: `leer` lee de
## «variables»; los pedidos (["mensaje", texto, a_todos], ["anunciar", texto, a_todos],
## ["cambiar", nombre, valor], ["sumar_puntos", n], ["dar_objeto", id, cantidad], ["registrar", texto])
## se agregan a «pedidos» y `cambiar` también cambia «variables».

const MAX_BYTES := 1024 * 1024
const MAX_PAGINAS := 32
const PAGINA := 65536
const MAX_FUNCIONES := 10000
const MAX_LOCALES := 1000
const MAX_TABLA := 10000
const MAX_PASOS := 100000
const MAX_PROFUNDIDAD := 200
const MAX_PILA := 10000
const MAX_TEXTO := 300

const I32 := 0
const I64 := 1
const F32 := 2
const F64 := 3
const NOMBRE_TIPO := ["i32", "i64", "f32", "f64"]

const CORTADO := "el módulo está cortado o mal escrito"
const PILA_LLENA := "se llenó la pila"
const FUERA := "acceso fuera de la memoria"
const MASCARA := 0xFFFFFFFF
const MIN64 := -9223372036854775807 - 1

## Las funciones del servidor que un módulo puede importar (módulo "semilla").
const IMPORTACIONES := [
	["mensaje", "ii:"], ["mensaje_todos", "ii:"], ["anunciar", "ii:"], ["anunciar_todos", "ii:"],
	["leer", "ii:F"], ["cambiar", "iiF:"], ["sumar_puntos", "F:"], ["dar_objeto", "iii:"], ["registrar", "ii:"],
]

var tipos: Array = []          # [[params], [results]]
var funciones: Array = []      # Dictionary por función
var tablas_br := PackedInt32Array()
var tabla: Array = []          # índice de función o -1
var con_tabla := false
var memoria := PackedByteArray()
var tiene_memoria := false
var max_paginas := 0
var globales: Array = []
var tipos_globales: Array = []  # [tipo, mutable]
var exportaciones := {}
var pasos := 0

static var _b8 := PackedByteArray([0, 0, 0, 0, 0, 0, 0, 0])


# --- Números ------------------------------------------------------------------------

static func w32(x: int) -> int:
	return ((x + 0x80000000) & MASCARA) - 0x80000000


static func r32(x: float) -> float:
	_b8.encode_float(0, x)
	return _b8.decode_float(0)


static func bits32(x: float) -> int:
	_b8.encode_float(0, x)
	return _b8.decode_s32(0)


static func de_bits32(x: int) -> float:
	_b8.encode_s32(0, w32(x))
	return _b8.decode_float(0)


static func bits64(x: float) -> int:
	_b8.encode_double(0, x)
	return _b8.decode_s64(0)


static func de_bits64(x: int) -> float:
	_b8.encode_s64(0, x)
	return _b8.decode_double(0)


static func _negativo(x: float) -> bool:
	return bits64(x) < 0


static func _menor_u(a: int, b: int) -> bool:
	return (a ^ MIN64) < (b ^ MIN64)


static func _shr_u(a: int, k: int) -> int:
	k &= 63
	if k == 0:
		return a
	return (a >> k) & ((1 << (64 - k)) - 1)


## División sin signo de 64 bits (b != 0).
static func _div_u64(a: int, b: int) -> int:
	if b < 0:
		return 0 if _menor_u(a, b) else 1
	if a >= 0:
		return a / b
	var q := (_shr_u(a, 1) / b) << 1
	var r := a - q * b
	if not _menor_u(r, b):
		q += 1
	return q


static func _clz(x: int, bits: int) -> int:
	var n := 0
	var i := bits - 1
	while i >= 0 and (x >> i) & 1 == 0:
		n += 1
		i -= 1
	return n


static func _ctz(x: int, bits: int) -> int:
	var n := 0
	while n < bits and (x >> n) & 1 == 0:
		n += 1
	return n


static func _popcnt(x: int, bits: int) -> int:
	var n := 0
	for i in bits:
		n += (x >> i) & 1
	return n


static func _trunc(x: float) -> float:
	if is_inf(x) or is_nan(x):
		return x
	return floorf(x) if x > 0.0 else ceilf(x)


static func _nearest(x: float) -> float:
	if is_inf(x) or is_nan(x):
		return x
	var r := roundf(x)
	if absf(x - _trunc(x)) == 0.5:
		r = 2.0 * roundf(x / 2.0)
	if r == 0.0:
		return _copysign(0.0, x)  # el literal -0.0 de GDScript es 0
	return r


static func _fmin(a: float, b: float) -> float:
	if is_nan(a) or is_nan(b):
		return NAN
	if a == b:
		return a if _negativo(a) else b
	return minf(a, b)


static func _fmax(a: float, b: float) -> float:
	if is_nan(a) or is_nan(b):
		return NAN
	if a == b:
		return b if _negativo(a) else a
	return maxf(a, b)


static func _copysign(a: float, b: float) -> float:
	return -absf(a) if _negativo(b) else absf(a)


## Número con decimales -> f32 desde un entero de 64 bits, redondeando una sola vez.
static func _entero_a_f32(m: int, sin_signo: bool) -> float:
	if not sin_signo or m >= 0:
		if m == MIN64:
			return -9223372036854775808.0
		var negativo := m < 0
		var v := absi(m)
		var escala := 1.0
		if v >= (1 << 53):
			var s := 0
			while (v >> s) >= (1 << 53):
				s += 1
			var pegajoso := 1 if v & ((1 << s) - 1) != 0 else 0
			v = (v >> s) | pegajoso
			escala = pow(2.0, s)
		var x := r32(float(v) * escala)
		return -x if negativo else x
	# sin signo y >= 2^63
	var w := _shr_u(m, 11) | (1 if m & 0x7FF != 0 else 0)
	return r32(float(w) * 2048.0)


static func _u64_a_f64(a: int) -> float:
	if a >= 0:
		return float(a)
	return float(_shr_u(a, 1) | (a & 1)) * 2.0


## trunc de WebAssembly con trampa: devuelve [error, valor truncado].
static func _truncar(x: float, minimo: float, maximo: float) -> Array:
	if is_nan(x):
		return ["conversión de un número que no es un número", 0.0]
	var t := _trunc(x)
	if t < minimo or t >= maximo:
		return ["el número no cabe en el entero", 0.0]
	return ["", t]


static func _a_u64(t: float) -> int:
	if t < 9223372036854775808.0:
		return int(t)
	return int(t - 9223372036854775808.0) + MIN64


static func _sat_i32(x: float, sin_signo: bool) -> int:
	if is_nan(x):
		return 0
	var t := _trunc(x)
	if sin_signo:
		return 0 if t < 0.0 else (-1 if t >= 4294967296.0 else w32(int(t)))
	return -2147483648 if t < -2147483648.0 else (2147483647 if t >= 2147483648.0 else int(t))


static func _sat_i64(x: float, sin_signo: bool) -> int:
	if is_nan(x):
		return 0
	var t := _trunc(x)
	if sin_signo:
		return 0 if t < 0.0 else (-1 if t >= 18446744073709551616.0 else _a_u64(t))
	return MIN64 if t < -9223372036854775808.0 else (9223372036854775807 if t >= 9223372036854775808.0 else int(t))


# --- Lectura del binario -------------------------------------------------------------

class Lector:
	var b: PackedByteArray
	var i := 0
	var error := ""

	func _init(bytes: PackedByteArray, desde := 0) -> void:
		b = bytes
		i = desde

	func byte() -> int:
		if i >= b.size():
			error = CORTADO
			return 0
		i += 1
		return b[i - 1]

	func u32() -> int:
		var r := 0
		for k in 5:
			var x := byte()
			r |= (x & 0x7f) << (7 * k)
			if x & 0x80 == 0:
				if r > MASCARA:
					error = CORTADO
				return r
		error = CORTADO
		return 0

	func con_signo(bits: int) -> int:
		var r := 0
		var desplazamiento := 0
		for _k in (bits + 6) / 7:
			var x := byte()
			r |= (x & 0x7f) << desplazamiento
			desplazamiento += 7
			if x & 0x80 == 0:
				if desplazamiento < 64 and x & 0x40 != 0:
					r |= -1 << desplazamiento
				if bits < 64 and (r < -(1 << (bits - 1)) or r > (1 << (bits - 1)) - 1):
					error = CORTADO
				return r
		error = CORTADO
		return 0

	func fijo(n: int) -> PackedByteArray:
		if n < 0 or i + n > b.size():
			error = CORTADO
			return PackedByteArray()
		i += n
		return b.slice(i - n, i)

	func nombre() -> String:
		return fijo(u32()).get_string_from_utf8()

	func tipo() -> int:
		var x := byte()
		match x:
			0x7f: return I32
			0x7e: return I64
			0x7d: return F32
			0x7c: return F64
		if error == "":
			error = "usa algo de WebAssembly que no se acepta (tipo 0x%02x)" % x
		return -1


static func _firma(t: String) -> Array:
	var partes := t.split(":")
	var p := []
	var r := []
	for c in partes[0]:
		p.append(_letra(c))
	for c in partes[1]:
		r.append(_letra(c))
	return [p, r]


static func _letra(c: String) -> int:
	match c:
		"i": return I32
		"I": return I64
		"f": return F32
	return F64


## Firma de las instrucciones numéricas, de conversión y de memoria (0xfc NN = 0x100 + NN).
static func _firma_op(op: int) -> String:
	if op == 0x45: return "i:i"
	if op >= 0x46 and op <= 0x4f: return "ii:i"
	if op == 0x50: return "I:i"
	if op >= 0x51 and op <= 0x5a: return "II:i"
	if op >= 0x5b and op <= 0x60: return "ff:i"
	if op >= 0x61 and op <= 0x66: return "FF:i"
	if op >= 0x67 and op <= 0x69: return "i:i"
	if op >= 0x6a and op <= 0x78: return "ii:i"
	if op >= 0x79 and op <= 0x7b: return "I:I"
	if op >= 0x7c and op <= 0x8a: return "II:I"
	if op >= 0x8b and op <= 0x91: return "f:f"
	if op >= 0x92 and op <= 0x98: return "ff:f"
	if op >= 0x99 and op <= 0x9f: return "F:F"
	if op >= 0xa0 and op <= 0xa6: return "FF:F"
	match op:
		0xa7: return "I:i"
		0xa8, 0xa9: return "f:i"
		0xaa, 0xab: return "F:i"
		0xac, 0xad: return "i:I"
		0xae, 0xaf: return "f:I"
		0xb0, 0xb1: return "F:I"
		0xb2, 0xb3: return "i:f"
		0xb4, 0xb5: return "I:f"
		0xb6: return "F:f"
		0xb7, 0xb8: return "i:F"
		0xb9, 0xba: return "I:F"
		0xbb: return "f:F"
		0xbc: return "f:i"
		0xbd: return "F:I"
		0xbe: return "i:f"
		0xbf: return "I:F"
		0xc0, 0xc1: return "i:i"
		0xc2, 0xc3, 0xc4: return "I:I"
		0x100, 0x101: return "f:i"
		0x102, 0x103: return "F:i"
		0x104, 0x105: return "f:I"
		0x106, 0x107: return "F:I"
		0x28, 0x2c, 0x2d, 0x2e, 0x2f: return "i:i"
		0x29, 0x30, 0x31, 0x32, 0x33, 0x34, 0x35: return "i:I"
		0x2a: return "i:f"
		0x2b: return "i:F"
		0x36, 0x3a, 0x3b: return "ii:"
		0x37, 0x3c, 0x3d, 0x3e: return "iI:"
		0x38: return "if:"
		0x39: return "iF:"
	return ""


static func _alineacion(op: int) -> int:
	match op:
		0x2c, 0x2d, 0x30, 0x31, 0x3a, 0x3c: return 0
		0x2e, 0x2f, 0x32, 0x33, 0x3b, 0x3d: return 1
		0x28, 0x2a, 0x34, 0x35, 0x36, 0x38, 0x3e: return 2
	return 3


static func _constante(l: Lector, tipo: int) -> Variant:
	var op := l.byte()
	var v: Variant = null
	if op == 0x41 and tipo == I32:
		v = l.con_signo(32)
	elif op == 0x42 and tipo == I64:
		v = l.con_signo(64)
	elif op == 0x43 and tipo == F32:
		v = l.fijo(4).decode_float(0) if l.i + 4 <= l.b.size() else 0.0
	elif op == 0x44 and tipo == F64:
		v = l.fijo(8).decode_double(0) if l.i + 8 <= l.b.size() else 0.0
	if v == null or l.byte() != 0x0b:
		if l.error == "":
			l.error = "usa algo de WebAssembly que no se acepta (expresión constante)"
		return 0
	return v


# --- Revisión de tipos (el algoritmo de la especificación de WebAssembly) -------------

class Revisor:
	var m
	var vals: Array = []        # tipo o -1 (desconocido)
	var marcos: Array = []      # {op, ins, outs, altura, inalcanzable, pos}
	var max := 0
	var n := 0
	var error := ""

	func mal(que: String) -> void:
		if error == "":
			error = "la función %d no es válida: %s" % [n, que]

	func push(t: int) -> void:
		vals.append(t)
		max = maxi(max, vals.size())

	func pop() -> int:
		var marco: Dictionary = marcos[-1]
		if vals.size() == marco["altura"]:
			if marco["inalcanzable"]:
				return -1
			mal("la pila no tiene los tipos esperados")
			return -1
		return vals.pop_back()

	func pop_t(t: int) -> void:
		var x := pop()
		if x != -1 and x != t:
			mal("la pila no tiene los tipos esperados")

	func pop_ts(ts: Array) -> void:
		for k in range(ts.size() - 1, -1, -1):
			pop_t(ts[k])

	func push_ts(ts: Array) -> void:
		for t in ts:
			push(t)

	func push_marco(op: int, ins: Array, outs: Array, pos: int) -> void:
		var altura := vals.size()
		push_ts(ins)
		marcos.append({"op": op, "ins": ins, "outs": outs, "altura": altura, "inalcanzable": false, "pos": pos})

	func pop_marco() -> Dictionary:
		pop_ts(marcos[-1]["outs"])
		if vals.size() != marcos[-1]["altura"]:
			mal("sobran valores al cerrar un bloque")
		return marcos.pop_back()

	func tipos_etiqueta(k: int) -> Array:
		if k >= marcos.size():
			mal("un salto a un bloque que no existe")
			return []
		var marco: Dictionary = marcos[marcos.size() - 1 - k]
		return marco["ins"] if marco["op"] == 0x03 else marco["outs"]

	func inalcanzable() -> void:
		vals.resize(marcos[-1]["altura"])
		marcos[-1]["inalcanzable"] = true

	func firma(s: String) -> void:
		var f: Array = m._firma(s)
		pop_ts(f[0])
		push_ts(f[1])


## Revisa un cuerpo y lo pasa a instrucciones. Devuelve la función preparada o un texto con el error.
func _revisar_cuerpo(nf: int, l: Lector, fin: int, locales: Array) -> Variant:
	var t: Array = tipos[funciones[nf]["tipo"]]
	var r := Revisor.new()
	r.m = self
	r.n = nf
	r.marcos.append({"op": 0x02, "ins": [], "outs": t[1], "altura": 0, "inalcanzable": false, "pos": 0})
	var ops := PackedInt32Array()
	var aa := PackedInt32Array()
	var bb := PackedInt32Array()
	var cc: Array = []
	var tablas := PackedInt32Array()
	while not r.marcos.is_empty():
		if l.error != "":
			return l.error
		if r.error != "":
			return r.error
		if l.i >= fin:
			return CORTADO
		var op := l.byte()
		if op == 0xfc:
			op = 0x100 + mini(l.u32(), 0xff)
		var pos := ops.size()
		var a := 0
		var b := 0
		var c: Variant = 0
		match op:
			0x00:
				r.inalcanzable()
			0x01:
				pass
			0x02, 0x03, 0x04:
				var bt := _tipo_bloque(l, r)
				if op == 0x04:
					r.pop_t(I32)
				r.pop_ts(bt[0])
				c = (bt[0].size() << 16) | bt[1].size()
				r.push_marco(op, bt[0], bt[1], pos)
			0x05:
				var marco := r.pop_marco()
				if marco["op"] != 0x04:
					r.mal("un 'else' sin 'if'")
				else:
					bb[marco["pos"]] = pos
					r.push_marco(0x05, marco["ins"], marco["outs"], marco["pos"])
			0x0b:
				var marco := r.pop_marco()
				if marco["op"] == 0x04 and marco["ins"] != marco["outs"]:
					r.mal("un 'if' sin 'else' que cambia los tipos")
				if not r.marcos.is_empty():
					aa[marco["pos"]] = pos
					if marco["op"] == 0x05:
						aa[bb[marco["pos"]]] = pos
				r.push_ts(marco["outs"])
			0x0c:
				a = l.u32()
				r.pop_ts(r.tipos_etiqueta(a))
				r.inalcanzable()
			0x0d:
				a = l.u32()
				r.pop_t(I32)
				var ts := r.tipos_etiqueta(a)
				r.pop_ts(ts)
				r.push_ts(ts)
			0x0e:
				var cuantos := l.u32()
				if cuantos > 10000:
					r.mal("pasa del límite de destinos de 'br_table'")
					return r.error
				a = tablas.size()
				b = cuantos
				var destinos := []
				for _k in cuantos + 1:
					destinos.append(l.u32())
				r.pop_t(I32)
				var defecto := r.tipos_etiqueta(destinos[-1])
				for d in destinos:
					var ts := r.tipos_etiqueta(d)
					if ts.size() != defecto.size():
						r.mal("los destinos de 'br_table' no tienen los mismos tipos")
					var copia := r.vals.duplicate()
					r.pop_ts(ts)
					r.vals = copia
				r.pop_ts(defecto)
				for d in destinos:
					tablas.append(d)
				r.inalcanzable()
			0x0f:
				r.pop_ts(t[1])
				r.inalcanzable()
			0x10:
				a = l.u32()
				if a >= funciones.size():
					r.mal("llama a una función que no existe")
				else:
					var tg: Array = tipos[funciones[a]["tipo"]]
					r.pop_ts(tg[0])
					r.push_ts(tg[1])
			0x11:
				a = l.u32()
				if l.byte() != 0 or not con_tabla:
					r.mal("'call_indirect' sin tabla")
				elif a >= tipos.size():
					r.mal("'call_indirect' con un tipo que no existe")
				else:
					r.pop_t(I32)
					r.pop_ts(tipos[a][0])
					r.push_ts(tipos[a][1])
			0x1a:
				r.pop()
			0x1b:
				r.pop_t(I32)
				var x := r.pop()
				var y := r.pop()
				if x != -1 and y != -1 and x != y:
					r.mal("'select' con dos tipos distintos")
				r.push(x if x != -1 else y)
			0x1c:
				if l.u32() != 1:
					r.mal("'select' con más de un tipo")
				var ts := l.tipo()
				r.pop_t(I32)
				r.pop_t(ts)
				r.pop_t(ts)
				r.push(ts)
				op = 0x1b
			0x20, 0x21, 0x22:
				a = l.u32()
				if a >= locales.size():
					r.mal("una variable local que no existe")
				else:
					var tl: int = locales[a]
					if op == 0x20:
						r.push(tl)
					elif op == 0x21:
						r.pop_t(tl)
					else:
						r.pop_t(tl)
						r.push(tl)
			0x23, 0x24:
				a = l.u32()
				if a >= tipos_globales.size():
					r.mal("una variable global que no existe")
				elif op == 0x23:
					r.push(tipos_globales[a][0])
				elif not tipos_globales[a][1]:
					r.mal("cambia una variable global que no se puede cambiar")
				else:
					r.pop_t(tipos_globales[a][0])
			0x3f, 0x40:
				if l.byte() != 0 or not tiene_memoria:
					r.mal("usa la memoria y el módulo no tiene")
				if op == 0x40:
					r.pop_t(I32)
				r.push(I32)
			0x41:
				c = l.con_signo(32)
				r.push(I32)
			0x42:
				c = l.con_signo(64)
				r.push(I64)
			0x43:
				var f4 := l.fijo(4)
				c = f4.decode_float(0) if f4.size() == 4 else 0.0
				r.push(F32)
			0x44:
				var f8 := l.fijo(8)
				c = f8.decode_double(0) if f8.size() == 8 else 0.0
				r.push(F64)
			0x10a, 0x10b:
				for _k in (2 if op == 0x10a else 1):
					if l.byte() != 0:
						r.mal("usa la memoria y el módulo no tiene")
				if not tiene_memoria:
					r.mal("usa la memoria y el módulo no tiene")
				r.firma("iii:")
			_:
				if op >= 0x28 and op <= 0x3e:
					var alin := l.u32()
					a = l.u32()
					if not tiene_memoria:
						r.mal("usa la memoria y el módulo no tiene")
					elif alin > _alineacion(op):
						r.mal("una alineación mayor que la natural")
					else:
						r.firma(_firma_op(op))
				else:
					var s := _firma_op(op)
					if s == "":
						if l.error != "":
							return l.error
						var x := ("fc %02x" % (op - 0x100)) if op >= 0x100 else ("%02x" % op)
						return "la función %d usa una instrucción que no se acepta (0x%s)" % [nf, x]
					r.firma(s)
		ops.append(op)
		aa.append(a)
		bb.append(b)
		cc.append(c)
	if l.error != "":
		return l.error
	if r.error != "":
		return r.error
	if l.i != fin:
		return CORTADO
	return {"op": ops, "a": aa, "b": bb, "c": cc, "tablas": tablas, "altura": r.max}


func _tipo_bloque(l: Lector, r: Revisor) -> Array:
	if l.i >= l.b.size():
		l.error = CORTADO
		return [[], []]
	var x: int = l.b[l.i]
	if x == 0x40:
		l.i += 1
		return [[], []]
	if x in [0x7f, 0x7e, 0x7d, 0x7c]:
		return [[], [l.tipo()]]
	var t := l.con_signo(33)
	if t < 0 or t >= tipos.size():
		r.mal("un bloque con un tipo que no existe")
		return [[], []]
	return [tipos[t][0], tipos[t][1]]


# --- Cargar ------------------------------------------------------------------------

## Lee, revisa y prepara un módulo; corre su función `start`. {ok, modulo} o {ok: false, motivo}.
static func cargar(bytes: PackedByteArray, anfitrion: Dictionary) -> Dictionary:
	var m = load("res://core/wasm.gd").new()
	var motivo: String = m._cargar(bytes, anfitrion)
	if motivo != "":
		return {"ok": false, "motivo": motivo}
	return {"ok": true, "modulo": m}


func _cargar(bytes: PackedByteArray, anfitrion: Dictionary) -> String:
	if bytes.size() > MAX_BYTES:
		return "pasa del límite de tamaño (1 MB)"
	if bytes.size() < 8 or bytes.slice(0, 4) != PackedByteArray([0, 0x61, 0x73, 0x6d]) \
			or bytes.slice(4, 8) != PackedByteArray([1, 0, 0, 0]):
		return "no es un módulo WebAssembly (versión 1)"
	var l := Lector.new(bytes, 8)
	var vistas := {}
	var definidas := []
	var cuerpos := []
	var elementos := []
	var datos := []
	var inicio := -1
	var paginas := 0
	while l.i < bytes.size():
		var id := l.byte()
		var largo := l.u32()
		if l.error != "":
			return l.error
		var fin := l.i + largo
		if fin > bytes.size() or id > 12:
			return CORTADO
		if id != 0:
			if vistas.has(id):
				return CORTADO
			vistas[id] = true
		match id:
			1:
				for _k in l.u32():
					if l.byte() != 0x60:
						return CORTADO
					var p := []
					var s := []
					for _j in l.u32():
						p.append(l.tipo())
					for _j in l.u32():
						s.append(l.tipo())
					if l.error != "":
						return l.error
					tipos.append([p, s])
			2:
				for _k in l.u32():
					var modulo := l.nombre()
					var nombre := l.nombre()
					var ajena := "importa '%s.%s', que no es una función del servidor" % [modulo, nombre]
					if l.byte() != 0:
						return ajena if l.error == "" else l.error
					var t := l.u32()
					var i := -1
					for k in IMPORTACIONES.size():
						if IMPORTACIONES[k][0] == nombre and modulo == "semilla":
							i = k
					if l.error != "":
						return l.error
					if i < 0:
						return ajena
					if t >= tipos.size() or tipos[t] != _firma(IMPORTACIONES[i][1]):
						return "importa 'semilla.%s' con otra firma" % nombre
					funciones.append({"tipo": t, "importada": i})
			3:
				for _k in l.u32():
					var t := l.u32()
					if t >= tipos.size():
						return CORTADO
					definidas.append(t)
			4:
				var n := l.u32()
				if n > 1:
					return "usa algo de WebAssembly que no se acepta (más de una tabla)"
				if n == 1:
					if l.byte() != 0x70:
						return "usa algo de WebAssembly que no se acepta (tabla de referencias)"
					var lim: Variant = _limites(l)
					if lim is String:
						return lim
					if lim[0] > MAX_TABLA:
						return "pasa del límite de la tabla (10 000 elementos)"
					tabla.resize(lim[0])
					tabla.fill(-1)
					con_tabla = true
			5:
				var n := l.u32()
				if n > 1:
					return "usa algo de WebAssembly que no se acepta (más de una memoria)"
				if n == 1:
					var lim: Variant = _limites(l)
					if lim is String:
						return lim
					if lim[0] > MAX_PAGINAS:
						return "pide más memoria que la permitida (32 páginas, 2 MB)"
					paginas = lim[0]
					max_paginas = mini(MAX_PAGINAS, lim[1]) if lim[1] >= 0 else MAX_PAGINAS
					tiene_memoria = true
			6:
				for _k in l.u32():
					var t := l.tipo()
					if l.error != "":
						return l.error
					var mutable := l.byte()
					if mutable > 1:
						return CORTADO
					var v: Variant = _constante(l, t)
					if l.error != "":
						return l.error
					tipos_globales.append([t, mutable == 1])
					globales.append(v)
			7:
				for _k in l.u32():
					var nombre := l.nombre()
					var tipo := l.byte()
					var i := l.u32()
					if tipo == 0:
						exportaciones[nombre] = i
			8:
				inicio = l.u32()
			9:
				for _k in l.u32():
					if l.u32() != 0:
						return "usa algo de WebAssembly que no se acepta (elementos pasivos o de otra tabla)"
					var desde: int = _constante(l, I32)
					if l.error != "":
						return l.error
					var fs := []
					for _j in l.u32():
						fs.append(l.u32())
					elementos.append([desde & MASCARA, fs])
			10:
				var n := l.u32()
				if n != definidas.size():
					return CORTADO
				for _k in n:
					var largo_c := l.u32()
					var desde := l.i
					var hasta := desde + largo_c
					if hasta > fin:
						return CORTADO
					cuerpos.append([desde, hasta])
					l.i = hasta
			11:
				for _k in l.u32():
					var marca := l.u32()
					if marca == 1 or marca > 2 or (marca == 2 and l.u32() != 0):
						return "usa algo de WebAssembly que no se acepta (datos pasivos o de otra memoria)"
					var desde: int = _constante(l, I32)
					if l.error != "":
						return l.error
					var bytes_d := l.fijo(l.u32())
					datos.append([desde & MASCARA, bytes_d])
			_:
				l.i = fin
		if l.error != "":
			return l.error
		if l.i != fin:
			return CORTADO
	if definidas.size() != cuerpos.size():
		return CORTADO
	if funciones.size() + definidas.size() > MAX_FUNCIONES:
		return "pasa del límite de funciones (10 000)"
	var importadas := funciones.size()
	for t in definidas:
		funciones.append({"tipo": t, "importada": -1})
	var nombres := exportaciones.keys()
	nombres.sort()
	for nombre in nombres:
		if exportaciones[nombre] >= funciones.size():
			return "exporta '%s', una función que no existe" % nombre
	for k in cuerpos.size():
		var nf := importadas + k
		var lc := Lector.new(bytes, cuerpos[k][0])
		var locales: Array = tipos[funciones[nf]["tipo"]][0].duplicate()
		for _j in lc.u32():
			var cuantos := lc.u32()
			var t := lc.tipo()
			if lc.error != "":
				return lc.error
			if locales.size() + cuantos > MAX_LOCALES:
				return "la función %d pasa del límite de variables locales (1000)" % nf
			for _q in cuantos:
				locales.append(t)
		var r: Variant = _revisar_cuerpo(nf, lc, cuerpos[k][1], locales)
		if r is String:
			return r
		var base := tablas_br.size()
		for q in r["op"].size():
			if r["op"][q] == 0x0e:
				r["a"][q] += base
		tablas_br.append_array(r["tablas"])
		var f: Dictionary = funciones[nf]
		f["op"] = r["op"]
		f["a"] = r["a"]
		f["b"] = r["b"]
		f["c"] = r["c"]
		f["altura"] = r["altura"]
		f["locales"] = locales
	# Instanciar: memoria, datos, tabla, start.
	memoria.resize(paginas * PAGINA)
	memoria.fill(0)
	for d in datos:
		if d[0] + d[1].size() > memoria.size():
			return "un segmento de datos no cabe en la memoria"
		for q in d[1].size():
			memoria[d[0] + q] = d[1][q]
	for e in elementos:
		if not con_tabla or e[0] + e[1].size() > tabla.size():
			return "un segmento de elementos no cabe en la tabla"
		for q in e[1].size():
			if e[1][q] >= funciones.size():
				return "un segmento de elementos con una función que no existe"
			tabla[e[0] + q] = e[1][q]
	if inicio >= 0:
		if inicio >= funciones.size():
			return "la función 'start' no existe"
		var t: Array = tipos[funciones[inicio]["tipo"]]
		if not t[0].is_empty() or not t[1].is_empty():
			return "la función 'start' no puede tener parámetros ni resultados"
		var r := _ejecutar(inicio, [], anfitrion)
		if not r["ok"]:
			return "al empezar: " + r["motivo"]
	return ""


static func _limites(l: Lector) -> Variant:
	match l.byte():
		0:
			return [l.u32(), -1]
		1:
			return [l.u32(), l.u32()]
	return "usa algo de WebAssembly que no se acepta (memoria compartida o de 64 bits)"


# --- Llamar --------------------------------------------------------------------------

## [params, results] de la función exportada, o [] si no existe.
func firma_de(nombre: String) -> Array:
	if not exportaciones.has(nombre):
		return []
	return tipos[funciones[exportaciones[nombre]]["tipo"]]


## Llama a una función exportada con valores de sus tipos. {ok, valores} o {ok: false, motivo}.
func llamar(nombre: String, args: Array, anfitrion: Dictionary) -> Dictionary:
	if not exportaciones.has(nombre):
		return {"ok": false, "motivo": "no exporta la función '%s'" % nombre}
	var f: Array = firma_de(nombre)
	if f[0].size() != args.size():
		return {"ok": false, "motivo": "la función '%s' recibe %d valores y se le dieron %d" % [nombre, f[0].size(), args.size()]}
	return _ejecutar(exportaciones[nombre], args, anfitrion)


## Llama con números (las fórmulas de Código Semilla): a enteros truncando (sin pasar de su rango;
## NaN = 0) y a f32 redondeando.
func llamar_con_numeros(nombre: String, numeros: Array, anfitrion: Dictionary) -> Dictionary:
	if not exportaciones.has(nombre):
		return {"ok": false, "motivo": "no exporta la función '%s'" % nombre}
	var f: Array = firma_de(nombre)
	if f[0].size() != numeros.size():
		return {"ok": false, "motivo": "la función '%s' recibe %d valores y se le dieron %d" % [nombre, f[0].size(), numeros.size()]}
	var args := []
	for k in numeros.size():
		var x := float(numeros[k])
		match f[0][k]:
			I32: args.append(_sat_i32(x, false))
			I64: args.append(_sat_i64(x, false))
			F32: args.append(r32(x))
			_: args.append(x)
	return llamar(nombre, args, anfitrion)


func _texto(ptr: int, largo: int) -> Variant:
	var p := ptr & MASCARA
	var n := largo & MASCARA
	if n > MAX_TEXTO or p + n > memoria.size():
		return null
	return memoria.slice(p, p + n).get_string_from_utf8()


## Una función del servidor: [error, resultado o null].
func _servidor(i: int, a: Array, anfitrion: Dictionary) -> Array:
	var nombre: String = IMPORTACIONES[i][0]
	var texto: Variant = _texto(a[0], a[1]) if nombre != "sumar_puntos" else ""
	if texto == null:
		return ["texto fuera de la memoria", null]
	var pedidos: Array = anfitrion.get("pedidos", [])
	match nombre:
		"mensaje", "mensaje_todos":
			pedidos.append(["mensaje", texto, nombre == "mensaje_todos"])
		"anunciar", "anunciar_todos":
			pedidos.append(["anunciar", texto, nombre == "anunciar_todos"])
		"leer":
			return ["", float(anfitrion.get("variables", {}).get(texto, 0.0))]
		"cambiar":
			pedidos.append(["cambiar", texto, a[2]])
			if anfitrion.get("variables") is Dictionary:
				anfitrion["variables"][texto] = a[2]
		"sumar_puntos":
			pedidos.append(["sumar_puntos", a[0]])
		"dar_objeto":
			pedidos.append(["dar_objeto", texto, clampi(w32(a[2]), 1, 99)])
		_:
			pedidos.append(["registrar", texto])
	return ["", null]


func _ejecutar(inicio: int, args: Array, anfitrion: Dictionary) -> Dictionary:
	pasos = 0
	var fun: Dictionary = funciones[inicio]
	if fun["importada"] >= 0:
		var s := _servidor(fun["importada"], args, anfitrion)
		if s[0] != "":
			return {"ok": false, "motivo": s[0]}
		return {"ok": true, "valores": [] if s[1] == null else [s[1]]}
	var pila: Array = args.duplicate()
	var lab := PackedInt64Array()     # etiquetas de 4 en 4: continuación, aridad, altura, es_loop
	var marcos: Array = []            # [f, pc, base, etq]
	var n := 0
	# Entrar en la primera función.
	var t: Array = tipos[fun["tipo"]]
	var base := 0
	var etq := 0
	var extra: int = fun["locales"].size() - t[0].size()
	if extra + pila.size() + fun["altura"] > MAX_PILA:
		return {"ok": false, "motivo": PILA_LLENA}
	for _k in extra:
		pila.append(_cero(fun["locales"][t[0].size() + _k]))
	lab.append_array([0, t[1].size(), 0, 0])
	var ops: PackedInt32Array = fun["op"]
	var aa: PackedInt32Array = fun["a"]
	var bb: PackedInt32Array = fun["b"]
	var cc: Array = fun["c"]
	var pc := 0
	while true:
		n += 1
		if n > MAX_PASOS:
			pasos = n
			return {"ok": false, "motivo": "demasiados pasos"}
		var op := ops[pc]
		var ia := aa[pc]
		pc += 1
		var br := -1
		if op == 0x20:
			pila.append(pila[base + ia])
			continue
		elif op >= 0x45:
			if op >= 0x10a:
				var e := _memoria_bloque(op, pila)
				if e != "":
					pasos = n
					return {"ok": false, "motivo": e}
				continue
			var e := _num(op, pila)
			if e != "":
				pasos = n
				return {"ok": false, "motivo": e}
			continue
		elif op >= 0x41:
			pila.append(cc[pc - 1])
			continue
		elif op >= 0x28 and op <= 0x3e:
			var e := _mem(op, ia, pila)
			if e != "":
				pasos = n
				return {"ok": false, "motivo": e}
			continue
		elif op == 0x21:
			pila[base + ia] = pila.pop_back()
			continue
		elif op == 0x22:
			pila[base + ia] = pila[-1]
			continue
		elif op == 0x23:
			pila.append(globales[ia])
			continue
		elif op == 0x24:
			globales[ia] = pila.pop_back()
			continue
		match op:
			0x00:
				pasos = n
				return {"ok": false, "motivo": "se llegó a 'unreachable'"}
			0x01:
				pass
			0x02, 0x03:
				var c: int = cc[pc - 1]
				var np := c >> 16
				var altura := pila.size() - np
				if op == 0x02:
					lab.append_array([ia + 1, c & 0xffff, altura, 0])
				else:
					lab.append_array([pc, np, altura, 1])
			0x04:
				var cond: int = pila.pop_back()
				var c: int = cc[pc - 1]
				var altura := pila.size() - (c >> 16)
				var ib := bb[pc - 1]
				if cond != 0 or ib != 0:
					lab.append_array([ia + 1, c & 0xffff, altura, 0])
					if cond == 0:
						pc = ib + 1
				else:
					pc = ia + 1
			0x05:
				lab.resize(lab.size() - 4)
				pc = ia + 1
			0x0b:
				if lab.size() / 4 - 1 == etq:
					br = 0
				else:
					lab.resize(lab.size() - 4)
			0x0c:
				br = ia
			0x0d:
				if pila.pop_back() != 0:
					br = ia
			0x0e:
				var i: int = pila.pop_back() & MASCARA
				var k := mini(i, bb[pc - 1])
				br = tablas_br[ia + k]
			0x0f:
				br = lab.size() / 4 - 1 - etq
			0x10, 0x11:
				var g := ia
				if op == 0x11:
					var i: int = pila.pop_back() & MASCARA
					if i >= tabla.size() or tabla[i] < 0:
						pasos = n
						return {"ok": false, "motivo": "llamada a un elemento de la tabla que no existe"}
					g = tabla[i]
					if tipos[funciones[g]["tipo"]] != tipos[ia]:
						pasos = n
						return {"ok": false, "motivo": "llamada indirecta con otra firma"}
				var fg: Dictionary = funciones[g]
				var tg: Array = tipos[fg["tipo"]]
				if fg["importada"] >= 0:
					var np: int = tg[0].size()
					var a := pila.slice(pila.size() - np)
					pila.resize(pila.size() - np)
					var s := _servidor(fg["importada"], a, anfitrion)
					if s[0] != "":
						pasos = n
						return {"ok": false, "motivo": s[0]}
					if s[1] != null:
						pila.append(s[1])
				else:
					var ex: int = fg["locales"].size() - tg[0].size()
					if marcos.size() + 1 >= MAX_PROFUNDIDAD or pila.size() + ex + fg["altura"] > MAX_PILA:
						pasos = n
						return {"ok": false, "motivo": PILA_LLENA}
					marcos.append([ops, aa, bb, cc, pc, base, etq])
					base = pila.size() - tg[0].size()
					for k in ex:
						pila.append(_cero(fg["locales"][tg[0].size() + k]))
					etq = lab.size() / 4
					lab.append_array([0, tg[1].size(), base, 0])
					ops = fg["op"]
					aa = fg["a"]
					bb = fg["b"]
					cc = fg["c"]
					pc = 0
			0x1a:
				pila.pop_back()
			0x1b:
				var cond: int = pila.pop_back()
				var y: Variant = pila.pop_back()
				var x: Variant = pila.pop_back()
				pila.append(x if cond != 0 else y)
			0x3f:
				pila.append(memoria.size() / PAGINA)
			0x40:
				var delta: int = pila.pop_back() & MASCARA
				var actual := memoria.size() / PAGINA
				if actual + delta > max_paginas:
					pila.append(-1)
				else:
					memoria.resize((actual + delta) * PAGINA)
					pila.append(actual)
		if br < 0:
			continue
		# Saltar a la etiqueta `br` (contando desde la última); la de la función es volver.
		var idx := lab.size() / 4 - 1 - br
		var aridad: int = lab[idx * 4 + 1]
		if idx == etq:
			var resultados := pila.slice(pila.size() - aridad)
			pila.resize(base)
			pila.append_array(resultados)
			lab.resize(etq * 4)
			if marcos.is_empty():
				pasos = n
				return {"ok": true, "valores": pila}
			var m: Array = marcos.pop_back()
			ops = m[0]
			aa = m[1]
			bb = m[2]
			cc = m[3]
			pc = m[4]
			base = m[5]
			etq = m[6]
		else:
			var altura: int = lab[idx * 4 + 2]
			if aridad == 0:
				pila.resize(altura)
			else:
				var resultados := pila.slice(pila.size() - aridad)
				pila.resize(altura)
				pila.append_array(resultados)
			pc = lab[idx * 4]
			lab.resize((idx + 1) * 4 if lab[idx * 4 + 3] == 1 else idx * 4)
	return {"ok": false, "motivo": "instrucción desconocida"}


static func _cero(t: int) -> Variant:
	return 0.0 if t >= F32 else 0


func _mem(op: int, desplazamiento: int, pila: Array) -> String:
	var bytes := 1 << _alineacion(op)
	if op <= 0x35:
		var d: int = (pila.pop_back() & MASCARA) + (desplazamiento & MASCARA)
		if d + bytes > memoria.size():
			return FUERA
		match op:
			0x28: pila.append(memoria.decode_s32(d))
			0x29: pila.append(memoria.decode_s64(d))
			0x2a: pila.append(memoria.decode_float(d))
			0x2b: pila.append(memoria.decode_double(d))
			0x2c: pila.append(memoria.decode_s8(d))
			0x2d: pila.append(memoria.decode_u8(d))
			0x2e: pila.append(memoria.decode_s16(d))
			0x2f: pila.append(memoria.decode_u16(d))
			0x30: pila.append(memoria.decode_s8(d))
			0x31: pila.append(memoria.decode_u8(d))
			0x32: pila.append(memoria.decode_s16(d))
			0x33: pila.append(memoria.decode_u16(d))
			0x34: pila.append(memoria.decode_s32(d))
			0x35: pila.append(memoria.decode_u32(d))
		return ""
	var v: Variant = pila.pop_back()
	var d: int = (pila.pop_back() & MASCARA) + (desplazamiento & MASCARA)
	if d + bytes > memoria.size():
		return FUERA
	match op:
		0x36, 0x3e: memoria.encode_u32(d, v & MASCARA)
		0x37: memoria.encode_s64(d, v)
		0x38: memoria.encode_float(d, v)
		0x39: memoria.encode_double(d, v)
		0x3a, 0x3c: memoria.encode_u8(d, v & 0xff)
		0x3b, 0x3d: memoria.encode_u16(d, v & 0xffff)
	return ""


func _memoria_bloque(op: int, pila: Array) -> String:
	var n: int = pila.pop_back() & MASCARA
	if op == 0x10a:
		var s: int = pila.pop_back() & MASCARA
		var d: int = pila.pop_back() & MASCARA
		if s + n > memoria.size() or d + n > memoria.size():
			return FUERA
		if n > 0:
			var trozo := memoria.slice(s, s + n)
			for k in n:
				memoria[d + k] = trozo[k]
		return ""
	if op == 0x10b:
		var v: int = pila.pop_back() & 0xff
		var d: int = pila.pop_back() & MASCARA
		if d + n > memoria.size():
			return FUERA
		for k in n:
			memoria[d + k] = v
		return ""
	return "instrucción desconocida"


## Las instrucciones numéricas: toman sus operandos de la pila y dejan el resultado. "" o la trampa.
static func _num(op: int, pila: Array) -> String:
	if op <= 0x4f:  # comparaciones i32
		if op == 0x45:
			pila.append(1 if pila.pop_back() == 0 else 0)
			return ""
		var b: int = pila.pop_back()
		var a: int = pila.pop_back()
		var r := false
		match op:
			0x46: r = a == b
			0x47: r = a != b
			0x48: r = a < b
			0x49: r = (a & MASCARA) < (b & MASCARA)
			0x4a: r = a > b
			0x4b: r = (a & MASCARA) > (b & MASCARA)
			0x4c: r = a <= b
			0x4d: r = (a & MASCARA) <= (b & MASCARA)
			0x4e: r = a >= b
			0x4f: r = (a & MASCARA) >= (b & MASCARA)
		pila.append(1 if r else 0)
		return ""
	if op <= 0x5a:  # comparaciones i64
		if op == 0x50:
			pila.append(1 if pila.pop_back() == 0 else 0)
			return ""
		var b: int = pila.pop_back()
		var a: int = pila.pop_back()
		var r := false
		match op:
			0x51: r = a == b
			0x52: r = a != b
			0x53: r = a < b
			0x54: r = _menor_u(a, b)
			0x55: r = a > b
			0x56: r = _menor_u(b, a)
			0x57: r = a <= b
			0x58: r = not _menor_u(b, a)
			0x59: r = a >= b
			0x5a: r = not _menor_u(a, b)
		pila.append(1 if r else 0)
		return ""
	if op <= 0x66:  # comparaciones de números con decimales
		var b: float = pila.pop_back()
		var a: float = pila.pop_back()
		var k := (op - 0x5b) % 6
		var r := false
		match k:
			0: r = a == b
			1: r = a != b
			2: r = a < b
			3: r = a > b
			4: r = a <= b
			5: r = a >= b
		pila.append(1 if r else 0)
		return ""
	if op <= 0x78:  # aritmética i32
		if op <= 0x69:
			var x: int = pila.pop_back() & MASCARA
			match op:
				0x67: pila.append(_clz(x, 32))
				0x68: pila.append(_ctz(x, 32))
				_: pila.append(_popcnt(x, 32))
			return ""
		var b: int = pila.pop_back()
		var a: int = pila.pop_back()
		match op:
			0x6a: pila.append(w32(a + b))
			0x6b: pila.append(w32(a - b))
			0x6c: pila.append(w32(a * b))
			0x6d:
				if b == 0:
					return "división por cero"
				if a == -2147483648 and b == -1:
					return "desbordamiento al dividir"
				pila.append(a / b)
			0x6e:
				if b == 0:
					return "división por cero"
				pila.append(w32((a & MASCARA) / (b & MASCARA)))
			0x6f:
				if b == 0:
					return "división por cero"
				pila.append(a % b)
			0x70:
				if b == 0:
					return "división por cero"
				pila.append(w32((a & MASCARA) % (b & MASCARA)))
			0x71: pila.append(a & b)
			0x72: pila.append(a | b)
			0x73: pila.append(a ^ b)
			0x74: pila.append(w32(a << (b & 31)))
			0x75: pila.append(a >> (b & 31))
			0x76: pila.append(w32((a & MASCARA) >> (b & 31)))
			0x77, 0x78:
				var u := a & MASCARA
				var k := b & 31
				if op == 0x78:
					k = (32 - k) & 31
				pila.append(w32((u << k) | (u >> (32 - k))) if k != 0 else a)
		return ""
	if op <= 0x8a:  # aritmética i64
		if op <= 0x7b:
			var x: int = pila.pop_back()
			match op:
				0x79: pila.append(_clz(x, 64))
				0x7a: pila.append(_ctz(x, 64))
				_: pila.append(_popcnt(x, 64))
			return ""
		var b: int = pila.pop_back()
		var a: int = pila.pop_back()
		match op:
			0x7c: pila.append(a + b)
			0x7d: pila.append(a - b)
			0x7e: pila.append(a * b)
			0x7f:
				if b == 0:
					return "división por cero"
				if a == MIN64 and b == -1:
					return "desbordamiento al dividir"
				pila.append(a / b)
			0x80:
				if b == 0:
					return "división por cero"
				pila.append(_div_u64(a, b))
			0x81:
				if b == 0:
					return "división por cero"
				pila.append(0 if b == -1 else a % b)
			0x82:
				if b == 0:
					return "división por cero"
				pila.append(a - _div_u64(a, b) * b)
			0x83: pila.append(a & b)
			0x84: pila.append(a | b)
			0x85: pila.append(a ^ b)
			0x86: pila.append(a << (b & 63))
			0x87: pila.append(a >> (b & 63))
			0x88: pila.append(_shr_u(a, b))
			0x89, 0x8a:
				var k := b & 63
				if op == 0x8a:
					k = (64 - k) & 63
				pila.append((a << k) | _shr_u(a, 64 - k) if k != 0 else a)
		return ""
	if op <= 0xa6:  # números con decimales (f32 0x8b-0x98, f64 0x99-0xa6)
		var es32 := op <= 0x98
		var k := op - (0x8b if es32 else 0x99)
		var r := 0.0
		if k <= 6:
			var x: float = pila.pop_back()
			match k:
				0: r = absf(x)
				1: r = -x
				2: r = ceilf(x)
				3: r = floorf(x)
				4: r = _trunc(x)
				5: r = _nearest(x)
				6: r = sqrt(x)
		else:
			var y: float = pila.pop_back()
			var x: float = pila.pop_back()
			match k:
				7: r = x + y
				8: r = x - y
				9: r = x * y
				10: r = x / y if y != 0.0 else _division_cero(x, y)
				11: r = _fmin(x, y)
				12: r = _fmax(x, y)
				13: r = _copysign(x, y)
		pila.append(r32(r) if es32 else r)
		return ""
	if op >= 0x100:
		var x: float = pila.pop_back()
		match op:
			0x100: pila.append(_sat_i32(x, false))
			0x101: pila.append(_sat_i32(x, true))
			0x102: pila.append(_sat_i32(x, false))
			0x103: pila.append(_sat_i32(x, true))
			0x104: pila.append(_sat_i64(x, false))
			0x105: pila.append(_sat_i64(x, true))
			0x106: pila.append(_sat_i64(x, false))
			0x107: pila.append(_sat_i64(x, true))
		return ""
	# conversiones (0xa7-0xc4)
	var v: Variant = pila.pop_back()
	match op:
		0xa7: pila.append(w32(v))
		0xa8, 0xaa:
			var t := _truncar(v, -2147483648.0, 2147483648.0)
			if t[0] != "":
				return t[0]
			pila.append(int(t[1]))
		0xa9, 0xab:
			var t := _truncar(v, -0.5, 4294967296.0)
			if t[0] != "":
				return t[0]
			pila.append(w32(int(t[1])))
		0xac: pila.append(v)
		0xad: pila.append(v & MASCARA)
		0xae, 0xb0:
			var t := _truncar(v, -9223372036854775808.0, 9223372036854775808.0)
			if t[0] != "":
				return t[0]
			pila.append(int(t[1]))
		0xaf, 0xb1:
			var t := _truncar(v, -0.5, 18446744073709551616.0)
			if t[0] != "":
				return t[0]
			pila.append(_a_u64(t[1]))
		0xb2: pila.append(r32(float(v)))
		0xb3: pila.append(r32(float(v & MASCARA)))
		0xb4: pila.append(_entero_a_f32(v, false))
		0xb5: pila.append(_entero_a_f32(v, true))
		0xb6: pila.append(r32(v))
		0xb7: pila.append(float(v))
		0xb8: pila.append(float(v & MASCARA))
		0xb9: pila.append(float(v))
		0xba: pila.append(_u64_a_f64(v))
		0xbb: pila.append(v)
		0xbc: pila.append(bits32(v))
		0xbd: pila.append(bits64(v))
		0xbe: pila.append(de_bits32(v))
		0xbf: pila.append(de_bits64(v))
		0xc0: pila.append(((v & 0xff) ^ 0x80) - 0x80)
		0xc1: pila.append(((v & 0xffff) ^ 0x8000) - 0x8000)
		0xc2: pila.append(((v & 0xff) ^ 0x80) - 0x80)
		0xc3: pila.append(((v & 0xffff) ^ 0x8000) - 0x8000)
		0xc4: pila.append(w32(v))
		_: return "instrucción desconocida"
	return ""


## x / 0 con números con decimales (GDScript avisa al dividir entre 0.0): ±inf o NaN.
static func _division_cero(x: float, y: float) -> float:
	if is_nan(x) or x == 0.0:
		return NAN
	return INF if _negativo(x) == _negativo(y) else -INF


# --- Para las pruebas ------------------------------------------------------------------

## Un valor como texto: "i32:-5", "i64:7", "f32:0x3fc00000", "f64:0x3ff8000000000000" o "f64:nan".
static func mostrar(tipo: int, v: Variant) -> String:
	match tipo:
		I32: return "i32:%d" % v
		I64: return "i64:%d" % v
		F32:
			if is_nan(v):
				return "f32:nan"
			return "f32:0x%08x" % (bits32(v) & MASCARA)
	if is_nan(v):
		return "f64:nan"
	var b := bits64(v)
	return "f64:0x%08x%08x" % [(b >> 32) & MASCARA, b & MASCARA]


## Lo contrario de `mostrar` (los argumentos de las pruebas, siempre con sus bits).
static func leer_valor(s: String) -> Variant:
	var partes := s.split(":")
	var v := partes[1]
	match partes[0]:
		"i32": return w32(v.to_int())
		"i64": return v.to_int()
		"f32": return de_bits32(v.substr(2).hex_to_int())
	var h := v.substr(2)
	return de_bits64((h.substr(0, 8).hex_to_int() << 32) | h.substr(8, 8).hex_to_int())
