extends RefCounted
## Las reglas de juego de UN mundo (Fase F: la Semilla como motor).
##
## El motor no tiene reglas propias: cada .seed define las suyas en "reglas"
## (formato v2). Si un mundo no las define, se usan las de la plantilla de
## acción (vida, ataque y defensa), que es como funcionaban los mundos v1.
##
##   "reglas": {
##     "estadisticas": {                       qué tiene un personaje en este mundo
##       "vida":   {"nombre": "Vida", "base": 100, "por_nivel": 10},     (obligatoria)
##       "mana":   {"nombre": "Maná", "base": 30, "por_nivel": 5, "recurso": true, "regenera": 2},
##       "fuerza": {"nombre": "Fuerza", "formula": "8 + nivel * 2.5"}
##     },
##     "formulas": {
##       "danio": "max(1, atacante.fuerza - objetivo.defensa)",
##       "experiencia_para_subir": "20 * nivel"
##     },
##     "ataque_basico": {"alcance": 2.2, "espera": 0.5},
##     "movimiento":    {"velocidad": 6, "salto": 5},
##     "ranuras":       ["arma", "armadura"],   dónde se equipan los objetos
##     "habilidades":   { "bola_fuego": {...} }  (ver más abajo)
##   }
##
## LA CONVERSIÓN: el nivel del personaje es universal (viaja entre mundos);
## cada mundo decide qué significa ese nivel con sus fórmulas de estadísticas.
##
## Variables de las fórmulas de combate: atacante.X y objetivo.X, donde X es
## una estadística (su valor máximo con equipo), X_actual para los recursos
## (vida_actual, mana_actual...) o "nivel".

const Formula = preload("res://core/formula.gd")

const MAX_ESTADISTICAS := 12
const MAX_HABILIDADES := 8
const MAX_RANURAS := 8
const TIPOS_HABILIDAD := ["area", "enemigo", "propio"]

## La plantilla de acción: lo que usan los mundos que no definen reglas.
const PREDETERMINADAS := {
	"estadisticas": {
		"vida": {"nombre": "Vida", "base": 100, "por_nivel": 10},
		"ataque": {"nombre": "Ataque", "base": 10, "por_nivel": 2},
		"defensa": {"nombre": "Defensa", "base": 2, "por_nivel": 1},
	},
	"formulas": {
		"danio": "max(1, atacante.ataque - objetivo.defensa + aleatorio(-1, 2))",
		"experiencia_para_subir": "20 * nivel",
	},
	"ataque_basico": {"alcance": 2.2, "espera": 0.5},
	"movimiento": {"velocidad": 6.0, "salto": 5.0},
	"ranuras": ["arma", "armadura"],
	"habilidades": {},
}

static var _regex_id := RegEx.create_from_string("^[a-z_][a-z0-9_]{0,19}$")
static var _cache := {}  # texto JSON de las reglas -> reglas compiladas (ver compartidas)

var definicion := {}           # las reglas completas (con lo que faltaba rellenado)
var error := ""                # "" si son válidas
var _ids: Array = []           # estadísticas, en orden
var _stat := {}                # id -> {nombre, recurso, regenera, maximo, arbol}
var _danio: Array = []
var _exp: Array = []
var _habilidades := {}         # id -> definición con fórmulas compiladas


## Reglas de un mundo (diccionario del .seed). Mira "error" antes de usarlas.
static func desde_mundo(datos: Dictionary) -> RefCounted:
	var r := new()
	r._preparar(datos)
	return r


## Como desde_mundo, pero reutiliza las reglas ya compiladas si son las mismas
## (cada jugador y enemigo trae las reglas de su mundo; se compilan una vez).
static func compartidas(datos: Dictionary) -> RefCounted:
	var clave := JSON.stringify(datos)
	if not _cache.has(clave):
		if _cache.size() > 16:
			_cache.clear()
		_cache[clave] = desde_mundo(datos)
	return _cache[clave]


## "" si las reglas del mundo son válidas, o el problema explicado.
static func validar(datos: Dictionary) -> String:
	return desde_mundo(datos).error


func _preparar(datos: Dictionary) -> void:
	var propias: Variant = datos.get("reglas", {})
	if not propias is Dictionary:
		error = "'reglas' debe ser un objeto { }"
		return
	definicion = PREDETERMINADAS.duplicate(true)
	# Mundos v1: "jugador" con base y "por_nivel" de vida, ataque y defensa.
	var jugador: Variant = datos.get("jugador", {})
	if jugador is Dictionary and not propias.has("estadisticas"):
		var crecimiento: Variant = jugador.get("por_nivel", {})
		for id in ["vida", "ataque", "defensa"]:
			var e: Dictionary = definicion["estadisticas"][id]
			if jugador.has(id):
				e["base"] = jugador[id]
			if crecimiento is Dictionary and crecimiento.has(id):
				e["por_nivel"] = crecimiento[id]
	for clave in propias:
		if not PREDETERMINADAS.has(clave):
			error = "'reglas' no conoce '%s' (sí: %s)" % [clave, ", ".join(PREDETERMINADAS.keys())]
			return
		if propias[clave] is Dictionary and PREDETERMINADAS[clave] is Dictionary and clave != "estadisticas" and clave != "habilidades":
			definicion[clave] = (definicion[clave] as Dictionary).merged(propias[clave], true)
		else:
			definicion[clave] = propias[clave]
	error = _compilar()


func _compilar() -> String:
	# Estadísticas.
	var stats: Variant = definicion["estadisticas"]
	if not stats is Dictionary or stats.is_empty():
		return "'reglas.estadisticas' debe ser un objeto con al menos 'vida'"
	if not stats.has("vida"):
		return "'reglas.estadisticas' necesita 'vida' (sin vida no hay combate)"
	if stats.size() > MAX_ESTADISTICAS:
		return "demasiadas estadísticas (%d, máximo %d)" % [stats.size(), MAX_ESTADISTICAS]
	for id in stats:
		if not _regex_id.search(str(id)):
			return "la estadística '%s' debe usar minúsculas, números o _ (máximo 20)" % id
		var e: Variant = stats[id]
		if not e is Dictionary:
			return "la estadística '%s' debe ser un objeto { }" % id
		var texto_formula: Variant = e.get("formula", "%s + (nivel - 1) * %s" % [
			_numero(e.get("base", 0)), _numero(e.get("por_nivel", 0))])
		var c := Formula.compilar(texto_formula)
		if not c["ok"]:
			return "estadística '%s': %s" % [id, c["motivo"]]
		for v in c["variables"]:
			if v != "nivel":
				return "estadística '%s': solo puede usar 'nivel' (usa '%s')" % [id, v]
		_ids.append(str(id))
		_stat[str(id)] = {
			"nombre": str(e.get("nombre", str(id).capitalize())).left(24),
			"recurso": id == "vida" or bool(e.get("recurso", false)),
			"regenera": maxf(0.0, float(e.get("regenera", 0.0))),
			"maximo": float(e.get("maximo", 1.0e6)),
			"arbol": c["arbol"],
		}
	var permitidas := ["atacante.nivel", "objetivo.nivel"]
	for id in _ids:
		for quien in ["atacante.", "objetivo."]:
			permitidas.append(quien + id)
			if _stat[id]["recurso"]:
				permitidas.append(quien + id + "_actual")

	# Fórmulas de combate y de experiencia.
	var formulas: Variant = definicion["formulas"]
	if not formulas is Dictionary:
		return "'reglas.formulas' debe ser un objeto { }"
	for clave in formulas:
		if not clave in ["danio", "experiencia_para_subir"]:
			return "'reglas.formulas' no conoce '%s' (sí: danio, experiencia_para_subir)" % clave
	var r: Variant = _compilar_con(formulas.get("danio"), permitidas, "fórmula 'danio'")
	if r is String:
		return r
	_danio = r
	r = _compilar_con(formulas.get("experiencia_para_subir"), ["nivel"], "fórmula 'experiencia_para_subir'")
	if r is String:
		return r
	_exp = r

	# Ataque básico y movimiento: números en rangos razonables.
	for clave in ["ataque_basico", "movimiento"]:
		if not definicion[clave] is Dictionary:
			return "'reglas.%s' debe ser un objeto { }" % clave
	var problema := _rango("ataque_basico", "alcance", 0.5, 30.0)
	problema += _rango("ataque_basico", "espera", 0.1, 10.0)
	problema += _rango("movimiento", "velocidad", 0.5, 40.0)
	problema += _rango("movimiento", "salto", 0.0, 30.0)
	if problema != "":
		return problema

	# Ranuras de equipo.
	var ranuras: Variant = definicion["ranuras"]
	if not ranuras is Array or ranuras.size() > MAX_RANURAS:
		return "'reglas.ranuras' debe ser una lista de hasta %d nombres" % MAX_RANURAS
	for ranura in ranuras:
		if not ranura is String or not _regex_id.search(ranura) or ranura == "consumible":
			return "la ranura '%s' no es válida (minúsculas, números o _; no puede llamarse 'consumible')" % ranura

	# Habilidades.
	var habilidades: Variant = definicion["habilidades"]
	if not habilidades is Dictionary or habilidades.size() > MAX_HABILIDADES:
		return "'reglas.habilidades' debe ser un objeto con hasta %d habilidades" % MAX_HABILIDADES
	var teclas_usadas := {}
	var siguiente_tecla := 2
	for id in habilidades:
		var h: Variant = habilidades[id]
		if not _regex_id.search(str(id)) or not h is Dictionary:
			return "la habilidad '%s' debe tener un nombre en minúsculas y ser un objeto { }" % id
		var tipo := str(h.get("objetivo", "enemigo"))
		if not tipo in TIPOS_HABILIDAD:
			return "habilidad '%s': 'objetivo' debe ser uno de %s" % [id, ", ".join(TIPOS_HABILIDAD)]
		var tecla := int(h.get("tecla", siguiente_tecla))
		if tecla < 2 or tecla > 9 or teclas_usadas.has(tecla):
			return "habilidad '%s': 'tecla' debe ser un número del 2 al 9 que no use otra habilidad" % id
		teclas_usadas[tecla] = true
		siguiente_tecla = tecla + 1
		var coste: Variant = h.get("coste", {})
		if not coste is Dictionary:
			return "habilidad '%s': 'coste' debe ser un objeto { }" % id
		for recurso in coste:
			if not _stat.has(recurso) or not _stat[recurso]["recurso"]:
				return "habilidad '%s': el coste usa '%s', que no es un recurso (añade \"recurso\": true a esa estadística)" % [id, recurso]
		var compilada := {
			"nombre": str(h.get("nombre", str(id).capitalize())).left(32),
			"objetivo": tipo,
			"tecla": tecla,
			"coste": coste,
			"espera": clampf(float(h.get("espera", 1.0)), 0.1, 600.0),
			"alcance": clampf(float(h.get("alcance", 3.0)), 0.5, 40.0),
			"nivel_minimo": maxi(1, int(h.get("nivel_minimo", 1))),
			"color": str(h.get("color", "#80c0ff")),
		}
		if tipo == "propio":
			var restaura: Variant = h.get("restaura", {})
			if not restaura is Dictionary or restaura.is_empty():
				return "habilidad '%s': una habilidad sobre uno mismo necesita 'restaura': {recurso: fórmula}" % id
			var arboles := {}
			for recurso in restaura:
				if not _stat.has(recurso) or not _stat[recurso]["recurso"]:
					return "habilidad '%s': 'restaura' usa '%s', que no es un recurso" % [id, recurso]
				r = _compilar_con(restaura[recurso], permitidas, "habilidad '%s'" % id)
				if r is String:
					return r
				arboles[recurso] = r
			compilada["restaura"] = arboles
		else:
			r = _compilar_con(h.get("danio", definicion["formulas"]["danio"]), permitidas, "habilidad '%s'" % id)
			if r is String:
				return r
			compilada["danio"] = r
		_habilidades[str(id)] = compilada
	return ""


func _compilar_con(texto: Variant, permitidas: Array, donde: String) -> Variant:
	var c := Formula.compilar(texto)
	if not c["ok"]:
		return "%s: %s" % [donde, c["motivo"]]
	for v in c["variables"]:
		if not v in permitidas:
			return "%s: no existe la variable '%s' (se puede usar: %s)" % [donde, v, ", ".join(permitidas)]
	return c["arbol"]


func _rango(seccion: String, clave: String, minimo: float, maximo: float) -> String:
	var v: Variant = definicion[seccion].get(clave)
	if not (v is int or v is float) or v < minimo or v > maximo:
		return "'reglas.%s.%s' debe ser un número entre %s y %s" % [seccion, clave, minimo, maximo]
	return ""


static func _numero(v: Variant) -> String:
	return str(float(v)) if (v is int or v is float) else "0"


# --- Consultas -------------------------------------------------------------------

## Estadísticas del mundo, en el orden en que se definieron.
func estadisticas() -> Array:
	return _ids


func nombre(id: String) -> String:
	return _stat[id]["nombre"] if _stat.has(id) else id


func es_recurso(id: String) -> bool:
	return _stat.has(id) and _stat[id]["recurso"]


## Cuánto se recupera por segundo (solo recursos).
func regenera(id: String) -> float:
	return _stat[id]["regenera"] if _stat.has(id) else 0.0


## LA CONVERSIÓN: valor de cada estadística para un nivel universal (sin equipo).
func stats_para_nivel(nivel: int) -> Dictionary:
	var resultado := {}
	for id in _ids:
		var v := Formula.evaluar(_stat[id]["arbol"], {"nivel": nivel})
		resultado[id] = clampi(roundi(v), 1 if id == "vida" else 0, int(_stat[id]["maximo"]))
	return resultado


## Daño de un golpe. atacante y objetivo: variables_combate() de cada uno.
func danio(atacante: Dictionary, objetivo: Dictionary, arbol: Array = []) -> int:
	return maxi(0, roundi(Formula.evaluar(arbol if not arbol.is_empty() else _danio, _juntar(atacante, objetivo))))


func exp_para_subir(nivel: int) -> int:
	return maxi(1, roundi(Formula.evaluar(_exp, {"nivel": nivel})))


func alcance_ataque() -> float:
	return float(definicion["ataque_basico"]["alcance"])


func espera_ataque_ms() -> int:
	return int(float(definicion["ataque_basico"]["espera"]) * 1000.0)


func velocidad() -> float:
	return float(definicion["movimiento"]["velocidad"])


func salto() -> float:
	return float(definicion["movimiento"]["salto"])


func ranuras() -> Array:
	return definicion["ranuras"]


## id -> {nombre, objetivo, tecla, coste, espera, alcance, nivel_minimo, color, danio | restaura}
func habilidades() -> Dictionary:
	return _habilidades


## Cuánto restaura una habilidad sobre uno mismo: {recurso: cantidad}.
func restauracion(id: String, atacante: Dictionary) -> Dictionary:
	var resultado := {}
	var arboles: Dictionary = _habilidades[id].get("restaura", {})
	for recurso in arboles:
		resultado[recurso] = maxi(0, roundi(Formula.evaluar(arboles[recurso], _juntar(atacante, {}))))
	return resultado


## Bonos que da un objeto equipado: {estadística: cantidad}. Vale "bonos": {...}
## o, como en los mundos v1, una clave con el nombre de la estadística ("ataque": 3).
func bonos(objeto: Dictionary) -> Dictionary:
	var resultado := {}
	var explicitos: Variant = objeto.get("bonos", {})
	for id in _ids:
		var v: Variant = explicitos.get(id) if explicitos is Dictionary else null
		if v == null:
			v = objeto.get(id)
		if v is int or v is float:
			resultado[id] = int(v)
	return resultado


## Lo que restaura un consumible: {recurso: cantidad}. Vale "restaura": {...}
## o "cura": N (vida), como en los mundos v1.
func restaura(objeto: Dictionary) -> Dictionary:
	var resultado := {}
	var explicitos: Variant = objeto.get("restaura", {})
	if explicitos is Dictionary:
		for id in explicitos:
			if es_recurso(str(id)) and (explicitos[id] is int or explicitos[id] is float):
				resultado[str(id)] = int(explicitos[id])
	if objeto.has("cura") and not resultado.has("vida"):
		resultado["vida"] = int(objeto["cura"])
	return resultado


static func _juntar(atacante: Dictionary, objetivo: Dictionary) -> Dictionary:
	var v := {}
	for k in atacante:
		v["atacante." + str(k)] = atacante[k]
	for k in objetivo:
		v["objetivo." + str(k)] = objetivo[k]
	return v
