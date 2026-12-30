extends RefCounted
## Efectos visuales de combate (solo apariencia; no afectan las reglas).
## En un servidor sin pantalla no hacen nada.


static func _sin_pantalla() -> bool:
	return DisplayServer.get_name() == "headless"


## Texto que sube y se desvanece sobre una entidad (daño, subida de nivel...).
static func numero(entidad: Node3D, texto: String, color: Color) -> void:
	if _sin_pantalla() or not entidad.is_inside_tree():
		return
	var etiqueta := Label3D.new()
	etiqueta.text = texto
	etiqueta.modulate = color
	etiqueta.font_size = 56
	etiqueta.outline_size = 10
	etiqueta.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	etiqueta.no_depth_test = true
	# En la escena principal, NO junto a la entidad: los contenedores de
	# jugadores y enemigos solo deben tener jugadores y enemigos.
	var escena := entidad.get_tree().current_scene
	escena.add_child(etiqueta)
	etiqueta.global_position = entidad.global_position + Vector3(randf_range(-0.3, 0.3), 2.3, 0.0)
	var tween := etiqueta.create_tween().set_parallel(true)
	tween.tween_property(etiqueta, "position:y", etiqueta.position.y + 1.3, 0.9)
	tween.tween_property(etiqueta, "modulate:a", 0.0, 0.9)
	tween.chain().tween_callback(etiqueta.queue_free)


## Destello blanco al recibir un golpe.
static func parpadeo(malla: MeshInstance3D, color_original: Color) -> void:
	if _sin_pantalla() or malla == null:
		return
	if malla.material_override is ShaderMaterial:   # dibujo plano
		var sm := malla.material_override as ShaderMaterial
		var antes: Color = sm.get_shader_parameter("color")
		malla.create_tween().tween_method(func(c: Color) -> void: sm.set_shader_parameter("color", c),
			Color.WHITE, Color(color_original, antes.a), 0.25)
		return
	var material := malla.material_override as StandardMaterial3D
	if material == null:
		return
	if material.vertex_color_use_as_albedo:
		# Muñeco de piezas fundidas: el color va en los vértices; el destello es un brillo blanco.
		material.emission_enabled = true
		material.emission = Color.WHITE
		material.emission_energy_multiplier = 1.0
		malla.create_tween().tween_property(material, "emission_energy_multiplier", 0.0, 0.25)
		return
	material.albedo_color = Color.WHITE
	malla.create_tween().tween_property(material, "albedo_color", color_original, 0.25)


## Se aplasta y rebota al recibir un golpe.
static func aplastar(visual: Node3D) -> void:
	if _sin_pantalla() or visual == null:
		return
	visual.scale = Vector3(1.18, 0.82, 1.18)
	visual.create_tween().tween_property(visual, "scale", Vector3.ONE, 0.25) \
		.set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)


## Pequeño impulso hacia adelante (hacia donde mira) al atacar.
static func embestida(visual: Node3D) -> void:
	if _sin_pantalla() or visual == null:
		return
	var adelante := -visual.transform.basis.z.normalized() * 0.45
	var tween := visual.create_tween()
	tween.tween_property(visual, "position", adelante, 0.07).set_ease(Tween.EASE_OUT)
	tween.tween_property(visual, "position", Vector3.ZERO, 0.18).set_ease(Tween.EASE_IN_OUT)


## Fragmentos que salen volando cuando un enemigo es derrotado.
static func estallido(padre: Node3D, posicion: Vector3, color: Color) -> void:
	if _sin_pantalla() or not padre.is_inside_tree():
		return
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var cubo := BoxMesh.new()
	cubo.size = Vector3.ONE * 0.22
	for i in 10:
		var trozo := MeshInstance3D.new()
		trozo.mesh = cubo
		trozo.material_override = material
		padre.add_child(trozo)
		trozo.position = posicion + Vector3(0.0, 0.5, 0.0)
		var destino := trozo.position + Vector3(randf_range(-1.6, 1.6), randf_range(0.6, 2.2), randf_range(-1.6, 1.6))
		var tween := trozo.create_tween().set_parallel(true)
		tween.tween_property(trozo, "position", destino, 0.55).set_ease(Tween.EASE_OUT)
		tween.tween_property(trozo, "rotation", Vector3(randf() * 6.0, randf() * 6.0, 0.0), 0.55)
		tween.tween_property(trozo, "scale", Vector3.ZERO, 0.55).set_ease(Tween.EASE_IN)
		tween.chain().tween_callback(trozo.queue_free)


## Onda en el suelo que muestra el alcance de un ataque.
static func onda(entidad: Node3D, radio: float, color: Color) -> void:
	if _sin_pantalla() or not entidad.is_inside_tree():
		return
	var disco := MeshInstance3D.new()
	var cilindro := CylinderMesh.new()
	cilindro.top_radius = radio
	cilindro.bottom_radius = radio
	cilindro.height = 0.05
	disco.mesh = cilindro
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_color = Color(color, 0.55)
	disco.material_override = material
	disco.position.y = 0.1
	disco.scale = Vector3(0.2, 1.0, 0.2)
	entidad.add_child(disco)
	var tween := disco.create_tween().set_parallel(true)
	tween.tween_property(disco, "scale", Vector3.ONE, 0.2)
	tween.tween_property(material, "albedo_color:a", 0.0, 0.3)
	tween.chain().tween_callback(disco.queue_free)


## Chispas que saltan al recibir un golpe.
static func chispas(entidad: Node3D, color: Color, altura := 1.0) -> void:
	if _sin_pantalla() or not entidad.is_inside_tree():
		return
	var p := _particulas(entidad, 18, 0.35)
	p.position = entidad.global_position + Vector3(0.0, altura, 0.0)
	p.direction = Vector3.UP
	p.spread = 80.0
	p.initial_velocity_min = 2.5
	p.initial_velocity_max = 5.0
	p.gravity = Vector3(0, -9.0, 0)
	p.scale_amount_min = 0.05
	p.scale_amount_max = 0.1
	p.color = color.lerp(Color.WHITE, 0.5)
	p.emitting = true


## Columna de luces doradas que suben al subir de nivel.
static func columna(entidad: Node3D, color: Color) -> void:
	if _sin_pantalla() or not entidad.is_inside_tree():
		return
	var p := _particulas(entidad, 60, 1.4)
	p.one_shot = true
	p.explosiveness = 0.2
	p.position = entidad.global_position + Vector3(0.0, 0.1, 0.0)
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_RING
	p.emission_ring_axis = Vector3.UP
	p.emission_ring_radius = 0.7
	p.emission_ring_inner_radius = 0.5
	p.emission_ring_height = 0.1
	p.direction = Vector3.UP
	p.spread = 6.0
	p.initial_velocity_min = 2.0
	p.initial_velocity_max = 3.5
	p.gravity = Vector3.ZERO
	p.scale_amount_min = 0.06
	p.scale_amount_max = 0.12
	p.color = color
	p.emitting = true


static func _particulas(entidad: Node3D, cantidad: int, vida: float) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.amount = cantidad
	p.lifetime = vida
	p.one_shot = true
	p.explosiveness = 0.95
	var malla := SphereMesh.new()
	malla.radius = 0.5
	malla.height = 1.0
	malla.radial_segments = 6
	malla.rings = 3
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.vertex_color_use_as_albedo = true
	material.emission_enabled = true
	material.emission = Color.WHITE
	material.emission_energy_multiplier = 0.6
	malla.material = material
	p.mesh = malla
	var curva := Curve.new()
	curva.add_point(Vector2(0, 1))
	curva.add_point(Vector2(1, 0))
	p.scale_amount_curve = curva
	var escena := entidad.get_tree().current_scene
	(escena if escena else entidad.get_tree().root).add_child(p)
	p.finished.connect(p.queue_free)
	return p
