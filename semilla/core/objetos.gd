extends RefCounted
## Catálogo de objetos de la Semilla.
##
## BASE son los objetos que TODOS los mundos entienden, así el inventario puede
## viajar entre mundos. Cada .seed puede, en "objetos":
##   - añadir objetos nuevos propios de ese mundo, y
##   - "convertir" objetos existentes cambiando sus valores
##     (por ejemplo, que la espada de hierro corte más en el desierto).
## Un objeto que un mundo no conoce se conserva en el inventario, pero ahí no sirve.

## "consumible" o una de las ranuras de equipo del mundo (reglas.ranuras;
## por defecto "arma" y "armadura").
const MAX_POR_OBJETO := 99

const BASE := {
	"pocion": {"nombre": "Poción", "tipo": "consumible", "cura": 40, "color": "#e04a6a"},
	"pocion_grande": {"nombre": "Poción grande", "tipo": "consumible", "cura": 120, "color": "#b02a8a"},
	"espada_madera": {"nombre": "Espada de madera", "tipo": "arma", "ataque": 3, "color": "#a07850"},
	"espada_hierro": {"nombre": "Espada de hierro", "tipo": "arma", "ataque": 7, "color": "#b8c0c8"},
	"armadura_cuero": {"nombre": "Armadura de cuero", "tipo": "armadura", "defensa": 3, "color": "#8a5a3a"},
	"armadura_hierro": {"nombre": "Armadura de hierro", "tipo": "armadura", "defensa": 6, "color": "#9aa4b0"},
}


## Catálogo válido en un mundo: la base más (y modificada por) los objetos del .seed.
static func catalogo(datos_mundo: Dictionary) -> Dictionary:
	var resultado := BASE.duplicate(true)
	var propios: Variant = datos_mundo.get("objetos", {})
	if propios is Dictionary:
		for id in propios:
			var base: Dictionary = resultado.get(id, {})
			resultado[id] = base.merged(propios[id], true)
	return resultado


## Devuelve "" si la definición de un objeto es válida, o el problema.
## ranuras: dónde se equipan los objetos en este mundo (Reglas.ranuras()).
static func validar(id: String, def: Variant, ranuras: Array = ["arma", "armadura"]) -> String:
	if not def is Dictionary:
		return "el objeto '%s' debe ser un objeto { }" % id
	var tipos := ["consumible"] + ranuras
	if not str(def.get("tipo", "")) in tipos:
		return "el objeto '%s' necesita 'tipo': uno de %s" % [id, ", ".join(tipos)]
	for clave in ["bonos", "restaura"]:
		if def.has(clave) and not def[clave] is Dictionary:
			return "'%s' del objeto '%s' debe ser un objeto { }" % [clave, id]
	return ""


static func nombre(catalogo_mundo: Dictionary, id: String) -> String:
	return str(catalogo_mundo.get(id, {}).get("nombre", id))
