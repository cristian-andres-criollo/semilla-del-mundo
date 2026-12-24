extends RefCounted
## Entidades por componentes (especificacion/entidades.md): los tipos de cosas que inventa
## el creador (`tipos_entidad`) y dónde están (`entidades`). Aquí, la revisión del .seed
## (los mismos errores, letra por letra, que servidor/cardinal/src/entidades.rs; casos
## compartidos en especificacion/casos_entidades.json) y lo que el servidor y el cliente
## leen de cada componente.

const COMPONENTES := ["colision", "etiqueta", "fisica", "modelo", "movimiento", "recogible", "red", "sensor", "vehiculo", "vida"]
## Campos numéricos de la física y el vehículo (especificacion/fisica.md): [campo, mínimo, máximo].
const RANGOS_FISICA := [["gravedad", 0, 5], ["rebote", 0, 1], ["friccion", 0, 1], ["vida_s", 0, 3600]]
const RANGOS_VEHICULO := [["velocidad", 1, 40], ["altura", 0, 5]]
const FORMAS := ["caja", "esfera", "cilindro"]
const MOVIMIENTOS := ["girar", "flotar"]
const MAX_TIPOS := 200
const MAX_ENTIDADES := 2000
const MAX_DISTANCIA_RED := 1000.0


## "" si `tipos_entidad` y `entidades` están bien; si no, el primer problema.
static func validar(d: Dictionary, catalogo: Dictionary) -> String:
	var tipos: Variant = d.get("tipos_entidad", {})
	if not tipos is Dictionary:
		return "'tipos_entidad' debe ser un objeto { }"
	if tipos.size() > MAX_TIPOS:
		return "demasiados tipos de entidad (%d, máximo %d)" % [tipos.size(), MAX_TIPOS]
	var recursos: Variant = d.get("recursos", {})
	var ids: Array = tipos.keys()
	ids.sort()
	for id in ids:
		var error := _validar_tipo(str(id), tipos[id], catalogo, recursos if recursos is Dictionary else {})
		if error != "":
			return error
	var lista: Variant = d.get("entidades", [])
	if not lista is Array:
		return "'entidades' debe ser una lista [ ]"
	if lista.size() > MAX_ENTIDADES:
		return "demasiadas entidades (%d, máximo %d)" % [lista.size(), MAX_ENTIDADES]
	var vistos := {}
	for i in lista.size():
		var e: Variant = lista[i]
		if not e is Dictionary or not e.get("tipo") is String or not _es_v3(e.get("pos")):
			return "la entidad %d necesita 'tipo' y 'pos' como [x, y, z]" % i
		if not tipos.has(e["tipo"]):
			return "la entidad %d es de tipo '%s', que no está en 'tipos_entidad'" % [i, e["tipo"]]
		if e.has("giro") and not _es_num(e["giro"]):
			return "el 'giro' de la entidad %d debe ser un número" % i
		if e.has("id"):
			if not e["id"] is String or not _id_valido(e["id"]):
				return "la entidad %d necesita un 'id' de letras minúsculas, números o _ (hasta 32)" % i
			if vistos.has(e["id"]):
				return "la entidad %d repite el id '%s'" % [i, e["id"]]
			vistos[e["id"]] = true
		if e.has("componentes"):
			var propios: Variant = e["componentes"]
			if not propios is Dictionary:
				return "'componentes' de la entidad %d debe ser un objeto { }" % i
			var error := _revisar_cambios(propios, "la entidad %d" % i)
			if error != "":
				return error
			error = validar_componentes("%s (entidad %d)" % [e["tipo"], i], combinar(componentes(tipos, e["tipo"]), propios),
				catalogo, recursos if recursos is Dictionary else {})
			if error != "":
				return error
	return ""


## Cambios a los componentes (los propios de una entidad, o los de la acción `cambiar_entidad`):
## "" si cada uno es un componente que existe y es un objeto; si no, el problema.
static func _revisar_cambios(cambios: Dictionary, quien: String) -> String:
	var nombres: Array = cambios.keys()
	nombres.sort()
	for c in nombres:
		if not str(c) in COMPONENTES:
			return "%s usa el componente '%s', que no existe (hay: %s)" % [quien, c, ", ".join(COMPONENTES)]
		if not cambios[c] is Dictionary:
			return "el componente '%s' de %s debe ser un objeto { }" % [c, quien]
	return ""


## Revisa cambios a una entidad ya armada (la acción `cambiar_entidad` de los eventos):
## "" si los componentes que quedarían son válidos.
static func validar_cambios(nombre: String, comps: Dictionary, cambios: Dictionary, catalogo: Dictionary, recursos: Dictionary) -> String:
	var error := _revisar_cambios(cambios, "'%s'" % nombre)
	if error != "":
		return error
	return validar_componentes(nombre, combinar(comps, cambios), catalogo, recursos)


static func _validar_tipo(id: String, t: Variant, catalogo: Dictionary, recursos: Dictionary) -> String:
	if not _id_valido(id):
		return "el tipo de entidad '%s' necesita un id de letras minúsculas, números o _ (hasta 32)" % id
	if not t is Dictionary or not t.get("componentes") is Dictionary:
		return "el tipo de entidad '%s' debe tener 'componentes' { }" % id
	var comps: Dictionary = t["componentes"]
	var nombres: Array = comps.keys()
	nombres.sort()
	for c in nombres:
		if not str(c) in COMPONENTES:
			return "el tipo de entidad '%s' usa el componente '%s', que no existe (hay: %s)" % [id, c, ", ".join(COMPONENTES)]
	return validar_componentes(id, comps, catalogo, recursos)


## Revisa los componentes (ya se sabe que todos existen) de `id` (un tipo, o una entidad con
## sus componentes propios). "" si están bien.
static func validar_componentes(id: String, comps: Dictionary, catalogo: Dictionary, recursos: Dictionary) -> String:
	var nombres: Array = comps.keys()
	nombres.sort()
	for c in nombres:
		if not comps[c] is Dictionary:
			return "el componente '%s' de '%s' debe ser un objeto { }" % [c, id]
		var p: Dictionary = comps[c]
		var error := ""
		match str(c):
			"modelo":
				error = _validar_modelo(id, p, recursos)
			"colision":
				if not comps.has("modelo"):
					error = "la colisión de '%s' necesita un 'modelo' (usa su tamaño)" % id
			"vida":
				if not _num_entre(p.get("max"), 1, 100000):
					error = "la 'vida' de '%s' necesita 'max' entre 1 y 100000" % id
				elif not _reaparecer_valido(p):
					error = "'reaparecer' de '%s' debe ser -1 (nunca) o de 0 a 3600 segundos" % id
				elif p.has("soltar"):
					error = _validar_soltar(id, p["soltar"], catalogo)
				if error == "" and p.has("experiencia") and not _num_entre(p["experiencia"], 0, 100000):
					error = "la 'experiencia' de '%s' debe estar entre 0 y 100000" % id
			"recogible":
				var objeto: String = p["objeto"] if p.get("objeto") is String else ""
				if not catalogo.has(objeto):
					error = "'%s' se recoge como el objeto '%s', que no existe" % [id, objeto]
				elif p.has("cantidad") and not _num_entre(p["cantidad"], 1, 99):
					error = "la 'cantidad' de '%s' debe estar entre 1 y 99" % id
				elif not _reaparecer_valido(p):
					error = "'reaparecer' de '%s' debe ser -1 (nunca) o de 0 a 3600 segundos" % id
			"movimiento":
				if not str(p.get("tipo", "")) in MOVIMIENTOS:
					error = "el 'movimiento' de '%s' debe ser girar o flotar" % id
				elif p.has("velocidad") and not _num_entre(p["velocidad"], 0, 20):
					error = "la 'velocidad' de '%s' debe estar entre 0 y 20" % id
			"fisica":
				error = _validar_fisica(id, p, comps)
			"sensor":
				if not _num_entre(p.get("radio"), 0.5, 50):
					error = "el 'radio' del 'sensor' de '%s' debe estar entre 0.5 y 50" % id
			"vehiculo":
				for r in RANGOS_VEHICULO:
					if error == "" and p.has(r[0]) and not _num_entre(p[r[0]], r[1], r[2]):
						error = "el campo '%s' del 'vehiculo' de '%s' debe estar entre %d y %d" % [r[0], id, r[1], r[2]]
			"etiqueta":
				if not p.get("texto") is String or str(p["texto"]).length() > 60:
					error = "la 'etiqueta' de '%s' necesita 'texto' (hasta 60 letras)" % id
			"red":
				if not _num_entre(p.get("distancia"), 0, MAX_DISTANCIA_RED):
					error = "la 'distancia' de red de '%s' debe estar entre 0 y 1000 metros (0 = la ven todos)" % id
		if error != "":
			return error
	return ""


static func _validar_fisica(id: String, p: Dictionary, comps: Dictionary) -> String:
	if p.has("tipo") and not str(p["tipo"]) in ["rigido", "proyectil"]:
		return "la 'fisica' de '%s' debe ser rigido o proyectil" % id
	for r in RANGOS_FISICA:
		if p.has(r[0]) and not _num_entre(p[r[0]], r[1], r[2]):
			return "el campo '%s' de la 'fisica' de '%s' debe estar entre %d y %d" % [r[0], id, r[1], r[2]]
	if p.has("velocidad"):
		var v: Variant = p["velocidad"]
		var bien: bool = v is Array and v.size() == 3
		if bien:
			for x in v:
				bien = bien and _num_entre(x, -200, 200)
		if not bien:
			return "la 'velocidad' de la 'fisica' de '%s' debe ser [x, y, z]" % id
	if p.has("empujable") and not p["empujable"] is bool:
		return "el campo 'empujable' de la 'fisica' de '%s' debe ser true o false" % id
	if not comps.has("modelo"):
		return "la 'fisica' de '%s' necesita un 'modelo' (usa su tamaño)" % id
	if comps.get("colision") is Dictionary and comps["colision"].get("solida", false) == true:
		return "'%s' no puede tener 'fisica' y 'colision.solida' a la vez" % id
	return ""


static func _validar_modelo(id: String, p: Dictionary, recursos: Dictionary) -> String:
	if p.has("recurso"):
		var r: Variant = recursos.get(str(p["recurso"]))
		if not r is Dictionary or str(r.get("tipo", "")) != "modelo":
			return "el modelo de '%s' usa el recurso '%s', que no es un modelo del mundo" % [id, p["recurso"]]
		if p.has("escala") and not _num_entre(p["escala"], 0.05, 20):
			return "la 'escala' del modelo de '%s' debe estar entre 0.05 y 20" % id
	elif not str(p.get("forma", "")) in FORMAS:
		return "el modelo de '%s' necesita 'forma': caja, esfera o cilindro (o un 'recurso')" % id
	if p.has("tamano"):
		var t: Variant = p["tamano"]
		if not _es_v3(t) or not (t as Array).all(func(x: Variant) -> bool: return float(x) >= 0.05 and float(x) <= 20.0):
			return "el 'tamano' del modelo de '%s' debe ser [x, y, z] entre 0.05 y 20" % id
	return ""


static func _validar_soltar(id: String, s: Variant, catalogo: Dictionary) -> String:
	if not s is Array:
		return "'soltar' de '%s' debe ser una lista de {objeto, probabilidad}" % id
	for b in s:
		if not b is Dictionary or not b.get("objeto") is String or (b.has("probabilidad") and not _num_entre(b["probabilidad"], 0, 1)):
			return "'soltar' de '%s' debe ser una lista de {objeto, probabilidad}" % id
		if not catalogo.has(b["objeto"]):
			return "'%s' suelta el objeto '%s', que no existe" % [id, b["objeto"]]
	return ""


static func _reaparecer_valido(p: Dictionary) -> bool:
	if not p.has("reaparecer"):
		return true
	var r: Variant = p["reaparecer"]
	return _es_num(r) and (float(r) == -1.0 or (float(r) >= 0.0 and float(r) <= 3600.0))


static func _id_valido(id: String) -> bool:
	if id.length() < 1 or id.length() > 32:
		return false
	for c in id:
		if not ((c >= "a" and c <= "z") or (c >= "0" and c <= "9") or c == "_"):
			return false
	return true


static func _es_num(v: Variant) -> bool:
	return (v is int or v is float) and not is_nan(float(v)) and not is_inf(float(v))


static func _num_entre(v: Variant, minimo: float, maximo: float) -> bool:
	return _es_num(v) and float(v) >= minimo and float(v) <= maximo


static func _es_v3(v: Variant) -> bool:
	return v is Array and v.size() == 3 and v.all(func(x: Variant) -> bool: return _es_num(x))


# --- Lo que usan el servidor y el cliente -------------------------------------

## Los componentes de un tipo ({} si no existe).
static func componentes(tipos: Dictionary, tipo: String) -> Dictionary:
	var t: Variant = tipos.get(tipo, {})
	return t.get("componentes", {}) if t is Dictionary and t.get("componentes") is Dictionary else {}


## Los componentes con que nace la entidad `i` de `entidades`: los de su tipo más los suyos propios.
static func de_entidad(d: Dictionary, i: int) -> Dictionary:
	var tipos: Variant = d.get("tipos_entidad", {})
	var e: Dictionary = d.get("entidades", [])[i]
	var base := componentes(tipos if tipos is Dictionary else {}, str(e.get("tipo", "")))
	var propios: Variant = e.get("componentes", {})
	return combinar(base, propios if propios is Dictionary else {})


## `base` con los `cambios` encima, campo por campo (una copia: no toca ninguno de los dos).
## Un campo en null se quita; un componente en null, también.
static func combinar(base: Dictionary, cambios: Dictionary) -> Dictionary:
	var r := base.duplicate(true)
	for c in cambios:
		var cambio: Variant = cambios[c]
		if cambio == null:
			r.erase(c)
			continue
		if not r.get(c) is Dictionary:
			r[c] = {}
		for campo in cambio:
			if cambio[campo] == null:
				r[c].erase(campo)
			else:
				var v: Variant = cambio[campo]
				r[c][campo] = v.duplicate(true) if v is Dictionary or v is Array else v
	return r


## Lo que cambió de `antes` a `ahora`, campo por campo (lo que se manda por la red): {} si nada.
## Un componente o campo que ya no está va en null.
static func diferencia(antes: Dictionary, ahora: Dictionary) -> Dictionary:
	var r := {}
	for c in ahora:
		var a: Variant = antes.get(c)
		var b: Variant = ahora[c]
		if not a is Dictionary or not b is Dictionary:
			if not _iguales(a, b):
				r[c] = b.duplicate(true) if b is Dictionary else b
			continue
		var campos := {}
		for campo in b:
			if not a.has(campo) or not _iguales(a[campo], b[campo]):
				campos[campo] = b[campo].duplicate(true) if b[campo] is Dictionary or b[campo] is Array else b[campo]
		for campo in a:
			if not b.has(campo):
				campos[campo] = null
		if not campos.is_empty():
			r[c] = campos
	for c in antes:
		if not ahora.has(c):
			r[c] = null
	return r


static func _iguales(a: Variant, b: Variant) -> bool:
	if (a is int or a is float) and (b is int or b is float):
		return float(a) == float(b)
	return typeof(a) == typeof(b) and a == b


## Hasta qué distancia la ve cada jugador: la de su componente `red`, o -1 (la del mundo).
static func distancia_red(comps: Dictionary) -> float:
	var r: Variant = comps.get("red")
	return float(r.get("distancia", -1.0)) if r is Dictionary else -1.0


## El tamaño del modelo (para la caja de colisión y el alcance).
static func tamano(comps: Dictionary) -> Vector3:
	var m: Dictionary = comps.get("modelo", {})
	var t: Variant = m.get("tamano", [1, 1, 1])
	var s := float(m.get("escala", 1.0)) if m.has("recurso") else 1.0
	return Vector3(float(t[0]), float(t[1]), float(t[2])) * s


## ¿Choca? (tiene `colision` con `solida` distinto de false).
static func solida(comps: Dictionary) -> bool:
	return comps.has("colision") and comps.has("modelo") and comps["colision"].get("solida", true) != false
