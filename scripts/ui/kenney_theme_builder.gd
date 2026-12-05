class_name KenneyThemeBuilder
extends RefCounted
## Builds a 100% Kenney.nl-styled Godot Theme (panels, buttons, progress bars, font).

const FONT_FUTURE := preload("res://assets/kenney/fonts/Kenney Future Narrow.ttf")

const TEX_PANEL_BROWN := preload("res://assets/kenney/ui/panel_brown.png")
const TEX_PANEL_INSET := preload("res://assets/kenney/ui/panelInset_beige.png")
const TEX_PANEL_BEIGE := preload("res://assets/kenney/ui/panel_beigeLight.png")

const TEX_BTN_LONG := preload("res://assets/kenney/ui/buttonLong_brown.png")
const TEX_BTN_LONG_PRESSED := preload("res://assets/kenney/ui/buttonLong_brown_pressed.png")
const TEX_BTN_SQ := preload("res://assets/kenney/ui/buttonSquare_brown.png")
const TEX_BTN_SQ_PRESSED := preload("res://assets/kenney/ui/buttonSquare_brown_pressed.png")
const TEX_BTN_SQ_BEIGE := preload("res://assets/kenney/ui/buttonSquare_beige.png")
const TEX_BTN_SQ_BEIGE_PRESSED := preload("res://assets/kenney/ui/buttonSquare_beige_pressed.png")

const TEX_BAR_BACK := preload("res://assets/kenney/ui/barBack_horizontalMid.png")
const TEX_BAR_GREEN := preload("res://assets/kenney/ui/barGreen_horizontalMid.png")
const TEX_BAR_RED := preload("res://assets/kenney/ui/barRed_horizontalMid.png")
const TEX_BAR_BLUE := preload("res://assets/kenney/ui/barBlue_horizontalBlue.png")
const TEX_BAR_YELLOW := preload("res://assets/kenney/ui/barYellow_horizontalMid.png")


static func make_panel_style(tex: Texture2D, margin: int = 12, pad_x: int = 10, pad_y: int = 8) -> StyleBoxTexture:
	var sb := StyleBoxTexture.new()
	sb.texture = tex
	sb.texture_margin_left = margin
	sb.texture_margin_right = margin
	sb.texture_margin_top = margin
	sb.texture_margin_bottom = margin
	sb.content_margin_left = pad_x
	sb.content_margin_right = pad_x
	sb.content_margin_top = pad_y
	sb.content_margin_bottom = pad_y
	return sb


static func make_button_style(tex: Texture2D, tint: Color = Color.WHITE, margin: int = 10) -> StyleBoxTexture:
	var sb := StyleBoxTexture.new()
	sb.texture = tex
	sb.modulate_color = tint
	sb.texture_margin_left = margin
	sb.texture_margin_right = margin
	sb.texture_margin_top = margin
	sb.texture_margin_bottom = margin
	sb.content_margin_left = 8
	sb.content_margin_right = 8
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	return sb


static func build_theme() -> Theme:
	var t := Theme.new()
	t.default_font = FONT_FUTURE
	t.default_font_size = 15

	t.set_stylebox("panel", "PanelContainer", make_panel_style(TEX_PANEL_BROWN, 14, 12, 10))
	t.set_stylebox("panel", "InsetPanel", make_panel_style(TEX_PANEL_INSET, 12, 10, 8))
	t.set_stylebox("panel", "LightPanel", make_panel_style(TEX_PANEL_BEIGE, 12, 10, 8))

	t.set_stylebox("normal", "Button", make_button_style(TEX_BTN_SQ, Color(1.0, 1.0, 1.0), 10))
	t.set_stylebox("hover", "Button", make_button_style(TEX_BTN_SQ, Color(1.12, 1.06, 0.96), 10))
	t.set_stylebox("pressed", "Button", make_button_style(TEX_BTN_SQ_PRESSED, Color(0.95, 0.92, 0.88), 10))
	t.set_stylebox("focus", "Button", make_button_style(TEX_BTN_SQ, Color(1.14, 1.08, 0.92), 10))
	t.set_stylebox("disabled", "Button", make_button_style(TEX_BTN_SQ, Color(0.65, 0.65, 0.65, 0.75), 10))

	t.set_stylebox("normal", "ActiveButton", make_button_style(TEX_BTN_SQ_BEIGE, Color(1.0, 0.98, 0.88), 10))
	t.set_stylebox("hover", "ActiveButton", make_button_style(TEX_BTN_SQ_BEIGE, Color(1.08, 1.04, 0.92), 10))
	t.set_stylebox("pressed", "ActiveButton", make_button_style(TEX_BTN_SQ_BEIGE_PRESSED, Color.WHITE, 10))
	t.set_stylebox("focus", "ActiveButton", make_button_style(TEX_BTN_SQ_BEIGE, Color(1.08, 1.04, 0.92), 10))

	t.set_color("font_color", "Label", Color(0.98, 0.95, 0.86))
	t.set_color("font_shadow_color", "Label", Color(0.14, 0.09, 0.05, 0.75))
	t.set_constant("shadow_offset_x", "Label", 1)
	t.set_constant("shadow_offset_y", "Label", 1)

	t.set_color("font_color", "Button", Color(0.98, 0.94, 0.85))
	t.set_color("font_hover_color", "Button", Color(1.0, 0.98, 0.90))
	t.set_color("font_pressed_color", "Button", Color(0.92, 0.84, 0.70))

	var bar_bg := StyleBoxTexture.new()
	bar_bg.texture = TEX_BAR_BACK
	bar_bg.texture_margin_left = 4
	bar_bg.texture_margin_right = 4
	bar_bg.texture_margin_top = 4
	bar_bg.texture_margin_bottom = 4
	t.set_stylebox("background", "ProgressBar", bar_bg)

	var bar_fill := StyleBoxTexture.new()
	bar_fill.texture = TEX_BAR_GREEN
	bar_fill.texture_margin_left = 3
	bar_fill.texture_margin_right = 3
	bar_fill.texture_margin_top = 3
	bar_fill.texture_margin_bottom = 3
	t.set_stylebox("fill", "ProgressBar", bar_fill)

	return t


static func make_bar_fill(color_kind: String) -> StyleBoxTexture:
	var sb := StyleBoxTexture.new()
	match color_kind:
		"red":
			sb.texture = TEX_BAR_RED
		"blue":
			sb.texture = TEX_BAR_BLUE
		"yellow":
			sb.texture = TEX_BAR_YELLOW
		_:
			sb.texture = TEX_BAR_GREEN
	sb.texture_margin_left = 3
	sb.texture_margin_right = 3
	sb.texture_margin_top = 3
	sb.texture_margin_bottom = 3
	return sb
