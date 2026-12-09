extends RefCounted
## El menú de muñeca del modo realidad virtual (cliente/vr.gd): en el visor no se
## ve la interfaz 2D, así que la mano izquierda lleva un panel con pestañas.
##
##   Datos       nivel, vida y estadísticas (la de siempre)
##   Chat        los últimos mensajes del chat
##   Inventario  tus objetos: elige con el stick derecho, usa o equipa con el gatillo
##   Frases      frases rápidas para el chat (en el visor no hay teclado)
##
## Botón X (mano izquierda) cambia de pestaña. En Inventario y Frases, el stick
## derecho arriba/abajo elige y el gatillo derecho confirma en vez de atacar.
## Aquí solo está la lógica (sin nodos), para poder probarla sin visor.

const PESTANAS := ["Datos", "Chat", "Inventario", "Frases"]
const FRASES := ["¡Hola!", "¡Gracias!", "¿Hacemos grupo?", "¡Ayuda, por favor!", "Sígueme", "Espera un momento",
	"¡Bien hecho!", "Voy para allá", "Adiós"]
const MAX_CHAT := 8
const VISIBLES := 6   # filas a la vista en Inventario y Frases
const LARGO_LINEA := 42

var pestana := 0
var seleccion := 0
var chat: Array[String] = []


## Pasa a la pestaña siguiente (o a la anterior con paso = -1).
func cambiar_pestana(paso := 1) -> void:
	pestana = posmod(pestana + paso, PESTANAS.size())
	seleccion = 0


func nombre_pestana() -> String:
	return PESTANAS[pestana]


## En Inventario y Frases el gatillo derecho confirma (no ataca).
func usa_gatillo() -> bool:
	return nombre_pestana() in ["Inventario", "Frases"]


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
	return " · ".join(cabecera) + "\n" + cuerpo + "\n(X: cambiar de pestaña)"


## Los índices a la vista: una ventana de VISIBLES filas que sigue a la selección.
func _ventana(total: int) -> Array:
	var desde := clampi(seleccion - VISIBLES / 2, 0, maxi(0, total - VISIBLES))
	return range(desde, mini(total, desde + VISIBLES))


static func _corta(t: String, largo: int) -> String:
	return t if t.length() <= largo else t.left(largo - 1) + "…"
