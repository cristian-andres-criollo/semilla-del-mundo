extends SceneTree
## Prueba suelta de red/upnp.gd contra un router (falso): imprime el resultado.
## godot --headless --path . -s pruebas/upnp_probar.gd -- 127.0.0.1:19010 7850


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var u: Node = load("res://red/upnp.gd").new()
	u.destino_ssdp = args[0]
	root.add_child(u)
	var r: Dictionary = u.abrir_ahora(int(args[1]))
	print("[Prueba UPnP] ", JSON.stringify(r))
	u.cerrar()
	quit()
