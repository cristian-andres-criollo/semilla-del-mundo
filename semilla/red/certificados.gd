extends RefCounted
## Certificados para cifrar las conexiones (Fase E):
##   - TLS en el protocolo propio (WebSocket): entre jugadores y servidores de mundo (red/red.gd).
##   - HTTPS: entre los servidores de mundo y el servicio del Nexus (nexus/).
##
## Si no se indica un certificado propio, se crea uno autofirmado la primera
## vez (una llave RSA y su certificado) y se reutiliza en los siguientes
## arranques. El certificado (.crt) es público: se puede dar a los jugadores
## para que comprueben que hablan con el servidor de verdad. La llave (.key)
## es secreta: solo debe estar en los servidores.
##
## Todos los certificados creados aquí llevan el nombre (CN) "semilla", y los
## clientes que los verifican esperan ese nombre: así sirven aunque el
## servidor cambie de IP.

const NOMBRE_COMUN := "semilla"
const BITS_RSA := 2048
const ANOS_VALIDEZ := 20

## Base por defecto del certificado de los mundos: user://tls/mundo.crt y .key
const BASE_MUNDO := "user://tls/mundo"
## Certificados de servidores en los que confía este cliente (uno o varios).
const CONFIANZA := "user://tls/confianza.crt"


## Carga el certificado y la llave. Si no existen y se permite, los crea.
## Devuelve {cert: X509Certificate, llave: CryptoKey, creado: bool} o {} si falla.
static func cargar_o_crear(ruta_cert: String, ruta_llave: String, crear := true) -> Dictionary:
	if not FileAccess.file_exists(ruta_cert) or not FileAccess.file_exists(ruta_llave):
		if not crear:
			push_error("[TLS] Falta el certificado %s o su llave %s." % [ruta_cert, ruta_llave])
			return {}
		if crear_par(ruta_cert, ruta_llave) != OK:
			return {}
		var par := _cargar(ruta_cert, ruta_llave)
		if not par.is_empty():
			par["creado"] = true
		return par
	return _cargar(ruta_cert, ruta_llave)


## Crea una llave RSA nueva y su certificado autofirmado y los escribe en disco.
## No sobrescribe archivos existentes.
static func crear_par(ruta_cert: String, ruta_llave: String) -> Error:
	if FileAccess.file_exists(ruta_cert) or FileAccess.file_exists(ruta_llave):
		return ERR_ALREADY_EXISTS
	DirAccess.make_dir_recursive_absolute(ruta_cert.get_base_dir())
	DirAccess.make_dir_recursive_absolute(ruta_llave.get_base_dir())
	var crypto := Crypto.new()
	var llave := crypto.generate_rsa(BITS_RSA)
	var ano := int(Time.get_datetime_dict_from_system(true)["year"])
	var cert: X509Certificate
	# A veces el número de serie sale con un cero de más (DER no válido) y OpenSSL,
	# Python o rustls rechazan el certificado: en ese caso se genera otro.
	for _intento in 8:
		cert = crypto.generate_self_signed_certificate(llave,
			"CN=%s,O=La Semilla del Mundo,C=CO" % NOMBRE_COMUN,
			"%d0101000000" % (ano - 1), "%d0101000000" % (ano + ANOS_VALIDEZ))
		if serie_valida(cert.save_to_string()):
			break
	# La llave primero: si algo falla a medias, no queda un certificado sin llave.
	var err := llave.save(ruta_llave)
	if err == OK:
		err = cert.save(ruta_cert)
	if err != OK:
		push_error("[TLS] No se pudo guardar el certificado en %s (error %d)." % [ruta_cert, err])
	return err


## Solo el certificado (público), para que un cliente verifique al servidor.
## Devuelve null si no se puede leer.
static func cargar_cert(ruta: String) -> X509Certificate:
	var cert := X509Certificate.new()
	if not FileAccess.file_exists(ruta) or cert.load(ruta) != OK:
		push_error("[TLS] No se pudo leer el certificado %s." % ruta)
		return null
	return cert


## Huella SHA-256 del archivo de certificado (para comprobarlo a mano:
## "AB:CD:..."), la misma que da "openssl x509 -fingerprint -sha256".
static func huella(ruta_cert: String) -> String:
	return huella_pem(FileAccess.get_file_as_string(ruta_cert))


## Huella SHA-256 del primer certificado de un texto PEM.
static func huella_pem(pem: String) -> String:
	if not pem.contains("-----BEGIN CERTIFICATE-----"):
		return "?"
	var der := Marshalls.base64_to_raw(pem.get_slice("-----BEGIN CERTIFICATE-----", 1) \
		.get_slice("-----END CERTIFICATE-----", 0).strip_edges().replace("\n", "").replace("\r", ""))
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(der)
	var hex := ctx.finish().hex_encode().to_upper()
	var partes := PackedStringArray()
	for i in range(0, hex.length(), 2):
		partes.append(hex.substr(i, 2))
	return ":".join(partes)


static func _cargar(ruta_cert: String, ruta_llave: String) -> Dictionary:
	var cert := X509Certificate.new()
	var llave := CryptoKey.new()
	if cert.load(ruta_cert) != OK or llave.load(ruta_llave) != OK:
		push_error("[TLS] El certificado %s o la llave %s no son válidos." % [ruta_cert, ruta_llave])
		return {}
	return {"cert": cert, "llave": llave, "creado": false}


# --- Mundos conocidos (confianza al primer uso, como SSH) ---------------------
# Al entrar por primera vez a un mundo por su IP, el cliente recibe el certificado
# público del mundo en la `bienvenida`, le muestra la huella a su jugador y, si
# este confía, lo recuerda aquí para «IP:puerto». Las siguientes veces solo
# acepta ese certificado: si cambia, avisa (podría ser otro servidor haciéndose pasar).

const CONOCIDOS := "user://tls/conocidos.cfg"


static func _destino(ip: String, puerto: int) -> String:
	return "%s:%d" % [ip.strip_edges().to_lower(), puerto]


## El certificado (PEM) recordado para ese mundo, o "".
static func conocido(ip: String, puerto: int) -> String:
	var cfg := ConfigFile.new()
	if cfg.load(CONOCIDOS) != OK:
		return ""
	return str(cfg.get_value("mundos", _destino(ip, puerto), ""))


static func recordar(ip: String, puerto: int, pem: String) -> Error:
	if not es_certificado(pem):
		return ERR_INVALID_DATA
	var cfg := ConfigFile.new()
	cfg.load(CONOCIDOS)
	cfg.set_value("mundos", _destino(ip, puerto), pem.strip_edges())
	DirAccess.make_dir_recursive_absolute(CONOCIDOS.get_base_dir())
	return cfg.save(CONOCIDOS)


static func olvidar(ip: String, puerto: int) -> void:
	var cfg := ConfigFile.new()
	if cfg.load(CONOCIDOS) != OK:
		return
	if cfg.has_section_key("mundos", _destino(ip, puerto)):
		cfg.erase_section_key("mundos", _destino(ip, puerto))
		cfg.save(CONOCIDOS)


## ¿Es un certificado X.509 en PEM que se puede leer?
static func es_certificado(pem: String) -> bool:
	var cert := X509Certificate.new()
	return pem.contains("BEGIN CERTIFICATE") and cert.load_from_string(pem) == OK


## ¿El número de serie del certificado está bien codificado en DER? (Sin ceros de
## relleno innecesarios al inicio, que los lectores estrictos no aceptan.)
static func serie_valida(pem: String) -> bool:
	var der := Marshalls.base64_to_raw(pem.get_slice("-----BEGIN CERTIFICATE-----", 1) \
		.get_slice("-----END CERTIFICATE-----", 0).strip_edges().replace("\n", "").replace("\r", ""))
	var i := 0
	for _paso in 2:  # entrar en Certificate y en TBSCertificate (dos SEQUENCE)
		if i >= der.size() or der[i] != 0x30:
			return false
		i = _saltar_cabecera(der, i)
	if i < der.size() and der[i] == 0xA0:  # [0] versión: saltarla entera
		var inicio := _saltar_cabecera(der, i)
		i = inicio + _largo(der, i)
	if i + 3 >= der.size() or der[i] != 0x02:  # INTEGER: el número de serie
		return false
	var contenido := _saltar_cabecera(der, i)
	var largo := _largo(der, i)
	return not (largo > 1 and der[contenido] == 0x00 and der[contenido + 1] < 0x80)


static func _largo(der: PackedByteArray, i: int) -> int:
	var b := der[i + 1]
	if b < 0x80:
		return b
	var n := 0
	for k in b & 0x7F:
		n = (n << 8) | der[i + 2 + k]
	return n


static func _saltar_cabecera(der: PackedByteArray, i: int) -> int:
	var b := der[i + 1]
	return i + 2 + (0 if b < 0x80 else b & 0x7F)
