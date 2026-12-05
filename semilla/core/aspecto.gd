extends RefCounted
## Aspecto visual compartido: ambiente (luz, niebla, brillo), sol y materiales con relieve.
## Todo se genera por código (sin archivos de imagen) y depende de la calidad elegida en Ajustes:
##   "baja"  -> sin sombras suaves, sin oclusión ambiental ni brillo (computadores modestos)
##   "media" -> sombras suaves, brillo y niebla
##   "alta"  -> además oclusión ambiental (SSAO) y luz indirecta en pantalla (SSIL)

const ARCHIVO := "user://inicio.cfg"
const CALIDADES := ["baja", "media", "alta"]
const Ruido = preload("res://core/ruido.gd")
const CACHE_RUIDO := "user://cache/ruido-v1.png"

static var _calidad := ""
static var _ruido: Texture2D
static var _base: Image
static var _relieve: Texture2D


## La calidad guardada en Ajustes (por defecto "media"). --calidad=X la cambia para esta sesión.
static func calidad() -> String:
	if _calidad == "":
		for a in OS.get_cmdline_user_args():
			if a.begins_with("--calidad="):
				_calidad = a.substr(10)
		if _calidad == "":
			var cfg := ConfigFile.new()
			if cfg.load(ARCHIVO) == OK:
				_calidad = str(cfg.get_value("ajustes", "calidad", "media"))
		if not _calidad in CALIDADES:
			_calidad = "media"
	return _calidad


static func guardar_calidad(valor: String) -> void:
	if not valor in CALIDADES:
		return
	_calidad = valor
	var cfg := ConfigFile.new()
	cfg.load(ARCHIVO)
	cfg.set_value("ajustes", "calidad", valor)
	cfg.save(ARCHIVO)


## Cielo, niebla y efectos de cámara a partir de los colores del .seed.
static func entorno(arriba: Color, horizonte: Color, suelo: Color) -> Environment:
	var material := ProceduralSkyMaterial.new()
	material.sky_top_color = arriba
	material.sky_horizon_color = horizonte
	material.sky_curve = 0.12
	# Bajo el horizonte, el mismo color que la niebla: el borde del mundo se funde con el cielo.
	material.ground_horizon_color = horizonte
	material.ground_bottom_color = suelo.lerp(horizonte, 0.7)
	material.ground_curve = 0.04
	material.sun_angle_max = 20.0
	material.sun_curve = 0.08
	var cielo := Sky.new()
	cielo.sky_material = material
	cielo.radiance_size = Sky.RADIANCE_SIZE_128

	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = cielo
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.9
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	# Película: contraste natural, sin blancos quemados.
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 1.05
	env.tonemap_white = 6.0
	env.adjustment_enabled = true
	env.adjustment_contrast = 1.06
	env.adjustment_saturation = 1.08
	# Niebla del color del horizonte: da profundidad y esconde el final del mundo.
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_DEPTH
	env.fog_light_color = horizonte
	env.fog_sun_scatter = 0.25
	env.fog_depth_begin = 25.0
	env.fog_depth_end = 120.0
	env.fog_depth_curve = 1.6
	env.fog_density = 1.0
	env.fog_aerial_perspective = 0.35
	env.fog_sky_affect = 0.0
	var c := calidad()
	if c != "baja":
		env.glow_enabled = true
		env.glow_intensity = 0.55
		env.glow_strength = 0.9
		env.glow_bloom = 0.04
		env.glow_hdr_threshold = 1.1
		env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT
	if c == "alta":
		env.ssao_enabled = true
		env.ssao_radius = 1.4
		env.ssao_intensity = 2.2
		env.ssao_power = 1.6
		env.ssao_light_affect = 0.15
		env.ssil_enabled = true
		env.ssil_intensity = 0.6
	return env


## El sol con sombras suaves; la distancia de sombra depende de la calidad.
static func sol(rotacion: Vector3, color: Color, energia: float) -> DirectionalLight3D:
	var luz := DirectionalLight3D.new()
	luz.rotation_degrees = rotacion
	luz.light_color = color
	luz.light_energy = energia
	luz.shadow_enabled = true
	luz.shadow_bias = 0.04
	luz.shadow_normal_bias = 1.2
	luz.directional_shadow_blend_splits = true
	match calidad():
		"baja":
			luz.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
			luz.directional_shadow_max_distance = 50.0
		"media":
			luz.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
			luz.directional_shadow_max_distance = 80.0
			luz.shadow_blur = 1.5
		_:
			luz.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
			luz.directional_shadow_max_distance = 120.0
			luz.light_angular_distance = 1.2  # penumbra real (sombras suaves según la distancia)
			luz.shadow_blur = 1.2
	return luz


## Material de piedra/tierra: el color del .seed con una textura de ruido sutil, proyectada
## en coordenadas del mundo (bloques vecinos continúan el mismo dibujo) y un poco de relieve.
static func material(color: Color, escala := 0.15) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	if DisplayServer.get_name() == "headless":
		return m   # un servidor no dibuja: no hace falta calcular texturas
	m.albedo_texture = ruido()
	m.roughness = 0.88
	m.uv1_triplanar = true
	m.uv1_world_triplanar = true
	m.uv1_triplanar_sharpness = 4.0
	m.uv1_scale = Vector3.ONE * escala
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	if calidad() != "baja":
		m.normal_enabled = true
		m.normal_texture = relieve()
		m.normal_scale = 0.6
	return m


## Ruido gris claro (0.84 a 1.0) que se repite sin cortes. Se crea una sola vez.
static func ruido() -> Texture2D:
	if _ruido == null:
		var img := _imagen_ruido()
		_ruido = ImageTexture.create_from_image(img)
	return _ruido


static func relieve() -> Texture2D:
	if _relieve == null:
		var img := _imagen_ruido()
		img.clear_mipmaps()
		img.bump_map_to_normal_map(6.0)
		img.generate_mipmaps()
		_relieve = ImageTexture.create_from_image(img)
	return _relieve


static func _imagen_ruido() -> Image:
	# Se calcula una sola vez (ruido propio: core/ruido.gd) y se copia para cada uso.
	if _base == null and FileAccess.file_exists(CACHE_RUIDO):
		_base = Image.load_from_file(CACHE_RUIDO)   # ya calculado en otra sesión (se ahorra ~0,4 s)
		if _base and _base.get_size() != Vector2i(256, 256):
			_base = null
	if _base == null:
		_base = Ruido.imagen(256, 5, 7, 5)
		# Contraste bajo: realza el color del bloque en vez de ensuciarlo.
		for y in _base.get_height():
			for x in _base.get_width():
				var v := _base.get_pixel(x, y).r
				var k := 0.84 + 0.16 * smoothstep(0.1, 0.9, v)
				_base.set_pixel(x, y, Color(k, k, k))
		DirAccess.make_dir_recursive_absolute(CACHE_RUIDO.get_base_dir())
		_base.save_png(CACHE_RUIDO)
	var img: Image = _base.duplicate()
	img.generate_mipmaps()
	return img


## Cómo se ve cada mecánica: el agua transparente, la lava brillante, el viento casi invisible...
static func vestir_mecanica(m: StandardMaterial3D, mecanica: String) -> void:
	var alfa := {"agua": 0.55, "lava": 0.92, "viento": 0.12, "gravedad": 0.18, "escalera": 0.85, "curacion": 0.22}
	if alfa.has(mecanica):
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.albedo_color.a = alfa[mecanica]
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		m.shadow_to_opacity = false
	match mecanica:
		"agua":
			m.roughness = 0.05
			m.metallic_specular = 0.9
			m.normal_scale = 0.3
		"lava":
			m.emission_enabled = true
			m.emission = m.albedo_color
			m.emission_energy_multiplier = 2.2
			m.emission_texture = ruido()
		"hielo":
			m.roughness = 0.08
			m.metallic_specular = 0.9
			m.clearcoat_enabled = true
		"trampolin":
			m.roughness = 0.35
			m.emission_enabled = true
			m.emission = m.albedo_color
			m.emission_energy_multiplier = 0.35
		"viento", "gravedad", "curacion":
			m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			m.emission_enabled = true
			m.emission = m.albedo_color
		"escalera":
			m.uv1_scale = Vector3(0.6, 2.5, 0.6)  # franjas: parece de peldaños
