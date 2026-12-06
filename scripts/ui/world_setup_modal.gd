class_name WorldSetupModal
extends CanvasLayer
## Sleek responsive startup & new-world procedural generation modal.

signal world_generate_requested(config: RefCounted)
signal modal_closed

const WorldGenConfigScript := preload("res://scripts/sim/world_gen_config.gd")
const ICON_COLONIST := preload("res://assets/kenney/icons/character.png")
const ICON_HEART := preload("res://assets/kenney/icons/suit_hearts.png")
const ICON_WOOD := preload("res://assets/kenney/icons/resource_wood.png")
const ICON_CLOSE := preload("res://assets/kenney/icons/cross.png")

var _root_ctrl: Control
var _margin: MarginContainer
var _panel: PanelContainer
var _scroll: ScrollContainer
var _content_col: VBoxContainer

var _seed_label: Label
var _close_btn: Button
var _size_buttons: Dictionary = {} # int PlanetSize -> Button
var _era_buttons: Dictionary = {} # int StartEra -> Button

var _wetness_val_lbl: Label
var _wetness_slider: HSlider
var _humans_val_lbl: Label
var _humans_slider: HSlider
var _animals_val_lbl: Label
var _animals_slider: HSlider
var _trees_val_lbl: Label
var _trees_slider: HSlider
var _era_desc_label: Label

var _config: WorldGenConfigScript = WorldGenConfigScript.create_default()
var _is_initial_boot: bool = false


func _ready() -> void:
	layer = 5
	visible = false

	_root_ctrl = Control.new()
	_root_ctrl.name = "SetupRoot"
	_root_ctrl.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root_ctrl.mouse_filter = Control.MOUSE_FILTER_STOP
	_root_ctrl.theme = KenneyThemeBuilder.build_theme()
	add_child(_root_ctrl)

	var dimmer := ColorRect.new()
	dimmer.name = "BackdropDimmer"
	dimmer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dimmer.color = Color(0.03, 0.04, 0.06, 0.56)
	dimmer.mouse_filter = Control.MOUSE_FILTER_STOP
	_root_ctrl.add_child(dimmer)

	_margin = MarginContainer.new()
	_margin.name = "ModalMargin"
	_margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root_ctrl.add_child(_margin)

	_panel = PanelContainer.new()
	_panel.name = "WorldSetupPanel"
	_panel.clip_contents = true
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_margin.add_child(_panel)

	var root_v := VBoxContainer.new()
	root_v.add_theme_constant_override("separation", 8)
	_panel.add_child(root_v)

	# Header
	var hdr := HBoxContainer.new()
	hdr.add_theme_constant_override("separation", 6)
	root_v.add_child(hdr)

	var title := Label.new()
	title.text = "Create World"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_font_size_override("font_size", 16)
	title.add_theme_color_override("font_color", Color(0.98, 0.86, 0.52))
	hdr.add_child(title)

	_seed_label = Label.new()
	_seed_label.text = "Seed #0"
	_seed_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_seed_label.add_theme_font_size_override("font_size", 11)
	_seed_label.add_theme_color_override("font_color", Color(0.72, 0.70, 0.66))
	hdr.add_child(_seed_label)

	var roll_btn := Button.new()
	roll_btn.name = "RollSeedBtn"
	roll_btn.text = "Roll"
	roll_btn.custom_minimum_size = Vector2(44, 26)
	roll_btn.focus_mode = Control.FOCUS_NONE
	roll_btn.add_theme_font_size_override("font_size", 11)
	roll_btn.pressed.connect(func() -> void:
		_config.world_seed = randi_range(1000, 9999)
		_sync_from_config()
	)
	hdr.add_child(roll_btn)

	_close_btn = Button.new()
	_close_btn.name = "CloseSetupBtn"
	_close_btn.icon = ICON_CLOSE
	_close_btn.expand_icon = true
	_close_btn.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_close_btn.custom_minimum_size = Vector2(26, 26)
	_close_btn.tooltip_text = "Cancel"
	_close_btn.focus_mode = Control.FOCUS_NONE
	_close_btn.pressed.connect(close_modal)
	hdr.add_child(_close_btn)

	# Scrollable body
	_scroll = ScrollContainer.new()
	_scroll.name = "SetupScroll"
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.follow_focus = false
	root_v.add_child(_scroll)

	_content_col = VBoxContainer.new()
	_content_col.name = "SetupContent"
	_content_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_content_col.add_theme_constant_override("separation", 7)
	_scroll.add_child(_content_col)

	_build_planet_size_section(_content_col)
	_build_wetness_section(_content_col)
	_build_living_things_section(_content_col)
	_build_era_section(_content_col)

	# Footer CTA
	var gen_btn := Button.new()
	gen_btn.name = "GenerateWorldBtn"
	gen_btn.text = "Start Simulation"
	gen_btn.theme_type_variation = &"ActiveButton"
	gen_btn.custom_minimum_size = Vector2(0, 34)
	gen_btn.focus_mode = Control.FOCUS_NONE
	gen_btn.add_theme_font_size_override("font_size", 14)
	gen_btn.pressed.connect(func() -> void:
		visible = false
		world_generate_requested.emit(_config.duplicate_config())
	)
	root_v.add_child(gen_btn)

	get_viewport().size_changed.connect(_reflow)
	_sync_from_config()
	_reflow()


func _build_planet_size_section(parent: Control) -> void:
	var inset := PanelContainer.new()
	inset.theme_type_variation = &"InsetPanel"
	inset.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(inset)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 5)
	inset.add_child(v)

	var lbl := Label.new()
	lbl.text = "Planet Size"
	lbl.add_theme_font_size_override("font_size", 12)
	lbl.add_theme_color_override("font_color", Color(0.88, 0.86, 0.82))
	v.add_child(lbl)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 5)
	v.add_child(row)

	var defs := [
		{"id": WorldGenConfigScript.PlanetSize.SMALL, "text": "Small"},
		{"id": WorldGenConfigScript.PlanetSize.MEDIUM, "text": "Medium"},
		{"id": WorldGenConfigScript.PlanetSize.LARGE, "text": "Large"},
	]
	for d in defs:
		var sid: int = int(d["id"])
		var btn := Button.new()
		btn.name = "SizeBtn_%s" % str(d["text"])
		btn.text = str(d["text"])
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.custom_minimum_size = Vector2(0, 28)
		btn.focus_mode = Control.FOCUS_NONE
		btn.add_theme_font_size_override("font_size", 12)
		btn.pressed.connect(func() -> void:
			_config.planet_size = sid
			_sync_from_config()
		)
		row.add_child(btn)
		_size_buttons[sid] = btn


func _build_wetness_section(parent: Control) -> void:
	var inset := PanelContainer.new()
	inset.theme_type_variation = &"InsetPanel"
	inset.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(inset)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 4)
	inset.add_child(v)

	var top := HBoxContainer.new()
	v.add_child(top)

	var lbl := Label.new()
	lbl.text = "Wetness"
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lbl.add_theme_font_size_override("font_size", 12)
	lbl.add_theme_color_override("font_color", Color(0.88, 0.86, 0.82))
	top.add_child(lbl)

	_wetness_val_lbl = Label.new()
	_wetness_val_lbl.text = "Balanced"
	_wetness_val_lbl.add_theme_font_size_override("font_size", 12)
	_wetness_val_lbl.add_theme_color_override("font_color", Color(0.56, 0.82, 0.98))
	top.add_child(_wetness_val_lbl)

	_wetness_slider = HSlider.new()
	_wetness_slider.min_value = 0.0
	_wetness_slider.max_value = 100.0
	_wetness_slider.step = 5.0
	_wetness_slider.value = 50.0
	_wetness_slider.custom_minimum_size = Vector2(120, 22)
	_wetness_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_wetness_slider.value_changed.connect(func(val: float) -> void:
		_config.wetness = clampf(val / 100.0, 0.0, 1.0)
		_wetness_val_lbl.text = _config.get_wetness_label()
	)
	v.add_child(_wetness_slider)


func _build_living_things_section(parent: Control) -> void:
	var inset := PanelContainer.new()
	inset.theme_type_variation = &"InsetPanel"
	inset.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(inset)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 5)
	inset.add_child(v)

	var hdr := Label.new()
	hdr.text = "Starting Life"
	hdr.add_theme_font_size_override("font_size", 12)
	hdr.add_theme_color_override("font_color", Color(0.88, 0.86, 0.82))
	v.add_child(hdr)

	var h_row := _make_count_slider_row(v, ICON_COLONIST, Color(1.0, 0.88, 0.56), "Humans", 2, 12, 1, 6, func(val: float) -> void:
		_config.starting_humans = int(round(val))
		_humans_val_lbl.text = "%d" % _config.starting_humans
	)
	_humans_slider = h_row["slider"]
	_humans_val_lbl = h_row["val"]

	var a_row := _make_count_slider_row(v, ICON_HEART, Color(0.92, 0.58, 0.52), "Animals", 0, 16, 1, 8, func(val: float) -> void:
		_config.starting_animals = int(round(val))
		_animals_val_lbl.text = "%d" % _config.starting_animals
	)
	_animals_slider = a_row["slider"]
	_animals_val_lbl = a_row["val"]

	var t_row := _make_count_slider_row(v, ICON_WOOD, Color(0.56, 0.86, 0.44), "Trees", 4, 40, 2, 16, func(val: float) -> void:
		_config.starting_trees = int(round(val))
		_trees_val_lbl.text = "%d" % _config.starting_trees
	)
	_trees_slider = t_row["slider"]
	_trees_val_lbl = t_row["val"]


func _make_count_slider_row(
	parent: Control,
	icon_tex: Texture2D,
	tint: Color,
	label_txt: String,
	min_v: float,
	max_v: float,
	step_v: float,
	init_v: float,
	on_change: Callable
) -> Dictionary:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	parent.add_child(row)

	var ico := TextureRect.new()
	ico.texture = icon_tex
	ico.custom_minimum_size = Vector2(14, 14)
	ico.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	ico.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	ico.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	ico.modulate = tint
	row.add_child(ico)

	var lbl := Label.new()
	lbl.text = label_txt
	lbl.custom_minimum_size = Vector2(54, 0)
	lbl.add_theme_font_size_override("font_size", 12)
	lbl.add_theme_color_override("font_color", Color(0.84, 0.82, 0.78))
	row.add_child(lbl)

	var slider := HSlider.new()
	slider.min_value = min_v
	slider.max_value = max_v
	slider.step = step_v
	slider.value = init_v
	slider.custom_minimum_size = Vector2(80, 22)
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.value_changed.connect(on_change)
	row.add_child(slider)

	var val_lbl := Label.new()
	val_lbl.text = "%d" % int(round(init_v))
	val_lbl.custom_minimum_size = Vector2(24, 0)
	val_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	val_lbl.add_theme_font_size_override("font_size", 12)
	val_lbl.add_theme_color_override("font_color", Color(0.98, 0.88, 0.62))
	row.add_child(val_lbl)

	return {"slider": slider, "val": val_lbl}


func _build_era_section(parent: Control) -> void:
	var inset := PanelContainer.new()
	inset.theme_type_variation = &"InsetPanel"
	inset.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(inset)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 5)
	inset.add_child(v)

	var lbl := Label.new()
	lbl.text = "Starting Era"
	lbl.add_theme_font_size_override("font_size", 12)
	lbl.add_theme_color_override("font_color", Color(0.88, 0.86, 0.82))
	v.add_child(lbl)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 5)
	v.add_child(row)

	var defs := [
		{"id": WorldGenConfigScript.StartEra.DAWN, "text": "Dawn"},
		{"id": WorldGenConfigScript.StartEra.EARLY_VILLAGE, "text": "Village"},
		{"id": WorldGenConfigScript.StartEra.THRIVING_SETTLEMENT, "text": "Thriving"},
	]
	for d in defs:
		var eid: int = int(d["id"])
		var btn := Button.new()
		btn.name = "EraBtn_%s" % str(d["text"])
		btn.text = str(d["text"])
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.custom_minimum_size = Vector2(0, 28)
		btn.focus_mode = Control.FOCUS_NONE
		btn.add_theme_font_size_override("font_size", 12)
		btn.pressed.connect(func() -> void:
			_config.start_era = eid
			_sync_from_config()
		)
		row.add_child(btn)
		_era_buttons[eid] = btn

	_era_desc_label = Label.new()
	_era_desc_label.text = ""
	_era_desc_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_era_desc_label.custom_minimum_size = Vector2(150, 0)
	_era_desc_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_era_desc_label.add_theme_font_size_override("font_size", 11)
	_era_desc_label.add_theme_color_override("font_color", Color(0.74, 0.72, 0.68))
	v.add_child(_era_desc_label)


func _sync_from_config() -> void:
	if is_instance_valid(_seed_label):
		_seed_label.text = "Seed #%d" % _config.world_seed
	for sid in _size_buttons.keys():
		var btn: Button = _size_buttons[sid]
		btn.theme_type_variation = &"ActiveButton" if int(sid) == _config.planet_size else &""
	for eid in _era_buttons.keys():
		var ebtn: Button = _era_buttons[eid]
		ebtn.theme_type_variation = &"ActiveButton" if int(eid) == _config.start_era else &""
	if is_instance_valid(_wetness_slider):
		_wetness_slider.set_value_no_signal(_config.wetness * 100.0)
	if is_instance_valid(_wetness_val_lbl):
		_wetness_val_lbl.text = _config.get_wetness_label()
	if is_instance_valid(_humans_slider):
		_humans_slider.set_value_no_signal(float(_config.starting_humans))
		_humans_val_lbl.text = "%d" % _config.starting_humans
	if is_instance_valid(_animals_slider):
		_animals_slider.set_value_no_signal(float(_config.starting_animals))
		_animals_val_lbl.text = "%d" % _config.starting_animals
	if is_instance_valid(_trees_slider):
		_trees_slider.set_value_no_signal(float(_config.starting_trees))
		_trees_val_lbl.text = "%d" % _config.starting_trees
	if is_instance_valid(_era_desc_label):
		_era_desc_label.text = _config.get_era_summary()


func open_modal(is_initial: bool = false, base_config: RefCounted = null) -> void:
	_is_initial_boot = is_initial
	if base_config != null and base_config.has_method("duplicate_config"):
		_config = base_config.call("duplicate_config") as WorldGenConfigScript
	if _config.world_seed == 0:
		_config.world_seed = randi_range(1000, 9999)
	if is_instance_valid(_close_btn):
		_close_btn.visible = not is_initial
	_sync_from_config()
	visible = true
	_reflow()


func close_modal() -> void:
	if _is_initial_boot:
		return
	visible = false
	modal_closed.emit()


func get_config() -> WorldGenConfigScript:
	return _config.duplicate_config()


func _reflow() -> void:
	if not is_instance_valid(_margin) or not is_instance_valid(_panel):
		return
	var vp := _get_safe_viewport_size()
	var target_w := clampf(vp.x - 24.0, 220.0, 380.0)
	var target_h := clampf(vp.y - 24.0, 240.0, 520.0)
	var mx := maxi(12, int(floor((vp.x - target_w) * 0.5)))
	var my := maxi(12, int(floor((vp.y - target_h) * 0.5)))
	_margin.add_theme_constant_override("margin_left", mx)
	_margin.add_theme_constant_override("margin_right", mx)
	_margin.add_theme_constant_override("margin_top", my)
	_margin.add_theme_constant_override("margin_bottom", my)


func _get_safe_viewport_size() -> Vector2:
	var vp := get_viewport().get_visible_rect().size
	if vp.x <= 10.0 or vp.y <= 10.0:
		return Vector2(1280.0, 720.0)
	return vp
