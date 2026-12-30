extends SceneTree
## Prueba de las capas de entrada y sentidos (S30, cliente/sentidos/, especificacion/sentidos.md): fuentes que se
## suman, acciones sueltas (las desconocidas se ignoran) y estímulos repartidos a las salidas enchufadas.
##   godot --headless --path . -s res://pruebas/prueba_sentidos.gd

const Entrada = preload("res://cliente/sentidos/entrada.gd")
const Sentidos = preload("res://cliente/sentidos/sentidos.gd")

var _fallos := 0


class FuenteFija extends RefCounted:
	var datos := {}
	func leer() -> Dictionary:
		return datos


class SalidaQueAnota extends RefCounted:
	var anotado := []
	func sentir(tipo: String, datos: Dictionary) -> void:
		anotado.append([tipo, datos])


func _comprobar(condicion: bool, descripcion: String) -> void:
	print(("  OK    " if condicion else "  FALLO ") + descripcion)
	if not condicion:
		_fallos += 1


func _initialize() -> void:
	_probar.call_deferred()


func _probar() -> void:
	print("Capa de entrada:")
	var e := Entrada.new()
	root.add_child(e)
	_comprobar(Entrada.actual == e and e.leer() == {"mover": Vector2.ZERO, "mover_mundo": Vector2.ZERO, "saltar": false},
		"sin fuentes, no hay intención")
	var a := FuenteFija.new()
	a.datos = {"mover": Vector2(1, 0)}
	var b := FuenteFija.new()
	b.datos = {"mover": Vector2(0, -1), "saltar": true}
	e.enchufar("a", a)
	e.enchufar("b", b)
	var i: Dictionary = e.leer()
	_comprobar(i["mover"].is_equal_approx(Vector2(1, -1).normalized()) and i["saltar"], "las fuentes se suman (hasta largo 1) y basta una para saltar: %s" % i)
	var c := FuenteFija.new()
	c.datos = {"mover_mundo": Vector2(0, 3)}
	e.enchufar("c", c)
	_comprobar(e.leer()["mover_mundo"] == Vector2(0, 1), "el movimiento en el mundo también se limita")
	e.desenchufar("a")
	e.desenchufar("b")
	e.desenchufar("c")
	_comprobar(e.fuentes().is_empty(), "las fuentes se desenchufan")
	e.accion("atacar")
	e.accion("habilidad_3")
	e.accion("borrar_el_mundo")
	e.accion("habilidad_x")
	_comprobar(e.tomar_acciones() == ["atacar", "habilidad_3"] and e.tomar_acciones().is_empty(),
		"las acciones conocidas se entregan una vez; las desconocidas se ignoran")
	print("Capa de sentidos:")
	var s := Sentidos.new()
	root.add_child(s)
	var salida := SalidaQueAnota.new()
	s.enchufar("anota", salida)
	Sentidos.sentir("golpe", {"cantidad": 5, "vida": 95, "vida_max": 100})
	Sentidos.sentir("vida", {"vida": 95, "vida_max": 100})
	Sentidos.sentir("inventado", {})
	_comprobar(salida.anotado.size() == 2 and salida.anotado[0][0] == "golpe" and salida.anotado[0][1]["cantidad"] == 5,
		"los estímulos llegan a las salidas (los desconocidos no)")
	_comprobar(s.ultimo.has("vida") and not s.ultimo.has("golpe"), "y se recuerda el último estado (vida, nivel, posición)")
	print("RESULTADO: %s (%d fallos)" % ["TODO BIEN" if _fallos == 0 else "HAY FALLOS", _fallos])
	quit(_fallos)
