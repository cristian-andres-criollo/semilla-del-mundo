extends Node3D
## Una mano del modo realidad virtual (cliente/vr.gd): palma, cuatro dedos y pulgar
## hechos con cajas, que se cierran con el botón de agarre del mando (grip, de 0 a 1).
## Solo se ve en tu visor: los demás te ven con tu avatar de siempre.

const LARGO_DEDO := [0.045, 0.05, 0.047, 0.04]   # índice, medio, anular, meñique (m)
const CIERRE_MAX := deg_to_rad(85.0)            # cada falange se dobla como mucho esto

var izquierda := false
var color := Color(0.9, 0.75, 0.6)
var cierre := 0.0          # 0 abierta, 1 puño
var _falanges: Array[Node3D] = []   # las articulaciones que se doblan (dedos y pulgar)
var _pulgar: Array[Node3D] = []


func _ready() -> void:
	name = "Mano"
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	var lado := -1.0 if izquierda else 1.0
	# La palma mira hacia abajo y los dedos apuntan hacia adelante (-Z), como al sostener el mando.
	_caja(self, Vector3(0.08, 0.02, 0.09), Vector3(0.0, 0.0, 0.0), material)
	for i in LARGO_DEDO.size():
		var x := (-0.03 + i * 0.02) * lado
		var base := Node3D.new()
		base.position = Vector3(x, 0.0, -0.045)
		add_child(base)
		var largo: float = LARGO_DEDO[i]
		_caja(base, Vector3(0.016, 0.016, largo * 0.55), Vector3(0.0, 0.0, -largo * 0.275), material)
		var punta := Node3D.new()
		punta.position = Vector3(0.0, 0.0, -largo * 0.55)
		base.add_child(punta)
		_caja(punta, Vector3(0.015, 0.015, largo * 0.45), Vector3(0.0, 0.0, -largo * 0.225), material)
		_falanges.append(base)
		_falanges.append(punta)
	var pulgar := Node3D.new()
	pulgar.position = Vector3(-0.045 * lado, 0.0, -0.01)
	pulgar.rotation.y = deg_to_rad(40.0) * lado
	add_child(pulgar)
	_caja(pulgar, Vector3(0.018, 0.018, 0.035), Vector3(0.0, 0.0, -0.0175), material)
	_pulgar.append(pulgar)
	cerrar(cierre)


func _caja(padre: Node3D, tamano: Vector3, pos: Vector3, material: Material) -> void:
	var m := MeshInstance3D.new()
	var caja := BoxMesh.new()
	caja.size = tamano
	m.mesh = caja
	m.position = pos
	m.material_override = material
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	padre.add_child(m)


## Cierra la mano (0 abierta, 1 puño). Los dedos se doblan hacia la palma.
func cerrar(cuanto: float) -> void:
	cierre = clampf(cuanto, 0.0, 1.0)
	for f in _falanges:
		f.rotation.x = -CIERRE_MAX * cierre
	for p in _pulgar:
		p.rotation.x = -CIERRE_MAX * 0.6 * cierre


## Cuánto está doblado el dedo índice (radianes), para las pruebas.
func doblez() -> float:
	return absf(_falanges[0].rotation.x) if not _falanges.is_empty() else 0.0
