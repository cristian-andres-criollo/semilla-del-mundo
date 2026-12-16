extends RefCounted
## Encargos: misiones nuevas que el Cardinal crea solo con lo que ya hay en el
## mundo, para que los NPC siempre tengan algo que pedir. Es la misma lógica que
## servidor/cardinal/src/encargos.rs (y la parte de juego.rs que los gestiona).
##
## - Las **reglas** las pone el Cardinal: derrotar a un tipo de enemigo que vive
##   en el mundo o traer un objeto que sueltan esos enemigos, con cantidad y
##   recompensa calculadas de sus datos. Se revisan con Misiones.validar, igual
##   que las misiones del creador: nunca rompen el mundo.
## - El **texto** sale de una plantilla y, si la IA está activa, el NPC lo
##   reescribe con su voz. La IA nunca decide qué se pide ni cuánto se paga, y
##   su texto pasa por el filtro de la moderación.
##
## Se guardan en <carpeta del Cardinal>/encargos.json:
##   {"siguiente": n, "encargos": {mid: {npc, creado, definicion}}, "hechos": {mid: [nombres]}}

const Misiones = preload("res://cardinal/misiones.gd")

const MAX_POR_NPC := 2
const VIDA_S := 7200.0          # un encargo que nadie hace se retira a las 2 h
const MAX_EXPERIENCIA := 5000
const MAX_NOMBRE := 48
const MAX_DESCRIPCION := 160

var encargos := {}     # mid -> {"npc": id, "creado": unix}
var hechos := {}       # "nombre en minúsculas|mid" -> true (no se repite)
var siguiente := 1
var _carpeta := ""


func _init(carpeta := "") -> void:
	_carpeta = carpeta


func es_encargo(mid: String) -> bool:
	return encargos.has(mid)


func hecho(nombre: String, mid: String) -> bool:
	return hechos.has(nombre.to_lower() + "|" + mid)


func marcar_hecho(nombre: String, mid: String) -> void:
	if encargos.has(mid):
		hechos[nombre.to_lower() + "|" + mid] = true
		guardar({})


func de_npc(npc_id: String) -> int:
	var n := 0
	for mid in encargos:
		if encargos[mid]["npc"] == npc_id:
			n += 1
	return n


# --- Crear ---------------------------------------------------------------------

## Un encargo nuevo para un NPC: [id, definición], o [] si el mundo no tiene con qué.
static func crear(datos: Dictionary, catalogo: Dictionary, npc: Dictionary, n: int, r: RandomNumberGenerator) -> Array:
	var tipos: Variant = datos.get("tipos_enemigo")
	if not tipos is Dictionary or str(npc.get("id", "")) == "":
		return []
	var npc_id := str(npc["id"])
	var npc_nombre := str(npc.get("nombre", npc_id))
	# Solo enemigos que de verdad viven en el mundo (se pueden encontrar).
	var presentes: Array = []   # [[tipo, cuántos]]
	for e in datos.get("enemigos", []):
		if not e is Dictionary or not tipos.has(str(e.get("tipo", ""))):
			continue
		var t := str(e["tipo"])
		var visto := false
		for p in presentes:
			if p[0] == t:
				p[1] += 1
				visto = true
		if not visto:
			presentes.append([t, 1])
	if presentes.is_empty():
		return []
	var elegido: Array = presentes[r.randi_range(0, presentes.size() - 1)]
	var tipo: String = elegido[0]
	var cuantos: int = elegido[1]
	var def: Dictionary = tipos[tipo] if tipos[tipo] is Dictionary else {}
	var nombre_enemigo := str(def.get("nombre", tipo))
	var exp_enemigo := maxf(1.0, float(def.get("experiencia", 10.0)))
	# Objetos que suelta ese enemigo y existen en el catálogo.
	var botin: Array = []
	for b in def.get("botin", []):
		if not b is Dictionary:
			continue
		var o := str(b.get("objeto", ""))
		var p := float(b.get("probabilidad", 1.0))
		if catalogo.has(o) and p > 0.0:
			botin.append([o, minf(p, 1.0)])

	var m := {}
	var experiencia: int
	if not botin.is_empty() and r.randf() < 0.4:
		var b: Array = botin[r.randi_range(0, botin.size() - 1)]
		var objeto: String = b[0]
		var p: float = b[1]
		var cantidad := r.randi_range(2, 3) if p >= 0.5 else 1
		var nombre_objeto := str(catalogo[objeto].get("nombre", objeto)) if catalogo[objeto] is Dictionary else objeto
		experiencia = roundi(exp_enemigo * cantidad / maxf(p, 0.1) * 1.2)
		m["nombre"] = "Encargo: %s" % nombre_objeto
		m["tipo"] = "recolectar"
		m["objetivo"] = objeto
		m["cantidad"] = cantidad
		m["descripcion"] = "%s necesita %d × %s. Lo sueltan los enemigos «%s»." % [npc_nombre, cantidad, nombre_objeto, nombre_enemigo]
	else:
		var cantidad := r.randi_range(4, 8) if cuantos >= 2 else r.randi_range(2, 4)
		experiencia = roundi(exp_enemigo * cantidad * 1.5)
		var plantillas := ["Cacería: {e}", "Encargo: {e}", "{e} al acecho"]
		m["nombre"] = str(plantillas[r.randi_range(0, plantillas.size() - 1)]).replace("{e}", nombre_enemigo)
		m["tipo"] = "derrotar"
		m["objetivo"] = tipo
		m["cantidad"] = cantidad
		m["descripcion"] = "%s te pide derrotar %d × %s y volver a contárselo." % [npc_nombre, cantidad, nombre_enemigo]
	var recompensa := {"experiencia": clampi(experiencia, 10, MAX_EXPERIENCIA)}
	# A veces, también un consumible del mundo.
	var consumibles: Array = []
	for k in catalogo:
		if catalogo[k] is Dictionary and str(catalogo[k].get("tipo", "")) == "consumible":
			consumibles.append(str(k))
	if not consumibles.is_empty():
		var c: String = consumibles[r.randi_range(0, consumibles.size() - 1)]
		if r.randf() < 0.5:
			recompensa["objetos"] = {c: 1}
	m["recompensa"] = recompensa
	m["repetible"] = true   # se borra del personaje al entregarlo (el Cardinal recuerda quién lo hizo)
	m["encargo"] = true
	return ["encargo_%s_%d" % [npc_id, n], m]


## Lo que se le pide a la IA para que el NPC escriba el encargo con su voz: [sistema, pedido].
static func pedido_ia(npc: Dictionary, mision: Dictionary) -> Array:
	var nombre := str(npc.get("nombre", "un NPC"))
	var personalidad := str(npc.get("personalidad", ""))
	var sistema := ("Eres %s, un personaje de un mundo de fantasía. %s\n" % [nombre, personalidad]) + \
		"Escribe el título y la descripción de un encargo para un aventurero, en español y con tu forma de hablar. " + \
		"No cambies lo que se pide ni la cantidad. Responde SOLO con JSON: " + \
		"{\"nombre\": \"(hasta %d caracteres)\", \"descripcion\": \"(una o dos frases, hasta %d caracteres)\"}" % [MAX_NOMBRE, MAX_DESCRIPCION]
	var pedido := "Encargo: %s. Título actual: %s." % [str(mision.get("descripcion", "")), str(mision.get("nombre", ""))]
	return [sistema, pedido]


## El nombre y la descripción que escribió la IA, si son válidos: [nombre, descripción] o [].
static func leer_texto_ia(respuesta: String) -> Array:
	var inicio := respuesta.find("{")
	var fin := respuesta.rfind("}")
	if inicio < 0 or fin <= inicio:
		return []
	var json := JSON.new()
	if json.parse(respuesta.substr(inicio, fin - inicio + 1)) != OK or not json.data is Dictionary:
		return []
	var v: Dictionary = json.data
	var nombre := _limpio(v.get("nombre"), MAX_NOMBRE)
	var descripcion := _limpio(v.get("descripcion"), MAX_DESCRIPCION)
	if nombre == "" or descripcion == "":
		return []
	return [nombre, descripcion]


static func _limpio(valor: Variant, largo: int) -> String:
	if not valor is String:
		return ""
	var t := ""
	for c in valor:
		t += c if c.unicode_at(0) >= 32 else " "
	t = t.strip_edges().left(largo + 1)
	return t if t.length() >= 3 and t.length() <= largo else ""


# --- Gestión (sobre los datos del mundo) --------------------------------------

## Retira los encargos viejos que nadie hace (activo(mid) dice si alguien lo está
## haciendo) y da a cada NPC hasta MAX_POR_NPC nuevos. Devuelve [[npc, mid, def], ...] nuevos.
func revisar(datos: Dictionary, catalogo: Dictionary, activo: Callable, ahora: float, r: RandomNumberGenerator) -> Array:
	var viejos: Array = []
	for mid in encargos:
		if ahora - float(encargos[mid]["creado"]) > VIDA_S and not activo.call(mid):
			viejos.append(mid)
	for mid in viejos:
		quitar(datos, mid)
	var nuevos: Array = []
	for npc in datos.get("npcs", []):
		if not npc is Dictionary:
			continue
		var npc_id := str(npc.get("id", ""))
		while de_npc(npc_id) < MAX_POR_NPC:
			var creado := crear(datos, catalogo, npc, siguiente, r)
			siguiente += 1
			if creado.is_empty() or not poner(datos, catalogo, npc_id, creado[0], creado[1], ahora):
				break
			nuevos.append([npc, creado[0], creado[1]])
	if not nuevos.is_empty() or not viejos.is_empty():
		guardar(datos)
	return nuevos


## Añade un encargo a las misiones del mundo y del NPC, si pasa la revisión de las misiones.
func poner(datos: Dictionary, catalogo: Dictionary, npc_id: String, mid: String, def: Dictionary, creado: float) -> bool:
	var prueba: Dictionary = datos.duplicate(true)
	if not prueba.get("misiones", {}) is Dictionary:
		return false
	var misiones: Dictionary = prueba.get("misiones", {})
	misiones[mid] = def
	prueba["misiones"] = misiones
	var hay := false
	for n in prueba.get("npcs", []):
		if n is Dictionary and str(n.get("id", "")) == npc_id:
			var ofrece: Array = n.get("misiones", [])
			ofrece.append(mid)
			n["misiones"] = ofrece
			hay = true
	if not hay:
		return false
	var error := Misiones.validar(prueba, catalogo)
	if error != "":
		print("[Cardinal] Encargo descartado (%s)." % error)
		return false
	# Se cambian los datos en su sitio: el resto del Cardinal los comparte.
	datos["misiones"] = prueba["misiones"]
	for i in datos.get("npcs", []).size():
		var n: Variant = datos["npcs"][i]
		if n is Dictionary and str(n.get("id", "")) == npc_id:
			var ofrece: Array = n.get("misiones", []).duplicate()
			ofrece.append(mid)
			n["misiones"] = ofrece
	encargos[mid] = {"npc": npc_id, "creado": creado}
	return true


func quitar(datos: Dictionary, mid: String) -> void:
	encargos.erase(mid)
	for k in hechos.keys():
		if str(k).ends_with("|" + mid):
			hechos.erase(k)
	if datos.get("misiones") is Dictionary:
		datos["misiones"].erase(mid)
	for n in datos.get("npcs", []):
		if n is Dictionary and n.get("misiones") is Array:
			var ofrece: Array = n["misiones"].duplicate()
			ofrece.erase(mid)
			n["misiones"] = ofrece


## El texto de la IA (ya revisado) reemplaza al de la plantilla.
func poner_texto(datos: Dictionary, mid: String, nombre: String, descripcion: String) -> bool:
	if not encargos.has(mid) or not datos.get("misiones", {}).has(mid):
		return false
	datos["misiones"][mid]["nombre"] = nombre
	datos["misiones"][mid]["descripcion"] = descripcion
	guardar(datos)
	return true


var _datos_guardados: Dictionary = {}   # los datos del mundo de la última vez (para marcar_hecho)


func guardar(datos: Dictionary) -> void:
	if not datos.is_empty():
		_datos_guardados = datos
	if _carpeta == "":
		return
	var misiones: Dictionary = _datos_guardados.get("misiones", {})
	var lista := {}
	for mid in encargos:
		lista[mid] = {"npc": encargos[mid]["npc"], "creado": encargos[mid]["creado"], "definicion": misiones.get(mid)}
	var por_mision := {}
	for k in hechos:
		var partes := str(k).split("|", true, 1)
		if not por_mision.has(partes[1]):
			por_mision[partes[1]] = []
		por_mision[partes[1]].append(partes[0])
	DirAccess.make_dir_recursive_absolute(_carpeta)
	var ruta := _carpeta.path_join("encargos.json")
	var f := FileAccess.open(ruta + ".tmp", FileAccess.WRITE)
	if f == null:
		return
	f.store_string(JSON.stringify({"siguiente": siguiente, "encargos": lista, "hechos": por_mision}, "  "))
	f.close()
	DirAccess.rename_absolute(ruta + ".tmp", ruta)


## Los encargos que había antes de reiniciar (solo los que siguen siendo válidos).
func cargar(datos: Dictionary, catalogo: Dictionary) -> int:
	_datos_guardados = datos
	var ruta := _carpeta.path_join("encargos.json")
	if _carpeta == "" or not FileAccess.file_exists(ruta):
		return 0
	var json := JSON.new()
	if json.parse(FileAccess.get_file_as_string(ruta)) != OK or not json.data is Dictionary:
		return 0
	var d: Dictionary = json.data
	siguiente = maxi(1, int(d.get("siguiente", 1)))
	var lista: Variant = d.get("encargos", {})
	if lista is Dictionary:
		for mid in lista:
			var e: Variant = lista[mid]
			if not e is Dictionary or not e.get("definicion") is Dictionary or not str(mid).begins_with("encargo_"):
				continue
			poner(datos, catalogo, str(e.get("npc", "")), str(mid), e["definicion"], float(e.get("creado", 0.0)))
	var por_mision: Variant = d.get("hechos", {})
	if por_mision is Dictionary:
		for mid in por_mision:
			if encargos.has(str(mid)) and por_mision[mid] is Array:
				for q in por_mision[mid]:
					hechos[str(q) + "|" + str(mid)] = true
	return encargos.size()
