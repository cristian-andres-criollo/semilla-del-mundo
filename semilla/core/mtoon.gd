extends RefCounted
## Materiales MToon de los avatares VRM: el sombreado «de dibujo animado» con el que
## se diseñan casi todos los VRM (VRMC_materials_mtoon en VRM 1.0, materialProperties
## con el shader "VRM/MToon" en 0.x).
##
## Lo que se respeta:
##   - color de sombra (shadeColor) y la dureza del paso luz → sombra (shadingToony,
##     shadingShift): la sombra no es negra, es del color que eligió el autor;
##   - el brillo del borde (parametricRim) y la emisión;
##   - el contorno (outline) en coordenadas del mundo o de la pantalla, con su color.
##   - la textura de sombra (shadeMultiplyTexture / _ShadeTexture), si la trae;
##   - el brillo MatCap (matcapTexture por matcapFactor / _SphereAdd), sumado como luz.
## Lo que no (por ahora): las texturas de borde y de grosor del contorno y las UV animadas.
##
## Todo viene de archivos de otros jugadores: cada número se recorta a un rango
## seguro y el contorno tiene un grosor máximo. En calidad baja no se dibuja el
## contorno (es una segunda pasada por cada malla).

const MAX_MATERIALES := 64
const MAX_CONTORNO_MUNDO := 0.05     # m
const MAX_CONTORNO_PANTALLA := 0.05  # fracción de la altura de la pantalla

static var _shaders := {}   # variante -> Shader (se comparten entre todos los avatares)


## Los parámetros MToon de cada material del glTF: [{material, sombra, toony, desplazamiento,
## borde, borde_potencia, borde_mezcla, contorno: "", "mundo" o "pantalla", contorno_ancho,
## contorno_color}]. Lo mal escrito se ignora (el material queda como uno normal).
static func leer(json: Dictionary, extensiones: Dictionary, version: int) -> Array:
	var materiales: Variant = json.get("materials", [])
	if not materiales is Array:
		return []
	var texturas: int = json["textures"].size() if json.get("textures") is Array else 0
	var salida := []
	if version == 1:
		for i in mini(materiales.size(), MAX_MATERIALES):
			var m: Variant = materiales[i]
			var ext: Variant = m.get("extensions", {}) if m is Dictionary else {}
			var t: Variant = ext.get("VRMC_materials_mtoon") if ext is Dictionary else null
			if not t is Dictionary:
				continue
			var modo := str(t.get("outlineWidthMode", "none"))
			salida.append(_parametros(i, _color(t.get("shadeColorFactor"), Color(0.5, 0.5, 0.5)),
				_num(t, "shadingToonyFactor", 0.9, 0.0, 1.0), _num(t, "shadingShiftFactor", 0.0, -1.0, 1.0),
				_color(t.get("parametricRimColorFactor"), Color.BLACK), _num(t, "parametricRimFresnelPowerFactor", 5.0, 0.0, 100.0),
				_num(t, "parametricRimLiftFactor", 0.0, 0.0, 1.0),
				{"worldCoordinates": "mundo", "screenCoordinates": "pantalla"}.get(modo, ""),
				_num(t, "outlineWidthFactor", 0.0, 0.0, 1.0), _color(t.get("outlineColorFactor"), Color.BLACK)))
			var sombra_tex: Variant = t.get("shadeMultiplyTexture")
			salida[-1]["textura_sombra"] = _indice(sombra_tex.get("index") if sombra_tex is Dictionary else null, texturas)
			var matcap: Variant = t.get("matcapTexture")
			salida[-1]["textura_matcap"] = _indice(matcap.get("index") if matcap is Dictionary else null, texturas)
			salida[-1]["matcap"] = _color(t.get("matcapFactor"), Color.WHITE)
	else:
		var vrm: Variant = extensiones.get("VRM", {})
		var props: Variant = vrm.get("materialProperties", []) if vrm is Dictionary else []
		if not props is Array:
			return []
		for i in mini(mini(props.size(), materiales.size()), MAX_MATERIALES):
			var p: Variant = props[i]
			if not p is Dictionary or not str(p.get("shader", "")).to_lower().contains("mtoon"):
				continue
			var f: Variant = p.get("floatProperties", {})
			var v: Variant = p.get("vectorProperties", {})
			f = f if f is Dictionary else {}
			v = v if v is Dictionary else {}
			# En 0.x el grosor del contorno va en centímetros (mundo) o en % de la pantalla.
			var modo_0 := int(_num(f, "_OutlineWidthMode", 0.0, 0.0, 2.0))
			var ancho := _num(f, "_OutlineWidth", 0.0, 0.0, 100.0) * 0.01
			salida.append(_parametros(i, _color(v.get("_ShadeColor"), Color(0.5, 0.5, 0.5)),
				_num(f, "_ShadeToony", 0.9, 0.0, 1.0), _num(f, "_ShadeShift", 0.0, -1.0, 1.0),
				_color(v.get("_RimColor"), Color.BLACK), _num(f, "_RimFresnelPower", 1.0, 0.0, 100.0),
				_num(f, "_RimLift", 0.0, 0.0, 1.0), ["", "mundo", "pantalla"][modo_0], ancho,
				_color(v.get("_OutlineColor"), Color.BLACK)))
			var tp: Variant = p.get("textureProperties", {})
			salida[-1]["textura_sombra"] = _indice(tp.get("_ShadeTexture") if tp is Dictionary else null, texturas)
			salida[-1]["textura_matcap"] = _indice(tp.get("_SphereAdd") if tp is Dictionary else null, texturas)
			salida[-1]["matcap"] = Color.WHITE
	return salida


static func _parametros(i: int, sombra: Color, toony: float, desplazamiento: float, borde: Color, potencia: float,
		elevar: float, contorno: String, ancho: float, color_contorno: Color) -> Dictionary:
	var maximo := MAX_CONTORNO_MUNDO if contorno == "mundo" else MAX_CONTORNO_PANTALLA
	ancho = minf(ancho, maximo)
	if ancho <= 0.0:
		contorno = ""
	return {"material": i, "sombra": sombra, "toony": toony, "desplazamiento": desplazamiento, "borde": borde,
		"borde_potencia": potencia, "borde_elevar": elevar, "contorno": contorno, "contorno_ancho": ancho,
		"contorno_color": color_contorno}


## Un índice de textura válido, o -1.
static func _indice(v: Variant, total: int) -> int:
	if not (v is int or v is float) or int(v) < 0 or int(v) >= total:
		return -1
	return int(v)


static func _num(d: Variant, clave: String, defecto: float, minimo: float, maximo: float) -> float:
	var v: Variant = d.get(clave, defecto) if d is Dictionary else defecto
	if not (v is int or v is float) or is_nan(float(v)) or is_inf(float(v)):
		return defecto
	return clampf(float(v), minimo, maximo)


static func _color(v: Variant, defecto: Color) -> Color:
	if not v is Array or v.size() < 3:
		return defecto
	for i in 3:
		if not (v[i] is int or v[i] is float) or is_nan(float(v[i])):
			return defecto
	return Color(clampf(v[0], 0.0, 1.0), clampf(v[1], 0.0, 1.0), clampf(v[2], 0.0, 1.0))


## Un material MToon a partir del que armó Godot desde el glTF (con su textura, color,
## transparencia y caras). `con_contorno` = false en calidad baja.
static func material(base: Material, p: Dictionary, con_contorno: bool, textura_sombra: Texture2D = null,
		textura_matcap: Texture2D = null) -> ShaderMaterial:
	var color := Color.WHITE
	var textura: Texture2D = null
	var emision := Color.BLACK
	var transparencia := "opaco"
	var corte := 0.5
	var dos_caras := false
	if base is BaseMaterial3D:
		var b := base as BaseMaterial3D
		color = b.albedo_color
		textura = b.albedo_texture
		if b.emission_enabled:
			emision = b.emission * b.emission_energy_multiplier
		if b.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR:
			transparencia = "corte"
			corte = b.alpha_scissor_threshold
		elif b.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
			transparencia = "mezcla"
		dos_caras = b.cull_mode == BaseMaterial3D.CULL_DISABLED
	var m := ShaderMaterial.new()
	m.resource_name = (base.resource_name if base else "") + " (MToon)"
	m.shader = _shader("%s|%s" % [transparencia, "dos" if dos_caras else "una"])
	m.set_shader_parameter("color", color)
	m.set_shader_parameter("con_textura", textura != null)
	if textura:
		m.set_shader_parameter("textura", textura)
	# La sombra es «el color base por este factor»: así sigue el dibujo de la textura.
	var s: Color = p["sombra"]
	m.set_shader_parameter("sombra", Vector3(_dividir(s.r, color.r), _dividir(s.g, color.g), _dividir(s.b, color.b)))
	m.set_shader_parameter("sombra_color", Vector3(s.r, s.g, s.b))
	m.set_shader_parameter("con_textura_sombra", textura_sombra != null)
	if textura_sombra:
		m.set_shader_parameter("textura_sombra", textura_sombra)
	m.set_shader_parameter("con_matcap", textura_matcap != null)
	if textura_matcap:
		m.set_shader_parameter("textura_matcap", textura_matcap)
		var mc: Color = p.get("matcap", Color.WHITE)
		m.set_shader_parameter("matcap", Vector3(mc.r, mc.g, mc.b))
	m.set_shader_parameter("toony", float(p["toony"]))
	m.set_shader_parameter("desplazamiento", float(p["desplazamiento"]))
	m.set_shader_parameter("borde", p["borde"])
	m.set_shader_parameter("borde_potencia", float(p["borde_potencia"]))
	m.set_shader_parameter("borde_elevar", float(p["borde_elevar"]))
	m.set_shader_parameter("emision", emision)
	m.set_shader_parameter("corte", corte)
	if con_contorno and str(p["contorno"]) != "":
		var c := ShaderMaterial.new()
		c.shader = _shader("contorno")
		c.set_shader_parameter("ancho", float(p["contorno_ancho"]))
		c.set_shader_parameter("en_pantalla", str(p["contorno"]) == "pantalla")
		c.set_shader_parameter("color", p["contorno_color"])
		m.next_pass = c
	return m


static func _dividir(a: float, b: float) -> float:
	return clampf(a / b, 0.0, 1.0) if b > 0.001 else a


static func _shader(variante: String) -> Shader:
	if _shaders.has(variante):
		return _shaders[variante]
	var s := Shader.new()
	if variante == "contorno":
		s.code = CONTORNO
	else:
		var partes := variante.split("|")
		var modos := ["cull_disabled" if partes[1] == "dos" else "cull_back", "specular_disabled"]
		var alfa := ""
		if partes[0] == "mezcla":
			modos.append("depth_draw_always")
			alfa = "ALPHA = c.a;"
		elif partes[0] == "corte":
			alfa = "ALPHA = c.a; ALPHA_SCISSOR_THRESHOLD = corte;"
		s.code = SOMBREADO.replace("{modos}", ", ".join(modos)).replace("{alfa}", alfa)
	_shaders[variante] = s
	return s


const SOMBREADO := """shader_type spatial;
render_mode {modos};

uniform vec4 color : source_color = vec4(1.0);
uniform bool con_textura = false;
uniform sampler2D textura : source_color, filter_linear_mipmap, repeat_enable;
uniform vec3 sombra = vec3(0.5);
uniform vec3 sombra_color = vec3(0.5);
uniform bool con_textura_sombra = false;
uniform sampler2D textura_sombra : source_color, filter_linear_mipmap, repeat_enable;
uniform bool con_matcap = false;
uniform sampler2D textura_matcap : source_color, filter_linear_mipmap;
uniform vec3 matcap = vec3(1.0);
uniform float toony = 0.9;
uniform float desplazamiento = 0.0;
uniform vec3 borde : source_color = vec3(0.0);
uniform float borde_potencia = 5.0;
uniform float borde_elevar = 0.0;
uniform vec3 emision : source_color = vec3(0.0);
uniform float corte = 0.5;

void fragment() {
	vec4 c = color;
	if (con_textura) {
		c *= texture(textura, UV);
	}
	ALBEDO = c.rgb;
	{alfa}
	ROUGHNESS = 1.0;
	float r = pow(clamp(1.0 - dot(NORMAL, VIEW) + borde_elevar, 0.0, 1.0), max(borde_potencia, 0.001));
	EMISSION = emision + borde * r;
	if (con_matcap) {
		// MatCap: la normal vista desde la cámara elige el punto de la «esfera» pintada.
		vec2 m = NORMAL.xy * 0.5 + 0.5;
		EMISSION += matcap * texture(textura_matcap, vec2(m.x, 1.0 - m.y)).rgb;
	}
}

void light() {
	// MToon: la luz pasa a sombra en una franja (más angosta cuanto más «toony»), y la
	// sombra es del color que eligió el autor, no negra.
	float n = dot(NORMAL, LIGHT) + desplazamiento;
	float luz = clamp((n - (-1.0 + toony)) / max((1.0 - toony) - (-1.0 + toony), 0.0001), 0.0, 1.0);
	luz *= ATTENUATION;
	vec3 s = sombra;
	if (con_textura_sombra) {
		// La sombra pintada por el autor, relativa al color base (ALBEDO la multiplica al final).
		s = clamp(sombra_color * texture(textura_sombra, UV).rgb / max(ALBEDO, vec3(0.001)), vec3(0.0), vec3(1.0));
	}
	DIFFUSE_LIGHT += mix(s, vec3(1.0), luz) * LIGHT_COLOR / PI;
}
"""

const CONTORNO := """shader_type spatial;
render_mode unshaded, cull_front, specular_disabled, shadows_disabled;

uniform float ancho = 0.005;
uniform bool en_pantalla = false;
uniform vec4 color : source_color = vec4(0.0, 0.0, 0.0, 1.0);

void vertex() {
	if (en_pantalla) {
		// Grosor parejo en la pantalla, se vea de cerca o de lejos.
		vec4 clip = PROJECTION_MATRIX * (MODELVIEW_MATRIX * vec4(VERTEX, 1.0));
		vec3 n = mat3(MODELVIEW_MATRIX) * NORMAL;
		vec2 hacia = (PROJECTION_MATRIX * vec4(n, 0.0)).xy;
		if (length(hacia) > 0.0001) {
			clip.xy += normalize(hacia) * ancho * clip.w * 2.0;
		}
		POSITION = clip;
	} else {
		// (Si el shader escribe POSITION en una rama, Godot la usa siempre: se calcula aquí también.)
		POSITION = PROJECTION_MATRIX * (MODELVIEW_MATRIX * vec4(VERTEX + NORMAL * ancho, 1.0));
	}
}

void fragment() {
	ALBEDO = color.rgb;
}
"""
