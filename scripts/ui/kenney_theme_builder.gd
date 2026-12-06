class_name KenneyThemeBuilder
extends RefCounted
## Builds a calm, legible translucent glass theme paired with Kenney.nl iconography.


static func make_flat_box(
	bg: Color,
	border: Color = Color(0.0, 0.0, 0.0, 0.0),
	radius: int = 8,
	pad_x: int = 10,
	pad_y: int = 8,
	shadow: float = 0.0
) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.set_corner_radius_all(radius)
	if border.a > 0.001:
		sb.border_color = border
		sb.set_border_width_all(1)
	sb.content_margin_left = pad_x
	sb.content_margin_right = pad_x
	sb.content_margin_top = pad_y
	sb.content_margin_bottom = pad_y
	if shadow > 0.0:
		sb.shadow_size = int(shadow)
		sb.shadow_color = Color(0.0, 0.0, 0.0, 0.28)
		sb.shadow_offset = Vector2(0.0, 3.0)
	sb.anti_aliasing = true
	return sb


static func build_theme() -> Theme:
	var t := Theme.new()
	t.default_font = ThemeDB.fallback_font
	t.default_font_size = 13

	t.set_type_variation(&"InsetPanel", &"PanelContainer")
	t.set_type_variation(&"ChipPanel", &"PanelContainer")
	t.set_type_variation(&"KeycapPanel", &"PanelContainer")
	t.set_type_variation(&"ActiveButton", &"Button")
	t.set_type_variation(&"HistoryRowButton", &"Button")

	t.set_stylebox("panel", "PanelContainer", make_flat_box(
		Color(0.09, 0.10, 0.12, 0.84),
		Color(0.92, 0.86, 0.74, 0.20),
		11, 12, 10, 8.0
	))
	t.set_stylebox("panel", "InsetPanel", make_flat_box(
		Color(1.0, 0.98, 0.94, 0.06),
		Color(1.0, 0.96, 0.88, 0.10),
		8, 10, 8
	))
	t.set_stylebox("panel", "ChipPanel", make_flat_box(
		Color(1.0, 0.97, 0.90, 0.08),
		Color(1.0, 0.96, 0.88, 0.12),
		7, 8, 4
	))
	t.set_stylebox("panel", "KeycapPanel", make_flat_box(
		Color(1.0, 0.97, 0.90, 0.11),
		Color(1.0, 0.96, 0.88, 0.20),
		5, 7, 2
	))

	t.set_stylebox("normal", "Button", make_flat_box(
		Color(1.0, 0.97, 0.92, 0.08),
		Color(1.0, 0.96, 0.88, 0.14),
		7, 8, 4
	))
	t.set_stylebox("hover", "Button", make_flat_box(
		Color(1.0, 0.97, 0.92, 0.16),
		Color(1.0, 0.96, 0.88, 0.28),
		7, 8, 4
	))
	t.set_stylebox("pressed", "Button", make_flat_box(
		Color(1.0, 0.97, 0.92, 0.22),
		Color(1.0, 0.96, 0.88, 0.34),
		7, 8, 4
	))
	t.set_stylebox("focus", "Button", make_flat_box(
		Color(1.0, 0.97, 0.92, 0.14),
		Color(1.0, 0.96, 0.88, 0.26),
		7, 8, 4
	))
	t.set_stylebox("disabled", "Button", make_flat_box(
		Color(1.0, 0.97, 0.92, 0.03),
		Color(1.0, 0.96, 0.88, 0.06),
		7, 8, 4
	))

	t.set_stylebox("normal", "ActiveButton", make_flat_box(
		Color(0.95, 0.72, 0.28, 0.22),
		Color(0.98, 0.78, 0.36, 0.62),
		7, 8, 4
	))
	t.set_stylebox("hover", "ActiveButton", make_flat_box(
		Color(0.98, 0.76, 0.34, 0.30),
		Color(0.98, 0.80, 0.42, 0.75),
		7, 8, 4
	))
	t.set_stylebox("pressed", "ActiveButton", make_flat_box(
		Color(0.95, 0.72, 0.28, 0.36),
		Color(0.98, 0.82, 0.46, 0.82),
		7, 8, 4
	))
	t.set_stylebox("focus", "ActiveButton", make_flat_box(
		Color(0.98, 0.76, 0.34, 0.28),
		Color(0.98, 0.78, 0.36, 0.65),
		7, 8, 4
	))

	t.set_stylebox("normal", "HistoryRowButton", make_flat_box(
		Color(1.0, 0.98, 0.94, 0.05),
		Color(1.0, 0.96, 0.88, 0.09),
		7, 8, 6
	))
	t.set_stylebox("hover", "HistoryRowButton", make_flat_box(
		Color(1.0, 0.96, 0.86, 0.13),
		Color(0.98, 0.82, 0.48, 0.36),
		7, 8, 6
	))
	t.set_stylebox("pressed", "HistoryRowButton", make_flat_box(
		Color(1.0, 0.96, 0.86, 0.19),
		Color(0.98, 0.82, 0.48, 0.46),
		7, 8, 6
	))
	t.set_stylebox("focus", "HistoryRowButton", make_flat_box(
		Color(1.0, 0.96, 0.86, 0.12),
		Color(0.98, 0.82, 0.48, 0.32),
		7, 8, 6
	))

	t.set_color("font_color", "Label", Color(0.95, 0.93, 0.89))
	t.set_color("font_shadow_color", "Label", Color(0.0, 0.0, 0.0, 0.0))

	t.set_color("font_color", "Button", Color(0.94, 0.92, 0.88))
	t.set_color("font_hover_color", "Button", Color(1.0, 0.99, 0.96))
	t.set_color("font_pressed_color", "Button", Color(1.0, 0.95, 0.82))

	t.set_color("font_color", "ActiveButton", Color(1.0, 0.94, 0.76))
	t.set_color("font_hover_color", "ActiveButton", Color(1.0, 0.97, 0.86))
	t.set_color("font_pressed_color", "ActiveButton", Color(1.0, 0.95, 0.78))

	t.set_color("font_color", "HistoryRowButton", Color(0.94, 0.92, 0.88))
	t.set_color("font_hover_color", "HistoryRowButton", Color(1.0, 0.98, 0.93))

	t.set_stylebox("background", "ProgressBar", make_flat_box(
		Color(1.0, 1.0, 1.0, 0.10),
		Color(0.0, 0.0, 0.0, 0.0),
		4, 0, 0
	))
	t.set_stylebox("fill", "ProgressBar", make_bar_fill("green"))

	return t


static func make_bar_fill(color_kind: String) -> StyleBoxFlat:
	var col := Color(0.36, 0.79, 0.44)
	match color_kind:
		"red":
			col = Color(0.91, 0.42, 0.42)
		"blue":
			col = Color(0.35, 0.66, 0.94)
		"yellow":
			col = Color(0.94, 0.73, 0.28)
	return make_flat_box(col, Color(0.0, 0.0, 0.0, 0.0), 4, 0, 0)
