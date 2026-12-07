extends RefCounted
## Ruido propio (ruido de valor con octavas), para no depender del módulo «noise» de Godot,
## que el motor Semilla no trae (solo los módulos necesarios). Lo usan las texturas de
## core/aspecto.gd y las colinas de «Crear desde cero» (core/kit.gd).


## Número pseudoaleatorio en [0, 1) para un punto entero de la rejilla.
static func _azar(x: int, y: int, semilla: int) -> float:
	var h: int = (x * 374761393 + y * 668265263 + semilla * 2147483647) & 0xFFFFFFFF
	h = ((h ^ (h >> 13)) * 1274126177) & 0xFFFFFFFF
	h = h ^ (h >> 16)
	return float(h & 0xFFFFFF) / 16777216.0


static func _suave(t: float) -> float:
	return t * t * (3.0 - 2.0 * t)


## Una octava en (x, y), con la rejilla que se repite cada `periodo` (0 = no se repite).
static func _valor(x: float, y: float, semilla: int, periodo: int) -> float:
	var x0 := floori(x)
	var y0 := floori(y)
	var fx := _suave(x - x0)
	var fy := _suave(y - y0)
	var x1 := x0 + 1
	var y1 := y0 + 1
	if periodo > 0:
		x0 = posmod(x0, periodo)
		y0 = posmod(y0, periodo)
		x1 = posmod(x1, periodo)
		y1 = posmod(y1, periodo)
	var a := lerpf(_azar(x0, y0, semilla), _azar(x1, y0, semilla), fx)
	var b := lerpf(_azar(x0, y1, semilla), _azar(x1, y1, semilla), fx)
	return lerpf(a, b, fy)


## Ruido con octavas en [-1, 1] (aprox.). `frecuencia`: celdas por unidad.
static func fractal(x: float, y: float, frecuencia: float, semilla := 0, octavas := 4, periodo := 0) -> float:
	var total := 0.0
	var amplitud := 1.0
	var suma := 0.0
	var f := frecuencia
	var p := periodo
	for o in octavas:
		total += (_valor(x * f, y * f, semilla + o * 101, p) * 2.0 - 1.0) * amplitud
		suma += amplitud
		amplitud *= 0.5
		f *= 2.0
		p *= 2
	return total / suma


## Imagen gris de `lado`×`lado` que se repite sin cortes (para texturas), valores 0 a 1.
static func imagen(lado: int, celdas: int, semilla := 7, octavas := 5) -> Image:
	var img := Image.create(lado, lado, false, Image.FORMAT_RGB8)
	var f := float(celdas) / lado
	for y in lado:
		for x in lado:
			var v := clampf(fractal(x, y, f, semilla, octavas, celdas) * 0.5 + 0.5, 0.0, 1.0)
			img.set_pixel(x, y, Color(v, v, v))
	return img
