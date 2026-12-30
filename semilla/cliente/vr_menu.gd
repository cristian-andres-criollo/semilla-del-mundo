extends RefCounted
## El menú de muñeca del modo realidad virtual (cliente/vr.gd): en el visor no se
## ve la interfaz 2D, así que la mano izquierda lleva un panel con pestañas.
##
##   Datos       nivel, vida y estadísticas (la de siempre)
##   Chat        los últimos mensajes del chat
##   Inventario  tus objetos: elige con el stick derecho, usa o equipa con el gatillo
##   Frases      frases rápidas para el chat
##   Teclado     escribir cualquier mensaje: el stick derecho mueve por las teclas
##
## Botón X (mano izquierda) cambia de pestaña. En Inventario, Frases y Teclado el
## stick derecho elige y el gatillo derecho confirma en vez de atacar (en el
## Teclado el stick tampoco gira: se mueve por las teclas).
## Aquí solo está la lógica (sin nodos), para poder probarla sin visor.

const PESTANAS := ["Datos", "Chat", "Inventario", "Frases", "Teclado"]
const FRASES := ["¡Hola!", "¡Gracias!", "¿Hacemos grupo?", "¡Ayuda, por favor!", "Sígueme", "Espera un momento",
	"¡Bien hecho!", "Voy para allá", "Adiós"]
const MAX_CHAT := 8
const VISIBLES := 6   # filas a la vista en Inventario y Frases
const LARGO_LINEA := 42
const MAX_ESCRITO := 140   # lo mismo que acepta el chat
const TECLAS := [
	["1", "2", "3", "4", "5", "6", "7", "8", "9", "0"],
	["q", "w", "e", "r", "t", "y", "u", "i", "o", "p"],
	["a", "s", "d", "f", "g", "h", "j", "k", "l", "ñ"],
	["z", "x", "c", "v", "b", "n", "m", ",", ".", "?"],
	["¿", "¡", "!", "á", "é", "í", "ó", "ú", "-", "/"],
	["Mayús", "Espacio", "Borrar", "Enviar"],
]

var pestana := 0
var seleccion := 0
var chat: Array[String] = []
var escrito := ""
var tecla := Vector2i(0, 1)   # columna, fila
var mayusculas := false


## Pasa a la pestaña siguiente (o a la anterior con paso = -1).
func cambiar_pestana(paso := 1) -> void:
	pestana = posmod(pestana + paso, PESTANAS.size())
	seleccion = 0


func nombre_pestana() -> String:
	return PESTANAS[pestana]


## En Inventario, Frases y Teclado el gatillo derecho confirma (no ataca).
func usa_gatillo() -> bool:
	return nombre_pestana() in ["Inventario", "Frases", "Teclado"]


## En el Teclado el stick derecho va de lado a lado por las teclas (no gira).
func usa_stick_lateral() -> bool:
	return nombre_pestana() == "Teclado"


## Mueve el cursor del teclado (dx: columnas, dy: filas), sin salirse.
func mover_tecla(dx: int, dy: int) -> void:
	tecla.y = clampi(tecla.y + dy, 0, TECLAS.size() - 1)
	tecla.x = clampi(tecla.x + dx, 0, TECLAS[tecla.y].size() - 1)


func _pulsar() -> Dictionary:
	var t: String = TECLAS[tecla.y][tecla.x]
	match t:
		"Mayús":
			mayusculas = not mayusculas
		"Espacio":
			if escrito.length() < MAX_ESCRITO and escrito != "" and not escrito.ends_with(" "):
				escrito += " "
		"Borrar":
			escrito = escrito.left(-1)
		"Enviar":
			var listo := escrito.strip_edges()
			escrito = ""
			if listo != "":
				return {"decir": listo}
		_:
			if escrito.length() < MAX_ESCRITO:
				escrito += t.to_upper() if mayusculas else t
				mayusculas = false   # como en un teléfono: solo la siguiente letra
	return {}


## Mueve la selección (paso = -1 sube, 1 baja), sin salirse de la lista.
func mover(paso: int, total: int) -> void:
	seleccion = clampi(seleccion + paso, 0, maxi(0, total - 1))


func agregar_chat(canal: String, autor: String, texto: String) -> void:
	var linea := texto if autor == "" or canal == "sistema" else "%s: %s" % [autor, texto]
	if canal == "grupo":
		linea = "[grupo] " + linea
	elif canal.begins_with("privado"):
		linea = "[privado] " + linea
	chat.append(_corta(linea.replace("\n", " "), LARGO_LINEA * 2))
	if chat.size() > MAX_CHAT:
		chat = chat.slice(chat.size() - MAX_CHAT)


## Lo que hace el gatillo en la pestaña actual: {"usar": id}, {"decir": frase} o {}.
## `filas` son las del inventario: [{"id", "texto", "accion"}] (accion "" = no se puede usar).
func confirmar(filas: Array) -> Dictionary:
	if nombre_pestana() == "Inventario" and seleccion < filas.size() and str(filas[seleccion].get("accion", "")) != "":
		return {"usar": str(filas[seleccion]["id"])}
	if nombre_pestana() == "Frases" and seleccion < FRASES.size():
		return {"decir": FRASES[seleccion]}
	if nombre_pestana() == "Teclado":
		return _pulsar()
	return {}


## El texto del panel. `datos` es el de la pestaña Datos; `filas`, las del inventario.
func texto(datos: String, filas: Array) -> String:
	var cabecera := PackedStringArray()
	for i in PESTANAS.size():
		cabecera.append("[%s]" % PESTANAS[i] if i == pestana else PESTANAS[i])
	var cuerpo := ""
	match nombre_pestana():
		"Datos":
			cuerpo = datos
		"Chat":
			cuerpo = "\n".join(chat) if not chat.is_empty() else "Sin mensajes todavía."
		"Inventario":
			if filas.is_empty():
				cuerpo = "Vacío. Derrota enemigos o busca\nobjetos en el suelo."
			else:
				seleccion = mini(seleccion, filas.size() - 1)
				var lineas := PackedStringArray()
				for i in _ventana(filas.size()):
					var f: Dictionary = filas[i]
					var accion := " · %s" % f["accion"] if str(f.get("accion", "")) != "" else ""
					lineas.append("%s %s%s" % ["▶" if i == seleccion else "  ", _corta(str(f["texto"]), LARGO_LINEA), accion])
				cuerpo = "\n".join(lineas) + "\nGatillo derecho: %s" % (filas[seleccion].get("accion", "") if str(filas[seleccion].get("accion", "")) != "" else "—")
		"Frases":
			var lineas := PackedStringArray()
			for i in _ventana(FRASES.size()):
				lineas.append("%s %s" % ["▶" if i == seleccion else "  ", FRASES[i]])
			cuerpo = "\n".join(lineas) + "\nGatillo derecho: decir"
		"Teclado":
			var filas_teclado := PackedStringArray(["> " + escrito.right(LARGO_LINEA) + "_"])
			for y in TECLAS.size():
				filas_teclado.append("".join(segmentos_fila(y)))
			cuerpo = "\n".join(filas_teclado) + "\nGatillo derecho: pulsar la tecla"
	return " · ".join(cabecera) + "\n" + cuerpo + "\n(X: cambiar de pestaña)"


## Cómo se escribe cada tecla de una fila del teclado (la elegida, entre corchetes).
func segmentos_fila(y: int) -> PackedStringArray:
	var fila := PackedStringArray()
	for x in TECLAS[y].size():
		var t: String = TECLAS[y][x]
		if mayusculas and t.length() == 1:
			t = t.to_upper()
		fila.append("[%s]" % t if Vector2i(x, y) == tecla else " %s " % t)
	return fila


## Apuntar con el mando: `linea` es la línea del panel (0 = las pestañas) y `columna`, la
## tecla dentro de esa línea (-1 si no apunta a ninguna). Elige esa fila o esa tecla y
## devuelve true si cambió algo. `total` es cuántas filas tiene el inventario.
func apuntar(linea: int, columna: int, total: int) -> bool:
	var antes := [seleccion, tecla]
	match nombre_pestana():
		"Inventario", "Frases":
			var ventana := _ventana(total if nombre_pestana() == "Inventario" else FRASES.size())
			if linea >= 1 and linea <= ventana.size():
				seleccion = ventana[linea - 1]
		"Teclado":
			var y := linea - 2   # línea 1: lo escrito
			if y >= 0 and y < TECLAS.size() and columna >= 0 and columna < TECLAS[y].size():
				tecla = Vector2i(columna, y)
	return antes != [seleccion, tecla]


## Los índices a la vista: una ventana de VISIBLES filas que sigue a la selección.
func _ventana(total: int) -> Array:
	var desde := clampi(seleccion - VISIBLES / 2, 0, maxi(0, total - VISIBLES))
	return range(desde, mini(total, desde + VISIBLES))


static func _corta(t: String, largo: int) -> String:
	return t if t.length() <= largo else t.left(largo - 1) + "…"
