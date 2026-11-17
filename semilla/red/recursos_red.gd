extends Node
## Reparto del contenido propio de un mundo (modelos, texturas, sonidos) por la
## red. Va en la escena principal con el nombre "RecursosMundo", igual en el
## servidor y en los clientes (core/recursos.gd explica el formato).
##
##   Servidor: lee y revisa los archivos de la carpeta del mundo al arrancar y
##     solo entrega esos (por su huella SHA-256).
##   Cliente: al recibir el mundo sabe qué recursos usa; los que no tenga en
##     su caché (user://recursos/HUELLA.ext) los baja en trozos con confirmación,
##     comprueba la huella, los vuelve a revisar y se los da al mundo para que
##     los muestre. Mientras tanto el mundo se ve con sus colores normales.

const Recursos = preload("res://core/recursos.gd")
const Glb = preload("res://core/glb.gd")

## Caché de recursos descargados (cambia con --recursos=CARPETA; las pruebas usan una por proceso).
static var carpeta := "user://recursos"
const TROZO := 32 * 1024
const VENTANA := 4
const ESPERA_MAX_MS := 120000

var _mundo: Node                 # core/mundo.gd de esta escena
var _bytes := {}                 # servidor: huella -> bytes
var _envios := {}                # servidor: [peer, huella] -> {bytes, enviado, confirmado, desde}
var _declarados := {}            # cliente/servidor: nombre -> {tipo, extension, huella, tamano}
var _bajadas := {}               # cliente: huella -> {datos: StreamPeerBuffer, tamano, desde}
var _construidos := {}           # nombre -> Node3D / Texture2D / AudioStream
var _listo := false


func _ready() -> void:
	name = "RecursosMundo"
	DirAccess.make_dir_recursive_absolute(carpeta)


## Servidor: los recursos ya leídos y revisados (Recursos.leer_del_mundo).
## Devuelve la lista que se manda a los clientes junto con el mundo.
func preparar_servidor(mundo: Node, leidos: Dictionary) -> Dictionary:
	_mundo = mundo
	var anuncio := {}
	for nombre in leidos:
		var r: Dictionary = leidos[nombre]
		_bytes[r["huella"]] = r["bytes"]
		anuncio[nombre] = {"tipo": r["tipo"], "extension": r["extension"], "huella": r["huella"], "tamano": (r["bytes"] as PackedByteArray).size()}
	_declarados = anuncio
	# El servidor construye lo que necesita: los modelos sólidos chocan también aquí.
	var sin_pantalla := DisplayServer.get_name() == "headless"
	for nombre in leidos:
		var r: Dictionary = leidos[nombre]
		if sin_pantalla and r["tipo"] != "modelo":
			continue
		_construidos[nombre] = Recursos.construir(r["tipo"], r["extension"], r["bytes"])
	_terminar()
	if not leidos.is_empty():
		var total := 0
		for h in _bytes:
			total += (_bytes[h] as PackedByteArray).size()
		print("[Recursos] %d recursos del mundo listos para repartir (%.1f MB)." % [leidos.size(), total / 1048576.0])
	return anuncio


## Cliente: el mundo llegó con esta lista de recursos.
func preparar_cliente(mundo: Node, anuncio: Variant) -> void:
	_mundo = mundo
	_declarados = {}
	for nombre in _construidos:
		if _construidos[nombre] is Node:
			(_construidos[nombre] as Node).free()
	_construidos = {}
	_listo = false
	if not anuncio is Dictionary or anuncio.is_empty():
		return
	for nombre in anuncio:
		var r: Variant = anuncio[nombre]
		if not r is Dictionary or str(r.get("huella", "")).length() != 64:
			continue
		if not str(r["huella"]).is_valid_hex_number() or int(r.get("tamano", 0)) <= 0 \
				or int(r["tamano"]) > int(Recursos.MAX_BYTES.get(str(r.get("tipo", "")), 0)):
			continue
		_declarados[nombre] = r
	var faltan := 0
	for nombre in _declarados:
		var r: Dictionary = _declarados[nombre]
		if FileAccess.file_exists(_ruta(r)) or _bajadas.has(r["huella"]):
			continue
		faltan += 1
		_bajadas[r["huella"]] = {"datos": StreamPeerBuffer.new(), "tamano": int(r["tamano"]), "desde": Time.get_ticks_msec()}
		pedir.rpc_id(1, str(r["huella"]))
	if faltan > 0:
		print("[Recursos] Descargando %d recursos del mundo..." % faltan)
	_comprobar_listos()


func _exit_tree() -> void:
	# Las plantillas de los modelos no están en la escena: se liberan a mano.
	for nombre in _construidos:
		if _construidos[nombre] is Node:
			(_construidos[nombre] as Node).free()
	_construidos.clear()


## El recurso ya construido (o null si no existe o aún no llegó).
func obtener(nombre: String) -> Variant:
	return _construidos.get(nombre)


func listo() -> bool:
	return _listo


# --- Servidor ----------------------------------------------------------------

@rpc("any_peer", "call_remote", "reliable")
func pedir(huella: String) -> void:
	if not multiplayer.is_server():
		return
	var peer := multiplayer.get_remote_sender_id()
	# Solo los archivos de este mundo: nadie puede pedir otra cosa.
	if not _bytes.has(huella) or _envios.has([peer, huella]):
		return
	_envios[[peer, huella]] = {"bytes": _bytes[huella], "enviado": 0, "confirmado": 0, "desde": Time.get_ticks_msec()}


@rpc("any_peer", "call_remote", "reliable")
func confirmar(huella: String, indice: int) -> void:
	var e: Dictionary = _envios.get([multiplayer.get_remote_sender_id(), huella], {})
	if not e.is_empty() and indice + 1 > int(e["confirmado"]):
		e["confirmado"] = indice + 1
		e["desde"] = Time.get_ticks_msec()


# --- Cliente -----------------------------------------------------------------

@rpc("authority", "call_remote", "reliable")
func trozo(huella: String, indice: int, datos: PackedByteArray) -> void:
	var b: Dictionary = _bajadas.get(huella, {})
	if b.is_empty() or datos.size() > TROZO or indice * TROZO != (b["datos"] as StreamPeerBuffer).get_size():
		return
	(b["datos"] as StreamPeerBuffer).put_data(datos)
	b["desde"] = Time.get_ticks_msec()
	confirmar.rpc_id(1, huella, indice)
	if (b["datos"] as StreamPeerBuffer).get_size() < int(b["tamano"]):
		return
	var bytes: PackedByteArray = (b["datos"] as StreamPeerBuffer).data_array
	_bajadas.erase(huella)
	if Glb.huella(bytes) != huella:
		push_warning("[Recursos] Un recurso llegó dañado (la huella no coincide).")
		return
	for nombre in _declarados:
		var r: Dictionary = _declarados[nombre]
		if r["huella"] == huella:
			_guardar(_ruta(r), bytes)
			break
	_comprobar_listos()


func _comprobar_listos() -> void:
	if _listo or not _bajadas.is_empty():
		return
	for nombre in _declarados:
		var r: Dictionary = _declarados[nombre]
		var bytes := FileAccess.get_file_as_bytes(_ruta(r))
		if bytes.is_empty() or Glb.huella(bytes) != r["huella"]:
			continue
		# Se vuelve a revisar aquí: no se confía ni en el servidor.
		var revision := Recursos.validar(str(r["tipo"]), str(r["extension"]), bytes)
		if not revision["ok"]:
			push_warning("[Recursos] Recurso '%s' rechazado: %s" % [nombre, revision["motivo"]])
			continue
		_construidos[nombre] = Recursos.construir(str(r["tipo"]), str(r["extension"]), bytes)
	_terminar()
	if not _declarados.is_empty():
		print("[Recursos] %d de %d recursos del mundo listos." % [_construidos.size(), _declarados.size()])


func _terminar() -> void:
	_listo = true
	if _mundo and _mundo.has_method("aplicar_recursos"):
		_mundo.aplicar_recursos(self)


# --- Envío por trozos ---------------------------------------------------------

func _process(_delta: float) -> void:
	var ahora := Time.get_ticks_msec()
	for clave in _envios.keys():
		var e: Dictionary = _envios[clave]
		var bytes: PackedByteArray = e["bytes"]
		if int(e["confirmado"]) * TROZO >= bytes.size() or ahora - int(e["desde"]) > ESPERA_MAX_MS \
				or not int(clave[0]) in multiplayer.get_peers():
			_envios.erase(clave)
			continue
		while int(e["enviado"]) - int(e["confirmado"]) < VENTANA and int(e["enviado"]) * TROZO < bytes.size():
			var i: int = e["enviado"]
			trozo.rpc_id(int(clave[0]), clave[1], i, bytes.slice(i * TROZO, (i + 1) * TROZO))
			e["enviado"] = i + 1
	for huella in _bajadas.keys():
		if ahora - int(_bajadas[huella]["desde"]) > ESPERA_MAX_MS:
			push_warning("[Recursos] La descarga de un recurso se detuvo.")
			_bajadas.erase(huella)
			_comprobar_listos()  # se muestra lo que sí llegó


static func _ruta(r: Dictionary) -> String:
	return "%s/%s.%s" % [carpeta, r["huella"], r["extension"]]


static func _guardar(ruta: String, bytes: PackedByteArray) -> void:
	if FileAccess.file_exists(ruta):
		return
	var temporal := ruta + ".tmp"
	var archivo := FileAccess.open(temporal, FileAccess.WRITE)
	if archivo == null:
		return
	archivo.store_buffer(bytes)
	archivo.close()
	DirAccess.rename_absolute(temporal, ruta)
