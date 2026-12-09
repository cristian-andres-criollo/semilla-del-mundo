extends SceneTree
## Prueba del menú de la muñeca del modo realidad virtual (cliente/vr_menu.gd y
## cliente/vr.gd) sin visor: pestañas, chat, inventario, frases rápidas, qué hace
## el gatillo derecho y el diálogo que flota delante.
## Uso (desde la carpeta semilla):
##   godot --headless --path . -s res://pruebas/prueba_vr_menu.gd

const Menu = preload("res://cliente/vr_menu.gd")
const VR = preload("res://cliente/vr.gd")

var _fallos := 0


func _init() -> void:
	print("Prueba del menú de realidad virtual")
	var filas := [
		{"id": "espada", "texto": "Espada x1  (+3 Ataque · arma)", "accion": "Equipar"},
		{"id": "piedra", "texto": "Piedra rara x2  (no funciona aquí)", "accion": ""},
		{"id": "pocion", "texto": "Poción x3  (+40 Vida)", "accion": "Usar"},
	]
	print("Pestañas:")
	var m := Menu.new()
	_comprobar(m.nombre_pestana() == "Datos" and not m.usa_gatillo(), "empieza en Datos y el gatillo ataca")
	_comprobar(m.texto("Ana · Nv 3", filas).begins_with("[Datos] · Chat · Inventario · Frases · Teclado\nAna · Nv 3"), "la cabecera marca la pestaña")
	m.cambiar_pestana()
	m.cambiar_pestana()
	_comprobar(m.nombre_pestana() == "Inventario" and m.usa_gatillo(), "X pasa a Inventario y el gatillo confirma")
	m.cambiar_pestana()
	m.cambiar_pestana()
	m.cambiar_pestana()
	_comprobar(m.nombre_pestana() == "Datos", "y da la vuelta")
	m.cambiar_pestana(-1)
	_comprobar(m.nombre_pestana() == "Teclado", "también hacia atrás")

	print("Chat:")
	m.pestana = 1
	_comprobar(m.texto("", filas).contains("Sin mensajes todavía."), "sin mensajes lo dice")
	for i in 12:
		m.agregar_chat("general", "Beto", "mensaje %d" % i)
	m.agregar_chat("grupo", "Ana", "vamos")
	m.agregar_chat("privado_de", "Eva", "hola\nsecreta")
	m.agregar_chat("sistema", "", "Beto entró al mundo")
	var t := m.texto("", filas)
	_comprobar(m.chat.size() == Menu.MAX_CHAT and not t.contains("mensaje 0") and t.contains("mensaje 11"), "guarda solo los últimos %d" % Menu.MAX_CHAT)
	_comprobar(t.contains("[grupo] Ana: vamos") and t.contains("[privado] Eva: hola secreta") and t.contains("\nBeto entró al mundo"),
		"marca el canal y no deja saltos de línea")
	m.agregar_chat("general", "Beto", "x".repeat(300))
	_comprobar(m.chat[-1].length() <= Menu.LARGO_LINEA * 2, "corta los mensajes largos")

	print("Inventario:")
	m.pestana = 2
	m.seleccion = 0
	t = m.texto("", filas)
	_comprobar(t.contains("▶ Espada x1") and t.contains("· Equipar") and t.contains("Gatillo derecho: Equipar"), "marca el elegido y su acción")
	_comprobar(m.confirmar(filas) == {"usar": "espada"}, "el gatillo equipa la espada")
	m.mover(1, filas.size())
	_comprobar(m.confirmar(filas).is_empty() and m.texto("", filas).contains("Gatillo derecho: —"), "un objeto de otro mundo no se usa")
	m.mover(5, filas.size())
	_comprobar(m.seleccion == 2 and m.confirmar(filas) == {"usar": "pocion"}, "no se sale de la lista (bebe la poción)")
	m.mover(-9, filas.size())
	_comprobar(m.seleccion == 0, "ni por arriba")
	m.seleccion = 2
	_comprobar(m.texto("", [filas[0]]).contains("▶ Espada") and m.seleccion == 0, "si el inventario se achica, la selección se ajusta")
	_comprobar(m.texto("", []).contains("Vacío") and m.confirmar([]).is_empty(), "inventario vacío")
	var muchas: Array = []
	for i in 20:
		muchas.append({"id": "o%d" % i, "texto": "Objeto %02d" % i, "accion": "Usar"})
	m.seleccion = 15
	t = m.texto("", muchas)
	_comprobar(t.contains("▶ Objeto 15") and not t.contains("Objeto 00") and t.count("Objeto") == Menu.VISIBLES,
		"con muchos objetos se ven %d alrededor del elegido" % Menu.VISIBLES)

	print("Frases rápidas:")
	m.pestana = 3
	m.seleccion = 0
	_comprobar(m.confirmar(filas) == {"decir": "¡Hola!"}, "el gatillo dice «¡Hola!»")
	m.mover(2, Menu.FRASES.size())
	_comprobar(m.confirmar(filas) == {"decir": Menu.FRASES[2]} and m.texto("", filas).contains("▶ " + Menu.FRASES[2]), "elige otra frase")

	process_frame.connect(_probar_vr.bind(filas), CONNECT_ONE_SHOT)


## Con el árbol ya en marcha (el nodo necesita su _ready).
func _probar_vr(filas: Array) -> void:
	print("Teclado virtual:")
	var k := Menu.new()
	k.pestana = Menu.PESTANAS.find("Teclado")
	_comprobar(k.usa_gatillo() and k.usa_stick_lateral() and k.tecla == Vector2i(0, 1), "empieza en la «q» y el stick no gira")
	k.confirmar([])   # q
	k.mover_tecla(0, 1)   # a
	k.confirmar([])
	k.mover_tecla(-5, 5)   # última fila, primera tecla: Mayús
	_comprobar(Menu.TECLAS[k.tecla.y][k.tecla.x] == "Mayús", "no se sale del teclado")
	k.confirmar([])
	k.mover_tecla(0, -4)   # fila de la q: «q»
	k.confirmar([])
	k.confirmar([])
	_comprobar(k.escrito == "qaQq", "escribe y Mayús vale para una letra (%s)" % k.escrito)
	k.mover_tecla(0, 9)
	k.mover_tecla(2, 0)   # Borrar
	k.confirmar([])
	k.mover_tecla(-1, 0)  # Espacio
	k.confirmar([])
	k.confirmar([])
	_comprobar(k.escrito == "qaQ ", "Borrar quita una y no hay espacios dobles")
	_comprobar(k.texto("", []).contains("> qaQ _") and k.texto("", []).contains("[Espacio]"), "muestra lo escrito y la tecla elegida")
	k.mover_tecla(2, 0)   # Enviar
	_comprobar(k.confirmar([]) == {"decir": "qaQ"} and k.escrito == "", "Enviar lo dice en el chat y limpia")
	_comprobar(k.confirmar([]).is_empty(), "sin nada escrito, Enviar no manda nada")
	k.escrito = "x".repeat(Menu.MAX_ESCRITO)
	k.mover_tecla(-3, -4)
	k.confirmar([])
	_comprobar(k.escrito.length() == Menu.MAX_ESCRITO and k.texto("", []).split("\n")[1].count("x") == Menu.LARGO_LINEA, "no pasa de %d letras y se ve el final" % Menu.MAX_ESCRITO)

	print("Apuntar (qué fila o tecla queda elegida):")
	var a := Menu.new()
	a.pestana = Menu.PESTANAS.find("Frases")
	_comprobar(a.apuntar(3, -1, 0) and a.seleccion == 2, "en Frases, la línea 3 es la tercera frase")
	_comprobar(not a.apuntar(0, -1, 0) and not a.apuntar(40, -1, 0) and a.seleccion == 2, "las pestañas o fuera de la lista no cambian nada")
	a.pestana = Menu.PESTANAS.find("Inventario")
	a.seleccion = 0
	_comprobar(a.apuntar(2, -1, 3) and a.seleccion == 1 and not a.apuntar(5, -1, 3), "en Inventario, solo filas que existen")
	a.pestana = Menu.PESTANAS.find("Teclado")
	_comprobar(a.apuntar(7, 3, 0) and Menu.TECLAS[a.tecla.y][a.tecla.x] == "Enviar", "en el Teclado, fila y columna dan la tecla")
	_comprobar(not a.apuntar(7, 8, 0) and not a.apuntar(1, 0, 0), "una columna que esa fila no tiene, o lo escrito, no cambian la tecla")

	print("En el visor (cliente/vr.gd, sin visor de verdad):")
	var vr := VR.new()
	root.add_child(vr)
	var hechos: Array = []
	vr.atacar.connect(func() -> void: hechos.append("atacar"))
	vr.usar.connect(func(id: String) -> void: hechos.append("usar " + id))
	vr.decir.connect(func(f: String) -> void: hechos.append("decir " + f))
	vr.mostrar_datos("Ana · Nv 3\nVida 90", filas)
	_comprobar(vr._datos.text.contains("Ana · Nv 3"), "la muñeca muestra los datos")
	vr._gatillo_derecho()
	vr.menu.cambiar_pestana(2)
	vr._gatillo_derecho()
	vr.menu.cambiar_pestana()
	vr._gatillo_derecho()
	_comprobar(hechos.slice(0, 3) == ["atacar", "usar espada", "decir ¡Hola!"], "el gatillo ataca, usa o dice según la pestaña (%s)" % ", ".join(hechos))
	vr.menu.pestana = Menu.PESTANAS.find("Teclado")
	var giro_antes: float = vr._origen.rotation.y
	vr._mover_con_stick(1.0, 0.0)
	_comprobar(vr.menu.tecla == Vector2i(1, 1) and is_equal_approx(vr._origen.rotation.y, giro_antes), "en el Teclado el stick mueve por las teclas y no gira")
	vr._mover_con_stick(0.0, 0.0)
	vr._mover_con_stick(0.0, -1.0)
	_comprobar(vr.menu.tecla == Vector2i(1, 2), "abajo baja de fila")
	vr._gatillo_derecho()
	_comprobar(vr._datos.text.contains("> s_"), "el gatillo pulsa la tecla y se ve al momento")
	# Apuntar con el mando: un rayo que llega de frente al panel, sobre la tecla «ñ» (fila 3, columna 9).
	var normal: Vector3 = vr._datos.global_basis.z.normalized()
	var sobre_tecla: Vector2 = vr.posicion_de(4, 9)
	var punto: Vector3 = vr._datos.global_transform * Vector3(sobre_tecla.x, sobre_tecla.y, 0.0)
	var golpe: Dictionary = vr.tocar_panel(punto + normal * 0.4, -normal)
	_comprobar(golpe.get("donde") == Vector2i(4, 9) and absf(golpe["distancia"] - 0.4) < 0.001, "el rayo del mando toca la tecla «ñ»")
	vr.menu.apuntar(4, 9, 0)
	vr._gatillo_derecho()
	_comprobar(vr._datos.text.contains("> sñ_"), "y el gatillo la escribe")
	_comprobar(vr.tocar_panel(punto + normal * 0.4, normal).is_empty() and vr.tocar_panel(punto + normal * 3.0, -normal).is_empty(),
		"un rayo hacia otro lado o desde muy lejos no toca el menú")
	var fuera: Vector3 = vr._datos.global_transform * Vector3(-0.3, 0.0, 0.0)
	_comprobar(vr.tocar_panel(fuera + normal * 0.4, -normal).is_empty(), "ni uno que pasa al lado del panel")
	vr.menu.pestana = 0
	vr._mover_con_stick(0.0, 0.0)
	vr._mover_con_stick(1.0, 0.0)
	_comprobar(not is_equal_approx(vr._origen.rotation.y, giro_antes), "fuera del Teclado, el stick gira")
	vr.menu.pestana = 1
	vr.agregar_chat("general", "Beto", "¿alguien por aquí?")
	_comprobar(vr._datos.text.contains("Beto: ¿alguien por aquí?"), "un mensaje nuevo aparece en la pestaña Chat")
	vr.mostrar_dialogo("Anciana Kaede\nNueva misión: Limos")
	var p: Vector3 = vr._dialogo.position
	_comprobar(vr._dialogo.visible and absf(p.length() - Vector3(0, -0.15, -VR.DISTANCIA_DIALOGO).length()) < 0.01,
		"el diálogo flota delante, a %.1f m" % VR.DISTANCIA_DIALOGO)
	vr.mostrar_dialogo("")
	_comprobar(not vr._dialogo.visible, "y se oculta al cerrarlo")
	var mano_d: Node3D = vr.mano(false)
	var mano_i: Node3D = vr.mano(true)
	_comprobar(mano_d != null and mano_i != null and mano_d.find_children("*", "MeshInstance3D", true, false).size() == 10,
		"cada mano tiene palma, cuatro dedos de dos partes y pulgar")
	_comprobar(mano_d.doblez() < 0.01, "empieza abierta")
	mano_d.cerrar(1.0)
	_comprobar(mano_d.doblez() > deg_to_rad(80.0), "con el agarre a fondo, los dedos se doblan (%.0f°)" % rad_to_deg(mano_d.doblez()))
	mano_d.cerrar(5.0)
	_comprobar(mano_d.doblez() <= deg_to_rad(85.1), "no se doblan más de la cuenta")
	mano_d.cerrar(0.0)
	_comprobar(mano_d.doblez() < 0.01, "y se vuelve a abrir")
	var pulgar_i: Node3D = mano_i.get_child(mano_i.get_child_count() - 1)
	var pulgar_d: Node3D = mano_d.get_child(mano_d.get_child_count() - 1)
	_comprobar(signf(pulgar_i.position.x) == -signf(pulgar_d.position.x), "la izquierda es el espejo de la derecha")
	vr.free()

	print("\n%s" % ("TODO BIEN" if _fallos == 0 else "%d FALLOS" % _fallos))
	quit(_fallos)


func _comprobar(ok: bool, texto: String) -> void:
	print("  %s %s" % ["✓" if ok else "✗", texto])
	if not ok:
		_fallos += 1
