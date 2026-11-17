extends RefCounted
## Fórmulas que escriben los creadores de mundos (Fase F), por ejemplo:
##   "max(1, atacante.fuerza * 1.5 - objetivo.defensa + aleatorio(-1, 2))"
##
## Es una calculadora y nada más: NO usa la clase Expression de Godot (que
## puede llamar a funciones del motor), así una fórmula no puede leer
## archivos, abrir conexiones ni colgar el servidor. Se compila una vez al
## cargar el mundo (los errores se avisan con claridad) y luego se evalúa
## muchas veces, rápido.
##
## Se puede usar:
##   números         3   2.5
##   variables       nivel   atacante.fuerza   objetivo.defensa   (las que dé quien evalúa;
##                   una variable que no existe vale 0)
##   operaciones     +  -  *  /  %  ^ (potencia)  y paréntesis
##   comparaciones   <  >  <=  >=  ==  !=    (valen 1 si se cumple, 0 si no)
##   lógica          y   o   no
##   funciones       min(a, b, ...)  max(a, b, ...)  abs(x)  redondear(x)  piso(x)  techo(x)
##                   raiz(x)  limitar(x, mínimo, máximo)  si(condición, entonces, si_no)
##                   aleatorio(a, b) (entero entre a y b)  azar() (decimal entre 0 y 1)

const MAX_LARGO := 400
const MAX_NODOS := 300
const MAX_PROFUNDIDAD := 40
const LIMITE := 1.0e9

## nombre -> [mínimo de argumentos, máximo (-1 = sin límite)]
const FUNCIONES := {
	"min": [1, -1], "max": [1, -1], "abs": [1, 1], "redondear": [1, 1], "piso": [1, 1],
	"techo": [1, 1], "raiz": [1, 1], "limitar": [3, 3], "si": [3, 3], "aleatorio": [2, 2], "azar": [0, 0],
}

var _fichas: Array = []   # [tipo, valor]: "num", "id", "op", "("...
var _pos := 0
var _nodos := 0
var _error := ""


## Compila una fórmula. Devuelve {ok: true, arbol, variables: [nombres usados]}
## o {ok: false, motivo}.
static func compilar(texto: Variant) -> Dictionary:
	if texto is int or texto is float:
		return {"ok": true, "arbol": ["n", float(texto)], "variables": []}
	if not texto is String:
		return {"ok": false, "motivo": "una fórmula debe ser un texto o un número"}
	if texto.length() > MAX_LARGO:
		return {"ok": false, "motivo": "la fórmula es muy larga (máximo %d caracteres)" % MAX_LARGO}
	var c := new()
	c._fichas = c._separar(texto)
	if c._error == "" and c._fichas.is_empty():
		c._error = "la fórmula está vacía"
	var arbol: Variant = null
	if c._error == "":
		arbol = c._expresion(0)
	if c._error == "" and c._pos < c._fichas.size():
		var ficha: Array = c._fichas[c._pos]
		c._error = "sobra '%s'" % str(ficha[2] if ficha.size() > 2 else ficha[1])
	if c._error != "":
		return {"ok": false, "motivo": "fórmula «%s»: %s" % [texto, c._error]}
	var variables := []
	_variables_de(arbol, variables)
	return {"ok": true, "arbol": arbol, "variables": variables}


## Evalúa un árbol compilado con estas variables ({"nivel": 3, "atacante.fuerza": 12, ...}).
static func evaluar(arbol: Array, variables: Dictionary) -> float:
	var v := _eval(arbol, variables)
	if is_nan(v):
		return 0.0
	return clampf(v, -LIMITE, LIMITE)


# --- Separar en fichas ---------------------------------------------------------

func _separar(texto: String) -> Array:
	var fichas := []
	var i := 0
	while i < texto.length():
		var c := texto[i]
		if c == " " or c == "\t" or c == "\n":
			i += 1
		elif c.is_valid_int() or (c == "." and i + 1 < texto.length() and texto[i + 1].is_valid_int()):
			var j := i
			while j < texto.length() and (texto[j].is_valid_int() or texto[j] == "."):
				j += 1
			var numero := texto.substr(i, j - i)
			if not numero.is_valid_float():
				_error = "número mal escrito: %s" % numero
				return []
			fichas.append(["num", numero.to_float(), numero])
			i = j
		elif _es_letra(c):
			var j := i
			while j < texto.length() and (_es_letra(texto[j]) or texto[j].is_valid_int() or texto[j] == "."):
				j += 1
			var palabra := texto.substr(i, j - i)
			if palabra in ["y", "o", "no"]:
				fichas.append(["op", palabra])
			else:
				fichas.append(["id", palabra])
			i = j
		else:
			var dos := texto.substr(i, 2)
			if dos in ["<=", ">=", "==", "!="]:
				fichas.append(["op", dos])
				i += 2
			elif c in ["+", "-", "*", "/", "%", "^", "<", ">", "(", ")", ","]:
				fichas.append(["op", c])
				i += 1
			else:
				_error = "no se entiende el símbolo '%s'" % c
				return []
	return fichas


static func _es_letra(c: String) -> bool:
	return c == "_" or (c.to_lower() != c.to_upper()) or c in ["á", "é", "í", "ó", "ú", "ñ", "Á", "É", "Í", "Ó", "Ú", "Ñ", "ü"]


# --- Analizar (de menor a mayor prioridad) --------------------------------------

func _expresion(profundidad: int) -> Variant:
	return _binaria(["o"], _y, profundidad)


func _y(profundidad: int) -> Variant:
	return _binaria(["y"], _no, profundidad)


func _no(profundidad: int) -> Variant:
	if _ver("no"):
		_pos += 1
		var a: Variant = _no(profundidad + 1)
		return _nodo(["no", a])
	return _comparacion(profundidad)


func _comparacion(profundidad: int) -> Variant:
	var a: Variant = _suma(profundidad)
	for op in ["<", ">", "<=", ">=", "==", "!="]:
		if _ver(op):
			_pos += 1
			var b: Variant = _suma(profundidad)
			return _nodo(["op", op, a, b])
	return a


func _suma(profundidad: int) -> Variant:
	return _binaria(["+", "-"], _producto, profundidad)


func _producto(profundidad: int) -> Variant:
	return _binaria(["*", "/", "%"], _signo, profundidad)


func _signo(profundidad: int) -> Variant:
	if profundidad > MAX_PROFUNDIDAD:
		_error = "la fórmula tiene demasiados niveles de paréntesis"
		return null
	if _ver("-"):
		_pos += 1
		return _nodo(["neg", _signo(profundidad + 1)])
	if _ver("+"):
		_pos += 1
		return _signo(profundidad + 1)
	return _potencia(profundidad)


func _potencia(profundidad: int) -> Variant:
	var base: Variant = _primario(profundidad)
	if _ver("^"):
		_pos += 1
		var exponente: Variant = _signo(profundidad + 1)  # 2^3^2 = 2^(3^2)
		return _nodo(["op", "^", base, exponente])
	return base


func _primario(profundidad: int) -> Variant:
	if _error != "":
		return null
	if _pos >= _fichas.size():
		_error = "la fórmula termina antes de tiempo"
		return null
	var ficha: Array = _fichas[_pos]
	_pos += 1
	match ficha[0]:
		"num":
			return _nodo(["n", ficha[1]])
		"id":
			var nombre: String = ficha[1]
			if _ver("("):
				return _llamada(nombre, profundidad)
			if nombre.begins_with(".") or nombre.ends_with(".") or nombre.contains(".."):
				_error = "nombre mal escrito: %s" % nombre
				return null
			return _nodo(["v", nombre])
		"op":
			if ficha[1] == "(":
				var dentro: Variant = _expresion(profundidad + 1)
				if not _ver(")"):
					if _error == "":
						_error = "falta cerrar un paréntesis"
					return null
				_pos += 1
				return dentro
	_error = "no se esperaba '%s'" % str(ficha[1])
	return null


func _llamada(nombre: String, profundidad: int) -> Variant:
	if not FUNCIONES.has(nombre):
		_error = "no existe la función '%s' (hay: %s)" % [nombre, ", ".join(FUNCIONES.keys())]
		return null
	_pos += 1  # "("
	var argumentos := []
	if not _ver(")"):
		while true:
			argumentos.append(_expresion(profundidad + 1))
			if _error != "":
				return null
			if _ver(","):
				_pos += 1
				continue
			break
	if not _ver(")"):
		if _error == "":
			_error = "falta cerrar el paréntesis de %s(...)" % nombre
		return null
	_pos += 1
	var limites: Array = FUNCIONES[nombre]
	if argumentos.size() < limites[0] or (limites[1] >= 0 and argumentos.size() > limites[1]):
		_error = "%s(...) no lleva %d valores" % [nombre, argumentos.size()]
		return null
	return _nodo(["f", nombre, argumentos])


func _binaria(ops: Array, siguiente: Callable, profundidad: int) -> Variant:
	var a: Variant = siguiente.call(profundidad)
	while _error == "" and _pos < _fichas.size() and _fichas[_pos][0] == "op" and _fichas[_pos][1] in ops:
		var op: String = _fichas[_pos][1]
		_pos += 1
		var b: Variant = siguiente.call(profundidad)
		a = _nodo(["op", op, a, b])
	return a


func _ver(op: String) -> bool:
	return _pos < _fichas.size() and _fichas[_pos][0] == "op" and _fichas[_pos][1] == op


func _nodo(n: Array) -> Variant:
	_nodos += 1
	if _nodos > MAX_NODOS:
		_error = "la fórmula es demasiado complicada"
		return null
	return n


# --- Evaluar -------------------------------------------------------------------

static func _variables_de(n: Variant, lista: Array) -> void:
	if not n is Array:
		return
	match n[0]:
		"v":
			if not n[1] in lista:
				lista.append(n[1])
		"op":
			_variables_de(n[2], lista)
			_variables_de(n[3], lista)
		"neg", "no":
			_variables_de(n[1], lista)
		"f":
			for a in n[2]:
				_variables_de(a, lista)


static func _eval(n: Array, v: Dictionary) -> float:
	match n[0]:
		"n":
			return n[1]
		"v":
			return float(v.get(n[1], 0.0))
		"neg":
			return -_eval(n[1], v)
		"no":
			return 0.0 if _eval(n[1], v) != 0.0 else 1.0
		"op":
			var op: String = n[1]
			# "y" y "o" no evalúan la segunda parte si no hace falta.
			if op == "y":
				return 1.0 if _eval(n[2], v) != 0.0 and _eval(n[3], v) != 0.0 else 0.0
			if op == "o":
				return 1.0 if _eval(n[2], v) != 0.0 or _eval(n[3], v) != 0.0 else 0.0
			var a := _eval(n[2], v)
			var b := _eval(n[3], v)
			match op:
				"+": return a + b
				"-": return a - b
				"*": return a * b
				"/": return a / b if b != 0.0 else 0.0
				"%": return fmod(a, b) if b != 0.0 else 0.0
				"^": return pow(a, b)
				"<": return 1.0 if a < b else 0.0
				">": return 1.0 if a > b else 0.0
				"<=": return 1.0 if a <= b else 0.0
				">=": return 1.0 if a >= b else 0.0
				"==": return 1.0 if is_equal_approx(a, b) else 0.0
				"!=": return 0.0 if is_equal_approx(a, b) else 1.0
		"f":
			var args: Array = n[2]
			match n[1]:
				"si":
					return _eval(args[1], v) if _eval(args[0], v) != 0.0 else _eval(args[2], v)
				"min", "max":
					var r := _eval(args[0], v)
					for i in range(1, args.size()):
						var x := _eval(args[i], v)
						r = minf(r, x) if n[1] == "min" else maxf(r, x)
					return r
				"abs": return absf(_eval(args[0], v))
				"redondear": return roundf(_eval(args[0], v))
				"piso": return floorf(_eval(args[0], v))
				"techo": return ceilf(_eval(args[0], v))
				"raiz": return sqrt(maxf(0.0, _eval(args[0], v)))
				"limitar": return clampf(_eval(args[0], v), _eval(args[1], v), _eval(args[2], v))
				"aleatorio":
					var desde := int(_eval(args[0], v))
					var hasta := int(_eval(args[1], v))
					return float(randi_range(mini(desde, hasta), maxi(desde, hasta)))
				"azar": return randf()
	return 0.0
