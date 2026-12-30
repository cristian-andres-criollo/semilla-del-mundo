extends Node
## Lógica programable de cada mundo (Fase F, parte 2): "cuando pasa X, si se
## cumple Y, haz Z", escrita como datos en el .seed. Cardinal la ejecuta en el
## servidor. Es segura por construcción: no hay bucles ni acceso al motor,
## cada evento hace como mucho MAX_ACCIONES cosas y las condiciones son
## fórmulas de core/formula.gd (solo cuentas).
##
##   "variables": { "derrotas": 0 },                      del mundo (en memoria)
##   "zonas": { "plaza": { "centro": [0, 0, 0], "radio": 3 },
##              "cueva": { "pos": [10, 1, 0], "tam": [4, 3, 4] } },
##   "eventos": [
##     { "cuando": "entrar_zona", "zona": "plaza", "si": "objeto.llave >= 1",
##       "una_vez_por_jugador": true,
##       "hacer": [ { "ocultar_bloque": "puerta" },
##                  { "mensaje": "{jugador} abrió la puerta", "a": "todos" },
##                  { "esperar": 5 }, { "mostrar_bloque": "puerta" } ] }
##   ]
##
## Ver la guía en el README («Eventos: la lógica de cada mundo»).

const Entidades = preload("res://core/entidades.gd")
const Formula = preload("res://core/formula.gd")
const Codigo = preload("res://core/codigo.gd")
const Recursos = preload("res://core/recursos.gd")
const Wasm = preload("res://core/wasm.gd")
const Voxeles = preload("res://core/voxeles.gd")

const MAX_EVENTOS := 200
const MAX_ACCIONES := 20
const MAX_ZONAS := 100
const MAX_VARIABLES := 100
const MAX_MARCAS := 100            # por jugador y mundo
const MAX_ESPERA_S := 300.0
const MAX_EN_CURSO := 100          # secuencias de acciones a la vez (con "esperar")
const MAX_ACCIONES_POR_SEGUNDO := 400
const MAX_PASOS_WASM_POR_SEGUNDO := 300000  # en todo el mundo (especificacion/wasm.md)
const MAX_ENEMIGOS_DE_EVENTOS := 50
const MIN_CADA_S := 1.0

const DISPARADORES := ["inicio", "cada", "entrar_mundo", "entrar_zona", "salir_zona",
	"derrotar", "recoger", "hablar", "morir", "ronda_empieza", "ronda_termina", "romper_voxel", "poner_voxel"]
const ACCIONES := ["mensaje", "dar_objeto", "quitar_objeto", "dar_experiencia", "restaurar", "danio",
	"teletransportar", "variable", "marca", "mover_bloque", "ocultar_bloque", "mostrar_bloque",
	"aparecer_enemigo", "esperar", "sonido", "logro", "cambiar_entidad", "crear_entidad", "borrar_entidad",
	"memoria", "sumar_puntos", "poner_equipo", "terminar_ronda", "anunciar", "wasm", "empujar_entidad", "lanzar", "poner_voxel", "quitar_voxel"]
## Disparadores sin jugador.
const SIN_JUGADOR := ["inicio", "cada", "ronda_empieza", "ronda_termina"]
## Acciones que necesitan a un jugador (no valen en "inicio", "cada" ni los de ronda).
const DEL_JUGADOR := ["dar_objeto", "quitar_objeto", "dar_experiencia", "restaurar", "danio",
	"teletransportar", "marca", "logro", "sumar_puntos", "poner_equipo"]
const MAX_LOGROS := 100  # por mundo

# --- Código por entidad (especificacion/codigo.md, «Código por entidad») ---
## Sucesos a los que reacciona el código de un tipo de entidad.
const SUCESOS := ["bajar", "cada", "chocar", "danio", "entrar", "salir", "subir", "tecla", "tocar", "usar"]
## Lo que el código puede leer de su entidad.
const VARIABLES_ENTIDAD := ["entidad.x", "entidad.y", "entidad.z", "entidad.giro", "entidad.vida", "entidad.vida_max",
	"entidad.vx", "entidad.vy", "entidad.vz"]
## Campos que el código puede cambiar con cambiar("componente.campo", valor).
const CAMPOS := {"modelo": ["forma", "color", "brillo", "recurso", "escala"], "colision": ["solida"],
	"vida": ["max", "reaparecer", "experiencia"], "recogible": ["objeto", "cantidad", "reaparecer"],
	"movimiento": ["tipo", "velocidad"], "etiqueta": ["texto", "color"], "red": ["distancia"]}
## Campos de sí o no: una fórmula que no vale 0 es «verdadero».
const BOOLEANOS := ["colision.solida", "modelo.brillo"]
const MAX_MEMORIA := 20                # números guardados por entidad (memoria.N)
const MAX_CREADAS := 100               # entidades creadas por código vivas a la vez
const MAX_EJECUCIONES_POR_SEGUNDO := 200  # códigos de entidad que arrancan por segundo
const MAX_CADA_ENTIDAD_S := 3600.0
const DISTANCIA_TECLA := 10.0          # metros: las entidades que oyen las teclas de acción
const MAX_TECLA := 20                  # entidades que reaccionan a una misma tecla

static var _regex_nombre := RegEx.create_from_string("^[a-z_][a-z0-9_]{0,29}$")
static var _datos_validando := {}  # el .seed que se está compilando (para los sonidos)

var _cardinal: Node
var _datos := {}
var _eventos: Array = []       # eventos ya compilados
var _variables := {}           # nombre -> valor
var _zonas := {}               # nombre -> {centro, radio, alto} o {pos, tam}
var _dentro := {}              # peer -> {zona: true}
var _disparados := {}          # índice de evento -> veces
var _por_jugador := {}         # "índice/nombre" -> true (una_vez_por_jugador)
var _espera_hasta := {}        # "índice/peer" -> ms
var _en_curso := 0
var _acciones_segundo := 0
var _segundo := 0
var _enemigos_de_eventos := 0
var estado_bloques := {}       # id -> {visible, pos} (para quien llega tarde)
var _codigos := {}             # tipo de entidad -> {suceso: {programa, segundos}}
var modulos_wasm := {}         # recurso «wasm» -> módulo (core/wasm.gd)
var _pasos_wasm := 0
var _segundo_wasm := 0
var _catalogo := {}
var _ejecuciones_segundo := 0
var _segundo_ejecuciones := 0


# --- Ensayo en el editor (depurador, S24) ----------------------------------------

const MAX_ESPERAS_ENSAYO := 50

## Corre el código de un suceso de un tipo de entidad sin servidor ni jugadores: las variables valen lo que
## diga `valores` ({"jugador.nivel": 5, ...}; las que falten, 0; las del mundo, su valor inicial) y cada
## acción se anota en vez de hacerse. Solo cambian, para lo que sigue, mundo.V, marca.M y memoria.N.
## Los «esperar» no esperan: se anotan y el código sigue.
## Devuelve {ok: true, pasos: [texto], locales, variables, final: "fin" | "cortado"} o {ok: false, motivo}.
static func ensayar(d: Dictionary, catalogo: Dictionary, estadisticas: Array, tipo: String, suceso: String,
		valores: Dictionary) -> Dictionary:
	var r: Variant = _compilar(d, catalogo, estadisticas)
	if r is String:
		return {"ok": false, "motivo": r}
	var del_tipo: Dictionary = r["codigos"].get(tipo, {})
	if not del_tipo.has(suceso):
		return {"ok": false, "motivo": "el tipo de entidad '%s' no tiene código para '%s'" % [tipo, suceso]}
	var vars := {}
	for nombre in r["variables"]:
		vars["mundo." + str(nombre)] = float(r["variables"][nombre])
	for k in valores:
		vars[str(k)] = float(valores[k])
	var pasos: Array[String] = []
	var estado := Codigo.nuevo_estado()
	var leer := func() -> Dictionary: return vars.duplicate()
	var hacer := func(a: Dictionary, locales: Dictionary) -> bool:
		var v := vars.duplicate()
		v.merge(locales, true)
		pasos.append(_describir(a, v))
		if a["tipo"] in ["variable", "marca", "memoria"]:
			vars[("mundo" if a["tipo"] == "variable" else str(a["tipo"])) + "." + str(a["nombre"])] = Formula.evaluar(a["valor"], v)
		return true
	var final := "fin"
	var segundos := 0.0
	for i in MAX_ESPERAS_ENSAYO + 1:
		var res := Codigo.avanzar(del_tipo[suceso]["programa"], estado, leer, hacer)
		if res.has("esperar"):
			if i == MAX_ESPERAS_ENSAYO:
				pasos.append("(el ensayo para aquí: más de %d esperas)" % MAX_ESPERAS_ENSAYO)
				final = "cortado"
				break
			segundos += float(res["esperar"])
			pasos.append("espera %s s (van %s s)" % [_bonito(res["esperar"]), _bonito(segundos)])
			continue
		if res.has("cortado"):
			pasos.append("(se cortó: %s)" % {"pasos": "demasiados pasos", "acciones": "demasiadas acciones",
				"segundo": "demasiadas acciones por segundo"}[res["cortado"]])
			final = "cortado"
		break
	return {"ok": true, "pasos": pasos, "locales": estado["locales"], "variables": vars, "final": final}


## Una acción compilada, en palabras, con sus fórmulas ya calculadas.
static func _describir(a: Dictionary, v: Dictionary) -> String:
	match a["tipo"]:
		"mensaje", "anunciar":
			var texto := str(a.get("texto", ""))
			for clave in v:
				texto = texto.replace("{%s}" % clave, _bonito(v[clave]))
			return "%s «%s»%s" % [a["tipo"], texto, " (a todos)" if a.get("a_todos", false) else ""]
		"variable":
			return "mundo.%s = %s" % [a["nombre"], _bonito(Formula.evaluar(a["valor"], v))]
		"marca", "memoria":
			return "%s.%s = %s" % [a["tipo"], a["nombre"], _bonito(Formula.evaluar(a["valor"], v))]
	var partes: Array[String] = []
	var claves: Array = a.keys()
	claves.sort()
	for k in claves:
		if k != "tipo":
			partes.append("%s: %s" % [k, _valor_ensayo(a[k], v)])
	return "%s(%s)" % [a["tipo"], ", ".join(partes)]


static func _valor_ensayo(x: Variant, v: Dictionary) -> String:
	if x is Array and not x.is_empty() and x[0] is String and str(x[0]) in ["n", "v", "neg", "no", "op", "f"]:
		return _bonito(Formula.evaluar(x, v))
	if x is Dictionary:
		var partes: Array[String] = []
		for k in x:
			partes.append("%s: %s" % [k, _valor_ensayo(x[k], v)])
		return "{" + ", ".join(partes) + "}"
	if x is Vector3:
		return "(%s, %s, %s)" % [_bonito(x.x), _bonito(x.y), _bonito(x.z)]
	if x is float:
		return _bonito(x)
	return str(x)


static func _bonito(n: Variant) -> String:
	var f := float(n)
	return str(int(f)) if is_equal_approx(f, roundf(f)) else "%.2f" % f


# --- Validación (al cargar el mundo) --------------------------------------------

## "" si las zonas, variables y eventos del mundo son válidos, o el problema.
## ids_bloques: ids de los bloques del mundo; tipos_enemigo y catalogo: nombres válidos.
static func validar(d: Dictionary, catalogo: Dictionary, estadisticas: Array) -> String:
	var r: Variant = _compilar(d, catalogo, estadisticas)
	return r if r is String else ""


## Devuelve {eventos, variables, zonas} o un String con el error.
static func _compilar(d: Dictionary, catalogo: Dictionary, estadisticas: Array) -> Variant:
	_datos_validando = d
	var variables: Variant = d.get("variables", {})
	if not variables is Dictionary or variables.size() > MAX_VARIABLES:
		return "'variables' debe ser un objeto con hasta %d variables" % MAX_VARIABLES
	for nombre in variables:
		if not _regex_nombre.search(str(nombre)) or not (variables[nombre] is int or variables[nombre] is float):
			return "la variable '%s' debe tener un nombre en minúsculas y un valor numérico" % nombre
	var zonas: Variant = d.get("zonas", {})
	if not zonas is Dictionary or zonas.size() > MAX_ZONAS:
		return "'zonas' debe ser un objeto con hasta %d zonas" % MAX_ZONAS
	var zonas_ok := {}
	for nombre in zonas:
		var z: Variant = zonas[nombre]
		if not _regex_nombre.search(str(nombre)) or not z is Dictionary:
			return "la zona '%s' debe tener un nombre en minúsculas y ser un objeto { }" % nombre
		if _v3(z.get("centro")) != null and (z.get("radio") is int or z.get("radio") is float):
			zonas_ok[nombre] = {"centro": _v3(z["centro"]), "radio": float(z["radio"]), "alto": float(z.get("alto", 3.0))}
		elif _v3(z.get("pos")) != null and _v3(z.get("tam")) != null:
			zonas_ok[nombre] = {"pos": _v3(z["pos"]), "tam": _v3(z["tam"])}
		else:
			return "la zona '%s' necesita 'centro' y 'radio', o 'pos' y 'tam' como [x, y, z]" % nombre
	var ids_bloques := {}
	for b in d.get("bloques", []):
		if b is Dictionary and b.has("id"):
			if not b["id"] is String or not _regex_nombre.search(b["id"]) or ids_bloques.has(b["id"]):
				return "el id de bloque '%s' no es válido o está repetido" % b["id"]
			ids_bloques[b["id"]] = true
	var tipos_enemigo: Dictionary = d.get("tipos_enemigo", {}) if d.get("tipos_enemigo") is Dictionary else {}
	var npcs := {}
	for n in d.get("npcs", []):
		if n is Dictionary:
			npcs[str(n.get("id", ""))] = true

	var lista: Variant = d.get("eventos", [])
	if not lista is Array or lista.size() > MAX_EVENTOS:
		return "'eventos' debe ser una lista de hasta %d eventos" % MAX_EVENTOS
	var compilados := []
	for i in lista.size():
		var e: Variant = lista[i]
		var nombre_evento := "el evento %d" % (i + 1)
		if not e is Dictionary:
			return "%s debe ser un objeto { }" % nombre_evento
		if e.has("id"):
			nombre_evento = "el evento '%s'" % e["id"]
		var cuando := str(e.get("cuando", ""))
		if not cuando in DISPARADORES:
			return "%s necesita 'cuando': uno de %s" % [nombre_evento, ", ".join(DISPARADORES)]
		var con_jugador := not cuando in SIN_JUGADOR
		var ev := {"id": str(e.get("id", "evento_%d" % (i + 1))), "cuando": cuando, "indice": i,
			"una_vez": bool(e.get("una_vez", false)), "una_vez_por_jugador": bool(e.get("una_vez_por_jugador", false)),
			"espera": clampf(float(e.get("espera", 0.0)), 0.0, 3600.0)}
		match cuando:
			"entrar_zona", "salir_zona":
				if not zonas_ok.has(str(e.get("zona", ""))):
					return "%s usa la zona '%s', que no está en 'zonas'" % [nombre_evento, e.get("zona", "")]
				ev["zona"] = str(e["zona"])
			"romper_voxel", "poner_voxel":
				var mats: Variant = d.get("voxeles", {}).get("materiales", {}) if d.get("voxeles") is Dictionary else {}
				var material := Voxeles._texto(e.get("material", ""))
				if e.has("material") and not (mats is Dictionary and mats.has(material)):
					return "%s usa el material %s, que no está en 'voxeles.materiales'" % [nombre_evento, material]
				ev["material"] = material if e.has("material") else ""
			"derrotar":
				if e.has("enemigo") and not tipos_enemigo.has(str(e["enemigo"])):
					return "%s usa el enemigo '%s', que no está en 'tipos_enemigo'" % [nombre_evento, e["enemigo"]]
				ev["enemigo"] = str(e.get("enemigo", ""))
			"recoger":
				if e.has("objeto") and not catalogo.has(str(e["objeto"])):
					return "%s usa el objeto '%s', que no existe" % [nombre_evento, e["objeto"]]
				ev["objeto"] = str(e.get("objeto", ""))
			"hablar":
				if e.has("npc") and not npcs.has(str(e["npc"])):
					return "%s usa el NPC '%s', que no existe" % [nombre_evento, e["npc"]]
				ev["npc"] = str(e.get("npc", ""))
			"cada":
				var s: Variant = e.get("segundos")
				if not (s is int or s is float) or s < MIN_CADA_S:
					return "%s necesita 'segundos' (al menos %d)" % [nombre_evento, MIN_CADA_S]
				ev["segundos"] = float(s)
		var permitidas := _variables_permitidas(variables, estadisticas, catalogo, con_jugador)
		if cuando == "ronda_termina":
			permitidas.append("ganador_equipo")
		if cuando in ["romper_voxel", "poner_voxel"]:
			permitidas.append_array(["voxel_x", "voxel_y", "voxel_z", "voxel_material"])
		if e.has("si"):
			var c: Variant = _formula(e["si"], permitidas, "%s ('si')" % nombre_evento)
			if c is String:
				return c
			ev["si"] = c
		if e.has("codigo"):
			if e.has("hacer"):
				return "%s: usa 'hacer' o 'codigo', no los dos" % nombre_evento
			var compilar_accion := func(fuente: Dictionary, donde: String, vars: Array) -> Variant:
				return _compilar_accion(fuente, donde, con_jugador, vars, variables, catalogo, estadisticas,
					ids_bloques, tipos_enemigo)
			var cod := Codigo.compilar(e["codigo"], "%s, código" % nombre_evento, permitidas, compilar_accion,
				func(texto: Variant, vars: Array, donde: String) -> Variant: return _formula(texto, vars, donde))
			if not cod["ok"]:
				return cod["motivo"]
			ev["codigo"] = cod["programa"]
			compilados.append(ev)
			continue
		var hacer: Variant = e.get("hacer", [])
		if not hacer is Array or hacer.is_empty() or hacer.size() > MAX_ACCIONES:
			return "%s necesita 'hacer': una lista de 1 a %d acciones" % [nombre_evento, MAX_ACCIONES]
		var acciones := []
		for j in hacer.size():
			var a: Variant = hacer[j]
			var donde := "%s, acción %d" % [nombre_evento, j + 1]
			var r: Variant = _compilar_accion(a, donde, con_jugador, permitidas, variables, catalogo,
				estadisticas, ids_bloques, tipos_enemigo)
			if r is String:
				return r
			acciones.append(r)
		ev["hacer"] = acciones
		compilados.append(ev)
	var codigos: Variant = _compilar_codigos(d, variables, catalogo, estadisticas, ids_bloques, tipos_enemigo)
	if codigos is String:
		return codigos
	return {"eventos": compilados, "variables": variables, "zonas": zonas_ok, "codigos": codigos}


## El código de cada tipo de entidad (`tipos_entidad.X.codigo`): {tipo: {suceso: {programa, segundos}}}
## o un String con el error.
static func _compilar_codigos(d: Dictionary, variables: Dictionary, catalogo: Dictionary, estadisticas: Array,
		ids_bloques: Dictionary, tipos_enemigo: Dictionary) -> Variant:
	var codigos := {}
	var tipos: Variant = d.get("tipos_entidad", {})
	if not tipos is Dictionary:
		return codigos
	var ids: Array = tipos.keys()
	ids.sort()
	for tipo in ids:
		var t: Variant = tipos[tipo]
		if not t is Dictionary or not t.has("codigo"):
			continue
		var quien := "el tipo de entidad '%s'" % tipo
		var cod: Variant = t["codigo"]
		if not cod is Dictionary:
			return "%s: 'codigo' debe ser un objeto { suceso: \"código\" }" % quien
		var sucesos: Array = cod.keys()
		sucesos.sort()
		var compilado := {}
		for suceso in sucesos:
			if not str(suceso) in SUCESOS:
				return "%s usa el suceso '%s', que no existe (hay: %s)" % [quien, suceso, ", ".join(SUCESOS)]
			var fuente: Variant = cod[suceso]
			var segundos := 0.0
			if suceso == "cada":
				var seg: Variant = fuente.get("segundos") if fuente is Dictionary else null
				if not (seg is int or seg is float) or float(seg) < MIN_CADA_S or float(seg) > MAX_CADA_ENTIDAD_S \
						or not fuente.has("codigo"):
					return "%s, código 'cada': necesita {\"segundos\": de 1 a 3600, \"codigo\": \"...\"}" % quien
				segundos = float(seg)
				fuente = fuente["codigo"]
			var con_jugador: bool = suceso != "cada"
			var permitidas := _variables_permitidas(variables, estadisticas, catalogo, con_jugador)
			permitidas.append_array(VARIABLES_ENTIDAD)
			permitidas.append("memoria.*")
			if suceso == "danio":
				permitidas.append("danio_recibido")
			elif suceso == "chocar":
				permitidas.append_array(["choque_x", "choque_y", "choque_z", "choque_fuerza"])
			elif suceso == "tecla":
				permitidas.append("tecla")
			var compilar_accion := func(fuente_accion: Dictionary, donde: String, vars: Array) -> Variant:
				return _compilar_accion(fuente_accion, donde, con_jugador, vars, variables, catalogo, estadisticas,
					ids_bloques, tipos_enemigo, str(tipo))
			var r := Codigo.compilar(fuente, "%s, código '%s'" % [quien, suceso], permitidas, compilar_accion,
				func(texto: Variant, vars: Array, donde: String) -> Variant: return _formula(texto, vars, donde))
			if not r["ok"]:
				return r["motivo"]
			compilado[suceso] = {"programa": r["programa"], "segundos": segundos}
		codigos[tipo] = compilado
	return codigos


static func _compilar_accion(a: Variant, donde: String, con_jugador: bool, permitidas: Array,
		variables: Dictionary, catalogo: Dictionary, estadisticas: Array, ids_bloques: Dictionary,
		tipos_enemigo: Dictionary, tipo_entidad := "") -> Variant:
	if not a is Dictionary:
		return "%s debe ser un objeto { }" % donde
	var tipo := ""
	for clave in a:
		if clave in ACCIONES:
			if tipo != "":
				return "%s tiene dos acciones ('%s' y '%s'): una por objeto" % [donde, tipo, clave]
			tipo = clave
	if tipo == "":
		return "%s no dice qué hacer (una de: %s)" % [donde, ", ".join(ACCIONES)]
	if tipo in DEL_JUGADOR and not con_jugador:
		return "%s: '%s' necesita un jugador, y este evento no lo tiene ('inicio', 'cada' o los de ronda)" % [donde, tipo]
	var v: Variant = a[tipo]
	var r := {"tipo": tipo}
	match tipo:
		"mensaje":
			if not v is String or v.length() > 300:
				return "%s: 'mensaje' debe ser un texto de hasta 300 caracteres" % donde
			r["texto"] = v
			r["a_todos"] = str(a.get("a", "jugador" if con_jugador else "todos")) == "todos"
			if not con_jugador:
				r["a_todos"] = true
		"dar_objeto", "quitar_objeto":
			if not catalogo.has(str(v)):
				return "%s: el objeto '%s' no existe" % [donde, v]
			r["objeto"] = str(v)
			r["cantidad"] = clampi(int(a.get("cantidad", 1)), 1, 99)
		"dar_experiencia", "danio":
			var c: Variant = _formula(v, permitidas, "%s ('%s')" % [donde, tipo])
			if c is String:
				return c
			r["valor"] = c
		"restaurar":
			if not v is Dictionary or v.is_empty():
				return "%s: 'restaurar' debe ser un objeto {recurso: cantidad}" % donde
			var arboles := {}
			for recurso in v:
				if not recurso in estadisticas:
					return "%s: 'restaurar' usa '%s', que no es una estadística del mundo" % [donde, recurso]
				var c: Variant = _formula(v[recurso], permitidas, "%s ('restaurar')" % donde)
				if c is String:
					return c
				arboles[recurso] = c
			r["restaura"] = arboles
		"teletransportar":
			if _v3(v) == null:
				return "%s: 'teletransportar' necesita una posición [x, y, z]" % donde
			r["pos"] = _v3(v)
		"variable", "marca":
			if not _regex_nombre.search(str(v)):
				return "%s: '%s' necesita un nombre en minúsculas" % [donde, tipo]
			if tipo == "variable" and not variables.has(str(v)):
				return "%s: la variable '%s' no está declarada en 'variables'" % [donde, v]
			var c: Variant = _formula(a.get("valor", 1), permitidas, "%s ('valor')" % donde)
			if c is String:
				return c
			r["nombre"] = str(v)
			r["valor"] = c
		"mover_bloque", "ocultar_bloque", "mostrar_bloque":
			if not ids_bloques.has(str(v)):
				return "%s: no hay ningún bloque con \"id\": \"%s\"" % [donde, v]
			r["bloque"] = str(v)
			if tipo == "mover_bloque":
				if _v3(a.get("a")) == null:
					return "%s: 'mover_bloque' necesita \"a\": [x, y, z]" % donde
				r["pos"] = _v3(a["a"])
				r["duracion"] = clampf(float(a.get("duracion", 1.0)), 0.0, 60.0)
		"aparecer_enemigo":
			if not tipos_enemigo.has(str(v)):
				return "%s: el enemigo '%s' no está en 'tipos_enemigo'" % [donde, v]
			if _v3(a.get("pos")) == null:
				return "%s: 'aparecer_enemigo' necesita \"pos\": [x, y, z]" % donde
			r["enemigo"] = str(v)
			r["pos"] = _v3(a["pos"])
		"logro":
			if not _regex_nombre.search(str(v)):
				return "%s: 'logro' necesita un id en minúsculas" % donde
			var nombre_logro := str(a.get("nombre", ""))
			if nombre_logro.strip_edges() == "" or nombre_logro.length() > 60:
				return "%s: el logro necesita \"nombre\" (hasta 60 caracteres), el que verá el jugador" % donde
			r["logro"] = str(v)
			r["nombre"] = nombre_logro
		"sumar_puntos":
			if not _datos_validando.get("partida") is Dictionary:
				return "%s: 'sumar_puntos' necesita la sección 'partida' del mundo" % donde
			var c: Variant = _formula(v, permitidas, "%s ('sumar_puntos')" % donde)
			if c is String:
				return c
			r["valor"] = c
		"poner_equipo":
			var equipos_ok := []
			var partida: Variant = _datos_validando.get("partida")
			if partida is Dictionary and partida.get("equipos") is Array:
				for eq in partida["equipos"]:
					if eq is Dictionary:
						equipos_ok.append(str(eq.get("id", "")))
			if not str(v) in equipos_ok:
				return "%s: el equipo '%s' no está en 'partida.equipos'" % [donde, v]
			r["equipo"] = str(v)
		"terminar_ronda":
			var partida: Variant = _datos_validando.get("partida")
			if not (partida is Dictionary and partida.get("rondas") is Dictionary):
				return "%s: 'terminar_ronda' necesita 'partida.rondas'" % donde
		"poner_voxel", "quitar_voxel":
			var vox: Variant = _datos_validando.get("voxeles")
			if not vox is Dictionary:
				return "%s: '%s' necesita un mundo de cubos ('voxeles')" % [donde, tipo]
			if not v is Array or v.size() != 3:
				return "%s: '%s' necesita [x, y, z]" % [donde, tipo]
			var material := 0
			if tipo == "poner_voxel":
				var m: Variant = a.get("material")
				var mats: Variant = vox.get("materiales", {})
				if not ((m is int or m is float) and float(m) == floorf(float(m)) and mats is Dictionary and mats.has(str(int(m)))):
					return "%s: el material %s no está en 'voxeles.materiales'" % [donde, Voxeles._texto(m)]
				material = int(m)
			var c := []
			for x in v:
				var f: Variant = _formula(x, permitidas, "%s ('%s')" % [donde, tipo])
				if f is String:
					return f
				c.append(f)
			r["pos"] = c
			r["material"] = material
			r["tipo"] = "poner_voxel"
		"empujar_entidad", "lanzar":
			var tipos_ent: Dictionary = _datos_validando.get("tipos_entidad", {}) if _datos_validando.get("tipos_entidad") is Dictionary else {}
			if tipo == "lanzar":
				if not tipos_ent.has(str(v)):
					return "%s: el tipo de entidad '%s' no está en 'tipos_entidad'" % [donde, v]
				if not Entidades.componentes(tipos_ent, str(v)).has("fisica"):
					return "%s: el tipo de entidad '%s' no tiene 'fisica'" % [donde, v]
				r["entidad_tipo"] = str(v)
			elif str(v) == "":
				if tipo_entidad == "":
					return "%s: 'empujar' solo vale en el código de una entidad (aquí usa 'empujar_entidad' con un id)" % donde
				r["entidad"] = ""
			else:
				if _indice_entidad(_datos_validando, str(v)) < 0:
					return "%s: no hay ninguna entidad con \"id\": \"%s\"" % [donde, v]
				r["entidad"] = str(v)
			var listas := ["pos", "velocidad"] if tipo == "lanzar" else ["velocidad"]
			for k in listas:
				var l: Variant = a.get(k)
				if not l is Array or l.size() != 3:
					return "%s: '%s' necesita %s: [x, y, z]" % [donde, tipo, " y ".join(listas.map(func(x: String) -> String: return "\"%s\"" % x))]
				var c := []
				for x in l:
					var f: Variant = _formula(x, permitidas, "%s ('%s')" % [donde, k])
					if f is String:
						return f
					c.append(f)
				r[k] = c
		"wasm":
			var recursos: Variant = _datos_validando.get("recursos")
			if not (recursos is Dictionary and recursos.get(str(v)) is Dictionary and str(recursos[str(v)].get("tipo", "")) == "wasm"):
				return "%s: '%s' no es un recurso de tipo 'wasm' del mundo" % [donde, v]
			var funcion: Variant = a.get("funcion")
			if not funcion is String or funcion == "" or funcion.length() > 64:
				return "%s: 'wasm' necesita \"funcion\": el nombre de una función del módulo" % donde
			var args: Variant = a.get("args", [])
			if not args is Array or args.size() > 8:
				return "%s: 'wasm' recibe hasta 8 argumentos" % donde
			var compiladas := []
			for x in args:
				var c: Variant = _formula(x, permitidas, "%s ('wasm')" % donde)
				if c is String:
					return c
				compiladas.append(c)
			r["modulo"] = str(v)
			r["funcion"] = funcion
			r["args"] = compiladas
		"anunciar":
			if not v is String or v.strip_edges() == "" or v.length() > 80:
				return "%s: 'anunciar' debe ser un texto de 1 a 80 caracteres" % donde
			r["texto"] = v
			r["a_todos"] = str(a.get("a", "jugador" if con_jugador else "todos")) == "todos" or not con_jugador
		"sonido":
			var error_sonido := Recursos.comprobar_uso(_datos_validando, v, "sonido", donde)
			if error_sonido != "":
				return error_sonido
			r["sonido"] = str(v)
			r["a_todos"] = str(a.get("a", "jugador" if con_jugador else "todos")) == "todos" or not con_jugador
		"cambiar_entidad":
			var id := str(v)
			var tipos_ent: Dictionary = _datos_validando.get("tipos_entidad", {}) if _datos_validando.get("tipos_entidad") is Dictionary else {}
			var destino: Dictionary
			var nombre_destino := id
			if id == "":
				if tipo_entidad == "":
					return "%s: 'cambiar' solo vale en el código de una entidad (aquí usa 'cambiar_entidad' con un id)" % donde
				destino = Entidades.componentes(tipos_ent, tipo_entidad)
				nombre_destino = tipo_entidad
			else:
				var i := _indice_entidad(_datos_validando, id)
				if i < 0:
					return "%s: no hay ninguna entidad con \"id\": \"%s\"" % [donde, v]
				destino = Entidades.de_entidad(_datos_validando, i)
			var cambios: Variant = a.get("componentes")
			var formulas := []
			if a.has("campo"):
				var campo := str(a["campo"])
				var partes := campo.split(".")
				if partes.size() != 2 or not CAMPOS.has(partes[0]) or not partes[1] in CAMPOS[partes[0]]:
					return "%s: '%s' no es un campo que se pueda cambiar (por ejemplo: etiqueta.texto, modelo.color, colision.solida)" % [donde, campo]
				var valor: Variant = a.get("valor")
				cambios = {}
				if valor is Dictionary:
					var c: Variant = _formula(valor.get("formula", ""), permitidas, "%s ('%s')" % [donde, campo])
					if c is String:
						return c
					formulas.append([partes[0], partes[1], c])
				else:
					if campo in BOOLEANOS and (valor is int or valor is float):
						valor = float(valor) != 0.0
					cambios = {partes[0]: {partes[1]: valor}}
			elif not cambios is Dictionary or cambios.is_empty():
				return "%s: 'cambiar_entidad' necesita \"componentes\": { componente: { campo: valor } }" % donde
			# Un campo de un componente que la entidad aún no tiene se revisa al ejecutarse (otra
			# línea pudo ponerle antes los campos que le faltan).
			var recursos: Variant = _datos_validando.get("recursos", {})
			var error := ""
			if not a.has("campo") or destino.has(str(a["campo"]).get_slice(".", 0)):
				error = Entidades.validar_cambios(nombre_destino, destino, cambios, catalogo,
					recursos if recursos is Dictionary else {})
			if error != "":
				return "%s: %s" % [donde, error]
			r["entidad"] = id
			r["componentes"] = (cambios as Dictionary).duplicate(true)
			r["formulas"] = formulas
		"crear_entidad":
			var tipos_ent: Variant = _datos_validando.get("tipos_entidad", {})
			if not tipos_ent is Dictionary or not tipos_ent.has(str(v)):
				return "%s: el tipo de entidad '%s' no está en 'tipos_entidad'" % [donde, v]
			var pos: Variant = a.get("pos")
			if not pos is Array or pos.size() != 3:
				return "%s: 'crear_entidad' necesita \"pos\": [x, y, z]" % donde
			var arboles := []
			for x in pos:
				var c: Variant = _formula(x, permitidas, "%s ('pos')" % donde)
				if c is String:
					return c
				arboles.append(c)
			r["entidad_tipo"] = str(v)
			r["pos"] = arboles
		"borrar_entidad":
			if str(v) == "":
				if tipo_entidad == "":
					return "%s: 'borrar' solo vale en el código de una entidad (aquí usa 'borrar_entidad' con un id)" % donde
			elif _indice_entidad(_datos_validando, str(v)) < 0:
				return "%s: no hay ninguna entidad con \"id\": \"%s\"" % [donde, v]
			r["entidad"] = str(v)
		"memoria":
			if tipo_entidad == "":
				return "%s: 'memoria' solo vale en el código de una entidad" % donde
			if not _regex_nombre.search(str(v)):
				return "%s: 'memoria' necesita un nombre en minúsculas" % donde
			var c: Variant = _formula(a.get("valor", 1), permitidas, "%s ('valor')" % donde)
			if c is String:
				return c
			r["nombre"] = str(v)
			r["valor"] = c
		"esperar":
			if not (v is int or v is float) or v < 0.0 or v > MAX_ESPERA_S:
				return "%s: 'esperar' debe ser un número de 0 a %d segundos" % [donde, MAX_ESPERA_S]
			r["segundos"] = float(v)
	return r


## La posición en `entidades` de la que tiene ese `id` (-1 si ninguna).
static func _indice_entidad(d: Dictionary, id: String) -> int:
	var lista: Variant = d.get("entidades", [])
	if lista is Array:
		for i in lista.size():
			if lista[i] is Dictionary and str(lista[i].get("id", "")) == id and id != "":
				return i
	return -1


static func _variables_permitidas(variables: Dictionary, estadisticas: Array, catalogo: Dictionary,
		con_jugador: bool) -> Array:
	var p := ["jugadores", "ronda", "tiempo_ronda"]
	for nombre in variables:
		p.append("mundo." + str(nombre))
	if con_jugador:
		p.append("jugador.nivel")
		p.append("jugador.logros")
		p.append_array(["puntos", "puntos_equipo"])
		# Pasaporte: lo que el jugador hizo en OTROS mundos (solo leer).
		p.append_array(["pasaporte.*", "visitado.*", "logro.*"])
		for id in estadisticas:
			p.append("jugador." + str(id))
			p.append("jugador." + str(id) + "_actual")
		for id in catalogo:
			p.append("objeto." + str(id))
	return p


static func _formula(texto: Variant, permitidas: Array, donde: String) -> Variant:
	var c := Formula.compilar(texto)
	if not c["ok"]:
		return "%s: %s" % [donde, c["motivo"]]
	for v in c["variables"]:
		if v in permitidas or str(v).begins_with("marca."):
			continue
		var por_prefijo := false
		for prefijo in ["pasaporte.", "visitado.", "logro.", "memoria."]:
			if (prefijo + "*") in permitidas and str(v).begins_with(prefijo):
				por_prefijo = true
		if por_prefijo:
			continue
		return "%s: no existe la variable '%s'%s" % [donde, v,
			" (declárala en 'variables')" if str(v).begins_with("mundo.") else ""]
	return c["arbol"]


static func _v3(v: Variant) -> Variant:
	if not v is Array or v.size() != 3:
		return null
	for x in v:
		if not (x is int or x is float):
			return null
	return Vector3(v[0], v[1], v[2])


# --- Ejecución (servidor) --------------------------------------------------------

func preparar(cardinal: Node, datos: Dictionary, catalogo: Dictionary, estadisticas: Array) -> void:
	name = "Eventos"
	_cardinal = cardinal
	_datos = datos
	_catalogo = catalogo
	var r: Variant = _compilar(datos, catalogo, estadisticas)
	if r is String:
		push_error("[Eventos] " + r)  # no debería pasar: el mundo ya se validó al cargarlo
		return
	_eventos = r["eventos"]
	_variables = (r["variables"] as Dictionary).duplicate()
	_zonas = r["zonas"]
	_codigos = r["codigos"]
	for b in datos.get("bloques", []):
		if b is Dictionary and b.has("id"):
			estado_bloques[b["id"]] = {"visible": true, "pos": _v3(b.get("pos"))}
	for ev in _eventos:
		if ev["cuando"] == "cada":
			var reloj := Timer.new()
			reloj.wait_time = ev["segundos"]
			reloj.autostart = true
			reloj.timeout.connect(_disparar_uno.bind(ev, null))
			add_child(reloj)
	for tipo in _codigos:
		if _codigos[tipo].has("cada"):
			var reloj := Timer.new()
			reloj.wait_time = _codigos[tipo]["cada"]["segundos"]
			reloj.autostart = true
			reloj.timeout.connect(_cada_de_tipo.bind(tipo))
			add_child(reloj)
	if not _codigos.is_empty():
		print("[Eventos] %d tipos de entidad con código." % _codigos.size())
	if not _eventos.is_empty():
		print("[Eventos] %d eventos, %d zonas y %d variables en este mundo." % [_eventos.size(), _zonas.size(), _variables.size()])
	disparar.call_deferred("inicio", null, {})


## Algo pasó: ejecuta los eventos con ese "cuando" que encajen.
##   filtro: {zona | enemigo | objeto | npc: nombre}
func disparar(cuando: String, jugador: Node, filtro: Dictionary) -> void:
	for ev in _eventos:
		if ev["cuando"] != cuando:
			continue
		var clave := ""
		for k in ["zona", "enemigo", "objeto", "npc", "material"]:
			if ev.has(k):
				clave = k
		if clave != "" and ev[clave] != "" and ev[clave] != str(filtro.get(clave, "")):
			continue
		_disparar_uno(ev, jugador)


func _disparar_uno(ev: Dictionary, jugador: Node) -> void:
	var i: int = ev["indice"]
	if ev["una_vez"] and _disparados.get(i, 0) > 0:
		return
	var nombre_jugador: String = jugador.nombre.to_lower() if jugador else ""
	if ev["una_vez_por_jugador"] and _por_jugador.has("%d/%s" % [i, nombre_jugador]):
		return
	var ahora := Time.get_ticks_msec()
	var clave_espera := "%d/%s" % [i, nombre_jugador]
	if ahora < int(_espera_hasta.get(clave_espera, 0)):
		return
	if ev.has("si") and Formula.evaluar(ev["si"], _variables_para(jugador)) == 0.0:
		return
	if _en_curso >= MAX_EN_CURSO:
		push_warning("[Eventos] Demasiadas secuencias a la vez: se ignora '%s'." % ev["id"])
		return
	_disparados[i] = _disparados.get(i, 0) + 1
	if ev["una_vez_por_jugador"]:
		_por_jugador["%d/%s" % [i, nombre_jugador]] = true
	if ev["espera"] > 0.0:
		_espera_hasta[clave_espera] = ahora + int(ev["espera"] * 1000.0)
	print("[Eventos] '%s'%s." % [ev["id"], " por %s" % jugador.nombre if jugador else ""])
	if ev.has("codigo"):
		_ejecutar_codigo(ev["codigo"], jugador.peer_id if jugador else 0, ev["id"])
	else:
		_ejecutar(ev["hacer"], jugador.peer_id if jugador else 0)


## Ejecuta las acciones en orden. "esperar" pausa solo esta secuencia.
func _ejecutar(acciones: Array, peer: int) -> void:
	_en_curso += 1
	for a in acciones:
		if not is_inside_tree():
			break
		if a["tipo"] == "esperar":
			await get_tree().create_timer(a["segundos"]).timeout
			continue
		var ahora_s := int(Time.get_ticks_msec() / 1000)
		if ahora_s != _segundo:
			_segundo = ahora_s
			_acciones_segundo = 0
		_acciones_segundo += 1
		if _acciones_segundo > MAX_ACCIONES_POR_SEGUNDO:
			push_warning("[Eventos] Demasiadas acciones por segundo: se corta la secuencia.")
			break
		var jugador: Node = _cardinal.jugador_de(peer) if peer != 0 else null
		if a["tipo"] in DEL_JUGADOR and jugador == null:
			continue  # se fue mientras tanto
		_accion(a, jugador)
	_en_curso -= 1


## Ejecuta el código de un evento o de una entidad (core/codigo.gd). "esperar" pausa solo este
## código. `entidad`: la que lo ejecuta (si deja de existir, el código termina); `extra`: variables
## del suceso (danio_recibido, tecla).
func _ejecutar_codigo(programa: Array, peer: int, id_evento: String, entidad: Node = null, extra := {}) -> void:
	_en_curso += 1
	var estado := Codigo.nuevo_estado()
	var leer := func() -> Dictionary:
		return _variables_para(_cardinal.jugador_de(peer) if peer != 0 else null, entidad, extra)
	while is_inside_tree():
		if entidad != null and (not is_instance_valid(entidad) or entidad.is_queued_for_deletion()):
			break
		var r := Codigo.avanzar(programa, estado, leer, _accion_de_codigo.bind(peer, entidad, extra))
		if r.has("esperar"):
			await get_tree().create_timer(r["esperar"]).timeout
			continue
		if r.has("cortado"):
			push_warning("[Eventos] El código de '%s' se cortó: %s." % [id_evento, {"pasos": "demasiados pasos",
				"acciones": "demasiadas acciones", "segundo": "demasiadas acciones por segundo en el mundo"}[r["cortado"]]])
		break
	_en_curso -= 1


func _accion_de_codigo(a: Dictionary, locales: Dictionary, peer: int, entidad: Node = null, extra := {}) -> bool:
	var ahora_s := int(Time.get_ticks_msec() / 1000)
	if ahora_s != _segundo:
		_segundo = ahora_s
		_acciones_segundo = 0
	_acciones_segundo += 1
	if _acciones_segundo > MAX_ACCIONES_POR_SEGUNDO:
		return false
	var jugador: Node = _cardinal.jugador_de(peer) if peer != 0 else null
	if a["tipo"] in DEL_JUGADOR and jugador == null:
		return true  # se fue mientras tanto
	if entidad != null and (not is_instance_valid(entidad) or entidad.is_queued_for_deletion()):
		return false  # la entidad ya no está
	_accion(a, jugador, locales, entidad, extra)
	return true


func _accion(a: Dictionary, jugador: Node, locales := {}, entidad: Node = null, extra := {}) -> void:
	var v := _variables_para(jugador, entidad, extra)
	v.merge(locales, true)
	match a["tipo"]:
		"mensaje":
			var texto := _rellenar(a["texto"], v, jugador)
			print("[Eventos] Mensaje: " + texto)
			if a["a_todos"] or jugador == null:
				_cardinal.mensaje_a_todos(texto)
			else:
				_cardinal.mensaje_a(jugador, texto)
		"dar_objeto":
			for n in a["cantidad"]:
				jugador.dar_objeto(a["objeto"])
		"quitar_objeto":
			jugador.quitar_objeto(a["objeto"], mini(a["cantidad"], int(jugador.inventario.get(a["objeto"], 0))))
		"dar_experiencia":
			var cantidad := maxi(0, roundi(Formula.evaluar(a["valor"], v)))
			if cantidad > 0:
				jugador.ganar_experiencia(cantidad)
		"restaurar":
			var cantidades := {}
			for recurso in a["restaura"]:
				cantidades[recurso] = maxi(0, roundi(Formula.evaluar(a["restaura"][recurso], v)))
			jugador.restaurar(cantidades)
		"danio":
			var cantidad := maxi(0, roundi(Formula.evaluar(a["valor"], v)))
			if cantidad > 0:
				jugador.recibir_danio(cantidad, null)
		"teletransportar":
			jugador.teletransportar(a["pos"])
		"variable":
			_variables[a["nombre"]] = Formula.evaluar(a["valor"], v)
			_cardinal.variable_cambiada(a["nombre"])
		"marca":
			var nuevas: Dictionary = jugador.marcas.duplicate()
			if nuevas.size() < MAX_MARCAS or nuevas.has(_clave_marca(a["nombre"])):
				nuevas[_clave_marca(a["nombre"])] = Formula.evaluar(a["valor"], v)
				jugador.marcas = nuevas
		"ocultar_bloque", "mostrar_bloque":
			var e: Dictionary = estado_bloques[a["bloque"]]
			e["visible"] = a["tipo"] == "mostrar_bloque"
			_cardinal.cambiar_bloque(a["bloque"], e["visible"], e["pos"], 0.0)
		"mover_bloque":
			var e: Dictionary = estado_bloques[a["bloque"]]
			e["pos"] = a["pos"]
			_cardinal.cambiar_bloque(a["bloque"], e["visible"], e["pos"], a["duracion"])
		"sonido":
			if a["a_todos"] or jugador == null:
				_cardinal.sonido_a_todos(a["sonido"])
			else:
				_cardinal.sonido_a(jugador, a["sonido"])
		"logro":
			var clave := _clave_marca(a["logro"])
			if jugador.logros.has(clave) or jugador.logros.size() >= MAX_LOGROS * 10:
				return
			var nuevos: Dictionary = jugador.logros.duplicate(true)
			nuevos[clave] = {"nombre": a["nombre"], "fecha": Time.get_datetime_string_from_system(true)}
			jugador.logros = nuevos
			print("[Eventos] %s consiguió el logro '%s'." % [jugador.nombre, a["nombre"]])
			_cardinal.mensaje_a(jugador, "¡Logro conseguido: %s!" % a["nombre"])
		"cambiar_entidad":
			var cambios: Dictionary = a["componentes"].duplicate(true)
			for c in cambios:   # los textos rellenan {jugador} y {variables}, como en «mensaje»
				for campo in cambios[c]:
					if cambios[c][campo] is String and "{" in cambios[c][campo]:
						cambios[c][campo] = _rellenar(cambios[c][campo], v, jugador)
			for f in a.get("formulas", []):
				var x := Formula.evaluar(f[2], v)
				if not cambios.get(f[0]) is Dictionary:
					cambios[f[0]] = {}
				cambios[f[0]][f[1]] = x != 0.0 if "%s.%s" % [f[0], f[1]] in BOOLEANOS else x
			if a["entidad"] == "":
				_cardinal.cambiar_esta_entidad(entidad, cambios)
			else:
				_cardinal.cambiar_entidad(a["entidad"], cambios)
		"crear_entidad":
			var p: Array = a["pos"]
			_cardinal.crear_entidad_de_codigo(a["entidad_tipo"],
				Vector3(Formula.evaluar(p[0], v), Formula.evaluar(p[1], v), Formula.evaluar(p[2], v)))
		"borrar_entidad":
			if a["entidad"] == "":
				_cardinal.borrar_esta_entidad(entidad)
			else:
				_cardinal.borrar_entidad(a["entidad"])
		"memoria":
			if entidad.memoria.size() < MAX_MEMORIA or entidad.memoria.has(a["nombre"]):
				entidad.memoria[a["nombre"]] = Formula.evaluar(a["valor"], v)
		"sumar_puntos":
			_cardinal.sumar_puntos(jugador, roundi(Formula.evaluar(a["valor"], v)))
		"poner_equipo":
			_cardinal.poner_equipo(jugador, a["equipo"])
		"terminar_ronda":
			_cardinal.terminar_ronda()
		"poner_voxel":
			var p: Array = a["pos"]
			_cardinal.poner_voxel_en(Formula.evaluar(p[0], v), Formula.evaluar(p[1], v), Formula.evaluar(p[2], v), a["material"])
		"empujar_entidad":
			var vel := []
			for f in a["velocidad"]:
				vel.append(Formula.evaluar(f, v))
			if a["entidad"] == "":
				if entidad != null:
					_cardinal.empujar(entidad, vel)
			else:
				_cardinal.empujar_entidad(a["entidad"], vel)
		"lanzar":
			var pos := []
			var vel := []
			for f in a["pos"]:
				pos.append(Formula.evaluar(f, v))
			for f in a["velocidad"]:
				vel.append(Formula.evaluar(f, v))
			_cardinal.lanzar(a["entidad_tipo"], pos, vel, entidad if entidad != null else jugador)
		"wasm":
			var numeros := []
			for f in a["args"]:
				numeros.append(Formula.evaluar(f, v))
			_llamar_wasm(a["modulo"], a["funcion"], numeros, v, jugador, entidad)
		"anunciar":
			var texto := _rellenar(a["texto"], v, jugador)
			if a["a_todos"] or jugador == null:
				_cardinal.anuncio_a_todos(texto)
			else:
				_cardinal.anuncio_a(jugador, texto)
		"aparecer_enemigo":
			if _enemigos_de_eventos < MAX_ENEMIGOS_DE_EVENTOS:
				_enemigos_de_eventos += 1
				_cardinal.aparecer_enemigo_de_evento(a["enemigo"], a["pos"])


# --- Código avanzado en WebAssembly (especificacion/wasm.md; como juego.rs) ---------

## Carga cada recurso de tipo «wasm» una vez (con su función `start`).
func cargar_wasm(cardinal: Node, bytes_por_nombre: Dictionary) -> void:
	_cardinal = cardinal
	for nombre in bytes_por_nombre:
		var anf := {"variables": {}, "pedidos": []}
		var r := Wasm.cargar(bytes_por_nombre[nombre], anf)
		if not r["ok"]:
			push_warning("[WASM] %s: %s" % [nombre, r["motivo"]])
			continue
		modulos_wasm[nombre] = r["modulo"]
		_aplicar_pedidos_wasm(nombre, anf["pedidos"], null, null)
	if not modulos_wasm.is_empty():
		print("[WASM] %d módulos de código avanzado listos." % modulos_wasm.size())


## Llama a una función de un módulo y hace lo que pidió (si no falló).
func _llamar_wasm(nombre: String, funcion: String, numeros: Array, variables: Dictionary, jugador: Node, entidad: Node) -> void:
	var segundo := int(Time.get_ticks_msec() / 1000)
	if segundo != _segundo_wasm:
		_segundo_wasm = segundo
		_pasos_wasm = 0
	if _pasos_wasm >= MAX_PASOS_WASM_POR_SEGUNDO:
		push_warning("[WASM] %s.%s: demasiados pasos en este segundo; no se hace." % [nombre, funcion])
		return
	var m = modulos_wasm.get(nombre)
	if m == null:
		return
	var anf := {"variables": variables.duplicate(), "pedidos": []}
	var r: Dictionary = m.llamar_con_numeros(funcion, numeros, anf)
	_pasos_wasm += m.pasos
	if not r["ok"]:
		push_warning("[WASM] %s.%s: %s" % [nombre, funcion, r["motivo"]])
		return
	_aplicar_pedidos_wasm(nombre, anf["pedidos"], jugador, entidad)


func _aplicar_pedidos_wasm(nombre: String, pedidos: Array, jugador: Node, entidad: Node) -> void:
	for p in pedidos:
		match p[0]:
			"mensaje":
				if p[2] or jugador == null:
					_cardinal.mensaje_a_todos(p[1])
				else:
					_cardinal.mensaje_a(jugador, p[1])
			"anunciar":
				if p[2] or jugador == null:
					_cardinal.anuncio_a_todos(p[1])
				else:
					_cardinal.anuncio_a(jugador, p[1])
			"cambiar":
				var n: String = p[1]
				if n.begins_with("mundo.") and _variables.has(n.substr(6)):
					_variables[n.substr(6)] = float(p[2])
					_cardinal.variable_cambiada(n.substr(6))
				elif n.begins_with("memoria.") and entidad != null and is_instance_valid(entidad):
					var k := n.substr(8)
					if entidad.memoria.size() < MAX_MEMORIA or entidad.memoria.has(k):
						entidad.memoria[k] = float(p[2])
			"sumar_puntos":
				if jugador != null:
					_cardinal.sumar_puntos(jugador, roundi(float(p[1])))
			"dar_objeto":
				if jugador != null and _catalogo.has(p[1]):
					for _k in int(p[2]):
						jugador.dar_objeto(p[1])
			"registrar":
				print("[WASM] %s: %s" % [nombre, p[1]])


## El valor de una variable del mundo (0 si no existe).
func valor_variable(nombre: String) -> float:
	return float(_variables.get(nombre, 0.0))


# --- Código por entidad ----------------------------------------------------------

## ¿El tipo de entidad tiene código para ese suceso?
func tiene_codigo(tipo: String, suceso: String) -> bool:
	return _codigos.has(tipo) and _codigos[tipo].has(suceso)


## Algo le pasó a una entidad: ejecuta el código de su tipo para ese suceso (si lo tiene).
##   jugador: quien la tocó, la usó, la golpeó o pulsó la tecla (null en «cada»).
##   extra: variables del suceso ({danio_recibido} o {tecla}).
func ejecutar_entidad(entidad: Node, suceso: String, jugador: Node, extra := {}) -> void:
	if not tiene_codigo(entidad.tipo, suceso):
		return
	var ahora_s := int(Time.get_ticks_msec() / 1000)
	if ahora_s != _segundo_ejecuciones:
		_segundo_ejecuciones = ahora_s
		_ejecuciones_segundo = 0
	_ejecuciones_segundo += 1
	if _ejecuciones_segundo > MAX_EJECUCIONES_POR_SEGUNDO:
		if _ejecuciones_segundo == MAX_EJECUCIONES_POR_SEGUNDO + 1:
			push_warning("[Eventos] Demasiados códigos de entidad por segundo (máximo %d): se ignoran." % MAX_EJECUCIONES_POR_SEGUNDO)
		return
	if _en_curso >= MAX_EN_CURSO:
		push_warning("[Eventos] Demasiadas secuencias a la vez: se ignora el código '%s' de '%s'." % [suceso, entidad.tipo])
		return
	_ejecutar_codigo(_codigos[entidad.tipo][suceso]["programa"], jugador.peer_id if jugador else 0,
		"%s (%s)" % [entidad.tipo, suceso], entidad, extra)


## Reloj de un tipo con código «cada»: lo ejecutan todas sus entidades, en el orden en que nacieron.
func _cada_de_tipo(tipo: String) -> void:
	for entidad in _cardinal.entidades_de_tipo(tipo):
		ejecutar_entidad(entidad, "cada", null)


## Un enemigo creado por un evento fue derrotado (deja sitio para otros).
func enemigo_de_evento_derrotado() -> void:
	_enemigos_de_eventos = maxi(0, _enemigos_de_eventos - 1)


# --- Zonas -------------------------------------------------------------------------

## Cada cuadro: quién entra o sale de cada zona.
func revisar_zonas(jugadores: Array) -> void:
	if _zonas.is_empty():
		return
	for jugador in jugadores:
		if jugador.vida <= 0:
			continue
		var antes: Dictionary = _dentro.get(jugador.peer_id, {})
		var ahora := {}
		for nombre in _zonas:
			if _contiene(_zonas[nombre], jugador.position):
				ahora[nombre] = true
		_dentro[jugador.peer_id] = ahora
		for nombre in ahora:
			if not antes.has(nombre):
				disparar("entrar_zona", jugador, {"zona": nombre})
		for nombre in antes:
			if not ahora.has(nombre):
				disparar("salir_zona", jugador, {"zona": nombre})


func olvidar(peer: int) -> void:
	_dentro.erase(peer)


static func _contiene(z: Dictionary, p: Vector3) -> bool:
	if z.has("centro"):
		var c: Vector3 = z["centro"]
		return Vector2(p.x - c.x, p.z - c.z).length() <= z["radio"] and absf(p.y - c.y) <= z["alto"]
	var minimo: Vector3 = z["pos"] - z["tam"] / 2.0
	var maximo: Vector3 = z["pos"] + z["tam"] / 2.0
	return p.x >= minimo.x and p.x <= maximo.x and p.y >= minimo.y - 0.1 and p.y <= maximo.y \
		and p.z >= minimo.z and p.z <= maximo.z


# --- Variables de las fórmulas ---------------------------------------------------------

func _variables_para(jugador: Node, entidad: Node = null, extra := {}) -> Dictionary:
	var v := {"jugadores": _cardinal.cantidad_jugadores()}
	v.merge(_cardinal.variables_partida(jugador))
	v.merge(_cardinal.ultimo_voxel)
	if entidad != null and is_instance_valid(entidad):
		v["entidad.x"] = entidad.position.x
		v["entidad.y"] = entidad.position.y
		v["entidad.z"] = entidad.position.z
		v["entidad.giro"] = entidad.rotation_degrees.y
		v["entidad.vida"] = float(entidad.vida)
		v["entidad.vida_max"] = float(entidad.vida_max)
		var vel: Array = _cardinal.velocidad_de(entidad)
		v["entidad.vx"] = float(vel[0])
		v["entidad.vy"] = float(vel[1])
		v["entidad.vz"] = float(vel[2])
		for n in entidad.memoria:
			v["memoria." + str(n)] = entidad.memoria[n]
	for k in extra:
		v[k] = float(extra[k])
	for nombre in _variables:
		v["mundo." + nombre] = _variables[nombre]
	if jugador:
		v["jugador.nivel"] = jugador.nivel
		for id in jugador.stats:
			v["jugador." + id] = jugador.stats[id]
		v["jugador.vida_actual"] = jugador.vida
		for id in jugador.recursos:
			v["jugador." + id + "_actual"] = jugador.recursos[id]
		for id in jugador.inventario:
			v["objeto." + str(id)] = jugador.inventario[id]
		var prefijo := _clave_marca("")
		for clave in jugador.marcas:
			if str(clave).begins_with(prefijo):
				v["marca." + str(clave).trim_prefix(prefijo)] = jugador.marcas[clave]
			# Pasaporte: las marcas de todos los mundos, para leer ("pasaporte.desierto.llave").
			v["pasaporte." + str(clave).replace("/", ".")] = jugador.marcas[clave]
		for mundo in jugador.visitados:
			v["visitado." + str(mundo)] = int(jugador.visitados[mundo].get("veces", 0))
		for clave in jugador.logros:
			v["logro." + str(clave).replace("/", ".")] = 1
		v["jugador.logros"] = jugador.logros.size()
	return v


## Las marcas se guardan en el personaje como "mundo/nombre": cada mundo las suyas.
func _clave_marca(nombre: String) -> String:
	return "%s/%s" % [_cardinal.id_mundo(), nombre]


## "{jugador}" y cualquier variable entre llaves: "{mundo.derrotas}", "{marca.visitas}"...
func _rellenar(texto: String, v: Dictionary, jugador: Node) -> String:
	var resultado := texto.replace("{jugador}", jugador.nombre if jugador else "")
	for clave in v:
		var numero: float = v[clave]
		var bonito := str(int(numero)) if is_equal_approx(numero, roundf(numero)) else "%.1f" % numero
		resultado = resultado.replace("{%s}" % clave, bonito)
	return resultado
