extends RefCounted
## Chat y grupos de Cardinal. Todo se decide en el servidor: el cliente solo
## envía el texto que escribió; Cardinal lo valida y decide quién lo recibe.
##
## Comandos del chat:
##   texto                 → canal General (todos los jugadores de este mundo)
##   /p Nombre texto       → mensaje privado
##   /g texto              → canal del grupo
##   /invitar Nombre       → invita a tu grupo (o crea uno contigo de líder)
##   /aceptar  /rechazar   → responde a una invitación
##   /salir                → deja el grupo
##   /reportar Nombre motivo → lo ve el dueño del mundo (cardinal/moderacion.gd)
##   /bloquear Nombre, /desbloquear Nombre, /bloqueados → no recibir sus mensajes ni invitaciones
##                          (se guarda con el personaje: vale en todos los mundos)
##   /ayuda                → lista de comandos
##   /decir texto          → hablarle al NPC cercano (lo atiende cardinal.gd)
##
## Grupos: hasta MAX_GRUPO jugadores del mismo mundo. La experiencia de cada
## enemigo derrotado se reparte entre los miembros vivos que estén cerca, con
## un pequeño extra por jugar juntos, y las derrotas cuentan para las misiones
## de todos ellos. Los grupos viven en el servidor del mundo: al viajar por un
## portal se deja el grupo.

const MAX_LARGO := 140
# Límite anti-spam: cada jugador tiene hasta MAX_FICHAS mensajes seguidos y
# recupera uno cada RECARGA_MS (permite ráfagas cortas, frena las largas).
const MAX_FICHAS := 4.0
const RECARGA_MS := 800.0
const MAX_GRUPO := 4
const MAX_BLOQUEADOS := 100
const Nexus = preload("res://nexus/nexus.gd")
const RADIO_EXP_GRUPO := 25.0      # distancia para compartir experiencia
const EXTRA_POR_MIEMBRO := 0.2     # +20 % de EXP total por cada compañero extra

const AYUDA := "Comandos: /p Nombre texto · /g texto · /reportar Nombre motivo · /bloquear Nombre · /invitar Nombre · /aceptar · /rechazar · /salir · /decir texto (al NPC cercano) · /pasaporte (tus mundos y logros) · /perfil [Nombre | tu frase]"

var _jugadores: Node
var _grupos := {}         # id de grupo -> Array de peer_id (el primero es el líder)
var _grupo_de := {}       # peer_id -> id de grupo
var _invitaciones := {}   # peer_id invitado -> peer_id de quien invita
var _fichas := {}         # peer_id -> [fichas, ms de la última recarga]
var _siguiente_grupo := 1
var _falta_spam := {}     # peer_id -> ms de la última falta por spam (como mucho una cada 10 s)
## La moderación automática (cardinal/moderacion.gd) y cómo aplicar sus medidas
## (aplicar_medida(jugador, medida)); las pone cardinal.gd.
var moderacion: RefCounted
var aplicar_medida: Callable
## Los personajes (peer_id -> personaje, con "bloqueados") y cómo guardarlos: los pone cardinal.gd.
var personajes := {}
var guardar: Callable


func _init(jugadores: Node) -> void:
	_jugadores = jugadores


# --- Chat --------------------------------------------------------------------

## Antes de todo lo que escribe un jugador: anti-spam, silencio y lenguaje ofensivo (como el
## Cardinal de Rust). Devuelve el texto (con lo ofensivo tapado) o "" si no se debe atender.
func moderar(jugador: Node, texto: String) -> String:
	texto = _limpiar(texto)
	if texto == "":
		return ""
	var id: int = jugador.peer_id
	var ahora := Time.get_unix_time_from_system()
	if not _gastar_ficha(id):
		var ms := Time.get_ticks_msec()
		if moderacion and ms - int(_falta_spam.get(id, -100000)) >= 10000:
			_falta_spam[id] = ms
			_medida(jugador, moderacion.falta(jugador.nombre, "enviar mensajes sin parar (spam)", ahora))
		else:
			_sistema(jugador, "Vas demasiado rápido. Espera un momento.")
		return ""
	var comando := texto.get_slice(" ", 0).to_lower() if texto.begins_with("/") else ""
	if moderacion and comando in ["", "/p", "/privado", "/susurrar", "/g", "/grupo", "/decir", "/d"]:
		var quedan: float = moderacion.silenciado(jugador.nombre, ahora)
		if quedan >= 0.0:
			_sistema(jugador, "El Cardinal te silenció: podrás hablar en %d min. Mientras tanto puedes jugar y usar los demás comandos." % ceili(quedan / 60.0))
			return ""
		var r: Array = moderacion.filtrar(texto)
		if r[1]:
			texto = r[0]
			_medida(jugador, moderacion.falta(jugador.nombre, "lenguaje ofensivo", ahora))
			if not is_instance_valid(jugador) or not moderacion.expulsado(jugador.nombre, ahora).is_empty():
				return ""
		moderacion.recordar(jugador.nombre, texto)
	return texto


func _medida(jugador: Node, medida: Dictionary) -> void:
	if aplicar_medida.is_valid():
		aplicar_medida.call(jugador, medida)


## Un jugador envió una línea de chat (ya validado que es suyo y moderado con moderar()).
func recibir(jugador: Node, texto: String) -> void:
	texto = _limpiar(texto)
	if texto == "":
		return
	var id: int = jugador.peer_id

	if not texto.begins_with("/"):
		print("[Chat] General %s: %s" % [jugador.nombre, texto])
		for otro in _jugadores.get_children():
			if not _bloquea(otro.peer_id, jugador.nombre):
				_enviar(otro, "general", jugador.nombre, texto)
		return

	var partes := texto.split(" ", false, 2)
	var comando := partes[0].to_lower()
	match comando:
		"/p", "/privado", "/susurrar":
			if partes.size() < 3:
				_sistema(jugador, "Uso: /p Nombre texto")
				return
			var destino := _buscar(partes[1])
			if destino == null:
				_sistema(jugador, "'%s' no está en este mundo." % partes[1])
				return
			if _bloquea(destino.peer_id, jugador.nombre):
				_sistema(jugador, "%s no acepta tus mensajes." % destino.nombre)
				return
			print("[Chat] Privado %s → %s: %s" % [jugador.nombre, destino.nombre, partes[2]])
			_enviar(destino, "privado_de", jugador.nombre, partes[2])
			_enviar(jugador, "privado_a", destino.nombre, partes[2])
		"/g", "/grupo":
			var resto := texto.substr(partes[0].length()).strip_edges()
			if not _grupo_de.has(id):
				_sistema(jugador, "No estás en un grupo. Invita a alguien con /invitar Nombre.")
				return
			if resto == "":
				return
			print("[Chat] Grupo %s: %s" % [jugador.nombre, resto])
			for miembro in _miembros(id):
				if not _bloquea(miembro.peer_id, jugador.nombre):
					_enviar(miembro, "grupo", jugador.nombre, resto)
		"/invitar":
			if partes.size() < 2:
				_sistema(jugador, "Uso: /invitar Nombre")
				return
			invitar(jugador, partes[1])
		"/aceptar":
			aceptar(jugador)
		"/rechazar":
			if _invitaciones.has(id):
				var quien := _jugador(int(_invitaciones[id]))
				_invitaciones.erase(id)
				_sistema(jugador, "Rechazaste la invitación.")
				if quien:
					_sistema(quien, "%s rechazó tu invitación." % jugador.nombre)
			else:
				_sistema(jugador, "No tienes invitaciones pendientes.")
		"/salir":
			if _grupo_de.has(id):
				salir(id)
			else:
				_sistema(jugador, "No estás en un grupo.")
		"/reportar":
			if partes.size() < 2:
				_sistema(jugador, "Uso: /reportar Nombre motivo (el dueño del mundo lo verá con sus últimas frases)")
				return
			var otro := _buscar(partes[1])
			var reportado: String = otro.nombre if otro else partes[1]
			if moderacion == null:
				return
			var r: Dictionary = moderacion.reportar(jugador.nombre, reportado, partes[2] if partes.size() > 2 else "sin motivo",
				Time.get_unix_time_from_system())
			if not r["ok"]:
				_sistema(jugador, r["motivo"])
				return
			_sistema(jugador, "Gracias. Tu reporte sobre %s quedó registrado. Si te molesta, usa /bloquear %s." % [reportado, reportado])
			if not (r["medida"] as Dictionary).is_empty() and otro:
				_medida(otro, r["medida"])
		"/bloquear", "/desbloquear":
			if partes.size() < 2:
				_sistema(jugador, "Uso: %s Nombre" % comando)
				return
			var otro := _buscar(partes[1])
			_sistema(jugador, cambiar_bloqueo(id, otro.nombre if otro else partes[1], comando == "/bloquear"))
		"/bloqueados":
			var lista := bloqueados(id)
			_sistema(jugador, "No has bloqueado a nadie." if lista.is_empty() else "Bloqueados: " + ", ".join(lista))
		"/ayuda", "/?":
			_sistema(jugador, AYUDA)
		_:
			_sistema(jugador, "Comando desconocido. " + AYUDA)


## Los nombres que este jugador bloqueó (se guardan con su personaje y viajan con él).
func bloqueados(id: int) -> Array:
	var p: Variant = personajes.get(id)
	var lista: Variant = p.get("bloqueados", []) if p is Dictionary else []
	return (lista as Array).duplicate() if lista is Array else []


## ¿`id` bloqueó a `nombre`? Entonces no recibe sus mensajes ni sus invitaciones.
func _bloquea(id: int, nombre: String) -> bool:
	return bloqueados(id).any(func(b: Variant) -> bool: return str(b).to_lower() == nombre.to_lower())


func cambiar_bloqueo(id: int, otro: String, bloquear: bool) -> String:
	if not Nexus.nombre_valido(otro):
		return "Ese nombre no es válido."
	var jugador := _jugador(id)
	if jugador and otro.to_lower() == str(jugador.nombre).to_lower():
		return "No puedes bloquearte a ti mismo."
	var lista := bloqueados(id)
	var estaba := lista.any(func(b: Variant) -> bool: return str(b).to_lower() == otro.to_lower())
	var texto := ""
	if bloquear and estaba:
		return "%s ya estaba bloqueado." % otro
	if not bloquear and not estaba:
		return "%s no estaba bloqueado." % otro
	if bloquear:
		if lista.size() >= MAX_BLOQUEADOS:
			return "Puedes bloquear a %d personas como máximo." % MAX_BLOQUEADOS
		lista.append(otro)
		texto = "Bloqueaste a %s: no verás sus mensajes ni recibirás sus invitaciones (en ningún mundo)." % otro
	else:
		lista = lista.filter(func(b: Variant) -> bool: return str(b).to_lower() != otro.to_lower())
		texto = "Desbloqueaste a %s." % otro
	print("[Cardinal] %s %s a %s." % [jugador.nombre if jugador else "?", "bloqueó" if bloquear else "desbloqueó", otro])
	if personajes.get(id) is Dictionary:
		personajes[id]["bloqueados"] = lista
		if guardar.is_valid():
			guardar.call(id)
	return texto


func _gastar_ficha(id: int) -> bool:
	var ahora := float(Time.get_ticks_msec())
	var estado: Array = _fichas.get(id, [MAX_FICHAS, ahora])
	var fichas := minf(MAX_FICHAS, float(estado[0]) + (ahora - float(estado[1])) / RECARGA_MS)
	if fichas < 1.0:
		_fichas[id] = [fichas, ahora]
		return false
	_fichas[id] = [fichas - 1.0, ahora]
	return true


## Quita saltos de línea y caracteres de control, y recorta la longitud.
func _limpiar(texto: String) -> String:
	var limpio := ""
	for c in texto:
		if c.unicode_at(0) >= 32:
			limpio += c
	return limpio.strip_edges().left(MAX_LARGO)


func _enviar(destino: Node, canal: String, autor: String, texto: String) -> void:
	destino.recibir_chat.rpc_id(destino.peer_id, canal, autor, texto)


func _sistema(destino: Node, texto: String) -> void:
	_enviar(destino, "sistema", "", texto)


# --- Grupos ------------------------------------------------------------------

func invitar(jugador: Node, nombre_destino: String) -> void:
	var id: int = jugador.peer_id
	var destino := _buscar(nombre_destino)
	if destino == null:
		_sistema(jugador, "'%s' no está en este mundo." % nombre_destino)
		return
	if destino == jugador:
		_sistema(jugador, "No puedes invitarte a ti mismo.")
		return
	if _grupo_de.has(id) and _grupos[_grupo_de[id]][0] != id:
		_sistema(jugador, "Solo el líder del grupo puede invitar.")
		return
	if _grupo_de.has(destino.peer_id):
		_sistema(jugador, "%s ya está en un grupo." % destino.nombre)
		return
	if _grupo_de.has(id) and _grupos[_grupo_de[id]].size() >= MAX_GRUPO:
		_sistema(jugador, "El grupo está lleno (máximo %d)." % MAX_GRUPO)
		return
	if _bloquea(destino.peer_id, jugador.nombre):
		_sistema(jugador, "%s no acepta tus invitaciones." % destino.nombre)
		return
	_invitaciones[destino.peer_id] = id
	print("[Cardinal] %s invitó a %s a su grupo." % [jugador.nombre, destino.nombre])
	_sistema(jugador, "Invitaste a %s." % destino.nombre)
	_sistema(destino, "%s te invita a su grupo. Escribe /aceptar o /rechazar." % jugador.nombre)


func aceptar(jugador: Node) -> void:
	var id: int = jugador.peer_id
	if not _invitaciones.has(id):
		_sistema(jugador, "No tienes invitaciones pendientes.")
		return
	var lider_id := int(_invitaciones[id])
	_invitaciones.erase(id)
	var lider := _jugador(lider_id)
	if lider == null:
		_sistema(jugador, "Quien te invitó ya no está en este mundo.")
		return
	if _grupo_de.has(id):
		_sistema(jugador, "Ya estás en un grupo. Usa /salir primero.")
		return
	var id_grupo: int
	if _grupo_de.has(lider_id):
		id_grupo = _grupo_de[lider_id]
		if _grupos[id_grupo].size() >= MAX_GRUPO:
			_sistema(jugador, "Ese grupo ya está lleno.")
			return
	else:
		id_grupo = _siguiente_grupo
		_siguiente_grupo += 1
		_grupos[id_grupo] = [lider_id]
		_grupo_de[lider_id] = id_grupo
	_grupos[id_grupo].append(id)
	_grupo_de[id] = id_grupo
	# Las invitaciones cruzadas entre miembros ya no tienen sentido.
	for p in _grupos[id_grupo]:
		if _invitaciones.has(p) and _invitaciones[p] in _grupos[id_grupo]:
			_invitaciones.erase(p)
	print("[Cardinal] %s se unió al grupo de %s." % [jugador.nombre, lider.nombre])
	for miembro in _miembros(id):
		_sistema(miembro, "%s se unió al grupo." % jugador.nombre)
	_anunciar_grupo(id_grupo)


## Saca a un jugador de su grupo (al usar /salir, desconectarse o viajar).
## avisar = false cuando el jugador ya se desconectó (no se le puede escribir).
func salir(id: int, avisar := true) -> void:
	_invitaciones.erase(id)
	if not avisar:
		_fichas.erase(id)
	if not _grupo_de.has(id):
		return
	var id_grupo: int = _grupo_de[id]
	var miembros: Array = _grupos[id_grupo]
	miembros.erase(id)
	_grupo_de.erase(id)
	var quien := _jugador(id)
	var nombre: String = quien.nombre if quien else "Alguien"
	if quien and avisar:
		_sistema(quien, "Dejaste el grupo.")
		quien.recibir_grupo.rpc_id(id, PackedStringArray(), "")
	print("[Cardinal] %s dejó el grupo." % nombre)
	if miembros.size() <= 1:
		# Un grupo de uno no es grupo: se disuelve.
		for p in miembros:
			_grupo_de.erase(p)
			var resto := _jugador(p)
			if resto:
				_sistema(resto, "%s dejó el grupo. El grupo se disolvió." % nombre)
				resto.recibir_grupo.rpc_id(p, PackedStringArray(), "")
		_grupos.erase(id_grupo)
		return
	for miembro in _miembros(miembros[0]):
		_sistema(miembro, "%s dejó el grupo." % nombre)
	_anunciar_grupo(id_grupo)


## Envía a cada miembro la lista del grupo (el cliente lee la vida y el
## nivel de los nodos de jugador, que ya se replican a todos).
func _anunciar_grupo(id_grupo: int) -> void:
	var nombres := PackedStringArray()
	for p in _grupos[id_grupo]:
		var j := _jugador(p)
		if j:
			nombres.append(j.nombre)
	var lider := nombres[0] if not nombres.is_empty() else ""
	for p in _grupos[id_grupo]:
		var j := _jugador(p)
		if j:
			j.recibir_grupo.rpc_id(p, nombres, lider)


## Miembros (nodos) del grupo de este jugador; solo él si no tiene grupo.
func _miembros(id: int) -> Array:
	if not _grupo_de.has(id):
		var solo := _jugador(id)
		return [solo] if solo else []
	var lista := []
	for p in _grupos[_grupo_de[id]]:
		var j := _jugador(p)
		if j:
			lista.append(j)
	return lista


## Quién se lleva la recompensa de un enemigo: el atacante y, si tiene grupo,
## los compañeros vivos que están cerca. Devuelve [jugadores, exp_por_cada_uno].
func repartir(atacante: Node, experiencia: int, posicion: Vector3) -> Array:
	var cerca := []
	for j in _miembros(atacante.peer_id):
		if j == atacante or (j.vida > 0 and j.position.distance_to(posicion) <= RADIO_EXP_GRUPO):
			cerca.append(j)
	if cerca.size() <= 1:
		return [[atacante], experiencia]
	var total := experiencia * (1.0 + EXTRA_POR_MIEMBRO * (cerca.size() - 1))
	return [cerca, ceili(total / cerca.size())]


func _jugador(id: int) -> Node:
	return _jugadores.get_node_or_null(str(id))


func _buscar(nombre: String) -> Node:
	for j in _jugadores.get_children():
		if str(j.nombre).to_lower() == nombre.to_lower() and not j.is_queued_for_deletion():
			return j
	return null
