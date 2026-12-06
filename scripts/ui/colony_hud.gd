class_name ColonyHud
extends CanvasLayer
## Minimalist, responsive, 100% Kenney-stylized HUD and Character Inspector.

signal speed_selected(scale_value: float)
signal time_skip_requested
signal follow_requested
signal close_inspector_requested

const ICON_PAUSE := preload("res://assets/kenney/icons/pause.png")
const ICON_PLAY := preload("res://assets/kenney/icons/right.png")
const ICON_FAST := preload("res://assets/kenney/icons/fastForward.png")
const ICON_HELP := preload("res://assets/kenney/icons/question.png")
const ICON_CLOSE := preload("res://assets/kenney/icons/cross.png")
const ICON_TARGET := preload("res://assets/kenney/icons/target.png")
const ICON_FIRE := preload("res://assets/kenney/icons/campfire.png")
const ICON_WARMTH := preload("res://assets/kenney/icons/fire.png")
const ICON_FOOD := preload("res://assets/kenney/icons/resource_apple.png")
const ICON_SOCIAL := preload("res://assets/kenney/icons/suit_hearts.png")
const ICON_ENERGY := preload("res://assets/kenney/icons/hourglass.png")
const ICON_COLONIST := preload("res://assets/kenney/icons/character.png")

var _world: ColonyWorld
var _selected_npc: NpcAgent = null
var _current_speed: float = 1.0

var _root_margin: MarginContainer
var _top_row: BoxContainer
var _top_spacer: Control
var _status_panel: PanelContainer
var _help_panel: PanelContainer
var _inspector_panel: PanelContainer
var _drag_hint_panel: PanelContainer
var _drag_hint_label: Label

var _clock_btn: Button
var _fire_label: Label
var _food_label: Label
var _speed_buttons: Dictionary = {} # float -> Button
var _help_button: Button

var _npc_name_label: Label
var _npc_trait_label: Label
var _follow_btn: Button
var _need_bars: Dictionary = {} # key -> {"bar": ProgressBar, "val": Label}
var _goal_label: Label
var _action_label: Label
var _plan_label: Label
var _carry_label: Label
var _ui_refresh_acc: float = 0.0


func setup(world: ColonyWorld) -> void:
	_world = world


func _ready() -> void:
	layer = 2
	var kenney_theme := KenneyThemeBuilder.build_theme()

	_root_margin = MarginContainer.new()
	_root_margin.name = "RootMargin"
	_root_margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root_margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root_margin.theme = kenney_theme
	for side in ["margin_left", "margin_right", "margin_top", "margin_bottom"]:
		_root_margin.add_theme_constant_override(side, 12)
	add_child(_root_margin)

	var root_vbox := VBoxContainer.new()
	root_vbox.name = "RootVBox"
	root_vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root_vbox.add_theme_constant_override("separation", 8)
	_root_margin.add_child(root_vbox)

	_top_row = BoxContainer.new()
	_top_row.name = "TopRow"
	_top_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_top_row.add_theme_constant_override("separation", 8)
	root_vbox.add_child(_top_row)

	var left_col := VBoxContainer.new()
	left_col.name = "LeftCol"
	left_col.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	left_col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	left_col.add_theme_constant_override("separation", 6)
	_top_row.add_child(left_col)

	_build_status_panel(left_col)
	_build_help_panel(left_col)

	_top_spacer = Control.new()
	_top_spacer.name = "TopSpacer"
	_top_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_top_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_top_row.add_child(_top_spacer)

	_build_inspector_panel(_top_row)

	var center_spacer := Control.new()
	center_spacer.name = "CenterSpacer"
	center_spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	center_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root_vbox.add_child(center_spacer)

	_build_drag_hint(root_vbox)

	get_viewport().size_changed.connect(_reflow_layout)
	_reflow_layout()
	_update_speed_buttons(1.0)


func _build_status_panel(parent: Control) -> void:
	_status_panel = PanelContainer.new()
	_status_panel.name = "StatusPanel"
	_status_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_status_panel.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	parent.add_child(_status_panel)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	_status_panel.add_child(row)

	_clock_btn = Button.new()
	_clock_btn.name = "ClockButton"
	_clock_btn.text = "15:30"
	_clock_btn.icon = ICON_ENERGY
	_clock_btn.expand_icon = true
	_clock_btn.add_theme_constant_override("icon_max_width", 16)
	_clock_btn.custom_minimum_size = Vector2(76, 28)
	_clock_btn.tooltip_text = "Click to skip +4h (Day / Dusk / Night)"
	_clock_btn.focus_mode = Control.FOCUS_NONE
	_clock_btn.add_theme_font_size_override("font_size", 13)
	_clock_btn.pressed.connect(func() -> void: time_skip_requested.emit())
	row.add_child(_clock_btn)

	var fire_chip := _make_stat_chip(ICON_FIRE, "78%", Color(1.0, 0.65, 0.32))
	_fire_label = fire_chip["label"]
	row.add_child(fire_chip["box"])

	var food_chip := _make_stat_chip(ICON_FOOD, "4", Color(0.65, 0.92, 0.48))
	_food_label = food_chip["label"]
	row.add_child(food_chip["box"])

	var btn_pause := _make_icon_button(ICON_PAUSE, "Pause (Space)")
	btn_pause.pressed.connect(func() -> void: _emit_speed(0.0))
	row.add_child(btn_pause)
	_speed_buttons[0.0] = btn_pause

	var btn_play := _make_icon_button(ICON_PLAY, "Normal Speed (1x)")
	btn_play.pressed.connect(func() -> void: _emit_speed(1.0))
	row.add_child(btn_play)
	_speed_buttons[1.0] = btn_play

	var btn_fast := _make_icon_button(ICON_FAST, "Fast Forward (2x)")
	btn_fast.pressed.connect(func() -> void: _emit_speed(2.0))
	row.add_child(btn_fast)
	_speed_buttons[2.0] = btn_fast

	_help_button = _make_icon_button(ICON_HELP, "Controls")
	_help_button.pressed.connect(func() -> void:
		_help_panel.visible = not _help_panel.visible
	)
	row.add_child(_help_button)


func _build_help_panel(parent: Control) -> void:
	_help_panel = PanelContainer.new()
	_help_panel.name = "HelpPanel"
	_help_panel.visible = false
	_help_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_help_panel.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	parent.add_child(_help_panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 4)
	_help_panel.add_child(vbox)

	var title := Label.new()
	title.text = "Controls"
	title.add_theme_color_override("font_color", Color(1.0, 0.86, 0.45))
	vbox.add_child(title)

	var body := Label.new()
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.custom_minimum_size = Vector2(265, 0)
	body.add_theme_font_size_override("font_size", 13)
	body.text = "WASD / Arrows / Mid-Drag: Pan\nRight-Drag or Q / E: Orbit\nScroll: Zoom  |  Space: Pause\nClick Colonist: Inspect (F: Follow)\nDrag Colonist: Move & Reprioritize"
	vbox.add_child(body)


func _build_inspector_panel(parent: Control) -> void:
	_inspector_panel = PanelContainer.new()
	_inspector_panel.name = "InspectorPanel"
	_inspector_panel.visible = false
	_inspector_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_inspector_panel.size_flags_horizontal = Control.SIZE_SHRINK_END
	_inspector_panel.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	parent.add_child(_inspector_panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 7)
	_inspector_panel.add_child(vbox)

	# Header
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 6)
	vbox.add_child(header)

	var avatar := TextureRect.new()
	avatar.texture = ICON_COLONIST
	avatar.custom_minimum_size = Vector2(24, 24)
	avatar.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	avatar.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	avatar.modulate = Color(1.0, 0.88, 0.56)
	header.add_child(avatar)

	var name_col := VBoxContainer.new()
	name_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_col.add_theme_constant_override("separation", 0)
	header.add_child(name_col)

	_npc_name_label = Label.new()
	_npc_name_label.text = "Urist"
	_npc_name_label.add_theme_font_size_override("font_size", 16)
	_npc_name_label.add_theme_color_override("font_color", Color(1.0, 0.90, 0.54))
	name_col.add_child(_npc_name_label)

	_npc_trait_label = Label.new()
	_npc_trait_label.text = "Stout"
	_npc_trait_label.add_theme_font_size_override("font_size", 12)
	_npc_trait_label.add_theme_color_override("font_color", Color(0.84, 0.80, 0.72))
	name_col.add_child(_npc_trait_label)

	_follow_btn = _make_icon_button(ICON_TARGET, "Follow Camera (F)")
	_follow_btn.pressed.connect(func() -> void: follow_requested.emit())
	header.add_child(_follow_btn)

	var close_btn := _make_icon_button(ICON_CLOSE, "Close (Esc)")
	close_btn.pressed.connect(func() -> void: close_inspector_requested.emit())
	header.add_child(close_btn)

	# Needs Inset Panel
	var needs_box_panel := PanelContainer.new()
	needs_box_panel.theme_type_variation = &"InsetPanel"
	vbox.add_child(needs_box_panel)

	var needs_col := VBoxContainer.new()
	needs_col.add_theme_constant_override("separation", 5)
	needs_box_panel.add_child(needs_col)

	var dark_ink := Color(0.24, 0.17, 0.11)
	var need_defs := [
		{"key": "hunger", "label": "Food", "icon": ICON_FOOD, "color": "green"},
		{"key": "energy", "label": "Rest", "icon": ICON_ENERGY, "color": "blue"},
		{"key": "warmth", "label": "Warm", "icon": ICON_WARMTH, "color": "yellow"},
		{"key": "social", "label": "Chat", "icon": ICON_SOCIAL, "color": "red"},
	]
	for nd in need_defs:
		var r := HBoxContainer.new()
		r.add_theme_constant_override("separation", 6)
		needs_col.add_child(r)

		var ico := TextureRect.new()
		ico.texture = nd["icon"]
		ico.custom_minimum_size = Vector2(16, 16)
		ico.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		ico.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		ico.modulate = dark_ink
		r.add_child(ico)

		var lbl := Label.new()
		lbl.text = nd["label"]
		lbl.custom_minimum_size = Vector2(44, 0)
		lbl.add_theme_font_size_override("font_size", 13)
		lbl.add_theme_color_override("font_color", dark_ink)
		lbl.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0))
		r.add_child(lbl)

		var bar := ProgressBar.new()
		bar.min_value = 0.0
		bar.max_value = 100.0
		bar.value = 75.0
		bar.show_percentage = false
		bar.custom_minimum_size = Vector2(90, 16)
		bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		bar.add_theme_stylebox_override("fill", KenneyThemeBuilder.make_bar_fill(nd["color"]))
		r.add_child(bar)

		var val := Label.new()
		val.text = "75"
		val.custom_minimum_size = Vector2(28, 0)
		val.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		val.add_theme_font_size_override("font_size", 13)
		val.add_theme_color_override("font_color", dark_ink)
		val.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0))
		r.add_child(val)

		_need_bars[nd["key"]] = {"bar": bar, "val": val}

	# GOAP Mind Inset Panel
	var mind_panel := PanelContainer.new()
	mind_panel.theme_type_variation = &"InsetPanel"
	vbox.add_child(mind_panel)

	var mind_col := VBoxContainer.new()
	mind_col.add_theme_constant_override("separation", 3)
	mind_panel.add_child(mind_col)

	_goal_label = _make_mind_label(dark_ink)
	_action_label = _make_mind_label(dark_ink)
	_plan_label = _make_mind_label(Color(0.32, 0.24, 0.16))
	_carry_label = _make_mind_label(dark_ink)
	mind_col.add_child(_goal_label)
	mind_col.add_child(_action_label)
	mind_col.add_child(_plan_label)
	mind_col.add_child(_carry_label)


func _build_drag_hint(parent: Control) -> void:
	var bottom_row := HBoxContainer.new()
	bottom_row.name = "BottomRow"
	bottom_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(bottom_row)

	var s1 := Control.new()
	s1.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s1.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bottom_row.add_child(s1)

	_drag_hint_panel = PanelContainer.new()
	_drag_hint_panel.name = "DragHintPanel"
	_drag_hint_panel.visible = false
	_drag_hint_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bottom_row.add_child(_drag_hint_panel)

	_drag_hint_label = Label.new()
	_drag_hint_label.text = "Drop on Meadow"
	_drag_hint_label.add_theme_color_override("font_color", Color(1.0, 0.94, 0.68))
	_drag_hint_panel.add_child(_drag_hint_label)

	var s2 := Control.new()
	s2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s2.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bottom_row.add_child(s2)


func _make_stat_chip(icon: Texture2D, initial_text: String, tint: Color) -> Dictionary:
	var box := HBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	var ico := TextureRect.new()
	ico.texture = icon
	ico.custom_minimum_size = Vector2(18, 18)
	ico.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	ico.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	ico.modulate = tint
	box.add_child(ico)

	var lbl := Label.new()
	lbl.text = initial_text
	lbl.add_theme_font_size_override("font_size", 14)
	box.add_child(lbl)
	return {"box": box, "label": lbl}


func _make_icon_button(icon: Texture2D, tip: String) -> Button:
	var btn := Button.new()
	btn.custom_minimum_size = Vector2(28, 28)
	btn.tooltip_text = tip
	btn.icon = icon
	btn.expand_icon = true
	btn.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	btn.focus_mode = Control.FOCUS_NONE
	return btn


func _make_mind_label(color: Color) -> Label:
	var l := Label.new()
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(210, 0)
	l.add_theme_font_size_override("font_size", 13)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0))
	return l


func _emit_speed(val: float) -> void:
	_update_speed_buttons(val)
	speed_selected.emit(val)


func set_speed_indicator(val: float) -> void:
	_update_speed_buttons(val)


func _update_speed_buttons(val: float) -> void:
	_current_speed = val
	for k in _speed_buttons.keys():
		var btn: Button = _speed_buttons[k]
		var active := is_equal_approx(float(k), val)
		btn.theme_type_variation = &"ActiveButton" if active else &""
		btn.modulate = Color(1.0, 0.96, 0.72) if active else Color.WHITE


func set_selected_npc(npc: NpcAgent) -> void:
	_selected_npc = npc
	_inspector_panel.visible = npc != null and is_instance_valid(npc)
	_refresh_inspector()


func set_drag_hint(is_visible: bool, text: String) -> void:
	_drag_hint_panel.visible = is_visible
	if is_visible:
		_drag_hint_label.text = text


func _process(delta: float) -> void:
	_ui_refresh_acc += delta
	if _ui_refresh_acc >= 0.12:
		_ui_refresh_acc = 0.0
		_refresh_world_bar()
		if _inspector_panel.visible:
			_refresh_inspector()


func _refresh_world_bar() -> void:
	if _world == null:
		return
	if _world.lighting != null:
		_clock_btn.text = _world.lighting.get_time_string()
	_fire_label.text = "%d%%" % int(round(_world.campfire_fuel))
	_food_label.text = "%d" % _world.food_stock


func _refresh_inspector() -> void:
	if _selected_npc == null or not is_instance_valid(_selected_npc):
		_inspector_panel.visible = false
		return
	_npc_name_label.text = _selected_npc.npc_name
	_npc_trait_label.text = _selected_npc.trait_name

	_update_need_row("hunger", _selected_npc.hunger)
	_update_need_row("energy", _selected_npc.energy)
	_update_need_row("warmth", _selected_npc.warmth)
	_update_need_row("social", _selected_npc.social)

	_goal_label.text = "Goal: %s" % _selected_npc.current_goal_name
	_action_label.text = "Doing: %s" % _selected_npc.current_action_name
	if _selected_npc.planned_action_names.is_empty():
		_plan_label.text = "Plan: -"
	else:
		_plan_label.text = "Plan: %s" % " -> ".join(_selected_npc.planned_action_names)

	var carry_txt := "None"
	if _selected_npc.carried_item == "wood":
		carry_txt = "Firewood"
	elif _selected_npc.carried_item == "food":
		carry_txt = "Berries"
	_carry_label.text = "Carrying: %s" % carry_txt


func _update_need_row(key: String, value: float) -> void:
	if not _need_bars.has(key):
		return
	var entry: Dictionary = _need_bars[key]
	var bar: ProgressBar = entry["bar"]
	var val: Label = entry["val"]
	bar.value = value
	val.text = "%d" % int(round(value))


func _reflow_layout() -> void:
	var vp := _get_safe_viewport_size()
	var narrow := vp.x < 680.0
	_top_row.vertical = narrow
	_top_spacer.visible = not narrow
	_inspector_panel.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN if narrow else Control.SIZE_SHRINK_END
	var max_w := minf(266.0, maxf(220.0, vp.x - 24.0))
	_inspector_panel.custom_minimum_size = Vector2(max_w, 0.0)


func _get_safe_viewport_size() -> Vector2:
	var vp := get_viewport().get_visible_rect().size
	if vp.x <= 10.0 or vp.y <= 10.0:
		return Vector2(1280.0, 720.0)
	return vp
