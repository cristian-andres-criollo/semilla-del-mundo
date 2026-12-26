extends Control
## Pantalla de inicio: cuatro botones grandes (Jugar, Crear, Publicar, Mi cuenta)
## y Ajustes. Lo técnico (IP, puertos, directorio) queda en «Avanzado».
## La primera vez muestra una bienvenida de tres pasos.
## Habla con la escena principal (cliente/main.gd) a través de `principal`.

const Mundo = preload("res://core/mundo.gd")
const Kit = preload("res://core/kit.gd")
const Avatares = preload("res://red/avatares.gd")
const Directorio = preload("res://cliente/directorio.gd")
const Controles = preload("res://cliente/controles.gd")
const ClavesIa = preload("res://cardinal/claves_ia.gd")
const Tema = preload("res://cliente/tema.gd")
const Aspecto = preload("res://core/aspecto.gd")
const TipoJuego = preload("res://core/tipo_juego.gd")
const Relevo = preload("res://red/relevo.gd")
const Sonidos = preload("res://core/sonidos.gd")
const FondoMenu = preload("res://cliente/fondo_menu.gd")
const Rendimiento = preload("res://cliente/rendimiento.gd")
const ModeracionDueno = preload("res://cliente/moderacion_dueno.gd")
const Certificados = preload("res://red/certificados.gd")

const ARCHIVO := "user://inicio.cfg"
const ANCHO := 560.0
const PLANTILLAS := {
	"accion": "Acción: combate y enemigos",
	"magia": "Magia: habilidades y maná",
	"exploracion": "Exploración: un mundo para recorrer",
}

var principal: Node
var estado: Label
var _desplazar: ScrollContainer
var lista_mundos: VBoxContainer
var lista_publicos: VBoxContainer
var pagina := ""
var _contenido: VBoxContainer
var _mundo_elegido := ""
var _accion_esperando := ""  # Ajustes: acción a la que se le está cambiando la tecla
var _boton_esperando: Button


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = Tema.tema()
	_aplicar_pantalla()
	# Detrás, un mundo vivo (cliente/fondo_menu.gd); encima, un velo para que se lea el menú.
	var mundo_fondo := FondoMenu.crear()
	if mundo_fondo:
		add_child(mundo_fondo)
	var fondo := TextureRect.new()
	fondo.texture = _velo()
	fondo.stretch_mode = TextureRect.STRETCH_SCALE
	fondo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	fondo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fondo.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if not mundo_fondo:
		var liso := ColorRect.new()
		liso.color = Color(0.05, 0.08, 0.1, 0.82)
		liso.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		add_child(liso)
	add_child(fondo)
	# El menú va a la izquierda; a la derecha se ve el mundo.
	var lado := VBoxContainer.new()
	lado.alignment = BoxContainer.ALIGNMENT_CENTER
	lado.set_anchors_and_offsets_preset(Control.PRESET_LEFT_WIDE)
	lado.offset_left = 48
	lado.offset_top = 24
	lado.offset_bottom = -24
	add_child(lado)
	var panel := PanelContainer.new()
	panel.custom_minimum_size.x = ANCHO
	lado.add_child(panel)
	var caja := VBoxContainer.new()
	caja.add_theme_constant_override("separation", 10)
	panel.add_child(caja)
	var cabecera := HBoxContainer.new()
	cabecera.add_theme_constant_override("separation", 14)
	caja.add_child(cabecera)
	var logo := TextureRect.new()
	logo.texture = load("res://icono.svg")
	logo.custom_minimum_size = Vector2(60, 60)
	logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	cabecera.add_child(logo)
	var nombres := VBoxContainer.new()
	nombres.alignment = BoxContainer.ALIGNMENT_CENTER
	nombres.add_theme_constant_override("separation", 0)
	cabecera.add_child(nombres)
	var titulo := Label.new()
	titulo.text = "Semilla del Mundo"
	titulo.add_theme_font_size_override("font_size", 30)
	nombres.add_child(titulo)
	var lema := Label.new()
	var version := str(ProjectSettings.get_setting("application/config/version", ""))
	lema.text = "Crea mundos, compártelos y vívelos" + ("  ·  v" + version if version != "" else "")
	lema.add_theme_font_size_override("font_size", 14)
	lema.add_theme_color_override("font_color", Color(0.62, 0.8, 0.68))
	nombres.add_child(lema)
	caja.add_child(HSeparator.new())
	# El contenido se desplaza si no cabe en la pantalla (por ejemplo, Ajustes).
	_desplazar = ScrollContainer.new()
	_desplazar.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	caja.add_child(_desplazar)
	_contenido = VBoxContainer.new()
	_contenido.add_theme_constant_override("separation", 10)
	_contenido.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_desplazar.add_child(_contenido)
	_contenido.resized.connect(_ajustar_alto)
	get_viewport().size_changed.connect(_ajustar_alto)
	estado = Label.new()
	estado.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	estado.custom_minimum_size.x = ANCHO - 20
	estado.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	caja.add_child(estado)
	var pie := Label.new()
	pie.text = "F1: ayuda y controles"
	pie.add_theme_font_size_override("font_size", 14)
	pie.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	pie.modulate = Color(1, 1, 1, 0.6)
	caja.add_child(pie)

	var cfg := ConfigFile.new()
	var hay_cfg := cfg.load(ARCHIVO) == OK
	var nombre_guardado := str(cfg.get_value("cuenta", "nombre", "")) if hay_cfg else ""
	if nombre_guardado != "" and not Red.opciones.has("nombre"):
		Red.nombre_jugador = nombre_guardado
	if not hay_cfg or not bool(cfg.get_value("inicio", "bienvenida_vista", false)):
		mostrar("bienvenida")
	else:
		mostrar("inicio")


func elegir_mundo(id: String) -> void:
	_mundo_elegido = id


## Cambia de página: inicio, bienvenida, jugar, crear, publicar, cuenta, ajustes.
func mostrar(nombre_pagina: String) -> void:
	pagina = nombre_pagina
	_accion_esperando = ""
	for hijo in _contenido.get_children():
		hijo.queue_free()
	lista_mundos = null
	match nombre_pagina:
		"bienvenida": _pagina_bienvenida()
		"jugar": _pagina_jugar()
		"crear": _pagina_crear()
		"publicar": _pagina_publicar()
		"moderacion": _pagina_moderacion()
		"cuenta": _pagina_cuenta()
		"ajustes": _pagina_ajustes()
		_: _pagina_inicio()


# --- Páginas -------------------------------------------------------------------

func _pagina_inicio() -> void:
	_texto("Hola, %s. ¿Qué quieres hacer?" % Red.nombre_jugador, true)
	_boton_grande("Jugar", "Entra a un mundo: el tuyo o uno de internet.", mostrar.bind("jugar"))
	_boton_grande("Crear", "Haz tu propio juego: terreno, personajes, misiones y reglas.", mostrar.bind("crear"))
	_boton_grande("Publicar", "Pon tu mundo en línea para que otros entren.", mostrar.bind("publicar"))
	_boton_grande("Mi cuenta", "Tu nombre, contraseña y avatar.", mostrar.bind("cuenta"))
	var fila := HBoxContainer.new()
	fila.alignment = BoxContainer.ALIGNMENT_CENTER
	_contenido.add_child(fila)
	_boton("Ajustes", mostrar.bind("ajustes"), fila)
	_boton("Ayuda (F1)", _abrir_ayuda, fila)
	_boton("Salir", func() -> void: get_tree().quit(), fila)


func _pagina_bienvenida() -> void:
	_texto("Bienvenido a la Semilla del Mundo", true)
	_texto("1. Escribe tu nombre (lo verán los demás jugadores).")
	var campo := LineEdit.new()
	campo.placeholder_text = "Tu nombre: 3 a 16 letras, números o _"
	campo.text = Red.nombre_jugador
	_contenido.add_child(campo)
	_texto("2. Elige «Jugar» para entrar a un mundo, o «Crear» para hacer el tuyo.")
	_texto("3. Cuando tu mundo esté listo, «Publicar» lo pone en internet. Cardinal, la IA del mundo, lo cuida por ti.")
	_texto("En cualquier momento pulsa F1 para ver la ayuda y los controles.")
	_boton_grande("Empezar", "", func() -> void:
		if not _poner_nombre(campo.text):
			return
		var cfg := ConfigFile.new()
		cfg.load(ARCHIVO)
		cfg.set_value("inicio", "bienvenida_vista", true)
		cfg.save(ARCHIVO)
		mostrar("inicio"))


func _pagina_jugar() -> void:
	_volver()
	_titulo("Jugar")
	_texto("En mi computador (tú y quien se una a ti):")
	var fila := HBoxContainer.new()
	_contenido.add_child(fila)
	var selector := _selector_mundos(fila)
	_boton("Entrar", func() -> void:
		if _listo_para_jugar():
			principal._iniciar_servidor(true, selector.get_item_text(selector.selected)), fila)

	_seccion("Con un código")
	_texto("Si un amigo te pasó un código (por ejemplo SEMILLA-4F7K), escríbelo aquí: no hace falta IP ni abrir puertos.")
	var fila_codigo := HBoxContainer.new()
	_contenido.add_child(fila_codigo)
	var campo_codigo := LineEdit.new()
	campo_codigo.placeholder_text = "SEMILLA-XXXX"
	campo_codigo.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fila_codigo.add_child(campo_codigo)
	_boton("Entrar", func() -> void:
		var c := campo_codigo.text.strip_edges().to_upper()
		if not Relevo.es_codigo(c):
			poner_estado("Ese código no tiene la forma SEMILLA-XXXX (4 letras o números).")
			return
		if Red.direccion_relevo() == "":
			poner_estado("Falta el servidor de relevo: ponlo en Ajustes → Relevo (te lo da quien publica el mundo).")
			return
		if _listo_para_jugar():
			principal._unirse(c), fila_codigo)
	_boton("Mundos públicos", _buscar_publicos, fila_codigo)
	lista_publicos = VBoxContainer.new()
	_contenido.add_child(lista_publicos)

	_seccion("Directorio de una Semilla")
	_texto("Mundos en internet:")
	var fila_dir := HBoxContainer.new()
	_contenido.add_child(fila_dir)
	var campo_dir := LineEdit.new()
	campo_dir.placeholder_text = "Dirección del directorio (https://...:7800)"
	campo_dir.text = Directorio.recordado()
	campo_dir.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fila_dir.add_child(campo_dir)
	_boton("Buscar mundos", func() -> void:
		if campo_dir.text.strip_edges() == "":
			poner_estado("Escribe la dirección del directorio de una Semilla (te la da quien la publica).")
			return
		poner_estado("Buscando mundos...")
		principal._directorio.pedir(campo_dir.text), fila_dir)
	var desplazar := ScrollContainer.new()
	desplazar.custom_minimum_size = Vector2(ANCHO - 20, 0)
	desplazar.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_contenido.add_child(desplazar)
	lista_mundos = VBoxContainer.new()
	lista_mundos.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	desplazar.add_child(lista_mundos)

	var avanzado := _avanzado()
	_texto("Unirse con la IP de un amigo (en tu red o con el puerto abierto):", false, avanzado)
	var fila_ip := HBoxContainer.new()
	avanzado.add_child(fila_ip)
	var campo_ip := LineEdit.new()
	campo_ip.placeholder_text = "IP (por ejemplo 192.168.1.20)"
	campo_ip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fila_ip.add_child(campo_ip)
	var puerto := SpinBox.new()
	puerto.min_value = 1024
	puerto.max_value = 65535
	puerto.value = principal._puerto
	puerto.tooltip_text = "Puerto del mundo"
	fila_ip.add_child(puerto)
	_boton("Unirse", func() -> void:
		if _listo_para_jugar():
			principal._puerto = int(puerto.value)
			principal._unirse(campo_ip.text), fila_ip)


func _pagina_crear() -> void:
	_volver()
	_titulo("Crear")
	_seccion("Desde cero")
	_texto("Elige qué clase de juego quieres; todo se puede cambiar después en el editor («Juego del mundo → Tipo de juego»).")
	var nombre_cero := LineEdit.new()
	nombre_cero.placeholder_text = "Nombre del mundo (por ejemplo: Reino de las Nubes)"
	_contenido.add_child(nombre_cero)
	var rejilla := GridContainer.new()
	rejilla.columns = 2
	_contenido.add_child(rejilla)
	var opciones := {}
	var elegir := func(clave: String, texto: String, valores: Array) -> void:
		var l := Label.new()
		l.text = texto
		rejilla.add_child(l)
		var o := OptionButton.new()
		o.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		o.fit_to_longest_item = false
		for v in valores:
			o.add_item(str(v[1]))
			o.set_item_metadata(o.item_count - 1, v[0])
		rejilla.add_child(o)
		opciones[clave] = o
	var nombres := func(lista: Array) -> Array:
		return lista.map(func(v: String) -> Array: return [v, TipoJuego.NOMBRES.get(v, v)])
	elegir.call("vista", "Tipo de juego", nombres.call(TipoJuego.VISTAS))
	elegir.call("camara", "Cámara (3D)", nombres.call(["tercera_persona", "primera_persona", "isometrica", "cenital"]))
	elegir.call("dibujo", "Dibujo", nombres.call(TipoJuego.DIBUJOS))
	elegir.call("modo", "Modo", nombres.call(TipoJuego.MODOS))
	(opciones["modo"] as OptionButton).select(2)
	elegir.call("mapa", "Mapa", nombres.call(TipoJuego.MAPAS))
	elegir.call("tamano", "Tamaño", [["pequeno", "Pequeño (40 m)"], ["mediano", "Mediano (120 m)"], ["grande", "Grande (400 m)"]])
	(opciones["tamano"] as OptionButton).select(1)
	elegir.call("suelo", "Suelo (3D)", [["plano", "Plano"], ["terreno", "Colinas (para esculpir)"]])
	elegir.call("gravedad", "Gravedad", [[9.8, "Normal (Tierra)"], [1.6, "Baja (Luna)"], [3.7, "Media (Marte)"], [20.0, "Alta (pesada)"]])
	elegir.call("hora", "Luz", [[12.0, "Día"], [18.5, "Atardecer"], [0.0, "Noche"], [-1.0, "Día y noche (cambia sola)"]])
	var casillas := HFlowContainer.new()
	_contenido.add_child(casillas)
	var casilla := func(texto: String, marcada: bool) -> CheckBox:
		var c := CheckBox.new()
		c.text = texto
		c.button_pressed = marcada
		casillas.add_child(c)
		return c
	var doble := casilla.call("Doble salto", false) as CheckBox
	var lago := casilla.call("Con agua para nadar", true) as CheckBox
	var ejemplos := casilla.call("Con un guía y enemigos de ejemplo", true) as CheckBox
	_boton_grande("Crear desde cero y abrir el editor", "", func() -> void:
		var visible := nombre_cero.text.strip_edges()
		var id := Kit.id_desde_nombre(visible)
		if id == "":
			poner_estado("Escribe un nombre para tu mundo.")
			return
		var op := {}
		for k in opciones:
			var o: OptionButton = opciones[k]
			op[k] = o.get_item_metadata(o.selected)
		if float(op["hora"]) < 0.0:
			op["ciclo"] = true
			op["hora"] = 8.0
		op["doble_salto"] = doble.button_pressed
		op["lago"] = lago.button_pressed
		op["ejemplos"] = ejemplos.button_pressed
		var r := Kit.crear_desde_cero(id, visible, op)
		if not r["ok"]:
			poner_estado(str(r["motivo"]))
			return
		principal._abrir_editor(id))

	_seccion("Desde una plantilla")
	_texto("Un mundo de ejemplo para copiar y cambiar:")
	var nombre := LineEdit.new()
	nombre.placeholder_text = "Nombre del mundo (por ejemplo: El Valle Perdido)"
	_contenido.add_child(nombre)
	var fila := HBoxContainer.new()
	_contenido.add_child(fila)
	var plantilla := OptionButton.new()
	plantilla.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for id in Kit.plantillas():
		plantilla.add_item(PLANTILLAS.get(id, id.capitalize()))
		plantilla.set_item_metadata(plantilla.item_count - 1, id)
	fila.add_child(plantilla)
	_boton("Crear y abrir el editor", func() -> void:
		var visible := nombre.text.strip_edges()
		var id := Kit.id_desde_nombre(visible)
		if id == "":
			poner_estado("Escribe un nombre para tu mundo.")
			return
		var r := Kit.crear_desde_plantilla(id, str(plantilla.get_item_metadata(plantilla.selected)), visible)
		if not r["ok"]:
			poner_estado(str(r["motivo"]))
			return
		principal._abrir_editor(id), fila)

	_seccion("Mis mundos")
	_texto("Seguir editando un mundo que ya tienes:")
	var fila_editar := HBoxContainer.new()
	_contenido.add_child(fila_editar)
	var selector := _selector_mundos(fila_editar)
	_boton("Abrir en el editor", func() -> void:
		principal._abrir_editor(selector.get_item_text(selector.selected)), fila_editar)

	_seccion("Recibido")
	_texto("¿Te compartieron un mundo (archivo .semilla)?")
	var dialogo := _dialogo_archivo("*.semilla ; Mundo de la Semilla", "Elige el mundo que te compartieron")
	dialogo.file_selected.connect(func(ruta: String) -> void:
		var r := Kit.instalar(ruta)
		if r["ok"]:
			_mundo_elegido = r["id"]
			mostrar("crear")
			poner_estado("Mundo «%s» instalado. Ya aparece en tus mundos." % r["nombre"])
		else:
			poner_estado("No se instaló: " + str(r["motivo"])))
	_boton("Instalar mundo recibido", func() -> void: dialogo.popup_centered_ratio(0.7))


## Publicar → Moderación: lo que el Cardinal de cada mundo publicado anotó (reportes y
## sanciones) y las órdenes del dueño: vetar para siempre, quitar un veto o perdonar.
var _mundo_moderado := 0


func _pagina_moderacion() -> void:
	_volver()
	_titulo("Moderación")
	_texto("El Cardinal modera solo (tapa insultos, avisa, silencia y expulsa). Aquí ves lo que pasó y decides tú: "
		+ "vetar a alguien para siempre, quitarle un veto o perdonarle una sanción. Se aplica en unos segundos.")
	var mundos := ModeracionDueno.mundos()
	if mundos.is_empty():
		_texto("Todavía no has publicado ningún mundo.")
		return
	_mundo_moderado = clampi(_mundo_moderado, 0, mundos.size() - 1)
	var selector := OptionButton.new()
	for m in mundos:
		selector.add_item(str(m["id"]))
	selector.selected = _mundo_moderado
	selector.item_selected.connect(func(i: int) -> void:
		_mundo_moderado = i
		mostrar("moderacion"))
	_contenido.add_child(selector)
	var carpeta: String = mundos[_mundo_moderado]["carpeta"]
	var datos := ModeracionDueno.leer(carpeta)
	var ordenar := func(orden: String, jugador: String) -> void:
		var error := ModeracionDueno.ordenar(carpeta, orden, jugador)
		poner_estado(error if error != "" else {"vetar": "%s queda vetado.", "quitar_veto": "%s ya puede volver.",
			"perdonar": "%s queda perdonado."}[orden] % jugador.strip_edges())
	_seccion("Vetar a alguien")
	var fila := HBoxContainer.new()
	_contenido.add_child(fila)
	var nombre := LineEdit.new()
	nombre.placeholder_text = "Nombre del jugador"
	nombre.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fila.add_child(nombre)
	_boton("Vetar para siempre", func() -> void: ordenar.call("vetar", nombre.text), fila)
	_seccion("Sanciones en curso (%d)" % datos["sanciones"].size())
	if datos["sanciones"].is_empty():
		_texto("Nadie está silenciado ni expulsado ahora.")
	for s in datos["sanciones"]:
		var f := HBoxContainer.new()
		_contenido.add_child(f)
		_etiqueta_fila("%s: %s %d min más (%s)" % [s["jugador"], s["tipo"], s["minutos"], s["motivo"]], f)
		_boton("Perdonar", ordenar.bind("perdonar", s["jugador"]), f)
	_seccion("Vetados (%d)" % datos["vetados"].size())
	if datos["vetados"].is_empty():
		_texto("Nadie.")
	for v in datos["vetados"]:
		var f := HBoxContainer.new()
		_contenido.add_child(f)
		_etiqueta_fila(str(v), f)
		_boton("Quitar veto", ordenar.bind("quitar_veto", v), f)
	_seccion("Reportes de los jugadores (%d)" % datos["reportes"].size())
	if datos["reportes"].is_empty():
		_texto("Nadie ha reportado a nadie.")
	for r in datos["reportes"]:
		var f := HBoxContainer.new()
		_contenido.add_child(f)
		_etiqueta_fila("%s → %s: «%s» (%s)" % [r.get("de", "?"), r.get("a", "?"), r.get("motivo", ""), str(r.get("fecha", "")).left(16)], f)
		var frases: Array = r.get("ultimas_frases", []) if r.get("ultimas_frases") is Array else []
		f.tooltip_text = "Lo último que dijo %s:\n%s" % [r.get("a", ""), "\n".join(frases.map(func(x: Variant) -> String: return "· " + str(x)))]
		_boton("Vetar a %s" % r.get("a", ""), ordenar.bind("vetar", str(r.get("a", ""))), f)


func _pagina_publicar() -> void:
	_volver()
	_titulo("Publicar")
	_texto("Tu mundo queda en línea en este computador, con Cardinal cuidándolo. Tú entras a jugar y los demás se unen mientras esté abierto.")
	var fila := HBoxContainer.new()
	_contenido.add_child(fila)
	var selector := _selector_mundos(fila)
	var publico := CheckBox.new()
	publico.text = "Mostrarlo en la lista de mundos públicos (del relevo)"
	_boton("Publicar", func() -> void:
		if _listo_para_jugar():
			if publico.button_pressed:
				Red.opciones["publico"] = true
			else:
				Red.opciones.erase("publico")
			principal._publicar(selector.get_item_text(selector.selected)), fila)
	_contenido.add_child(publico)
	_texto("La Semilla le pide a tu router que abra el puerto (UPnP) y, si hay servidor de relevo (Ajustes), te da un código corto para compartir.")
	_boton("Moderación: reportes, sanciones y vetos", mostrar.bind("moderacion"))
	_separador()
	_texto("IA de Cardinal (opcional, gratis): con una clave, los personajes conversan con IA. "
		+ "Si un servicio se queda sin cupo, Cardinal usa el siguiente; sin ninguno, los personajes usan su diálogo fijo. "
		+ "Las claves se guardan solo en este computador y nunca se envían a los jugadores.")
	var rejilla := GridContainer.new()
	rejilla.columns = 3
	_contenido.add_child(rejilla)
	var campos := {}
	for nombre in ClavesIa.PROVEEDORES:
		var etiqueta := Label.new()
		etiqueta.text = {"groq": "Groq", "openrouter": "OpenRouter", "gemini": "Gemini"}.get(nombre, nombre)
		rejilla.add_child(etiqueta)
		var campo := LineEdit.new()
		campo.secret = true
		campo.placeholder_text = "Pega aquí tu clave" if nombre == "groq" else "(opcional, de respaldo)"
		campo.text = ClavesIa.leer(nombre)
		campo.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		rejilla.add_child(campo)
		campos[nombre] = campo
		_boton("Conseguir clave", OS.shell_open.bind(ClavesIa.PROVEEDORES[nombre][1]), rejilla)
	_boton("Guardar claves", func() -> void:
		for nombre in campos:
			ClavesIa.guardar(nombre, campos[nombre].text)
		poner_estado("Claves guardadas. Se usan la próxima vez que publiques o juegues en tu computador." if ClavesIa.hay_alguna()
			else "Sin claves: los personajes usarán su diálogo fijo."))
	var avanzado := _avanzado()
	_texto("Si el router no deja abrir el puerto del mundo (%d) y no hay relevo, puedes abrirlo a mano en el router o publicarlo en un servidor en la nube: mira «Publicar en internet» en el README." % principal._puerto, false, avanzado)


## La lista de mundos públicos del relevo: un botón por mundo (entra con su código).
func _buscar_publicos() -> void:
	var relevo := Red.direccion_relevo()
	if relevo == "":
		poner_estado("Falta el servidor de relevo: ponlo en Ajustes → Relevo.")
		return
	var http := HTTPRequest.new()
	http.timeout = 8.0
	add_child(http)
	http.request_completed.connect(func(resultado: int, codigo_http: int, _c: PackedStringArray, cuerpo: PackedByteArray) -> void:
		http.queue_free()
		if lista_publicos == null or not is_instance_valid(lista_publicos):
			return
		for h in lista_publicos.get_children():
			h.queue_free()
		var datos: Variant = JSON.parse_string(cuerpo.get_string_from_utf8()) if resultado == OK and codigo_http == 200 else null
		if not datos is Dictionary or not datos.get("mundos") is Array:
			poner_estado("El relevo no respondió (%s)." % relevo)
			return
		if datos["mundos"].is_empty():
			poner_estado("Ahora no hay mundos públicos en el relevo.")
		for m in datos["mundos"].slice(0, 50):
			if not m is Dictionary or not Relevo.es_codigo(str(m.get("codigo", ""))):
				continue
			var c := str(m["codigo"])
			_boton("%s  ·  %s  ·  %d conectados" % [str(m.get("nombre", "?")).left(40), c, int(m.get("conexiones", 0))], func() -> void:
				if _listo_para_jugar():
					principal._unirse(c), lista_publicos))
	var dir := Relevo.separar(relevo)
	if http.request("http://%s:%d/mundos" % [dir[0], dir[1]]) != OK:
		http.queue_free()
		poner_estado("No se pudo preguntar al relevo.")


func _pagina_cuenta() -> void:
	_volver()
	_titulo("Mi cuenta")
	_texto("Nombre (lo ven los demás):")
	var nombre := LineEdit.new()
	nombre.text = Red.nombre_jugador
	_contenido.add_child(nombre)
	_texto("Contraseña (protege tu personaje en cada mundo; no se guarda en disco):")
	var clave := LineEdit.new()
	clave.secret = true
	clave.text = Red.contrasena
	clave.placeholder_text = "6 o más caracteres"
	_contenido.add_child(clave)
	_texto("Avatar: " + ("elegido" if Red.avatar != "" else "ninguno (personaje de siempre)"))
	var etiqueta_avatar: Label = _contenido.get_child(_contenido.get_child_count() - 1)
	var fila := HBoxContainer.new()
	_contenido.add_child(fila)
	var dialogo := _dialogo_archivo("*.vrm ; Avatar VRM", "Elige tu avatar VRM")
	dialogo.file_selected.connect(func(ruta: String) -> void:
		var r := Avatares.elegir(ruta)
		if r["ok"]:
			Red.avatar = r["huella"]
			etiqueta_avatar.text = "Avatar: %s" % (r["titulo"] if r["titulo"] != "" else ruta.get_file())
		else:
			poner_estado(str(r["motivo"])))
	_boton("Elegir avatar (.vrm)", func() -> void: dialogo.popup_centered_ratio(0.7), fila)
	_boton("Quitar avatar", func() -> void:
		Avatares.quitar()
		Red.avatar = ""
		etiqueta_avatar.text = "Avatar: ninguno (personaje de siempre)", fila)
	_seccion("Seguridad")
	var cfg := ConfigFile.new()
	cfg.load(ARCHIVO)
	var guardado := str(cfg.get_value("cuenta", "recuperacion_" + Red.nombre_jugador.to_lower(), ""))
	_texto(("Tu último código de recuperación: %s (sirve una vez si olvidas la contraseña)." % guardado) if guardado != ""
		else "Al crear tu personaje recibes un código de recuperación: anótalo, sirve si olvidas la contraseña.")
	var avanzado := _avanzado()
	_texto("Cambiar la contraseña (se aplica la próxima vez que entres a un mundo):", false, avanzado)
	var actual := LineEdit.new()
	actual.secret = true
	actual.placeholder_text = "Contraseña actual"
	avanzado.add_child(actual)
	var nueva := LineEdit.new()
	nueva.secret = true
	nueva.placeholder_text = "Contraseña nueva (6 o más)"
	avanzado.add_child(nueva)
	_boton("Cambiar contraseña", func() -> void:
		if nueva.text.length() < 6:
			poner_estado("La contraseña nueva debe tener 6 o más caracteres.")
			return
		Red.pedir_cambio_contrasena(actual.text, nueva.text)
		poner_estado("Listo: se cambiará al entrar a un mundo (el Nexus comprueba la actual)."), avanzado)
	_texto("¿Olvidaste la contraseña? Escribe tu código de recuperación y una contraseña nueva:", false, avanzado)
	var codigo := LineEdit.new()
	codigo.placeholder_text = "XXXX-XXXX-XXXX"
	avanzado.add_child(codigo)
	var otra := LineEdit.new()
	otra.secret = true
	otra.placeholder_text = "Contraseña nueva (6 o más)"
	avanzado.add_child(otra)
	_boton("Recuperar", func() -> void:
		if otra.text.length() < 6 or codigo.text.strip_edges().length() < 12:
			poner_estado("Escribe el código completo y una contraseña nueva de 6 o más caracteres.")
			return
		Red.pedir_recuperacion(codigo.text.strip_edges(), otra.text)
		poner_estado("Listo: entra a un mundo con tu nombre y se pondrá la contraseña nueva."), avanzado)
	_boton_grande("Guardar", "", func() -> void:
		if not _poner_nombre(nombre.text):
			return
		if clave.text != "" and clave.text.length() < 6:
			poner_estado("La contraseña debe tener 6 o más caracteres.")
			return
		Red.contrasena = clave.text
		poner_estado("Guardado.")
		mostrar("inicio"))


func _pagina_ajustes() -> void:
	_volver()
	_titulo("Ajustes")
	_seccion("Gráficos")
	var calidades := HBoxContainer.new()
	calidades.add_theme_constant_override("separation", 8)
	_contenido.add_child(calidades)
	var nombres := {"baja": "Baja (computador modesto)", "media": "Media", "alta": "Alta (sombras y luz realistas)"}
	for c in Aspecto.CALIDADES:
		var boton := _boton(nombres[c], func() -> void:
			Aspecto.guardar_calidad(c)
			Aspecto.aplicar_ventana(get_viewport())
			mostrar("ajustes")
			poner_estado("Calidad gráfica: %s. Se aplica al entrar a un mundo." % c), calidades)
		boton.toggle_mode = true
		boton.button_pressed = Aspecto.calidad() == c
	var fila_fps := HBoxContainer.new()
	fila_fps.add_theme_constant_override("separation", 8)
	_contenido.add_child(fila_fps)
	var etiqueta_fps := Label.new()
	etiqueta_fps.text = "Límite de FPS:"
	fila_fps.add_child(etiqueta_fps)
	for limite in Aspecto.LIMITES_FPS:
		var b := _boton("Sin límite" if limite == 0 else str(limite), func() -> void:
			Aspecto.guardar_limite_fps(limite)
			Aspecto.aplicar_ventana(get_viewport())
			mostrar("ajustes")
			poner_estado("Límite de FPS: %s. 30 gasta mucha menos batería y CPU." % ("ninguno" if limite == 0 else str(limite))), fila_fps)
		b.toggle_mode = true
		b.button_pressed = Aspecto.limite_fps() == limite
	var fila_dibujo := HBoxContainer.new()
	fila_dibujo.add_theme_constant_override("separation", 8)
	_contenido.add_child(fila_dibujo)
	var etiqueta_dibujo := Label.new()
	etiqueta_dibujo.text = "Modo de dibujo:"
	fila_dibujo.add_child(etiqueta_dibujo)
	for modo in ["normal", "liviano"]:
		var b := _boton("Normal" if modo == "normal" else "Liviano (gráficas integradas)", func() -> void:
			var r := Aspecto.guardar_modo_dibujo(modo)
			mostrar("ajustes")
			poner_estado("Modo de dibujo %s: se aplica al volver a abrir la Semilla." % modo if r["ok"] else str(r["motivo"])), fila_dibujo)
		b.toggle_mode = true
		b.button_pressed = Aspecto.modo_dibujo() == modo
	_boton("Probar el rendimiento de este computador (30 s)", probar_rendimiento)
	var completa := CheckBox.new()
	completa.text = "Pantalla completa"
	completa.button_pressed = _pantalla_completa()
	completa.toggled.connect(func(activa: bool) -> void:
		var cfg := ConfigFile.new()
		cfg.load(ARCHIVO)
		cfg.set_value("ajustes", "pantalla_completa", activa)
		cfg.save(ARCHIVO)
		_aplicar_pantalla())
	_contenido.add_child(completa)
	_seccion("Sonido")
	var fila_volumen := HBoxContainer.new()
	_contenido.add_child(fila_volumen)
	var etiqueta_volumen := Label.new()
	etiqueta_volumen.text = "Efectos: %d%%" % Sonidos.volumen()
	etiqueta_volumen.custom_minimum_size.x = 130
	fila_volumen.add_child(etiqueta_volumen)
	var volumen := HSlider.new()
	volumen.min_value = 0
	volumen.max_value = 100
	volumen.step = 5
	volumen.value = Sonidos.volumen()
	volumen.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	volumen.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	volumen.value_changed.connect(func(v: float) -> void:
		etiqueta_volumen.text = "Efectos: %d%%" % int(v))
	volumen.drag_ended.connect(func(_cambio: bool) -> void:
		Sonidos.guardar_volumen(int(volumen.value))
		Sonidos.tocar("recoger"))
	fila_volumen.add_child(volumen)
	var fila_musica := HBoxContainer.new()
	_contenido.add_child(fila_musica)
	var etiqueta_musica := Label.new()
	etiqueta_musica.text = "Música y ambiente: %d%%" % Sonidos.volumen_musica()
	etiqueta_musica.custom_minimum_size.x = 130
	fila_musica.add_child(etiqueta_musica)
	var musica := HSlider.new()
	musica.min_value = 0
	musica.max_value = 100
	musica.step = 5
	musica.value = Sonidos.volumen_musica()
	musica.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	musica.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	musica.value_changed.connect(func(v: float) -> void:
		etiqueta_musica.text = "Música y ambiente: %d%%" % int(v))
	musica.drag_ended.connect(func(_cambio: bool) -> void:
		Sonidos.guardar_volumen_musica(int(musica.value)))
	fila_musica.add_child(musica)
	_seccion("Relevo")
	_texto("Servidor de relevo (para entrar y publicar con un código corto, sin abrir puertos). Te lo da quien lo administra.")
	var fila_relevo := HBoxContainer.new()
	_contenido.add_child(fila_relevo)
	var campo_relevo := LineEdit.new()
	campo_relevo.placeholder_text = "IP o nombre:7790"
	campo_relevo.text = Red.direccion_relevo()
	campo_relevo.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fila_relevo.add_child(campo_relevo)
	_boton("Guardar", func() -> void:
		var cfg := ConfigFile.new()
		cfg.load(ARCHIVO)
		cfg.set_value("ajustes", "relevo", campo_relevo.text.strip_edges())
		cfg.save(ARCHIVO)
		poner_estado("Relevo guardado." if campo_relevo.text.strip_edges() != "" else "Sin relevo."), fila_relevo)
	_seccion("Certificados de servidores")
	_texto("Para entrar a un servidor que no conoces, agrega el certificado (.crt) que te dé su dueño. Los mundos en los que ya confiaste al entrar también aparecen aquí: si olvidas uno, la próxima vez te volverá a preguntar.")
	_boton("Agregar certificado (.crt)…", _elegir_certificado)
	for c in Certificados.de_confianza():
		var fila_c := HBoxContainer.new()
		_contenido.add_child(fila_c)
		_etiqueta_fila("De confianza: %s…" % str(c["huella"]).left(23), fila_c)
		_boton("Quitar", func() -> void:
			var error := Certificados.quitar_confianza(c["huella"])
			mostrar("ajustes")
			poner_estado(error if error != "" else "Certificado quitado."), fila_c)
	for m in Certificados.conocidos():
		var fila_m := HBoxContainer.new()
		_contenido.add_child(fila_m)
		_etiqueta_fila("%s — %s…" % [m["destino"], str(m["huella"]).left(23)], fila_m)
		_boton("Olvidar", func() -> void:
			Certificados.olvidar_destino(m["destino"])
			mostrar("ajustes")
			poner_estado("La próxima vez que entres a %s te preguntará si confías." % m["destino"]), fila_m)
	_seccion("Teclas")
	_texto("Pulsa una acción y luego la tecla nueva. Las flechas siempre sirven para moverse.")
	var rejilla := GridContainer.new()
	rejilla.columns = 2
	_contenido.add_child(rejilla)
	for accion in Controles.ACCIONES:
		var etiqueta := Label.new()
		etiqueta.text = Controles.ACCIONES[accion][0]
		etiqueta.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		rejilla.add_child(etiqueta)
		var boton := Button.new()
		boton.text = Controles.nombre_tecla(accion)
		boton.custom_minimum_size.x = 140
		boton.pressed.connect(func() -> void:
			_accion_esperando = accion
			_boton_esperando = boton
			boton.text = "Pulsa una tecla…")
		rejilla.add_child(boton)
	_boton("Volver a las teclas de siempre", func() -> void:
		Controles.restablecer()
		mostrar("ajustes"))


## Velo: oscuro a la izquierda (donde va el menú) y casi transparente a la derecha.
static func _velo() -> Texture2D:
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.45, 1.0])
	g.colors = PackedColorArray([Color(0.02, 0.04, 0.05, 0.78), Color(0.02, 0.04, 0.05, 0.4), Color(0.02, 0.04, 0.05, 0.05)])
	var t := GradientTexture2D.new()
	t.gradient = g
	t.fill_from = Vector2(0.0, 0.5)
	t.fill_to = Vector2(1.0, 0.5)
	t.width = 256
	t.height = 4
	return t


static func _pantalla_completa() -> bool:
	var cfg := ConfigFile.new()
	cfg.load(ARCHIVO)
	return bool(cfg.get_value("ajustes", "pantalla_completa", false))


## Pantalla completa según Ajustes (no en pruebas ni sin pantalla).
func _aplicar_pantalla() -> void:
	if DisplayServer.get_name() == "headless" or OS.has_feature("editor_hint"):
		return
	var completa := _pantalla_completa()
	var actual := DisplayServer.window_get_mode()
	if completa and actual != DisplayServer.WINDOW_MODE_FULLSCREEN:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	elif not completa and actual == DisplayServer.WINDOW_MODE_FULLSCREEN:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)


## Ajustes: la tecla que se pulsa después de elegir una acción.
func _input(event: InputEvent) -> void:
	if _accion_esperando == "" or not event is InputEventKey or not event.pressed or event.echo:
		return
	get_viewport().set_input_as_handled()
	var accion := _accion_esperando
	_accion_esperando = ""
	if event.physical_keycode == KEY_ESCAPE:
		_boton_esperando.text = Controles.nombre_tecla(accion)
		return
	var error := Controles.asignar(accion, event.physical_keycode)
	mostrar("ajustes")
	poner_estado(error if error != "" else "«%s» ahora es la tecla %s." % [Controles.ACCIONES[accion][0], Controles.nombre_tecla(accion)])


# --- Ayudantes -----------------------------------------------------------------

## Ajustes → Agregar certificado: elige el .crt que te dio el dueño de un servidor.
func _elegir_certificado() -> void:
	var dialogo := FileDialog.new()
	dialogo.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	dialogo.access = FileDialog.ACCESS_FILESYSTEM
	dialogo.filters = PackedStringArray(["*.crt, *.pem ; Certificados"])
	dialogo.title = "Certificado del servidor"
	dialogo.use_native_dialog = true
	add_child(dialogo)
	dialogo.file_selected.connect(func(ruta: String) -> void:
		var error := Certificados.agregar_confianza(ruta)
		mostrar("ajustes")
		poner_estado(error if error != "" else "Certificado agregado: ya puedes entrar a ese servidor.")
		dialogo.queue_free())
	dialogo.canceled.connect(dialogo.queue_free)
	dialogo.popup_centered(Vector2i(700, 450))


## Mide cómo va el juego en este computador (cliente/rendimiento.gd), recomienda una calidad
## y deja un informe en el Escritorio.
func probar_rendimiento() -> void:
	var prueba := Rendimiento.crear()
	if prueba == null:
		return
	var fondo := get_node_or_null("FondoMenu")
	if fondo:
		fondo.visible = false   # que no dibuje a la vez
	_desplazar.visible = false
	add_child(prueba)
	prueba.terminado.connect(func(informe: Dictionary) -> void:
		if fondo:
			fondo.visible = true
		_desplazar.visible = true
		var recomendada: String = informe["recomendada"]
		var r: Dictionary = informe["resultados"].get(recomendada, {})
		mostrar("ajustes")
		poner_estado("Recomendada: calidad %s (%s FPS de media). Informe: %s" % [recomendada, r.get("fps_medio", "?"),
			informe.get("archivo", "")]))


func poner_estado(texto: String) -> void:
	estado.text = texto


func _poner_nombre(texto: String) -> bool:
	var n := texto.strip_edges()
	var regex := RegEx.create_from_string("^[A-Za-z0-9_]{3,16}$")
	if not regex.search(n):
		poner_estado("El nombre debe tener de 3 a 16 letras (sin tildes), números o _.")
		return false
	Red.nombre_jugador = n
	var cfg := ConfigFile.new()
	cfg.load(ARCHIVO)
	cfg.set_value("cuenta", "nombre", n)
	cfg.save(ARCHIVO)
	return true


func _listo_para_jugar() -> bool:
	if Red.nombre_jugador.strip_edges() == "":
		mostrar("cuenta")
		poner_estado("Primero escribe tu nombre.")
		return false
	return true


func _abrir_ayuda() -> void:
	var ayuda := principal.get_node_or_null("Ayuda")
	if ayuda:
		ayuda.alternar()


func _selector_mundos(padre: Control) -> OptionButton:
	var selector := OptionButton.new()
	selector.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for id in Mundo.listar():
		selector.add_item(id)
		if id == _mundo_elegido:
			selector.select(selector.item_count - 1)
	selector.item_selected.connect(func(i: int) -> void: _mundo_elegido = selector.get_item_text(i))
	padre.add_child(selector)
	return selector


func _dialogo_archivo(filtro: String, titulo: String) -> FileDialog:
	var dialogo := FileDialog.new()
	dialogo.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	dialogo.access = FileDialog.ACCESS_FILESYSTEM
	dialogo.filters = PackedStringArray([filtro])
	dialogo.title = titulo
	dialogo.use_native_dialog = true
	_contenido.add_child(dialogo)
	return dialogo


func _volver() -> void:
	_boton("← Volver", mostrar.bind("inicio")).size_flags_horizontal = Control.SIZE_SHRINK_BEGIN


func _titulo(texto: String) -> void:
	var l := Label.new()
	l.text = texto
	l.add_theme_font_size_override("font_size", 26)
	_contenido.add_child(l)


func _texto(texto: String, destacado := false, padre: Control = null) -> void:
	var l := Label.new()
	l.text = texto
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size.x = ANCHO - 20
	if destacado:
		l.add_theme_font_size_override("font_size", 20)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	(padre if padre else _contenido).add_child(l)


## Un texto en una fila con botones (deja sitio a los botones).
func _etiqueta_fila(texto: String, fila: Control) -> void:
	var l := Label.new()
	l.text = texto
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size.x = ANCHO - 200
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fila.add_child(l)


## Encabezado de sección dentro de una página.
func _seccion(texto: String) -> void:
	var l := Label.new()
	l.text = texto.to_upper()
	l.add_theme_font_size_override("font_size", 14)
	l.add_theme_color_override("font_color", Color(0.55, 0.82, 0.64))
	_contenido.add_child(l)


## El área desplazable mide lo que su contenido, sin pasar del alto de la ventana.
func _ajustar_alto() -> void:
	if _desplazar == null or not is_inside_tree():
		return
	var libre := get_viewport_rect().size.y - 260.0
	_desplazar.custom_minimum_size.y = clampf(_contenido.get_combined_minimum_size().y, 0.0, maxf(160.0, libre))


func _separador() -> void:
	_contenido.add_child(HSeparator.new())


func _boton(texto: String, al_pulsar: Callable, padre: Control = null) -> Button:
	var b := Button.new()
	b.text = texto
	b.pressed.connect(Sonidos.tocar.bind("clic", null, 1.0))
	b.pressed.connect(al_pulsar)
	(padre if padre else _contenido).add_child(b)
	return b


func _boton_grande(texto: String, descripcion: String, al_pulsar: Callable) -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2(ANCHO - 20, 70 if descripcion != "" else 50)
	b.pressed.connect(Sonidos.tocar.bind("clic", null, 1.0))
	b.pressed.connect(al_pulsar)
	b.tooltip_text = descripcion
	_contenido.add_child(b)
	# Título y descripción alineados a la izquierda, con una franja de color.
	var fila := HBoxContainer.new()
	fila.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	fila.offset_left = 0
	fila.offset_right = -14
	fila.add_theme_constant_override("separation", 14)
	fila.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(fila)
	var franja := ColorRect.new()
	franja.color = Color(0.36, 0.78, 0.5)
	franja.custom_minimum_size.x = 4
	franja.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fila.add_child(franja)
	var textos := VBoxContainer.new()
	textos.alignment = BoxContainer.ALIGNMENT_CENTER
	textos.add_theme_constant_override("separation", 0)
	textos.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	textos.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fila.add_child(textos)
	var nombre := Label.new()
	nombre.text = texto
	nombre.add_theme_font_size_override("font_size", 21)
	textos.add_child(nombre)
	if descripcion != "":
		var detalle := Label.new()
		detalle.text = descripcion
		detalle.add_theme_font_size_override("font_size", 14)
		detalle.add_theme_color_override("font_color", Color(0.72, 0.78, 0.75))
		detalle.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		textos.add_child(detalle)
	var flecha := Label.new()
	flecha.text = "›"
	flecha.add_theme_font_size_override("font_size", 28)
	flecha.add_theme_color_override("font_color", Color(0.55, 0.8, 0.62))
	fila.add_child(flecha)
	return b


## «Avanzado»: una sección plegada con las opciones técnicas.
func _avanzado() -> VBoxContainer:
	var boton := Button.new()
	boton.text = "▸ Avanzado"
	boton.flat = true
	boton.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_contenido.add_child(boton)
	var caja := VBoxContainer.new()
	caja.visible = false
	_contenido.add_child(caja)
	boton.pressed.connect(func() -> void:
		caja.visible = not caja.visible
		boton.text = ("▾ " if caja.visible else "▸ ") + "Avanzado")
	return caja
