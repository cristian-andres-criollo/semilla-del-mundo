extends Node
## Sonda de acoplamiento dinámico (investigación, línea 1 del tratado MVJM).
##
## Mientras el motor corre, recorre cada segundo el árbol de escena y anota cada
## conexión de señal que existe de verdad: quién publica (el script del emisor),
## qué señal, quién se suscribe (el script del receptor) y con qué método. Así se
## obtiene el grafo publicar/suscribir real, que un análisis estático no ve
## (señales conectadas en tiempo de ejecución, lambdas, nodos creados con .new()).
## También cuenta cuántos nodos de cada script hubo a la vez como máximo.
##
## Se activa con --sonda=ARCHIVO.json (red/red.gd la carga si existe; la carpeta
## herramientas/ no va en los ejecutables publicados). El archivo se reescribe
## cada segundo con todo lo visto hasta ese momento; lo lee
## investigacion/acoplamiento.py --dinamico ARCHIVO.json.

var ruta := ""
var _conexiones := {}   # "emisor|señal|receptor|método" -> {emisor, senal, receptor, metodo, veces}
var _instancias := {}   # script -> máximo de nodos vivos a la vez
var _muestras := 0
var _inicio := 0


func _ready() -> void:
	name = "SondaAcoplamiento"
	process_mode = Node.PROCESS_MODE_ALWAYS
	_inicio = Time.get_ticks_msec()
	var reloj := Timer.new()
	reloj.wait_time = 1.0
	reloj.autostart = true
	reloj.timeout.connect(_muestrear)
	add_child(reloj)
	print("[Sonda] Registrando el acoplamiento dinámico en %s" % ProjectSettings.globalize_path(ruta))


func _exit_tree() -> void:
	_muestrear()


static func _script_de(objeto: Object) -> String:
	if objeto == null:
		return ""
	var script: Variant = objeto.get_script()
	if script is Script and (script as Script).resource_path != "":
		return (script as Script).resource_path
	return objeto.get_class()  # nodos del motor (Timer, HTTPRequest...)


func _muestrear() -> void:
	if not is_inside_tree():
		return
	_muestras += 1
	var conteo := {}
	var pendientes: Array[Node] = [get_tree().root]
	while not pendientes.is_empty():
		var nodo: Node = pendientes.pop_back()
		pendientes.append_array(nodo.get_children())
		if nodo == self or is_ancestor_of(nodo):
			continue
		var emisor := _script_de(nodo)
		conteo[emisor] = int(conteo.get(emisor, 0)) + 1
		for senal in nodo.get_signal_list():
			for c in nodo.get_signal_connection_list(senal["name"]):
				var llamada: Callable = c["callable"]
				var receptor := _script_de(llamada.get_object())
				var metodo := "<lambda>" if llamada.is_custom() else str(llamada.get_method())
				var clave := "%s|%s|%s|%s" % [emisor, senal["name"], receptor, metodo]
				if not _conexiones.has(clave):
					_conexiones[clave] = {"emisor": emisor, "senal": str(senal["name"]), "receptor": receptor, "metodo": metodo, "muestras": 0}
				_conexiones[clave]["muestras"] += 1
	for s in conteo:
		_instancias[s] = maxi(int(_instancias.get(s, 0)), int(conteo[s]))
	_guardar()


## Los argumentos del programa, sin contraseñas ni claves (el informe se publica).
static func _argumentos_sin_secretos() -> PackedStringArray:
	var limpios := PackedStringArray()
	for arg in OS.get_cmdline_user_args():
		var nombre := arg.get_slice("=", 0)
		if nombre.contains("contrasena") or nombre.contains("clave") or nombre.contains("llave") or nombre.contains("key"):
			limpios.append(nombre + "=***")
		else:
			limpios.append(arg)
	return limpios


func _guardar() -> void:
	var lista := _conexiones.values()
	lista.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["emisor"] + a["senal"] < b["emisor"] + b["senal"])
	var datos := {
		"descripcion": "%d muestras en %.0f s; argumentos: %s" % [_muestras,
			(Time.get_ticks_msec() - _inicio) / 1000.0, " ".join(_argumentos_sin_secretos())],
		"conexiones": lista,
		"instancias_maximas": _instancias,
	}
	var archivo := FileAccess.open(ruta, FileAccess.WRITE)
	if archivo:
		archivo.store_string(JSON.stringify(datos, "\t"))
		archivo.close()
