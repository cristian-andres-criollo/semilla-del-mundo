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


## Límite de cuadros por segundo elegido en Ajustes (0 = sin límite, solo el vsync).
const LIMITES_FPS := [30, 60, 0]
## Con la ventana en segundo plano: lo justo para que la red y el mundo sigan vivos.
const FPS_SEGUNDO_PLANO := 12
const FPS_SEGUNDO_PLANO_SERVIDOR := 30   # si esta PC sirve el mundo a otros, no tanto


static func limite_fps() -> int:
	var cfg := ConfigFile.new()
	cfg.load(ARCHIVO)
	var v := int(cfg.get_value("ajustes", "limite_fps", 60))
	return v if v in LIMITES_FPS else 60


static func guardar_limite_fps(v: int) -> void:
	var cfg := ConfigFile.new()
	cfg.load(ARCHIVO)
	cfg.set_value("ajustes", "limite_fps", v if v in LIMITES_FPS else 60)
	cfg.save(ARCHIVO)


## Modo de dibujo: "normal" (Forward+, el de siempre) o "liviano" (Mobile: menos trabajo por
## cuadro; rinde más en gráficas integradas como Intel UHD / Iris Xe). El motor lo elige al
## arrancar, así que se guarda en override.cfg (junto al programa) y se aplica al reiniciar.
const MODOS_DIBUJO := {"normal": "forward_plus", "liviano": "mobile"}


static func modo_dibujo() -> String:
	var cfg := ConfigFile.new()
	cfg.load(ARCHIVO)
	var m := str(cfg.get_value("ajustes", "dibujo", "normal"))
	return m if MODOS_DIBUJO.has(m) else "normal"


## Dónde va override.cfg: junto al ejecutable (en el editor del motor, junto al proyecto).
static func ruta_override() -> String:
	if OS.has_feature("editor"):
		return ProjectSettings.globalize_path("res://override.cfg")
	return OS.get_executable_path().get_base_dir().path_join("override.cfg")


## Guarda el modo de dibujo. Devuelve {ok: true} o {ok: false, motivo} (por ejemplo, si la
## carpeta del programa no deja escribir: entonces se explica cómo abrirlo en modo liviano).
static func guardar_modo_dibujo(modo: String, ruta := "") -> Dictionary:
	if not MODOS_DIBUJO.has(modo):
		return {"ok": false, "motivo": "modo de dibujo desconocido"}
	var cfg := ConfigFile.new()
	cfg.load(ARCHIVO)
	cfg.set_value("ajustes", "dibujo", modo)
	cfg.save(ARCHIVO)
	if ruta == "":
		ruta = ruta_override()
	if modo == "normal":
		if FileAccess.file_exists(ruta):
			DirAccess.remove_absolute(ruta)
		return {"ok": true}
	var f := FileAccess.open(ruta, FileAccess.WRITE)
	if f == null:
		return {"ok": false, "motivo": "No se pudo escribir en la carpeta del programa. Abre la Semilla con la opción --rendering-method mobile (en un acceso directo)."}
	f.store_string("; Lo escribe la Semilla (Ajustes → Modo de dibujo). Bórralo para volver al modo normal.\n[rendering]\nrenderer/rendering_method=\"%s\"\n" % MODOS_DIBUJO[modo])
	return {"ok": true}


## Lo que depende de la calidad en la ventana: el límite de FPS y, en calidad baja, el 3D a
## menor resolución (75 %, reescalado con FSR): en una gráfica integrada es lo que más alivia.
static func aplicar_ventana(vista: Viewport) -> void:
	if DisplayServer.get_name() == "headless":
		return
	Engine.max_fps = limite_fps()
	if calidad() == "baja":
		vista.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR
		vista.scaling_3d_scale = 0.75
	else:
		vista.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
		vista.scaling_3d_scale = 1.0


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


# --- Acabados: texturas propias por material (bloques con "acabado") -------------------

## acabado -> [nombre, escala (repeticiones por metro), rugosidad, metal]
const ACABADOS := {
	"piedra": ["Piedra", 0.35, 0.92, 0.0], "ladrillo": ["Ladrillo", 0.5, 0.9, 0.0],
	"madera": ["Madera", 0.4, 0.8, 0.0], "baldosa": ["Baldosa", 0.5, 0.55, 0.0],
	"metal": ["Metal", 0.3, 0.35, 0.85], "cesped": ["Césped", 0.45, 0.95, 0.0],
	"arena": ["Arena", 0.6, 0.98, 0.0], "nieve": ["Nieve", 0.35, 0.7, 0.0],
}
static var _acabados := {}   # acabado -> [textura, relieve]


## Un material con el acabado (la textura multiplica al color del bloque).
static func material_acabado(color: Color, acabado: String) -> StandardMaterial3D:
	var m := material(color)
	if not ACABADOS.has(acabado) or DisplayServer.get_name() == "headless":
		return m
	var def: Array = ACABADOS[acabado]
	var texturas := texturas_acabado(acabado)
	m.albedo_texture = texturas[0]
	m.uv1_scale = Vector3.ONE * float(def[1])
	m.roughness = float(def[2])
	m.metallic = float(def[3])
	if calidad() != "baja":
		m.normal_texture = texturas[1]
		m.normal_scale = 0.9
	return m


## [textura, relieve] del acabado (se calculan una vez y se guardan en caché en el disco).
static func texturas_acabado(acabado: String) -> Array:
	if _acabados.has(acabado):
		return _acabados[acabado]
	var ruta := "user://cache/acabado-%s-v1.png" % acabado
	var img: Image = Image.load_from_file(ruta) if FileAccess.file_exists(ruta) else null
	if img == null or img.get_size() != Vector2i(128, 128):
		img = imagen_acabado(acabado)
		DirAccess.make_dir_recursive_absolute(ruta.get_base_dir())
		img.save_png(ruta)
	var alto := img.duplicate() as Image
	alto.bump_map_to_normal_map(4.0)
	alto.generate_mipmaps()
	var color := img.duplicate() as Image
	color.generate_mipmaps()
	_acabados[acabado] = [ImageTexture.create_from_image(color), ImageTexture.create_from_image(alto)]
	return _acabados[acabado]


## La imagen gris (128 × 128, se repite sin cortes) de cada acabado, con ruido propio.
static func imagen_acabado(acabado: String) -> Image:
	const L := 128
	var img := Image.create(L, L, false, Image.FORMAT_RGB8)
	for y in L:
		for x in L:
			var n := Ruido.fractal(x, y, 8.0 / L, 11, 4, 8) * 0.5 + 0.5        # ruido suave
			var g := Ruido.fractal(x, y, 32.0 / L, 23, 2, 32) * 0.5 + 0.5      # grano fino
			var v := 0.85
			match acabado:
				"ladrillo":
					var fila := y / 16
					var xx := (x + (8 if fila % 2 == 1 else 0)) % 32
					var junta := y % 16 < 2 or xx < 2
					v = 0.55 if junta else 0.78 + 0.18 * n + 0.06 * g
				"baldosa":
					var junta := x % 32 < 1 or y % 32 < 1
					v = 0.6 if junta else 0.9 + 0.08 * n
				"madera":
					var veta := sin((x + Ruido.fractal(x, y, 4.0 / L, 5, 3, 4) * 24.0) / L * TAU * 6.0) * 0.5 + 0.5
					v = 0.7 + 0.2 * veta + 0.06 * g
					if y % 32 < 1:
						v = 0.55   # tablas
				"piedra":
					var grieta := absf(Ruido.fractal(x, y, 6.0 / L, 31, 3, 6))
					v = 0.66 + 0.26 * n + 0.08 * g - (0.22 if grieta < 0.03 else 0.0)
				"metal":
					v = 0.82 + 0.1 * (Ruido.fractal(0.0, y, 32.0 / L, 41, 2, 32) * 0.5 + 0.5) + 0.04 * n   # rayas de pulido
				"cesped":
					v = 0.7 + 0.15 * n + 0.18 * g
				"arena":
					v = 0.86 + 0.06 * n + 0.1 * g
				"nieve":
					v = 0.93 + 0.05 * n + 0.03 * g
			img.set_pixel(x, y, Color(v, v, v))
	return img


# --- Agua y lava con movimiento (shader) -----------------------------------------------

const SHADER_FLUIDO := """
shader_type spatial;
render_mode blend_mix, cull_disabled, depth_draw_opaque, specular_schlick_ggx;

uniform vec4 color : source_color = vec4(0.23, 0.56, 0.85, 0.6);
uniform vec4 color_hondo : source_color = vec4(0.05, 0.18, 0.35, 0.85);
uniform float lava = 0.0;            // 0 = agua, 1 = lava
uniform float altura_olas = 0.08;
uniform sampler2D ruido_tex : hint_default_white, filter_linear_mipmap, repeat_enable;

varying vec3 mundo;
varying float arriba;

float olas(vec2 p, float t) {
	return sin(p.x * 1.3 + t * 1.6) * 0.5 + sin(p.y * 1.7 - t * 1.3) * 0.35 + sin((p.x + p.y) * 2.6 + t * 2.2) * 0.15;
}

void vertex() {
	mundo = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	arriba = step(0.5, NORMAL.y);
	if (arriba > 0.5) {
		float t = TIME * (1.0 - lava * 0.8);
		VERTEX.y += olas(mundo.xz, t) * altura_olas * (1.0 - lava * 0.6);
		// Normal de las olas (derivada de la función de arriba).
		float e = 0.05;
		float h = olas(mundo.xz, t);
		vec3 n = normalize(vec3(-(olas(mundo.xz + vec2(e, 0.0), t) - h) / e * altura_olas, 1.0,
			-(olas(mundo.xz + vec2(0.0, e), t) - h) / e * altura_olas));
		NORMAL = n;
	}
}

void fragment() {
	vec2 uv = mundo.xz * 0.12 + vec2(TIME * 0.02, TIME * 0.013) * (1.0 + lava * 0.5);
	float n1 = texture(ruido_tex, uv).r;
	float n2 = texture(ruido_tex, uv * 2.3 - vec2(TIME * 0.03)).r;
	float detalle = n1 * 0.6 + n2 * 0.4;
	float fresnel = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	if (lava > 0.5) {
		vec3 c = mix(color.rgb * 0.35, color.rgb * 1.4, smoothstep(0.86, 1.0, detalle));
		ALBEDO = c;
		EMISSION = c * (1.5 + 2.0 * smoothstep(0.9, 1.0, detalle));
		ROUGHNESS = 0.8;
		ALPHA = 0.97;
	} else {
		vec3 c = mix(color_hondo.rgb, color.rgb, 0.55 + 0.45 * arriba);
		c += vec3(0.08) * smoothstep(0.93, 1.0, detalle) * arriba;   // brillos de espuma
		ALBEDO = c;
		ROUGHNESS = 0.04;
		METALLIC = 0.0;
		SPECULAR = 0.9;
		ALPHA = clamp(mix(color.a, 0.95, fresnel), 0.0, 1.0);
	}
}
"""
static var _shader_fluido: Shader


## Material de agua (olas y reflejos) o de lava (fluye y brilla). En un servidor, el de siempre.
static func material_fluido(color: Color, es_lava: bool) -> Material:
	if DisplayServer.get_name() == "headless":
		return material(color)
	if _shader_fluido == null:
		_shader_fluido = Shader.new()
		_shader_fluido.code = SHADER_FLUIDO
	var m := ShaderMaterial.new()
	m.shader = _shader_fluido
	m.set_shader_parameter("color", Color(color, 0.62))
	m.set_shader_parameter("color_hondo", Color(color.darkened(0.65), 0.88))
	m.set_shader_parameter("lava", 1.0 if es_lava else 0.0)
	m.set_shader_parameter("ruido_tex", ruido())
	return m


# --- Dibujo plano (juego.dibujo = "plano") ---------------------------------------------

const SHADER_PLANO := """
shader_type spatial;
render_mode unshaded, fog_disabled, cull_back, depth_draw_opaque/*MEZCLA*/;

uniform vec4 color : source_color = vec4(1.0);
uniform vec3 medio = vec3(0.0);        // medio tamaño de la caja; 0 = forma redonda
uniform float brillo = 0.0;            // lo que emitía el material (lava, piedras mágicas...)
uniform float borde = 0.06;            // grosor del contorno de las cajas (m)
uniform vec4 tinta : source_color = vec4(0.09, 0.08, 0.12, 1.0);
uniform sampler2D textura : source_color, filter_nearest, hint_default_white;
uniform bool color_vertices = false;   // el color va en los vértices (muñecos fundidos)

varying vec3 local;

void vertex() {
	local = VERTEX;
}

void fragment() {
	vec3 n = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	// Tres tonos: arriba claro, de frente normal, de lado y abajo más oscuro.
	float tono = 0.8 + 0.2 * max(n.y, 0.0) + 0.1 * abs(n.z) - 0.18 * max(-n.y, 0.0);
	vec4 t = texture(textura, UV);
	vec3 base = color_vertices ? color.rgb * pow(COLOR.rgb, vec3(2.2)) : color.rgb;   // vértices en sRGB
	vec3 c = base * t.rgb * tono + base * brillo * 0.6;
	float linea = 0.0;
	if (medio.x > 0.0) {
		// Caja: la distancia al borde de la cara es la segunda más chica de las tres.
		vec3 d = medio - abs(local);
		float s = d.x + d.y + d.z - max(d.x, max(d.y, d.z)) - min(d.x, min(d.y, d.z));
		linea = 1.0 - smoothstep(borde * 0.6, borde, s);
	} else {
		// Forma redonda: se oscurece donde la superficie se pone de canto (silueta).
		linea = 1.0 - smoothstep(0.22, 0.38, abs(dot(NORMAL, VIEW)));
	}
	ALBEDO = mix(c, tinta.rgb, linea * 0.9);
	/*ALFA*/
}
"""
static var _shaders_plano := {}
static var _colores_medios := {}


static func _color_medio(t: Texture2D) -> Color:
	if not _colores_medios.has(t):
		var img := t.get_image()
		var c := Color.WHITE
		if img:
			img = img.duplicate()
			if img.is_compressed():
				img.decompress()
			img.resize(1, 1, Image.INTERPOLATE_BILINEAR)
			c = img.get_pixel(0, 0)
		_colores_medios[t] = Color(c, 1.0)
	return _colores_medios[t]


static func _shader_plano(transparente: bool) -> Shader:
	if not _shaders_plano.has(transparente):
		var sh := Shader.new()
		sh.code = SHADER_PLANO.replace("/*MEZCLA*/", ", blend_mix" if transparente else "") \
			.replace("/*ALFA*/", "ALPHA = color.a * t.a;" if transparente else "")
		_shaders_plano[transparente] = sh
	return _shaders_plano[transparente]


## Pasa un material normal a dibujo plano (mismo color, contorno de tinta). Los de agua y
## lava con olas se quedan como están. medio: medio tamaño si la malla es una caja.
static func material_plano(m: Material, medio := Vector3.ZERO) -> Material:
	if not m is StandardMaterial3D:
		return m
	var s := m as StandardMaterial3D
	var transparente := s.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED and s.albedo_color.a < 0.99
	var p := ShaderMaterial.new()
	p.shader = _shader_plano(transparente)
	var color := s.albedo_color
	if s.albedo_texture and s.uv1_triplanar:
		color *= _color_medio(s.albedo_texture)   # acabados: el color de su textura, liso
	p.set_shader_parameter("color", color)
	p.set_shader_parameter("medio", medio)
	p.set_shader_parameter("brillo", s.emission_energy_multiplier if s.emission_enabled else 0.0)
	p.set_shader_parameter("color_vertices", s.vertex_color_use_as_albedo)
	if s.albedo_texture and not s.uv1_triplanar:
		p.set_shader_parameter("textura", s.albedo_texture)
	p.render_priority = s.render_priority
	return p


## Dibujo plano para una malla (y lo que lleve dentro). Cada material se convierte una vez.
static func aplanar(nodo: Node) -> void:
	if DisplayServer.get_name() == "headless":
		return
	if nodo is MeshInstance3D and not nodo.has_meta("plano"):
		var malla := nodo as MeshInstance3D
		malla.set_meta("plano", true)
		var medio := (malla.mesh as BoxMesh).size * 0.5 if malla.mesh is BoxMesh else Vector3.ZERO
		malla.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if malla.material_override:
			malla.material_override = material_plano(malla.material_override, medio)
		elif malla.mesh:
			for i in malla.mesh.get_surface_count():
				var m := malla.get_active_material(i)
				if m:
					malla.set_surface_override_material(i, material_plano(m, medio))
	for hijo in nodo.get_children():
		aplanar(hijo)
