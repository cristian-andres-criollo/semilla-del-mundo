extends SceneTree
## Prueba de los encargos del Cardinal de Godot (cardinal/encargos.gd): lo mismo que
## comprueban las pruebas de servidor/cardinal/src/encargos.rs y juego.rs.
## Uso (desde la carpeta semilla):
##   godot --headless --path . -s res://pruebas/prueba_encargos.gd

const Encargos = preload("res://cardinal/encargos.gd")
const Misiones = preload("res://cardinal/misiones.gd")

var _fallos := 0


## Un jugador de mentira con lo que usan las misiones.
class JugadorFalso extends Node:
	var nombre := "Ana"
	var misiones := {}
	var inventario := {}
	var experiencia := 0

	func dar_objeto(o: String, c: int) -> void:
		inventario[o] = int(inventario.get(o, 0)) + c

	func quitar_objeto(o: String, c: int) -> void:
		inventario[o] = int(inventario.get(o, 0)) - c

	func ganar_experiencia(e: int) -> void:
		experiencia += e


func _mundo() -> Dictionary:
	return {
		"tipos_enemigo": {
			"limo": {"nombre": "Limo", "experiencia": 10, "botin": [{"objeto": "gelatina", "probabilidad": 0.8}]},
			"fantasma": {"nombre": "Fantasma", "experiencia": 99},
		},
		"enemigos": [{"tipo": "limo", "pos": [0, 0, 0]}, {"tipo": "limo", "pos": [1, 0, 0]}],
		"npcs": [{"id": "kaede", "nombre": "Kaede", "pos": [0, 0, 0], "despedida": "Gracias, viajero."}],
	}


func _init() -> void:
	print("Prueba de los encargos del Cardinal (Godot)")
	var catalogo := {"gelatina": {"nombre": "Gelatina"}, "pocion": {"nombre": "Poción", "tipo": "consumible"}}
	var datos := _mundo()
	var npc: Dictionary = datos["npcs"][0]
	var r := RandomNumberGenerator.new()

	print("Solo usan lo que hay en el mundo:")
	var derrotar := 0
	var recolectar := 0
	var bien := true
	for n in 200:
		var creado := Encargos.crear(datos, catalogo, npc, n, r)
		var def: Dictionary = creado[1]
		bien = bien and creado[0] == "encargo_kaede_%d" % n
		if def["tipo"] == "derrotar":
			derrotar += 1
			bien = bien and def["objetivo"] == "limo" and int(def["cantidad"]) >= 4 and int(def["cantidad"]) <= 8
		else:
			recolectar += 1
			bien = bien and def["objetivo"] == "gelatina"
		var exp := int(def["recompensa"]["experiencia"])
		bien = bien and exp >= 10 and exp <= Encargos.MAX_EXPERIENCIA
		if def["recompensa"].has("objetos"):
			bien = bien and def["recompensa"]["objetos"] == {"pocion": 1}
		var con := datos.duplicate(true)
		con["misiones"] = {creado[0]: def}
		bien = bien and Misiones.validar(con, catalogo) == ""
	_comprobar(bien, "200 encargos válidos (el fantasma no vive en el mundo)")
	_comprobar(derrotar > 0 and recolectar > 0, "hay de los dos tipos (%d derrotar, %d recolectar)" % [derrotar, recolectar])
	var vacio := datos.duplicate(true)
	vacio["enemigos"] = []
	_comprobar(Encargos.crear(vacio, catalogo, npc, 0, r).is_empty(), "sin enemigos no hay encargos")

	print("El texto de la IA se revisa:")
	_comprobar(Encargos.leer_texto_ia("Claro: {\"nombre\": \"Limos en mi huerto\", \"descripcion\": \"Échalos, cariño.\"}") \
		== ["Limos en mi huerto", "Échalos, cariño."], "texto válido")
	_comprobar(Encargos.leer_texto_ia("no es json").is_empty(), "sin JSON: se descarta")
	_comprobar(Encargos.leer_texto_ia("{\"nombre\": \"x\", \"descripcion\": \"bien\"}").is_empty(), "nombre corto: se descarta")
	_comprobar(Encargos.leer_texto_ia("{\"nombre\": \"Bien\", \"descripcion\": \"%s\"}" % "a".repeat(Encargos.MAX_DESCRIPCION + 5)).is_empty(),
		"descripción larga: se descarta")
	var pedido := Encargos.pedido_ia({"nombre": "Kaede", "personalidad": "Gruñona."}, {"nombre": "Cacería: Limo", "descripcion": "Derrota 4 limos."})
	_comprobar(pedido[0].contains("Eres Kaede") and pedido[0].contains("Gruñona.") and pedido[1].contains("Derrota 4 limos."), "pedido a la IA")

	print("El Cardinal da encargos a los NPC:")
	var carpeta := ProjectSettings.globalize_path("user://prueba_encargos")
	DirAccess.remove_absolute(carpeta.path_join("encargos.json"))
	var e := Encargos.new(carpeta)
	var nadie := func(_mid: String) -> bool: return false
	var ahora := 1_000_000.0
	var nuevos := e.revisar(datos, catalogo, nadie, ahora, r)
	_comprobar(nuevos.size() == Encargos.MAX_POR_NPC and e.encargos.size() == Encargos.MAX_POR_NPC, "Kaede recibe %d encargos" % Encargos.MAX_POR_NPC)
	_comprobar(datos["npcs"][0]["misiones"].size() == Encargos.MAX_POR_NPC and datos["misiones"].size() == Encargos.MAX_POR_NPC,
		"están en las misiones del mundo y del NPC")
	_comprobar(e.revisar(datos, catalogo, nadie, ahora + 60, r).is_empty(), "no da más mientras sigan frescos")

	var ana := JugadorFalso.new()
	var t := Misiones.hablar(ana, datos["npcs"][0], datos["misiones"], catalogo, "mundo", e)
	_comprobar(t.contains("Gracias, viajero.") and t.contains("Nuevo encargo"), "Kaede se despide y ofrece un encargo")
	var mid: String = ana.misiones.keys()[0].get_slice("/", 1)
	var def: Dictionary = datos["misiones"][mid]
	var cantidad := int(def["cantidad"])
	if def["tipo"] == "derrotar":
		ana.misiones["mundo/" + mid] = {"estado": "activa", "progreso": cantidad}   # registrar_derrota avisa por red
	else:
		ana.dar_objeto(str(def["objetivo"]), cantidad)
	t = Misiones.hablar(ana, datos["npcs"][0], datos["misiones"], catalogo, "mundo", e)
	_comprobar(t.contains("Misión completada") and ana.experiencia > 0, "se entrega y da experiencia")
	_comprobar(e.hecho("ANA", mid) and ana.misiones.get("mundo/" + mid, {}) == {"estado": "completada"},
		"el Cardinal recuerda que Ana lo hizo y queda completado (sin «!» sobre el NPC)")
	t = Misiones.hablar(ana, datos["npcs"][0], datos["misiones"], catalogo, "mundo", e)
	# Dos encargos pueden llamarse igual (son al azar): solo cuenta el nombre si ningún otro lo comparte.
	var mismo_nombre: bool = datos["misiones"].keys().filter(func(m: String) -> bool:
		return m != mid and str(datos["misiones"][m].get("nombre", "")) == str(def["nombre"])).size() > 0
	_comprobar(ana.misiones.get("mundo/" + mid, {}) == {"estado": "completada"}
		and (mismo_nombre or not t.contains(str(def["nombre"]))), "no se le vuelve a ofrecer el mismo")

	print("Se guardan y se recuperan al reiniciar:")
	var otro_mundo := _mundo()
	var e2 := Encargos.new(carpeta)
	_comprobar(e2.cargar(otro_mundo, catalogo) == Encargos.MAX_POR_NPC and e2.hecho("ana", mid), "encargos y hechos recuperados")
	_comprobar(e2.siguiente == e.siguiente and otro_mundo["npcs"][0]["misiones"].size() == Encargos.MAX_POR_NPC, "mismo contador y el NPC los ofrece")

	print("Los viejos que nadie hace se retiran:")
	ana.misiones = {}
	var otro: String = e.encargos.keys().filter(func(m: String) -> bool: return m != mid)[0] if e.encargos.size() > 1 else ""
	var haciendo := func(m: String) -> bool: return m == otro
	e.revisar(datos, catalogo, haciendo, ahora + Encargos.VIDA_S + 60, r)
	_comprobar(not e.encargos.has(mid) and not datos["misiones"].has(mid) and not e.hecho("ana", mid), "el viejo se fue")
	_comprobar(otro == "" or e.encargos.has(otro), "el que alguien está haciendo se queda")
	_comprobar(e.encargos.size() == Encargos.MAX_POR_NPC, "y llegan otros nuevos")

	print("Mundo sin NPC: el creador decide, nada se rompe:")
	var sin_npc := _mundo()
	sin_npc["npcs"] = []
	_comprobar(Encargos.new().revisar(sin_npc, catalogo, nadie, ahora, r).is_empty(), "sin NPC no hay encargos")

	ana.free()
	print("\n%s" % ("TODO BIEN" if _fallos == 0 else "%d FALLOS" % _fallos))
	quit(_fallos)


func _comprobar(ok: bool, texto: String) -> void:
	print("  %s %s" % ["✓" if ok else "✗", texto])
	if not ok:
		_fallos += 1
