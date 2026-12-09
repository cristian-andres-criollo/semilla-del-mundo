extends Node3D
## Una entidad del creador (especificacion/entidades.md): cómo se ve, si choca, si se rompe
## o se recoge. La arman sus componentes; el servidor (cardinal/cardinal.gd) decide qué le
## pasa y los clientes solo la muestran.

const Entidades = preload("res://core/entidades.gd")
const Efectos = preload("res://core/efectos.gd")
const Sonidos = preload("res://core/sonidos.gd")
const Reglas = preload("res://core/reglas.gd")

signal rota(entidad: Node, atacante: Node)

var tipo := ""
var comps: Dictionary = {}
var nombre_visible := ""
var vida := 0          # se replica (red/sincronia.gd)
var vida_max := 0
var reglas: Reglas
var _visual: Node3D    # lo que gira o flota
var _malla: MeshInstance3D
var _color := Color(0.8, 0.8, 0.8)
var _tiempo := 0.0


## Datos: {tipo, comps, nombre, pos, giro, vida?, reglas?} (los mismos en el servidor y el cliente).
func configurar(datos: Dictionary) -> void:
	tipo = str(datos["tipo"])
	comps = datos.get("comps", {})
	nombre_visible = str(datos.get("nombre", tipo))
	position = datos["pos"]
	rotation_degrees.y = float(datos.get("giro", 0.0))
	vida_max = int(comps.get("vida", {}).get("max", 0))
	vida = int(datos.get("vida", vida_max))
	var r: Variant = datos.get("reglas")
	reglas = r if r is Reglas else Reglas.compartidas(r if r is Dictionary else {})
	_tiempo = randf() * 6.0


func _ready() -> void:
	add_to_group("entidades")
	if comps.has("vida"):
		add_to_group("golpeables")
	add_child(preload("res://red/sincronia.gd").crear([], ["vida"]))
	_visual = Node3D.new()
	_visual.name = "Visual"
	add_child(_visual)
	var modelo: Dictionary = comps.get("modelo", {})
	var tam := Entidades.tamano(comps)
	if not modelo.is_empty():
		_color = Color.from_string(str(modelo.get("color", "")), _color)
		if modelo.has("recurso"):
			_poner_caja_provisional(tam)   # hasta que llegue el modelo (core/mundo.gd lo viste)
		else:
			_malla = MeshInstance3D.new()
			match str(modelo.get("forma", "caja")):
				"esfera":
					var e := SphereMesh.new()
					e.radius = 0.5
					e.height = 1.0
					_malla.mesh = e
				"cilindro":
					var c := CylinderMesh.new()
					c.top_radius = 0.5
					c.bottom_radius = 0.5
					c.height = 1.0
					_malla.mesh = c
				_:
					_malla.mesh = BoxMesh.new()
			_malla.scale = tam
			_malla.position.y = tam.y / 2.0
			var material := StandardMaterial3D.new()
			material.albedo_color = _color
			if bool(modelo.get("brillo", false)):
				material.emission_enabled = true
				material.emission = _color
				material.emission_energy_multiplier = 0.8
			_malla.material_override = material
			_visual.add_child(_malla)
	if Entidades.solida(comps):
		var cuerpo := StaticBody3D.new()
		cuerpo.name = "Cuerpo"
		var forma := CollisionShape3D.new()
		var caja := BoxShape3D.new()
		caja.size = tam
		forma.shape = caja
		forma.position.y = tam.y / 2.0
		cuerpo.add_child(forma)
		add_child(cuerpo)
	var etiqueta: Dictionary = comps.get("etiqueta", {})
	if etiqueta.has("texto"):
		var l := Label3D.new()
		l.text = str(etiqueta["texto"])
		l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		l.position.y = tam.y + 0.5
		l.modulate = Color.from_string(str(etiqueta.get("color", "")), Color.WHITE)
		l.outline_size = 10
		l.font_size = 40
		l.pixel_size = 0.007
		l.visibility_range_end = 40.0
		add_child(l)
	var mundo := get_node_or_null("../../Mundo")
	if mundo and mundo.has_method("vestir_entidad"):
		mundo.vestir_entidad(self)
	set_process(comps.has("movimiento") and DisplayServer.get_name() != "headless")


func _poner_caja_provisional(tam: Vector3) -> void:
	_malla = MeshInstance3D.new()
	_malla.mesh = BoxMesh.new()
	_malla.scale = tam
	_malla.position.y = tam.y / 2.0
	_visual.add_child(_malla)


## El modelo del mundo ya cargado (core/mundo.gd): reemplaza a la caja provisional.
func poner_modelo(modelo: Node3D) -> void:
	if _malla:
		_malla.queue_free()
		_malla = null
	modelo.scale = Vector3.ONE * float(comps.get("modelo", {}).get("escala", 1.0))
	_visual.add_child(modelo)


func _process(delta: float) -> void:
	_tiempo += delta
	var m: Dictionary = comps["movimiento"]
	var velocidad := float(m.get("velocidad", 1.0))
	if m.get("tipo") == "girar":
		_visual.rotation.y += delta * velocidad
	else:
		_visual.position.y = sin(_tiempo * velocidad * 2.0) * 0.15


# --- Servidor ------------------------------------------------------------------

func esta_vivo() -> bool:
	return vida > 0


## Para las fórmulas de daño: las estadísticas del mundo en 0, salvo la vida.
func variables_combate() -> Dictionary:
	var v := {}
	for e in reglas.estadisticas():
		v[e] = 0
	v["vida"] = vida_max
	v["vida_actual"] = vida
	v["nivel"] = 1
	return v


func recibir_danio(cantidad: int, atacante: Node) -> void:
	if vida <= 0:
		return
	vida = maxi(vida - maxi(cantidad, 1), 0)
	mostrar_golpe.rpc(cantidad)
	if vida == 0:
		rota.emit(self, atacante)


@rpc("authority", "call_local", "reliable")
func mostrar_golpe(cantidad: int) -> void:
	Efectos.numero(self, "-%d" % cantidad, Color(1.0, 1.0, 1.0))
	if _malla:
		Efectos.parpadeo(_malla, _color)
	Efectos.chispas(self, _color)
	Sonidos.tocar("golpe", self)
