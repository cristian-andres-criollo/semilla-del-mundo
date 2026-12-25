extends Node3D
## Editor de mundos dentro del juego.
## Crea o modifica un mundo .seed colocando bloques, enemigos, portales y el
## punto de aparición con el ratón, sin escribir JSON ni programar.
##
## Está dividido en dos partes:
##   1. API de edición (nuevo_mundo, colocar_*, borrar_en, deshacer, guardar):
##      cada cambio es una operación (editor/operaciones.gd) que cambia el
##      diccionario `datos` con el mismo formato que lee el juego.
##   2. Interacción (cámara, cursor, teclado e interfaz) que llama a esa API.
##
## En una sesión de edición en red (editor/colaboracion.gd) las operaciones
## no se aplican aquí directamente: las valida y reparte el anfitrión.

const Mundo = preload("res://core/mundo.gd")
const Kit = preload("res://core/kit.gd")
const Operaciones = preload("res://editor/operaciones.gd")
const Colaboracion = preload("res://editor/colaboracion.gd")
const RedScript = preload("res://red/red.gd")

const MAX_HISTORIAL := Operaciones.MAX_HISTORIAL
const PASO_REJILLA := 0.25
const COLOR_FANTASMA := Color(0.4, 0.8, 1.0, 0.45)
const COLOR_BORRAR := Color(1.0, 0.25, 0.25, 0.5)

## Enemigos listos para usar en cualquier mundo; al colocar uno se copia al .seed.
const CATALOGO_ENEMIGOS := Operaciones.CATALOGO_ENEMIGOS
## Autor de los cambios hechos en esta PC (1 = anfitrión o editor a solas).
const AUTOR_LOCAL := 1

enum Herramienta { SELECCIONAR, BLOQUE, ENEMIGO, PORTAL, NPC, APARICION, BORRAR, MODELO, TERRENO, ENTIDAD }
const NOMBRES_HERRAMIENTA := ["Seleccionar", "Bloque", "Enemigo", "Portal", "Personaje", "Aparición", "Borrar", "Modelo", "Terreno", "Entidad"]
const AYUDA_HERRAMIENTA := [
	"Elige un objeto con clic (o en la Jerarquía) y arrástralo para moverlo. Flechas: mover · RePág/AvPág: subir/bajar · Ctrl+D: duplicar · Supr: borrar · F: ver",
	"Clic: pone un bloque apoyado en lo que señalas · R: girar 15°",
	"Clic: pone un enemigo", "Clic: pone un portal", "Clic: pone un personaje (NPC)",
	"Clic: mueve el punto donde aparecen los jugadores", "Clic: borra lo que señalas",
	"Clic: pone el modelo elegido en la Biblioteca · R: girar 15°",
	"Mantén el clic sobre el terreno para esculpirlo con el pincel elegido (un trazo = un Ctrl+Z)",
	"Clic: pone una entidad del tipo elegido (los tipos se crean en «Juego del mundo → Entidades») · R: girar 15° · tecla 0"]
const PanelJuego = preload("res://editor/panel_juego.gd")
const Jerarquia = preload("res://editor/jerarquia.gd")
const Inspector = preload("res://editor/inspector.gd")
const Biblioteca = preload("res://editor/biblioteca.gd")
const ModelosBiblioteca = preload("res://editor/modelos_biblioteca.gd")
const RecursosEditor = preload("res://editor/recursos_editor.gd")
const Piezas = preload("res://core/piezas.gd")
const Recursos = preload("res://core/recursos.gd")
const Gizmo = preload("res://editor/gizmo.gd")
const Terreno = preload("res://core/terreno.gd")
const PINCELES := {"subir": "Subir", "bajar": "Bajar", "aplanar": "Aplanar", "suavizar": "Suavizar"}
const Tema = preload("res://cliente/tema.gd")
const Entidades = preload("res://core/entidades.gd")
const Entidad = preload("res://core/entidad.gd")

var datos: Dictionary = {}
var id_mundo := ""
## Autoguardado: una copia de lo que se está editando cada AUTOGUARDADO_S segundos (si hubo
## cambios). Al guardar se borra; si el programa se cierra de golpe, al volver a abrir el mundo
## se ofrece recuperarla.
const CARPETA_AUTOGUARDADO := "user://autoguardado"
const AUTOGUARDADO_S := 30.0
var cambios_sin_guardar := 0
var _desde_autoguardado := 0.0
var _dialogo_recuperar: ConfirmationDialog
## El motivo del último cambio rechazado (lo muestra el panel «Juego del mundo»).
var ultimo_error := ""
## Panel «Juego del mundo»: NPC, misiones, objetos, enemigos, reglas y eventos.
var panel_juego: Window
var tutorial: Node   # editor/tutorial.gd
var _barra_herramientas: Control
var _zona_vista: Control
var herramienta: int = Herramienta.SELECCIONAR
var tamano_bloque := Vector3(2.0, 1.0, 2.0)
var color_bloque := Color("#9a7f66")
## Mecánica de los bloques que se ponen ("" = bloque normal; ver core/tipo_juego.gd).
var mecanica_bloque := ""
## Acabado de los bloques que se ponen (piedra, madera...; "" = el de siempre).
var acabado_bloque := ""
var giro := 0.0
var tipo_enemigo := "limo"
## Herramienta Entidad: el tipo que se pone (de `tipos_entidad`).
var tipo_entidad := ""
## Dónde están las piezas de la biblioteca (S25); las pruebas usan otra carpeta.
var carpeta_piezas := Piezas.CARPETA
var _seccion_entidad: VBoxContainer
var _selector_entidad: OptionButton
var destino_portal := ""
var nombre_portal := ""
## Herramienta Modelo: "biblioteca:pino" (de la Biblioteca) o el nombre de un recurso del mundo.
var modelo_elegido := ""
var escala_modelo := 1.0
var solido_modelo := true
## Herramienta Terreno: el pincel, su radio (m) y su fuerza (m por segundo en el centro).
var pincel := "subir"
var radio_pincel := 4.0
var fuerza_pincel := 2.0

## Valida y aplica las operaciones (a solas o como anfitrión) y guarda el historial.
var motor := Operaciones.new()
## Sesión de edición en red (inactiva si editas a solas).
var colab: Node
## Pruebas: si no es null, el cursor está fijo aquí (los bots no tienen ratón).
var cursor_fijo: Variant = null

var _mundo: Mundo
var _marcadores: Node3D
var _fantasma: MeshInstance3D
var _material_fantasma: StandardMaterial3D
var _regex_id := RegEx.create_from_string("^[a-z0-9_]{2,32}$")
var _reconstruir_pendiente := false
var _reloj_nombre: Timer

var _cursor_valido := false
var _cursor_pos := Vector3.ZERO
var _cursor_normal := Vector3.UP
var _cursor_objeto: Object = null

var _pivote: Node3D
var _camara: Camera3D
var _yaw := 0.0
var _pitch := 55.0
var _distancia := 26.0

# Interfaz
var _campo_id: LineEdit
var _campo_nombre: LineEdit
var _botones_herramienta: Array[Button] = []
var _seccion_bloque: Control
var _spin_tamano: Array[SpinBox] = []
var _boton_color: ColorPickerButton
var _etiqueta_giro: Label
var _seccion_enemigo: Control
var _selector_enemigo: OptionButton
var _seccion_portal: Control
var _campo_destino: LineEdit
var _campo_nombre_portal: LineEdit
var _botones_cielo: Array[ColorPickerButton] = []
var _check_proyecto: CheckBox
var _menu_archivo: PopupMenu
var _menu_abrir: PopupMenu
var _jerarquia: Jerarquia
var _inspector: Inspector
var _biblioteca: Biblioteca
var _seccion_herramienta: VBoxContainer
var _titulo_herramienta: Label
var _seccion_mundo: VBoxContainer
var _ventana_sesion: Window
var _recursos_editor: RecursosEditor
var _seccion_modelo: VBoxContainer
var _etiqueta_modelo: Label
var _spin_escala_modelo: SpinBox
var _check_solido: CheckBox
var _vista_modelo: Node3D       # vista previa del modelo que se va a poner
var _vista_modelo_de := ""
var _arrastre := {}
var _trazo := {}  # herramienta Terreno: {originales: {índice: altura}, objetivo} mientras se pinta
var _seccion_terreno: VBoxContainer
var _caja_crear_terreno: VBoxContainer
var _caja_pincel: VBoxContainer
var _gizmo: Gizmo
var _vista_gizmo := {}  # mientras se arrastra el gizmo: los valores nuevos (aún sin aplicar)
var _botones_gizmo := {}  # herramienta Seleccionar: {altura, desfase, pos, inicio, base, movido}
var _estado: Label
var _botones_archivo := {}
# Interfaz de la sesión en red
var _campo_creador: LineEdit
var _campo_ip: LineEdit
var _spin_puerto: SpinBox
var _campo_clave: LineEdit
var _boton_abrir_sesion: Button
var _boton_unirse: Button
var _boton_salir_sesion: Button
var _lista_creadores: RichTextLabel
var _panel_creadores: PanelContainer


func _ready() -> void:
	_mundo = Mundo.new()
	_mundo.name = "Mundo"
	_mundo.modo_editor = true
	add_child(_mundo)
	_recursos_editor = RecursosEditor.new()
	_recursos_editor.name = "RecursosEditor"
	_recursos_editor.editor = self
	add_child(_recursos_editor)
	_marcadores = Node3D.new()
	_marcadores.name = "Marcadores"
	add_child(_marcadores)
	colab = Colaboracion.new()
	colab.editor = self
	add_child(colab)
	_reloj_nombre = Timer.new()
	_reloj_nombre.one_shot = true
	_reloj_nombre.wait_time = 0.6
	_reloj_nombre.timeout.connect(_enviar_nombre)
	add_child(_reloj_nombre)
	_crear_camara()
	_crear_fantasma()
	_gizmo = Gizmo.new()
	_gizmo.name = "Gizmo"
	add_child(_gizmo)
	_crear_interfaz()
	panel_juego = PanelJuego.new()
	panel_juego.editor = self
	add_child(panel_juego)
	tutorial = load("res://editor/tutorial.gd").new()
	tutorial.editor = self
	add_child(tutorial)

	var red := get_node_or_null("/root/Red")
	var opciones: Dictionary = red.opciones if red else {}
	# La sesión por argumentos se abre solo la primera vez (no al volver al editor).
	var sesion_por_argumentos := red != null and not red.has_meta("sesion_edicion_hecha") \
		and (opciones.has("editor-servidor") or opciones.has("editor-unirse"))
	var a_editar: String = red.editar_mundo if red else ""
	if sesion_por_argumentos and opciones.get("editor-servidor") is String:
		a_editar = opciones["editor-servidor"]
	if a_editar != "":
		abrir_mundo(a_editar)
		if red and not red.camara_editor.is_empty():
			poner_camara(red.camara_editor)
			red.camara_editor = {}
	else:
		nuevo_mundo("mi_mundo")
	_elegir_herramienta(Herramienta.SELECCIONAR)
	if sesion_por_argumentos:
		red.set_meta("sesion_edicion_hecha", true)
		_iniciar_sesion_por_argumentos(opciones)
	elif DisplayServer.get_name() != "headless" and not opciones.has("sin-tutorial"):
		tutorial.iniciar.call_deferred()   # la primera vez que se abre el editor


## Lo que resalta el tutorial en cada paso.
func zona_tutorial(que: String) -> Control:
	match que:
		"biblioteca":
			return _biblioteca
		"inspector":
			return _inspector
		"barra":
			return _barra_herramientas
		"vista":
			return _zona_vista
	return null


## --editor-servidor=MUNDO abre una sesión; --editor-unirse=IP se une a una.
## Usan también --puerto, --nombre y --clave-edicion. --bot-editor=GUION (pruebas).
func _iniciar_sesion_por_argumentos(opciones: Dictionary) -> void:
	var puerto := int(opciones.get("puerto", RedScript.PUERTO_POR_DEFECTO))
	var clave := str(opciones.get("clave-edicion", "")) if opciones.get("clave-edicion") is String else ""
	_spin_puerto.value = puerto
	_campo_clave.text = clave
	var error := ""
	if opciones.has("editor-servidor"):
		error = colab.abrir(puerto, _nombre_creador(), clave)
	else:
		var ip := str(opciones["editor-unirse"]) if opciones["editor-unirse"] is String else "127.0.0.1"
		_campo_ip.text = ip
		error = colab.unirse(ip, puerto, _nombre_creador(), clave)
	if error != "":
		poner_estado(error)
	if opciones.get("bot-editor") is String:
		# Bot de pruebas (pruebas/bot_editor.gd): no se incluye en los ejecutables.
		var guion: Script = load("res://pruebas/bot_editor.gd")
		if guion:
			var bot: Node = guion.new()
			bot.configurar(self, opciones["bot-editor"])
			add_child(bot)


# =============================================================================
# 1. API DE EDICIÓN
# =============================================================================

func nuevo_mundo(id: String, plantilla := "") -> void:
	if colab.activa:
		poner_estado("En una sesión de edición no se puede empezar otro mundo; sal de la sesión primero.")
		return
	id_mundo = id
	# Desde una plantilla del kit del creador (acción, magia, exploración...).
	var desde := Kit.plantilla(plantilla) if plantilla != "" else {}
	if not desde.is_empty():
		desde["nombre"] = "Mundo nuevo"
		_poner_datos(desde)
		poner_estado("Mundo nuevo desde la plantilla '%s'. Sus reglas y eventos están en el .seed." % plantilla)
		return
	_poner_datos({
		"formato": Mundo.FORMATO,
		"version": Mundo.VERSION,
		"nombre": "Mundo nuevo",
		"descripcion": "Creado con el editor de la Semilla.",
		"cielo": {"arriba": "#3a6fb5", "horizonte": "#b7d3ee", "suelo": "#3b4a2f"},
		"sol": {"rotacion": [-50, -30, 0], "color": "#fff6e0", "energia": 1.0},
		"aparicion": {"centro": [0, 1, 0], "radio": 3},
		"limite_caida": -20,
		"jugador": {"vida": 100, "ataque": 10, "defensa": 2,
			"por_nivel": {"vida": 10, "ataque": 2, "defensa": 1}},
		"tipos_enemigo": {},
		"enemigos": [],
		"portales": [],
		"bloques": [{"pos": [0, -0.5, 0], "tam": [30, 1, 30], "color": "#5f8f52"}],
	})
	poner_estado("Mundo nuevo. Coloca bloques con clic izquierdo.")
	cambios_sin_guardar = 0
	_ofrecer_recuperacion("")


func abrir_mundo(nombre: String) -> bool:
	if colab.activa:
		poner_estado("En una sesión de edición no se puede abrir otro mundo; sal de la sesión primero.")
		return false
	var d := Mundo.cargar(nombre)
	if d.is_empty():
		nuevo_mundo(nombre.get_file().trim_suffix(".seed"))
		poner_estado("No se pudo abrir '%s'; empiezas uno nuevo con ese nombre." % nombre)
		return false
	id_mundo = nombre.get_file().trim_suffix(".seed")
	_poner_datos(d)
	cambios_sin_guardar = 0
	poner_estado("Editando '%s' (%s)." % [datos["nombre"], Mundo.ruta_de(nombre)])
	_ofrecer_recuperacion(Mundo.ruta_de(nombre))
	return true


# --- Autoguardado ----------------------------------------------------------------

func ruta_autoguardado(id := "") -> String:
	return "%s/%s.seed" % [CARPETA_AUTOGUARDADO, id if id != "" else id_mundo]


## Guarda una copia si hay cambios sin guardar. Devuelve si escribió algo.
func autoguardar() -> bool:
	if cambios_sin_guardar == 0 or _regex_id.search(id_mundo) == null or (colab.activa and not colab.es_anfitrion):
		return false
	DirAccess.make_dir_recursive_absolute(CARPETA_AUTOGUARDADO)
	var f := FileAccess.open(ruta_autoguardado(), FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(Operaciones.texto_seed(datos))
	f.close()
	return true


func _borrar_autoguardado() -> void:
	if id_mundo != "" and FileAccess.file_exists(ruta_autoguardado()):
		DirAccess.remove_absolute(ruta_autoguardado())


## {ruta, fecha} si hay una copia automática más nueva que el mundo guardado; si no, {}.
func hay_recuperacion(ruta_guardado := "") -> Dictionary:
	var copia := ruta_autoguardado()
	if id_mundo == "" or not FileAccess.file_exists(copia):
		return {}
	var t_copia := FileAccess.get_modified_time(copia)
	if ruta_guardado != "" and FileAccess.file_exists(ruta_guardado) and FileAccess.get_modified_time(ruta_guardado) > t_copia:
		return {}
	return {"ruta": copia, "fecha": Time.get_datetime_string_from_unix_time(t_copia, true).replace("T", " ")}


## Pone en el editor la copia automática (queda como cambios sin guardar).
func recuperar() -> bool:
	var info := hay_recuperacion()
	if info.is_empty():
		return false
	var d := Mundo.desde_texto(FileAccess.get_file_as_string(info["ruta"]))
	if d.is_empty():
		_borrar_autoguardado()
		poner_estado("La copia automática estaba dañada y se descartó.")
		return false
	_poner_datos(d)
	cambios_sin_guardar = 1
	poner_estado("Recuperados los cambios del %s. Guarda (Ctrl+S) para conservarlos." % info["fecha"])
	return true


func descartar_recuperacion() -> void:
	_borrar_autoguardado()
	poner_estado("Copia automática descartada.")


func _ofrecer_recuperacion(ruta_guardado: String) -> void:
	var info := hay_recuperacion(ruta_guardado)
	if info.is_empty() or DisplayServer.get_name() == "headless":
		return
	if _dialogo_recuperar == null:
		_dialogo_recuperar = ConfirmationDialog.new()
		_dialogo_recuperar.title = "Recuperar cambios"
		_dialogo_recuperar.ok_button_text = "Recuperar"
		_dialogo_recuperar.cancel_button_text = "Descartar"
		_dialogo_recuperar.confirmed.connect(func() -> void: recuperar())
		_dialogo_recuperar.canceled.connect(descartar_recuperacion)
		add_child(_dialogo_recuperar)
	_dialogo_recuperar.dialog_text = "Este mundo tiene cambios sin guardar del %s\n(el programa se cerró antes de guardar). ¿Quieres recuperarlos?" % info["fecha"]
	_dialogo_recuperar.popup_centered()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		autoguardar()   # al cerrar la ventana sin guardar, queda la copia


func _poner_datos(d: Dictionary) -> void:
	datos = d
	motor.reiniciar(datos)
	_reconstruir()
	_sincronizar_interfaz()
	if panel_juego:
		panel_juego.refrescar()


func colocar_bloque(centro: Vector3) -> bool:
	var bloque := {"pos": _a_lista(centro), "tam": _a_lista(tamano_bloque), "color": "#" + color_bloque.to_html(false)}
	if giro != 0.0:
		bloque["giro"] = giro
	if mecanica_bloque != "":
		bloque["mecanica"] = mecanica_bloque
	if acabado_bloque != "":
		bloque["acabado"] = acabado_bloque
	return _enviar({"op": "agregar", "lista": "bloques", "elemento": bloque})


func colocar_enemigo(tipo: String, posicion: Vector3) -> bool:
	if not datos["tipos_enemigo"].has(tipo) and not CATALOGO_ENEMIGOS.has(tipo):
		poner_estado("No existe el tipo de enemigo '%s'." % tipo)
		return false
	return _enviar({"op": "agregar", "lista": "enemigos", "elemento": {"tipo": tipo, "pos": _a_lista(posicion)}})


## Pone una entidad del creador (especificacion/entidades.md) de un tipo que ya existe.
func colocar_entidad(tipo: String, posicion: Vector3) -> bool:
	if not datos.get("tipos_entidad", {}).has(tipo):
		poner_estado("Crea primero un tipo de entidad en «Juego del mundo → Entidades»." if tipo == ""
			else "No existe el tipo de entidad '%s'." % tipo)
		return false
	var elemento := {"tipo": tipo, "pos": _a_lista(posicion)}
	if giro != 0.0:
		elemento["giro"] = giro
	return _enviar({"op": "agregar", "lista": "entidades", "elemento": elemento})


## Los componentes con que se verá una entidad del editor (los de su tipo más los propios).
func componentes_de_entidad(e: Dictionary) -> Dictionary:
	var tipos: Variant = datos.get("tipos_entidad", {})
	var base := Entidades.componentes(tipos if tipos is Dictionary else {}, str(e.get("tipo", "")))
	var propios: Variant = e.get("componentes", {})
	return Entidades.combinar(base, propios if propios is Dictionary else {})


func colocar_portal(posicion: Vector3, destino: String, nombre: String) -> bool:
	destino = destino.strip_edges().to_lower()
	if destino == "":
		poner_estado("Escribe el mundo de destino del portal (por ejemplo: inicio).")
		return false
	return _enviar({"op": "agregar", "lista": "portales",
		"elemento": {"pos": _a_lista(posicion), "destino": destino, "nombre": nombre}})


func poner_aparicion(posicion: Vector3) -> bool:
	return _enviar({"op": "aparicion", "centro": _a_lista(posicion + Vector3(0.0, 1.0, 0.0))})


## clave: "arriba", "horizonte" o "suelo".
func poner_cielo(clave: String, color: Color) -> bool:
	return _enviar({"op": "cielo", "clave": clave, "color": "#" + color.to_html(false)})


func poner_nombre(texto: String) -> bool:
	return _enviar({"op": "nombre", "texto": texto})


## Cambia una sección entera del juego (NPC, misiones, objetos, enemigos, reglas,
## eventos, zonas, variables): se revisa como todo lo demás. `valor` null la quita.
func poner_seccion(clave: String, valor: Variant) -> bool:
	ultimo_error = ""
	return _enviar({"op": "seccion", "clave": clave, "valor": valor})


## Coloca un NPC nuevo (se edita en el panel «Juego del mundo»).
func colocar_npc(posicion: Vector3) -> bool:
	var npcs: Array = datos.get("npcs", []).duplicate(true)
	var n := npcs.size() + 1
	var ids := npcs.map(func(x: Variant) -> String: return str(x.get("id", "")) if x is Dictionary else "")
	while ids.has("npc_%d" % n):
		n += 1
	npcs.append({"id": "npc_%d" % n, "nombre": "Aldeano %d" % n, "pos": _a_lista(posicion), "color": "#c9a0dc",
		"dialogo": ["¡Hola, viajero!"]})
	return poner_seccion("npcs", npcs)


## Qué hay en ese punto: el enemigo, portal o NPC más cercano; si no hay, el
## bloque señalado; si no, la aparición. Devuelve {lista, id} o {}.
func buscar_en(punto: Vector3, objeto: Object) -> Dictionary:
	for lista_nombre in ["enemigos", "portales"]:
		var lista: Array = datos[lista_nombre]
		for i in range(lista.size() - 1, -1, -1):
			var p := Mundo.vector(lista[i]["pos"])
			if Vector2(p.x - punto.x, p.z - punto.z).length() <= 1.5 and absf(p.y - punto.y) < 3.0:
				return {"lista": lista_nombre, "id": str(lista[i]["_id"])}
	# Entidades: la más cercana dentro de su tamaño (al menos 1 m alrededor).
	var entidades: Array = datos.get("entidades", [])
	for i in range(entidades.size() - 1, -1, -1):
		var e: Variant = entidades[i]
		if not e is Dictionary:
			continue
		var p := Mundo.vector(e.get("pos"))
		var tam := Entidades.tamano(componentes_de_entidad(e))
		var radio := maxf(1.0, maxf(tam.x, tam.z) / 2.0 + 0.3)
		if Vector2(p.x - punto.x, p.z - punto.z).length() <= radio and punto.y >= p.y - 1.0 and punto.y <= p.y + tam.y + 1.0:
			return {"lista": "entidades", "id": str(e.get("_id", ""))}
	var npcs: Array = datos.get("npcs", [])
	for i in range(npcs.size() - 1, -1, -1):
		var p := Mundo.vector(npcs[i].get("pos")) if npcs[i] is Dictionary else Vector3.INF
		if Vector2(p.x - punto.x, p.z - punto.z).length() <= 1.5 and absf(p.y - punto.y) < 3.0:
			return {"lista": "npcs", "id": str(npcs[i].get("id", ""))}
	if objeto and objeto.has_meta("id_modelo"):
		var id_modelo := str(objeto.get_meta("id_modelo"))
		if Operaciones.buscar(datos.get("modelos", []), id_modelo) >= 0:
			return {"lista": "modelos", "id": id_modelo}
	if objeto and objeto.has_meta("id_bloque"):
		var id := str(objeto.get_meta("id_bloque"))
		if Operaciones.buscar(datos["bloques"], id) >= 0:
			return {"lista": "bloques", "id": id}
	var centro := Mundo.vector(datos.get("aparicion", {}).get("centro", [0, 1, 0]))
	if Vector2(centro.x - punto.x, centro.z - punto.z).length() <= float(datos.get("aparicion", {}).get("radio", 3)):
		return {"lista": "aparicion", "id": ""}
	return {}


## Borra el enemigo, portal o NPC más cercano al punto; si no hay, el bloque señalado.
## Devuelve qué se borró ("enemigo", "portal", "npc", "bloque") o "".
## (En una sesión como invitado, qué se pidió borrar: el anfitrión decide.)
func borrar_en(punto: Vector3, objeto: Object) -> String:
	var cual := buscar_en(punto, objeto)
	if cual.is_empty() or cual["lista"] == "aparicion":
		return ""
	if not _borrar(cual):
		return ""
	return {"enemigos": "enemigo", "portales": "portal", "npcs": "npc", "bloques": "bloque", "modelos": "modelo",
		"entidades": "entidad"}[cual["lista"]]


func _borrar(cual: Dictionary) -> bool:
	if cual["lista"] == "npcs":
		var resto: Array = datos.get("npcs", []).duplicate(true)
		var i := _indice_npc(cual["id"])
		if i < 0:
			return false
		resto.remove_at(i)
		return poner_seccion("npcs", resto if not resto.is_empty() else null)
	if cual["lista"] in Operaciones.LISTAS:
		return _enviar({"op": "borrar", "lista": cual["lista"], "id": cual["id"]})
	return false


func _indice_npc(id: String) -> int:
	var npcs: Array = datos.get("npcs", [])
	for i in npcs.size():
		if npcs[i] is Dictionary and str(npcs[i].get("id", "")) == id:
			return i
	return -1


# --- Selección (herramienta Seleccionar, Jerarquía e Inspector) ---------------

signal seleccion_cambiada

## Lo seleccionado: {lista: "bloques"|"enemigos"|"portales"|"modelos"|"npcs"|"aparicion", id} o {}.
## Es el principal (el último elegido): el que muestran el Inspector y las flechas.
var seleccion := {}
## Los demás seleccionados (Shift+clic): solo bloques, enemigos, portales y modelos.
var seleccion_extra: Array = []
## Lo copiado con Ctrl+C (también va al portapapeles del sistema, para pegarlo en otro mundo).
var _portapapeles := {}
const MARCA_PORTAPAPELES := "semilla_portapapeles"


func seleccionar(lista: String, id: String) -> bool:
	var antes := seleccion
	var habia_varios := not seleccion_extra.is_empty()
	seleccion_extra = []
	seleccion = {"lista": lista, "id": id} if lista != "" else {}
	if not seleccion.is_empty() and elemento_seleccionado().is_empty():
		seleccion = {}
	if seleccion != antes or habia_varios:
		seleccion_cambiada.emit()
	_actualizar_resaltado()
	return not seleccion.is_empty()


## Todo lo seleccionado: [{lista, id}, ...] (el principal primero).
func seleccionados() -> Array:
	return [] if seleccion.is_empty() else [seleccion] + seleccion_extra


func varios_seleccionados() -> bool:
	return not seleccion_extra.is_empty()


## Shift+clic (o Ctrl+clic en la Jerarquía): agrega o quita un objeto de la selección.
func alternar_seleccion(lista: String, id: String) -> void:
	var par := {"lista": lista, "id": id}
	if seleccion.is_empty() or not lista in Operaciones.LISTAS or not seleccion["lista"] in Operaciones.LISTAS:
		seleccionar(lista, id)
		return
	if par == seleccion:
		if seleccion_extra.is_empty():
			seleccionar("", "")
			return
		seleccion = seleccion_extra.pop_back()
	elif seleccion_extra.has(par):
		seleccion_extra.erase(par)
	else:
		if _elemento(lista, id).is_empty():
			return
		seleccion_extra.append(seleccion)
		seleccion = par
	seleccion_cambiada.emit()
	_actualizar_resaltado()


## Selecciona varios de una vez (la Jerarquía). `principal`: el que se muestra en el Inspector.
func seleccionar_varios(pares: Array, principal: Dictionary = {}) -> void:
	var validos := pares.filter(func(p: Dictionary) -> bool: return not _elemento(p["lista"], p["id"]).is_empty())
	if validos.size() > 1:
		validos = validos.filter(func(p: Dictionary) -> bool: return p["lista"] in Operaciones.LISTAS)
	if validos.is_empty():
		seleccionar("", "")
		return
	if not validos.has(principal):
		principal = validos[-1]
	validos.erase(principal)
	seleccion = principal
	seleccion_extra = validos
	seleccion_cambiada.emit()
	_actualizar_resaltado()


## Copia del elemento seleccionado (sin "_id"), o {} si no hay selección.
func elemento_seleccionado() -> Dictionary:
	if seleccion.is_empty():
		return {}
	return _elemento(seleccion["lista"], seleccion["id"])


func _elemento(lista_nombre: String, id: String) -> Dictionary:
	match lista_nombre:
		"aparicion":
			return datos.get("aparicion", {"centro": [0, 1, 0], "radio": 3}).duplicate(true)
		"npcs":
			var i := _indice_npc(id)
			return datos["npcs"][i].duplicate(true) if i >= 0 else {}
		_:
			var lista: Array = datos.get(lista_nombre, [])
			var i := Operaciones.buscar(lista, id)
			if i < 0:
				return {}
			var copia: Dictionary = lista[i].duplicate(true)
			copia.erase("_id")
			return copia
	return {}


## Cambia campos del elemento seleccionado (por ejemplo {"pos": [1, 0, 2], "color": "#ff0000"}).
func cambiar_seleccion(campos: Dictionary) -> bool:
	var e := elemento_seleccionado()
	if e.is_empty():
		return false
	for clave in campos:
		if campos[clave] == null:
			e.erase(clave)
		else:
			e[clave] = campos[clave]
	ultimo_error = ""
	match seleccion["lista"]:
		"aparicion":
			return _enviar({"op": "aparicion", "centro": e.get("centro", [0, 1, 0])})
		"npcs":
			var npcs: Array = datos["npcs"].duplicate(true)
			npcs[_indice_npc(seleccion["id"])] = e
			var ok := poner_seccion("npcs", npcs)
			if ok and str(e.get("id", "")) != seleccion["id"]:
				seleccion["id"] = str(e["id"])
			return ok
	return _enviar({"op": "cambiar", "lista": seleccion["lista"], "id": seleccion["id"], "elemento": e})


## Mueve lo seleccionado (en una rejilla de 0,25).
func mover_seleccion(desplazamiento: Vector3) -> bool:
	if varios_seleccionados():
		var ops := []
		for par in seleccionados():
			var otro := _elemento(par["lista"], par["id"])
			otro["pos"] = _a_lista((Mundo.vector(otro["pos"]) + desplazamiento).snapped(Vector3.ONE * 0.01))
			ops.append({"op": "cambiar", "lista": par["lista"], "id": par["id"], "elemento": otro})
		ultimo_error = ""
		return _enviar({"op": "lote", "ops": ops})
	var e := elemento_seleccionado()
	if e.is_empty():
		return false
	var clave := "centro" if seleccion["lista"] == "aparicion" else "pos"
	var nueva := (Mundo.vector(e.get(clave, [0, 0, 0])) + desplazamiento).snapped(Vector3.ONE * 0.01)
	return cambiar_seleccion({clave: _a_lista(nueva)})


## Pone lo seleccionado en una posición (para arrastrarlo con el ratón).
func poner_posicion_seleccion(posicion: Vector3) -> bool:
	var e := elemento_seleccionado()
	if e.is_empty():
		return false
	var clave := "centro" if seleccion["lista"] == "aparicion" else "pos"
	if _a_lista(posicion) == e.get(clave):
		return true
	if varios_seleccionados():
		return mover_seleccion(posicion - Mundo.vector(e[clave]))
	return cambiar_seleccion({clave: _a_lista(posicion)})


## Copia lo seleccionado al lado (y selecciona la copia).
func duplicar_seleccion() -> bool:
	if varios_seleccionados():
		var copia := _copia_de_seleccion()
		var caja := _caja_de(copia["elementos"])
		return _pegar(copia, Vector3(maxf(2.0, caja.size.x + 1.0), 0.0, 0.0))
	var e := elemento_seleccionado()
	if e.is_empty() or seleccion["lista"] == "aparicion":
		return false
	var ancho := float(e.get("tam", [2, 1, 2])[0]) if seleccion["lista"] == "bloques" else 2.0
	e["pos"] = _a_lista(Mundo.vector(e["pos"]) + Vector3(ancho, 0.0, 0.0))
	if seleccion["lista"] == "npcs":
		var npcs: Array = datos["npcs"].duplicate(true)
		var n := 2
		while _indice_npc("%s_%d" % [seleccion["id"], n]) >= 0:
			n += 1
		e["id"] = "%s_%d" % [seleccion["id"], n]
		npcs.append(e)
		return poner_seccion("npcs", npcs) and seleccionar("npcs", e["id"])
	var lista_nombre: String = seleccion["lista"]
	if e.has("id") and lista_nombre in ["bloques", "entidades"]:
		e.erase("id")  # el nombre de un bloque o una entidad (para eventos) es único
	if not _enviar({"op": "agregar", "lista": lista_nombre, "elemento": e}):
		return false
	var lista: Array = datos[lista_nombre]
	return seleccionar(lista_nombre, str(lista[-1].get("_id", ""))) if not colab.activa else true


func borrar_seleccion() -> bool:
	if seleccion.is_empty() or seleccion["lista"] == "aparicion":
		return false
	if varios_seleccionados():
		var ops := seleccionados().map(func(p: Dictionary) -> Dictionary: return {"op": "borrar", "lista": p["lista"], "id": p["id"]})
		if not _enviar({"op": "lote", "ops": ops}):
			return false
		seleccionar("", "")
		return true
	var ok := _borrar(seleccion)
	if ok:
		seleccionar("", "")
	return ok


# --- Copiar y pegar -----------------------------------------------------------

## Lo seleccionado como texto para el portapapeles (solo bloques, enemigos, portales y modelos).
func _copia_de_seleccion() -> Dictionary:
	var elementos := []
	for par in seleccionados():
		if par["lista"] in Operaciones.LISTAS:
			var e := _elemento(par["lista"], par["id"])
			e.erase("id")  # el nombre de un bloque (para eventos) es único
			elementos.append({"lista": par["lista"], "elemento": e})
	return {MARCA_PORTAPAPELES: 1, "elementos": elementos}


## Caja que envuelve las posiciones de unos elementos copiados.
static func _caja_de(elementos: Array) -> AABB:
	var caja := AABB()
	for i in elementos.size():
		var e: Dictionary = elementos[i]["elemento"]
		var tam := Mundo.vector(e.get("tam", [1, 1, 1])) if elementos[i]["lista"] == "bloques" else Vector3.ONE
		var propia := AABB(Mundo.vector(e["pos"]) - tam / 2.0, tam)
		caja = propia if i == 0 else caja.merge(propia)
	return caja


## Ctrl+C. Devuelve cuántos objetos se copiaron.
func copiar() -> int:
	var copia := _copia_de_seleccion()
	if copia["elementos"].is_empty():
		poner_estado("Selecciona bloques, enemigos, portales o modelos para copiarlos.")
		return 0
	_portapapeles = copia
	if DisplayServer.get_name() != "headless":
		DisplayServer.clipboard_set(JSON.stringify(copia))
	poner_estado("Copiado: %d. Ctrl+V lo pega donde está el ratón." % copia["elementos"].size())
	return copia["elementos"].size()


## Ctrl+X: copiar y borrar.
func cortar() -> bool:
	return copiar() > 0 and borrar_seleccion()


## Ctrl+V: pega lo copiado (aquí o en otro mundo) centrado donde está el ratón.
func pegar() -> bool:
	var copia := _portapapeles
	if DisplayServer.get_name() != "headless":
		var del_sistema: Variant = JSON.parse_string(DisplayServer.clipboard_get())
		if del_sistema is Dictionary and del_sistema.has(MARCA_PORTAPAPELES) and del_sistema.get("elementos") is Array:
			copia = del_sistema
	if copia.is_empty() or copia["elementos"].is_empty():
		poner_estado("No hay nada copiado.")
		return false
	var centro := _caja_de(copia["elementos"]).get_center()
	var destino := centro + Vector3(2.0, 0.0, 2.0)
	if _cursor_valido:
		destino = Vector3(_cursor_pos.x, centro.y, _cursor_pos.z)
	var desplazamiento := (destino - centro).snapped(Vector3(PASO_REJILLA, 0.0, PASO_REJILLA))
	return _pegar(copia, desplazamiento)


func _pegar(copia: Dictionary, desplazamiento: Vector3) -> bool:
	var ops := []
	var omitidos := 0
	var recursos: Dictionary = datos.get("recursos", {}) if datos.get("recursos") is Dictionary else {}
	var cuantos := {}
	for item in copia["elementos"]:
		var lista: String = str(item.get("lista", ""))
		var e: Variant = item.get("elemento")
		if not lista in Operaciones.LISTAS or not e is Dictionary or not e.get("pos") is Array:
			continue
		if lista == "modelos" and not recursos.has(str(e.get("recurso", ""))):
			omitidos += 1  # un modelo de otro mundo cuyo archivo este no tiene
			continue
		if lista == "entidades" and not datos.get("tipos_entidad", {}).has(str(e.get("tipo", ""))):
			omitidos += 1  # una entidad de un tipo que este mundo no tiene
			continue
		var nuevo: Dictionary = e.duplicate(true)
		if lista == "entidades" and nuevo.has("id"):
			nuevo.erase("id")  # su nombre es único: la copia va sin nombre
		nuevo["pos"] = _a_lista(Mundo.vector(nuevo["pos"]) + desplazamiento)
		ops.append({"op": "agregar", "lista": lista, "elemento": nuevo})
		cuantos[lista] = int(cuantos.get(lista, 0)) + 1
	if ops.is_empty():
		poner_estado("Nada que pegar aquí%s." % (" (los modelos o tipos de entidad copiados no están en este mundo)" if omitidos > 0 else ""))
		return false
	if not _enviar({"op": "lote", "ops": ops}):
		return false
	if not colab.activa:
		# Selecciona lo pegado: lo último de cada lista.
		var pares := []
		for lista in cuantos:
			var arr: Array = datos[lista]
			for i in range(arr.size() - int(cuantos[lista]), arr.size()):
				pares.append({"lista": lista, "id": str(arr[i]["_id"])})
		seleccionar_varios(pares, pares[0])
	poner_estado("Pegado: %d%s." % [ops.size(), " (%d modelos o entidades de otro mundo no se pegaron)" % omitidos if omitidos > 0 else ""])
	return true


# --- Modelos 3D (Biblioteca y modelos propios) ---------------------------------

## Carpeta donde se guardan los archivos de este mundo (junto a su .seed).
func carpeta_recursos() -> String:
	var en_proyecto := _check_proyecto != null and _check_proyecto.button_pressed
	return "%s/%s" % [Mundo.CARPETA_PROYECTO if en_proyecto else Mundo.CARPETA_USUARIO, id_mundo]


## Los modelos necesitan su archivo en esta PC: en una sesión solo los pone el anfitrión.
func _puede_agregar_archivos() -> bool:
	if colab.activa and not colab.es_anfitrion:
		poner_estado("En una sesión de edición, los modelos nuevos los agrega el anfitrión (los archivos quedan en su PC).")
		return false
	if _regex_id.search(id_mundo) == null:
		poner_estado("Ponle al mundo un nombre de archivo válido (minúsculas, sin espacios) antes de agregar modelos.")
		return false
	return true


## Declara un recurso (archivo ya escrito en la carpeta del mundo). Devuelve su nombre o "".
func _declarar_recurso(nombre: String, archivo: String) -> String:
	var recursos: Dictionary = datos.get("recursos", {}).duplicate(true) if datos.get("recursos") is Dictionary else {}
	recursos[nombre] = {"tipo": "modelo", "archivo": archivo}
	return nombre if poner_seccion("recursos", recursos) else ""


# --- Piezas compartidas (S25, especificacion/piezas.md) ----------------------------

## Guarda tipos de entidad del mundo (con todo lo que usan) como una pieza de la biblioteca. Devuelve la ruta
## del archivo .pieza (para compartirlo), o "".
func guardar_pieza(tipos: Array, meta := {}) -> String:
	ultimo_error = ""
	var r := Piezas.exportar(datos, tipos, meta, func(nombre: String) -> PackedByteArray:
		var ruta := _recursos_editor.ruta_de(nombre)
		return FileAccess.get_file_as_bytes(ruta) if ruta != "" else PackedByteArray())
	if not r["ok"]:
		ultimo_error = r["motivo"]
		poner_estado("No se pudo guardar la pieza: %s." % r["motivo"])
		return ""
	var ruta := Piezas.guardar(r["pieza"], str(meta.get("nombre", tipos[0] if not tipos.is_empty() else "pieza")), carpeta_piezas)
	if ruta == "":
		ultimo_error = "no se pudo escribir el archivo"
		poner_estado("No se pudo escribir la pieza en %s." % ProjectSettings.globalize_path(carpeta_piezas))
		return ""
	poner_estado("Pieza «%s» guardada en la Biblioteca (Mis piezas). Para compartirla, pasa el archivo %s" % [
		r["pieza"]["nombre"], ProjectSettings.globalize_path(ruta)])
	if _biblioteca:
		_biblioteca.refrescar()
	return ruta


## Mete una pieza (.pieza) en el mundo: sus tipos, objetos, variables, eventos y archivos (lo que ya está igual
## se comparte; lo distinto entra con otro nombre). Todo en un paso (Ctrl+Z lo quita). Elige la herramienta
## Entidad con su primer tipo. Devuelve los tipos de entidad que trajo, o [] si no se pudo.
func importar_pieza(ruta: String) -> Array:
	ultimo_error = ""
	var leida := Piezas.leer(ruta)
	if not leida["ok"]:
		ultimo_error = leida["motivo"]
		poner_estado("Esa pieza no se puede usar: %s." % leida["motivo"])
		return []
	var pieza: Dictionary = leida["pieza"]
	if not pieza.get("recursos", {}).is_empty() and not _puede_agregar_archivos():
		ultimo_error = "no se pueden agregar archivos ahora"
		return []
	var r := Piezas.importar(datos, pieza, func(archivo: String) -> PackedByteArray:
		for carpeta in _recursos_editor.carpetas():
			var p := "%s/%s" % [carpeta, archivo]
			if FileAccess.file_exists(p):
				return FileAccess.get_file_as_bytes(p)
		return PackedByteArray())
	if not r["ok"]:
		ultimo_error = r["motivo"]
		poner_estado("No se pudo agregar la pieza: %s." % r["motivo"])
		return []
	for archivo in r["archivos"]:
		if not _escribir("%s/%s" % [carpeta_recursos(), archivo], r["archivos"][archivo]):
			return []
	var ops := []
	for clave in ["recursos", "objetos", "variables", "eventos", "tipos_entidad"]:
		if r["datos"].get(clave) != datos.get(clave):
			ops.append({"op": "seccion", "clave": clave, "valor": r["datos"][clave]})
	if not ops.is_empty() and not _enviar({"op": "lote", "ops": ops}):
		return []
	var tipos: Array = r["tipos"]
	if not tipos.is_empty():
		tipo_entidad = str(tipos[0])
		for i in _selector_entidad.item_count:
			if str(_selector_entidad.get_item_metadata(i)) == tipo_entidad:
				_selector_entidad.select(i)
		_elegir_herramienta(Herramienta.ENTIDAD)
	var cambios: Array[String] = []
	for clave in r["renombrados"]:
		cambios.append("%s → %s" % [str(clave).get_slice(":", 1), r["renombrados"][clave]])
	poner_estado("Pieza «%s» agregada%s.%s" % [pieza["nombre"],
		" (con otro nombre, porque ya había uno distinto: " + ", ".join(cambios) + ")" if not cambios.is_empty() else "",
		" Haz clic en el mundo para poner un «%s»." % tipo_entidad if not tipos.is_empty() else ""])
	return tipos


## Un nombre de recurso libre a partir de un texto («Mi Casa.glb» -> «mi_casa»).
func _nombre_libre(base: String) -> String:
	var limpio := Kit.id_desde_nombre(base).left(24)
	if limpio == "" or not (limpio[0] >= "a" and limpio[0] <= "z"):
		limpio = "modelo_" + limpio
	var recursos: Dictionary = datos.get("recursos", {}) if datos.get("recursos") is Dictionary else {}
	var nombre := limpio
	var n := 2
	while recursos.has(nombre) or FileAccess.file_exists("%s/%s.glb" % [carpeta_recursos(), nombre]):
		nombre = "%s_%d" % [limpio, n]
		n += 1
	return nombre


func _escribir(ruta: String, bytes: PackedByteArray) -> bool:
	DirAccess.make_dir_recursive_absolute(ruta.get_base_dir())
	var f := FileAccess.open(ruta, FileAccess.WRITE)
	if f == null:
		poner_estado("No se pudo escribir %s." % ProjectSettings.globalize_path(ruta))
		return false
	f.store_buffer(bytes)
	f.close()
	return true


## Un modelo de la Biblioteca como recurso del mundo (crea su .glb si hace falta).
## Devuelve el nombre del recurso, o "".
func recurso_de_biblioteca(id: String) -> String:
	if not ModelosBiblioteca.CATALOGO.has(id) or not _puede_agregar_archivos():
		return ""
	var recursos: Dictionary = datos.get("recursos", {}) if datos.get("recursos") is Dictionary else {}
	var r: Variant = recursos.get(id)
	if r is Dictionary and r.get("tipo") == "modelo" and _recursos_editor.ruta_de(id) != "":
		return id
	var nombre := id if not recursos.has(id) else _nombre_libre(id)
	var bytes := ModelosBiblioteca.a_glb(id)
	if bytes.is_empty() or not _escribir("%s/%s.glb" % [carpeta_recursos(), nombre], bytes):
		return ""
	return _declarar_recurso(nombre, nombre + ".glb")


## Importa un modelo .glb propio (se revisa como lo haría el servidor). Devuelve su nombre o "".
func importar_modelo(ruta: String) -> String:
	if not _puede_agregar_archivos():
		return ""
	var bytes := FileAccess.get_file_as_bytes(ruta)
	var revision := Recursos.validar("modelo", ruta.get_extension().to_lower(), bytes)
	if not revision["ok"]:
		poner_estado("Ese modelo no se puede usar: %s" % revision["motivo"])
		return ""
	var nombre := _nombre_libre(ruta.get_file().get_basename())
	if not _escribir("%s/%s.glb" % [carpeta_recursos(), nombre], bytes):
		return ""
	var declarado := _declarar_recurso(nombre, nombre + ".glb")
	if declarado != "":
		poner_estado("Modelo «%s» importado. Haz clic en el mundo para ponerlo." % nombre)
	return declarado


## Pone un modelo (recurso del mundo, o «biblioteca:id») en una posición.
func colocar_modelo(modelo: String, posicion: Vector3) -> bool:
	var recurso := modelo
	if modelo.begins_with("biblioteca:"):
		recurso = recurso_de_biblioteca(modelo.trim_prefix("biblioteca:"))
		if recurso == "":
			return false
	var elemento := {"recurso": recurso, "pos": _a_lista(posicion)}
	if giro != 0.0:
		elemento["giro"] = giro
	if escala_modelo != 1.0:
		elemento["escala"] = escala_modelo
	if solido_modelo:
		elemento["solido"] = true
	return _enviar({"op": "agregar", "lista": "modelos", "elemento": elemento})


## Los recursos de tipo modelo del mundo: [nombre, ...]
func modelos_del_mundo() -> Array:
	var recursos: Dictionary = datos.get("recursos", {}) if datos.get("recursos") is Dictionary else {}
	return recursos.keys().filter(func(n: String) -> bool: return str(recursos[n].get("tipo", "")) == "modelo")


## Copia a `carpeta` los archivos del mundo que todavía no estén ahí (al guardar en otro lugar).
func _copiar_recursos_a(carpeta: String) -> String:
	var recursos: Dictionary = datos.get("recursos", {}) if datos.get("recursos") is Dictionary else {}
	for nombre in recursos:
		var destino := "%s/%s" % [carpeta, recursos[nombre].get("archivo", "")]
		if FileAccess.file_exists(destino):
			continue
		var origen := _recursos_editor.ruta_de(nombre)
		if origen == "":
			return "falta el archivo del recurso '%s' (%s)" % [nombre, recursos[nombre].get("archivo", "")]
		DirAccess.make_dir_recursive_absolute(carpeta)
		if DirAccess.copy_absolute(origen, destino) != OK:
			return "no se pudo copiar %s" % destino
	return ""


# --- Terreno ---------------------------------------------------------------------

## Crea un terreno plano (celdas por lado y metros por celda), centrado en el mundo.
func crear_terreno(celdas: int, paso: float) -> bool:
	ultimo_error = ""
	return poner_seccion("terreno", {"celdas": celdas, "paso": paso, "centro": [0, 0, 0]})


func quitar_terreno() -> bool:
	return poner_seccion("terreno", null)


## Empieza un trazo del pincel (se aplica con pintar() y se manda con terminar_trazo()).
func empezar_trazo() -> void:
	var t: Dictionary = datos["terreno"]
	var n := Terreno.puntos_por_lado(t)
	if not t.get("alturas") is Array or t["alturas"].size() != n * n:
		var plano := []
		plano.resize(n * n)
		plano.fill(0.0)
		t["alturas"] = plano
	var objetivo := Terreno.altura_en(t, Terreno.alturas_de(t), _cursor_pos.x, _cursor_pos.z)
	_trazo = {"originales": {}, "objetivo": objetivo if not is_nan(objetivo) else 0.0}


## Un paso del pincel en `centro` durante `segundos` (cambia el terreno en la vista;
## el cambio de verdad se manda al soltar, en terminar_trazo()).
func pintar(centro: Vector3, segundos: float) -> void:
	var t: Dictionary = datos["terreno"]
	var n := Terreno.puntos_por_lado(t)
	var paso := Terreno.paso_de(t)
	var o := Terreno.origen(t)
	var alturas: Array = t["alturas"]
	var copia := alturas.duplicate()  # suavizar mira los vecinos de antes de este paso
	var radio_celdas := int(ceil(radio_pincel / paso))
	var ci := int(round((centro.x - o.x) / paso))
	var cj := int(round((centro.z - o.z) / paso))
	for j in range(maxi(0, cj - radio_celdas), mini(n, cj + radio_celdas + 1)):
		for i in range(maxi(0, ci - radio_celdas), mini(n, ci + radio_celdas + 1)):
			var d := Vector2(o.x + i * paso - centro.x, o.z + j * paso - centro.z).length()
			if d > radio_pincel:
				continue
			var peso := pow(1.0 - d / radio_pincel, 2.0)  # fuerte en el centro, suave en el borde
			var k := j * n + i
			var h := float(alturas[k])
			var nueva := h
			match pincel:
				"subir":
					nueva = h + fuerza_pincel * segundos * peso
				"bajar":
					nueva = h - fuerza_pincel * segundos * peso
				"aplanar":
					nueva = lerpf(h, float(_trazo["objetivo"]) - o.y, minf(1.0, fuerza_pincel * segundos * 2.0 * peso))
				"suavizar":
					var suma := 0.0
					var cuenta := 0
					for v in [[i - 1, j], [i + 1, j], [i, j - 1], [i, j + 1]]:
						if v[0] >= 0 and v[0] < n and v[1] >= 0 and v[1] < n:
							suma += float(copia[v[1] * n + v[0]])
							cuenta += 1
					nueva = lerpf(h, suma / maxi(1, cuenta), minf(1.0, fuerza_pincel * segundos * 3.0 * peso))
			nueva = clampf(nueva, Terreno.MIN_ALTURA, Terreno.MAX_ALTURA)
			if nueva != h:
				if not _trazo["originales"].has(k):
					_trazo["originales"][k] = h
				alturas[k] = nueva
	_mundo.reconstruir_terreno()


## Suelta el pincel: lo pintado se manda como un cambio (o varios, si fue muy grande).
func terminar_trazo() -> bool:
	if _trazo.is_empty():
		return false
	var originales: Dictionary = _trazo["originales"]
	_trazo = {}
	if originales.is_empty():
		return false
	var alturas: Array = datos["terreno"]["alturas"]
	var cambios := []
	for k in originales:
		cambios.append([k, snappedf(float(alturas[k]), 0.01)])
		alturas[k] = originales[k]  # se vuelve atrás: la operación lo aplica (y se puede deshacer)
	var ok := true
	for desde in range(0, cambios.size(), Operaciones.MAX_ALTURAS):
		ok = _enviar({"op": "alturas", "cambios": cambios.slice(desde, desde + Operaciones.MAX_ALTURAS)}) and ok
	if not ok:
		_mundo.reconstruir_terreno()
	return ok


## Un trazo completo de una vez (pruebas y bots): pinta en `centro` durante `segundos`.
func pintar_trazo(centro: Vector3, segundos: float) -> bool:
	if not datos.get("terreno") is Dictionary:
		return false
	_cursor_pos = centro
	empezar_trazo()
	_trazo["automatico"] = true
	var pasos := maxi(1, int(segundos * 30.0))
	for i in pasos:
		pintar(centro, segundos / pasos)
	return terminar_trazo()


## Deshace tu último cambio (en una sesión, solo los tuyos, no los de los demás).
func deshacer() -> bool:
	if colab.activa:
		return colab.deshacer()
	var resultado := motor.deshacer(AUTOR_LOCAL)
	if resultado.has("error"):
		return false
	al_aplicar_operacion(resultado["op"], AUTOR_LOCAL)
	return true


## Rehace lo último que deshiciste (Ctrl+Y o Ctrl+Shift+Z).
func rehacer() -> bool:
	if colab.activa:
		return colab.rehacer()
	var resultado := motor.rehacer(AUTOR_LOCAL)
	if resultado.has("error"):
		return false
	al_aplicar_operacion(resultado["op"], AUTOR_LOCAL)
	return true


## Manda una operación: a solas se aplica aquí; en una sesión la decide el anfitrión.
func _enviar(op: Dictionary) -> bool:
	if colab.activa:
		return colab.enviar(op)
	if colab.es_anfitrion or colab._conectando:
		poner_estado("Esperando a la sesión de edición...")
		return false
	var resultado := motor.procesar(op, AUTOR_LOCAL)
	if resultado.has("error"):
		al_rechazar(resultado["error"])
		return false
	al_aplicar_operacion(resultado["op"], AUTOR_LOCAL)
	return true


## Guarda el mundo. Devuelve "" si salió bien, o el motivo del error.
## en_proyecto: true → res://mundos (se sube a git); false → carpeta del usuario.
## En una sesión solo guarda el anfitrión (así hay un único archivo, el suyo).
func guardar(en_proyecto: bool) -> String:
	if colab.activa and not colab.es_anfitrion:
		return "En una sesión de edición solo guarda el anfitrión."
	if _regex_id.search(id_mundo) == null:
		return "El nombre de archivo debe tener de 2 a 32 letras minúsculas, números o _ (sin espacios)."
	var error := Mundo.validar(datos)
	if error != "":
		return "El mundo tiene un error: " + error
	var carpeta := Mundo.CARPETA_PROYECTO if en_proyecto else Mundo.CARPETA_USUARIO
	DirAccess.make_dir_recursive_absolute(carpeta)
	var error_recursos := _copiar_recursos_a("%s/%s" % [carpeta, id_mundo])
	if error_recursos != "":
		return "No se guardó: " + error_recursos
	var ruta := "%s/%s.seed" % [carpeta, id_mundo]
	var archivo := FileAccess.open(ruta, FileAccess.WRITE)
	if archivo == null:
		return "No se pudo escribir %s" % ruta
	var texto := Operaciones.texto_seed(datos)
	archivo.store_string(texto)
	archivo.close()
	# Una copia vieja en la carpeta del usuario taparía la versión del proyecto.
	var copia_usuario := "%s/%s.seed" % [Mundo.CARPETA_USUARIO, id_mundo]
	if en_proyecto and FileAccess.file_exists(copia_usuario):
		DirAccess.remove_absolute(copia_usuario)
	print("[Editor] Guardado %s (huella %s)" % [ProjectSettings.globalize_path(ruta), texto.md5_text()])
	cambios_sin_guardar = 0
	_borrar_autoguardado()
	colab.avisar_guardado(id_mundo, texto.md5_text())
	return ""


# --- Lo que avisa la sesión de edición ----------------------------------------

## Una operación ya aplicada a `datos` (por esta PC o por el anfitrión).
func al_aplicar_operacion(op: Dictionary, autor: int) -> void:
	cambios_sin_guardar += 1
	if autor == AUTOR_LOCAL and not colab.activa:
		_reconstruir()
	else:
		_reconstruir_pendiente = true  # varios cambios en un mismo cuadro: una sola reconstrucción
	var partes: Array = op["ops"] if op["op"] == "lote" else [op]
	if partes.any(func(p: Dictionary) -> bool: return p["op"] in ["cielo", "nombre", "seccion"] or p.has("definicion") or p.has("quitar_tipo")):
		_sincronizar_interfaz()
	if panel_juego and partes.any(func(p: Dictionary) -> bool: return p["op"] in ["seccion", "agregar", "borrar"]):
		panel_juego.refrescar()


func al_rechazar(motivo: String) -> void:
	ultimo_error = motivo
	poner_estado("Cambio rechazado: " + motivo)


## Invitado: llegó el mundo completo del anfitrión (con sus "_id").
func recibir_mundo(d: Dictionary, id: String) -> void:
	datos = d
	id_mundo = id
	motor.datos = datos
	_reconstruir()
	_sincronizar_interfaz()
	if panel_juego:
		panel_juego.refrescar()


## Se abrió, cerró o perdió una sesión de edición.
func al_cambiar_sesion() -> void:
	if not colab.activa and not colab.es_anfitrion and not colab._conectando:
		motor.reiniciar(datos)  # sin sesión, la copia local se vuelve editable y propia
	_actualizar_botones_sesion()


func al_cambiar_creadores() -> void:
	_actualizar_botones_sesion()


## Dónde está el cursor (para mostrarlo a los demás creadores), o null.
func posicion_cursor() -> Variant:
	return _cursor_pos if _cursor_valido else null


func _a_lista(v: Vector3) -> Array:
	return [snappedf(v.x, 0.01), snappedf(v.y, 0.01), snappedf(v.z, 0.01)]


## Vuelve a construir el mundo y los marcadores a partir de `datos`.
func _reconstruir() -> void:
	var antes_extra := seleccion_extra.size()
	seleccion_extra = seleccion_extra.filter(func(p: Dictionary) -> bool: return not _elemento(p["lista"], p["id"]).is_empty())
	if not seleccion.is_empty() and elemento_seleccionado().is_empty():
		seleccion = {}  # lo borró otro creador, o se deshizo
		if not seleccion_extra.is_empty():
			seleccion = seleccion_extra.pop_back()
		seleccion_cambiada.emit()
	elif seleccion_extra.size() != antes_extra:
		seleccion_cambiada.emit()
	_mundo.construir(datos, false)
	_mundo.aplicar_recursos(_recursos_editor)
	for hijo in _marcadores.get_children():
		hijo.queue_free()
	for e in datos["enemigos"]:
		var tipo: Dictionary = datos["tipos_enemigo"].get(str(e["tipo"]), {})
		var tamano := float(tipo.get("tamano", 1.0))
		var color := Color.from_string(str(tipo.get("color", "")), Color(0.8, 0.3, 0.3))
		var esfera := SphereMesh.new()
		esfera.radius = tamano * 0.5
		esfera.height = tamano * 0.7
		_crear_marcador(Mundo.vector(e["pos"]), esfera, color, str(tipo.get("nombre", e["tipo"])), tamano * 0.35)
	for e in datos.get("entidades", []):
		if e is Dictionary:
			_crear_entidad_vista(e)
	var aparicion: Dictionary = datos.get("aparicion", {})
	var disco := CylinderMesh.new()
	disco.top_radius = maxf(float(aparicion.get("radio", 3.0)), 0.5)
	disco.bottom_radius = disco.top_radius
	disco.height = 0.08
	var centro := Mundo.vector(aparicion.get("centro", [0, 1, 0])) - Vector3(0.0, 1.0, 0.0)
	_crear_marcador(centro, disco, Color(0.3, 1.0, 0.4, 0.35), "Aparición", 0.05)
	_actualizar_titulo()
	_actualizar_resaltado()
	if _jerarquia:
		_jerarquia.refrescar()
	if not seleccion.is_empty():
		seleccion_cambiada.emit()  # el Inspector muestra los valores nuevos


## Una entidad tal como se verá en el juego (core/entidad.gd), con su nombre encima si no tiene letrero.
func _crear_entidad_vista(e: Dictionary) -> void:
	var tipos: Dictionary = datos.get("tipos_entidad", {})
	var tipo := str(e.get("tipo", ""))
	var comps := componentes_de_entidad(e)
	var nodo := Entidad.new()
	nodo.configurar({"tipo": tipo, "comps": comps, "nombre": str(tipos.get(tipo, {}).get("nombre", tipo)),
		"pos": Mundo.vector(e.get("pos")), "giro": float(e.get("giro", 0.0)), "reglas": {}})
	nodo.set_meta("id_entidad", str(e.get("_id", "")))
	_marcadores.add_child(nodo)
	if not comps.has("modelo"):
		# Sin modelo no se vería: un rombo pequeño para poder elegirla.
		var marca := MeshInstance3D.new()
		var esfera := SphereMesh.new()
		esfera.radius = 0.25
		esfera.height = 0.5
		marca.mesh = esfera
		marca.position.y = 0.25
		var material := StandardMaterial3D.new()
		material.albedo_color = Color(0.7, 0.5, 1.0, 0.7)
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		marca.material_override = material
		nodo.add_child(marca)
	if not comps.has("etiqueta"):
		var l := Label3D.new()
		l.text = nodo.nombre_visible + (" (%s)" % e["id"] if e.has("id") else "")
		l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		l.position.y = Entidades.tamano(comps).y + 0.5 if comps.has("modelo") else 0.9
		l.modulate = Color(0.8, 0.7, 1.0)
		l.font_size = 48
		l.pixel_size = 0.008
		l.outline_size = 10
		nodo.add_child(l)


func _crear_marcador(posicion: Vector3, malla: Mesh, color: Color, texto: String, altura: float) -> void:
	var nodo := Node3D.new()
	nodo.position = posicion
	var instancia := MeshInstance3D.new()
	instancia.mesh = malla
	instancia.position.y = altura
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	if color.a < 1.0:
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	instancia.material_override = material
	nodo.add_child(instancia)
	var etiqueta := Label3D.new()
	etiqueta.text = texto
	etiqueta.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	etiqueta.position.y = altura * 2.0 + 0.9
	etiqueta.font_size = 64
	etiqueta.pixel_size = 0.012
	etiqueta.outline_size = 12
	etiqueta.no_depth_test = true
	nodo.add_child(etiqueta)
	_marcadores.add_child(nodo)


# =============================================================================
# 2. INTERACCIÓN
# =============================================================================

func _physics_process(_delta: float) -> void:
	_actualizar_cursor()


func _process(delta: float) -> void:
	_desde_autoguardado += delta
	if _desde_autoguardado >= AUTOGUARDADO_S:
		_desde_autoguardado = 0.0
		autoguardar()
	if _reconstruir_pendiente:
		_reconstruir_pendiente = false
		_reconstruir()
	_mover_camara(delta)
	_actualizar_fantasma()
	_actualizar_gizmo()
	if not _trazo.is_empty():
		if Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) or _trazo.get("automatico", false):
			if _cursor_valido and not _trazo.get("automatico", false):
				pintar(_cursor_pos, delta)
		else:
			terminar_trazo()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and not event.pressed and event.button_index == MOUSE_BUTTON_LEFT and _gizmo.arrastrando():
		_soltar_gizmo()
		return
	if event is InputEventMouseMotion and _gizmo.arrastrando():
		_vista_gizmo = _gizmo.mover(_camara.project_ray_origin(event.position), _camara.project_ray_normal(event.position), event.shift_pressed)
		_actualizar_resaltado()
		return
	if event is InputEventMouseMotion and _gizmo.visible and _arrastre.is_empty():
		_gizmo.asa_bajo(_camara.project_ray_origin(event.position), _camara.project_ray_normal(event.position))
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT and _gizmo.visible:
		var asa := _gizmo.asa_bajo(_camara.project_ray_origin(event.position), _camara.project_ray_normal(event.position))
		if asa != "":
			_gizmo.empezar(asa, _valores_gizmo(), _camara.project_ray_origin(event.position), _camara.project_ray_normal(event.position))
			_vista_gizmo = {}
			return
	if event is InputEventMouseButton and not event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_soltar_arrastre()
	elif event is InputEventMouseMotion and not _arrastre.is_empty():
		_mover_arrastre(event.position)
	elif event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_MIDDLE:
		# Botón del medio: desplazar la vista.
		var paso := _distancia * 0.0025
		_pivote.position += Basis(Vector3.UP, deg_to_rad(_yaw)) * Vector3(-event.relative.x, 0.0, -event.relative.y) * paso
	if event is InputEventMouseButton and event.pressed:
		match event.button_index:
			MOUSE_BUTTON_LEFT:
				if herramienta == Herramienta.SELECCIONAR:
					_clic_seleccionar(event.position)
				else:
					_aplicar_herramienta()
			MOUSE_BUTTON_WHEEL_UP:
				_distancia = clampf(_distancia * 0.9, 4.0, 90.0)
			MOUSE_BUTTON_WHEEL_DOWN:
				_distancia = clampf(_distancia * 1.1, 4.0, 90.0)
	elif event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_RIGHT:
		_yaw -= event.relative.x * 0.3
		_pitch = clampf(_pitch + event.relative.y * 0.3, 10.0, 89.0)
	elif event is InputEventKey and event.pressed and not event.echo:
		if event.ctrl_pressed and (event.physical_keycode == KEY_Y or (event.physical_keycode == KEY_Z and event.shift_pressed)):
			poner_estado("Rehecho." if rehacer() else "No hay nada que rehacer.")
		elif event.ctrl_pressed and event.physical_keycode == KEY_Z:
			poner_estado("Deshecho." if deshacer() else "No hay nada que deshacer.")
		elif event.ctrl_pressed and event.physical_keycode == KEY_S:
			_on_guardar()
		elif event.ctrl_pressed and event.physical_keycode == KEY_C:
			copiar()
		elif event.ctrl_pressed and event.physical_keycode == KEY_X:
			cortar()
		elif event.ctrl_pressed and event.physical_keycode == KEY_V:
			pegar()
		elif event.ctrl_pressed and event.physical_keycode == KEY_D:
			if not duplicar_seleccion():
				poner_estado("Selecciona algo para duplicarlo.")
		elif event.physical_keycode in [KEY_DELETE, KEY_BACKSPACE] and not seleccion.is_empty():
			if borrar_seleccion():
				poner_estado("Borrado.")
		elif event.physical_keycode == KEY_F:
			enfocar_seleccion()
		elif event.physical_keycode in [KEY_M, KEY_G, KEY_T] and not event.ctrl_pressed:
			poner_modo_gizmo({KEY_M: "mover", KEY_G: "girar", KEY_T: "escalar"}[event.physical_keycode])
		elif event.physical_keycode == KEY_ESCAPE:
			seleccionar("", "")
			_elegir_herramienta(Herramienta.SELECCIONAR)
		elif not seleccion.is_empty() and event.physical_keycode in [KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN, KEY_PAGEUP, KEY_PAGEDOWN]:
			var paso := 1.0 if event.shift_pressed else PASO_REJILLA
			var direccion: Vector3 = {KEY_LEFT: Vector3.LEFT, KEY_RIGHT: Vector3.RIGHT, KEY_UP: Vector3.FORWARD,
				KEY_DOWN: Vector3.BACK, KEY_PAGEUP: Vector3.UP, KEY_PAGEDOWN: Vector3.DOWN}[event.physical_keycode]
			# Las flechas siguen la vista: «arriba» es hacia donde mira la cámara.
			if direccion.y == 0.0:
				direccion = (Basis(Vector3.UP, deg_to_rad(snappedf(_yaw, 90.0))) * direccion).round()
			mover_seleccion(direccion * paso)
		elif event.physical_keycode >= KEY_1 and event.physical_keycode <= KEY_9:
			_elegir_herramienta(event.physical_keycode - KEY_1)
		elif event.physical_keycode == KEY_0:
			_elegir_herramienta(Herramienta.ENTIDAD)
		elif event.physical_keycode == KEY_R:
			giro = fmod(giro + 15.0, 360.0)
			_actualizar_etiqueta_giro()


# --- Flechas 3D (gizmo) ---------------------------------------------------------

## Modo de las flechas: "mover" (M), "girar" (G) o "escalar" (T).
func poner_modo_gizmo(modo: String) -> void:
	_gizmo.poner_modo(modo)
	if _botones_gizmo.has(modo):
		_botones_gizmo[modo].button_pressed = true
	poner_estado({"mover": "Mover: arrastra una flecha (Shift: pasos finos).",
		"girar": "Girar: arrastra el anillo amarillo (de 15° en 15°; Shift: de 1° en 1°).",
		"escalar": "Tamaño: arrastra un cubo de un eje, o el cubo blanco del centro para todo parejo (Shift: pasos finos)."}[modo])


## Lo seleccionado, como lo entiende el gizmo: {pos, giro, tam, escala}.
func _valores_gizmo(e: Dictionary = {}) -> Dictionary:
	if e.is_empty():
		e = elemento_seleccionado()
	var lista: String = seleccion.get("lista", "")
	var valores := {"pos": Mundo.vector(e.get("centro" if lista == "aparicion" else "pos", [0, 0, 0])),
		"giro": float(e.get("giro", 0.0))}
	if lista == "bloques":
		valores["tam"] = Mundo.vector(e.get("tam", [1, 1, 1]))
	var escala: Variant = e.get("escala", 1.0)
	valores["escala"] = float(escala) if escala is float or escala is int else 1.0
	return valores


func _actualizar_gizmo() -> void:
	var lista: String = seleccion.get("lista", "")
	var se_ve := herramienta == Herramienta.SELECCIONAR and lista != "" and _arrastre.is_empty()
	if not se_ve and not _gizmo.arrastrando():
		_gizmo.visible = false
		return
	_gizmo.visible = true
	if varios_seleccionados() and _gizmo.modo != "mover":
		poner_modo_gizmo("mover")  # con varios, las flechas mueven a todos juntos
	_gizmo.puede_girar = lista in ["bloques", "modelos", "npcs", "entidades"]
	_gizmo.puede_escalar = lista in ["bloques", "modelos", "npcs"]
	_gizmo.escala_por_eje = lista == "bloques"
	var valores := _valores_gizmo()
	for clave in _vista_gizmo:
		valores[clave] = _vista_gizmo[clave]
	_gizmo.colocar(valores["pos"], valores["giro"], _camara)


## Al soltar el gizmo: un solo cambio con los valores nuevos.
func _soltar_gizmo() -> void:
	var vista := _vista_gizmo
	_gizmo.soltar()
	_vista_gizmo = {}
	if vista.is_empty():
		return
	if varios_seleccionados():
		if vista.has("pos") and not mover_seleccion(vista["pos"] - _valores_gizmo()["pos"]):
			poner_estado("No se pudo: " + ultimo_error)
		_actualizar_resaltado()
		return
	var campos := {}
	if vista.has("pos"):
		campos["centro" if seleccion.get("lista") == "aparicion" else "pos"] = _a_lista(vista["pos"])
	if vista.has("giro"):
		campos["giro"] = vista["giro"] if vista["giro"] != 0.0 else null
	if vista.has("tam"):
		campos["tam"] = _a_lista(vista["tam"])
	if vista.has("escala"):
		campos["escala"] = vista["escala"] if vista["escala"] != 1.0 else null
	if not cambiar_seleccion(campos):
		poner_estado("No se pudo: " + ultimo_error if ultimo_error != "" else "No se pudo hacer ese cambio.")
	_actualizar_resaltado()


## Herramienta Seleccionar: elige lo que hay bajo el ratón y prepara el arrastre.
func _clic_seleccionar(raton: Vector2) -> void:
	var cual := buscar_en(_cursor_pos, _cursor_objeto) if _cursor_valido else {}
	if Input.is_physical_key_pressed(KEY_SHIFT):
		if not cual.is_empty():
			alternar_seleccion(cual["lista"], cual["id"])
		return
	if cual.is_empty():
		seleccionar("", "")
		return
	# Clic sobre algo que ya está en una selección de varios: se arrastran todos.
	if not seleccionados().has(cual):
		seleccionar(cual["lista"], cual["id"])
	var e := elemento_seleccionado()
	var p := Mundo.vector(e.get("centro" if cual["lista"] == "aparicion" else "pos", [0, 0, 0]))
	var en_plano: Variant = _punto_en_plano(p.y, raton)
	if en_plano == null:
		return
	_arrastre = {"altura": p.y, "desfase": p - en_plano, "pos": p, "original": p,
		"inicio": raton, "base": _resaltado.position, "movido": false}


func _mover_arrastre(raton: Vector2) -> void:
	if not _arrastre["movido"] and raton.distance_to(_arrastre["inicio"]) < 6.0:
		return  # un clic con un temblor no mueve nada
	var en_plano: Variant = _punto_en_plano(_arrastre["altura"], raton)
	if en_plano == null:
		return
	_arrastre["movido"] = true
	var nueva: Vector3 = en_plano + _arrastre["desfase"]
	nueva = Vector3(snappedf(nueva.x, PASO_REJILLA), _arrastre["altura"], snappedf(nueva.z, PASO_REJILLA))
	_arrastre["pos"] = nueva
	_actualizar_resaltado()


func _soltar_arrastre() -> void:
	if _arrastre.is_empty():
		return
	var a := _arrastre
	_arrastre = {}
	if a["movido"] and a["pos"] != a["original"]:
		if poner_posicion_seleccion(a["pos"]):
			poner_estado("Movido.")
		else:
			_actualizar_resaltado()


## Dónde cruza el rayo del ratón el plano horizontal a esa altura (o null).
func _punto_en_plano(altura: float, raton: Vector2) -> Variant:
	return Plane(Vector3.UP, altura).intersects_ray(_camara.project_ray_origin(raton), _camara.project_ray_normal(raton))


## Dónde aparece el jugador con «Probar aquí»: sobre lo que hay bajo el centro de la cámara.
func punto_para_probar() -> Vector3:
	var arriba := _pivote.position + Vector3(0, 60, 0)
	var consulta := PhysicsRayQueryParameters3D.create(arriba, arriba + Vector3(0, -200, 0))
	var resultado := get_world_3d().direct_space_state.intersect_ray(consulta)
	if not resultado.is_empty():
		return resultado["position"] + Vector3(0, 1, 0)
	return Vector3(_pivote.position.x, maxf(_pivote.position.y, 0.0) + 1.0, _pivote.position.z)


func estado_camara() -> Dictionary:
	return {"mundo": id_mundo, "pos": _pivote.position, "yaw": _yaw, "pitch": _pitch, "distancia": _distancia}


## Deja la cámara como estaba (al volver de una prueba del mismo mundo).
func poner_camara(c: Dictionary) -> void:
	if c.get("mundo", "") != id_mundo or not c.get("pos") is Vector3:
		return
	_pivote.position = c["pos"]
	_yaw = float(c.get("yaw", _yaw))
	_pitch = float(c.get("pitch", _pitch))
	_distancia = float(c.get("distancia", _distancia))


## La cámara va hacia lo seleccionado (tecla F o doble clic en la Jerarquía).
func enfocar_seleccion() -> void:
	var e := elemento_seleccionado()
	if e.is_empty():
		return
	var es_aparicion: bool = seleccion["lista"] == "aparicion"
	_pivote.position = Mundo.vector(e.get("centro" if es_aparicion else "pos", [0, 0, 0]))
	var tam := Mundo.vector(e.get("tam", [2, 2, 2])) if seleccion["lista"] == "bloques" else Vector3(2, 2, 2)
	_distancia = clampf(maxf(tam.x, maxf(tam.y, tam.z)) * 2.2 + 6.0, 6.0, 90.0)


## Biblioteca: elige la herramienta de una pieza con sus medidas y color.
func usar_pieza(pieza: Dictionary) -> void:
	match str(pieza.get("herramienta", "")):
		"bloque":
			tamano_bloque = pieza["tam"]
			color_bloque = pieza["color"]
			mecanica_bloque = str(pieza.get("mecanica", ""))
			acabado_bloque = str(pieza.get("acabado", ""))
			for eje in 3:
				_spin_tamano[eje].set_value_no_signal(tamano_bloque[eje])
			_boton_color.color = color_bloque
			_elegir_herramienta(Herramienta.BLOQUE)
		"enemigo":
			tipo_enemigo = pieza["tipo"]
			for i in _selector_enemigo.item_count:
				if _selector_enemigo.get_item_text(i) == tipo_enemigo:
					_selector_enemigo.select(i)
			_elegir_herramienta(Herramienta.ENEMIGO)
		"portal":
			_elegir_herramienta(Herramienta.PORTAL)
		"npc":
			_elegir_herramienta(Herramienta.NPC)
		"aparicion":
			_elegir_herramienta(Herramienta.APARICION)
		"modelo":
			modelo_elegido = str(pieza["modelo"])
			var id := modelo_elegido.trim_prefix("biblioteca:")
			solido_modelo = bool(ModelosBiblioteca.CATALOGO[id][3]) if modelo_elegido.begins_with("biblioteca:") else true
			_check_solido.set_pressed_no_signal(solido_modelo)
			_etiqueta_modelo.text = ModelosBiblioteca.CATALOGO[id][0] if modelo_elegido.begins_with("biblioteca:") else modelo_elegido
			_elegir_herramienta(Herramienta.MODELO)


func _aplicar_herramienta() -> void:
	if not _cursor_valido:
		return
	var rejilla := Vector3.ONE * PASO_REJILLA
	match herramienta:
		Herramienta.BLOQUE:
			colocar_bloque(_posicion_bloque())
		Herramienta.ENEMIGO:
			if colocar_enemigo(tipo_enemigo, (_cursor_pos + Vector3(0.0, 0.5, 0.0)).snapped(rejilla)):
				poner_estado("Enemigo '%s' colocado." % tipo_enemigo)
		Herramienta.PORTAL:
			if colocar_portal(_cursor_pos.snapped(rejilla), destino_portal, nombre_portal):
				poner_estado("Portal hacia '%s' colocado." % destino_portal)
		Herramienta.APARICION:
			if poner_aparicion(_cursor_pos.snapped(rejilla)):
				poner_estado("Punto de aparición movido.")
		Herramienta.NPC:
			if colocar_npc(_cursor_pos.snapped(rejilla)):
				var npcs: Array = datos.get("npcs", [])
				if not npcs.is_empty():
					seleccionar("npcs", str(npcs[-1].get("id", "")))
				poner_estado("Personaje colocado: cambia su nombre y diálogo en el Inspector (misiones en «Juego del mundo»).")
		Herramienta.TERRENO:
			if not datos.get("terreno") is Dictionary:
				poner_estado("Este mundo no tiene terreno: créalo a la derecha («Crear terreno»).")
			else:
				empezar_trazo()
		Herramienta.ENTIDAD:
			if colocar_entidad(tipo_entidad, _cursor_pos.snapped(rejilla)):
				poner_estado("Entidad '%s' colocada." % tipo_entidad)
		Herramienta.MODELO:
			if modelo_elegido == "":
				poner_estado("Elige un modelo en la Biblioteca.")
			elif colocar_modelo(modelo_elegido, _cursor_pos.snapped(rejilla)):
				poner_estado("Modelo colocado.")
		Herramienta.BORRAR:
			var borrado := borrar_en(_cursor_pos, _cursor_objeto)
			poner_estado("Borrado: %s." % borrado if borrado != "" else "No hay nada que borrar ahí.")


## Centro del bloque para que quede apoyado sobre la cara señalada.
func _posicion_bloque() -> Vector3:
	var n := _cursor_normal.round()
	var mitad := absf(n.x) * tamano_bloque.x * 0.5 + absf(n.y) * tamano_bloque.y * 0.5 + absf(n.z) * tamano_bloque.z * 0.5
	return (_cursor_pos + n * mitad).snapped(Vector3.ONE * PASO_REJILLA)


func _actualizar_cursor() -> void:
	if _camara == null or not is_inside_tree():
		return
	if cursor_fijo is Vector3:
		_cursor_valido = true
		_cursor_pos = cursor_fijo
		_cursor_normal = Vector3.UP
		_cursor_objeto = null
		return
	var raton := get_viewport().get_mouse_position()
	if _arrastre.is_empty() and get_viewport().gui_get_hovered_control() != null:
		_cursor_valido = false  # el ratón está sobre un panel, no sobre el mundo
		return
	var origen := _camara.project_ray_origin(raton)
	var direccion := _camara.project_ray_normal(raton)
	var consulta := PhysicsRayQueryParameters3D.create(origen, origen + direccion * 500.0)
	var resultado := get_world_3d().direct_space_state.intersect_ray(consulta)
	if not resultado.is_empty():
		_cursor_valido = true
		_cursor_pos = resultado["position"]
		_cursor_normal = resultado["normal"]
		_cursor_objeto = resultado["collider"]
		return
	# Sin bloques debajo: usa el plano del suelo (y = 0).
	var en_plano: Variant = Plane(Vector3.UP, 0.0).intersects_ray(origen, direccion)
	_cursor_valido = en_plano != null
	if _cursor_valido:
		_cursor_pos = en_plano
		_cursor_normal = Vector3.UP
		_cursor_objeto = null


func _actualizar_fantasma() -> void:
	_actualizar_vista_modelo()
	_fantasma.visible = _cursor_valido and not herramienta in [Herramienta.SELECCIONAR, Herramienta.MODELO]
	if not _cursor_valido:
		return
	_fantasma.rotation_degrees = Vector3.ZERO
	_fantasma.scale = Vector3.ONE
	_material_fantasma.albedo_color = COLOR_FANTASMA
	var rejilla := Vector3.ONE * PASO_REJILLA
	match herramienta:
		Herramienta.BLOQUE:
			_fantasma.mesh = _malla_caja
			_fantasma.scale = tamano_bloque
			_fantasma.rotation_degrees.y = giro
			_fantasma.position = _posicion_bloque()
		Herramienta.ENEMIGO:
			_fantasma.mesh = _malla_esfera
			_fantasma.position = (_cursor_pos + Vector3(0.0, 0.5, 0.0)).snapped(rejilla)
		Herramienta.PORTAL:
			_fantasma.mesh = _malla_toro
			_fantasma.rotation_degrees.x = 90.0
			_fantasma.position = _cursor_pos.snapped(rejilla) + Vector3(0.0, 1.6, 0.0)
		Herramienta.TERRENO:
			_fantasma.mesh = _malla_toro
			_fantasma.scale = Vector3(radio_pincel / 1.4, 1.0, radio_pincel / 1.4)
			_fantasma.position = _cursor_pos + Vector3(0.0, 0.1, 0.0)
			_material_fantasma.albedo_color = Color(1.0, 0.85, 0.2, 0.6) if pincel != "bajar" else Color(0.4, 0.7, 1.0, 0.6)
		Herramienta.NPC:
			_fantasma.mesh = _malla_esfera
			_fantasma.scale = Vector3(0.8, 2.0, 0.8)
			_fantasma.position = _cursor_pos.snapped(rejilla) + Vector3(0.0, 1.0, 0.0)
		Herramienta.ENTIDAD:
			var tam := Entidades.tamano(Entidades.componentes(datos.get("tipos_entidad", {}), tipo_entidad))
			_fantasma.mesh = _malla_caja
			_fantasma.scale = tam
			_fantasma.rotation_degrees.y = giro
			_fantasma.position = _cursor_pos.snapped(rejilla) + Vector3(0.0, tam.y / 2.0, 0.0)
		Herramienta.APARICION:
			_fantasma.mesh = _malla_disco
			_fantasma.position = _cursor_pos.snapped(rejilla) + Vector3(0.0, 0.05, 0.0)
		Herramienta.BORRAR:
			_fantasma.mesh = _malla_caja
			_fantasma.scale = Vector3.ONE * 0.6
			_fantasma.position = _cursor_pos
			_material_fantasma.albedo_color = COLOR_BORRAR


# --- Cámara ------------------------------------------------------------------

func _crear_camara() -> void:
	_pivote = Node3D.new()
	add_child(_pivote)
	_camara = Camera3D.new()
	_pivote.add_child(_camara)
	_camara.make_current()


func _mover_camara(delta: float) -> void:
	var escribiendo := get_viewport().gui_get_focus_owner() is LineEdit
	if not escribiendo:
		var mover := Vector3.ZERO
		if Input.is_physical_key_pressed(KEY_W):
			mover.z -= 1.0
		if Input.is_physical_key_pressed(KEY_S) and not Input.is_physical_key_pressed(KEY_CTRL):
			mover.z += 1.0
		if Input.is_physical_key_pressed(KEY_A):
			mover.x -= 1.0
		if Input.is_physical_key_pressed(KEY_D):
			mover.x += 1.0
		if Input.is_physical_key_pressed(KEY_E):
			mover.y += 1.0
		if Input.is_physical_key_pressed(KEY_Q):
			mover.y -= 1.0
		var rapidez := _distancia * 0.8 * (2.5 if Input.is_physical_key_pressed(KEY_SHIFT) else 1.0)
		_pivote.position += Basis(Vector3.UP, deg_to_rad(_yaw)) * mover * rapidez * delta
	_pivote.rotation_degrees.y = _yaw
	var p := deg_to_rad(_pitch)
	_camara.position = Vector3(0.0, sin(p), cos(p)) * _distancia
	_camara.look_at(_pivote.global_position)


# --- Vista previa ("fantasma") -----------------------------------------------

var _malla_caja := BoxMesh.new()
var _malla_esfera := SphereMesh.new()
var _malla_toro := TorusMesh.new()
var _malla_disco := CylinderMesh.new()


func _crear_fantasma() -> void:
	_malla_toro.inner_radius = 1.275
	_malla_toro.outer_radius = 1.5
	_malla_disco.top_radius = 1.0
	_malla_disco.bottom_radius = 1.0
	_malla_disco.height = 0.1
	_material_fantasma = StandardMaterial3D.new()
	_material_fantasma.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_material_fantasma.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_material_fantasma.albedo_color = COLOR_FANTASMA
	_fantasma = MeshInstance3D.new()
	_fantasma.mesh = _malla_caja
	_fantasma.material_override = _material_fantasma
	_fantasma.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_fantasma)
	# Resaltado de lo seleccionado: una caja naranja translúcida que se ve a través.
	var material := StandardMaterial3D.new()
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = Color(1.0, 0.55, 0.05, 0.45)
	material.no_depth_test = true
	_resaltado = MeshInstance3D.new()
	_resaltado.mesh = BoxMesh.new()
	_resaltado.material_override = material
	_resaltado.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_resaltado.visible = false
	add_child(_resaltado)


var _resaltado: MeshInstance3D


## Herramienta Modelo: el modelo de verdad sigue al ratón antes de ponerlo.
func _actualizar_vista_modelo() -> void:
	var quiere := modelo_elegido if herramienta == Herramienta.MODELO else ""
	if quiere != _vista_modelo_de:
		if _vista_modelo:
			_vista_modelo.queue_free()
			_vista_modelo = null
		_vista_modelo_de = quiere
		if quiere.begins_with("biblioteca:"):
			_vista_modelo = ModelosBiblioteca.construir(quiere.trim_prefix("biblioteca:"))
		elif quiere != "":
			var plantilla: Variant = _recursos_editor.obtener(quiere)
			if plantilla is Node3D:
				_vista_modelo = (plantilla as Node3D).duplicate()
		if _vista_modelo:
			add_child(_vista_modelo)
	if _vista_modelo:
		_vista_modelo.visible = _cursor_valido
		_vista_modelo.position = _cursor_pos.snapped(Vector3.ONE * PASO_REJILLA)
		_vista_modelo.rotation_degrees = Vector3(0.0, giro, 0.0)
		_vista_modelo.scale = Vector3.ONE * escala_modelo


var _resaltados_extra: Array[MeshInstance3D] = []


func _actualizar_resaltado() -> void:
	if _resaltado == null:
		return
	var e := elemento_seleccionado()
	var original := e.duplicate(true)
	if not e.is_empty() and not _vista_gizmo.is_empty():
		# Vista previa mientras se arrastra el gizmo.
		if _vista_gizmo.has("pos"):
			e["centro" if seleccion["lista"] == "aparicion" else "pos"] = _a_lista(_vista_gizmo["pos"])
		if _vista_gizmo.has("giro"):
			e["giro"] = _vista_gizmo["giro"]
		if _vista_gizmo.has("tam"):
			e["tam"] = _a_lista(_vista_gizmo["tam"])
		if _vista_gizmo.has("escala"):
			e["escala"] = _vista_gizmo["escala"]
	# Cuánto se está moviendo el grupo (arrastre o flechas), para los demás seleccionados.
	var delta := Vector3.ZERO
	if not _arrastre.is_empty() and _arrastre.get("movido", false):
		delta = _arrastre["pos"] - _arrastre["original"]
		e["centro" if seleccion["lista"] == "aparicion" else "pos"] = _a_lista(_arrastre["pos"])
	elif _vista_gizmo.has("pos") and not original.is_empty():
		delta = _vista_gizmo["pos"] - Mundo.vector(original.get("centro" if seleccion["lista"] == "aparicion" else "pos", [0, 0, 0]))
	_resaltado.visible = not e.is_empty()
	if not e.is_empty():
		_poner_forma(_resaltado, seleccion["lista"], seleccion["id"], e, original)
	for i in seleccion_extra.size():
		if i >= _resaltados_extra.size():
			var copia := _resaltado.duplicate() as MeshInstance3D
			add_child(copia)
			_resaltados_extra.append(copia)
		var par: Dictionary = seleccion_extra[i]
		var otro := _elemento(par["lista"], par["id"])
		var movido := otro.duplicate(true)
		if movido.has("pos"):
			movido["pos"] = _a_lista(Mundo.vector(movido["pos"]) + delta)
		_resaltados_extra[i].visible = not otro.is_empty()
		if not otro.is_empty():
			_poner_forma(_resaltados_extra[i], par["lista"], par["id"], movido, otro)
	for i in range(seleccion_extra.size(), _resaltados_extra.size()):
		_resaltados_extra[i].visible = false


## Pone la caja naranja sobre un elemento `e` (con sus valores de vista previa; `original`: los de verdad).
func _poner_forma(caja: MeshInstance3D, lista: String, id: String, e: Dictionary, original: Dictionary) -> void:
	caja.rotation_degrees = Vector3.ZERO
	match lista:
		"bloques":
			caja.position = Mundo.vector(e["pos"])
			caja.scale = Mundo.vector(e["tam"]) + Vector3.ONE * 0.1
			caja.rotation_degrees.y = float(e.get("giro", 0.0))
		"aparicion":
			var radio := float(e.get("radio", 3.0))
			caja.position = Mundo.vector(e.get("centro", [0, 1, 0])) - Vector3(0.0, 0.9, 0.0)
			caja.scale = Vector3(radio * 2.0, 0.3, radio * 2.0)
		"portales":
			caja.position = Mundo.vector(e["pos"]) + Vector3(0.0, 1.6, 0.0)
			caja.scale = Vector3(3.4, 3.4, 1.0)
		"modelos":
			# La caja de choque que el mundo le puso al modelo dice su tamaño.
			caja.position = Mundo.vector(e["pos"]) + Vector3(0.0, 0.5, 0.0)
			caja.scale = Vector3.ONE
			for cuerpo in _mundo.get_children():
				if cuerpo is StaticBody3D and str(cuerpo.get_meta("id_modelo", "")) == id:
					for forma in cuerpo.get_children():
						if forma is CollisionShape3D and forma.shape is BoxShape3D:
							# Con vista previa: la misma caja, movida, girada o escalada.
							var e0: Variant = original.get("escala", 1.0)
							var e1: Variant = e.get("escala", 1.0)
							var factor := (float(e1) if not e1 is Array else 1.0) / maxf(0.01, float(e0) if not e0 is Array else 1.0)
							var giro_y := deg_to_rad(float(e.get("giro", 0.0)))
							caja.position = Mundo.vector(e["pos"]) + Basis(Vector3.UP, giro_y) * (forma.position * factor)
							caja.scale = (forma.shape as BoxShape3D).size * factor + Vector3.ONE * 0.1
							caja.rotation_degrees.y = rad_to_deg(giro_y)
		_:
			caja.position = Mundo.vector(e["pos"]) + Vector3(0.0, 0.9, 0.0)
			caja.scale = Vector3(1.6, 2.2, 1.6)


# --- Interfaz ----------------------------------------------------------------

func _crear_interfaz() -> void:
	var capa := CanvasLayer.new()
	add_child(capa)
	var raiz := Control.new()
	raiz.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	raiz.mouse_filter = Control.MOUSE_FILTER_IGNORE
	raiz.theme = _tema()
	capa.add_child(raiz)
	var columnas := VBoxContainer.new()
	columnas.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	columnas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	columnas.add_theme_constant_override("separation", 0)
	raiz.add_child(columnas)

	# --- Barra de herramientas -------------------------------------------------
	var panel_barra := PanelContainer.new()
	columnas.add_child(panel_barra)
	# Si no cabe en una línea (pantallas angostas), sigue en la siguiente.
	var barra := HFlowContainer.new()
	_barra_herramientas = barra
	barra.add_theme_constant_override("h_separation", 6)
	barra.add_theme_constant_override("v_separation", 4)
	panel_barra.add_child(barra)
	var archivo := MenuButton.new()
	archivo.text = "Archivo"
	archivo.flat = false
	barra.add_child(archivo)
	_menu_archivo = archivo.get_popup()
	_menu_archivo.add_item("Nuevo mundo vacío", 0)
	var plantillas := Kit.plantillas()
	for i in plantillas.size():
		_menu_archivo.add_item("Nuevo desde la plantilla «%s»" % plantillas[i], 100 + i)
	_menu_archivo.add_separator()
	_menu_abrir = PopupMenu.new()
	_menu_abrir.name = "Abrir"
	_menu_archivo.add_child(_menu_abrir)
	_menu_archivo.add_submenu_node_item("Abrir", _menu_abrir, 1)
	_menu_archivo.add_item("Guardar  (Ctrl+S)", 2)
	_menu_archivo.add_separator()
	_menu_archivo.add_item("Tutorial paso a paso", 4)
	_menu_archivo.add_item("Salir al inicio", 3)
	_menu_archivo.about_to_popup.connect(func() -> void:
		_menu_abrir.clear()
		for nombre in Mundo.listar():
			_menu_abrir.add_item(nombre))
	_menu_abrir.index_pressed.connect(func(i: int) -> void: abrir_mundo(_menu_abrir.get_item_text(i)))
	_menu_archivo.id_pressed.connect(_al_elegir_archivo.bind(plantillas))
	var deshacer_boton := Button.new()
	deshacer_boton.text = "↶ Deshacer"
	deshacer_boton.tooltip_text = "Ctrl+Z"
	deshacer_boton.focus_mode = Control.FOCUS_NONE
	deshacer_boton.pressed.connect(func() -> void: poner_estado("Deshecho." if deshacer() else "No hay nada que deshacer."))
	barra.add_child(deshacer_boton)
	var rehacer_boton := Button.new()
	rehacer_boton.text = "↷ Rehacer"
	rehacer_boton.tooltip_text = "Ctrl+Y"
	rehacer_boton.focus_mode = Control.FOCUS_NONE
	rehacer_boton.pressed.connect(func() -> void: poner_estado("Rehecho." if rehacer() else "No hay nada que rehacer."))
	barra.add_child(rehacer_boton)
	barra.add_child(VSeparator.new())
	var grupo := ButtonGroup.new()
	for i in NOMBRES_HERRAMIENTA.size():
		var boton := Button.new()
		boton.text = NOMBRES_HERRAMIENTA[i]
		boton.tooltip_text = "Tecla %d — %s" % [i + 1, AYUDA_HERRAMIENTA[i]]
		boton.toggle_mode = true
		boton.button_group = grupo
		boton.focus_mode = Control.FOCUS_NONE
		boton.pressed.connect(_elegir_herramienta.bind(i))
		barra.add_child(boton)
		_botones_herramienta.append(boton)
	barra.add_child(VSeparator.new())
	var grupo_gizmo := ButtonGroup.new()
	for par in [["mover", "↔ Mover", "M"], ["girar", "⟳ Girar", "G"], ["escalar", "⤢ Tamaño", "T"]]:
		var boton := Button.new()
		boton.text = par[1]
		boton.tooltip_text = "Tecla %s — flechas 3D sobre lo seleccionado" % par[2]
		boton.toggle_mode = true
		boton.button_group = grupo_gizmo
		boton.button_pressed = par[0] == "mover"
		boton.focus_mode = Control.FOCUS_NONE
		boton.pressed.connect(poner_modo_gizmo.bind(par[0]))
		barra.add_child(boton)
		_botones_gizmo[par[0]] = boton
	barra.add_child(VSeparator.new())
	for par in [["▶ Probar", _on_probar.bind(false), "Guarda y juega tu mundo. F5 vuelve aquí."],
			["▶ Probar aquí", _on_probar.bind(true), "Guarda y juega apareciendo donde mira la cámara. F5 vuelve aquí."],
			["Juego del mundo…", _abrir_panel_juego, "NPC, misiones, objetos, enemigos, reglas y eventos"],
			["Editar en grupo…", func() -> void: _ventana_sesion.popup_centered(), "Edita este mundo con otras personas en red"]]:
		var boton := Button.new()
		boton.text = par[0]
		boton.tooltip_text = par[2]
		boton.focus_mode = Control.FOCUS_NONE
		boton.pressed.connect(par[1])
		barra.add_child(boton)
		_botones_archivo[par[0]] = boton
	_botones_archivo["Probar"] = _botones_archivo["▶ Probar"]

	# --- Jerarquía · vista · Inspector -----------------------------------------
	var medio := HBoxContainer.new()
	medio.size_flags_vertical = Control.SIZE_EXPAND_FILL
	medio.mouse_filter = Control.MOUSE_FILTER_IGNORE
	medio.add_theme_constant_override("separation", 0)
	columnas.add_child(medio)
	var izquierda := PanelContainer.new()
	izquierda.custom_minimum_size.x = 250
	medio.add_child(izquierda)
	_jerarquia = Jerarquia.new()
	_jerarquia.editor = self
	izquierda.add_child(_jerarquia)
	var vista := Control.new()  # aquí se ve el mundo: deja pasar el ratón
	_zona_vista = vista
	vista.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vista.mouse_filter = Control.MOUSE_FILTER_IGNORE
	medio.add_child(vista)
	var derecha := PanelContainer.new()
	derecha.custom_minimum_size.x = 320
	medio.add_child(derecha)
	var desplazable := ScrollContainer.new()
	desplazable.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	derecha.add_child(desplazable)
	var caja := VBoxContainer.new()
	caja.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	caja.add_theme_constant_override("separation", 6)
	desplazable.add_child(caja)
	_crear_seccion_herramienta(caja)
	_inspector = Inspector.new()
	_inspector.editor = self
	caja.add_child(_inspector)
	_crear_seccion_mundo(caja)
	seleccion_cambiada.connect(func() -> void: _seccion_mundo.visible = seleccion.is_empty())

	# --- Biblioteca y barra de estado ------------------------------------------
	var abajo := PanelContainer.new()
	columnas.add_child(abajo)
	var caja_abajo := VBoxContainer.new()
	abajo.add_child(caja_abajo)
	_biblioteca = Biblioteca.new()
	_biblioteca.editor = self
	caja_abajo.add_child(_biblioteca)
	var fila_estado := HBoxContainer.new()
	caja_abajo.add_child(fila_estado)
	_estado = _texto("")
	_estado.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_estado.clip_text = true
	fila_estado.add_child(_estado)
	var atajos := _texto("Vista: clic derecho + arrastrar gira · rueda acerca · botón del medio desplaza · WASD/QE mueve (Shift rápido)")
	atajos.modulate = Color(1, 1, 1, 0.55)
	fila_estado.add_child(atajos)

	# --- Editar en grupo (ventana aparte) --------------------------------------
	_ventana_sesion = Window.new()
	_ventana_sesion.title = "Editar en grupo"
	_ventana_sesion.size = Vector2i(460, 300)
	_ventana_sesion.visible = false
	_ventana_sesion.close_requested.connect(func() -> void: _ventana_sesion.hide())
	_ventana_sesion.theme = raiz.theme
	add_child(_ventana_sesion)
	var fondo := PanelContainer.new()
	fondo.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_ventana_sesion.add_child(fondo)
	var caja_sesion := VBoxContainer.new()
	fondo.add_child(caja_sesion)
	_crear_interfaz_sesion(caja_sesion, raiz)


## Aspecto del editor: el del inicio, con paneles pegados a los bordes.
func _tema() -> Theme:
	var t := Tema.tema()
	t.default_font_size = 15
	var panel := StyleBoxFlat.new()
	panel.bg_color = Color(0.11, 0.13, 0.16)
	panel.border_color = Color(0.22, 0.3, 0.27)
	panel.set_border_width_all(1)
	panel.set_content_margin_all(8)
	t.set_stylebox("panel", "PanelContainer", panel)
	return t


## Opciones de la herramienta que coloca cosas (tamaño y color del bloque, tipo de enemigo...).
func _crear_seccion_herramienta(caja: VBoxContainer) -> void:
	_seccion_herramienta = VBoxContainer.new()
	caja.add_child(_seccion_herramienta)
	_titulo_herramienta = Label.new()
	_titulo_herramienta.add_theme_font_size_override("font_size", 19)
	_titulo_herramienta.add_theme_color_override("font_color", Color("#9fd4ff"))
	_seccion_herramienta.add_child(_titulo_herramienta)

	# Bloque
	var seccion := VBoxContainer.new()
	_seccion_bloque = seccion
	_seccion_herramienta.add_child(seccion)
	seccion.add_child(_texto("Tamaño (ancho, alto, fondo):"))
	var fila := HBoxContainer.new()
	seccion.add_child(fila)
	for eje in 3:
		var spin := SpinBox.new()
		spin.min_value = 0.25
		spin.max_value = 200.0
		spin.step = 0.25
		spin.value = tamano_bloque[eje]
		spin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		spin.value_changed.connect(func(v: float) -> void: tamano_bloque[eje] = v)
		fila.add_child(spin)
		_spin_tamano.append(spin)
	var fila_color := HBoxContainer.new()
	seccion.add_child(fila_color)
	fila_color.add_child(_texto("Color:"))
	_boton_color = ColorPickerButton.new()
	_boton_color.color = color_bloque
	_boton_color.edit_alpha = false
	_boton_color.custom_minimum_size = Vector2(60, 28)
	_boton_color.color_changed.connect(func(c: Color) -> void: color_bloque = c)
	fila_color.add_child(_boton_color)
	_etiqueta_giro = _texto("")
	fila_color.add_child(_etiqueta_giro)
	_actualizar_etiqueta_giro()

	# Enemigo
	seccion = VBoxContainer.new()
	_seccion_enemigo = seccion
	_seccion_herramienta.add_child(seccion)
	seccion.add_child(_texto("Tipo de enemigo:"))
	_selector_enemigo = OptionButton.new()
	_selector_enemigo.item_selected.connect(func(i: int) -> void: tipo_enemigo = _selector_enemigo.get_item_text(i))
	seccion.add_child(_selector_enemigo)

	# Entidad
	seccion = VBoxContainer.new()
	_seccion_entidad = seccion
	_seccion_herramienta.add_child(seccion)
	seccion.add_child(_texto("Tipo de entidad:"))
	_selector_entidad = OptionButton.new()
	_selector_entidad.item_selected.connect(func(i: int) -> void: tipo_entidad = str(_selector_entidad.get_item_metadata(i)))
	seccion.add_child(_selector_entidad)
	var boton_tipos := Button.new()
	boton_tipos.text = "Crear o cambiar tipos…"
	boton_tipos.tooltip_text = "Juego del mundo → Entidades: cómo se ve cada tipo, si choca, si se rompe o se recoge"
	boton_tipos.pressed.connect(func() -> void: abrir_tipos_entidad())
	seccion.add_child(boton_tipos)

	# Portal
	seccion = VBoxContainer.new()
	_seccion_portal = seccion
	_seccion_herramienta.add_child(seccion)
	seccion.add_child(_texto("Mundo de destino (archivo):"))
	_campo_destino = LineEdit.new()
	_campo_destino.placeholder_text = "inicio"
	_campo_destino.text_changed.connect(func(t: String) -> void: destino_portal = t)
	seccion.add_child(_campo_destino)
	seccion.add_child(_texto("Texto del portal:"))
	_campo_nombre_portal = LineEdit.new()
	_campo_nombre_portal.placeholder_text = "Pradera de Inicio"
	_campo_nombre_portal.text_changed.connect(func(t: String) -> void: nombre_portal = t)
	seccion.add_child(_campo_nombre_portal)

	# Modelo
	_seccion_modelo = VBoxContainer.new()
	_seccion_herramienta.add_child(_seccion_modelo)
	_etiqueta_modelo = _texto("")
	_seccion_modelo.add_child(_etiqueta_modelo)
	var fila_escala := HBoxContainer.new()
	_seccion_modelo.add_child(fila_escala)
	fila_escala.add_child(_texto("Escala:"))
	_spin_escala_modelo = SpinBox.new()
	_spin_escala_modelo.min_value = 0.1
	_spin_escala_modelo.max_value = 20.0
	_spin_escala_modelo.step = 0.05
	_spin_escala_modelo.custom_arrow_step = 0.25
	_spin_escala_modelo.value = 1.0
	_spin_escala_modelo.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_spin_escala_modelo.value_changed.connect(func(v: float) -> void: escala_modelo = v)
	fila_escala.add_child(_spin_escala_modelo)
	_check_solido = CheckBox.new()
	_check_solido.text = "Sólido (no se puede atravesar)"
	_check_solido.button_pressed = true
	_check_solido.toggled.connect(func(v: bool) -> void: solido_modelo = v)
	_seccion_modelo.add_child(_check_solido)

	# Terreno
	_seccion_terreno = VBoxContainer.new()
	_seccion_herramienta.add_child(_seccion_terreno)
	_caja_crear_terreno = VBoxContainer.new()
	_seccion_terreno.add_child(_caja_crear_terreno)
	var nota_terreno := _texto("Este mundo no tiene terreno. Crea uno plano y luego escúlpelo:")
	nota_terreno.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_caja_crear_terreno.add_child(nota_terreno)
	var fila_crear := HFlowContainer.new()
	_caja_crear_terreno.add_child(fila_crear)
	for par in [[32, 1.0, "32 × 32 m"], [64, 1.0, "64 × 64 m"], [64, 2.0, "128 × 128 m"]]:
		var b := Button.new()
		b.text = par[2]
		b.focus_mode = Control.FOCUS_NONE
		b.pressed.connect(func() -> void:
			if crear_terreno(par[0], par[1]):
				poner_estado("Terreno creado (%s). Mantén el clic para esculpirlo." % par[2]))
		fila_crear.add_child(b)
	_caja_pincel = VBoxContainer.new()
	_seccion_terreno.add_child(_caja_pincel)
	var fila_pincel := HFlowContainer.new()
	_caja_pincel.add_child(fila_pincel)
	var grupo_pincel := ButtonGroup.new()
	for clave in PINCELES:
		var b := Button.new()
		b.text = PINCELES[clave]
		b.toggle_mode = true
		b.button_group = grupo_pincel
		b.button_pressed = clave == pincel
		b.focus_mode = Control.FOCUS_NONE
		b.pressed.connect(func() -> void: pincel = clave)
		fila_pincel.add_child(b)
	for par in [["Radio (m)", 1.0, 30.0, 0.5, "radio_pincel"], ["Fuerza", 0.2, 20.0, 0.2, "fuerza_pincel"]]:
		var fila_ajuste := HBoxContainer.new()
		_caja_pincel.add_child(fila_ajuste)
		fila_ajuste.add_child(_texto(par[0]))
		var spin := SpinBox.new()
		spin.min_value = par[1]
		spin.max_value = par[2]
		spin.step = par[3]
		spin.value = get(par[4])
		spin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		spin.value_changed.connect(func(v: float) -> void: set(par[4], v))
		fila_ajuste.add_child(spin)
	var quitar := Button.new()
	quitar.text = "Quitar el terreno"
	quitar.focus_mode = Control.FOCUS_NONE
	quitar.pressed.connect(func() -> void: poner_estado("Terreno quitado (Ctrl+Z lo devuelve)." if quitar_terreno() else "No se pudo quitar."))
	_caja_pincel.add_child(quitar)
	_seccion_herramienta.add_child(HSeparator.new())


## Ajustes del mundo (se ven cuando no hay nada seleccionado).
func _crear_seccion_mundo(caja: VBoxContainer) -> void:
	_seccion_mundo = VBoxContainer.new()
	caja.add_child(_seccion_mundo)
	_titulo(_seccion_mundo, "Mundo")
	_seccion_mundo.add_child(_texto("Nombre visible:"))
	_campo_nombre = LineEdit.new()
	_campo_nombre.text_changed.connect(func(t: String) -> void:
		if colab.activa:
			_reloj_nombre.start()  # en una sesión, se envía al dejar de escribir
		else:
			datos["nombre"] = t
		_actualizar_titulo())
	_seccion_mundo.add_child(_campo_nombre)
	_seccion_mundo.add_child(_texto("Archivo (minúsculas, sin espacios):"))
	_campo_id = LineEdit.new()
	_campo_id.text_changed.connect(func(t: String) -> void: id_mundo = t.strip_edges().to_lower())
	_seccion_mundo.add_child(_campo_id)
	_seccion_mundo.add_child(_texto("Cielo (arriba, horizonte, suelo):"))
	var fila_cielo := HBoxContainer.new()
	_seccion_mundo.add_child(fila_cielo)
	for clave in ["arriba", "horizonte", "suelo"]:
		var boton := ColorPickerButton.new()
		boton.edit_alpha = false
		boton.custom_minimum_size = Vector2(60, 28)
		boton.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		boton.color_changed.connect(func(c: Color) -> void:
			if not colab.activa:
				datos["cielo"][clave] = "#" + c.to_html(false)
				_reconstruir())
		# En una sesión se envía un solo cambio, al cerrar el selector de color.
		boton.popup_closed.connect(func() -> void:
			if colab.activa:
				poner_cielo(clave, boton.color))
		fila_cielo.add_child(boton)
		_botones_cielo.append(boton)
	_check_proyecto = CheckBox.new()
	_check_proyecto.text = "Guardar en el proyecto (res://mundos)"
	_check_proyecto.button_pressed = OS.has_feature("editor")
	_check_proyecto.tooltip_text = "Marcado: se guarda junto al código y se sube a git.\nDesmarcado: se guarda en la carpeta del usuario."
	_seccion_mundo.add_child(_check_proyecto)
	var nota := _texto("Elige un objeto (clic, o en la Jerarquía) para cambiarlo aquí. Elige una pieza de la Biblioteca para ponerla.")
	nota.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	nota.modulate = Color(1, 1, 1, 0.6)
	_seccion_mundo.add_child(nota)


func _al_elegir_archivo(id: int, plantillas: PackedStringArray) -> void:
	if id == 0:
		_on_nuevo("")
	elif id == 2:
		_on_guardar()
	elif id == 3:
		_on_salir()
	elif id == 4:
		tutorial.iniciar(true)
	elif id >= 100:
		_on_nuevo(plantillas[id - 100])


func _abrir_panel_juego() -> void:
	panel_juego.refrescar()
	panel_juego.popup_centered()


## Abre «Juego del mundo» en la pestaña de los tipos de entidad.
func abrir_tipos_entidad() -> void:
	_abrir_panel_juego()
	panel_juego.mostrar_pestana("Entidades")


func _titulo(padre: Control, texto: String) -> void:
	var etiqueta := Label.new()
	etiqueta.text = texto
	etiqueta.add_theme_font_size_override("font_size", 17)
	etiqueta.add_theme_color_override("font_color", Color("#9fd4ff"))
	padre.add_child(etiqueta)


func _texto(texto: String) -> Label:
	var etiqueta := Label.new()
	etiqueta.text = texto
	return etiqueta


func _elegir_herramienta(h: int) -> void:
	herramienta = h
	_arrastre = {}
	if h < _botones_herramienta.size():
		_botones_herramienta[h].button_pressed = true
	_seccion_bloque.visible = h == Herramienta.BLOQUE
	_seccion_enemigo.visible = h == Herramienta.ENEMIGO
	_seccion_entidad.visible = h == Herramienta.ENTIDAD
	_seccion_portal.visible = h == Herramienta.PORTAL
	_seccion_modelo.visible = h == Herramienta.MODELO
	_seccion_terreno.visible = h == Herramienta.TERRENO
	_actualizar_seccion_terreno()
	_seccion_herramienta.visible = h in [Herramienta.BLOQUE, Herramienta.ENEMIGO, Herramienta.PORTAL, Herramienta.MODELO,
		Herramienta.TERRENO, Herramienta.ENTIDAD]
	_titulo_herramienta.text = "Poner: " + NOMBRES_HERRAMIENTA[h]
	if is_inside_tree():
		poner_estado(AYUDA_HERRAMIENTA[h])


func _actualizar_seccion_terreno() -> void:
	if _caja_crear_terreno == null:
		return
	var tiene := datos.get("terreno") is Dictionary
	_caja_crear_terreno.visible = not tiene
	_caja_pincel.visible = tiene


func _actualizar_etiqueta_giro() -> void:
	_etiqueta_giro.text = "   Giro: %d° (R)" % int(giro)


## Copia los datos del mundo a los campos de la interfaz.
func _sincronizar_interfaz() -> void:
	_campo_id.text = id_mundo
	if not _campo_nombre.has_focus():  # no pisar lo que estás escribiendo
		_campo_nombre.text = str(datos.get("nombre", ""))
	var cielo: Dictionary = datos.get("cielo", {})
	if datos.has("cielo") == false:
		datos["cielo"] = cielo
	var por_defecto := ["#3a6fb5", "#b7d3ee", "#3b4a2f"]
	var claves := ["arriba", "horizonte", "suelo"]
	for i in 3:
		_botones_cielo[i].color = Color.from_string(str(cielo.get(claves[i], por_defecto[i])), Color(por_defecto[i]))
	_selector_enemigo.clear()
	var tipos: Array = datos["tipos_enemigo"].keys()
	for tipo in CATALOGO_ENEMIGOS:
		if not tipos.has(tipo):
			tipos.append(tipo)
	for tipo in tipos:
		_selector_enemigo.add_item(str(tipo))
		if str(tipo) == tipo_enemigo:
			_selector_enemigo.select(_selector_enemigo.item_count - 1)
	if _selector_enemigo.selected >= 0:
		tipo_enemigo = _selector_enemigo.get_item_text(_selector_enemigo.selected)
	_selector_entidad.clear()
	var tipos_e: Dictionary = datos.get("tipos_entidad", {}) if datos.get("tipos_entidad") is Dictionary else {}
	if not tipos_e.has(tipo_entidad):
		tipo_entidad = str(tipos_e.keys()[0]) if not tipos_e.is_empty() else ""
	for tipo in tipos_e:
		var def: Variant = tipos_e[tipo]
		_selector_entidad.add_item(str(def.get("nombre", tipo)) if def is Dictionary else str(tipo))
		_selector_entidad.set_item_metadata(_selector_entidad.item_count - 1, tipo)
		if str(tipo) == tipo_entidad:
			_selector_entidad.select(_selector_entidad.item_count - 1)
	if tipos_e.is_empty():
		_selector_entidad.add_item("(no hay tipos: créalos abajo)")
		_selector_entidad.set_item_metadata(0, "")
	if _biblioteca and _biblioteca.is_inside_tree():
		_biblioteca.refrescar()
	_actualizar_seccion_terreno()
	_actualizar_titulo()


func _actualizar_titulo() -> void:
	if is_inside_tree() and DisplayServer.get_name() != "headless":
		get_window().title = "Semilla — Editor: %s (%s.seed) — %d bloques, %d enemigos, %d portales" % [
			datos.get("nombre", ""), id_mundo, datos["bloques"].size(), datos["enemigos"].size(), datos["portales"].size()]


func poner_estado(texto: String) -> void:
	print("[Editor] " + texto)
	if _estado:
		_estado.text = texto


# --- Botones -----------------------------------------------------------------

func _on_nuevo(plantilla: String) -> void:
	seleccionar("", "")
	nuevo_mundo("mi_mundo", plantilla)


func _on_guardar() -> bool:
	var error := guardar(_check_proyecto.button_pressed)
	if error != "":
		poner_estado(error)
		return false
	poner_estado("Guardado como '%s'." % id_mundo)
	return true


## Guarda y abre el mundo en modo anfitrión para jugarlo. F5 vuelve aquí (con la cámara donde estaba).
##   aqui: el jugador aparece donde mira la cámara del editor, no en el punto de aparición.
func _on_probar(aqui := false) -> void:
	if colab.activa:
		poner_estado("Sal de la sesión de edición para probar el mundo.")
		return
	if not _on_guardar():
		return
	var red := get_node_or_null("/root/Red")
	red.editar_mundo = id_mundo
	red.mundo_en_prueba = id_mundo
	red.prueba_aparecer = punto_para_probar() if aqui else null
	red.camara_editor = estado_camara()
	get_tree().change_scene_to_file("res://main.tscn")


func _on_salir() -> void:
	colab.cerrar()
	var red := get_node_or_null("/root/Red")
	if red:
		red.editar_mundo = ""
	get_tree().change_scene_to_file("res://main.tscn")



# --- Sesión de edición en red ------------------------------------------------

func _crear_interfaz_sesion(caja: VBoxContainer, capa: Control) -> void:
	_titulo(caja, "Editar este mundo con otras personas")
	var fila := HBoxContainer.new()
	caja.add_child(fila)
	fila.add_child(_texto("Tu nombre:"))
	_campo_creador = LineEdit.new()
	_campo_creador.text = _nombre_creador()
	_campo_creador.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fila.add_child(_campo_creador)
	fila = HBoxContainer.new()
	caja.add_child(fila)
	_campo_ip = LineEdit.new()
	_campo_ip.placeholder_text = "IP del anfitrión (127.0.0.1)"
	_campo_ip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fila.add_child(_campo_ip)
	_spin_puerto = SpinBox.new()
	_spin_puerto.min_value = 1024
	_spin_puerto.max_value = 65535
	_spin_puerto.value = RedScript.PUERTO_POR_DEFECTO
	_spin_puerto.tooltip_text = "Puerto de la sesión de edición"
	fila.add_child(_spin_puerto)
	_campo_clave = LineEdit.new()
	_campo_clave.placeholder_text = "Clave de la sesión (opcional)"
	_campo_clave.secret = true
	caja.add_child(_campo_clave)
	fila = HBoxContainer.new()
	caja.add_child(fila)
	_boton_abrir_sesion = Button.new()
	_boton_abrir_sesion.text = "Abrir sesión"
	_boton_abrir_sesion.tooltip_text = "Eres el anfitrión: otros se unen a editar este mundo y tú lo guardas."
	_boton_abrir_sesion.pressed.connect(func() -> void:
		var error: String = colab.abrir(int(_spin_puerto.value), _campo_creador.text.strip_edges(), _campo_clave.text)
		if error != "":
			poner_estado(error))
	fila.add_child(_boton_abrir_sesion)
	_boton_unirse = Button.new()
	_boton_unirse.text = "Unirse"
	_boton_unirse.tooltip_text = "Edita el mundo del anfitrión (reemplaza lo que tienes abierto)."
	_boton_unirse.pressed.connect(func() -> void:
		var error: String = colab.unirse(_campo_ip.text, int(_spin_puerto.value), _campo_creador.text.strip_edges(), _campo_clave.text)
		poner_estado(error if error != "" else "Uniéndote a la sesión..."))
	fila.add_child(_boton_unirse)
	_boton_salir_sesion = Button.new()
	_boton_salir_sesion.text = "Salir de la sesión"
	_boton_salir_sesion.pressed.connect(func() -> void: colab.cerrar("Saliste de la sesión de edición."))
	fila.add_child(_boton_salir_sesion)
	for boton in [_boton_abrir_sesion, _boton_unirse, _boton_salir_sesion]:
		boton.focus_mode = Control.FOCUS_NONE
	# Quién edita: recuadro fijo arriba a la derecha (visible solo en una sesión).
	_panel_creadores = PanelContainer.new()
	_panel_creadores.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_panel_creadores.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_panel_creadores.position += Vector2(-340, 60)  # junto al Inspector
	capa.add_child(_panel_creadores)
	_lista_creadores = RichTextLabel.new()
	_lista_creadores.bbcode_enabled = true
	_lista_creadores.fit_content = true
	_lista_creadores.scroll_active = false
	_lista_creadores.autowrap_mode = TextServer.AUTOWRAP_OFF
	_lista_creadores.custom_minimum_size.x = 230
	_panel_creadores.add_child(_lista_creadores)
	_actualizar_botones_sesion()


## Activa o desactiva botones según el papel en la sesión.
func _actualizar_botones_sesion() -> void:
	if _boton_abrir_sesion == null:
		return
	var en_sesion: bool = colab.activa or colab.es_anfitrion or colab._conectando
	var invitado: bool = en_sesion and not colab.es_anfitrion
	_boton_abrir_sesion.disabled = en_sesion
	_boton_unirse.disabled = en_sesion
	_boton_salir_sesion.disabled = not en_sesion
	for campo in [_campo_creador, _campo_ip, _campo_clave]:
		campo.editable = not en_sesion
	_spin_puerto.editable = not en_sesion
	_campo_id.editable = not invitado
	_check_proyecto.disabled = invitado
	for i in _menu_archivo.item_count:
		var id := _menu_archivo.get_item_id(i)
		if id == 0 or id >= 100 or id == 1:
			_menu_archivo.set_item_disabled(i, en_sesion)  # Nuevo y Abrir
		elif id == 2:
			_menu_archivo.set_item_disabled(i, invitado)  # en una sesión solo guarda el anfitrión
	_botones_archivo["Probar"].disabled = en_sesion
	_botones_archivo["▶ Probar aquí"].disabled = en_sesion
	_panel_creadores.visible = en_sesion
	if colab.activa:
		_lista_creadores.text = "[color=#9fd4ff]Editando en red (%d)[/color]\n%s" % [
			colab.creadores.size(), colab.texto_creadores()]
	else:
		_lista_creadores.text = "Conectando..."


func _enviar_nombre() -> void:
	var texto := _campo_nombre.text
	if colab.activa and texto != str(datos.get("nombre", "")):
		poner_nombre(texto)


func _nombre_creador() -> String:
	var red := get_node_or_null("/root/Red")
	return str(red.nombre_jugador) if red else "Creador"
