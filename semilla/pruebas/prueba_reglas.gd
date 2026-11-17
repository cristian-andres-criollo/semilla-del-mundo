extends SceneTree
## Prueba de las reglas por mundo (Fase F) y del evaluador de fórmulas, sin red ni ventana.
## Uso (desde la carpeta semilla):
##   godot --headless --path . -s res://pruebas/prueba_reglas.gd

const Formula = preload("res://core/formula.gd")
const Reglas = preload("res://core/reglas.gd")
const Mundo = preload("res://core/mundo.gd")

var _fallos := 0


func _init() -> void:
	print("Prueba de reglas por mundo")

	print("Fórmulas:")
	_formula("1 + 2 * 3", {}, 7.0, "respeta la prioridad de las operaciones")
	_formula("max(1, atacante.fuerza * 1.5 - objetivo.defensa)", {"atacante.fuerza": 12, "objetivo.defensa": 4}, 14.0,
		"usa variables con punto y funciones")
	_formula("si(nivel >= 3 y nivel < 5, 10, 20)", {"nivel": 4}, 10.0, "condiciones con 'si', 'y' y comparaciones")
	_formula("-2 ^ 2", {}, -4.0, "el signo menos y la potencia")
	_formula("1 / 0", {}, 0.0, "dividir entre cero da 0 en vez de romperse")
	_formula("variable_que_no_existe + 1", {}, 1.0, "una variable desconocida vale 0")
	for mala in ["1 +", "max(", "OS.execute(\"rm\")", "foo(1)", "1 $ 2", "(1", ""]:
		_comprobar(not Formula.compilar(mala)["ok"], "rechaza la fórmula «%s»" % mala)
	var profunda := ""
	for i in 100:
		profunda += "("
	_comprobar(not Formula.compilar(profunda)["ok"], "rechaza una fórmula con demasiados paréntesis")

	print("La plantilla de acción (mundos sin reglas):")
	var r := Reglas.desde_mundo({})
	_comprobar(r.error == "", "las reglas por defecto son válidas")
	_comprobar(r.stats_para_nivel(1) == {"vida": 100, "ataque": 10, "defensa": 2}, "nivel 1: vida 100, ataque 10, defensa 2")
	_comprobar(r.stats_para_nivel(5) == {"vida": 140, "ataque": 18, "defensa": 6}, "nivel 5: como antes de la Fase F")
	_comprobar(r.exp_para_subir(3) == 60, "experiencia para subir: 20 × nivel")
	var golpes := []
	for i in 200:
		golpes.append(r.danio({"ataque": 10, "nivel": 1}, {"defensa": 2, "nivel": 1}))
	_comprobar(golpes.min() >= 7 and golpes.max() <= 10, "daño = ataque − defensa con variación de −1 a +2 (%d a %d)" % [golpes.min(), golpes.max()])
	_comprobar(r.bonos({"tipo": "arma", "ataque": 3}) == {"ataque": 3}, "los objetos v1 («ataque»: 3) siguen dando su bono")
	_comprobar(r.restaura({"tipo": "consumible", "cura": 40}) == {"vida": 40}, "las pociones v1 («cura»: 40) siguen curando")
	var v1 := Reglas.desde_mundo({"jugador": {"vida": 300, "ataque": 30, "defensa": 9, "por_nivel": {"vida": 20}}})
	_comprobar(v1.stats_para_nivel(2) == {"vida": 320, "ataque": 32, "defensa": 10}, "la sección «jugador» de los mundos v1 sigue funcionando")

	print("Un mundo con reglas propias (arena_magia):")
	var magia_datos := Mundo.cargar("res://pruebas/arena_magia.seed")
	_comprobar(not magia_datos.is_empty(), "el mundo de magia carga y es válido")
	var m := Reglas.desde_mundo(magia_datos)
	_comprobar(m.estadisticas() == ["vida", "mana", "poder", "aguante"], "tiene sus propias estadísticas, en su orden")
	_comprobar(m.stats_para_nivel(1) == {"vida": 60, "mana": 40, "poder": 9, "aguante": 1}, "nivel 1 según sus fórmulas")
	_comprobar(m.stats_para_nivel(4)["poder"] == 18, "una estadística con fórmula propia (6 + nivel × 3)")
	_comprobar(m.es_recurso("mana") and not m.es_recurso("poder") and m.regenera("mana") == 4.0, "el maná es un recurso que se regenera")
	_comprobar(m.exp_para_subir(2) == 42, "su propia curva de experiencia (15 × nivel^1,5)")
	_comprobar(m.danio({"poder": 9}, {"aguante": 2}) == 7, "su propia fórmula de daño")
	_comprobar(m.ranuras() == ["baston", "anillo"] and m.velocidad() == 7.0 and m.alcance_ataque() == 1.8,
		"sus ranuras de equipo, su velocidad y su ataque básico")
	var hab: Dictionary = m.habilidades()
	_comprobar(hab.keys() == ["chispa", "nova", "meditar"] and hab["chispa"]["tecla"] == 2 and hab["meditar"]["tecla"] == 4,
		"sus habilidades, con teclas del 2 en adelante")
	_comprobar(m.danio({"poder": 10}, {"aguante": 0}, hab["chispa"]["danio"]) == 20, "una habilidad usa su propia fórmula de daño")
	_comprobar(m.restauracion("meditar", {"nivel": 3}) == {"vida": 11}, "una habilidad que cura según el nivel")
	_comprobar(m.bonos({"tipo": "anillo", "bonos": {"mana": 20, "inventada": 5}}) == {"mana": 20},
		"los bonos de estadísticas que el mundo no conoce se ignoran")

	print("LA CONVERSIÓN (el mismo nivel en dos mundos):")
	var a: Dictionary = r.stats_para_nivel(7)
	var b: Dictionary = m.stats_para_nivel(7)
	_comprobar(a.has("ataque") and not a.has("poder") and b.has("poder") and not b.has("ataque"),
		"nivel 7: en un mundo es ataque y defensa; en el otro, poder, aguante y maná")

	print("Errores que el creador ve al cargar su mundo:")
	_error({"estadisticas": {"mana": {"recurso": true}}}, "necesita 'vida'", "sin vida no hay combate")
	_error({"estadisticas": {"vida": {}, "fuerza": {}}, "formulas": {"danio": "atacante.fuerzza"}}, "no existe la variable 'atacante.fuerzza'",
		"una variable mal escrita en una fórmula")
	_error({"formulas": {"danio": "max(1, atacante.ataque -"}}, "fórmula 'danio'", "una fórmula a medio escribir")
	_error({"estadisticas": {"vida": {}}}, "no existe la variable 'atacante.ataque'",
		"cambiar las estadísticas obliga a escribir la fórmula de daño")
	_error({"inventada": 1}, "no conoce 'inventada'", "una sección que no existe")
	_error({"habilidades": {"a": {"tecla": 3}, "b": {"tecla": 3}}}, "'tecla'", "dos habilidades con la misma tecla")
	_error({"habilidades": {"a": {"coste": {"ataque": 3}}}}, "no es un recurso", "pagar con algo que no es un recurso")
	_error({"habilidades": {"a": {"objetivo": "propio"}}}, "necesita 'restaura'", "curarse sin decir qué restaura")
	_error({"ranuras": ["consumible"]}, "no es válida", "una ranura llamada «consumible»")
	_error({"movimiento": {"velocidad": 9000}}, "velocidad", "una velocidad absurda")
	var muchas := {}
	for i in 13:
		muchas["e%d" % i] = {}
	muchas["vida"] = {}
	_error({"estadisticas": muchas}, "demasiadas estadísticas", "demasiadas estadísticas")
	var mundo := _mundo_minimo()
	mundo["reglas"] = {}
	mundo["version"] = 1
	_comprobar(Mundo.validar(mundo).contains("version"), "un mundo con reglas debe ser versión 2")
	mundo = _mundo_minimo()
	mundo["reglas"] = {"ranuras": ["baston"]}
	mundo["objetos"] = {"hacha": {"tipo": "arma", "nombre": "Hacha"}}
	_comprobar(Mundo.validar(mundo).contains("'tipo': uno de consumible, baston"),
		"un objeto propio debe ir en una ranura del mundo")

	print("Los mundos incluidos siguen siendo válidos:")
	for ruta in ["res://mundos/inicio.seed", "res://mundos/desierto.seed", "res://pruebas/arena_a.seed", "res://pruebas/arena_b.seed"]:
		_comprobar(not Mundo.cargar(ruta).is_empty(), ruta.get_file())

	print("RESULTADO: %s (%d fallos)" % ["TODO BIEN" if _fallos == 0 else "HAY FALLOS", _fallos])
	quit(_fallos)


func _mundo_minimo() -> Dictionary:
	return {"formato": "semilla-mundo", "version": 2, "nombre": "Prueba", "bloques": []}


func _formula(texto: String, variables: Dictionary, esperado: float, descripcion: String) -> void:
	var c := Formula.compilar(texto)
	var valor := Formula.evaluar(c["arbol"], variables) if c["ok"] else NAN
	_comprobar(c["ok"] and is_equal_approx(valor, esperado), "%s («%s» = %s)" % [descripcion, texto, valor])


func _error(reglas: Dictionary, contiene: String, descripcion: String) -> void:
	var mundo := _mundo_minimo()
	mundo["reglas"] = reglas
	var error := Mundo.validar(mundo)
	_comprobar(error.contains(contiene), "avisa: %s" % descripcion)
	if not error.contains(contiene):
		print("        mensaje recibido: «%s»" % error)


func _comprobar(condicion: bool, descripcion: String) -> void:
	if condicion:
		print("  OK    " + descripcion)
	else:
		print("  FALLO " + descripcion)
		_fallos += 1
