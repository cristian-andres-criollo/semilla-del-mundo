extends RefCounted
## Reglas de combate de Cardinal. Solo el servidor las usa para decidir resultados.
## Al estar en un solo lugar, cambiar el balance del juego es cambiar este archivo.

const EXP_BASE_POR_NIVEL := 20
const BASE_POR_DEFECTO := {"vida": 100, "ataque": 10, "defensa": 2}
const CRECIMIENTO_POR_DEFECTO := {"vida": 10, "ataque": 2, "defensa": 1}


## Daño = ataque - defensa, con una pequeña variación. Siempre al menos 1.
static func calcular_danio(ataque: int, defensa: int) -> int:
	return maxi(1, ataque - defensa + randi_range(-1, 2))


## Experiencia necesaria para pasar del nivel actual al siguiente.
static func exp_para_subir(nivel: int) -> int:
	return EXP_BASE_POR_NIVEL * nivel


## CONVERSIÓN DE LA SEMILLA:
## el nivel del personaje es universal (viaja entre mundos), pero cada mundo
## decide qué significa ese nivel según sus reglas (.seed → "jugador").
##   estadística = base del mundo + (nivel - 1) × crecimiento del mundo
static func stats_para_nivel(reglas: Dictionary, nivel: int) -> Dictionary:
	var crecimiento: Dictionary = reglas.get("por_nivel", {})
	var resultado := {}
	for stat in ["vida", "ataque", "defensa"]:
		var base := int(reglas.get(stat, BASE_POR_DEFECTO[stat]))
		var extra := int(crecimiento.get(stat, CRECIMIENTO_POR_DEFECTO[stat]))
		resultado[stat] = base + (nivel - 1) * extra
	return resultado
