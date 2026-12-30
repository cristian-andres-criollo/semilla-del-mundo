extends Node
## Reparto de avatares VRM por la red (Fase D). Va en la escena principal con
## el nombre "Avatares", igual en el servidor y en los clientes.
##
## Cada jugador elige SU archivo .vrm (--avatar=RUTA o el botón del menú):
##   1. Al entrar, el cliente ofrece su huella SHA-256 (ofrecer).
##   2. Si el servidor no tiene ese avatar, se lo pide (pedir_subida) y el
##      cliente lo sube en trozos. El servidor lo VALIDA (core/avatar.gd) y
##      lo guarda en su caché (user://avatares/HUELLA.vrm).
##   3. El servidor anuncia a todos "el jugador N usa el avatar H" (asignar).
##   4. Quien no lo tenga lo baja del servidor en trozos, comprueba la huella,
##      lo vuelve a validar y lo pone en el jugador.
## Si un avatar ya está en la caché no se vuelve a enviar (por ejemplo, al
## viajar a un mundo donde ya estuviste). El servidor sin pantalla nunca
## construye avatares: solo los valida y los reparte.
##
## Los trozos van con confirmación (como mucho VENTANA trozos sin confirmar)
## para no llenar la conexión y que el juego siga fluido mientras tanto.

const Avatar = preload("res://core/avatar.gd")

## Caché de avatares (cambia con --avatares=CARPETA; las pruebas usan una por proceso).
static var carpeta := "user://avatares"
const TROZO := 32 * 1024
const VENTANA := 4
const ESPERA_MAX_MS := 90000         # una subida o bajada parada más que esto se cancela
const MAX_SUBIDAS_POR_JUGADOR := 3   # avatares distintos por conexión (anti-spam)
const MAX_CACHE := 512 * 1024 * 1024 # el servidor borra los más viejos al pasar de aquí

## Servidor: peer -> huella del avatar que usa.
var _asignados := {}
## Servidor: peer -> {huella, tamano, datos, recibido, desde}
var _subidas := {}
var _subidas_por_peer := {}
## Servidor: [peer, huella] -> {bytes, enviado, confirmado}
var _envios := {}
## Cliente: huella -> {tamano, datos, desde}
var _bajadas := {}
## Cliente: lo que se está subiendo {huella, bytes, enviado, confirmado}
var _mi_subida := {}
## Cliente: huellas ya construidas o en construcción (huella -> Node3D modelo o null)
var _construidos := {}
var _en_hilo := {}  # huella -> id de tarea de WorkerThreadPool
## Ambos: peer -> huella, tal como lo anuncia el servidor
var _mapa := {}


## Servidor: si este mundo deja ver los avatares propios (conversion.avatares; lo pone el Cardinal).
var permitidos := true

func _ready() -> void:
	name = "Avatares"
	add_to_group("avatares")
	DirAccess.make_dir_recursive_absolute(carpeta)
	multiplayer.peer_connected.connect(_on_conectado)
	multiplayer.peer_disconnected.connect(_on_desconectado)


# --- Elegir el avatar propio (cliente) ---------------------------------------

## Copia un .vrm a la caché y lo deja como avatar de este jugador.
## Devuelve {ok, huella, titulo} o {ok: false, motivo}.
static func elegir(ruta: String) -> Dictionary:
	if not FileAccess.file_exists(ruta):
		return {"ok": false, "motivo": "No existe el archivo %s." % ruta}
	if FileAccess.get_size(ruta) > Avatar.MAX_BYTES:
		return {"ok": false, "motivo": "El avatar pesa más de %d MB." % (Avatar.MAX_BYTES / 1048576)}
	var bytes := FileAccess.get_file_as_bytes(ruta)
	var info := Avatar.validar(bytes)
	if not info["ok"]:
		return info
	var huella := Avatar.huella(bytes)
	_guardar(huella, bytes)
	var archivo := FileAccess.open(_actual(), FileAccess.WRITE)
	if archivo:
		archivo.store_string(huella)
	return {"ok": true, "huella": huella, "titulo": info["titulo"]}


## Deja de usar avatar (vuelve la cápsula de color).
static func quitar() -> void:
	if FileAccess.file_exists(_actual()):
		DirAccess.remove_absolute(_actual())


## Huella del avatar elegido la última vez ("" si ninguno o ya no está).
static func elegido() -> String:
	if not FileAccess.file_exists(_actual()):
		return ""
	var huella := FileAccess.get_file_as_string(_actual()).strip_edges()
	return huella if Avatar.huella_valida(huella) and FileAccess.file_exists(_ruta(huella)) else ""


## Cliente: al conectarse, ofrece su avatar al servidor ("" = ninguno).
func ofrecer_mio(huella: String) -> void:
	var tamano := 0
	if huella != "":
		tamano = FileAccess.get_size(_ruta(huella))
	if multiplayer.is_server():
		_ofrecer_de(1, huella, tamano)  # el anfitrión: ya está en su propia caché
	else:
		ofrecer.rpc_id(1, huella, tamano)


# --- Servidor ----------------------------------------------------------------

func _on_conectado(id: int) -> void:
	if multiplayer.is_server():
		todos.rpc_id(id, _asignados.duplicate())


func _on_desconectado(id: int) -> void:
	_subidas.erase(id)
	_subidas_por_peer.erase(id)
	for clave in _envios.keys():
		if clave[0] == id:
			_envios.erase(clave)
	if multiplayer.is_server() and _asignados.has(id):
		_poner(id, "")
	_mapa.erase(id)


@rpc("any_peer", "call_remote", "reliable")
func ofrecer(huella: String, tamano: int) -> void:
	if multiplayer.is_server():
		_ofrecer_de(multiplayer.get_remote_sender_id(), huella, tamano)


func _ofrecer_de(id: int, huella: String, tamano: int) -> void:
	if huella != "" and not permitidos:
		return   # este mundo usa su propia apariencia (conversion.avatares = false)
	if huella == "":
		if _asignados.has(id):
			_poner(id, "")
		return
	if not Avatar.huella_valida(huella) or tamano <= 0 or tamano > Avatar.MAX_BYTES:
		_avisar(id, "Avatar rechazado: tamaño o huella no válidos.")
		return
	if FileAccess.file_exists(_ruta(huella)):
		_poner(id, huella)
		return
	var veces: int = _subidas_por_peer.get(id, 0)
	if veces >= MAX_SUBIDAS_POR_JUGADOR:
		_avisar(id, "Demasiados avatares distintos en esta conexión.")
		return
	_subidas_por_peer[id] = veces + 1
	_subidas[id] = {"huella": huella, "tamano": tamano, "datos": StreamPeerBuffer.new(), "desde": Time.get_ticks_msec()}
	print("[Avatares] Recibiendo el avatar de %d (%.1f MB)..." % [id, tamano / 1048576.0])
	pedir_subida.rpc_id(id, huella)


@rpc("any_peer", "call_remote", "reliable")
func subir_trozo(huella: String, indice: int, datos: PackedByteArray) -> void:
	if not multiplayer.is_server():
		return
	var id := multiplayer.get_remote_sender_id()
	var s: Dictionary = _subidas.get(id, {})
	if s.is_empty() or s["huella"] != huella or datos.size() > TROZO \
			or indice * TROZO != (s["datos"] as StreamPeerBuffer).get_size():
		return
	(s["datos"] as StreamPeerBuffer).put_data(datos)  # crece sin copiar todo cada vez
	s["desde"] = Time.get_ticks_msec()
	var recibido := (s["datos"] as StreamPeerBuffer).get_size()
	if recibido > int(s["tamano"]):
		_subidas.erase(id)
		_avisar(id, "Avatar rechazado: llegó más de lo anunciado.")
		return
	trozo_recibido.rpc_id(id, huella, indice)
	if recibido < int(s["tamano"]):
		return
	_subidas.erase(id)
	var bytes: PackedByteArray = (s["datos"] as StreamPeerBuffer).data_array
	if Avatar.huella(bytes) != huella:
		_avisar(id, "Avatar rechazado: llegó dañado (la huella no coincide).")
		return
	var info := Avatar.validar(bytes)
	if not info["ok"]:
		print("[Avatares] Avatar de %d rechazado: %s" % [id, info["motivo"]])
		_avisar(id, "Avatar rechazado: " + str(info["motivo"]))
		return
	_guardar(huella, bytes)
	_limpiar_cache()
	print("[Avatares] Avatar de %d recibido y validado ('%s', VRM %s)." % [id, info["titulo"], "1.0" if info["version"] == 1 else "0.x"])
	_poner(id, huella)


## Un cliente pide un avatar que alguien usa en este mundo.
@rpc("any_peer", "call_remote", "reliable")
func pedir_descarga(huella: String) -> void:
	if not multiplayer.is_server():
		return
	var id := multiplayer.get_remote_sender_id()
	# Solo avatares en uso: nadie puede pedir archivos al azar.
	if not Avatar.huella_valida(huella) or not huella in _asignados.values() or _envios.has([id, huella]):
		return
	var bytes := FileAccess.get_file_as_bytes(_ruta(huella))
	if bytes.is_empty():
		return
	_envios[[id, huella]] = {"bytes": bytes, "enviado": 0, "confirmado": 0, "desde": Time.get_ticks_msec()}


@rpc("any_peer", "call_remote", "reliable")
func trozo_bajado(huella: String, indice: int) -> void:
	var e: Dictionary = _envios.get([multiplayer.get_remote_sender_id(), huella], {})
	if not e.is_empty() and indice + 1 > int(e["confirmado"]):
		e["confirmado"] = indice + 1
		e["desde"] = Time.get_ticks_msec()


func _poner(id: int, huella: String) -> void:
	if huella == "":
		_asignados.erase(id)
	else:
		_asignados[id] = huella
	asignar.rpc(id, huella)
	asignar(id, huella)  # también aquí: el anfitrión ve a los jugadores


func _avisar(id: int, texto: String) -> void:
	var main := get_parent()
	if main and main.has_method("mostrar_mensaje"):
		main.mostrar_mensaje.rpc_id(id, texto)


# --- Cliente -----------------------------------------------------------------

@rpc("authority", "call_remote", "reliable")
func todos(mapa: Dictionary) -> void:
	for id in mapa:
		asignar(int(id), str(mapa[id]))


@rpc("authority", "call_remote", "reliable")
func asignar(id: int, huella: String) -> void:
	if huella == "":
		_mapa.erase(id)
	else:
		_mapa[id] = huella
	_aplicar_a(id)
	if huella != "" and not FileAccess.file_exists(_ruta(huella)) and not _bajadas.has(huella) \
			and not multiplayer.is_server():
		_bajadas[huella] = {"datos": StreamPeerBuffer.new(), "desde": Time.get_ticks_msec()}
		print("[Avatares] Descargando un avatar...")
		pedir_descarga.rpc_id(1, huella)


@rpc("authority", "call_remote", "reliable")
func pedir_subida(huella: String) -> void:
	var bytes := FileAccess.get_file_as_bytes(_ruta(huella))
	if bytes.is_empty():
		return
	print("[Avatares] Subiendo mi avatar al servidor (%.1f MB)..." % [bytes.size() / 1048576.0])
	_mi_subida = {"huella": huella, "bytes": bytes, "enviado": 0, "confirmado": 0}


@rpc("authority", "call_remote", "reliable")
func trozo_recibido(huella: String, indice: int) -> void:
	if not _mi_subida.is_empty() and _mi_subida["huella"] == huella:
		_mi_subida["confirmado"] = maxi(int(_mi_subida["confirmado"]), indice + 1)
		if int(_mi_subida["confirmado"]) * TROZO >= (_mi_subida["bytes"] as PackedByteArray).size():
			print("[Avatares] Mi avatar llegó al servidor.")
			_mi_subida = {}


@rpc("authority", "call_remote", "reliable")
func bajar_trozo(huella: String, indice: int, tamano: int, datos: PackedByteArray) -> void:
	var b: Dictionary = _bajadas.get(huella, {})
	if b.is_empty() or indice * TROZO != (b["datos"] as StreamPeerBuffer).get_size() or tamano > Avatar.MAX_BYTES:
		return
	(b["datos"] as StreamPeerBuffer).put_data(datos)
	b["desde"] = Time.get_ticks_msec()
	trozo_bajado.rpc_id(1, huella, indice)
	if (b["datos"] as StreamPeerBuffer).get_size() < tamano:
		return
	var bytes: PackedByteArray = (b["datos"] as StreamPeerBuffer).data_array
	_bajadas.erase(huella)
	if Avatar.huella(bytes) != huella:
		push_warning("[Avatares] Un avatar llegó dañado (la huella no coincide).")
		return
	_guardar(huella, bytes)
	print("[Avatares] Avatar descargado (%.1f MB)." % [bytes.size() / 1048576.0])
	for id in _mapa:
		if _mapa[id] == huella:
			_aplicar_a(id)


## Un jugador apareció en la escena: si ya se sabe su avatar, ponérselo.
func jugador_aparecio(jugador: Node) -> void:
	_aplicar_a(jugador.peer_id)


func _aplicar_a(id: int) -> void:
	if multiplayer.is_server() and DisplayServer.get_name() == "headless":
		return  # un servidor dedicado no dibuja: no construye avatares
	var jugador := _jugador(id)
	if jugador == null:
		return
	var huella: String = _mapa.get(id, "")
	if huella == "":
		jugador.poner_avatar(null, "")
		return
	if jugador.avatar_huella == huella or not FileAccess.file_exists(_ruta(huella)):
		return
	if _construidos.has(huella) and _construidos[huella] != null:
		jugador.poner_avatar((_construidos[huella] as Node3D).duplicate(), huella)
		return
	if _en_hilo.has(huella) or _construidos.has(huella):
		return  # se está construyendo, o ya falló una vez
	# Construir lleva unas décimas de segundo: en otro hilo para no trabar el juego.
	var bytes := FileAccess.get_file_as_bytes(_ruta(huella))
	_en_hilo[huella] = WorkerThreadPool.add_task(func() -> void:
		var modelo := Avatar.construir(bytes)
		_construido.call_deferred(huella, modelo))


func _construido(huella: String, modelo: Node3D) -> void:
	if not _en_hilo.has(huella):  # la escena ya se estaba cerrando
		if modelo:
			modelo.free()
		return
	if _en_hilo.has(huella):
		WorkerThreadPool.wait_for_task_completion(_en_hilo[huella])
		_en_hilo.erase(huella)
	_construidos[huella] = modelo  # null = inválido (no se reintenta)
	if modelo == null:
		push_warning("[Avatares] No se pudo construir un avatar: se usa la cápsula.")
		return
	print("[Avatares] Avatar '%s' listo (%.2f m)." % [modelo.get_meta("titulo", ""), float(modelo.get_meta("altura", 0.0))])
	for id in _mapa:
		if _mapa[id] == huella:
			var jugador := _jugador(id)
			if jugador and jugador.avatar_huella != huella:
				jugador.poner_avatar(modelo.duplicate(), huella)


func _exit_tree() -> void:
	# La escena se cierra (por ejemplo, al viajar): esperar a los hilos pendientes.
	for huella in _en_hilo:
		WorkerThreadPool.wait_for_task_completion(_en_hilo[huella])
	_en_hilo.clear()
	for huella in _construidos:
		if _construidos[huella] != null:
			(_construidos[huella] as Node3D).free()
	_construidos.clear()


func _jugador(id: int) -> Node:
	for j in get_tree().get_nodes_in_group("jugadores"):
		if j.peer_id == id:
			return j
	return null


# --- Envío por trozos (los dos lados) ------------------------------------------

func _process(_delta: float) -> void:
	var ahora := Time.get_ticks_msec()
	# Cliente: subir mi avatar.
	if not _mi_subida.is_empty():
		var bytes: PackedByteArray = _mi_subida["bytes"]
		while int(_mi_subida["enviado"]) - int(_mi_subida["confirmado"]) < VENTANA \
				and int(_mi_subida["enviado"]) * TROZO < bytes.size():
			var i: int = _mi_subida["enviado"]
			subir_trozo.rpc_id(1, _mi_subida["huella"], i, bytes.slice(i * TROZO, (i + 1) * TROZO))
			_mi_subida["enviado"] = i + 1
	# Servidor: enviar avatares a quien los pidió.
	for clave in _envios.keys():
		var e: Dictionary = _envios[clave]
		var bytes: PackedByteArray = e["bytes"]
		if int(e["confirmado"]) * TROZO >= bytes.size() or ahora - int(e["desde"]) > ESPERA_MAX_MS \
				or not int(clave[0]) in multiplayer.get_peers():
			_envios.erase(clave)
			continue
		while int(e["enviado"]) - int(e["confirmado"]) < VENTANA and int(e["enviado"]) * TROZO < bytes.size():
			var i: int = e["enviado"]
			bajar_trozo.rpc_id(int(clave[0]), clave[1], i, bytes.size(), bytes.slice(i * TROZO, (i + 1) * TROZO))
			e["enviado"] = i + 1
	# Subidas y bajadas paradas demasiado tiempo.
	for id in _subidas.keys():
		if ahora - int(_subidas[id]["desde"]) > ESPERA_MAX_MS:
			_subidas.erase(id)
	for huella in _bajadas.keys():
		if ahora - int(_bajadas[huella]["desde"]) > ESPERA_MAX_MS:
			_bajadas.erase(huella)


# --- Caché -----------------------------------------------------------------------

## Archivo con la huella del avatar elegido la última vez.
static func _actual() -> String:
	return carpeta + "/actual.txt"


static func _ruta(huella: String) -> String:
	return "%s/%s.vrm" % [carpeta, huella]


static func _guardar(huella: String, bytes: PackedByteArray) -> void:
	DirAccess.make_dir_recursive_absolute(carpeta)
	if FileAccess.file_exists(_ruta(huella)):
		return
	var temporal := _ruta(huella) + ".tmp"
	var archivo := FileAccess.open(temporal, FileAccess.WRITE)
	if archivo == null:
		push_error("[Avatares] No se pudo guardar el avatar en %s" % carpeta)
		return
	archivo.store_buffer(bytes)
	archivo.close()
	DirAccess.rename_absolute(temporal, _ruta(huella))


## Si la caché pasa de MAX_CACHE, borra los avatares más viejos que no estén en uso.
func _limpiar_cache() -> void:
	var dir := DirAccess.open(carpeta)
	if dir == null:
		return
	var archivos := []
	var total := 0
	for nombre in dir.get_files():
		if nombre.ends_with(".vrm"):
			var ruta := carpeta + "/" + nombre
			var tamano := FileAccess.get_size(ruta)
			total += tamano
			archivos.append([FileAccess.get_modified_time(ruta), ruta, tamano, nombre.trim_suffix(".vrm")])
	archivos.sort()
	for a in archivos:
		if total <= MAX_CACHE:
			break
		if not a[3] in _asignados.values():
			DirAccess.remove_absolute(a[1])
			total -= int(a[2])
