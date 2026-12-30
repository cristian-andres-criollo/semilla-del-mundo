extends MultiplayerAPIExtension
## El protocolo propio de la Semilla (especificacion/protocolo.md): WebSocket
## sobre TLS con mensajes JSON. Reemplaza al sistema de red interno de Godot.
##
## Se instala en la escena principal (main.gd) con SceneTree.set_multiplayer.
## El resto del código no cambia: sigue usando @rpc, "rpc_id(...)",
## "multiplayer.is_server()"... Esta capa traduce cada llamada a un mensaje del
## protocolo (por ejemplo, jugador.mostrar_golpe.rpc(7) → {"t":"efecto",
## "tipo":"golpe","id":5,"cantidad":7}) y cada mensaje recibido a la llamada.
## Por eso cualquier programa que hable el protocolo, en cualquier lenguaje,
## puede ser cliente o servidor de la Semilla.
##
## Jugadores, enemigos y objetos son «entidades» (red/aparecedor.gd): el
## servidor envía aparecer / desaparecer / estado (posiciones, 30 por segundo)
## / cambio (vida, nivel, inventario...).
##
## Solo se aceptan los mensajes de cada sentido (lo que un cliente puede pedir y
## lo que un servidor puede mandar), con sus campos convertidos al tipo esperado.
##
## La misma capa sirve a la edición colaborativa (editor/colaboracion.gd) con el
## perfil "editor": la misma conexión, el mismo saludo y el mismo latido, pero
## con sus propios mensajes (especificacion/editor.md) y el subprotocolo
## semilla-editor.1, así un cliente del juego nunca entra en una sesión de
## edición ni al revés.

const Entidades = preload("res://core/entidades.gd")
const Clases = preload("res://red/clases.gd")
const Retroceso = preload("res://core/retroceso.gd")

const VERSION := 1
const MOTOR := "semilla"
const SUBPROTOCOLO := "semilla.1"
const SUBPROTOCOLO_EDITOR := "semilla-editor.1"
const MAX_MENSAJE := 64 * 1024
const MAX_MUNDO := 8 * 1024 * 1024
const MAX_CONEXIONES := 64
const ESPERA_HOLA_MS := 10000
const LATIDO_MS := 5000
const PERDIDA_MS := 15000
const MAX_INVALIDOS := 20          # por minuto; más, y se cierra la conexión
const ENVIOS_POR_SEGUNDO := 30.0
const MAX_PENDIENTE := 1024 * 1024 # bytes sin enviar a un cliente: si pasa, se saltan posiciones
const REPETIR_ENTRADA_MS := 250    # la entrada del jugador se repite aunque no cambie

# Tipos de campo: texto, entero, decimal, sí/no, vectores, color, lista de
# textos, bytes (Base64), diccionario y diccionario con claves numéricas.
const T := "s"
const I := "i"
const F := "f"
const B := "b"
const V3 := "v3"
const V2 := "v2"
const C := "c"
const LS := "ls"
const BYTES := "bytes"
const D := "d"
const DI := "di"
const J := "j"  # objeto JSON tal cual (los números quedan como decimales)
const L := "l"  # lista JSON (los números enteros vuelven a ser int)

## Servidor → cliente. método → {t, tipo?, destino, campos [[nombre, tipo]...]}
## destino: "main" (escena principal), "entidad" (lleva "id"), "propio" (el
## jugador de quien recibe), "avatares", "recursos".
const S_C := {
	"mostrar_mensaje": {"t": "aviso", "destino": "main", "campos": [["texto", T]]},
	"mostrar_estallido": {"t": "efecto", "tipo": "estallido", "destino": "main", "campos": [["pos", V3], ["color", C]]},
	"viajar": {"t": "viajar", "destino": "main", "campos": [["ip", T], ["puerto", I], ["nombre", T], ["pase", T], ["cert", T]]},
	"reproducir_sonido": {"t": "sonido", "destino": "main", "campos": [["recurso", T]]},
	"cambiar_bloque": {"t": "bloque", "destino": "main", "campos": [["id", T], ["visible", B], ["pos", V3], ["duracion", F]]},
	"actualizar_misiones": {"t": "misiones", "destino": "main", "campos": [["misiones", D], ["ofrece", D]]},
	"actualizar_partida": {"t": "partida", "destino": "main", "campos": [["estado", T], ["ronda", I], ["queda", F],
		["jugadores", I], ["equipos", D], ["tabla", L], ["ganador", T], ["variables", D]]},
	"mostrar_anuncio": {"t": "anuncio", "destino": "main", "campos": [["texto", T]]},
	"cambiar_voxel": {"t": "voxel", "destino": "main", "campos": [["pos", V3], ["m", I]]},
	"confirmar": {"t": "yo", "destino": "propio", "campos": [["n", I], ["pos", V3], ["vel", V3]]},
	"recibir_voxeles": {"t": "voxeles", "destino": "main", "campos": [["cambios", L]]},
	"mostrar_texto": {"t": "efecto", "tipo": "texto", "destino": "entidad", "campos": [["texto", T], ["color", C]]},
	"mostrar_golpe": {"t": "efecto", "tipo": "golpe", "destino": "entidad", "campos": [["cantidad", I]]},
	"mostrar_habilidad": {"t": "efecto", "tipo": "habilidad", "destino": "entidad", "campos": [["texto", T], ["color", C], ["radio", F]]},
	"mostrar_ataque": {"t": "efecto", "tipo": "ataque", "destino": "entidad", "campos": []},
	"mostrar_subida": {"t": "efecto", "tipo": "subida", "destino": "entidad", "campos": [["cantidad", I]]},
	"recibir_chat": {"t": "chat", "destino": "propio", "campos": [["canal", T], ["autor", T], ["texto", T]]},
	"recibir_grupo": {"t": "grupo", "destino": "propio", "campos": [["miembros", LS], ["lider", T]]},
	"mostrar_dialogo": {"t": "dialogo", "destino": "propio", "campos": [["npc", T], ["lineas", LS], ["texto", T]]},
	"todos": {"t": "avatares", "destino": "avatares", "campos": [["mapa", DI]]},
	"asignar": {"t": "avatar", "destino": "avatares", "campos": [["jugador", I], ["huella", T]]},
	"pedir_subida": {"t": "avatar_pedir", "destino": "avatares", "campos": [["huella", T]]},
	"trozo_recibido": {"t": "avatar_recibido", "destino": "avatares", "campos": [["huella", T], ["i", I]]},
	"bajar_trozo": {"t": "avatar_trozo", "destino": "avatares", "campos": [["huella", T], ["i", I], ["tamano", I], ["datos", BYTES]]},
	"trozo": {"t": "recurso_trozo", "destino": "recursos", "campos": [["huella", T], ["i", I], ["datos", BYTES]]},
}

## Cliente → servidor.
const C_S := {
	"presentarse": {"t": "hola", "destino": "main", "campos": [["nombre", T], ["contrasena", T], ["pase", T], ["cuenta", T]]},
	"recibir_entrada": {"t": "entrada", "destino": "propio", "campos": [["dir", V2], ["salto", B], ["n", I]]},
	"pedir_ataque": {"t": "atacar", "destino": "propio", "campos": [["visto", F]]},
	"usar_habilidad": {"t": "habilidad", "destino": "propio", "campos": [["id", T]]},
	"usar_objeto": {"t": "usar", "destino": "propio", "campos": [["objeto", T]]},
	"hablar": {"t": "hablar", "destino": "propio", "campos": [["npc", T]]},
	"usar_entidad": {"t": "usar_entidad", "destino": "propio", "campos": [["id", I]]},
	"pedir_voxel": {"t": "voxel", "destino": "propio", "campos": [["pos", V3], ["m", I]]},
	"pulsar_tecla": {"t": "tecla", "destino": "propio", "campos": [["tecla", I]]},
	"enviar_chat": {"t": "chat", "destino": "propio", "campos": [["texto", T]]},
	"ofrecer": {"t": "avatar_ofrecer", "destino": "avatares", "campos": [["huella", T], ["tamano", I]]},
	"subir_trozo": {"t": "avatar_trozo", "destino": "avatares", "campos": [["huella", T], ["i", I], ["datos", BYTES]]},
	"pedir_descarga": {"t": "avatar_bajar", "destino": "avatares", "campos": [["huella", T]]},
	"trozo_bajado": {"t": "avatar_recibido", "destino": "avatares", "campos": [["huella", T], ["i", I]]},
	"pedir": {"t": "recurso_pedir", "destino": "recursos", "campos": [["huella", T]]},
	"confirmar": {"t": "recurso_recibido", "destino": "recursos", "campos": [["huella", T], ["i", I]]},
}

## Edición colaborativa (especificacion/editor.md). Anfitrión → invitado.
const EDITOR_S_C := {
	"bienvenida": {"t": "sesion", "destino": "main", "campos": [["mundo", J], ["id_mundo", T], ["creadores", DI], ["n", I]]},
	"rechazo": {"t": "rechazo", "destino": "main", "campos": [["motivo", T]]},
	"operacion": {"t": "operacion", "destino": "main", "campos": [["op", J], ["autor", I], ["n", I]]},
	"operacion_rechazada": {"t": "rechazada", "destino": "main", "campos": [["motivo", T]]},
	"creadores_cambiaron": {"t": "creadores", "destino": "main", "campos": [["lista", DI], ["aviso", T]]},
	"cursor_de": {"t": "cursor", "destino": "main", "campos": [["id", I], ["pos", V3]]},
	"mundo_guardado": {"t": "guardado", "destino": "main", "campos": [["id_mundo", T], ["huella", T]]},
}

## Invitado → anfitrión.
const EDITOR_C_S := {
	"presentarse": {"t": "hola", "destino": "main", "campos": [["nombre", T], ["clave", T]]},
	"pedir_operacion": {"t": "operacion", "destino": "main", "campos": [["op", J]]},
	"pedir_deshacer": {"t": "deshacer", "destino": "main", "campos": []},
	"pedir_rehacer": {"t": "rehacer", "destino": "main", "campos": []},
	"pedir_mundo": {"t": "pedir_sesion", "destino": "main", "campos": []},
	"mover_cursor": {"t": "cursor", "destino": "main", "campos": [["pos", V3]]},
}

## Nodo donde está instalada esta capa (la escena principal, o el nodo de la
## edición colaborativa).
var raiz: Node
## Servidor: certificado público del mundo (PEM). Va en la `bienvenida` para que un
## cliente que aún no conoce el mundo pueda preguntarle a su jugador si confía en él.
var cert_publico := ""
## Cliente: conexión de prueba (sin verificar el certificado): al llegar la
## `bienvenida` se avisa con `certificado_recibido` y se cierra sin presentarse.
var sondeo := false
signal certificado_recibido(pem: String)
## "juego" o "editor".
var perfil := "juego"

var _modo := ""  # "", "servidor" o "cliente"
var _mi_id := 1
var _remitente := 0
var _peer: MultiplayerPeer
var _sc := S_C         # los mensajes de cada sentido según el perfil
var _cs := C_S
var _subprotocolo := SUBPROTOCOLO
var _recibir_sc := {}  # "t" o "t/tipo" -> método (índices de _sc y _cs)
var _recibir_cs := {}
var _configs := {}     # script -> configuración de @rpc

# Servidor
var _tcp: TCPServer
var _tls: TLSOptions
var _conexiones := {}  # id -> {tcp, tls, ws, fase, desde, rx, tx, invalidos, cerrando}
var _siguiente_conexion := 2

# Cliente
var _ws: WebSocketPeer
var _abierto := false   # llegó la bienvenida
var _rx_ms := 0
var _tx_ms := 0
var _ultima_entrada := []
var _ultima_entrada_ms := 0

# Entidades: id -> nodo, y lo último enviado de cada una (servidor).
var _entidades := {}
var _enviado := {}
## Interés por zonas (como servidor/cardinal/src/juego.rs): por cada conexión, las entidades
## que ya conoce. Cada una recibe solo lo que tiene cerca («juego.interes» del mundo).
var _vistas := {}
## Campos que viajan «por partes»: en un `cambio` va solo lo que cambió de cada componente.
const POR_CAMPOS := ["comps"]
## Campos de un jugador que solo recibe él mismo.
const PRIVADOS := ["experiencia", "stats", "recursos", "inventario", "equipo", "misiones"]
var _aparecedores := {}  # clase -> aparecedor (red/aparecedor.gd)
var _siguiente_entidad := 1000
## Rejilla del interés por zonas (ver _actualizar_rejilla).
var _rejilla := {}
var _rejilla_lado := 0.0
var _rejilla_sucia := true
var _moviles: Array = []
var _lejanas: Array = []
var _ultimo_envio_ms := 0


func _init(nodo_raiz: Node, perfil_red := "juego") -> void:
	raiz = nodo_raiz
	perfil = perfil_red
	if perfil == "editor":
		_sc = EDITOR_S_C
		_cs = EDITOR_C_S
		_subprotocolo = SUBPROTOCOLO_EDITOR
	for metodo in _sc:
		_recibir_sc[_clave(_sc[metodo])] = metodo
	for metodo in _cs:
		_recibir_cs[_clave(_cs[metodo])] = metodo


static func _clave(def: Dictionary) -> String:
	return str(def["t"]) + ("/" + str(def["tipo"]) if def.has("tipo") else "")


# --- Arrancar y cerrar --------------------------------------------------------

## Servidor: escucha en el puerto (con TLS si se da tls).
func servidor(puerto: int, tls: TLSOptions) -> Error:
	cerrar()
	_tcp = TCPServer.new()
	var err := _tcp.listen(puerto, "*")
	if err != OK:
		_tcp = null
		return err
	_tls = tls
	_modo = "servidor"
	_mi_id = 1
	_peer = PeerSemilla.new(self)
	return OK


## Cliente: se conecta a ws(s)://host:puerto/semilla.
func cliente(url: String, tls: TLSOptions) -> Error:
	cerrar()
	_ws = WebSocketPeer.new()
	_ws.supported_protocols = PackedStringArray([_subprotocolo])
	_ws.inbound_buffer_size = MAX_MUNDO + MAX_MENSAJE
	_ws.outbound_buffer_size = 4 * MAX_MENSAJE * 2
	_ws.max_queued_packets = 8192
	var err := _ws.connect_to_url(url, tls)
	if err != OK:
		_ws = null
		return err
	_modo = "cliente"
	_mi_id = 0  # hasta que el servidor dé la bienvenida
	_abierto = false
	_rx_ms = Time.get_ticks_msec()
	_tx_ms = _rx_ms
	_peer = PeerSemilla.new(self)
	return OK


func cerrar() -> void:
	for id in _conexiones:
		var c: Dictionary = _conexiones[id]
		if c.get("ws"):
			(c["ws"] as WebSocketPeer).close()
		elif c.get("tls"):
			(c["tls"] as StreamPeerTLS).disconnect_from_stream()
		else:
			(c["tcp"] as StreamPeerTCP).disconnect_from_host()
	_conexiones.clear()
	if _tcp:
		_tcp.stop()
		_tcp = null
	if _ws:
		_ws.close()
		_ws = null
	_modo = ""
	_mi_id = 1
	_abierto = false
	_peer = null
	_entidades.clear()
	_enviado.clear()


## Servidor: echa a un cliente (lo que ya se le envió le llega antes).
func desconectar(id: int) -> void:
	var c: Dictionary = _conexiones.get(id, {})
	if c.is_empty() or c.get("cerrando", false):
		return
	c["cerrando"] = true
	c["desde"] = Time.get_ticks_msec()
	if c.get("ws"):
		(c["ws"] as WebSocketPeer).close(1000, "Desconectado por el servidor")
	else:
		_quitar_conexion(id)


func es_servidor_activo() -> bool:
	return _modo == "servidor"


# --- MultiplayerAPI --------------------------------------------------------------

func _get_unique_id() -> int:
	return _mi_id


func _get_peer_ids() -> PackedInt32Array:
	var ids := PackedInt32Array()
	if _modo == "servidor":
		for id in _conexiones:
			if _conexiones[id]["fase"] == "listo" and not _conexiones[id].get("cerrando", false):
				ids.append(id)
	elif _modo == "cliente" and _abierto:
		ids.append(1)
	return ids


func _get_remote_sender_id() -> int:
	return _remitente


func _set_multiplayer_peer(peer: MultiplayerPeer) -> void:
	if peer == null:
		cerrar()


func _get_multiplayer_peer() -> MultiplayerPeer:
	return _peer


func _object_configuration_add(_objeto: Object, _configuracion: Variant) -> Error:
	return OK


func _object_configuration_remove(_objeto: Object, _configuracion: Variant) -> Error:
	return OK


func _poll() -> Error:
	if _modo == "servidor":
		_poll_servidor()
		_replicar()
	elif _modo == "cliente":
		_poll_cliente()
	return OK


## Una llamada @rpc del juego: se ejecuta aquí si es "call_local" y, si hay que
## enviarla, se traduce a un mensaje del protocolo.
func _rpc(peer: int, objeto: Object, metodo: StringName, args: Array) -> Error:
	var nodo := objeto as Node
	var local := bool(_config(objeto, metodo).get("call_local", false))
	var aqui := peer == 0 or peer == _mi_id or (peer < 0 and -peer != _mi_id)
	if local and aqui:
		_llamar(nodo, metodo, args, _mi_id)
	if peer == _mi_id or _modo == "":
		return OK
	var m := str(metodo)
	if _modo == "servidor":
		if m == "recibir_mundo" and perfil == "juego":
			_enviar_mundo(peer, str(args[0]))
			return OK
		var def: Dictionary = _sc.get(m, {})
		if def.is_empty():
			push_error("[Protocolo] '%s' no es un mensaje del servidor." % m)
			return ERR_INVALID_PARAMETER
		var texto := _json(_codificar(def, nodo, args))
		for destino in _destinos(peer):
			_enviar_texto(destino, texto)
	else:
		var def: Dictionary = _cs.get(m, {})
		if def.is_empty():
			push_error("[Protocolo] '%s' no es un mensaje del cliente." % m)
			return ERR_INVALID_PARAMETER
		if m == "recibir_entrada" and not _entrada_cambio(args):
			return OK
		_enviar_texto(1, _json(_codificar(def, nodo, args)))
	return OK


func _config(objeto: Object, metodo: StringName) -> Dictionary:
	var script: Script = objeto.get_script()
	if script == null:
		return {}
	if not _configs.has(script):
		_configs[script] = script.get_rpc_config()
	return _configs[script].get(metodo, {})


func _llamar(nodo: Node, metodo: StringName, args: Array, remitente: int) -> void:
	if nodo == null or not is_instance_valid(nodo) or not nodo.has_method(metodo):
		return
	var antes := _remitente
	_remitente = remitente
	nodo.callv(metodo, args)
	_remitente = antes


func _destinos(peer: int) -> PackedInt32Array:
	var listos := _get_peer_ids()
	if peer == 0:
		return listos
	if peer < 0:
		var otros := PackedInt32Array()
		for id in listos:
			if id != -peer:
				otros.append(id)
		return otros
	return PackedInt32Array([peer]) if peer in listos else PackedInt32Array()


## La entrada (teclas) se envía al cambiar y, si no, cada REPETIR_ENTRADA_MS.
func _entrada_cambio(args: Array) -> bool:
	var ahora := Time.get_ticks_msec()
	if args == _ultima_entrada and ahora - _ultima_entrada_ms < REPETIR_ENTRADA_MS:
		return false
	_ultima_entrada = args.duplicate()
	_ultima_entrada_ms = ahora
	return true


# --- Codificar y decodificar --------------------------------------------------

func _codificar(def: Dictionary, nodo: Node, args: Array) -> Dictionary:
	var msg := {"t": def["t"]}
	if def.has("tipo"):
		msg["tipo"] = def["tipo"]
	if def["destino"] == "entidad" and nodo.has_meta("id_red"):
		msg["id"] = int(nodo.get_meta("id_red"))
	var campos: Array = def["campos"]
	for i in campos.size():
		msg[campos[i][0]] = a_json(args[i] if i < args.size() else null)
	if def["t"] == "hola":
		msg["protocolo"] = VERSION
	return msg


## Texto JSON de un mensaje, con las claves en su orden (sin ordenarlas): así
## un mundo llega exactamente como se escribió.
static func _json(v: Variant) -> String:
	return JSON.stringify(v, "", false)


## Convierte un valor de Godot a algo que JSON entiende.
static func a_json(v: Variant) -> Variant:
	match typeof(v):
		TYPE_VECTOR3:
			return [snappedf(v.x, 0.001), snappedf(v.y, 0.001), snappedf(v.z, 0.001)]
		TYPE_VECTOR2:
			return [snappedf(v.x, 0.001), snappedf(v.y, 0.001)]
		TYPE_COLOR:
			return "#" + (v as Color).to_html(false)
		TYPE_PACKED_BYTE_ARRAY:
			return Marshalls.raw_to_base64(v)
		TYPE_PACKED_STRING_ARRAY, TYPE_PACKED_INT32_ARRAY, TYPE_PACKED_INT64_ARRAY, TYPE_PACKED_FLOAT32_ARRAY, TYPE_PACKED_FLOAT64_ARRAY:
			return Array(v)
		TYPE_FLOAT:
			return v if is_finite(v) else 0.0
		TYPE_DICTIONARY:
			var d := {}
			for k in v:
				d[str(k)] = a_json(v[k])
			return d
		TYPE_ARRAY:
			var a := []
			for x in v:
				a.append(a_json(x))
			return a
		TYPE_STRING_NAME, TYPE_NODE_PATH:
			return str(v)
	return v


## Convierte un valor recibido al tipo esperado (nunca falla: si no encaja, da
## el valor vacío de ese tipo).
static func desde_json(v: Variant, tipo: String) -> Variant:
	match tipo:
		T:
			return v if v is String else ("" if v == null else str(v))
		I:
			return int(v) if (v is float or v is int) and is_finite(float(v)) else 0
		F:
			return float(v) if (v is float or v is int) and is_finite(float(v)) else 0.0
		B:
			return v if v is bool else false
		V3:
			if v is Array and v.size() == 3 and _numeros(v):
				return Vector3(v[0], v[1], v[2])
			return Vector3.ZERO
		V2:
			if v is Array and v.size() == 2 and _numeros(v):
				return Vector2(v[0], v[1])
			return Vector2.ZERO
		C:
			return Color.from_string(str(v), Color.WHITE) if v is String else Color.WHITE
		LS:
			var l := PackedStringArray()
			if v is Array:
				for x in v:
					l.append(str(x))
			return l
		BYTES:
			return Marshalls.base64_to_raw(v) if v is String else PackedByteArray()
		D:
			return normalizar(v) if v is Dictionary else {}
		J:
			return v if v is Dictionary else {}
		L:
			return normalizar(v) if v is Array else []
		DI:
			var d := {}
			if v is Dictionary:
				for k in v:
					if str(k).is_valid_int():
						d[int(k)] = normalizar(v[k])
			return d
	return v


static func _numeros(a: Array) -> bool:
	for x in a:
		if not (x is float or x is int) or not is_finite(float(x)):
			return false
	return true


## JSON no distingue enteros de decimales: los números enteros vuelven a ser int.
static func normalizar(v: Variant) -> Variant:
	if v is float and is_finite(v) and v == floorf(v) and absf(v) < 9.0e15:
		return int(v)
	if v is Dictionary:
		var d := {}
		for k in v:
			d[k] = normalizar(v[k])
		return d
	if v is Array:
		var a := []
		for x in v:
			a.append(normalizar(x))
		return a
	return v


## Valor recibido para una propiedad de un nodo, con el tipo que ya tiene.
static func para_propiedad(actual: Variant, v: Variant) -> Variant:
	match typeof(actual):
		TYPE_INT:
			return desde_json(v, I)
		TYPE_FLOAT:
			return desde_json(v, F)
		TYPE_BOOL:
			return desde_json(v, B)
		TYPE_STRING:
			return desde_json(v, T)
		TYPE_VECTOR3:
			return desde_json(v, V3)
		TYPE_DICTIONARY:
			return desde_json(v, D)
		TYPE_ARRAY:
			return normalizar(v) if v is Array else []
	return normalizar(v)


func _args(def: Dictionary, msg: Dictionary) -> Array:
	var args := []
	for campo in def["campos"]:
		args.append(desde_json(msg.get(campo[0]), campo[1]))
	return args


func _destino(def: Dictionary, msg: Dictionary, remitente: int) -> Node:
	match def["destino"]:
		"main":
			return raiz
		"entidad":
			return _entidades.get(int(desde_json(msg.get("id"), I)))
		"propio":
			var quien := remitente if _modo == "servidor" else _mi_id
			return raiz.get_node_or_null("Jugadores/%d" % quien)
		"avatares":
			return raiz.get_node_or_null("Avatares")
		"recursos":
			return raiz.get_node_or_null("RecursosMundo")
	return null


# --- Servidor: conexiones -----------------------------------------------------

func _poll_servidor() -> void:
	var ahora := Time.get_ticks_msec()
	while _tcp and _tcp.is_connection_available():
		var tcp := _tcp.take_connection()
		if _conexiones.size() >= MAX_CONEXIONES:
			tcp.disconnect_from_host()
			continue
		var id := _siguiente_conexion
		_siguiente_conexion += 1
		var c := {"tcp": tcp, "fase": "tls", "desde": ahora, "rx": ahora, "tx": ahora, "invalidos": []}
		if _tls:
			var tls := StreamPeerTLS.new()
			if tls.accept_stream(tcp, _tls) != OK:
				tcp.disconnect_from_host()
				continue
			c["tls"] = tls
		else:
			_abrir_ws(c, tcp)
		_conexiones[id] = c
	for id in _conexiones.keys():
		if not _conexiones.has(id):
			continue
		var c: Dictionary = _conexiones[id]
		if c["fase"] == "tls":
			var tls: StreamPeerTLS = c["tls"]
			tls.poll()
			var estado := tls.get_status()
			if estado == StreamPeerTLS.STATUS_CONNECTED:
				_abrir_ws(c, tls)
			elif estado != StreamPeerTLS.STATUS_HANDSHAKING or ahora - int(c["desde"]) > ESPERA_HOLA_MS:
				_quitar_conexion(id)  # cifrado inválido o demasiado lento
			continue
		var ws: WebSocketPeer = c["ws"]
		ws.poll()
		var listo := ws.get_ready_state()
		if listo == WebSocketPeer.STATE_CLOSED:
			# Lo último que mandó el cliente antes de cerrar también cuenta.
			while ws.get_available_packet_count() > 0 and _conexiones.has(id) and not c.get("cerrando", false):
				_recibir_en_servidor(id, ws.get_packet())
			_quitar_conexion(id)
			continue
		if c.get("cerrando", false):
			if ahora - int(c["desde"]) > 2000:
				_quitar_conexion(id)
			continue
		if c["fase"] == "ws" and listo == WebSocketPeer.STATE_OPEN:
			c["fase"] = "hola"
			var bienvenida := {"t": "bienvenida", "protocolo": VERSION, "motor": MOTOR, "id": id}
			if cert_publico != "":
				bienvenida["cert"] = cert_publico
			_enviar_texto(id, _json(bienvenida))
		while ws.get_available_packet_count() > 0 and _conexiones.has(id):
			var paquete := ws.get_packet()
			c["rx"] = ahora
			_recibir_en_servidor(id, paquete)
		if not _conexiones.has(id) or c.get("cerrando", false):
			continue
		if c["fase"] != "listo" and ahora - int(c["desde"]) > ESPERA_HOLA_MS:
			print("[Protocolo] Conexión %d no se presentó a tiempo." % id)
			desconectar(id)
		elif c["fase"] == "listo" and ahora - int(c["rx"]) > PERDIDA_MS:
			print("[Protocolo] Conexión %d sin respuesta: se da por perdida." % id)
			_quitar_conexion(id)
		elif ahora - int(c["tx"]) > LATIDO_MS and listo == WebSocketPeer.STATE_OPEN:
			_enviar_texto(id, "{\"t\":\"ping\"}")


func _abrir_ws(c: Dictionary, flujo: StreamPeer) -> void:
	var ws := WebSocketPeer.new()
	ws.supported_protocols = PackedStringArray([_subprotocolo])
	ws.inbound_buffer_size = MAX_MENSAJE + 1024
	ws.outbound_buffer_size = MAX_MUNDO + MAX_MENSAJE
	ws.max_queued_packets = 8192
	ws.accept_stream(flujo)
	c["ws"] = ws
	c["fase"] = "ws"


func _quitar_conexion(id: int) -> void:
	var c: Dictionary = _conexiones.get(id, {})
	if c.is_empty():
		return
	_conexiones.erase(id)
	_vistas.erase(id)
	if c.get("ws"):
		(c["ws"] as WebSocketPeer).close()
	elif c.get("tls"):
		(c["tls"] as StreamPeerTLS).disconnect_from_stream()
	else:
		(c["tcp"] as StreamPeerTCP).disconnect_from_host()
	if c["fase"] == "listo":
		peer_disconnected.emit(id)


func _recibir_en_servidor(id: int, paquete: PackedByteArray) -> void:
	var c: Dictionary = _conexiones[id]
	var msg: Variant = null
	if paquete.size() <= MAX_MENSAJE:
		msg = JSON.parse_string(paquete.get_string_from_utf8())
	if not msg is Dictionary or not msg.get("t") is String:
		_invalido(id)
		return
	var t: String = msg["t"]
	if t == "ping":
		_enviar_texto(id, "{\"t\":\"pong\"}")
		return
	if t == "pong":
		return
	if c["fase"] == "hola":
		if t != "hola":
			_invalido(id)
			return
		if int(desde_json(msg.get("protocolo"), I)) != VERSION:
			_enviar_texto(id, _json({"t": "aviso", "texto": "Este mundo habla la versión %d del protocolo de la Semilla: actualiza tu programa." % VERSION}))
			desconectar(id)
			return
		c["fase"] = "listo"
		peer_connected.emit(id)
	var metodo: String = _recibir_cs.get(t + ("/" + str(msg["tipo"]) if msg.get("tipo") is String else ""), _recibir_cs.get(t, ""))
	if metodo == "":
		_invalido(id)
		return
	var def: Dictionary = _cs[metodo]
	_llamar(_destino(def, msg, id), metodo, _args(def, msg), id)


func _invalido(id: int) -> void:
	var c: Dictionary = _conexiones.get(id, {})
	if c.is_empty():
		return
	var ahora := Time.get_ticks_msec()
	var lista: Array = c["invalidos"]
	lista.append(ahora)
	while not lista.is_empty() and ahora - int(lista[0]) > 60000:
		lista.pop_front()
	if lista.size() > MAX_INVALIDOS:
		print("[Protocolo] Conexión %d envía demasiados mensajes inválidos: se cierra." % id)
		desconectar(id)


func _enviar_texto(id: int, texto: String) -> void:
	var ws: WebSocketPeer = _ws if _modo == "cliente" else _conexiones.get(id, {}).get("ws")
	if ws == null or ws.get_ready_state() != WebSocketPeer.STATE_OPEN:
		return
	if ws.send_text(texto) != OK:
		push_warning("[Protocolo] No se pudo enviar un mensaje a %d (%d bytes)." % [id, texto.length()])
	if _modo == "cliente":
		_tx_ms = Time.get_ticks_msec()
	else:
		_conexiones[id]["tx"] = Time.get_ticks_msec()


## El mundo va como objeto JSON dentro del mensaje; detrás, lo que hay cerca en él.
func _enviar_mundo(peer: int, texto_mundo: String) -> void:
	for destino in _destinos(peer):
		_enviar_texto(destino, "{\"t\":\"mundo\",\"datos\":" + texto_mundo + "}")
		_vistas[destino] = {}
		_mostrar_cercanos(destino)


# --- Interés por zonas --------------------------------------------------------------

func _radio_interes() -> float:
	var mundo := raiz.get_node_or_null("Mundo") if raiz else null
	return float(mundo.tipo.get("interes", 0.0)) if mundo and mundo.get("tipo") is Dictionary else 0.0


func _pos_entidad(nodo: Node) -> Variant:
	var p: Variant = nodo.get("pos_red")
	if p is Vector3:
		return p
	return (nodo as Node3D).position if nodo is Node3D else null


## Desde dónde mira una conexión: su jugador, o el punto de aparición si aún no tiene.
func _centro_de(destino: int) -> Vector3:
	var propio: Node = _entidades.get(destino)
	if propio and is_instance_valid(propio):
		var p: Variant = _pos_entidad(propio)
		if p is Vector3:
			return p
	var mundo := raiz.get_node_or_null("Mundo") if raiz else null
	return mundo.punto_aparicion() if mundo else Vector3.ZERO


func _le_interesa(destino: int, id: int, margen: float, radio: float, centro: Vector3) -> bool:
	if destino == id:
		return true
	var nodo: Node = _entidades.get(id)
	if nodo == null or not is_instance_valid(nodo):
		return false
	var propia := _distancia_propia(nodo)
	if propia >= 0.0:
		radio = propia   # componente «red» de una entidad: 0 = la ven todos
	if radio <= 0.0:
		return true
	var p: Variant = _pos_entidad(nodo)
	return p is Vector3 and Vector2(p.x - centro.x, p.z - centro.z).length() <= radio * margen


## La distancia de interés propia de una entidad del creador (componente «red»), o -1.
func _distancia_propia(nodo: Node) -> float:
	var c: Variant = nodo.get("comps")
	return Entidades.distancia_red(c) if c is Dictionary and nodo.get_meta("clase_red", "") == "entidad" else -1.0


## Rejilla del interés por zonas: las entidades del creador no se mueven, así que se reparten en
## celdas del tamaño del radio (con su margen). Cada conexión revisa solo las 9 celdas que la
## rodean, más lo que se mueve (jugadores, enemigos, botín) y las entidades con un radio propio
## más grande que el del mundo. Se rehace solo cuando aparece o desaparece una entidad.
func _actualizar_rejilla(radio: float) -> void:
	var lado := radio * 1.15
	if not _rejilla_sucia and lado == _rejilla_lado:
		return
	_rejilla_sucia = false
	_rejilla_lado = lado
	_rejilla.clear()
	_moviles.clear()
	_lejanas.clear()
	for id in _entidades:
		var nodo: Node = _entidades[id]
		if not is_instance_valid(nodo):
			continue
		if nodo.get_meta("clase_red", "") != "entidad" or nodo.get("movil") == true:
			_moviles.append(id)
			continue
		var propia := _distancia_propia(nodo)
		if propia == 0.0 or propia > radio:
			_lejanas.append(id)
			continue
		var p: Vector3 = (nodo as Node3D).position
		var celda := Vector2i(floori(p.x / lado), floori(p.z / lado))
		if not _rejilla.has(celda):
			_rejilla[celda] = []
		_rejilla[celda].append(id)


## Las entidades que podrían interesarle a quien mira desde `centro` (todas, sin radio).
func _candidatas(centro: Vector3, radio: float) -> Array:
	if radio <= 0.0:
		return _entidades.keys()
	_actualizar_rejilla(radio)
	var lista: Array = _moviles + _lejanas
	var c := Vector2i(floori(centro.x / _rejilla_lado), floori(centro.z / _rejilla_lado))
	for dx in [-1, 0, 1]:
		for dz in [-1, 0, 1]:
			lista.append_array(_rejilla.get(c + Vector2i(dx, dz), []))
	return lista


## Le aparece a `destino` lo que ahora tiene cerca y le desaparece lo que quedó lejos.
func _mostrar_cercanos(destino: int) -> void:
	if not _vistas.has(destino):
		return
	var conoce: Dictionary = _vistas[destino]
	var radio := _radio_interes()
	var centro := _centro_de(destino)
	for id in _candidatas(centro, radio):
		var nodo: Node = _entidades.get(id)
		if nodo == null:
			continue
		if conoce.has(id) or not is_instance_valid(nodo) or nodo.is_queued_for_deletion():
			continue
		if _le_interesa(destino, id, 1.0, radio, centro):
			conoce[id] = true
			_enviar_texto(destino, _json(_solo_publico(destino, id, _aparecer(id, nodo))))
	for id in conoce.keys():
		if not _entidades.has(id) or not _le_interesa(destino, id, 1.15, radio, centro):
			conoce.erase(id)
			_enviar_texto(destino, _json({"t": "desaparecer", "id": id}))


## Lo que un jugador ve de otro: sin su inventario, equipo, misiones ni estadísticas.
func _solo_publico(destino: int, id: int, msg: Dictionary) -> Dictionary:
	if destino != id:
		for k in PRIVADOS:
			msg.erase(k)
	return msg


# --- Cliente --------------------------------------------------------------------

func _poll_cliente() -> void:
	if _ws == null:
		return
	_ws.poll()
	var ahora := Time.get_ticks_msec()
	var estado := _ws.get_ready_state()
	# Primero lo que ya llegó: si el servidor manda un mensaje (por ejemplo, el motivo de un
	# rechazo) y cierra enseguida, los dos pueden llegar en la misma vuelta.
	while _ws and _ws.get_available_packet_count() > 0:
		_rx_ms = ahora
		_recibir_en_cliente(_ws.get_packet())
	if _ws == null:
		return
	if estado == WebSocketPeer.STATE_CLOSED:
		var abierto := _abierto
		cerrar()
		if abierto:
			server_disconnected.emit()
		else:
			connection_failed.emit()
		return
	if estado != WebSocketPeer.STATE_OPEN:
		return
	if ahora - _rx_ms > PERDIDA_MS:
		print("[Protocolo] El servidor no responde: se da la conexión por perdida.")
		var abierto := _abierto
		cerrar()
		if abierto:
			server_disconnected.emit()
		else:
			connection_failed.emit()
	elif ahora - _tx_ms > LATIDO_MS:
		_enviar_texto(1, "{\"t\":\"ping\"}")


func _recibir_en_cliente(paquete: PackedByteArray) -> void:
	var msg: Variant = JSON.parse_string(paquete.get_string_from_utf8())
	if not msg is Dictionary or not msg.get("t") is String:
		return
	var t: String = msg["t"]
	match t:
		"ping":
			_enviar_texto(1, "{\"t\":\"pong\"}")
		"pong":
			pass
		"bienvenida":
			if _abierto:
				return
			if int(desde_json(msg.get("protocolo"), I)) != VERSION:
				push_error("[Protocolo] El servidor habla la versión %s del protocolo (esta es la %d)." % [msg.get("protocolo"), VERSION])
				cerrar()
				connection_failed.emit()
				return
			if sondeo:
				sondeo = false
				var pem := str(msg.get("cert", "")) if msg.get("cert") is String else ""
				cerrar()
				certificado_recibido.emit(pem)
				return
			_mi_id = int(desde_json(msg.get("id"), I))
			_abierto = true
			peer_connected.emit(1)
			connected_to_server.emit()
		"mundo":
			if msg.get("datos") is Dictionary:
				_llamar(raiz, "recibir_mundo", [_json(msg["datos"])], 1)
		"aparecer":
			_aparecer_en_cliente(msg)
		"desaparecer":
			var id := int(desde_json(msg.get("id"), I))
			var nodo: Node = _entidades.get(id)
			_entidades.erase(id)
			if nodo and is_instance_valid(nodo):
				nodo.queue_free()
		"estado":
			if msg.get("tic") is float or msg.get("tic") is int:
				Retroceso.ultimo_tic = float(msg["tic"])
			if msg.get("e") is Array:
				for fila in msg["e"]:
					if fila is Array and fila.size() == 5 and _numeros(fila):
						var nodo: Node = _entidades.get(int(fila[0]))
						if nodo and is_instance_valid(nodo):
							nodo.set("pos_red", Vector3(fila[1], fila[2], fila[3]))
							nodo.set("orientacion", float(fila[4]))
		"cambio":
			var nodo: Node = _entidades.get(int(desde_json(msg.get("id"), I)))
			if nodo and is_instance_valid(nodo):
				_aplicar_campos(nodo, msg)
		_:
			var metodo: String = _recibir_sc.get(t + ("/" + str(msg["tipo"]) if msg.get("tipo") is String else ""), _recibir_sc.get(t, ""))
			if metodo != "":
				var def: Dictionary = _sc[metodo]
				_llamar(_destino(def, msg, 1), metodo, _args(def, msg), 1)


## Solo las propiedades que el servidor replica (las del Sincronizador).
func _aplicar_campos(nodo: Node, msg: Dictionary) -> void:
	var sinc := nodo.get_node_or_null("Sincronizador")
	if sinc == null:
		return
	for campo in sinc.al_cambiar:
		if msg.has(campo):
			if nodo.has_method("recibir_" + campo):
				nodo.call("recibir_" + campo, msg[campo])   # se combina con lo que ya tenía
			else:
				nodo.set(campo, para_propiedad(nodo.get(campo), msg[campo]))


# --- Entidades ------------------------------------------------------------------

func registrar_aparecedor(clase: String, aparecedor: Node) -> void:
	_aparecedores[clase] = aparecedor


## Servidor: una entidad nueva (la crea red/aparecedor.gd). Todos la ven aparecer.
func registrar_entidad(nodo: Node, clase: String, datos: Dictionary) -> void:
	var id: int
	if clase == "jugador":
		id = int(datos["id"])
	else:
		id = _siguiente_entidad
		_siguiente_entidad += 1
	nodo.set_meta("id_red", id)
	nodo.set_meta("clase_red", clase)
	nodo.set_meta("datos_red", datos)
	_entidades[id] = nodo
	_rejilla_sucia = true
	_enviado[id] = _foto(nodo)
	nodo.tree_exiting.connect(_quitar_entidad.bind(id, nodo), CONNECT_ONE_SHOT)
	if _modo == "servidor":
		var msg := _aparecer(id, nodo)
		var completo := _json(msg)
		var publico := _json(_solo_publico(0, id, msg.duplicate()))
		var radio := _radio_interes()
		for destino in _destinos(0):
			if _vistas.has(destino) and _le_interesa(destino, id, 1.0, radio, _centro_de(destino)):
				_vistas[destino][id] = true
				_enviar_texto(destino, completo if destino == id else publico)


func _quitar_entidad(id: int, nodo: Node) -> void:
	if _entidades.get(id) != nodo:
		return
	_entidades.erase(id)
	_enviado.erase(id)
	_rejilla_sucia = true
	if _modo == "servidor":
		var texto := _json({"t": "desaparecer", "id": id})
		for destino in _destinos(0):
			if _vistas.has(destino) and _vistas[destino].has(id):
				_vistas[destino].erase(id)
				_enviar_texto(destino, texto)


func _aparecer(id: int, nodo: Node) -> Dictionary:
	var msg := {"t": "aparecer", "id": id, "clase": nodo.get_meta("clase_red")}
	msg.merge(Clases.codificar(nodo.get_meta("clase_red"), nodo, nodo.get_meta("datos_red")))
	var pos: Variant = nodo.get("pos_red")
	msg["pos"] = a_json(pos if pos is Vector3 else (nodo as Node3D).position)
	if nodo.get("orientacion") != null:
		msg["giro"] = snappedf(float(nodo.get("orientacion")), 0.001)
	elif not msg.has("giro"):
		msg["giro"] = 0.0   # las entidades mandan su giro en grados (red/clases.gd)
	var sinc := nodo.get_node_or_null("Sincronizador")
	if sinc:
		for campo in sinc.al_cambiar:
			if not msg.has(campo):
				msg[campo] = a_json(nodo.get(campo))
	if msg.get("comps") is Dictionary:
		if msg["comps"].is_empty():
			msg.erase("comps")
		else:
			msg["comps"] = a_json(msg["comps"])
	return msg


func _aparecer_en_cliente(msg: Dictionary) -> void:
	var id := int(desde_json(msg.get("id"), I))
	var clase := str(msg.get("clase", ""))
	var aparecedor: Node = _aparecedores.get(clase)
	if aparecedor == null or _entidades.has(id):
		return
	var datos := Clases.decodificar(clase, id, msg, raiz.get_node_or_null("Mundo"))
	if datos.is_empty():
		return
	var nodo: Node = aparecedor.spawn_function.call(datos)
	nodo.set_meta("id_red", id)
	aparecedor.get_node(aparecedor.spawn_path).add_child(nodo, true)
	_entidades[id] = nodo
	_aplicar_campos(nodo, msg)
	if msg.has("giro") and nodo.get("orientacion") != null:
		nodo.set("orientacion", desde_json(msg["giro"], F))


## Lo replicable de una entidad, para saber qué cambió.
func _foto(nodo: Node) -> Dictionary:
	var f := {}
	var sinc := nodo.get_node_or_null("Sincronizador")
	if sinc == null:
		return f
	for campo in sinc.siempre:
		f[campo] = nodo.get(campo)
	for campo in sinc.al_cambiar:
		var v: Variant = nodo.get(campo)
		f[campo] = v.duplicate(true) if v is Dictionary or v is Array else v
	return f


## Servidor, 30 veces por segundo: posiciones que cambiaron (estado) y otros
## campos que cambiaron (cambio).
func _replicar() -> void:
	var ahora := Time.get_ticks_msec()
	if ahora - _ultimo_envio_ms < 1000.0 / ENVIOS_POR_SEGUNDO:
		return
	_ultimo_envio_ms = ahora
	var destinos := _get_peer_ids()
	var filas := []
	var cambios := []
	for id in _entidades:
		var nodo: Node = _entidades[id]
		if not is_instance_valid(nodo):
			continue
		var sinc := nodo.get_node_or_null("Sincronizador")
		if sinc == null:
			continue
		var antes: Dictionary = _enviado[id]
		if "pos_red" in sinc.siempre:
			var pos: Vector3 = nodo.get("pos_red")
			var giro := float(nodo.get("orientacion"))
			if not antes.has("pos_red") or (antes["pos_red"] as Vector3).distance_squared_to(pos) > 0.000001 \
					or absf(float(antes.get("orientacion", 0.0)) - giro) > 0.001:
				antes["pos_red"] = pos
				antes["orientacion"] = giro
				filas.append([id, snappedf(pos.x, 0.001), snappedf(pos.y, 0.001), snappedf(pos.z, 0.001), snappedf(giro, 0.001)])
		var cambio := {}
		for campo in sinc.al_cambiar:
			var v: Variant = nodo.get(campo)
			if campo in POR_CAMPOS and antes.get(campo) is Dictionary and v is Dictionary:
				# Componentes de una entidad: solo los campos que cambiaron (null = se quitó).
				var dif := Entidades.diferencia(antes[campo], v)
				if not dif.is_empty():
					antes[campo] = v.duplicate(true)
					cambio[campo] = a_json(dif)
					if dif.has("red"):
						_rejilla_sucia = true   # cambió hasta dónde se ve
				continue
			if not antes.has(campo) or typeof(antes[campo]) != typeof(v) or antes[campo] != v:
				antes[campo] = v.duplicate(true) if v is Dictionary or v is Array else v
				cambio[campo] = a_json(v)
		if not cambio.is_empty():
			cambio["id"] = id
			cambios.append(cambio)
	if destinos.is_empty():
		return
	var radio := _radio_interes()
	var estado_todo := _json({"t": "estado", "tic": ahora, "e": filas}) if not filas.is_empty() and radio <= 0.0 else ""
	for destino in destinos:
		_mostrar_cercanos(destino)
		var conoce: Dictionary = _vistas.get(destino, {})
		var ws: WebSocketPeer = _conexiones[destino]["ws"]
		var estado := estado_todo
		if radio > 0.0:
			var mias := filas.filter(func(f: Array) -> bool: return conoce.has(int(f[0])))
			estado = _json({"t": "estado", "tic": ahora, "e": mias}) if not mias.is_empty() else ""
		# Un cliente lento no recibe posiciones hasta ponerse al día (le llegan
		# las siguientes); los cambios sí, porque no se repiten.
		if estado != "" and ws.get_current_outbound_buffered_amount() < MAX_PENDIENTE:
			_enviar_texto(destino, estado)
		for cambio in cambios:
			var id_c := int(cambio["id"])
			if not conoce.has(id_c):
				continue   # no la conoce (lejos, o con un radio propio más corto)
			var suyo: Dictionary = _solo_publico(destino, id_c, cambio.duplicate())
			if suyo.size() > 1:
				suyo["t"] = "cambio"
				_enviar_texto(destino, _json(suyo))


## Lo que el resto del código ve como "multiplayer.multiplayer_peer": sirve para
## echar a un cliente (disconnect_peer) o cerrar la conexión (close).
class PeerSemilla extends MultiplayerPeerExtension:
	var _api: WeakRef

	func _init(api: Object) -> void:
		_api = weakref(api)

	func _disconnect_peer(peer: int, _force: bool) -> void:
		var api: Object = _api.get_ref()
		if api:
			api.desconectar(peer)

	func _close() -> void:
		var api: Object = _api.get_ref()
		if api:
			api.cerrar()

	func _get_unique_id() -> int:
		var api: Object = _api.get_ref()
		return api.get_unique_id() if api else 1

	func _is_server() -> bool:
		var api: Object = _api.get_ref()
		return api != null and api.es_servidor_activo()

	func _get_connection_status() -> MultiplayerPeer.ConnectionStatus:
		return MultiplayerPeer.CONNECTION_CONNECTED

	func _poll() -> void:
		pass

	func _get_available_packet_count() -> int:
		return 0

	func _get_max_packet_size() -> int:
		return MAX_MENSAJE
