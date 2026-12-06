class_name FamilyTreeView
extends Control
## Scrollable multi-generation pedigree tree renderer linking partners, parents, children, and Memorial Cairns.

signal entity_clicked(entity: Node3D)
signal entity_double_clicked(entity: Node3D)
signal hover_summary_changed(summary_text: String)

var world: ColonyWorld
var selected_entity: Node3D = null
var hovered_person_id: int = 0
var min_view_height: float = 200.0

var _last_click_time_ms: int = 0
var _last_clicked_pid: int = 0
var _cached_version: int = -1
var _cached_width: float = -1.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		refresh_layout()
	elif what == NOTIFICATION_MOUSE_EXIT:
		if hovered_person_id != 0:
			hovered_person_id = 0
			hover_summary_changed.emit("Click to inspect · Double-click to focus")
			queue_redraw()


func refresh_layout() -> void:
	var layout := get_tree_layout()
	var target_h: float = maxf(min_view_height, float(layout.get("total_height", 0.0)) + 10.0)
	if not is_equal_approx(custom_minimum_size.y, target_h) or custom_minimum_size.x != 0.0:
		custom_minimum_size = Vector2(0.0, target_h)
	queue_redraw()


func _is_record_child(rec: Dictionary) -> bool:
	var nref: Variant = rec.get("npc_ref", null)
	if nref is WeakRef:
		var obj: Variant = (nref as WeakRef).get_ref()
		if obj != null and is_instance_valid(obj) and ("is_child" in obj):
			return bool(obj.is_child)
	return bool(rec.get("is_child", false))


func _pair_key(a: int, b: int) -> String:
	return "%d_%d" % [mini(a, b), maxi(a, b)]


func _group_component_members(comp_ids: Array[int], gen_rows: Dictionary, recs: Dictionary) -> void:
	# First bucket by generation
	var gens: Array[int] = []
	for pid in comp_ids:
		var rec: Dictionary = recs[pid]
		var g: int = int(rec.get("generation", 0))
		if not gen_rows.has(g):
			gen_rows[g] = [] as Array[int]
			gens.append(g)
		(gen_rows[g] as Array[int]).append(pid)
	gens.sort()

	# Keep same-generation co-parents adjacent within each row
	for g in gens:
		var row: Array[int] = gen_rows[g]
		var ordered: Array[int] = []
		var seen: Dictionary = {}
		for pid in row:
			if seen.has(pid):
				continue
			ordered.append(pid)
			seen[pid] = true
			var rec: Dictionary = recs[pid]
			var partners: Array = rec.get("partner_ids", [])
			for p_raw in partners:
				var part_id: int = int(p_raw)
				if not seen.has(part_id) and row.has(part_id):
					ordered.append(part_id)
					seen[part_id] = true
		gen_rows[g] = ordered


func get_tree_layout() -> Dictionary:
	var nodes_out: Array[Dictionary] = []
	var partner_lines: Array[Dictionary] = []
	var descent_lines: Array[Dictionary] = []
	var headers: Array[Dictionary] = []
	var total_h := 24.0

	if world == null or world.lineage_order.is_empty():
		return {
			"nodes": nodes_out,
			"partner_lines": partner_lines,
			"descent_lines": descent_lines,
			"headers": headers,
			"total_height": total_h,
		}

	var recs: Dictionary = world.lineage_records
	var avail_w: float = size.x if size.x >= 40.0 else 232.0

	# Partition into active families (parents or children exist) vs solo founders
	var family_ids: Array[int] = []
	var founder_ids: Array[int] = []
	for pid in world.lineage_order:
		if not recs.has(pid):
			continue
		var rec: Dictionary = recs[pid]
		var parents: Array = rec.get("parent_ids", [])
		var children: Array = rec.get("child_ids", [])
		if not parents.is_empty() or not children.is_empty():
			family_ids.append(pid)
		else:
			founder_ids.append(pid)

	# Connected components among active families via parent / child / partner edges
	var components: Array[Array] = []
	var visited: Dictionary = {}
	for start_pid in family_ids:
		if visited.has(start_pid):
			continue
		var comp: Array[int] = []
		var q: Array[int] = [start_pid]
		visited[start_pid] = true
		while not q.is_empty():
			var cur: int = q.pop_front()
			comp.append(cur)
			var crec: Dictionary = recs[cur]
			var neighbors: Array[int] = []
			for x in crec.get("parent_ids", []):
				neighbors.append(int(x))
			for x in crec.get("child_ids", []):
				neighbors.append(int(x))
			for x in crec.get("partner_ids", []):
				neighbors.append(int(x))
			for nxt in neighbors:
				if recs.has(nxt) and family_ids.has(nxt) and not visited.has(nxt):
					visited[nxt] = true
					q.append(nxt)
		components.append(comp)

	var y_cursor := 10.0
	var pill_h := 24.0
	var row_step := 50.0
	var rect_by_id: Dictionary = {}

	for comp_raw in components:
		var comp: Array[int] = comp_raw
		var gen_rows: Dictionary = {}
		_group_component_members(comp, gen_rows, recs)
		var gens: Array[int] = []
		for gk in gen_rows.keys():
			gens.append(int(gk))
		gens.sort()

		for g_idx in gens.size():
			var g: int = gens[g_idx]
			var row: Array[int] = gen_rows[g]
			# For child rows, sort by parent average center x when parents were already placed
			if g_idx > 0:
				var avg_x: Dictionary = {}
				for pid in row:
					var rec: Dictionary = recs[pid]
					var sum_x := 0.0
					var p_cnt := 0
					for par_raw in rec.get("parent_ids", []):
						var par_id: int = int(par_raw)
						if rect_by_id.has(par_id):
							var pr: Rect2 = rect_by_id[par_id]
							sum_x += pr.position.x + pr.size.x * 0.5
							p_cnt += 1
					avg_x[pid] = (sum_x / float(p_cnt)) if p_cnt > 0 else 9999.0
				row.sort_custom(func(a: int, b: int) -> bool:
					var ax: float = float(avg_x.get(a, 0.0))
					var bx: float = float(avg_x.get(b, 0.0))
					if not is_equal_approx(ax, bx):
						return ax < bx
					return a < b
				)
				# Pull co-parents adjacent after sorting
				var packed: Array[int] = []
				var seen_c: Dictionary = {}
				for pid in row:
					if seen_c.has(pid):
						continue
					packed.append(pid)
					seen_c[pid] = true
					var rec: Dictionary = recs[pid]
					for p_raw in rec.get("partner_ids", []):
						var part_id: int = int(p_raw)
						if not seen_c.has(part_id) and row.has(part_id):
							packed.append(part_id)
							seen_c[part_id] = true
				row = packed

			var cnt: int = row.size()
			var gap := 10.0 if cnt <= 3 else 5.0
			var pill_w := clampf((avail_w - 16.0 - gap * float(maxi(0, cnt - 1))) / float(maxi(1, cnt)), 38.0, 68.0)
			var total_row_w := float(cnt) * pill_w + float(maxi(0, cnt - 1)) * gap
			var start_x := (avail_w - total_row_w) * 0.5
			for i in cnt:
				var pid: int = row[i]
				var r := Rect2(Vector2(start_x + float(i) * (pill_w + gap), y_cursor), Vector2(pill_w, pill_h))
				rect_by_id[pid] = r
				nodes_out.append({
					"pid": pid,
					"rect": r,
					"rec": recs[pid],
				})
			y_cursor += row_step

		# Build partner union bars & orthogonal parent->children descent brackets
		var pair_centers: Dictionary = {} # "a_b" -> Vector2 anchor where descent trunk leaves
		var grouped_children: Dictionary = {} # parent_key: String -> Array[int]
		for pid in comp:
			var rec: Dictionary = recs[pid]
			var p_raw_arr: Array = rec.get("parent_ids", [])
			var valid_ps: Array[int] = []
			for px in p_raw_arr:
				var par_id: int = int(px)
				if rect_by_id.has(par_id):
					valid_ps.append(par_id)
			valid_ps.sort()
			if valid_ps.is_empty():
				continue
			var key := "%d" % valid_ps[0] if valid_ps.size() == 1 else _pair_key(valid_ps[0], valid_ps[1])
			if not grouped_children.has(key):
				grouped_children[key] = {"parents": valid_ps, "children": [] as Array[int]}
			(grouped_children[key]["children"] as Array[int]).append(pid)

			if valid_ps.size() == 2 and not pair_centers.has(key):
				var ra: Rect2 = rect_by_id[valid_ps[0]]
				var rb: Rect2 = rect_by_id[valid_ps[1]]
				if ra.position.x > rb.position.x:
					var tmp := ra
					ra = rb
					rb = tmp
				var same_row := absf(ra.position.y - rb.position.y) < 2.0
				var gap_x := rb.position.x - ra.end.x
				if same_row and gap_x <= 24.0:
					var mid_y := ra.position.y + ra.size.y * 0.5
					var mid_x := (ra.end.x + rb.position.x) * 0.5
					partner_lines.append({
						"segments": [[Vector2(ra.end.x, mid_y), Vector2(rb.position.x, mid_y)]],
						"dot": Vector2(mid_x, mid_y),
					})
					pair_centers[key] = Vector2(mid_x, mid_y)
				else:
					var ca_x := ra.position.x + ra.size.x * 0.5
					var cb_x := rb.position.x + rb.size.x * 0.5
					var jy := maxf(ra.end.y, rb.end.y) + 8.0
					var jx := (ca_x + cb_x) * 0.5
					partner_lines.append({
						"segments": [
							[Vector2(ca_x, ra.end.y), Vector2(ca_x, jy)],
							[Vector2(cb_x, rb.end.y), Vector2(cb_x, jy)],
							[Vector2(minf(ca_x, cb_x), jy), Vector2(maxf(ca_x, cb_x), jy)],
						],
						"dot": Vector2(jx, jy),
					})
					pair_centers[key] = Vector2(jx, jy)

		for gk in grouped_children.keys():
			var grp: Dictionary = grouped_children[gk]
			var pars: Array[int] = grp["parents"]
			var chs: Array[int] = grp["children"]
			if chs.is_empty():
				continue
			var anchor: Vector2
			if pars.size() == 2 and pair_centers.has(gk):
				anchor = pair_centers[gk]
			else:
				var pr: Rect2 = rect_by_id[pars[0]]
				anchor = Vector2(pr.position.x + pr.size.x * 0.5, pr.end.y)

			var min_child_top := 99999.0
			var min_cx := 99999.0
			var max_cx := -99999.0
			var child_tops: Array[Vector2] = []
			for cid in chs:
				var cr: Rect2 = rect_by_id[cid]
				var tc := Vector2(cr.position.x + cr.size.x * 0.5, cr.position.y)
				child_tops.append(tc)
				min_child_top = minf(min_child_top, tc.y)
				min_cx = minf(min_cx, tc.x)
				max_cx = maxf(max_cx, tc.x)

			var bar_y := min_child_top - 10.0
			if bar_y < anchor.y + 4.0:
				bar_y = anchor.y + 6.0
			var span_min := minf(anchor.x, min_cx)
			var span_max := maxf(anchor.x, max_cx)

			descent_lines.append({"a": anchor, "b": Vector2(anchor.x, bar_y)})
			if span_max - span_min > 0.5:
				descent_lines.append({"a": Vector2(span_min, bar_y), "b": Vector2(span_max, bar_y)})
			for tc in child_tops:
				descent_lines.append({"a": Vector2(tc.x, bar_y), "b": tc})

		y_cursor += 6.0

	if not founder_ids.is_empty():
		if not components.is_empty():
			headers.append({"text": "Founders", "y": y_cursor + 2.0})
			y_cursor += 18.0
		var per_row := 3 if avail_w >= 195.0 else 2
		var gap := 8.0
		var pill_w := clampf((avail_w - 16.0 - gap * float(per_row - 1)) / float(per_row), 50.0, 68.0)
		var idx := 0
		while idx < founder_ids.size():
			var row_cnt := mini(per_row, founder_ids.size() - idx)
			var row_w := float(row_cnt) * pill_w + float(maxi(0, row_cnt - 1)) * gap
			var sx := (avail_w - row_w) * 0.5
			for c_i in row_cnt:
				var pid: int = founder_ids[idx + c_i]
				var r := Rect2(Vector2(sx + float(c_i) * (pill_w + gap), y_cursor), Vector2(pill_w, pill_h))
				nodes_out.append({
					"pid": pid,
					"rect": r,
					"rec": recs[pid],
				})
			idx += row_cnt
			y_cursor += pill_h + 8.0

	total_h = maxf(24.0, y_cursor)
	return {
		"nodes": nodes_out,
		"partner_lines": partner_lines,
		"descent_lines": descent_lines,
		"headers": headers,
		"total_height": total_h,
	}


func _draw() -> void:
	var draw_font := ThemeDB.fallback_font
	var layout := get_tree_layout()
	var nodes_arr: Array[Dictionary] = layout["nodes"]
	if nodes_arr.is_empty():
		draw_string(
			draw_font,
			Vector2(12.0, size.y * 0.5),
			"No lineage yet",
			HORIZONTAL_ALIGNMENT_LEFT,
			-1,
			12,
			Color(0.76, 0.74, 0.70)
		)
		return

	# 1. Parent -> Child pedigree brackets
	var descent_lines: Array[Dictionary] = layout["descent_lines"]
	for seg in descent_lines:
		draw_line(seg["a"], seg["b"], Color(0.84, 0.78, 0.66, 0.50), 1.5, true)

	# 2. Partner union bars
	var partner_lines: Array = layout["partner_lines"]
	for pl in partner_lines:
		var segs: Array = pl["segments"]
		for s in segs:
			draw_line(s[0], s[1], Color(0.96, 0.56, 0.66, 0.85), 2.0, true)
		var dot_pos: Vector2 = pl["dot"]
		draw_circle(dot_pos, 3.0, Color(0.98, 0.64, 0.72))

	# 3. Section headers (e.g. "Founders" below active pedigrees)
	for hdr in layout["headers"]:
		draw_string(
			draw_font,
			Vector2(10.0, float(hdr["y"]) + 10.0),
			str(hdr["text"]),
			HORIZONTAL_ALIGNMENT_LEFT,
			size.x - 20.0,
			11,
			Color(0.72, 0.70, 0.66)
		)

	# 4. Person node pills
	for entry in nodes_arr:
		var pid: int = int(entry["pid"])
		var r: Rect2 = entry["rect"]
		var rec: Dictionary = entry["rec"]
		var alive := bool(rec.get("alive", true))
		var child_flag := alive and _is_record_child(rec)
		var ent: Node3D = world.get_person_entity(pid) if world != null else null
		var is_sel := (ent != null and ent == selected_entity)
		var is_hov := (pid == hovered_person_id)

		var bg := Color(0.18, 0.19, 0.22, 0.94) if alive else Color(0.12, 0.13, 0.15, 0.78)
		var border := Color(0.90, 0.82, 0.66, 0.52) if alive else Color(0.56, 0.58, 0.64, 0.45)
		var border_w := 1.4
		if child_flag:
			border = Color(0.46, 0.84, 0.78, 0.78)
		if is_sel:
			bg = Color(0.30, 0.25, 0.14, 0.96)
			border = Color(0.98, 0.78, 0.34, 0.95)
			border_w = 2.2
		elif is_hov:
			bg = Color(0.16, 0.24, 0.26, 0.96)
			border = Color(0.40, 0.86, 0.84, 0.92)
			border_w = 2.0

		var sb := StyleBoxFlat.new()
		sb.bg_color = bg
		sb.border_color = border
		sb.set_border_width_all(int(round(border_w)))
		sb.set_corner_radius_all(6)
		sb.draw(get_canvas_item(), r)

		var disp_name: String = str(rec.get("name", "?"))
		if not alive:
			disp_name = "† " + disp_name
		var ink := Color(0.96, 0.94, 0.90) if alive else Color(0.68, 0.70, 0.75)
		draw_string(
			draw_font,
			Vector2(r.position.x + 4.0, r.position.y + r.size.y * 0.5 + 4.0),
			disp_name,
			HORIZONTAL_ALIGNMENT_CENTER,
			maxf(12.0, r.size.x - 8.0),
			11,
			ink
		)
		if child_flag:
			draw_circle(Vector2(r.end.x - 5.0, r.position.y + 5.0), 2.5, Color(0.46, 0.88, 0.80))


func _hit_test(local_pos: Vector2) -> int:
	var layout := get_tree_layout()
	var nodes_arr: Array[Dictionary] = layout["nodes"]
	for entry in nodes_arr:
		var r: Rect2 = entry["rect"]
		if r.grow(2.0).has_point(local_pos):
			return int(entry["pid"])
	return 0


func _summary_for_person(pid: int) -> String:
	if world == null or not world.lineage_records.has(pid):
		return "Click to inspect · Double-click to focus"
	var rec: Dictionary = world.lineage_records[pid]
	var pname: String = str(rec.get("name", "Villager"))
	var gen: int = int(rec.get("generation", 0))
	var alive := bool(rec.get("alive", true))
	var parents: Array = rec.get("parent_ids", [])
	var children: Array = rec.get("child_ids", [])

	var parts: Array[String] = []
	if not alive:
		var cause := str(rec.get("cause_of_death", ""))
		parts.append("† %s (Deceased%s)" % [pname, (": " + cause) if not cause.is_empty() else ""])
	else:
		var stage := "Child" if _is_record_child(rec) else ("Founder" if gen == 0 else "Gen %d" % (gen + 1))
		parts.append("%s · %s" % [pname, stage])

	if not parents.is_empty():
		var p_names: Array[String] = []
		for par_raw in parents:
			var par_id: int = int(par_raw)
			if world.lineage_records.has(par_id):
				p_names.append(str((world.lineage_records[par_id] as Dictionary).get("name", "?")))
		if not p_names.is_empty():
			parts.append("Parents: " + " & ".join(p_names))

	if not children.is_empty():
		parts.append("%d %s" % [children.size(), "child" if children.size() == 1 else "children"])

	return " · ".join(parts)


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		var pid := _hit_test(mm.position)
		if pid != hovered_person_id:
			hovered_person_id = pid
			hover_summary_changed.emit(_summary_for_person(pid))
			queue_redraw()
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
			var pid := _hit_test(mb.position)
			if pid > 0 and world != null:
				var ent := world.get_person_entity(pid)
				if ent != null:
					var now := Time.get_ticks_msec()
					if _last_clicked_pid == pid and now - _last_click_time_ms < 360:
						entity_double_clicked.emit(ent)
					else:
						entity_clicked.emit(ent)
					_last_clicked_pid = pid
					_last_click_time_ms = now
					accept_event()
