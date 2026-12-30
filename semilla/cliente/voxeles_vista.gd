extends Node3D
## La vista de un mundo de cubos en el cliente (especificacion/voxeles.md): arma los trozos cerca del
## jugador (unos pocos por cuadro, del más cercano al más lejano), suelta los lejanos, y con las teclas
## romper (Q), poner (F) y material (R) le pide al servidor cambiar el cubo que mira la cámara.

const VoxelesMalla = preload("res://core/voxeles_malla.gd")
const Controles = preload("res://cliente/controles.gd")

const RADIO_TROZOS := 4       # trozos alrededor del jugador (en el plano)
const POR_CUADRO := 2
const ALCANCE := 6.0

var voxeles: RefCounted
var jugador_local: Callable    # -> Node (el jugador de este cliente) o null
var _trozos := {}              # Vector3i -> MeshInstance3D
var _material: StandardMaterial3D
var _indice_material := 0
var con_choque := false        # predicción en el cliente: los trozos cercanos también chocan


func preparar(v: RefCounted, local: Callable) -> void:
	name = "VoxelesVista"
	voxeles = v
	jugador_local = local
	_material = StandardMaterial3D.new()
	_material.vertex_color_use_as_albedo = true
	_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	_material.roughness = 0.95


func _ready() -> void:
	add_to_group("voxeles_vista")


func _process(_delta: float) -> void:
	var j: Node = jugador_local.call()
	if j == null or voxeles == null:
		return
	var p: Vector3 = j.position
	var centro := VoxelesMalla.trozo_de(voxeles.celda(p.x, p.y, p.z))
	var faltan := []
	for dx in range(-RADIO_TROZOS, RADIO_TROZOS + 1):
		for dz in range(-RADIO_TROZOS, RADIO_TROZOS + 1):
			if dx * dx + dz * dz > RADIO_TROZOS * RADIO_TROZOS:
				continue
			for ty in voxeles.tam.y / 16:
				var t := Vector3i(centro.x + dx, ty, centro.z + dz)
				if t.x < 0 or t.z < 0 or t.x * 16 >= voxeles.tam.x or t.z * 16 >= voxeles.tam.z or _trozos.has(t):
					continue
				faltan.append(t)
	faltan.sort_custom(func(a: Vector3i, b: Vector3i) -> bool:
		return (a - centro).length_squared() < (b - centro).length_squared())
	for t in faltan.slice(0, POR_CUADRO):
		_armar(t)
	for t in _trozos.keys():
		var d: Vector3i = t - centro
		if d.x * d.x + d.z * d.z > (RADIO_TROZOS + 2) * (RADIO_TROZOS + 2):
			_trozos[t].queue_free()
			_trozos.erase(t)


func _armar(t: Vector3i) -> void:
	var caras := VoxelesMalla.caras(voxeles, t)
	var malla := MeshInstance3D.new()
	malla.position = Vector3(voxeles.origen + t * 16)
	var vertices: PackedVector3Array = caras["vertices"]
	if not vertices.is_empty():
		var arreglos := []
		arreglos.resize(Mesh.ARRAY_MAX)
		arreglos[Mesh.ARRAY_VERTEX] = vertices
		arreglos[Mesh.ARRAY_NORMAL] = caras["normales"]
		arreglos[Mesh.ARRAY_COLOR] = caras["colores"]
		var m := ArrayMesh.new()
		m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arreglos)
		m.surface_set_material(0, _material)
		malla.mesh = m
		if con_choque:
			var cuerpo := StaticBody3D.new()
			var forma := ConcavePolygonShape3D.new()
			forma.backface_collision = true
			forma.set_faces(vertices)
			var colision := CollisionShape3D.new()
			colision.shape = forma
			cuerpo.add_child(colision)
			malla.add_child(cuerpo)
	add_child(malla)
	_trozos[t] = malla


## Un cubo cambió: se rehace su trozo (y el vecino si está en el borde).
func actualizar(pos: Vector3i) -> void:
	var t := VoxelesMalla.trozo_de(pos)
	var trozos := {t: true}
	for eje in 3:
		var local := pos[eje] - t[eje] * 16
		if local == 0 or local == 15:
			var d := Vector3i.ZERO
			d[eje] = -1 if local == 0 else 1
			trozos[t + d] = true
	for k in trozos:
		if _trozos.has(k):
			_trozos[k].queue_free()
			_trozos.erase(k)
			_armar(k)


func _unhandled_input(event: InputEvent) -> void:
	for accion in ["material", "romper", "poner"]:
		if Controles.es(event, accion):
			hacer(accion)
			return


## Romper, poner o cambiar el material (de cualquier fuente de la capa de entrada, S30).
func hacer(accion: String) -> void:
	if voxeles == null or not voxeles.editable:
		return
	var j: Node = jugador_local.call()
	if j == null:
		return
	if accion == "material":
		if voxeles.colocables.is_empty():
			return
		_indice_material = (_indice_material + 1) % voxeles.colocables.size()
		var m: int = voxeles.colocables[_indice_material]
		get_parent().mostrar_mensaje("Pones: %s" % voxeles.materiales[m]["nombre"])
	elif accion == "romper" or accion == "poner":
		var golpe := mirar()
		if golpe.is_empty():
			return
		var ojo: Vector3 = j.position + Vector3(0.0, 1.6, 0.0)
		if accion == "romper":
			if ojo.distance_to(voxeles.centro(golpe["cubo"].x, golpe["cubo"].y, golpe["cubo"].z)) <= ALCANCE:
				j.pedir_voxel.rpc_id(1, Vector3(golpe["cubo"]), 0)
		elif not voxeles.colocables.is_empty():
			var p: Vector3i = golpe["antes"]
			if ojo.distance_to(voxeles.centro(p.x, p.y, p.z)) <= ALCANCE:
				j.pedir_voxel.rpc_id(1, Vector3(p), voxeles.colocables[_indice_material % voxeles.colocables.size()])


## El primer cubo lleno en el centro de la cámara (hasta 30 m): {cubo, antes} (antes = el cubo de aire
## por el que se llegó, donde se pondría otro), o {} si no hay.
func mirar() -> Dictionary:
	var camara := get_viewport().get_camera_3d()
	if camara == null:
		return {}
	var origen := camara.global_position
	var dir := -camara.global_basis.z
	return rayo(origen, dir, 30.0)


## Recorre la rejilla de cubos desde `origen` en la dirección `dir` (DDA).
func rayo(origen: Vector3, dir: Vector3, largo: float) -> Dictionary:
	var c: Vector3i = voxeles.celda(origen.x, origen.y, origen.z)
	var paso := Vector3i(signi(int(signf(dir.x))), signi(int(signf(dir.y))), signi(int(signf(dir.z))))
	var o := Vector3(voxeles.origen)
	var siguiente := Vector3.ZERO
	var delta := Vector3.ZERO
	for eje in 3:
		if dir[eje] == 0.0:
			siguiente[eje] = INF
			delta[eje] = INF
		else:
			var borde := o[eje] + c[eje] + (1.0 if dir[eje] > 0.0 else 0.0)
			siguiente[eje] = (borde - origen[eje]) / dir[eje]
			delta[eje] = absf(1.0 / dir[eje])
	var antes := c
	var t := 0.0
	while t <= largo:
		if voxeles.dentro(c.x, c.y, c.z) and voxeles.material(c.x, c.y, c.z) != 0:
			return {"cubo": c, "antes": antes}
		antes = c
		var eje := 0
		if siguiente.y < siguiente[eje]:
			eje = 1
		if siguiente.z < siguiente[eje]:
			eje = 2
		t = siguiente[eje]
		siguiente[eje] += delta[eje]
		c[eje] += paso[eje]
	return {}
