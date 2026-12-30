extends RefCounted
## Compensación del retraso al atacar (especificacion/prediccion.md), como `pos_vista` de juego.rs:
## - el servidor guarda 30 veces por segundo el último segundo de posiciones de enemigos, entidades y jugadores
##   (solo en mundos con predicción);
## - el cliente recuerda el reloj (`tic`) del último estado que recibió y lo manda al atacar (`visto`);
## - el servidor revisa el golpe con dónde estaba cada uno en ese momento (como mucho 300 ms atrás).

const MAX_MS := 300.0
const GUARDA_MS := 1000

## Servidor: [[tic, {instance_id: Vector3}], ...]
static var historial: Array = []
## Cliente: el tic del último estado recibido (-1 si ninguno).
static var ultimo_tic := -1.0


static func guardar(tic: int, nodos: Array) -> void:
	var foto := {}
	for n in nodos:
		if is_instance_valid(n):
			foto[n.get_instance_id()] = n.position
	historial.append([tic, foto])
	while not historial.is_empty() and tic - int(historial[0][0]) > GUARDA_MS:
		historial.pop_front()


## Dónde estaba `nodo` cuando lo vio quien atacó (visto ≤ 0: dónde está ahora).
static func posicion(nodo: Node3D, visto: float, ahora_tic: int) -> Vector3:
	if visto <= 0.0 or historial.is_empty():
		return nodo.position
	var objetivo := ahora_tic - clampf(ahora_tic - visto, 0.0, MAX_MS)
	var mejor: Array = historial[0]
	for h in historial:
		if absf(float(h[0]) - objetivo) < absf(float(mejor[0]) - objetivo):
			mejor = h
	return mejor[1].get(nodo.get_instance_id(), nodo.position)
