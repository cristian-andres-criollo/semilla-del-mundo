extends SceneTree
## Ayudante de pruebas/prueba_confianza.sh: olvida un mundo conocido, o (con --falso)
## recuerda para él un certificado nuevo que no es el suyo.
## godot --headless --path . --script res://pruebas/confianza_olvidar.gd -- IP PUERTO [--falso]

const Certificados = preload("res://red/certificados.gd")


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var ip := args[0]
	var puerto := int(args[1])
	Certificados.olvidar(ip, puerto)
	if "--falso" in args:
		var crypto := Crypto.new()
		var llave := crypto.generate_rsa(2048)
		var cert := crypto.generate_self_signed_certificate(llave, "CN=semilla,O=Impostor,C=CO")
		Certificados.recordar(ip, puerto, cert.save_to_string())
	quit()
