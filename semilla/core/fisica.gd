extends RefCounted
## Física general de las entidades (especificacion/fisica.md): lo mismo que servidor/cardinal/src/fisica.rs
## (Bloque, Cuerpo::mover_en y Cuerpo::paso_fisico), con las mismas cuentas en el mismo orden, para que
## los dos servidores muevan igual los cuerpos (casos en especificacion/casos_fisica.json).
##
## Todo con números de 64 bits (los Vector3 de Godot son de 32): un bloque es {cx, cy, cz, mx, my, mz, seno, coseno}
## y un cuerpo {px, py, pz, vx, vy, vz, radio, alto, en_suelo}.
## El terreno: null o {"datos": terreno del .seed, "alturas": PackedFloat32Array} (core/terreno.gd).

const Terreno = preload("res://core/terreno.gd")

const PASO := 1.0 / 30.0
const GRAVEDAD := 9.8
const MARGEN := 0.001
const AGARRE := 0.1


static func bloque(centro: Array, tamano: Array, giro_radianes: float) -> Dictionary:
	return {"cx": float(centro[0]), "cy": float(centro[1]), "cz": float(centro[2]),
		"mx": absf(float(tamano[0])) / 2.0, "my": absf(float(tamano[1])) / 2.0, "mz": absf(float(tamano[2])) / 2.0,
		"seno": sin(giro_radianes), "coseno": cos(giro_radianes)}


## Si el punto está bien adentro del bloque (5 cm de margen): para ver si alguien quedó atrapado.
static func contiene(b: Dictionary, x: float, y: float, z: float) -> bool:
	const MARGEN := 0.05
	var dx := x - float(b["cx"])
	var dz := z - float(b["cz"])
	var lx := dx * float(b["coseno"]) - dz * float(b["seno"])
	var lz := dx * float(b["seno"]) + dz * float(b["coseno"])
	return y > float(b["cy"]) - float(b["my"]) + MARGEN and y < float(b["cy"]) + float(b["my"]) - MARGEN \
		and absf(lx) < float(b["mx"]) - MARGEN and absf(lz) < float(b["mz"]) - MARGEN


static func cuerpo(pos: Array, radio: float, alto: float, vel := [0.0, 0.0, 0.0]) -> Dictionary:
	return {"px": float(pos[0]), "py": float(pos[1]), "pz": float(pos[2]),
		"vx": float(vel[0]), "vy": float(vel[1]), "vz": float(vel[2]), "radio": radio, "alto": alto, "en_suelo": false}


static func _signo(x: float, cero: float) -> float:
	return 1.0 if x > 0.0 else (-1.0 if x < 0.0 else cero)


## Cuánto hay que empujar un círculo (x, z, radio) para sacarlo del bloque en el plano, o [] si no lo toca.
static func _empuje(b: Dictionary, x: float, z: float, radio: float) -> Array:
	var dx: float = x - b["cx"]
	var dz: float = z - b["cz"]
	var s: float = b["seno"]
	var c: float = b["coseno"]
	var lx := dx * c - dz * s
	var lz := dx * s + dz * c
	var mx: float = b["mx"]
	var mz: float = b["mz"]
	var cx := clampf(lx, -mx, mx)
	var cz := clampf(lz, -mz, mz)
	var ddx := lx - cx
	var ddz := lz - cz
	var d2 := ddx * ddx + ddz * ddz
	if d2 >= radio * radio:
		return []
	var ex := 0.0
	var ez := 0.0
	if d2 > 1e-12:
		var d := sqrt(d2)
		ex = ddx / d * (radio - d)
		ez = ddz / d * (radio - d)
	else:
		var px := mx - absf(lx) + radio
		var pz := mz - absf(lz) + radio
		if px < pz:
			ex = px * _signo(lx, 1.0)
		else:
			ez = pz * _signo(lz, 1.0)
	return [ex * c + ez * s, -ex * s + ez * c]


## ¿El círculo cae sobre la superficie del bloque (en planta)?
static func _debajo(b: Dictionary, x: float, z: float, radio: float) -> bool:
	var dx: float = x - b["cx"]
	var dz: float = z - b["cz"]
	var s: float = b["seno"]
	var c: float = b["coseno"]
	var lx := dx * c - dz * s
	var lz := dx * s + dz * c
	var cx := clampf(lx, -b["mx"], b["mx"])
	var cz := clampf(lz, -b["mz"], b["mz"])
	var r := radio * 0.95
	return (lx - cx) * (lx - cx) + (lz - cz) * (lz - cz) < r * r


static func _altura(terreno: Variant, x: float, z: float) -> float:
	if terreno == null:
		return NAN
	return Terreno.altura_en(terreno["datos"], terreno["alturas"], x, z)


## Un paso de `dt` segundos con la velocidad actual (como Cuerpo::mover_en).
static func mover(c: Dictionary, dt: float, bloques: Array, terreno: Variant) -> void:
	var px: float = c["px"]
	var py: float = c["py"]
	var pz: float = c["pz"]
	var vx: float = c["vx"]
	var vy: float = c["vy"]
	var vz: float = c["vz"]
	var radio: float = c["radio"]
	var alto: float = c["alto"]
	# Vertical.
	var antes := py
	py += vy * dt
	var en_suelo := false
	for b in bloques:
		if not _debajo(b, px, pz, radio):
			continue
		var arriba: float = b["cy"] + b["my"]
		var abajo: float = b["cy"] - b["my"]
		if py < arriba and py + alto > abajo:
			if vy <= 0.0 and antes >= arriba - 0.25:
				py = arriba
				vy = 0.0
				en_suelo = true
			elif vy > 0.0 and antes + alto <= abajo + 0.25:
				py = abajo - alto - MARGEN
				vy = 0.0
		elif vy <= 0.0 and absf(py - arriba) <= AGARRE and antes >= arriba - MARGEN:
			py = arriba
			vy = maxf(vy, 0.0)
			en_suelo = true
	# Horizontal: se mueve y se empuja fuera de las paredes (se desliza).
	px += vx * dt
	pz += vz * dt
	for _vuelta in 3:
		var choco := false
		for b in bloques:
			var arriba: float = b["cy"] + b["my"]
			var abajo: float = b["cy"] - b["my"]
			if py >= arriba - 0.05 or py + alto <= abajo + 0.05:
				continue
			var e := _empuje(b, px, pz, radio)
			if not e.is_empty():
				px += e[0]
				pz += e[1]
				choco = true
		if not choco:
			break
	# El terreno: no se puede quedar debajo; al bajar una cuesta, los pies lo siguen.
	var h := _altura(terreno, px, pz)
	if not is_nan(h):
		if py < h:
			py = h
			vy = maxf(vy, 0.0)
			en_suelo = true
		elif vy <= 0.0 and py - h <= AGARRE + 0.15 and antes >= h - MARGEN - 0.5:
			py = h
			vy = 0.0
			en_suelo = true
	c["px"] = px
	c["py"] = py
	c["pz"] = pz
	c["vx"] = vx
	c["vy"] = vy
	c["vz"] = vz
	c["en_suelo"] = en_suelo


## Un paso de 1/30 s de un cuerpo con física (como Cuerpo::paso_fisico). Devuelve la fuerza del choque
## más fuerte (0 = no chocó). material: {gravedad, rebote, friccion}.
static func paso(c: Dictionary, material: Dictionary, bloques: Array, terreno: Variant) -> float:
	var rebote: float = material["rebote"]
	c["vy"] = float(c["vy"]) - GRAVEDAD * float(material["gravedad"]) * PASO
	var vx0: float = c["vx"]
	var vy0: float = c["vy"]
	var vz0: float = c["vz"]
	var rapidez := sqrt(vx0 * vx0 + vy0 * vy0 + vz0 * vz0) * PASO
	var trozos := clampf(ceilf(rapidez / maxf(c["radio"], 0.05)), 1.0, 8.0)
	var dt := PASO / trozos
	var choque := 0.0
	for _k in int(trozos):
		var vx: float = c["vx"]
		var vy: float = c["vy"]
		var vz: float = c["vz"]
		var px: float = c["px"]
		var pz: float = c["pz"]
		mover(c, dt, bloques, terreno)
		if c["en_suelo"] and vy < -1.0:
			c["vy"] = -vy * rebote
			choque = maxf(choque, -vy)
		var ex: float = (float(c["px"]) - px) - vx * dt
		var ez: float = (float(c["pz"]) - pz) - vz * dt
		var e := sqrt(ex * ex + ez * ez)
		if e > 1e-9:
			var nx := ex / e
			var nz := ez / e
			var vn := vx * nx + vz * nz
			if vn < 0.0:
				c["vx"] = vx - (1.0 + rebote) * vn * nx
				c["vz"] = vz - (1.0 + rebote) * vn * nz
				choque = maxf(choque, -vn)
	if c["en_suelo"]:
		var k := maxf(1.0 - float(material["friccion"]) * 4.0 * PASO, 0.0)
		var wx: float = float(c["vx"]) * k
		var wz: float = float(c["vz"]) * k
		if sqrt(wx * wx + wz * wz) < 0.05:
			wx = 0.0
			wz = 0.0
		c["vx"] = wx
		c["vz"] = wz
	return choque


## ¿Apoyado y quieto? (deja de simularse hasta que algo lo despierte).
static func dormido(c: Dictionary) -> bool:
	return c["en_suelo"] and float(c["vx"]) == 0.0 and float(c["vz"]) == 0.0 and absf(c["vy"]) < 1e-9


## Los bloques que chocan, sacados de la escena: las cajas (BoxShape3D) activas de los StaticBody3D
## bajo esas raíces (bloques, modelos sólidos y entidades sólidas), como `mundo.bloques` en Rust.
static func bloques_de(raices: Array) -> Array:
	var lista := []
	for raiz in raices:
		if raiz != null and is_instance_valid(raiz):
			_juntar(raiz, lista)
	return lista


static func _juntar(nodo: Node, lista: Array) -> void:
	for h in nodo.get_children():
		if h is CollisionShape3D and h.shape is BoxShape3D and not h.disabled and h.get_parent() is StaticBody3D \
				and (h.get_parent() as StaticBody3D).collision_layer != 0 and h.is_inside_tree():
			var t: Transform3D = h.global_transform
			var tam: Vector3 = (h.shape as BoxShape3D).size * t.basis.get_scale()
			lista.append(bloque([t.origin.x, t.origin.y, t.origin.z], [tam.x, tam.y, tam.z], t.basis.get_euler().y))
		_juntar(h, lista)
