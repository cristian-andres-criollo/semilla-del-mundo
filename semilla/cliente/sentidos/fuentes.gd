extends RefCounted
## Las fuentes de entrada que trae el juego (S30, especificacion/sentidos.md): teclado, mando y visor.

const Controles = preload("res://cliente/controles.gd")


## Teclado (las teclas de Ajustes, y las flechas siempre).
class Teclado extends RefCounted:
	var bloqueada := Callable()   # () -> bool: true mientras se escribe en el chat

	func leer() -> Dictionary:
		if bloqueada.is_valid() and bloqueada.call():
			return {}
		var dir := Vector2.ZERO
		if Controles.pulsada("adelante") or Input.is_physical_key_pressed(KEY_UP):
			dir.y -= 1.0
		if Controles.pulsada("atras") or Input.is_physical_key_pressed(KEY_DOWN):
			dir.y += 1.0
		if Controles.pulsada("izquierda") or Input.is_physical_key_pressed(KEY_LEFT):
			dir.x -= 1.0
		if Controles.pulsada("derecha") or Input.is_physical_key_pressed(KEY_RIGHT):
			dir.x += 1.0
		return {"mover": dir, "saltar": Controles.pulsada("saltar")}


## Mando (gamepad): stick izquierdo para moverse; A salta; X ataca; Y habla o usa; B bebe poción; LB/RB acciones
## 1 y 2; Select abre el inventario. Las acciones sueltas las empuja con entrada.accion() al pulsar.
class Mando extends RefCounted:
	const ZONA_MUERTA := 0.2
	const BOTONES := {JOY_BUTTON_X: "atacar", JOY_BUTTON_Y: "hablar", JOY_BUTTON_B: "pocion",
		JOY_BUTTON_LEFT_SHOULDER: "accion_1", JOY_BUTTON_RIGHT_SHOULDER: "accion_2", JOY_BUTTON_BACK: "inventario"}
	var entrada: Node
	var _antes := {}

	func leer() -> Dictionary:
		var mandos := Input.get_connected_joypads()
		if mandos.is_empty():
			return {}
		var m: int = mandos[0]
		var dir := Vector2(Input.get_joy_axis(m, JOY_AXIS_LEFT_X), Input.get_joy_axis(m, JOY_AXIS_LEFT_Y))
		if dir.length() < ZONA_MUERTA:
			dir = Vector2.ZERO
		for boton in BOTONES:
			var ahora := Input.is_joy_button_pressed(m, boton)
			if ahora and not _antes.get(boton, false) and entrada:
				entrada.accion(BOTONES[boton])
			_antes[boton] = ahora
		return {"mover": dir, "saltar": Input.is_joy_button_pressed(m, JOY_BUTTON_A)}


## Visor de realidad virtual (cliente/vr.gd): el stick izquierdo ya da la dirección en el mundo.
class Visor extends RefCounted:
	var vr: Node

	func leer() -> Dictionary:
		if vr == null or not is_instance_valid(vr):
			return {}
		return {"mover_mundo": vr.direccion(), "saltar": vr.saltando()}
