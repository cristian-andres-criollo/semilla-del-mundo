extends RefCounted
## Conversión de personajes entre mundos (S28, especificacion/mundo.md, «La conversión»): cada mundo dice, en la
## sección `conversion` de su `.seed`, cómo cuenta aquí lo que trae un personaje de otros mundos:
##   nivel: una fórmula con `nivel` (el universal) que da el nivel con que cuenta en este mundo (sus estadísticas);
##   objetos: equivalencias {"objeto de otro mundo": "objeto de este mundo"} (aquí funciona como ese);
##   avatares: si se ven los avatares propios (VRM) de los jugadores (por defecto sí).
## El personaje no cambia: el nivel universal, la experiencia y el inventario siguen igual. Igual que conversion.rs:
## casos en especificacion/casos_conversion.json.

const Formula = preload("res://core/formula.gd")

const MAX_OBJETOS := 100
const MAX_NIVEL := 1000
const PARTES := ["avatares", "nivel", "objetos"]

static var _re_nombre := RegEx.create_from_string("^[a-z_][a-z0-9_]{0,29}$")


static func _mal(motivo: String) -> Dictionary:
	return {"ok": false, "motivo": motivo}


## Lee y revisa la sección. catalogo: los objetos de este mundo (base + propios), sin las equivalencias.
## Devuelve {ok: true, nivel: árbol o null, objetos: [[ajeno, local]], avatares} o {ok: false, motivo}.
static func leer(d: Dictionary, catalogo: Dictionary) -> Dictionary:
	var c := {"ok": true, "nivel": null, "objetos": [], "avatares": true}
	if not d.has("conversion"):
		return c
	var v: Variant = d["conversion"]
	if not v is Dictionary:
		return _mal("conversion: debe ser un objeto { }")
	var claves: Array = v.keys()
	claves.sort()
	for k in claves:
		if not str(k) in PARTES:
			return _mal("conversion: tiene una parte desconocida '%s' (hay: %s)" % [k, ", ".join(PARTES)])
	if v.has("avatares"):
		if not v["avatares"] is bool:
			return _mal("conversion: 'avatares' debe ser true o false")
		c["avatares"] = v["avatares"]
	if v.has("nivel"):
		var f := Formula.compilar(v["nivel"])
		if not f["ok"]:
			return _mal("conversion: 'nivel': " + str(f["motivo"]))
		for nombre in f["variables"]:
			if nombre != "nivel":
				return _mal("conversion: 'nivel' solo puede usar la variable 'nivel' (usa '%s')" % nombre)
		c["nivel"] = f["arbol"]
	if v.has("objetos"):
		var o: Variant = v["objetos"]
		if not o is Dictionary:
			return _mal("conversion: 'objetos' debe ser un objeto { \"de otro mundo\": \"de este mundo\" }")
		if o.size() > MAX_OBJETOS:
			return _mal("conversion: 'objetos' tiene más de %d equivalencias" % MAX_OBJETOS)
		var ajenos: Array = o.keys()
		ajenos.sort()
		for ajeno in ajenos:
			if not _re_nombre.search(str(ajeno)):
				return _mal("conversion: el objeto '%s' no tiene un nombre válido (minúsculas, números y _)" % ajeno)
			if catalogo.has(ajeno):
				return _mal("conversion: el objeto '%s' ya existe en este mundo (no hace falta convertirlo)" % ajeno)
			var local := str(o[ajeno]) if o[ajeno] is String else ""
			if not catalogo.has(local):
				return _mal("conversion: '%s' se convierte en '%s', que no es un objeto de este mundo" % [ajeno, local])
			c["objetos"].append([str(ajeno), local])
	return c


## El nivel con que cuenta en este mundo un personaje de nivel universal `n` (de 1 a 1000).
static func nivel(c: Dictionary, n: int) -> int:
	if c.get("nivel") == null:
		return n
	var v := Formula.evaluar(c["nivel"], {"nivel": float(n)})
	return clampi(roundi(v), 1, MAX_NIVEL) if is_finite(v) else n


## Las equivalencias entran al catálogo: un objeto de otro mundo funciona aquí como su equivalente (`equivale_a`).
static func ampliar(c: Dictionary, catalogo: Dictionary) -> void:
	for par in c.get("objetos", []):
		if catalogo.get(par[1]) is Dictionary:
			var def: Dictionary = catalogo[par[1]].duplicate(true)
			def["equivale_a"] = par[1]
			catalogo[par[0]] = def
