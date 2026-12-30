extends CharacterBody3D
## Jugador con servidor autoritativo:
## - El cliente dueño SOLO envía su entrada (teclas) y sus pedidos de ataque.
## - El servidor simula el movimiento, valida los ataques y calcula el daño.
## - Posición oficial, orientación y estadísticas se replican a todos.
## - Cada cliente se desliza suavemente hacia la posición oficial (interpolación).
## Así un cliente no puede teletransportarse ni hacer daño infinito.

const Reglas = preload("res://core/reglas.gd")
const Efectos = preload("res://core/efectos.gd")
const Sonidos = preload("res://core/sonidos.gd")
const Muneco = preload("res://core/muneco.gd")
const TipoJuego = preload("res://core/tipo_juego.gd")
const Sincronia = preload("res://red/sincronia.gd")
const Objetos = preload("res://core/objetos.gd")
const Conversion = preload("res://core/conversion.gd")
const Entrada = preload("res://cliente/sentidos/entrada.gd")
const Retroceso = preload("res://core/retroceso.gd")
const Fuentes = preload("res://cliente/sentidos/fuentes.gd")
const Sentidos = preload("res://cliente/sentidos/sentidos.gd")
const Chat = preload("res://cliente/chat.gd")
const VR = preload("res://cliente/vr.gd")
const Controles = preload("res://cliente/controles.gd")
const EntidadesJ = preload("res://core/entidades.gd")

signal murio(jugador: Node)
signal subio_nivel(jugador: Node)
signal quiere_hablar(jugador: Node, npc_id: String)
signal quiere_chatear(jugador: Node, texto: String)
## Servidor: pidió usar una entidad (tecla E) o pulsó una tecla de acción (código por entidad).
signal quiere_usar_entidad(jugador: Node, id_red: int)
signal quiere_voxel(jugador: Node, pos: Vector3i, m: int)
signal pulso_tecla(jugador: Node, tecla: int)

const INVULNERABLE_AL_REVIVIR_MS := 2000
const SUAVIZADO := 14.0           # qué tan rápido se alcanza la posición oficial
const DISTANCIA_TELETRANSPORTE := 4.0  # más lejos que esto: saltar sin deslizar
const SENSIBILIDAD_RATON := 0.3
const DISTANCIA_HABLAR := 3.5
const ESPERA_TECLA_MS := 100      # como mucho 10 teclas de acción por segundo

var peer_id: int = 1
var nombre := "Jugador"
var tono := 0.5  # color del personaje (viene del Nexus, igual en todos los mundos)

# Replicado SIEMPRE (unas 30 veces por segundo): lo decide el servidor.
var pos_red := Vector3.ZERO   # posición oficial
var orientacion := 0.0        # hacia dónde mira (radianes, eje Y)

# Estadísticas: solo el servidor las cambia; se replican cuando cambian.
var nivel: int = 1
var experiencia: int = 0
var vida: int = 100
var vida_max: int = 100
## Estadísticas de ESTE mundo (core/reglas.gd) con el equipo sumado: id -> valor.
## "vida" es la vida máxima. Se reemplaza entera al cambiar (para la red).
var stats: Dictionary = {}
## Recursos que se gastan (maná, energía...): id -> valor actual. La vida va aparte.
var recursos: Dictionary = {}
## Las reglas del mundo: las pone main.gd antes de configurar.
var reglas: RefCounted
# Inventario y equipo (viajan entre mundos). Siempre se REEMPLAZAN por un
# diccionario nuevo al cambiar, para que la red detecte el cambio.
var inventario: Dictionary = {}  # id -> cantidad
var equipo: Dictionary = {}      # "arma" / "armadura" -> id
var equipo_partida := ""         # solo en el servidor: el equipo de la partida (especificacion/partida.md)
# Misiones: "mundo/mision" -> {estado, progreso}. Las decide Cardinal.
var misiones: Dictionary = {}
## Marcas de los eventos ("mundo/nombre" -> número): las guarda el Nexus. Solo servidor.
var marcas: Dictionary = {}
## Pasaporte (solo servidor): mundos visitados {mundo: {primera, veces}} y
## logros {"mundo/id": {nombre, fecha}}. Los guarda el Nexus.
var visitados: Dictionary = {}
var logros: Dictionary = {}
var id_mundo := ""
var _misiones_def: Dictionary = {}  # misiones de este mundo (para el HUD)

var _catalogo: Dictionary = {}   # objetos válidos en este mundo
var _entrada := Vector2.ZERO
# Predicción en el cliente (especificacion/prediccion.md).
var _n_entrada := 0          # servidor: la última entrada aplicada; cliente: el número de la última enviada
var _historial: Array = []   # cliente: [n, dir, salto, delta] que el servidor aún no confirmó
var correcciones := 0        # cliente: cuántas veces se corrigió (para las pruebas)
const MAX_HISTORIAL := 120
var montado: Node = null   # servidor: el vehículo que maneja (especificacion/fisica.md)
var _saltar := false
var _gravedad: float = ProjectSettings.get_setting("physics/3d/default_gravity")
const RADIO := 0.4
var _estado_fisica := {}          # doble salto y viento entre pasos (core/tipo_juego.gd)
var _sentido := {}                # lo que el jugador siente donde está (agua, viento...)
var _zona_acumulada := 0.0        # lava/curación: fracción de punto de vida
var _ultimo_ataque_ms := -100000
var _ultima_tecla_ms := -100000
var _invulnerable_hasta_ms := 0
var _color: Color
var _visual: Node3D        # todo lo que gira y se anima (no afecta la física)
var _malla: MeshInstance3D
var _muneco: Node3D   # core/muneco.gd
## Avatar VRM (Fase D): lo pone red/avatares.gd. Sin avatar se ve la cápsula.
var avatar_huella := ""
var _avatar: Node3D
var _animador: Node
var _pos_anterior := Vector3.ZERO
var _vr: Node3D  # realidad virtual (solo el jugador local, con visor): cliente/vr.gd
var _etiqueta: Label3D
var _hud: Label
var _barra_vida: ProgressBar
var _barra_exp: ProgressBar
var _modo_bot := ""
var _espera_bot := 0.0
var _esperas := {}         # habilidad -> ms a partir de los que se puede volver a usar
var _regeneracion := {}    # recurso -> fracción acumulada
var _chat: Chat                # chat y panel de grupo (solo el jugador local)
var _grupo := PackedStringArray()

# Cámara (solo el jugador local)
var _pivote_camara: Node3D
var _brazo: SpringArm3D
var _camara: Camera3D
var _modo_camara := ""   # "" hasta que el mundo esté listo (ver _ajustar_camara)
var _yaw_camara := 0.0
var _pitch_camara := -25.0


## Datos que manda Cardinal al crear el jugador (se usan igual en servidor y clientes):
## id, pos, nombre, tono, nivel y experiencia universales, y las reglas de ESTE mundo.
func configurar(d: Dictionary) -> void:
	peer_id = int(d["id"])
	name = str(peer_id)
	position = d["pos"]
	pos_red = position
	nombre = str(d.get("nombre", "Jugador"))
	tono = float(d.get("tono", 0.5))
	nivel = maxi(1, int(d.get("nivel", 1)))
	experiencia = maxi(0, int(d.get("experiencia", 0)))
	inventario = d.get("inventario", {}).duplicate()
	equipo = d.get("equipo", {}).duplicate()
	_catalogo = d.get("catalogo", {})
	misiones = d.get("misiones", {}).duplicate(true)
	marcas = d.get("marcas", {}).duplicate()
	visitados = d.get("visitados", {}).duplicate(true)
	logros = d.get("logros", {}).duplicate(true)
	id_mundo = str(d.get("id_mundo", ""))
	_misiones_def = d.get("misiones_def", {})
	if reglas == null:
		reglas = Reglas.desde_mundo({})
	_aplicar_reglas()
	vida = vida_max
	_llenar_recursos()


## Convierte el nivel universal en estadísticas según las reglas del mundo actual,
## y suma lo que da el equipo (según cómo ESTE mundo define cada objeto).
func _aplicar_reglas() -> void:
	var mundo := _mundo()
	var nuevas: Dictionary = reglas.stats_para_nivel(Conversion.nivel(mundo.conversion(), nivel) if mundo else nivel)
	for ranura in equipo:
		var objeto: Dictionary = _catalogo.get(equipo[ranura], {})
		# Solo cuenta si en ESTE mundo ese objeto va en esa ranura.
		if str(objeto.get("tipo", "")) != ranura or not ranura in reglas.ranuras():
			continue
		var b: Dictionary = reglas.bonos(objeto)
		for id in b:
			nuevas[id] = maxi(0, int(nuevas[id]) + int(b[id]))
	nuevas["vida"] = maxi(1, int(nuevas["vida"]))
	stats = nuevas
	vida_max = stats["vida"]
	vida = mini(vida, vida_max)
	var nuevos := {}
	for id in reglas.estadisticas():
		if id != "vida" and reglas.es_recurso(id):
			nuevos[id] = mini(int(recursos.get(id, stats[id])), int(stats[id]))
	recursos = nuevos


func _llenar_recursos() -> void:
	var llenos := {}
	for id in recursos:
		llenos[id] = int(stats[id])
	recursos = llenos


## Variables para las fórmulas de combate (ver core/reglas.gd).
func variables_combate() -> Dictionary:
	var v := stats.duplicate()
	v["nivel"] = nivel
	v["vida_actual"] = vida
	for id in recursos:
		v[id + "_actual"] = recursos[id]
	return v


func _ready() -> void:
	add_to_group("jugadores")
	_color = Color.from_hsv(tono, 0.7, 0.95)
	_construir_cuerpo()
	add_child(Sincronia.crear(
		["pos_red", "orientacion"],
		["vida", "vida_max", "nivel", "experiencia", "stats", "recursos", "inventario", "equipo", "misiones"]))
	# Si ya se sabe qué avatar usa, ponérselo (red/avatares.gd).
	var avatares := get_tree().get_first_node_in_group("avatares")
	if avatares:
		avatares.jugador_aparecio.call_deferred(self)
	if _es_local():
		if Red.vr_activo:
			_crear_vr()
		else:
			_crear_camara()
		_crear_hud()
		_crear_panel_inventario()
		_crear_panel_dialogo()
		_chat = Chat.new()
		add_child(_chat)
		_enchufar_entrada_y_sentidos()
		_chat.enviar.connect(func(texto: String) -> void:
			# Con el diálogo de un NPC abierto, lo que escribes se lo dices a él.
			if _panel_dialogo.visible and not texto.begins_with("/"):
				texto = "/decir " + texto
			enviar_chat.rpc_id(1, texto))
		for arg in OS.get_cmdline_user_args():
			if arg == "--bot":
				_modo_bot = "caminar"
			elif arg == "--bot=quieto":
				_modo_bot = "quieto"
			elif arg == "--bot=portal":
				_modo_bot = "portal"
			elif arg == "--bot=npc":
				_modo_bot = "npc"
			elif arg == "--bot=grupo":
				_modo_bot = "grupo"
			elif arg == "--bot=ia":
				_modo_bot = "ia"
		# Pruebas: escribir algo en el chat unos segundos después de entrar.
		if Red.opciones.get("chat-al-entrar") is String:
			var texto := str(Red.opciones["chat-al-entrar"])
			get_tree().create_timer(4.0).timeout.connect(func() -> void:
				if is_inside_tree():
					enviar_chat.rpc_id(1, texto))


func _process(delta: float) -> void:
	if _es_local():
		_sentir()
	# Interpolación: los clientes se deslizan hacia la posición oficial.
	if not multiplayer.is_server() and not (_es_local() and _con_prediccion()):
		if position.distance_to(pos_red) > DISTANCIA_TELETRANSPORTE:
			position = pos_red
		else:
			position = position.lerp(pos_red, 1.0 - exp(-SUAVIZADO * delta))
	_visual.rotation.y = lerp_angle(_visual.rotation.y, orientacion, 1.0 - exp(-12.0 * delta))
	if _animador and delta > 0.0:
		var paso := position - _pos_anterior
		_animador.velocidad = lerpf(_animador.velocidad, Vector2(paso.x, paso.z).length() / delta, 1.0 - exp(-10.0 * delta))
		if "velocidad_vertical" in _animador:
			# El muñeco de piezas y el avatar VRM saltan, caen y se desploman al morir.
			_animador.velocidad_vertical = lerpf(_animador.velocidad_vertical, paso.y / delta, 1.0 - exp(-12.0 * delta))
			_animador.muerto = vida <= 0
	_pos_anterior = position

	_etiqueta.text = "%s · Nv %d\nHP %d/%d" % [nombre, nivel, vida, vida_max]
	if _hud:
		_barra_vida.max_value = maxi(vida_max, 1)
		_barra_vida.value = vida
		_barra_vida.get_child(0).text = "Vida %d / %d" % [vida, vida_max]
		_barra_exp.max_value = maxi(reglas.exp_para_subir(nivel), 1)
		_barra_exp.value = experiencia
		_barra_exp.get_child(0).text = "%s · Nivel %d · EXP %d / %d" % [nombre, nivel, experiencia, reglas.exp_para_subir(nivel)]
		_hud.text = "%s\n%s    Consumibles: %d [%s]\n%s[F1] ayuda y controles%s" % [
			_texto_estadisticas("    "), _texto_equipo(), _contar_consumibles(), Controles.nombre_tecla("pocion"),
			_texto_habilidades(), _texto_seguimiento_misiones()]
		_actualizar_panel_inventario()
		_actualizar_interaccion(delta)
	if _pivote_camara:
		_ajustar_camara()
		_pivote_camara.rotation_degrees = Vector3(_pitch_camara, _yaw_camara, 0.0)
	if _vr:
		_vr.mostrar_datos("%s · Nv %d\n%s" % [nombre, nivel, _texto_estadisticas("\n")], _filas_inventario())
		_vr.mostrar_dialogo(_texto_dialogo_vr())


func _physics_process(delta: float) -> void:
	if _es_local():
		_enviar_entrada(delta)
	if multiplayer.is_server():
		_simular(delta)
		_regenerar(delta)


## Estadísticas del mundo para mostrar: "Vida 80/100    Maná 20/30    Fuerza 12".
func _texto_estadisticas(separador: String) -> String:
	var partes := PackedStringArray()
	for id in reglas.estadisticas():
		var maximo := int(stats.get(id, 0))
		if id == "vida":
			partes.append("%s %d/%d" % [reglas.nombre(id), vida, vida_max])
		elif recursos.has(id):
			partes.append("%s %d/%d" % [reglas.nombre(id), int(recursos[id]), maximo])
		else:
			partes.append("%s %d" % [reglas.nombre(id), maximo])
	return separador.join(partes)


func _texto_equipo() -> String:
	var partes := PackedStringArray()
	for ranura in reglas.ranuras():
		partes.append("%s: %s" % [str(ranura).capitalize(), _nombre_objeto(equipo.get(ranura, ""))])
	return "    ".join(partes)


## Habilidades del mundo con su tecla y si están listas: "[2] Bola de fuego (10 Maná) · ..."
func _texto_habilidades() -> String:
	var habilidades: Dictionary = reglas.habilidades()
	if habilidades.is_empty():
		return ""
	var partes := PackedStringArray()
	var ahora := Time.get_ticks_msec()
	for id in habilidades:
		var h: Dictionary = habilidades[id]
		var coste := PackedStringArray()
		for recurso in h["coste"]:
			coste.append("%d %s" % [int(h["coste"][recurso]), reglas.nombre(recurso)])
		var estado := ""
		if nivel < int(h["nivel_minimo"]):
			estado = " — desde Nv %d" % int(h["nivel_minimo"])
		elif ahora < int(_esperas.get(id, 0)):
			estado = " — %.1f s" % ((int(_esperas[id]) - ahora) / 1000.0)
		partes.append("[%d] %s%s%s" % [int(h["tecla"]), h["nombre"],
			" (%s)" % ", ".join(coste) if not coste.is_empty() else "", estado])
	return " · ".join(partes) + "\n"


# --- Cliente -----------------------------------------------------------------

func _es_local() -> bool:
	return peer_id == multiplayer.get_unique_id()


func _enviar_entrada(delta: float) -> void:
	# La intención sale de la capa de entrada (S30): teclado, mando, visor y dispositivos por el puente.
	var entrada: Node = Entrada.actual
	var intencion: Dictionary = entrada.leer() if entrada else {}
	var dir: Vector2 = intencion.get("mover", Vector2.ZERO)
	var salto := bool(intencion.get("saltar", false))
	if _chat and _chat.escribiendo():
		dir = Vector2.ZERO  # mientras se escribe, las teclas son para el chat
		salto = false
	if entrada:
		for accion in entrada.tomar_acciones():
			_hacer_accion(accion)

	# "Adelante" es hacia donde mira la cámara.
	if dir != Vector2.ZERO:
		var en_mundo := Basis(Vector3.UP, deg_to_rad(_yaw_camara)) * Vector3(dir.x, 0.0, dir.y)
		dir = Vector2(en_mundo.x, en_mundo.z)
	# El visor y el puente pueden dar la dirección ya en el mundo (el stick izquierdo del visor).
	var en_el_mundo: Vector2 = intencion.get("mover_mundo", Vector2.ZERO)
	if en_el_mundo != Vector2.ZERO:
		dir = en_el_mundo

	# Bots de prueba: "caminar" va a +X, "portal" va al primer portal;
	# todos atacan sin parar.
	if _modo_bot != "":
		dir = Vector2.ZERO
		if _modo_bot == "caminar":
			dir = Vector2(1.0, 0.0)
		elif _modo_bot == "portal":
			dir = _direccion_al_portal()
		elif _modo_bot == "npc":
			dir = _bot_ir_al_npc(delta)
		elif _modo_bot == "grupo":
			_bot_social(delta)
		elif _modo_bot == "ia":
			dir = _bot_ir_al_npc(delta, true)
		_espera_bot -= delta
		if _espera_bot <= 0.0 and _modo_bot != "ia":
			_espera_bot = 0.6
			pedir_ataque.rpc_id(1, Retroceso.ultimo_tic)
			_bot_usar_inventario()
			for id in reglas.habilidades():
				usar_habilidad.rpc_id(1, id)  # el servidor decide si se puede

	if _con_prediccion():
		# Se mueve ya con sus teclas; el servidor lo confirma (o lo corrige) después.
		_n_entrada += 1
		_entrada = dir.limit_length(1.0)
		_saltar = salto
		_mover(delta)
		_historial.append([_n_entrada, _entrada, salto, delta])
		if _historial.size() > MAX_HISTORIAL:
			_historial.pop_front()
	recibir_entrada.rpc_id(1, dir, salto, _n_entrada)


## ¿El mundo usa predicción en el cliente? (solo para el jugador propio de un cliente)
func _con_prediccion() -> bool:
	var mundo := _mundo()
	return mundo != null and bool(mundo.tipo.get("prediccion", false)) and not multiplayer.is_server()


## Servidor → dueño: la última entrada que aplicó, y dónde está de verdad. El cliente se pone ahí y vuelve
## a aplicar las entradas que el servidor todavía no vio.
@rpc("authority", "call_remote", "unreliable_ordered")
func confirmar(n: int, pos: Vector3, vel: Vector3) -> void:
	if not _es_local() or not _con_prediccion():
		return
	while not _historial.is_empty() and int(_historial[0][0]) <= n:
		_historial.pop_front()
	var antes := position
	var entrada_antes := _entrada
	var saltar_antes := _saltar
	position = pos
	velocity = vel
	for h in _historial:
		_entrada = h[1]
		_saltar = h[2]
		_mover(h[3])
	_entrada = entrada_antes
	_saltar = saltar_antes
	var error := position.distance_to(antes)
	if error < 0.02:
		position = antes   # nada que corregir
	elif error <= DISTANCIA_TELETRANSPORTE:
		correcciones += 1


func _direccion_al_portal() -> Vector2:
	var mundo := get_node_or_null("../../Mundo")
	if mundo == null or mundo.portales().is_empty():
		return Vector2.ZERO
	var p: Array = mundo.portales()[0]["pos"]
	var hacia := Vector2(float(p[0]) - position.x, float(p[2]) - position.z)
	return hacia.normalized() if hacia.length() > 0.2 else Vector2.ZERO


## Bots de prueba: se equipan lo mejor que tengan y beben poción en cuanto
## reciben daño (así las pruebas cubren el uso de consumibles).
func _bot_usar_inventario() -> void:
	for ranura in reglas.ranuras():
		var mejor := ""
		var valor := 0
		for id in inventario:
			var o: Dictionary = _catalogo.get(id, {})
			var suma := 0
			for v in reglas.bonos(o).values():
				suma += int(v)
			if o.get("tipo") == ranura and suma > valor:
				mejor = id
				valor = suma
		if mejor != "" and equipo.get(ranura, "") != mejor:
			usar_objeto.rpc_id(1, mejor)
			return
	if vida < vida_max:
		_beber_pocion()


## Bebe la poción más pequeña que tenga (para no desperdiciar las grandes).
func _beber_pocion() -> void:
	var elegida := ""
	var menor := 1 << 30
	for id in inventario:
		var o: Dictionary = _catalogo.get(id, {})
		var cura := int(reglas.restaura(o).get("vida", 0))
		if o.get("tipo") == "consumible" and cura > 0 and cura < menor:
			elegida = id
			menor = cura
	if elegida != "":
		usar_objeto.rpc_id(1, elegida)


func _unhandled_input(event: InputEvent) -> void:
	if not _es_local():
		return
	if Controles.es(event, "pocion"):
		_beber_pocion()
	elif Controles.es(event, "hablar"):
		_hablar_o_cerrar()
	elif Controles.es(event, "inventario"):
		_panel_inventario.visible = not _panel_inventario.visible
	elif Controles.es(event, "atacar"):
		pedir_ataque.rpc_id(1, Retroceso.ultimo_tic)
	elif _tecla_de_accion(event) > 0:
		if _mundo_con_codigo("tecla"):
			pulsar_tecla.rpc_id(1, _tecla_de_accion(event))
	elif event is InputEventKey and event.pressed and not event.echo \
			and event.physical_keycode >= KEY_2 and event.physical_keycode <= KEY_9:
		var tecla: int = event.physical_keycode - KEY_0
		for id in reglas.habilidades():
			if int(reglas.habilidades()[id]["tecla"]) == tecla:
				usar_habilidad.rpc_id(1, id)
	elif event is InputEventMouseButton and event.pressed:
		match event.button_index:
			MOUSE_BUTTON_LEFT:
				pedir_ataque.rpc_id(1, Retroceso.ultimo_tic)
			MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN:
				var paso := -0.6 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 0.6
				if _modo_camara == "isometrica":
					_camara.size = clampf(_camara.size + paso * 2.0, 8.0, 60.0)
				elif _brazo and _modo_camara != "primera_persona":
					_brazo.spring_length = clampf(_brazo.spring_length + paso, 2.5, 30.0)
	elif event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_RIGHT and not _camara_fija():
		_yaw_camara -= event.relative.x * SENSIBILIDAD_RATON
		_pitch_camara = clampf(_pitch_camara - event.relative.y * SENSIBILIDAD_RATON, -75.0,
			75.0 if _modo_camara == "primera_persona" else 10.0)


## Una acción suelta de cualquier fuente de la capa de entrada (mando, puente…), como las teclas.
func _hacer_accion(accion: String) -> void:
	match accion:
		"atacar":
			pedir_ataque.rpc_id(1, Retroceso.ultimo_tic)
		"hablar":
			_hablar_o_cerrar()
		"pocion":
			_beber_pocion()
		"inventario":
			_panel_inventario.visible = not _panel_inventario.visible
		"accion_1", "accion_2", "accion_3", "accion_4":
			if _mundo_con_codigo("tecla"):
				pulsar_tecla.rpc_id(1, int(accion.right(1)))
		"romper", "poner", "material":
			var vista := get_tree().get_first_node_in_group("voxeles_vista")
			if vista:
				vista.hacer(accion)
		_:
			if accion.begins_with("habilidad_"):
				var tecla := int(accion.trim_prefix("habilidad_"))
				for id in reglas.habilidades():
					if int(reglas.habilidades()[id]["tecla"]) == tecla:
						usar_habilidad.rpc_id(1, id)


## Tecla E (o botón B del visor): habla con el NPC cercano, o cierra el diálogo.
func _hablar_o_cerrar() -> void:
	if _panel_dialogo.visible:
		_panel_dialogo.visible = false
	else:
		var cercano := _npc_cercano()
		if not cercano.is_empty():
			hablar.rpc_id(1, str(cercano["id"]))
			return
		var entidad := _entidad_para_usar()
		if entidad:
			usar_entidad.rpc_id(1, int(entidad.get_meta("id_red")))


## La tecla de acción (1 a 4) de este evento, o 0.
func _tecla_de_accion(event: InputEvent) -> int:
	for n in range(1, 5):
		if Controles.es(event, "accion_%d" % n):
			return n
	return 0


## ¿Algún tipo de entidad del mundo tiene código para ese suceso?
func _mundo_con_codigo(suceso: String) -> bool:
	var mundo := _mundo()
	var tipos: Variant = mundo.datos.get("tipos_entidad", {}) if mundo and mundo.get("datos") is Dictionary else {}
	if not tipos is Dictionary:
		return false
	for t in tipos.values():
		if t is Dictionary and t.get("codigo") is Dictionary and t["codigo"].has(suceso):
			return true
	return false


## La entidad más cercana con código «usar» al alcance (como un NPC), o null.
func _entidad_para_usar() -> Node:
	if not _mundo_con_codigo("usar"):
		return null
	var tipos: Dictionary = _mundo().datos.get("tipos_entidad", {})
	var mejor: Node = null
	var mejor_distancia := DISTANCIA_HABLAR
	for e in get_tree().get_nodes_in_group("entidades"):
		var t: Variant = tipos.get(e.tipo)
		if not e.has_meta("id_red") or not t is Dictionary or not (t.get("codigo") is Dictionary and t["codigo"].has("usar")):
			continue
		var tam: Vector3 = EntidadesJ.tamano(e.comps) if e.comps.has("modelo") else Vector3.ZERO
		var distancia: float = Vector2(position.x - e.position.x, position.z - e.position.z).length() - maxf(tam.x, tam.z) / 2.0
		if distancia <= mejor_distancia:
			mejor = e
			mejor_distancia = distancia
	return mejor


# --- Servidor (Cardinal) -----------------------------------------------------

@rpc("any_peer", "call_local", "unreliable_ordered")
func recibir_entrada(dir: Vector2, salto: bool, n := 0) -> void:
	if not multiplayer.is_server():
		return
	# Validación: solo el dueño puede mover a este jugador.
	if multiplayer.get_remote_sender_id() != peer_id:
		return
	_n_entrada = n
	# Validación: nadie puede ir más rápido de lo permitido.
	_entrada = dir.limit_length(1.0)
	_saltar = salto


@rpc("any_peer", "call_local", "reliable")
func pedir_ataque(visto := -1.0) -> void:
	if not multiplayer.is_server():
		return
	if multiplayer.get_remote_sender_id() != peer_id or vida <= 0:
		return
	# Validación: no se puede atacar más rápido de lo que dicen las reglas del mundo.
	var ahora := Time.get_ticks_msec()
	if ahora - _ultimo_ataque_ms < reglas.espera_ataque_ms():
		return
	_ultimo_ataque_ms = ahora
	mostrar_ataque.rpc()
	# Validación: solo se golpea a quien está realmente cerca (según el servidor; en mundos con predicción, donde
	# estaba cuando el atacante lo vio: core/retroceso.gd).
	# Los enemigos y las entidades con «vida» (especificacion/entidades.md).
	var mundo := _mundo()
	if not (mundo and bool(mundo.tipo.get("prediccion", false))):
		visto = -1.0
	for enemigo in get_tree().get_nodes_in_group("enemigos") + get_tree().get_nodes_in_group("golpeables"):
		if enemigo.esta_vivo() and Retroceso.posicion(enemigo, visto, ahora).distance_to(position) <= reglas.alcance_ataque():
			enemigo.recibir_danio(reglas.danio(variables_combate(), enemigo.variables_combate()), self)
	# Jugador contra jugador ("juego.modo": "jcj"): también se golpea a los demás jugadores.
	if mundo and bool(mundo.tipo.get("jcj", false)):
		for otro in get_tree().get_nodes_in_group("jugadores"):
			if otro != self and otro.vida > 0 and not _mismo_equipo(otro) \
					and Retroceso.posicion(otro, visto, ahora).distance_to(position) <= reglas.alcance_ataque():
				otro.recibir_danio(reglas.danio(variables_combate(), otro.variables_combate()), self)


## Cliente → servidor: usar una habilidad del mundo. El servidor comprueba
## todo: que exista, el nivel, la espera, el coste y el alcance.
@rpc("any_peer", "call_local", "reliable")
func usar_habilidad(id: String) -> void:
	if not multiplayer.is_server():
		return
	if multiplayer.get_remote_sender_id() != peer_id or vida <= 0:
		return
	var h: Dictionary = reglas.habilidades().get(id, {})
	if h.is_empty() or nivel < int(h["nivel_minimo"]):
		return
	var ahora := Time.get_ticks_msec()
	if ahora < int(_esperas.get(id, 0)):
		return
	for recurso in h["coste"]:
		var disponible := vida if recurso == "vida" else int(recursos.get(recurso, 0))
		if disponible < int(h["coste"][recurso]):
			mostrar_texto.rpc_id(peer_id, "Falta %s" % reglas.nombre(recurso), Color(0.6, 0.7, 1.0))
			return
	# Objetivos (antes de pagar: si no hay a quién, no se gasta nada).
	var objetivos := []
	if h["objetivo"] != "propio":
		var mas_cerca := float(h["alcance"])
		var candidatos := (get_tree().get_nodes_in_group("enemigos") + get_tree().get_nodes_in_group("golpeables")) \
			.filter(func(e: Node) -> bool: return e.esta_vivo())
		# Jugador contra jugador: las habilidades también alcanzan a los otros jugadores.
		var mundo := _mundo()
		if mundo and bool(mundo.tipo.get("jcj", false)):
			candidatos += get_tree().get_nodes_in_group("jugadores").filter(func(j: Node) -> bool: return j != self and j.vida > 0 and not _mismo_equipo(j))
		for enemigo in candidatos:
			var distancia: float = enemigo.position.distance_to(position)
			if distancia > float(h["alcance"]):
				continue
			if h["objetivo"] == "area":
				objetivos.append(enemigo)
			elif distancia <= mas_cerca:
				mas_cerca = distancia
				objetivos = [enemigo]
		if objetivos.is_empty():
			return
	var cura := {}
	if h["objetivo"] == "propio":
		# Solo si sirve: con todo lleno no se gasta.
		cura = reglas.restauracion(id, variables_combate())
		var util := false
		for recurso in cura:
			var actual := vida if recurso == "vida" else int(recursos.get(recurso, 0))
			var maximo := vida_max if recurso == "vida" else int(stats.get(recurso, 0))
			util = util or (actual < maximo and int(cura[recurso]) > 0)
		if not util:
			return
	# Pagar el coste.
	var nuevos := recursos.duplicate()
	for recurso in h["coste"]:
		if recurso == "vida":
			vida = maxi(1, vida - int(h["coste"][recurso]))
		else:
			nuevos[recurso] = int(nuevos[recurso]) - int(h["coste"][recurso])
	recursos = nuevos
	_esperas[id] = ahora + int(float(h["espera"]) * 1000.0)
	var color := Color.from_string(str(h["color"]), Color(0.5, 0.75, 1.0))
	mostrar_habilidad.rpc(str(h["nombre"]), color, float(h["alcance"]) if h["objetivo"] == "area" else 1.0)
	if h["objetivo"] == "propio":
		_restaurar(cura)
		print("[Cardinal] %s usó %s %s." % [nombre, h["nombre"], cura])
		return
	print("[Cardinal] %s usó %s sobre %d enemigo(s)." % [nombre, h["nombre"], objetivos.size()])
	for enemigo in objetivos:
		enemigo.recibir_danio(reglas.danio(variables_combate(), enemigo.variables_combate(), h["danio"]), self)


## Servidor (eventos): suma a los recursos y la vida sin pasar del máximo.
func restaurar(cantidades: Dictionary) -> void:
	_restaurar(cantidades)


## Servidor (eventos): lleva al jugador a otro sitio sin cambiar su vida.
func teletransportar(posicion: Vector3) -> void:
	position = posicion
	pos_red = posicion
	velocity = Vector3.ZERO
	_estado_fisica.clear()


## Servidor: suma a los recursos (y la vida) sin pasar del máximo.
func _restaurar(cantidades: Dictionary) -> void:
	var nuevos := recursos.duplicate()
	for recurso in cantidades:
		var c := int(cantidades[recurso])
		if recurso == "vida":
			vida = mini(vida + c, vida_max)
		elif nuevos.has(recurso):
			nuevos[recurso] = mini(int(nuevos[recurso]) + c, int(stats[recurso]))
		if c > 0:
			mostrar_texto.rpc("+%d %s" % [c, reglas.nombre(recurso)], Color(0.4, 1.0, 0.5))
	recursos = nuevos


## Servidor: los recursos con "regenera" se recuperan solos (unidades por segundo).
func _regenerar(delta: float) -> void:
	if vida <= 0:
		return
	var nuevos := recursos
	var cambio := false
	for id in reglas.estadisticas():
		var ritmo: float = reglas.regenera(id)
		if ritmo <= 0.0:
			continue
		var actual := vida if id == "vida" else int(recursos.get(id, 0))
		var maximo := vida_max if id == "vida" else int(stats.get(id, 0))
		if actual >= maximo:
			_regeneracion.erase(id)
			continue
		var acumulado: float = _regeneracion.get(id, 0.0) + ritmo * delta
		var entero := int(acumulado)
		_regeneracion[id] = acumulado - entero
		if entero <= 0:
			continue
		if id == "vida":
			vida = mini(vida + entero, vida_max)
		else:
			if not cambio:
				nuevos = recursos.duplicate()
				cambio = true
			nuevos[id] = mini(actual + entero, maximo)
	if cambio:
		recursos = nuevos


## Servidor: hacia dónde apuntan sus teclas (x, z), para manejar un vehículo.
func entrada() -> Vector2:
	return _entrada


func _simular(delta: float) -> void:
	# Sobre un vehículo: va encima (el Cardinal mueve el vehículo con sus teclas).
	if montado != null:
		if is_instance_valid(montado) and not montado.has_meta("quitada"):
			var altura := float((montado.comps.get("vehiculo", {}) as Dictionary).get("altura", 1.0))
			position = montado.position + Vector3(0.0, altura, 0.0)
			velocity = Vector3.ZERO
			pos_red = position
			return
		montado = null
	# Física de reglas del mundo: gravedad, doble salto, agua, hielo, viento... (core/tipo_juego.gd)
	_mover(delta)
	pos_red = position
	# Lava y zonas de curación: vida por segundo (se acumula hasta tener un punto entero).
	_zona_acumulada += (float(_sentido["cura"]) - float(_sentido["danio"])) * delta
	if absf(_zona_acumulada) >= 1.0:
		var puntos := int(_zona_acumulada)
		_zona_acumulada -= puntos
		if puntos < 0:
			recibir_danio(-puntos, null)
		elif vida > 0 and vida < vida_max:
			vida = mini(vida + puntos, vida_max)


## El movimiento con la entrada de ahora (lo mismo en el servidor y, con predicción, en el cliente).
func _mover(delta: float) -> void:
	var mundo := _mundo()
	var t: Dictionary = mundo.tipo if mundo else TipoJuego.leer({})
	var zs: Array = mundo.zonas if mundo else []
	_sentido = TipoJuego.sentir(zs, position, RADIO)
	velocity = TipoJuego.velocidad_jugador(t, _sentido, velocity, is_on_floor(), _entrada, _saltar,
		_estado_fisica, reglas.velocidad(), reglas.salto(), delta)
	move_and_slide()
	position = TipoJuego.limitar(t, position, t["plano_z"], RADIO)
	var mirar := Vector2(_entrada.x, 0.0) if t["vista"] == "2d" else _entrada
	if mirar.length() > 0.1:
		orientacion = atan2(-mirar.x, -mirar.y)


## Servidor: aplica daño ya calculado por las reglas de combate.
func recibir_danio(cantidad: int, _atacante: Node) -> void:
	if vida <= 0 or Time.get_ticks_msec() < _invulnerable_hasta_ms:
		return
	vida = maxi(vida - cantidad, 0)
	mostrar_golpe.rpc(cantidad)
	if vida == 0:
		murio.emit(self)


## Servidor: suma experiencia y sube de nivel si corresponde.
func ganar_experiencia(cantidad: int) -> void:
	experiencia += cantidad
	while experiencia >= reglas.exp_para_subir(nivel):
		experiencia -= reglas.exp_para_subir(nivel)
		nivel += 1
		_aplicar_reglas()
		vida = vida_max
		_llenar_recursos()
		print("[Cardinal] %s subió a nivel %d." % [nombre, nivel])
		mostrar_subida.rpc(nivel)
		subio_nivel.emit(self)


## Servidor: vuelve a la vida con la vida llena en otra posición,
## con unos segundos de invulnerabilidad para no morir en bucle.
func revivir(posicion: Vector3) -> void:
	_invulnerable_hasta_ms = Time.get_ticks_msec() + INVULNERABLE_AL_REVIVIR_MS
	vida = vida_max
	_llenar_recursos()
	position = posicion
	pos_red = posicion
	velocity = Vector3.ZERO


# --- Objetos (servidor) ------------------------------------------------------

## Servidor: quita objetos (por ejemplo, al entregar una misión de recolectar).
## Si se queda sin un objeto que tenía equipado, se lo quita del equipo.
func quitar_objeto(id: String, cantidad: int = 1) -> bool:
	var actual := int(inventario.get(id, 0))
	if actual < cantidad:
		return false
	var nuevo := inventario.duplicate()
	nuevo[id] = actual - cantidad
	if nuevo[id] <= 0:
		nuevo.erase(id)
	inventario = nuevo
	if not nuevo.has(id) and equipo.values().has(id):
		var nuevo_equipo := equipo.duplicate()
		for ranura in nuevo_equipo.keys():
			if nuevo_equipo[ranura] == id:
				nuevo_equipo.erase(ranura)
		equipo = nuevo_equipo
		_aplicar_reglas()
	return true


## Cliente → servidor: "quiero hablar con este NPC". Cardinal comprueba la distancia.
@rpc("any_peer", "call_local", "reliable")
func hablar(npc_id: String) -> void:
	if not multiplayer.is_server():
		return
	if multiplayer.get_remote_sender_id() != peer_id or vida <= 0:
		return
	quiere_hablar.emit(self, npc_id)


## Cliente → servidor: romper (m = 0) o poner (m = material) un cubo (especificacion/voxeles.md).
## El Cardinal lo revisa todo.
@rpc("any_peer", "call_local", "reliable")
func pedir_voxel(pos: Vector3, m: int) -> void:
	if not multiplayer.is_server():
		return
	if multiplayer.get_remote_sender_id() != peer_id or vida <= 0:
		return
	quiere_voxel.emit(self, Vector3i(roundi(pos.x), roundi(pos.y), roundi(pos.z)), m)


## Cliente → servidor: usar una entidad (su código «usar»). El Cardinal comprueba que esté cerca.
@rpc("any_peer", "call_local", "reliable")
func usar_entidad(id_red: int) -> void:
	if not multiplayer.is_server():
		return
	if multiplayer.get_remote_sender_id() != peer_id or vida <= 0:
		return
	quiere_usar_entidad.emit(self, id_red)


## Cliente → servidor: una tecla de acción (1 a 4) para el código «tecla» de las entidades cercanas.
@rpc("any_peer", "call_local", "reliable")
func pulsar_tecla(tecla: int) -> void:
	if not multiplayer.is_server():
		return
	if multiplayer.get_remote_sender_id() != peer_id or vida <= 0 or tecla < 1 or tecla > 4:
		return
	var ahora := Time.get_ticks_msec()
	if ahora - _ultima_tecla_ms < ESPERA_TECLA_MS:
		return
	_ultima_tecla_ms = ahora
	pulso_tecla.emit(self, tecla)


## Servidor: añade un objeto al inventario. Devuelve false si ya está lleno.
func dar_objeto(id: String, cantidad: int = 1) -> bool:
	var actual := int(inventario.get(id, 0))
	if actual >= Objetos.MAX_POR_OBJETO:
		return false
	var nuevo := inventario.duplicate()
	nuevo[id] = mini(actual + cantidad, Objetos.MAX_POR_OBJETO)
	inventario = nuevo
	mostrar_texto.rpc("+" + Objetos.nombre(_catalogo, id), Color(0.6, 1.0, 0.6))
	return true


## Cliente → servidor: usar un consumible, o equipar/quitar un arma o armadura.
@rpc("any_peer", "call_local", "reliable")
func usar_objeto(id: String) -> void:
	if not multiplayer.is_server():
		return
	# Validación: es su personaje, está vivo, tiene el objeto y existe en este mundo.
	if multiplayer.get_remote_sender_id() != peer_id or vida <= 0:
		return
	if int(inventario.get(id, 0)) <= 0:
		return
	var objeto: Dictionary = _catalogo.get(id, {})
	if objeto.is_empty():
		mostrar_texto.rpc("Ese objeto no funciona en este mundo", Color(1.0, 0.7, 0.3))
		return
	var tipo := str(objeto.get("tipo"))
	if tipo == "consumible":
		# Restaura lo que diga el objeto en ESTE mundo (vida, maná...), si hace falta.
		var efecto: Dictionary = reglas.restaura(objeto)
		var util := false
		for recurso in efecto:
			var actual := vida if recurso == "vida" else int(recursos.get(recurso, -1))
			var maximo := vida_max if recurso == "vida" else int(stats.get(recurso, 0))
			if actual >= 0 and actual < maximo and int(efecto[recurso]) > 0:
				util = true
		if not util:
			if efecto.is_empty():
				mostrar_texto.rpc_id(peer_id, "No hace nada en este mundo", Color(1.0, 0.7, 0.3))
			return
		var nuevo := inventario.duplicate()
		nuevo[id] = int(nuevo[id]) - 1
		if nuevo[id] <= 0:
			nuevo.erase(id)
		inventario = nuevo
		_restaurar(efecto)
		if efecto.size() == 1 and efecto.has("vida"):
			print("[Cardinal] %s usó %s (+%d vida)." % [nombre, objeto.get("nombre", id), int(efecto["vida"])])
		else:
			print("[Cardinal] %s usó %s %s." % [nombre, objeto.get("nombre", id), efecto])
	elif tipo in reglas.ranuras():
		var ranura := tipo
		var nuevo_equipo := equipo.duplicate()
		if nuevo_equipo.get(ranura, "") == id:
			nuevo_equipo.erase(ranura)
			print("[Cardinal] %s se quitó %s." % [nombre, objeto.get("nombre", id)])
		else:
			nuevo_equipo[ranura] = id
			print("[Cardinal] %s equipó %s." % [nombre, objeto.get("nombre", id)])
		equipo = nuevo_equipo
		_aplicar_reglas()


# --- Efectos (los envía el servidor a todos) ---------------------------------

@rpc("authority", "call_local", "reliable")
func mostrar_texto(texto: String, color: Color) -> void:
	Efectos.numero(self, texto, color)
	if texto.begins_with("+"):
		Sonidos.tocar("recoger", self)


@rpc("authority", "call_local", "reliable")
func mostrar_golpe(cantidad: int) -> void:
	Efectos.numero(self, "-%d" % cantidad, Color(1.0, 0.35, 0.35))
	Efectos.parpadeo(_malla, _color)
	Efectos.aplastar(_visual)
	Efectos.chispas(self, Color(1.0, 0.4, 0.35))
	Sonidos.tocar("dano", self)
	if _animador:
		_animador.golpe()


@rpc("authority", "call_local", "unreliable")
func mostrar_habilidad(texto: String, color: Color, radio: float) -> void:
	Efectos.numero(self, texto, color)
	Efectos.onda(self, radio, color)
	Sonidos.tocar("ataque", self, 1.25)
	if _animador:
		_animador.atacar()


@rpc("authority", "call_local", "unreliable")
func mostrar_ataque() -> void:
	Efectos.onda(self, reglas.alcance_ataque(), _color)
	Efectos.embestida(_visual)
	Sonidos.tocar("ataque", self)
	if _animador:
		_animador.atacar()


@rpc("authority", "call_local", "reliable")
func mostrar_subida(nuevo_nivel: int) -> void:
	Efectos.numero(self, "¡Nivel %d!" % nuevo_nivel, Color(1.0, 0.85, 0.2))
	Efectos.onda(self, 3.5, Color(1.0, 0.85, 0.2))
	Efectos.columna(self, Color(1.0, 0.85, 0.3))
	Sonidos.tocar("nivel", self)
	if _animador and _animador.has_method("subir_nivel"):
		_animador.subir_nivel()


# --- Construcción ------------------------------------------------------------

func _construir_cuerpo() -> void:
	_visual = Node3D.new()
	_visual.name = "Visual"
	add_child(_visual)

	# Cuerpo de piezas con animación (core/muneco.gd); un avatar VRM lo reemplaza.
	_muneco = Muneco.crear(_color, "jugador")
	_visual.add_child(_muneco)
	_malla = _muneco.torso
	_animador = _muneco

	var colision := CollisionShape3D.new()
	var forma := CapsuleShape3D.new()
	forma.radius = 0.4
	forma.height = 1.8
	colision.shape = forma
	colision.position.y = 0.9
	add_child(colision)

	_etiqueta = Label3D.new()
	_etiqueta.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_etiqueta.position.y = 2.4
	_etiqueta.modulate = _color
	_etiqueta.outline_size = 6
	_etiqueta.visibility_range_end = 45.0   # de más lejos no se lee: no se dibuja
	_etiqueta.visibility_range_end_margin = 5.0
	_etiqueta.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	add_child(_etiqueta)


## Pone (o quita, con null) el avatar VRM. Solo cambia cómo se ve: la
## colisión sigue siendo la misma cápsula, así nadie gana ventaja con un
## avatar más pequeño o más grande.
func poner_avatar(avatar: Node3D, huella: String) -> void:
	if _avatar:
		_avatar.queue_free()
	_avatar = avatar
	_animador = avatar.get_node_or_null("Animador") if avatar else _muneco
	avatar_huella = huella
	_muneco.visible = avatar == null
	if avatar:
		_visual.add_child(avatar)
		print("[Avatares] %s ahora usa su avatar '%s'." % [nombre, avatar.get_meta("titulo", "")])


## El jugador local enchufa en las capas de entrada y sentidos (S30) su teclado y, si hay, su visor.
func _enchufar_entrada_y_sentidos() -> void:
	var entrada: Node = Entrada.actual
	if entrada:
		var teclado := Fuentes.Teclado.new()
		entrada.enchufar("teclado", teclado)
		if _vr:
			var visor := Fuentes.Visor.new()
			visor.vr = _vr
			entrada.enchufar("visor", visor)
	var sentidos: Node = Sentidos.actual
	if sentidos and _vr:
		var vibra := Sentidos.VibracionVisor.new()
		vibra.vr = _vr
		sentidos.enchufar("visor", vibra)


## Estímulos para la capa de sentidos: golpes, vida, nivel y posición del jugador local.
var _vida_sentida := -1
var _nivel_sentido := -1
var _posicion_sentida_ms := 0


func _sentir() -> void:
	if Sentidos.actual == null:
		return
	if _vida_sentida >= 0 and vida < _vida_sentida:
		Sentidos.sentir("golpe", {"cantidad": _vida_sentida - vida, "vida": vida, "vida_max": vida_max})
	if vida != _vida_sentida:
		Sentidos.sentir("vida", {"vida": vida, "vida_max": vida_max})
		_vida_sentida = vida
	if nivel != _nivel_sentido:
		Sentidos.sentir("nivel", {"nivel": nivel})
	_nivel_sentido = nivel
	var ahora := Time.get_ticks_msec()
	if ahora - _posicion_sentida_ms >= 200:
		_posicion_sentida_ms = ahora
		Sentidos.sentir("posicion", {"pos": [snappedf(position.x, 0.01), snappedf(position.y, 0.01), snappedf(position.z, 0.01)],
			"giro": snappedf(rad_to_deg(orientacion), 0.1)})


## Realidad virtual: cámara en primera persona en la cabeza del visor y
## controles con los mandos (ver cliente/vr.gd). El propio cuerpo no se dibuja
## (lo verías por dentro); los demás sí lo ven.
func _crear_vr() -> void:
	_vr = VR.new()
	add_child(_vr)
	_visual.visible = false
	_vr.atacar.connect(func() -> void: pedir_ataque.rpc_id(1, Retroceso.ultimo_tic))
	_vr.hablar.connect(_hablar_o_cerrar)
	_vr.beber.connect(_beber_pocion)
	_vr.usar.connect(func(id: String) -> void: usar_objeto.rpc_id(1, id))
	_vr.decir.connect(func(frase: String) -> void: enviar_chat.rpc_id(1, frase))


## En el visor, el diálogo del NPC (o la pista para hablar) flota delante.
func _texto_dialogo_vr() -> String:
	if _panel_dialogo == null:
		return ""
	if _panel_dialogo.visible:
		var partes := PackedStringArray([_titulo_dialogo.text])
		if _cuerpo_dialogo.visible:
			partes.append(_cuerpo_dialogo.text)
		if _mision_dialogo.text != "":
			partes.append(_mision_dialogo.text)
		partes.append("(B: cerrar)")
		return "\n".join(partes)
	var cercano := _npc_cercano()
	return "" if cercano.is_empty() else "[B] Hablar con %s" % cercano.get("nombre", "")


## Cámara en tercera persona que orbita al jugador. El SpringArm3D la acerca
## automáticamente si hay una pared entre ella y el personaje.
func _crear_camara() -> void:
	_pivote_camara = Node3D.new()
	_pivote_camara.position.y = 1.5
	add_child(_pivote_camara)
	_brazo = SpringArm3D.new()
	_brazo.spring_length = 7.0
	_brazo.margin = 0.2
	_brazo.add_excluded_object(get_rid())
	_pivote_camara.add_child(_brazo)
	var camara := Camera3D.new()
	_brazo.add_child(camara)
	camara.make_current()
	_camara = camara


## La cámara según el tipo de juego del mundo ("juego.camara"). Se elige una vez, cuando
## el mundo ya está construido.
func _ajustar_camara() -> void:
	if _modo_camara != "":
		return
	var mundo := _mundo()
	if mundo == null or mundo.tipo.is_empty():
		return
	_modo_camara = str(mundo.tipo["camara"])
	match _modo_camara:
		"primera_persona":
			_pivote_camara.position.y = 1.62
			_brazo.spring_length = 0.0
			_visual.visible = false          # tu propio cuerpo no se dibuja (lo verías por dentro)
			_pitch_camara = 0.0
			_camara.near = 0.05
		"isometrica":
			_yaw_camara = 45.0
			_pitch_camara = -35.0
			_brazo.spring_length = 40.0
			_brazo.collision_mask = 0
			_camara.projection = Camera3D.PROJECTION_ORTHOGONAL
			_camara.size = 18.0
			_camara.far = 300.0
			mundo.alejar_niebla(40.0)
		"cenital":
			_yaw_camara = 0.0
			_pitch_camara = -80.0
			_brazo.spring_length = 16.0
			_brazo.collision_mask = 0
			mundo.alejar_niebla(16.0)
		"lateral":
			_yaw_camara = 0.0
			_pitch_camara = -8.0
			_brazo.spring_length = 11.0
			_brazo.collision_mask = 0
			_pivote_camara.position.y = 2.0
			if mundo.tipo.get("dibujo") == "plano":
				# Dibujo plano: de frente y sin perspectiva, como un juego 2D.
				_pitch_camara = 0.0
				_brazo.spring_length = 45.0
				_camara.projection = Camera3D.PROJECTION_ORTHOGONAL
				_camara.size = 16.0
				_camara.far = 400.0
				mundo.alejar_niebla(200.0)


## Con cámara fija (isométrica, cenital, lateral) el ratón no la gira.
func _camara_fija() -> bool:
	return _modo_camara in ["isometrica", "cenital", "lateral"]


# --- Inventario (interfaz del jugador local) ---------------------------------

var _panel_inventario: PanelContainer
var _lista_inventario: VBoxContainer
var _firma_inventario := ""  # para reconstruir la lista solo cuando cambia


func _nombre_objeto(id: String) -> String:
	return "—" if id == "" else Objetos.nombre(_catalogo, id)


func _contar_consumibles() -> int:
	var total := 0
	for id in inventario:
		if _catalogo.get(id, {}).get("tipo") == "consumible":
			total += int(inventario[id])
	return total


func _crear_panel_inventario() -> void:
	var capa := CanvasLayer.new()
	add_child(capa)
	_panel_inventario = PanelContainer.new()
	_panel_inventario.visible = OS.get_cmdline_user_args().has("--abrir-inventario")  # para capturas
	# Pegado a la esquina superior derecha y creciendo hacia la izquierda.
	_panel_inventario.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_panel_inventario.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_panel_inventario.offset_right = -16
	_panel_inventario.offset_top = 16
	_panel_inventario.custom_minimum_size = Vector2(360, 0)
	capa.add_child(_panel_inventario)
	var caja := VBoxContainer.new()
	_panel_inventario.add_child(caja)
	var titulo := Label.new()
	titulo.text = "Inventario  [%s] cerrar" % Controles.nombre_tecla("inventario")
	titulo.add_theme_color_override("font_color", Color("#9fd4ff"))
	caja.add_child(titulo)
	_lista_inventario = VBoxContainer.new()
	caja.add_child(_lista_inventario)


func _actualizar_panel_inventario() -> void:
	var firma := JSON.stringify([inventario, equipo])
	if firma == _firma_inventario:
		return
	_firma_inventario = firma
	for hijo in _lista_inventario.get_children():
		hijo.queue_free()
	if inventario.is_empty():
		var vacio := Label.new()
		vacio.text = "Vacío. Derrota enemigos o busca objetos en el suelo."
		_lista_inventario.add_child(vacio)
		return
	for f in _filas_inventario():
		var id: String = f["id"]
		var fila := HBoxContainer.new()
		var etiqueta := Label.new()
		etiqueta.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		etiqueta.text = f["texto"]
		fila.add_child(etiqueta)
		if f["accion"] != "":
			var boton := Button.new()
			boton.focus_mode = Control.FOCUS_NONE
			boton.text = f["accion"]
			boton.pressed.connect(func() -> void: usar_objeto.rpc_id(1, id))
			fila.add_child(boton)
		_lista_inventario.add_child(fila)


## El inventario como filas {id, texto, accion} (accion: Usar, Equipar, Quitar o ""
## si no funciona en este mundo). Lo usan el panel y el menú de la muñeca en VR.
func _filas_inventario() -> Array:
	var filas: Array = []
	var ids := inventario.keys()
	ids.sort()
	for id in ids:
		var objeto: Dictionary = _catalogo.get(id, {})
		var accion := ""
		if not objeto.is_empty():
			if objeto.get("tipo") == "consumible":
				accion = "Usar"
			else:
				accion = "Quitar" if equipo.values().has(id) else "Equipar"
		filas.append({"id": str(id), "texto": "%s x%d  (%s)" % [Objetos.nombre(_catalogo, id), int(inventario[id]), _detalle_objeto(objeto)],
			"accion": accion})
	return filas


## "+40 Vida", "+3 Fuerza, +1 Defensa · anillo" o "no funciona aquí".
func _detalle_objeto(objeto: Dictionary) -> String:
	var tipo := str(objeto.get("tipo", ""))
	var partes := PackedStringArray()
	if tipo == "consumible":
		var efecto: Dictionary = reglas.restaura(objeto)
		for id in efecto:
			partes.append("+%d %s" % [int(efecto[id]), reglas.nombre(id)])
	elif tipo in reglas.ranuras():
		var b: Dictionary = reglas.bonos(objeto)
		for id in b:
			partes.append("%+d %s" % [int(b[id]), reglas.nombre(id)])
		if reglas.ranuras().size() > 2 or not tipo in ["arma", "armadura"]:
			partes.append(tipo)
	return ", ".join(partes) if not partes.is_empty() else "no funciona aquí"


func _crear_hud() -> void:
	var capa := CanvasLayer.new()
	add_child(capa)
	var caja := VBoxContainer.new()
	caja.position = Vector2(16, 16)
	caja.add_theme_constant_override("separation", 4)
	capa.add_child(caja)
	_barra_vida = _crear_barra(Color(0.85, 0.2, 0.2))
	caja.add_child(_barra_vida)
	_barra_exp = _crear_barra(Color(0.25, 0.55, 0.95))
	caja.add_child(_barra_exp)
	_hud = Label.new()
	_hud.add_theme_font_size_override("font_size", 16)
	_hud.add_theme_color_override("font_outline_color", Color.BLACK)
	_hud.add_theme_constant_override("outline_size", 6)
	caja.add_child(_hud)


## Barra de color con su texto encima (vida, experiencia).
func _crear_barra(color: Color) -> ProgressBar:
	var barra := ProgressBar.new()
	barra.custom_minimum_size = Vector2(320, 24)
	barra.show_percentage = false
	var relleno := StyleBoxFlat.new()
	relleno.bg_color = color
	relleno.set_corner_radius_all(6)
	barra.add_theme_stylebox_override("fill", relleno)
	var fondo := StyleBoxFlat.new()
	fondo.bg_color = Color(0, 0, 0, 0.55)
	fondo.set_corner_radius_all(6)
	barra.add_theme_stylebox_override("background", fondo)
	var texto := Label.new()
	texto.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	texto.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	texto.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	texto.add_theme_font_size_override("font_size", 14)
	texto.add_theme_color_override("font_outline_color", Color.BLACK)
	texto.add_theme_constant_override("outline_size", 4)
	barra.add_child(texto)
	return barra


# --- Chat y grupos -----------------------------------------------------------

## Cliente → servidor: una línea de chat. Cardinal la valida y la reparte.
@rpc("any_peer", "call_local", "reliable")
func enviar_chat(texto: String) -> void:
	if not multiplayer.is_server():
		return
	if multiplayer.get_remote_sender_id() != peer_id:
		return
	quiere_chatear.emit(self, texto.left(500))


## Servidor → dueño: un mensaje del chat.
@rpc("authority", "call_local", "reliable")
func recibir_chat(canal: String, autor: String, texto: String) -> void:
	print("[Chat] %s %s: %s" % [canal, autor, texto])
	if _chat:
		_chat.agregar(canal, autor, texto)
	if _vr:
		_vr.agregar_chat(canal, autor, texto)
	# Quien habla mueve la boca (si su avatar VRM tiene expresiones).
	if canal in ["general", "grupo", "privado_de"]:
		for j in get_tree().get_nodes_in_group("jugadores"):
			if str(j.nombre) == autor and j.get("_animador") and j._animador.has_method("hablar"):
				j._animador.hablar(texto.length() / 12.0, texto)
				# Los avatares cercanos giran la cabeza hacia quien habló.
				for otro in get_tree().get_nodes_in_group("jugadores"):
					if otro != j and otro.get("_animador") and otro._animador.has_method("mirar") \
							and otro.global_position.distance_to(j.global_position) < 10.0:
						otro._animador.mirar(j.global_position + Vector3(0.0, 1.5, 0.0))
	if _modo_bot == "grupo":
		_bot_leer_chat(canal, texto)


## Servidor → dueño: quiénes forman su grupo (vacío = sin grupo).
@rpc("authority", "call_local", "reliable")
func recibir_grupo(nombres: PackedStringArray, lider: String) -> void:
	_grupo = nombres
	print("[Grupo] %s (líder: %s)" % [", ".join(nombres) if not nombres.is_empty() else "sin grupo", lider])
	if _chat:
		_chat.poner_grupo(nombres, lider)


# Bot de pruebas "grupo": saluda, invita al otro jugador, acepta invitaciones
# y, ya en grupo, habla por el canal del grupo y por privado.
var _bot_tiempo := 0.0
var _bot_pasos := {}
var _bot_invitado := false


func _bot_social(delta: float) -> void:
	_bot_tiempo += delta
	var otro := ""
	for j in get_tree().get_nodes_in_group("jugadores"):
		if j != self:
			otro = str(j.nombre)
	# Saluda cuando el otro ya está en el mundo (si entra más tarde, no se perdería el saludo).
	if _bot_tiempo > 1.5 and otro != "" and not _bot_pasos.has("hola"):
		_bot_pasos["hola"] = true
		enviar_chat.rpc_id(1, "Hola a todos, soy %s" % nombre)
	if _bot_tiempo > 2.5 and not _bot_pasos.has("nadie"):
		_bot_pasos["nadie"] = true
		enviar_chat.rpc_id(1, "/p Fantasma hola?")
	# El de nombre "menor" prueba también el límite anti-spam (una ráfaga larga), cuando el
	# grupo ya charló (si no, la ráfaga gastaría las fichas de esos mensajes).
	if _bot_pasos.has("grupo") and _bot_tiempo > float(_bot_pasos["grupo"]) + 4.0 and otro != "" and nombre < otro \
			and not _bot_pasos.has("spam"):
		_bot_pasos["spam"] = true
		for i in 8:
			enviar_chat.rpc_id(1, "spam %d" % i)
	# Solo invita el de nombre "menor", así uno invita y el otro acepta.
	if _bot_tiempo > 3.5 and otro != "" and nombre < otro and _grupo.is_empty() and not _bot_invitado:
		_bot_invitado = true
		enviar_chat.rpc_id(1, "/invitar " + otro)
	if not _grupo.is_empty() and not _bot_pasos.has("grupo"):
		_bot_pasos["grupo"] = _bot_tiempo
		get_tree().create_timer(1.0).timeout.connect(func() -> void:
			enviar_chat.rpc_id(1, "/g Listos para cazar"))
		get_tree().create_timer(2.0).timeout.connect(func() -> void:
			if otro != "":
				enviar_chat.rpc_id(1, "/p %s Te cubro la espalda" % otro))


func _bot_leer_chat(canal: String, texto: String) -> void:
	if canal == "sistema" and texto.contains("te invita a su grupo"):
		enviar_chat.rpc_id(1, "/aceptar")


# --- NPCs, diálogo y misiones (jugador local) --------------------------------

var _panel_dialogo: PanelContainer
var _titulo_dialogo: Label
var _cuerpo_dialogo: Label
var _mision_dialogo: Label
var _pista: Label
var _pos_dialogo := Vector3.ZERO
var _espera_marcadores := 0.0
var _espera_hablar_bot := 0.0


## Servidor → dueño: muestra lo que dice el NPC y el estado de la misión.
@rpc("authority", "call_local", "reliable")
func mostrar_dialogo(titulo: String, lineas: PackedStringArray, texto_mision: String) -> void:
	print("[Diálogo] %s: %s | %s" % [titulo, " / ".join(lineas), texto_mision.replace("\n", " — ")])
	if _panel_dialogo == null:
		return
	if texto_mision.begins_with("¡Misión completada"):
		Sonidos.tocar("mision")
	_titulo_dialogo.text = titulo
	_cuerpo_dialogo.text = "\n".join(lineas)
	_cuerpo_dialogo.visible = not lineas.is_empty()
	_mision_dialogo.text = texto_mision
	_panel_dialogo.visible = true
	_pos_dialogo = position


func _mundo() -> Node:
	return get_node_or_null("../../Mundo")


## El NPC más cercano dentro de la distancia para hablar, o {}.
func _npc_cercano() -> Dictionary:
	var mundo := _mundo()
	if mundo == null:
		return {}
	var mejor := {}
	var mejor_distancia := DISTANCIA_HABLAR
	for n in mundo.npcs():
		var distancia := position.distance_to(mundo.vector(n["pos"]))
		if distancia <= mejor_distancia:
			mejor = n
			mejor_distancia = distancia
	return mejor


## Progreso que el cliente puede mostrar (el servidor decide de verdad al entregar).
func _progreso_local(def: Dictionary, estado: Dictionary) -> int:
	var cantidad := int(def.get("cantidad", 1))
	if def.get("tipo") == "recolectar":
		return mini(int(inventario.get(str(def.get("objetivo")), 0)), cantidad)
	return mini(int(estado.get("progreso", 0)), cantidad)


## Líneas del HUD con las misiones activas de este mundo.
func _texto_seguimiento_misiones() -> String:
	var lineas := ""
	for mid in _misiones_def:
		var estado: Dictionary = misiones.get(id_mundo + "/" + mid, {})
		if estado.get("estado") != "activa":
			continue
		var def: Dictionary = _misiones_def[mid]
		var cantidad := int(def.get("cantidad", 1))
		var hecho := _progreso_local(def, estado)
		lineas += "\n◆ %s: %d/%d%s" % [def.get("nombre", mid), hecho, cantidad,
			"  (¡vuelve a entregarla!)" if hecho >= cantidad else ""]
	return lineas


## Símbolo sobre un NPC: "!" misión nueva, "?" lista para entregar, "…" en curso.
func _simbolo_npc(n: Dictionary) -> String:
	for mid in n.get("misiones", []):
		var def: Dictionary = _misiones_def.get(str(mid), {})
		var estado: Dictionary = misiones.get(id_mundo + "/" + str(mid), {})
		if estado.is_empty():
			return "!"
		if estado.get("estado") == "activa":
			return "?" if _progreso_local(def, estado) >= int(def.get("cantidad", 1)) else "…"
	return ""


func _actualizar_interaccion(delta: float) -> void:
	var cercano := _npc_cercano()
	_pista.text = "" if cercano.is_empty() or _panel_dialogo.visible else "[%s] Hablar con %s" % [Controles.nombre_tecla("hablar"), cercano.get("nombre", "")]
	if _panel_dialogo.visible and position.distance_to(_pos_dialogo) > 6.0:
		_panel_dialogo.visible = false
	_espera_marcadores -= delta
	if _espera_marcadores > 0.0:
		return
	_espera_marcadores = 0.4
	var mundo := _mundo()
	if mundo == null:
		return
	for n in mundo.npcs():
		var marcador: Label3D = mundo.marcadores_npc.get(str(n["id"]))
		if marcador:
			marcador.text = _simbolo_npc(n)


## Bot de pruebas: camina hacia el primer NPC y le habla cada poco tiempo
## (con_ia: en vez de pulsar E, le escribe con /decir; ver _bot_conversar).
func _bot_ir_al_npc(delta: float, con_ia := false) -> Vector2:
	var mundo := _mundo()
	if mundo == null or mundo.npcs().is_empty():
		return Vector2.ZERO
	var n: Dictionary = mundo.npcs()[0]
	var p: Vector3 = mundo.vector(n["pos"])
	var hacia := Vector2(p.x - position.x, p.z - position.z)
	_espera_hablar_bot -= delta
	if con_ia:
		if hacia.length() <= DISTANCIA_HABLAR - 0.5:
			_bot_conversar(delta)
	elif hacia.length() <= DISTANCIA_HABLAR - 0.5 and _espera_hablar_bot <= 0.0:
		_espera_hablar_bot = 1.5
		hablar.rpc_id(1, str(n["id"]))
	return hacia.normalized() if hacia.length() > 2.0 else Vector2.ZERO


# Bot de pruebas "ia": ya junto al NPC, le habla, insiste enseguida (el límite
# debe frenarlo) y luego pide algo "lento" (el Ollama falso de las pruebas no
# contesta, así se prueba el respaldo por tiempo).
var _bot_charla := -1.0


func _bot_conversar(delta: float) -> void:
	if _bot_charla < 0.0:
		_bot_charla = 0.0
		enviar_chat.rpc_id(1, "/decir Hola, ¿quién eres?")
		enviar_chat.rpc_id(1, "/decir ¿Sigues ahí?")
		return
	var antes := _bot_charla
	_bot_charla += delta
	if antes < 5.0 and _bot_charla >= 5.0:
		enviar_chat.rpc_id(1, "/decir Cuéntame algo lento")


func _crear_panel_dialogo() -> void:
	var capa := CanvasLayer.new()
	add_child(capa)
	_panel_dialogo = PanelContainer.new()
	_panel_dialogo.visible = false
	_panel_dialogo.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_panel_dialogo.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_panel_dialogo.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_panel_dialogo.offset_bottom = -24
	_panel_dialogo.custom_minimum_size = Vector2(560, 0)
	capa.add_child(_panel_dialogo)
	var caja := VBoxContainer.new()
	caja.add_theme_constant_override("separation", 6)
	_panel_dialogo.add_child(caja)
	_titulo_dialogo = Label.new()
	_titulo_dialogo.add_theme_font_size_override("font_size", 20)
	_titulo_dialogo.add_theme_color_override("font_color", Color("#ffd98a"))
	caja.add_child(_titulo_dialogo)
	_cuerpo_dialogo = Label.new()
	_cuerpo_dialogo.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	caja.add_child(_cuerpo_dialogo)
	_mision_dialogo = Label.new()
	_mision_dialogo.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_mision_dialogo.add_theme_color_override("font_color", Color("#9fe08a"))
	caja.add_child(_mision_dialogo)
	var pie := Label.new()
	pie.text = "[Enter] responder · [%s] cerrar" % Controles.nombre_tecla("hablar")
	pie.add_theme_color_override("font_color", Color(1, 1, 1, 0.6))
	pie.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	caja.add_child(pie)

	_pista = Label.new()
	_pista.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_pista.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_pista.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_pista.offset_bottom = -40
	_pista.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_pista.add_theme_font_size_override("font_size", 20)
	_pista.add_theme_color_override("font_outline_color", Color.BLACK)
	_pista.add_theme_constant_override("outline_size", 8)
	capa.add_child(_pista)


## En una partida con equipos, los de un mismo equipo no se hacen daño (especificacion/partida.md).
func _mismo_equipo(otro: Node) -> bool:
	return equipo_partida != "" and equipo_partida == str(otro.get("equipo_partida"))
