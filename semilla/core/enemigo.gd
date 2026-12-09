extends CharacterBody3D
## Enemigo definido por datos (.seed → "tipos_enemigo").
## Su inteligencia corre SOLO en el servidor; los clientes ven el resultado.
## Comportamiento: persigue al jugador vivo más cercano dentro de su visión,
## lo ataca al estar cerca y vuelve a su "casa" si se aleja demasiado.
## Sus estadísticas y su daño siguen las reglas del mundo (core/reglas.gd):
## en "tipos_enemigo" cada tipo da un valor a las estadísticas del mundo
## ("vida", "fuerza"...), y opcionalmente "nivel", "alcance_ataque" y "espera_ataque".

const Reglas = preload("res://core/reglas.gd")
const Efectos = preload("res://core/efectos.gd")
const Sonidos = preload("res://core/sonidos.gd")
const TipoJuego = preload("res://core/tipo_juego.gd")
const Sincronia = preload("res://red/sincronia.gd")

signal murio(enemigo: Node, atacante: Node)
## Servidor: este enemigo derrotó a un jugador (para el equilibrio automático del Cardinal).
signal derroto_jugador(enemigo: Node)

## Las pone main.gd antes de configurar (las mismas en servidor y clientes).
var reglas: RefCounted
var alcance_ataque := 1.5
var espera_ataque_ms := 1200

var tipo := ""
var nombre_visible := ""
var vida: int = 30
var vida_max: int = 30
var nivel := 1
## Recurso "modelo" del mundo para verlo (core/recursos.gd); "" = la figura de siempre.
var modelo := ""
var stats := {}   # estadística del mundo -> valor (solo el servidor la usa)
var velocidad: float = 2.5
var vision: float = 8.0
var experiencia: int = 10
var reaparicion: float = 8.0
var tamano: float = 1.0
var color := Color(0.8, 0.3, 0.3)
var casa := Vector3.ZERO

# Replicado siempre: posición oficial y orientación (los clientes interpolan).
var pos_red := Vector3.ZERO
var orientacion := 0.0

var _gravedad: float = ProjectSettings.get_setting("physics/3d/default_gravity")
var _ultimo_ataque_ms := 0
var _visual: Node3D
var _malla: MeshInstance3D
var _cuerpo: Node3D          # la figura de siempre (limo)
var _fase := randf() * TAU
var _pos_anterior := Vector3.ZERO
var _etiqueta: Label3D


func configurar(nombre_tipo: String, d: Dictionary, posicion: Vector3) -> void:
	tipo = nombre_tipo
	nombre_visible = str(d.get("nombre", nombre_tipo))
	if reglas == null:
		reglas = Reglas.desde_mundo({})
	for id in reglas.estadisticas():
		var v: Variant = d.get(id, 30 if id == "vida" else 0)
		stats[id] = int(v) if (v is int or v is float) else 0
	vida_max = maxi(1, int(stats["vida"]))
	vida = vida_max
	nivel = maxi(1, int(d.get("nivel", 1)))
	modelo = str(d.get("modelo", ""))
	alcance_ataque = clampf(float(d.get("alcance_ataque", alcance_ataque)), 0.5, 20.0)
	espera_ataque_ms = int(clampf(float(d.get("espera_ataque", espera_ataque_ms / 1000.0)), 0.2, 30.0) * 1000.0)
	velocidad = float(d.get("velocidad", velocidad))
	vision = float(d.get("vision", vision))
	experiencia = int(d.get("experiencia", experiencia))
	reaparicion = float(d.get("reaparicion", reaparicion))
	tamano = clampf(float(d.get("tamano", tamano)), 0.3, 5.0)
	color = Color.from_string(str(d.get("color", "")), color)
	position = posicion
	pos_red = posicion
	casa = posicion


func _ready() -> void:
	add_to_group("enemigos")
	_construir_cuerpo()
	add_child(Sincronia.crear(["pos_red", "orientacion"], ["vida", "vida_max"]))
	# Si el mundo ya tiene su modelo listo, ponérselo (si no, se lo pondrá al llegar).
	var mundo := get_tree().get_first_node_in_group("mundo_actual")
	if mundo and modelo != "":
		mundo.vestir_enemigo.call_deferred(self)


func _process(delta: float) -> void:
	if not multiplayer.is_server():
		if position.distance_to(pos_red) > 4.0:
			position = pos_red
		else:
			position = position.lerp(pos_red, 1.0 - exp(-14.0 * delta))
	_visual.rotation.y = lerp_angle(_visual.rotation.y, orientacion, 1.0 - exp(-10.0 * delta))
	_animar_cuerpo(delta)
	_etiqueta.text = "%s\nHP %d/%d" % [nombre_visible, vida, vida_max]


## Solo visual: saltitos al avanzar y un vaivén suave quieto.
func _animar_cuerpo(delta: float) -> void:
	if delta <= 0.0:
		return
	var paso := position - _pos_anterior
	_pos_anterior = position
	var rapidez := clampf(Vector2(paso.x, paso.z).length() / delta / maxf(velocidad, 0.5), 0.0, 1.0)
	_fase = fmod(_fase + delta * (2.0 + 7.0 * rapidez), TAU)
	var salto := absf(sin(_fase)) * rapidez
	var meneo := sin(_fase) * (1.0 - rapidez) * 0.04
	_cuerpo.position.y = salto * tamano * 0.25
	_cuerpo.scale = Vector3(1.0 + meneo - salto * 0.08, 1.0 - meneo + salto * 0.12, 1.0 + meneo - salto * 0.08)


func esta_vivo() -> bool:
	return vida > 0


# --- Servidor: inteligencia --------------------------------------------------

func _physics_process(delta: float) -> void:
	if not multiplayer.is_server() or vida <= 0:
		return
	var objetivo := _buscar_objetivo()
	var destino := objetivo.position if objetivo else casa
	var hacia := destino - position
	hacia.y = 0.0
	var mundo := get_tree().get_first_node_in_group("mundo_actual")
	var t: Dictionary = mundo.tipo if mundo else TipoJuego.leer({})
	if t["vista"] == "2d":
		hacia.z = 0.0

	velocity.x = 0.0
	velocity.z = 0.0
	if hacia.length() > 0.3:
		orientacion = atan2(-hacia.x, -hacia.z)  # mira hacia su destino
	if objetivo and hacia.length() <= alcance_ataque + tamano * 0.5:
		_intentar_atacar(objetivo)
	elif hacia.length() > 0.3:
		var dir := hacia.normalized()
		velocity.x = dir.x * velocidad
		velocity.z = dir.z * velocidad
	var sentido := TipoJuego.sentir(mundo.zonas if mundo else [], position, tamano * 0.4)
	velocity = TipoJuego.velocidad_enemigo(t, sentido, velocity, is_on_floor(), delta)
	move_and_slide()
	position = TipoJuego.limitar(t, position, t["plano_z"], tamano * 0.4)
	pos_red = position


func _buscar_objetivo() -> Node3D:
	# Correa: si se alejó mucho de casa, deja de perseguir y regresa.
	if position.distance_to(casa) > vision * 2.0:
		return null
	var mejor: Node3D = null
	var mejor_distancia := vision
	for jugador in get_tree().get_nodes_in_group("jugadores"):
		if jugador.vida <= 0:
			continue
		var distancia: float = jugador.position.distance_to(position)
		if distancia <= mejor_distancia:
			mejor = jugador
			mejor_distancia = distancia
	return mejor


func _intentar_atacar(objetivo: Node3D) -> void:
	var ahora := Time.get_ticks_msec()
	if ahora - _ultimo_ataque_ms < espera_ataque_ms:
		return
	_ultimo_ataque_ms = ahora
	mostrar_ataque.rpc()
	var vivo: bool = objetivo.vida > 0
	objetivo.recibir_danio(reglas.danio(variables_combate(), objetivo.variables_combate()), self)
	if vivo and objetivo.vida <= 0:
		derroto_jugador.emit(self)


## Variables para las fórmulas de combate (ver core/reglas.gd).
func variables_combate() -> Dictionary:
	var v := stats.duplicate()
	v["nivel"] = nivel
	v["vida_actual"] = vida
	for id in stats:
		if reglas.es_recurso(id) and id != "vida":
			v[id + "_actual"] = stats[id]
	return v


## Servidor: aplica daño ya calculado por las reglas de combate.
var primer_golpe_ms := -1   # cuándo empezó el combate (para el equilibrio automático)


func recibir_danio(cantidad: int, atacante: Node) -> void:
	if vida <= 0:
		return
	if primer_golpe_ms < 0:
		primer_golpe_ms = Time.get_ticks_msec()
	vida = maxi(vida - cantidad, 0)
	mostrar_golpe.rpc(cantidad)
	if vida == 0:
		murio.emit(self, atacante)


# --- Efectos -----------------------------------------------------------------

@rpc("authority", "call_local", "reliable")
func mostrar_golpe(cantidad: int) -> void:
	Efectos.numero(self, "-%d" % cantidad, Color(1.0, 1.0, 1.0))
	Efectos.parpadeo(_malla, color)
	Efectos.aplastar(_visual)
	Efectos.chispas(self, color, tamano * 0.5)
	Sonidos.tocar("golpe", self)


@rpc("authority", "call_local", "unreliable")
func mostrar_ataque() -> void:
	Efectos.embestida(_visual)
	Sonidos.tocar("ataque", self, 0.75)


# --- Construcción ------------------------------------------------------------

## Cambia la figura de siempre por un modelo del mundo (solo visual).
func poner_modelo(nodo: Node3D) -> void:
	if _visual.has_node("Modelo"):
		return
	_cuerpo.visible = false
	nodo.name = "Modelo"
	nodo.scale = Vector3.ONE * tamano
	_visual.add_child(nodo)


func _construir_cuerpo() -> void:
	_visual = Node3D.new()
	_visual.name = "Visual"
	add_child(_visual)
	# Cuerpo de limo: rebota al moverse y se mece quieto (ver _animar_cuerpo).
	_cuerpo = Node3D.new()
	_cuerpo.name = "Cuerpo"
	_visual.add_child(_cuerpo)

	_malla = MeshInstance3D.new()
	var esfera := SphereMesh.new()
	esfera.radius = tamano * 0.5
	esfera.height = tamano * 0.7
	_malla.mesh = esfera
	_malla.position.y = tamano * 0.35
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.28
	material.clearcoat_enabled = true
	material.clearcoat = 0.6
	material.rim_enabled = true
	material.rim = 0.35
	material.rim_tint = 0.6
	_malla.material_override = material
	_cuerpo.add_child(_malla)

	# Ojos con pupila: marcan el frente (-Z) y hacia dónde mira.
	var material_ojo := StandardMaterial3D.new()
	material_ojo.albedo_color = Color.WHITE
	material_ojo.roughness = 0.2
	material_ojo.emission_enabled = true
	material_ojo.emission = Color(1.0, 1.0, 0.9)
	material_ojo.emission_energy_multiplier = 0.25
	var material_pupila := StandardMaterial3D.new()
	material_pupila.albedo_color = Color(0.05, 0.04, 0.06)
	material_pupila.roughness = 0.1
	for lado in [-1.0, 1.0]:
		var ojo := MeshInstance3D.new()
		var esfera_ojo := SphereMesh.new()
		esfera_ojo.radius = tamano * 0.09
		esfera_ojo.height = tamano * 0.18
		ojo.mesh = esfera_ojo
		ojo.material_override = material_ojo
		ojo.position = Vector3(lado * tamano * 0.15, tamano * 0.45, -tamano * 0.4)
		_cuerpo.add_child(ojo)
		var pupila := MeshInstance3D.new()
		var esfera_pupila := SphereMesh.new()
		esfera_pupila.radius = tamano * 0.045
		esfera_pupila.height = tamano * 0.09
		pupila.mesh = esfera_pupila
		pupila.material_override = material_pupila
		pupila.position = ojo.position + Vector3(0.0, 0.0, -tamano * 0.065)
		_cuerpo.add_child(pupila)

	var colision := CollisionShape3D.new()
	var forma := SphereShape3D.new()
	forma.radius = tamano * 0.4
	colision.shape = forma
	colision.position.y = tamano * 0.4
	add_child(colision)

	_etiqueta = Label3D.new()
	_etiqueta.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_etiqueta.position.y = tamano + 0.5
	_etiqueta.modulate = color.lightened(0.4)
	_etiqueta.outline_size = 6
	_etiqueta.visibility_range_end = 45.0   # de más lejos no se lee: no se dibuja
	_etiqueta.visibility_range_end_margin = 5.0
	_etiqueta.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	add_child(_etiqueta)
