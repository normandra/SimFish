class_name BuildingEntity
extends InspectableEntity
## Inspectable village building supporting multi-stage construction sites (Scaffold -> Completed).

enum State { UNDER_CONSTRUCTION, COMPLETED }

const SCENE_SIGNPOST := preload("res://assets/kenney/survival-kit/signpost-single.glb")
const SCENE_LOG := preload("res://assets/kenney/survival-kit/tree-log-small.glb")
const SCENE_STONE := preload("res://assets/kenney/survival-kit/resource-stone.glb")

var building_id: String = ""
var building_type: String = ""
var display_name: String = "Structure"
var state: int = State.COMPLETED
var build_progress: float = 100.0
var age_days: float = 0.0

var cost_wood: int = 0
var cost_stone: int = 0
var cost_ore: int = 0
var paid_wood: int = 0
var paid_stone: int = 0
var paid_ore: int = 0

var plot_dir: Vector3 = Vector3.UP
var plot_yaw: float = 0.0
var claimed_by: Node = null

var scaffold_root: Node3D
var completed_root: Node3D
var _world_ref: Node = null


func setup_building(
	p_id: String,
	p_type: String,
	p_name: String,
	p_state: int,
	p_wood: int,
	p_stone: int,
	p_ore: int,
	p_dir: Vector3,
	p_yaw: float,
	p_world: Node,
	ring_size: float = 2.4
) -> void:
	building_id = p_id
	building_type = p_type
	display_name = p_name
	state = p_state
	cost_wood = p_wood
	cost_stone = p_stone
	cost_ore = p_ore
	plot_dir = p_dir.normalized()
	plot_yaw = p_yaw
	_world_ref = p_world

	if state == State.COMPLETED:
		build_progress = 100.0
		paid_wood = cost_wood
		paid_stone = cost_stone
		paid_ore = cost_ore
	else:
		build_progress = 0.0

	scaffold_root = Node3D.new()
	scaffold_root.name = "Scaffold"
	add_child(scaffold_root)
	_build_scaffold_visuals(p_world)

	completed_root = Node3D.new()
	completed_root.name = "CompletedVisuals"
	add_child(completed_root)

	setup_pick_collider(1.25, 2.2, ring_size)
	_sync_state_visuals()
	if state == State.COMPLETED:
		record_history("Completed structure", p_world)
	else:
		record_history("Site staked", p_world)


func _build_scaffold_visuals(world: Node) -> void:
	for sx in [-0.75, 0.75]:
		for sz in [-0.75, 0.75]:
			var stake := SCENE_LOG.instantiate()
			stake.position = Vector3(sx, 0.25, sz)
			stake.scale = Vector3.ONE * 0.9
			scaffold_root.add_child(stake)
			if world != null and world.has_method("apply_stylized_materials"):
				world.apply_stylized_materials(stake)

	var sign_p := SCENE_SIGNPOST.instantiate()
	sign_p.position = Vector3(0.0, 0.0, 0.95)
	sign_p.scale = Vector3.ONE * 1.45
	scaffold_root.add_child(sign_p)
	if world != null and world.has_method("apply_stylized_materials"):
		world.apply_stylized_materials(sign_p)

	var st_pile := SCENE_STONE.instantiate()
	st_pile.position = Vector3(0.0, 0.0, 0.0)
	st_pile.scale = Vector3.ONE * 1.35
	scaffold_root.add_child(st_pile)
	if world != null and world.has_method("apply_stylized_materials"):
		world.apply_stylized_materials(st_pile, Color(0.58, 0.56, 0.52))


func _sync_state_visuals() -> void:
	if is_instance_valid(scaffold_root):
		scaffold_root.visible = (state == State.UNDER_CONSTRUCTION)
	if is_instance_valid(completed_root):
		completed_root.visible = (state == State.COMPLETED)


func needs_material() -> String:
	if paid_wood < cost_wood:
		return "wood"
	if paid_stone < cost_stone:
		return "stone"
	if paid_ore < cost_ore:
		return "ore"
	return ""


func has_all_materials() -> bool:
	return paid_wood >= cost_wood and paid_stone >= cost_stone and paid_ore >= cost_ore


func deliver_material(kind: String, actor_name: String = "") -> bool:
	var ok := false
	if kind == "wood" and paid_wood < cost_wood:
		paid_wood += 1
		ok = true
	elif kind == "stone" and paid_stone < cost_stone:
		paid_stone += 1
		ok = true
	elif kind == "ore" and paid_ore < cost_ore:
		paid_ore += 1
		ok = true
	if ok:
		var who := (" by %s" % actor_name) if not actor_name.is_empty() else ""
		record_history("%s delivered%s" % [kind.capitalize(), who], _world_ref)
	return ok


func add_work(amount: float) -> bool:
	if state == State.COMPLETED:
		return false
	build_progress = clampf(build_progress + amount, 0.0, 100.0)
	if is_instance_valid(scaffold_root):
		scaffold_root.scale = Vector3(1.0, lerpf(0.85, 1.30, build_progress / 100.0), 1.0)
	if build_progress >= 100.0:
		state = State.COMPLETED
		_sync_state_visuals()
		return true
	return false


func get_inspect_data() -> Dictionary:
	if state == State.UNDER_CONSTRUCTION:
		return {
			"kind": "building",
			"title": "%s (Site)" % display_name,
			"subtitle": "Under Construction • %d%%" % int(round(build_progress)),
			"icon_key": "house",
			"bars": [
				{"label": "Built", "value": build_progress, "color": "yellow"},
			],
			"stats": [
				"Wood: %d / %d" % [paid_wood, cost_wood],
				"Stone: %d / %d" % [paid_stone, cost_stone],
				"Ore: %d / %d" % [paid_ore, cost_ore],
				"Villagers haul materials & hammer site",
			],
			"history": get_history_entries(20),
		}

	var bars: Array[Dictionary] = []
	var stats: Array[String] = ["Age: %.1f days" % age_days]
	match building_type:
		"hearth":
			var fuel := float(_world_ref.campfire_fuel) if _world_ref != null else 50.0
			bars.append({"label": "Fuel", "value": fuel, "color": "yellow"})
			stats.append("Warmth aura around village square")
		"bakery":
			var food := float(_world_ref.food_stock) if _world_ref != null else 0.0
			bars.append({"label": "Food", "value": clampf(food / 12.0 * 100.0, 0.0, 100.0), "color": "green"})
			stats.append("Stored Food: %d / 12" % int(food))
			stats.append("Bakers produce bread reserves")
		"stockpile_base", "stockpile":
			if _world_ref != null:
				stats.append("Food: %d | Wood: %d" % [_world_ref.food_stock, _world_ref.wood_stock])
				stats.append("Stone: %d | Ore: %d" % [_world_ref.stone_stock, _world_ref.ore_stock])
		"research_stone":
			if _world_ref != null and _world_ref.tech_tree != null:
				var tt: TechTree = _world_ref.tech_tree
				bars.append({"label": "Tech", "value": tt.get_active_progress_ratio() * 100.0, "color": "blue"})
				stats.append("Era: %s" % tt.get_era_name())
				stats.append("Active: %s" % (tt.get_tech_def(tt.active_tech_id).get("name", "All Complete") if not tt.active_tech_id.is_empty() else "All Researched"))
		"cottage":
			stats.append("Timber dwelling with warm beds")
			stats.append("Lanterns illuminate at night")
		"forge":
			stats.append("Smelts Iron & speeds village work")
		"tent_shelter":
			stats.append("Primitive canvas camp shelter")

	return {
		"kind": "building",
		"title": display_name,
		"subtitle": "Operational Structure",
		"icon_key": "house",
		"bars": bars,
		"stats": stats,
		"history": get_history_entries(20),
	}
