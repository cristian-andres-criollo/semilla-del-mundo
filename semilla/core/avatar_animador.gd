extends Node
## Anima un avatar VRM sin archivos de animación: mueve sus huesos humanoides
## con fórmulas sencillas (brazos abajo, caminar, atacar, recibir un golpe).
##
## Los VRM vienen en pose T (brazos en cruz) y cada modelo orienta sus huesos
## a su manera. Por eso cada giro se describe en el espacio del MODELO
## ("el brazo apunta hacia abajo", "la pierna va hacia adelante") y se
## convierte al espacio propio de cada hueso. Así sirve para cualquier VRM.
##
## Solo es visual: corre en cada máquina y no afecta al juego ni a la red.

var _esqueleto: Skeleton3D
var _huesos := {}            # hueso humanoide -> índice en el esqueleto
var _adelante := Vector3.FORWARD
var _reposo_local := {}      # índice -> Quaternion (rotación local en reposo)
var _reposo_global := {}     # índice -> Quaternion (rotación global en reposo)
var _direccion := {}         # hueso humanoide -> hacia dónde apunta en reposo (modelo)

var velocidad := 0.0         # m/s horizontales (lo pone el jugador cada cuadro)
var _fase := 0.0
var _amplitud := 0.0
var _ataque := 0.0           # 1 al atacar, baja a 0
var _golpe := 0.0            # 1 al recibir un golpe, baja a 0
var _tiempo := 0.0


func _ready() -> void:
	# Se prepara con lo que core/avatar.gd dejó en el nodo padre ("Avatar").
	var raiz := get_parent()
	if _esqueleto == null and raiz and raiz.has_meta("huesos"):
		var esqueletos := raiz.find_children("*", "Skeleton3D", true, false)
		if esqueletos.size() == 1:
			preparar(esqueletos[0], raiz.get_meta("huesos"), int(raiz.get_meta("version")))


## version: 0 = VRM 0.x (mira a -Z), 1 = VRM 1.0 (mira a +Z), en el espacio del modelo.
func preparar(esqueleto: Skeleton3D, huesos: Dictionary, version: int) -> void:
	_esqueleto = esqueleto
	_huesos = huesos
	_adelante = Vector3.BACK if version == 1 else Vector3.FORWARD
	for nombre in huesos:
		var i: int = huesos[nombre]
		_reposo_local[i] = esqueleto.get_bone_rest(i).basis.orthonormalized().get_rotation_quaternion()
		_reposo_global[i] = esqueleto.get_bone_global_rest(i).basis.orthonormalized().get_rotation_quaternion()
	for par in [["leftUpperArm", "leftLowerArm"], ["rightUpperArm", "rightLowerArm"],
			["leftUpperLeg", "leftLowerLeg"], ["rightUpperLeg", "rightLowerLeg"], ["spine", "head"]]:
		var desde := esqueleto.get_bone_global_rest(huesos[par[0]]).origin
		var hasta := esqueleto.get_bone_global_rest(huesos[par[1]]).origin
		_direccion[par[0]] = (hasta - desde).normalized() if hasta != desde else Vector3.DOWN
	_aplicar(0.0)


func atacar() -> void:
	_ataque = 1.0


func golpe() -> void:
	_golpe = 1.0


func _process(delta: float) -> void:
	if _esqueleto == null or not is_instance_valid(_esqueleto):
		return
	_aplicar(delta)


func _aplicar(delta: float) -> void:
	_tiempo += delta
	var objetivo := clampf(velocidad / 6.0, 0.0, 1.0)
	_amplitud = lerpf(_amplitud, objetivo, 1.0 - exp(-8.0 * delta)) if delta > 0.0 else objetivo
	_fase = fmod(_fase + delta * (3.0 + 6.0 * _amplitud), TAU)
	_ataque = maxf(0.0, _ataque - delta / 0.35)
	_golpe = maxf(0.0, _golpe - delta / 0.3)
	var paso := sin(_fase) * 0.55 * _amplitud
	var respira := sin(_tiempo * 2.0) * 0.02

	# Piernas: adelante y atrás; la rodilla se dobla cuando la pierna va atrás.
	_girar("leftUpperLeg", _hacia_adelante("leftUpperLeg", paso))
	_girar("rightUpperLeg", _hacia_adelante("rightUpperLeg", -paso))
	_girar("leftLowerLeg", _hacia_adelante("leftLowerLeg", -maxf(0.0, -paso) * 1.4 - 0.1 * _amplitud))
	_girar("rightLowerLeg", _hacia_adelante("rightLowerLeg", -maxf(0.0, paso) * 1.4 - 0.1 * _amplitud))

	# Brazos: de la pose T a los costados, y balanceo contrario a las piernas.
	_girar("leftUpperArm", _brazo("leftUpperArm", -paso * 0.8 + respira, 0.0))
	_girar("rightUpperArm", _brazo("rightUpperArm", paso * 0.8 + respira, _ataque_curva()))

	# Columna: se inclina al caminar y hacia atrás al recibir un golpe.
	var inclinacion := 0.08 * _amplitud - 0.35 * _golpe + 0.15 * _ataque_curva()
	_girar("spine", _hacia_adelante("spine", inclinacion))


## Golpe rápido: sube enseguida y baja despacio.
func _ataque_curva() -> float:
	return sin(clampf(_ataque, 0.0, 1.0) * PI) if _ataque > 0.0 else 0.0


## Giro (en el espacio del modelo) que inclina un hueso hacia adelante (ángulo
## positivo) o hacia atrás (negativo), alrededor de su eje lateral.
func _hacia_adelante(nombre: String, angulo: float) -> Quaternion:
	var d: Vector3 = _direccion.get(nombre, Vector3.DOWN)
	var eje := d.cross(_adelante)
	if eje.length() < 0.001:
		return Quaternion.IDENTITY
	return Quaternion(eje.normalized(), angulo)


## Brazo: primero baja de la pose T al costado; luego se balancea, y al
## atacar se levanta hacia adelante.
func _brazo(nombre: String, balanceo: float, ataque: float) -> Quaternion:
	var d: Vector3 = _direccion[nombre]
	var afuera := Vector3(d.x, 0.0, d.z)
	var abajo := (Vector3.DOWN + afuera.normalized() * 0.18).normalized() if afuera.length() > 0.01 else Vector3.DOWN
	var bajar := Quaternion(d, abajo)
	var eje := abajo.cross(_adelante)
	var balancear := Quaternion(eje.normalized(), balanceo) if eje.length() > 0.001 else Quaternion.IDENTITY
	var pose := balancear * bajar
	if ataque > 0.0:
		var arriba := (_adelante + Vector3.UP * 0.35).normalized()
		pose = pose.slerp(Quaternion(d, arriba), ataque)
	return pose


## Aplica un giro del espacio del modelo al hueso, a partir de su reposo.
func _girar(nombre: String, giro: Quaternion) -> void:
	var i: int = _huesos.get(nombre, -1)
	if i < 0:
		return
	var global: Quaternion = _reposo_global[i]
	_esqueleto.set_bone_pose_rotation(i, _reposo_local[i] * (global.inverse() * giro * global))
