extends RefCounted
## Retos del Cardinal (S27, especificacion/cardinal.md, sección 7): desafíos para todos los jugadores que el
## Cardinal inventa solo con lo que hay en el mundo, para el género que sea (cubos, entidades que se usan o se
## rompen, sensores, enemigos, puntos de la partida). La lista sale igual que en el Cardinal de Rust (retos.rs):
## casos compartidos en especificacion/casos_retos.json.

const DURACION_S := 300.0
const MAX_CANDIDATOS := 50


static func _reto(tipo: String, objetivo: String, cantidad: int, texto: String, premio: Dictionary) -> Dictionary:
	return {"tipo": tipo, "objetivo": objetivo, "cantidad": cantidad, "texto": texto, "premio": premio.duplicate(),
		"duracion": DURACION_S}


static func _nombre(def: Variant, id: String) -> String:
	return str(def.get("nombre", id)) if def is Dictionary and def.get("nombre") is String else id


## Los retos que tiene sentido proponer en este mundo, en un orden fijo.
static func candidatos(d: Dictionary) -> Array:
	var con_partida: bool = d.get("partida") is Dictionary
	var premio := {"puntos": 5} if con_partida else {"experiencia": 100}
	var r := []
	if con_partida:
		r.append(_reto("puntos", "", 5, "Consigue 5 puntos", premio))
	var v: Variant = d.get("voxeles")
	if v is Dictionary and v.get("editable", true) != false:
		r.append(_reto("romper_voxel", "", 10, "Rompe 10 cubos", premio))
		r.append(_reto("poner_voxel", "", 10, "Pon 10 cubos", premio))
	var tipos: Dictionary = d.get("tipos_entidad", {}) if d.get("tipos_entidad") is Dictionary else {}
	var cuantas := {}
	for e in d.get("entidades", []) if d.get("entidades") is Array else []:
		if e is Dictionary and e.get("tipo") is String:
			cuantas[e["tipo"]] = int(cuantas.get(e["tipo"], 0)) + 1
	var orden: Array = cuantas.keys()
	orden.sort()
	for t in orden:
		var def: Variant = tipos.get(t)
		if not def is Dictionary:
			continue
		var visible := _nombre(def, t)
		var comps: Dictionary = def.get("componentes", {}) if def.get("componentes") is Dictionary else {}
		if def.get("codigo") is Dictionary and def["codigo"].has("usar"):
			r.append(_reto("usar", t, 3, "Usa «%s» 3 veces" % visible, premio))
		var vida: Variant = comps.get("vida")
		if vida is Dictionary and (vida.get("max") is int or vida.get("max") is float) and float(vida["max"]) > 0.0:
			var k := mini(int(cuantas[t]), 3)
			r.append(_reto("romper", t, k, "Rompe %d «%s»" % [k, visible], premio))
		if comps.has("sensor"):
			r.append(_reto("llegar", t, 1, "Llega a «%s»" % visible, premio))
	var enemigos: Dictionary = d.get("tipos_enemigo", {}) if d.get("tipos_enemigo") is Dictionary else {}
	var presentes := []
	for e in d.get("enemigos", []) if d.get("enemigos") is Array else []:
		if e is Dictionary and e.get("tipo") is String and enemigos.has(e["tipo"]) and not presentes.has(e["tipo"]):
			presentes.append(e["tipo"])
	presentes.sort()
	for t in presentes:
		r.append(_reto("derrotar", t, 3, "Derrota 3 «%s»" % _nombre(enemigos[t], t), premio))
	return r.slice(0, MAX_CANDIDATOS)
