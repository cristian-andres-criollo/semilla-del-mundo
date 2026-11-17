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
	var material := malla.material_override as StandardMaterial3D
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
