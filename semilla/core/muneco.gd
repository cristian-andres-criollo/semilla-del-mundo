extends Node3D
## Personaje de piezas (cabeza, torso, brazos, piernas) con animación por fórmulas:
## respira quieto, camina según la velocidad, golpea con el brazo y se echa atrás al recibir
## un golpe. Lo usan los jugadores sin avatar VRM y los NPC. Mide 1.8 m y mira hacia -Z.
##
## Tiene la misma forma de uso que core/avatar_animador.gd (velocidad, atacar(), golpe()),
## así el jugador lo trata igual que a un avatar. Solo es visual: no afecta al juego ni a la red.

var velocidad := 0.0          # m/s horizontales (lo pone el dueño cada cuadro)
var velocidad_vertical := 0.0 # m/s hacia arriba (+) o abajo (-): salta o cae
var muerto := false           # se desploma de espaldas; al revivir se levanta
## La malla del torso; su material es el de la ropa (Efectos.parpadeo lo pone blanco un instante).
var torso: MeshInstance3D

var _cadera: Node3D           # sube y baja al caminar
var _pecho: Node3D            # se inclina y gira
var _cabeza: Node3D
var _brazos: Array[Node3D] = []   # [izquierdo, derecho]
var _piernas: Array[Node3D] = []
var _fase := 0.0
var _amplitud := 0.0
var _ataque := 0.0
var _golpe := 0.0
var _aire := 0.0              # 0 en el suelo, 1 en el aire
var _subiendo := 0.0          # 1 saltando, 0 cayendo
var _muerte := 0.0            # 0 de pie, 1 tumbado
var _tiempo := randf() * 10.0  # para que dos personajes quietos no respiren a la vez


## color: la ropa. estilo: "jugador" (pelo y cinturón), "npc" (sombrero de ala), "sombrero_punta",
## "mago" (túnica y bastón), "guardia" (casco, peto y lanza) o "comerciante" (delantal y gorro).
const ESTILOS_NPC := {"npc": "Aldeano", "mago": "Mago", "guardia": "Guardia", "comerciante": "Comerciante"}
static func crear(color: Color, estilo := "jugador", piel := Color("#e0b48f"), pelo := Color("#3b2a20")) -> Node3D:
	var m: Node3D = load("res://core/muneco.gd").new()
	m.name = "Muneco"
	m._armar(color, estilo, piel, pelo)
	return m


func _ready() -> void:
	# En un servidor sin pantalla nadie lo ve: no gasta tiempo animando.
	set_process(DisplayServer.get_name() != "headless")


func atacar() -> void:
	_ataque = 1.0


func golpe() -> void:
	_golpe = 1.0


func _armar(color: Color, estilo: String, piel: Color, pelo: Color) -> void:
	var ropa := _material(color, 0.75)
	var pantalon := _material(color.darkened(0.55).lerp(Color("#2b2f3a"), 0.5), 0.85)
	var mat_piel := _material(piel, 0.6)
	var mat_pelo := _material(pelo, 0.9)
	var oscuro := _material(Color("#1d1b1a"), 0.5)

	_cadera = Node3D.new()
	_cadera.position.y = 0.92
	add_child(_cadera)
	_pieza(_cadera, _caja(Vector3(0.36, 0.2, 0.22)), pantalon, Vector3(0, 0.02, 0))

	# Piernas: el pivote está en la cadera; la pierna cuelga hacia abajo.
	for lado in [-1.0, 1.0]:
		var pierna := Node3D.new()
		pierna.position = Vector3(0.11 * lado, 0.0, 0.0)
		_cadera.add_child(pierna)
		_pieza(pierna, _capsula(0.085, 0.84), pantalon, Vector3(0, -0.42, 0))
		_pieza(pierna, _caja(Vector3(0.15, 0.1, 0.27)), oscuro, Vector3(0, -0.87, -0.04))
		_piernas.append(pierna)

	_pecho = Node3D.new()
	_pecho.position.y = 0.06
	_cadera.add_child(_pecho)
	torso = _pieza(_pecho, _capsula(0.2, 0.66), ropa, Vector3(0, 0.3, 0), Vector3(1.25, 1.0, 0.78))
	if estilo == "jugador":
		_pieza(_pecho, _caja(Vector3(0.42, 0.06, 0.26)), oscuro, Vector3(0, 0.02, 0))   # cinturón
		_pieza(_pecho, _caja(Vector3(0.08, 0.06, 0.04)), _material(Color("#d6b65a"), 0.3, 0.8), Vector3(0, 0.02, -0.13))

	# Brazos: pivote en el hombro.
	for lado in [-1.0, 1.0]:
		var brazo := Node3D.new()
		brazo.position = Vector3(0.29 * lado, 0.56, 0.0)
		_pecho.add_child(brazo)
		_pieza(brazo, _esfera(0.085), ropa, Vector3(-0.02 * lado, -0.02, 0))
		_pieza(brazo, _capsula(0.07, 0.6), ropa, Vector3(0, -0.28, 0))
		_pieza(brazo, _esfera(0.07), mat_piel, Vector3(0, -0.6, 0))
		_brazos.append(brazo)

	_cabeza = Node3D.new()
	_cabeza.position.y = 0.68
	_pecho.add_child(_cabeza)
	_pieza(_cabeza, _capsula(0.06, 0.14), mat_piel, Vector3(0, 0.02, 0))              # cuello
	_pieza(_cabeza, _esfera(0.17), mat_piel, Vector3(0, 0.2, 0), Vector3(0.95, 1.05, 1.0))
	for lado in [-1.0, 1.0]:   # ojos: marcan el frente
		_pieza(_cabeza, _esfera(0.026), oscuro, Vector3(0.06 * lado, 0.22, -0.155))
	match estilo:
		"jugador":
			_pieza(_cabeza, _esfera(0.18), mat_pelo, Vector3(0, 0.25, 0.03), Vector3(1.0, 0.85, 1.0))
		"npc":
			var sombrero := _material(color.darkened(0.45), 0.85)
			_pieza(_cabeza, _cilindro(0.3, 0.3, 0.03), sombrero, Vector3(0, 0.33, 0))
			_pieza(_cabeza, _cilindro(0.13, 0.17, 0.18), sombrero, Vector3(0, 0.42, 0))
		"sombrero_punta", "mago":
			var sombrero := _material(color.darkened(0.45), 0.85)
			_pieza(_cabeza, _cilindro(0.3, 0.3, 0.03), sombrero, Vector3(0, 0.33, 0))
			_pieza(_cabeza, _cilindro(0.02, 0.19, 0.42), sombrero, Vector3(0, 0.55, 0.03))
			if estilo == "mago":
				# Túnica larga y bastón con una piedra que brilla.
				_pieza(_cadera, _cilindro(0.2, 0.34, 0.8), ropa, Vector3(0, -0.38, 0))
				_pieza(_brazos[1], _cilindro(0.025, 0.025, 1.6), _material(Color("#6b4423"), 0.8), Vector3(0, -0.45, -0.08))
				var piedra := _material(Color("#7fd4ff"), 0.2)
				piedra.emission_enabled = true
				piedra.emission = Color("#7fd4ff")
				_pieza(_brazos[1], _esfera(0.07), piedra, Vector3(0, 0.37, -0.08))
		"guardia":
			var metal := _material(Color("#9aa4b0"), 0.35, 0.8)
			_pieza(_cabeza, _esfera(0.19), metal, Vector3(0, 0.24, 0), Vector3(1.0, 0.85, 1.0))      # casco
			_pieza(_cabeza, _caja(Vector3(0.04, 0.12, 0.04)), metal, Vector3(0, 0.16, -0.17))        # protector de nariz
			_pieza(_pecho, _caja(Vector3(0.44, 0.42, 0.3)), metal, Vector3(0, 0.36, 0))              # peto
			_pieza(_brazos[1], _cilindro(0.025, 0.025, 2.0), _material(Color("#6b4423"), 0.8), Vector3(0, -0.4, -0.08))
			_pieza(_brazos[1], _cilindro(0.0, 0.06, 0.25), metal, Vector3(0, 0.7, -0.08))            # punta de la lanza
		"comerciante":
			_pieza(_cabeza, _esfera(0.18), mat_pelo, Vector3(0, 0.25, 0.03), Vector3(1.0, 0.85, 1.0))
			_pieza(_pecho, _caja(Vector3(0.36, 0.55, 0.04)), _material(Color("#efe6d2"), 0.9), Vector3(0, 0.15, -0.16))  # delantal
			_pieza(_cabeza, _cilindro(0.21, 0.21, 0.12), _material(color.darkened(0.3), 0.9), Vector3(0, 0.36, 0))   # gorro
	_fusionar()
	_animar(0.0)
	_crear_lejano()


## Rendimiento: cada pieza suelta es una llamada de dibujo (y otra por cada corte de sombra).
## Las piezas que se mueven juntas (cadera, cada pierna, pecho, cada brazo, cabeza) se juntan
## en una sola malla con el color en los vértices y un material por personaje: de ~20 mallas
## a 7. Las piezas de metal o que brillan quedan aparte, con su material.
func _fusionar() -> void:
	var comun := StandardMaterial3D.new()
	comun.vertex_color_use_as_albedo = true
	comun.vertex_color_is_srgb = true   # los colores de las piezas están en sRGB, como en el material
	comun.roughness = 0.75
	for grupo in [_cadera, _pecho, _cabeza] + _piernas + _brazos:
		var normales: Array[MeshInstance3D] = []
		for hijo in grupo.get_children():
			if hijo is MeshInstance3D:
				var m := (hijo as MeshInstance3D).material_override as StandardMaterial3D
				if m and (m.metallic > 0.0 or m.emission_enabled):
					continue   # metal o brillo: se queda como está
				normales.append(hijo)
		if normales.size() < 2:
			continue
		var malla := ArrayMesh.new()
		_juntar(malla, normales)
		var junta := MeshInstance3D.new()
		junta.name = "Junta"
		junta.mesh = malla
		junta.material_override = comun
		grupo.add_child(junta)
		for pieza in normales:
			if pieza == torso:
				torso = junta
			grupo.remove_child(pieza)
			pieza.free()


## Rendimiento a distancia: lejos de la cámara, el personaje se dibuja como UNA sola malla
## (todas sus piezas en la pose de pie) y sin sombra; cerca, con sus piezas animadas. Lo
## cambia el motor solo, por la distancia a la cámara (visibility_range): no cuesta nada.
const DISTANCIA_LEJOS := {"baja": 22.0, "media": 32.0, "alta": 50.0}


func _crear_lejano() -> void:
	var piezas: Array[MeshInstance3D] = []
	for mi in find_children("*", "MeshInstance3D", true, false):
		piezas.append(mi)
	if piezas.is_empty():
		return
	var lejos: float = DISTANCIA_LEJOS.get(Aspecto.calidad(), 32.0)
	var malla := ArrayMesh.new()
	_juntar(malla, piezas, self)
	for mi in piezas:
		mi.visibility_range_end = lejos
		mi.visibility_range_end_margin = 2.0   # un margen para que no parpadee justo en el borde
	var lejano := MeshInstance3D.new()
	lejano.name = "Lejano"
	lejano.mesh = malla
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.vertex_color_is_srgb = true
	m.roughness = 0.8
	lejano.material_override = m
	lejano.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	lejano.visibility_range_begin = lejos
	lejano.visibility_range_begin_margin = 2.0
	add_child(lejano)


## Junta las piezas (cada una con su posición, escala y color) en una sola superficie.
##   relativo_a: si se da, las posiciones son relativas a ese nodo (si no, al padre de cada pieza).
static func _juntar(destino: ArrayMesh, piezas: Array[MeshInstance3D], relativo_a: Node = null) -> void:
	var vertices := PackedVector3Array()
	var normales := PackedVector3Array()
	var colores := PackedColorArray()
	var indices := PackedInt32Array()
	for pieza in piezas:
		var mat := pieza.material_override as StandardMaterial3D
		var color := mat.albedo_color if mat else Color.WHITE
		var t := pieza.transform
		if relativo_a:
			var padre := pieza.get_parent()
			while padre and padre != relativo_a:
				if padre is Node3D:
					t = (padre as Node3D).transform * t
				padre = padre.get_parent()
		var giro := t.basis.inverse().transposed()   # las normales con escala no uniforme
		for s in pieza.mesh.get_surface_count():
			var a := pieza.mesh.surface_get_arrays(s)
			var base := vertices.size()
			var propios: Variant = a[Mesh.ARRAY_COLOR] if mat and mat.vertex_color_use_as_albedo else null
			for k in a[Mesh.ARRAY_VERTEX].size():
				vertices.append(t * a[Mesh.ARRAY_VERTEX][k])
				colores.append(propios[k] if propios is PackedColorArray and k < propios.size() else color)
			for n in a[Mesh.ARRAY_NORMAL]:
				normales.append((giro * n).normalized())
			var idx: PackedInt32Array = a[Mesh.ARRAY_INDEX] if a[Mesh.ARRAY_INDEX] != null else PackedInt32Array(range(a[Mesh.ARRAY_VERTEX].size()))
			for i in idx:
				indices.append(base + i)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normales
	arrays[Mesh.ARRAY_COLOR] = colores
	arrays[Mesh.ARRAY_INDEX] = indices
	destino.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)


func _process(delta: float) -> void:
	_animar(delta)


func _animar(delta: float) -> void:
	_tiempo += delta
	var objetivo := clampf(velocidad / 5.0, 0.0, 1.0)
	_amplitud = lerpf(_amplitud, objetivo, 1.0 - exp(-8.0 * delta))
	_fase = fmod(_fase + delta * (3.0 + velocidad * 1.7), TAU)
	_ataque = maxf(0.0, _ataque - delta / 0.45)
	_golpe = maxf(0.0, _golpe - delta / 0.3)

	var paso := sin(_fase)
	var respira := sin(_tiempo * 2.2) * (1.0 - _amplitud)
	_cadera.position.y = 0.92 + absf(cos(_fase)) * 0.06 * _amplitud - 0.03 * _amplitud
	_piernas[0].rotation.x = paso * 0.75 * _amplitud
	_piernas[1].rotation.x = -paso * 0.75 * _amplitud
	# Rodilla "falsa": al ir hacia atrás la pierna se acorta un poco.
	for i in 2:
		_piernas[i].scale.y = 1.0 - maxf(0.0, -_piernas[i].rotation.x) * 0.08
	_brazos[0].rotation.x = -paso * 0.65 * _amplitud
	_brazos[1].rotation.x = paso * 0.65 * _amplitud
	_brazos[0].rotation.z = -0.07 - respira * 0.02
	_brazos[1].rotation.z = 0.07 + respira * 0.02
	_pecho.rotation.x = -0.06 * _amplitud + _golpe * 0.35
	_pecho.rotation.y = paso * 0.08 * _amplitud
	_pecho.scale = Vector3(1.0 + respira * 0.012, 1.0 + respira * 0.008, 1.0)
	_cabeza.rotation.x = -_golpe * 0.25 + respira * 0.03

	if _ataque > 0.0:
		# Golpe con el brazo derecho: sube por delante y baja en diagonal; el pecho acompaña.
		var t := 1.0 - _ataque
		var arco := sin(PI * minf(1.0, t * 1.4))
		_brazos[1].rotation.x = lerpf(_brazos[1].rotation.x, 2.3 * arco, arco)
		_brazos[1].rotation.z = 0.07 + 0.5 * arco
		_pecho.rotation.y += -0.35 * arco

	# En el aire: al subir encoge una pierna y sube los brazos; al caer abre los brazos y agita.
	var en_aire := absf(velocidad_vertical) > 1.2
	_aire = lerpf(_aire, 1.0 if en_aire else 0.0, 1.0 - exp(-10.0 * delta))
	_subiendo = lerpf(_subiendo, 1.0 if velocidad_vertical > 0.0 else 0.0, 1.0 - exp(-6.0 * delta))
	if _aire > 0.01:
		var agita := sin(_tiempo * 14.0) * 0.25 * (1.0 - _subiendo)
		var a := _aire
		_piernas[0].rotation.x = lerpf(_piernas[0].rotation.x, 0.9 * _subiendo + 0.2, a)
		_piernas[1].rotation.x = lerpf(_piernas[1].rotation.x, -0.25 + 0.15 * (1.0 - _subiendo), a)
		_piernas[0].scale.y = lerpf(_piernas[0].scale.y, 1.0 - 0.15 * _subiendo, a)
		if _ataque <= 0.0:
			_brazos[0].rotation.x = lerpf(_brazos[0].rotation.x, 0.9 * _subiendo, a)
			_brazos[1].rotation.x = lerpf(_brazos[1].rotation.x, 0.9 * _subiendo, a)
		_brazos[0].rotation.z = lerpf(_brazos[0].rotation.z, -0.25 - 1.0 * (1.0 - _subiendo) - agita, a)
		_brazos[1].rotation.z = lerpf(_brazos[1].rotation.z, 0.25 + 1.0 * (1.0 - _subiendo) + agita, a)
		_cabeza.rotation.x = lerpf(_cabeza.rotation.x, 0.2 * (1.0 - _subiendo) - 0.1 * _subiendo, a)

	# Muerte: cae de espaldas con un rebote corto; al revivir se levanta rápido.
	var antes := _muerte
	_muerte = move_toward(_muerte, 1.0 if muerto else 0.0, delta / (0.7 if muerto else 0.35))
	if _muerte > 0.0 or antes > 0.0:
		var caida := _muerte * _muerte if muerto else _muerte
		var rebote := sin(clampf((_muerte - 0.75) / 0.25, 0.0, 1.0) * PI) * 0.12 if muerto else 0.0
		rotation.x = PI * 0.5 * caida - rebote
		position.y = 0.18 * caida
		if _muerte > 0.0:
			_brazos[0].rotation.z = lerpf(_brazos[0].rotation.z, -1.3, _muerte)
			_brazos[1].rotation.z = lerpf(_brazos[1].rotation.z, 1.3, _muerte)
			_piernas[0].rotation.x = lerpf(_piernas[0].rotation.x, 0.15, _muerte)
			_piernas[1].rotation.x = lerpf(_piernas[1].rotation.x, -0.1, _muerte)
			_cabeza.rotation.x = lerpf(_cabeza.rotation.x, -0.3, _muerte)


func _pieza(padre: Node3D, malla: Mesh, material: Material, pos: Vector3, escala := Vector3.ONE) -> MeshInstance3D:
	var instancia := MeshInstance3D.new()
	instancia.mesh = malla
	instancia.material_override = material
	instancia.position = pos
	instancia.scale = escala
	padre.add_child(instancia)
	return instancia


static func _material(color: Color, rugosidad: float, metal := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = rugosidad
	m.metallic = metal
	return m


static func _caja(tam: Vector3) -> BoxMesh:
	var b := BoxMesh.new()
	b.size = tam
	return b


## Detalle de las formas redondas según la calidad: [lados, anillos]. Un personaje no necesita
## más: con 30 en pantalla, "alta" son ~10 veces más triángulos que "baja".
const DETALLE := {"baja": [8, 2], "media": [12, 4], "alta": [16, 6]}
const Aspecto = preload("res://core/aspecto.gd")


static func _lados() -> int:
	return DETALLE.get(Aspecto.calidad(), DETALLE["media"])[0]


static func _anillos() -> int:
	return DETALLE.get(Aspecto.calidad(), DETALLE["media"])[1]


static func _capsula(radio: float, alto: float) -> CapsuleMesh:
	var c := CapsuleMesh.new()
	c.radius = radio
	c.height = alto
	c.radial_segments = _lados()
	c.rings = _anillos()
	return c


static func _esfera(radio: float) -> SphereMesh:
	var e := SphereMesh.new()
	e.radius = radio
	e.height = radio * 2.0
	e.radial_segments = _lados()
	e.rings = maxi(3, _anillos() + 2)
	return e


static func _cilindro(arriba: float, abajo: float, alto: float) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = arriba
	c.bottom_radius = abajo
	c.height = alto
	c.radial_segments = _lados() + 2
	c.rings = 0
	return c
