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
## Expresiones de la cara (blend shapes del VRM): {"parpadeo"|"boca": [[MeshInstance3D, índice, peso]]}.
var _expresiones := {}
var _proximo_parpadeo := randf_range(1.5, 4.0)
var _parpadeo := 0.0         # 0 abierto → 1 cerrado → 0
var _hablando := 0.0         # segundos que le quedan moviendo la boca
var _mirar_punto := Vector3.ZERO   # a dónde mira (mundo) un rato
var _mirar_queda := 0.0
var _mirar_peso := 0.0
var _cabeza_girada := false
const MIRAR_MAX := deg_to_rad(65.0)  # la cabeza gira como mucho esto
var _vocales := ""           # las vocales de lo que dijo (la boca las sigue)
var _vocal_tiempo := 0.0
const VOCALES_POR_SEGUNDO := 7.0
var _emocion := ""           # alegria, enojo, sorpresa (un rato); tristeza al caer
var _emocion_queda := 0.0
var _emocion_peso := {}       # emoción -> 0..1 (sube y baja suave)
const EMOCIONES := ["alegria", "enojo", "tristeza", "sorpresa"]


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
	if _raiz and _raiz.has_meta("expresiones"):
		var datos: Dictionary = _raiz.get_meta("expresiones")
		for cual in datos:
			var lista := []
			for b in datos[cual]:
				var malla := _raiz.get_node_or_null(b[0]) as MeshInstance3D
				if malla:
					lista.append([malla, int(b[1]), float(b[2])])
			_expresiones[cual] = lista
	_aplicar(0.0)


## Mueve la boca un rato (cuando su jugador escribe en el chat). Con el texto, la boca
## sigue sus vocales (a, e, i, o, u) si el VRM trae esas formas; si no, solo abre y cierra.
func hablar(segundos: float, texto := "") -> void:
	_hablando = clampf(segundos, 0.3, 4.0)
	_vocales = vocales(texto)
	_vocal_tiempo = 0.0


## Las vocales de un texto, sin tildes: "¡Hola, qué tal!" → "oaeaa".
static func vocales(texto: String) -> String:
	var salida := ""
	for c in texto.to_lower():
		var v: String = {"á": "a", "é": "e", "í": "i", "ó": "o", "ú": "u", "ü": "u"}.get(c, c)
		if v in ["a", "e", "i", "o", "u"]:
			salida += v
	return salida.left(64)


## La vocal que forma la boca ahora ("" si no habla o no hay texto).
func vocal_actual() -> String:
	if _hablando <= 0.0 or _vocales == "":
		return ""
	return _vocales[mini(int(_vocal_tiempo * VOCALES_POR_SEGUNDO), _vocales.length() - 1)]


## Pone una cara un rato (la del momento gana: subir de nivel tapa al enojo de un ataque).
func emocion(cual: String, segundos: float) -> void:
	if cual in EMOCIONES:
		_emocion = cual
		_emocion_queda = clampf(segundos, 0.2, 5.0)


func subir_nivel() -> void:
	emocion("alegria", 2.5)


## Cuánto están cerradas los ojos y abierta la boca ahora (0 a 1), para las pruebas.
func expresion(cual: String) -> float:
	var lista: Array = _expresiones.get(cual, [])
	if lista.is_empty() or not is_instance_valid(lista[0][0]):
		return 0.0
	return (lista[0][0] as MeshInstance3D).get_blend_shape_value(lista[0][1])


func _cara(delta: float) -> void:
	if _expresiones.is_empty():
		return
	_proximo_parpadeo -= delta
	if _proximo_parpadeo <= 0.0:
		_proximo_parpadeo = randf_range(2.5, 6.0)
		_parpadeo = 1.0
	_parpadeo = maxf(0.0, _parpadeo - delta / 0.18)
	var ojos := 1.0 if muerto else sin(_parpadeo * PI)   # muerto: ojos cerrados
	_hablando = maxf(0.0, _hablando - delta)
	var boca := (0.5 + 0.5 * sin(_tiempo * 18.0)) * minf(1.0, _hablando * 4.0) if _hablando > 0.0 else 0.0
	_emocion_queda = maxf(0.0, _emocion_queda - delta)
	var ahora := "tristeza" if muerto else (_emocion if _emocion_queda > 0.0 else "")
	_vocal_tiempo += delta
	# Con vocales: la forma de la vocal actual (la «a» es la boca abierta); sin ellas, solo abrir.
	var vocal := vocal_actual()
	var pares := [["parpadeo", ojos]]
	for v in ["a", "i", "u", "e", "o"]:
		var forma: String = "boca" if v == "a" else v
		var con_forma: bool = not _expresiones.get(vocal if vocal != "a" else "boca", []).is_empty()
		var cuanto := 0.0
		if vocal == "" or not con_forma:
			cuanto = boca if v == "a" else 0.0
		elif v == vocal:
			cuanto = 0.35 + 0.65 * boca
		pares.append([forma, cuanto])
	for e in EMOCIONES:
		var peso := move_toward(float(_emocion_peso.get(e, 0.0)), 1.0 if e == ahora else 0.0, delta / 0.15)
		_emocion_peso[e] = peso
		pares.append([e, peso])
	# La alegría y la sorpresa abren un poco la boca; si no hay esa forma, no pasa nada.
	for par in pares:
		for b in _expresiones.get(par[0], []):
			if is_instance_valid(b[0]):
				(b[0] as MeshInstance3D).set_blend_shape_value(b[1], float(par[1]) * float(b[2]))


## Gira la cabeza hacia un punto del mundo un rato (alguien habló cerca).
func mirar(punto: Vector3, segundos := 2.5) -> void:
	_mirar_punto = punto
	_mirar_queda = clampf(segundos, 0.2, 6.0)


const OJOS_MAX := deg_to_rad(25.0)   # lo que los ojos agregan a la cabeza


## El giro completo (sin límite) desde mirar al frente hasta mirar el punto, en el espacio del modelo.
func _giro_hacia_punto() -> Quaternion:
	if not _huesos.has("head") or not _esqueleto.is_inside_tree():
		return Quaternion.IDENTITY
	var cabeza := _esqueleto.get_bone_global_rest(_huesos["head"]).origin
	var hacia := (_esqueleto.global_transform.affine_inverse() * _mirar_punto) - cabeza
	if hacia.length() < 0.05 or _adelante.angle_to(hacia.normalized()) < 0.001:
		return Quaternion.IDENTITY
	return Quaternion(_adelante, hacia.normalized())


## Los ojos completan lo que la cabeza no alcanza (como mucho OJOS_MAX), si el VRM los trae.
func _giro_ojos(cabeza: Quaternion) -> Quaternion:
	var resto := cabeza.inverse() * _giro_hacia_punto()
	var angulo := resto.get_angle()
	if angulo > OJOS_MAX:
		resto = Quaternion.IDENTITY.slerp(resto, OJOS_MAX / angulo)
	return Quaternion.IDENTITY.slerp(resto, _mirar_peso)


## Cuánto giran los ojos ahora (radianes), para las pruebas.
func giro_de_ojos() -> float:
	var i: int = _huesos.get("leftEye", -1)
	if i < 0:
		return 0.0
	return _esqueleto.get_bone_pose_rotation(i).angle_to(_reposo_local.get(i, Quaternion.IDENTITY))


## El giro de la cabeza (en el espacio del modelo) hacia el punto, con límite; IDENTITY si no aplica.
func _giro_cabeza() -> Quaternion:
	if not _huesos.has("head") or not _esqueleto.is_inside_tree():
		return Quaternion.IDENTITY
	var cabeza := _esqueleto.get_bone_global_rest(_huesos["head"]).origin
	var hacia := (_esqueleto.global_transform.affine_inverse() * _mirar_punto) - cabeza
	if hacia.length() < 0.05:
		return Quaternion.IDENTITY
	hacia = hacia.normalized()
	var angulo := _adelante.angle_to(hacia)
	var giro := Quaternion(_adelante, hacia) if angulo > 0.001 else Quaternion.IDENTITY
	if angulo > MIRAR_MAX:
		giro = Quaternion.IDENTITY.slerp(giro, MIRAR_MAX / angulo)
	return Quaternion.IDENTITY.slerp(giro, _mirar_peso)


## Cuánto gira la cabeza ahora (radianes), para las pruebas.
func giro_de_cabeza() -> float:
	var i: int = _huesos.get("head", -1)
	if i < 0:
		return 0.0
	return _esqueleto.get_bone_pose_rotation(i).angle_to(_reposo_local.get(i, Quaternion.IDENTITY))


func atacar() -> void:
	_ataque = 1.0
	if _emocion_queda <= 0.0 or _emocion == "enojo":
		emocion("enojo", 0.8)


func golpe() -> void:
	_golpe = 1.0
	if _emocion != "alegria" or _emocion_queda <= 0.0:
		emocion("sorpresa", 0.6)


func _process(delta: float) -> void:
	if _esqueleto == null or not is_instance_valid(_esqueleto):
		return
	_aplicar(delta)
	_cara(delta)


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

	# Cabeza: mira un rato a quien habló (sube y baja suave; tumbado, no).
	_mirar_queda = maxf(0.0, _mirar_queda - delta)
	_mirar_peso = move_toward(_mirar_peso, 1.0 if _mirar_queda > 0.0 and not muerto else 0.0, delta / 0.3)
	if _mirar_peso > 0.0 or _cabeza_girada:
		var cabeza := _giro_cabeza()
		_girar("head", cabeza)   # con peso 0 vuelve justo al reposo
		if _huesos.has("leftEye") or _huesos.has("rightEye"):
			var ojos := _giro_ojos(cabeza)
			_girar("leftEye", ojos)
			_girar("rightEye", ojos)
		_cabeza_girada = _mirar_peso > 0.0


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
