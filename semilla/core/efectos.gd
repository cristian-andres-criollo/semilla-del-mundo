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
	entidad.get_parent().add_child(etiqueta)
	etiqueta.position = entidad.position + Vector3(randf_range(-0.3, 0.3), 2.3, 0.0)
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
