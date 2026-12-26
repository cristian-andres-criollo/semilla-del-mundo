extends SceneTree
## Pruebas del inicio nuevo: nombres de mundo y teclas reasignables.
## godot --headless --path . -s pruebas/prueba_inicio.gd

const Kit = preload("res://core/kit.gd")
const Controles = preload("res://cliente/controles.gd")
const Aspecto = preload("res://core/aspecto.gd")
const Sonidos = preload("res://core/sonidos.gd")
const Muneco = preload("res://core/muneco.gd")
const AmbienteSonoro = preload("res://core/ambiente_sonoro.gd")
const Rendimiento = preload("res://cliente/rendimiento.gd")
const MundoAgrupar = preload("res://core/mundo.gd")
const ModeracionDueno = preload("res://cliente/moderacion_dueno.gd")
const Certificados = preload("res://red/certificados.gd")

var _fallos := 0


func _init() -> void:
	_comprobar(Kit.id_desde_nombre("El Valle Perdido") == "el_valle_perdido", "nombre con espacios → id")
	_comprobar(Kit.id_desde_nombre("  Montaña Ñandú!! ") == "montana_nandu", "tildes y ñ se quitan, signos fuera")
	_comprobar(Kit.id_desde_nombre("¿?") == "", "un nombre sin letras no da id")
	Controles.restablecer()
	_comprobar(Controles.tecla("hablar") == KEY_E, "teclas de siempre")
	_comprobar(Controles.asignar("hablar", KEY_F) == "", "se puede cambiar una tecla")
	_comprobar(Controles.tecla("hablar") == KEY_F, "la tecla nueva queda puesta")
	_comprobar(Controles.asignar("hablar", KEY_W) == "" and Controles.tecla("adelante") == KEY_F,
		"si la tecla estaba ocupada, las dos acciones se intercambian")
	_comprobar(Controles.asignar("saltar", KEY_F1) != "", "F1 está reservada")
	_comprobar(Controles.asignar("saltar", KEY_3) != "", "2-9 son de las habilidades")
	Controles.restablecer()
	_comprobar(Controles.tecla("adelante") == KEY_W and Controles.tecla("hablar") == KEY_E, "restablecer vuelve a lo de siempre")
	# Calidad gráfica (Ajustes): cambia los efectos del ambiente y se recuerda.
	var antes := Aspecto.calidad()
	Aspecto.guardar_calidad("baja")
	var env := Aspecto.entorno(Color.BLUE, Color.WHITE, Color.GREEN)
	_comprobar(not env.glow_enabled and not env.ssao_enabled and env.fog_enabled, "calidad baja: sin brillo ni SSAO, con niebla")
	Aspecto.guardar_calidad("alta")
	env = Aspecto.entorno(Color.BLUE, Color.WHITE, Color.GREEN)
	_comprobar(env.glow_enabled and env.ssao_enabled, "calidad alta: brillo y SSAO")
	var cfg := ConfigFile.new()
	cfg.load(Aspecto.ARCHIVO)
	_comprobar(cfg.get_value("ajustes", "calidad") == "alta", "la calidad queda guardada")
	Aspecto.guardar_calidad("ultra")
	_comprobar(Aspecto.calidad() == "alta", "una calidad que no existe se ignora")
	var m := Aspecto.material(Color.RED)
	# Sin pantalla (servidor o prueba) el material va sin textura; la textura se prueba aparte.
	_comprobar(m.albedo_color == Color.RED and (DisplayServer.get_name() == "headless" or m.albedo_texture != null), "material del color pedido")
	var tex := Aspecto.ruido()
	var img := tex.get_image() if tex else null
	_comprobar(img != null and img.get_width() == 256 and Aspecto.relieve() != null, "textura de ruido y relieve (ruido propio, sin módulo noise)")
	if img:
		img.clear_mipmaps()
		var borde := 0.0
		for y in 256:
			borde = maxf(borde, absf(img.get_pixel(0, y).r - img.get_pixel(255, y).r))
		_comprobar(borde < 0.05, "la textura se repite sin cortes (diferencia en el borde %.3f)" % borde)
	Aspecto.guardar_calidad(antes)
	# Sonidos sintetizados: cada uno existe, dura poco y no satura.
	for nombre in Sonidos.NOMBRES:
		var w := Sonidos.sonido(nombre)
		var duracion := w.data.size() / 2.0 / Sonidos.TASA if w else 0.0
		var pico := 0
		if w:
			for i in range(0, w.data.size(), 2):
				pico = maxi(pico, absi(w.data.decode_s16(i)))
		_comprobar(w != null and duracion > 0.02 and duracion < 1.0 and pico > 3000 and pico < 32001,
			"sonido «%s» (%.2f s)" % [nombre, duracion])
	_comprobar(Sonidos.sonido("no_existe") == null, "un sonido que no existe no rompe nada")
	var vol := Sonidos.volumen()
	Sonidos.guardar_volumen(140)
	_comprobar(Sonidos.volumen() == 100, "el volumen se limita a 100")
	Sonidos.guardar_volumen(vol)
	var vol_musica := Sonidos.volumen_musica()
	Sonidos.guardar_volumen_musica(-5)
	_comprobar(Sonidos.volumen_musica() == 0, "el volumen de la música no baja de 0")
	Sonidos.guardar_volumen_musica(vol_musica)
	# Música y ambiente: duran lo esperado, suenan y no saturan.
	for par in [["música", AmbienteSonoro.generar_musica(), AmbienteSonoro.DURACION_MUSICA],
			["viento", AmbienteSonoro.generar_viento(), AmbienteSonoro.DURACION_VIENTO],
			["grillos", AmbienteSonoro.generar_grillos(), 1.6], ["pájaro", AmbienteSonoro.generar_pajaro(0), 0.0]]:
		var ondas: PackedFloat32Array = par[1]
		var pico_ondas := 0.0
		for v in ondas:
			pico_ondas = maxf(pico_ondas, absf(v))
		var segundos := ondas.size() / float(AmbienteSonoro.TASA)
		_comprobar(pico_ondas > 0.1 and pico_ondas < 1.0 and (par[2] == 0.0 or absf(segundos - par[2]) < 0.01),
			"%s sintetizado (%.1f s, pico %.2f)" % [par[0], segundos, pico_ondas])
	# Personaje de piezas: anima sin romperse y obedece velocidad/ataque.
	var p := Muneco.crear(Color.RED, "npc")
	p.velocidad = 5.0
	for i in 20:
		p._animar(0.05)
	_comprobar(absf(p._piernas[0].rotation.x) > 0.05 or absf(p._piernas[1].rotation.x) > 0.05, "el personaje camina (piernas en movimiento)")
	# Salta, cae y muere: cambia la pose y vuelve a levantarse al revivir.
	var s := Muneco.crear(Color.BLUE)
	s.velocidad_vertical = 5.0
	for i in 20:
		s._animar(0.05)
	_comprobar(s._piernas[0].rotation.x > 0.5, "al saltar encoge una pierna")
	s.velocidad_vertical = -8.0
	for i in 20:
		s._animar(0.05)
	_comprobar(absf(s._brazos[0].rotation.z) > 0.8, "al caer abre los brazos")
	s.velocidad_vertical = 0.0
	s.muerto = true
	for i in 30:
		s._animar(0.05)
	_comprobar(absf(s.rotation.x - PI * 0.5) < 0.05, "al morir queda tumbado")
	s.muerto = false
	for i in 20:
		s._animar(0.05)
	_comprobar(absf(s.rotation.x) < 0.01 and absf(s.position.y) < 0.01, "al revivir se levanta")
	s.free()
	p.atacar()
	p._animar(0.1)
	_comprobar(p._brazos[1].rotation.x > 1.0, "al atacar levanta el brazo")
	_comprobar(p.torso is MeshInstance3D and p.torso.material_override is StandardMaterial3D, "el torso tiene material (para el destello)")
	p.free()
	# «Guardar informe»: los registros van, las claves y contraseñas no.
	const Informe = preload("res://cliente/informe.gd")
	var sucio := "GROQ gsk_abcdefghijklmnop y sk-or-v1-1234567890abcd y AIzaSyA1234567890\n" + \
		"--contrasena=clave123 password: \"hunter22\" token=xyz\n-----BEGIN PRIVATE KEY-----\nMIIEv\n-----END PRIVATE KEY-----\nNormal"
	var limpio := Informe.tapar(sucio)
	_comprobar(not limpio.contains("gsk_abc") and not limpio.contains("sk-or-v1") and not limpio.contains("AIzaSy")
		and not limpio.contains("clave123") and not limpio.contains("hunter22") and not limpio.contains("xyz")
		and not limpio.contains("MIIEv") and limpio.contains("contrasena=***") and limpio.contains("Normal"), "el informe tapa claves y contraseñas")
	DirAccess.make_dir_recursive_absolute("user://logs")
	var reg := FileAccess.open("user://logs/prueba_informe.log", FileAccess.WRITE)
	reg.store_string("[Cardinal] algo pasó --contrasena=secreta99\n")
	reg.close()
	var carpeta := ProjectSettings.globalize_path("user://prueba_informe")
	DirAccess.make_dir_recursive_absolute(carpeta)
	var r := Informe.guardar(carpeta)
	var zip := ZIPReader.new()
	var abierto: bool = r["ok"] and zip.open(r["ruta"]) == OK
	var archivos := zip.get_files() if abierto else PackedStringArray()
	_comprobar(archivos.has("informe/sistema.txt") and archivos.has("informe/registros/prueba_informe.log"), "el informe trae el sistema y los registros")
	var todo := ""
	for f in archivos:
		todo += zip.read_file(f).get_string_from_utf8()
	_comprobar(todo.contains("algo pasó") and not todo.contains("secreta99") and todo.contains("Semilla del Mundo"),
		"dentro del .zip tampoco hay contraseñas")
	_comprobar(not Array(archivos).any(func(f: String) -> bool: return f.contains("ia.cfg") or f.contains("tls") or f.ends_with(".key")),
		"no lleva claves de IA ni llaves de certificados")
	if abierto:
		zip.close()
	DirAccess.remove_absolute(r.get("ruta", ""))
	DirAccess.remove_absolute(carpeta)
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://logs/prueba_informe.log"))
	print("Prueba de rendimiento (cálculos e informe):")
	var tiempos := PackedFloat32Array()
	for i in 99:
		tiempos.append(1.0 / 60.0)
	tiempos.append(0.1)   # un tirón
	var medida := Rendimiento.resumir(tiempos)
	_comprobar(medida["cuadros"] == 100 and absf(medida["fps_bajo"] - 10.0) < 0.2 and medida["fps_medio"] > 50.0 and medida["fps_medio"] < 60.0,
		"mide los FPS de media y los de los peores momentos (%s y %s)" % [medida["fps_medio"], medida["fps_bajo"]])
	_comprobar(Rendimiento.recomendar({"baja": {"fps_medio": 120, "fps_bajo": 80}, "media": {"fps_medio": 70, "fps_bajo": 40},
		"alta": {"fps_medio": 40, "fps_bajo": 25}}) == "media", "recomienda la calidad más alta que va fluida")
	_comprobar(Rendimiento.recomendar({"baja": {"fps_medio": 20, "fps_bajo": 12}}) == "baja", "si ninguna va fluida, recomienda baja")
	var informe_rend := Rendimiento.armar_informe({"baja": {"fps_medio": 90.0, "fps_bajo": 55.0, "ms_cuadro": 11.1, "dibujos": 500, "triangulos": 200000}})
	var carpeta_rend := ProjectSettings.globalize_path("user://prueba_rendimiento_%d" % Time.get_ticks_usec())
	DirAccess.make_dir_recursive_absolute(carpeta_rend)
	var ruta_rend := Rendimiento.guardar_informe(informe_rend, carpeta_rend)
	var texto_rend := FileAccess.get_file_as_string(ruta_rend)
	_comprobar(texto_rend.contains("Calidad recomendada para este computador: baja") and texto_rend.contains("Procesador:")
		and FileAccess.file_exists(ruta_rend.get_basename() + ".json"), "guarda el informe (texto y JSON) con el equipo y la recomendación")
	for f in DirAccess.get_files_at(carpeta_rend):
		DirAccess.remove_absolute(carpeta_rend.path_join(f))
	DirAccess.remove_absolute(carpeta_rend)
	print("Modo de dibujo liviano:")
	var ruta_override := ProjectSettings.globalize_path("user://override_prueba_%d.cfg" % Time.get_ticks_usec())
	var modo_antes := Aspecto.modo_dibujo()
	_comprobar(Aspecto.guardar_modo_dibujo("liviano", ruta_override)["ok"] and Aspecto.modo_dibujo() == "liviano"
		and FileAccess.get_file_as_string(ruta_override).contains("renderer/rendering_method=\"mobile\""),
		"elegir «Liviano» deja el motor en modo Mobile para la próxima vez (override.cfg)")
	_comprobar(Aspecto.guardar_modo_dibujo("normal", ruta_override)["ok"] and not FileAccess.file_exists(ruta_override)
		and Aspecto.modo_dibujo() == "normal", "volver a «Normal» borra ese archivo")
	_comprobar(not Aspecto.guardar_modo_dibujo("rapidisimo", ruta_override)["ok"], "un modo que no existe se rechaza")
	Aspecto.guardar_modo_dibujo(modo_antes, ruta_override)
	if FileAccess.file_exists(ruta_override):
		DirAccess.remove_absolute(ruta_override)
	print("Panel de moderación del dueño:")
	var base_mod := ProjectSettings.globalize_path("user://prueba_moderacion_%d" % Time.get_ticks_usec())
	var carpeta_mod := base_mod.path_join("arena").path_join("cardinal-datos")
	DirAccess.make_dir_recursive_absolute(carpeta_mod)
	var ahora_mod := float(int(Time.get_unix_time_from_system()))   # entero: JSON no le recorta decimales
	var escribir := func(nombre: String, texto: String) -> void:
		var f := FileAccess.open(carpeta_mod.path_join(nombre), FileAccess.WRITE)
		f.store_string(texto)
		f.close()
	escribir.call("reportes.jsonl", JSON.stringify({"de": "Ana", "a": "Beto", "motivo": "insulta", "ultimas_frases": ["eres un ****"], "fecha": "2026-12-09 08:00"}) + "\n"
		+ JSON.stringify({"de": "Caro", "a": "Dani", "motivo": "spam", "ultimas_frases": [], "fecha": "2026-12-09 09:00"}) + "\n")
	escribir.call("sanciones.json", JSON.stringify({"beto": {"tipo": "silencio", "hasta": ahora_mod + 300, "motivo": "spam"},
		"viejo": {"tipo": "expulsion", "hasta": ahora_mod - 10, "motivo": "ya pasó"}}))
	escribir.call("moderacion.json", JSON.stringify({"vetados": ["troll"]}))
	var mundos_mod := ModeracionDueno.mundos(base_mod)
	var leido := ModeracionDueno.leer(carpeta_mod, ahora_mod)
	_comprobar(mundos_mod.size() == 1 and mundos_mod[0]["id"] == "arena", "encuentra los mundos publicados con su Cardinal")
	_comprobar(leido["reportes"].size() == 2 and leido["reportes"][0]["a"] == "Dani" and leido["sanciones"].size() == 1
		and leido["sanciones"][0]["minutos"] == 5 and leido["vetados"] == ["troll"],
		"lee reportes (los nuevos primero), sanciones en curso (no las vencidas) y vetados")
	_comprobar(ModeracionDueno.ordenar(carpeta_mod, "vetar", "Beto") == "" and ModeracionDueno.ordenar(carpeta_mod, "perdonar", "Dani") == ""
		and FileAccess.get_file_as_string(carpeta_mod.path_join("ordenes.jsonl")).count("\n") == 2,
		"las órdenes del dueño se le dejan al Cardinal (una por línea)")
	_comprobar(ModeracionDueno.ordenar(carpeta_mod, "borrar_mundo", "Beto") != "" and ModeracionDueno.ordenar(carpeta_mod, "vetar", " ") != "",
		"una orden desconocida o sin nombre se rechaza")
	for f in DirAccess.get_files_at(carpeta_mod):
		DirAccess.remove_absolute(carpeta_mod.path_join(f))
	DirAccess.remove_absolute(carpeta_mod)
	DirAccess.remove_absolute(base_mod.path_join("arena"))
	DirAccess.remove_absolute(base_mod)
	print("Certificados de servidores (Ajustes):")
	var dir_cert := ProjectSettings.globalize_path("user://prueba_cert_%d" % Time.get_ticks_usec())
	DirAccess.make_dir_recursive_absolute(dir_cert)
	Certificados.crear_par(dir_cert.path_join("a.crt"), dir_cert.path_join("a.key"))
	Certificados.crear_par(dir_cert.path_join("b.crt"), dir_cert.path_join("b.key"))
	var confianza := dir_cert.path_join("confianza.crt")
	_comprobar(Certificados.agregar_confianza(dir_cert.path_join("a.crt"), confianza) == ""
		and Certificados.agregar_confianza(dir_cert.path_join("b.crt"), confianza) == ""
		and Certificados.de_confianza(confianza).size() == 2, "se agregan certificados .crt a la confianza")
	_comprobar(Certificados.agregar_confianza(dir_cert.path_join("a.crt"), confianza).contains("ya estaba")
		and Certificados.agregar_confianza(dir_cert.path_join("a.key"), confianza).contains("no es un certificado"),
		"no se repiten, y una llave u otro archivo se rechaza")
	var cert_tls := X509Certificate.new()
	_comprobar(cert_tls.load(confianza) == OK, "el archivo sirve para la conexión cifrada (TLS)")
	var huella_a := Certificados.huella(dir_cert.path_join("a.crt"))
	Certificados.quitar_confianza(huella_a, confianza)
	var quedan := Certificados.de_confianza(confianza)
	_comprobar(quedan.size() == 1 and quedan[0]["huella"] != huella_a, "se quita uno por su huella")
	for f in DirAccess.get_files_at(dir_cert):
		DirAccess.remove_absolute(dir_cert.path_join(f))
	DirAccess.remove_absolute(dir_cert)
	print("Bloques repetidos en un solo dibujo:")
	var d_bloques: Dictionary = MundoAgrupar.cargar("inicio")
	var bloques_antes: int = d_bloques["bloques"].size()
	for i in 30:
		d_bloques["bloques"].append({"pos": [i, 0.5, -20], "tam": [1, 1 + i % 3, 1], "color": ["#a05030", "#808890"][i % 2], "acabado": "ladrillo"})
	d_bloques["bloques"].append({"id": "puerta_prueba", "pos": [0, 1, -25], "tam": [1, 1, 1], "color": "#a05030", "acabado": "ladrillo"})
	d_bloques["bloques"].append({"pos": [3, 0, -25], "tam": [2, 1, 2], "color": "#a05030", "acabado": "ladrillo", "mecanica": "agua"})
	var m_bloques: Node3D = MundoAgrupar.new()
	root.add_child(m_bloques)
	m_bloques.construir(d_bloques, false)
	m_bloques._agrupar_bloques()
	var juntos := m_bloques.get_children().filter(func(n: Node) -> bool: return n is MultiMeshInstance3D)
	var instancias := 0
	for j in juntos:
		instancias += (j as MultiMeshInstance3D).multimesh.instance_count
	var cuerpos := m_bloques.get_children().filter(func(n: Node) -> bool: return n is StaticBody3D and n.has_meta("indice_bloque"))
	var puerta: Node = m_bloques._bloques_por_id.get("puerta_prueba")
	_comprobar(instancias >= 30 and juntos.size() >= 2 and cuerpos.size() == bloques_antes + 32,
		"los bloques iguales se dibujan juntos (%d bloques en %d dibujos) y cada uno sigue chocando" % [instancias, juntos.size()])
	_comprobar(puerta != null and puerta.find_children("*", "MeshInstance3D", false, false).size() == 1,
		"un bloque con id (lo mueven los eventos) y el agua quedan aparte")
	m_bloques.free()
	print("RESULTADO: %s (%d fallos)" % ["TODO BIEN" if _fallos == 0 else "HAY FALLOS", _fallos])
	quit(0 if _fallos == 0 else 1)


func _comprobar(condicion: bool, texto: String) -> void:
	print(("  OK    " if condicion else "  FALLA ") + texto)
	if not condicion:
		_fallos += 1
