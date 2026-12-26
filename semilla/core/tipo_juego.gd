extends RefCounted
## Tipo de juego de un mundo (sección "juego" del .seed) y mecánicas de zona de los bloques
## ("mecanica" en un bloque). Ver especificacion/mundo.md, «Tipo de juego y mecánicas».
##
## Este archivo es la única fuente de la física «de reglas» en Godot; el Cardinal en Rust
## (servidor/cardinal/src/tipo_juego.rs) hace exactamente las mismas cuentas, así un
## mundo se juega igual en los dos servidores.
##
##   "juego": {
##     "vista":  "3d" | "2.5d" | "2d"            2D: solo se mueve a izquierda/derecha y salta
##     "camara": "tercera_persona" | "primera_persona" | "isometrica" | "cenital" | "lateral"
##     "mapa":   {"tipo": "abierto" | "cerrado", "tamano": [x, z]}   cerrado: muros invisibles
##     "modo":   "un_jugador" | "cooperativo" | "mmorpg" | "jcj"      jcj: jugadores se atacan
##     "max_jugadores": N                         (por defecto según el modo)
##     "fisica": {"gravedad": 9.8, "doble_salto": false, "control_aire": 1.0}
##     "luz":    {"ciclo": false, "duracion": 600, "hora": 12}       día y noche
##     "dibujo": "normal" | "plano"              plano: colores planos con contorno, cámara
##                                               ortográfica y fondo con paralaje (pensado para 2D)
##   }

const VISTAS := ["3d", "2.5d", "2d"]
const CAMARAS := ["tercera_persona", "primera_persona", "isometrica", "cenital", "lateral"]
const MAPAS := ["abierto", "cerrado"]
const DIBUJOS := ["normal", "plano"]
const MODOS := ["un_jugador", "cooperativo", "mmorpg", "jcj"]
const MAX_POR_MODO := {"un_jugador": 1, "cooperativo": 8, "mmorpg": 200, "jcj": 32}
const GRAVEDAD := 9.8
const RADIO_INTERES := 80.0
## Nombres para mostrar (asistente «Crear desde cero» y pestaña «Tipo de juego» del editor).
const NOMBRES := {
	"3d": "3D: te mueves en todas las direcciones", "2.5d": "2.5D: mundo 3D visto desde arriba en diagonal",
	"2d": "2D: de lado, como un juego de plataformas",
	"tercera_persona": "Tercera persona (detrás del personaje)", "primera_persona": "Primera persona (desde sus ojos)",
	"isometrica": "Isométrica (fija, en diagonal)", "cenital": "Cenital (desde arriba)", "lateral": "Lateral (de lado)",
	"abierto": "Abierto: sin muros (si te caes, reapareces)", "cerrado": "Cerrado: muros invisibles en el borde",
	"un_jugador": "Un jugador", "cooperativo": "Cooperativo (hasta 8, contra los enemigos)",
	"mmorpg": "MMORPG (muchos jugadores a la vez)", "jcj": "Jugador contra jugador (JcJ)",
	"normal": "Normal (luz y sombras)", "plano": "Plano (dibujo animado: colores planos y contorno)",
}

## Mecánicas de zona. "solida": se choca con ella (las demás se atraviesan).
## Parámetros con su valor por defecto y su rango permitido.
const MECANICAS := {
	"agua": {"nombre": "Agua", "solida": false, "color": "#3a8fd9",
		"ayuda": "Se nada: cae despacio, salto para subir, se avanza más lento."},
	"lava": {"nombre": "Lava", "solida": false, "color": "#ff5a1f", "danio": [12.0, 0.0, 1000.0],
		"ayuda": "Como el agua, pero quita vida cada segundo."},
	"hielo": {"nombre": "Hielo", "solida": true, "color": "#bfe6ff",
		"ayuda": "Resbala: cuesta frenar y cambiar de dirección."},
	"trampolin": {"nombre": "Trampolín", "solida": true, "color": "#e04ab0", "fuerza": [14.0, 1.0, 60.0],
		"ayuda": "Al caer encima, rebota hacia arriba."},
	"viento": {"nombre": "Viento", "solida": false, "color": "#dfe8f0", "empuje": [[0.0, 14.0, 0.0], -60.0, 60.0],
		"ayuda": "Empuja: hacia arriba (corriente) o hacia un lado."},
	"gravedad": {"nombre": "Gravedad", "solida": false, "color": "#9a6ad9", "factor": [0.25, -2.0, 4.0],
		"ayuda": "Cambia la gravedad dentro (0.25 = luna, 2 = pesada, negativa = hacia arriba)."},
	"escalera": {"nombre": "Escalera", "solida": false, "color": "#a0723f",
		"ayuda": "Se trepa con salto o avanzando; sin pulsar, se baja despacio."},
	"curacion": {"nombre": "Curación", "solida": false, "color": "#5fe08a", "cura": [10.0, 0.0, 1000.0],
		"ayuda": "Recupera vida cada segundo (zona segura)."},
}

# Números de la física de zonas (los mismos en Rust).
const FLUIDO_GRAVEDAD := 0.25
const FLUIDO_HUNDIRSE := -2.5
const FLUIDO_NADAR := 3.5
const FLUIDO_VELOCIDAD := 0.55
const HIELO_AGARRE := 1.5
const ESCALERA_SUBIR := 3.0
const ESCALERA_BAJAR := -1.0
const AIRE_AGARRE := 12.0


## La sección "juego" completa, con los valores por defecto puestos.
static func leer(d: Dictionary) -> Dictionary:
	var j: Dictionary = d.get("juego", {}) if d.get("juego") is Dictionary else {}
	var vista := str(j.get("vista", "3d"))
	if not vista in VISTAS:
		vista = "3d"
	var camara_defecto: String = {"3d": "tercera_persona", "2.5d": "isometrica", "2d": "lateral"}[vista]
	var camara := str(j.get("camara", camara_defecto))
	if not camara in CAMARAS or (vista == "2d" and camara != "lateral"):
		camara = camara_defecto
	var mapa: Dictionary = j.get("mapa", {}) if j.get("mapa") is Dictionary else {}
	var tamano := Vector2(200, 200)
	if mapa.get("tamano") is Array and mapa["tamano"].size() == 2:
		tamano = Vector2(clampf(float(mapa["tamano"][0]), 4.0, 4000.0), clampf(float(mapa["tamano"][1]), 4.0, 4000.0))
	var modo := str(j.get("modo", "mmorpg"))
	if not modo in MODOS:
		modo = "mmorpg"
	var fisica: Dictionary = j.get("fisica", {}) if j.get("fisica") is Dictionary else {}
	var luz: Dictionary = j.get("luz", {}) if j.get("luz") is Dictionary else {}
	return {
		"vista": vista,
		"camara": camara,
		"dibujo": str(j.get("dibujo", "normal")) if str(j.get("dibujo", "normal")) in DIBUJOS else "normal",
		"mapa": str(mapa.get("tipo", "abierto")) if str(mapa.get("tipo", "abierto")) in MAPAS else "abierto",
		"tamano": tamano,
		"centro": Vector2(float(_n(mapa, "centro", [0, 0])[0]), float(_n(mapa, "centro", [0, 0])[1])),
		"modo": modo,
		# 2D: el plano en el que todos se mueven (la z del punto de aparición).
		"plano_z": float(d["aparicion"]["centro"][2]) if d.get("aparicion") is Dictionary and d["aparicion"].get("centro") is Array and d["aparicion"]["centro"].size() == 3 else 0.0,
		"max_jugadores": clampi(int(j.get("max_jugadores", MAX_POR_MODO[modo])), 1, 500),
		"jcj": modo == "jcj",
		"prediccion": j.get("prediccion", false) == true,
		# Interés por zonas: cada jugador recibe solo lo que está a menos de esto (0 = todo).
		"interes": 0.0 if float(j.get("interes", RADIO_INTERES)) <= 0.0 else clampf(float(j.get("interes", RADIO_INTERES)), 10.0, 2000.0),
		"gravedad": clampf(float(fisica.get("gravedad", GRAVEDAD)), 0.5, 40.0),
		"doble_salto": bool(fisica.get("doble_salto", false)),
		"control_aire": clampf(float(fisica.get("control_aire", 1.0)), 0.0, 1.0),
		"ciclo": bool(luz.get("ciclo", false)),
		"duracion": clampf(float(luz.get("duracion", 600.0)), 30.0, 86400.0),
		"hora": fmod(maxf(0.0, float(luz.get("hora", 12.0))), 24.0),
	}


static func _n(d: Dictionary, clave: String, defecto: Array) -> Array:
	var v: Variant = d.get(clave)
	return v if v is Array and v.size() == 2 and (v[0] is float or v[0] is int) and (v[1] is float or v[1] is int) else defecto


## "" si la sección "juego" y las mecánicas de los bloques son válidas.
static func validar(d: Dictionary) -> String:
	if d.has("juego"):
		var j: Variant = d["juego"]
		if not j is Dictionary:
			return "'juego' debe ser un objeto { }"
		for par in [["vista", VISTAS], ["camara", CAMARAS], ["modo", MODOS], ["dibujo", DIBUJOS]]:
			if j.has(par[0]) and not str(j[par[0]]) in par[1]:
				return "juego: '%s' debe ser uno de %s" % [par[0], ", ".join(par[1])]
		if j.has("mapa"):
			if not j["mapa"] is Dictionary:
				return "juego: 'mapa' debe ser un objeto { }"
			if j["mapa"].has("tipo") and not str(j["mapa"]["tipo"]) in MAPAS:
				return "juego: el mapa debe ser 'abierto' o 'cerrado'"
			var t: Variant = j["mapa"].get("tamano", [200, 200])
			if not t is Array or t.size() != 2 or not (t[0] is float or t[0] is int) or not (t[1] is float or t[1] is int):
				return "juego: 'tamano' del mapa debe ser [ancho, largo]"
		for seccion in ["fisica", "luz"]:
			if j.has(seccion) and not j[seccion] is Dictionary:
				return "juego: '%s' debe ser un objeto { }" % seccion
		if j.has("prediccion") and not j["prediccion"] is bool:
			return "juego: 'prediccion' debe ser true o false"
		if j.has("interes"):
			var r: Variant = j["interes"]
			if not (r is float or r is int) or (float(r) != 0.0 and (float(r) < 10.0 or float(r) > 2000.0)):
				return "juego: 'interes' debe ser 0 (todo) o de 10 a 2000 metros"
		if j.get("fisica") is Dictionary and j["fisica"].has("gravedad"):
			var g: Variant = j["fisica"]["gravedad"]
			if not (g is float or g is int) or float(g) < 0.5 or float(g) > 40.0:
				return "juego: la gravedad debe estar entre 0.5 y 40"
	var bloques: Variant = d.get("bloques", [])
	if bloques is Array:
		for i in bloques.size():
			var b: Variant = bloques[i]
			if b is Dictionary and b.has("mecanica"):
				var m := str(b["mecanica"])
				if not MECANICAS.has(m):
					return "el bloque %d tiene una mecánica desconocida '%s' (hay: %s)" % [i, m, ", ".join(MECANICAS.keys())]
				var def: Dictionary = MECANICAS[m]
				for p in def:
					if def[p] is Array and b.has(p):
						var rango: Array = def[p]
						var valores: Array = b[p] if b[p] is Array else [b[p]]
						if valores.size() != (rango[0].size() if rango[0] is Array else 1):
							return "el bloque %d: '%s' tiene la forma equivocada" % [i, p]
						for v in valores:
							if not (v is float or v is int) or float(v) < rango[1] or float(v) > rango[2]:
								return "el bloque %d: '%s' debe estar entre %s y %s" % [i, p, rango[1], rango[2]]
	return ""


## Si el bloque se choca (los volúmenes como el agua o el viento se atraviesan).
static func es_solido(b: Dictionary) -> bool:
	var m := str(b.get("mecanica", ""))
	return m == "" or not MECANICAS.has(m) or bool(MECANICAS[m]["solida"])


## Valor de un parámetro de mecánica del bloque (o el de por defecto).
static func parametro(b: Dictionary, nombre: String) -> Variant:
	var def: Array = MECANICAS[str(b["mecanica"])][nombre]
	var v: Variant = b.get(nombre, def[0])
	if def[0] is Array:
		return Vector3(float(v[0]), float(v[1]), float(v[2]))
	return clampf(float(v), def[1], def[2])


## Las zonas del mundo: [{mecanica, centro, medio, seno, coseno, bloque}] de los bloques con mecánica.
static func zonas(d: Dictionary) -> Array:
	var lista := []
	for b in d.get("bloques", []):
		if b is Dictionary and MECANICAS.has(str(b.get("mecanica", ""))):
			var giro := deg_to_rad(float(b.get("giro", 0.0)))
			var p: Array = b["pos"]
			var t: Array = b["tam"]
			lista.append({"mecanica": str(b["mecanica"]), "id": str(b.get("id", "")), "activo": true,
				"centro": Vector3(float(p[0]), float(p[1]), float(p[2])),
				"medio": Vector3(absf(float(t[0])), absf(float(t[1])), absf(float(t[2]))) * 0.5,
				"seno": sin(giro), "coseno": cos(giro), "bloque": b})
	return lista


## Si el punto está dentro de la caja de la zona (girada en Y), con un margen.
static func dentro(z: Dictionary, p: Vector3, margen := 0.0) -> bool:
	var d: Vector3 = p - z["centro"]
	# Al espacio del bloque: giro inverso en Y (como Bloque::empuje en Rust).
	var lx: float = d.x * z["coseno"] - d.z * z["seno"]
	var lz: float = d.x * z["seno"] + d.z * z["coseno"]
	var m: Vector3 = z["medio"]
	return absf(lx) <= m.x + margen and absf(d.y) <= m.y and absf(lz) <= m.z + margen


## Lo que siente un cuerpo en `pos` (los pies): fluido, viento, factor de gravedad, escalera,
## daño/curación por segundo y la superficie bajo los pies (hielo, trampolín).
static func sentir(zs: Array, pos: Vector3, radio: float) -> Dictionary:
	var r := {"fluido": false, "empuje": Vector3.ZERO, "factor": 1.0, "escalera": false,
		"danio": 0.0, "cura": 0.0, "superficie": "", "fuerza": 0.0}
	var centro := pos + Vector3(0.0, 0.5, 0.0)
	for z in zs:
		if not z.get("activo", true):
			continue   # un evento la ocultó
		var m: String = z["mecanica"]
		if m == "hielo" or m == "trampolin":
			var arriba: float = z["centro"].y + z["medio"].y
			if absf(pos.y - arriba) <= 0.15 and dentro(z, Vector3(pos.x, z["centro"].y, pos.z), radio):
				r["superficie"] = m
				if m == "trampolin":
					r["fuerza"] = parametro(z["bloque"], "fuerza")
			continue
		if not dentro(z, centro):
			continue
		match m:
			"agua":
				r["fluido"] = true
			"lava":
				r["fluido"] = true
				r["danio"] += parametro(z["bloque"], "danio")
			"viento":
				r["empuje"] += parametro(z["bloque"], "empuje")
			"gravedad":
				r["factor"] *= parametro(z["bloque"], "factor")
			"escalera":
				r["escalera"] = true
			"curacion":
				r["cura"] += parametro(z["bloque"], "cura")
	return r


## Nueva velocidad de un jugador antes de moverse. `estado` guarda {saltar_antes, saltos}
## entre pasos (para el doble salto). Igual que `velocidad_jugador` en Rust.
static func velocidad_jugador(t: Dictionary, s: Dictionary, vel: Vector3, en_suelo: bool, entrada: Vector2,
		saltar: bool, estado: Dictionary, rapidez: float, salto: float, dt: float) -> Vector3:
	var trepar := saltar or entrada.length() > 0.1   # en 2D, «arriba» también trepa
	if t["vista"] == "2d":
		entrada = Vector2(entrada.x, 0.0)
	# El viento lateral del paso anterior se quita (se suma como velocidad, no se acumula).
	vel.x -= float(estado.get("empuje_x", 0.0))
	vel.z -= float(estado.get("empuje_z", 0.0))
	var g: float = t["gravedad"] * s["factor"]
	var nuevo_salto: bool = saltar and not bool(estado.get("saltar_antes", false))
	estado["saltar_antes"] = saltar
	if en_suelo:
		estado["saltos"] = 0
	var objetivo := Vector2(entrada.x, entrada.y) * rapidez * (FLUIDO_VELOCIDAD if s["fluido"] else 1.0)
	if s["escalera"]:
		vel.y = ESCALERA_SUBIR if trepar else ESCALERA_BAJAR
	elif s["fluido"]:
		vel.y = maxf(vel.y - g * FLUIDO_GRAVEDAD * dt, FLUIDO_HUNDIRSE)
		if saltar:
			vel.y = FLUIDO_NADAR
	elif en_suelo and s["superficie"] == "trampolin" and vel.y <= 0.0:
		vel.y = s["fuerza"]
	elif en_suelo and saltar and g > 0.0:
		vel.y = salto
	elif not en_suelo and nuevo_salto and t["doble_salto"] and int(estado.get("saltos", 0)) == 0:
		vel.y = salto
		estado["saltos"] = 1
	elif not en_suelo or g < 0.0:
		vel.y -= g * dt
	var agarre := -1.0
	if en_suelo and s["superficie"] == "hielo":
		agarre = HIELO_AGARRE
	elif not en_suelo and not s["fluido"] and t["control_aire"] < 1.0:
		agarre = AIRE_AGARRE * t["control_aire"]
	if agarre < 0.0:
		vel.x = objetivo.x
		vel.z = objetivo.y
	else:
		var k := 1.0 - exp(-agarre * dt)
		vel.x = lerpf(vel.x, objetivo.x, k)
		vel.z = lerpf(vel.z, objetivo.y, k)
	var e: Vector3 = s["empuje"]
	vel.x += e.x
	vel.z += e.z
	estado["empuje_x"] = e.x
	estado["empuje_z"] = e.z
	vel.y += e.y * dt
	if t["vista"] == "2d":
		vel.z = 0.0
		estado["empuje_z"] = 0.0
	return vel


## Nueva velocidad de un enemigo (ya trae su avance hacia el objetivo en x/z).
## Igual que `velocidad_enemigo` en Rust.
static func velocidad_enemigo(t: Dictionary, s: Dictionary, vel: Vector3, en_suelo: bool, dt: float) -> Vector3:
	if t["vista"] == "2d":
		vel.z = 0.0
	var g: float = t["gravedad"] * s["factor"]
	if s["fluido"]:
		vel.x *= FLUIDO_VELOCIDAD
		vel.z *= FLUIDO_VELOCIDAD
		vel.y = maxf(vel.y - g * FLUIDO_GRAVEDAD * dt, FLUIDO_HUNDIRSE)
	elif not en_suelo or g < 0.0:
		vel.y -= g * dt
	return vel


## Después de moverse: en 2D se queda en su plano; en un mapa cerrado, dentro de los muros.
static func limitar(t: Dictionary, pos: Vector3, plano_z: float, radio: float) -> Vector3:
	if t["vista"] == "2d":
		pos.z = plano_z
	if t["mapa"] == "cerrado":
		var c: Vector2 = t["centro"]
		var m: Vector2 = t["tamano"] * 0.5 - Vector2(radio, radio)
		pos.x = clampf(pos.x, c.x - m.x, c.x + m.x)
		if t["vista"] != "2d":
			pos.z = clampf(pos.z, c.y - m.y, c.y + m.y)
	return pos


## Hora del día (0-24) para el ciclo de luz. Sale del reloj del sistema, así todos los
## que juegan el mismo mundo ven la misma hora sin que el servidor la mande.
static func hora(t: Dictionary, segundos_unix: float) -> float:
	if not t["ciclo"]:
		return t["hora"]
	return fmod(t["hora"] + fmod(segundos_unix, t["duracion"]) / t["duracion"] * 24.0, 24.0)
