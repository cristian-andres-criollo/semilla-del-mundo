extends RefCounted
## Piezas compartidas (S25, especificacion/piezas.md): uno o más tipos de entidad con todo lo que usan
## (objetos propios, variables del mundo, modelos, texturas, sonidos y módulos wasm, con sus archivos dentro),
## en un archivo `.pieza` que se guarda en la biblioteca, se pasa a otra persona y se importa en otro mundo.
##
##   {"formato": "semilla-pieza", "version": 1, "nombre": "Cofre con llave", "descripcion": "…", "autor": "…",
##    "tipos_entidad": {…}, "objetos": {…}, "variables": {…}, "eventos": […],
##    "recursos": {"cofre": {"tipo": "modelo", "archivo": "cofre.glb", "datos": "<base64>"}}}

const Recursos = preload("res://core/recursos.gd")
const Mundo = preload("res://core/mundo.gd")
const Kit = preload("res://core/kit.gd")

const FORMATO := "semilla-pieza"
const VERSION := 1
const CLAVES := ["formato", "version", "nombre", "descripcion", "autor", "tipos_entidad", "objetos", "variables",
	"eventos", "recursos"]
const MAX_BYTES := 16 * 1024 * 1024   # todos los archivos de la pieza juntos
const MAX_TIPOS := 50
const MAX_EVENTOS := 50
const CARPETA := "user://piezas"

static var _re_wasm := RegEx.create_from_string("wasm\\(\\s*\"([a-z_][a-z0-9_]*)\"")
static var _re_crear := RegEx.create_from_string("crear_entidad\\(\\s*\"([a-z_][a-z0-9_]*)\"")
static var _re_objeto := RegEx.create_from_string("objeto\\.([a-z_][a-z0-9_]*)")
static var _re_mundo := RegEx.create_from_string("mundo\\.([a-z_][a-z0-9_]*)")
static var _re_nombre := RegEx.create_from_string("^[a-z_][a-z0-9_]{0,29}$")


# --- Exportar ------------------------------------------------------------------------

## Arma una pieza con los tipos de entidad `tipos` del mundo `d` (y los tipos que crean con crear_entidad), los
## eventos de índices `eventos`, y todo lo que usan. leer_recurso(nombre) -> PackedByteArray: los bytes del
## archivo de un recurso del mundo (vacío si no está).
## Devuelve {ok: true, pieza} o {ok: false, motivo}.
static func exportar(d: Dictionary, tipos: Array, meta: Dictionary, leer_recurso: Callable, eventos := []) -> Dictionary:
	var todos: Dictionary = d.get("tipos_entidad", {}) if d.get("tipos_entidad") is Dictionary else {}
	if tipos.is_empty() and eventos.is_empty():
		return {"ok": false, "motivo": "elige al menos un tipo de entidad"}
	var elegidos := {}
	var pendientes: Array = tipos.duplicate()
	while not pendientes.is_empty():
		var t := str(pendientes.pop_back())
		if elegidos.has(t):
			continue
		if not todos.has(t):
			return {"ok": false, "motivo": "no hay un tipo de entidad '%s' en el mundo" % t}
		elegidos[t] = todos[t].duplicate(true)
		for otro in _encontrar(_re_crear, _textos_de(todos[t])):
			if todos.has(otro) and not elegidos.has(otro):
				pendientes.append(otro)
	var lista_eventos := []
	var todos_eventos: Array = d.get("eventos", []) if d.get("eventos") is Array else []
	for i in eventos:
		if int(i) < 0 or int(i) >= todos_eventos.size():
			return {"ok": false, "motivo": "no hay un evento %d" % (int(i) + 1)}
		lista_eventos.append(todos_eventos[int(i)].duplicate(true))
	# Lo que usan: textos de código y valores de los componentes.
	var textos: Array[String] = []
	for t in elegidos:
		textos.append_array(_textos_de(elegidos[t]))
	textos.append(JSON.stringify(lista_eventos))
	var propios: Dictionary = d.get("objetos", {}) if d.get("objetos") is Dictionary else {}
	var objetos := {}
	for id in _objetos_usados(elegidos, textos):
		if propios.has(id):
			objetos[id] = propios[id].duplicate(true)
	var del_mundo: Dictionary = d.get("variables", {}) if d.get("variables") is Dictionary else {}
	var variables := {}
	for v in _encontrar(_re_mundo, textos):
		if del_mundo.has(v):
			variables[v] = del_mundo[v]
	for e in lista_eventos:
		if e is Dictionary:
			for a in e.get("hacer", []):
				if a is Dictionary and a.has("variable") and del_mundo.has(str(a["variable"])):
					variables[str(a["variable"])] = del_mundo[str(a["variable"])]
	var declarados: Dictionary = d.get("recursos", {}) if d.get("recursos") is Dictionary else {}
	var recursos := {}
	var total := 0
	for nombre in _recursos_usados(elegidos, textos):
		if not declarados.has(nombre):
			continue
		var bytes: PackedByteArray = leer_recurso.call(nombre)
		if bytes.is_empty():
			return {"ok": false, "motivo": "falta el archivo del recurso '%s'" % nombre}
		total += bytes.size()
		if total > MAX_BYTES:
			return {"ok": false, "motivo": "los archivos de la pieza pasan de %d MB" % (MAX_BYTES / 1048576)}
		recursos[nombre] = {"tipo": declarados[nombre]["tipo"], "archivo": declarados[nombre]["archivo"],
			"datos": Marshalls.raw_to_base64(bytes)}
	var pieza := {"formato": FORMATO, "version": VERSION, "nombre": str(meta.get("nombre", ", ".join(tipos))).left(60),
		"tipos_entidad": elegidos}
	for k in ["descripcion", "autor"]:
		if str(meta.get(k, "")) != "":
			pieza[k] = str(meta[k]).left(500 if k == "descripcion" else 60)
	if not objetos.is_empty():
		pieza["objetos"] = objetos
	if not variables.is_empty():
		pieza["variables"] = variables
	if not lista_eventos.is_empty():
		pieza["eventos"] = lista_eventos
	if not recursos.is_empty():
		pieza["recursos"] = recursos
	var error := validar(pieza)
	if error != "":
		return {"ok": false, "motivo": error}
	return {"ok": true, "pieza": pieza}


static func _objetos_usados(tipos: Dictionary, textos: Array[String]) -> Array:
	var usados := _encontrar(_re_objeto, textos)
	for t in tipos:
		var comps: Dictionary = tipos[t].get("componentes", {}) if tipos[t].get("componentes") is Dictionary else {}
		if comps.get("recogible") is Dictionary and comps["recogible"].has("objeto"):
			usados.append(str(comps["recogible"]["objeto"]))
		if comps.get("vida") is Dictionary:
			for s in comps["vida"].get("soltar", []):
				if s is Dictionary and s.has("objeto"):
					usados.append(str(s["objeto"]))
	for texto in textos:   # acciones dar_objeto("x"), quitar_objeto("x") y los "objeto" de los eventos
		for m in RegEx.create_from_string("(?:dar_objeto|quitar_objeto)\\(\\s*\"([a-z_][a-z0-9_]*)\"").search_all(texto):
			usados.append(m.get_string(1))
		for m in RegEx.create_from_string("\"(?:dar_objeto|quitar_objeto|objeto)\":\"([a-z_][a-z0-9_]*)\"").search_all(texto):
			usados.append(m.get_string(1))
	return usados


static func _recursos_usados(tipos: Dictionary, textos: Array[String]) -> Array:
	var usados := _encontrar(_re_wasm, textos)
	for t in tipos:
		var comps: Dictionary = tipos[t].get("componentes", {}) if tipos[t].get("componentes") is Dictionary else {}
		if comps.get("modelo") is Dictionary and comps["modelo"].has("recurso"):
			usados.append(str(comps["modelo"]["recurso"]))
	return usados


## Los textos de código de un tipo de entidad.
static func _textos_de(t: Variant) -> Array[String]:
	var textos: Array[String] = []
	if t is Dictionary and t.get("codigo") is Dictionary:
		for suceso in t["codigo"]:
			var c: Variant = t["codigo"][suceso]
			textos.append(str(c.get("codigo", "")) if c is Dictionary else str(c))
	return textos


static func _encontrar(re: RegEx, textos: Array) -> Array:
	var r := []
	for texto in textos:
		for m in re.search_all(str(texto)):
			if not r.has(m.get_string(1)):
				r.append(m.get_string(1))
	return r


# --- Revisar -------------------------------------------------------------------------

## "" si la pieza está bien formada (sus archivos se revisan como los del servidor), o el problema.
## Que encaje en un mundo lo dice importar().
static func validar(p: Variant) -> String:
	if not p is Dictionary or p.get("formato") != FORMATO:
		return "no es una pieza de la Semilla (falta \"formato\": \"%s\")" % FORMATO
	if not (p.get("version") is int or p.get("version") is float) or int(p["version"]) != VERSION:
		return "la pieza es de una versión que este programa no conoce (%s)" % p.get("version")
	for k in p:
		if not str(k) in CLAVES:
			return "la pieza tiene una sección desconocida '%s' (hay: %s)" % [k, ", ".join(CLAVES)]
	if not p.get("nombre") is String or str(p["nombre"]).strip_edges() == "" or str(p["nombre"]).length() > 60:
		return "la pieza necesita un 'nombre' (hasta 60 letras)"
	for k in ["tipos_entidad", "objetos", "variables", "recursos"]:
		if p.has(k) and not p[k] is Dictionary:
			return "'%s' de la pieza debe ser un objeto { }" % k
	if p.has("eventos") and (not p["eventos"] is Array or p["eventos"].size() > MAX_EVENTOS):
		return "'eventos' de la pieza debe ser una lista de hasta %d eventos" % MAX_EVENTOS
	var tipos: Dictionary = p.get("tipos_entidad", {})
	if tipos.size() > MAX_TIPOS:
		return "la pieza tiene más de %d tipos de entidad" % MAX_TIPOS
	if tipos.is_empty() and p.get("eventos", []).is_empty():
		return "la pieza no trae tipos de entidad ni eventos"
	for k in ["tipos_entidad", "objetos", "variables", "recursos"]:
		for nombre in p.get(k, {}):
			if not _re_nombre.search(str(nombre)):
				return "el nombre '%s' de '%s' no es válido (minúsculas, números y _)" % [nombre, k]
	var total := 0
	var recursos: Dictionary = p.get("recursos", {})
	for nombre in recursos:
		var r: Variant = recursos[nombre]
		if not r is Dictionary or not r.get("datos") is String or not r.get("archivo") is String \
				or not Recursos.TIPOS.has(str(r.get("tipo", ""))):
			return "el recurso '%s' de la pieza necesita 'tipo', 'archivo' y 'datos'" % nombre
		var bytes := Marshalls.base64_to_raw(r["datos"])
		total += bytes.size()
		if total > MAX_BYTES:
			return "los archivos de la pieza pasan de %d MB" % (MAX_BYTES / 1048576)
		var revision := Recursos.validar(str(r["tipo"]), str(r["archivo"]).get_extension().to_lower(), bytes)
		if not revision["ok"]:
			return "el recurso '%s' de la pieza: %s" % [nombre, revision["motivo"]]
	return ""


# --- Importar ------------------------------------------------------------------------

## Mete la pieza en (una copia de) el mundo `d`. Si un tipo de entidad ya existe y es distinto, entra con otro
## nombre (y su código que lo crea se ajusta); un objeto, variable o recurso con el mismo nombre y lo mismo se
## comparte, y si es distinto también entra con otro nombre (y se ajustan los tipos, el código y los eventos de
## la pieza). leer_archivo(archivo) -> PackedByteArray: el archivo con ese nombre en la carpeta del mundo
## (vacío si no hay).
## Devuelve {ok: true, datos, renombrados: {"tipo:x": "x_2"…}, archivos: {archivo: bytes}, tipos: [nombres]}
## o {ok: false, motivo}. El mundo resultante se revisa con Mundo.validar.
static func importar(d: Dictionary, p: Dictionary, leer_archivo: Callable) -> Dictionary:
	var error := validar(p)
	if error != "":
		return {"ok": false, "motivo": error}
	var datos := d.duplicate(true)
	var pieza := p.duplicate(true)
	var renombrados := {}
	# Recursos, objetos y variables: igual se comparte; distinto entra con otro nombre.
	var mundo_recursos: Dictionary = datos.get("recursos", {}) if datos.get("recursos") is Dictionary else {}
	var archivos := {}
	for nombre in pieza.get("recursos", {}).keys():
		var r: Dictionary = pieza["recursos"][nombre]
		var bytes := Marshalls.base64_to_raw(r["datos"])
		var nuevo := str(nombre)
		if mundo_recursos.has(nuevo):
			if mundo_recursos[nuevo].get("tipo") == r["tipo"] and leer_archivo.call(str(mundo_recursos[nuevo].get("archivo", ""))) == bytes:
				continue   # el mismo archivo: se comparte
			nuevo = _libre(nuevo, mundo_recursos)
			renombrados["recurso:" + str(nombre)] = nuevo
		var archivo := str(r["archivo"])
		var base := archivo.get_basename()
		var n := 2
		while not (leer_archivo.call(archivo) as PackedByteArray).is_empty() or archivos.has(archivo):
			archivo = "%s_%d.%s" % [base, n, r["archivo"].get_extension()]
			n += 1
		archivos[archivo] = bytes
		mundo_recursos[nuevo] = {"tipo": r["tipo"], "archivo": archivo}
	var mundo_objetos: Dictionary = datos.get("objetos", {}) if datos.get("objetos") is Dictionary else {}
	for id in pieza.get("objetos", {}).keys():
		var o: Variant = pieza["objetos"][id]
		var nuevo := _igual_o_libre(str(id), o, mundo_objetos)
		if nuevo != str(id):
			renombrados["objeto:" + str(id)] = nuevo
		mundo_objetos[nuevo] = o
	var mundo_variables: Dictionary = datos.get("variables", {}) if datos.get("variables") is Dictionary else {}
	for v in pieza.get("variables", {}).keys():
		if mundo_variables.has(v):
			continue   # una variable con el mismo nombre se comparte (su valor inicial es el del mundo)
		mundo_variables[v] = pieza["variables"][v]
	var mundo_tipos: Dictionary = datos.get("tipos_entidad", {}) if datos.get("tipos_entidad") is Dictionary else {}
	# Los tipos: primero se decide su nombre (comparándolos ya con los objetos y recursos ajustados; dos vueltas,
	# porque un tipo renombrado cambia el código de los que lo crean).
	for vuelta in 2:
		for t in pieza.get("tipos_entidad", {}).keys():
			var ajustado: Variant = _ajustar(pieza["tipos_entidad"][t], renombrados)
			var nuevo := _igual_o_libre(str(t), ajustado, mundo_tipos, pieza["tipos_entidad"])
			if nuevo != str(t):
				renombrados["tipo:" + str(t)] = nuevo
			else:
				renombrados.erase("tipo:" + str(t))
	# Ajusta los nombres en lo que trae la pieza.
	var tipos_finales: Array[String] = []
	for t in pieza.get("tipos_entidad", {}).keys():
		var nuevo_t: String = renombrados.get("tipo:" + str(t), str(t))
		var tipo: Dictionary = _ajustar(pieza["tipos_entidad"][t], renombrados)
		if not mundo_tipos.has(nuevo_t):
			mundo_tipos[nuevo_t] = tipo
		tipos_finales.append(nuevo_t)
	var mundo_eventos: Array = datos.get("eventos", []) if datos.get("eventos") is Array else []
	for e in pieza.get("eventos", []):
		mundo_eventos.append(_ajustar(e, renombrados))
	for par in [["recursos", mundo_recursos], ["objetos", mundo_objetos], ["variables", mundo_variables],
			["tipos_entidad", mundo_tipos]]:
		if not par[1].is_empty():
			datos[par[0]] = par[1]
	if not mundo_eventos.is_empty():
		datos["eventos"] = mundo_eventos
	error = Mundo.validar(datos)
	if error != "":
		return {"ok": false, "motivo": "la pieza no encaja en este mundo: " + error}
	return {"ok": true, "datos": datos, "renombrados": renombrados, "archivos": archivos, "tipos": tipos_finales}


## El nombre con que entra algo de la pieza: el suyo si está libre o si ya hay lo mismo con ese nombre; si no,
## una variante («cofre_2», «cofre_3»…) que ya tenga lo mismo; si no, la primera variante libre.
static func _igual_o_libre(base: String, valor: Variant, ocupados: Dictionary, tambien := {}) -> String:
	if not ocupados.has(base) or ocupados[base] == valor:
		return base
	for n in range(2, 100):
		var nombre := "%s_%d" % [base.left(26), n]
		if ocupados.get(nombre) == valor:
			return nombre
	return _libre(base, ocupados, tambien)


## Un nombre libre a partir de `base` («cofre» -> «cofre_2»).
static func _libre(base: String, ocupados: Dictionary, tambien := {}) -> String:
	var n := 2
	var nombre := "%s_%d" % [base.left(26), n]
	while ocupados.has(nombre) or tambien.has(nombre):
		n += 1
		nombre = "%s_%d" % [base.left(26), n]
	return nombre


## Cambia los nombres renombrados dentro de un tipo de entidad o un evento (componentes, código y acciones).
static func _ajustar(x: Variant, renombrados: Dictionary) -> Variant:
	if renombrados.is_empty():
		return x
	if x is Dictionary:
		var r := {}
		for k in x:
			var v: Variant = x[k]
			if v is String and str(k) in ["objeto", "dar_objeto", "quitar_objeto"] and renombrados.has("objeto:" + v):
				r[k] = renombrados["objeto:" + v]
			elif v is String and str(k) == "recurso" and renombrados.has("recurso:" + v):
				r[k] = renombrados["recurso:" + v]
			elif v is String and str(k) == "crear_entidad" and renombrados.has("tipo:" + v):
				r[k] = renombrados["tipo:" + v]
			else:
				r[k] = _ajustar(v, renombrados)
		return r
	if x is Array:
		return x.map(func(v: Variant) -> Variant: return _ajustar(v, renombrados))
	if x is String:
		var texto: String = x
		for clave in renombrados:
			var tipo := str(clave).get_slice(":", 0)
			var viejo := str(clave).get_slice(":", 1)
			var nuevo := str(renombrados[clave])
			match tipo:
				"tipo":
					texto = RegEx.create_from_string("crear_entidad\\(\\s*\"%s\"" % viejo).sub(texto, "crear_entidad(\"%s\"" % nuevo, true)
				"objeto":
					texto = RegEx.create_from_string("\\bobjeto\\.%s\\b" % viejo).sub(texto, "objeto." + nuevo, true)
					texto = RegEx.create_from_string("(dar_objeto|quitar_objeto)\\(\\s*\"%s\"" % viejo).sub(texto, "$1(\"%s\"" % nuevo, true)
				"recurso":
					texto = RegEx.create_from_string("wasm\\(\\s*\"%s\"" % viejo).sub(texto, "wasm(\"%s\"" % nuevo, true)
		return texto
	return x


# --- Biblioteca de piezas (en esta PC) --------------------------------------------------

## Guarda una pieza en la biblioteca. Devuelve la ruta, o "" si no se pudo.
static func guardar(pieza: Dictionary, nombre_archivo: String, carpeta := CARPETA) -> String:
	DirAccess.make_dir_recursive_absolute(carpeta)
	var limpio := Kit.id_desde_nombre(nombre_archivo)
	var ruta := "%s/%s.pieza" % [carpeta, limpio.left(40) if limpio != "" else "pieza"]
	var f := FileAccess.open(ruta, FileAccess.WRITE)
	if f == null:
		return ""
	f.store_string(JSON.stringify(pieza, "\t"))
	f.close()
	return ruta


## Lee una pieza de un archivo. {ok: true, pieza} o {ok: false, motivo}.
static func leer(ruta: String) -> Dictionary:
	if not FileAccess.file_exists(ruta):
		return {"ok": false, "motivo": "no existe el archivo %s" % ruta}
	if FileAccess.get_size(ruta) > MAX_BYTES * 2:
		return {"ok": false, "motivo": "el archivo es demasiado grande para ser una pieza"}
	var json := JSON.new()
	if json.parse(FileAccess.get_file_as_string(ruta)) != OK:
		return {"ok": false, "motivo": "el archivo no es una pieza (no se puede leer: %s)" % json.get_error_message()}
	var error := validar(json.data)
	if error != "":
		return {"ok": false, "motivo": error}
	return {"ok": true, "pieza": json.data}


## Las piezas de la biblioteca: [{ruta, nombre, descripcion, tipos}], por nombre.
static func listar(carpeta := CARPETA) -> Array:
	var lista := []
	var dir := DirAccess.open(carpeta)
	if dir == null:
		return lista
	for archivo in dir.get_files():
		if not archivo.ends_with(".pieza"):
			continue
		var r := leer("%s/%s" % [carpeta, archivo])
		if r["ok"]:
			lista.append({"ruta": "%s/%s" % [carpeta, archivo], "nombre": r["pieza"]["nombre"],
				"descripcion": r["pieza"].get("descripcion", ""), "tipos": r["pieza"].get("tipos_entidad", {}).keys()})
	lista.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return str(a["nombre"]) < str(b["nombre"]))
	return lista
