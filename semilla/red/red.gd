extends Node
## Capa de red (autoload "Red").
## Crea el servidor o conecta un cliente usando ENet.
## Es la única parte del proyecto que sabe "cómo" se conectan las máquinas;
## el resto solo usa la API de alto nivel de Godot (RPC, Spawner, Synchronizer).

const PUERTO_POR_DEFECTO := 7777
const MAX_JUGADORES := 32


func iniciar_servidor(puerto: int = PUERTO_POR_DEFECTO) -> Error:
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_server(puerto, MAX_JUGADORES)
	if err != OK:
		push_error("[Red] No se pudo abrir el puerto %d (error %d)" % [puerto, err])
		return err
	multiplayer.multiplayer_peer = peer
	print("[Red] Servidor escuchando en el puerto %d" % puerto)
	return OK


func unirse(ip: String, puerto: int = PUERTO_POR_DEFECTO) -> Error:
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_client(ip, puerto)
	if err != OK:
		push_error("[Red] No se pudo crear el cliente hacia %s:%d (error %d)" % [ip, puerto, err])
		return err
	multiplayer.multiplayer_peer = peer
	print("[Red] Conectando a %s:%d ..." % [ip, puerto])
	return OK


func cerrar() -> void:
	if multiplayer.multiplayer_peer:
		multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = null
