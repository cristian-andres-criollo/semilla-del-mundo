extends Node
## Conversación con IA para los NPC. Solo existe en el servidor (igual que
## servidor/cardinal/src/ia.rs).
##
## Cardinal prueba una **cadena de proveedores** en orden y pasa al siguiente si
## uno falla, se queda sin cupo (HTTP 429) o tarda; si todos fallan, el NPC usa su
## diálogo fijo. Los proveedores en internet usan la API compatible con OpenAI y
## tienen plan gratis; sus claves se leen de variables de entorno del servidor
## (nunca viajan a los jugadores):
##   groq        GROQ_API_KEY        (https://console.groq.com/keys)
##   openrouter  OPENROUTER_API_KEY  (modelos «:free»)
##   gemini      GEMINI_API_KEY      (Google AI Studio)
##   ollama      local, sin clave: se activa con --ia / --ia=URL
## Opciones:
##   --ia / --ia=URL             activa Ollama (por defecto http://127.0.0.1:11434)
##   --ia-modelo=NOMBRE          modelo de Ollama (llama3.1:8b)
##   --ia-orden=a,b,c            orden de la cadena (groq,openrouter,gemini,ollama)
##   --ia-modelo-groq=…, --ia-url-groq=… (y los de los demás)
##   --ia-espera=SEGUNDOS        espera máxima por respuesta, para toda la cadena (8)
##
## La IA solo conversa: no da objetos ni experiencia ni cambia misiones (eso lo
## decide misiones.gd).

const ClavesIa = preload("res://cardinal/claves_ia.gd")
const URL_POR_DEFECTO := "http://127.0.0.1:11434"
const MODELO_POR_DEFECTO := "llama3.1:8b"
const ORDEN_POR_DEFECTO := "groq,openrouter,gemini,ollama"
## nombre → [variable con la clave, dirección, modelo por defecto]
const EXTERNOS := {
	"groq": ["GROQ_API_KEY", "https://api.groq.com/openai/v1/chat/completions", "llama-3.1-8b-instant"],
	"openrouter": ["OPENROUTER_API_KEY", "https://openrouter.ai/api/v1/chat/completions", "meta-llama/llama-3.3-70b-instruct:free"],
	"gemini": ["GEMINI_API_KEY", "https://generativelanguage.googleapis.com/v1beta/openai/chat/completions", "gemini-2.5-flash"],
}
const ESPERA_POR_DEFECTO := 8.0
const ESPERA_CALENTAR := 120.0     # cargar el modelo de Ollama la primera vez puede tardar
const MAX_ENTRADA := 120           # caracteres que se aceptan del jugador
const MAX_RESPUESTA := 320         # caracteres de la respuesta del NPC
const MAX_TOKENS := 110            # límite de tokens que genera el modelo
const MAX_HISTORIAL := 6           # mensajes que se recuerdan (3 intercambios)
const ESPERA_ENTRE_MS := 2500      # un jugador no puede preguntar más seguido que esto
const MAX_SIMULTANEAS := 4         # peticiones a la vez en todo el servidor

var activa := false
## La cadena: [{nombre, openai, url, modelo, clave}]
var proveedores: Array[Dictionary] = []
var espera := ESPERA_POR_DEFECTO

var _historial := {}     # "peer_id|npc" -> Array de {role, content}
var _ultima_ms := {}     # peer_id -> momento de la última pregunta
var _pendiente := {}     # peer_id -> true mientras espera respuesta
var _castigo := {}       # proveedor -> hasta cuándo (ms) no se le pregunta
var _en_curso := 0


func _ready() -> void:
	name = "IA"
	var opciones := {}
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--ia"):
			var partes := arg.trim_prefix("--").split("=", true, 1)
			opciones[partes[0]] = partes[1].strip_edges() if partes.size() > 1 else ""
	espera = clampf(float(opciones.get("ia-espera", ESPERA_POR_DEFECTO)), 1.0, 180.0)
	proveedores = armar_cadena(opciones, ClavesIa.por_variable)
	activa = not proveedores.is_empty()
	if activa:
		var cadena := PackedStringArray()
		for p in proveedores:
			cadena.append("%s (%s)" % [p["nombre"], p["modelo"]])
		print("[IA] NPC con IA: %s → diálogo fijo (espera máxima %.0f s)." % [" → ".join(cadena), espera])
		_calentar()
	else:
		print("[IA] Apagada: los NPC usan su diálogo fijo (actívala con una clave de Groq, OpenRouter o Gemini, o con --ia para Ollama).")


## Arma la cadena: un proveedor en internet sin clave no entra; Ollama solo con --ia.
static func armar_cadena(opciones: Dictionary, entorno: Callable) -> Array[Dictionary]:
	var lista: Array[Dictionary] = []
	var vistos := {}
	for nombre_crudo in str(opciones.get("ia-orden", ORDEN_POR_DEFECTO)).split(","):
		var nombre := nombre_crudo.strip_edges().to_lower()
		if vistos.has(nombre):
			continue
		vistos[nombre] = true
		if nombre == "ollama":
			if opciones.has("ia"):
				var url := str(opciones["ia"]).strip_edges()
				while url.ends_with("/"):
					url = url.left(-1)
				lista.append({"nombre": "ollama", "openai": false, "url": url if url != "" else URL_POR_DEFECTO,
					"modelo": str(opciones.get("ia-modelo", MODELO_POR_DEFECTO)), "clave": ""})
			continue
		if not EXTERNOS.has(nombre):
			print("[IA] Proveedor desconocido en --ia-orden: '%s' (hay: %s)." % [nombre, ORDEN_POR_DEFECTO])
			continue
		var clave := str(entorno.call(EXTERNOS[nombre][0])).strip_edges()
		if clave == "":
			continue
		lista.append({"nombre": nombre, "openai": true, "url": str(opciones.get("ia-url-" + nombre, EXTERNOS[nombre][1])),
			"modelo": str(opciones.get("ia-modelo-" + nombre, EXTERNOS[nombre][2])), "clave": clave})
	return lista


## Pide a Ollama (si está en la cadena) que cargue el modelo ya, para que la
## primera pregunta no tarde.
func _calentar() -> void:
	for p in proveedores:
		if not p["openai"]:
			var cuerpo := {"model": p["modelo"], "prompt": "", "keep_alive": "15m", "stream": false}
			_enviar(p["url"] + "/api/generate", "", cuerpo, ESPERA_CALENTAR, func(ok: bool, _codigo: int, _datos: Dictionary) -> void:
				if ok:
					print("[IA] Modelo '%s' de Ollama listo." % p["modelo"])
				else:
					print("[IA] No se pudo usar Ollama en %s con '%s'." % [p["url"], p["modelo"]]))
			return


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


## Pregunta a la cadena. Llama a listo(respuesta) cuando hay respuesta, o a
## listo("") si la IA está apagada, ocupada o ningún proveedor contestó a tiempo.
func preguntar(peer_id: int, npc_id: String, sistema: String, texto: String, listo: Callable) -> void:
	if not activa or _en_curso >= MAX_SIMULTANEAS:
		listo.call("")
		return
	var clave := "%d|%s" % [peer_id, npc_id]
	var historial: Array = _historial.get(clave, [])
	var mensajes: Array = [{"role": "system", "content": sistema}]
	mensajes.append_array(historial)
	mensajes.append({"role": "user", "content": texto})
	_pendiente[peer_id] = true
	_en_curso += 1
	conversar(mensajes, MAX_TOKENS, 0.7, func(contenido: String) -> void:
		_en_curso -= 1
		_pendiente.erase(peer_id)
		var respuesta := _recortar(contenido) if contenido != "" else ""
		if respuesta != "":
			var nuevo := historial.duplicate()
			nuevo.append({"role": "user", "content": texto})
			nuevo.append({"role": "assistant", "content": respuesta})
			_historial[clave] = nuevo.slice(maxi(0, nuevo.size() - MAX_HISTORIAL))
		listo.call(respuesta))


## Recorre la cadena: el primer proveedor que contesta gana. Cada uno tiene como
## mucho el 60 % de la espera que queda, para que haya tiempo de probar el siguiente.
## Un proveedor que falla se salta un rato (sin cupo: 60 s; clave mala: 10 min).
## Con json = true se pide al proveedor que responda solo JSON (los encargos).
func conversar(mensajes: Array, max_tokens: int, temperatura: float, listo: Callable, json := false) -> void:
	_probar(0, Time.get_ticks_msec() + int(espera * 1000.0), mensajes, max_tokens, temperatura, listo, json)


func _probar(i: int, limite_ms: int, mensajes: Array, max_tokens: int, temperatura: float, listo: Callable, json := false) -> void:
	var ahora := Time.get_ticks_msec()
	while i < proveedores.size() and ahora < int(_castigo.get(proveedores[i]["nombre"], 0)):
		i += 1
	var queda := (limite_ms - ahora) / 1000.0
	if i >= proveedores.size() or queda < 0.5:
		listo.call("")
		return
	var p: Dictionary = proveedores[i]
	var segundos := queda if i == proveedores.size() - 1 else maxf(queda * 0.6, minf(2.0, queda))
	var url: String = p["url"]
	var cuerpo := {"model": p["modelo"], "messages": mensajes, "max_tokens": max_tokens, "temperature": temperatura}
	if not p["openai"]:
		url += "/api/chat"
		cuerpo = {"model": p["modelo"], "messages": mensajes, "stream": false, "keep_alive": "15m",
			"options": {"num_predict": max_tokens, "temperature": temperatura}}
		if json:
			cuerpo["format"] = "json"
	elif json:
		cuerpo["response_format"] = {"type": "json_object"}
	_enviar(url, p["clave"], cuerpo, segundos, func(ok: bool, codigo: int, datos: Dictionary) -> void:
		var texto := ""
		if ok and p["openai"] and datos.get("choices") is Array and not datos["choices"].is_empty() \
				and datos["choices"][0] is Dictionary and datos["choices"][0].get("message") is Dictionary:
			texto = str(datos["choices"][0]["message"].get("content", "")).strip_edges()
		elif ok and not p["openai"] and datos.get("message") is Dictionary:
			texto = str(datos["message"].get("content", "")).strip_edges()
		if texto != "":
			listo.call(texto)
			return
		var pausa := 15
		if codigo == 401 or codigo == 403:
			print("[IA] %s rechazó la clave (HTTP %d): revisa la variable de su clave. Se salta 10 min." % [p["nombre"], codigo])
			pausa = 600
		elif codigo == 429:
			print("[IA] %s sin cupo por ahora (HTTP 429): se salta 60 s." % p["nombre"])
			pausa = 60
		else:
			print("[IA] %s no respondió; se prueba el siguiente." % p["nombre"])
		_castigo[p["nombre"]] = Time.get_ticks_msec() + pausa * 1000
		_probar(i + 1, limite_ms, mensajes, max_tokens, temperatura, listo, json))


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


## POST JSON sin bloquear. fin(ok, codigo_http, datos) siempre se llama una vez.
func _enviar(url: String, clave: String, cuerpo: Dictionary, segundos: float, fin: Callable) -> void:
	var http := HTTPRequest.new()
	http.timeout = segundos
	add_child(http)
	http.request_completed.connect(func(resultado: int, codigo: int, _cab: PackedStringArray, datos: PackedByteArray) -> void:
		http.queue_free()
		if resultado != HTTPRequest.RESULT_SUCCESS or codigo != 200:
			var motivo := "tardó más de %.0f s" % segundos if resultado == HTTPRequest.RESULT_TIMEOUT \
				else "error %d / HTTP %d" % [resultado, codigo]
			print("[IA] %s: sin respuesta (%s)." % [url.get_slice("/", 2), motivo])
			fin.call(false, codigo, {})
			return
		var json: Variant = JSON.parse_string(datos.get_string_from_utf8())
		fin.call(json is Dictionary, codigo, json if json is Dictionary else {}))
	var cabeceras := PackedStringArray(["Content-Type: application/json", "User-Agent: semilla-cardinal"])
	if clave != "":
		cabeceras.append("Authorization: Bearer " + clave)
	var error := http.request(url, cabeceras, HTTPClient.METHOD_POST, JSON.stringify(cuerpo))
	if error != OK:
		http.queue_free()
		print("[IA] No se pudo enviar la petición a %s (error %d)." % [url.get_slice("/", 2), error])
		fin.call(false, 0, {})
