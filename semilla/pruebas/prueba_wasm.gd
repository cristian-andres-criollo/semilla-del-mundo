extends SceneTree
## El intérprete de WebAssembly (core/wasm.gd, especificacion/wasm.md) con los casos compartidos con
## el Cardinal de Rust (especificacion/casos_wasm.json, verificados con wasmtime).
## Uso: godot --headless --path semilla -s res://pruebas/prueba_wasm.gd

const Wasm = preload("res://core/wasm.gd")

var _fallos := 0
var _bien := 0


func _init() -> void:
	var casos: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://../especificacion/casos_wasm.json"))
	for m in casos["modulos"]:
		_modulo(m)
	print("  %d llamadas bien" % _bien)
	_rapidez()
	print("\nRESULTADO: %s (%d fallos)" % ["TODO BIEN" if _fallos == 0 else "HAY FALLOS", _fallos])
	quit(_fallos)


func _modulo(m: Dictionary) -> void:
	var anf := {"variables": {}, "pedidos": []}
	var r := Wasm.cargar(_hex(m["wasm"]), anf)
	if m.has("error"):
		_comprobar(not r["ok"] and r["motivo"] == m["error"], "%s → error «%s»%s" % [m["nombre"], m["error"],
			"" if not r["ok"] and r["motivo"] == m["error"] else " (dio «%s»)" % r.get("motivo", "nada")])
		return
	if not r["ok"]:
		_comprobar(false, "%s se carga (dio «%s»)" % [m["nombre"], r["motivo"]])
		return
	var modulo = r["modulo"]
	if m.has("pedidos_inicio"):
		_comprobar(_json(anf["pedidos"]) == m["pedidos_inicio"], "%s: pedidos al empezar" % m["nombre"])
	var fallos_antes := _fallos
	for ll in m["llamadas"]:
		var args := []
		for a in ll["args"]:
			args.append(Wasm.leer_valor(a))
		var a2 := {"variables": ll.get("variables", {}).duplicate(), "pedidos": []}
		var s: Dictionary = modulo.llamar(ll["funcion"], args, a2)
		var que := "%s: %s(%s)" % [m["nombre"], ll["funcion"], ", ".join(ll["args"])]
		if ll.has("trampa"):
			if s["ok"] or s["motivo"] != ll["trampa"]:
				_falla("%s → trampa «%s» (dio %s)" % [que, ll["trampa"], s])
				continue
		elif not s["ok"]:
			_falla("%s → %s (trampa «%s»)" % [que, ll["resultado"], s["motivo"]])
			continue
		else:
			var tipos: Array = modulo.firma_de(ll["funcion"])[1]
			var dio := []
			for k in tipos.size():
				dio.append(Wasm.mostrar(tipos[k], s["valores"][k]))
			if dio != ll["resultado"]:
				_falla("%s → %s (dio %s)" % [que, ll["resultado"], dio])
				continue
		if ll.has("pasos") and modulo.pasos != int(ll["pasos"]):
			_falla("%s: %d pasos (dio %d)" % [que, ll["pasos"], modulo.pasos])
			continue
		if ll.has("pedidos") and _json(a2["pedidos"]) != ll["pedidos"]:
			_falla("%s: pedidos %s (dio %s)" % [que, ll["pedidos"], a2["pedidos"]])
			continue
		_bien += 1
	if _fallos == fallos_antes:
		print("  OK    %s (%d llamadas)" % [m["nombre"], m["llamadas"].size()])


## Cuántos pasos por segundo da el intérprete en esta máquina (solo informa).
func _rapidez() -> void:
	var casos: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://../especificacion/casos_wasm.json"))
	for m in casos["modulos"]:
		if m["nombre"] == "llamadas, recursión y tabla":
			var modulo = Wasm.cargar(_hex(m["wasm"]), {})["modulo"]
			var t := Time.get_ticks_usec()
			var s: Dictionary = modulo.llamar("fib", [16], {})
			var us := Time.get_ticks_usec() - t
			print("  rapidez: fib(16) = %s en %d pasos y %.1f ms (%.0f pasos por segundo)" % [
				s["valores"], modulo.pasos, us / 1000.0, modulo.pasos / (us / 1e6)])


func _hex(h: String) -> PackedByteArray:
	return h.hex_decode()


func _json(v: Variant) -> Variant:
	return JSON.parse_string(JSON.stringify(v))


func _falla(texto: String) -> void:
	_fallos += 1
	if _fallos <= 40:
		print("  FALLO " + texto)


func _comprobar(ok: bool, texto: String) -> void:
	if ok:
		print("  OK    " + texto)
	else:
		_falla(texto)
