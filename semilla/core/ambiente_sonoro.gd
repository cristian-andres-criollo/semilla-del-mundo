extends Node
## Sonido ambiente y música de fondo, sintetizados (sin archivos):
##   - viento suave en bucle, siempre;
##   - pájaros de día y grillos de noche (sigue la hora del mundo si tiene ciclo de día);
##   - una música tranquila en bucle (acordes suaves y una melodía de campanitas).
## Si el mundo trae su propia música ("musica" en el .seed), la sintetizada se calla.
## El volumen se elige en Ajustes («Música y ambiente», 0 a 100). Solo suena en clientes con pantalla.
##
## Las ondas se generan una vez en un hilo aparte y se guardan en user://cache, así no traban el juego.

const Sonidos = preload("res://core/sonidos.gd")

const TASA := 22050
const VERSION := 1               # cambiarlo regenera las ondas guardadas
const CARPETA := "user://cache"
const DURACION_MUSICA := 32.0    # 8 acordes de 4 s
const DURACION_VIENTO := 12.0

var _musica: AudioStreamPlayer
var _viento: AudioStreamPlayer
var _efectos: AudioStreamPlayer
var _pajaros: Array[AudioStreamWAV] = []
var _grillos: AudioStreamWAV
var _hilo: Thread
var _listo := false
var _proximo_efecto := 3.0
var _volumen_musica := 0.0       # 0..1, va hacia el que toca (para subir y bajar suave)


func _ready() -> void:
	name = "AmbienteSonoro"
	if DisplayServer.get_name() == "headless":
		set_process(false)
		return
	_musica = _reproductor()
	_viento = _reproductor()
	_efectos = _reproductor()
	_hilo = Thread.new()
	_hilo.start(_preparar)


func _exit_tree() -> void:
	if _hilo and _hilo.is_started():
		_hilo.wait_to_finish()


func _reproductor() -> AudioStreamPlayer:
	var r := AudioStreamPlayer.new()
	r.volume_db = -80.0
	add_child(r)
	return r


## En el hilo: genera (o lee de la caché) todas las ondas.
func _preparar() -> void:
	var musica := _cargar_o_generar("musica", func() -> PackedFloat32Array: return generar_musica())
	var viento := _cargar_o_generar("viento", func() -> PackedFloat32Array: return generar_viento())
	var pajaros: Array[AudioStreamWAV] = []
	for i in 3:
		pajaros.append(_wav(generar_pajaro(i), false))
	var grillos := _wav(generar_grillos(), false)
	_listo_en_hilo.call_deferred(musica, viento, pajaros, grillos)


func _listo_en_hilo(musica: AudioStreamWAV, viento: AudioStreamWAV, pajaros: Array[AudioStreamWAV], grillos: AudioStreamWAV) -> void:
	if _hilo:
		_hilo.wait_to_finish()
		_hilo = null
	if not is_inside_tree():
		return
	_musica.stream = musica
	_viento.stream = viento
	_pajaros = pajaros
	_grillos = grillos
	_musica.play()
	_viento.play()
	_listo = true


func _process(delta: float) -> void:
	if not _listo:
		return
	var vol := Sonidos.volumen_musica() / 100.0
	var mundo := get_parent()
	var luz := float(mundo.get("luz_dia")) if mundo and mundo.get("luz_dia") != null else 1.0
	# La música del mundo, si la hay, manda.
	var propia: Variant = mundo.get("_musica") if mundo else null
	var objetivo := 0.0 if (propia is AudioStreamPlayer and (propia as AudioStreamPlayer).playing) else vol
	_volumen_musica = move_toward(_volumen_musica, objetivo, delta * 0.5)
	_musica.volume_db = _db(_volumen_musica * 0.42)
	_viento.volume_db = _db(vol * 0.3)
	_proximo_efecto -= delta
	if _proximo_efecto <= 0.0 and vol > 0.0:
		if luz > 0.5 and not _pajaros.is_empty():
			_efectos.stream = _pajaros.pick_random()
			_efectos.pitch_scale = randf_range(0.9, 1.15)
			_efectos.volume_db = _db(vol * 0.32)
			_efectos.play()
			_proximo_efecto = randf_range(3.0, 9.0)
		elif luz <= 0.5 and _grillos:
			_efectos.stream = _grillos
			_efectos.pitch_scale = randf_range(0.96, 1.04)
			_efectos.volume_db = _db(vol * 0.22)
			_efectos.play()
			_proximo_efecto = randf_range(2.2, 4.0)
		else:
			_proximo_efecto = 2.0


static func _db(lineal: float) -> float:
	return linear_to_db(lineal) if lineal > 0.001 else -80.0


# --- Ondas ----------------------------------------------------------------------------

func _cargar_o_generar(nombre: String, generar: Callable) -> AudioStreamWAV:
	var ruta := "%s/%s_v%d.raw" % [CARPETA, nombre, VERSION]
	var datos := FileAccess.get_file_as_bytes(ruta) if FileAccess.file_exists(ruta) else PackedByteArray()
	if datos.is_empty():
		datos = _bytes(generar.call())
		DirAccess.make_dir_recursive_absolute(CARPETA)
		var f := FileAccess.open(ruta, FileAccess.WRITE)
		if f:
			f.store_buffer(datos)
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = TASA
	w.data = datos
	w.loop_mode = AudioStreamWAV.LOOP_FORWARD
	w.loop_end = datos.size() / 2
	return w


static func _bytes(muestras: PackedFloat32Array) -> PackedByteArray:
	var datos := PackedByteArray()
	datos.resize(muestras.size() * 2)
	for i in muestras.size():
		datos.encode_s16(i * 2, int(clampf(muestras[i], -1.0, 1.0) * 32000.0))
	return datos


static func _wav(muestras: PackedFloat32Array, bucle: bool) -> AudioStreamWAV:
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = TASA
	w.data = _bytes(muestras)
	if bucle:
		w.loop_mode = AudioStreamWAV.LOOP_FORWARD
		w.loop_end = muestras.size()
	return w


static func _nota(midi: float) -> float:
	return 440.0 * pow(2.0, (midi - 69.0) / 12.0)


## Música en bucle: 8 acordes de 4 s (pad suave + bajo) y una melodía de campanitas.
## Las colas de las notas dan la vuelta al principio, así el bucle no tiene costura.
static func generar_musica() -> PackedFloat32Array:
	var n := int(DURACION_MUSICA * TASA)
	var s := PackedFloat32Array()
	s.resize(n)
	# I - vi - IV - V - I - iii - IV - V en Do mayor (notas MIDI).
	var acordes := [[60, 64, 67], [57, 60, 64], [53, 57, 60], [55, 59, 62],
		[60, 64, 67], [52, 55, 59], [53, 57, 60], [55, 59, 62]]
	var largo := DURACION_MUSICA / acordes.size()
	for k in acordes.size():
		var inicio := int(k * largo * TASA)
		for nota in acordes[k]:
			_pad(s, inicio, largo + 1.5, _nota(nota), 0.12)
		_pad(s, inicio, largo + 1.0, _nota(acordes[k][0] - 12), 0.14)
	# Melodía: notas de la escala pentatónica cerca del acorde, con silencios. Siempre la misma.
	var azar := RandomNumberGenerator.new()
	azar.seed = 7
	var escala := [72, 74, 76, 79, 81, 84]
	var pasos := int(DURACION_MUSICA / 0.5)
	for p in pasos:
		if azar.randf() < 0.45 or (p % 8) == 7:
			continue
		var acorde: Array = acordes[int(p * 0.5 / largo)]
		var midi: int = escala[azar.randi() % escala.size()]
		if azar.randf() < 0.5:
			midi = int(acorde[azar.randi() % 3]) + 12
		_campana(s, int(p * 0.5 * TASA), _nota(midi), 0.11)
	return s


static func _pad(s: PackedFloat32Array, inicio: int, dur: float, f: float, amp: float) -> void:
	var n := s.size()
	var m := int(dur * TASA)
	var fase := 0.0
	for i in m:
		var t := float(i) / TASA
		var env := minf(1.0, t / 1.2) * minf(1.0, (dur - t) / 1.5)
		fase += TAU * f * (1.0 + 0.003 * sin(TAU * 4.5 * t)) / TASA
		var v := sin(fase) + 0.22 * sin(2.0 * fase) + 0.08 * sin(3.0 * fase)
		var j := (inicio + i) % n
		s[j] += v * amp * env


static func _campana(s: PackedFloat32Array, inicio: int, f: float, amp: float) -> void:
	var n := s.size()
	var m := int(2.2 * TASA)
	for i in m:
		var t := float(i) / TASA
		var env := minf(1.0, t * 400.0) * exp(-2.6 * t)
		var v := sin(TAU * f * t) + 0.35 * sin(TAU * f * 2.01 * t) * exp(-4.0 * t) + 0.12 * sin(TAU * f * 3.98 * t) * exp(-7.0 * t)
		var j := (inicio + i) % n
		s[j] += v * amp * env


## Viento: ruido filtrado cuyo filtro y volumen suben y bajan despacio; las puntas se funden.
static func generar_viento() -> PackedFloat32Array:
	var n := int(DURACION_VIENTO * TASA)
	var extra := int(1.0 * TASA)
	var azar := RandomNumberGenerator.new()
	azar.seed = 11
	var bruto := PackedFloat32Array()
	bruto.resize(n + extra)
	var a := 0.0
	var b := 0.0
	for i in n + extra:
		var t := float(i % n) / TASA
		var ola := 0.5 + 0.3 * sin(TAU * t / DURACION_VIENTO) + 0.2 * sin(TAU * 3.0 * t / DURACION_VIENTO + 1.3)
		var corte := 0.01 + 0.035 * ola
		a = lerpf(a, azar.randf_range(-1.0, 1.0), corte)
		b = lerpf(b, a, corte * 2.0)
		bruto[i] = b * (0.5 + 0.9 * ola) * 2.0
	var s := bruto.slice(0, n)
	for i in extra:   # el final se funde con el principio
		var x := float(i) / extra
		s[i] = bruto[n + i] * (1.0 - x) + s[i] * x
	return s


## Pájaro: dos o tres píos que suben y bajan rápido. variante: 0, 1 o 2.
static func generar_pajaro(variante: int) -> PackedFloat32Array:
	var formas := [[[2600.0, 3600.0, 0.09], [2800.0, 3900.0, 0.08], [3000.0, 2400.0, 0.14]],
		[[3400.0, 2600.0, 0.06], [3400.0, 2600.0, 0.06], [3400.0, 2600.0, 0.06], [3600.0, 4200.0, 0.1]],
		[[2200.0, 3200.0, 0.18], [3300.0, 2500.0, 0.12]]]
	var s := PackedFloat32Array()
	for pio in formas[variante % formas.size()]:
		var m := int(float(pio[2]) * TASA)
		var fase := 0.0
		for i in m:
			var x := float(i) / m
			fase += TAU * lerpf(pio[0], pio[1], x) / TASA
			s.append(sin(fase) * sin(PI * x) * (0.75 + 0.25 * sin(TAU * 60.0 * x)) * 0.5)
		for i in int(0.05 * TASA):
			s.append(0.0)
	return s


## Grillos: pulsos agudos en grupos de tres.
static func generar_grillos() -> PackedFloat32Array:
	var s := PackedFloat32Array()
	s.resize(int(1.6 * TASA))
	for grupo in 3:
		for pulso in 3:
			var inicio := int((grupo * 0.5 + pulso * 0.045) * TASA)
			var m := int(0.03 * TASA)
			for i in m:
				var x := float(i) / m
				s[inicio + i] += sin(TAU * 4400.0 * i / TASA) * sin(PI * x) * 0.4
	return s
