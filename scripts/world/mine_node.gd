class_name MineNode
extends InspectableEntity
## Geological Stone, Copper, and Iron mineral deposit that villagers dig & excavate.

enum Kind { STONE, COPPER, IRON }

const SCENE_STONE_L := preload("res://assets/kenney/survival-kit/resource-stone-large.glb")
const SCENE_STONE_S := preload("res://assets/kenney/survival-kit/resource-stone.glb")
const SCENE_ROCK_S := preload("res://assets/kenney/nature-kit/rock_smallA.glb")

var mine_id: int = 0
var kind: int = Kind.STONE
var formation_name: String = "Granite Outcrop"
var strata_depth: int = 1
var hardness: float = 0.45
var remaining: int = 6
var max_amount: int = 6
var times_mined: int = 0
var required_tech: String = ""
var claimed_by: Node = null
var prospected_deeper: bool = false

var _chunks: Array[Node3D] = []
var _quarry_ring: MeshInstance3D


func setup_mine(
	p_id: int,
	p_kind: int,
	p_formation: String,
	p_depth: int,
	p_amount: int,
	p_world: Node
) -> void:
	mine_id = p_id
	kind = p_kind
	formation_name = p_formation
	strata_depth = p_depth
	max_amount = p_amount
	remaining = p_amount

	match kind:
		Kind.STONE:
			hardness = 0.42
			required_tech = "stone_tools"
		Kind.COPPER:
			hardness = 0.68
			required_tech = "deep_mining"
		Kind.IRON:
			hardness = 0.88
			required_tech = "deep_mining"

	_build_visuals(p_world)
	setup_pick_collider(0.95, 1.65, 1.90)
	var yield_lbl := "Stone" if kind == Kind.STONE else ("Copper Ore" if kind == Kind.COPPER else "Iron Ore")
	record_history("Exposed at depth %dm (%d %s)" % [strata_depth, remaining, yield_lbl], p_world)


func _tint_for_kind() -> Color:
	match kind:
		Kind.STONE:
			return Color(0.58, 0.56, 0.52)
		Kind.COPPER:
			return Color(0.78, 0.45, 0.27)
		Kind.IRON:
			return Color(0.42, 0.48, 0.64)
	return Color(0.58, 0.56, 0.52)


func _build_visuals(world: Node) -> void:
	for c in _chunks:
		if is_instance_valid(c):
			c.queue_free()
	_chunks.clear()

	if not is_instance_valid(_quarry_ring):
		_quarry_ring = MeshInstance3D.new()
		var cyl := CylinderMesh.new()
		cyl.top_radius = 0.72
		cyl.bottom_radius = 0.88
		cyl.height = 0.08
		_quarry_ring.mesh = cyl
		_quarry_ring.position = Vector3(0.0, 0.03, 0.0)
		var qmat := StandardMaterial3D.new()
		qmat.albedo_color = Color(0.22, 0.19, 0.16)
		qmat.roughness = 0.95
		_quarry_ring.material_override = qmat
		_quarry_ring.visible = false
		add_child(_quarry_ring)

	var chunk_specs := [
		{"scene": SCENE_STONE_L, "pos": Vector3(0.0, 0.0, 0.0), "scale": 1.65, "yaw": 12.0},
		{"scene": SCENE_STONE_S, "pos": Vector3(0.45, 0.0, 0.25), "scale": 1.50, "yaw": 64.0},
		{"scene": SCENE_STONE_S, "pos": Vector3(-0.42, 0.0, 0.22), "scale": 1.40, "yaw": 140.0},
		{"scene": SCENE_ROCK_S, "pos": Vector3(0.08, 0.0, -0.44), "scale": 1.55, "yaw": 215.0},
	]
	var tint := _tint_for_kind()
	for spec in chunk_specs:
		var m: Node3D = spec["scene"].instantiate()
		m.position = spec["pos"]
		m.scale = Vector3.ONE * float(spec["scale"])
		m.rotation_degrees.y = float(spec["yaw"])
		add_child(m)
		if world != null and world.has_method("apply_stylized_materials"):
			world.apply_stylized_materials(m, tint)
		_chunks.append(m)
	_sync_visuals()


func _sync_visuals() -> void:
	if is_instance_valid(_quarry_ring):
		_quarry_ring.visible = times_mined > 0
	var ratio := clampf(float(remaining) / float(maxi(1, max_amount)), 0.0, 1.0)
	for i in _chunks.size():
		if is_instance_valid(_chunks[i]):
			var thresh := float(i) * 0.22
			_chunks[i].visible = remaining > 0 and ratio > thresh


func is_minable_by(npc: Node, fallback_tt: TechTree = null) -> bool:
	if remaining <= 0:
		return false
	if not required_tech.is_empty():
		if npc != null and is_instance_valid(npc) and npc.has_method("knows_tech"):
			if not npc.knows_tech(required_tech):
				return false
		elif fallback_tt != null:
			if not fallback_tt.is_unlocked(required_tech):
				return false
		else:
			return false
	return claimed_by == null or not is_instance_valid(claimed_by) or claimed_by == npc


func get_item_kind() -> String:
	return "stone" if kind == Kind.STONE else "ore"


func extract_one(world: Node, actor_name: String = "", actor_knows_deep: bool = false) -> String:
	var item_kind := get_item_kind()
	remaining = maxi(0, remaining - 1)
	times_mined += 1
	claimed_by = null
	if not actor_name.is_empty():
		record_history("Excavated by %s (%s)" % [actor_name, item_kind], world)
	else:
		record_history("Excavated (%s)" % item_kind, world)

	var up := global_position.normalized()
	if world != null:
		VfxFactory.spawn_burst(world.get_vfx_root(), global_position + up * 0.55, "chop" if item_kind == "stone" else "stoke")
		PhysicsProps.spawn_dropped_mineral(world.get_props_root(), global_position, item_kind)

	# Digging out a surface granite outcrop with Deep Mining knowledge exposes a deeper Copper seam
	var knows_deep := actor_knows_deep
	if not knows_deep and actor_name.is_empty() and world != null and world.has_method("any_npc_knows"):
		knows_deep = bool(world.any_npc_knows("deep_mining"))
	if remaining <= 0 and kind == Kind.STONE and not prospected_deeper and knows_deep:
		prospected_deeper = true
		kind = Kind.COPPER
		formation_name = "Uncovered Copper Seam"
		strata_depth += 1
		hardness = 0.68
		required_tech = "deep_mining"
		max_amount = 4
		remaining = 4
		_build_visuals(world)
		record_history("Granite depleted; uncovered Copper seam!", world)
	else:
		_sync_visuals()

	return item_kind


func get_inspect_data() -> Dictionary:
	var res_pct := clampf(float(remaining) / float(maxi(1, max_amount)) * 100.0, 0.0, 100.0)
	var yield_lbl := "Stone" if kind == Kind.STONE else ("Copper Ore" if kind == Kind.COPPER else "Iron Ore")
	var req_lbl := "Requires: Stone Knapping" if required_tech == "stone_tools" else ("Requires: Deep Mining" if required_tech == "deep_mining" else "None (Surface)")
	return {
		"kind": "mine",
		"title": formation_name,
		"subtitle": "Geological Vein • Depth %dm" % strata_depth,
		"icon_key": "ore",
		"bars": [
			{"label": "Reserves", "value": res_pct, "color": "yellow"},
			{"label": "Hardness", "value": hardness * 100.0, "color": "red"},
		],
		"stats": [
			"Yields: %s" % yield_lbl,
			"Remaining: %d / %d" % [remaining, max_amount],
			"Times Mined: %d" % times_mined,
			req_lbl,
		],
		"history": get_history_entries(20),
	}
