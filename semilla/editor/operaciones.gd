extends RefCounted
## Operaciones de edición: la única forma de cambiar un mundo en el editor.
##
## Cada cambio (poner o borrar un bloque, mover la aparición, cambiar el cielo…)
## es un diccionario pequeño, una "operación". Así el mismo código sirve para
## editar a solas y para editar en red (editor/colaboracion.gd):
##   - sanear():   revisa una operación que llegó de afuera (tipos, límites, textos)
##                 y arma una copia limpia; lo que no conoce lo descarta.
##   - aplicar():  cambia los datos del mundo y devuelve la operación inversa.
##   - procesar(): sanear + completar + aplicar + Mundo.validar(). Si el mundo
##                 dejaría de ser válido, se revierte y se rechaza. Lo usa el
##                 anfitrión (y el editor a solas); los invitados solo aplican
##                 lo que el anfitrión ya aceptó.
##
## Para que dos creadores no se confundan de elemento, cada bloque, enemigo y
## portal lleva un identificador "_id" mientras se edita. No se guarda en el .seed.

const Mundo = preload("res://core/mundo.gd")
const TipoJuego = preload("res://core/tipo_juego.gd")
const Aspecto = preload("res://core/aspecto.gd")

const LISTAS := ["bloques", "enemigos", "portales", "modelos", "entidades"]
## Secciones del juego que se cambian enteras con la operación "seccion" (el panel
## «Juego» del editor): NPC, misiones, objetos, enemigos, reglas, eventos...
## Las que son listas; las demás son objetos { }.
const SECCIONES := ["npcs", "misiones", "objetos", "tipos_enemigo", "reglas", "eventos", "zonas", "variables", "recursos", "terreno", "juego",
	"tipos_entidad"]
const MAX_ALTURAS := 3000  # puntos del terreno en una operación «alturas» (un trazo del pincel)
const SECCIONES_LISTA := ["npcs", "eventos"]
const MAX_SECCION := 60000  # caracteres de JSON (cabe en un mensaje de la red)
const CLAVES_CIELO := ["arriba", "horizonte", "suelo"]
const MAX_HISTORIAL := 60
const MAX_PORTALES := 100
const LIMITE_COORDENADA := 2000.0
const MAX_TAMANO := 500.0
const MIN_TAMANO := 0.05
const MAX_TEXTO := 60

## Enemigos listos para usar en cualquier mundo; al colocar uno se copia al .seed.
const CATALOGO_ENEMIGOS := {
	"limo": {"nombre": "Limo", "color": "#4fc36a", "tamano": 1.0, "vida": 30, "ataque": 6,
		"defensa": 0, "velocidad": 2.5, "vision": 9, "experiencia": 10, "reaparicion": 8},
	"limo_rojo": {"nombre": "Limo Rojo", "color": "#d24a3a", "tamano": 1.3, "vida": 55, "ataque": 10,
		"defensa": 1, "velocidad": 3.0, "vision": 9, "experiencia": 22, "reaparicion": 15},
	"lobo": {"nombre": "Lobo", "color": "#8a8f99", "tamano": 1.1, "vida": 45, "ataque": 12,
		"defensa": 2, "velocidad": 4.5, "vision": 12, "experiencia": 20, "reaparicion": 12},
	"escorpion": {"nombre": "Escorpión", "color": "#7a2a1a", "tamano": 1.2, "vida": 60, "ataque": 14,
		"defensa": 3, "velocidad": 3.5, "vision": 10, "experiencia": 25, "reaparicion": 12},
	"golem": {"nombre": "Gólem", "color": "#6b6b5a", "tamano": 2.0, "vida": 180, "ataque": 18,
		"defensa": 8, "velocidad": 1.5, "vision": 7, "experiencia": 80, "reaparicion": 40},
}

static var _regex_id := RegEx.create_from_string("^[a-z0-9_]{1,32}$")
static var _regex_recurso := RegEx.create_from_string("^[a-z_][a-z0-9_]{0,29}$")
## Destino de un portal: un mundo de esta Semilla, o «mundo@semilla» de otra (federación).
static var _regex_destino := RegEx.create_from_string("^[a-z0-9_]{1,32}(@[a-z0-9_-]{3,32})?$")

## Mundo que se edita (es el mismo diccionario que `datos` del editor).
var datos: Dictionary = {}
var _siguiente_id := 1
## Por cada creador (id de red; 1 = anfitrión o editor a solas), las
## operaciones inversas de sus cambios, para que cada uno deshaga solo lo suyo.
var _pilas := {}
## Por cada creador, lo que deshizo y todavía puede rehacer (se vacía con un cambio nuevo).
var _rehacer := {}
const MAX_LOTE := 300  # operaciones en un mismo «lote» (mover, duplicar o pegar varias cosas)


# --- El motor (anfitrión o editor a solas) ------------------------------------

## Empieza a editar `d`: da un "_id" nuevo a cada elemento y olvida el historial.
func reiniciar(d: Dictionary) -> void:
	datos = d
	_pilas.clear()
	_rehacer.clear()
	_siguiente_id = 1
	if not datos.get("tipos_enemigo") is Dictionary:
		datos["tipos_enemigo"] = {}
	for lista in LISTAS:
		if not datos.get(lista) is Array:
			datos[lista] = []
		for e in datos[lista]:
			if e is Dictionary:
				e["_id"] = _nuevo_id()


## Revisa, completa, aplica y valida una operación pedida por `autor`.
## Devuelve {"op": operación aplicada} (para repartirla tal cual a todos)
## o {"error": motivo}. Si hay error, `datos` queda como estaba.
func procesar(op: Variant, autor: int) -> Dictionary:
	var revisada := sanear(op)
	if revisada.has("error"):
		return revisada
	var limpia: Dictionary = revisada["op"]
	for parte in (limpia["ops"] if limpia["op"] == "lote" else [limpia]):
		var error := _completar(parte)
		if error != "":
			return {"error": error}
	var resultado := _aplicar_y_validar(limpia)
	if resultado.has("error"):
		return resultado
	_apilar(autor, resultado["inversa"])
	_rehacer.erase(autor)  # un cambio nuevo: ya no se puede rehacer lo deshecho
	return {"op": limpia}


## Lo que decide el anfitrión antes de aplicar: el "_id" de lo nuevo y la
## definición de un tipo de enemigo del catálogo. "" o el motivo del rechazo.
func _completar(limpia: Dictionary) -> String:
	if limpia["op"] in ["agregar", "cambiar"] and limpia["lista"] == "enemigos":
		var elemento: Dictionary = limpia["elemento"]
		if not datos["tipos_enemigo"].has(elemento["tipo"]):
			# Los tipos nuevos salen del catálogo del anfitrión, nunca del que pide.
			if not CATALOGO_ENEMIGOS.has(elemento["tipo"]):
				return "no existe el tipo de enemigo '%s'" % elemento["tipo"]
			var definicion: Dictionary = CATALOGO_ENEMIGOS[elemento["tipo"]].duplicate(true)
			definicion["botin"] = [{"objeto": "pocion", "probabilidad": 0.3}]
			limpia["definicion"] = definicion
	if limpia["op"] == "agregar":
		if limpia["lista"] == "portales" and datos["portales"].size() >= MAX_PORTALES:
			return "demasiados portales (máximo %d)" % MAX_PORTALES
		limpia["elemento"]["_id"] = _nuevo_id()
	return ""


## Deshace el último cambio de `autor` que todavía se pueda deshacer (si otro
## creador ya borró ese elemento, lo salta). Devuelve {"op"} o {"error"}.
func deshacer(autor: int) -> Dictionary:
	var pila: Array = _pilas.get(autor, [])
	while not pila.is_empty():
		var inversa: Dictionary = pila.pop_back()
		var resultado := _aplicar_y_validar(inversa)
		if not resultado.has("error"):
			if not _rehacer.has(autor):
				_rehacer[autor] = []
			_rehacer[autor].append(resultado["inversa"])
			return {"op": inversa}
	return {"error": "No hay nada tuyo que deshacer."}


## Rehace lo último que `autor` deshizo. Devuelve {"op"} o {"error"}.
func rehacer(autor: int) -> Dictionary:
	var pila: Array = _rehacer.get(autor, [])
	while not pila.is_empty():
		var op: Dictionary = pila.pop_back()
		var resultado := _aplicar_y_validar(op)
		if not resultado.has("error"):
			_apilar(autor, resultado["inversa"])
			return {"op": op}
	return {"error": "No hay nada que rehacer."}


func puede_rehacer(autor: int) -> bool:
	return not _rehacer.get(autor, []).is_empty()


func puede_deshacer(autor: int) -> bool:
	return not _pilas.get(autor, []).is_empty()


## Un creador se fue: ya no podrá deshacer.
func olvidar(autor: int) -> void:
	_pilas.erase(autor)
	_rehacer.erase(autor)


func _aplicar_y_validar(op: Dictionary) -> Dictionary:
	var inversa := aplicar(datos, op)
	if inversa.has("error"):
		return inversa
	var error := Mundo.validar(datos)
	if error != "":
		aplicar(datos, inversa)
		return {"error": "el mundo dejaría de ser válido: " + error}
	return {"inversa": inversa}


func _apilar(autor: int, inversa: Dictionary) -> void:
	if not _pilas.has(autor):
		_pilas[autor] = []
	_pilas[autor].append(inversa)
	if _pilas[autor].size() > MAX_HISTORIAL:
		_pilas[autor].pop_front()


func _nuevo_id() -> String:
	_siguiente_id += 1
	return "e%d" % (_siguiente_id - 1)


# --- Aplicar (anfitrión e invitados, siempre igual) ---------------------------

## Cambia `d` según una operación ya revisada. Devuelve la operación inversa
## (la que deja todo como estaba) o {"error": motivo} sin cambiar nada.
## Es determinista: con el mismo mundo y la misma operación, todos los
## creadores terminan con exactamente el mismo resultado.
static func aplicar(d: Dictionary, op: Dictionary) -> Dictionary:
	match str(op.get("op", "")):
		"lote":
			# Todas o ninguna: si una parte falla, se deshacen las que ya se aplicaron.
			var inversas := []
			for parte in op["ops"]:
				var inversa := aplicar(d, parte)
				if inversa.has("error"):
					for i in range(inversas.size() - 1, -1, -1):
						aplicar(d, inversas[i])
					return inversa
				inversas.append(inversa)
			inversas.reverse()
			return {"op": "lote", "ops": inversas}
		"seccion":
			var clave := str(op["clave"])
			var anterior: Variant = d.get(clave)
			anterior = anterior.duplicate(true) if anterior is Dictionary or anterior is Array else anterior
			if op.get("valor") == null:
				d.erase(clave)
			else:
				d[clave] = op["valor"].duplicate(true)
				if clave == "reglas":
					d["version"] = maxi(int(d.get("version", 1)), 2)  # un mundo con reglas es versión 2
			return {"op": "seccion", "clave": clave, "valor": anterior}
		"agregar":
			var lista: Array = d[op["lista"]]
			var elemento: Dictionary = op["elemento"].duplicate(true)
			if buscar(lista, str(elemento.get("_id", ""))) >= 0:
				return {"error": "ese elemento ya existe"}
			var inversa := {"op": "borrar", "lista": op["lista"], "id": elemento["_id"]}
			if op.has("definicion") and not d["tipos_enemigo"].has(elemento["tipo"]):
				d["tipos_enemigo"][elemento["tipo"]] = op["definicion"].duplicate(true)
				inversa["quitar_tipo"] = elemento["tipo"]
			lista.insert(clampi(int(op.get("indice", lista.size())), 0, lista.size()), elemento)
			return inversa
		"borrar":
			var lista: Array = d[op["lista"]]
			var i := buscar(lista, str(op["id"]))
			if i < 0:
				return {"error": "ese elemento ya no existe (quizá otro creador lo borró)"}
			var elemento: Dictionary = lista[i]
			lista.remove_at(i)
			var inversa := {"op": "agregar", "lista": op["lista"], "elemento": elemento, "indice": i}
			# Al deshacer el primer enemigo de un tipo, se quita también el tipo (si nadie más lo usa).
			var tipo := str(op.get("quitar_tipo", ""))
			if tipo != "" and d["tipos_enemigo"].has(tipo) and not lista.any(
					func(e: Dictionary) -> bool: return str(e.get("tipo")) == tipo):
				inversa["definicion"] = d["tipos_enemigo"][tipo]
				d["tipos_enemigo"].erase(tipo)
			return inversa
		"cambiar":
			var lista: Array = d[op["lista"]]
			var i := buscar(lista, str(op["id"]))
			if i < 0:
				return {"error": "ese elemento ya no existe (quizá otro creador lo borró)"}
			var anterior: Dictionary = lista[i]
			var nuevo: Dictionary = op["elemento"].duplicate(true)
			nuevo["_id"] = anterior["_id"]
			var inversa := {"op": "cambiar", "lista": op["lista"], "id": anterior["_id"], "elemento": anterior}
			if op.has("definicion") and not d["tipos_enemigo"].has(str(nuevo.get("tipo"))):
				d["tipos_enemigo"][nuevo["tipo"]] = op["definicion"].duplicate(true)
				inversa["quitar_tipo"] = nuevo["tipo"]
			lista[i] = nuevo
			# Al deshacer un cambio que trajo un tipo nuevo, el tipo se va si nadie lo usa.
			var tipo := str(op.get("quitar_tipo", ""))
			if tipo != "" and d["tipos_enemigo"].has(tipo) and not lista.any(
					func(e: Dictionary) -> bool: return str(e.get("tipo")) == tipo):
				inversa["definicion"] = d["tipos_enemigo"][tipo]
				d["tipos_enemigo"].erase(tipo)
			return inversa
		"alturas":
			var t: Variant = d.get("terreno")
			if not t is Dictionary:
				return {"error": "el mundo no tiene terreno"}
			var n := (int(t.get("celdas", 0)) + 1) * (int(t.get("celdas", 0)) + 1)
			for cambio in op["cambios"]:
				if int(cambio[0]) >= n:
					return {"error": "ese punto no está en el terreno"}
			if not t.get("alturas") is Array or t["alturas"].size() != n:
				var plano := []
				plano.resize(n)
				plano.fill(0.0)
				t["alturas"] = plano
			var anteriores := []
			for cambio in op["cambios"]:
				var i := int(cambio[0])
				anteriores.append([i, float(t["alturas"][i])])
				t["alturas"][i] = float(cambio[1])
			anteriores.reverse()  # si un punto se repite, al deshacer vuelve al primer valor
			return {"op": "alturas", "cambios": anteriores}
		"aparicion":
			if not d.get("aparicion") is Dictionary:
				d["aparicion"] = {"radio": 3}
			var anterior: Variant = d["aparicion"].get("centro", [0.0, 1.0, 0.0])
			d["aparicion"]["centro"] = op["centro"].duplicate()
			return {"op": "aparicion", "centro": anterior}
		"cielo":
			if not d.get("cielo") is Dictionary:
				d["cielo"] = {}
			var anterior := str(d["cielo"].get(op["clave"], "#3a6fb5"))
			d["cielo"][op["clave"]] = op["color"]
			return {"op": "cielo", "clave": op["clave"], "color": anterior}
		"nombre":
			var anterior := str(d.get("nombre", ""))
			d["nombre"] = op["texto"]
			return {"op": "nombre", "texto": anterior}
	return {"error": "operación desconocida"}


static func buscar(lista: Array, id: String) -> int:
	for i in lista.size():
		if lista[i] is Dictionary and str(lista[i].get("_id", "")) == id:
			return i
	return -1


# --- Revisar lo que llega de afuera ------------------------------------------

## Devuelve {"op": copia limpia} o {"error": motivo}. Solo deja pasar campos
## conocidos, con el tipo correcto y dentro de los límites.
static func sanear(op: Variant) -> Dictionary:
	if not op is Dictionary:
		return {"error": "la operación no es un objeto { }"}
	var tipo_op := str(op.get("op", ""))
	if tipo_op == "lote":
		var partes: Variant = op.get("ops")
		if not partes is Array or partes.is_empty() or partes.size() > MAX_LOTE:
			return {"error": "un lote necesita de 1 a %d operaciones" % MAX_LOTE}
		var limpias := []
		for parte in partes:
			if parte is Dictionary and str(parte.get("op", "")) == "lote":
				return {"error": "un lote no puede llevar otro lote dentro"}
			var revisada := sanear(parte)
			if revisada.has("error"):
				return revisada
			limpias.append(revisada["op"])
		return {"op": {"op": "lote", "ops": limpias}}
	match tipo_op:
		"agregar", "cambiar":
			var lista := str(op.get("lista", ""))
			if not LISTAS.has(lista):
				return {"error": "no se puede %s en '%s'" % ["agregar" if tipo_op == "agregar" else "cambiar", lista]}
			var revisado := sanear_elemento(lista, op.get("elemento"))
			if revisado.has("error"):
				return revisado
			if tipo_op == "agregar":
				return {"op": {"op": "agregar", "lista": lista, "elemento": revisado["elemento"]}}
			var id: Variant = op.get("id")
			if not id is String or id.length() > 16:
				return {"error": "no se sabe qué cambiar"}
			return {"op": {"op": "cambiar", "lista": lista, "id": id, "elemento": revisado["elemento"]}}
		"borrar":
			var lista := str(op.get("lista", ""))
			var id: Variant = op.get("id")
			if not LISTAS.has(lista) or not id is String or id.length() > 16:
				return {"error": "no se sabe qué borrar"}
			return {"op": {"op": "borrar", "lista": lista, "id": id}}
		"aparicion":
			var centro: Variant = _v3(op.get("centro"), LIMITE_COORDENADA)
			if centro == null:
				return {"error": "el punto de aparición debe ser [x, y, z] dentro de los límites"}
			return {"op": {"op": "aparicion", "centro": centro}}
		"cielo":
			var clave := str(op.get("clave", ""))
			var color := _color(op.get("color"))
			if not CLAVES_CIELO.has(clave) or color == "":
				return {"error": "color de cielo inválido"}
			return {"op": {"op": "cielo", "clave": clave, "color": color}}
		"seccion":
			var clave := str(op.get("clave", ""))
			if not clave in SECCIONES:
				return {"error": "no existe la sección '%s'" % clave}
			var valor: Variant = op.get("valor")
			if valor != null:
				var es_lista := clave in SECCIONES_LISTA
				if (es_lista and not valor is Array) or (not es_lista and not valor is Dictionary):
					return {"error": "la sección '%s' debe ser %s" % [clave, "una lista [ ]" if es_lista else "un objeto { }"]}
				if JSON.stringify(valor).length() > MAX_SECCION:
					return {"error": "la sección '%s' es demasiado grande" % clave}
				valor = JSON.parse_string(JSON.stringify(valor))  # copia limpia, solo JSON
			return {"op": {"op": "seccion", "clave": clave, "valor": valor}}
		"alturas":
			var cambios: Variant = op.get("cambios")
			if not cambios is Array or cambios.is_empty() or cambios.size() > MAX_ALTURAS:
				return {"error": "un cambio de terreno lleva de 1 a %d puntos" % MAX_ALTURAS}
			var limpios := []
			for c in cambios:
				if not c is Array or c.size() != 2 or not (c[0] is int or c[0] is float) or not (c[1] is int or c[1] is float) \
						or int(c[0]) != c[0] or c[0] < 0 or not is_finite(c[1]) or c[1] < -100.0 or c[1] > 200.0:
					return {"error": "cada punto del terreno es [índice, altura] con la altura entre -100 y 200"}
				limpios.append([int(c[0]), snappedf(float(c[1]), 0.01)])
			return {"op": {"op": "alturas", "cambios": limpios}}
		"nombre":
			var texto: Variant = op.get("texto")
			if not texto is String or texto.strip_edges() == "" or texto.length() > MAX_TEXTO:
				return {"error": "el nombre del mundo debe tener de 1 a %d caracteres" % MAX_TEXTO}
			return {"op": {"op": "nombre", "texto": texto}}
	return {"error": "operación desconocida '%s'" % tipo_op.left(20)}


## Revisa un bloque, enemigo o portal: {"elemento": copia limpia} o {"error"}.
## Conserva los campos opcionales que entiende el mundo (id y textura de un
## bloque; color y radio de un portal).
static func sanear_elemento(lista: String, e: Variant) -> Dictionary:
	if not e is Dictionary:
		return {"error": "falta el elemento"}
	var pos: Variant = _v3(e.get("pos"), LIMITE_COORDENADA)
	if pos == null:
		return {"error": "la posición debe ser [x, y, z] y estar a menos de %d del centro" % LIMITE_COORDENADA}
	var limpio := {}
	match lista:
		"bloques":
			var tam: Variant = _v3(e.get("tam"), MAX_TAMANO)
			if tam == null or tam.any(func(x: float) -> bool: return x < MIN_TAMANO):
				return {"error": "el tamaño del bloque debe ser [ancho, alto, fondo] entre %.2f y %d" % [MIN_TAMANO, MAX_TAMANO]}
			var color := _color(e.get("color", "#9a7f66"))
			if color == "":
				return {"error": "color de bloque inválido"}
			limpio = {"pos": pos, "tam": tam, "color": color}
			var giro: Variant = e.get("giro", 0.0)
			if not (giro is float or giro is int) or not is_finite(giro):
				return {"error": "el giro debe ser un número"}
			if fmod(float(giro), 360.0) != 0.0:
				limpio["giro"] = snappedf(fposmod(float(giro), 360.0), 0.01)
			var id_bloque := str(e.get("id", "")).strip_edges()
			if id_bloque != "":
				if _regex_id.search(id_bloque) == null:
					return {"error": "el nombre del bloque (para los eventos) debe usar minúsculas, números o _"}
				limpio["id"] = id_bloque
			var textura := str(e.get("textura", "")).strip_edges()
			if textura != "":
				if textura.length() > 64:
					return {"error": "nombre de textura demasiado largo"}
				limpio["textura"] = textura
				var escala: Variant = e.get("escala_textura", 1.0)
				if (escala is float or escala is int) and is_finite(escala) and escala > 0.0 and escala != 1.0:
					limpio["escala_textura"] = clampf(float(escala), 0.01, 100.0)
			var acabado := str(e.get("acabado", "")) if e.get("acabado") != null else ""
			if acabado != "":
				if not Aspecto.ACABADOS.has(acabado):
					return {"error": "acabado desconocido '%s'" % acabado}
				limpio["acabado"] = acabado
			# Mecánica (agua, lava, hielo...) y sus parámetros, revisados como en el juego.
			var mecanica := str(e.get("mecanica", "")) if e.get("mecanica") != null else ""
			if mecanica != "":
				if not TipoJuego.MECANICAS.has(mecanica):
					return {"error": "mecánica desconocida '%s'" % mecanica}
				limpio["mecanica"] = mecanica
				var def: Dictionary = TipoJuego.MECANICAS[mecanica]
				for p in def:
					if def[p] is Array and e.has(p) and e[p] != null:
						limpio[p] = e[p]
				var error := TipoJuego.validar({"bloques": [limpio]})
				if error != "":
					return {"error": error.trim_prefix("el bloque 0: ").trim_prefix("el bloque 0 ")}
		"enemigos":
			var tipo := str(e.get("tipo", ""))
			if _regex_id.search(tipo) == null:
				return {"error": "tipo de enemigo inválido"}
			limpio = {"tipo": tipo, "pos": pos}
		"portales":
			var destino := str(e.get("destino", "")).strip_edges().to_lower()
			if _regex_destino.search(destino) == null:
				return {"error": "el destino del portal debe ser un mundo (letras minúsculas, números o _), o «mundo@semilla» si es de otra Semilla"}
			var nombre := str(e.get("nombre", "")).strip_edges().left(MAX_TEXTO)
			limpio = {"pos": pos, "destino": destino, "nombre": nombre if nombre != "" else destino}
			if e.has("color"):
				var color := _color(e.get("color"))
				if color == "":
					return {"error": "color de portal inválido"}
				limpio["color"] = color
			var radio: Variant = e.get("radio")
			if (radio is float or radio is int) and is_finite(radio) and radio > 0.0:
				limpio["radio"] = clampf(float(radio), 0.2, 20.0)
		"modelos":
			var recurso := str(e.get("recurso", ""))
			if _regex_recurso.search(recurso) == null:
				return {"error": "el modelo necesita el nombre de su recurso"}
			limpio = {"recurso": recurso, "pos": pos}
			var giro: Variant = e.get("giro", 0.0)
			if not (giro is float or giro is int) or not is_finite(giro):
				return {"error": "el giro debe ser un número"}
			if fmod(float(giro), 360.0) != 0.0:
				limpio["giro"] = snappedf(fposmod(float(giro), 360.0), 0.01)
			var escala: Variant = e.get("escala", 1.0)
			if escala is Array:
				escala = _v3(escala, 100.0)
				if escala == null or escala.any(func(x: float) -> bool: return x < 0.01):
					return {"error": "la escala debe estar entre 0,01 y 100"}
				limpio["escala"] = escala
			elif (escala is float or escala is int) and is_finite(escala) and escala >= 0.01 and escala <= 100.0:
				if float(escala) != 1.0:
					limpio["escala"] = snappedf(float(escala), 0.01)
			else:
				return {"error": "la escala debe estar entre 0,01 y 100"}
			if bool(e.get("solido", false)):
				limpio["solido"] = true
		"entidades":
			# Una entidad del creador (especificacion/entidades.md); el tipo y los componentes
			# propios los revisa Mundo.validar al aplicar, como en el juego.
			var tipo := str(e.get("tipo", ""))
			if _regex_id.search(tipo) == null:
				return {"error": "la entidad necesita un tipo (letras minúsculas, números o _)"}
			limpio = {"tipo": tipo, "pos": pos}
			var giro: Variant = e.get("giro", 0.0)
			if not (giro is float or giro is int) or not is_finite(giro):
				return {"error": "el giro debe ser un número"}
			if fmod(float(giro), 360.0) != 0.0:
				limpio["giro"] = snappedf(fposmod(float(giro), 360.0), 0.01)
			var id_entidad := str(e.get("id", "")).strip_edges() if e.get("id") != null else ""
			if id_entidad != "":
				if _regex_id.search(id_entidad) == null:
					return {"error": "el nombre de la entidad (para los eventos) debe usar minúsculas, números o _"}
				limpio["id"] = id_entidad
			var propios: Variant = e.get("componentes")
			if propios != null:
				if not propios is Dictionary:
					return {"error": "los componentes propios deben ser un objeto { }"}
				if not propios.is_empty():
					if JSON.stringify(propios).length() > MAX_SECCION:
						return {"error": "los componentes propios son demasiado grandes"}
					limpio["componentes"] = JSON.parse_string(JSON.stringify(propios))  # copia limpia, solo JSON
		_:
			return {"error": "lista desconocida"}
	return {"elemento": limpio}


static func _v3(v: Variant, limite: float) -> Variant:
	if not v is Array or v.size() != 3:
		return null
	var r := []
	for x in v:
		if not (x is float or x is int) or not is_finite(x) or absf(x) > limite:
			return null
		r.append(snappedf(float(x), 0.01))
	return r


static func _color(v: Variant) -> String:
	if not v is String or not v.begins_with("#") or v.length() > 9 or not Color.html_is_valid(v):
		return ""
	return "#" + Color.html(v).to_html(false)


# --- Guardar -----------------------------------------------------------------

## Texto del .seed tal como se guarda (sin los "_id" de la edición).
## Es igual para todos los creadores que tienen el mismo mundo.
static func texto_seed(d: Dictionary) -> String:
	var copia := d.duplicate(true)
	for lista in LISTAS:
		for e in copia.get(lista, []):
			if e is Dictionary:
				e.erase("_id")
	for lista in ["modelos", "entidades"]:
		if copia.get(lista) is Array and copia[lista].is_empty():
			copia.erase(lista)  # los mundos sin modelos ni entidades no llevan la lista vacía
	return JSON.stringify(_sin_decimales_inutiles(copia), "\t", false)


## Resumen corto del mundo (MD5 del texto que se guardaría) para comparar copias.
static func huella(d: Dictionary) -> String:
	return texto_seed(d).md5_text()


## JSON guarda todos los números como decimales (100.0). Para que el archivo
## se lea mejor, los que son enteros se escriben como enteros (100).
static func _sin_decimales_inutiles(v: Variant) -> Variant:
	if v is float and is_finite(v) and v == floorf(v) and absf(v) < 1e12:
		return int(v)
	if v is Array:
		return v.map(_sin_decimales_inutiles)
	if v is Dictionary:
		var limpio := {}
		for clave in v:
			limpio[clave] = _sin_decimales_inutiles(v[clave])
		return limpio
	return v
