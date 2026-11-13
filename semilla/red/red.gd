extends Node
## Capa de red (autoload "Red").
## Crea el servidor o conecta un cliente usando ENet, y guarda el estado que
## debe sobrevivir cuando la escena se recarga (por ejemplo, al viajar entre mundos).

const Nexus = preload("res://nexus/nexus.gd")

const PUERTO_POR_DEFECTO := 7777
const MAX_JUGADORES := 32

## Argumentos de la línea de comandos ("--clave=valor" / "--bandera").
var opciones := {}
## true después de aplicar el modo de arranque una vez (no repetir tras recargar).
var arranque_hecho := false
## Nombre con el que este cliente se presenta ante los mundos.
var nombre_jugador := ""
## Contraseña del personaje. Solo se guarda en memoria (para volver a
## presentarse al viajar entre mundos); nunca se escribe en disco.
var contrasena := ""
## Nexus remoto (--nexus=http://IP:7800) y su clave; "" = carpeta local.
var nexus_url := ""
var nexus_clave := ""
## Dirección que los servidores anuncian en el Nexus para que otros lleguen.
var ip_publica := "127.0.0.1"
var puerto_actual := PUERTO_POR_DEFECTO
## Si no está vacío, al recargar la escena se conecta a {ip, puerto, nombre}.
var viaje_pendiente := {}
## Último aviso recibido (se muestra en el menú si nos desconectan).
var ultimo_aviso := ""
## Mundo que el editor debe abrir ("" = mundo nuevo).
var editar_mundo := ""
## Si no está vacío, la escena principal arranca como anfitrión de este mundo
## para probarlo desde el editor (F5 vuelve al editor).
var mundo_en_prueba := ""


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if not arg.begins_with("--"):
			continue
		var partes := arg.trim_prefix("--").split("=", true, 1)
		opciones[partes[0]] = partes[1] if partes.size() > 1 else true
	nombre_jugador = str(opciones.get("nombre", "Jugador%d" % randi_range(1000, 9999)))
	ip_publica = str(opciones.get("ip-publica", "127.0.0.1"))
	contrasena = str(opciones.get("contrasena", ""))
	var nexus: Variant = opciones.get("nexus")
	if nexus is String and (nexus.begins_with("http://") or nexus.begins_with("https://")):
		nexus_url = nexus
	elif nexus is String:
		Nexus.raiz = nexus
	nexus_clave = str(opciones.get("nexus-clave", ""))
	if opciones.get("captura") is String:
		_capturar(opciones["captura"], float(opciones.get("captura-espera", 3.0)))
	if opciones.get("salir-tras") is String:
		_salir_tras(float(opciones["salir-tras"]))


## Pruebas: --salir-tras=SEGUNDOS se desconecta ordenadamente y cierra el juego,
## para que el servidor guarde el progreso al instante (como un jugador que sale).
func _salir_tras(segundos: float) -> void:
	await get_tree().create_timer(segundos).timeout
	print("[Red] Saliendo ordenadamente tras %.0f s." % segundos)
	cerrar()
	await get_tree().create_timer(0.5).timeout
	get_tree().quit()


## Pruebas: --captura=archivo.png [--captura-espera=SEGUNDOS] guarda una
## imagen de la pantalla y cierra el juego.
func _capturar(ruta: String, espera: float) -> void:
	await get_tree().create_timer(espera).timeout
	get_viewport().get_texture().get_image().save_png(ruta)
	print("[Red] Captura guardada en %s" % ruta)
	get_tree().quit()


func iniciar_servidor(puerto: int = PUERTO_POR_DEFECTO) -> Error:
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_server(puerto, MAX_JUGADORES)
	if err != OK:
		push_error("[Red] No se pudo abrir el puerto %d (error %d)" % [puerto, err])
		return err
	multiplayer.multiplayer_peer = peer
	puerto_actual = puerto
	print("[Red] Servidor escuchando en el puerto %d" % puerto)
	return OK


func unirse(ip: String, puerto: int = PUERTO_POR_DEFECTO) -> Error:
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_client(ip, puerto)
	if err != OK:
		push_error("[Red] No se pudo crear el cliente hacia %s:%d (error %d)" % [ip, puerto, err])
		return err
	multiplayer.multiplayer_peer = peer
	puerto_actual = puerto
	print("[Red] Conectando a %s:%d ..." % [ip, puerto])
	return OK


func cerrar() -> void:
	if multiplayer.multiplayer_peer:
		multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = null
