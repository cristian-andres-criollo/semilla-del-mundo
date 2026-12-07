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
var velocidad_vertical := 0.0 # m/s: sube (+) al saltar, baja (-) al caer
var muerto := false          # se desploma de espaldas; al revivir se levanta
var _fase := 0.0
var _amplitud := 0.0
var _ataque := 0.0           # 1 al atacar, baja a 0
var _golpe := 0.0            # 1 al recibir un golpe, baja a 0
var _tiempo := 0.0
var _aire := 0.0             # 0 en el suelo, 1 en el aire
var _subiendo := 0.0         # 1 saltando, 0 cayendo
var _muerte := 0.0           # 0 de pie, 1 tumbado
var _raiz: Node3D            # el nodo "Avatar": se tumba entero al morir
var _raiz_base := Transform3D.IDENTITY
var _tumbando := false       # true mientras la raíz está girada por la muerte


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
	_raiz = get_parent() as Node3D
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
	var suave := 1.0 - exp(-10.0 * delta) if delta > 0.0 else 1.0
	_aire = lerpf(_aire, 1.0 if absf(velocidad_vertical) > 1.2 else 0.0, suave)
	_subiendo = lerpf(_subiendo, 1.0 if velocidad_vertical > 0.0 else 0.0, suave * 0.6)
	_muerte = move_toward(_muerte, 1.0 if muerto else 0.0, delta / (0.7 if muerto else 0.35))
	var tumbado := _muerte * _muerte if muerto else _muerte

	# Piernas: adelante y atrás; la rodilla se dobla cuando la pierna va atrás.
	# En el aire: al subir encoge una pierna; al caer las dos se estiran un poco hacia adelante.
	var encoge := _aire * (0.9 * _subiendo + 0.25 * (1.0 - _subiendo))
	_girar("leftUpperLeg", _hacia_adelante("leftUpperLeg", lerpf(paso, encoge, _aire)))
	_girar("rightUpperLeg", _hacia_adelante("rightUpperLeg", lerpf(-paso, -0.2 + 0.4 * (1.0 - _subiendo), _aire)))
	_girar("leftLowerLeg", _hacia_adelante("leftLowerLeg", lerpf(-maxf(0.0, -paso) * 1.4 - 0.1 * _amplitud, -1.1 * _subiendo, _aire)))
	_girar("rightLowerLeg", _hacia_adelante("rightLowerLeg", lerpf(-maxf(0.0, paso) * 1.4 - 0.1 * _amplitud, -0.3, _aire)))

	# Brazos: de la pose T a los costados, y balanceo contrario a las piernas. En el aire suben
	# (al saltar) o se abren y agitan (al caer); al morir quedan abiertos.
	var agita := sin(_tiempo * 14.0) * 0.2 * (1.0 - _subiendo) * _aire
	var abre := maxf(_aire * (1.0 - _subiendo) * 0.9 + agita, tumbado * 1.0)
	var sube := _aire * _subiendo * 0.9
	_girar("leftUpperArm", _brazo("leftUpperArm", -paso * 0.8 * (1.0 - _aire) + respira + sube, 0.0, abre))
	_girar("rightUpperArm", _brazo("rightUpperArm", paso * 0.8 * (1.0 - _aire) + respira + sube, _ataque_curva(), abre))

	# Muerte: todo el avatar cae de espaldas (en el espacio de su padre) y se apoya en el suelo.
	if _raiz and (_muerte > 0.0 or _tumbando):
		if not _tumbando:
			_raiz_base = _raiz.transform   # la pose de pie, tal como la dejó su dueño
			_tumbando = true
		var rebote := sin(clampf((_muerte - 0.75) / 0.25, 0.0, 1.0) * PI) * 0.12 if muerto else 0.0
		var giro := Basis(Vector3.RIGHT, PI * 0.5 * tumbado - rebote)
		_raiz.transform = Transform3D(giro, Vector3(0.0, 0.15 * tumbado, 0.0)) * _raiz_base
		if _muerte <= 0.0:
			_raiz.transform = _raiz_base
			_tumbando = false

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
## abre: 0 = brazo al costado, 1 = casi en cruz (en el aire o tumbado).
func _brazo(nombre: String, balanceo: float, ataque: float, abre := 0.0) -> Quaternion:
	var d: Vector3 = _direccion[nombre]
	var afuera := Vector3(d.x, 0.0, d.z)
	var abajo := (Vector3.DOWN + afuera.normalized() * (0.18 + 1.6 * clampf(abre, 0.0, 1.2))).normalized() if afuera.length() > 0.01 else Vector3.DOWN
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
