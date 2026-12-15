extends RefCounted
## Las clases de entidad del protocolo (especificacion/protocolo.md, «Entidades»):
## qué datos lleva el mensaje "aparecer" de cada una y cómo el cliente vuelve a
## armar con ellos los datos que necesita para crearla.
##
## Lo que sale del mundo (reglas, catálogo de objetos, tipos de enemigo,
## misiones) NO viaja con cada entidad: el cliente ya tiene el mundo.
## Lo que es solo del servidor (marcas, pasaporte) tampoco.

const Protocolo = preload("res://red/protocolo.gd")
const Entidades = preload("res://core/entidades.gd")


## Servidor: campos propios de la clase (la posición, el giro y los campos que
## cambian los añade red/protocolo.gd).
static func codificar(clase: String, nodo: Node, datos: Dictionary) -> Dictionary:
	match clase:
		"jugador":
			return {"nombre": str(datos.get("nombre", "")), "tono": float(datos.get("tono", 0.5)),
				"mundo": str(datos.get("id_mundo", ""))}
		"enemigo":
			return {"tipo": str(datos.get("tipo", ""))}
		"botin":
			return {"objeto": str(datos.get("objeto", ""))}
		"entidad":
			# Solo lo que difiere del tipo (el cliente ya tiene los tipos en el mundo).
			return {"tipo": str(datos.get("tipo", "")), "giro": float(datos.get("giro", 0.0)),
				"comps": nodo.comps_propios() if nodo.has_method("comps_propios") else {}}
	return {}


## Cliente: datos para la función que crea la entidad (los mismos que usa el
## servidor), a partir del mensaje y del mundo. {} si no se puede crear.
static func decodificar(clase: String, id: int, msg: Dictionary, mundo: Node) -> Dictionary:
	if mundo == null:
		return {}
	var pos: Vector3 = Protocolo.desde_json(msg.get("pos"), Protocolo.V3)
	match clase:
		"jugador":
			return {
				"id": id,
				"pos": pos,
				"nombre": Protocolo.desde_json(msg.get("nombre"), Protocolo.T).left(32),
				"tono": Protocolo.desde_json(msg.get("tono"), Protocolo.F),
				"nivel": Protocolo.desde_json(msg.get("nivel"), Protocolo.I),
				"experiencia": Protocolo.desde_json(msg.get("experiencia"), Protocolo.I),
				"inventario": Protocolo.desde_json(msg.get("inventario"), Protocolo.D),
				"equipo": Protocolo.desde_json(msg.get("equipo"), Protocolo.D),
				"misiones": Protocolo.desde_json(msg.get("misiones"), Protocolo.D),
				"id_mundo": Protocolo.desde_json(msg.get("mundo"), Protocolo.T),
				"reglas": mundo.datos_reglas(),
				"catalogo": mundo.catalogo_objetos(),
				"misiones_def": mundo.misiones(),
			}
		"enemigo":
			var tipo: String = Protocolo.desde_json(msg.get("tipo"), Protocolo.T)
			if not mundo.tipos_enemigo().has(tipo):
				return {}
			return {"n": id, "tipo": tipo, "reglas": mundo.datos_reglas(), "def": mundo.tipos_enemigo()[tipo], "pos": pos}
		"entidad":
			var tipo_e: String = Protocolo.desde_json(msg.get("tipo"), Protocolo.T)
			var tipos: Variant = mundo.datos.get("tipos_entidad", {})
			if not tipos is Dictionary or not tipos.has(tipo_e):
				return {}
			var base := Entidades.componentes(tipos, tipo_e)
			var comps := base
			var propios: Variant = msg.get("comps")
			if propios is Dictionary:
				comps = Entidades.combinar(base, propios)
				var recursos: Variant = mundo.datos.get("recursos", {})
				if Entidades.validar_componentes(tipo_e, comps, mundo.catalogo_objetos(), recursos if recursos is Dictionary else {}) != "":
					comps = base   # lo propio no es válido: se ve como su tipo
			return {"n": id, "tipo": tipo_e, "comps": comps, "base": base,
				"nombre": str(tipos[tipo_e].get("nombre", tipo_e)), "pos": pos,
				"giro": Protocolo.desde_json(msg.get("giro"), Protocolo.F), "reglas": mundo.datos_reglas()}
		"botin":
			var objeto: String = Protocolo.desde_json(msg.get("objeto"), Protocolo.T)
			var catalogo: Dictionary = mundo.catalogo_objetos()
			if not catalogo.has(objeto):
				return {}
			return {"n": id, "objeto": objeto, "def": catalogo[objeto], "pos": pos}
	return {}
