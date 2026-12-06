class_name RelationshipGraphView
extends Control
## Interactive relationship graph drawing humans (and optionally wildlife) with affinity/rivalry bonds.

signal npc_clicked(npc: Node3D)
signal npc_double_clicked(npc: Node3D)
signal hover_summary_changed(summary_text: String)

const FONT_KENNEY := preload("res://assets/kenney/fonts/Kenney Future Narrow.ttf")

var world: ColonyWorld
var show_wildlife: bool = false
var selected_npc: Node3D = null
var hovered_npc: Node3D = null

var _last_click_time_ms: int = 0
var _last_clicked_npc: Node3D = null


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true


func get_node_layout() -> Array[Dictionary]:
	var layout: Array[Dictionary] = []
	if world == null:
		return layout
	var alive: Array[Node3D] = []
	for n in world.npcs:
		if is_instance_valid(n) and n is NpcAgent and not (n as NpcAgent).is_dead:
			alive.append(n as Node3D)
	if show_wildlife:
		var added_w := 0
		for a in world.animals:
			if is_instance_valid(a) and a is AnimalAgent and not (a as AnimalAgent).is_dead:
				alive.append(a as Node3D)
				added_w += 1
				if added_w >= 8:
					break
	var cnt := alive.size()
	if cnt == 0:
		return layout

	var sz := size
	if sz.x < 10.0 or sz.y < 10.0:
		sz = custom_minimum_size
	var center := sz * 0.5
	var rx := maxf(48.0, sz.x * 0.35)
	var ry := maxf(44.0, sz.y * 0.32)

	for i in cnt:
		var ang := -PI * 0.5 + TAU * float(i) / float(cnt)
		var pos := Vector2(center.x + cos(ang) * rx, center.y + sin(ang) * ry)
		var node_ent := alive[i]
		var is_small := (node_ent is NpcAgent and (node_ent as NpcAgent).is_child) or (node_ent is AnimalAgent)
		layout.append({
			"npc": node_ent,
			"pos": pos,
			"radius": 9.5 if is_small else 12.5,
			"top_half": sin(ang) < -0.1,
		})
	return layout


func _draw() -> void:
	var draw_font := ThemeDB.fallback_font
	var layout := get_node_layout()
	if layout.is_empty():
		draw_string(
			draw_font,
			Vector2(12.0, size.y * 0.5),
			"No humans",
			HORIZONTAL_ALIGNMENT_LEFT,
			-1,
			12,
			Color(0.76, 0.74, 0.70)
		)
		return

	var focus_npc: Node3D = hovered_npc if is_instance_valid(hovered_npc) else (selected_npc if is_instance_valid(selected_npc) else null)

	# 1. Draw relationship edges
	for i in layout.size():
		var a_entry: Dictionary = layout[i]
		var a: Node3D = a_entry["npc"]
		var pos_a: Vector2 = a_entry["pos"]
		for j in range(i + 1, layout.size()):
			var b_entry: Dictionary = layout[j]
			var b: Node3D = b_entry["npc"]
			var pos_b: Vector2 = b_entry["pos"]

			var r_ab: float = a.call("get_relationship", b) if a.has_method("get_relationship") else 0.0
			var r_ba: float = b.call("get_relationship", a) if b.has_method("get_relationship") else 0.0
			var avg_r: float = (r_ab + r_ba) * 0.5
			var max_abs: float = maxf(absf(r_ab), absf(r_ba))
			var is_incident := (focus_npc == a or focus_npc == b)

			if max_abs < 3.0:
				if is_incident:
					draw_line(pos_a, pos_b, Color(0.84, 0.80, 0.74, 0.24), 1.0, true)
				continue

			var strength := clampf(max_abs / 85.0, 0.0, 1.0)
			var alpha := 0.92 if (focus_npc == null or is_incident) else 0.24
			var col: Color
			if avg_r >= 55.0:
				col = Color(0.30, 0.86, 0.52, alpha)
			elif avg_r >= 0.0:
				col = Color(0.42, 0.78, 0.44, alpha)
			else:
				col = Color(0.94, 0.36, 0.36, alpha)

			var width := lerpf(1.5, 4.0, strength)
			draw_line(pos_a, pos_b, col, width, true)

			if (max_abs >= 12.0 or is_incident) and alpha > 0.4:
				var mid := (pos_a + pos_b) * 0.5
				var val_i := roundi(avg_r)
				var txt := "%s%d" % ["+" if val_i >= 0 else "", val_i]
				var pill_sz := Vector2(28.0, 15.0)
				var pill_rect := Rect2(mid - pill_sz * 0.5, pill_sz)
				draw_rect(pill_rect, Color(0.11, 0.12, 0.15, 0.90), true)
				draw_rect(pill_rect, col, false, 1.1)
				draw_string(
					draw_font,
					Vector2(mid.x - 13.0, mid.y + 4.0),
					txt,
					HORIZONTAL_ALIGNMENT_CENTER,
					26.0,
					10,
					Color(0.44, 0.92, 0.60) if avg_r >= 0.0 else Color(0.98, 0.48, 0.48)
				)

	# 2. Draw villager & wildlife nodes & names
	for entry in layout:
		var n: Node3D = entry["npc"]
		var pos: Vector2 = entry["pos"]
		var r: float = float(entry["radius"])
		var is_sel := (n == selected_npc)
		var is_hov := (n == hovered_npc)
		var is_animal := (n is AnimalAgent)

		var fill := Color(0.95, 0.88, 0.70)
		if is_animal:
			fill = Color(0.92, 0.56, 0.44) if (n as AnimalAgent).is_predator() else Color(0.76, 0.88, 0.62)
		var rim := Color(0.88, 0.82, 0.70, 0.70)
		var rim_w := 1.8
		if is_sel:
			fill = Color(1.0, 0.88, 0.46)
			rim = Color(0.98, 0.72, 0.22)
			rim_w = 2.8
		elif is_hov:
			fill = Color(0.76, 0.94, 0.92)
			rim = Color(0.32, 0.82, 0.80)
			rim_w = 2.5

		draw_circle(pos, r, fill)
		draw_arc(pos, r, 0.0, TAU, 24, rim, rim_w, true)

		if n is NpcAgent and not (n as NpcAgent).weapon_kind.is_empty():
			draw_circle(pos + Vector2(r * 0.72, -r * 0.72), 3.2, Color(0.92, 0.38, 0.26))

		var disp_name: String = (n as AnimalAgent).animal_name if is_animal else (n as NpcAgent).npc_name
		var lbl_y := (pos.y - r - 5.0) if bool(entry.get("top_half", false)) else (pos.y + r + 12.0)
		draw_string(
			draw_font,
			Vector2(pos.x - 28.0, lbl_y),
			disp_name,
			HORIZONTAL_ALIGNMENT_CENTER,
			56.0,
			11,
			Color(0.95, 0.93, 0.88)
		)


func _hit_test(local_pos: Vector2) -> Node3D:
	var best: Node3D = null
	var best_d2 := 18.0 * 18.0
	for entry in get_node_layout():
		var pos: Vector2 = entry["pos"]
		var d2 := pos.distance_squared_to(local_pos)
		if d2 <= best_d2:
			best_d2 = d2
			best = entry["npc"]
	return best


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		var hit := _hit_test(mm.position)
		if hit != hovered_npc:
			hovered_npc = hit
			queue_redraw()
			if hit != null:
				if hit is AnimalAgent:
					var aa := hit as AnimalAgent
					hover_summary_changed.emit("%s (%s): %s" % [aa.animal_name, aa.get_species_name(), aa.get_top_bonds_text()])
				else:
					var na := hit as NpcAgent
					hover_summary_changed.emit("%s (%s, %d tech): %s" % [na.npc_name, na.get_weapon_display_name(), na.knowledge.unlocked.size(), na.get_top_bonds_text()])
			else:
				hover_summary_changed.emit("Click to inspect · Double-click to focus")

	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
			var hit := _hit_test(mb.position)
			if hit != null:
				var now := Time.get_ticks_msec()
				if _last_clicked_npc == hit and now - _last_click_time_ms < 360:
					npc_double_clicked.emit(hit)
				else:
					npc_clicked.emit(hit)
				_last_clicked_npc = hit
				_last_click_time_ms = now
				accept_event()
