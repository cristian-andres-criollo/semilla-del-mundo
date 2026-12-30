extends Control
## Prueba de rendimiento con un clic (Ajustes → «Probar el rendimiento»): recorre el mundo de
## inicio con 40 personajes caminando, en calidad baja, media y alta (8 s cada una, sin límite
## de FPS), mide cuántos cuadros por segundo da este computador y cuánto trabajo hay en cada
## cuadro, recomienda una calidad y guarda un informe en el Escritorio para comparar equipos.
## No usa la red ni toca el juego: corre en su propio mundo 3D.

signal terminado(informe: Dictionary)

const Mundo = preload("res://core/mundo.gd")
const Muneco = preload("res://core/muneco.gd")
const Aspecto = preload("res://core/aspecto.gd")

const CALIDADES := ["baja", "media", "alta"]
const PERSONAJES := 40
const CALENTAR_S := 2.0   # los primeros cuadros (compilar shaders, cargar) no cuentan
const MEDIR_S := 8.0
const RADIO_CAMARA := 16.0
## Para recomendar una calidad: que vaya fluido de media y que los peores momentos no bajen de 30.
const FPS_MEDIO_MINIMO := 45.0
const FPS_BAJO_MINIMO := 30.0

var _vista: SubViewport
var _etiqueta: Label
var _fase := -1
var _t := 0.0
var _tiempos := PackedFloat32Array()
var _sumas := {}
var _cuadros := 0
var _resultados := {}
var _calidad_antes := ""
var _vsync_antes := DisplayServer.VSYNC_ENABLED
var _fps_antes := 60
var _camara: Camera3D
var _centro := Vector3.ZERO
var _paseantes := []   # [muñeco, centro, radio, velocidad angular, ángulo]


static func crear() -> Control:
	if DisplayServer.get_name() == "headless":
		return null
	return load("res://cliente/rendimiento.gd").new()


func _ready() -> void:
	name = "PruebaRendimiento"
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var contenedor := SubViewportContainer.new()
	contenedor.stretch = true
	contenedor.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(contenedor)
	_vista = SubViewport.new()
	_vista.own_world_3d = true
	contenedor.add_child(_vista)
	_etiqueta = Label.new()
	_etiqueta.position = Vector2(24, 20)
	_etiqueta.add_theme_font_size_override("font_size", 22)
	_etiqueta.add_theme_color_override("font_outline_color", Color.BLACK)
	_etiqueta.add_theme_constant_override("outline_size", 6)
	add_child(_etiqueta)
	_calidad_antes = Aspecto.calidad()
	_vsync_antes = DisplayServer.window_get_vsync_mode()
	_fps_antes = Engine.max_fps
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	_siguiente()


func _siguiente() -> void:
	_fase += 1
	if _fase >= CALIDADES.size():
		_terminar()
		return
	Aspecto._calidad = CALIDADES[_fase]
	for hijo in _vista.get_children():
		_vista.remove_child(hijo)
		hijo.free()
	_paseantes.clear()
	_armar_escena()
	Aspecto.aplicar_ventana(_vista)
	Engine.max_fps = 0   # medir lo que da el computador, no el límite
	_t = 0.0
	_tiempos = PackedFloat32Array()
	_sumas = {"proceso": 0.0, "dibujos": 0.0, "objetos": 0.0, "triangulos": 0.0}
	_cuadros = 0


func _armar_escena() -> void:
	var datos: Dictionary = Mundo.cargar("inicio")
	var mundo: Node3D = Mundo.new()
	mundo.name = "Mundo"
	_vista.add_child(mundo)
	if not datos.is_empty():
		mundo.construir(datos, false)
	mundo.remove_from_group("mundo_actual")
	_centro = mundo.punto_aparicion() if not datos.is_empty() else Vector3.ZERO
	_centro.y = 0.0
	var azar := RandomNumberGenerator.new()
	azar.seed = 1234   # la misma escena en todos los computadores
	for i in PERSONAJES:
		var color := Color.from_hsv(float(i) / PERSONAJES, 0.6, 0.85)
		var m := Muneco.crear(color, ["jugador", "npc", "mago", "guardia", "comerciante"][i % 5])
		m.velocidad = 2.0
		_vista.add_child(m)
		_paseantes.append([m, _centro + Vector3(azar.randf_range(-3, 3), 0, azar.randf_range(-3, 3)),
			azar.randf_range(2.0, 12.0), azar.randf_range(0.2, 0.45) * (1.0 if i % 2 == 0 else -1.0), azar.randf() * TAU])
	_camara = Camera3D.new()
	_camara.fov = 60.0
	_vista.add_child(_camara)
	_camara.current = true


func _process(delta: float) -> void:
	if _fase < 0 or _fase >= CALIDADES.size():
		return
	_t += delta
	var angulo := _t * TAU / 20.0
	_camara.look_at_from_position(_centro + Vector3(cos(angulo) * RADIO_CAMARA, 6.0, sin(angulo) * RADIO_CAMARA),
		_centro + Vector3(0, 1.2, 0))
	for p in _paseantes:
		var m: Node3D = p[0]
		p[4] += p[3] * delta
		var antes := m.position
		m.position = p[1] + Vector3(cos(p[4]), 0.0, sin(p[4])) * float(p[2])
		var dir := m.position - antes
		if dir.length() > 0.0001:
			m.rotation.y = atan2(-dir.x, -dir.z)
	var restante := int(ceil(CALENTAR_S + MEDIR_S - _t))
	_etiqueta.text = "Probando el rendimiento: calidad %s (%d de %d)… %d s\nNo toques nada; vuelve solo al menú." % [
		CALIDADES[_fase], _fase + 1, CALIDADES.size(), maxi(restante, 0)]
	if _t < CALENTAR_S:
		return
	_tiempos.append(delta)
	_sumas["proceso"] += Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0
	_sumas["dibujos"] += Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
	_sumas["objetos"] += Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)
	_sumas["triangulos"] += Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)
	_cuadros += 1
	if _t >= CALENTAR_S + MEDIR_S:
		var r := resumir(_tiempos)
		var n := maxi(_cuadros, 1)
		r["ms_proceso"] = snappedf(_sumas["proceso"] / n, 0.01)
		r["dibujos"] = roundi(_sumas["dibujos"] / n)
		r["objetos"] = roundi(_sumas["objetos"] / n)
		r["triangulos"] = roundi(_sumas["triangulos"] / n)
		_resultados[CALIDADES[_fase]] = r
		_siguiente()


func _terminar() -> void:
	Aspecto._calidad = _calidad_antes
	DisplayServer.window_set_vsync_mode(_vsync_antes)
	Engine.max_fps = _fps_antes
	Aspecto.aplicar_ventana(get_viewport())
	var informe := armar_informe(_resultados)
	informe["archivo"] = guardar_informe(informe)
	terminado.emit(informe)
	queue_free()


# --- Cálculos (sin pantalla: se prueban en pruebas/prueba_inicio.gd) ---------------------

## Tiempos de cada cuadro (s) -> {cuadros, fps_medio, fps_bajo (el 1 % más lento), ms_cuadro}.
static func resumir(tiempos: PackedFloat32Array) -> Dictionary:
	if tiempos.is_empty():
		return {"cuadros": 0, "fps_medio": 0.0, "fps_bajo": 0.0, "ms_cuadro": 0.0}
	var orden := tiempos.duplicate()
	orden.sort()
	var total := 0.0
	for t in orden:
		total += t
	var peores := maxi(1, int(orden.size() / 100.0))
	var suma_peores := 0.0
	for i in peores:
		suma_peores += orden[orden.size() - 1 - i]
	return {"cuadros": orden.size(), "fps_medio": snappedf(orden.size() / maxf(total, 1e-6), 0.1),
		"fps_bajo": snappedf(peores / maxf(suma_peores, 1e-6), 0.1), "ms_cuadro": snappedf(total / orden.size() * 1000.0, 0.01)}


## La calidad más alta que va fluida; si ninguna, "baja".
static func recomendar(resultados: Dictionary) -> String:
	for c in ["alta", "media", "baja"]:
		var r: Dictionary = resultados.get(c, {})
		if float(r.get("fps_medio", 0.0)) >= FPS_MEDIO_MINIMO and float(r.get("fps_bajo", 0.0)) >= FPS_BAJO_MINIMO:
			return c
	return "baja"


static func armar_informe(resultados: Dictionary) -> Dictionary:
	var memoria: Dictionary = OS.get_memory_info()
	return {
		"fecha": Time.get_datetime_string_from_system(),
		"version": str(ProjectSettings.get_setting("application/config/version", "")),
		"procesador": OS.get_processor_name(),
		"nucleos": OS.get_processor_count(),
		"memoria_gb": snappedf(float(memoria.get("physical", 0)) / 1073741824.0, 0.1),
		"grafica": RenderingServer.get_video_adapter_name(),
		"fabricante_grafica": RenderingServer.get_video_adapter_vendor(),
		"dibujo": RenderingServer.get_current_rendering_method(),
		"sistema": OS.get_name() + " " + OS.get_version(),
		"pantalla": str(DisplayServer.window_get_size()),
		"personajes": PERSONAJES,
		"resultados": resultados,
		"recomendada": recomendar(resultados),
	}


## Guarda el informe (texto para leer y JSON para comparar) y devuelve la ruta del texto.
static func guardar_informe(informe: Dictionary, carpeta := "") -> String:
	if carpeta == "":
		for d in [OS.SYSTEM_DIR_DESKTOP, OS.SYSTEM_DIR_DOCUMENTS]:
			var c := OS.get_system_dir(d)
			if c != "" and DirAccess.dir_exists_absolute(c):
				carpeta = c
				break
		if carpeta == "":
			carpeta = ProjectSettings.globalize_path("user://")
	var base := carpeta.path_join("rendimiento-semilla-%s" % str(informe.get("fecha", "")).replace(":", "-").replace("T", "_"))
	var lineas := [
		"Prueba de rendimiento de la Semilla del Mundo",
		"Fecha: %s · versión %s" % [informe.get("fecha", ""), informe.get("version", "")],
		"Procesador: %s (%d núcleos) · Memoria: %s GB" % [informe.get("procesador", ""), informe.get("nucleos", 0), informe.get("memoria_gb", 0)],
		"Gráfica: %s (%s) · Dibujo: %s" % [informe.get("grafica", ""), informe.get("fabricante_grafica", ""), informe.get("dibujo", "")],
		"Sistema: %s · Ventana: %s · %d personajes en pantalla" % [informe.get("sistema", ""), informe.get("pantalla", ""), informe.get("personajes", 0)],
		"",
		"Calidad | FPS medio | FPS en los peores momentos | ms por cuadro | dibujos | triángulos",
	]
	var resultados: Dictionary = informe.get("resultados", {})
	for c in CALIDADES:
		if resultados.has(c):
			var r: Dictionary = resultados[c]
			lineas.append("%s | %s | %s | %s | %s | %s" % [c, r.get("fps_medio", 0), r.get("fps_bajo", 0), r.get("ms_cuadro", 0),
				r.get("dibujos", 0), r.get("triangulos", 0)])
	lineas.append("")
	lineas.append("Calidad recomendada para este computador: %s" % informe.get("recomendada", "baja"))
	var baja: Dictionary = resultados.get("baja", {})
	if informe.get("dibujo", "") == "forward_plus" and float(baja.get("fps_medio", 999.0)) < FPS_MEDIO_MINIMO:
		lineas.append("Va lento incluso en calidad baja: prueba Ajustes → Modo de dibujo → Liviano y repite la prueba.")
	var f := FileAccess.open(base + ".txt", FileAccess.WRITE)
	if f == null:
		return ""
	f.store_string("\n".join(lineas) + "\n")
	f.close()
	var j := FileAccess.open(base + ".json", FileAccess.WRITE)
	if j:
		j.store_string(JSON.stringify(informe, "  "))
	return base + ".txt"
