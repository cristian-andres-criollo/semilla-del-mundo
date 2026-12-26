extends RefCounted
## Misiones de Cardinal. Las decisiones (aceptar, progreso, entregar, recompensa)
## ocurren SOLO en el servidor; el cliente solo pide "hablar con este NPC".
##
## Tipos de misión (en el .seed → "misiones"):
##   derrotar:   "objetivo" es un tipo de enemigo; cuenta las derrotas.
##   recolectar: "objetivo" es un objeto; al entregar, se quitan del inventario.
##
## El estado se guarda en el personaje (Nexus) con la clave "mundo/mision",
## así misiones de mundos distintos nunca se mezclan:
##   { "estado": "activa", "progreso": 2 }  o  { "estado": "completada" }

const Objetos = preload("res://core/objetos.gd")

const TIPOS := ["derrotar", "recolectar"]


static func clave(id_mundo: String, id_mision: String) -> String:
	return id_mundo + "/" + id_mision


# --- Validación del .seed ----------------------------------------------------

## Devuelve "" si "misiones" y "npcs" del mundo son válidos, o el problema.
static func validar(d: Dictionary, catalogo: Dictionary) -> String:
	var misiones: Variant = d.get("misiones", {})
	if not misiones is Dictionary:
		return "'misiones' debe ser un objeto { }"
	var tipos_enemigo: Variant = d.get("tipos_enemigo", {})
	for id in misiones:
		var m: Variant = misiones[id]
		if not m is Dictionary:
			return "la misión '%s' debe ser un objeto { }" % id
		var tipo := str(m.get("tipo", ""))
		if not tipo in TIPOS:
			return "la misión '%s' necesita 'tipo': derrotar o recolectar" % id
		var objetivo := str(m.get("objetivo", ""))
		if tipo == "derrotar" and not (tipos_enemigo is Dictionary and tipos_enemigo.has(objetivo)):
			return "la misión '%s' pide derrotar '%s', que no está en 'tipos_enemigo'" % [id, objetivo]
		if tipo == "recolectar" and not catalogo.has(objetivo):
			return "la misión '%s' pide el objeto '%s', que no existe" % [id, objetivo]
		if int(m.get("cantidad", 1)) < 1:
			return "la misión '%s' necesita una 'cantidad' de al menos 1" % id
		var recompensa: Variant = m.get("recompensa", {})
		if not recompensa is Dictionary:
			return "la 'recompensa' de '%s' debe ser un objeto { }" % id
		var objetos: Variant = recompensa.get("objetos", {})
		if not objetos is Dictionary:
			return "los 'objetos' de la recompensa de '%s' deben ser { \"pocion\": 2 }" % id
		for o in objetos:
			if not catalogo.has(str(o)):
				return "la recompensa de '%s' usa el objeto '%s', que no existe" % [id, o]

	var npcs: Variant = d.get("npcs", [])
	if not npcs is Array:
		return "'npcs' debe ser una lista [ ]"
	var vistos := {}
	for i in npcs.size():
		var n: Variant = npcs[i]
		if not n is Dictionary or str(n.get("id", "")) == "" or not _es_v3(n.get("pos")):
			return "el NPC %d necesita 'id' y 'pos' como [x, y, z]" % i
		var id_npc := str(n["id"])
		if vistos.has(id_npc):
			return "hay dos NPC con el id '%s'" % id_npc
		vistos[id_npc] = true
		var ofrece: Variant = n.get("misiones", [])
		if not ofrece is Array:
			return "las 'misiones' del NPC '%s' deben ser una lista [ ]" % id_npc
		for mid in ofrece:
			if not misiones.has(str(mid)):
				return "el NPC '%s' ofrece la misión '%s', que no está en 'misiones'" % [id_npc, mid]
	return ""


static func _es_v3(v: Variant) -> bool:
	if not v is Array or v.size() != 3:
		return false
	for x in v:
		if not (x is float or x is int):
			return false
	return true


# --- Lógica (servidor) -------------------------------------------------------

## Cuánto lleva el jugador de una misión activa.
static func progreso(jugador: Node, def: Dictionary, estado: Dictionary) -> int:
	var cantidad := int(def.get("cantidad", 1))
	if str(def.get("tipo")) == "recolectar":
		return mini(int(jugador.inventario.get(str(def.get("objetivo")), 0)), cantidad)
	return mini(int(estado.get("progreso", 0)), cantidad)


## El jugador habla con un NPC: acepta, informa del progreso o entrega la
## primera misión no terminada que ofrece ese NPC. Devuelve el texto a mostrar.
## Con `encargos` (cardinal/encargos.gd), los encargos del Cardinal se ofrecen
## después de las misiones propias del NPC, y nadie repite uno que ya entregó.
static func hablar(jugador: Node, npc: Dictionary, defs: Dictionary, catalogo: Dictionary, id_mundo: String, encargos: Object = null) -> String:
	for mid in npc.get("misiones", []):
		if not defs.has(str(mid)):
			continue
		var def: Dictionary = defs[str(mid)]
		var k := clave(id_mundo, str(mid))
		var estado: Dictionary = jugador.misiones.get(k, {})
		var nombre := str(def.get("nombre", mid))
		var cantidad := int(def.get("cantidad", 1))
		var es_encargo: bool = encargos != null and encargos.es_encargo(str(mid))
		if es_encargo and encargos.hecho(jugador.nombre, str(mid)):
			continue
		if estado.is_empty() and es_encargo:
			# Las misiones propias del NPC ya están hechas: se despide y ofrece un encargo del Cardinal.
			_poner_estado(jugador, k, {"estado": "activa", "progreso": 0})
			print("[Cardinal] %s aceptó el encargo '%s'." % [jugador.nombre, nombre])
			return "%s\nNuevo encargo: %s\n%s" % [npc.get("despedida", "Gracias por todo, viajero."), nombre, def.get("descripcion", "")]
		if estado.is_empty():
			_poner_estado(jugador, k, {"estado": "activa", "progreso": 0})
			print("[Cardinal] %s aceptó la misión '%s'." % [jugador.nombre, nombre])
			return "Nueva misión: %s\n%s" % [nombre, def.get("descripcion", "")]
		if estado.get("estado") == "activa":
			var hecho := progreso(jugador, def, estado)
			if hecho < cantidad:
				return "%s: %d/%d\n%s" % [nombre, hecho, cantidad, def.get("descripcion", "")]
			var texto := _entregar(jugador, def, k, catalogo)
			if es_encargo:
				encargos.marcar_hecho(jugador.nombre, str(mid))
				# Queda «completado» (sin «!» sobre el NPC); se borra cuando el Cardinal lo retira.
				_poner_estado(jugador, k, {"estado": "completada"})
			return texto
	return str(npc.get("despedida", "Gracias por todo, viajero."))


## Solo lectura (para la IA): cómo van las misiones de este NPC con el jugador.
## No cambia nada; aceptar y entregar siguen ocurriendo solo en hablar().
static func resumen(jugador: Node, npc: Dictionary, defs: Dictionary, id_mundo: String) -> String:
	var lineas: PackedStringArray = []
	for mid in npc.get("misiones", []):
		var def: Dictionary = defs.get(str(mid), {})
		var estado: Dictionary = jugador.misiones.get(clave(id_mundo, str(mid)), {})
		var nombre := "«%s» (%s)" % [def.get("nombre", mid), def.get("descripcion", "")]
		var cantidad := int(def.get("cantidad", 1))
		if estado.is_empty():
			lineas.append("- %s: aún no se la has encargado." % nombre)
		elif estado.get("estado") == "activa":
			var hecho := progreso(jugador, def, estado)
			if hecho >= cantidad:
				lineas.append("- %s: ya la cumplió y debe entregártela." % nombre)
			else:
				lineas.append("- %s: la está haciendo, lleva %d de %d." % [nombre, hecho, cantidad])
		else:
			lineas.append("- %s: ya la completó." % nombre)
	if lineas.is_empty():
		return "No tienes misiones para el aventurero."
	return "\n".join(lineas)


static func _entregar(jugador: Node, def: Dictionary, k: String, catalogo: Dictionary) -> String:
	var nombre := str(def.get("nombre", k))
	if str(def.get("tipo")) == "recolectar":
		jugador.quitar_objeto(str(def["objetivo"]), int(def.get("cantidad", 1)))
	var partes: PackedStringArray = []
	var recompensa: Dictionary = def.get("recompensa", {})
	var objetos: Dictionary = recompensa.get("objetos", {})
	for o in objetos:
		jugador.dar_objeto(str(o), int(objetos[o]))
		partes.append("%d × %s" % [int(objetos[o]), Objetos.nombre(catalogo, str(o))])
	var experiencia := int(recompensa.get("experiencia", 0))
	if experiencia > 0:
		jugador.ganar_experiencia(experiencia)
		partes.append("%d EXP" % experiencia)
	if def.get("repetible", false):
		var sin_mision: Dictionary = jugador.misiones.duplicate()
		sin_mision.erase(k)
		jugador.misiones = sin_mision
	else:
		_poner_estado(jugador, k, {"estado": "completada"})
	print("[Cardinal] %s completó la misión '%s'." % [jugador.nombre, nombre])
	return "¡Misión completada: %s!\nRecompensa: %s" % [
		nombre, ", ".join(partes) if not partes.is_empty() else "la gratitud del pueblo"]


## Un jugador derrotó a un enemigo: avanza sus misiones de "derrotar" de ese tipo.
static func registrar_derrota(jugador: Node, tipo_enemigo: String, defs: Dictionary, id_mundo: String) -> void:
	for mid in defs:
		var def: Dictionary = defs[mid]
		if str(def.get("tipo")) != "derrotar" or str(def.get("objetivo")) != tipo_enemigo:
			continue
		var k := clave(id_mundo, str(mid))
		var estado: Dictionary = jugador.misiones.get(k, {})
		if estado.get("estado") != "activa":
			continue
		var cantidad := int(def.get("cantidad", 1))
		var antes := int(estado.get("progreso", 0))
		var ahora := mini(antes + 1, cantidad)
		if ahora == antes:
			continue
		_poner_estado(jugador, k, {"estado": "activa", "progreso": ahora})
		var nombre := str(def.get("nombre", mid))
		jugador.mostrar_texto.rpc("%s %d/%d" % [nombre, ahora, cantidad], Color(1.0, 0.85, 0.4))
		if ahora == cantidad:
			print("[Cardinal] %s cumplió el objetivo de '%s'. Puede entregarla." % [jugador.nombre, nombre])


## Siempre reemplaza el diccionario (no lo modifica) para que la red detecte el cambio.
static func _poner_estado(jugador: Node, k: String, estado: Dictionary) -> void:
	var nuevo: Dictionary = jugador.misiones.duplicate()
	nuevo[k] = estado
	jugador.misiones = nuevo
