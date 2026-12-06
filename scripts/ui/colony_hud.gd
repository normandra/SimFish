class_name ColonyHud
extends CanvasLayer
## Minimalist, responsive, translucent Observer HUD with World History Highlights, Bonds Graph & Entity Inspector.

signal speed_selected(scale_value: float)
signal time_skip_requested
signal follow_requested
signal close_inspector_requested
signal entity_selected_from_ui(entity: Node)
signal entity_focus_requested(entity: Node)
signal new_world_requested
signal dig_mode_toggled(enabled: bool)

const ICON_PAUSE := preload("res://assets/kenney/icons/pause.png")
const ICON_PLAY := preload("res://assets/kenney/icons/right.png")
const ICON_FAST := preload("res://assets/kenney/icons/fastForward.png")
const ICON_HELP := preload("res://assets/kenney/icons/question.png")
const ICON_CLOSE := preload("res://assets/kenney/icons/cross.png")
const ICON_TARGET := preload("res://assets/kenney/icons/target.png")
const ICON_FIRE := preload("res://assets/kenney/icons/campfire.png")
const ICON_FOOD := preload("res://assets/kenney/icons/resource_apple.png")
const ICON_WOOD := preload("res://assets/kenney/icons/resource_wood.png")
const ICON_ORE := preload("res://assets/kenney/icons/resource_iron.png")
const ICON_ENERGY := preload("res://assets/kenney/icons/hourglass.png")
const ICON_COLONIST := preload("res://assets/kenney/icons/character.png")
const ICON_BOOK := preload("res://assets/kenney/icons/book_open.png")
const ICON_WRENCH := preload("res://assets/kenney/icons/wrench.png")
const ICON_HOUSE := preload("res://assets/kenney/icons/structure_house.png")
const ICON_STAR := preload("res://assets/kenney/icons/star.png")
const ICON_HEART := preload("res://assets/kenney/icons/suit_hearts.png")
const ICON_SWORD := preload("res://assets/kenney/icons/sword.png")
const FamilyTreeScript := preload("res://scripts/ui/family_tree_view.gd")

var _world: ColonyWorld
var _selected_entity: Node = null
var _current_speed: float = 1.0

var _root_margin: MarginContainer
var _top_row: BoxContainer
var _top_spacer: Control
var _status_panel: PanelContainer
var _status_row: BoxContainer
var _help_panel: PanelContainer
var _history_panel: PanelContainer
var _bonds_panel: PanelContainer
var _inspector_panel: PanelContainer

var _clock_btn: Button
var _pop_label: Label
var _history_btn: Button
var _bonds_btn: Button
var _dig_btn: Button
var _new_world_btn: Button
var _dig_mode_active: bool = false
var _speed_buttons: Dictionary = {} # float -> Button
var _help_button: Button

var _world_era_label: Label
var _world_history_scroll: ScrollContainer
var _world_history_col: VBoxContainer
var _rendered_world_history_ver: int = -1

var _bonds_view_mode: String = "bonds" # "bonds" | "family"
var _bonds_mode_btn: Button
var _family_mode_btn: Button
var _fauna_btn: Button
var _graph_view: RelationshipGraphView
var _family_scroll: ScrollContainer
var _family_tree_view: FamilyTreeScript
var _graph_info_label: Label
var _last_family_lineage_ver: int = -1

var _inspect_icon: TextureRect
var _inspect_title_label: Label
var _inspect_sub_label: Label
var _follow_btn: Button
var _bars_col: VBoxContainer
var _stats_inset: PanelContainer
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
	_rendered_world_history_ver = -1
	_last_family_lineage_ver = -1
	_selected_entity = null
	if is_instance_valid(_inspector_panel):
		_inspector_panel.visible = false
	if is_instance_valid(_graph_view):
		_graph_view.world = _world
		_graph_view.selected_npc = null
		_graph_view.queue_redraw()
	if is_instance_valid(_family_tree_view):
		_family_tree_view.world = _world
		_family_tree_view.selected_entity = null
		_family_tree_view.refresh_layout()
	if is_instance_valid(_history_panel) and _history_panel.visible:
		_refresh_world_history_panel(true)


func _ready() -> void:
	layer = 2
	var ui_theme := KenneyThemeBuilder.build_theme()

	_root_margin = MarginContainer.new()
	_root_margin.name = "RootMargin"
	_root_margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root_margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root_margin.theme = ui_theme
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
	_build_history_panel(left_col)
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
	_sync_drawer_buttons()
	_refresh_world_bar()


func _build_status_panel(parent: Control) -> void:
	_status_panel = PanelContainer.new()
	_status_panel.name = "StatusPanel"
	_status_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_status_panel.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	parent.add_child(_status_panel)

	_status_row = BoxContainer.new()
	_status_row.name = "StatusRow"
	_status_row.add_theme_constant_override("separation", 6)
	_status_panel.add_child(_status_row)

	var time_group := HBoxContainer.new()
	time_group.add_theme_constant_override("separation", 5)
	_status_row.add_child(time_group)

	_clock_btn = Button.new()
	_clock_btn.name = "ClockButton"
	_clock_btn.text = "15:21"
	_clock_btn.icon = ICON_ENERGY
	_clock_btn.expand_icon = true
	_clock_btn.add_theme_constant_override("icon_max_width", 14)
	_clock_btn.custom_minimum_size = Vector2(64, 28)
	_clock_btn.tooltip_text = "Click to advance orbit +4h"
	_clock_btn.focus_mode = Control.FOCUS_NONE
	_clock_btn.add_theme_font_size_override("font_size", 12)
	_clock_btn.pressed.connect(func() -> void: time_skip_requested.emit())
	time_group.add_child(_clock_btn)

	var pop_chip := PanelContainer.new()
	pop_chip.name = "PopulationChip"
	pop_chip.theme_type_variation = &"ChipPanel"
	pop_chip.tooltip_text = "Living Humans"
	pop_chip.custom_minimum_size = Vector2(0, 28)
	time_group.add_child(pop_chip)

	var pop_hbox := HBoxContainer.new()
	pop_hbox.add_theme_constant_override("separation", 4)
	pop_chip.add_child(pop_hbox)

	var pop_ico := TextureRect.new()
	pop_ico.texture = ICON_COLONIST
	pop_ico.custom_minimum_size = Vector2(14, 14)
	pop_ico.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	pop_ico.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	pop_ico.modulate = Color(1.0, 0.88, 0.56)
	pop_hbox.add_child(pop_ico)

	_pop_label = Label.new()
	_pop_label.text = "6"
	_pop_label.add_theme_font_size_override("font_size", 12)
	pop_hbox.add_child(_pop_label)

	var div := ColorRect.new()
	div.custom_minimum_size = Vector2(1, 16)
	div.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	div.color = Color(1.0, 0.96, 0.88, 0.16)
	time_group.add_child(div)

	var btn_pause := _make_icon_button(ICON_PAUSE, "Pause (Space)", 28)
	btn_pause.pressed.connect(func() -> void: _emit_speed(0.0))
	time_group.add_child(btn_pause)
	_speed_buttons[0.0] = btn_pause

	var btn_play := _make_icon_button(ICON_PLAY, "Normal Speed (1x)", 28)
	btn_play.pressed.connect(func() -> void: _emit_speed(1.0))
	time_group.add_child(btn_play)
	_speed_buttons[1.0] = btn_play

	var btn_fast := _make_icon_button(ICON_FAST, "Fast Forward (2x)", 28)
	btn_fast.pressed.connect(func() -> void: _emit_speed(2.0))
	time_group.add_child(btn_fast)
	_speed_buttons[2.0] = btn_fast

	var view_group := HBoxContainer.new()
	view_group.add_theme_constant_override("separation", 5)
	_status_row.add_child(view_group)

	_history_btn = Button.new()
	_history_btn.name = "HistoryToggleBtn"
	_history_btn.text = "History"
	_history_btn.icon = ICON_BOOK
	_history_btn.expand_icon = true
	_history_btn.add_theme_constant_override("icon_max_width", 14)
	_history_btn.custom_minimum_size = Vector2(76, 28)
	_history_btn.tooltip_text = "Notable World History"
	_history_btn.focus_mode = Control.FOCUS_NONE
	_history_btn.add_theme_font_size_override("font_size", 12)
	_history_btn.pressed.connect(func() -> void: _toggle_left_drawer("history"))
	view_group.add_child(_history_btn)

	_bonds_btn = Button.new()
	_bonds_btn.name = "BondsToggleBtn"
	_bonds_btn.text = "Bonds"
	_bonds_btn.icon = ICON_HEART
	_bonds_btn.expand_icon = true
	_bonds_btn.add_theme_constant_override("icon_max_width", 14)
	_bonds_btn.custom_minimum_size = Vector2(72, 28)
	_bonds_btn.tooltip_text = "Relationship Graph"
	_bonds_btn.focus_mode = Control.FOCUS_NONE
	_bonds_btn.add_theme_font_size_override("font_size", 12)
	_bonds_btn.pressed.connect(func() -> void: _toggle_left_drawer("bonds"))
	view_group.add_child(_bonds_btn)

	_dig_btn = Button.new()
	_dig_btn.name = "DigToggleBtn"
	_dig_btn.text = "Dig"
	_dig_btn.icon = ICON_WRENCH
	_dig_btn.expand_icon = true
	_dig_btn.add_theme_constant_override("icon_max_width", 14)
	_dig_btn.custom_minimum_size = Vector2(58, 28)
	_dig_btn.tooltip_text = "Minecraft Dig Mode (X): click voxel blocks to excavate"
	_dig_btn.focus_mode = Control.FOCUS_NONE
	_dig_btn.add_theme_font_size_override("font_size", 12)
	_dig_btn.pressed.connect(func() -> void:
		set_dig_mode(not _dig_mode_active)
		dig_mode_toggled.emit(_dig_mode_active)
	)
	view_group.add_child(_dig_btn)

	_help_button = _make_icon_button(ICON_HELP, "Controls", 28)
	_help_button.name = "HelpToggleBtn"
	_help_button.pressed.connect(func() -> void: _toggle_left_drawer("help"))
	view_group.add_child(_help_button)

	_new_world_btn = _make_icon_button(ICON_STAR, "New World", 28)
	_new_world_btn.name = "NewWorldBtn"
	_new_world_btn.pressed.connect(func() -> void: new_world_requested.emit())
	view_group.add_child(_new_world_btn)


func set_dig_mode(enabled: bool) -> void:
	_dig_mode_active = enabled
	if is_instance_valid(_dig_btn):
		_dig_btn.theme_type_variation = &"ActiveButton" if enabled else &""


func _toggle_left_drawer(kind: String) -> void:
	var show_history := (kind == "history") and not _history_panel.visible
	var show_bonds := (kind == "bonds") and not _bonds_panel.visible
	var show_help := (kind == "help") and not _help_panel.visible
	_history_panel.visible = show_history
	_bonds_panel.visible = show_bonds
	_help_panel.visible = show_help
	if (show_history or show_bonds or show_help) and _get_safe_viewport_size().x < 680.0:
		_inspector_panel.visible = false
	_sync_drawer_buttons()
	if show_history:
		_refresh_world_history_panel(true)
	if show_bonds:
		_redraw_active_bonds_view()


func set_drawer_open(kind: String) -> void:
	_history_panel.visible = (kind == "history")
	_bonds_panel.visible = (kind == "bonds")
	_help_panel.visible = (kind == "help")
	if not kind.is_empty() and _get_safe_viewport_size().x < 680.0:
		_inspector_panel.visible = false
	_sync_drawer_buttons()
	if kind == "history":
		_refresh_world_history_panel(true)
	if kind == "bonds":
		_redraw_active_bonds_view()


func _sync_drawer_buttons() -> void:
	if is_instance_valid(_history_btn):
		_history_btn.theme_type_variation = &"ActiveButton" if _history_panel.visible else &""
	if is_instance_valid(_bonds_btn):
		_bonds_btn.theme_type_variation = &"ActiveButton" if _bonds_panel.visible else &""
	if is_instance_valid(_help_button):
		_help_button.theme_type_variation = &"ActiveButton" if _help_panel.visible else &""


func _build_history_panel(parent: Control) -> void:
	_history_panel = PanelContainer.new()
	_history_panel.name = "HistoryPanel"
	_history_panel.visible = false
	_history_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_history_panel.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	parent.add_child(_history_panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	_history_panel.add_child(vbox)

	var hdr := HBoxContainer.new()
	hdr.add_theme_constant_override("separation", 6)
	vbox.add_child(hdr)

	var title := Label.new()
	title.text = "World History"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_font_size_override("font_size", 14)
	title.add_theme_color_override("font_color", Color(0.98, 0.84, 0.50))
	hdr.add_child(title)

	_world_era_label = Label.new()
	_world_era_label.text = "Dawn Era"
	_world_era_label.add_theme_font_size_override("font_size", 11)
	_world_era_label.add_theme_color_override("font_color", Color(0.74, 0.72, 0.68))
	hdr.add_child(_world_era_label)

	var close_h := _make_icon_button(ICON_CLOSE, "Close", 26)
	close_h.pressed.connect(func() -> void:
		_history_panel.visible = false
		_sync_drawer_buttons()
	)
	hdr.add_child(close_h)

	var inset := PanelContainer.new()
	inset.name = "WorldHistoryInset"
	inset.theme_type_variation = &"InsetPanel"
	vbox.add_child(inset)

	_world_history_scroll = ScrollContainer.new()
	_world_history_scroll.name = "WorldHistoryScroll"
	_world_history_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_world_history_scroll.follow_focus = false
	_world_history_scroll.custom_minimum_size = Vector2(0, 220)
	inset.add_child(_world_history_scroll)

	_world_history_col = VBoxContainer.new()
	_world_history_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_world_history_col.add_theme_constant_override("separation", 5)
	_world_history_scroll.add_child(_world_history_col)


func _build_bonds_panel(parent: Control) -> void:
	_bonds_panel = PanelContainer.new()
	_bonds_panel.name = "RelationshipGraphPanel"
	_bonds_panel.visible = false
	_bonds_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_bonds_panel.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	parent.add_child(_bonds_panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	_bonds_panel.add_child(vbox)

	var hdr := HBoxContainer.new()
	hdr.add_theme_constant_override("separation", 5)
	vbox.add_child(hdr)

	_bonds_mode_btn = Button.new()
	_bonds_mode_btn.name = "BondsModeBtn"
	_bonds_mode_btn.text = "Bonds"
	_bonds_mode_btn.custom_minimum_size = Vector2(54, 26)
	_bonds_mode_btn.focus_mode = Control.FOCUS_NONE
	_bonds_mode_btn.add_theme_font_size_override("font_size", 11)
	_bonds_mode_btn.pressed.connect(func() -> void: set_bonds_view_mode("bonds"))
	hdr.add_child(_bonds_mode_btn)

	_family_mode_btn = Button.new()
	_family_mode_btn.name = "FamilyModeBtn"
	_family_mode_btn.text = "Family"
	_family_mode_btn.custom_minimum_size = Vector2(54, 26)
	_family_mode_btn.focus_mode = Control.FOCUS_NONE
	_family_mode_btn.add_theme_font_size_override("font_size", 11)
	_family_mode_btn.pressed.connect(func() -> void: set_bonds_view_mode("family"))
	hdr.add_child(_family_mode_btn)

	var hdr_sp := Control.new()
	hdr_sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hdr.add_child(hdr_sp)

	_fauna_btn = Button.new()
	_fauna_btn.name = "FaunaToggleBtn"
	_fauna_btn.text = "Fauna"
	_fauna_btn.custom_minimum_size = Vector2(54, 26)
	_fauna_btn.focus_mode = Control.FOCUS_NONE
	_fauna_btn.add_theme_font_size_override("font_size", 11)
	_fauna_btn.toggle_mode = true
	_fauna_btn.toggled.connect(func(on: bool) -> void:
		_fauna_btn.theme_type_variation = &"ActiveButton" if on else &""
		if is_instance_valid(_graph_view):
			_graph_view.show_wildlife = on
			_graph_view.queue_redraw()
	)
	hdr.add_child(_fauna_btn)

	var close_b := _make_icon_button(ICON_CLOSE, "Close", 26)
	close_b.pressed.connect(func() -> void:
		_bonds_panel.visible = false
		_sync_drawer_buttons()
	)
	hdr.add_child(close_b)

	var inset := PanelContainer.new()
	inset.name = "GraphInset"
	inset.theme_type_variation = &"InsetPanel"
	vbox.add_child(inset)

	_graph_view = RelationshipGraphView.new()
	_graph_view.name = "RelationshipGraphView"
	_graph_view.world = _world
	_graph_view.custom_minimum_size = Vector2(244, 204)
	_graph_view.npc_clicked.connect(func(npc: Node3D) -> void: entity_selected_from_ui.emit(npc))
	_graph_view.npc_double_clicked.connect(func(npc: Node3D) -> void: entity_focus_requested.emit(npc))
	_graph_view.hover_summary_changed.connect(func(txt: String) -> void:
		if is_instance_valid(_graph_info_label):
			_graph_info_label.text = txt
	)
	inset.add_child(_graph_view)

	_family_scroll = ScrollContainer.new()
	_family_scroll.name = "FamilyTreeScroll"
	_family_scroll.visible = false
	_family_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_family_scroll.follow_focus = false
	_family_scroll.custom_minimum_size = Vector2(0, 204)
	inset.add_child(_family_scroll)

	_family_tree_view = FamilyTreeScript.new()
	_family_tree_view.name = "FamilyTreeView"
	_family_tree_view.world = _world
	_family_tree_view.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_family_tree_view.entity_clicked.connect(func(ent: Node3D) -> void: entity_selected_from_ui.emit(ent))
	_family_tree_view.entity_double_clicked.connect(func(ent: Node3D) -> void: entity_focus_requested.emit(ent))
	_family_tree_view.hover_summary_changed.connect(func(txt: String) -> void:
		if is_instance_valid(_graph_info_label):
			_graph_info_label.text = txt
	)
	_family_scroll.add_child(_family_tree_view)

	_graph_info_label = Label.new()
	_graph_info_label.text = "Click to inspect · Double-click to focus"
	_graph_info_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_graph_info_label.custom_minimum_size = Vector2(150, 0)
	_graph_info_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_graph_info_label.add_theme_font_size_override("font_size", 11)
	_graph_info_label.add_theme_color_override("font_color", Color(0.76, 0.74, 0.70))
	vbox.add_child(_graph_info_label)

	set_bonds_view_mode("bonds")


func set_bonds_view_mode(mode: String) -> void:
	_bonds_view_mode = "family" if mode == "family" else "bonds"
	var is_family := (_bonds_view_mode == "family")
	if is_instance_valid(_graph_view):
		_graph_view.visible = not is_family
	if is_instance_valid(_family_scroll):
		_family_scroll.visible = is_family
	if is_instance_valid(_fauna_btn):
		_fauna_btn.visible = not is_family
	if is_instance_valid(_bonds_mode_btn):
		_bonds_mode_btn.theme_type_variation = &"" if is_family else &"ActiveButton"
	if is_instance_valid(_family_mode_btn):
		_family_mode_btn.theme_type_variation = &"ActiveButton" if is_family else &""
	if is_instance_valid(_graph_info_label):
		_graph_info_label.text = "Click to inspect · Double-click to focus"
	_redraw_active_bonds_view()


func _redraw_active_bonds_view() -> void:
	if _bonds_view_mode == "family":
		if is_instance_valid(_family_tree_view):
			_family_tree_view.world = _world
			_family_tree_view.refresh_layout()
			if _world != null:
				_last_family_lineage_ver = _world.lineage_version
	elif is_instance_valid(_graph_view):
		_graph_view.queue_redraw()


func _build_help_panel(parent: Control) -> void:
	_help_panel = PanelContainer.new()
	_help_panel.name = "HelpPanel"
	_help_panel.visible = false
	_help_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_help_panel.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	parent.add_child(_help_panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	_help_panel.add_child(vbox)

	var hdr := HBoxContainer.new()
	hdr.add_theme_constant_override("separation", 6)
	vbox.add_child(hdr)

	var title := Label.new()
	title.text = "Controls"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_font_size_override("font_size", 14)
	title.add_theme_color_override("font_color", Color(0.98, 0.84, 0.50))
	hdr.add_child(title)

	var close_h := _make_icon_button(ICON_CLOSE, "Close", 26)
	close_h.pressed.connect(func() -> void:
		_help_panel.visible = false
		_sync_drawer_buttons()
	)
	hdr.add_child(close_h)

	var inset := PanelContainer.new()
	inset.theme_type_variation = &"InsetPanel"
	vbox.add_child(inset)

	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 5)
	inset.add_child(grid)

	var pairs := [
		["Scroll", "Zoom"],
		["Drag / WASD", "Orbit"],
		["Q / E", "Roll"],
		["Click", "Inspect"],
		["X / Dig", "Mine Voxel"],
		["F / 2x Click", "Focus"],
		["Space", "Pause"],
	]
	for pair in pairs:
		var cap := PanelContainer.new()
		cap.theme_type_variation = &"KeycapPanel"
		var kl := Label.new()
		kl.text = pair[0]
		kl.add_theme_font_size_override("font_size", 11)
		kl.add_theme_color_override("font_color", Color(0.98, 0.90, 0.72))
		cap.add_child(kl)
		grid.add_child(cap)

		var dl := Label.new()
		dl.text = pair[1]
		dl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		dl.add_theme_font_size_override("font_size", 12)
		dl.add_theme_color_override("font_color", Color(0.88, 0.86, 0.82))
		grid.add_child(dl)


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

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 7)
	vbox.add_child(header)

	_inspect_icon = TextureRect.new()
	_inspect_icon.texture = ICON_COLONIST
	_inspect_icon.custom_minimum_size = Vector2(22, 22)
	_inspect_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_inspect_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_inspect_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_inspect_icon.modulate = Color(1.0, 0.88, 0.56)
	header.add_child(_inspect_icon)

	var name_col := VBoxContainer.new()
	name_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_col.add_theme_constant_override("separation", 1)
	header.add_child(name_col)

	_inspect_title_label = Label.new()
	_inspect_title_label.text = "Inspect"
	_inspect_title_label.add_theme_font_size_override("font_size", 15)
	_inspect_title_label.add_theme_color_override("font_color", Color(0.98, 0.86, 0.52))
	name_col.add_child(_inspect_title_label)

	_inspect_sub_label = Label.new()
	_inspect_sub_label.text = ""
	_inspect_sub_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_inspect_sub_label.add_theme_font_size_override("font_size", 11)
	_inspect_sub_label.add_theme_color_override("font_color", Color(0.76, 0.74, 0.70))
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
	_bars_col.add_theme_constant_override("separation", 5)
	bars_inset.add_child(_bars_col)

	_stats_inset = PanelContainer.new()
	_stats_inset.theme_type_variation = &"InsetPanel"
	vbox.add_child(_stats_inset)

	_stats_col = VBoxContainer.new()
	_stats_col.add_theme_constant_override("separation", 4)
	_stats_inset.add_child(_stats_col)

	_history_inset = PanelContainer.new()
	_history_inset.name = "HistoryInset"
	_history_inset.theme_type_variation = &"InsetPanel"
	vbox.add_child(_history_inset)

	var hist_vbox := VBoxContainer.new()
	hist_vbox.add_theme_constant_override("separation", 4)
	_history_inset.add_child(hist_vbox)

	var hist_hdr := Label.new()
	hist_hdr.text = "Recent History"
	hist_hdr.add_theme_font_size_override("font_size", 11)
	hist_hdr.add_theme_color_override("font_color", Color(0.92, 0.80, 0.54))
	hist_vbox.add_child(hist_hdr)

	_history_scroll = ScrollContainer.new()
	_history_scroll.name = "HistoryScroll"
	_history_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_history_scroll.follow_focus = false
	_history_scroll.custom_minimum_size = Vector2(0, 96)
	hist_vbox.add_child(_history_scroll)

	_history_col = VBoxContainer.new()
	_history_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_history_col.add_theme_constant_override("separation", 3)
	_history_scroll.add_child(_history_col)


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


func set_selected_entity(entity: Node) -> void:
	_selected_entity = entity
	var has_ent := entity != null and is_instance_valid(entity)
	_inspector_panel.visible = has_ent
	if is_instance_valid(_graph_view):
		_graph_view.selected_npc = entity as NpcAgent
	if is_instance_valid(_family_tree_view):
		_family_tree_view.selected_entity = entity as Node3D
	if _bonds_panel.visible:
		_redraw_active_bonds_view()
	if has_ent and _get_safe_viewport_size().x < 680.0:
		_history_panel.visible = false
		_bonds_panel.visible = false
		_help_panel.visible = false
		_sync_drawer_buttons()
	_refresh_inspector()


func set_selected_npc(npc: NpcAgent) -> void:
	set_selected_entity(npc)


func _process(delta: float) -> void:
	_ui_refresh_acc += delta
	if _ui_refresh_acc >= 0.14:
		_ui_refresh_acc = 0.0
		_refresh_world_bar()
		if _history_panel.visible:
			_refresh_world_history_panel(false)
		if _bonds_panel.visible:
			if _bonds_view_mode == "family" and is_instance_valid(_family_tree_view):
				if _world != null and _last_family_lineage_ver != _world.lineage_version:
					_last_family_lineage_ver = _world.lineage_version
					_family_tree_view.refresh_layout()
				else:
					_family_tree_view.queue_redraw()
			elif is_instance_valid(_graph_view):
				_graph_view.queue_redraw()
		if _inspector_panel.visible:
			_refresh_inspector()


func _refresh_world_bar() -> void:
	if _world == null:
		return
	if _world.lighting != null:
		_clock_btn.text = _world.lighting.get_time_string()
		_clock_btn.tooltip_text = "Day %d · Click to advance +4h" % _world.lighting.day_count
	if is_instance_valid(_pop_label):
		_pop_label.text = "%d" % _world.npcs.size()


func _category_icon_and_tint(category: String) -> Dictionary:
	match category:
		"discovery":
			return {"icon": ICON_STAR, "tint": Color(0.98, 0.80, 0.30)}
		"birth":
			return {"icon": ICON_HEART, "tint": Color(0.96, 0.56, 0.64)}
		"build":
			return {"icon": ICON_HOUSE, "tint": Color(0.92, 0.78, 0.52)}
		"conflict":
			return {"icon": ICON_SWORD, "tint": Color(0.94, 0.44, 0.40)}
		"craft":
			return {"icon": ICON_WRENCH, "tint": Color(0.95, 0.68, 0.36)}
		"teach":
			return {"icon": ICON_BOOK, "tint": Color(0.48, 0.80, 0.98)}
		"migration":
			return {"icon": ICON_TARGET, "tint": Color(0.40, 0.88, 0.76)}
		"death":
			return {"icon": ICON_CLOSE, "tint": Color(0.68, 0.70, 0.76)}
		_:
			return {"icon": ICON_FIRE, "tint": Color(0.98, 0.64, 0.32)}


func _refresh_world_history_panel(force: bool = false) -> void:
	if _world == null or not is_instance_valid(_world_history_col):
		return
	if is_instance_valid(_world_era_label):
		_world_era_label.text = _world.get_highest_era_name()
	if not force and _rendered_world_history_ver == _world.world_history_version:
		return
	_rendered_world_history_ver = _world.world_history_version

	for child in _world_history_col.get_children():
		child.queue_free()

	var events: Array[Dictionary] = _world.get_world_history(30)
	if events.is_empty():
		var empty_lbl := Label.new()
		empty_lbl.text = "No notable events yet."
		empty_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		empty_lbl.custom_minimum_size = Vector2(150, 0)
		empty_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		empty_lbl.add_theme_font_size_override("font_size", 12)
		empty_lbl.add_theme_color_override("font_color", Color(0.72, 0.70, 0.66))
		_world_history_col.add_child(empty_lbl)
		return

	for entry in events:
		var cat: String = str(entry.get("category", "dawn"))
		var style_info := _category_icon_and_tint(cat)
		var ico_tex: Texture2D = style_info["icon"]
		var tint: Color = style_info["tint"]
		var ts_txt: String = str(entry.get("time", "")).replace(" ", "\u00A0")
		var msg := "%s  ·  %s" % [str(entry.get("text", "")), ts_txt]

		var target_node: Node = null
		var ref: Variant = entry.get("subject_ref", null)
		if ref is WeakRef:
			var obj: Variant = (ref as WeakRef).get_ref()
			if obj != null and is_instance_valid(obj) and obj is Node:
				target_node = obj as Node

		if target_node != null:
			var row_btn := Button.new()
			row_btn.theme_type_variation = &"HistoryRowButton"
			row_btn.text = msg
			row_btn.icon = ico_tex
			row_btn.expand_icon = true
			row_btn.icon_alignment = HORIZONTAL_ALIGNMENT_LEFT
			row_btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
			row_btn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			row_btn.clip_contents = true
			row_btn.focus_mode = Control.FOCUS_NONE
			row_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			row_btn.custom_minimum_size = Vector2(0, 30)
			row_btn.add_theme_constant_override("icon_max_width", 14)
			row_btn.add_theme_constant_override("h_separation", 7)
			row_btn.add_theme_font_size_override("font_size", 12)
			row_btn.add_theme_color_override("icon_normal_color", tint)
			row_btn.add_theme_color_override("icon_hover_color", tint.lightened(0.15))
			row_btn.add_theme_color_override("icon_pressed_color", tint)
			var bound_ref: WeakRef = weakref(target_node)
			row_btn.pressed.connect(func() -> void:
				var resolved: Variant = bound_ref.get_ref()
				if resolved != null and is_instance_valid(resolved) and resolved is Node:
					entity_selected_from_ui.emit(resolved as Node)
					entity_focus_requested.emit(resolved as Node)
			)
			_world_history_col.add_child(row_btn)
		else:
			var row_box := PanelContainer.new()
			row_box.theme_type_variation = &"InsetPanel"
			row_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			_world_history_col.add_child(row_box)

			var hb := HBoxContainer.new()
			hb.add_theme_constant_override("separation", 7)
			row_box.add_child(hb)

			var ico := TextureRect.new()
			ico.texture = ico_tex
			ico.custom_minimum_size = Vector2(14, 14)
			ico.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			ico.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			ico.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			ico.modulate = tint
			hb.add_child(ico)

			var lbl := Label.new()
			lbl.text = msg
			lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			lbl.custom_minimum_size = Vector2(150, 0)
			lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			lbl.add_theme_font_size_override("font_size", 12)
			lbl.add_theme_color_override("font_color", Color(0.86, 0.84, 0.80))
			hb.add_child(lbl)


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

	if sig != _bar_signature:
		_bar_signature = sig
		_bar_rows.clear()
		for c in _bars_col.get_children():
			c.queue_free()
		for b in bars:
			var r := HBoxContainer.new()
			r.add_theme_constant_override("separation", 6)
			_bars_col.add_child(r)

			var lbl := Label.new()
			lbl.text = str(b["label"])
			lbl.custom_minimum_size = Vector2(44, 0)
			lbl.add_theme_font_size_override("font_size", 11)
			lbl.add_theme_color_override("font_color", Color(0.84, 0.82, 0.78))
			r.add_child(lbl)

			var bar := ProgressBar.new()
			bar.min_value = 0.0
			bar.max_value = 100.0
			bar.value = float(b["value"])
			bar.show_percentage = false
			bar.custom_minimum_size = Vector2(60, 8)
			bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			bar.add_theme_stylebox_override("fill", KenneyThemeBuilder.make_bar_fill(str(b.get("color", "green"))))
			r.add_child(bar)

			var val := Label.new()
			val.text = "%d" % int(round(float(b["value"])))
			val.custom_minimum_size = Vector2(24, 0)
			val.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			val.add_theme_font_size_override("font_size", 11)
			val.add_theme_color_override("font_color", Color(0.76, 0.74, 0.70))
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
	_stats_inset.visible = not stats.is_empty()
	while _stat_labels.size() < stats.size():
		var sl := Label.new()
		sl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		sl.custom_minimum_size = Vector2(150, 0)
		sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sl.add_theme_font_size_override("font_size", 12)
		sl.add_theme_color_override("font_color", Color(0.90, 0.88, 0.84))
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
			hl.custom_minimum_size = Vector2(150, 0)
			hl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			hl.add_theme_font_size_override("font_size", 11)
			hl.add_theme_color_override("font_color", Color(0.78, 0.76, 0.71))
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
	var short_h := vp.y < 540.0
	if is_instance_valid(_status_row):
		_status_row.vertical = vp.x < 620.0
	_top_row.vertical = narrow
	_top_spacer.visible = not narrow
	_inspector_panel.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN if narrow else Control.SIZE_SHRINK_END
	var max_w := minf(276.0, maxf(216.0, vp.x - 24.0))
	for p in [_inspector_panel, _history_panel, _bonds_panel, _help_panel]:
		if is_instance_valid(p):
			p.custom_minimum_size = Vector2(max_w, 0.0)
	if is_instance_valid(_world_history_scroll):
		var wh_h := 155.0 if short_h else (180.0 if narrow else 224.0)
		_world_history_scroll.custom_minimum_size = Vector2(0.0, wh_h)
	if is_instance_valid(_graph_view):
		var gw := 204.0 if narrow else 244.0
		var gh := 148.0 if short_h else (164.0 if narrow else 204.0)
		_graph_view.custom_minimum_size = Vector2(gw, gh)
		_graph_view.queue_redraw()
		if is_instance_valid(_family_scroll):
			_family_scroll.custom_minimum_size = Vector2(0.0, gh)
		if is_instance_valid(_family_tree_view):
			_family_tree_view.min_view_height = gh
			_family_tree_view.refresh_layout()
	if is_instance_valid(_history_scroll):
		var ih_h := 64.0 if short_h else (74.0 if narrow else 102.0)
		_history_scroll.custom_minimum_size = Vector2(0.0, ih_h)


func _get_safe_viewport_size() -> Vector2:
	var vp := get_viewport().get_visible_rect().size
	if vp.x <= 10.0 or vp.y <= 10.0:
		return Vector2(1280.0, 720.0)
	return vp
