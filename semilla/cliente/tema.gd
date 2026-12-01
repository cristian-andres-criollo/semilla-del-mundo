extends RefCounted
## Aspecto común de la interfaz (inicio, ayuda y editor): botones que se ven
## como botones, paneles con márgenes y bordes redondeados.

## Aspecto del inicio: botones que se ven como botones, panel con márgenes.
static func tema() -> Theme:
	var t := Theme.new()
	t.default_font_size = 17
	var panel := _caja(Color(0.11, 0.13, 0.16, 0.97), Color(0.3, 0.6, 0.4), 12, 28)
	t.set_stylebox("panel", "PanelContainer", panel)
	var colores := {
		"normal": Color(0.18, 0.24, 0.22), "hover": Color(0.22, 0.36, 0.28),
		"pressed": Color(0.16, 0.46, 0.3), "focus": Color(0, 0, 0, 0), "disabled": Color(0.15, 0.15, 0.15),
	}
	for estado_boton in colores:
		var caja := _caja(colores[estado_boton], Color(0.35, 0.7, 0.45) if estado_boton != "normal" else Color(0.28, 0.4, 0.33), 8, 12)
		if estado_boton == "focus":
			caja.draw_center = false
		t.set_stylebox(estado_boton, "Button", caja)
	t.set_color("font_hover_color", "Button", Color(1, 1, 1))
	t.set_stylebox("normal", "LineEdit", _caja(Color(0.07, 0.08, 0.1), Color(0.3, 0.35, 0.4), 6, 10))
	return t


static func _caja(fondo: Color, borde: Color, radio: int, margen: int) -> StyleBoxFlat:
	var caja := StyleBoxFlat.new()
	caja.bg_color = fondo
	caja.border_color = borde
	caja.set_border_width_all(1)
	caja.set_corner_radius_all(radio)
	caja.set_content_margin_all(margen)
	caja.content_margin_top = margen * 0.5
	caja.content_margin_bottom = margen * 0.5
	return caja
