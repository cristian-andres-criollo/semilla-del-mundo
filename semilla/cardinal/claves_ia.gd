extends RefCounted
## Claves de los proveedores de IA (Groq, OpenRouter, Gemini) que la persona pone
## en «Publicar → IA de Cardinal». Se guardan solo en este computador
## (user://ia.cfg), y solo las usan los servidores que arranca este juego:
## nunca se envían a los jugadores. Una variable de entorno ya puesta
## (GROQ_API_KEY…) tiene prioridad sobre lo guardado aquí.

const ARCHIVO := "user://ia.cfg"
## nombre → [variable de entorno, dónde se consigue la clave gratis]
const PROVEEDORES := {
	"groq": ["GROQ_API_KEY", "https://console.groq.com/keys"],
	"openrouter": ["OPENROUTER_API_KEY", "https://openrouter.ai/keys"],
	"gemini": ["GEMINI_API_KEY", "https://aistudio.google.com/apikey"],
}


static func leer(nombre: String) -> String:
	var cfg := ConfigFile.new()
	if cfg.load(ARCHIVO) != OK:
		return ""
	return str(cfg.get_value("claves", nombre, "")).strip_edges()


static func guardar(nombre: String, clave: String) -> void:
	var cfg := ConfigFile.new()
	cfg.load(ARCHIVO)
	if clave.strip_edges() == "":
		if cfg.has_section_key("claves", nombre):
			cfg.erase_section_key("claves", nombre)
	else:
		cfg.set_value("claves", nombre, clave.strip_edges())
	cfg.save(ARCHIVO)


## La clave de una variable (GROQ_API_KEY…): la del entorno o, si no hay, la guardada.
static func por_variable(variable: String) -> String:
	var del_entorno := OS.get_environment(variable).strip_edges()
	if del_entorno != "":
		return del_entorno
	for nombre in PROVEEDORES:
		if PROVEEDORES[nombre][0] == variable:
			return leer(nombre)
	return ""


## Pone las claves guardadas en el entorno de este proceso, para que los
## servidores que arranca el juego (semilla-cardinal) las hereden.
static func aplicar_entorno() -> void:
	for nombre in PROVEEDORES:
		var variable: String = PROVEEDORES[nombre][0]
		var clave := leer(nombre)
		if clave != "" and OS.get_environment(variable).strip_edges() == "":
			OS.set_environment(variable, clave)


## ¿Hay al menos una clave (guardada o en el entorno)?
static func hay_alguna() -> bool:
	for nombre in PROVEEDORES:
		if por_variable(PROVEEDORES[nombre][0]) != "":
			return true
	return false
