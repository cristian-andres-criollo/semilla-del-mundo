extends Node
## Edición colaborativa: varios creadores editan el mismo mundo en vivo.
##
## Un creador abre una "sesión de edición" (es el anfitrión y su PC hace de
## servidor, como Cardinal en el juego) y los demás se unen por red.
##   - Al unirse, cada invitado recibe el mundo completo.
##   - Cada cambio viaja como una operación (editor/operaciones.gd). El
##     anfitrión la revisa, la aplica, comprueba que el mundo siga siendo válido
##     (Mundo.validar, límites de tamaño y cantidad) y la reparte a todos en el
##     mismo orden. Los invitados nunca cambian su mundo por su cuenta: solo
##     aplican lo que el anfitrión aceptó, así todos ven exactamente lo mismo.
##   - Cada creador ve el nombre y el cursor de los demás, y un aviso cuando
##     alguien entra o sale.
##   - Ctrl+Z deshace solo tus propios cambios.
##   - Solo el anfitrión guarda; después avisa la huella (MD5) del archivo y cada
##     invitado comprueba que su copia es idéntica.
##
## Habla el protocolo propio de la Semilla con el perfil del editor
## (red/protocolo.gd, especificacion/editor.md): cada RPC de este nodo es un
## mensaje JSON por WebSocket + TLS, así que cualquier programa que cumpla la
## especificación puede ser anfitrión o invitado.

const Operaciones = preload("res://editor/operaciones.gd")
const Protocolo = preload("res://red/protocolo.gd")
const Mundo = preload("res://core/mundo.gd")

const MAX_CREADORES := 8
const COLORES := ["#ffd34d", "#4dc3ff", "#ff6b9a", "#7dff7a", "#c98bff", "#ff9f43", "#43ffd9", "#ffffff"]
## Límite anti-spam por creador: ráfaga de 40 operaciones, luego 20 por segundo.
const OPS_POR_SEGUNDO := 20.0
const RAFAGA := 40.0
const ESPERA_PRESENTACION := 10.0
const INTERVALO_CURSOR := 0.1

## Invitado: el anfitrión guardó; `coincide` dice si la copia local es idéntica.
signal guardado_recibido(huella: String, coincide: bool)

var editor: Node
var es_anfitrion := false
## true mientras se edita en red (anfitrión, o invitado que ya recibió el mundo).
var activa := false
## id de red -> {"nombre", "color"}. Lo mantiene el anfitrión y lo reparte.
var creadores := {}
var nombre := ""

var _clave := ""
var _conectando := false
var _n := 0                 # número de la última operación repartida/aplicada
var _fichas := {}           # anfitrión: id -> [fichas, último tiempo]
var _pendientes := {}       # anfitrión: id -> momento en que se conectó sin presentarse
var _marcas := {}           # id -> Node3D con el cursor de otro creador
var _cursores_vistos := {}  # id -> true (para anunciarlo una sola vez en el registro)
var _ultimo_cursor := Vector3.INF
var _reloj_cursor := 0.0
var _regex_nombre := RegEx.create_from_string("^[A-Za-z0-9_]{3,16}$")
var _api: MultiplayerAPIExtension  # la red de la sesión (red/protocolo.gd, perfil "editor")


func _init() -> void:
	name = "Colaboracion"


## La red de la sesión se instala en este nodo (y solo en él) antes de usarse.
func _enter_tree() -> void:
	_api = Protocolo.new(self, "editor")
	get_tree().set_multiplayer(_api, get_path())


## Autoload "Red" (se busca así porque las pruebas con -s no lo conocen al compilar).
func _red() -> Node:
	return get_node("/root/Red")


func _exit_tree() -> void:
	if _api:
		_api.cerrar()
		get_tree().set_multiplayer(null, get_path())
		_api = null


# =============================================================================
# Abrir, unirse y salir
# =============================================================================

## Abre una sesión de edición con el mundo que ya está en el editor.
## Devuelve "" si salió bien, o el motivo del error.
func abrir(puerto: int, nombre_creador: String, clave: String) -> String:
	if activa or _conectando:
		return "Ya estás en una sesión de edición."
	if _regex_nombre.search(nombre_creador) == null:
		return "Tu nombre debe tener de 3 a 16 letras, números o _."
	if _red().iniciar_servidor_editor(_api, puerto) != OK:
		return "No se pudo abrir la sesión (¿puerto %d ocupado?)." % puerto
	_conectar_senales()
	nombre = nombre_creador
	_clave = clave
	es_anfitrion = true
	activa = true
	_n = 0
	creadores = {1: {"nombre": nombre, "color": COLORES[0]}}
	editor.al_cambiar_sesion()
	_avisar("Sesión de edición abierta en el puerto %d. Otros pueden unirse con tu IP." % puerto)
	return ""


## Se une a la sesión de otro creador. El mundo llega en bienvenida().
func unirse(ip: String, puerto: int, nombre_creador: String, clave: String) -> String:
	if activa or _conectando:
		return "Ya estás en una sesión de edición."
	if _regex_nombre.search(nombre_creador) == null:
		return "Tu nombre debe tener de 3 a 16 letras, números o _."
	ip = ip.strip_edges()
	if _red().unirse_editor(_api, ip if ip != "" else "127.0.0.1", puerto) != OK:
		return "No se pudo iniciar la conexión."
	_conectar_senales()
	nombre = nombre_creador
	_clave = clave
	_conectando = true
	editor.al_cambiar_sesion()
	return ""


func cerrar(motivo := "") -> void:
	var estaba := activa or _conectando
	if _api:
		_api.cerrar()
	activa = false
	_conectando = false
	es_anfitrion = false
	creadores.clear()
	_pendientes.clear()
	_fichas.clear()
	for id in _marcas.keys():
		_quitar_marca(id)
	if estaba:
		editor.al_cambiar_sesion()
		if motivo != "":
			_avisar(motivo)


func _conectar_senales() -> void:
	for par in [[multiplayer.peer_connected, _on_conectado_peer],
			[multiplayer.peer_disconnected, _on_desconectado_peer],
			[multiplayer.connected_to_server, _on_conectado],
			[multiplayer.connection_failed, _on_fallo_conexion],
			[multiplayer.server_disconnected, _on_servidor_perdido]]:
		if not par[0].is_connected(par[1]):
			par[0].connect(par[1])


# =============================================================================
# Cambios: lo que llama el editor
# =============================================================================

## Envía una operación. En el anfitrión se procesa al instante (devuelve si se
## aceptó); en un invitado se manda al anfitrión y la respuesta llega después.
func enviar(op: Dictionary) -> bool:
	if not activa:
		return false
	if es_anfitrion:
		return _procesar(op, 1)
	pedir_operacion.rpc_id(1, op)
	return true


func deshacer() -> bool:
	if not activa:
		return false
	if es_anfitrion:
		return _deshacer(1)
	pedir_deshacer.rpc_id(1)
	return true


func rehacer() -> bool:
	if not activa:
		return false
	if es_anfitrion:
		return _rehacer(1)
	pedir_rehacer.rpc_id(1)
	return true


## Anfitrión: avisa a los invitados que guardó y con qué huella.
func avisar_guardado(id_mundo: String, huella: String) -> void:
	if es_anfitrion and activa:
		for id in _invitados():
			mundo_guardado.rpc_id(id, id_mundo, huella)


# =============================================================================
# Anfitrión
# =============================================================================

func _on_conectado_peer(id: int) -> void:
	if es_anfitrion:
		_pendientes[id] = Time.get_ticks_msec()


func _on_desconectado_peer(id: int) -> void:
	if not es_anfitrion:
		return
	_pendientes.erase(id)
	_fichas.erase(id)
	if creadores.has(id):
		var quien: String = creadores[id]["nombre"]
		creadores.erase(id)
		editor.motor.olvidar(id)
		_quitar_marca(id)
		_repartir_creadores("%s salió de la sesión." % quien)


## Invitado → anfitrión: "quiero editar, soy este creador".
@rpc("any_peer", "call_remote", "reliable")
func presentarse(nombre_creador: Variant, clave: Variant) -> void:
	var id := multiplayer.get_remote_sender_id()
	if not es_anfitrion or not _pendientes.has(id):
		return
	_pendientes.erase(id)
	var motivo := ""
	if not nombre_creador is String or _regex_nombre.search(nombre_creador) == null:
		motivo = "El nombre debe tener de 3 a 16 letras, números o _."
	elif _clave != "" and (not clave is String or clave != _clave):
		motivo = "Clave de edición incorrecta."
	elif creadores.size() >= MAX_CREADORES:
		motivo = "La sesión está llena (máximo %d creadores)." % MAX_CREADORES
	else:
		for otro in creadores.values():
			if otro["nombre"].to_lower() == nombre_creador.to_lower():
				motivo = "Ya hay un creador llamado '%s' en la sesión." % nombre_creador
	if motivo != "":
		print("[Colab] Rechazado el creador %s: %s" % [str(nombre_creador).left(16), motivo])
		rechazo.rpc_id(id, motivo)
		_echar.call_deferred(id)
		return
	creadores[id] = {"nombre": nombre_creador, "color": _color_libre()}
	_fichas[id] = [RAFAGA, Time.get_ticks_msec()]
	bienvenida.rpc_id(id, editor.datos, editor.id_mundo, creadores, _n)
	_repartir_creadores("%s entró a editar." % nombre_creador, id)


## Invitado → anfitrión: pedido de cambio.
@rpc("any_peer", "call_remote", "reliable")
func pedir_operacion(op: Variant) -> void:
	var id := multiplayer.get_remote_sender_id()
	if not es_anfitrion or not creadores.has(id):
		return
	if not _gastar_ficha(id):
		operacion_rechazada.rpc_id(id, "Vas demasiado rápido; espera un momento.")
		return
	_procesar(op, id)


@rpc("any_peer", "call_remote", "reliable")
func pedir_deshacer() -> void:
	var id := multiplayer.get_remote_sender_id()
	if es_anfitrion and creadores.has(id) and _gastar_ficha(id):
		_deshacer(id)


@rpc("any_peer", "call_remote", "reliable")
func pedir_rehacer() -> void:
	var id := multiplayer.get_remote_sender_id()
	if es_anfitrion and creadores.has(id) and _gastar_ficha(id):
		_rehacer(id)


## Invitado → anfitrión: "mándame el mundo otra vez" (si algo no cuadra).
@rpc("any_peer", "call_remote", "reliable")
func pedir_mundo() -> void:
	var id := multiplayer.get_remote_sender_id()
	if es_anfitrion and creadores.has(id) and _gastar_ficha(id):
		bienvenida.rpc_id(id, editor.datos, editor.id_mundo, creadores, _n)


## Invitado → anfitrión: dónde está mi cursor.
@rpc("any_peer", "call_remote", "unreliable_ordered")
func mover_cursor(pos: Variant) -> void:
	var id := multiplayer.get_remote_sender_id()
	if not es_anfitrion or not creadores.has(id) or not _cursor_valido(pos):
		return
	_mostrar_cursor(id, pos)
	for otro in _invitados():
		if otro != id:
			cursor_de.rpc_id(otro, id, pos)


func _procesar(op: Variant, autor: int) -> bool:
	var resultado: Dictionary = editor.motor.procesar(op, autor)
	if resultado.has("error"):
		_rechazar(autor, resultado["error"])
		return false
	_repartir(resultado["op"], autor)
	return true


func _deshacer(autor: int) -> bool:
	var resultado: Dictionary = editor.motor.deshacer(autor)
	if resultado.has("error"):
		_rechazar(autor, resultado["error"])
		return false
	_repartir(resultado["op"], autor)
	return true


func _rehacer(autor: int) -> bool:
	var resultado: Dictionary = editor.motor.rehacer(autor)
	if resultado.has("error"):
		_rechazar(autor, resultado["error"])
		return false
	_repartir(resultado["op"], autor)
	return true


func _rechazar(autor: int, motivo: String) -> void:
	print("[Colab] Rechazada una operación de %s: %s" % [_nombre_de(autor), motivo])
	if autor == 1:
		editor.al_rechazar(motivo)
	else:
		operacion_rechazada.rpc_id(autor, motivo)


## El cambio ya está aplicado en el anfitrión: se reparte a todos, en orden.
func _repartir(op: Dictionary, autor: int) -> void:
	_n += 1
	for id in _invitados():
		operacion.rpc_id(id, op, autor, _n)
	editor.al_aplicar_operacion(op, autor)


func _repartir_creadores(aviso: String, excepto := 0) -> void:
	for id in _invitados():
		if id != excepto:
			creadores_cambiaron.rpc_id(id, creadores, aviso)
	_avisar(aviso)
	editor.al_cambiar_creadores()


func _gastar_ficha(id: int) -> bool:
	var ahora := Time.get_ticks_msec()
	var f: Array = _fichas.get(id, [RAFAGA, ahora])
	f[0] = minf(RAFAGA, f[0] + (ahora - f[1]) / 1000.0 * OPS_POR_SEGUNDO)
	f[1] = ahora
	_fichas[id] = f
	if f[0] < 1.0:
		return false
	f[0] -= 1.0
	return true


func _echar(id: int) -> void:
	await get_tree().create_timer(0.3).timeout
	if multiplayer.multiplayer_peer and es_anfitrion:
		multiplayer.multiplayer_peer.disconnect_peer(id)


func _color_libre() -> String:
	var usados := creadores.values().map(func(c: Dictionary) -> String: return c["color"])
	for c in COLORES:
		if not usados.has(c):
			return c
	return COLORES[creadores.size() % COLORES.size()]


func _invitados() -> Array:
	# Solo los que siguen conectados (dos pueden salir en el mismo instante).
	var conectados := multiplayer.get_peers() if multiplayer.multiplayer_peer else PackedInt32Array()
	return creadores.keys().filter(func(id: int) -> bool: return id != 1 and conectados.has(id))


# =============================================================================
# Invitado
# =============================================================================

func _on_conectado() -> void:
	print("[Colab] Conectado; presentándome como '%s'." % nombre)
	presentarse.rpc_id(1, nombre, _clave)


func _on_fallo_conexion() -> void:
	cerrar("No se pudo conectar con la sesión de edición. ¿Está abierta?")


func _on_servidor_perdido() -> void:
	cerrar("Se cerró la sesión del anfitrión. Sigues con una copia local del mundo.")


@rpc("authority", "call_remote", "reliable")
func bienvenida(mundo: Variant, id_mundo: Variant, lista: Variant, n: Variant) -> void:
	if not mundo is Dictionary or not lista is Dictionary or not n is int:
		return
	var error := Mundo.validar(mundo)
	if error == "" and not _ids_validos(mundo):
		error = "faltan identificadores de edición"
	if error != "":
		cerrar("El anfitrión envió un mundo inválido: " + error)
		return
	var primera := not activa
	_conectando = false
	activa = true
	_n = n
	creadores = lista
	editor.recibir_mundo(mundo, str(id_mundo))
	editor.al_cambiar_creadores()
	if primera:
		_avisar("Editando '%s' con %s." % [mundo.get("nombre", ""), _lista_nombres()])


@rpc("authority", "call_remote", "reliable")
func rechazo(motivo: String) -> void:
	cerrar("No pudiste entrar a la sesión: " + motivo)


@rpc("authority", "call_remote", "reliable")
func operacion(op: Dictionary, autor: int, n: int) -> void:
	if not activa or es_anfitrion:
		return
	if n != _n + 1:
		print("[Colab] Me salté un cambio (%d → %d); pido el mundo otra vez." % [_n, n])
		pedir_mundo.rpc_id(1)
		return
	var inversa := Operaciones.aplicar(editor.datos, op)
	if inversa.has("error"):
		print("[Colab] Mi copia no cuadra (%s); pido el mundo otra vez." % inversa["error"])
		pedir_mundo.rpc_id(1)
		return
	_n = n
	editor.al_aplicar_operacion(op, autor)


@rpc("authority", "call_remote", "reliable")
func operacion_rechazada(motivo: String) -> void:
	print("[Colab] El anfitrión rechazó mi cambio: " + motivo)
	editor.al_rechazar(motivo)


@rpc("authority", "call_remote", "reliable")
func creadores_cambiaron(lista: Dictionary, aviso: String) -> void:
	creadores = lista
	for id in _marcas.keys():
		if not creadores.has(id):
			_quitar_marca(id)
	editor.al_cambiar_creadores()
	_avisar(aviso)


@rpc("authority", "call_remote", "unreliable_ordered")
func cursor_de(id: int, pos: Vector3) -> void:
	if activa and creadores.has(id):
		_mostrar_cursor(id, pos)


@rpc("authority", "call_remote", "reliable")
func mundo_guardado(id_mundo: String, huella_anfitrion: String) -> void:
	var mia := Operaciones.huella(editor.datos)
	if mia == huella_anfitrion:
		_avisar("El anfitrión guardó '%s'. Tu copia es idéntica (huella %s)." % [id_mundo, mia])
	else:
		_avisar("El anfitrión guardó '%s', pero tu copia difiere (%s ≠ %s); pidiendo el mundo." % [id_mundo, mia, huella_anfitrion])
		pedir_mundo.rpc_id(1)
	guardado_recibido.emit(huella_anfitrion, mia == huella_anfitrion)


func _ids_validos(d: Dictionary) -> bool:
	for lista in Operaciones.LISTAS:
		for e in d.get(lista, []):
			if not e is Dictionary or not e.get("_id") is String:
				return false
	return true


# =============================================================================
# Cursores de los demás
# =============================================================================

func _process(delta: float) -> void:
	if es_anfitrion:
		_echar_lentos()
	if not activa:
		return
	_reloj_cursor += delta
	if _reloj_cursor < INTERVALO_CURSOR:
		return
	_reloj_cursor = 0.0
	var pos: Variant = editor.posicion_cursor()
	if pos == null or pos.distance_to(_ultimo_cursor) < 0.05:
		return
	_ultimo_cursor = pos
	if es_anfitrion:
		for id in _invitados():
			cursor_de.rpc_id(id, 1, pos)
	else:
		mover_cursor.rpc_id(1, pos)


func _echar_lentos() -> void:
	var ahora := Time.get_ticks_msec()
	for id in _pendientes.keys():
		if ahora - _pendientes[id] > ESPERA_PRESENTACION * 1000.0:
			_pendientes.erase(id)
			multiplayer.multiplayer_peer.disconnect_peer(id)


func _cursor_valido(pos: Variant) -> bool:
	return pos is Vector3 and pos.is_finite() and absf(pos.x) <= Operaciones.LIMITE_COORDENADA \
		and absf(pos.y) <= Operaciones.LIMITE_COORDENADA and absf(pos.z) <= Operaciones.LIMITE_COORDENADA


## Un cono del color del creador con su nombre encima.
func _mostrar_cursor(id: int, pos: Vector3) -> void:
	if not _cursores_vistos.has(id):
		_cursores_vistos[id] = true
		print("[Colab] Veo el cursor de %s." % _nombre_de(id))
	var marca: Node3D = _marcas.get(id)
	if marca == null or not is_instance_valid(marca):
		marca = _crear_marca(id)
	var tween := marca.create_tween()
	tween.tween_property(marca, "position", pos, INTERVALO_CURSOR)


func _crear_marca(id: int) -> Node3D:
	var color := Color.from_string(str(creadores.get(id, {}).get("color", "#ffffff")), Color.WHITE)
	var marca := Node3D.new()
	var cono := MeshInstance3D.new()
	var malla := CylinderMesh.new()
	malla.top_radius = 0.35
	malla.bottom_radius = 0.0
	malla.height = 0.8
	cono.mesh = malla
	cono.position.y = 0.4
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.emission_enabled = true
	material.emission = color
	material.emission_energy_multiplier = 0.6
	cono.material_override = material
	cono.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	marca.add_child(cono)
	var etiqueta := Label3D.new()
	etiqueta.text = _nombre_de(id)
	etiqueta.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	etiqueta.position.y = 1.25
	etiqueta.modulate = color
	etiqueta.font_size = 72
	etiqueta.pixel_size = 0.014
	etiqueta.outline_size = 12
	etiqueta.no_depth_test = true
	marca.add_child(etiqueta)
	editor.add_child(marca)
	_marcas[id] = marca
	return marca


func _quitar_marca(id: int) -> void:
	var marca: Variant = _marcas.get(id)
	if marca != null and is_instance_valid(marca):
		marca.queue_free()
	_marcas.erase(id)
	_cursores_vistos.erase(id)


# =============================================================================
# Utilidades
# =============================================================================

func _nombre_de(id: int) -> String:
	return str(creadores.get(id, {}).get("nombre", "creador %d" % id))


func _lista_nombres() -> String:
	var nombres := []
	for id in creadores:
		nombres.append(creadores[id]["nombre"] + (" (anfitrión)" if id == 1 else ""))
	return ", ".join(nombres)


## Texto con los creadores y sus colores, para el panel del editor.
func texto_creadores() -> String:
	var partes := []
	for id in creadores:
		var c: Dictionary = creadores[id]
		var yo: bool = id == multiplayer.get_unique_id() if multiplayer.multiplayer_peer else false
		partes.append("[color=%s]●[/color] %s%s%s" % [c["color"], c["nombre"],
			" (anfitrión)" if id == 1 else "", " (tú)" if yo else ""])
	return "\n".join(partes)


func _avisar(texto: String) -> void:
	editor.poner_estado(texto)  # también lo escribe en el registro
