extends RefCounted
## Reglas de combate de Cardinal. Solo el servidor las usa para decidir resultados.
## Al estar en un solo lugar, cambiar el balance del juego es cambiar este archivo.

const EXP_BASE_POR_NIVEL := 20
const VIDA_POR_NIVEL := 10
const ATAQUE_POR_NIVEL := 2
const DEFENSA_POR_NIVEL := 1


## Daño = ataque - defensa, con una pequeña variación. Siempre al menos 1.
static func calcular_danio(ataque: int, defensa: int) -> int:
	return maxi(1, ataque - defensa + randi_range(-1, 2))


## Experiencia necesaria para pasar del nivel actual al siguiente.
static func exp_para_subir(nivel: int) -> int:
	return EXP_BASE_POR_NIVEL * nivel
