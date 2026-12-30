extends RefCounted
## Equilibrio automático del Cardinal (especificacion/cardinal.md, sección 3): igual que
## servidor/cardinal/src/equilibrio.rs; casos compartidos en especificacion/casos_equilibrio.json.
## Cada tanto mira qué pasó con cada tipo de enemigo y ajusta su dificultad (vida y ataque) y su
## botín, dentro de los límites del dueño (equilibrio.json). Solo afecta a los que aparecen después.

const MIN_ENCUENTROS := 5
const PASO_DIFICULTAD := 0.05
const BAJADA_BOTIN := 0.10
const SUBIDA_BOTIN := 0.05
const MUCHAS_MUERTES := 0.5
const POCAS_MUERTES := 0.05
const COMBATE_CORTO_S := 3.0
const FARMEO_POR_HORA := 60.0
const CAZA_TRANQUILA_POR_HORA := 20.0

var activo := true
var _carpeta := ""
var _dificultad := Vector2(0.7, 1.3)
var _botin := Vector2(0.5, 1.0)
var _datos := {}        # tipo -> {derrotas, muertes, segundos_combate}
var _ajustes := {}      # tipo -> [dificultad, botín]
var _segundos_jugador := 0.0


func _init(carpeta := "") -> void:
	_carpeta = carpeta
	var config := _leer("equilibrio.json")
	activo = config.get("activo") != false
	_dificultad = _rango(config.get("dificultad"), Vector2(0.7, 1.3), Vector2(0.2, 5.0))
	_botin = _rango(config.get("botin"), Vector2(0.5, 1.0), Vector2(0.0, 3.0))
	var estado := _leer("equilibrio_estado.json")
	for tipo in estado:
		var a: Variant = estado[tipo]
		if a is Dictionary:
			_ajustes[str(tipo)] = [clampf(float(a.get("dificultad", 1.0)), _dificultad.x, _dificultad.y),
				clampf(float(a.get("botin", 1.0)), _botin.x, _botin.y)]


static func _rango(v: Variant, defecto: Vector2, tope: Vector2) -> Vector2:
	var n := func(i: int, d: float) -> float:
		return float(v[i]) if v is Array and v.size() > i and (v[i] is int or v[i] is float) and is_finite(float(v[i])) else d
	var minimo := clampf(n.call(0, defecto.x), tope.x, tope.y)
	var maximo := clampf(n.call(1, defecto.y), tope.x, tope.y)
	return Vector2(minimo, maximo) if minimo <= maximo else defecto


## [dificultad, botín] de ese tipo ([1, 1] si está apagado o no se tocó).
func ajuste(tipo: String) -> Array:
	if not activo:
		return [1.0, 1.0]
	return _ajustes.get(tipo, [1.0, 1.0]).duplicate()


func tipos_ajustados() -> int:
	return _ajustes.values().filter(func(a: Array) -> bool: return a[0] != 1.0 or a[1] != 1.0).size()


## Pasa el tiempo con `jugadores` conectados.
func tiempo(segundos: float, jugadores: int) -> void:
	_segundos_jugador += segundos * jugadores


## Un jugador derrotó a un enemigo de este tipo tras `segundos` de combate.
func derrota(tipo: String, segundos: float) -> void:
	var d: Dictionary = _datos.get(tipo, {"derrotas": 0, "muertes": 0, "segundos_combate": 0.0})
	d["derrotas"] += 1
	d["segundos_combate"] += clampf(segundos, 0.0, 600.0)
	_datos[tipo] = d


## Un enemigo de este tipo derrotó a un jugador.
func muerte(tipo: String) -> void:
	var d: Dictionary = _datos.get(tipo, {"derrotas": 0, "muertes": 0, "segundos_combate": 0.0})
	d["muertes"] += 1
	_datos[tipo] = d


## Revisa lo que pasó desde la última vez y ajusta cada tipo. Devuelve los cambios:
## [{tipo, antes: [d, b], despues: [d, b], motivo}].
func revisar() -> Array:
	var datos := _datos
	_datos = {}
	var horas := _segundos_jugador / 3600.0
	_segundos_jugador = 0.0
	if not activo:
		return []
	var cambios := []
	var tipos := datos.keys()
	tipos.sort()
	for tipo in tipos:
		var d: Dictionary = datos[tipo]
		var antes := ajuste(tipo)
		var despues := antes.duplicate()
		var motivos := []
		var derrotas: int = d["derrotas"]
		var muertes: int = d["muertes"]
		if derrotas + muertes >= MIN_ENCUENTROS:
			var muertes_por_derrota := float(muertes) / maxi(derrotas, 1)
			var combate := float(d["segundos_combate"]) / maxi(derrotas, 1)
			if muertes_por_derrota > MUCHAS_MUERTES:
				despues[0] -= PASO_DIFICULTAD
				motivos.append("derrotó a jugadores %d veces y cayó %d" % [muertes, derrotas])
			elif muertes_por_derrota < POCAS_MUERTES and derrotas > 0 and combate < COMBATE_CORTO_S:
				despues[0] += PASO_DIFICULTAD
				motivos.append("cayó %d veces en %.1f s de media sin apenas peligro" % [derrotas, combate])
		if horas > 0.0:
			var por_hora := derrotas / horas
			if por_hora > FARMEO_POR_HORA:
				despues[1] -= BAJADA_BOTIN
				motivos.append("se caza demasiado (%d por hora de juego)" % roundi(por_hora))
			elif por_hora < CAZA_TRANQUILA_POR_HORA and despues[1] < 1.0:
				despues[1] += SUBIDA_BOTIN
				motivos.append("se caza con calma: el botín se recupera")
		despues[0] = _redondear(clampf(despues[0], _dificultad.x, _dificultad.y))
		despues[1] = _redondear(clampf(despues[1], _botin.x, _botin.y))
		if despues != antes:
			_ajustes[tipo] = despues
			cambios.append({"tipo": tipo, "antes": antes, "despues": despues, "motivo": "; ".join(motivos)})
	if not cambios.is_empty():
		_guardar()
	return cambios


static func _redondear(x: float) -> float:
	return roundf(x * 1000.0) / 1000.0


func _guardar() -> void:
	if _carpeta == "":
		return
	var datos := {}
	for tipo in _ajustes:
		datos[tipo] = {"dificultad": _ajustes[tipo][0], "botin": _ajustes[tipo][1]}
	DirAccess.make_dir_recursive_absolute(_carpeta)
	var temporal := _carpeta.path_join("equilibrio_estado.json.tmp")
	var f := FileAccess.open(temporal, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(datos, "  "))
		f.close()
		DirAccess.rename_absolute(temporal, _carpeta.path_join("equilibrio_estado.json"))


func _leer(archivo: String) -> Dictionary:
	var ruta := _carpeta.path_join(archivo)
	if _carpeta == "" or not FileAccess.file_exists(ruta):
		return {}
	var j := JSON.new()
	return j.data if j.parse(FileAccess.get_file_as_string(ruta)) == OK and j.data is Dictionary else {}
