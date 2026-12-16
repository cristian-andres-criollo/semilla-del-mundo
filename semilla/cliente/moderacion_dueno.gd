extends RefCounted
## Panel de moderación del dueño (Publicar → Moderación): lee lo que el Cardinal de cada mundo
## publicado dejó escrito en su carpeta (reportes, sanciones en curso, vetados) y le manda
## órdenes: vetar para siempre, quitar un veto o perdonar una sanción. Las órdenes van a
## `ordenes.jsonl`; el Cardinal las lee cada 2 s (o al volver a publicar). Ver
## especificacion/cardinal.md, «El registro para el dueño».

## La misma carpeta que cliente/publicar.gd (CARPETA): no se carga ese archivo para no depender de la red.
const CARPETA_PUBLICAR := "user://publicar"

const MAX_REPORTES := 30
const ORDENES := ["vetar", "quitar_veto", "perdonar"]


## Los mundos que este computador publicó alguna vez: [{id, carpeta}] (carpeta = la del Cardinal).
static func mundos(base := "") -> Array:
	if base == "":
		base = ProjectSettings.globalize_path(CARPETA_PUBLICAR)
	var lista := []
	for id in DirAccess.get_directories_at(base):
		var carpeta := base.path_join(id).path_join("cardinal-datos")
		if DirAccess.dir_exists_absolute(carpeta):
			lista.append({"id": id, "carpeta": carpeta})
	return lista


## Lo que hay que revisar: {reportes (los más nuevos primero), sanciones, vetados}.
static func leer(carpeta: String, ahora_unix := -1.0) -> Dictionary:
	if ahora_unix < 0.0:
		ahora_unix = Time.get_unix_time_from_system()
	var reportes := []
	for linea in FileAccess.get_file_as_string(carpeta.path_join("reportes.jsonl")).split("\n", false):
		var r: Variant = JSON.parse_string(linea)
		if r is Dictionary:
			reportes.append(r)
	reportes.reverse()
	reportes = reportes.slice(0, MAX_REPORTES)
	var sanciones := []
	var s: Variant = JSON.parse_string(FileAccess.get_file_as_string(carpeta.path_join("sanciones.json")))
	if s is Dictionary:
		for nombre in s:
			var d: Variant = s[nombre]
			if d is Dictionary and float(d.get("hasta", 0)) > ahora_unix:
				sanciones.append({"jugador": str(nombre), "tipo": str(d.get("tipo", "")), "motivo": str(d.get("motivo", "")),
					"minutos": int(ceil((float(d["hasta"]) - ahora_unix) / 60.0))})
	var config: Variant = JSON.parse_string(FileAccess.get_file_as_string(carpeta.path_join("moderacion.json")))
	var vetados := []
	if config is Dictionary and config.get("vetados") is Array:
		for v in config["vetados"]:
			vetados.append(str(v))
	return {"reportes": reportes, "sanciones": sanciones, "vetados": vetados}


## Manda una orden al Cardinal de ese mundo. "" si se guardó, o el motivo.
static func ordenar(carpeta: String, orden: String, jugador: String) -> String:
	jugador = jugador.strip_edges()
	if not orden in ORDENES:
		return "orden desconocida"
	if jugador == "" or jugador.length() > 30:
		return "Escribe el nombre del jugador (hasta 30 letras)."
	var ruta := carpeta.path_join("ordenes.jsonl")
	var f := FileAccess.open(ruta, FileAccess.READ_WRITE if FileAccess.file_exists(ruta) else FileAccess.WRITE)
	if f == null:
		return "No se pudo escribir en %s." % carpeta
	f.seek_end()
	f.store_line(JSON.stringify({"orden": orden, "jugador": jugador}))
	return ""
