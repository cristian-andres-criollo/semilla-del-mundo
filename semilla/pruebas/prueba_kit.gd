extends SceneTree
## Prueba del kit del creador (Fase F, parte 4): plantillas, crear, revisar,
## empaquetar e instalar mundos (y rechazar paquetes peligrosos). Sin red ni ventana.
## Usa nombres de mundo únicos y los borra al final: no toca tus mundos.
## Uso (desde la carpeta semilla):
##   godot --headless --path . -s res://pruebas/prueba_kit.gd

const Kit = preload("res://core/kit.gd")
const Mundo = preload("res://core/mundo.gd")
const Glb = preload("res://core/glb.gd")
const RecursosDePrueba = preload("res://pruebas/recursos_de_prueba.gd")

var _fallos := 0
var _sufijo := str(Time.get_ticks_usec() % 1000000)
var _borrar_al_final: Array[String] = []


func _init() -> void:
	print("Prueba del kit del creador")

	print("Plantillas:")
	var plantillas := Kit.plantillas()
	_comprobar(plantillas.has("accion") and plantillas.has("magia") and plantillas.has("exploracion"),
		"hay plantillas de acción, magia y exploración (%s)" % ", ".join(plantillas))
	for p in plantillas:
		_comprobar(not Kit.plantilla(p).is_empty(), "la plantilla '%s' es un mundo válido" % p)

	print("Crear un mundo desde una plantilla:")
	var id := "kit_" + _sufijo
	var r := Kit.crear_desde_plantilla(id, "magia", "Torre de prueba")
	_anotar_mundo(id)
	_comprobar(r["ok"] and Mundo.cargar(id).get("nombre") == "Torre de prueba", "se crea con su nombre y sus reglas")
	_comprobar(Mundo.cargar(id).has("reglas") and Mundo.cargar(id)["reglas"]["estadisticas"].has("mana"),
		"conserva las reglas de la plantilla (maná, hechizos...)")
	_comprobar(not FileAccess.get_file_as_string(r.get("ruta", "")).contains("70.0"), "el archivo queda limpio (enteros sin «.0»)")
	_comprobar(not Kit.crear_desde_plantilla(id, "magia")["ok"], "no sobrescribe un mundo que ya existe")
	_comprobar(not Kit.crear_desde_plantilla("Mal Nombre", "magia")["ok"], "rechaza un nombre de archivo con espacios")
	_comprobar(str(Kit.crear_desde_plantilla("otro_" + _sufijo, "nada").get("motivo", "")).contains("No existe la plantilla"),
		"avisa si la plantilla no existe")

	print("Revisar un mundo:")
	var informe := Kit.revisar(id)
	_comprobar(informe["ok"] and str(informe["resumen"]).contains("Torre de prueba"), "un mundo bien hecho pasa la revisión")
	var carpeta_tmp := "user://prueba_kit_%s" % _sufijo
	var id_castillo := "castillo_" + _sufijo
	var ruta_castillo := RecursosDePrueba.crear_en(carpeta_tmp, id_castillo)
	var sobra := FileAccess.open(carpeta_tmp + "/%s/olvidado.png" % id_castillo, FileAccess.WRITE)
	sobra.store_buffer(RecursosDePrueba.piedra_png())
	sobra.close()
	informe = Kit.revisar(ruta_castillo)
	_comprobar(informe["ok"], "el castillo con recursos pasa la revisión")
	_comprobar(" ".join(informe["avisos"]).contains("olvidado.png"), "avisa de un archivo de la carpeta que no se usa")
	var roto := carpeta_tmp + "/roto.seed"
	var f := FileAccess.open(roto, FileAccess.WRITE)
	f.store_string('{"formato": "semilla-mundo", "version": 2, "nombre": "Roto", "bloques": [], "eventos": [{"cuando": "volar"}]}')
	f.close()
	informe = Kit.revisar(roto)
	_comprobar(not informe["ok"] and " ".join(informe["errores"]).contains("'cuando'"), "un mundo con errores no pasa y dice por qué")
	f = FileAccess.open(roto, FileAccess.WRITE)
	f.store_string('{"formato": "semilla-mundo", ')
	f.close()
	_comprobar(" ".join(Kit.revisar(roto)["errores"]).contains("JSON"), "un archivo mal escrito avisa de comas y llaves")

	print("Empaquetar e instalar:")
	DirAccess.remove_absolute(carpeta_tmp + "/%s/olvidado.png" % id_castillo)
	var paquete := carpeta_tmp + "/castillo.semilla"
	r = Kit.empaquetar(ruta_castillo, paquete)
	_comprobar(r["ok"] and FileAccess.file_exists(paquete), "el castillo y sus recursos caben en un solo .semilla")
	_comprobar(not Kit.empaquetar(roto, carpeta_tmp + "/roto.semilla")["ok"], "un mundo con errores no se empaqueta")
	r = Kit.instalar(paquete)
	_anotar_mundo(id_castillo)
	_comprobar(r["ok"] and r["id"] == id_castillo, "el paquete se instala en los mundos del usuario")
	var instalado := Mundo.ruta_de(id_castillo)
	_comprobar(instalado.begins_with(Mundo.CARPETA_USUARIO) and Kit.revisar(id_castillo)["ok"], "y el mundo instalado pasa la revisión")
	var original := FileAccess.get_file_as_bytes(carpeta_tmp + "/%s/torre.glb" % id_castillo)
	var copia := FileAccess.get_file_as_bytes("%s/%s/torre.glb" % [Mundo.CARPETA_USUARIO, id_castillo])
	_comprobar(not copia.is_empty() and Glb.huella(copia) == Glb.huella(original), "sus recursos llegan idénticos")
	_comprobar(str(Kit.instalar(paquete).get("motivo", "")).contains("Ya tienes"), "no reemplaza un mundo sin permiso")
	_comprobar(Kit.instalar(paquete, true)["ok"], "con permiso, sí lo reemplaza")

	print("Paquetes peligrosos o dañados:")
	var seed := FileAccess.get_file_as_bytes(ruta_castillo)
	var torre := RecursosDePrueba.torre_glb()
	var png := RecursosDePrueba.piedra_png()
	var wav := RecursosDePrueba.pitido_wav()
	var info := {"formato": "semilla-paquete", "version": 1, "id": "malo_" + _sufijo}
	var buenos := {"recursos/torre.glb": torre, "recursos/piedra.png": png, "recursos/pitido.wav": wav}
	_peligroso("traversal", {"paquete.json": info, "mundo.seed": seed, "recursos/../../fuera.gd": png}.merged(buenos),
		"no permitido", "un archivo que intenta salir de la carpeta (..)")
	_peligroso("subcarpeta", {"paquete.json": info, "mundo.seed": seed, "recursos/sub/x.png": png}.merged(buenos),
		"no permitido", "un archivo en una subcarpeta")
	_peligroso("extra", {"paquete.json": info, "mundo.seed": seed, "codigo.gd": "extends Node".to_utf8_buffer()}.merged(buenos),
		"no permitido", "un archivo fuera de recursos/ (por ejemplo, código)")
	_peligroso("sin_declarar", {"paquete.json": info, "mundo.seed": seed, "recursos/sorpresa.png": png}.merged(buenos),
		"no declara", "un archivo que el mundo no declara")
	_peligroso("sin_seed", {"paquete.json": info}, "le falta", "un paquete sin mundo")
	var mal_id := info.duplicate()
	mal_id["id"] = "../sistema"
	_peligroso("mal_id", {"paquete.json": mal_id, "mundo.seed": seed}.merged(buenos), "id de mundo no válido", "un id que intenta salir de la carpeta")
	_peligroso("falta", {"paquete.json": info, "mundo.seed": seed, "recursos/torre.glb": torre, "recursos/piedra.png": png},
		"le falta el archivo", "un recurso que falta")
	var trucado := buenos.duplicate()
	trucado["recursos/pitido.wav"] = png
	_peligroso("trucado", {"paquete.json": info, "mundo.seed": seed}.merged(trucado), "no es válido", "un recurso con contenido falso")
	var con_huellas := info.duplicate()
	con_huellas["archivos"] = {"torre.glb": "0".repeat(64)}
	_peligroso("huella", {"paquete.json": con_huellas, "mundo.seed": seed}.merged(buenos), "dañado", "un archivo cambiado (la huella no coincide)")
	_peligroso("mundo_malo", {"paquete.json": info, "mundo.seed": '{"formato": "otra-cosa"}'.to_utf8_buffer()},
		"no es válido", "un mundo inválido dentro del paquete")
	var basura := FileAccess.open(carpeta_tmp + "/basura.semilla", FileAccess.WRITE)
	basura.store_buffer(png)
	basura.close()
	_comprobar(str(Kit.instalar(carpeta_tmp + "/basura.semilla").get("motivo", "")).contains("No es un paquete"),
		"se rechaza: un archivo que no es un paquete")
	_comprobar(not FileAccess.file_exists("%s/malo_%s.seed" % [Mundo.CARPETA_USUARIO, _sufijo]),
		"ningún paquete rechazado dejó archivos instalados")

	# Crear desde cero: cada combinación da un mundo válido con el tipo de juego pedido.
	const TipoJuego = preload("res://core/tipo_juego.gd")
	var combinaciones := 0
	var validos := 0
	for vista in ["3d", "2.5d", "2d"]:
		for suelo in ["plano", "terreno"]:
			for lago in [false, true]:
				for mapa in ["abierto", "cerrado"]:
					var d := Kit.mundo_desde_cero("Prueba", {"vista": vista, "suelo": suelo, "lago": lago, "mapa": mapa,
						"modo": "jcj", "gravedad": 1.6, "tamano": "pequeno", "ejemplos": true})
					combinaciones += 1
					var t := TipoJuego.leer(d)
					var error := Mundo.validar(d)
					if error == "" and t["vista"] == vista and t["mapa"] == mapa and t["jcj"] and is_equal_approx(t["gravedad"], 1.6) \
							and (lago == TipoJuego.zonas(d).any(func(z: Dictionary) -> bool: return z["mecanica"] == "agua")):
						validos += 1
					else:
						print("    combinación mala: %s %s lago=%s %s → %s" % [vista, suelo, lago, mapa, error])
	_comprobar(validos == combinaciones, "crear desde cero: las %d combinaciones dan mundos válidos con lo pedido" % combinaciones)
	var colinas := Kit.mundo_desde_cero("Colinas", {"vista": "3d", "suelo": "terreno", "tamano": "grande"})
	_comprobar(colinas.has("terreno") and int(colinas["terreno"]["celdas"]) <= 128, "suelo con colinas: un terreno para esculpir")
	_comprobar(not Kit.mundo_desde_cero("Plano 2D", {"vista": "2d", "suelo": "terreno"}).has("terreno"), "en 2D el suelo es de bloques")
	var id_cero := "cero_%s" % _sufijo
	var r_cero := Kit.crear_desde_cero(id_cero, "Mi Juego 2D", {"vista": "2d", "modo": "un_jugador", "ciclo": true})
	_borrar_al_final.append(id_cero)
	_comprobar(r_cero["ok"] and Mundo.cargar(id_cero).get("juego", {}).get("vista") == "2d", "se guarda y se puede abrir")
	_comprobar(not Kit.crear_desde_cero(id_cero, "Otra vez", {})["ok"], "no pisa un mundo que ya existe")

	for mundo in _borrar_al_final:
		_borrar_mundo(mundo)
	_borrar(carpeta_tmp)
	print("RESULTADO: %s (%d fallos)" % ["TODO BIEN" if _fallos == 0 else "HAY FALLOS", _fallos])
	quit(_fallos)


## Crea un .semilla con estos archivos (los diccionarios van como JSON) y comprueba que se rechaza.
func _peligroso(nombre: String, archivos: Dictionary, motivo: String, descripcion: String) -> void:
	var ruta := "user://prueba_kit_%s/%s.semilla" % [_sufijo, nombre]
	var zip := ZIPPacker.new()
	zip.open(ruta)
	for archivo in archivos:
		var contenido: Variant = archivos[archivo]
		zip.start_file(archivo)
		zip.write_file(JSON.stringify(contenido).to_utf8_buffer() if contenido is Dictionary else contenido)
		zip.close_file()
	zip.close()
	var r := Kit.instalar(ruta)
	_comprobar(not r["ok"] and str(r.get("motivo", "")).contains(motivo), "se rechaza: %s" % descripcion)
	if r["ok"] or not str(r.get("motivo", "")).contains(motivo):
		print("        resultado: %s" % r)
	if r["ok"]:
		_anotar_mundo(str(r["id"]))


func _anotar_mundo(id: String) -> void:
	if not id in _borrar_al_final:
		_borrar_al_final.append(id)


func _borrar_mundo(id: String) -> void:
	var ruta := "%s/%s.seed" % [Mundo.CARPETA_USUARIO, id]
	if FileAccess.file_exists(ruta):
		DirAccess.remove_absolute(ruta)
	_borrar("%s/%s" % [Mundo.CARPETA_USUARIO, id])


func _comprobar(condicion: bool, descripcion: String) -> void:
	if condicion:
		print("  OK    " + descripcion)
	else:
		print("  FALLO " + descripcion)
		_fallos += 1


func _borrar(ruta: String) -> void:
	var dir := DirAccess.open(ruta)
	if dir == null:
		return
	for sub in dir.get_directories():
		_borrar(ruta + "/" + sub)
	for archivo in dir.get_files():
		dir.remove(archivo)
	DirAccess.remove_absolute(ruta)
