extends CharacterBody3D
## Enemigo definido por datos (.seed → "tipos_enemigo").
## Su inteligencia corre SOLO en el servidor; los clientes ven el resultado.
## Comportamiento: persigue al jugador vivo más cercano dentro de su visión,
## lo ataca al estar cerca y vuelve a su "casa" si se aleja demasiado.

const Combate = preload("res://cardinal/combate.gd")
const Efectos = preload("res://core/efectos.gd")
const Sincronia = preload("res://red/sincronia.gd")

signal murio(enemigo: Node, atacante: Node)

const ALCANCE_ATAQUE := 1.5
const ESPERA_ATAQUE_MS := 1200

var tipo := ""
var nombre_visible := ""
var vida: int = 30
var vida_max: int = 30
var ataque: int = 5
var defensa: int = 0
var velocidad: float = 2.5
var vision: float = 8.0
var experiencia: int = 10
var reaparicion: float = 8.0
var tamano: float = 1.0
var color := Color(0.8, 0.3, 0.3)
var casa := Vector3.ZERO

var _gravedad: float = ProjectSettings.get_setting("physics/3d/default_gravity")
var _ultimo_ataque_ms := 0
var _malla: MeshInstance3D
var _etiqueta: Label3D


func configurar(nombre_tipo: String, d: Dictionary, posicion: Vector3) -> void:
	tipo = nombre_tipo
	nombre_visible = str(d.get("nombre", nombre_tipo))
	vida_max = int(d.get("vida", vida_max))
	vida = vida_max
	ataque = int(d.get("ataque", ataque))
	defensa = int(d.get("defensa", defensa))
	velocidad = float(d.get("velocidad", velocidad))
	vision = float(d.get("vision", vision))
	experiencia = int(d.get("experiencia", experiencia))
	reaparicion = float(d.get("reaparicion", reaparicion))
	tamano = clampf(float(d.get("tamano", tamano)), 0.3, 5.0)
	color = Color.from_string(str(d.get("color", "")), color)
	position = posicion
	casa = posicion


func _ready() -> void:
	add_to_group("enemigos")
	_construir_cuerpo()
	add_child(Sincronia.crear(["position"], ["vida", "vida_max"]))


func _process(_delta: float) -> void:
	_etiqueta.text = "%s\nHP %d/%d" % [nombre_visible, vida, vida_max]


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

	velocity.x = 0.0
	velocity.z = 0.0
	if objetivo and hacia.length() <= ALCANCE_ATAQUE + tamano * 0.5:
		_intentar_atacar(objetivo)
	elif hacia.length() > 0.3:
		var dir := hacia.normalized()
		velocity.x = dir.x * velocidad
		velocity.z = dir.z * velocidad
	if not is_on_floor():
		velocity.y -= _gravedad * delta
	move_and_slide()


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
	if ahora - _ultimo_ataque_ms < ESPERA_ATAQUE_MS:
		return
	_ultimo_ataque_ms = ahora
	objetivo.recibir_danio(Combate.calcular_danio(ataque, objetivo.defensa), self)


## Servidor: aplica daño ya calculado por las reglas de combate.
func recibir_danio(cantidad: int, atacante: Node) -> void:
	if vida <= 0:
		return
	vida = maxi(vida - cantidad, 0)
	mostrar_golpe.rpc(cantidad)
	if vida == 0:
		murio.emit(self, atacante)


# --- Efectos -----------------------------------------------------------------

@rpc("authority", "call_local", "reliable")
func mostrar_golpe(cantidad: int) -> void:
	Efectos.numero(self, "-%d" % cantidad, Color(1.0, 1.0, 1.0))
	Efectos.parpadeo(_malla, color)


# --- Construcción ------------------------------------------------------------

func _construir_cuerpo() -> void:
	_malla = MeshInstance3D.new()
	var esfera := SphereMesh.new()
	esfera.radius = tamano * 0.5
	esfera.height = tamano * 0.7
	_malla.mesh = esfera
	_malla.position.y = tamano * 0.35
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	_malla.material_override = material
	add_child(_malla)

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
	add_child(_etiqueta)
