extends RefCounted
## Ayuda para crear un MultiplayerSynchronizer por código.
## "siempre": propiedades que se envían cada frame (ej. posición).
## "al_cambiar": propiedades que solo se envían cuando cambian (ej. vida, nivel).
## Las de "siempre" se envían ENVIOS_POR_SEGUNDO veces por segundo; los clientes
## interpolan entre envíos, así el movimiento se ve fluido sin saturar la red.

const ENVIOS_POR_SEGUNDO := 30.0


static func crear(siempre: Array[String], al_cambiar: Array[String]) -> MultiplayerSynchronizer:
	var config := SceneReplicationConfig.new()
	for propiedad in siempre:
		var ruta := NodePath(".:" + propiedad)
		config.add_property(ruta)
		config.property_set_replication_mode(ruta, SceneReplicationConfig.REPLICATION_MODE_ALWAYS)
	for propiedad in al_cambiar:
		var ruta := NodePath(".:" + propiedad)
		config.add_property(ruta)
		config.property_set_replication_mode(ruta, SceneReplicationConfig.REPLICATION_MODE_ON_CHANGE)
	var sincronizador := MultiplayerSynchronizer.new()
	sincronizador.name = "Sincronizador"
	sincronizador.replication_config = config
	sincronizador.replication_interval = 1.0 / ENVIOS_POR_SEGUNDO
	return sincronizador
