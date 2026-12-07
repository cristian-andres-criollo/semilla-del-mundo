extends Node
## Relevo (especificacion/relevo.md): entrar a un mundo con un código corto (SEMILLA-4F7K)
## sin abrir puertos. Dos puentes que copian bytes entre conexiones TCP; el TLS del mundo
## va de punta a punta por dentro, así que el relevo no puede leer ni cambiar nada.
##
##   Jugador:   su WebSocket se conecta a 127.0.0.1:PUERTO_LOCAL (este puente), que abre
##              «ENTRAR código» en el relevo y, tras «OK», copia en las dos direcciones.
##   Anfitrión: una conexión de control («ANFITRION 1 …») recibe el código; por cada
##              «NUEVA n» abre «DATOS ficha n» en el relevo y una conexión al mundo local.

signal registrado(codigo: String)   # anfitrión: el relevo le dio su código
signal fallo(motivo: String)

const PUERTO_POR_DEFECTO := 7790
static var _regex_codigo := RegEx.create_from_string("^SEMILLA-[2-9A-HJ-NP-Z]{4}$")

var modo := ""             # "jugador" o "anfitrion"
var relevo := ""           # host:puerto del relevo
var codigo := ""
var puerto_local := 0
var _escucha: TCPServer
var _pares := []           # [{a: StreamPeerTCP (local), b: StreamPeerTCP (relevo), fase, pendiente}]
# Anfitrión
var _control: StreamPeerTCP
var _linea := ""
var _ficha := ""
var _nombre := ""
var _publico := false
var _reintento := 0.0


static func es_codigo(texto: String) -> bool:
	return _regex_codigo.search(texto.strip_edges().to_upper()) != null


static func separar(direccion: String) -> Array:
	var d := direccion.strip_edges()
	if d.contains(":"):
		return [d.rsplit(":", true, 1)[0], int(d.rsplit(":", true, 1)[1])]
	return [d, PUERTO_POR_DEFECTO]


# --- Jugador -------------------------------------------------------------------------

## Abre el puente local para entrar con `codigo_mundo`. Devuelve el puerto local (0 si falla).
func abrir_jugador(direccion_relevo: String, codigo_mundo: String) -> int:
	modo = "jugador"
	relevo = direccion_relevo
	codigo = codigo_mundo.strip_edges().to_upper()
	_escucha = TCPServer.new()
	for intento in 20:
		var p := 20000 + randi() % 40000
		if _escucha.listen(p, "127.0.0.1") == OK:
			puerto_local = p
			return p
	return 0


# --- Anfitrión -----------------------------------------------------------------------

## Registra el mundo que escucha en `puerto` (en esta PC). El código llega por `registrado`.
func abrir_anfitrion(direccion_relevo: String, puerto: int, nombre_mundo: String, publico: bool) -> void:
	modo = "anfitrion"
	relevo = direccion_relevo
	puerto_local = puerto
	_nombre = nombre_mundo.replace("\n", " ").left(60)
	_publico = publico
	_conectar_control()


func _conectar_control() -> void:
	var dir := separar(relevo)
	_control = StreamPeerTCP.new()
	if _control.connect_to_host(dir[0], dir[1]) != OK:
		_control = null
		fallo.emit("no se pudo conectar con el relevo %s" % relevo)
		_reintento = 10.0
		return
	_linea = ""
	_ficha = ""
	_control.set_meta("saludo", "ANFITRION 1 %d %s\n" % [1 if _publico else 0, _nombre])


func _atender_control(delta: float) -> void:
	if _control == null:
		if modo == "anfitrion" and _reintento > 0.0:
			_reintento -= delta
			if _reintento <= 0.0:
				_conectar_control()
		return
	_control.poll()
	var estado := _control.get_status()
	if estado == StreamPeerTCP.STATUS_CONNECTED and _control.has_meta("saludo"):
		_control.put_data(str(_control.get_meta("saludo")).to_utf8_buffer())
		_control.remove_meta("saludo")
	if estado == StreamPeerTCP.STATUS_ERROR or estado == StreamPeerTCP.STATUS_NONE:
		_control = null
		codigo = ""
		fallo.emit("se perdió la conexión con el relevo; se reintenta en 10 s")
		_reintento = 10.0
		return
	if estado != StreamPeerTCP.STATUS_CONNECTED:
		return
	var n := _control.get_available_bytes()
	if n <= 0:
		return
	_linea += _control.get_utf8_string(n)
	while _linea.contains("\n"):
		var l := _linea.get_slice("\n", 0).strip_edges()
		_linea = _linea.substr(_linea.find("\n") + 1)
		var partes := l.split(" ")
		match partes[0]:
			"CODIGO":
				codigo = partes[1]
				_ficha = partes[2]
				print("[Relevo] Tu mundo tiene el código %s (en %s): tus amigos entran con él, sin abrir puertos." % [codigo, relevo])
				registrado.emit(codigo)
			"NUEVA":
				_nuevo_par_anfitrion(int(partes[1]))
			"ERROR":
				fallo.emit(l.substr(6))


func _nuevo_par_anfitrion(n: int) -> void:
	var dir := separar(relevo)
	var b := StreamPeerTCP.new()
	var a := StreamPeerTCP.new()
	if b.connect_to_host(dir[0], dir[1]) != OK or a.connect_to_host("127.0.0.1", puerto_local) != OK:
		return
	_pares.append({"a": a, "b": b, "fase": "conectando", "saludo": "DATOS %s %d\n" % [_ficha, n]})


# --- Copiar bytes --------------------------------------------------------------------

func _process(delta: float) -> void:
	if modo == "anfitrion":
		_atender_control(delta)
	if _escucha and _escucha.is_connection_available():
		var a := _escucha.take_connection()
		var b := StreamPeerTCP.new()
		var dir := separar(relevo)
		if b.connect_to_host(dir[0], dir[1]) == OK:
			_pares.append({"a": a, "b": b, "fase": "conectando", "saludo": "ENTRAR %s\n" % codigo, "respuesta": ""})
		_escucha.stop()   # un puente por conexión: el juego abre otro si vuelve a entrar
		_escucha = null
	for par in _pares.duplicate():
		if not _atender_par(par):
			(par["a"] as StreamPeerTCP).disconnect_from_host()
			(par["b"] as StreamPeerTCP).disconnect_from_host()
			_pares.erase(par)
	if modo == "jugador" and _escucha == null and _pares.is_empty():
		queue_free()   # terminó (o falló): el puente ya no sirve


## Devuelve false cuando el par terminó.
func _atender_par(par: Dictionary) -> bool:
	var a: StreamPeerTCP = par["a"]
	var b: StreamPeerTCP = par["b"]
	a.poll()
	b.poll()
	for s in [a, b]:
		if s.get_status() in [StreamPeerTCP.STATUS_ERROR, StreamPeerTCP.STATUS_NONE]:
			return false
	if par["fase"] == "conectando":
		if a.get_status() != StreamPeerTCP.STATUS_CONNECTED or b.get_status() != StreamPeerTCP.STATUS_CONNECTED:
			return true
		b.put_data(str(par["saludo"]).to_utf8_buffer())
		par["fase"] = "esperando_ok" if modo == "jugador" else "unido"
	if par["fase"] == "esperando_ok":
		# Lo que manda el relevo antes de los bytes del mundo: «OK» o «ERROR motivo».
		while b.get_available_bytes() > 0 and not str(par["respuesta"]).contains("\n"):
			par["respuesta"] += b.get_utf8_string(1)
		if not str(par["respuesta"]).contains("\n"):
			return true
		var r := str(par["respuesta"]).strip_edges()
		if r != "OK":
			var motivo := r.trim_prefix("ERROR ") if r.begins_with("ERROR") else "el relevo no respondió bien"
			push_warning("[Relevo] No se pudo entrar con el código %s: %s" % [codigo, motivo])
			fallo.emit(motivo)
			return false
		par["fase"] = "unido"
	return _copiar(a, b) and _copiar(b, a)


static func _copiar(desde: StreamPeerTCP, hacia: StreamPeerTCP) -> bool:
	var n := desde.get_available_bytes()
	if n > 0:
		var r := desde.get_partial_data(n)
		if r[0] != OK:
			return false
		var datos: PackedByteArray = r[1]
		if hacia.put_data(datos) != OK:
			return false
	return true
