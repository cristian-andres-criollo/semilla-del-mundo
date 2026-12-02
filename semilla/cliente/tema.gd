extends RefCounted
## Aspecto común de la interfaz (inicio, ayuda y editor): botones que se ven
## como botones, paneles con márgenes y bordes redondeados.

## Aspecto del inicio: botones que se ven como botones, panel con márgenes.
static func tema() -> Theme:
	var t := Theme.new()
	t.default_font_size = 17
	var panel := _caja(Color(0.08, 0.1, 0.12, 0.88), Color(0.36, 0.6, 0.45, 0.55), 14, 28)
	panel.shadow_color = Color(0, 0, 0, 0.35)
	panel.shadow_size = 18
	panel.shadow_offset = Vector2(0, 6)
	t.set_stylebox("panel", "PanelContainer", panel)
	var colores := {
		"normal": Color(0.15, 0.2, 0.19, 0.92), "hover": Color(0.2, 0.33, 0.26),
		"pressed": Color(0.16, 0.46, 0.3), "focus": Color(0, 0, 0, 0), "disabled": Color(0.15, 0.15, 0.15),
	}
	for estado_boton in colores:
		var caja := _caja(colores[estado_boton], Color(0.35, 0.7, 0.45) if estado_boton != "normal" else Color(0.28, 0.4, 0.33), 8, 12)
		if estado_boton == "focus":
			caja.draw_center = false
		t.set_stylebox(estado_boton, "Button", caja)
	t.set_color("font_hover_color", "Button", Color(1, 1, 1))
	t.set_color("font_color", "Label", Color(0.93, 0.95, 0.94))
	t.set_color("checkbox_unchecked_color", "CheckBox", Color(0.75, 0.82, 0.78))
	t.set_color("checkbox_checked_color", "CheckBox", Color(0.45, 0.9, 0.6))
	for estado_casilla in ["normal", "hover", "pressed", "focus", "hover_pressed", "disabled"]:
		t.set_stylebox(estado_casilla, "CheckBox", StyleBoxEmpty.new())
	var separador := StyleBoxLine.new()
	separador.color = Color(0.36, 0.6, 0.45, 0.35)
	separador.thickness = 1
	t.set_stylebox("separator", "HSeparator", separador)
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
