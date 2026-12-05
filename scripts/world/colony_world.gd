class_name ColonyWorld
extends Node3D
## Living medieval village on terraced Kenney voxel terrain with cottages, market, forge, and resource groves.

signal colony_stats_changed

const SHADER_FOLIAGE := preload("res://shaders/foliage_wind.gdshader")

const SCENE_CAMPFIRE := preload("res://assets/kenney/survival-kit/campfire-pit.glb")
const SCENE_CAMPFIRE_STAND := preload("res://assets/kenney/survival-kit/campfire-stand.glb")
const SCENE_WORKBENCH := preload("res://assets/kenney/survival-kit/workbench.glb")
const SCENE_ANVIL := preload("res://assets/kenney/survival-kit/workbench-anvil.glb")
const SCENE_CHEST := preload("res://assets/kenney/survival-kit/chest.glb")
const SCENE_BARREL := preload("res://assets/kenney/survival-kit/barrel.glb")
const SCENE_BEDROLL := preload("res://assets/kenney/survival-kit/bedroll.glb")
const SCENE_LOG := preload("res://assets/kenney/survival-kit/tree-log-small.glb")

const SCENE_WALL := preload("res://assets/kenney/fantasy-town-kit/wall-wood.glb")
const SCENE_WALL_DOOR := preload("res://assets/kenney/fantasy-town-kit/wall-wood-door.glb")
const SCENE_WALL_WIN := preload("res://assets/kenney/fantasy-town-kit/wall-wood-window-glass.glb")
const SCENE_WALL_CROSS := preload("res://assets/kenney/fantasy-town-kit/wall-wood-detail-cross.glb")
const SCENE_ROOF_MID := preload("res://assets/kenney/fantasy-town-kit/roof-high-gable.glb")
const SCENE_ROOF_END := preload("res://assets/kenney/fantasy-town-kit/roof-high-gable-end.glb")
const SCENE_CHIMNEY := preload("res://assets/kenney/fantasy-town-kit/chimney.glb")
const SCENE_STALL_RED := preload("res://assets/kenney/fantasy-town-kit/stall-red.glb")
const SCENE_STALL_GREEN := preload("res://assets/kenney/fantasy-town-kit/stall-green.glb")
const SCENE_BENCH := preload("res://assets/kenney/fantasy-town-kit/stall-bench.glb")
const SCENE_CART := preload("res://assets/kenney/fantasy-town-kit/cart.glb")
const SCENE_FENCE := preload("res://assets/kenney/fantasy-town-kit/fence.glb")
const SCENE_HEDGE := preload("res://assets/kenney/fantasy-town-kit/hedge.glb")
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
	preload("res://assets/kenney/food-kit/bread.glb"),
	preload("res://assets/kenney/food-kit/apple.glb"),
	preload("res://assets/kenney/food-kit/bowl-soup.glb"),
	preload("res://assets/kenney/food-kit/cheese.glb"),
]

const MAX_FOOD_STOCK: int = 12

var voxel_terrain: VoxelTerrain
var lighting: VillageLighting
var npcs: Array = []

var campfire_pos: Vector3 = Vector3.ZERO
var campfire_fuel: float = 44.0
var pantry_pos: Vector3 = Vector3(4.5, 0.0, -2.2)
var forge_pos: Vector3 = Vector3(4.5, 0.0, 2.5)
var food_stock: int = 3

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

	lighting = VillageLighting.new()
	lighting.name = "VillageLighting"
	add_child(lighting)
	lighting.bind_fireflies(_vfx_root)

	_build_village_square()
	_build_market_and_forge()
	_build_cottages()
	_build_forest_and_berries()
	_build_decorations()
	_sync_pantry_visuals()
	_sync_campfire_logs()


func get_ground_y(world_x: float, world_z: float) -> float:
	if voxel_terrain != null:
		return voxel_terrain.get_surface_y(world_x, world_z)
	return 0.0


func is_water_at(world_x: float, world_z: float) -> bool:
	if voxel_terrain != null:
		return voxel_terrain.is_water_at(world_x, world_z)
	return false


func find_path(from_pos: Vector3, to_pos: Vector3) -> PackedVector3Array:
	if voxel_terrain != null:
		return voxel_terrain.find_path(from_pos, to_pos)
	return PackedVector3Array()


func step(delta: float, sim_scale: float) -> void:
	lighting.time_scale = sim_scale
	lighting.set_campfire_fuel(campfire_fuel)
	lighting.step(delta)

	if sim_scale <= 0.0:
		return

	var sim_dt := delta * sim_scale

	if campfire_fuel > 0.0:
		campfire_fuel = maxf(0.0, campfire_fuel - 0.50 * sim_dt)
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


func _build_village_square() -> void:
	campfire_pos = Vector3(0.0, get_ground_y(0.0, 0.0), 0.0)
	var fire_root := Node3D.new()
	fire_root.name = "VillageHearth"
	fire_root.position = campfire_pos
	_props_root.add_child(fire_root)

	var pit := SCENE_CAMPFIRE.instantiate()
	pit.scale = Vector3.ONE * 2.8
	fire_root.add_child(pit)
	sanitize_pbr_materials(pit)

	var stand := SCENE_CAMPFIRE_STAND.instantiate()
	stand.scale = Vector3.ONE * 2.5
	stand.rotation_degrees.y = 35.0
	fire_root.add_child(stand)
	sanitize_pbr_materials(stand)

	_add_static_cylinder_collider(fire_root, 0.65, 0.8)
	lighting.bind_campfire(fire_root)

	for i in 3:
		var log_node := SCENE_LOG.instantiate()
		log_node.scale = Vector3.ONE * 1.35
		log_node.position = Vector3(-1.05 + i * 0.18, 0.12 + (i % 2) * 0.14, 0.85)
		log_node.rotation_degrees = Vector3(0, 24.0 + i * 11.0, 0)
		fire_root.add_child(log_node)
		sanitize_pbr_materials(log_node)
		_fire_logs_visual.append(log_node)

	# Village square wooden benches around hearth
	for b_cfg in [
		{"xz": Vector2(0.0, 2.05), "rot": 90.0},
		{"xz": Vector2(0.0, -2.05), "rot": 90.0},
	]:
		var xz: Vector2 = b_cfg["xz"]
		var bench := SCENE_BENCH.instantiate()
		bench.position = Vector3(xz.x, get_ground_y(xz.x, xz.y), xz.y)
		bench.rotation_degrees.y = b_cfg["rot"]
		bench.scale = Vector3.ONE * 1.6
		_props_root.add_child(bench)
		sanitize_pbr_materials(bench)


func _build_market_and_forge() -> void:
	# Red Market / Bakery Stall (North-East Plaza)
	pantry_pos = Vector3(4.5, get_ground_y(4.5, -2.2), -2.2)
	var market_root := Node3D.new()
	market_root.name = "MarketBakery"
	market_root.position = pantry_pos
	_props_root.add_child(market_root)

	var stall_r := SCENE_STALL_RED.instantiate()
	stall_r.scale = Vector3.ONE * 1.75
	stall_r.rotation_degrees.y = -90.0
	market_root.add_child(stall_r)
	sanitize_pbr_materials(stall_r)

	var chest := SCENE_CHEST.instantiate()
	chest.scale = Vector3.ONE * 2.2
	chest.position = Vector3(-0.35, 0.0, 1.05)
	chest.rotation_degrees.y = -35.0
	market_root.add_child(chest)
	sanitize_pbr_materials(chest)

	var barrel_m := SCENE_BARREL.instantiate()
	barrel_m.scale = Vector3.ONE * 2.3
	barrel_m.position = Vector3(0.45, 0.0, 1.05)
	market_root.add_child(barrel_m)
	sanitize_pbr_materials(barrel_m)

	_add_static_box_collider(market_root, Vector3(1.8, 1.4, 1.8), Vector3(0.0, 0.7, 0.0))

	# Visible food items displayed on the market counter
	var dish_offsets := [
		Vector3(-0.32, 0.78, -0.25),
		Vector3(0.05, 0.78, -0.22),
		Vector3(-0.30, 0.78, 0.16),
		Vector3(0.05, 0.78, 0.20),
		Vector3(-0.12, 0.78, -0.02),
		Vector3(-0.35, 0.42, 1.05),
		Vector3(0.45, 0.76, 1.05),
		Vector3(0.22, 0.78, -0.04),
	]
	for i in dish_offsets.size():
		var dish := FOOD_SCENES[i % FOOD_SCENES.size()].instantiate()
		dish.scale = Vector3.ONE * 1.35
		dish.position = dish_offsets[i]
		market_root.add_child(dish)
		sanitize_pbr_materials(dish)
		_pantry_food_visuals.append(dish)

	# Green Smithy / Forge (South-East Plaza)
	forge_pos = Vector3(4.5, get_ground_y(4.5, 2.5), 2.5)
	var forge_root := Node3D.new()
	forge_root.name = "VillageForge"
	forge_root.position = forge_pos
	_props_root.add_child(forge_root)

	var stall_g := SCENE_STALL_GREEN.instantiate()
	stall_g.scale = Vector3.ONE * 1.75
	stall_g.rotation_degrees.y = -90.0
	forge_root.add_child(stall_g)
	sanitize_pbr_materials(stall_g)

	var anvil := SCENE_ANVIL.instantiate()
	anvil.scale = Vector3.ONE * 2.7
	anvil.position = Vector3(-1.15, 0.0, 0.0)
	anvil.rotation_degrees.y = -90.0
	forge_root.add_child(anvil)
	sanitize_pbr_materials(anvil)

	var barrel_f := SCENE_BARREL.instantiate()
	barrel_f.scale = Vector3.ONE * 2.4
	barrel_f.position = Vector3(0.15, 0.0, 1.1)
	forge_root.add_child(barrel_f)
	sanitize_pbr_materials(barrel_f)

	var cart := SCENE_CART.instantiate()
	cart.scale = Vector3.ONE * 1.35
	cart.position = Vector3(0.25, 0.0, -1.35)
	cart.rotation_degrees.y = 25.0
	forge_root.add_child(cart)
	sanitize_pbr_materials(cart)

	var forge_light := OmniLight3D.new()
	forge_light.position = Vector3(-0.7, 0.95, 0.0)
	forge_light.light_color = Color(1.0, 0.54, 0.18)
	forge_light.light_energy = 1.2
	forge_light.omni_range = 5.5
	forge_light.omni_attenuation = 1.4
	forge_root.add_child(forge_light)
	lighting.register_forge_light(forge_light)

	_add_static_box_collider(forge_root, Vector3(1.8, 1.4, 1.8), Vector3(0.0, 0.7, 0.0))


func _build_cottages() -> void:
	# Two cozy modular timber cottages on the Western Village Lane facing East (+X)
	var cottage_positions := [
		Vector2(-5.5, -2.5),
		Vector2(-5.5, 2.5),
	]
	for c_idx in cottage_positions.size():
		var cxz: Vector2 = cottage_positions[c_idx]
		var cpos := Vector3(cxz.x, get_ground_y(cxz.x, cxz.y), cxz.y)
		_spawn_cottage("Cottage_%d" % c_idx, cpos)

	# 4 rest slots on the warm cottage porches (bedrolls + porch benches)
	var porch_coords := [
		{"xz": Vector2(-3.6, -3.1), "rot": 90.0},
		{"xz": Vector2(-3.6, -1.8), "rot": 90.0},
		{"xz": Vector2(-3.6, 1.8), "rot": 90.0},
		{"xz": Vector2(-3.6, 3.1), "rot": 90.0},
	]
	for idx in porch_coords.size():
		var cfg: Dictionary = porch_coords[idx]
		var xz: Vector2 = cfg["xz"]
		var pos := Vector3(xz.x, get_ground_y(xz.x, xz.y), xz.y)

		var slot_root := Node3D.new()
		slot_root.name = "BedSlot_%d" % idx
		slot_root.position = pos
		slot_root.rotation_degrees.y = cfg["rot"]
		_props_root.add_child(slot_root)

		var bed := SCENE_BEDROLL.instantiate()
		bed.scale = Vector3.ONE * 2.15
		slot_root.add_child(bed)
		sanitize_pbr_materials(bed)

		bed_slots.append({
			"id": idx,
			"position": pos,
			"yaw": deg_to_rad(cfg["rot"]),
			"claimed_by": null,
		})


func _spawn_cottage(c_name: String, origin: Vector3) -> void:
	var root := Node3D.new()
	root.name = c_name
	root.position = origin
	_props_root.add_child(root)

	var s := 1.65
	var house := Node3D.new()
	house.scale = Vector3.ONE * s
	root.add_child(house)

	# 1x2 module house: local tiles centered at z=-0.5 and z=+0.5
	for z_off: float in [-0.5, 0.5]:
		var is_north: bool = z_off < 0.0
		# Front (+X): door on north tile, glowing window on south tile
		var front_wall := (SCENE_WALL_DOOR if is_north else SCENE_WALL_WIN).instantiate()
		front_wall.position = Vector3(0.0, 0.0, z_off)
		house.add_child(front_wall)

		# Back (-X)
		var back_wall := SCENE_WALL_CROSS.instantiate()
		back_wall.position = Vector3(0.0, 0.0, z_off)
		back_wall.rotation_degrees.y = 180.0
		house.add_child(back_wall)

	# Single unified pitched roof spanning both cottage tiles cleanly
	var roof := SCENE_ROOF_END.instantiate()
	roof.position = Vector3(0.0, 1.0, 0.0)
	roof.scale = Vector3(1.02, 1.15, 1.82)
	house.add_child(roof)

	# North & South end walls
	var north_end := SCENE_WALL_WIN.instantiate()
	north_end.position = Vector3(0.0, 0.0, -0.5)
	north_end.rotation_degrees.y = 90.0
	house.add_child(north_end)

	var south_end := SCENE_WALL_WIN.instantiate()
	south_end.position = Vector3(0.0, 0.0, 0.5)
	south_end.rotation_degrees.y = -90.0
	house.add_child(south_end)

	# Chimney + smoke
	var chimney := SCENE_CHIMNEY.instantiate()
	chimney.position = Vector3(-0.42, 1.15, -0.45)
	house.add_child(chimney)

	sanitize_pbr_materials(house)
	VfxFactory.create_chimney_smoke(root, Vector3(-0.35 * s, 2.25 * s, -0.45 * s))

	# Emissive warm interior glow visible through windows + porch spill light at dusk/night
	var glow_mat := StandardMaterial3D.new()
	glow_mat.albedo_color = Color(1.0, 0.78, 0.40)
	glow_mat.emission_enabled = true
	glow_mat.emission = Color(1.0, 0.68, 0.25)
	glow_mat.emission_energy_multiplier = 0.25

	var win_core := MeshInstance3D.new()
	var box_m := BoxMesh.new()
	box_m.size = Vector3(0.74 * s, 0.65 * s, 1.68 * s)
	win_core.mesh = box_m
	win_core.position = Vector3(0.0, 0.52 * s, 0.0)
	win_core.material_override = glow_mat
	root.add_child(win_core)

	var porch_light := OmniLight3D.new()
	porch_light.position = Vector3(0.85 * s, 0.85 * s, 0.35 * s)
	porch_light.light_color = Color(1.0, 0.72, 0.35)
	porch_light.light_energy = 0.0
	porch_light.omni_range = 4.8
	porch_light.omni_attenuation = 1.4
	root.add_child(porch_light)

	lighting.register_window_glow(glow_mat, porch_light)
	_add_static_box_collider(root, Vector3(1.1 * s, 2.0 * s, 2.1 * s), Vector3(0.0, 1.0 * s, 0.0))


func _build_forest_and_berries() -> void:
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
		sanitize_pbr_materials(stump, Color(0.50, 0.34, 0.22))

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
			var berry := FOOD_SCENES[1].instantiate()
			berry.scale = Vector3.ONE * 0.65
			berry.position = Vector3(cos(angle) * 0.42, 0.44 + (bi % 2) * 0.14, sin(angle) * 0.42)
			holder.add_child(berry)
			sanitize_pbr_materials(berry)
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
		Vector2(2.3, -2.1),
		Vector2(-2.6, -2.2),
		Vector2(-2.6, 2.2),
		Vector2(2.3, 2.2),
	]
	for idx in lantern_coords.size():
		var xz: Vector2 = lantern_coords[idx]
		var lantern := SCENE_LANTERN.instantiate()
		lantern.name = "Lantern_%d" % idx
		lantern.position = Vector3(xz.x, get_ground_y(xz.x, xz.y), xz.y)
		lantern.scale = Vector3.ONE * 1.45
		lantern.rotation_degrees.y = idx * 90.0
		_props_root.add_child(lantern)
		sanitize_pbr_materials(lantern)
		lighting.register_lantern(lantern)

	# Village garden hedges & fences
	for xz in [Vector2(-5.5, -4.6), Vector2(-5.5, 4.6)]:
		var h := SCENE_HEDGE.instantiate()
		h.position = Vector3(xz.x, get_ground_y(xz.x, xz.y), xz.y)
		h.scale = Vector3.ONE * 1.5
		_props_root.add_child(h)
		sanitize_pbr_materials(h)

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
		sanitize_pbr_materials(r, Color(0.55, 0.56, 0.58))

	var detail_coords := [
		Vector2(-2.2, -3.6), Vector2(1.8, 5.0), Vector2(6.4, -0.6),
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
		sanitize_pbr_materials(d)

	for i in 2:
		var xz := Vector2(-7.8, -2.5 + i * 5.0)
		var f := SCENE_FENCE.instantiate()
		f.position = Vector3(xz.x, get_ground_y(xz.x, xz.y), xz.y)
		f.rotation_degrees.y = 90.0
		f.scale = Vector3.ONE * 1.6
		_props_root.add_child(f)
		sanitize_pbr_materials(f)


func _apply_foliage_wind(root: Node3D, variant_idx: int) -> void:
	var leaf_palette := [
		Color(0.22, 0.48, 0.18),
		Color(0.16, 0.40, 0.20),
		Color(0.28, 0.52, 0.19),
		Color(0.20, 0.44, 0.16),
	]
	var leaf_tint: Color = leaf_palette[variant_idx % leaf_palette.size()]
	var bark_tint := Color(0.42, 0.27, 0.17)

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
		for c in n.get_children():
			stack.push_back(c)


func sanitize_pbr_materials(root: Node3D, rock_override: Color = Color(-1, -1, -1)) -> void:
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
						var dup := mat.duplicate() as StandardMaterial3D
						dup.metallic = 0.0
						dup.roughness = clampf(dup.roughness, 0.76, 0.90)
						if rock_override.r >= 0.0 and dup.albedo_texture == null:
							if dup.albedo_color.b > dup.albedo_color.r + 0.12:
								dup.albedo_color = Color(0.30, 0.46, 0.22)
							else:
								dup.albedo_color = rock_override
						mi.set_surface_override_material(surf_idx, dup)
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
		return {"label": "Drop at Market Bakery", "target": "pantry"}
	if pos.distance_to(forge_pos) <= 2.7:
		return {"label": "Drop at Village Forge", "target": "forge"}
	if pos.distance_to(campfire_pos) <= 2.7:
		return {"label": "Drop at Village Hearth", "target": "campfire"}
	for slot in bed_slots:
		if pos.distance_to(slot["position"]) <= 2.3:
			return {"label": "Drop at Cottage Porch", "target": "bed"}
	for t in tree_nodes:
		if t["available"] and pos.distance_to(t["position"]) <= 2.6:
			return {"label": "Drop at Tree (Chop)", "target": "tree"}
	for b in bush_nodes:
		if b["available"] and pos.distance_to(b["position"]) <= 2.4:
			return {"label": "Drop at Berry Bush", "target": "bush"}
	for other in npcs:
		if other != dragged_npc and is_instance_valid(other) and pos.distance_to(other.global_position) <= 2.4:
			return {"label": "Drop near %s (Chat)" % other.npc_name, "target": "social"}
	return {"label": "Drop on Village Ground", "target": "ground"}
