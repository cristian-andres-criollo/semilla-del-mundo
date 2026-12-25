extends Node3D
## Constructor de mundos: convierte datos de un archivo .seed en un mundo 3D.
## El mismo código construye CUALQUIER mundo; lo que cambia son los datos.
## Así crear un mundo nuevo no requiere programar (la idea central de la Semilla).

const Objetos = preload("res://core/objetos.gd")
const Conversion = preload("res://core/conversion.gd")
const Misiones = preload("res://cardinal/misiones.gd")
const Entidades = preload("res://core/entidades.gd")
const Partida = preload("res://core/partida.gd")
const Voxeles = preload("res://core/voxeles.gd")
var voxeles = null   # los cubos, si el mundo es de cubos (core/voxeles.gd)
const Reglas = preload("res://core/reglas.gd")
const Eventos = preload("res://cardinal/eventos.gd")
const Recursos = preload("res://core/recursos.gd")
const Terreno = preload("res://core/terreno.gd")
const Aspecto = preload("res://core/aspecto.gd")
const Muneco = preload("res://core/muneco.gd")
const AmbienteSonoro = preload("res://core/ambiente_sonoro.gd")
const FondoPlano = preload("res://core/fondo_plano.gd")
const TipoJuego = preload("res://core/tipo_juego.gd")

const FORMATO := "semilla-mundo"
## v2 (Fase F): el mundo puede traer sus propias "reglas" (ver core/reglas.gd).
const VERSION := 2
const MAX_BLOQUES := 5000
const MAX_ENEMIGOS := 300
const MAX_PERSONALIDAD := 800
## Mundos incluidos en el proyecto (se suben a git).
const CARPETA_PROYECTO := "res://mundos"
## Mundos creados con el editor por el usuario (funciona también en juegos exportados).
const CARPETA_USUARIO := "user://mundos"

var datos: Dictionary = {}
## id de NPC -> Label3D sobre su cabeza ("!", "?", "…"); lo actualiza el jugador local.
var marcadores_npc := {}
## Tipo de juego ya leído (core/tipo_juego.gd) y las zonas con mecánica (agua, lava...).
var tipo: Dictionary = {}
var zonas: Array = []
var _sol: DirectionalLight3D
var _entorno: Environment
var _colores_cielo := []          # [arriba, horizonte, suelo] de día
var _sol_base := {}               # rotación, color y energía del .seed
var _reglas: RefCounted  # core/reglas.gd, calculadas una vez por mundo
var _bloques_por_id := {}  # "id" del .seed -> StaticBody3D (para los eventos)
# Contenido propio (core/recursos.gd): se aplica cuando los archivos están listos.
var _recursos: Node                 # red/recursos_red.gd
## En el editor: cada modelo lleva una caja de choque (para elegirlo con clic) con
## su "_id", y un modelo cuyo archivo no está se ve como una caja gris.
var modo_editor := false
var _materiales_bloques := []       # [{bloque, material}] de los bloques con "textura"
var _npcs_base := {}                # id de NPC -> nodo base (para ponerle su modelo)
var _musica: AudioStreamPlayer
## 1 de día, 0 de noche (lo usa el sonido ambiente para elegir pájaros o grillos).
var luz_dia := 1.0
var _sonidos_pendientes := []       # [nombre, ms]: pedidos antes de que llegaran los recursos
const MAX_MODELOS := 500


# --- Carga y validación ------------------------------------------------------

## Lee un mundo por nombre ("desierto") o por ruta ("res://mundos/desierto.seed").
## Por nombre busca primero en los mundos del usuario y luego en los del proyecto.
static func cargar(nombre_o_ruta: String) -> Dictionary:
	var ruta := ruta_de(nombre_o_ruta)
	if ruta == "":
		push_error("[Mundo] No existe el mundo '%s'" % nombre_o_ruta)
		return {}
	return desde_texto(FileAccess.get_file_as_string(ruta))


## Devuelve la ruta del archivo de un mundo, o "" si no existe.
static func ruta_de(nombre_o_ruta: String) -> String:
	if nombre_o_ruta.ends_with(".seed"):
		return nombre_o_ruta if FileAccess.file_exists(nombre_o_ruta) else ""
	for carpeta in [CARPETA_USUARIO, CARPETA_PROYECTO]:
		var ruta := "%s/%s.seed" % [carpeta, nombre_o_ruta]
		if FileAccess.file_exists(ruta):
			return ruta
	return ""


## Nombres de todos los mundos disponibles (proyecto + usuario), sin repetir.
static func listar() -> PackedStringArray:
	var nombres: PackedStringArray = []
	for carpeta in [CARPETA_PROYECTO, CARPETA_USUARIO]:
		if not DirAccess.dir_exists_absolute(carpeta):
			continue
		for archivo in DirAccess.get_files_at(carpeta):
			var nombre := archivo.trim_suffix(".seed")
			if archivo.ends_with(".seed") and not nombres.has(nombre):
				nombres.append(nombre)
	nombres.sort()
	return nombres


static func desde_texto(texto: String) -> Dictionary:
	var d: Variant = JSON.parse_string(texto)
	if not d is Dictionary:
		push_error("[Mundo] El archivo no es un JSON válido.")
		return {}
	var error := validar(d)
	if error != "":
		push_error("[Mundo] " + error)
		return {}
	return d


## Devuelve "" si el mundo es válido, o un mensaje que explica el problema.
## Ensaya en el editor el código de un suceso de un tipo de entidad, sin servidor (S24; ver Eventos.ensayar).
static func ensayar_codigo(d: Dictionary, tipo: String, suceso: String, valores: Dictionary) -> Dictionary:
	var error := validar(d)
	if error != "":
		return {"ok": false, "motivo": error}
	return Eventos.ensayar(d, Objetos.catalogo(d), Reglas.desde_mundo(d).estadisticas(), tipo, suceso, valores)


static func validar(d: Dictionary) -> String:
	if str(d.get("formato", "")) != FORMATO:
		return "'formato' debe ser \"%s\"" % FORMATO
	if int(d.get("version", 0)) < 1 or int(d.get("version", 0)) > VERSION:
		return "'version' no soportada (esta Semilla lee hasta la %d)" % VERSION
	if not d.get("nombre") is String:
		return "falta 'nombre'"
	var bloques: Variant = d.get("bloques")
	if not bloques is Array:
		return "falta la lista 'bloques'"
	if bloques.size() > MAX_BLOQUES:
		return "demasiados bloques (%d, máximo %d)" % [bloques.size(), MAX_BLOQUES]
	for i in bloques.size():
		var b: Variant = bloques[i]
		if not b is Dictionary:
			return "el bloque %d no es un objeto { }" % i
		if not _es_v3(b.get("pos")) or not _es_v3(b.get("tam")):
			return "el bloque %d necesita 'pos' y 'tam' como [x, y, z]" % i
		if b.has("acabado") and not Aspecto.ACABADOS.has(str(b["acabado"])):
			return "el bloque %d tiene un acabado desconocido '%s' (hay: %s)" % [i, b["acabado"], ", ".join(Aspecto.ACABADOS.keys())]

	var error_juego := TipoJuego.validar(d)
	if error_juego != "":
		return error_juego
	if d.has("jugador") and not d["jugador"] is Dictionary:
		return "'jugador' debe ser un objeto { }"
	if d.has("terreno"):
		var error_terreno := Terreno.validar(d["terreno"])
		if error_terreno != "":
			return error_terreno
	var error_recursos := _validar_recursos(d)
	if error_recursos != "":
		return error_recursos
	if d.has("reglas") and int(d.get("version", 1)) < 2:
		return "un mundo con 'reglas' debe ser \"version\": 2"
	var reglas := Reglas.desde_mundo(d)
	if reglas.error != "":
		return "reglas: " + reglas.error

	var propios: Variant = d.get("objetos", {})
	if not propios is Dictionary:
		return "'objetos' debe ser un objeto { }"
	var catalogo := Objetos.catalogo(d)
	for id in propios:
		var error_objeto := Objetos.validar(str(id), catalogo[id], reglas.ranuras())
		if error_objeto != "":
			return error_objeto
	var conversion := Conversion.leer(d, catalogo)
	if not conversion["ok"]:
		return conversion["motivo"]
	Conversion.ampliar(conversion, catalogo)

	var tipos: Variant = d.get("tipos_enemigo", {})
	if not tipos is Dictionary:
		return "'tipos_enemigo' debe ser un objeto { }"
	for nombre_tipo in tipos:
		if not tipos[nombre_tipo] is Dictionary:
			return "el tipo de enemigo '%s' debe ser un objeto { }" % nombre_tipo
		var botin: Variant = tipos[nombre_tipo].get("botin", [])
		if not botin is Array:
			return "el 'botin' de '%s' debe ser una lista [ ]" % nombre_tipo
		for b in botin:
			if not b is Dictionary or not catalogo.has(str(b.get("objeto", ""))):
				return "el botín de '%s' usa un objeto que no existe: %s" % [nombre_tipo, b]

	var en_suelo: Variant = d.get("objetos_en_suelo", [])
	if not en_suelo is Array:
		return "'objetos_en_suelo' debe ser una lista [ ]"
	for i in en_suelo.size():
		var o: Variant = en_suelo[i]
		if not o is Dictionary or not _es_v3(o.get("pos")) or not catalogo.has(str(o.get("objeto", ""))):
			return "el objeto en el suelo %d necesita 'pos' y un 'objeto' que exista" % i
	var enemigos: Variant = d.get("enemigos", [])
	if not enemigos is Array:
		return "'enemigos' debe ser una lista [ ]"
	if enemigos.size() > MAX_ENEMIGOS:
		return "demasiados enemigos (%d, máximo %d)" % [enemigos.size(), MAX_ENEMIGOS]
	for i in enemigos.size():
		var e: Variant = enemigos[i]
		if not e is Dictionary or not _es_v3(e.get("pos")):
			return "el enemigo %d necesita 'tipo' y 'pos' como [x, y, z]" % i
		if not tipos.has(str(e.get("tipo", ""))):
			return "el enemigo %d usa el tipo '%s', que no está en 'tipos_enemigo'" % [i, e.get("tipo", "")]

	var portales: Variant = d.get("portales", [])
	if not portales is Array:
		return "'portales' debe ser una lista [ ]"
	for i in portales.size():
		var p: Variant = portales[i]
		if not p is Dictionary or not _es_v3(p.get("pos")) or str(p.get("destino", "")) == "":
			return "el portal %d necesita 'pos' como [x, y, z] y un 'destino'" % i
	var error_misiones := Misiones.validar(d, catalogo)
	if error_misiones != "":
		return error_misiones
	var error_entidades := Entidades.validar(d, catalogo)
	if error_entidades != "":
		return error_entidades
	var error_partida := Partida.validar(d)
	if error_partida != "":
		return error_partida
	var error_voxeles := Voxeles.validar(d)
	if error_voxeles != "":
		return error_voxeles
	var error_eventos := Eventos.validar(d, catalogo, reglas.estadisticas())
	if error_eventos != "":
		return "eventos: " + error_eventos
	# "personalidad" (opcional): quién es el NPC, para conversar con IA (cardinal/ia.gd).
	for n in d.get("npcs", []):
		if n is Dictionary and n.has("estilo") and not Muneco.ESTILOS_NPC.has(str(n["estilo"])):
			return "el NPC '%s' tiene un estilo desconocido '%s' (hay: %s)" % [n.get("id", ""), n["estilo"], ", ".join(Muneco.ESTILOS_NPC.keys())]
		if n.has("personalidad"):
			var personalidad: Variant = n["personalidad"]
			if not personalidad is String:
				return "la 'personalidad' del NPC '%s' debe ser un texto" % n["id"]
			if personalidad.length() > MAX_PERSONALIDAD:
				return "la 'personalidad' del NPC '%s' es muy larga (%d caracteres, máximo %d)" % [
					n["id"], personalidad.length(), MAX_PERSONALIDAD]
	return ""


## Contenido propio: la sección "recursos" y dónde se usa cada uno.
static func _validar_recursos(d: Dictionary) -> String:
	var error := Recursos.validar_declaracion(d)
	if error != "":
		return error
	var bloques: Array = d.get("bloques", []) if d.get("bloques") is Array else []
	for i in bloques.size():
		if bloques[i] is Dictionary and bloques[i].has("textura"):
			error = Recursos.comprobar_uso(d, bloques[i]["textura"], "textura", "el bloque %d" % i)
			if error != "":
				return error
	var modelos: Variant = d.get("modelos", [])
	if not modelos is Array or modelos.size() > MAX_MODELOS:
		return "'modelos' debe ser una lista de hasta %d modelos" % MAX_MODELOS
	for i in modelos.size():
		var m: Variant = modelos[i]
		if not m is Dictionary or not _es_v3(m.get("pos")):
			return "el modelo %d necesita 'recurso' y 'pos' como [x, y, z]" % i
		error = Recursos.comprobar_uso(d, m.get("recurso", ""), "modelo", "el modelo %d" % i)
		if error != "":
			return error
		if m.has("colision") and not str(m["colision"]) in ["caja", "piezas"]:
			return "el modelo %d: 'colision' debe ser 'caja' o 'piezas'" % i
		if m.has("animacion") and (not m["animacion"] is String or str(m["animacion"]).length() > 64):
			return "el modelo %d: 'animacion' debe ser un nombre de hasta 64 letras" % i
	var tipos: Variant = d.get("tipos_enemigo", {})
	if tipos is Dictionary:
		for t in tipos:
			if tipos[t] is Dictionary and tipos[t].has("modelo"):
				error = Recursos.comprobar_uso(d, tipos[t]["modelo"], "modelo", "el tipo de enemigo '%s'" % t)
				if error != "":
					return error
	for n in d.get("npcs", []):
		if n is Dictionary and n.has("modelo"):
			error = Recursos.comprobar_uso(d, n["modelo"], "modelo", "el NPC '%s'" % n.get("id", ""))
			if error != "":
				return error
	if d.has("musica"):
		return Recursos.comprobar_uso(d, d["musica"], "sonido", "'musica'")
	return ""


static func _es_v3(v: Variant) -> bool:
	if not v is Array or v.size() != 3:
		return false
	for x in v:
		if not (x is float or x is int):
			return false
	return true


static func _v3(v: Variant, defecto: Vector3) -> Vector3:
	if not _es_v3(v):
		return defecto
	return Vector3(float(v[0]), float(v[1]), float(v[2]))


static func _color(v: Variant, defecto: Color) -> Color:
	if v == null:
		return defecto
	return Color.from_string(str(v), defecto)


# --- Consultas que usa Cardinal ----------------------------------------------

func nombre() -> String:
	return str(datos.get("nombre", "Mundo sin nombre"))


func punto_aparicion() -> Vector3:
	var aparicion: Dictionary = datos.get("aparicion", {})
	var centro := _v3(aparicion.get("centro"), Vector3(0.0, 1.0, 0.0))
	var radio := float(aparicion.get("radio", 3.0))
	return centro + Vector3(randf_range(-radio, radio), 0.0, randf_range(-radio, radio))


func limite_caida() -> float:
	return float(datos.get("limite_caida", -20.0))


## Las reglas de juego de este mundo (core/reglas.gd). Ya validadas al cargarlo.
func reglas() -> RefCounted:
	if _reglas == null:
		_reglas = Reglas.desde_mundo(datos)
	return _reglas


# --- Contenido propio (core/recursos.gd) -----------------------------------------

## Los recursos del mundo están listos (red/recursos_red.gd): texturas en los
## bloques, modelos colocados, modelos de NPC y enemigos, y la música.
func aplicar_recursos(recursos: Node) -> void:
	_recursos = recursos
	var texturas := 0
	for e in _materiales_bloques:
		var textura: Variant = recursos.obtener(str(e["bloque"]["textura"]))
		if textura is Texture2D:
			var material: StandardMaterial3D = e["material"]
			material.albedo_texture = textura
			material.albedo_color = _color(e["bloque"].get("color"), Color.WHITE) if e["bloque"].has("color") else Color.WHITE
			# Proyección triplanar: la textura se repite cada "escala_textura" metros en cualquier cara.
			material.uv1_triplanar = true
			material.uv1_scale = Vector3.ONE / maxf(0.05, float(e["bloque"].get("escala_textura", 1.0)))
			texturas += 1
	var colocados := 0
	for m in datos.get("modelos", []):
		var plantilla: Variant = recursos.obtener(str(m["recurso"]))
		if plantilla is Node3D:
			_colocar_modelo(plantilla, m)
			colocados += 1
		elif modo_editor:
			var caja := MeshInstance3D.new()
			caja.mesh = BoxMesh.new()
			caja.position.y = 0.5
			var marcador := Node3D.new()
			marcador.add_child(caja)
			_colocar_modelo(marcador, m)
			marcador.free()
	for id in _npcs_base:
		var n := npc(id)
		var plantilla: Variant = recursos.obtener(str(n.get("modelo", "")))
		if plantilla is Node3D:
			var base: Node3D = _npcs_base[id]
			for hijo in base.get_children():
				if hijo is MeshInstance3D or hijo.name == "Muneco":
					hijo.visible = false
			var modelo := (plantilla as Node3D).duplicate() as Node3D
			modelo.scale = Vector3.ONE * float(n.get("escala", 1.0))
			animar_modelo(modelo)
			base.add_child(modelo)
	for enemigo in get_tree().get_nodes_in_group("enemigos"):
		vestir_enemigo(enemigo)
	for entidad in get_tree().get_nodes_in_group("entidades"):
		vestir_entidad(entidad)
	var musica: Variant = recursos.obtener(str(datos.get("musica", "")))
	if musica is AudioStream and _musica == null:
		if musica is AudioStreamOggVorbis or musica is AudioStreamMP3:
			musica.loop = true
		elif musica is AudioStreamWAV:
			(musica as AudioStreamWAV).loop_mode = AudioStreamWAV.LOOP_FORWARD
			(musica as AudioStreamWAV).loop_end = (musica as AudioStreamWAV).data.size()
		_musica = AudioStreamPlayer.new()
		_musica.stream = musica
		_musica.volume_db = float(datos.get("volumen_musica", -8.0))
		add_child(_musica)
		_musica.play()
	# Sonidos que pidió un evento mientras los recursos se descargaban (si fue hace poco).
	for pendiente in _sonidos_pendientes:
		if Time.get_ticks_msec() - int(pendiente[1]) < 3000:
			reproducir_sonido(pendiente[0])
	_sonidos_pendientes.clear()
	if (colocados > 0 or texturas > 0 or _musica) and not modo_editor:
		print("[Mundo] Contenido de '%s': %d modelos colocados, %d bloques con textura%s." % [
			nombre(), colocados, texturas, ", música sonando" if _musica else ""])


## Vuelve a construir solo el terreno (el editor, mientras se esculpe).
func reconstruir_terreno() -> void:
	for hijo in get_children():
		if hijo.has_meta("terreno"):
			remove_child(hijo)
			hijo.queue_free()
	if datos.get("terreno") is Dictionary:
		var terreno := Terreno.construir(datos["terreno"])
		add_child(terreno)
		if tipo.get("dibujo") == "plano":
			Aspecto.aplanar(terreno)


## Pone su modelo a un enemigo (si su tipo tiene "modelo" y ya llegó).
## Una entidad con «modelo.recurso» (core/entidad.gd): le pone el modelo del mundo si ya llegó.
func vestir_entidad(entidad: Node) -> void:
	var nombre := str(entidad.comps.get("modelo", {}).get("recurso", ""))
	if _recursos == null or nombre == "":
		return
	var plantilla: Variant = _recursos.obtener(nombre)
	if plantilla is Node3D:
		var modelo := (plantilla as Node3D).duplicate() as Node3D
		animar_modelo(modelo)
		entidad.poner_modelo(modelo)


func vestir_enemigo(enemigo: Node) -> void:
	if _recursos == null or str(enemigo.modelo) == "":
		return
	var plantilla: Variant = _recursos.obtener(str(enemigo.modelo))
	if plantilla is Node3D:
		var modelo := (plantilla as Node3D).duplicate() as Node3D
		animar_modelo(modelo)
		enemigo.poner_modelo(modelo)


func _colocar_modelo(plantilla: Node3D, m: Dictionary) -> void:
	var modelo := plantilla.duplicate() as Node3D
	var escala: Variant = m.get("escala", 1.0)
	modelo.scale = _v3(escala, Vector3.ONE) if escala is Array else Vector3.ONE * float(escala)
	animar_modelo(modelo, str(m.get("animacion", "")))
	if not bool(m.get("solido", false)) and not modo_editor:
		modelo.position = _v3(m["pos"], Vector3.ZERO)
		modelo.rotation_degrees.y = float(m.get("giro", 0.0))
		add_child(modelo)
		return
	# Sólido: cajas de choque (también en el servidor, con las mismas cuentas): una que lo
	# contiene entero o, con "colision": "piezas", una por cada malla del modelo.
	var cuerpo := StaticBody3D.new()
	if m.has("_id"):
		cuerpo.set_meta("id_modelo", str(m["_id"]))
	cuerpo.position = _v3(m["pos"], Vector3.ZERO)
	cuerpo.rotation_degrees.y = float(m.get("giro", 0.0))
	cuerpo.add_child(modelo)
	for caja in cajas_modelo(modelo, str(m.get("colision", "caja")) == "piezas"):
		var forma := BoxShape3D.new()
		forma.size = caja.size
		var colision := CollisionShape3D.new()
		colision.shape = forma
		colision.position = caja.get_center()
		cuerpo.add_child(colision)
	add_child(cuerpo)


## Las cajas de choque de un modelo, en el espacio de su padre: una sola (que lo contiene
## entero) o una por malla (piezas, hasta 64; las sobrantes se juntan en la última).
## Igual que servidor/cardinal/src/recursos.rs (cajas_glb).
static func cajas_modelo(modelo: Node3D, piezas: bool) -> Array[AABB]:
	var cajas: Array[AABB] = []
	for malla in modelo.find_children("*", "MeshInstance3D", true, false):
		var aabb: AABB = modelo.transform * _relativa(modelo, malla) * (malla as MeshInstance3D).get_aabb()
		if cajas.is_empty() or (piezas and cajas.size() < 64):
			cajas.append(aabb)
		else:
			cajas[-1] = cajas[-1].merge(aabb)
	return cajas.filter(func(c: AABB) -> bool: return c.size.length() > 0.01)


## Reproduce en bucle una animación que traiga el modelo (la pedida o, si no, la primera).
## Solo visual: en un servidor sin pantalla no hace nada.
static func animar_modelo(modelo: Node, nombre := "") -> void:
	if DisplayServer.get_name() == "headless":
		return
	for reproductor in modelo.find_children("*", "AnimationPlayer", true, false):
		var r := reproductor as AnimationPlayer
		var lista := r.get_animation_list()
		if lista.is_empty():
			continue
		var elegida := nombre if r.has_animation(nombre) else str(lista[0])
		var anim := r.get_animation(elegida)
		if anim:
			anim.loop_mode = Animation.LOOP_LINEAR
		r.play(elegida)
		return


static func _relativa(raiz: Node3D, nodo: Node3D) -> Transform3D:
	var t := Transform3D.IDENTITY
	var actual: Node = nodo
	while actual != null and actual != raiz:
		if actual is Node3D:
			t = (actual as Node3D).transform * t
		actual = actual.get_parent()
	return t


## Eventos: un sonido del mundo para quien está en esta máquina.
func reproducir_sonido(nombre_recurso: String) -> void:
	if _recursos == null:
		if _sonidos_pendientes.size() < 8:
			_sonidos_pendientes.append([nombre_recurso, Time.get_ticks_msec()])
		return
	var sonido: Variant = _recursos.obtener(nombre_recurso)
	if not sonido is AudioStream:
		return
	var reproductor := AudioStreamPlayer.new()
	reproductor.stream = sonido
	add_child(reproductor)
	reproductor.play()
	reproductor.finished.connect(reproductor.queue_free)
	print("[Mundo] Sonido '%s'." % nombre_recurso)


## Eventos: muestra u oculta (con su colisión) y mueve un bloque con "id".
func aplicar_estado_bloque(id: String, visible: bool, posicion: Vector3, duracion: float) -> void:
	# La zona con mecánica del bloque (agua, viento...) se oculta y se mueve con él.
	for z in zonas:
		if z.get("id", "") == id:
			z["activo"] = visible
			if duracion <= 0.0 or not is_inside_tree():
				z["centro"] = posicion
			else:
				create_tween().tween_method(func(p: Vector3) -> void: z["centro"] = p, z["centro"], posicion, duracion) \
					.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	var cuerpo: StaticBody3D = _bloques_por_id.get(id)
	if cuerpo == null or not is_instance_valid(cuerpo):
		return
	print("[Mundo] Bloque '%s' %s en %s." % [id, "visible" if visible else "oculto", posicion])
	cuerpo.visible = visible
	for hijo in cuerpo.get_children():
		if hijo is CollisionShape3D:
			hijo.set_deferred("disabled", not visible)
	if cuerpo.position.is_equal_approx(posicion):
		return
	if duracion <= 0.0 or not cuerpo.is_inside_tree():
		cuerpo.position = posicion
	else:
		cuerpo.create_tween().tween_property(cuerpo, "position", posicion, duracion) \
			.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)


## Solo la parte del .seed que define las reglas (para enviarla con cada jugador
## y enemigo: así no dependen de que el mundo haya llegado antes).
func datos_reglas() -> Dictionary:
	var d := {}
	for clave in ["reglas", "jugador"]:
		if datos.has(clave):
			d[clave] = datos[clave]
	return d


func tipos_enemigo() -> Dictionary:
	return datos.get("tipos_enemigo", {})


## Lista de {tipo, pos} con dónde aparece cada enemigo.
func enemigos() -> Array:
	return datos.get("enemigos", [])


## Objetos válidos en este mundo (catálogo base + los del .seed + las equivalencias de la conversión).
func catalogo_objetos() -> Dictionary:
	var c := Objetos.catalogo(datos)
	Conversion.ampliar(conversion(), c)
	return c


var _conversion: Variant = null

## Cómo cuenta aquí lo que trae un personaje de otros mundos (core/conversion.gd).
func conversion() -> Dictionary:
	if _conversion == null:
		var c := Conversion.leer(datos, Objetos.catalogo(datos))
		_conversion = c if c["ok"] else Conversion.leer({}, {})
	return _conversion


## Lista de {objeto, pos, reaparicion}: objetos colocados en el suelo.
func objetos_en_suelo() -> Array:
	return datos.get("objetos_en_suelo", [])


## Personajes no jugadores: {id, nombre, pos, color, giro, dialogo[], misiones[], despedida}.
func npcs() -> Array:
	return datos.get("npcs", [])


func npc(id: String) -> Dictionary:
	for n in npcs():
		if str(n.get("id")) == id:
			return n
	return {}


## Tipos de entidad del creador (id -> {nombre, componentes}) y dónde están (especificacion/entidades.md).
func tipos_entidad() -> Dictionary:
	return datos.get("tipos_entidad", {})


func entidades() -> Array:
	return datos.get("entidades", [])


## Definiciones de misiones de este mundo (id -> {nombre, tipo, objetivo, ...}).
func misiones() -> Dictionary:
	return datos.get("misiones", {})


## Lista de {pos, destino, nombre, radio, color}: puertas hacia otros mundos.
func portales() -> Array:
	return datos.get("portales", [])


static func vector(v: Variant) -> Vector3:
	return _v3(v, Vector3.ZERO)


# --- Construcción ------------------------------------------------------------

func construir(d: Dictionary, anunciar := true) -> void:
	for hijo in get_children():
		remove_child(hijo)
		hijo.queue_free()
	datos = d
	_reglas = null
	_bloques_por_id.clear()
	voxeles = Voxeles.desde(d)
	_materiales_bloques.clear()
	_npcs_base.clear()
	_musica = null
	_recursos = null
	_sonidos_pendientes.clear()
	add_to_group("mundo_actual")
	tipo = TipoJuego.leer(d)
	zonas = TipoJuego.zonas(d)
	_construir_cielo(d.get("cielo", {}))
	_construir_sol(d.get("sol", {}))
	if d.get("terreno") is Dictionary:
		add_child(Terreno.construir(d["terreno"]))
	var bloques: Array = d["bloques"]
	for i in bloques.size():
		_construir_bloque(bloques[i], i)
	for p in d.get("portales", []):
		_construir_portal(p)
	marcadores_npc = {}
	for n in d.get("npcs", []):
		_construir_npc(n)
	set_process(tipo["ciclo"] and DisplayServer.get_name() != "headless")
	if not modo_editor and DisplayServer.get_name() != "headless" and tipo["dibujo"] != "plano":
		_agrupar_bloques()
	if anunciar and not modo_editor and DisplayServer.get_name() != "headless":
		add_child(AmbienteSonoro.new())   # viento, pájaros o grillos y música de fondo
		_poner_dibujo_plano(tipo["dibujo"] == "plano")
	elif modo_editor and tipo["dibujo"] == "plano" and DisplayServer.get_name() != "headless":
		# En el editor: los mismos colores planos y el fondo, para ver cómo quedará (la cámara
		# sigue libre para poder construir).
		add_child(FondoPlano.crear(float(tipo["plano_z"]), punto_aparicion().y - 1.5, _colores_cielo[1], _colores_cielo[2].lerp(Color("#4f7a45"), 0.5)))
		Aspecto.aplanar(self)
	if anunciar:
		print("[Mundo] Construido '%s' con %d bloques." % [nombre(), bloques.size()])
		print("[Mundo] Tipo de juego: %s, cámara %s, mapa %s, modo %s (hasta %d jugadores), gravedad %s, %d zonas con mecánica." % [
			str(tipo["vista"]).to_upper(), tipo["camara"], tipo["mapa"], tipo["modo"], tipo["max_jugadores"], tipo["gravedad"], zonas.size()])


func _construir_cielo(c: Dictionary) -> void:
	_colores_cielo = [_color(c.get("arriba"), Color("#3a6fb5")), _color(c.get("horizonte"), Color("#a9c8e8")),
		_color(c.get("suelo"), Color("#3b4a2f"))]
	var entorno := WorldEnvironment.new()
	_entorno = Aspecto.entorno(_colores_cielo[0], _colores_cielo[1], _colores_cielo[2])
	entorno.environment = _entorno
	add_child(entorno)


func _construir_sol(s: Dictionary) -> void:
	_sol_base = {"rotacion": _v3(s.get("rotacion"), Vector3(-50.0, -30.0, 0.0)),
		"color": _color(s.get("color"), Color.WHITE), "energia": float(s.get("energia", 1.0))}
	_sol = Aspecto.sol(_sol_base["rotacion"], _sol_base["color"], _sol_base["energia"])
	add_child(_sol)


## Dibujo plano: todo con colores planos y contorno (también lo que aparezca después:
## jugadores, enemigos, objetos), sin sombras y con colinas de fondo que se mueven con paralaje.
func _poner_dibujo_plano(activo: bool) -> void:
	var arbol := get_tree()
	if arbol == null:
		return
	if arbol.node_added.is_connected(_aplanar_nuevo):
		arbol.node_added.disconnect(_aplanar_nuevo)
	if not activo:
		return
	if _sol:
		_sol.shadow_enabled = false
	add_child(FondoPlano.crear(float(tipo["plano_z"]), punto_aparicion().y - 1.5, _colores_cielo[1], _colores_cielo[2].lerp(Color("#4f7a45"), 0.5)))
	Aspecto.aplanar(self)
	for grupo in ["jugadores", "enemigos"]:
		for n in arbol.get_nodes_in_group(grupo):
			Aspecto.aplanar(n)
	arbol.node_added.connect(_aplanar_nuevo)


func _aplanar_nuevo(nodo: Node) -> void:
	if nodo is MeshInstance3D:
		# Espera a que quien lo creó le ponga el material.
		(func() -> void: if is_instance_valid(nodo): Aspecto.aplanar(nodo)).call_deferred()


func _exit_tree() -> void:
	if get_tree().node_added.is_connected(_aplanar_nuevo):
		get_tree().node_added.disconnect(_aplanar_nuevo)


## Día y noche ("luz": {"ciclo": true}): el sol da la vuelta y el cielo se oscurece de noche.
func _process(_delta: float) -> void:
	if tipo.is_empty() or not tipo["ciclo"]:
		set_process(false)
		return
	aplicar_hora(TipoJuego.hora(tipo, Time.get_unix_time_from_system()))


## Cámaras lejanas (isométrica, cenital): la niebla empieza más lejos, si no taparía todo.
func alejar_niebla(metros: float) -> void:
	if _entorno:
		_entorno.fog_depth_begin += metros
		_entorno.fog_depth_end += metros


## 0-24. A las 6 sale el sol, a las 12 está arriba, a las 18 se pone.
func aplicar_hora(h: float) -> void:
	if _sol == null or _entorno == null:
		return
	var altura := sin((h - 6.0) / 24.0 * TAU)            # 1 al mediodía, -1 a medianoche
	var dia := smoothstep(-0.15, 0.25, altura)            # 0 de noche, 1 de día
	var ocaso := clampf(1.0 - absf(altura) * 3.0, 0.0, 1.0) * dia
	luz_dia = dia
	_sol.rotation_degrees = Vector3(-maxf(4.0, rad_to_deg(asin(clampf(altura, -1.0, 1.0)))) if altura > 0.0 else -25.0,
		_sol_base["rotacion"].y + (h - 12.0) * 7.5, 0.0)
	_sol.light_energy = lerpf(0.35, _sol_base["energia"], dia)   # de noche, luz de luna (se sigue viendo)
	_sol.light_color = Color(0.55, 0.65, 1.0).lerp(_sol_base["color"].lerp(Color(1.0, 0.6, 0.35), ocaso), dia)
	var noche_arriba := Color(0.03, 0.05, 0.13)
	var noche_horizonte := Color(0.13, 0.17, 0.3)
	var cielo := _entorno.sky.sky_material as ProceduralSkyMaterial
	cielo.sky_top_color = noche_arriba.lerp(_colores_cielo[0], dia)
	var horizonte: Color = noche_horizonte.lerp(_colores_cielo[1].lerp(Color(1.0, 0.55, 0.3), ocaso * 0.7), dia)
	cielo.sky_horizon_color = horizonte
	cielo.ground_horizon_color = horizonte
	cielo.ground_bottom_color = _colores_cielo[2].lerp(horizonte, 0.7).lerp(noche_horizonte * 0.6, 1.0 - dia)
	_entorno.fog_light_color = horizonte
	_entorno.ambient_light_energy = lerpf(0.55, 0.9, dia)


## Portal: un anillo brillante con el nombre del mundo de destino.
## Solo es visual; quien decide el viaje es Cardinal en el servidor.
func _construir_portal(p: Dictionary) -> void:
	var radio := float(p.get("radio", 1.5))
	var color := _color(p.get("color"), Color("#7fd4ff"))
	var base := Node3D.new()
	base.position = _v3(p.get("pos"), Vector3.ZERO)
	add_child(base)

	var anillo := MeshInstance3D.new()
	var toro := TorusMesh.new()
	toro.inner_radius = radio * 0.85
	toro.outer_radius = radio
	anillo.mesh = toro
	anillo.rotation_degrees.x = 90.0
	anillo.position.y = radio + 0.1
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.emission_enabled = true
	material.emission = color
	material.emission_energy_multiplier = 2.5
	anillo.material_override = material
	base.add_child(anillo)

	var etiqueta := Label3D.new()
	etiqueta.text = "→ " + str(p.get("nombre", p.get("destino", "")))
	etiqueta.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	etiqueta.position.y = radio * 2.0 + 0.6
	etiqueta.modulate = color
	etiqueta.font_size = 44
	etiqueta.outline_size = 10
	etiqueta.visibility_range_end = 45.0   # de más lejos no se lee: no se dibuja
	base.add_child(etiqueta)


## NPC: personaje con sombrero (core/muneco.gd), nombre y un marcador de misión encima.
## Es solo visual (sin colisión); hablar con él lo valida Cardinal.
func _construir_npc(n: Dictionary) -> void:
	var color := _color(n.get("color"), Color("#d9c27a"))
	var base := Node3D.new()
	base.position = _v3(n.get("pos"), Vector3.ZERO)
	base.rotation_degrees.y = float(n.get("giro", 0.0))
	add_child(base)
	_npcs_base[str(n.get("id", ""))] = base

	var estilo := str(n.get("estilo", "npc"))
	var muneco := Muneco.crear(color, estilo if Muneco.ESTILOS_NPC.has(estilo) else "npc", Color("#d9a982"), color.darkened(0.6))
	base.add_child(muneco)

	var etiqueta := Label3D.new()
	etiqueta.text = str(n.get("nombre", n.get("id", "")))
	etiqueta.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	etiqueta.position.y = 2.55
	etiqueta.modulate = color.lightened(0.35)
	etiqueta.font_size = 40
	etiqueta.pixel_size = 0.007
	etiqueta.outline_size = 10
	etiqueta.visibility_range_end = 45.0   # de más lejos no se lee: no se dibuja
	base.add_child(etiqueta)

	var marcador := Label3D.new()
	marcador.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	marcador.position.y = 3.15
	marcador.modulate = Color(1.0, 0.85, 0.2)
	marcador.font_size = 96
	marcador.pixel_size = 0.009
	marcador.outline_size = 18
	base.add_child(marcador)
	marcadores_npc[str(n.get("id"))] = marcador


## Rendimiento: los bloques fijos del mismo color y acabado se dibujan juntos, en UNA llamada
## (MultiMesh: una caja escalada por bloque). Su textura es triplanar en coordenadas del mundo,
## así que se ven igual. Los choques no cambian (cada bloque conserva su cuerpo). No se agrupan
## los bloques con "id" (los eventos los mueven), con "textura" propia, con mecánica (agua, lava…)
## ni en el editor (allí cada bloque se elige y se edita).
const MIN_GRUPO := 2


func _agrupar_bloques() -> void:
	var bloques: Array = datos.get("bloques", [])
	var grupos := {}   # "color|acabado" -> [material, [[transformación, malla original]]]
	for cuerpo in get_children():
		if not cuerpo is StaticBody3D or not cuerpo.has_meta("indice_bloque"):
			continue
		var i := int(cuerpo.get_meta("indice_bloque"))
		if i < 0 or i >= bloques.size() or not bloques[i] is Dictionary:
			continue
		var b: Dictionary = bloques[i]
		if b.has("id") or b.has("textura") or str(b.get("mecanica", "")) != "":
			continue
		var malla: MeshInstance3D = null
		for hijo in cuerpo.get_children():
			if hijo is MeshInstance3D:
				malla = hijo
		if malla == null or not malla.mesh is BoxMesh or not malla.material_override is StandardMaterial3D:
			continue
		var material := malla.material_override as StandardMaterial3D
		var clave := "%s|%s" % [material.albedo_color.to_html(), str(b.get("acabado", ""))]
		if not grupos.has(clave):
			grupos[clave] = [material, []]
		var escala := Transform3D(Basis.from_scale((malla.mesh as BoxMesh).size), Vector3.ZERO)
		grupos[clave][1].append([(cuerpo as Node3D).transform * escala, malla])
	for clave in grupos:
		var lista: Array = grupos[clave][1]
		if lista.size() < MIN_GRUPO:
			continue
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = BoxMesh.new()
		mm.instance_count = lista.size()
		for k in lista.size():
			mm.set_instance_transform(k, lista[k][0])
			var original: MeshInstance3D = lista[k][1]
			original.get_parent().remove_child(original)
			original.free()
		var juntos := MultiMeshInstance3D.new()
		juntos.name = "BloquesJuntos"
		juntos.multimesh = mm
		juntos.material_override = grupos[clave][0]
		add_child(juntos)


func _construir_bloque(b: Dictionary, indice: int) -> void:
	var tamano := _v3(b.get("tam"), Vector3.ONE)
	var cuerpo := StaticBody3D.new()
	cuerpo.set_meta("indice_bloque", indice)
	cuerpo.set_meta("id_bloque", str(b.get("_id", "")))  # el editor lo usa para saber qué bloque borrar
	if b.get("id") is String:
		_bloques_por_id[b["id"]] = cuerpo  # los eventos lo ocultan, muestran o mueven
	cuerpo.position = _v3(b.get("pos"), Vector3.ZERO)
	cuerpo.rotation_degrees.y = float(b.get("giro", 0.0))

	var colision := CollisionShape3D.new()
	var forma := BoxShape3D.new()
	forma.size = tamano
	colision.shape = forma
	cuerpo.add_child(colision)
	var mecanica := str(b.get("mecanica", ""))
	if not TipoJuego.es_solido(b):
		# Un volumen (agua, viento...): se atraviesa. Sigue en la capa 2 para que el editor
		# pueda elegirlo con clic, pero jugadores y enemigos (capa 1) no chocan con él.
		cuerpo.collision_layer = 2
		cuerpo.collision_mask = 0

	var malla := MeshInstance3D.new()
	var caja := BoxMesh.new()
	caja.size = tamano
	malla.mesh = caja
	var color_defecto := Color(TipoJuego.MECANICAS[mecanica]["color"]) if TipoJuego.MECANICAS.has(mecanica) else Color(0.6, 0.6, 0.6)
	var material := Aspecto.material_acabado(_color(b.get("color"), color_defecto), str(b.get("acabado", "")))
	if mecanica == "agua" or mecanica == "lava":
		# Superficie con olas: la caja se subdivide arriba (un cuadro por metro, hasta 64).
		caja.subdivide_width = clampi(int(absf(tamano.x)), 1, 64)
		caja.subdivide_depth = clampi(int(absf(tamano.z)), 1, 64)
	if TipoJuego.MECANICAS.has(mecanica):
		Aspecto.vestir_mecanica(material, mecanica)
		if not TipoJuego.es_solido(b):
			malla.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var fluido := (mecanica == "agua" or mecanica == "lava") and not b.has("textura") and str(b.get("acabado", "")) == ""
	malla.material_override = Aspecto.material_fluido(material.albedo_color, mecanica == "lava") if fluido else material
	if b.has("textura"):
		_materiales_bloques.append({"bloque": b, "material": material})
	cuerpo.add_child(malla)

	add_child(cuerpo)
