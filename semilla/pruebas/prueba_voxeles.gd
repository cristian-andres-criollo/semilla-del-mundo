extends SceneTree
## Los mundos de cubos (core/voxeles.gd, especificacion/voxeles.md) con los casos compartidos con el
## Cardinal de Rust (especificacion/casos_voxeles.json): revisión, generación y mezcla de enteros.
## Uso: godot --headless --path semilla -s res://pruebas/prueba_voxeles.gd

const Voxeles = preload("res://core/voxeles.gd")
const VoxelesMalla = preload("res://core/voxeles_malla.gd")
const VoxelesVista = preload("res://cliente/voxeles_vista.gd")

var _fallos := 0


func _init() -> void:
	var casos: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://../especificacion/casos_voxeles.json"))
	print("Revisión del .seed:")
	for c in casos["validar"]:
		var e := Voxeles.validar(c["mundo"])
		_comprobar(e == c["error"], "%s%s" % [c["nombre"], "" if e == c["error"] else " (dio «%s»)" % e])
	print("Generación (igual que en Rust):")
	for c in casos["generar"]:
		var v = Voxeles.desde(c["mundo"])
		var alturas := []
		for p in c["columnas"]:
			alturas.append(v.altura_columna(int(p[0]), int(p[1])))
		var mats := []
		for p in c["cubos"]:
			mats.append(v.material(int(p[0]), int(p[1]), int(p[2])))
		var esperadas: Array = c["alturas"].map(func(x: Variant) -> int: return int(x))
		var esperados: Array = c["materiales"].map(func(x: Variant) -> int: return int(x))
		var o: Array = c["origen"]
		var bien: bool = alturas == esperadas and mats == esperados and v.origen == Vector3i(int(o[0]), int(o[1]), int(o[2]))
		_comprobar(bien, "%s%s" % [c["nombre"], "" if bien else " (alturas %s; Rust %s)" % [alturas.slice(0, 6), esperadas.slice(0, 6)]])
	for c in casos["azar"]:
		var h := Voxeles.azar(int(c["i"]), int(c["j"]), int(c["semilla"]))
		_comprobar(h == int(c["resultado"]), "azar(%d, %d, %d) = %d%s" % [c["i"], c["j"], c["semilla"], int(c["resultado"]), "" if h == int(c["resultado"]) else " (dio %d)" % h])
	print("Cambios y cajas:")
	var v = Voxeles.desde({"voxeles": {"tamano": [16, 16, 16], "materiales": {"1": {"nombre": "Piedra", "color": "#888888"}},
		"generar": {"forma": "plano", "altura": 4}}})
	_comprobar(v.origen == Vector3i(-8, -4, -8) and v.material(0, 3, 0) == 1 and v.material(0, 4, 0) == 0, "plano de 4 cubos centrado")
	v.poner(0, 3, 0, 0)
	v.poner(0, 4, 0, 1)
	_comprobar(v.material(0, 3, 0) == 0 and v.material(0, 4, 0) == 1 and v.cambios.size() == 2, "romper y poner")
	v.poner(0, 3, 0, 1)
	_comprobar(v.cambios.size() == 1, "volver a lo generado olvida el cambio")
	_comprobar(v.celda(-7.5, -0.5, -7.5) == Vector3i(0, 3, 0) and not v.cajas_cerca(0.0, 0.0, 0.0, 0.4, 1.8).is_empty(), "celdas y cajas cercanas")
	print("Caras de un trozo y rayo del cliente:")
	var plano = Voxeles.desde({"voxeles": {"tamano": [16, 16, 16], "materiales": {"1": {"nombre": "Piedra", "color": "#888888"}},
		"generar": {"forma": "plano", "altura": 4}}})
	var caras := VoxelesMalla.caras(plano, Vector3i(0, 0, 0))
	# 4 de alto en 16 × 16: 256 caras arriba, 256 abajo y 4 × 16 × 4 a los lados (afuera es aire).
	_comprobar((caras["vertices"] as PackedVector3Array).size() == 768 * 6, "un suelo plano tiene 768 caras (dio %d)" % (caras["vertices"].size() / 6))
	_comprobar((VoxelesMalla.caras(plano, Vector3i(0, 1, 0))["vertices"] as PackedVector3Array).is_empty(), "un trozo de aire no tiene caras")
	var vista := VoxelesVista.new()
	vista.voxeles = plano
	var golpe: Dictionary = vista.rayo(Vector3(0.5, 3.0, 0.5), Vector3(0, -1, 0), 10.0)
	_comprobar(golpe.get("cubo") == Vector3i(8, 3, 8) and golpe.get("antes") == Vector3i(8, 4, 8), "mirando hacia abajo se ve el cubo de arriba del suelo")
	var lejos: Dictionary = vista.rayo(Vector3(0.5, 3.0, 0.5), Vector3(1, 0, 0), 10.0)
	_comprobar(lejos.is_empty(), "mirando de lado por encima del suelo no hay cubo")
	vista.free()
	print("\nRESULTADO: %s (%d fallos)" % ["TODO BIEN" if _fallos == 0 else "HAY FALLOS", _fallos])
	quit(_fallos)


func _comprobar(ok: bool, texto: String) -> void:
	print("  %s %s" % ["OK   " if ok else "FALLO", texto])
	if not ok:
		_fallos += 1
