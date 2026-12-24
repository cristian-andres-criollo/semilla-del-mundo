extends Node3D
## Una entidad del creador (especificacion/entidades.md): cómo se ve, si choca, si se rompe
## o se recoge. La arman sus componentes; el servidor (cardinal/cardinal.gd) decide qué le
## pasa y los clientes solo la muestran.

const Entidades = preload("res://core/entidades.gd")
const Efectos = preload("res://core/efectos.gd")
const Sonidos = preload("res://core/sonidos.gd")
const Reglas = preload("res://core/reglas.gd")

signal rota(entidad: Node, atacante: Node)
## Servidor: recibió un golpe (antes de saber si se rompe). Su código «danio» reacciona aquí.
signal golpeada(entidad: Node, cantidad: int, atacante: Node)

var tipo := ""
## Sus componentes de ahora (los del tipo, los propios y lo que cambió en el juego). La vida que
## le queda va en `comps.vida.actual` (si falta, está llena). Se replica entero, campo por campo
## (red/protocolo.gd manda solo lo que cambió).
var comps: Dictionary = {}
## Los del tipo, tal como vienen en el mundo: la red manda solo lo que difiere de ellos.
var base: Dictionary = {}
var nombre_visible := ""
var vida: int:
	get:
		var v: Variant = comps.get("vida")
		return int(v.get("actual", v.get("max", 0))) if v is Dictionary else 0
	set(valor):
		if comps.get("vida") is Dictionary:
			if valor >= vida_max:
				comps["vida"].erase("actual")
			else:
				comps["vida"]["actual"] = maxi(valor, 0)
var vida_max: int:
	get:
		var v: Variant = comps.get("vida")
		return int(v.get("max", 0)) if v is Dictionary else 0
var reglas: Reglas
## Servidor: los números que guarda su código (memoria.N; especificacion/codigo.md).
var memoria := {}
var pos_red := Vector3.ZERO   # física general (especificacion/fisica.md): dónde está según el servidor
var orientacion := 0.0        # su giro en radianes (como el de los jugadores)
var movil := false            # se mueve (tiene «fisica» o «vehiculo»)
var _visual: Node3D    # lo que gira o flota
var _malla: MeshInstance3D
var _color := Color(0.8, 0.8, 0.8)
var _tiempo := 0.0
var _armada := false


## Datos: {tipo, comps, base?, nombre, pos, giro, reglas?} (los mismos en el servidor y el cliente).
func configurar(datos: Dictionary) -> void:
	tipo = str(datos["tipo"])
	comps = (datos.get("comps", {}) as Dictionary).duplicate(true)
	var b: Variant = datos.get("base")
	base = (b as Dictionary).duplicate(true) if b is Dictionary else comps.duplicate(true)
	nombre_visible = str(datos.get("nombre", tipo))
	position = datos["pos"]
	pos_red = position
	rotation_degrees.y = float(datos.get("giro", 0.0))
	orientacion = rotation.y
	movil = comps.has("fisica") or comps.has("vehiculo")
	var r: Variant = datos.get("reglas")
	reglas = r if r is Reglas else Reglas.compartidas(r if r is Dictionary else {})
	_tiempo = randf() * 6.0


func _ready() -> void:
	add_to_group("entidades")
	var siempre: Array[String] = []
	if movil:
		siempre = ["pos_red", "orientacion"]
	add_child(preload("res://red/sincronia.gd").crear(siempre, ["comps"]))
	_armar()
	set_physics_process(movil and not multiplayer.is_server())


## Cliente: se acerca suave a donde dice el servidor.
func _physics_process(_delta: float) -> void:
	if position.distance_to(pos_red) > 6.0:
		position = pos_red
	else:
		position = position.lerp(pos_red, 0.35)
	rotation.y = lerp_angle(rotation.y, orientacion, 0.35)


## Lo que difiere del tipo (lo que lleva el mensaje «aparecer»).
func comps_propios() -> Dictionary:
	return Entidades.diferencia(base, comps)


## Cambia componentes (campo por campo; null quita) y vuelve a armar lo que se ve y lo que choca.
## En el servidor lo llaman los eventos; en el cliente, la red (mensajes «aparecer» y «cambio»).
func cambiar_comps(cambios: Dictionary) -> void:
	var nuevos := Entidades.combinar(comps, cambios)
	if Entidades.diferencia(comps, nuevos).is_empty():
		return
	var solo_vida := Entidades.diferencia(comps, nuevos).keys() == ["vida"]
	comps = nuevos
	if not solo_vida and _armada:
		_armar()


## Cliente: lo que cambió según el servidor. Si dejaría la entidad inválida, se ignora.
func recibir_comps(cambios: Variant) -> void:
	if not cambios is Dictionary:
		return
	var nuevos := Entidades.combinar(comps, cambios)
	if Entidades.validar_componentes(tipo, nuevos, _catalogo(), _recursos()) == "":
		cambiar_comps(cambios)


func _catalogo() -> Dictionary:
	var mundo := get_node_or_null("../../Mundo")
	return mundo.catalogo_objetos() if mundo and mundo.has_method("catalogo_objetos") else {}


func _recursos() -> Dictionary:
	var mundo := get_node_or_null("../../Mundo")
	var r: Variant = mundo.datos.get("recursos", {}) if mundo and mundo.get("datos") is Dictionary else {}
	return r if r is Dictionary else {}


## Arma (o vuelve a armar) lo que se ve, lo que choca y el letrero, según los componentes.
func _armar() -> void:
	_armada = true
	for viejo in [_visual, get_node_or_null("Cuerpo"), get_node_or_null("Etiqueta")]:
		if viejo:
			remove_child(viejo)
			viejo.queue_free()
	_malla = null
	if comps.has("vida"):
		add_to_group("golpeables")
	elif is_in_group("golpeables"):
		remove_from_group("golpeables")
	_visual = Node3D.new()
	_visual.name = "Visual"
	add_child(_visual)
	var modelo: Dictionary = comps.get("modelo", {})
	var tam := Entidades.tamano(comps)
	_color = Color(0.8, 0.8, 0.8)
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
		l.name = "Etiqueta"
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
	if mundo and mundo.has_method("vestir_entidad") and modelo.has("recurso"):
		mundo.vestir_entidad(self)
	_visual.position.y = 0.0
	set_process(comps.has("movimiento") and DisplayServer.get_name() != "headless")


## Texto corto para el diagnóstico y las pruebas: tipo, letrero y color.
func resumen() -> String:
	var r := "%s[%s|%s]" % [tipo, str(comps.get("etiqueta", {}).get("texto", "")), str(comps.get("modelo", {}).get("color", ""))]
	if movil:   # física general: dónde está
		r += "@%.1f,%.1f,%.1f" % [position.x, position.y, position.z]
	return r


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
	golpeada.emit(self, maxi(cantidad, 1), atacante)
	if vida == 0 and not has_meta("quitada"):
		rota.emit(self, atacante)


@rpc("authority", "call_local", "reliable")
func mostrar_golpe(cantidad: int) -> void:
	Efectos.numero(self, "-%d" % cantidad, Color(1.0, 1.0, 1.0))
	if _malla:
		Efectos.parpadeo(_malla, _color)
	Efectos.chispas(self, _color)
	Sonidos.tocar("golpe", self)
