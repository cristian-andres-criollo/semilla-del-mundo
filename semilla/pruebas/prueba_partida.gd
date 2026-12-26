extends SceneTree
## Prueba de la partida (core/partida.gd) con los casos compartidos de especificacion/casos_partida.json
## (los mismos que prueba el Cardinal de Rust, salvo rellenar el HUD, que solo hace el cliente).
## Uso (desde la carpeta semilla):
##   godot --headless --path . -s res://pruebas/prueba_partida.gd

const Partida = preload("res://core/partida.gd")

var _fallos := 0


func _init() -> void:
	print("Prueba de la partida: equipos, rondas y HUD (Godot)")
	var ruta := ProjectSettings.globalize_path("res://").path_join("../especificacion/casos_partida.json")
	var casos: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(ruta))
	print("Revisión del .seed:")
	for c in casos["validar"]:
		var error := Partida.validar(c["mundo"])
		_comprobar(error == c["error"], "%s%s" % [c["nombre"], "" if error == c["error"] else " (dio «%s»)" % error])
	print("A qué equipo va quien entra:")
	for c in casos["reparto"]:
		var r := Partida.reparto(c["equipos"], c["conteo"])
		_comprobar(r == c["resultado"], "%s con %s → %s%s" % [c["equipos"], c["conteo"], c["resultado"], "" if r == c["resultado"] else " (dio %s)" % r])
	print("Quién gana:")
	for c in casos["ganador"]:
		var g := Partida.ganador(c["puntos"])
		_comprobar(g == c["resultado"], "%s → %s%s" % [c["puntos"], c["resultado"], "" if g == c["resultado"] else " (dio %s)" % g])
	print("Textos del HUD:")
	for c in casos["texto"]:
		var t := Partida.rellenar(c["texto"], c["valores"])
		_comprobar(t == c["resultado"], "«%s» → «%s»%s" % [c["texto"], c["resultado"], "" if t == c["resultado"] else " (dio «%s»)" % t])
	var d: Dictionary = casos["validar"][1]["mundo"]
	_comprobar(Partida.variables_del_hud(d) == PackedStringArray(["monedas"]), "el servidor sabe qué variables del mundo mostrar")
	_estado_del_servidor()
	print("\nRESULTADO: %s (%d fallos)" % ["TODO BIEN" if _fallos == 0 else "HAY FALLOS", _fallos])
	quit(_fallos)


func _comprobar(ok: bool, texto: String) -> void:
	print("  %s %s" % ["OK   " if ok else "FALLO", texto])
	if not ok:
		_fallos += 1


## La partida en el servidor (cardinal/partida.gd); lo mismo prueba partida.rs con cargo test.
func _estado_del_servidor() -> void:
	print("La partida en el servidor:")
	var PartidaServidor := load("res://cardinal/partida.gd")
	var p: RefCounted = PartidaServidor.new({"partida": {"equipos": [{"id": "rojo", "nombre": "Rojos"},
		{"id": "azul", "nombre": "Azules"}], "rondas": {"duracion": 10, "puntos_para_ganar": 5, "espera": 2}}})
	p.empezar(0)
	for n in ["Ana", "Beto", "Caro"]:
		p.entrar(n)
	_comprobar([p.equipo("Ana"), p.equipo("Beto"), p.equipo("Caro")] == ["rojo", "azul", "rojo"], "reparto al entrar: rojo, azul, rojo")
	_comprobar(not p.sumar("Ana", 3) and p.sumar("Caro", 2), "los Rojos llegan a 5 entre Ana y Caro")
	_comprobar(p.terminar(1000) and p.ganador == "rojo" and p.ganador_equipo == 1, "y ganan la ronda (equipo 1)")
	_comprobar(not p.sumar("Beto", 9) and int(p.puntos["Beto"]) == 0, "en el fin de ronda no se suman puntos")
	_comprobar(p.tic(2500) == "" and p.tic(3000) == "empezar", "la ronda siguiente empieza tras la espera")
	p.siguiente(3000)
	_comprobar(p.ronda == 2 and int(p.puntos_equipo["rojo"]) == 0 and p.queda(3000) == 10.0, "ronda 2 con los puntos en 0 y 10 s")
	_comprobar(p.tic(12999) == "" and p.tic(13000) == "terminar", "se acaba el tiempo")
	p.terminar(13000)
	_comprobar(p.ganador == "empate" and p.ganador_equipo == 0, "sin puntos es empate")
	var m: Dictionary = p.mensaje({})
	_comprobar(m["tabla"] == [["Ana", "rojo", 0], ["Beto", "azul", 0], ["Caro", "rojo", 0]] and m["ganador"] == "empate",
		"la tabla del mensaje, ordenada")
	p.salir("Ana")
	p.entrar("Dani")
	_comprobar(p.equipo("Dani") == "rojo", "quien entra después va al equipo con menos jugadores")
