extends RefCounted
## Qué propiedades de una entidad replica el servidor (red/protocolo.gd):
## "siempre": la posición oficial y el giro (pos_red, orientacion), que viajan
## en el mensaje "estado" 30 veces por segundo; los clientes interpolan.
## "al_cambiar": el resto (vida, nivel, inventario...), en el mensaje "cambio"
## solo cuando cambian.

const Sincronizador = preload("res://red/sincronizador.gd")


static func crear(siempre: Array[String], al_cambiar: Array[String]) -> Node:
	var sincronizador := Sincronizador.new()
	sincronizador.name = "Sincronizador"
	sincronizador.siempre = PackedStringArray(siempre)
	sincronizador.al_cambiar = PackedStringArray(al_cambiar)
	return sincronizador
