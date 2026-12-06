class_name ColonyHud
extends CanvasLayer
## Minimalist, responsive, 100% Kenney-stylized Observer HUD with Universal Entity Inspector & read-only Tech overview.

signal speed_selected(scale_value: float)
signal time_skip_requested
signal follow_requested
signal close_inspector_requested
signal entity_selected_from_ui(entity: Node)
signal entity_focus_requested(entity: Node)

const ICON_PAUSE := preload("res://assets/kenney/icons/pause.png")
const ICON_PLAY := preload("res://assets/kenney/icons/right.png")
const ICON_FAST := preload("res://assets/kenney/icons/fastForward.png")
const ICON_HELP := preload("res://assets/kenney/icons/question.png")
const ICON_CLOSE := preload("res://assets/kenney/icons/cross.png")
const ICON_TARGET := preload("res://assets/kenney/icons/target.png")
const ICON_FIRE := preload("res://assets/kenney/icons/campfire.png")
const ICON_FOOD := preload("res://assets/kenney/icons/resource_apple.png")
const ICON_WOOD := preload("res://assets/kenney/icons/resource_wood.png")
const ICON_STONE := preload("res://assets/kenney/icons/resource_lumber.png")
const ICON_ORE := preload("res://assets/kenney/icons/resource_iron.png")
const ICON_ENERGY := preload("res://assets/kenney/icons/hourglass.png")
const ICON_COLONIST := preload("res://assets/kenney/icons/character.png")
const ICON_BOOK := preload("res://assets/kenney/icons/book_open.png")
const ICON_WRENCH := preload("res://assets/kenney/icons/wrench.png")
const ICON_HOUSE := preload("res://assets/kenney/icons/structure_house.png")
const ICON_CHECK := preload("res://assets/kenney/icons/checkmark.png")
const ICON_LOCK := preload("res://assets/kenney/icons/locked.png")
const ICON_STAR := preload("res://assets/kenney/icons/star.png")

var _world: ColonyWorld
var _selected_entity: Node = null
var _current_speed: float = 1.0

var _root_margin: MarginContainer
var _top_row: BoxContainer
var _top_spacer: Control
var _status_panel: PanelContainer
var _help_panel: PanelContainer
var _tech_panel: PanelContainer
var _bonds_panel: PanelContainer
var _inspector_panel: PanelContainer

var _clock_btn: Button
var _fire_label: Label
var _food_label: Label
var _pop_label: Label
var _wood_label: Label
var _stone_label: Label
var _ore_label: Label
var _tech_btn: Button
var _bonds_btn: Button
var _speed_buttons: Dictionary = {} # float -> Button
var _help_button: Button

var _era_label: Label
var _active_tech_bar: ProgressBar
var _tech_rows: Dictionary = {} # tech_id -> {"icon": TextureRect, "label": Label}
var _graph_view: RelationshipGraphView
var _graph_info_label: Label

var _inspect_icon: TextureRect
var _inspect_title_label: Label
var _inspect_sub_label: Label
var _follow_btn: Button
var _bars_col: VBoxContainer
var _stats_col: VBoxContainer
var _history_inset: PanelContainer
var _history_scroll: ScrollContainer
var _history_col: VBoxContainer
var _bar_rows: Dictionary = {} # label -> {"bar": ProgressBar, "val": Label}
var _bar_signature: String = ""
var _history_signature: String = ""
var _stat_labels: Array[Label] = []
var _history_labels: Array[Label] = []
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
	_build_tech_panel(left_col)
	_build_bonds_panel(left_col)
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

	get_viewport().size_changed.connect(_reflow_layout)
	_reflow_layout()
	_update_speed_buttons(1.0)
	_refresh_world_bar()


func _build_status_panel(parent: Control) -> void:
	_status_panel = PanelContainer.new()
	_status_panel.name = "StatusPanel"
	_status_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_status_panel.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	parent.add_child(_status_panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 4)
	_status_panel.add_child(vbox)

	# Row 1: Clock, Fire, Food, Speed, Help
	var row1 := HBoxContainer.new()
	row1.add_theme_constant_override("separation", 4)
	vbox.add_child(row1)

	_clock_btn = Button.new()
	_clock_btn.name = "ClockButton"
	_clock_btn.text = "15:21"
	_clock_btn.icon = ICON_ENERGY
	_clock_btn.expand_icon = true
	_clock_btn.add_theme_constant_override("icon_max_width", 14)
	_clock_btn.custom_minimum_size = Vector2(68, 26)
	_clock_btn.tooltip_text = "Click to advance orbit +4h"
	_clock_btn.focus_mode = Control.FOCUS_NONE
	_clock_btn.add_theme_font_size_override("font_size", 12)
	_clock_btn.pressed.connect(func() -> void: time_skip_requested.emit())
	row1.add_child(_clock_btn)

	var fire_chip := _make_stat_chip(ICON_FIRE, "--", Color(1.0, 0.65, 0.32))
	_fire_label = fire_chip["label"]
	row1.add_child(fire_chip["box"])

	var food_chip := _make_stat_chip(ICON_FOOD, "0", Color(0.65, 0.92, 0.48))
	_food_label = food_chip["label"]
	row1.add_child(food_chip["box"])

	var btn_pause := _make_icon_button(ICON_PAUSE, "Pause (Space)", 26)
	btn_pause.pressed.connect(func() -> void: _emit_speed(0.0))
	row1.add_child(btn_pause)
	_speed_buttons[0.0] = btn_pause

	var btn_play := _make_icon_button(ICON_PLAY, "Normal Speed (1x)", 26)
	btn_play.pressed.connect(func() -> void: _emit_speed(1.0))
	row1.add_child(btn_play)
	_speed_buttons[1.0] = btn_play

	var btn_fast := _make_icon_button(ICON_FAST, "Fast Forward (2x)", 26)
	btn_fast.pressed.connect(func() -> void: _emit_speed(2.0))
	row1.add_child(btn_fast)
	_speed_buttons[2.0] = btn_fast

	_help_button = _make_icon_button(ICON_HELP, "Controls", 26)
	_help_button.pressed.connect(func() -> void: _toggle_left_drawer("help"))
	row1.add_child(_help_button)

	# Row 2: Pop, Wood, Stone, Ore, Tech Button, Build Button
	var row2 := HBoxContainer.new()
	row2.add_theme_constant_override("separation", 3)
	vbox.add_child(row2)

	var pop_chip := _make_stat_chip(ICON_COLONIST, "6", Color(1.0, 0.88, 0.56))
	_pop_label = pop_chip["label"]
	row2.add_child(pop_chip["box"])

	var wood_chip := _make_stat_chip(ICON_WOOD, "0", Color(0.86, 0.68, 0.44))
	_wood_label = wood_chip["label"]
	row2.add_child(wood_chip["box"])

	var stone_chip := _make_stat_chip(ICON_STONE, "0", Color(0.76, 0.78, 0.82))
	_stone_label = stone_chip["label"]
	row2.add_child(stone_chip["box"])

	var ore_chip := _make_stat_chip(ICON_ORE, "0", Color(0.95, 0.64, 0.36))
	_ore_label = ore_chip["label"]
	row2.add_child(ore_chip["box"])

	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row2.add_child(sp)

	_tech_btn = Button.new()
	_tech_btn.name = "TechToggleBtn"
	_tech_btn.text = "Tech"
	_tech_btn.icon = ICON_BOOK
	_tech_btn.expand_icon = true
	_tech_btn.add_theme_constant_override("icon_max_width", 14)
	_tech_btn.custom_minimum_size = Vector2(56, 26)
	_tech_btn.focus_mode = Control.FOCUS_NONE
	_tech_btn.add_theme_font_size_override("font_size", 12)
	_tech_btn.pressed.connect(func() -> void: _toggle_left_drawer("tech"))
	row2.add_child(_tech_btn)

	_bonds_btn = Button.new()
	_bonds_btn.name = "BondsToggleBtn"
	_bonds_btn.text = "Bonds"
	_bonds_btn.icon = ICON_COLONIST
	_bonds_btn.expand_icon = true
	_bonds_btn.add_theme_constant_override("icon_max_width", 14)
	_bonds_btn.custom_minimum_size = Vector2(62, 26)
	_bonds_btn.focus_mode = Control.FOCUS_NONE
	_bonds_btn.add_theme_font_size_override("font_size", 12)
	_bonds_btn.pressed.connect(func() -> void: _toggle_left_drawer("bonds"))
	row2.add_child(_bonds_btn)


func _toggle_left_drawer(kind: String) -> void:
	var show_tech := (kind == "tech") and not _tech_panel.visible
	var show_bonds := (kind == "bonds") and not _bonds_panel.visible
	var show_help := (kind == "help") and not _help_panel.visible
	_tech_panel.visible = show_tech
	_bonds_panel.visible = show_bonds
	_help_panel.visible = show_help
	if (show_tech or show_bonds or show_help) and _get_safe_viewport_size().x < 680.0:
		_inspector_panel.visible = false
	_refresh_tech_panel()
	if show_bonds and is_instance_valid(_graph_view):
		_graph_view.queue_redraw()


func set_drawer_open(kind: String) -> void:
	_tech_panel.visible = (kind == "tech")
	_bonds_panel.visible = (kind == "bonds")
	_help_panel.visible = (kind == "help")
	if not kind.is_empty() and _get_safe_viewport_size().x < 680.0:
		_inspector_panel.visible = false
	_refresh_tech_panel()
	if kind == "bonds" and is_instance_valid(_graph_view):
		_graph_view.queue_redraw()


func _build_tech_panel(parent: Control) -> void:
	_tech_panel = PanelContainer.new()
	_tech_panel.name = "TechPanel"
	_tech_panel.visible = false
	_tech_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_tech_panel.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	parent.add_child(_tech_panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 3)
	_tech_panel.add_child(vbox)

	var hdr := HBoxContainer.new()
	vbox.add_child(hdr)

	_era_label = Label.new()
	_era_label.text = "Dawn Era"
	_era_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_era_label.add_theme_font_size_override("font_size", 14)
	_era_label.add_theme_color_override("font_color", Color(1.0, 0.88, 0.48))
	hdr.add_child(_era_label)

	var close_t := _make_icon_button(ICON_CLOSE, "Close", 24)
	close_t.pressed.connect(func() -> void: _tech_panel.visible = false)
	hdr.add_child(close_t)

	_active_tech_bar = ProgressBar.new()
	_active_tech_bar.min_value = 0.0
	_active_tech_bar.max_value = 100.0
	_active_tech_bar.value = 0.0
	_active_tech_bar.show_percentage = false
	_active_tech_bar.custom_minimum_size = Vector2(180, 10)
	_active_tech_bar.add_theme_stylebox_override("fill", KenneyThemeBuilder.make_bar_fill("blue"))
	vbox.add_child(_active_tech_bar)

	var tech_inset := PanelContainer.new()
	tech_inset.name = "TechRowsInset"
	tech_inset.theme_type_variation = &"InsetPanel"
	vbox.add_child(tech_inset)

	var rows_vbox := VBoxContainer.new()
	rows_vbox.add_theme_constant_override("separation", 2)
	tech_inset.add_child(rows_vbox)

	for td in TechTree.TECH_DEFS:
		var tid: String = td["id"]
		var row := HBoxContainer.new()
		row.name = "TechRow_%s" % tid
		row.custom_minimum_size = Vector2(190, 18)
		row.add_theme_constant_override("separation", 6)

		var ico := TextureRect.new()
		ico.texture = ICON_BOOK
		ico.custom_minimum_size = Vector2(14, 14)
		ico.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		ico.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		ico.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(ico)

		var lbl := Label.new()
		lbl.text = td["name"]
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lbl.add_theme_font_size_override("font_size", 11)
		lbl.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0))
		row.add_child(lbl)

		rows_vbox.add_child(row)
		_tech_rows[tid] = {"icon": ico, "label": lbl}


func _build_bonds_panel(parent: Control) -> void:
	_bonds_panel = PanelContainer.new()
	_bonds_panel.name = "RelationshipGraphPanel"
	_bonds_panel.visible = false
	_bonds_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_bonds_panel.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	parent.add_child(_bonds_panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 4)
	_bonds_panel.add_child(vbox)

	var hdr := HBoxContainer.new()
	vbox.add_child(hdr)

	var title := Label.new()
	title.text = "Bonds"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_font_size_override("font_size", 14)
	title.add_theme_color_override("font_color", Color(1.0, 0.88, 0.48))
	hdr.add_child(title)

	var fauna_btn := Button.new()
	fauna_btn.name = "FaunaToggleBtn"
	fauna_btn.text = "Fauna"
	fauna_btn.custom_minimum_size = Vector2(54, 24)
	fauna_btn.focus_mode = Control.FOCUS_NONE
	fauna_btn.add_theme_font_size_override("font_size", 11)
	fauna_btn.toggle_mode = true
	fauna_btn.toggled.connect(func(on: bool) -> void:
		if is_instance_valid(_graph_view):
			_graph_view.show_wildlife = on
			_graph_view.queue_redraw()
	)
	hdr.add_child(fauna_btn)

	var close_b := _make_icon_button(ICON_CLOSE, "Close", 24)
	close_b.pressed.connect(func() -> void: _bonds_panel.visible = false)
	hdr.add_child(close_b)

	var inset := PanelContainer.new()
	inset.name = "GraphInset"
	inset.theme_type_variation = &"InsetPanel"
	vbox.add_child(inset)

	_graph_view = RelationshipGraphView.new()
	_graph_view.name = "RelationshipGraphView"
	_graph_view.world = _world
	_graph_view.custom_minimum_size = Vector2(244, 206)
	_graph_view.npc_clicked.connect(func(npc: Node3D) -> void: entity_selected_from_ui.emit(npc))
	_graph_view.npc_double_clicked.connect(func(npc: Node3D) -> void: entity_focus_requested.emit(npc))
	_graph_view.hover_summary_changed.connect(func(txt: String) -> void:
		if is_instance_valid(_graph_info_label):
			_graph_info_label.text = txt
	)
	inset.add_child(_graph_view)

	_graph_info_label = Label.new()
	_graph_info_label.text = "Green: Bond | Red: Rival | Click: Inspect"
	_graph_info_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_graph_info_label.custom_minimum_size = Vector2(200, 0)
	_graph_info_label.add_theme_font_size_override("font_size", 11)
	_graph_info_label.add_theme_color_override("font_color", Color(0.92, 0.88, 0.78))
	vbox.add_child(_graph_info_label)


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
	title.text = "Observer Controls"
	title.add_theme_color_override("font_color", Color(1.0, 0.86, 0.45))
	vbox.add_child(title)

	var body := Label.new()
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.custom_minimum_size = Vector2(200, 0)
	body.add_theme_font_size_override("font_size", 12)
	body.text = "Observer Mode - Watch primitives live & build\nWheel: Planet Zoom | WASD/Right-Drag: Orbit\nQ / E: Roll | Space: Pause | Clock: +4h\nLeft-Click Anything: Inspect | Double-Click / F: Focus"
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
	vbox.add_theme_constant_override("separation", 6)
	_inspector_panel.add_child(vbox)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 6)
	vbox.add_child(header)

	_inspect_icon = TextureRect.new()
	_inspect_icon.texture = ICON_COLONIST
	_inspect_icon.custom_minimum_size = Vector2(22, 22)
	_inspect_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_inspect_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_inspect_icon.modulate = Color(1.0, 0.88, 0.56)
	header.add_child(_inspect_icon)

	var name_col := VBoxContainer.new()
	name_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_col.add_theme_constant_override("separation", 0)
	header.add_child(name_col)

	_inspect_title_label = Label.new()
	_inspect_title_label.text = "Inspect"
	_inspect_title_label.add_theme_font_size_override("font_size", 15)
	_inspect_title_label.add_theme_color_override("font_color", Color(1.0, 0.90, 0.54))
	name_col.add_child(_inspect_title_label)

	_inspect_sub_label = Label.new()
	_inspect_sub_label.text = ""
	_inspect_sub_label.add_theme_font_size_override("font_size", 11)
	_inspect_sub_label.add_theme_color_override("font_color", Color(0.84, 0.80, 0.72))
	name_col.add_child(_inspect_sub_label)

	_follow_btn = _make_icon_button(ICON_TARGET, "Focus Camera (F)", 26)
	_follow_btn.pressed.connect(func() -> void: follow_requested.emit())
	header.add_child(_follow_btn)

	var close_btn := _make_icon_button(ICON_CLOSE, "Close (Esc)", 26)
	close_btn.pressed.connect(func() -> void: close_inspector_requested.emit())
	header.add_child(close_btn)

	var bars_inset := PanelContainer.new()
	bars_inset.theme_type_variation = &"InsetPanel"
	vbox.add_child(bars_inset)

	_bars_col = VBoxContainer.new()
	_bars_col.add_theme_constant_override("separation", 4)
	bars_inset.add_child(_bars_col)

	var stats_inset := PanelContainer.new()
	stats_inset.theme_type_variation = &"InsetPanel"
	vbox.add_child(stats_inset)

	_stats_col = VBoxContainer.new()
	_stats_col.add_theme_constant_override("separation", 3)
	stats_inset.add_child(_stats_col)

	_history_inset = PanelContainer.new()
	_history_inset.name = "HistoryInset"
	_history_inset.theme_type_variation = &"InsetPanel"
	vbox.add_child(_history_inset)

	var hist_vbox := VBoxContainer.new()
	hist_vbox.add_theme_constant_override("separation", 3)
	_history_inset.add_child(hist_vbox)

	var hist_hdr := Label.new()
	hist_hdr.text = "History"
	hist_hdr.add_theme_font_size_override("font_size", 12)
	hist_hdr.add_theme_color_override("font_color", Color(0.24, 0.17, 0.11))
	hist_hdr.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0))
	hist_vbox.add_child(hist_hdr)

	_history_scroll = ScrollContainer.new()
	_history_scroll.name = "HistoryScroll"
	_history_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_history_scroll.custom_minimum_size = Vector2(220, 110)
	hist_vbox.add_child(_history_scroll)

	_history_col = VBoxContainer.new()
	_history_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_history_col.add_theme_constant_override("separation", 2)
	_history_scroll.add_child(_history_col)


func _make_stat_chip(icon: Texture2D, initial_text: String, tint: Color) -> Dictionary:
	var box := HBoxContainer.new()
	box.add_theme_constant_override("separation", 3)
	var ico := TextureRect.new()
	ico.texture = icon
	ico.custom_minimum_size = Vector2(16, 16)
	ico.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	ico.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	ico.modulate = tint
	box.add_child(ico)

	var lbl := Label.new()
	lbl.text = initial_text
	lbl.add_theme_font_size_override("font_size", 13)
	box.add_child(lbl)
	return {"box": box, "label": lbl}


func _make_icon_button(icon: Texture2D, tip: String, sz: float = 28.0) -> Button:
	var btn := Button.new()
	btn.custom_minimum_size = Vector2(sz, sz)
	btn.tooltip_text = tip
	btn.icon = icon
	btn.expand_icon = true
	btn.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	btn.focus_mode = Control.FOCUS_NONE
	return btn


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


func set_selected_entity(entity: Node) -> void:
	_selected_entity = entity
	var has_ent := entity != null and is_instance_valid(entity)
	_inspector_panel.visible = has_ent
	if is_instance_valid(_graph_view):
		_graph_view.selected_npc = entity as NpcAgent
		if _bonds_panel.visible:
			_graph_view.queue_redraw()
	if has_ent and _get_safe_viewport_size().x < 680.0:
		_tech_panel.visible = false
		_bonds_panel.visible = false
		_help_panel.visible = false
	_refresh_inspector()


func set_selected_npc(npc: NpcAgent) -> void:
	set_selected_entity(npc)


func _process(delta: float) -> void:
	_ui_refresh_acc += delta
	if _ui_refresh_acc >= 0.14:
		_ui_refresh_acc = 0.0
		_refresh_world_bar()
		if _tech_panel.visible:
			_refresh_tech_panel()
		if _bonds_panel.visible and is_instance_valid(_graph_view):
			_graph_view.queue_redraw()
		if _inspector_panel.visible:
			_refresh_inspector()


func _refresh_world_bar() -> void:
	if _world == null:
		return
	if _world.lighting != null:
		_clock_btn.text = _world.lighting.get_time_string()
		_clock_btn.tooltip_text = "Day %d • Click to advance +4h" % _world.lighting.day_count
	_fire_label.text = ("%d%%" % int(round(_world.campfire_fuel))) if _world.is_building_completed("hearth") else "--"
	_pop_label.text = "%d" % _world.npcs.size()
	_food_label.text = "%d" % _world.food_stock
	_wood_label.text = "%d" % _world.wood_stock
	_stone_label.text = "%d" % _world.stone_stock
	_ore_label.text = "%d" % _world.ore_stock


func _refresh_tech_panel() -> void:
	if _world == null:
		return
	_era_label.text = _world.get_highest_era_name()
	var pop: int = _world.npcs.size()
	var known_types := 0
	var dark_ink := Color(0.24, 0.17, 0.11)
	for entry in TechTree.TECH_DEFS:
		var tid: String = entry["id"]
		if not _tech_rows.has(tid):
			continue
		var row_data: Dictionary = _tech_rows[tid]
		var ico: TextureRect = row_data["icon"]
		var lbl: Label = row_data["label"]
		var knowers: int = _world.count_npcs_knowing(tid)
		if knowers > 0:
			known_types += 1
		var best_prog: float = _world.get_highest_progress_for(tid)
		var pct := int(round(best_prog / float(entry["cost"]) * 100.0))
		if pop > 0 and knowers >= pop:
			ico.texture = ICON_CHECK
			ico.modulate = Color(0.25, 0.65, 0.25)
			lbl.text = "%s (%d/%d)" % [entry["name"], knowers, pop]
			lbl.add_theme_color_override("font_color", Color(0.18, 0.45, 0.20))
		elif knowers > 0:
			ico.texture = ICON_STAR
			ico.modulate = Color(0.95, 0.72, 0.12)
			lbl.text = "%s (%d/%d)" % [entry["name"], knowers, pop]
			lbl.add_theme_color_override("font_color", Color(0.16, 0.10, 0.05))
		elif best_prog > 0.0:
			ico.texture = ICON_BOOK
			ico.modulate = Color(0.32, 0.24, 0.16)
			lbl.text = "%s (%d%%)" % [entry["name"], pct]
			lbl.add_theme_color_override("font_color", dark_ink)
		else:
			ico.texture = ICON_LOCK
			ico.modulate = Color(0.36, 0.28, 0.20)
			lbl.text = "%s (0/%d)" % [entry["name"], pop]
			lbl.add_theme_color_override("font_color", Color(0.28, 0.21, 0.15))
	_active_tech_bar.value = (float(known_types) / float(maxi(1, TechTree.TECH_DEFS.size()))) * 100.0


func _icon_for_key(k: String) -> Texture2D:
	match k:
		"wood": return ICON_WOOD
		"food": return ICON_FOOD
		"ore": return ICON_ORE
		"house": return ICON_HOUSE
		"colonist": return ICON_COLONIST
	return ICON_TARGET


func _refresh_inspector() -> void:
	if _selected_entity == null or not is_instance_valid(_selected_entity) or not _selected_entity.has_method("get_inspect_data"):
		_inspector_panel.visible = false
		return

	var data: Dictionary = _selected_entity.get_inspect_data()
	_inspect_icon.texture = _icon_for_key(str(data.get("icon_key", "target")))
	_inspect_title_label.text = str(data.get("title", "Entity"))
	_inspect_sub_label.text = str(data.get("subtitle", ""))

	var bars: Array = data.get("bars", [])
	var sig := ""
	for b in bars:
		sig += str(b["label"]) + "|"
	var bars_inset := _bars_col.get_parent() as Control
	bars_inset.visible = not bars.is_empty()

	var dark_ink := Color(0.24, 0.17, 0.11)
	if sig != _bar_signature:
		_bar_signature = sig
		_bar_rows.clear()
		for c in _bars_col.get_children():
			c.queue_free()
		for b in bars:
			var r := HBoxContainer.new()
			r.add_theme_constant_override("separation", 5)
			_bars_col.add_child(r)

			var lbl := Label.new()
			lbl.text = str(b["label"])
			lbl.custom_minimum_size = Vector2(56, 0)
			lbl.add_theme_font_size_override("font_size", 12)
			lbl.add_theme_color_override("font_color", dark_ink)
			lbl.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0))
			r.add_child(lbl)

			var bar := ProgressBar.new()
			bar.min_value = 0.0
			bar.max_value = 100.0
			bar.value = float(b["value"])
			bar.show_percentage = false
			bar.custom_minimum_size = Vector2(76, 15)
			bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			bar.add_theme_stylebox_override("fill", KenneyThemeBuilder.make_bar_fill(str(b.get("color", "green"))))
			r.add_child(bar)

			var val := Label.new()
			val.text = "%d" % int(round(float(b["value"])))
			val.custom_minimum_size = Vector2(26, 0)
			val.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			val.add_theme_font_size_override("font_size", 12)
			val.add_theme_color_override("font_color", dark_ink)
			val.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0))
			r.add_child(val)

			_bar_rows[str(b["label"])] = {"bar": bar, "val": val}
	else:
		for b in bars:
			var key := str(b["label"])
			if _bar_rows.has(key):
				var entry: Dictionary = _bar_rows[key]
				(entry["bar"] as ProgressBar).value = float(b["value"])
				(entry["val"] as Label).text = "%d" % int(round(float(b["value"])))

	var stats: Array = data.get("stats", [])
	while _stat_labels.size() < stats.size():
		var sl := Label.new()
		sl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		sl.custom_minimum_size = Vector2(180, 0)
		sl.add_theme_font_size_override("font_size", 12)
		sl.add_theme_color_override("font_color", dark_ink)
		sl.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0))
		_stats_col.add_child(sl)
		_stat_labels.append(sl)
	for i in _stat_labels.size():
		if i < stats.size():
			_stat_labels[i].visible = true
			_stat_labels[i].text = str(stats[i])
		else:
			_stat_labels[i].visible = false

	var hist: PackedStringArray = PackedStringArray(data.get("history", []))
	_history_inset.visible = not hist.is_empty()
	var h_sig := "\n".join(hist)
	if h_sig != _history_signature:
		_history_signature = h_sig
		while _history_labels.size() < hist.size():
			var hl := Label.new()
			hl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			hl.custom_minimum_size = Vector2(180, 0)
			hl.add_theme_font_size_override("font_size", 11)
			hl.add_theme_color_override("font_color", Color(0.28, 0.20, 0.13))
			hl.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0))
			_history_col.add_child(hl)
			_history_labels.append(hl)
		for i in _history_labels.size():
			if i < hist.size():
				_history_labels[i].visible = true
				_history_labels[i].text = hist[i]
			else:
				_history_labels[i].visible = false


func _reflow_layout() -> void:
	var vp := _get_safe_viewport_size()
	var narrow := vp.x < 680.0
	_top_row.vertical = narrow
	_top_spacer.visible = not narrow
	_inspector_panel.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN if narrow else Control.SIZE_SHRINK_END
	var max_w := minf(268.0, maxf(216.0, vp.x - 24.0))
	for p in [_inspector_panel, _tech_panel, _bonds_panel, _help_panel]:
		if is_instance_valid(p):
			p.custom_minimum_size = Vector2(max_w, 0.0)
	if is_instance_valid(_graph_view):
		_graph_view.custom_minimum_size = Vector2(204, 166) if narrow else Vector2(244, 206)
		_graph_view.queue_redraw()
	if is_instance_valid(_history_scroll):
		_history_scroll.custom_minimum_size = Vector2(180, 74) if narrow else Vector2(220, 110)


func _get_safe_viewport_size() -> Vector2:
	var vp := get_viewport().get_visible_rect().size
	if vp.x <= 10.0 or vp.y <= 10.0:
		return Vector2(1280.0, 720.0)
	return vp
