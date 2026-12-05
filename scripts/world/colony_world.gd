class_name ColonyWorld
extends Node3D
## Voxel-terraced 3D diorama meadow, interactive stations, resource regrowth, and colony state.

signal colony_stats_changed

const SHADER_FOLIAGE := preload("res://shaders/foliage_wind.gdshader")
const SHADER_GI_PROP := preload("res://shaders/gi_prop.gdshader")

const SCENE_CAMPFIRE := preload("res://assets/kenney/survival-kit/campfire-pit.glb")
const SCENE_CAMPFIRE_STAND := preload("res://assets/kenney/survival-kit/campfire-stand.glb")
const SCENE_WORKBENCH := preload("res://assets/kenney/survival-kit/workbench.glb")
const SCENE_CHEST := preload("res://assets/kenney/survival-kit/chest.glb")
const SCENE_TENT := preload("res://assets/kenney/survival-kit/tent-canvas.glb")
const SCENE_BEDROLL := preload("res://assets/kenney/survival-kit/bedroll.glb")
const SCENE_LOG := preload("res://assets/kenney/survival-kit/tree-log-small.glb")
const SCENE_FENCE := preload("res://assets/kenney/survival-kit/fence.glb")
const SCENE_LANTERN := preload("res://assets/kenney/fantasy-town-kit/lantern.glb")

const SCENE_TREE_OAK := preload("res://assets/kenney/nature-kit/tree_oak.glb")
const SCENE_TREE_PINE := preload("res://assets/kenney/nature-kit/tree_pineDefaultA.glb")
const SCENE_TREE_DET := preload("res://assets/kenney/nature-kit/tree_detailed.glb")
const SCENE_STUMP := preload("res://assets/kenney/nature-kit/stump_roundDetailed.glb")
const SCENE_BUSH := preload("res://assets/kenney/nature-kit/plant_bushDetailed.glb")
const SCENE_BUSH_LARGE := preload("res://assets/kenney/nature-kit/plant_bushLarge.glb")
const SCENE_ROCK_L := preload("res://assets/kenney/nature-kit/rock_largeA.glb")
const SCENE_ROCK_SA := preload("res://assets/kenney/nature-kit/rock_smallA.glb")
const SCENE_ROCK_SB := preload("res://assets/kenney/nature-kit/rock_smallB.glb")
const SCENE_MUSHROOM := preload("res://assets/kenney/nature-kit/mushroom_redGroup.glb")
const SCENE_FLOWER_Y := preload("res://assets/kenney/nature-kit/flower_yellowA.glb")
const SCENE_FLOWER_R := preload("res://assets/kenney/nature-kit/flower_redA.glb")

const FOOD_SCENES: Array[PackedScene] = [
	preload("res://assets/kenney/food-kit/apple.glb"),
	preload("res://assets/kenney/food-kit/bread.glb"),
	preload("res://assets/kenney/food-kit/bowl-soup.glb"),
	preload("res://assets/kenney/food-kit/cheese.glb"),
]

const MAX_FOOD_STOCK: int = 12

var voxel_terrain: VoxelTerrain
var gi_volume: VoxelGiVolume
var lighting: DayNightLighting
var npcs: Array = []
var _lantern_positions: Array[Vector3] = []
var _all_tree_positions: Array[Vector3] = []

var campfire_pos: Vector3 = Vector3.ZERO
var campfire_fuel: float = 78.0
var pantry_pos: Vector3 = Vector3(4.2, 0.0, -2.2)
var food_stock: int = 4

var bed_slots: Array[Dictionary] = []
var tree_nodes: Array[Dictionary] = []
var bush_nodes: Array[Dictionary] = []

var _pantry_food_visuals: Array[Node3D] = []
var _props_root: Node3D
var _vfx_root: Node3D
var _fire_logs_visual: Array[Node3D] = []


func _ready() -> void:
	voxel_terrain = VoxelTerrain.new()
	add_child(voxel_terrain)

	_props_root = Node3D.new()
	_props_root.name = "Props"
	add_child(_props_root)

	_vfx_root = Node3D.new()
	_vfx_root.name = "VfxLayer"
	add_child(_vfx_root)

	lighting = DayNightLighting.new()
	lighting.name = "DayNightLighting"
	add_child(lighting)
	lighting.bind_fireflies(_vfx_root)

	_build_camp_stations()
	_build_sleeping_camp()
	_build_forest_and_berries()
	_build_decorations()
	_sync_pantry_visuals()
	_sync_campfire_logs()

	gi_volume = VoxelGiVolume.new()
	gi_volume.bake(voxel_terrain, campfire_pos, _lantern_positions, _all_tree_positions)
	lighting.set_gi_volume(gi_volume)
	if voxel_terrain.terrain_material != null:
		lighting.register_gi_material(voxel_terrain.terrain_material)


func find_path(from_pos: Vector3, to_pos: Vector3) -> PackedVector3Array:
	if voxel_terrain != null:
		return voxel_terrain.find_path(from_pos, to_pos)
	return PackedVector3Array()


func get_ground_y(world_x: float, world_z: float) -> float:
	if voxel_terrain != null:
		return voxel_terrain.get_surface_y(world_x, world_z)
	return 0.0


func is_water_at(world_x: float, world_z: float) -> bool:
	if voxel_terrain != null:
		return voxel_terrain.is_water_at(world_x, world_z)
	return false


func step(delta: float, sim_scale: float) -> void:
	lighting.time_scale = sim_scale
	lighting.set_campfire_fuel(campfire_fuel)
	lighting.step(delta)

	if sim_scale <= 0.0:
		return

	var sim_dt := delta * sim_scale

	if campfire_fuel > 0.0:
		campfire_fuel = maxf(0.0, campfire_fuel - 0.52 * sim_dt)
		_sync_campfire_logs()

	for t in tree_nodes:
		if not t["available"]:
			t["cooldown"] -= sim_dt
			if t["cooldown"] <= 0.0:
				t["available"] = true
				t["claimed_by"] = null
				t["node"].visible = true
				t["stump"].visible = false
				t["node"].scale = Vector3.ONE * 0.25
				var tw := create_tween()
				tw.tween_property(t["node"], "scale", t["base_scale"], 0.65).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

	for b in bush_nodes:
		if not b["available"]:
			b["cooldown"] -= sim_dt
			if b["cooldown"] <= 0.0:
				b["available"] = true
				b["claimed_by"] = null
				for berry in b["berries"]:
					berry.visible = true


func _build_camp_stations() -> void:
	campfire_pos = Vector3(0.0, get_ground_y(0.0, 0.0), 0.0)
	var fire_root := Node3D.new()
	fire_root.name = "CampfireStation"
	fire_root.position = campfire_pos
	_props_root.add_child(fire_root)

	var pit := SCENE_CAMPFIRE.instantiate()
	pit.scale = Vector3.ONE * 2.8
	fire_root.add_child(pit)
	_sanitize_prop_materials(pit)

	var stand := SCENE_CAMPFIRE_STAND.instantiate()
	stand.scale = Vector3.ONE * 2.5
	stand.rotation_degrees.y = 35.0
	fire_root.add_child(stand)
	_sanitize_prop_materials(stand)

	_add_static_cylinder_collider(fire_root, 0.65, 0.8)
	lighting.bind_campfire(fire_root)

	for i in 3:
		var log_node := SCENE_LOG.instantiate()
		log_node.scale = Vector3.ONE * 1.35
		log_node.position = Vector3(-1.05 + i * 0.18, 0.12 + (i % 2) * 0.14, 0.85)
		log_node.rotation_degrees = Vector3(0, 24.0 + i * 11.0, 0)
		fire_root.add_child(log_node)
		_sanitize_prop_materials(log_node)
		_fire_logs_visual.append(log_node)

	pantry_pos = Vector3(4.2, get_ground_y(4.2, -2.2), -2.2)
	var pantry_root := Node3D.new()
	pantry_root.name = "PantryStation"
	pantry_root.position = pantry_pos
	_props_root.add_child(pantry_root)

	var bench := SCENE_WORKBENCH.instantiate()
	bench.scale = Vector3.ONE * 2.8
	bench.rotation_degrees.y = -25.0
	pantry_root.add_child(bench)
	_sanitize_prop_materials(bench)

	var chest := SCENE_CHEST.instantiate()
	chest.scale = Vector3.ONE * 2.3
	chest.position = Vector3(1.05, 0.0, 0.25)
	chest.rotation_degrees.y = -45.0
	pantry_root.add_child(chest)
	_sanitize_prop_materials(chest)

	_add_static_box_collider(pantry_root, Vector3(1.9, 0.9, 1.1), Vector3(0.35, 0.45, 0.05))

	var dish_offsets := [
		Vector3(-0.22, 0.70, -0.10),
		Vector3(0.18, 0.70, -0.14),
		Vector3(-0.05, 0.70, 0.16),
		Vector3(0.30, 0.70, 0.12),
		Vector3(-0.34, 0.70, 0.15),
		Vector3(0.05, 0.70, -0.25),
		Vector3(0.92, 0.56, 0.22),
		Vector3(1.18, 0.56, 0.28),
	]
	for i in dish_offsets.size():
		var dish := FOOD_SCENES[i % FOOD_SCENES.size()].instantiate()
		dish.scale = Vector3.ONE * 1.45
		dish.position = dish_offsets[i]
		pantry_root.add_child(dish)
		_sanitize_prop_materials(dish)
		_pantry_food_visuals.append(dish)


func _build_sleeping_camp() -> void:
	var bed_coords := [
		{"xz": Vector2(-5.2, -3.2), "rot": 65.0, "tent": true},
		{"xz": Vector2(-5.8, -0.9), "rot": 88.0, "tent": false},
		{"xz": Vector2(-5.6, 1.5), "rot": 102.0, "tent": true},
		{"xz": Vector2(-4.6, 3.4), "rot": 128.0, "tent": false},
	]
	for idx in bed_coords.size():
		var cfg: Dictionary = bed_coords[idx]
		var xz: Vector2 = cfg["xz"]
		var pos := Vector3(xz.x, get_ground_y(xz.x, xz.y), xz.y)

		var slot_root := Node3D.new()
		slot_root.name = "BedSlot_%d" % idx
		slot_root.position = pos
		slot_root.rotation_degrees.y = cfg["rot"]
		_props_root.add_child(slot_root)

		var bed := SCENE_BEDROLL.instantiate()
		bed.scale = Vector3.ONE * 2.35
		bed.position = Vector3(0.0, 0.02, 0.0)
		slot_root.add_child(bed)
		_sanitize_prop_materials(bed)

		if cfg["tent"]:
			var tent := SCENE_TENT.instantiate()
			tent.scale = Vector3.ONE * 2.55
			tent.position = Vector3(0.0, 0.0, -0.1)
			slot_root.add_child(tent)
			_sanitize_prop_materials(tent)

		bed_slots.append({
			"id": idx,
			"position": pos,
			"yaw": deg_to_rad(cfg["rot"]),
			"claimed_by": null,
		})


func _build_forest_and_berries() -> void:
	# Trees sit on the elevated North-East Forest Ridge (+1.0m) & perimeter peaks (+1.5m)
	var tree_defs := [
		{"xz": Vector2(-2.2, -7.2), "scene": SCENE_TREE_OAK, "scale": 3.0, "harvest": true},
		{"xz": Vector2(1.4, -7.8), "scene": SCENE_TREE_PINE, "scale": 3.2, "harvest": true},
		{"xz": Vector2(5.4, -7.0), "scene": SCENE_TREE_DET, "scale": 2.9, "harvest": true},
		{"xz": Vector2(9.2, -3.5), "scene": SCENE_TREE_OAK, "scale": 3.1, "harvest": true},
		{"xz": Vector2(9.4, 0.8), "scene": SCENE_TREE_PINE, "scale": 3.3, "harvest": true},
		# Decorative cliff & perimeter trees
		{"xz": Vector2(-10.8, -11.2), "scene": SCENE_TREE_PINE, "scale": 3.4, "harvest": false},
		{"xz": Vector2(-11.4, -2.5), "scene": SCENE_TREE_OAK, "scale": 3.1, "harvest": false},
		{"xz": Vector2(-11.5, 4.2), "scene": SCENE_TREE_DET, "scale": 3.0, "harvest": false},
		{"xz": Vector2(11.8, -11.2), "scene": SCENE_TREE_PINE, "scale": 3.4, "harvest": false},
		{"xz": Vector2(11.4, 7.6), "scene": SCENE_TREE_OAK, "scale": 3.1, "harvest": false},
		{"xz": Vector2(-2.0, 10.6), "scene": SCENE_TREE_DET, "scale": 2.9, "harvest": false},
	]
	for idx in tree_defs.size():
		var td: Dictionary = tree_defs[idx]
		var xz: Vector2 = td["xz"]
		var pos := Vector3(xz.x, get_ground_y(xz.x, xz.y), xz.y)

		var holder := Node3D.new()
		holder.name = "Tree_%d" % idx
		holder.position = pos
		_props_root.add_child(holder)
		_all_tree_positions.append(pos)

		var tree_inst: Node3D = td["scene"].instantiate()
		var base_s := Vector3.ONE * float(td["scale"])
		tree_inst.scale = base_s
		tree_inst.rotation_degrees.y = randf_range(0.0, 360.0)
		holder.add_child(tree_inst)
		_apply_foliage_wind(tree_inst, idx)
		_add_static_cylinder_collider(holder, 0.42, 2.2)

		var stump := SCENE_STUMP.instantiate()
		stump.scale = Vector3.ONE * 2.2
		stump.visible = false
		holder.add_child(stump)
		_sanitize_prop_materials(stump, Color(0.50, 0.34, 0.22))

		if td["harvest"]:
			tree_nodes.append({
				"id": idx,
				"position": pos,
				"node": tree_inst,
				"stump": stump,
				"base_scale": base_s,
				"available": true,
				"cooldown": 0.0,
				"claimed_by": null,
			})

	# Berry bushes sit on the gentle South-East Berry Knoll (+0.5m) & meadow edge
	var bush_coords := [
		Vector2(6.5, 5.2),
		Vector2(8.6, 6.4),
		Vector2(5.6, 7.6),
		Vector2(3.2, 8.4),
		Vector2(7.6, 8.6),
	]
	for idx in bush_coords.size():
		var xz: Vector2 = bush_coords[idx]
		var bpos := Vector3(xz.x, get_ground_y(xz.x, xz.y), xz.y)

		var holder := Node3D.new()
		holder.name = "BerryBush_%d" % idx
		holder.position = bpos
		_props_root.add_child(holder)

		var bush: Node3D = (SCENE_BUSH if idx % 2 == 0 else SCENE_BUSH_LARGE).instantiate()
		bush.scale = Vector3.ONE * 2.15
		bush.rotation_degrees.y = idx * 57.0
		holder.add_child(bush)
		_apply_foliage_wind(bush, idx + 20)
		_add_static_cylinder_collider(holder, 0.55, 0.9)

		var berries: Array[Node3D] = []
		for bi in 3:
			var angle := (TAU / 3.0) * bi + idx * 0.4
			var berry := FOOD_SCENES[0].instantiate()
			berry.scale = Vector3.ONE * 0.65
			berry.position = Vector3(cos(angle) * 0.42, 0.44 + (bi % 2) * 0.14, sin(angle) * 0.42)
			holder.add_child(berry)
			_sanitize_prop_materials(berry)
			berries.append(berry)

		bush_nodes.append({
			"id": idx,
			"position": bpos,
			"node": holder,
			"berries": berries,
			"available": true,
			"cooldown": 0.0,
			"claimed_by": null,
		})


func _build_decorations() -> void:
	var lantern_coords := [
		Vector2(2.4, -2.0),
		Vector2(-3.3, -2.2),
		Vector2(-3.0, 2.8),
	]
	for idx in lantern_coords.size():
		var xz: Vector2 = lantern_coords[idx]
		var lantern := SCENE_LANTERN.instantiate()
		lantern.name = "Lantern_%d" % idx
		var lpos := Vector3(xz.x, get_ground_y(xz.x, xz.y), xz.y)
		lantern.position = lpos
		lantern.scale = Vector3.ONE * 1.45
		lantern.rotation_degrees.y = idx * 90.0
		_props_root.add_child(lantern)
		_sanitize_prop_materials(lantern)
		lighting.register_lantern(lantern)
		_lantern_positions.append(lpos)

	var rock_defs := [
		{"xz": Vector2(-9.5, -5.2), "scene": SCENE_ROCK_L, "s": 2.2},
		{"xz": Vector2(7.8, -6.8), "scene": SCENE_ROCK_SA, "s": 2.0},
		{"xz": Vector2(10.6, 3.4), "scene": SCENE_ROCK_SB, "s": 2.2},
		{"xz": Vector2(-6.4, 5.4), "scene": SCENE_ROCK_SA, "s": 1.9},
	]
	for rd in rock_defs:
		var xz: Vector2 = rd["xz"]
		var r: Node3D = rd["scene"].instantiate()
		r.position = Vector3(xz.x, get_ground_y(xz.x, xz.y), xz.y)
		r.scale = Vector3.ONE * float(rd["s"])
		r.rotation_degrees.y = randf_range(0.0, 360.0)
		_props_root.add_child(r)
		_sanitize_prop_materials(r, Color(0.55, 0.56, 0.58))

	var detail_coords := [
		Vector2(-2.8, -4.2), Vector2(2.2, 5.2), Vector2(6.4, -0.8),
		Vector2(-1.4, 7.1), Vector2(4.1, -6.4), Vector2(-4.4, 5.1),
	]
	for idx in detail_coords.size():
		var xz: Vector2 = detail_coords[idx]
		var sc: PackedScene = SCENE_FLOWER_Y if idx % 3 == 0 else (SCENE_FLOWER_R if idx % 3 == 1 else SCENE_MUSHROOM)
		var d: Node3D = sc.instantiate()
		d.position = Vector3(xz.x, get_ground_y(xz.x, xz.y), xz.y)
		d.scale = Vector3.ONE * 1.8
		d.rotation_degrees.y = idx * 42.0
		_props_root.add_child(d)
		_sanitize_prop_materials(d)

	for i in 2:
		var xz := Vector2(-7.6, -2.5 + i * 2.4)
		var f := SCENE_FENCE.instantiate()
		f.position = Vector3(xz.x, get_ground_y(xz.x, xz.y), xz.y)
		f.rotation_degrees.y = 90.0
		f.scale = Vector3.ONE * 2.4
		_props_root.add_child(f)
		_sanitize_prop_materials(f)


func _apply_foliage_wind(root: Node3D, variant_idx: int) -> void:
	# Rich forest & mossy greens replacing nature-kit's pale cyan tint
	var leaf_palette := [
		Color(0.22, 0.50, 0.18),
		Color(0.16, 0.42, 0.20),
		Color(0.28, 0.54, 0.20),
		Color(0.20, 0.45, 0.16),
	]
	var leaf_tint: Color = leaf_palette[variant_idx % leaf_palette.size()]
	var bark_tint := Color(0.45, 0.29, 0.18)

	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is MeshInstance3D:
			var mi := n as MeshInstance3D
			var mesh := mi.mesh
			if mesh != null:
				for surf_idx in mesh.get_surface_count():
					var orig_mat := mi.get_active_material(surf_idx)
					if orig_mat is StandardMaterial3D:
						var sm := orig_mat as StandardMaterial3D
						var col := sm.albedo_color
						var is_leaf := col.g > col.r + 0.08 or "leaf" in sm.resource_name.to_lower()
						var wind := ShaderMaterial.new()
						wind.shader = SHADER_FOLIAGE
						wind.set_shader_parameter("albedo_color", leaf_tint if is_leaf else bark_tint)
						if sm.albedo_texture != null:
							wind.set_shader_parameter("use_texture", true)
							wind.set_shader_parameter("albedo_tex", sm.albedo_texture)
						mi.set_surface_override_material(surf_idx, wind)
						if lighting != null:
							lighting.register_gi_material(wind)
		for c in n.get_children():
			stack.push_back(c)


func apply_gi_to_model(root: Node3D, rock_override: Color = Color(-1, -1, -1)) -> void:
	_sanitize_prop_materials(root, rock_override)


func _sanitize_prop_materials(root: Node3D, rock_override: Color = Color(-1, -1, -1)) -> void:
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is MeshInstance3D:
			var mi := n as MeshInstance3D
			var mesh := mi.mesh
			if mesh != null:
				for surf_idx in mesh.get_surface_count():
					var mat := mi.get_active_material(surf_idx)
					if mat is StandardMaterial3D:
						var sm := mat as StandardMaterial3D
						var albedo := sm.albedo_color
						if rock_override.r >= 0.0 and sm.albedo_texture == null:
							if albedo.b > albedo.r + 0.12:
								albedo = Color(0.32, 0.50, 0.24)
							else:
								albedo = rock_override
						var gi_mat := ShaderMaterial.new()
						gi_mat.shader = SHADER_GI_PROP
						gi_mat.set_shader_parameter("albedo_color", albedo)
						if sm.albedo_texture != null:
							gi_mat.set_shader_parameter("use_texture", true)
							gi_mat.set_shader_parameter("albedo_tex", sm.albedo_texture)
						mi.set_surface_override_material(surf_idx, gi_mat)
						if lighting != null:
							lighting.register_gi_material(gi_mat)
		for c in n.get_children():
			stack.push_back(c)


func _add_static_cylinder_collider(parent: Node3D, radius: float, height: float) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = 4
	body.collision_mask = 0
	var col := CollisionShape3D.new()
	var shape := CylinderShape3D.new()
	shape.radius = radius
	shape.height = height
	col.shape = shape
	col.position = Vector3(0, height * 0.5, 0)
	body.add_child(col)
	parent.add_child(body)


func _add_static_box_collider(parent: Node3D, size: Vector3, offset: Vector3) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = 4
	body.collision_mask = 0
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	col.shape = shape
	col.position = offset
	body.add_child(col)
	parent.add_child(body)


# --- Colony Resource & Reservation APIs ---

func get_vfx_root() -> Node3D:
	return _vfx_root


func add_food(amount: int) -> void:
	food_stock = mini(MAX_FOOD_STOCK, food_stock + amount)
	_sync_pantry_visuals()
	colony_stats_changed.emit()


func consume_food(amount: int = 1) -> bool:
	if food_stock < amount:
		return false
	food_stock -= amount
	_sync_pantry_visuals()
	colony_stats_changed.emit()
	return true


func add_campfire_fuel(amount: float) -> void:
	campfire_fuel = clampf(campfire_fuel + amount, 0.0, 100.0)
	_sync_campfire_logs()
	colony_stats_changed.emit()


func _sync_pantry_visuals() -> void:
	var shown := mini(_pantry_food_visuals.size(), food_stock)
	for i in _pantry_food_visuals.size():
		_pantry_food_visuals[i].visible = i < shown


func _sync_campfire_logs() -> void:
	var count := 3 if campfire_fuel > 60.0 else (2 if campfire_fuel > 30.0 else (1 if campfire_fuel > 5.0 else 0))
	for i in _fire_logs_visual.size():
		_fire_logs_visual[i].visible = i < count


func claim_free_bed(npc: Node) -> int:
	for slot in bed_slots:
		if slot["claimed_by"] == null or not is_instance_valid(slot["claimed_by"]):
			slot["claimed_by"] = npc
			return slot["id"]
	return -1


func release_bed(bed_id: int, npc: Node) -> void:
	if bed_id < 0 or bed_id >= bed_slots.size():
		return
	if bed_slots[bed_id]["claimed_by"] == npc:
		bed_slots[bed_id]["claimed_by"] = null


func claim_nearest_tree(from_pos: Vector3, npc: Node) -> int:
	var best_id := -1
	var best_dist := INF
	for t in tree_nodes:
		if t["available"] and (t["claimed_by"] == null or not is_instance_valid(t["claimed_by"]) or t["claimed_by"] == npc):
			var d := from_pos.distance_squared_to(t["position"])
			if d < best_dist:
				best_dist = d
				best_id = t["id"]
	if best_id != -1:
		for t in tree_nodes:
			if t["id"] == best_id:
				t["claimed_by"] = npc
	return best_id


func complete_tree_chop(tree_id: int, npc: Node) -> void:
	for t in tree_nodes:
		if t["id"] == tree_id:
			t["available"] = false
			t["cooldown"] = 24.0
			t["claimed_by"] = null
			t["node"].visible = false
			t["stump"].visible = true
			VfxFactory.spawn_burst(_vfx_root, t["position"] + Vector3(0, 0.8, 0), "chop")
			PhysicsProps.spawn_dropped_log(_props_root, t["position"])
			return


func release_tree(tree_id: int, npc: Node) -> void:
	for t in tree_nodes:
		if t["id"] == tree_id and t["claimed_by"] == npc:
			t["claimed_by"] = null


func get_tree_pos(tree_id: int) -> Vector3:
	for t in tree_nodes:
		if t["id"] == tree_id:
			return t["position"]
	return Vector3.ZERO


func has_available_tree(npc: Node) -> bool:
	for t in tree_nodes:
		if t["available"] and (t["claimed_by"] == null or not is_instance_valid(t["claimed_by"]) or t["claimed_by"] == npc):
			return true
	return false


func claim_nearest_bush(from_pos: Vector3, npc: Node) -> int:
	var best_id := -1
	var best_dist := INF
	for b in bush_nodes:
		if b["available"] and (b["claimed_by"] == null or not is_instance_valid(b["claimed_by"]) or b["claimed_by"] == npc):
			var d := from_pos.distance_squared_to(b["position"])
			if d < best_dist:
				best_dist = d
				best_id = b["id"]
	if best_id != -1:
		for b in bush_nodes:
			if b["id"] == best_id:
				b["claimed_by"] = npc
	return best_id


func complete_bush_forage(bush_id: int, npc: Node) -> void:
	for b in bush_nodes:
		if b["id"] == bush_id:
			b["available"] = false
			b["cooldown"] = 20.0
			b["claimed_by"] = null
			for berry in b["berries"]:
				berry.visible = false
			VfxFactory.spawn_burst(_vfx_root, b["position"] + Vector3(0, 0.5, 0), "forage")
			PhysicsProps.spawn_dropped_food(_props_root, b["position"])
			return


func release_bush(bush_id: int, npc: Node) -> void:
	for b in bush_nodes:
		if b["id"] == bush_id and b["claimed_by"] == npc:
			b["claimed_by"] = null


func get_bush_pos(bush_id: int) -> Vector3:
	for b in bush_nodes:
		if b["id"] == bush_id:
			return b["position"]
	return Vector3.ZERO


func has_available_bush(npc: Node) -> bool:
	for b in bush_nodes:
		if b["available"] and (b["claimed_by"] == null or not is_instance_valid(b["claimed_by"]) or b["claimed_by"] == npc):
			return true
	return false


func has_free_bed(npc: Node) -> bool:
	for slot in bed_slots:
		if slot["claimed_by"] == null or not is_instance_valid(slot["claimed_by"]) or slot["claimed_by"] == npc:
			return true
	return false


func describe_drop_context(pos: Vector3, dragged_npc: Node) -> Dictionary:
	if pos.distance_to(pantry_pos) <= 2.7:
		return {"label": "Drop at Food Pantry", "target": "pantry"}
	if pos.distance_to(campfire_pos) <= 2.7:
		return {"label": "Drop at Campfire", "target": "campfire"}
	for slot in bed_slots:
		if pos.distance_to(slot["position"]) <= 2.3:
			return {"label": "Drop at Bedroll", "target": "bed"}
	for t in tree_nodes:
		if t["available"] and pos.distance_to(t["position"]) <= 2.6:
			return {"label": "Drop at Tree (Chop)", "target": "tree"}
	for b in bush_nodes:
		if b["available"] and pos.distance_to(b["position"]) <= 2.4:
			return {"label": "Drop at Berry Bush", "target": "bush"}
	for other in npcs:
		if other != dragged_npc and is_instance_valid(other) and pos.distance_to(other.global_position) <= 2.4:
			return {"label": "Drop near %s (Chat)" % other.npc_name, "target": "social"}
	return {"label": "Drop on Voxel Terrain", "target": "ground"}
