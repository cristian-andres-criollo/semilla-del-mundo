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

const MAX_EVENTOS := 200
const MAX_ACCIONES := 20
const MAX_ZONAS := 100
const MAX_VARIABLES := 100
const MAX_MARCAS := 100            # por jugador y mundo
const MAX_ESPERA_S := 300.0
const MAX_EN_CURSO := 100          # secuencias de acciones a la vez (con "esperar")
const MAX_ACCIONES_POR_SEGUNDO := 400
const MAX_ENEMIGOS_DE_EVENTOS := 50
const MIN_CADA_S := 1.0

const DISPARADORES := ["inicio", "cada", "entrar_mundo", "entrar_zona", "salir_zona",
	"derrotar", "recoger", "hablar", "morir"]
const ACCIONES := ["mensaje", "dar_objeto", "quitar_objeto", "dar_experiencia", "restaurar", "danio",
	"teletransportar", "variable", "marca", "mover_bloque", "ocultar_bloque", "mostrar_bloque",
	"aparecer_enemigo", "esperar", "sonido", "logro", "cambiar_entidad"]
## Acciones que necesitan a un jugador (no valen en "inicio" ni "cada").
const DEL_JUGADOR := ["dar_objeto", "quitar_objeto", "dar_experiencia", "restaurar", "danio",
	"teletransportar", "marca", "logro"]
const MAX_LOGROS := 100  # por mundo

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
		var con_jugador := not cuando in ["inicio", "cada"]
		var ev := {"id": str(e.get("id", "evento_%d" % (i + 1))), "cuando": cuando, "indice": i,
			"una_vez": bool(e.get("una_vez", false)), "una_vez_por_jugador": bool(e.get("una_vez_por_jugador", false)),
			"espera": clampf(float(e.get("espera", 0.0)), 0.0, 3600.0)}
		match cuando:
			"entrar_zona", "salir_zona":
				if not zonas_ok.has(str(e.get("zona", ""))):
					return "%s usa la zona '%s', que no está en 'zonas'" % [nombre_evento, e.get("zona", "")]
				ev["zona"] = str(e["zona"])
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
	return {"eventos": compilados, "variables": variables, "zonas": zonas_ok}


static func _compilar_accion(a: Variant, donde: String, con_jugador: bool, permitidas: Array,
		variables: Dictionary, catalogo: Dictionary, estadisticas: Array, ids_bloques: Dictionary,
		tipos_enemigo: Dictionary) -> Variant:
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
		return "%s: '%s' necesita un jugador, y este evento no lo tiene ('inicio' o 'cada')" % [donde, tipo]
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
		"sonido":
			var error_sonido := Recursos.comprobar_uso(_datos_validando, v, "sonido", donde)
			if error_sonido != "":
				return error_sonido
			r["sonido"] = str(v)
			r["a_todos"] = str(a.get("a", "jugador" if con_jugador else "todos")) == "todos" or not con_jugador
		"cambiar_entidad":
			var i := _indice_entidad(_datos_validando, str(v))
			if i < 0:
				return "%s: no hay ninguna entidad con \"id\": \"%s\"" % [donde, v]
			var cambios: Variant = a.get("componentes")
			if not cambios is Dictionary or cambios.is_empty():
				return "%s: 'cambiar_entidad' necesita \"componentes\": { componente: { campo: valor } }" % donde
			var recursos: Variant = _datos_validando.get("recursos", {})
			var error := Entidades.validar_cambios(str(v), Entidades.de_entidad(_datos_validando, i), cambios, catalogo,
				recursos if recursos is Dictionary else {})
			if error != "":
				return "%s: %s" % [donde, error]
			r["entidad"] = str(v)
			r["componentes"] = cambios.duplicate(true)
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
	var p := ["jugadores"]
	for nombre in variables:
		p.append("mundo." + str(nombre))
	if con_jugador:
		p.append("jugador.nivel")
		p.append("jugador.logros")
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
		for prefijo in ["pasaporte.", "visitado.", "logro."]:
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
	var r: Variant = _compilar(datos, catalogo, estadisticas)
	if r is String:
		push_error("[Eventos] " + r)  # no debería pasar: el mundo ya se validó al cargarlo
		return
	_eventos = r["eventos"]
	_variables = (r["variables"] as Dictionary).duplicate()
	_zonas = r["zonas"]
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
		for k in ["zona", "enemigo", "objeto", "npc"]:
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


## Ejecuta el código de un evento (core/codigo.gd). "esperar" pausa solo este código.
func _ejecutar_codigo(programa: Array, peer: int, id_evento: String) -> void:
	_en_curso += 1
	var estado := Codigo.nuevo_estado()
	var leer := func() -> Dictionary:
		return _variables_para(_cardinal.jugador_de(peer) if peer != 0 else null)
	while is_inside_tree():
		var r := Codigo.avanzar(programa, estado, leer, _accion_de_codigo.bind(peer))
		if r.has("esperar"):
			await get_tree().create_timer(r["esperar"]).timeout
			continue
		if r.has("cortado"):
			push_warning("[Eventos] El código de '%s' se cortó: %s." % [id_evento, {"pasos": "demasiados pasos",
				"acciones": "demasiadas acciones", "segundo": "demasiadas acciones por segundo en el mundo"}[r["cortado"]]])
		break
	_en_curso -= 1


func _accion_de_codigo(a: Dictionary, locales: Dictionary, peer: int) -> bool:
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
	_accion(a, jugador, locales)
	return true


func _accion(a: Dictionary, jugador: Node, locales := {}) -> void:
	var v := _variables_para(jugador)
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
			_cardinal.cambiar_entidad(a["entidad"], a["componentes"])
		"aparecer_enemigo":
			if _enemigos_de_eventos < MAX_ENEMIGOS_DE_EVENTOS:
				_enemigos_de_eventos += 1
				_cardinal.aparecer_enemigo_de_evento(a["enemigo"], a["pos"])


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

func _variables_para(jugador: Node) -> Dictionary:
	var v := {"jugadores": _cardinal.cantidad_jugadores()}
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
