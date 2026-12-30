extends Node
## La capa de entrada (S30, especificacion/sentidos.md): junta lo que mandan las fuentes enchufadas —teclado y
## ratón, mando, visor de realidad virtual, el puente para dispositivos externos— en una sola **intención** que el
## jugador usa, sin saber de dónde vino. Un dispositivo nuevo solo necesita una fuente (o hablar por el puente).
##
## Una fuente es cualquier objeto con:
##   func leer() -> Dictionary   # {mover: Vector2 (relativo a la cámara: y- = adelante), mover_mundo: Vector2
##                               #  (ya en el mundo, como el stick del visor), saltar: bool}
## y puede empujar acciones sueltas con Entrada.accion("atacar"), que el jugador atiende en cada cuadro.

## Acciones sueltas que entiende el jugador (las mismas de Controles, más las habilidades «habilidad_2»..«habilidad_9»).
const ACCIONES := ["atacar", "hablar", "pocion", "inventario", "accion_1", "accion_2", "accion_3", "accion_4",
	"romper", "poner", "material"]

static var actual: Node = null

var _fuentes := {}          # nombre -> objeto con leer()
var _acciones: Array[String] = []


func _enter_tree() -> void:
	actual = self


func _exit_tree() -> void:
	if actual == self:
		actual = null


## Enchufa una fuente con un nombre (si ya había una con ese nombre, la reemplaza).
func enchufar(nombre: String, fuente: Object) -> void:
	_fuentes[nombre] = fuente


func desenchufar(nombre: String) -> void:
	_fuentes.erase(nombre)


func fuentes() -> Array:
	return _fuentes.keys()


## Una acción suelta (de cualquier fuente). Las que no se conocen se ignoran.
func accion(nombre: String) -> void:
	if (nombre in ACCIONES or (nombre.begins_with("habilidad_") and nombre.trim_prefix("habilidad_").is_valid_int())) \
			and _acciones.size() < 32:
		_acciones.append(nombre)


## Las acciones que llegaron desde la última vez (y se olvidan).
func tomar_acciones() -> Array[String]:
	var r := _acciones.duplicate()
	_acciones.clear()
	return r


## La intención de ahora, sumando las fuentes: el movimiento se suma (hasta largo 1), saltar si alguna salta, y
## el movimiento ya en el mundo (visor, puente) manda sobre el relativo a la cámara.
func leer() -> Dictionary:
	var mover := Vector2.ZERO
	var mover_mundo := Vector2.ZERO
	var saltar := false
	for nombre in _fuentes:
		var f: Object = _fuentes[nombre]
		if f == null or not is_instance_valid(f) or not f.has_method("leer"):
			continue
		var i: Dictionary = f.leer()
		mover += i.get("mover", Vector2.ZERO)
		mover_mundo += i.get("mover_mundo", Vector2.ZERO)
		saltar = saltar or bool(i.get("saltar", false))
	return {"mover": mover.limit_length(1.0), "mover_mundo": mover_mundo.limit_length(1.0), "saltar": saltar}
