extends Window
## «Juego del mundo»: edita con el ratón lo que hace de un mundo un juego, sin
## escribir el .seed a mano: NPC, misiones, objetos, tipos de enemigo, reglas,
## eventos, zonas y variables.
##
## Cada pestaña muestra una lista y un formulario. «Guardar» manda la sección
## entera como una operación del editor ("seccion", editor/operaciones.gd), así
## que se revisa con las mismas reglas que el juego (Mundo.validar) y funciona
## igual editando a solas o entre varios. Si algo no es válido, no se aplica y se
## dice por qué.

const Operaciones = preload("res://editor/operaciones.gd")
const Mundo = preload("res://core/mundo.gd")
const Eventos = preload("res://cardinal/eventos.gd")
const TipoJuego = preload("res://core/tipo_juego.gd")

const CUANDO := ["entrar_zona", "salir_zona", "derrotar", "recoger", "hablar", "entrar_mundo", "morir", "inicio", "cada"]
const TIPOS_ACCION := ["mensaje", "dar_objeto", "quitar_objeto", "dar_experiencia", "restaurar", "danio", "teletransportar",
	"variable", "marca", "logro", "ocultar_bloque", "mostrar_bloque", "mover_bloque", "aparecer_enemigo", "sonido", "esperar",
	"cambiar_entidad"]
## Qué se escribe en cada casilla de una acción (vacío = no se usa).
const AYUDA_ACCION := {
	"mensaje": ["Texto ({jugador} = su nombre)", "a: jugador o todos"],
	"dar_objeto": ["Objeto (id)", "Cantidad"], "quitar_objeto": ["Objeto (id)", "Cantidad"],
	"dar_experiencia": ["Cantidad o fórmula", ""], "danio": ["Daño o fórmula", ""],
	"restaurar": ["Vida a recuperar (o fórmula)", ""], "teletransportar": ["x, y, z", ""],
	"variable": ["Variable", "Valor o fórmula"], "marca": ["Marca", "Valor o fórmula"],
	"logro": ["Logro (id)", "Nombre del logro"], "ocultar_bloque": ["Id del bloque", ""], "mostrar_bloque": ["Id del bloque", ""],
	"mover_bloque": ["Id del bloque", "a: x, y, z"], "aparecer_enemigo": ["Tipo de enemigo", "x, y, z"],
	"sonido": ["Sonido (recurso)", ""], "esperar": ["Segundos", ""],
	"cambiar_entidad": ["Nombre de la entidad", "componente.campo = valor (varios con ;)"],
}
const REGLAS_BASE := {
	"estadisticas": {"vida": {"base": 100, "por_nivel": 10}, "ataque": {"base": 10, "por_nivel": 2}, "defensa": {"base": 2, "por_nivel": 1}},
	"formulas": {"danio": "max(1, atacante.ataque - objetivo.defensa + aleatorio(-1, 2))", "experiencia_para_subir": "20 * nivel"},
	"ataque_basico": {"alcance": 2.2, "espera": 0.5},
	"movimiento": {"velocidad": 6, "salto": 5},
	"ranuras": ["arma", "armadura"],
	"habilidades": {},
}

const SIN_MODELO := "(invisible)"
const SIN_FISICA := "(no se mueve)"
const NO_SE_RECOGE := "(no se recoge)"

## El editor (editor/editor.gd): sus datos y poner_seccion().
var editor: Node
var _pestanas: TabContainer
var _estado: Label
## Por sección: {lista: ItemList, campos: [{id, control, ...}], claves: [ids en la lista], formulario}
var _secciones := {}
var _reglas := {}
var _acciones: VBoxContainer


func _init() -> void:
	title = "Juego del mundo: NPC, misiones, objetos, enemigos, reglas y eventos"
	size = Vector2i(760, 640)
	min_size = Vector2i(620, 480)
	wrap_controls = false
	visible = false
	close_requested.connect(hide)


func _ready() -> void:
	var fondo := PanelContainer.new()
	fondo.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(fondo)
	var caja := VBoxContainer.new()
	fondo.add_child(caja)
	_pestanas = TabContainer.new()
	_pestanas.size_flags_vertical = Control.SIZE_EXPAND_FILL
	caja.add_child(_pestanas)
	_estado = Label.new()
	_estado.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	caja.add_child(_estado)

	_crear_coleccion("npcs", "NPC", true, [
		_campo("nombre", "Nombre", "texto"),
		_campo("color", "Color", "color"),
		_campo("dialogo", "Lo que dice (una frase por línea)", "lineas"),
		_campo("personalidad", "Personalidad (para la IA: cómo es y cómo habla)", "largo"),
		_campo("misiones", "Misiones que da", "varias", _ids_misiones),
		_campo("despedida", "Despedida (cuando ya no tiene misiones)", "texto"),
	], "Para colocar un NPC nuevo, elige la herramienta «NPC» y haz clic en el mundo.")
	_crear_coleccion("misiones", "Misiones", false, [
		_campo("nombre", "Nombre", "texto"),
		_campo("descripcion", "Descripción", "largo"),
		_campo("tipo", "Tipo", "opcion", func() -> Array: return ["derrotar", "recolectar"]),
		_campo("objetivo", "Objetivo (enemigo a derrotar u objeto a traer)", "opcion", _objetivos_mision),
		_campo("cantidad", "Cantidad", "entero", Callable(), 1, 999),
		_campo("experiencia", "Recompensa: experiencia", "entero", Callable(), 0, 100000,
			func(e: Dictionary) -> Variant: return e.get("recompensa", {}).get("experiencia", 0),
			func(e: Dictionary, v: Variant) -> Dictionary: return _poner_recompensa(e, "experiencia", v)),
		_campo("premio", "Recompensa: objeto", "opcion", _ids_objetos_o_nada, 0, 0,
			func(e: Dictionary) -> Variant: return _primer_objeto(e)[0],
			func(e: Dictionary, v: Variant) -> Dictionary: return _poner_premio(e, v, -1)),
		_campo("premio_cantidad", "Recompensa: cuántos", "entero", Callable(), 1, 99,
			func(e: Dictionary) -> Variant: return _primer_objeto(e)[1],
			func(e: Dictionary, v: Variant) -> Dictionary: return _poner_premio(e, "", int(v))),
		_campo("repetible", "Se puede repetir", "si"),
	])
	_crear_coleccion("objetos", "Objetos", false, [
		_campo("nombre", "Nombre", "texto"),
		_campo("tipo", "Tipo", "opcion", _tipos_objeto),
		_campo("color", "Color", "color"),
		_campo("cura", "Consumible: vida que cura", "entero", Callable(), 0, 100000),
		_campo("bono_ataque", "Equipo: +ataque", "entero", Callable(), -1000, 1000,
			func(e: Dictionary) -> Variant: return e.get("bonos", {}).get("ataque", 0),
			func(e: Dictionary, v: Variant) -> Dictionary: return _poner_bono(e, "ataque", v)),
		_campo("bono_defensa", "Equipo: +defensa", "entero", Callable(), -1000, 1000,
			func(e: Dictionary) -> Variant: return e.get("bonos", {}).get("defensa", 0),
			func(e: Dictionary, v: Variant) -> Dictionary: return _poner_bono(e, "defensa", v)),
		_campo("bono_vida", "Equipo: +vida", "entero", Callable(), -1000, 100000,
			func(e: Dictionary) -> Variant: return e.get("bonos", {}).get("vida", 0),
			func(e: Dictionary, v: Variant) -> Dictionary: return _poner_bono(e, "vida", v)),
	], "Además de estos, todo mundo tiene el catálogo base: pocion, pocion_grande, espada_madera, espada_hierro, armadura_cuero y armadura_hierro.")
	_crear_coleccion("tipos_enemigo", "Enemigos", false, [
		_campo("nombre", "Nombre", "texto"),
		_campo("color", "Color", "color"),
		_campo("tamano", "Tamaño", "decimal", Callable(), 0.3, 5.0),
		_campo("vida", "Vida", "entero", Callable(), 1, 1000000),
		_campo("ataque", "Ataque", "entero", Callable(), 0, 100000),
		_campo("defensa", "Defensa", "entero", Callable(), 0, 100000),
		_campo("velocidad", "Velocidad", "decimal", Callable(), 0.0, 30.0),
		_campo("vision", "Distancia a la que te ve", "decimal", Callable(), 0.0, 100.0),
		_campo("experiencia", "Experiencia que da", "entero", Callable(), 0, 100000),
		_campo("reaparicion", "Reaparece a los (segundos)", "decimal", Callable(), 0.0, 3600.0),
		_campo("botin", "Botín: objeto", "opcion", _ids_objetos_o_nada, 0, 0,
			func(e: Dictionary) -> Variant: return _primer_botin(e)[0],
			func(e: Dictionary, v: Variant) -> Dictionary: return _poner_botin(e, v, -1.0)),
		_campo("probabilidad", "Botín: probabilidad (0 a 1)", "decimal", Callable(), 0.0, 1.0,
			func(e: Dictionary) -> Variant: return _primer_botin(e)[1],
			func(e: Dictionary, v: Variant) -> Dictionary: return _poner_botin(e, "", float(v))),
	], "Los enemigos se colocan con la herramienta «Enemigo».")
	_crear_coleccion("tipos_entidad", "Entidades", false, [
		_campo("nombre", "Nombre", "texto"),
		_campo("forma", "Cómo se ve", "opcion", func() -> Array: return [SIN_MODELO, "caja", "esfera", "cilindro"], 0, 0,
			func(e: Dictionary) -> Variant: return _comp(e, "modelo").get("forma", SIN_MODELO if not _comp(e, "modelo").has("recurso") else "(modelo 3D)"),
			_poner_forma),
		_campo("tamano", "Tamaño (ancho, alto, fondo)", "texto", Callable(), 0, 0,
			func(e: Dictionary) -> Variant: return _v3_texto(_comp(e, "modelo").get("tamano", [1, 1, 1])),
			func(e: Dictionary, v: Variant) -> Dictionary: return _en_modelo(e, "tamano", _texto_v3(v) if _texto_v3(v) != [1.0, 1.0, 1.0] else null)),
		_campo("color", "Color", "color", Callable(), 0, 0,
			func(e: Dictionary) -> Variant: return _comp(e, "modelo").get("color", "#cccccc"),
			func(e: Dictionary, v: Variant) -> Dictionary: return _en_modelo(e, "color", v)),
		_campo("brillo", "Brilla", "si", Callable(), 0, 0,
			func(e: Dictionary) -> Variant: return _comp(e, "modelo").get("brillo", false),
			func(e: Dictionary, v: Variant) -> Dictionary: return _en_modelo(e, "brillo", true if v else null)),
		_campo("solida", "Sólida (no se atraviesa)", "si", Callable(), 0, 0,
			func(e: Dictionary) -> Variant: return _comps(e).has("colision") and _comp(e, "colision").get("solida", true) != false,
			func(e: Dictionary, v: Variant) -> Dictionary: return _poner_comp(e, "colision", {} if v and _comps(e).has("modelo") else null)),
		_campo("vida", "Vida (0 = no se rompe)", "entero", Callable(), 0, 100000,
			func(e: Dictionary) -> Variant: return _comp(e, "vida").get("max", 0),
			func(e: Dictionary, v: Variant) -> Dictionary: return _poner_comp(e, "vida", _con(_comp(e, "vida"), "max", int(v)) if int(v) > 0 else null)),
		_campo("experiencia", "Experiencia al romperla", "entero", Callable(), 0, 100000,
			func(e: Dictionary) -> Variant: return _comp(e, "vida").get("experiencia", 0),
			func(e: Dictionary, v: Variant) -> Dictionary: return _en(e, "vida", "experiencia", int(v) if int(v) > 0 else null)),
		_campo("suelta", "Al romperla suelta", "opcion", _ids_objetos_o_nada, 0, 0,
			func(e: Dictionary) -> Variant: return str(_comp(e, "vida").get("soltar", [{}])[0].get("objeto", "(ninguno)")) if not _comp(e, "vida").get("soltar", []).is_empty() else "(ninguno)",
			func(e: Dictionary, v: Variant) -> Dictionary: return _en(e, "vida", "soltar", [{"objeto": v, "probabilidad": 1}] if v != "(ninguno)" else null)),
		_campo("recoger", "Se recoge como (al tocarla)", "opcion", func() -> Array: return [NO_SE_RECOGE] + _catalogo(), 0, 0,
			func(e: Dictionary) -> Variant: return _comp(e, "recogible").get("objeto", NO_SE_RECOGE),
			func(e: Dictionary, v: Variant) -> Dictionary: return _poner_comp(e, "recogible", _con(_comp(e, "recogible"), "objeto", v) if v != NO_SE_RECOGE else null)),
		_campo("cantidad", "Cuántos da al recogerla", "entero", Callable(), 1, 99,
			func(e: Dictionary) -> Variant: return _comp(e, "recogible").get("cantidad", 1),
			func(e: Dictionary, v: Variant) -> Dictionary: return _en(e, "recogible", "cantidad", int(v) if int(v) > 1 else null)),
		_campo("reaparecer", "Vuelve a los (segundos; -1 = nunca)", "decimal", Callable(), -1.0, 3600.0,
			func(e: Dictionary) -> Variant: return _comp(e, "vida").get("reaparecer", _comp(e, "recogible").get("reaparecer", -1)),
			func(e: Dictionary, v: Variant) -> Dictionary: return _en(_en(e, "vida", "reaparecer", v if v >= 0.0 else null), "recogible", "reaparecer", v if v >= 0.0 else null)),
		_campo("movimiento", "Movimiento (solo se ve)", "opcion", func() -> Array: return ["(quieta)", "girar", "flotar"], 0, 0,
			func(e: Dictionary) -> Variant: return _comp(e, "movimiento").get("tipo", "(quieta)"),
			func(e: Dictionary, v: Variant) -> Dictionary: return _poner_comp(e, "movimiento", _con(_comp(e, "movimiento"), "tipo", v) if v != "(quieta)" else null)),
		_campo("velocidad", "Velocidad del movimiento", "decimal", Callable(), 0.0, 20.0,
			func(e: Dictionary) -> Variant: return _comp(e, "movimiento").get("velocidad", 1.0),
			func(e: Dictionary, v: Variant) -> Dictionary: return _en(e, "movimiento", "velocidad", v if v != 1.0 else null)),
		_campo("letrero", "Letrero encima (vacío = ninguno)", "texto", Callable(), 0, 0,
			func(e: Dictionary) -> Variant: return _comp(e, "etiqueta").get("texto", ""),
			func(e: Dictionary, v: Variant) -> Dictionary: return _poner_comp(e, "etiqueta", _con(_comp(e, "etiqueta"), "texto", v) if str(v) != "" else null)),
		_campo("distancia", "Se ve desde (metros; 0 = desde todo el mundo; -1 = lo normal)", "decimal", Callable(), -1.0, 1000.0,
			func(e: Dictionary) -> Variant: return _comp(e, "red").get("distancia", -1),
			func(e: Dictionary, v: Variant) -> Dictionary: return _poner_comp(e, "red", {"distancia": v} if v >= 0.0 else null)),
		# Física, sensor y vehículo (especificacion/fisica.md).
		_campo("fisica", "Se mueve con física", "opcion", func() -> Array: return [SIN_FISICA, "rigido", "proyectil"], 0, 0,
			func(e: Dictionary) -> Variant: return str(_comp(e, "fisica").get("tipo", "rigido")) if _comps(e).has("fisica") else SIN_FISICA,
			_poner_fisica),
		_campo_fisica("gravedad", "Física: gravedad (1 = normal)", 0.0, 5.0),
		_campo_fisica("rebote", "Física: rebote (0 a 1)", 0.0, 1.0),
		_campo_fisica("friccion", "Física: roce con el suelo (0 a 1)", 0.0, 1.0),
		_campo_fisica("vida_s", "Física: desaparece a los (segundos; 0 = nunca)", 0.0, 3600.0),
		_campo("velocidad_salida", "Física: velocidad de salida (x, y, z)", "texto", Callable(), 0, 0,
			func(e: Dictionary) -> Variant: return _v3_texto(_comp(e, "fisica").get("velocidad", [0, 0, 0])),
			func(e: Dictionary, v: Variant) -> Dictionary: return _en(e, "fisica", "velocidad", _texto_v3(v) if _texto_v3(v) != [0.0, 0.0, 0.0] else null)),
		_campo("empujable", "Física: los jugadores la empujan", "si", Callable(), 0, 0,
			func(e: Dictionary) -> Variant: return bool(_comp(e, "fisica").get("empujable", str(_comp(e, "fisica").get("tipo", "rigido")) == "rigido")),
			func(e: Dictionary, v: Variant) -> Dictionary: return _en(e, "fisica", "empujable", null if bool(v) == (str(_comp(e, "fisica").get("tipo", "rigido")) == "rigido") else bool(v))),
		_campo("sensor", "Sensor: radio (0 = sin sensor; avisa al entrar y salir)", "decimal", Callable(), 0.0, 50.0,
			func(e: Dictionary) -> Variant: return _comp(e, "sensor").get("radio", 0.0),
			func(e: Dictionary, v: Variant) -> Dictionary: return _poner_comp(e, "sensor", {"radio": maxf(0.5, v)} if v > 0.0 else null)),
		_campo("vehiculo", "Es un vehículo (E para subir y bajar)", "si", Callable(), 0, 0,
			func(e: Dictionary) -> Variant: return _comps(e).has("vehiculo"),
			func(e: Dictionary, v: Variant) -> Dictionary: return _poner_comp(e, "vehiculo", _comp(e, "vehiculo") if v else null)),
		_campo("vehiculo_velocidad", "Vehículo: velocidad", "decimal", Callable(), 1.0, 40.0,
			func(e: Dictionary) -> Variant: return _comp(e, "vehiculo").get("velocidad", 10.0),
			func(e: Dictionary, v: Variant) -> Dictionary: return _en(e, "vehiculo", "velocidad", v if v != 10.0 else null)),
		# Código por entidad (especificacion/codigo.md): uno por suceso; vacío = no reacciona.
		_campo_codigo("usar", "Código al usarla (el jugador pulsa E cerca)"),
		_campo_codigo("tocar", "Código al tocarla"),
		_campo_codigo("danio", "Código al recibir un golpe (danio_recibido = cuánto)"),
		_campo_codigo("tecla", "Código al pulsar una tecla de acción cerca (tecla = 1 a 4; Z, X, C, V)"),
		_campo_codigo("entrar", "Código cuando un jugador entra en su sensor"),
		_campo_codigo("salir", "Código cuando un jugador sale de su sensor"),
		_campo_codigo("chocar", "Código al chocar (física; choque_fuerza = qué tan fuerte)"),
		_campo_codigo("subir", "Código cuando alguien se sube (vehículo)"),
		_campo_codigo("bajar", "Código cuando alguien se baja (vehículo)"),
		_campo_codigo("cada", "Código cada cierto tiempo"),
		_campo("cada_segundos", "Cada cuántos segundos", "decimal", Callable(), 1.0, 3600.0,
			func(e: Dictionary) -> Variant: return float(_codigo_de(e).get("cada", {}).get("segundos", 5.0)) if _codigo_de(e).get("cada") is Dictionary else 5.0,
			func(e: Dictionary, v: Variant) -> Dictionary: return _poner_segundos_cada(e, v)),
	], "Tipos de cosas de tu juego, armados con componentes: cómo se ven, si chocan, si se rompen, si se recogen, si se mueven con física, si avisan cuando alguien se acerca, si son vehículos, y con código que reacciona cuando las usan, las tocan, las golpean, chocan, pulsan una tecla o pasa el tiempo. «Ensayar el código» lo corre aquí mismo, sin abrir el juego, y muestra paso a paso lo que haría. Ponlas en el mundo con la herramienta «Entidad» (tecla 0); cada una puede cambiar su letrero y su color en el Inspector.")
	var revisar := Button.new()
	revisar.text = "Revisar el código"
	revisar.tooltip_text = "Comprueba el código de este tipo sin guardarlo (el error se marca en rojo)."
	revisar.pressed.connect(func() -> void: revisar_codigo_entidad())
	var formulario_entidades: VBoxContainer = _secciones["tipos_entidad"]["formulario"]
	formulario_entidades.add_child(revisar)
	formulario_entidades.move_child(revisar, formulario_entidades.get_child_count() - 2)
	var como_pieza := Button.new()
	como_pieza.text = "Guardar como pieza"
	como_pieza.tooltip_text = "Guarda este tipo (y lo que usa: objetos, variables, modelos, wasm) en la Biblioteca, «Mis piezas», para usarlo en otros mundos o compartirlo."
	como_pieza.pressed.connect(func() -> void: guardar_como_pieza())
	formulario_entidades.add_child(como_pieza)
	formulario_entidades.move_child(como_pieza, formulario_entidades.get_child_count() - 2)
	_crear_ensayo(formulario_entidades)
	_crear_tipo_juego()
	_crear_reglas()
	_logica = load("res://editor/logica_bloques.gd").new()
	_logica.panel = self
	_pestanas.add_child(_logica)
	_crear_eventos()
	_crear_coleccion("zonas", "Zonas", false, [
		_campo("centro", "Centro (x, y, z)", "texto", Callable(), 0, 0,
			func(e: Dictionary) -> Variant: return _v3_texto(e.get("centro", [0, 0, 0])),
			func(e: Dictionary, v: Variant) -> Dictionary: e["centro"] = _texto_v3(v); return e),
		_campo("radio", "Radio", "decimal", Callable(), 0.1, 500.0),
		_campo("alto", "Alto", "decimal", Callable(), 0.0, 500.0),
	], "Zonas para los eventos «entrar_zona» y «salir_zona». Mira la posición del cursor abajo a la izquierda del editor.")
	_crear_coleccion("variables", "Variables", false, [
		_campo("valor", "Valor inicial", "decimal", Callable(), -1.0e9, 1.0e9,
			func(e: Variant) -> Variant: return float(e) if (e is float or e is int) else 0.0,
			func(_e: Variant, v: Variant) -> Variant: return float(v)),
	], "Variables del mundo para los eventos (por ejemplo, cuántas puertas se abrieron).")
	refrescar()


# =============================================================================
# Colecciones genéricas (una lista y un formulario)
# =============================================================================

func _campo(id: String, etiqueta: String, tipo: String, opciones := Callable(), minimo := 0.0, maximo := 0.0,
		leer := Callable(), escribir := Callable()) -> Dictionary:
	return {"id": id, "etiqueta": etiqueta, "tipo": tipo, "opciones": opciones, "min": minimo, "max": maximo,
		"leer": leer, "escribir": escribir}


func _crear_coleccion(clave: String, titulo: String, es_lista: bool, campos: Array, ayuda := "") -> void:
	var fila := HSplitContainer.new()
	fila.name = titulo
	_pestanas.add_child(fila)
	var izquierda := VBoxContainer.new()
	izquierda.custom_minimum_size.x = 200
	fila.add_child(izquierda)
	var lista := ItemList.new()
	lista.size_flags_vertical = Control.SIZE_EXPAND_FILL
	izquierda.add_child(lista)
	var botones := HBoxContainer.new()
	izquierda.add_child(botones)
	var nuevo := Button.new()
	nuevo.text = "Nuevo"
	nuevo.visible = clave != "npcs"
	botones.add_child(nuevo)
	var borrar := Button.new()
	borrar.text = "Borrar"
	botones.add_child(borrar)

	var desplazar := ScrollContainer.new()
	desplazar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	desplazar.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	fila.add_child(desplazar)
	var formulario := VBoxContainer.new()
	formulario.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	desplazar.add_child(formulario)
	if ayuda != "":
		var texto_ayuda := Label.new()
		texto_ayuda.text = ayuda
		texto_ayuda.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		texto_ayuda.modulate = Color(1, 1, 1, 0.7)
		formulario.add_child(texto_ayuda)
	for c in campos:
		var etiqueta := Label.new()
		etiqueta.text = c["etiqueta"]
		formulario.add_child(etiqueta)
		c["control"] = _crear_control(c)
		formulario.add_child(c["control"])
	var guardar := Button.new()
	guardar.text = "Guardar cambios"
	formulario.add_child(guardar)

	var s := {"lista": lista, "campos": campos, "claves": [], "es_lista": es_lista, "formulario": formulario}
	_secciones[clave] = s
	if clave == "misiones":
		# Al cambiar el tipo, los objetivos posibles cambian al momento (enemigos u objetos).
		var tipo: OptionButton = campos[2]["control"]
		var objetivo: Dictionary = campos[3]
		tipo.item_selected.connect(func(i: int) -> void:
			_poner_valor({"tipo": "opcion", "control": objetivo["control"],
				"opciones": func() -> Array: return _objetivos(tipo.get_item_text(i))}, ""))
	lista.item_selected.connect(func(_i: int) -> void: _mostrar(clave))
	guardar.pressed.connect(func() -> void: guardar_entrada(clave))
	borrar.pressed.connect(func() -> void: borrar_entrada(clave))
	nuevo.pressed.connect(func() -> void: nueva_entrada(clave))


func _crear_control(c: Dictionary) -> Control:
	match c["tipo"]:
		"texto":
			return LineEdit.new()
		"largo", "lineas":
			var t := TextEdit.new()
			t.custom_minimum_size.y = 70
			t.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
			return t
		"entero", "decimal":
			var n := SpinBox.new()
			n.min_value = c["min"]
			n.max_value = c["max"]
			n.step = 1.0 if c["tipo"] == "entero" else 0.05
			n.allow_greater = false
			return n
		"opcion":
			return OptionButton.new()
		"color":
			var b := ColorPickerButton.new()
			b.edit_alpha = false
			b.custom_minimum_size = Vector2(60, 26)
			return b
		"si":
			return CheckBox.new()
		"varias":
			return VBoxContainer.new()
		"codigo":
			return load("res://editor/logica_bloques.gd").editor_de_codigo()
	return Label.new()


## Vuelve a leer el mundo (tras abrir uno, o cuando otro creador cambia algo).
func refrescar() -> void:
	if editor == null or _pestanas == null:
		return
	for clave in _secciones:
		var s: Dictionary = _secciones[clave]
		var lista: ItemList = s["lista"]
		var antes: Variant = _seleccion(clave)
		lista.clear()
		s["claves"] = []
		var valor: Variant = editor.datos.get(clave, [] if s["es_lista"] else {})
		if s["es_lista"]:
			for i in (valor as Array).size():
				var e: Variant = valor[i]
				s["claves"].append(i)
				lista.add_item(str(e.get("nombre", e.get("id", "?"))) if e is Dictionary else "?")
		else:
			for id in (valor as Dictionary):
				s["claves"].append(id)
				var e: Variant = valor[id]
				var nombre := str(e.get("nombre", id)) if e is Dictionary else "%s = %s" % [id, e]
				lista.add_item(nombre if nombre == id else "%s (%s)" % [nombre, id])
		var i: int = s["claves"].find(antes)
		if i >= 0:
			lista.select(i)
		_mostrar(clave)
	_mostrar_reglas()
	_mostrar_tipo_juego()
	if _logica:
		_logica.cargar(editor.datos.get("eventos", []))
	_refrescar_eventos()


func _seleccion(clave: String) -> Variant:
	var s: Dictionary = _secciones[clave]
	var elegidos: PackedInt32Array = (s["lista"] as ItemList).get_selected_items()
	return s["claves"][elegidos[0]] if not elegidos.is_empty() and elegidos[0] < s["claves"].size() else null


func _entrada(clave: String) -> Variant:
	var id: Variant = _seleccion(clave)
	if id == null:
		return null
	var valor: Variant = editor.datos.get(clave)
	if valor is Array:
		return valor[id] if id < valor.size() else null
	return valor.get(id) if valor is Dictionary else null


func _mostrar(clave: String) -> void:
	var s: Dictionary = _secciones[clave]
	var e: Variant = _entrada(clave)
	s["formulario"].modulate.a = 1.0 if e != null else 0.5
	for c in s["campos"]:
		var v: Variant = null
		if e != null:
			v = c["leer"].call(e) if c["leer"].is_valid() else (e.get(c["id"]) if e is Dictionary else null)
		_poner_valor(c, v)


func _poner_valor(c: Dictionary, v: Variant) -> void:
	var control: Control = c["control"]
	match c["tipo"]:
		"texto":
			(control as LineEdit).text = str(v) if v != null else ""
		"largo", "codigo":
			(control as TextEdit).text = str(v) if v != null else ""
			if c["tipo"] == "codigo":
				for l in (control as TextEdit).get_line_count():
					(control as TextEdit).set_line_background_color(l, Color(0, 0, 0, 0))
		"lineas":
			(control as TextEdit).text = "\n".join(PackedStringArray(v)) if v is Array else ""
		"entero", "decimal":
			(control as SpinBox).value = float(v) if (v is float or v is int) else 0.0
		"color":
			(control as ColorPickerButton).color = Color.from_string(str(v), Color.WHITE) if v is String else Color.WHITE
		"si":
			(control as CheckBox).button_pressed = v == true
		"opcion":
			var boton := control as OptionButton
			boton.clear()
			var opciones: Array = c["opciones"].call() if c["opciones"].is_valid() else []
			for o in opciones:
				boton.add_item(str(o))
			var i := opciones.find(str(v) if v != null else "")
			if i < 0 and v != null and str(v) != "":
				boton.add_item(str(v))  # un valor que ya no está en la lista: se conserva
				i = boton.item_count - 1
			boton.select(maxi(i, 0) if boton.item_count > 0 else -1)
		"varias":
			for hijo in control.get_children():
				hijo.queue_free()
			var marcadas: Array = v if v is Array else []
			for o in (c["opciones"].call() if c["opciones"].is_valid() else []):
				var caja := CheckBox.new()
				caja.text = str(o)
				caja.button_pressed = marcadas.has(o)
				control.add_child(caja)


func _leer_valor(c: Dictionary) -> Variant:
	var control: Control = c["control"]
	match c["tipo"]:
		"texto":
			return (control as LineEdit).text.strip_edges()
		"largo":
			return (control as TextEdit).text.strip_edges()
		"codigo":
			return (control as TextEdit).text.strip_edges(false, true)
		"lineas":
			var lineas := []
			for l in (control as TextEdit).text.split("\n"):
				if l.strip_edges() != "":
					lineas.append(l.strip_edges())
			return lineas
		"entero":
			return int((control as SpinBox).value)
		"decimal":
			return snappedf((control as SpinBox).value, 0.001)
		"color":
			return "#" + (control as ColorPickerButton).color.to_html(false)
		"si":
			return (control as CheckBox).button_pressed
		"opcion":
			var boton := control as OptionButton
			return boton.get_item_text(boton.selected) if boton.selected >= 0 else ""
		"varias":
			var marcadas := []
			for caja in control.get_children():
				if caja is CheckBox and caja.button_pressed and not caja.is_queued_for_deletion():
					marcadas.append(caja.text)
			return marcadas
	return null


## Guarda lo que hay en el formulario en la entrada elegida.
func guardar_entrada(clave: String) -> bool:
	var s: Dictionary = _secciones[clave]
	var id: Variant = _seleccion(clave)
	var e: Variant = _entrada(clave)
	if e == null:
		return _aviso("Elige primero un elemento de la lista (o crea uno con «Nuevo»).")
	e = _leer_formulario(clave, e)
	var valor: Variant = editor.datos.get(clave, [] if s["es_lista"] else {})
	valor = valor.duplicate(true)
	valor[id] = e
	var ok := _poner(clave, valor, "Guardado.")
	if clave == "tipos_entidad":
		_marcar_error_codigo("" if ok else str(editor.ultimo_error))
	return ok


## Revisa el código del tipo de entidad elegido tal como está en el formulario, sin guardarlo.
## Devuelve "" si el mundo quedaría bien, o el problema (y marca en rojo su línea).
func revisar_codigo_entidad() -> String:
	var id: Variant = _seleccion("tipos_entidad")
	var e: Variant = _entrada("tipos_entidad")
	if e == null:
		_aviso("Elige primero un tipo de entidad.")
		return "no hay un tipo elegido"
	var datos: Dictionary = editor.datos.duplicate(true)
	var tipos: Dictionary = datos.get("tipos_entidad", {})
	tipos[id] = _leer_formulario("tipos_entidad", e)
	datos["tipos_entidad"] = tipos
	var error := Mundo.validar(datos)
	_marcar_error_codigo(error)
	_aviso("El código está bien (aún no se guardó: pulsa «Guardar cambios»)." if error == "" else "Hay un problema: " + error, error == "")
	return error


## Marca en rojo la línea del error en el código del suceso que falló.
##   error: "… el tipo de entidad 'x', código 'usar', línea 3: …"
func _marcar_error_codigo(error: String) -> void:
	var m := RegEx.create_from_string("el tipo de entidad '([^']*)', código '([a-z]+)', línea (\\d+)").search(error)
	for c in _secciones["tipos_entidad"]["campos"]:
		if c["tipo"] != "codigo":
			continue
		var ed: CodeEdit = c["control"]
		for l in ed.get_line_count():
			ed.set_line_background_color(l, Color(0, 0, 0, 0))
		if m and m.get_string(1) == str(_seleccion("tipos_entidad")) and c["id"] == "codigo_" + m.get_string(2):
			var linea := int(m.get_string(3)) - 1
			if linea >= 0 and linea < ed.get_line_count():
				ed.set_line_background_color(linea, Color(0.8, 0.15, 0.1, 0.45))
				ed.set_caret_line(linea)


## La entrada `e` con lo que dice el formulario.
func _leer_formulario(clave: String, e: Variant) -> Variant:
	var s: Dictionary = _secciones[clave]
	e = e.duplicate(true) if e is Dictionary else e
	for c in s["campos"]:
		var v: Variant = _leer_valor(c)
		if c["escribir"].is_valid():
			e = c["escribir"].call(e, v)
		elif e is Dictionary:
			if (v is String and v == "") or (v is Array and v.is_empty() and c["tipo"] != "varias"):
				e.erase(c["id"])
			elif c["tipo"] == "si" and v == false:
				e.erase(c["id"])
			else:
				e[c["id"]] = v
	return e


func borrar_entrada(clave: String) -> bool:
	var s: Dictionary = _secciones[clave]
	var id: Variant = _seleccion(clave)
	if id == null:
		return _aviso("Elige primero qué borrar.")
	var valor: Variant = editor.datos.get(clave).duplicate(true)
	if s["es_lista"]:
		valor.remove_at(id)
	else:
		valor.erase(id)
	return _poner(clave, valor if not valor.is_empty() else null, "Borrado.")


## Crea una entrada nueva con valores de partida (para editarla después).
func nueva_entrada(clave: String) -> bool:
	var valor: Dictionary = editor.datos.get(clave, {}).duplicate(true)
	var base := {"misiones": "mision", "objetos": "objeto", "tipos_enemigo": "enemigo", "zonas": "zona", "variables": "variable",
		"tipos_entidad": "entidad"}
	var id := _id_libre(valor, str(base.get(clave, "nuevo")))
	match clave:
		"misiones":
			var objetivos := _objetivos("derrotar")
			valor[id] = {"nombre": "Nueva misión", "tipo": "derrotar" if not objetivos.is_empty() else "recolectar",
				"objetivo": objetivos[0] if not objetivos.is_empty() else "pocion", "cantidad": 3,
				"descripcion": "", "recompensa": {"experiencia": 30}}
		"objetos":
			valor[id] = {"nombre": "Nuevo objeto", "tipo": "consumible", "cura": 30, "color": "#ffcc55"}
		"tipos_enemigo":
			valor[id] = {"nombre": "Nuevo enemigo", "color": "#cc4d4d", "tamano": 1.0, "vida": 30, "ataque": 5, "defensa": 0,
				"velocidad": 2.5, "vision": 9, "experiencia": 10, "reaparicion": 10}
		"zonas":
			var c: Variant = editor.posicion_cursor()
			valor[id] = {"centro": [snappedf(c.x, 0.5), snappedf(c.y, 0.5), snappedf(c.z, 0.5)] if c is Vector3 else [0, 0, 0], "radio": 3}
		"variables":
			valor[id] = 0
		"tipos_entidad":
			valor[id] = {"nombre": "Nueva entidad", "componentes": {
				"modelo": {"forma": "caja", "color": "#8a5a2b"}, "colision": {}}}
	if not _poner(clave, valor, "Creado «%s»: edítalo y pulsa «Guardar cambios»." % id):
		return false
	var s: Dictionary = _secciones[clave]
	var i: int = s["claves"].find(id)
	if i >= 0:
		(s["lista"] as ItemList).select(i)
		_mostrar(clave)
	return true


func _id_libre(existentes: Dictionary, base: String) -> String:
	var n := 1
	while existentes.has("%s_%d" % [base, n]):
		n += 1
	return "%s_%d" % [base, n]


func _poner(clave: String, valor: Variant, bien: String) -> bool:
	if editor.poner_seccion(clave, valor):
		refrescar()
		return _aviso(bien, true)
	return _aviso("No se aplicó: " + str(editor.ultimo_error))


func _aviso(texto: String, ok := false) -> bool:
	if _estado:
		_estado.text = texto
		_estado.modulate = Color("#9fffa0") if ok else Color("#ffb3a0")
	return ok


# =============================================================================
# Ayudas de las colecciones
# =============================================================================

func _catalogo() -> Array:
	var ids := ["pocion", "pocion_grande", "espada_madera", "espada_hierro", "armadura_cuero", "armadura_hierro"]
	for id in editor.datos.get("objetos", {}):
		if not ids.has(id):
			ids.append(id)
	return ids


func _ids_objetos_o_nada() -> Array:
	return ["(ninguno)"] + _catalogo()


func _objetivos(tipo: String) -> Array:
	return editor.datos.get("tipos_enemigo", {}).keys() if tipo == "derrotar" else _catalogo()


func _objetivos_mision() -> Array:
	var e: Variant = _entrada("misiones")
	return _objetivos(str(e.get("tipo", "derrotar")) if e is Dictionary else "derrotar")


func _ids_misiones() -> Array:
	return editor.datos.get("misiones", {}).keys()


func _tipos_objeto() -> Array:
	var ranuras: Array = editor.datos.get("reglas", {}).get("ranuras", ["arma", "armadura"])
	return ["consumible"] + ranuras


func _poner_recompensa(e: Dictionary, k: String, v: Variant) -> Dictionary:
	var r: Dictionary = e.get("recompensa", {})
	if int(v) > 0:
		r[k] = int(v)
	else:
		r.erase(k)
	e["recompensa"] = r
	return e


func _primer_objeto(e: Dictionary) -> Array:
	var objetos: Dictionary = e.get("recompensa", {}).get("objetos", {})
	for o in objetos:
		return [o, objetos[o]]
	return ["(ninguno)", 1]


## Objeto de premio: `objeto` (o "" para no tocarlo) y `cantidad` (o -1).
func _poner_premio(e: Dictionary, objeto: Variant, cantidad: int) -> Dictionary:
	var actual := _primer_objeto(e)
	var o := str(objeto) if str(objeto) != "" else str(actual[0])
	var c := cantidad if cantidad > 0 else int(actual[1])
	var r: Dictionary = e.get("recompensa", {})
	if o == "(ninguno)":
		r.erase("objetos")
	else:
		r["objetos"] = {o: c}
	e["recompensa"] = r
	return e


func _poner_bono(e: Dictionary, k: String, v: Variant) -> Dictionary:
	var b: Dictionary = e.get("bonos", {})
	if int(v) != 0:
		b[k] = int(v)
	else:
		b.erase(k)
	if b.is_empty():
		e.erase("bonos")
	else:
		e["bonos"] = b
	if e.get("tipo") != "consumible":
		e.erase("cura")
	return e


func _primer_botin(e: Dictionary) -> Array:
	var b: Array = e.get("botin", [])
	if not b.is_empty() and b[0] is Dictionary:
		return [str(b[0].get("objeto", "(ninguno)")), float(b[0].get("probabilidad", 1.0))]
	return ["(ninguno)", 0.3]


func _poner_botin(e: Dictionary, objeto: Variant, probabilidad: float) -> Dictionary:
	var actual := _primer_botin(e)
	var o := str(objeto) if str(objeto) != "" else str(actual[0])
	var p := probabilidad if probabilidad >= 0.0 else float(actual[1])
	if o == "(ninguno)":
		e.erase("botin")
	else:
		var resto: Array = e.get("botin", []).slice(1)
		e["botin"] = [{"objeto": o, "probabilidad": p}] + resto
	return e


## Guarda el tipo elegido (ya guardado en el mundo) como pieza de la Biblioteca. Devuelve la ruta, o "".
func guardar_como_pieza() -> String:
	var id: Variant = _seleccion("tipos_entidad")
	if id == null or not editor.datos.get("tipos_entidad", {}).has(id):
		_aviso("Elige un tipo de entidad (y guárdalo) antes de hacerlo pieza.")
		return ""
	var nombre := str(editor.datos["tipos_entidad"][id].get("nombre", id))
	var ruta: String = editor.guardar_pieza([id], {"nombre": nombre, "autor": editor._nombre_creador()})
	_aviso("Guardada en la Biblioteca, «Mis piezas»." if ruta != "" else "No se pudo: " + str(editor.ultimo_error), ruta != "")
	return ruta


# --- Ensayar el código de un tipo de entidad (depurador, S24) ------------------

var _ensayo_suceso: OptionButton
var _ensayo_valores: LineEdit
var _ensayo_resultado: TextEdit


func _crear_ensayo(formulario: VBoxContainer) -> void:
	var caja := VBoxContainer.new()
	caja.name = "Ensayo"
	var titulo := Label.new()
	titulo.text = "Ensayar el código (sin abrir el juego)"
	caja.add_child(titulo)
	var fila := HBoxContainer.new()
	caja.add_child(fila)
	_ensayo_suceso = OptionButton.new()
	for s in Eventos.SUCESOS:
		_ensayo_suceso.add_item(s)
	_ensayo_suceso.tooltip_text = "El suceso que quieres ensayar."
	fila.add_child(_ensayo_suceso)
	_ensayo_valores = LineEdit.new()
	_ensayo_valores.placeholder_text = "jugador.nivel = 5, objeto.llave = 1 (las que no pongas valen 0)"
	_ensayo_valores.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fila.add_child(_ensayo_valores)
	var boton := Button.new()
	boton.text = "Ensayar"
	boton.tooltip_text = "Corre el código como está en el formulario y muestra lo que haría, paso a paso. No cambia el mundo."
	boton.pressed.connect(func() -> void:
		ensayar_codigo_entidad(_ensayo_suceso.get_item_text(_ensayo_suceso.selected), _ensayo_valores.text))
	fila.add_child(boton)
	_ensayo_resultado = TextEdit.new()
	_ensayo_resultado.editable = false
	_ensayo_resultado.custom_minimum_size.y = 120
	caja.add_child(_ensayo_resultado)
	formulario.add_child(caja)
	formulario.move_child(caja, formulario.get_child_count() - 2)


## Corre el código de un suceso del tipo elegido, tal como está en el formulario (sin guardarlo), con los
## valores escritos («jugador.nivel = 5, objeto.llave = 1»). Muestra el resultado y lo devuelve
## ({ok, pasos, ...} de Eventos.ensayar, o {ok: false, motivo}).
func ensayar_codigo_entidad(suceso: String, valores_texto: String) -> Dictionary:
	var id: Variant = _seleccion("tipos_entidad")
	var e: Variant = _entrada("tipos_entidad")
	var r: Dictionary
	if e == null:
		r = {"ok": false, "motivo": "elige primero un tipo de entidad"}
	else:
		var valores := leer_valores_ensayo(valores_texto)
		if valores.has("_error"):
			r = {"ok": false, "motivo": valores["_error"]}
		else:
			var datos: Dictionary = editor.datos.duplicate(true)
			var tipos: Dictionary = datos.get("tipos_entidad", {})
			tipos[id] = _leer_formulario("tipos_entidad", e)
			datos["tipos_entidad"] = tipos
			r = Mundo.ensayar_codigo(datos, str(id), suceso, valores)
			if not r["ok"]:
				_marcar_error_codigo(r["motivo"])
	if _ensayo_resultado:
		_ensayo_resultado.text = texto_ensayo(r)
	return r


## «jugador.nivel = 5, objeto.llave = 1» -> {"jugador.nivel": 5.0, ...} (o {"_error": motivo}).
static func leer_valores_ensayo(texto: String) -> Dictionary:
	var valores := {}
	for parte in texto.split(",", false):
		var p := parte.strip_edges()
		if p == "":
			continue
		var trozos := p.split("=")
		if trozos.size() != 2 or not trozos[1].strip_edges().is_valid_float() or trozos[0].strip_edges() == "":
			return {"_error": "no entiendo «%s»: escribe nombre = número, separados por comas" % p}
		valores[trozos[0].strip_edges()] = trozos[1].strip_edges().to_float()
	return valores


static func texto_ensayo(r: Dictionary) -> String:
	if not r["ok"]:
		return "No se pudo ensayar: " + str(r["motivo"])
	var lineas: Array[String] = []
	if r["pasos"].is_empty():
		lineas.append("(no hizo nada)")
	for i in r["pasos"].size():
		lineas.append("%d. %s" % [i + 1, r["pasos"][i]])
	if not r["locales"].is_empty():
		var locales: Array[String] = []
		for k in r["locales"]:
			locales.append("%s = %s" % [k, Eventos._bonito(r["locales"][k])])
		lineas.append("Variables locales al final: " + ", ".join(locales))
	lineas.append("Terminó." if r["final"] == "fin" else "Se cortó antes de terminar.")
	return "\n".join(lineas)


# --- Componentes de un tipo de entidad (pestaña «Entidades») -------------------

## Un campo de la física; solo se escribe si difiere de lo de siempre (y si la entidad tiene física).
func _campo_fisica(campo: String, etiqueta: String, minimo: float, maximo: float) -> Dictionary:
	return _campo("fisica_" + campo, etiqueta, "decimal", Callable(), minimo, maximo,
		func(e: Dictionary) -> Variant: return float(_comp(e, "fisica").get(campo, _fisica_por_defecto(e, campo))),
		func(e: Dictionary, v: Variant) -> Dictionary: return _en(e, "fisica", campo, null if is_equal_approx(float(v), _fisica_por_defecto(e, campo)) else v))


static func _fisica_por_defecto(e: Dictionary, campo: String) -> float:
	var proyectil := str(_comp(e, "fisica").get("tipo", "rigido")) == "proyectil"
	match campo:
		"gravedad": return 1.0
		"rebote": return 0.0 if proyectil else 0.3
		"friccion": return 0.5
		"vida_s": return 10.0 if proyectil else 0.0
	return 0.0


## Con física, la entidad no puede ser «sólida» (choca con su propio cuerpo).
func _poner_fisica(e: Dictionary, v: Variant) -> Dictionary:
	if v == SIN_FISICA:
		return _poner_comp(e, "fisica", null)
	var f := _comp(e, "fisica")
	if v == "rigido":
		f.erase("tipo")
	else:
		f["tipo"] = v
	_poner_comp(e, "colision", null)
	return _poner_comp(e, "fisica", f)


## Un campo con el código de un suceso de un tipo de entidad (`codigo.<suceso>`).
func _campo_codigo(suceso: String, etiqueta: String) -> Dictionary:
	return _campo("codigo_" + suceso, etiqueta, "codigo", Callable(), 0, 0,
		func(e: Dictionary) -> Variant:
			var v: Variant = _codigo_de(e).get(suceso, "")
			return str(v.get("codigo", "")) if v is Dictionary else str(v),
		func(e: Dictionary, v: Variant) -> Dictionary: return _poner_codigo(e, suceso, str(v)))


static func _codigo_de(e: Dictionary) -> Dictionary:
	return e["codigo"] if e.get("codigo") is Dictionary else {}


static func _poner_codigo(e: Dictionary, suceso: String, texto: String) -> Dictionary:
	var codigo := _codigo_de(e).duplicate(true)
	if texto.strip_edges() == "":
		codigo.erase(suceso)
	elif suceso == "cada":
		var antes: Variant = codigo.get("cada")
		codigo["cada"] = {"segundos": antes.get("segundos", 5) if antes is Dictionary else 5, "codigo": texto}
	else:
		codigo[suceso] = texto
	if codigo.is_empty():
		e.erase("codigo")
	else:
		e["codigo"] = codigo
	return e


static func _poner_segundos_cada(e: Dictionary, segundos: Variant) -> Dictionary:
	var codigo := _codigo_de(e)
	if codigo.get("cada") is Dictionary:
		codigo = codigo.duplicate(true)
		codigo["cada"]["segundos"] = segundos
		e["codigo"] = codigo
	return e


static func _comps(e: Dictionary) -> Dictionary:
	return e["componentes"] if e.get("componentes") is Dictionary else {}


static func _comp(e: Dictionary, c: String) -> Dictionary:
	var v: Variant = _comps(e).get(c)
	return v if v is Dictionary else {}


## Pone (o quita, con null) un componente entero.
static func _poner_comp(e: Dictionary, c: String, valor: Variant) -> Dictionary:
	var comps := _comps(e)
	if valor == null:
		comps.erase(c)
	else:
		comps[c] = valor
	e["componentes"] = comps
	return e


## Pone (o quita, con null) un campo de un componente que ya está (si no está, no hace nada).
static func _en(e: Dictionary, c: String, campo: String, valor: Variant) -> Dictionary:
	if not _comps(e).has(c):
		return e
	var p := _comp(e, c)
	if valor == null:
		p.erase(campo)
	else:
		p[campo] = valor
	return _poner_comp(e, c, p)


static func _en_modelo(e: Dictionary, campo: String, valor: Variant) -> Dictionary:
	return _en(e, "modelo", campo, valor)


static func _con(d: Dictionary, campo: String, valor: Variant) -> Dictionary:
	var r := d.duplicate(true)
	r[campo] = valor
	return r


## La forma: sin modelo, la entidad es invisible (y no puede chocar).
func _poner_forma(e: Dictionary, v: Variant) -> Dictionary:
	if v == "(modelo 3D)":
		return e   # un modelo de los recursos del mundo: se queda como está
	if v == SIN_MODELO:
		_poner_comp(e, "colision", null)
		return _poner_comp(e, "modelo", null)
	var m := _comp(e, "modelo")
	m.erase("recurso")
	m.erase("escala")
	m["forma"] = v
	return _poner_comp(e, "modelo", m)


## Muestra una pestaña por su nombre («Entidades», «Misiones»...).
func mostrar_pestana(nombre: String) -> void:
	for i in _pestanas.get_tab_count():
		if _pestanas.get_tab_title(i) == nombre:
			_pestanas.current_tab = i


static func _v3_texto(v: Variant) -> String:
	return "%s, %s, %s" % [v[0], v[1], v[2]] if v is Array and v.size() == 3 else "0, 0, 0"


static func _texto_v3(t: Variant) -> Array:
	var partes := str(t).replace(";", ",").split(",")
	if partes.size() != 3:
		return [0, 0, 0]
	return [float(partes[0]), float(partes[1]), float(partes[2])]


# =============================================================================
# Reglas
# =============================================================================

func _crear_reglas() -> void:
	var desplazar := ScrollContainer.new()
	desplazar.name = "Reglas"
	desplazar.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_pestanas.add_child(desplazar)
	var caja := VBoxContainer.new()
	caja.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	desplazar.add_child(caja)
	var ayuda := Label.new()
	ayuda.text = "Las reglas del juego en este mundo. Las estadísticas crecen con el nivel: base + (nivel − 1) × por nivel."
	ayuda.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ayuda.modulate = Color(1, 1, 1, 0.7)
	caja.add_child(ayuda)
	var rejilla := GridContainer.new()
	rejilla.columns = 3
	caja.add_child(rejilla)
	for t in ["", "Base", "Por nivel"]:
		var l := Label.new()
		l.text = t
		rejilla.add_child(l)
	for est in ["vida", "ataque", "defensa"]:
		var l := Label.new()
		l.text = est.capitalize()
		rejilla.add_child(l)
		for parte in ["base", "por_nivel"]:
			var n := SpinBox.new()
			n.min_value = 0
			n.max_value = 1000000
			rejilla.add_child(n)
			_reglas["%s.%s" % [est, parte]] = n
	for par in [["movimiento.velocidad", "Velocidad al caminar", 0.5, 50.0], ["movimiento.salto", "Fuerza del salto", 0.0, 50.0],
			["ataque_basico.alcance", "Alcance del ataque", 0.5, 20.0], ["ataque_basico.espera", "Espera entre ataques (s)", 0.1, 10.0]]:
		var l := Label.new()
		l.text = par[1]
		caja.add_child(l)
		var n := SpinBox.new()
		n.min_value = par[2]
		n.max_value = par[3]
		n.step = 0.1
		caja.add_child(n)
		_reglas[par[0]] = n
	for par in [["formulas.danio", "Fórmula del daño (atacante.ataque, objetivo.defensa, aleatorio(a, b)...)"],
			["formulas.experiencia_para_subir", "Experiencia para subir de nivel (con «nivel»)"]]:
		var l := Label.new()
		l.text = par[1]
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		caja.add_child(l)
		var t := LineEdit.new()
		caja.add_child(t)
		_reglas[par[0]] = t
	var guardar := Button.new()
	guardar.text = "Guardar reglas"
	guardar.pressed.connect(guardar_reglas)
	caja.add_child(guardar)


# =============================================================================
# Tipo de juego: vista, cámara, mapa, modo, física y luz (core/tipo_juego.gd)
# =============================================================================

var _juego := {}   # clave -> control
var _logica: Control   # editor/logica_bloques.gd: los eventos con bloques


func _crear_tipo_juego() -> void:
	var desplazar := ScrollContainer.new()
	desplazar.name = "Tipo de juego"
	desplazar.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_pestanas.add_child(desplazar)
	_pestanas.move_child(desplazar, 0)
	var caja := VBoxContainer.new()
	caja.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	desplazar.add_child(caja)
	var ayuda := Label.new()
	ayuda.text = "Qué clase de juego es este mundo. Se aplica a todos los que entren, en cualquiera de los dos servidores."
	ayuda.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ayuda.modulate = Color(1, 1, 1, 0.7)
	caja.add_child(ayuda)
	var rejilla := GridContainer.new()
	rejilla.columns = 2
	caja.add_child(rejilla)
	var fila := func(texto: String, control: Control) -> void:
		var l := Label.new()
		l.text = texto
		rejilla.add_child(l)
		control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		rejilla.add_child(control)
	for par in [["vista", "Vista", TipoJuego.VISTAS], ["camara", "Cámara", TipoJuego.CAMARAS],
			["mapa", "Mapa", TipoJuego.MAPAS], ["modo", "Modo", TipoJuego.MODOS], ["dibujo", "Dibujo", TipoJuego.DIBUJOS]]:
		var o := OptionButton.new()
		for v in par[2]:
			o.add_item(str(TipoJuego.NOMBRES.get(v, v)))
			o.set_item_metadata(o.item_count - 1, v)
		fila.call(par[1], o)
		_juego[par[0]] = o
	for par in [["ancho", "Ancho del mapa (m)", 4.0, 4000.0, 1.0], ["largo", "Largo del mapa (m)", 4.0, 4000.0, 1.0],
			["max_jugadores", "Máximo de jugadores", 1.0, 500.0, 1.0], ["gravedad", "Gravedad (9.8 = Tierra, 1.6 = Luna)", 0.5, 40.0, 0.1],
			["control_aire", "Control en el aire (0 a 1)", 0.0, 1.0, 0.05], ["duracion", "Duración de un día (minutos)", 0.5, 1440.0, 0.5],
			["hora", "Hora (0 a 24; fija o de inicio)", 0.0, 23.99, 0.5]]:
		var n := SpinBox.new()
		n.min_value = par[2]
		n.max_value = par[3]
		n.step = par[4]
		fila.call(par[1], n)
		_juego[par[0]] = n
	for par in [["doble_salto", "Doble salto"], ["ciclo", "Día y noche (el sol se mueve)"]]:
		var c := CheckBox.new()
		c.text = par[1]
		caja.add_child(c)
		_juego[par[0]] = c
	var guardar := Button.new()
	guardar.text = "Guardar tipo de juego"
	guardar.pressed.connect(guardar_tipo_juego)
	caja.add_child(guardar)


func _mostrar_tipo_juego() -> void:
	if _juego.is_empty():
		return
	var t := TipoJuego.leer(editor.datos)
	for k in ["vista", "camara", "mapa", "modo", "dibujo"]:
		var o: OptionButton = _juego[k]
		for i in o.item_count:
			if o.get_item_metadata(i) == t[k]:
				o.select(i)
	_juego["ancho"].value = t["tamano"].x
	_juego["largo"].value = t["tamano"].y
	_juego["max_jugadores"].value = t["max_jugadores"]
	_juego["gravedad"].value = t["gravedad"]
	_juego["control_aire"].value = t["control_aire"]
	_juego["duracion"].value = t["duracion"] / 60.0
	_juego["hora"].value = t["hora"]
	_juego["doble_salto"].button_pressed = t["doble_salto"]
	_juego["ciclo"].button_pressed = t["ciclo"]


## La sección "juego" a partir del formulario.
func juego_del_formulario() -> Dictionary:
	var elegido := func(k: String) -> String:
		var o: OptionButton = _juego[k]
		return str(o.get_item_metadata(o.selected))
	var vista: String = elegido.call("vista")
	return {
		"vista": vista,
		"camara": "lateral" if vista == "2d" else elegido.call("camara"),
		"mapa": {"tipo": elegido.call("mapa"), "tamano": [_juego["ancho"].value, _juego["largo"].value]},
		"modo": elegido.call("modo"),
		"dibujo": elegido.call("dibujo"),
		"max_jugadores": int(_juego["max_jugadores"].value),
		"fisica": {"gravedad": _juego["gravedad"].value, "doble_salto": _juego["doble_salto"].button_pressed,
			"control_aire": _juego["control_aire"].value},
		"luz": {"ciclo": _juego["ciclo"].button_pressed, "duracion": _juego["duracion"].value * 60.0, "hora": _juego["hora"].value},
	}


## «Lógica» con bloques: guarda la lista de eventos entera.
func poner_logica(eventos: Array) -> bool:
	return _poner("eventos", eventos, "Lógica guardada.")


func guardar_tipo_juego() -> bool:
	return _poner("juego", juego_del_formulario(), "Tipo de juego guardado.")


func _reglas_actuales() -> Dictionary:
	var r: Dictionary = REGLAS_BASE.duplicate(true)
	var propias: Variant = editor.datos.get("reglas")
	if propias is Dictionary:
		for k in propias:
			if k in ["formulas", "ataque_basico", "movimiento"] and propias[k] is Dictionary:
				r[k].merge(propias[k], true)
			else:
				r[k] = propias[k]
	return r


func _mostrar_reglas() -> void:
	if _reglas.is_empty():
		return
	var r := _reglas_actuales()
	for ruta in _reglas:
		var partes: PackedStringArray = ruta.split(".")
		var v: Variant = r
		for p in partes:
			v = v.get(p) if v is Dictionary else null
		if _reglas[ruta] is SpinBox:
			_reglas[ruta].value = float(v) if (v is float or v is int) else 0.0
		else:
			_reglas[ruta].text = str(v) if v != null else ""


func guardar_reglas() -> bool:
	var r := _reglas_actuales()
	for ruta in _reglas:
		var partes: PackedStringArray = ruta.split(".")
		var control: Control = _reglas[ruta]
		var v: Variant = control.value if control is SpinBox else (control as LineEdit).text.strip_edges()
		if partes.size() == 2 and partes[0] in ["vida", "ataque", "defensa"]:
			var est: Dictionary = r["estadisticas"].get(partes[0], {})
			est.erase("formula")
			est[partes[1]] = v
			r["estadisticas"][partes[0]] = est
		else:
			r[partes[0]][partes[1]] = v
	return _poner("reglas", r, "Reglas guardadas.")


# =============================================================================
# Eventos
# =============================================================================

var _eventos_lista: ItemList
var _evento_campos := {}


func _crear_eventos() -> void:
	var fila := HSplitContainer.new()
	fila.name = "Eventos"
	_pestanas.add_child(fila)
	var izquierda := VBoxContainer.new()
	izquierda.custom_minimum_size.x = 200
	fila.add_child(izquierda)
	_eventos_lista = ItemList.new()
	_eventos_lista.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_eventos_lista.item_selected.connect(func(_i: int) -> void: _mostrar_evento())
	izquierda.add_child(_eventos_lista)
	var botones := HBoxContainer.new()
	izquierda.add_child(botones)
	for par in [["Nuevo", nuevo_evento], ["Borrar", borrar_evento]]:
		var b := Button.new()
		b.text = par[0]
		b.pressed.connect(par[1])
		botones.add_child(b)

	var desplazar := ScrollContainer.new()
	desplazar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	desplazar.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	fila.add_child(desplazar)
	var caja := VBoxContainer.new()
	caja.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	desplazar.add_child(caja)
	var ayuda := Label.new()
	ayuda.text = "Cuando pasa algo, el mundo hace cosas (sin programar). Rellena solo lo que use el «cuándo» elegido."
	ayuda.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ayuda.modulate = Color(1, 1, 1, 0.7)
	caja.add_child(ayuda)
	for par in [["cuando", "Cuándo", "opcion"], ["zona", "Zona (entrar/salir de una zona)", "opcion"],
			["enemigo", "Enemigo (al derrotarlo)", "opcion"], ["objeto", "Objeto (al recogerlo)", "opcion"],
			["npc", "NPC (al hablarle)", "opcion"], ["segundos", "Cada cuántos segundos («cada»)", "decimal"],
			["si", "Solo si (fórmula, opcional; p. ej. jugador.nivel >= 3)", "texto"],
			["una_vez", "Solo una vez en todo el mundo", "si"], ["una_vez_por_jugador", "Una vez por jugador", "si"],
			["espera", "Espera para repetir (s)", "decimal"]]:
		var l := Label.new()
		l.text = par[1]
		caja.add_child(l)
		var c := _crear_control({"tipo": par[2], "min": 0.0, "max": 3600.0})
		caja.add_child(c)
		_evento_campos[par[0]] = c
	var titulo := Label.new()
	titulo.text = "Qué hace (en orden):"
	caja.add_child(titulo)
	_acciones = VBoxContainer.new()
	caja.add_child(_acciones)
	var mas := Button.new()
	mas.text = "+ Acción"
	mas.pressed.connect(func() -> void: _agregar_fila_accion({"mensaje": ""}))
	caja.add_child(mas)
	var guardar := Button.new()
	guardar.text = "Guardar evento"
	guardar.pressed.connect(guardar_evento)
	caja.add_child(guardar)


func _opciones_evento(campo: String) -> Array:
	match campo:
		"cuando":
			return CUANDO
		"zona":
			return [""] + editor.datos.get("zonas", {}).keys()
		"enemigo":
			return [""] + editor.datos.get("tipos_enemigo", {}).keys()
		"objeto":
			return [""] + _catalogo()
		"npc":
			var ids := [""]
			for n in editor.datos.get("npcs", []):
				if n is Dictionary:
					ids.append(str(n.get("id", "")))
			return ids
	return []


func _refrescar_eventos() -> void:
	if _eventos_lista == null:
		return
	var antes := _eventos_lista.get_selected_items()
	_eventos_lista.clear()
	for e in editor.datos.get("eventos", []):
		if e is Dictionary:
			var filtro := str(e.get("zona", e.get("enemigo", e.get("objeto", e.get("npc", "")))))
			_eventos_lista.add_item("%s%s → %s" % [e.get("cuando", "?"), " " + filtro if filtro != "" else "",
				"código" if e.has("codigo") else "%d acciones" % e.get("hacer", []).size()])
	if not antes.is_empty() and antes[0] < _eventos_lista.item_count:
		_eventos_lista.select(antes[0])
	_mostrar_evento()


func _evento_elegido() -> int:
	var s := _eventos_lista.get_selected_items()
	return s[0] if not s.is_empty() else -1


func _mostrar_evento() -> void:
	var i := _evento_elegido()
	var lista: Array = editor.datos.get("eventos", [])
	var e: Dictionary = lista[i] if i >= 0 and i < lista.size() and lista[i] is Dictionary else {}
	for campo in _evento_campos:
		var c: Control = _evento_campos[campo]
		var v: Variant = e.get(campo)
		if c is OptionButton:
			_poner_valor({"tipo": "opcion", "control": c, "opciones": _opciones_evento.bind(campo)}, v)
		elif c is SpinBox:
			c.value = float(v) if (v is float or v is int) else 0.0
		elif c is CheckBox:
			c.button_pressed = v == true
		else:
			c.text = str(v) if v != null else ""
	for hijo in _acciones.get_children():
		hijo.queue_free()
	for a in e.get("hacer", []):
		if a is Dictionary:
			_agregar_fila_accion(a)


func _agregar_fila_accion(a: Dictionary) -> void:
	var fila := HBoxContainer.new()
	_acciones.add_child(fila)
	var tipo := OptionButton.new()
	for t in TIPOS_ACCION:
		tipo.add_item(t)
	var actual := ""
	for t in TIPOS_ACCION:
		if a.has(t):
			actual = t
	tipo.select(maxi(TIPOS_ACCION.find(actual), 0))
	fila.add_child(tipo)
	var v1 := LineEdit.new()
	v1.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fila.add_child(v1)
	var v2 := LineEdit.new()
	v2.custom_minimum_size.x = 110
	fila.add_child(v2)
	var quitar := Button.new()
	quitar.text = "✕"
	quitar.pressed.connect(fila.queue_free)
	fila.add_child(quitar)
	var valores := _valores_accion(a, actual if actual != "" else "mensaje")
	v1.text = valores[0]
	v2.text = valores[1]
	var ayudar := func(i: int) -> void:
		var ayuda: Array = AYUDA_ACCION[TIPOS_ACCION[i]]
		v1.placeholder_text = ayuda[0]
		v2.placeholder_text = ayuda[1]
		v2.visible = ayuda[1] != ""
	tipo.item_selected.connect(ayudar)
	ayudar.call(tipo.selected)


## Las dos casillas de una acción.
static func _valores_accion(a: Dictionary, tipo: String) -> Array:
	match tipo:
		"mensaje":
			return [str(a.get("mensaje", "")), str(a.get("a", ""))]
		"dar_objeto", "quitar_objeto":
			return [str(a.get(tipo, "")), str(a.get("cantidad", ""))]
		"restaurar":
			return [str(a.get("restaurar", {}).get("vida", "")) if a.get("restaurar") is Dictionary else "", ""]
		"teletransportar":
			return [_v3_texto(a.get("teletransportar")), ""]
		"variable", "marca":
			return [str(a.get(tipo, "")), str(a.get("valor", ""))]
		"logro":
			return [str(a.get("logro", "")), str(a.get("nombre", ""))]
		"mover_bloque":
			return [str(a.get("mover_bloque", "")), _v3_texto(a.get("a"))]
		"aparecer_enemigo":
			return [str(a.get("aparecer_enemigo", "")), _v3_texto(a.get("pos"))]
		"sonido":
			return [str(a.get("sonido", "")), ""]
		"cambiar_entidad":
			var partes := PackedStringArray()
			var comps: Variant = a.get("componentes", {})
			if comps is Dictionary:
				for c in comps:
					if comps[c] is Dictionary:
						for campo in comps[c]:
							var v: Variant = comps[c][campo]
							partes.append("%s.%s = %s" % [c, campo, _v3_texto(v) if v is Array else str(v)])
			return [str(a.get("cambiar_entidad", "")), "; ".join(partes)]
	return [str(a.get(tipo, "")), ""]


## Una acción a partir de sus dos casillas.
static func accion_de(tipo: String, v1: String, v2: String) -> Dictionary:
	v1 = v1.strip_edges()
	v2 = v2.strip_edges()
	var numero := func(t: String) -> Variant: return float(t) if t.is_valid_float() else t
	match tipo:
		"mensaje":
			return {"mensaje": v1, "a": "todos"} if v2 == "todos" else {"mensaje": v1}
		"dar_objeto", "quitar_objeto":
			return {tipo: v1, "cantidad": clampi(int(v2) if v2.is_valid_int() else 1, 1, 99)}
		"dar_experiencia", "danio":
			return {tipo: numero.call(v1)}
		"restaurar":
			return {"restaurar": {"vida": numero.call(v1)}}
		"teletransportar":
			return {"teletransportar": _texto_v3(v1)}
		"variable", "marca":
			return {tipo: v1, "valor": numero.call(v2 if v2 != "" else "1")}
		"logro":
			return {"logro": v1, "nombre": v2 if v2 != "" else v1}
		"mover_bloque":
			return {"mover_bloque": v1, "a": _texto_v3(v2), "duracion": 1.0}
		"aparecer_enemigo":
			return {"aparecer_enemigo": v1, "pos": _texto_v3(v2)}
		"esperar":
			return {"esperar": float(v1) if v1.is_valid_float() else 1.0}
		"cambiar_entidad":
			# «etiqueta.texto = Abierta; modelo.color = #ff0000; modelo.tamano = 1, 2, 1»
			var comps := {}
			for parte in v2.split(";", false):
				var igual := parte.find("=")
				var ruta := parte.left(igual).strip_edges().split(".") if igual > 0 else PackedStringArray()
				if ruta.size() != 2:
					continue
				var t := parte.substr(igual + 1).strip_edges()
				var valor: Variant = t
				if t.is_valid_float():
					valor = float(t)
				elif t in ["sí", "si", "true"]:
					valor = true
				elif t in ["no", "false"]:
					valor = false
				elif t.count(",") == 2 and _texto_v3(t) != [0, 0, 0]:
					valor = _texto_v3(t)
				if not comps.has(ruta[0]):
					comps[ruta[0]] = {}
				comps[ruta[0]][ruta[1]] = valor
			return {"cambiar_entidad": v1, "componentes": comps}
	return {tipo: v1}


func nuevo_evento() -> bool:
	var lista: Array = editor.datos.get("eventos", []).duplicate(true)
	lista.append({"cuando": "entrar_mundo", "hacer": [{"mensaje": "¡Bienvenido, {jugador}!"}]})
	if not _poner("eventos", lista, "Evento creado: edítalo y pulsa «Guardar evento»."):
		return false
	_eventos_lista.select(lista.size() - 1)
	_mostrar_evento()
	return true


func borrar_evento() -> bool:
	var i := _evento_elegido()
	var lista: Array = editor.datos.get("eventos", []).duplicate(true)
	if i < 0 or i >= lista.size():
		return _aviso("Elige primero qué evento borrar.")
	lista.remove_at(i)
	return _poner("eventos", lista if not lista.is_empty() else null, "Evento borrado.")


func guardar_evento() -> bool:
	var i := _evento_elegido()
	var lista: Array = editor.datos.get("eventos", []).duplicate(true)
	if i < 0 or i >= lista.size():
		return _aviso("Elige primero un evento (o crea uno con «Nuevo»).")
	var e := {}
	for campo in _evento_campos:
		var c: Control = _evento_campos[campo]
		if c is OptionButton:
			var t: String = c.get_item_text(c.selected) if c.selected >= 0 else ""
			if t != "":
				e[campo] = t
		elif c is SpinBox:
			if c.value > 0:
				e[campo] = c.value
		elif c is CheckBox:
			if c.button_pressed:
				e[campo] = true
		elif c.text.strip_edges() != "":
			e[campo] = c.text.strip_edges()
	if e.get("cuando") != "cada":
		e.erase("segundos")
	var hacer := []
	for fila in _acciones.get_children():
		if fila.is_queued_for_deletion() or fila.get_child_count() < 3:
			continue
		var tipo: OptionButton = fila.get_child(0)
		hacer.append(accion_de(TIPOS_ACCION[tipo.selected], fila.get_child(1).text, fila.get_child(2).text))
	if hacer.is_empty():
		return _aviso("Un evento necesita al menos una acción.")
	e["hacer"] = hacer
	e.erase("codigo")  # el formulario escribe la lista de acciones
	lista[i] = e
	return _poner("eventos", lista, "Evento guardado.")
