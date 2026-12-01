extends Node3D
## Flechas 3D (como el «gizmo» de Unity) sobre lo seleccionado:
##   mover   — flechas X (rojo), Y (verde), Z (azul)
##   girar   — anillo amarillo (giro alrededor del eje vertical)
##   escalar — asas con cubos por eje y un cubo central (todo parejo)
## Se dibujan por encima de todo y con el mismo tamaño en pantalla. Mientras se
## arrastra solo se calcula el valor nuevo; el editor lo aplica al soltar (un solo
## paso para deshacer).

const COLORES := [Color(0.95, 0.3, 0.3), Color(0.4, 0.9, 0.35), Color(0.35, 0.55, 1.0)]
const COLOR_ANILLO := Color(1.0, 0.85, 0.2)
const LARGO := 1.0          # largo de una flecha (antes de la escala de pantalla)
const TOLERANCIA := 0.09    # qué tan cerca hay que apuntar (en unidades del gizmo)
const PASO_MOVER := 0.25
const PASO_GIRO := 15.0

var modo := "mover"   # "mover", "girar" o "escalar"
## Ejes que valen para lo seleccionado en cada modo (lo decide el editor).
var puede_girar := true
var puede_escalar := true
var escala_por_eje := true  # bloques: tamaño por eje; modelos: escala pareja

var _partes := {}           # asa -> [MeshInstance3D, material, color]
var _activa := ""           # asa bajo el ratón o que se arrastra: "x", "y", "z", "anillo", "centro"
var _arrastre := {}
var _tam_pantalla := 1.0


func _ready() -> void:
	visible = false
	for i in 3:
		var eje: String = ["x", "y", "z"][i]
		var direccion: Vector3 = [Vector3.RIGHT, Vector3.UP, Vector3.BACK][i]
		_asa(eje, _flecha(false), COLORES[i], direccion)
		_asa(eje + "_escala", _flecha(true), COLORES[i], direccion)
	var anillo := TorusMesh.new()
	anillo.inner_radius = 0.9
	anillo.outer_radius = 1.0
	anillo.rings = 48
	_asa("anillo", anillo, COLOR_ANILLO, Vector3.UP)
	var centro := BoxMesh.new()
	centro.size = Vector3.ONE * 0.18
	_asa("centro", centro, Color(0.9, 0.9, 0.9), Vector3.UP)
	_mostrar_modo()


## Una flecha (cilindro + cono) o un asa de tamaño (cilindro + cubo) a lo largo de +Y.
func _flecha(con_cubo: bool) -> ArrayMesh:
	var malla := ArrayMesh.new()
	var palo := CylinderMesh.new()
	palo.top_radius = 0.03
	palo.bottom_radius = 0.03
	palo.height = LARGO * 0.8
	var punta: PrimitiveMesh
	if con_cubo:
		punta = BoxMesh.new()
		(punta as BoxMesh).size = Vector3.ONE * 0.12
	else:
		punta = CylinderMesh.new()
		(punta as CylinderMesh).top_radius = 0.0
		(punta as CylinderMesh).bottom_radius = 0.09
		(punta as CylinderMesh).height = 0.22
	var st := SurfaceTool.new()
	st.append_from(palo, 0, Transform3D(Basis(), Vector3(0, LARGO * 0.4, 0)))
	st.append_from(punta, 0, Transform3D(Basis(), Vector3(0, LARGO * 0.88, 0)))
	return st.commit(malla)


func _asa(nombre: String, malla: Mesh, color: Color, direccion: Vector3) -> void:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.no_depth_test = true
	material.render_priority = 10
	material.albedo_color = color
	var instancia := MeshInstance3D.new()
	instancia.mesh = malla
	instancia.material_override = material
	instancia.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Las flechas se hacen a lo largo de +Y: se giran hacia su eje.
	if direccion == Vector3.RIGHT:
		instancia.rotation_degrees.z = -90.0
	elif direccion == Vector3.BACK:
		instancia.rotation_degrees.x = 90.0
	add_child(instancia)
	_partes[nombre] = [instancia, material, color]


func poner_modo(nuevo: String) -> void:
	modo = nuevo
	_mostrar_modo()


func _mostrar_modo() -> void:
	for nombre in _partes:
		var se_ve := false
		match modo:
			"mover": se_ve = nombre in ["x", "y", "z"]
			"girar": se_ve = nombre == "anillo" and puede_girar
			"escalar": se_ve = puede_escalar and (nombre == "centro" or (escala_por_eje and nombre.ends_with("_escala")))
		_partes[nombre][0].visible = se_ve


## Pone el gizmo sobre lo seleccionado. `giro`: el de lo seleccionado (las asas de
## tamaño de un bloque girado siguen sus propios ejes).
func colocar(posicion: Vector3, giro: float, camara: Camera3D) -> void:
	position = posicion
	rotation_degrees = Vector3(0.0, giro if modo == "escalar" else 0.0, 0.0)
	_tam_pantalla = maxf(0.2, camara.global_position.distance_to(posicion) * 0.2)
	scale = Vector3.ONE * _tam_pantalla
	_mostrar_modo()


func arrastrando() -> bool:
	return not _arrastre.is_empty()


## ¿Qué asa está bajo el rayo del ratón? ("" si ninguna). La ilumina.
func asa_bajo(origen: Vector3, direccion: Vector3) -> String:
	if not visible:
		return ""
	var mejor := ""
	var menor := INF
	for nombre in _partes:
		if not _partes[nombre][0].visible:
			continue
		var d := _distancia_a_asa(nombre, origen, direccion)
		if d < TOLERANCIA * _tam_pantalla * 1.8 and d < menor:
			menor = d
			mejor = nombre
	_iluminar(mejor)
	return mejor


func _iluminar(nombre: String) -> void:
	_activa = nombre
	for n in _partes:
		var c: Color = _partes[n][2]
		_partes[n][1].albedo_color = c.lightened(0.55) if n == nombre else c


func _eje_mundo(nombre: String) -> Vector3:
	var eje: String = nombre.trim_suffix("_escala")
	var local: Vector3 = {"x": Vector3.RIGHT, "y": Vector3.UP, "z": Vector3.BACK}.get(eje, Vector3.UP)
	return (global_transform.basis.orthonormalized() * local).normalized()


func _distancia_a_asa(nombre: String, origen: Vector3, direccion: Vector3) -> float:
	if nombre == "anillo":
		var p: Variant = Plane(Vector3.UP, global_position.y).intersects_ray(origen, direccion)
		if p == null:
			return INF
		return absf((p as Vector3).distance_to(global_position) - 0.96 * _tam_pantalla)
	if nombre == "centro":
		return _distancia_punto_rayo(global_position, origen, direccion)
	var eje := _eje_mundo(nombre)
	var t := _parametro_en_eje(eje, origen, direccion)
	if t < 0.1 * _tam_pantalla or t > LARGO * _tam_pantalla:
		return INF
	return _distancia_punto_rayo(global_position + eje * t, origen, direccion)


static func _distancia_punto_rayo(punto: Vector3, origen: Vector3, direccion: Vector3) -> float:
	var t := maxf(0.0, (punto - origen).dot(direccion))
	return punto.distance_to(origen + direccion * t)


## Dónde cae el rayo sobre la recta del eje (distancia desde el centro).
func _parametro_en_eje(eje: Vector3, origen: Vector3, direccion: Vector3) -> float:
	var w := global_position - origen
	var b := eje.dot(direccion)
	var d := eje.dot(w)
	var e := direccion.dot(w)
	var denominador := 1.0 - b * b
	if absf(denominador) < 0.0001:
		return 0.0
	return (b * e - d) / denominador


## Empieza a arrastrar el asa `nombre`. `valores`: {pos, giro, tam, escala} de lo seleccionado.
func empezar(nombre: String, valores: Dictionary, origen: Vector3, direccion: Vector3) -> void:
	_arrastre = valores.duplicate(true)
	_arrastre["asa"] = nombre
	_arrastre["centro"] = global_position
	_arrastre["tam_pantalla"] = _tam_pantalla
	if nombre == "anillo":
		_arrastre["angulo"] = _angulo(origen, direccion)
	elif nombre == "centro":
		_arrastre["normal"] = direccion
		_arrastre["t"] = _proyeccion_pantalla(origen, direccion)
	else:
		_arrastre["eje"] = _eje_mundo(nombre)
		_arrastre["t"] = _parametro_en_eje(_arrastre["eje"], origen, direccion)
	_iluminar(nombre)


## Mientras se arrastra: los valores nuevos {pos, giro, tam, escala} (solo los que cambian).
func mover(origen: Vector3, direccion: Vector3, fino: bool) -> Dictionary:
	if _arrastre.is_empty():
		return {}
	var a := _arrastre
	var nombre: String = a["asa"]
	if nombre == "anillo":
		var delta := rad_to_deg(_angulo(origen, direccion) - float(a["angulo"]))
		var paso := 1.0 if fino else PASO_GIRO
		return {"giro": fposmod(snappedf(float(a["giro"]) + delta, paso), 360.0)}
	if nombre == "centro":
		# Arrastrar hacia arriba o a la derecha agranda; hacia abajo o la izquierda achica.
		var factor := maxf(0.05, 1.0 + (_proyeccion_pantalla(origen, direccion) - float(a["t"])) / (2.0 * float(a["tam_pantalla"])))
		return _escalar_parejo(a, factor, fino)
	var eje: Vector3 = a["eje"]
	var distancia := _parametro_en_eje_desde(eje, a["centro"], origen, direccion) - float(a["t"])
	if modo == "mover" or not nombre.ends_with("_escala"):
		var paso := 0.05 if fino else PASO_MOVER
		var nueva: Vector3 = a["pos"] + eje * snappedf(distancia, paso)
		return {"pos": nueva}
	# Tamaño por eje (bloques): crece a los dos lados, el centro no se mueve.
	var tam: Vector3 = a["tam"]
	var i := ["x_escala", "y_escala", "z_escala"].find(nombre)
	var paso_tam := 0.05 if fino else PASO_MOVER
	tam[i] = maxf(paso_tam, snappedf(tam[i] + 2.0 * distancia, paso_tam))
	return {"tam": tam}


func _escalar_parejo(a: Dictionary, factor: float, fino: bool) -> Dictionary:
	if a.has("tam") and escala_por_eje:
		var paso := 0.05 if fino else PASO_MOVER
		var tam: Vector3 = a["tam"] * factor
		return {"tam": Vector3(maxf(paso, snappedf(tam.x, paso)), maxf(paso, snappedf(tam.y, paso)), maxf(paso, snappedf(tam.z, paso)))}
	return {"escala": clampf(snappedf(float(a.get("escala", 1.0)) * factor, 0.05), 0.05, 100.0)}


func soltar() -> void:
	_arrastre = {}
	_iluminar("")


func _parametro_en_eje_desde(eje: Vector3, centro: Vector3, origen: Vector3, direccion: Vector3) -> float:
	var w := centro - origen
	var b := eje.dot(direccion)
	var denominador := 1.0 - b * b
	if absf(denominador) < 0.0001:
		return float(_arrastre.get("t", 0.0))
	return (b * direccion.dot(w) - eje.dot(w)) / denominador


func _angulo(origen: Vector3, direccion: Vector3) -> float:
	var centro: Vector3 = _arrastre.get("centro", global_position)
	var p: Variant = Plane(Vector3.UP, centro.y).intersects_ray(origen, direccion)
	if p == null:
		return float(_arrastre.get("angulo", 0.0))
	var v: Vector3 = (p as Vector3) - centro
	return atan2(v.x, v.z)


## Para el cubo central: cuánto se movió el ratón «hacia arriba a la derecha»,
## medido en un plano que mira a la cámara.
func _proyeccion_pantalla(origen: Vector3, direccion: Vector3) -> float:
	var centro: Vector3 = _arrastre.get("centro", global_position)
	var mira: Vector3 = _arrastre.get("normal", direccion)
	var plano := Plane(-mira, centro)
	var p: Variant = plano.intersects_ray(origen, direccion)
	if p == null:
		return 0.0
	var derecha := mira.cross(Vector3.UP).normalized()
	if derecha == Vector3.ZERO:
		derecha = Vector3.RIGHT
	var arriba := derecha.cross(mira).normalized()
	var v: Vector3 = (p as Vector3) - centro
	return v.dot(derecha) + v.dot(arriba)
