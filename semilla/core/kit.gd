extends RefCounted
## Kit del creador (Fase F, parte 4): todo lo que hace falta para crear, revisar
## y compartir mundos sin tocar el código del motor.
##
##   plantillas()            mundos de ejemplo para empezar (res://plantillas)
##   crear_desde_plantilla() copia una plantilla como mundo nuevo del usuario
##   crear_desde_cero()      un mundo nuevo según el tipo de juego elegido (2D/3D, mapa, modo...)
##   revisar()               informe de errores y avisos antes de publicar
##   empaquetar()            un mundo y sus archivos en un solo ".semilla"
##   instalar()              revisa un ".semilla" recibido y lo instala
##
## Un .semilla es un ZIP con: paquete.json, mundo.seed y recursos/<archivo>.
## Al instalar NO se confía en él: tamaño, nombres de archivo (nada de carpetas
## ni ".."), el mundo y cada recurso se revisan igual que en el servidor.

const Mundo = preload("res://core/mundo.gd")
const Recursos = preload("res://core/recursos.gd")
const Glb = preload("res://core/glb.gd")
const Operaciones = preload("res://editor/operaciones.gd")
const TipoJuego = preload("res://core/tipo_juego.gd")
const Ruido = preload("res://core/ruido.gd")
const TAMANOS := {"pequeno": 40.0, "mediano": 120.0, "grande": 400.0}

const CARPETA_PLANTILLAS := "res://plantillas"
const CARPETA_PAQUETES := "user://paquetes"
const FORMATO_PAQUETE := "semilla-paquete"
const MAX_PAQUETE := 80 * 1024 * 1024
const MAX_SEED := 4 * 1024 * 1024

static var _regex_id := RegEx.create_from_string("^[a-z0-9_]{1,40}$")


## Nombres de las plantillas disponibles ("accion", "magia", ...).
static func plantillas() -> PackedStringArray:
	var nombres: PackedStringArray = []
	for archivo in DirAccess.get_files_at(CARPETA_PLANTILLAS):
		if archivo.ends_with(".seed"):
			nombres.append(archivo.trim_suffix(".seed"))
	nombres.sort()
	return nombres


## Datos de una plantilla (o {} si no existe).
static func plantilla(nombre: String) -> Dictionary:
	var ruta := "%s/%s.seed" % [CARPETA_PLANTILLAS, nombre]
	return Mundo.cargar(ruta) if FileAccess.file_exists(ruta) else {}


## Crea user://mundos/ID.seed a partir de una plantilla. No sobrescribe.
## Devuelve {ok, ruta} o {ok: false, motivo}.
## Convierte «El Valle Perdido» en «el_valle_perdido» (nombre de archivo válido).
static func id_desde_nombre(texto: String) -> String:
	var limpio := ""
	var de := "áéíóúüñàèìòù"
	var a := "aeiouunaeiou"
	for letra in texto.strip_edges().to_lower():
		var c: String = letra
		var i := de.find(c)
		if i >= 0:
			c = a[i]
		if (c >= "a" and c <= "z") or (c >= "0" and c <= "9"):
			limpio += c
		elif not limpio.ends_with("_") and limpio != "":
			limpio += "_"
	return limpio.trim_suffix("_").left(40)


static func crear_desde_plantilla(id: String, nombre_plantilla: String, nombre_visible := "") -> Dictionary:
	if not _regex_id.search(id):
		return _error("El nombre del archivo del mundo debe usar minúsculas, números o _ (por ejemplo: mi_mundo).")
	var datos := plantilla(nombre_plantilla)
	if datos.is_empty():
		return _error("No existe la plantilla '%s' (hay: %s)." % [nombre_plantilla, ", ".join(plantillas())])
	var ruta := "%s/%s.seed" % [Mundo.CARPETA_USUARIO, id]
	if FileAccess.file_exists(ruta):
		return _error("Ya existe un mundo '%s': elige otro nombre." % id)
	datos["nombre"] = nombre_visible if nombre_visible != "" else id.capitalize()
	if _escribir_seed(ruta, datos) != OK:
		return _error("No se pudo guardar %s." % ProjectSettings.globalize_path(ruta))
	return {"ok": true, "ruta": ruta}


## Un mundo nuevo desde cero, con el tipo de juego elegido. `op` (todo opcional):
##   vista "3d"|"2.5d"|"2d", camara, mapa "abierto"|"cerrado", tamano "pequeno"|"mediano"|"grande",
##   modo, max_jugadores, gravedad, doble_salto, control_aire, ciclo (día y noche), hora,
##   suelo "plano"|"terreno" (colinas para esculpir; solo 3D), lago (agua para nadar),
##   ejemplos (un guía y unos enemigos para empezar a probar).
static func crear_desde_cero(id: String, nombre_visible: String, op: Dictionary) -> Dictionary:
	if not _regex_id.search(id):
		return _error("El nombre del archivo del mundo debe usar minúsculas, números o _ (por ejemplo: mi_mundo).")
	var ruta := "%s/%s.seed" % [Mundo.CARPETA_USUARIO, id]
	if FileAccess.file_exists(ruta):
		return _error("Ya existe un mundo '%s': elige otro nombre." % id)
	var datos := mundo_desde_cero(nombre_visible if nombre_visible != "" else id.capitalize(), op)
	var error := Mundo.validar(datos)
	if error != "":
		return _error("El mundo creado no es válido: " + error)
	if _escribir_seed(ruta, datos) != OK:
		return _error("No se pudo guardar %s." % ProjectSettings.globalize_path(ruta))
	return {"ok": true, "ruta": ruta}


static func mundo_desde_cero(nombre: String, op: Dictionary) -> Dictionary:
	var vista := str(op.get("vista", "3d"))
	var es_2d := vista == "2d"
	var lado: float = TAMANOS.get(str(op.get("tamano", "mediano")), 120.0)
	var ancho := lado
	var largo := 10.0 if es_2d else lado
	var juego := {
		"vista": vista,
		"mapa": {"tipo": str(op.get("mapa", "cerrado" if es_2d else "abierto")), "tamano": [ancho, largo]},
		"modo": str(op.get("modo", "mmorpg")),
		"fisica": {"gravedad": float(op.get("gravedad", 9.8)), "doble_salto": bool(op.get("doble_salto", es_2d)),
			"control_aire": float(op.get("control_aire", 1.0))},
		"luz": {"ciclo": bool(op.get("ciclo", false)), "duracion": float(op.get("duracion", 900.0)), "hora": float(op.get("hora", 12.0))},
	}
	if op.has("camara") and not es_2d:
		juego["camara"] = str(op["camara"])
	if str(op.get("dibujo", "normal")) == "plano":
		juego["dibujo"] = "plano"
	if op.has("max_jugadores"):
		juego["max_jugadores"] = int(op["max_jugadores"])
	var d := {
		"formato": Mundo.FORMATO, "version": 2, "nombre": nombre,
		"descripcion": "Creado desde cero: %s." % TipoJuego.NOMBRES.get(vista, vista),
		"juego": juego,
		"cielo": {"arriba": "#3a6fb5", "horizonte": "#b9d4ee", "suelo": "#3b4a2f"},
		"sol": {"rotacion": [-50, -30, 0], "color": "#fff4e0", "energia": 1.1},
		"aparicion": {"centro": [0, 2, 0], "radio": 0 if es_2d else 2},
		"limite_caida": -30,
		"bloques": [],
	}
	var bloques: Array = d["bloques"]
	var lago := bool(op.get("lago", false))
	if es_2d:
		d["aparicion"]["centro"] = [-ancho * 0.5 + 4.0, 2, 0]
		if lago:
			# Un foso con agua en el medio: hay que nadar (o saltar) para cruzarlo.
			var tramo := ancho * 0.5 - 5.0
			bloques.append({"pos": [-5.0 - tramo * 0.5, -0.5, 0], "tam": [tramo, 1, largo], "color": "#5f8f52"})
			bloques.append({"pos": [5.0 + tramo * 0.5, -0.5, 0], "tam": [tramo, 1, largo], "color": "#5f8f52"})
			bloques.append({"pos": [0, -4.5, 0], "tam": [10, 1, largo], "color": "#6b5a45"})
			bloques.append({"pos": [0, -2, 0], "tam": [10, 4, largo], "mecanica": "agua", "color": "#3a8fd9"})
		else:
			bloques.append({"pos": [0, -0.5, 0], "tam": [ancho, 1, largo], "color": "#5f8f52"})
		# Unas plataformas para empezar a saltar.
		var x := -ancho * 0.5 + 12.0
		var alturas := [1.5, 3.0, 2.0, 4.0, 2.5]
		var k := 0
		while x < ancho * 0.5 - 6.0 and k < 12:
			if absf(x) > 7.0 or not lago:
				bloques.append({"pos": [x, alturas[k % alturas.size()], 0], "tam": [3, 0.5, 4], "color": "#6f7f99"})
			x += 8.0
			k += 1
	elif str(op.get("suelo", "plano")) == "terreno":
		var paso := maxf(1.0, ceilf(lado / 128.0))
		var celdas := int(clampf(lado / paso, 2, 128))
		var semilla := randi() % 100000
		var alturas := []
		var n := celdas + 1
		for j in n:
			for i in n:
				var px := (i - celdas * 0.5) * paso
				var pz := (j - celdas * 0.5) * paso
				var h := (Ruido.fractal(px, pz, 0.03, semilla, 4) + 0.2) * 6.0
				var cerca := clampf(Vector2(px, pz).length() / 10.0, 0.0, 1.0)
				h *= cerca  # plano cerca del punto de aparición
				if lago and Vector2(px - lado * 0.22, pz - lado * 0.22).length() < lado * 0.12:
					h = minf(h, -3.0)
				alturas.append(snappedf(h, 0.01))
		d["terreno"] = {"celdas": celdas, "paso": paso, "centro": [0, 0, 0], "alturas": alturas}
		d["aparicion"]["centro"] = [0, 4, 0]
		if lago:
			bloques.append({"pos": [lado * 0.22, -1.5, lado * 0.22], "tam": [lado * 0.24, 3, lado * 0.24], "mecanica": "agua", "color": "#3a8fd9"})
	else:
		bloques.append({"pos": [0, -0.5, 0], "tam": [ancho, 1, largo], "color": "#5f8f52"})
		if lago:
			var c := Vector2(lado * 0.2, lado * 0.2)
			var l := clampf(lado * 0.15, 6.0, 30.0)
			bloques.append({"pos": [c.x, 0.6, c.y], "tam": [l, 1.2, l], "mecanica": "agua", "color": "#3a8fd9"})
			for borde in [[0, l * 0.5 + 0.25, l + 1, 0.5], [0, -l * 0.5 - 0.25, l + 1, 0.5], [l * 0.5 + 0.25, 0, 0.5, l], [-l * 0.5 - 0.25, 0, 0.5, l]]:
				bloques.append({"pos": [c.x + borde[0], 0.7, c.y + borde[1]], "tam": [borde[2], 1.4, borde[3]], "color": "#8a8578"})
	if bool(op.get("ejemplos", true)):
		d["tipos_enemigo"] = {"limo": Operaciones.CATALOGO_ENEMIGOS["limo"].duplicate()}
		var a: Array = d["aparicion"]["centro"]
		var enemigos := []
		for i in 3:
			var p := Vector3(float(a[0]) + 12.0 + i * 4.0, 1.0, 0.0 if es_2d else float(a[2]) + 8.0 + i * 3.0)
			enemigos.append({"tipo": "limo", "pos": [p.x, 8 if d.has("terreno") else 1, p.z]})
		d["enemigos"] = enemigos
		d["npcs"] = [{"id": "guia", "nombre": "Guía", "color": "#c9a0dc",
			"pos": [float(a[0]) + 3.0, 0, 0.0 if es_2d else float(a[2]) - 3.0], "giro": 200,
			"dialogo": ["¡Bienvenido a %s!" % nombre, "Este mundo está recién creado: cámbialo en el editor como quieras."]}]
	return d


## Revisa un mundo como lo haría el servidor y añade avisos útiles.
## Devuelve {ok, errores: [], avisos: [], resumen: "..."}.
static func revisar(nombre_o_ruta: String) -> Dictionary:
	var errores := []
	var avisos := []
	var ruta := Mundo.ruta_de(nombre_o_ruta)
	if ruta == "":
		return {"ok": false, "errores": ["No existe el mundo '%s'." % nombre_o_ruta], "avisos": [], "resumen": ""}
	var texto := FileAccess.get_file_as_string(ruta)
	var datos: Variant = JSON.parse_string(texto)
	if not datos is Dictionary:
		return {"ok": false, "errores": ["El archivo no es un JSON válido (revisa comas, comillas y llaves)."], "avisos": [], "resumen": ""}
	var error := Mundo.validar(datos)
	if error != "":
		errores.append(error)
	else:
		var leidos := Recursos.leer_del_mundo(ruta, datos)
		if not leidos["ok"]:
			errores.append(str(leidos["motivo"]))
		# Avisos: cosas que no impiden jugar, pero que seguramente son un descuido.
		if str(datos.get("descripcion", "")).strip_edges() == "":
			avisos.append("El mundo no tiene 'descripcion' (ayuda a quien lo descubre).")
		var usados := _recursos_usados(datos)
		for nombre in datos.get("recursos", {}):
			if not usados.has(nombre):
				avisos.append("El recurso '%s' está declarado pero no se usa." % nombre)
		var carpeta := Recursos.carpeta_de(ruta)
		if DirAccess.dir_exists_absolute(carpeta):
			var declarados := []
			for r in datos.get("recursos", {}).values():
				declarados.append(str(r.get("archivo", "")))
			for archivo in DirAccess.get_files_at(carpeta):
				if not archivo in declarados and not archivo.ends_with(".import"):
					avisos.append("El archivo '%s' está en la carpeta del mundo pero no en 'recursos' (no se repartirá)." % archivo)
		for p in datos.get("portales", []):
			if Mundo.ruta_de(str(p.get("destino", ""))) == "":
				avisos.append("El portal a '%s' lleva a un mundo que no está en esta PC (funciona si su servidor está en el Nexus)." % p.get("destino", ""))
		if datos.get("enemigos", []).is_empty() and datos.get("eventos", []).is_empty() and datos.get("npcs", []).is_empty():
			avisos.append("El mundo no tiene enemigos, NPC ni eventos: no hay nada que hacer en él todavía.")
	var resumen := ""
	if datos is Dictionary:
		resumen = "'%s': %d bloques, %d enemigos, %d NPC, %d eventos, %d recursos." % [
			datos.get("nombre", "?"), datos.get("bloques", []).size(), datos.get("enemigos", []).size(),
			datos.get("npcs", []).size(), datos.get("eventos", []).size(), datos.get("recursos", {}).size()]
	return {"ok": errores.is_empty(), "errores": errores, "avisos": avisos, "resumen": resumen}


## Empaqueta un mundo (y sus recursos) en un solo archivo para compartirlo.
## Devuelve {ok, ruta} o {ok: false, motivo}.
static func empaquetar(nombre_o_ruta: String, destino := "") -> Dictionary:
	var informe := revisar(nombre_o_ruta)
	if not informe["ok"]:
		return _error("El mundo tiene errores; corrígelos antes de compartirlo: " + "; ".join(informe["errores"]))
	var ruta := Mundo.ruta_de(nombre_o_ruta)
	var id := ruta.get_file().trim_suffix(".seed")
	if not _regex_id.search(id):
		return _error("El archivo del mundo debe llamarse con minúsculas, números o _ para compartirlo (ahora: %s)." % id)
	var datos: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(ruta))
	var leidos: Dictionary = Recursos.leer_del_mundo(ruta, datos)["recursos"]
	if destino == "":
		DirAccess.make_dir_recursive_absolute(CARPETA_PAQUETES)
		destino = "%s/%s.semilla" % [CARPETA_PAQUETES, id]
	var huellas := {}
	for nombre in leidos:
		huellas[str(datos["recursos"][nombre]["archivo"])] = leidos[nombre]["huella"]
	var zip := ZIPPacker.new()
	if zip.open(destino) != OK:
		return _error("No se pudo crear %s." % ProjectSettings.globalize_path(destino))
	_al_zip(zip, "paquete.json", JSON.stringify({
		"formato": FORMATO_PAQUETE, "version": 1, "id": id, "nombre": datos.get("nombre", id),
		"descripcion": datos.get("descripcion", ""), "archivos": huellas,
		"creado": Time.get_datetime_string_from_system(true),
	}, "\t").to_utf8_buffer())
	_al_zip(zip, "mundo.seed", FileAccess.get_file_as_bytes(ruta))
	for nombre in leidos:
		_al_zip(zip, "recursos/" + str(datos["recursos"][nombre]["archivo"]), leidos[nombre]["bytes"])
	zip.close()
	return {"ok": true, "ruta": destino}


## Revisa un .semilla y, si está bien, lo instala en los mundos del usuario.
## Devuelve {ok, id, nombre} o {ok: false, motivo}.
static func instalar(ruta_paquete: String, reemplazar := false) -> Dictionary:
	if not FileAccess.file_exists(ruta_paquete):
		return _error("No existe el archivo %s." % ruta_paquete)
	if FileAccess.get_size(ruta_paquete) > MAX_PAQUETE:
		return _error("El paquete pesa más de %d MB." % (MAX_PAQUETE / 1048576))
	var zip := ZIPReader.new()
	if zip.open(ruta_paquete) != OK:
		return _error("No es un paquete de mundo válido (no se puede abrir como .semilla).")
	var r := _revisar_paquete(zip)
	zip.close()
	if not r["ok"]:
		return r
	var id: String = r["id"]
	var ruta_seed := "%s/%s.seed" % [Mundo.CARPETA_USUARIO, id]
	if FileAccess.file_exists(ruta_seed) and not reemplazar:
		return _error("Ya tienes un mundo '%s'. Para reemplazarlo, instálalo con «reemplazar»." % id)
	DirAccess.make_dir_recursive_absolute(Mundo.CARPETA_USUARIO)
	var carpeta := Recursos.carpeta_de(ruta_seed)
	if not (r["recursos"] as Dictionary).is_empty():
		DirAccess.make_dir_recursive_absolute(carpeta)
	for archivo in r["recursos"]:
		var f := FileAccess.open("%s/%s" % [carpeta, archivo], FileAccess.WRITE)
		if f == null:
			return _error("No se pudo escribir en %s." % ProjectSettings.globalize_path(carpeta))
		f.store_buffer(r["recursos"][archivo])
		f.close()
	var f := FileAccess.open(ruta_seed, FileAccess.WRITE)
	if f == null:
		return _error("No se pudo escribir %s." % ProjectSettings.globalize_path(ruta_seed))
	f.store_buffer(r["seed"])
	f.close()
	return {"ok": true, "id": id, "nombre": r["nombre"]}


static func _revisar_paquete(zip: ZIPReader) -> Dictionary:
	var archivos := zip.get_files()
	if not "paquete.json" in archivos or not "mundo.seed" in archivos:
		return _error("Al paquete le falta paquete.json o mundo.seed.")
	for nombre in archivos:
		if nombre in ["paquete.json", "mundo.seed", "recursos/"]:
			continue
		# Nada de carpetas ni rutas raras: solo recursos/<nombre de archivo>.
		var archivo := nombre.trim_prefix("recursos/")
		if not nombre.begins_with("recursos/") or archivo.contains("/") or archivo.contains("\\") \
				or archivo.contains("..") or archivo == "":
			return _error("El paquete contiene un archivo no permitido: %s" % nombre)
	var info: Variant = JSON.parse_string(zip.read_file("paquete.json").get_string_from_utf8())
	if not info is Dictionary or str(info.get("formato", "")) != FORMATO_PAQUETE:
		return _error("paquete.json no es de un paquete de la Semilla.")
	var id := str(info.get("id", ""))
	if not _regex_id.search(id):
		return _error("El paquete tiene un id de mundo no válido: %s" % id)
	var seed := zip.read_file("mundo.seed")
	if seed.size() > MAX_SEED:
		return _error("El mundo del paquete es demasiado grande.")
	var datos: Variant = JSON.parse_string(seed.get_string_from_utf8())
	if not datos is Dictionary:
		return _error("El mundo del paquete no es un JSON válido.")
	var error := Mundo.validar(datos)
	if error != "":
		return _error("El mundo del paquete no es válido: " + error)
	# Cada recurso declarado tiene que venir en el paquete y pasar la revisión.
	var recursos := {}
	var total := 0
	var declarados: Dictionary = datos.get("recursos", {})
	for nombre in declarados:
		var archivo := str(declarados[nombre]["archivo"])
		if not ("recursos/" + archivo) in archivos:
			return _error("Al paquete le falta el archivo del recurso '%s' (%s)." % [nombre, archivo])
		var bytes := zip.read_file("recursos/" + archivo)
		total += bytes.size()
		if total > Recursos.MAX_TOTAL:
			return _error("Los recursos del paquete pesan demasiado.")
		var revision := Recursos.validar(str(declarados[nombre]["tipo"]), archivo.get_extension().to_lower(), bytes)
		if not revision["ok"]:
			return _error("El recurso '%s' del paquete no es válido: %s" % [nombre, revision["motivo"]])
		var huellas: Variant = info.get("archivos", {})
		if huellas is Dictionary and huellas.has(archivo) and str(huellas[archivo]) != Glb.huella(bytes):
			return _error("El archivo %s del paquete está dañado (la huella no coincide)." % archivo)
		recursos[archivo] = bytes
	for nombre in archivos:
		if nombre.begins_with("recursos/") and nombre != "recursos/" and not recursos.has(nombre.trim_prefix("recursos/")):
			return _error("El paquete trae un archivo que el mundo no declara: %s" % nombre)
	return {"ok": true, "id": id, "nombre": str(datos.get("nombre", id)), "seed": seed, "recursos": recursos}


static func _recursos_usados(d: Dictionary) -> Dictionary:
	var usados := {}
	for b in d.get("bloques", []):
		if b is Dictionary and b.has("textura"):
			usados[str(b["textura"])] = true
	for m in d.get("modelos", []):
		usados[str(m.get("recurso", ""))] = true
	for t in d.get("tipos_enemigo", {}).values():
		if t is Dictionary and t.has("modelo"):
			usados[str(t["modelo"])] = true
	for n in d.get("npcs", []):
		if n is Dictionary and n.has("modelo"):
			usados[str(n["modelo"])] = true
	if d.has("musica"):
		usados[str(d["musica"])] = true
	for e in d.get("eventos", []):
		for a in e.get("hacer", []) if e is Dictionary else []:
			if a is Dictionary and a.has("sonido"):
				usados[str(a["sonido"])] = true
	return usados


static func _al_zip(zip: ZIPPacker, nombre: String, bytes: PackedByteArray) -> void:
	zip.start_file(nombre)
	zip.write_file(bytes)
	zip.close_file()


static func _escribir_seed(ruta: String, datos: Dictionary) -> Error:
	DirAccess.make_dir_recursive_absolute(ruta.get_base_dir())
	var f := FileAccess.open(ruta, FileAccess.WRITE)
	if f == null:
		return ERR_CANT_CREATE
	f.store_string(Operaciones.texto_seed(datos))  # como lo guarda el editor (enteros sin ".0")
	f.close()
	return OK


static func _error(motivo: String) -> Dictionary:
	return {"ok": false, "motivo": motivo}
