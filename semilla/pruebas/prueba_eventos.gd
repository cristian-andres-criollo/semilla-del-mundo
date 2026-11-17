extends SceneTree
## Prueba de los eventos de los mundos (Fase F, parte 2): que un mundo válido
## cargue y que los errores del creador se expliquen. Sin red ni ventana.
## (Los eventos en marcha se prueban en prueba_red.sh con pruebas/arena_eventos.seed.)
## Uso (desde la carpeta semilla):
##   godot --headless --path . -s res://pruebas/prueba_eventos.gd

const Mundo = preload("res://core/mundo.gd")
const Eventos = preload("res://cardinal/eventos.gd")

var _fallos := 0


func _init() -> void:
	print("Prueba de eventos de los mundos")
	var datos := Mundo.cargar("res://pruebas/arena_eventos.seed")
	_comprobar(not datos.is_empty(), "el mundo de eventos de prueba carga y es válido")

	print("Errores que el creador ve al cargar su mundo:")
	_error({"cuando": "volar", "hacer": [{"mensaje": "x"}]}, "necesita 'cuando'", "un disparador que no existe")
	_error({"cuando": "entrar_zona", "zona": "nada", "hacer": [{"mensaje": "x"}]}, "la zona 'nada'", "una zona que no existe")
	_error({"cuando": "derrotar", "enemigo": "dragon", "hacer": [{"mensaje": "x"}]}, "el enemigo 'dragon'", "un enemigo que no existe")
	_error({"cuando": "recoger", "objeto": "nada", "hacer": [{"mensaje": "x"}]}, "el objeto 'nada'", "un objeto que no existe")
	_error({"cuando": "hablar", "npc": "nadie", "hacer": [{"mensaje": "x"}]}, "el NPC 'nadie'", "un NPC que no existe")
	_error({"cuando": "cada", "segundos": 0.1, "hacer": [{"mensaje": "x"}]}, "'segundos'", "un temporizador demasiado rápido")
	_error({"cuando": "inicio", "hacer": []}, "necesita 'hacer'", "un evento que no hace nada")
	_error({"cuando": "inicio", "hacer": [{"volar": 1}]}, "no dice qué hacer", "una acción que no existe")
	_error({"cuando": "inicio", "hacer": [{"mensaje": "a", "dar_objeto": "pocion"}]}, "dos acciones", "dos acciones en un mismo paso")
	_error({"cuando": "inicio", "hacer": [{"dar_objeto": "pocion"}]}, "necesita un jugador", "dar un objeto sin jugador ('inicio')")
	_error({"cuando": "entrar_mundo", "hacer": [{"ocultar_bloque": "muro"}]}, "ningún bloque", "ocultar un bloque sin id")
	_error({"cuando": "entrar_mundo", "hacer": [{"variable": "nueva", "valor": 1}]}, "no está declarada", "una variable sin declarar")
	_error({"cuando": "entrar_mundo", "si": "mundo.inventada > 1", "hacer": [{"mensaje": "x"}]}, "declárala en 'variables'",
		"una condición con una variable sin declarar")
	_error({"cuando": "entrar_mundo", "si": "jugador.fuerzza > 1", "hacer": [{"mensaje": "x"}]}, "'jugador.fuerzza'",
		"una estadística mal escrita en la condición")
	_error({"cuando": "entrar_mundo", "hacer": [{"danio": "max(1,"}]}, "('danio')", "una fórmula a medio escribir")
	_error({"cuando": "entrar_mundo", "hacer": [{"esperar": 9999}]}, "'esperar'", "una espera demasiado larga")
	_error({"cuando": "entrar_mundo", "hacer": [{"teletransportar": [1, 2]}]}, "[x, y, z]", "una posición incompleta")
	_error({"cuando": "entrar_mundo", "hacer": [{"restaurar": {"mana": 5}}]}, "no es una estadística", "restaurar algo que el mundo no tiene")
	var muchas := []
	for i in 21:
		muchas.append({"mensaje": "x"})
	_error({"cuando": "entrar_mundo", "hacer": muchas}, "de 1 a 20 acciones", "un evento con demasiadas acciones")
	var mundo := _mundo_base()
	mundo["bloques"].append({"id": "a", "pos": [0, 0, 0], "tam": [1, 1, 1]})
	mundo["bloques"].append({"id": "a", "pos": [2, 0, 0], "tam": [1, 1, 1]})
	_comprobar(Mundo.validar(mundo).contains("repetido"), "avisa: dos bloques con el mismo id")
	mundo = _mundo_base()
	mundo["zonas"] = {"z": {"centro": [0, 0, 0]}}
	_comprobar(Mundo.validar(mundo).contains("'radio'"), "avisa: una zona sin radio")

	_error({"cuando": "entrar_mundo", "hacer": [{"logro": "Mal Id", "nombre": "x"}]}, "'logro' necesita un id", "un logro con un id raro")
	_error({"cuando": "entrar_mundo", "hacer": [{"logro": "bien"}]}, "necesita \"nombre\"", "un logro sin nombre")
	_error({"cuando": "inicio", "hacer": [{"logro": "bien", "nombre": "Algo"}]}, "necesita un jugador", "dar un logro sin jugador")
	_error({"cuando": "cada", "segundos": 5, "si": "pasaporte.otro.marca > 0", "hacer": [{"mensaje": "x"}]},
		"'pasaporte.otro.marca'", "leer el pasaporte sin jugador ('cada')")

	print("Lo que sí se permite:")
	_vale({"cuando": "entrar_mundo", "si": "marca.cualquiera == 0 y jugador.nivel >= 1 y objeto.pocion >= 0",
		"hacer": [{"marca": "cualquiera", "valor": "marca.cualquiera + 1"}]}, "las marcas no se declaran (empiezan en 0)")
	_vale({"cuando": "cada", "segundos": 5, "si": "jugadores > 0 y mundo.contador < 10",
		"hacer": [{"variable": "contador", "valor": "mundo.contador + 1"}, {"mensaje": "Van {mundo.contador}"}]},
		"un temporizador que cuenta y avisa a todos")
	_vale({"cuando": "entrar_mundo", "hacer": [{"mover_bloque": "puerta", "a": [0, 3, 0], "duracion": 2},
		{"esperar": 2}, {"aparecer_enemigo": "limo", "pos": [1, 1, 1]}]}, "mover bloques, esperar y hacer aparecer enemigos")

	_vale({"cuando": "entrar_mundo", "si": "pasaporte.desierto.jefe >= 1 y visitado.inicio > 0 y logro.desierto.heroe == 1 y jugador.logros >= 1",
		"hacer": [{"logro": "veterano", "nombre": "Veterano"}, {"mensaje": "Vienes de {visitado.desierto} visitas al desierto"}]},
		"leer el pasaporte (marcas, visitas y logros de otros mundos) y dar un logro")

	print("RESULTADO: %s (%d fallos)" % ["TODO BIEN" if _fallos == 0 else "HAY FALLOS", _fallos])
	quit(_fallos)


func _mundo_base() -> Dictionary:
	return {
		"formato": "semilla-mundo", "version": 2, "nombre": "Prueba",
		"variables": {"contador": 0},
		"zonas": {"plaza": {"centro": [0, 0, 0], "radio": 3}},
		"tipos_enemigo": {"limo": {"vida": 10}},
		"npcs": [],
		"bloques": [{"id": "puerta", "pos": [0, 1, 0], "tam": [2, 2, 1]}],
	}


func _error(evento: Dictionary, contiene: String, descripcion: String) -> void:
	var mundo := _mundo_base()
	mundo["eventos"] = [evento]
	var error := Mundo.validar(mundo)
	_comprobar(error.contains(contiene), "avisa: %s" % descripcion)
	if not error.contains(contiene):
		print("        mensaje recibido: «%s»" % error)


func _vale(evento: Dictionary, descripcion: String) -> void:
	var mundo := _mundo_base()
	mundo["eventos"] = [evento]
	var error := Mundo.validar(mundo)
	_comprobar(error == "", descripcion)
	if error != "":
		print("        error inesperado: «%s»" % error)


func _comprobar(condicion: bool, descripcion: String) -> void:
	if condicion:
		print("  OK    " + descripcion)
	else:
		print("  FALLO " + descripcion)
		_fallos += 1
