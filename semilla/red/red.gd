extends Node
## Capa de red (autoload "Red").
## Crea el servidor o conecta un cliente con el protocolo propio de la Semilla
## (WebSocket + TLS + JSON, ver red/protocolo.gd y especificacion/protocolo.md),
## y guarda el estado que debe sobrevivir cuando la escena se recarga (por
## ejemplo, al viajar entre mundos).

const Nexus = preload("res://nexus/nexus.gd")
const Certificados = preload("res://red/certificados.gd")
const Avatares = preload("res://red/avatares.gd")
const RecursosRed = preload("res://red/recursos_red.gd")
const Relevo = preload("res://red/relevo.gd")

const PUERTO_POR_DEFECTO := 7777

## Conexión de prueba a un mundo que este cliente aún no conoce (o cuyo certificado
## ya no coincide): hay que preguntarle al jugador si confía en este certificado.
## `cambio`: el mundo era conocido y su certificado cambió (¡cuidado!).
signal confirmar_certificado(ip: String, puerto: int, huella: String, pem: String, cambio: bool)

## Argumentos de la línea de comandos ("--clave=valor" / "--bandera").
var opciones := {}
## Lo que se le pide a la cuenta al entrar (JSON): {"nueva": …} o {"recuperacion": …}.
## Se manda una vez y se borra (cliente/main.gd). Nunca se escribe en disco.
var cuenta_pedido := ""
## La contraseña que queda si el Nexus confirma el cambio («Contraseña cambiada.»).
var contrasena_pendiente := ""


## La próxima vez que entre a un mundo, la contraseña `actual` se cambia por `nueva`.
func pedir_cambio_contrasena(actual: String, nueva: String) -> void:
	contrasena = actual
	contrasena_pendiente = nueva
	cuenta_pedido = JSON.stringify({"nueva": nueva})


## Olvidó la contraseña: la próxima vez que entre, con el código pone `nueva`.
func pedir_recuperacion(codigo: String, nueva: String) -> void:
	contrasena = nueva
	cuenta_pedido = JSON.stringify({"recuperacion": codigo})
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
## Certificado del Nexus remoto en el que confiar (--nexus-cert, con https://).
var nexus_cert := ""
## Dirección que los servidores anuncian en el Nexus para que otros lleguen.
var ip_publica := "127.0.0.1"
var puerto_actual := PUERTO_POR_DEFECTO
## Si no está vacío, al recargar la escena se conecta a {ip, puerto, nombre, pase, cert}.
var viaje_pendiente := {}
## Pase de viaje que dio el mundo de origen: el de destino lo acepta en lugar de la
## contraseña (una vez). Así entran también los visitantes de otras Semillas.
var pase_viaje := ""
## Certificado del mundo de destino que dio el mundo de origen (viajes a otra
## Semilla, cuyo certificado este jugador no tiene): se confía en él para ese viaje.
var cert_viaje := ""
## Último aviso recibido (se muestra en el menú si nos desconectan).
var ultimo_aviso := ""
## La red de la escena actual (red/protocolo.gd); la crea cliente/main.gd.
var protocolo: MultiplayerAPIExtension
## Cifrado TLS (Fase E). Activo salvo con --sin-cifrado (servidor y clientes
## deben coincidir: un cliente sin cifrado no entra en un servidor cifrado).
var cifrado := true
## Servidor: certificado y llave (--cert / --llave). Por defecto se crean solos.
var ruta_cert := Certificados.BASE_MUNDO + ".crt"
var ruta_llave := Certificados.BASE_MUNDO + ".key"
## Cliente: certificado del servidor en el que confiar (--cert-servidor).
## Sin él se confía en los de user://tls (ver _opciones_cliente).
var cert_servidor := ""
## Realidad virtual activa (OpenXR con visor; ver cliente/vr.gd).
var vr_activo := false
## Huella del avatar VRM de este jugador ("" = cápsula). Ver red/avatares.gd.
var avatar := ""
## «Publicar mi mundo» (cliente/publicar.gd): el servidor que arrancó el juego.
## Vive aquí para sobrevivir a los cambios de escena; se detiene al cerrar el juego.
var publicador: Node
## Mundo que el editor debe abrir ("" = mundo nuevo).
var editar_mundo := ""
## Si no está vacío, la escena principal arranca como anfitrión de este mundo
## para probarlo desde el editor (F5 vuelve al editor).
var mundo_en_prueba := ""
## «Probar aquí» (S24): dónde aparece el jugador en la prueba (null = el punto de aparición del mundo).
var prueba_aparecer: Variant = null
## La cámara del editor antes de probar, para dejarla igual al volver: {mundo, pos, yaw, pitch, distancia}.
var camara_editor := {}


func _ready() -> void:
	publicador = load("res://cliente/publicar.gd").new()
	publicador.name = "Publicador"
	add_child(publicador)
	for arg in OS.get_cmdline_user_args():
		if not arg.begins_with("--"):
			continue
		var partes := arg.trim_prefix("--").split("=", true, 1)
		opciones[partes[0]] = partes[1] if partes.size() > 1 else true
	# Investigación: --sonda=ARCHIVO.json registra el acoplamiento dinámico (herramientas/
	# no va en los ejecutables publicados, así que ahí esta opción no hace nada).
	if opciones.get("sonda") is String and ResourceLoader.exists("res://herramientas/sonda_acoplamiento.gd"):
		var sonda: Node = load("res://herramientas/sonda_acoplamiento.gd").new()
		sonda.ruta = opciones["sonda"]
		add_child(sonda)
	nombre_jugador = str(opciones.get("nombre", "Jugador%d" % randi_range(1000, 9999)))
	ip_publica = str(opciones.get("ip-publica", "127.0.0.1"))
	contrasena = str(opciones.get("contrasena", ""))
	# --contrasena-nueva=X: la cambia al entrar (con la actual en --contrasena).
	# --recuperar=CODIGO: olvidó la contraseña; --contrasena pasa a ser la nueva.
	if opciones.get("recuperar") is String:
		cuenta_pedido = JSON.stringify({"recuperacion": opciones["recuperar"]})
	elif opciones.get("contrasena-nueva") is String:
		pedir_cambio_contrasena(contrasena, opciones["contrasena-nueva"])
	var nexus: Variant = opciones.get("nexus")
	if nexus is String and (nexus.begins_with("http://") or nexus.begins_with("https://")):
		nexus_url = nexus
	elif nexus is String:
		Nexus.raiz = nexus
	nexus_clave = str(opciones.get("nexus-clave", ""))
	if opciones.get("nexus-cert") is String:
		nexus_cert = opciones["nexus-cert"]
	cifrado = not opciones.has("sin-cifrado")
	if opciones.get("recursos") is String:
		RecursosRed.carpeta = opciones["recursos"]
	if opciones.get("avatares") is String:
		Avatares.carpeta = opciones["avatares"]
	if opciones.has("sin-avatar"):
		Avatares.quitar()
	elif opciones.get("avatar") is String:
		var r := Avatares.elegir(opciones["avatar"])
		if r["ok"]:
			print("[Avatares] Avatar elegido: '%s'." % r["titulo"])
		else:
			push_warning("[Avatares] " + str(r["motivo"]))
	avatar = Avatares.elegido()
	if opciones.get("cert") is String:
		ruta_cert = opciones["cert"]
	if opciones.get("llave") is String:
		ruta_llave = opciones["llave"]
	if opciones.get("cert-servidor") is String:
		cert_servidor = opciones["cert-servidor"]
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
	var tls: TLSOptions = null
	var detalle := "SIN CIFRAR (--sin-cifrado)"
	if cifrado:
		# Con --cert/--llave propios no se crea nada: deben existir.
		var propios := opciones.get("cert") is String or opciones.get("llave") is String
		var par := Certificados.cargar_o_crear(ruta_cert, ruta_llave, not propios)
		if par.is_empty():
			return ERR_FILE_CANT_OPEN
		tls = TLSOptions.server(par["llave"], par["cert"])
		protocolo.cert_publico = FileAccess.get_file_as_string(ruta_cert)
		detalle = "cifrado TLS, certificado %s%s, huella %s" % [ProjectSettings.globalize_path(ruta_cert),
			" (recién creado)" if par["creado"] else "", Certificados.huella(ruta_cert)]
	var err: Error = protocolo.servidor(puerto, tls)
	if err != OK:
		push_error("[Red] No se pudo abrir el puerto %d (error %d)" % [puerto, err])
		return err
	puerto_actual = puerto
	print("[Red] Servidor escuchando en el puerto %d (protocolo Semilla %d sobre WebSocket, %s)" % [
		puerto, protocolo.VERSION, detalle])
	return OK


## Servidor de relevo (host:puerto) para entrar con un código: --relevo= o Ajustes.
func direccion_relevo() -> String:
	if opciones.get("relevo") is String:
		return opciones["relevo"]
	var cfg := ConfigFile.new()
	cfg.load("user://inicio.cfg")
	return str(cfg.get_value("ajustes", "relevo", ""))


## Con un código (SEMILLA-4F7K) se entra por un puente local hacia el relevo; con una IP,
## directo. Devuelve [ip, puerto] a los que se conecta el WebSocket ([] si falla).
func _direccion_real(ip: String, puerto: int) -> Array:
	if not Relevo.es_codigo(ip):
		return [ip, puerto]
	var relevo := direccion_relevo()
	if relevo == "":
		push_error("[Red] Para entrar con un código hace falta un servidor de relevo (Ajustes → Relevo, o --relevo=IP:PUERTO).")
		return []
	var puente: Node = Relevo.new()
	add_child(puente)
	var local: int = puente.abrir_jugador(relevo, ip)
	if local == 0:
		puente.queue_free()
		return []
	puente.fallo.connect(func(motivo: String) -> void: print("[Relevo] No se pudo entrar con el código %s: %s" % [ip.to_upper(), motivo]))
	return ["127.0.0.1", local]


func unirse(ip: String, puerto: int = PUERTO_POR_DEFECTO) -> Error:
	var tls: TLSOptions = null
	var detalle := "sin cifrar"
	if Relevo.es_codigo(ip):
		ip = ip.strip_edges().to_upper()
		puerto = 0   # con código, el certificado se recuerda por el código (no hay IP ni puerto)
	ultimo_destino = {"ip": ip, "puerto": puerto, "conocido": false}
	if cifrado and cert_servidor == "" and not cert_viaje.contains("BEGIN CERTIFICATE"):
		ultimo_destino["conocido"] = Certificados.conocido(ip, puerto) != ""
		if not ultimo_destino["conocido"] and not _es_propio(ip):
			return sondear(ip, puerto, false)
	if cifrado:
		tls = _opciones_cliente(ip, puerto)
		if tls == null:
			return ERR_FILE_CANT_OPEN
		detalle = "cifrado TLS, verificando el certificado del servidor"
	var real := _direccion_real(ip, puerto)
	if real.is_empty():
		return ERR_CANT_CONNECT
	var anfitrion := "[%s]" % real[0] if str(real[0]).contains(":") else str(real[0])
	var url := "%s://%s:%d/semilla" % ["wss" if cifrado else "ws", anfitrion, real[1]]
	var err: Error = protocolo.cliente(url, tls)
	if err != OK:
		push_error("[Red] No se pudo crear el cliente hacia %s:%d (error %d)" % [ip, puerto, err])
		return err
	puerto_actual = puerto
	if puerto == 0:
		print("[Red] Conectando con el código %s por el relevo %s (%s) ..." % [ip, direccion_relevo(), detalle])
	else:
		print("[Red] Conectando a %s:%d (%s) ..." % [ip, puerto, detalle])
	return OK


## Último destino al que se intentó entrar: {ip, puerto, conocido}.
var ultimo_destino := {}
var _al_sondear: Callable


## ¿Es un servidor de esta misma PC con el certificado que crea el juego?
func _es_propio(ip: String) -> bool:
	return ip in ["127.0.0.1", "localhost", "::1"] and FileAccess.file_exists(Certificados.BASE_MUNDO + ".crt")


## Conexión de prueba (sin verificar el certificado ni presentarse: no se manda
## la contraseña) para conocer el certificado del mundo. Al llegar, emite
## `confirmar_certificado` y el juego le pregunta al jugador.
func sondear(ip: String, puerto: int, cambio: bool) -> Error:
	var real := _direccion_real(ip, puerto)
	if real.is_empty():
		return ERR_CANT_CONNECT
	var anfitrion := "[%s]" % real[0] if str(real[0]).contains(":") else str(real[0])
	protocolo.sondeo = true
	var err: Error = protocolo.cliente("wss://%s:%d/semilla" % [anfitrion, real[1]], TLSOptions.client_unsafe())
	if err != OK:
		protocolo.sondeo = false
		return err
	if _al_sondear.is_valid() and protocolo.certificado_recibido.is_connected(_al_sondear):
		protocolo.certificado_recibido.disconnect(_al_sondear)
	_al_sondear = func(pem: String) -> void:
		if not Certificados.es_certificado(pem):
			push_error("[Red] El mundo %s:%d no envía su certificado (¿versión antigua?). Pídele el .crt al dueño." % [ip, puerto])
			confirmar_certificado.emit(ip, puerto, "", "", cambio)
			return
		if cambio and Certificados.huella_pem(pem) == Certificados.huella_pem(Certificados.conocido(ip, puerto)):
			# El certificado no cambió: el fallo era otra cosa.
			confirmar_certificado.emit(ip, puerto, "", "", false)
			return
		confirmar_certificado.emit(ip, puerto, Certificados.huella_pem(pem), pem, cambio)
	protocolo.certificado_recibido.connect(_al_sondear, CONNECT_ONE_SHOT)
	print("[Red] Conociendo el mundo %s:%d (su certificado) ..." % [ip, puerto])
	return OK


func cerrar() -> void:
	if protocolo:
		protocolo.cerrar()
	if multiplayer.multiplayer_peer and not multiplayer.multiplayer_peer is OfflineMultiplayerPeer:
		multiplayer.multiplayer_peer.close()
		multiplayer.multiplayer_peer = null


# --- Edición colaborativa (editor/colaboracion.gd) ---------------------------
# La sesión de edición habla el mismo protocolo propio que el juego (WebSocket +
# TLS + JSON) con sus propios mensajes: especificacion/editor.md. Usa los mismos
# certificados que los mundos.

## Anfitrión: abre la sesión en el puerto con la capa de red del editor.
func iniciar_servidor_editor(api: MultiplayerAPIExtension, puerto: int) -> Error:
	var tls: TLSOptions = null
	if cifrado:
		var propios := opciones.get("cert") is String or opciones.get("llave") is String
		var par := Certificados.cargar_o_crear(ruta_cert, ruta_llave, not propios)
		if par.is_empty():
			return ERR_FILE_CANT_OPEN
		tls = TLSOptions.server(par["llave"], par["cert"])
	var err: Error = api.servidor(puerto, tls)
	if err != OK:
		push_error("[Red] No se pudo abrir el puerto %d (error %d)" % [puerto, err])
		return err
	print("[Red] Sesión de edición en el puerto %d (protocolo Semilla %d para el editor sobre WebSocket, %s)" % [
		puerto, api.VERSION, "cifrado TLS" if cifrado else "SIN CIFRAR"])
	return OK


## Invitado: se conecta a la sesión de edición de otro creador.
func unirse_editor(api: MultiplayerAPIExtension, ip: String, puerto: int) -> Error:
	var tls: TLSOptions = null
	if cifrado:
		tls = _opciones_cliente()
		if tls == null:
			return ERR_FILE_CANT_OPEN
	var anfitrion := "[%s]" % ip if ip.contains(":") else ip
	var url := "%s://%s:%d/semilla-editor" % ["wss" if cifrado else "ws", anfitrion, puerto]
	var err: Error = api.cliente(url, tls)
	if err != OK:
		push_error("[Red] No se pudo crear el cliente hacia %s:%d (error %d)" % [ip, puerto, err])
		return err
	print("[Red] Uniéndose a la sesión de edición de %s:%d (%s) ..." % [ip, puerto,
		"cifrado TLS, verificando el certificado del anfitrión" if cifrado else "sin cifrar"])
	return OK


## El cliente solo acepta servidores cuyo certificado conoce (así nadie puede
## hacerse pasar por el servidor).
##   - Con --cert-servidor=RUTA confía SOLO en los certificados de ese archivo.
##   - Si no, en los de user://tls/confianza.crt (puedes pegar ahí varios, uno
##     tras otro) y en user://tls/mundo.crt (el de los servidores de esta PC).
## Devuelve null si no hay ninguno.
func _opciones_cliente(ip := "", puerto := 0) -> TLSOptions:
	var pem := ""
	var rutas: Array[String] = [Certificados.CONFIANZA, Certificados.BASE_MUNDO + ".crt"]
	if ip != "" and cert_servidor == "":
		var recordado := Certificados.conocido(ip, puerto)
		if recordado != "":
			pem += recordado + "\n"
			rutas = []  # un mundo conocido: solo su certificado recordado
	if cert_servidor != "":
		rutas = [cert_servidor]
	if cert_viaje.contains("BEGIN CERTIFICATE"):
		pem += cert_viaje.strip_edges() + "\n"
	for ruta in rutas:
		if FileAccess.file_exists(ruta):
			pem += FileAccess.get_file_as_string(ruta).strip_edges() + "\n"
		elif ruta == cert_servidor:
			push_error("[Red] No existe el certificado %s (--cert-servidor)." % ruta)
			return null
	var cert := X509Certificate.new()
	if pem.strip_edges() == "" or cert.load_from_string(pem) != OK:
		push_error("[Red] No hay certificado del servidor: pídele el .crt al dueño y usa --cert-servidor=ARCHIVO, o cópialo a %s." % [
			ProjectSettings.globalize_path(Certificados.CONFIANZA)])
		return null
	return TLSOptions.client(cert, Certificados.NOMBRE_COMUN)
