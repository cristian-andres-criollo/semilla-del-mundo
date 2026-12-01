extends SceneTree
## Servidor falso de Ollama para las pruebas (no necesita Ollama ni un modelo).
##   godot --headless --path . --script res://pruebas/ollama_falso.gd -- --puerto=7990
## /api/generate (calentar) responde vacío. /api/chat responde una frase fija
## que repite lo que dijo el jugador, salvo si contiene "lento": entonces no
## contesta nunca, para probar que Cardinal se rinde y usa el diálogo fijo.
## También hace de proveedor compatible con OpenAI (Groq, OpenRouter, Gemini):
## /v1/chat/completions responde lo mismo en «choices». Con --sin-cupo responde
## siempre HTTP 429 (como un plan gratis agotado), para probar la cadena de IA.

var _servidor := TCPServer.new()
var _conexiones := []   # [StreamPeerTCP, texto recibido, respondida]
var _sin_cupo := false


func _initialize() -> void:
	var puerto := 7990
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--puerto="):
			puerto = arg.get_slice("=", 1).to_int()
		elif arg == "--sin-cupo":
			_sin_cupo = true
	if _servidor.listen(puerto, "127.0.0.1") != OK:
		print("[OllamaFalso] No se pudo escuchar en el puerto %d." % puerto)
		quit(1)
		return
	print("[OllamaFalso] Escuchando en 127.0.0.1:%d" % puerto)


func _process(_delta: float) -> bool:
	while _servidor.is_connection_available():
		_conexiones.append([_servidor.take_connection(), PackedByteArray(), false])
	for c in _conexiones.duplicate():
		var tcp: StreamPeerTCP = c[0]
		tcp.poll()
		if tcp.get_status() != StreamPeerTCP.STATUS_CONNECTED:
			_conexiones.erase(c)
			continue
		var disponibles := tcp.get_available_bytes()
		if disponibles > 0:
			c[1].append_array(tcp.get_data(disponibles)[1])
		if c[2]:
			continue
		var texto: String = c[1].get_string_from_utf8()
		var fin_cabecera := texto.find("\r\n\r\n")
		if fin_cabecera < 0:
			continue
		var largo := 0
		for linea in texto.left(fin_cabecera).split("\r\n"):
			if linea.to_lower().begins_with("content-length:"):
				largo = linea.get_slice(":", 1).strip_edges().to_int()
		var cuerpo_bytes: PackedByteArray = c[1].slice(texto.left(fin_cabecera).to_utf8_buffer().size() + 4)
		if cuerpo_bytes.size() < largo:
			continue
		c[2] = true
		var primera := texto.get_slice("\r\n", 0)
		var cuerpo := cuerpo_bytes.get_string_from_utf8()
		print("[OllamaFalso] %s %s" % [primera, cuerpo])
		var respuesta := {}
		if _sin_cupo:
			var nada := "{}".to_utf8_buffer()
			tcp.put_data(("HTTP/1.1 429 Too Many Requests\r\nContent-Type: application/json\r\nContent-Length: 2\r\nConnection: close\r\n\r\n").to_utf8_buffer())
			tcp.put_data(nada)
			continue
		var autorizado := texto.left(fin_cabecera).contains("Authorization: Bearer ")
		if primera.contains("/chat/completions"):
			var datos: Variant = JSON.parse_string(cuerpo)
			var mensajes: Array = datos.get("messages", []) if datos is Dictionary else []
			var ultimo := str(mensajes[-1].get("content", "")) if not mensajes.is_empty() else ""
			if ultimo.contains("lento"):
				continue
			print("[OllamaFalso] Compatible con OpenAI%s." % (" (con clave)" if autorizado else " (SIN clave)"))
			respuesta = {"choices": [{"index": 0, "message": {"role": "assistant",
				"content": "Soy un guía de la nube. Me dijiste: %s" % ultimo}}]}
		elif primera.contains("/api/chat"):
			var datos: Variant = JSON.parse_string(cuerpo)
			var mensajes: Array = datos.get("messages", []) if datos is Dictionary else []
			var ultimo := str(mensajes[-1].get("content", "")) if not mensajes.is_empty() else ""
			if ultimo.contains("lento"):
				print("[OllamaFalso] No contesto (pregunta lenta).")
				continue
			respuesta = {"model": "falso", "done": true,
				"message": {"role": "assistant", "content": "Soy un guía falso. Me dijiste: %s" % ultimo}}
		else:
			respuesta = {"model": "falso", "done": true, "response": ""}
		var json := JSON.stringify(respuesta).to_utf8_buffer()
		var cabecera := "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: %d\r\nConnection: close\r\n\r\n" % json.size()
		tcp.put_data(cabecera.to_utf8_buffer())
		tcp.put_data(json)
	return false
