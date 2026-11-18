extends Node
## Crea entidades (jugadores, enemigos, objetos en el suelo) en el servidor y
## avisa a la red (red/protocolo.gd), que las hace aparecer en todos los
## clientes. Se usa como el MultiplayerSpawner de Godot: spawn_function,
## spawn_path y spawn(datos).
##
## En los clientes no se llama a spawn(): la capa del protocolo llama a
## spawn_function con los datos que arma red/clases.gd.

## "jugador", "enemigo" o "botin" (red/clases.gd).
@export var clase := ""
var spawn_function: Callable
var spawn_path: NodePath


func _ready() -> void:
	if multiplayer.has_method("registrar_aparecedor"):
		multiplayer.registrar_aparecedor(clase, self)


## Servidor: crea la entidad aquí y la hace aparecer en todos los clientes.
func spawn(datos: Dictionary) -> Node:
	var nodo: Node = spawn_function.call(datos)
	get_node(spawn_path).add_child(nodo, true)
	if multiplayer.has_method("registrar_entidad"):
		multiplayer.registrar_entidad(nodo, clase, datos)
	return nodo
