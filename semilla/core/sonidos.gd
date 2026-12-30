extends RefCounted
## Efectos de sonido sintetizados al vuelo (sin archivos): golpe, daño, ataque, recoger,
## subir de nivel, derrota y clic. Cada sonido se genera una sola vez y se guarda.
## En un servidor sin pantalla no suenan. El volumen se elige en Ajustes (0 a 100).

const ARCHIVO := "user://inicio.cfg"
const TASA := 22050
const NOMBRES := ["golpe", "dano", "ataque", "recoger", "nivel", "derrota", "clic", "mision"]

static var _cache := {}
static var _volumen := -1
static var _volumen_musica := -1


## Suena en la posición de `nodo` (3D) o en toda la pantalla si nodo es null o no es 3D.
static func tocar(nombre: String, nodo: Node = null, tono := 1.0) -> void:
	if DisplayServer.get_name() == "headless" or volumen() == 0:
		return
	var arbol := Engine.get_main_loop() as SceneTree
	if arbol == null or arbol.root == null:
		return
	var flujo := sonido(nombre)
	if flujo == null:
		return
	var db := linear_to_db(volumen() / 100.0) - 4.0
	if nodo is Node3D and (nodo as Node3D).is_inside_tree():
		var r3 := AudioStreamPlayer3D.new()
		r3.stream = flujo
		r3.volume_db = db + 4.0
		r3.unit_size = 8.0
		r3.max_distance = 45.0
		r3.pitch_scale = tono * randf_range(0.94, 1.06)
		var padre: Node = arbol.current_scene if arbol.current_scene else arbol.root
		padre.add_child(r3)
		r3.global_position = (nodo as Node3D).global_position + Vector3.UP
		r3.finished.connect(r3.queue_free)
		r3.play()
	else:
		var r := AudioStreamPlayer.new()
		r.stream = flujo
		r.volume_db = db
		r.pitch_scale = tono
		arbol.root.add_child(r)
		r.finished.connect(r.queue_free)
		r.play()


static func volumen() -> int:
	if _volumen < 0:
		var cfg := ConfigFile.new()
		cfg.load(ARCHIVO)
		_volumen = clampi(int(cfg.get_value("ajustes", "volumen_efectos", 70)), 0, 100)
	return _volumen


static func guardar_volumen(v: int) -> void:
	_volumen = clampi(v, 0, 100)
	var cfg := ConfigFile.new()
	cfg.load(ARCHIVO)
	cfg.set_value("ajustes", "volumen_efectos", _volumen)
	cfg.save(ARCHIVO)


## Volumen de la música y el sonido ambiente (core/ambiente_sonoro.gd), 0 a 100.
static func volumen_musica() -> int:
	if _volumen_musica < 0:
		var cfg := ConfigFile.new()
		cfg.load(ARCHIVO)
		_volumen_musica = clampi(int(cfg.get_value("ajustes", "volumen_musica", 50)), 0, 100)
	return _volumen_musica


static func guardar_volumen_musica(v: int) -> void:
	_volumen_musica = clampi(v, 0, 100)
	var cfg := ConfigFile.new()
	cfg.load(ARCHIVO)
	cfg.set_value("ajustes", "volumen_musica", _volumen_musica)
	cfg.save(ARCHIVO)


static func sonido(nombre: String) -> AudioStreamWAV:
	if not _cache.has(nombre):
		var muestras := _sintetizar(nombre)
		if muestras.is_empty():
			return null
		_cache[nombre] = _wav(muestras)
	return _cache[nombre]


static func _sintetizar(nombre: String) -> PackedFloat32Array:
	match nombre:
		"golpe":   # golpe seco: ruido corto + un golpe grave que baja
			return _mezcla([_ruido(0.09, 0.8, 35.0), _barrido(170.0, 60.0, 0.14, 0.9, 22.0)])
		"dano":    # recibir daño: más grave y áspero
			return _mezcla([_ruido(0.12, 0.6, 25.0), _barrido(120.0, 45.0, 0.2, 1.0, 14.0, true)])
		"ataque":  # tajo al aire: ruido que se filtra hacia agudo
			return _soplo(0.18, 0.55)
		"recoger": # dos notas que suben
			return _secuencia([[880.0, 0.07], [1318.5, 0.12]], 0.45)
		"mision":  # tres notas suaves
			return _secuencia([[659.3, 0.09], [784.0, 0.09], [1046.5, 0.22]], 0.4)
		"nivel":   # arpegio mayor brillante
			return _secuencia([[523.3, 0.08], [659.3, 0.08], [784.0, 0.08], [1046.5, 0.35]], 0.42, true)
		"derrota": # el enemigo se deshace: pop que baja + chispa
			return _mezcla([_barrido(600.0, 90.0, 0.28, 0.8, 9.0), _ruido(0.2, 0.35, 14.0)])
		"clic":
			return _barrido(1900.0, 1200.0, 0.035, 0.35, 70.0)
	return PackedFloat32Array()


static func _wav(muestras: PackedFloat32Array) -> AudioStreamWAV:
	var datos := PackedByteArray()
	datos.resize(muestras.size() * 2)
	for i in muestras.size():
		datos.encode_s16(i * 2, int(clampf(muestras[i], -1.0, 1.0) * 32000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = TASA
	w.stereo = false
	w.data = datos
	return w


## Tono que va de f0 a f1 Hz con caída exponencial.
static func _barrido(f0: float, f1: float, dur: float, amp: float, caida: float, cuadrada := false) -> PackedFloat32Array:
	var n := int(dur * TASA)
	var s := PackedFloat32Array()
	s.resize(n)
	var fase := 0.0
	for i in n:
		var t := float(i) / TASA
		var f := lerpf(f0, f1, t / dur)
		fase += TAU * f / TASA
		var v := sin(fase)
		if cuadrada:
			v = clampf(v * 2.5, -1.0, 1.0)
		s[i] = v * amp * exp(-caida * t) * minf(1.0, t * 800.0)
	return s


static func _ruido(dur: float, amp: float, caida: float) -> PackedFloat32Array:
	var n := int(dur * TASA)
	var s := PackedFloat32Array()
	s.resize(n)
	var previo := 0.0
	for i in n:
		var t := float(i) / TASA
		previo = lerpf(previo, randf_range(-1.0, 1.0), 0.5)  # ruido algo apagado
		s[i] = previo * amp * exp(-caida * t)
	return s


## Ruido cuyo filtro se abre: suena como algo que corta el aire.
static func _soplo(dur: float, amp: float) -> PackedFloat32Array:
	var n := int(dur * TASA)
	var s := PackedFloat32Array()
	s.resize(n)
	var previo := 0.0
	for i in n:
		var t := float(i) / n
		var corte := lerpf(0.05, 0.6, t)
		previo = lerpf(previo, randf_range(-1.0, 1.0), corte)
		s[i] = previo * amp * sin(PI * t) * 1.6
	return s


## Notas seguidas [[frecuencia, duración], ...] con un poco de armónico.
static func _secuencia(notas: Array, amp: float, cola := false) -> PackedFloat32Array:
	var s := PackedFloat32Array()
	for k in notas.size():
		var f: float = notas[k][0]
		var dur: float = notas[k][1]
		var n := int(dur * TASA)
		for i in n:
			var t := float(i) / TASA
			var env := minf(1.0, t * 300.0) * exp(-(3.0 if cola and k == notas.size() - 1 else 10.0) * t)
			s.append((sin(TAU * f * t) + 0.3 * sin(TAU * f * 2.0 * t)) * amp * env * 0.8)
	return s


static func _mezcla(partes: Array) -> PackedFloat32Array:
	var largo := 0
	for p in partes:
		largo = maxi(largo, (p as PackedFloat32Array).size())
	var s := PackedFloat32Array()
	s.resize(largo)
	for p in partes:
		var q: PackedFloat32Array = p
		for i in q.size():
			s[i] += q[i]
	return s
