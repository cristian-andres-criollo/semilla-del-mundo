extends RefCounted
## Código en los eventos («código Semilla»): un lenguaje pequeño, en español, con
## una instrucción por línea. Ver especificacion/codigo.md.
##
##   si objeto.llave >= 1 entonces
##     ocultar_bloque("reja")
##     esperar(5)
##     mostrar_bloque("reja")
##   sino
##     mensaje("Está cerrada.")
##   fin
##
## Se compila una vez (al cargar el mundo) a una lista de instrucciones:
##   ["accion", acción compilada, {campo: fórmula}]   ["local", nombre, fórmula]
##   ["si_no", fórmula, destino]   ["ir", destino]   ["esperar", fórmula]   ["parar"]
## y se ejecuta con avanzar(), que se detiene en cada «esperar» y puede seguir
## después (guarda la instrucción y las locales en el estado).
##
## Es seguro por construcción: solo existen estas instrucciones, las condiciones son
## fórmulas de core/formula.gd (solo cuentas) y hay un tope de pasos y de acciones.

const Formula = preload("res://core/formula.gd")

const MAX_LARGO := 4000
const MAX_LINEAS := 200
const MAX_INSTRUCCIONES := 500
const MAX_PROFUNDIDAD := 10
const MAX_PASOS := 10000
const MAX_ACCIONES := 100
const MAX_ESPERA_S := 300.0

const RESERVADAS := ["si", "sino", "entonces", "fin", "mientras", "hacer", "repetir", "veces", "parar",
	"y", "o", "no"]
const FUNCIONES_FORMULA := ["min", "max", "abs", "redondear", "piso", "techo", "raiz", "limitar", "si",
	"aleatorio", "azar"]

## Acción -> [argumentos mínimos, máximos, tipos («t» texto, «f» fórmula, «n» número,
## «v» valor de un componente: texto, verdadero/falso, número o fórmula)]
const ACCIONES := {
	"mensaje": [1, 2, "tt"], "dar_objeto": [1, 2, "tf"], "quitar_objeto": [1, 2, "tf"],
	"dar_experiencia": [1, 1, "f"], "danio": [1, 1, "f"], "restaurar": [2, 2, "tf"],
	"teletransportar": [3, 3, "nnn"], "mover_bloque": [4, 5, "tnnnn"], "ocultar_bloque": [1, 1, "t"],
	"mostrar_bloque": [1, 1, "t"], "aparecer_enemigo": [4, 4, "tnnn"], "sonido": [1, 2, "tt"],
	"logro": [2, 2, "tt"],
	# Entidades (especificacion/codigo.md, «Código por entidad»).
	"cambiar": [2, 2, "tv"], "cambiar_entidad": [3, 3, "ttv"], "crear_entidad": [4, 4, "tfff"],
	"borrar": [0, 0, ""], "borrar_entidad": [1, 1, "t"],
	# La partida (especificacion/partida.md).
	"sumar_puntos": [1, 1, "f"], "poner_equipo": [1, 1, "t"], "terminar_ronda": [0, 0, ""],
	"anunciar": [1, 2, "tt"],
	# Código avanzado (especificacion/wasm.md): módulo, función y hasta 8 fórmulas.
	"wasm": [2, 10, "ttffffffff"],
	# Física general (especificacion/fisica.md).
	"empujar": [3, 3, "fff"], "empujar_entidad": [4, 4, "tfff"], "lanzar": [7, 7, "tffffff"],
	# Mundos de cubos (especificacion/voxeles.md).
	"poner_voxel": [4, 4, "fffn"], "quitar_voxel": [3, 3, "fff"],
}

static var _re_local := RegEx.create_from_string("^[a-z][a-z0-9_]{0,29}$")
static var _re_asignar := RegEx.create_from_string("^([A-Za-z_][A-Za-z0-9_.]*)\\s*=(?!=)\\s*(.*)$")
static var _re_llamada := RegEx.create_from_string("^([a-z_]+)\\s*\\((.*)\\)$")
static var _re_numero := RegEx.create_from_string("^-?[0-9]+(\\.[0-9]+)?$")


## Compila el código de un evento.
##   prefijo: «el evento 'x', código» (para los errores).
##   permitidas: las variables que pueden usar las fórmulas del evento.
##   compilar_accion(fuente: Dictionary, donde: String, permitidas: Array) -> acción compilada o String (error).
##   formula(texto, permitidas: Array, donde: String) -> árbol o String (error).
## Devuelve {ok: true, programa} o {ok: false, motivo}.
static func compilar(texto: Variant, prefijo: String, permitidas: Array, compilar_accion: Callable,
		formula: Callable) -> Dictionary:
	if not texto is String:
		return _mal(prefijo, 0, "'codigo' debe ser un texto")
	if texto.length() > MAX_LARGO:
		return _mal(prefijo, 0, "es muy largo (máximo %d caracteres)" % MAX_LARGO)
	var lineas: PackedStringArray = texto.split("\n")
	if lineas.size() > MAX_LINEAS:
		return _mal(prefijo, 0, "tiene demasiadas líneas (máximo %d)" % MAX_LINEAS)
	var programa := []
	var bloques := []          # {tipo, linea, pendiente, saltos, tuvo_sino, inicio, contador}
	var locales := []          # nombres creados hasta ahora
	var contadores := 0
	var alguna := false
	for n in lineas.size():
		var linea := lineas[n]
		var num := n + 1
		var donde := "%s, línea %d" % [prefijo, num]
		var l := _sin_comentario(linea).strip_edges()
		if l.count("\"") % 2 == 1:
			return _mal(prefijo, num, "falta cerrar las comillas")
		if l == "":
			continue
		alguna = true
		var vars := permitidas + locales
		for b in bloques:
			if b.has("contador"):
				vars.append(b["contador"])
		var palabra := l.get_slice(" ", 0)
		if _re_asignar.search(l):
			var m := _re_asignar.search(l)
			var destino := m.get_string(1)
			var valor := m.get_string(2).strip_edges()
			if valor == "":
				return _mal(prefijo, num, "falta el valor después de '='")
			if destino.begins_with("mundo.") or destino.begins_with("marca.") or destino.begins_with("memoria."):
				var tipo := "variable" if destino.begins_with("mundo.") else destino.get_slice(".", 0)
				var a: Variant = compilar_accion.call({tipo: destino.substr(destino.find(".") + 1), "valor": valor}, donde, vars)
				if a is String:
					return {"ok": false, "motivo": a}
				programa.append(["accion", a, {}])
			elif destino in RESERVADAS:
				return _mal(prefijo, num, "'%s' es una palabra del lenguaje y no puede ser una variable" % destino)
			elif destino in FUNCIONES_FORMULA:
				return _mal(prefijo, num, "'%s' es una función de las fórmulas y no puede ser una variable" % destino)
			elif not _re_local.search(destino):
				return _mal(prefijo, num, "no se puede guardar en '%s' (una variable local va en minúsculas, mundo.V o marca.M)" % destino)
			else:
				var c: Variant = formula.call(valor, vars, donde)
				if c is String:
					return {"ok": false, "motivo": c}
				if not destino in locales:
					locales.append(destino)
				programa.append(["local", destino, c])
		elif palabra == "si":
			if not l.ends_with(" entonces"):
				return _mal(prefijo, num, "falta 'entonces' al final")
			if bloques.size() >= MAX_PROFUNDIDAD:
				return _mal(prefijo, num, "hay más de %d bloques uno dentro de otro" % MAX_PROFUNDIDAD)
			var c: Variant = formula.call(_entre(l, "si", "entonces"), vars, donde)
			if c is String:
				return {"ok": false, "motivo": c}
			bloques.append({"tipo": "si", "linea": num, "pendiente": programa.size(), "saltos": [], "tuvo_sino": false})
			programa.append(["si_no", c, -1])
		elif palabra == "sino":
			if bloques.is_empty() or bloques[-1]["tipo"] != "si" or bloques[-1]["tuvo_sino"]:
				return _mal(prefijo, num, "'sino' sin un 'si' antes")
			var b: Dictionary = bloques[-1]
			b["saltos"].append(programa.size())
			programa.append(["ir", -1])
			programa[b["pendiente"]][2] = programa.size()
			b["pendiente"] = -1
			if l == "sino":
				b["tuvo_sino"] = true
			else:
				var resto := l.substr(4).strip_edges()
				if not resto.begins_with("si ") or not resto.ends_with(" entonces"):
					return _mal(prefijo, num, "después de 'sino' va el fin de la línea o 'si ... entonces'")
				var c: Variant = formula.call(_entre(resto, "si", "entonces"), vars, donde)
				if c is String:
					return {"ok": false, "motivo": c}
				b["pendiente"] = programa.size()
				programa.append(["si_no", c, -1])
		elif palabra == "mientras":
			if not l.ends_with(" hacer"):
				return _mal(prefijo, num, "falta 'hacer' al final")
			if bloques.size() >= MAX_PROFUNDIDAD:
				return _mal(prefijo, num, "hay más de %d bloques uno dentro de otro" % MAX_PROFUNDIDAD)
			var c: Variant = formula.call(_entre(l, "mientras", "hacer"), vars, donde)
			if c is String:
				return {"ok": false, "motivo": c}
			bloques.append({"tipo": "mientras", "linea": num, "inicio": programa.size(), "pendiente": programa.size()})
			programa.append(["si_no", c, -1])
		elif palabra == "repetir":
			if not l.ends_with(" veces"):
				return _mal(prefijo, num, "falta 'veces' al final")
			if bloques.size() >= MAX_PROFUNDIDAD:
				return _mal(prefijo, num, "hay más de %d bloques uno dentro de otro" % MAX_PROFUNDIDAD)
			contadores += 1
			var contador := "_r%d" % contadores
			var c: Variant = formula.call("redondear(%s)" % _entre(l, "repetir", "veces"), vars, donde)
			if c is String:
				return {"ok": false, "motivo": c}
			programa.append(["local", contador, c])
			var arriba := programa.size()
			programa.append(["si_no", Formula.compilar("%s > 0" % contador)["arbol"], -1])
			bloques.append({"tipo": "repetir", "linea": num, "inicio": arriba, "pendiente": arriba, "contador": contador})
		elif l == "fin":
			if bloques.is_empty():
				return _mal(prefijo, num, "'fin' sin un bloque que cerrar")
			var b: Dictionary = bloques.pop_back()
			if b["tipo"] == "mientras":
				programa.append(["ir", b["inicio"]])
			elif b["tipo"] == "repetir":
				programa.append(["local", b["contador"], Formula.compilar("%s - 1" % b["contador"])["arbol"]])
				programa.append(["ir", b["inicio"]])
			if b["pendiente"] >= 0:
				programa[b["pendiente"]][2] = programa.size()
			for s in b.get("saltos", []):
				programa[s][1] = programa.size()
		elif l == "parar":
			programa.append(["parar"])
		elif _re_llamada.search(l):
			var m := _re_llamada.search(l)
			var nombre := m.get_string(1)
			var args := _argumentos(m.get_string(2))
			if nombre == "esperar":
				if args.size() != 1 or _es_texto(args[0]):
					return _mal(prefijo, num, "'esperar' lleva un número de segundos")
				var c: Variant = formula.call(args[0], vars, donde)
				if c is String:
					return {"ok": false, "motivo": c}
				programa.append(["esperar", c])
			elif ACCIONES.has(nombre):
				var r: Variant = _accion(nombre, args, prefijo, num)
				if r is String:
					return {"ok": false, "motivo": r}
				var dinamicos := {}
				if r.has("_cantidad"):
					var c: Variant = formula.call(r["_cantidad"], vars, donde)
					if c is String:
						return {"ok": false, "motivo": c}
					dinamicos["cantidad"] = c
					r.erase("_cantidad")
				var a: Variant = compilar_accion.call(r, donde, vars)
				if a is String:
					return {"ok": false, "motivo": a}
				programa.append(["accion", a, dinamicos])
			else:
				return _mal(prefijo, num, "no se entiende '%s': no es una acción ni una instrucción" % nombre)
		else:
			return _mal(prefijo, num, "no se entiende '%s'" % (palabra if palabra.length() <= 30 else palabra.left(30) + "…"))
		if programa.size() > MAX_INSTRUCCIONES:
			return _mal(prefijo, num, "el código es muy largo (más de %d instrucciones)" % MAX_INSTRUCCIONES)
	if not bloques.is_empty():
		var b: Dictionary = bloques[-1]
		return _mal(prefijo, int(b["linea"]), "falta 'fin' para cerrar el '%s'" % b["tipo"])
	if not alguna:
		return _mal(prefijo, 0, "el código está vacío")
	return {"ok": true, "programa": programa}


## Una acción con sus argumentos -> la acción como en "hacer" (o un error).
static func _accion(nombre: String, args: Array, prefijo: String, num: int) -> Variant:
	var spec: Array = ACCIONES[nombre]
	if args.size() < spec[0] or args.size() > spec[1]:
		var cuantos := str(spec[0]) if spec[0] == spec[1] else "%d o %d" % [spec[0], spec[1]]
		return _mal(prefijo, num, "'%s' lleva %s argumentos" % [nombre, cuantos])["motivo"]
	var valores := []
	for i in args.size():
		var a: String = args[i]
		var tipo: String = spec[2][i]
		if tipo == "t":
			if not _es_texto(a):
				return _mal(prefijo, num, "'%s': el argumento %d debe ser un texto entre comillas" % [nombre, i + 1])["motivo"]
			valores.append(a.substr(1, a.length() - 2))
		elif tipo == "n":
			if not _re_numero.search(a):
				return _mal(prefijo, num, "'%s': el argumento %d debe ser un número" % [nombre, i + 1])["motivo"]
			valores.append(a.to_float())
		elif tipo == "v":
			if a == "":
				return _mal(prefijo, num, "'%s': falta el valor" % nombre)["motivo"]
			valores.append(valor_de(a))
		else:
			if _es_texto(a) or a == "":
				return _mal(prefijo, num, "'%s': el argumento %d debe ser una fórmula, no un texto" % [nombre, i + 1])["motivo"]
			valores.append(a)
	match nombre:
		"mensaje":
			var r := {"mensaje": valores[0]}
			if valores.size() > 1:
				r["a"] = valores[1]
			return r
		"sonido":
			var r := {"sonido": valores[0]}
			if valores.size() > 1:
				r["a"] = valores[1]
			return r
		"dar_objeto", "quitar_objeto":
			var r := {nombre: valores[0], "cantidad": 1}
			if valores.size() > 1:
				r["_cantidad"] = valores[1]
			return r
		"dar_experiencia", "danio":
			return {nombre: valores[0]}
		"restaurar":
			return {"restaurar": {valores[0]: valores[1]}}
		"teletransportar":
			return {"teletransportar": [valores[0], valores[1], valores[2]]}
		"mover_bloque":
			var r := {"mover_bloque": valores[0], "a": [valores[1], valores[2], valores[3]]}
			if valores.size() > 4:
				r["duracion"] = valores[4]
			return r
		"ocultar_bloque", "mostrar_bloque":
			return {nombre: valores[0]}
		"aparecer_enemigo":
			return {"aparecer_enemigo": valores[0], "pos": [valores[1], valores[2], valores[3]]}
		"logro":
			return {"logro": valores[0], "nombre": valores[1]}
		"cambiar":
			return {"cambiar_entidad": "", "campo": valores[0], "valor": valores[1]}
		"cambiar_entidad":
			return {"cambiar_entidad": valores[0], "campo": valores[1], "valor": valores[2]}
		"crear_entidad":
			return {"crear_entidad": valores[0], "pos": [valores[1], valores[2], valores[3]]}
		"borrar":
			return {"borrar_entidad": ""}
		"borrar_entidad":
			return {"borrar_entidad": valores[0]}
		"sumar_puntos", "poner_equipo":
			return {nombre: valores[0]}
		"terminar_ronda":
			return {"terminar_ronda": true}
		"anunciar":
			var r := {"anunciar": valores[0]}
			if valores.size() > 1:
				r["a"] = valores[1]
			return r
		"wasm":
			return {"wasm": valores[0], "funcion": valores[1], "args": valores.slice(2)}
		"empujar":
			return {"empujar_entidad": "", "velocidad": valores}
		"empujar_entidad":
			return {"empujar_entidad": valores[0], "velocidad": valores.slice(1)}
		"lanzar":
			return {"lanzar": valores[0], "pos": valores.slice(1, 4), "velocidad": valores.slice(4)}
		"poner_voxel":
			return {"poner_voxel": valores.slice(0, 3), "material": valores[3]}
		"quitar_voxel":
			return {"quitar_voxel": valores}
	return "acción desconocida"


## El valor de un componente escrito en el código: "texto", verdadero, falso, un número o
## una fórmula ({"formula": texto}, se calcula al ejecutarse).
static func valor_de(a: String) -> Variant:
	if _es_texto(a):
		return a.substr(1, a.length() - 2)
	if a == "verdadero" or a == "falso":
		return a == "verdadero"
	if _re_numero.search(a):
		return a.to_float()
	return {"formula": a}


static func _mal(prefijo: String, linea: int, motivo: String) -> Dictionary:
	if linea <= 0:
		return {"ok": false, "motivo": "%s: %s" % [prefijo, motivo]}
	return {"ok": false, "motivo": "%s, línea %d: %s" % [prefijo, linea, motivo]}


## Quita el comentario (# fuera de los textos).
static func _sin_comentario(linea: String) -> String:
	var en_texto := false
	for i in linea.length():
		var c := linea[i]
		if c == "\"":
			en_texto = not en_texto
		elif c == "#" and not en_texto:
			return linea.left(i)
	return linea


## "si X entonces" -> "X"
static func _entre(l: String, inicio: String, final: String) -> String:
	return l.substr(inicio.length(), l.length() - inicio.length() - final.length()).strip_edges()


## Separa los argumentos por las comas de primer nivel (fuera de textos y paréntesis).
static func _argumentos(texto: String) -> Array:
	var args := []
	if texto.strip_edges() == "":
		return args
	var nivel := 0
	var en_texto := false
	var actual := ""
	for i in texto.length():
		var c := texto[i]
		if c == "\"":
			en_texto = not en_texto
		elif not en_texto and c == "(":
			nivel += 1
		elif not en_texto and c == ")":
			nivel -= 1
		elif not en_texto and nivel == 0 and c == ",":
			args.append(actual.strip_edges())
			actual = ""
			continue
		actual += c
	args.append(actual.strip_edges())
	return args


static func _es_texto(a: String) -> bool:
	return a.length() >= 2 and a.begins_with("\"") and a.ends_with("\"")


# --- De bloques a código ----------------------------------------------------------

## La lista "hacer" de un evento escrita como código (para pasar de bloques a código en el
## editor). Devuelve {ok: true, codigo} o {ok: false, motivo} si algo no se puede escribir
## (por ejemplo, un texto con comillas dobles).
static func desde_hacer(hacer: Array) -> Dictionary:
	var lineas := []
	for a in hacer:
		if not a is Dictionary:
			return {"ok": false, "motivo": "una acción no es un objeto { }"}
		if a.has("cambiar_entidad"):
			var r := _cambiar_entidad_en_codigo(a)
			if not r["ok"]:
				return r
			lineas.append_array(r["lineas"])
			continue
		if a.has("crear_entidad"):
			var pos: Variant = a.get("pos", [])
			var partes := []
			for x in (pos if pos is Array else []):
				partes.append(_formula_texto(x))
			lineas.append("crear_entidad(\"%s\", %s)" % [str(a["crear_entidad"]), ", ".join(partes)])
			continue
		if a.has("borrar_entidad"):
			lineas.append("borrar_entidad(\"%s\")" % str(a["borrar_entidad"]))
			continue
		var tipo := ""
		for t in ACCIONES.keys() + ["variable", "marca", "esperar"]:
			if a.has(t):
				tipo = t
		var v: Variant = a.get(tipo)
		var t := func(x: Variant) -> String: return "\"%s\"" % str(x)
		match tipo:
			"mensaje", "sonido", "anunciar":
				var linea := "%s(%s" % [tipo, t.call(v)]
				if str(a.get("a", "")) == "todos":
					linea += ", \"todos\""
				lineas.append(linea + ")")
			"dar_objeto", "quitar_objeto":
				var cantidad := int(a.get("cantidad", 1))
				lineas.append("%s(%s%s)" % [tipo, t.call(v), "" if cantidad == 1 else ", %d" % cantidad])
			"dar_experiencia", "danio":
				lineas.append("%s(%s)" % [tipo, _formula_texto(v)])
			"restaurar":
				if not v is Dictionary:
					return {"ok": false, "motivo": "'restaurar' debe ser un objeto"}
				for recurso in v:
					lineas.append("restaurar(%s, %s)" % [t.call(recurso), _formula_texto(v[recurso])])
			"teletransportar":
				lineas.append("teletransportar(%s)" % _numeros(v))
			"variable", "marca":
				lineas.append("%s.%s = %s" % ["mundo" if tipo == "variable" else "marca", v, _formula_texto(a.get("valor", 1))])
			"ocultar_bloque", "mostrar_bloque":
				lineas.append("%s(%s)" % [tipo, t.call(v)])
			"mover_bloque":
				var linea := "mover_bloque(%s, %s" % [t.call(v), _numeros(a.get("a", []))]
				if a.has("duracion"):
					linea += ", " + _numero(a["duracion"])
				lineas.append(linea + ")")
			"aparecer_enemigo":
				lineas.append("aparecer_enemigo(%s, %s)" % [t.call(v), _numeros(a.get("pos", []))])
			"logro":
				lineas.append("logro(%s, %s)" % [t.call(v), t.call(a.get("nombre", ""))])
			"esperar":
				lineas.append("esperar(%s)" % _numero(v))
			"sumar_puntos":
				lineas.append("sumar_puntos(%s)" % _formula_texto(v))
			"poner_equipo":
				lineas.append("poner_equipo(%s)" % t.call(v))
			"terminar_ronda":
				lineas.append("terminar_ronda()")
			"wasm":
				var partes := [t.call(v), t.call(a.get("funcion", ""))]
				for x in (a.get("args", []) if a.get("args") is Array else []):
					partes.append(_formula_texto(x))
				lineas.append("wasm(%s)" % ", ".join(partes))
			"empujar_entidad":
				var vel: Array = a.get("velocidad", []) if a.get("velocidad") is Array else []
				var partes := vel.map(func(x: Variant) -> String: return _formula_texto(x))
				if str(v) == "":
					lineas.append("empujar(%s)" % ", ".join(partes))
				else:
					lineas.append("empujar_entidad(%s, %s)" % [t.call(v), ", ".join(partes)])
			"poner_voxel", "quitar_voxel":
				var partes: Array = (v if v is Array else []).map(func(x: Variant) -> String: return _formula_texto(x))
				if tipo == "poner_voxel":
					partes.append(_numero(a.get("material", 0)))
				lineas.append("%s(%s)" % [tipo, ", ".join(partes)])
			"lanzar":
				var partes := [t.call(v)]
				for k in ["pos", "velocidad"]:
					for x in (a.get(k, []) if a.get(k) is Array else []):
						partes.append(_formula_texto(x))
				lineas.append("lanzar(%s)" % ", ".join(partes))
			_:
				return {"ok": false, "motivo": "una acción que no se conoce"}
	var codigo := "\n".join(lineas)
	for l in lineas:
		if (l as String).count("\"") % 2 == 1 or (l as String).contains("\n"):
			return {"ok": false, "motivo": "un texto tiene comillas dobles o saltos de línea; cámbialos y vuelve a intentar"}
	for a in hacer:
		for k in ["mensaje", "logro", "anunciar"]:
			if a.has(k) and (str(a[k]).contains("\"") or str(a.get("nombre", "")).contains("\"")):
				return {"ok": false, "motivo": "un texto tiene comillas dobles («\"»); cámbialas por « » y vuelve a intentar"}
	return {"ok": true, "codigo": codigo}


## `{"cambiar_entidad": id, "componentes": {c: {campo: valor}}}` -> una línea por campo.
static func _cambiar_entidad_en_codigo(a: Dictionary) -> Dictionary:
	var lineas := []
	var comps: Variant = a.get("componentes", {})
	if not comps is Dictionary:
		return {"ok": false, "motivo": "'componentes' debe ser un objeto"}
	for c in comps:
		if not comps[c] is Dictionary:
			return {"ok": false, "motivo": "'componentes' debe ser un objeto"}
		for campo in comps[c]:
			var v: Variant = comps[c][campo]
			var texto := ""
			if v is String:
				if v.contains("\"") or v.contains("\n"):
					return {"ok": false, "motivo": "un texto tiene comillas dobles o saltos de línea; cámbialos y vuelve a intentar"}
				texto = "\"%s\"" % v
			elif v is bool:
				texto = "verdadero" if v else "falso"
			elif v is int or v is float:
				texto = _numero(v)
			else:
				return {"ok": false, "motivo": "'%s.%s' tiene un valor que no se puede escribir en código (una lista o nada); déjalo en bloques" % [c, campo]}
			lineas.append("cambiar_entidad(\"%s\", \"%s.%s\", %s)" % [str(a["cambiar_entidad"]), c, campo, texto])
	return {"ok": true, "lineas": lineas}


static func _formula_texto(v: Variant) -> String:
	return _numero(v) if (v is int or v is float) else str(v)


static func _numero(v: Variant) -> String:
	var x := float(v)
	return str(int(x)) if x == roundf(x) and absf(x) < 1e15 else str(x)


static func _numeros(v: Variant) -> String:
	if not v is Array:
		return "0, 0, 0"
	return ", ".join((v as Array).map(func(x: Variant) -> String: return _numero(x)))


# --- Ejecución --------------------------------------------------------------------

static func nuevo_estado() -> Dictionary:
	return {"pc": 0, "locales": {}, "pasos": 0, "acciones": 0}


## Ejecuta desde donde iba hasta el final, un «esperar» o un tope.
##   leer() -> Dictionary: las variables del evento en este momento.
##   hacer(acción, locales) -> bool: ejecuta una acción; false corta el código.
## Devuelve {fin: true}, {esperar: segundos} o {cortado: "pasos" | "acciones" | "segundo"}.
static func avanzar(programa: Array, estado: Dictionary, leer: Callable, hacer: Callable) -> Dictionary:
	var locales: Dictionary = estado["locales"]
	while true:
		var pc: int = estado["pc"]
		if pc >= programa.size():
			return {"fin": true}
		estado["pasos"] += 1
		if estado["pasos"] > MAX_PASOS:
			return {"cortado": "pasos"}
		var ins: Array = programa[pc]
		match ins[0]:
			"local":
				locales[ins[1]] = Formula.evaluar(ins[2], _con_locales(leer, locales))
				estado["pc"] = pc + 1
			"si_no":
				estado["pc"] = ins[2] if Formula.evaluar(ins[1], _con_locales(leer, locales)) == 0.0 else pc + 1
			"ir":
				estado["pc"] = ins[1]
			"parar":
				estado["pc"] = programa.size()
				return {"fin": true}
			"esperar":
				estado["pc"] = pc + 1
				return {"esperar": clampf(Formula.evaluar(ins[1], _con_locales(leer, locales)), 0.0, MAX_ESPERA_S)}
			"accion":
				estado["acciones"] += 1
				if estado["acciones"] > MAX_ACCIONES:
					return {"cortado": "acciones"}
				var a: Dictionary = ins[1]
				var dinamicos: Dictionary = ins[2]
				if dinamicos.has("cantidad"):
					a = a.duplicate()
					a["cantidad"] = clampi(roundi(Formula.evaluar(dinamicos["cantidad"], _con_locales(leer, locales))), 1, 99)
				estado["pc"] = pc + 1
				if not hacer.call(a, locales):
					return {"cortado": "segundo"}
	return {"fin": true}


static func _con_locales(leer: Callable, locales: Dictionary) -> Dictionary:
	var v: Dictionary = leer.call()
	v.merge(locales, true)
	return v
