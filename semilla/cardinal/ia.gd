extends Node
## Conversación con IA local (Ollama) para los NPC. Solo existe en el servidor.
##
## Es opcional: sin --ia está apagada y los NPC responden con su diálogo fijo.
##   --ia                 activa la IA en http://127.0.0.1:11434 (Ollama local)
##   --ia=URL             activa la IA en otra dirección (por ejemplo http://192.168.1.5:11434)
##   --ia-modelo=NOMBRE   modelo de Ollama (por defecto llama3.1:8b)
##   --ia-espera=SEGUNDOS cuánto se espera una respuesta antes de rendirse (por defecto 8)
##
## La IA solo conversa: no da objetos ni experiencia ni cambia misiones (eso lo
## decide misiones.gd). Si tarda, falla o está apagada, la respuesta es "" y
## Cardinal usa el diálogo fijo del NPC: el juego nunca depende de Ollama.

const URL_POR_DEFECTO := "http://127.0.0.1:11434"
const MODELO_POR_DEFECTO := "llama3.1:8b"
const ESPERA_POR_DEFECTO := 8.0
const ESPERA_CALENTAR := 120.0     # cargar el modelo la primera vez puede tardar
const MAX_ENTRADA := 120           # caracteres que se aceptan del jugador
const MAX_RESPUESTA := 320         # caracteres de la respuesta del NPC
const MAX_TOKENS := 110            # límite de tokens que genera el modelo
const MAX_HISTORIAL := 6           # mensajes que se recuerdan (3 intercambios)
const ESPERA_ENTRE_MS := 2500      # un jugador no puede preguntar más seguido que esto
const MAX_SIMULTANEAS := 4         # peticiones a la vez en todo el servidor

var activa := false
var url := URL_POR_DEFECTO
var modelo := MODELO_POR_DEFECTO
var espera := ESPERA_POR_DEFECTO

var _historial := {}     # "peer_id|npc" -> Array de {role, content}
var _ultima_ms := {}     # peer_id -> momento de la última pregunta
var _pendiente := {}     # peer_id -> true mientras espera respuesta
var _en_curso := 0


func _ready() -> void:
	name = "IA"
	for arg in OS.get_cmdline_user_args():
		if arg == "--ia":
			activa = true
		elif arg.begins_with("--ia="):
			activa = true
			url = arg.get_slice("=", 1).strip_edges()
		elif arg.begins_with("--ia-modelo="):
			modelo = arg.get_slice("=", 1).strip_edges()
		elif arg.begins_with("--ia-espera="):
			espera = clampf(arg.get_slice("=", 1).to_float(), 1.0, 180.0)
	while url.ends_with("/"):
		url = url.left(-1)
	if url == "":
		url = URL_POR_DEFECTO
	if activa:
		print("[IA] NPC con IA: modelo '%s' en %s (espera máxima %.0f s)." % [modelo, url, espera])
		_calentar()
	else:
		print("[IA] Apagada: los NPC usan su diálogo fijo (actívala con --ia).")


## Pide a Ollama que cargue el modelo ya, para que la primera pregunta no tarde.
func _calentar() -> void:
	var cuerpo := {"model": modelo, "prompt": "", "keep_alive": "15m", "stream": false}
	_enviar("/api/generate", cuerpo, ESPERA_CALENTAR, func(ok: bool, _datos: Dictionary) -> void:
		if ok:
			print("[IA] Modelo '%s' listo." % modelo)
		else:
			print("[IA] No se pudo usar Ollama en %s con '%s'. Los NPC usarán su diálogo fijo hasta que responda." % [url, modelo]))


## Quita saltos de línea y caracteres de control, y recorta la longitud.
static func limpiar(texto: String, largo: int) -> String:
	var limpio := ""
	for c in texto:
		limpio += c if c.unicode_at(0) >= 32 else " "
	return limpio.strip_edges().left(largo)


## Límite por jugador: "" si puede hablar ahora (y cuenta este turno), o el
## motivo para avisarle. Se aplica también con la IA apagada.
func reservar_turno(peer_id: int) -> String:
	if _pendiente.has(peer_id):
		return "Espera a que te respondan."
	var ahora := Time.get_ticks_msec()
	if ahora - int(_ultima_ms.get(peer_id, -100000)) < ESPERA_ENTRE_MS:
		return "Espera un momento antes de volver a hablar."
	_ultima_ms[peer_id] = ahora
	return ""


## Pregunta al modelo. Llama a listo(respuesta) cuando hay respuesta, o a
## listo("") si la IA está apagada, ocupada, tarda demasiado o falla.
func preguntar(peer_id: int, npc_id: String, sistema: String, texto: String, listo: Callable) -> void:
	if not activa or _en_curso >= MAX_SIMULTANEAS:
		listo.call("")
		return
	var clave := "%d|%s" % [peer_id, npc_id]
	var historial: Array = _historial.get(clave, [])
	var mensajes: Array = [{"role": "system", "content": sistema}]
	mensajes.append_array(historial)
	mensajes.append({"role": "user", "content": texto})
	var cuerpo := {
		"model": modelo,
		"messages": mensajes,
		"stream": false,
		"keep_alive": "15m",
		"options": {"num_predict": MAX_TOKENS, "temperature": 0.7},
	}
	_pendiente[peer_id] = true
	_en_curso += 1
	_enviar("/api/chat", cuerpo, espera, func(ok: bool, datos: Dictionary) -> void:
		_en_curso -= 1
		_pendiente.erase(peer_id)
		var respuesta := ""
		if ok and datos.get("message") is Dictionary:
			respuesta = _recortar(str(datos["message"].get("content", "")))
		if respuesta != "":
			var nuevo := historial.duplicate()
			nuevo.append({"role": "user", "content": texto})
			nuevo.append({"role": "assistant", "content": respuesta})
			_historial[clave] = nuevo.slice(maxi(0, nuevo.size() - MAX_HISTORIAL))
		listo.call(respuesta))


## El jugador se fue: se olvida su conversación.
func olvidar(peer_id: int) -> void:
	_ultima_ms.erase(peer_id)
	_pendiente.erase(peer_id)
	for clave in _historial.keys():
		if str(clave).begins_with("%d|" % peer_id):
			_historial.erase(clave)


## Una línea de texto corta y sin formato: sin saltos, sin markdown, sin
## comillas alrededor y cortada al final de una frase.
func _recortar(texto: String) -> String:
	texto = limpiar(texto.replace("*", "").replace("#", ""), 2000)
	while texto.contains("  "):
		texto = texto.replace("  ", " ")
	if texto.length() >= 2 and ((texto.begins_with("\"") and texto.ends_with("\"")) \
			or (texto.begins_with("«") and texto.ends_with("»"))):
		texto = texto.substr(1, texto.length() - 2).strip_edges()
	if texto.length() > MAX_RESPUESTA:
		var corte := texto.left(MAX_RESPUESTA)
		var fin := maxi(corte.rfind(". "), maxi(corte.rfind("! "), corte.rfind("? ")))
		texto = corte.left(fin + 1) if fin > 40 else corte.strip_edges() + "…"
	return texto


## POST JSON sin bloquear. fin(ok, datos) siempre se llama una vez.
func _enviar(ruta: String, cuerpo: Dictionary, segundos: float, fin: Callable) -> void:
	var http := HTTPRequest.new()
	http.timeout = segundos
	add_child(http)
	http.request_completed.connect(func(resultado: int, codigo: int, _cab: PackedStringArray, datos: PackedByteArray) -> void:
		http.queue_free()
		if resultado != HTTPRequest.RESULT_SUCCESS or codigo != 200:
			var motivo := "tardó más de %.0f s" % segundos if resultado == HTTPRequest.RESULT_TIMEOUT \
				else "error %d / HTTP %d" % [resultado, codigo]
			print("[IA] Ollama no respondió (%s)." % motivo)
			fin.call(false, {})
			return
		var json: Variant = JSON.parse_string(datos.get_string_from_utf8())
		fin.call(json is Dictionary, json if json is Dictionary else {}))
	var error := http.request(url + ruta, ["Content-Type: application/json"], HTTPClient.METHOD_POST, JSON.stringify(cuerpo))
	if error != OK:
		http.queue_free()
		print("[IA] No se pudo enviar la petición a %s (error %d)." % [url, error])
		fin.call(false, {})
