class_name FishSchool
extends InspectableEntity
## Aquatic fish school entity swimming beneath WATER_RADIUS with sustainable stock regrowth & catch history.

var school_id: int = 0
var species: String = "River Trout"
var stock: int = 5
var max_stock: int = 6
var regrow_progress: float = 0.0
var claimed_by: Node = null

var _swim_root: Node3D
var _fish_nodes: Array[Node3D] = []


func setup_school(p_id: int, p_species: String, p_world: Node) -> void:
	school_id = p_id
	species = p_species
	stock = 5
	max_stock = 6

	_swim_root = Node3D.new()
	_swim_root.name = "FishSwarm"
	add_child(_swim_root)

	var fish_mat := StandardMaterial3D.new()
	fish_mat.albedo_color = Color(0.74, 0.88, 0.98) if p_id % 2 == 0 else Color(0.95, 0.62, 0.36)
	fish_mat.roughness = 0.45

	var body_mesh := BoxMesh.new()
	body_mesh.size = Vector3(0.14, 0.10, 0.36)

	_fish_nodes.clear()
	for i in max_stock:
		var ang := float(i) * TAU / float(max_stock)
		var r := 0.35 + float(i % 2) * 0.25
		var f := MeshInstance3D.new()
		f.mesh = body_mesh
		f.position = Vector3(cos(ang) * r, -0.04, sin(ang) * r)
		f.rotation.y = -ang
		f.material_override = fish_mat
		f.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_swim_root.add_child(f)
		_fish_nodes.append(f)

	setup_pick_collider(0.90, 0.90, 1.35)
	_sync_fish_visuals()
	record_history("%s school gathered (%d fish)" % [species, stock], p_world)


func _sync_fish_visuals() -> void:
	for i in _fish_nodes.size():
		if is_instance_valid(_fish_nodes[i]):
			_fish_nodes[i].visible = i < stock


func step_ecology(sim_dt: float, world: Node = null) -> void:
	if is_instance_valid(_swim_root):
		_swim_root.rotate_y(0.75 * sim_dt)
	if stock >= 1 and stock < max_stock:
		regrow_progress += sim_dt * 0.09
		if regrow_progress >= 1.0:
			regrow_progress -= 1.0
			stock = mini(max_stock, stock + 1)
			_sync_fish_visuals()
			if stock == max_stock:
				record_history("%s school replenished" % species, world)


func catch_one(world: Node = null, actor_name: String = "") -> bool:
	if stock <= 0:
		return false
	stock -= 1
	claimed_by = null
	_sync_fish_visuals()
	if not actor_name.is_empty():
		record_history("Caught by %s (%d left)" % [actor_name, stock], world)
	else:
		record_history("Fish caught (%d left)" % stock, world)
	return true


func is_fishable_by(npc: Node) -> bool:
	if stock <= 0:
		return false
	return claimed_by == null or not is_instance_valid(claimed_by) or claimed_by == npc


func get_inspect_data() -> Dictionary:
	return {
		"kind": "fish",
		"title": "%s School" % species,
		"subtitle": "Aquatic Shoal • Water Biome",
		"icon_key": "food",
		"bars": [
			{"label": "Stock", "value": (float(stock) / float(max_stock)) * 100.0, "color": "blue"},
		],
		"stats": [
			"Species: %s" % species,
			"Population: %d / %d fish" % [stock, max_stock],
			"Refill: %.0f%%" % (regrow_progress * 100.0),
		],
		"history": get_history_entries(20),
	}
