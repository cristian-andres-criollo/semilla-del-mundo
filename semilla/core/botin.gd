extends Node3D
## Objeto tirado en el suelo (botín de un enemigo o colocado en el .seed).
## Solo es visual en los clientes; Cardinal (servidor) decide quién lo recoge.

var objeto := ""
var nombre_visible := ""
var color := Color.WHITE
var _malla: MeshInstance3D
var _tiempo := 0.0


func configurar(id: String, definicion: Dictionary, posicion: Vector3) -> void:
	objeto = id
	nombre_visible = str(definicion.get("nombre", id))
	color = Color.from_string(str(definicion.get("color", "")), Color(0.9, 0.9, 0.5))
	position = posicion
	_tiempo = randf() * 6.0


func _ready() -> void:
	add_to_group("botines")
	_malla = MeshInstance3D.new()
	var caja := BoxMesh.new()
	caja.size = Vector3(0.35, 0.35, 0.35)
	_malla.mesh = caja
	_malla.rotation_degrees = Vector3(45.0, 0.0, 45.0)
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.emission_enabled = true
	material.emission = color
	material.emission_energy_multiplier = 0.8
	_malla.material_override = material
	add_child(_malla)

	var etiqueta := Label3D.new()
	etiqueta.text = nombre_visible
	etiqueta.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	etiqueta.position.y = 1.0
	etiqueta.modulate = color.lightened(0.3)
	etiqueta.outline_size = 10
	etiqueta.font_size = 40
	etiqueta.pixel_size = 0.007
	add_child(etiqueta)


func _process(delta: float) -> void:
	# Gira y flota para llamar la atención.
	_tiempo += delta
	_malla.rotation.y += delta * 2.0
	_malla.position.y = 0.45 + sin(_tiempo * 3.0) * 0.1
