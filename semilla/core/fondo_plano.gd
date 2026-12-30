extends Node3D
## Fondo del dibujo plano (juego.dibujo = "plano"): tres capas de colinas detrás del plano
## del juego que se mueven más despacio que la cámara (paralaje), como en un juego 2D.
## Solo es visual: lo crea el mundo en el cliente.

const PERIODO := 120.0          # metros: las colinas se repiten cada tanto (sin costuras)
## [distancia detrás del plano, cuánto acompaña a la cámara (1 = no se mueve en pantalla), altura, color]
const CAPAS := [
	[70.0, 0.85, 11.0, 0.7],
	[50.0, 0.65, 7.0, 0.45],
	[32.0, 0.4, 4.0, 0.2],
]

var _capas: Array[MeshInstance3D] = []
var _factores: Array[float] = []


## horizonte: el color del cielo cerca del horizonte; tierra: el de las colinas cercanas.
static func crear(plano_z: float, suelo_y: float, horizonte: Color, tierra: Color) -> Node3D:
	var f: Node3D = load("res://core/fondo_plano.gd").new()
	f.name = "FondoPlano"
	f._armar(plano_z, suelo_y, horizonte, tierra)
	return f


func _armar(plano_z: float, suelo_y: float, horizonte: Color, tierra: Color) -> void:
	for i in CAPAS.size():
		var c: Array = CAPAS[i]
		var malla := MeshInstance3D.new()
		malla.mesh = _colinas(float(c[2]), i * 17.3, suelo_y)
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.albedo_color = tierra.lerp(horizonte, float(c[3]))   # lo lejano se funde con el cielo
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		m.disable_fog = true
		malla.material_override = m
		malla.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		malla.position.z = plano_z - float(c[0])
		malla.set_meta("plano", true)   # ya es plano: el mundo no lo convierte
		add_child(malla)
		_capas.append(malla)
		_factores.append(float(c[1]))


## Silueta de colinas (suma de senos con periodo PERIODO), tres periodos de ancho.
static func _colinas(alto: float, desfase: float, base: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var pasos := 180
	var ancho := PERIODO * 3.0
	var abajo := base - 40.0
	for i in pasos:
		var x0 := -ancho * 0.5 + ancho * i / pasos
		var x1 := -ancho * 0.5 + ancho * (i + 1) / pasos
		var y0 := base + _altura(x0, alto, desfase)
		var y1 := base + _altura(x1, alto, desfase)
		for v in [Vector3(x0, abajo, 0), Vector3(x0, y0, 0), Vector3(x1, y1, 0),
				Vector3(x0, abajo, 0), Vector3(x1, y1, 0), Vector3(x1, abajo, 0)]:
			st.set_normal(Vector3.BACK)
			st.add_vertex(v)
	return st.commit()


static func _altura(x: float, alto: float, desfase: float) -> float:
	var k := TAU / PERIODO
	return alto * (0.55 + 0.25 * sin(k * x + desfase) + 0.15 * sin(3.0 * k * x + desfase * 2.1) + 0.05 * sin(7.0 * k * x + desfase))


func _process(_delta: float) -> void:
	var camara := get_viewport().get_camera_3d()
	if camara == null:
		return
	var x := camara.global_position.x
	for i in _capas.size():
		# Acompaña a la cámara en una fracción; el resto se desliza (y se repite sin saltos).
		_capas[i].global_position.x = x - fposmod(x * (1.0 - _factores[i]), PERIODO)
