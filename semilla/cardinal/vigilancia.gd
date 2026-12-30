extends RefCounted
## Vigilancia: el «segundo núcleo» del Cardinal (especificacion/cardinal.md, sección 2). Una vez
## por segundo revisa que el estado del mundo cumpla las reglas y corrige lo que no, con los
## mismos criterios y textos que el Cardinal de Rust (revisar_integridad en juego.rs).
##   - Jugadores: posición o velocidad imposibles, vida por encima del máximo, nivel o
##     experiencia negativos, recursos fuera de rango, cantidades imposibles en el inventario
##     y equipo que no está en el inventario.
##   - Enemigos: perdidos fuera de su zona (vuelven a su sitio) y vida por encima del máximo.

const LIMITE_MUNDO := 100000.0
const MAX_POR_OBJETO := 99


static func _fuera(p: Vector3) -> bool:
	return not (is_finite(p.x) and is_finite(p.y) and is_finite(p.z)) \
		or absf(p.x) > LIMITE_MUNDO or absf(p.y) > LIMITE_MUNDO or absf(p.z) > LIMITE_MUNDO


static func _imposible(v: Vector3) -> bool:
	return not (is_finite(v.x) and is_finite(v.y) and is_finite(v.z))


## Corrige a un jugador. Devuelve {arreglos: [texto], revivir: bool} (revivir lo hace quien llama:
## necesita el punto de aparición).
static func revisar_jugador(j: Node) -> Dictionary:
	var arreglos := []
	var revivir := false
	if _fuera(j.position):
		revivir = true
		arreglos.append("estaba en una posición imposible y volvió al punto de aparición")
	elif _imposible(j.velocity):
		j.velocity = Vector3.ZERO
		arreglos.append("tenía una velocidad imposible")
	if j.vida > j.vida_max:
		j.vida = j.vida_max
		arreglos.append("tenía más vida que su máximo")
	if j.nivel < 1 or j.experiencia < 0:
		j.nivel = maxi(j.nivel, 1)
		j.experiencia = maxi(j.experiencia, 0)
		arreglos.append("tenía un nivel o una experiencia negativos")
	var recursos: Dictionary = j.recursos.duplicate()
	for recurso in recursos:
		var actual := float(recursos[recurso])
		var maximo := int(j.stats.get(recurso, 0))
		if not is_finite(actual) or actual < 0.0 or int(actual) > maximo:
			recursos[recurso] = mini(int(maxf(actual, 0.0)) if is_finite(actual) else 0, maximo)
			arreglos.append("tenía %s fuera de rango" % recurso)
	if recursos != j.recursos:
		j.recursos = recursos
	var inventario: Dictionary = j.inventario.duplicate()
	for objeto in j.inventario:
		var cantidad := float(j.inventario[objeto])
		if not is_finite(cantidad) or cantidad < 1.0 or cantidad != floorf(cantidad):
			inventario.erase(objeto)
			arreglos.append("tenía una cantidad imposible de '%s'" % objeto)
		elif cantidad > MAX_POR_OBJETO:
			inventario[objeto] = MAX_POR_OBJETO
			arreglos.append("tenía más de %d '%s'" % [MAX_POR_OBJETO, objeto])
	if inventario != j.inventario:
		j.inventario = inventario
	var equipo: Dictionary = j.equipo.duplicate()
	for ranura in j.equipo:
		if not inventario.has(str(j.equipo[ranura])):
			equipo.erase(ranura)
			arreglos.append("llevaba equipado en '%s' algo que no tiene" % ranura)
	if equipo != j.equipo:
		j.equipo = equipo
		if j.has_method("_aplicar_reglas"):
			j._aplicar_reglas()   # sin ese equipo cambian sus estadísticas
	return {"arreglos": arreglos, "revivir": revivir}


## Corrige a un enemigo. Devuelve los arreglos hechos.
static func revisar_enemigo(e: Node, limite_caida: float) -> Array:
	var arreglos := []
	var perdido: bool = _fuera(e.position) or _imposible(e.velocity) or e.position.y < limite_caida \
		or e.position.distance_to(e.casa) > maxf(float(e.vision) * 6.0, 60.0)
	if perdido:
		e.position = e.casa
		e.velocity = Vector3.ZERO
		arreglos.append("se perdió fuera de su zona y volvió a su sitio")
	if e.vida > e.vida_max:
		e.vida = e.vida_max
		arreglos.append("tenía más vida que su máximo")
	return arreglos
