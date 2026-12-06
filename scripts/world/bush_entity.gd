class_name BushEntity
extends InspectableEntity
## Ecological berry shrub entity tracking fruit count, soil fertility, age, and berry regrowth.

const SCENE_BUSH := preload("res://assets/kenney/nature-kit/plant_bushDetailed.glb")
const SCENE_BUSH_LARGE := preload("res://assets/kenney/nature-kit/plant_bushLarge.glb")
const SCENE_BERRY := preload("res://assets/kenney/food-kit/apple.glb")

var bush_id: int = 0
var age_days: float = 12.0
var berries_count: int = 4
var max_berries: int = 4
var regrow_progress: float = 0.0
var soil_fertility: float = 0.85
var claimed_by: Node = null

var _berry_visuals: Array[Node3D] = []


func setup_bush(p_id: int, initial_berries: int, p_fertility: float, p_world: Node) -> void:
	bush_id = p_id
	berries_count = clampi(initial_berries, 0, max_berries)
	soil_fertility = clampf(p_fertility, 0.25, 1.0)
	age_days = randf_range(10.0, 22.0)

	var sc := SCENE_BUSH_LARGE if p_id % 2 == 0 else SCENE_BUSH
	var b := sc.instantiate()
	b.scale = Vector3.ONE * 1.45
	add_child(b)
	if p_world != null and p_world.has_method("apply_foliage_wind"):
		p_world.apply_foliage_wind(b, p_id)

	var berry_offs := [
		Vector3(0.24, 0.42, 0.14),
		Vector3(-0.22, 0.38, 0.16),
		Vector3(0.10, 0.50, -0.22),
		Vector3(-0.18, 0.46, -0.14),
	]
	for off in berry_offs:
		var berry := SCENE_BERRY.instantiate()
		berry.scale = Vector3.ONE * 0.62
		berry.position = off
		add_child(berry)
		if p_world != null and p_world.has_method("apply_stylized_materials"):
			p_world.apply_stylized_materials(berry)
		_berry_visuals.append(berry)

	_sync_berry_visuals()
	setup_pick_collider(0.75, 1.45, 1.50)
	record_history("Took root (%d berries)" % berries_count, p_world)


func _sync_berry_visuals() -> void:
	for i in _berry_visuals.size():
		if is_instance_valid(_berry_visuals[i]):
			_berry_visuals[i].visible = i < berries_count


func step_ecology(sim_dt: float, growth_mult: float, world: Node = null) -> void:
	age_days += sim_dt * 0.5
	if berries_count < max_berries:
		regrow_progress += sim_dt * 0.14 * soil_fertility * growth_mult
		if regrow_progress >= 1.0:
			regrow_progress -= 1.0
			berries_count = mini(max_berries, berries_count + 1)
			_sync_berry_visuals()
			if berries_count == max_berries:
				record_history("Ripened fresh berries", world)


func is_harvestable(npc: Node) -> bool:
	if berries_count <= 0:
		return false
	return claimed_by == null or not is_instance_valid(claimed_by) or claimed_by == npc


func harvest_berry(world: Node = null, actor_name: String = "") -> int:
	var taken := mini(2, berries_count)
	berries_count = maxi(0, berries_count - taken)
	claimed_by = null
	_sync_berry_visuals()
	if taken > 0:
		if not actor_name.is_empty():
			record_history("Harvested by %s (-%d)" % [actor_name, taken], world)
		else:
			record_history("Harvested (-%d berries)" % taken, world)
	return taken


func get_inspect_data() -> Dictionary:
	var berry_pct := (float(berries_count) / float(max_berries)) * 100.0
	var next_txt := "Bountiful (%d/%d)" % [berries_count, max_berries]
	if berries_count < max_berries:
		var rem_sec := int(ceilf((1.0 - regrow_progress) / maxf(0.05, 0.14 * soil_fertility)))
		next_txt = "Next berry in ~%ds" % maxi(1, rem_sec)
	return {
		"kind": "bush",
		"title": "Berry Shrub",
		"subtitle": "Wild Orchard Flora",
		"icon_key": "food",
		"bars": [
			{"label": "Berries", "value": berry_pct, "color": "green"},
			{"label": "Fertility", "value": soil_fertility * 100.0, "color": "blue"},
		],
		"stats": [
			"Age: %.1f days" % age_days,
			"Ripe Fruit: %d / %d" % [berries_count, max_berries],
			next_txt,
		],
		"history": get_history_entries(20),
	}
