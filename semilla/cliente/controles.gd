extends RefCounted
## Controles del jugador, que cada persona puede cambiar (Inicio → Ajustes).
## Se guardan en user://controles.cfg. Las flechas siguen funcionando siempre
## para moverse, aunque se cambien las letras.

const ARCHIVO := "user://controles.cfg"

## acción → [nombre para la persona, tecla por defecto]
const ACCIONES := {
	"adelante": ["Avanzar", KEY_W],
	"atras": ["Retroceder", KEY_S],
	"izquierda": ["Izquierda", KEY_A],
	"derecha": ["Derecha", KEY_D],
	"saltar": ["Saltar", KEY_SPACE],
	"atacar": ["Atacar (también clic izquierdo)", KEY_J],
	"hablar": ["Hablar con un personaje o usar algo", KEY_E],
	"inventario": ["Abrir o cerrar el inventario", KEY_I],
	"pocion": ["Beber poción", KEY_1],
	# Teclas de acción para el código de las entidades (especificacion/codigo.md).
	"accion_1": ["Acción 1 (la usan los mundos)", KEY_Z],
	"accion_2": ["Acción 2 (la usan los mundos)", KEY_X],
	"accion_3": ["Acción 3 (la usan los mundos)", KEY_C],
	"accion_4": ["Acción 4 (la usan los mundos)", KEY_V],
	# Mundos de cubos (especificacion/voxeles.md).
	"romper": ["Romper el cubo que miras (mundos de cubos)", KEY_Q],
	"poner": ["Poner un cubo (mundos de cubos)", KEY_F],
	"material": ["Cambiar el cubo que pones (mundos de cubos)", KEY_R],
}
## Teclas que no se pueden asignar (las usa la propia interfaz).
const RESERVADAS := [KEY_ESCAPE, KEY_F1, KEY_F5, KEY_ENTER, KEY_KP_ENTER]

static var _teclas := {}


static func tecla(accion: String) -> int:
	_cargar()
	return int(_teclas.get(accion, ACCIONES[accion][1]))


static func nombre_tecla(accion: String) -> String:
	return OS.get_keycode_string(tecla(accion))


static func pulsada(accion: String) -> bool:
	return Input.is_physical_key_pressed(tecla(accion) as Key)


## ¿Este evento es la pulsación (sin repetición) de la acción?
static func es(event: InputEvent, accion: String) -> bool:
	return event is InputEventKey and event.pressed and not event.echo \
		and event.physical_keycode == tecla(accion)


## Cambia la tecla de una acción. Si otra acción la usaba, intercambian teclas.
## Devuelve "" o el motivo por el que no se pudo.
static func asignar(accion: String, nueva: int) -> String:
	_cargar()
	if nueva in RESERVADAS:
		return "La tecla %s la usa la interfaz: elige otra." % OS.get_keycode_string(nueva)
	if nueva >= KEY_2 and nueva <= KEY_9:
		return "Las teclas 2 a 9 son de las habilidades del mundo: elige otra."
	var anterior := tecla(accion)
	for otra in ACCIONES:
		if otra != accion and tecla(otra) == nueva:
			_teclas[otra] = anterior
	_teclas[accion] = nueva
	_guardar()
	return ""


static func restablecer() -> void:
	_teclas = {}
	for accion in ACCIONES:
		_teclas[accion] = ACCIONES[accion][1]
	_guardar()


static func _cargar() -> void:
	if not _teclas.is_empty():
		return
	for accion in ACCIONES:
		_teclas[accion] = ACCIONES[accion][1]
	var cfg := ConfigFile.new()
	if cfg.load(ARCHIVO) != OK:
		return
	for accion in ACCIONES:
		var valor: Variant = cfg.get_value("teclas", accion, null)
		if valor is int and valor > 0:
			_teclas[accion] = valor


static func _guardar() -> void:
	var cfg := ConfigFile.new()
	for accion in _teclas:
		cfg.set_value("teclas", accion, _teclas[accion])
	cfg.save(ARCHIVO)
