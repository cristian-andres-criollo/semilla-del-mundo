extends RefCounted
## La partida de un mundo (especificacion/partida.md): equipos, rondas y la pantalla del juego (HUD).
## Aquí está lo que comparten el servidor y el cliente: la revisión del .seed (los mismos errores que
## servidor/cardinal/src/partida.rs; casos en especificacion/casos_partida.json), a qué equipo va
## quien entra, quién gana y cómo se rellena un texto del HUD.

const CLAVES := ["equipos", "hud", "rondas"]
const LUGARES := ["arriba_izquierda", "arriba", "arriba_derecha", "abajo_izquierda", "abajo", "abajo_derecha"]
const TAMANOS := ["chico", "normal", "grande"]
const MARCAS := ["puntos", "equipo", "puntos_equipo", "ronda", "tiempo", "jugadores"]
const MAX_HUD := 12
const MAX_TABLA := 20


## "" si `partida` está bien (o no está); si no, el primer problema.
static func validar(d: Dictionary) -> String:
	if not d.has("partida"):
		return ""
	var p: Variant = d["partida"]
	if not p is Dictionary:
		return "'partida' debe ser un objeto { }"
	var claves: Array = p.keys()
	claves.sort()
	for k in claves:
		if not str(k) in CLAVES:
			return "'partida' no tiene '%s' (hay: %s)" % [k, ", ".join(CLAVES)]
	var ids := {}
	if p.has("equipos"):
		var eq: Variant = p["equipos"]
		if not eq is Array or eq.size() < 2 or eq.size() > 8:
			return "'partida.equipos' debe ser una lista de 2 a 8 equipos"
		for i in eq.size():
			var e: Variant = eq[i]
			if not e is Dictionary or not _id_valido(e.get("id")) or not e.get("nombre") is String \
					or str(e["nombre"]).strip_edges() == "" or str(e["nombre"]).length() > 30:
				return "el equipo %d necesita 'id' (letras minúsculas, números o _, hasta 24) y 'nombre' (hasta 30 letras)" % i
			if e.has("color") and not _color_valido(e["color"]):
				return "el color del equipo '%s' debe ser \"#rrggbb\"" % e["id"]
			if ids.has(e["id"]):
				return "hay dos equipos con el id '%s'" % e["id"]
			ids[e["id"]] = true
	if p.has("rondas"):
		var r: Variant = p["rondas"]
		if not r is Dictionary:
			return "'partida.rondas' debe ser un objeto { }"
		if r.has("duracion") and not (_es_num(r["duracion"]) and (float(r["duracion"]) == 0.0 or (float(r["duracion"]) >= 10.0 and float(r["duracion"]) <= 3600.0))):
			return "'rondas.duracion' debe ser 0 (sin tiempo) o de 10 a 3600 segundos"
		if r.has("puntos_para_ganar") and not _entre(r["puntos_para_ganar"], 0, 100000):
			return "'rondas.puntos_para_ganar' debe estar entre 0 y 100000"
		if r.has("espera") and not _entre(r["espera"], 1, 120):
			return "'rondas.espera' debe estar entre 1 y 120 segundos"
		if r.has("reiniciar") and not r["reiniciar"] is bool:
			return "'rondas.reiniciar' debe ser true o false"
	if p.has("hud"):
		var hud: Variant = p["hud"]
		if not hud is Array or hud.size() > MAX_HUD:
			return "'partida.hud' debe ser una lista de hasta %d elementos" % MAX_HUD
		var variables: Variant = d.get("variables", {})
		for i in hud.size():
			var h: Variant = hud[i]
			var con_texto: bool = h is Dictionary and h.get("texto") is String and str(h["texto"]).length() <= 80
			if not h is Dictionary or not (con_texto or h.get("marcador") == true):
				return "el elemento %d del hud necesita 'texto' (hasta 80 letras) o \"marcador\": true" % i
			if h.has("lugar") and not str(h["lugar"]) in LUGARES:
				return "el 'lugar' del elemento %d del hud debe ser uno de: %s" % [i, ", ".join(LUGARES)]
			if h.has("tamano") and not str(h["tamano"]) in TAMANOS:
				return "el 'tamano' del elemento %d del hud debe ser chico, normal o grande" % i
			if con_texto:
				for m in marcas(h["texto"]):
					if m.begins_with("equipo."):
						if not ids.has(m.substr(7)):
							return "el texto del elemento %d del hud usa el equipo '%s', que no está en 'equipos'" % [i, m.substr(7)]
					elif m.begins_with("mundo."):
						if not (variables is Dictionary and variables.has(m.substr(6))):
							return "el texto del elemento %d del hud usa la variable '%s', que no está en 'variables'" % [i, m.substr(6)]
					elif not m in MARCAS:
						return "el texto del elemento %d del hud usa '{%s}', que no existe" % [i, m]
	return ""


## Las marcas `{…}` de un texto, en orden (lo que está entre llaves sin otras llaves adentro).
static func marcas(texto: String) -> PackedStringArray:
	var salida := PackedStringArray()
	var re := RegEx.create_from_string("\\{([^{}]*)\\}")
	for m in re.search_all(texto):
		salida.append(m.get_string(1))
	return salida


## Las variables del mundo que muestra el HUD (las que el servidor manda en `partida`).
static func variables_del_hud(d: Dictionary) -> PackedStringArray:
	var salida := PackedStringArray()
	var p: Variant = d.get("partida", {})
	for h in (p.get("hud", []) if p is Dictionary else []):
		if h is Dictionary and h.get("texto") is String:
			for m in marcas(h["texto"]):
				if m.begins_with("mundo.") and not m.substr(6) in salida:
					salida.append(m.substr(6))
	return salida


## El equipo para quien entra: el que tiene menos jugadores (si empatan, el primero). "" sin equipos.
static func reparto(equipos: Array, conteo: Dictionary) -> String:
	var mejor := ""
	var menos := 1 << 30
	for e in equipos:
		var n := int(conteo.get(e, 0))
		if n < menos:
			menos = n
			mejor = str(e)
	return mejor


## Quién va primero en {id o nombre: puntos}: su clave, o "empate" si hay empate arriba (o nadie).
static func ganador(puntos: Dictionary) -> String:
	var mejor := ""
	var max_p := -INF
	var empate := true
	for k in puntos:
		var v := float(puntos[k])
		if v > max_p:
			max_p = v
			mejor = str(k)
			empate = false
		elif v == max_p:
			empate = true
	return "empate" if empate or mejor == "" else mejor


## Rellena un texto del HUD con {marca: valor}. `tiempo` (segundos, -1 = sin tiempo) se muestra m:ss.
static func rellenar(texto: String, valores: Dictionary) -> String:
	var re := RegEx.create_from_string("\\{([^{}]*)\\}")
	var salida := ""
	var desde := 0
	for m in re.search_all(texto):
		salida += texto.substr(desde, m.get_start() - desde)
		var clave := m.get_string(1)
		var v: Variant = valores.get(clave, "")
		if clave == "tiempo":
			var s := float(v) if (v is int or v is float) else -1.0
			salida += "—" if s < 0.0 else "%d:%02d" % [int(ceil(s)) / 60, int(ceil(s)) % 60]
		elif v is float and v == floor(v):
			salida += str(int(v))
		else:
			salida += str(v)
		desde = m.get_end()
	return salida + texto.substr(desde)


static func _id_valido(v: Variant) -> bool:
	if not v is String or v.length() < 1 or v.length() > 24:
		return false
	for c in v:
		if not ((c >= "a" and c <= "z") or (c >= "0" and c <= "9") or c == "_"):
			return false
	return true


static func _color_valido(v: Variant) -> bool:
	return v is String and v.length() == 7 and v.begins_with("#") and v.substr(1).is_valid_hex_number()


static func _es_num(v: Variant) -> bool:
	return (v is int or v is float) and not is_nan(float(v)) and not is_inf(float(v))


static func _entre(v: Variant, minimo: float, maximo: float) -> bool:
	return _es_num(v) and float(v) >= minimo and float(v) <= maximo
