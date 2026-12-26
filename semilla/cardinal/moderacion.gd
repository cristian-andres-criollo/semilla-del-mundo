extends RefCounted
## Moderación automática del Cardinal (especificacion/cardinal.md, «Moderación automática»):
## la misma que servidor/cardinal/src/moderacion.rs, con los mismos textos. Los casos de
## especificacion/casos_moderacion.json se prueban en los dos.
##
## - Tapa el lenguaje ofensivo del chat (también disfrazado: «m13rd4», «puuuta»).
## - Cada falta (lenguaje ofensivo, spam) sube la sanción: aviso, aviso, silencio de 2 min,
##   silencio de 10 min y expulsión de 30 min. Las faltas se olvidan a los 10 min.
## - /reportar: tres personas distintas en 10 min silencian 10 min.
## - El dueño veta, quita vetos y perdona desde la app (ordenes.jsonl).
## - Todo queda escrito en la carpeta del Cardinal: registro.jsonl, reportes.jsonl,
##   sanciones.json (sobreviven a un reinicio) y moderacion.json (palabras y vetados).

const VENTANA_S := 600.0
const REPORTES_PARA_SILENCIAR := 3
const SILENCIO_POR_REPORTES_S := 600
const FRASES_DE_CONTEXTO := 10
const MAX_PALABRAS := 2000

const POR_DEFECTO := [
	"puta", "puto", "putas", "putos", "mierda", "mierdas", "cabron", "cabrona", "cabrones", "pendejo", "pendeja",
	"pendejos", "gilipollas", "maricon", "zorra", "hijueputa", "hijoputa", "malparido", "malparida", "gonorrea",
	"coño", "carajo", "verga", "culero", "culera", "pinche", "chinga", "chingada", "joder", "subnormal", "mamon",
	"fuck", "fucking", "fucker", "shit", "bitch", "asshole", "cunt", "motherfucker",
]
const CAMBIOS := {
	"á": "a", "à": "a", "ä": "a", "â": "a", "4": "a", "@": "a",
	"é": "e", "è": "e", "ë": "e", "ê": "e", "3": "e",
	"í": "i", "ì": "i", "ï": "i", "î": "i", "1": "i",
	"ó": "o", "ò": "o", "ö": "o", "ô": "o", "0": "o",
	"ú": "u", "ù": "u", "ü": "u", "û": "u",
	"ñ": "n", "5": "s", "$": "s", "7": "t",
}

var _carpeta := ""
var _mundo := ""
# Para el informe del dueño (informe.md): cuántas veces pasó cada cosa y lo último que pasó.
var _conteo := {}
var _ultimos := []
var informe_sucio := true

## Lo que se ve en el informe por cada tipo del registro (en este orden; los demás, después). Como en Rust.
const NOMBRES_INFORME := [["correccion", "Correcciones de la vigilancia"], ["sospecha", "Sospechas de trampa"],
	["reto", "Retos (nuevos, cumplidos y terminados)"], ["encargo", "Encargos nuevos de los NPC"],
	["equilibrio", "Ajustes del equilibrio"], ["aviso", "Avisos por lenguaje"], ["silencio", "Silencios"],
	["expulsion", "Expulsiones"], ["veto", "Vetos del dueño"]]
const MAX_ULTIMOS := 20
var _palabras := {}            # palabra normalizada -> true
var _faltas := {}              # nombre en minúsculas -> [tiempos]
var _sanciones := {}           # nombre en minúsculas -> {tipo, hasta, motivo}
var _reportes := {}            # reportado -> [[quien, tiempo]]
var _frases := {}              # nombre -> [últimas frases]
var _vetados := {}             # nombre en minúsculas -> true


## carpeta: dónde escribe el registro y lee la configuración ("" en las pruebas).
func _init(carpeta := "", mundo := "") -> void:
	_carpeta = carpeta
	_mundo = mundo
	var config := _leer("moderacion.json")
	if config.get("sin_lista_por_defecto") != true:
		for p in POR_DEFECTO:
			_palabras[normalizar(p)] = true
	if config.get("palabras") is Array:
		for p in config["palabras"]:
			if p is String and normalizar(p).length() >= 2 and _palabras.size() < MAX_PALABRAS:
				_palabras[normalizar(p)] = true
	if config.get("vetados") is Array:
		for v in config["vetados"]:
			_vetados[str(v).to_lower()] = true
	var guardadas := _leer("sanciones.json")
	for nombre in guardadas:
		var s: Variant = guardadas[nombre]
		if s is Dictionary and str(s.get("tipo", "")) in ["silencio", "expulsion"]:
			_sanciones[str(nombre)] = {"tipo": str(s["tipo"]), "hasta": float(s.get("hasta", 0.0)), "motivo": str(s.get("motivo", ""))}


func cantidad_de_palabras() -> int:
	return _palabras.size()


## Minúsculas, sin tildes y sin los trucos más comunes (4→a, 3→e, 1→i, 0→o, 5→s, 7→t, @→a, $→s).
static func normalizar(palabra: String) -> String:
	var r := ""
	for c in palabra.to_lower():
		r += CAMBIOS.get(c, c)
	return r


## Sin letras repetidas seguidas ("puuuta" → "puta").
static func sin_repetidas(p: String) -> String:
	var r := ""
	for c in p:
		if not r.ends_with(c):
			r += c
	return r


static func _letra_de_palabra(c: String) -> bool:
	return c.to_lower() != c.to_upper() or c.is_valid_int() or c in ["@", "$"]


## [texto con el lenguaje ofensivo tapado, si había alguno].
func filtrar(texto: String) -> Array:
	var salida := ""
	var palabra := ""
	var hubo := false
	for c in texto + " ":
		if _letra_de_palabra(c):
			palabra += c
			continue
		if palabra != "":
			if _ofensiva(palabra):
				hubo = true
				salida += "*".repeat(palabra.length())
			else:
				salida += palabra
			palabra = ""
		salida += c
	return [salida.left(salida.length() - 1), hubo]


func _ofensiva(palabra: String) -> bool:
	var n := normalizar(palabra)
	if _palabras.has(n):
		return true
	var corta := sin_repetidas(n)
	if corta == n:
		return false
	for p in _palabras:
		if sin_repetidas(p) == corta and n.length() >= (p as String).length():
			return true
	return false


## Recuerda lo que dijo alguien (para dar contexto a los reportes).
func recordar(nombre: String, texto: String) -> void:
	var clave := nombre.to_lower()
	var lista: Array = _frases.get(clave, [])
	lista.append(texto)
	while lista.size() > FRASES_DE_CONTEXTO:
		lista.pop_front()
	_frases[clave] = lista


## Una falta: la cuenta y decide la medida. {tipo: "aviso" | "silencio" | "expulsion", segundos, texto}.
func falta(nombre: String, motivo: String, ahora: float) -> Dictionary:
	var clave := nombre.to_lower()
	var lista: Array = (_faltas.get(clave, []) as Array).filter(func(t: float) -> bool: return ahora - t < VENTANA_S)
	lista.append(ahora)
	_faltas[clave] = lista
	var n := lista.size()
	var medida: Dictionary
	if n <= 2:
		medida = {"tipo": "aviso", "segundos": 0, "texto": "Aviso del Cardinal (%d/5): %s. Si sigues, te silenciaré." % [n, motivo]}
	elif n == 3:
		medida = {"tipo": "silencio", "segundos": 120}
	elif n == 4:
		medida = {"tipo": "silencio", "segundos": 600}
	else:
		medida = {"tipo": "expulsion", "segundos": 1800}
		_faltas.erase(clave)
	_aplicar(nombre, medida, motivo, ahora)
	return medida


func _aplicar(nombre: String, medida: Dictionary, motivo: String, ahora: float) -> void:
	var tipo: String = medida["tipo"]
	var segundos: int = medida["segundos"]
	if segundos > 0:
		var hasta := ahora + segundos
		var clave := nombre.to_lower()
		if not _sanciones.has(clave):
			_sanciones[clave] = {"tipo": tipo, "hasta": hasta, "motivo": motivo}
		var s: Dictionary = _sanciones[clave]
		# Una expulsión manda sobre un silencio; dos del mismo tipo, la más larga.
		if tipo == "expulsion" or s["tipo"] == tipo:
			s["tipo"] = tipo
			s["hasta"] = maxf(float(s["hasta"]), hasta)
			s["motivo"] = motivo
		_guardar_sanciones(ahora)
	print("[Moderación] %s: %s%s por %s." % [nombre, tipo, " de %d min" % ceili(segundos / 60.0) if segundos > 0 else "", motivo])
	registrar({"tipo": tipo, "jugador": nombre, "motivo": motivo, "segundos": segundos})


func _sancion(nombre: String, tipo: String, ahora: float) -> float:
	var s: Variant = _sanciones.get(nombre.to_lower())
	if s is Dictionary and s["tipo"] == tipo and float(s["hasta"]) > ahora:
		return float(s["hasta"]) - ahora
	return -1.0


## Segundos de silencio que le quedan (-1 si no está silenciado).
func silenciado(nombre: String, ahora: float) -> float:
	return _sancion(nombre, "silencio", ahora)


## {quedan, motivo} si está expulsado; {} si no.
func expulsado(nombre: String, ahora: float) -> Dictionary:
	var quedan := _sancion(nombre, "expulsion", ahora)
	if quedan < 0.0:
		return {}
	return {"quedan": quedan, "motivo": str(_sanciones[nombre.to_lower()]["motivo"])}


func vetado(nombre: String) -> bool:
	return _vetados.has(nombre.to_lower())


## Un jugador reporta a otro. {ok: true, medida (o {})} o {ok: false, motivo}.
func reportar(quien: String, a: String, motivo: String, ahora: float) -> Dictionary:
	var q := quien.to_lower()
	var clave := a.to_lower()
	if q == clave:
		return {"ok": false, "motivo": "No puedes reportarte a ti mismo."}
	var lista: Array = (_reportes.get(clave, []) as Array).filter(func(r: Array) -> bool: return ahora - float(r[1]) < VENTANA_S)
	for r in lista:
		if r[0] == q:
			_reportes[clave] = lista
			return {"ok": false, "motivo": "Ya reportaste a %s hace poco; el Cardinal lo tiene en cuenta." % a}
	lista.append([q, ahora])
	_reportes[clave] = lista
	motivo = motivo.left(200)
	_escribir_linea("reportes.jsonl", {"fecha": Time.get_datetime_string_from_system().replace("T", " "), "mundo": _mundo,
		"de": quien, "a": a, "motivo": motivo, "ultimas_frases": _frases.get(clave, []).duplicate()})
	print("[Moderación] %s reportó a %s: %s" % [quien, a, motivo])
	if lista.size() >= REPORTES_PARA_SILENCIAR:
		var distintos := lista.size()
		_reportes.erase(clave)
		var medida := {"tipo": "silencio", "segundos": SILENCIO_POR_REPORTES_S}
		_aplicar(a, medida, "%d jugadores lo reportaron" % distintos, ahora)
		return {"ok": true, "medida": medida}
	return {"ok": true, "medida": {}}


## Las órdenes del dueño (ordenes.jsonl, del panel de moderación de la app): vetar, quitar_veto,
## perdonar. El archivo se borra al leerlo. Devuelve los nombres recién vetados.
func atender_ordenes(ahora: float) -> Array:
	if _carpeta == "":
		return []
	var ruta := _carpeta.path_join("ordenes.jsonl")
	var leyendo := ruta + ".leyendo"
	if not FileAccess.file_exists(ruta) or DirAccess.rename_absolute(ruta, leyendo) != OK:
		return []
	var texto := FileAccess.get_file_as_string(leyendo)
	DirAccess.remove_absolute(leyendo)
	var nuevos := []
	var cambiaron := false
	for linea in texto.split("\n", false):
		var o: Variant = _json(linea)
		if not o is Dictionary:
			continue
		var jugador := str(o.get("jugador", "")).strip_edges().left(30)
		if jugador == "":
			continue
		var clave := jugador.to_lower()
		match str(o.get("orden", "")):
			"vetar":
				if not _vetados.has(clave):
					_vetados[clave] = true
					cambiaron = true
					nuevos.append(jugador)
					print("[Moderación] El dueño vetó a %s." % jugador)
					registrar({"tipo": "veto", "jugador": jugador, "motivo": "decisión del dueño"})
			"quitar_veto":
				if _vetados.erase(clave):
					cambiaron = true
					print("[Moderación] El dueño le quitó el veto a %s." % jugador)
					registrar({"tipo": "quitar_veto", "jugador": jugador})
			"perdonar":
				_faltas.erase(clave)
				if _sanciones.erase(clave):
					_guardar_sanciones(ahora)
					print("[Moderación] El dueño perdonó a %s." % jugador)
					registrar({"tipo": "perdon", "jugador": jugador})
	if cambiaron:
		var config := _leer("moderacion.json")
		var lista := _vetados.keys()
		lista.sort()
		config["vetados"] = lista
		var f := FileAccess.open(_carpeta.path_join("moderacion.json"), FileAccess.WRITE)
		if f:
			f.store_string(JSON.stringify(config, "  "))
	return nuevos


## Anota algo en el registro del Cardinal (lo que hizo y por qué).
func registrar(datos: Dictionary) -> void:
	datos["fecha"] = Time.get_datetime_string_from_system().replace("T", " ")
	datos["mundo"] = _mundo
	var tipo := str(datos.get("tipo", "otro"))
	_conteo[tipo] = int(_conteo.get(tipo, 0)) + 1
	_ultimos.append(datos.duplicate())
	if _ultimos.size() > MAX_ULTIMOS:
		_ultimos.pop_front()
	informe_sucio = true
	_escribir_linea("registro.jsonl", datos)


## Escribe informe.md en la carpeta del Cardinal: un resumen para leer de un vistazo (como moderacion.rs).
func escribir_informe(jugadores: int) -> void:
	informe_sucio = false
	if _carpeta == "":
		return
	var t := "# Informe del Cardinal — %s\n\nActualizado: %s. Jugadores ahora: %d.\n\n" % [_mundo,
		Time.get_datetime_string_from_system().replace("T", " "), jugadores]
	t += "## Desde que arrancó\n\n| Qué | Cuántas veces |\n|---|---|\n"
	var vistos := []
	for par in NOMBRES_INFORME:
		t += "| %s | %d |\n" % [par[1], int(_conteo.get(par[0], 0))]
		vistos.append(par[0])
	var otros: Array = _conteo.keys().filter(func(k: String) -> bool: return not vistos.has(k))
	otros.sort()
	for k in otros:
		t += "| %s | %d |\n" % [k, int(_conteo[k])]
	t += "\n## Lo último que pasó\n\n"
	if _ultimos.is_empty():
		t += "Nada todavía.\n"
	for i in range(_ultimos.size() - 1, -1, -1):
		t += "- %s\n" % linea_informe(_ultimos[i])
	t += "\nEl detalle completo está en registro.jsonl (una línea por suceso).\n"
	DirAccess.make_dir_recursive_absolute(_carpeta)
	var temporal := _carpeta.path_join("informe.md.tmp")
	var f := FileAccess.open(temporal, FileAccess.WRITE)
	if f:
		f.store_string(t)
		f.close()
		DirAccess.rename_absolute(temporal, _carpeta.path_join("informe.md"))


## Una línea del registro en palabras: «fecha · tipo · quién: detalle».
static func linea_informe(d: Dictionary) -> String:
	var texto := func(k: String) -> String:
		return "" if not d.has(k) else (d[k] if d[k] is String else JSON.stringify(d[k]))
	var quien := ""
	for k in ["quien", "jugador", "nombre", "npc", "enemigo"]:
		if quien == "":
			quien = texto.call(k)
	var detalle := ""
	for k in ["detalle", "motivo", "mision", "texto"]:
		if detalle == "":
			detalle = texto.call(k)
	var l := "%s · %s" % [texto.call("fecha"), texto.call("tipo")]
	if quien != "":
		l += " · " + quien
	if detalle != "":
		l += ": " + detalle
	return l


func _guardar_sanciones(ahora: float) -> void:
	for k in _sanciones.keys():
		if float(_sanciones[k]["hasta"]) <= ahora:
			_sanciones.erase(k)
	if _carpeta == "":
		return
	DirAccess.make_dir_recursive_absolute(_carpeta)
	var temporal := _carpeta.path_join("sanciones.json.tmp")
	var f := FileAccess.open(temporal, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(_sanciones, "  "))
		f.close()
		DirAccess.rename_absolute(temporal, _carpeta.path_join("sanciones.json"))


func _escribir_linea(archivo: String, datos: Dictionary) -> void:
	if _carpeta == "":
		return
	DirAccess.make_dir_recursive_absolute(_carpeta)
	var ruta := _carpeta.path_join(archivo)
	var f := FileAccess.open(ruta, FileAccess.READ_WRITE if FileAccess.file_exists(ruta) else FileAccess.WRITE)
	if f:
		f.seek_end()
		f.store_line(JSON.stringify(datos))


func _leer(archivo: String) -> Dictionary:
	if _carpeta == "":
		return {}
	var ruta := _carpeta.path_join(archivo)
	if not FileAccess.file_exists(ruta):
		return {}
	var d: Variant = _json(FileAccess.get_file_as_string(ruta))
	return d if d is Dictionary else {}


## Lee JSON sin llenar el registro de errores si el texto está mal (lo escribe una persona).
static func _json(texto: String) -> Variant:
	var j := JSON.new()
	return j.data if j.parse(texto) == OK else null
