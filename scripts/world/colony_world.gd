class_name ColonyWorld
extends Node3D
## Living medieval village perched on a small Cube-Sphere Voxel Planet with orbiting clouds and stylized shaders.

signal colony_stats_changed

const SHADER_FOLIAGE := preload("res://shaders/foliage_wind.gdshader")
const SHADER_PROP := preload("res://shaders/stylized_prop.gdshader")
const SHADER_CLOUDS := preload("res://shaders/stylized_clouds.gdshader")

const SCENE_CAMPFIRE := preload("res://assets/kenney/survival-kit/campfire-pit.glb")
const SCENE_CAMPFIRE_STAND := preload("res://assets/kenney/survival-kit/campfire-stand.glb")
const SCENE_ANVIL := preload("res://assets/kenney/survival-kit/workbench-anvil.glb")
const SCENE_CHEST := preload("res://assets/kenney/survival-kit/chest.glb")
const SCENE_BARREL := preload("res://assets/kenney/survival-kit/barrel.glb")
const SCENE_BEDROLL := preload("res://assets/kenney/survival-kit/bedroll.glb")
const SCENE_LOG := preload("res://assets/kenney/survival-kit/tree-log-small.glb")

const SCENE_WALL_DOOR := preload("res://assets/kenney/fantasy-town-kit/wall-wood-door.glb")
const SCENE_WALL_WIN := preload("res://assets/kenney/fantasy-town-kit/wall-wood-window-glass.glb")
const SCENE_WALL_CROSS := preload("res://assets/kenney/fantasy-town-kit/wall-wood-detail-cross.glb")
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

var planet_terrain: PlanetTerrain
var lighting: VillageLighting
var npcs: Array = []

var campfire_pos: Vector3 = Vector3.ZERO
var campfire_fuel: float = 44.0
var pantry_pos: Vector3 = Vector3.ZERO
var forge_pos: Vector3 = Vector3.ZERO
var food_stock: int = 3

var bed_slots: Array[Dictionary] = []
var tree_nodes: Array[Dictionary] = []
var bush_nodes: Array[Dictionary] = []

var _pantry_food_visuals: Array[Node3D] = []
var _props_root: Node3D
var _vfx_root: Node3D
var _cloud_ring: Node3D
var _fire_logs_visual: Array[Node3D] = []


func _ready() -> void:
	planet_terrain = PlanetTerrain.new()
	add_child(planet_terrain)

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
	_build_far_planet_scenery()
	_build_decorations()
	_build_orbiting_clouds()
	_sync_pantry_visuals()
	_sync_campfire_logs()


func get_surface_point(dir: Vector3) -> Vector3:
	if planet_terrain != null:
		return planet_terrain.get_surface_point(dir)
	return dir.normalized() * 11.5


func get_surface_radius(dir: Vector3) -> float:
	if planet_terrain != null:
		return planet_terrain.get_surface_radius(dir)
	return 11.5


func get_surface_basis(dir: Vector3, yaw_rad: float = 0.0) -> Basis:
	if planet_terrain != null:
		return planet_terrain.get_surface_basis(dir, yaw_rad)
	return Basis.IDENTITY


func is_water_at_dir(dir: Vector3) -> bool:
	if planet_terrain != null:
		return planet_terrain.is_water_at_dir(dir)
	return false


func find_path(from_pos: Vector3, to_pos: Vector3) -> PackedVector3Array:
	if planet_terrain != null:
		return planet_terrain.find_path(from_pos, to_pos)
	return PackedVector3Array()


func _place_on_planet(node: Node3D, dir: Vector3, yaw_deg: float = 0.0) -> Vector3:
	var n := dir.normalized()
	var pt := get_surface_point(n)
	node.position = pt
	node.basis = get_surface_basis(n, deg_to_rad(yaw_deg))
	return pt


func step(delta: float, sim_scale: float) -> void:
	lighting.time_scale = sim_scale
	lighting.set_campfire_fuel(campfire_fuel)
	lighting.step(delta)

	if sim_scale <= 0.0:
		return

	var sim_dt := delta * sim_scale
	if is_instance_valid(_cloud_ring):
		_cloud_ring.rotate_y(0.036 * sim_dt)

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
	var fire_root := Node3D.new()
	fire_root.name = "VillageHearth"
	_props_root.add_child(fire_root)
	campfire_pos = _place_on_planet(fire_root, Vector3(0.0, 1.0, 0.0), 0.0)

	var pit := SCENE_CAMPFIRE.instantiate()
	pit.scale = Vector3.ONE * 2.8
	fire_root.add_child(pit)
	apply_stylized_materials(pit)

	var stand := SCENE_CAMPFIRE_STAND.instantiate()
	stand.scale = Vector3.ONE * 2.5
	stand.rotation_degrees.y = 35.0
	fire_root.add_child(stand)
	apply_stylized_materials(stand)

	_add_static_cylinder_collider(fire_root, 0.65, 0.8)
	lighting.bind_campfire(fire_root)

	for i in 3:
		var log_node := SCENE_LOG.instantiate()
		log_node.scale = Vector3.ONE * 1.35
		log_node.position = Vector3(-1.05 + i * 0.18, 0.12 + (i % 2) * 0.14, 0.85)
		log_node.rotation_degrees = Vector3(0, 24.0 + i * 11.0, 0)
		fire_root.add_child(log_node)
		apply_stylized_materials(log_node)
		_fire_logs_visual.append(log_node)

	for b_cfg in [
		{"dir": Vector3(0.0, 1.0, 0.18), "rot": 90.0},
		{"dir": Vector3(0.0, 1.0, -0.18), "rot": 90.0},
	]:
		var bench := SCENE_BENCH.instantiate()
		_props_root.add_child(bench)
		_place_on_planet(bench, b_cfg["dir"], b_cfg["rot"])
		bench.scale = bench.scale * 1.6
		apply_stylized_materials(bench)


func _build_market_and_forge() -> void:
	# Red Market / Bakery Stall
	var market_root := Node3D.new()
	market_root.name = "MarketBakery"
	_props_root.add_child(market_root)
	pantry_pos = _place_on_planet(market_root, Vector3(0.38, 0.91, -0.18), 0.0)

	var stall_r := SCENE_STALL_RED.instantiate()
	stall_r.scale = Vector3.ONE * 1.75
	stall_r.rotation_degrees.y = -90.0
	market_root.add_child(stall_r)
	apply_stylized_materials(stall_r)

	var chest := SCENE_CHEST.instantiate()
	chest.scale = Vector3.ONE * 2.2
	chest.position = Vector3(-0.35, 0.0, 1.05)
	chest.rotation_degrees.y = -35.0
	market_root.add_child(chest)
	apply_stylized_materials(chest)

	var barrel_m := SCENE_BARREL.instantiate()
	barrel_m.scale = Vector3.ONE * 2.3
	barrel_m.position = Vector3(0.45, 0.0, 1.05)
	market_root.add_child(barrel_m)
	apply_stylized_materials(barrel_m)

	_add_static_box_collider(market_root, Vector3(1.8, 1.4, 1.8), Vector3(0.0, 0.7, 0.0))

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
		apply_stylized_materials(dish)
		_pantry_food_visuals.append(dish)

	# Green Smithy / Forge
	var forge_root := Node3D.new()
	forge_root.name = "VillageForge"
	_props_root.add_child(forge_root)
	forge_pos = _place_on_planet(forge_root, Vector3(0.38, 0.91, 0.20), 0.0)

	var stall_g := SCENE_STALL_GREEN.instantiate()
	stall_g.scale = Vector3.ONE * 1.75
	stall_g.rotation_degrees.y = -90.0
	forge_root.add_child(stall_g)
	apply_stylized_materials(stall_g)

	var anvil := SCENE_ANVIL.instantiate()
	anvil.scale = Vector3.ONE * 2.7
	anvil.position = Vector3(-1.15, 0.0, 0.0)
	anvil.rotation_degrees.y = -90.0
	forge_root.add_child(anvil)
	apply_stylized_materials(anvil)

	var barrel_f := SCENE_BARREL.instantiate()
	barrel_f.scale = Vector3.ONE * 2.4
	barrel_f.position = Vector3(0.15, 0.0, 1.1)
	forge_root.add_child(barrel_f)
	apply_stylized_materials(barrel_f)

	var cart := SCENE_CART.instantiate()
	cart.scale = Vector3.ONE * 1.35
	cart.position = Vector3(0.25, 0.0, -1.35)
	cart.rotation_degrees.y = 25.0
	forge_root.add_child(cart)
	apply_stylized_materials(cart)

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
	for c_idx in 2:
		var dir := Vector3(-0.41, 0.89, -0.20 if c_idx == 0 else 0.20)
		_spawn_cottage("Cottage_%d" % c_idx, dir)

	var porch_dirs := [
		Vector3(-0.27, 0.94, -0.25),
		Vector3(-0.27, 0.94, -0.14),
		Vector3(-0.27, 0.94, 0.14),
		Vector3(-0.27, 0.94, 0.25),
	]
	for idx in porch_dirs.size():
		var slot_root := Node3D.new()
		slot_root.name = "BedSlot_%d" % idx
		_props_root.add_child(slot_root)
		var pos := _place_on_planet(slot_root, porch_dirs[idx], 90.0)

		var bed := SCENE_BEDROLL.instantiate()
		bed.scale = Vector3.ONE * 2.15
		slot_root.add_child(bed)
		apply_stylized_materials(bed)

		bed_slots.append({
			"id": idx,
			"position": pos,
			"claimed_by": null,
		})


func _spawn_cottage(c_name: String, dir: Vector3) -> void:
	var root := Node3D.new()
	root.name = c_name
	_props_root.add_child(root)
	_place_on_planet(root, dir, 0.0)

	var s := 1.58
	var house := Node3D.new()
	house.scale = Vector3.ONE * s
	root.add_child(house)

	for z_off: float in [-0.5, 0.5]:
		var is_north: bool = z_off < 0.0
		var front_wall := (SCENE_WALL_DOOR if is_north else SCENE_WALL_WIN).instantiate()
		front_wall.position = Vector3(0.0, 0.0, z_off)
		house.add_child(front_wall)

		var back_wall := SCENE_WALL_CROSS.instantiate()
		back_wall.position = Vector3(0.0, 0.0, z_off)
		back_wall.rotation_degrees.y = 180.0
		house.add_child(back_wall)

	var roof := SCENE_ROOF_END.instantiate()
	roof.position = Vector3(0.0, 1.0, 0.0)
	roof.scale = Vector3(1.02, 1.15, 1.82)
	house.add_child(roof)

	var north_end := SCENE_WALL_WIN.instantiate()
	north_end.position = Vector3(0.0, 0.0, -0.5)
	north_end.rotation_degrees.y = 90.0
	house.add_child(north_end)

	var south_end := SCENE_WALL_WIN.instantiate()
	south_end.position = Vector3(0.0, 0.0, 0.5)
	south_end.rotation_degrees.y = -90.0
	house.add_child(south_end)

	var chimney := SCENE_CHIMNEY.instantiate()
	chimney.position = Vector3(-0.42, 1.15, -0.45)
	house.add_child(chimney)

	apply_stylized_materials(house)
	VfxFactory.create_chimney_smoke(root, Vector3(-0.35 * s, 2.25 * s, -0.45 * s))

	var glow_mat := ShaderMaterial.new()
	glow_mat.shader = SHADER_PROP
	glow_mat.set_shader_parameter("albedo_color", Color(1.0, 0.78, 0.40))
	glow_mat.set_shader_parameter("emission_color", Color(1.0, 0.68, 0.25))
	glow_mat.set_shader_parameter("emission_energy", 0.22)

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
		{"dir": Vector3(-0.20, 0.85, -0.52), "scene": SCENE_TREE_OAK, "scale": 2.9, "harvest": true},
		{"dir": Vector3(0.12, 0.84, -0.54), "scene": SCENE_TREE_PINE, "scale": 3.1, "harvest": true},
		{"dir": Vector3(0.40, 0.80, -0.46), "scene": SCENE_TREE_DET, "scale": 2.8, "harvest": true},
		{"dir": Vector3(0.56, 0.80, -0.22), "scene": SCENE_TREE_OAK, "scale": 3.0, "harvest": true},
		{"dir": Vector3(0.58, 0.82, 0.04), "scene": SCENE_TREE_PINE, "scale": 3.2, "harvest": true},
	]
	for idx in tree_defs.size():
		var td: Dictionary = tree_defs[idx]
		var holder := Node3D.new()
		holder.name = "Tree_%d" % idx
		_props_root.add_child(holder)
		var pos := _place_on_planet(holder, td["dir"], randf_range(0.0, 360.0))

		var tree_inst: Node3D = td["scene"].instantiate()
		var base_s := Vector3.ONE * float(td["scale"])
		tree_inst.scale = base_s
		holder.add_child(tree_inst)
		_apply_foliage_wind(tree_inst, idx)
		_add_static_cylinder_collider(holder, 0.42, 2.2)

		var stump := SCENE_STUMP.instantiate()
		stump.scale = Vector3.ONE * 2.2
		stump.visible = false
		holder.add_child(stump)
		apply_stylized_materials(stump, Color(0.50, 0.34, 0.22))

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

	var bush_dirs := [
		Vector3(0.42, 0.83, 0.37),
		Vector3(0.54, 0.76, 0.38),
		Vector3(0.32, 0.83, 0.47),
		Vector3(0.18, 0.84, 0.50),
		Vector3(0.42, 0.76, 0.52),
	]
	for idx in bush_dirs.size():
		var holder := Node3D.new()
		holder.name = "BerryBush_%d" % idx
		_props_root.add_child(holder)
		var bpos := _place_on_planet(holder, bush_dirs[idx], idx * 57.0)

		var bush: Node3D = (SCENE_BUSH if idx % 2 == 0 else SCENE_BUSH_LARGE).instantiate()
		bush.scale = Vector3.ONE * 2.15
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
			apply_stylized_materials(berry)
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


func _build_far_planet_scenery() -> void:
	# Populate the rest of the small planet with scenic pines, oaks, boulders, and flowers
	var cells := planet_terrain.get_cells()
	var placed := 0
	for i in range(0, cells.size(), 11):
		var c: Dictionary = cells[i]
		var d: Vector3 = c["dir"]
		if c["is_water"] or c["blocked"] or d.y > 0.62:
			continue
		var tile: int = c["tile"]
		if tile == PlanetTerrain.Tile.GRASS_TOP:
			var holder := Node3D.new()
			_props_root.add_child(holder)
			_place_on_planet(holder, d, float((i * 47) % 360))
			var sc: PackedScene = SCENE_TREE_PINE if (placed % 3 != 0) else SCENE_TREE_OAK
			var t: Node3D = sc.instantiate()
			t.scale = Vector3.ONE * (2.6 + float(placed % 3) * 0.35)
			holder.add_child(t)
			_apply_foliage_wind(t, placed + 5)
			placed += 1
		elif tile == PlanetTerrain.Tile.ROCK_MOSS or tile == PlanetTerrain.Tile.STONE:
			var r: Node3D = (SCENE_ROCK_L if placed % 2 == 0 else SCENE_ROCK_SA).instantiate()
			_props_root.add_child(r)
			_place_on_planet(r, d, float((i * 71) % 360))
			r.scale = r.scale * 2.0
			apply_stylized_materials(r, Color(0.55, 0.56, 0.58))
			placed += 1


func _build_decorations() -> void:
	var lantern_dirs := [
		Vector3(0.20, 0.96, -0.18),
		Vector3(-0.22, 0.95, -0.18),
		Vector3(-0.22, 0.95, 0.18),
		Vector3(0.20, 0.96, 0.18),
	]
	for idx in lantern_dirs.size():
		var lantern := SCENE_LANTERN.instantiate()
		lantern.name = "Lantern_%d" % idx
		_props_root.add_child(lantern)
		_place_on_planet(lantern, lantern_dirs[idx], idx * 90.0)
		lantern.scale = lantern.scale * 1.45
		apply_stylized_materials(lantern)
		lighting.register_lantern(lantern)

	for dir in [Vector3(-0.42, 0.84, -0.36), Vector3(-0.42, 0.84, 0.36)]:
		var h := SCENE_HEDGE.instantiate()
		_props_root.add_child(h)
		_place_on_planet(h, dir, 0.0)
		h.scale = h.scale * 1.45
		apply_stylized_materials(h)

	for idx in 6:
		var angle := float(idx) * TAU / 6.0 + 0.4
		var dir := Vector3(cos(angle) * 0.46, 0.88, sin(angle) * 0.46)
		if is_water_at_dir(dir):
			continue
		var sc: PackedScene = SCENE_FLOWER_Y if idx % 3 == 0 else (SCENE_FLOWER_R if idx % 3 == 1 else SCENE_MUSHROOM)
		var d: Node3D = sc.instantiate()
		_props_root.add_child(d)
		_place_on_planet(d, dir, idx * 42.0)
		d.scale = d.scale * 1.75
		apply_stylized_materials(d)

	for s_i in [-1, 1]:
		var f := SCENE_FENCE.instantiate()
		_props_root.add_child(f)
		_place_on_planet(f, Vector3(-0.56, 0.82, float(s_i) * 0.20), 90.0)
		f.scale = f.scale * 1.5
		apply_stylized_materials(f)


func _build_orbiting_clouds() -> void:
	_cloud_ring = Node3D.new()
	_cloud_ring.name = "OrbitingClouds"
	add_child(_cloud_ring)

	var cloud_mat := ShaderMaterial.new()
	cloud_mat.shader = SHADER_CLOUDS
	lighting.register_cloud_material(cloud_mat)

	var puff_mesh := SphereMesh.new()
	puff_mesh.radius = 0.85
	puff_mesh.height = 1.15
	puff_mesh.radial_segments = 12
	puff_mesh.rings = 8

	for i in 8:
		var ang := float(i) * TAU / 8.0
		var lat := sin(float(i) * 1.7) * 0.42
		var dir := Vector3(cos(ang) * cos(lat), sin(lat) + 0.25, sin(ang) * cos(lat)).normalized()
		var cloud := Node3D.new()
		cloud.position = dir * 15.2
		cloud.basis = get_surface_basis(dir, float(i) * 0.9)
		_cloud_ring.add_child(cloud)

		for puff_off in [Vector3(0, 0, 0), Vector3(0.85, -0.1, 0.2), Vector3(-0.8, -0.12, -0.15)]:
			var m := MeshInstance3D.new()
			m.mesh = puff_mesh
			m.position = puff_off
			m.scale = Vector3(1.15, 0.65, 0.95) if puff_off == Vector3.ZERO else Vector3(0.82, 0.55, 0.78)
			m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			m.material_override = cloud_mat
			cloud.add_child(m)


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


func apply_stylized_materials(root: Node3D, rock_override: Color = Color(-1, -1, -1)) -> void:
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
						var col := sm.albedo_color
						if rock_override.r >= 0.0 and sm.albedo_texture == null:
							if col.b > col.r + 0.12:
								col = Color(0.30, 0.46, 0.22)
							else:
								col = rock_override
						var smat := ShaderMaterial.new()
						smat.shader = SHADER_PROP
						smat.set_shader_parameter("albedo_color", col)
						if sm.albedo_texture != null:
							smat.set_shader_parameter("use_texture", true)
							smat.set_shader_parameter("albedo_tex", sm.albedo_texture)
						mi.set_surface_override_material(surf_idx, smat)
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
			var up: Vector3 = t["position"].normalized()
			VfxFactory.spawn_burst(_vfx_root, t["position"] + up * 0.8, "chop")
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
			var up: Vector3 = b["position"].normalized()
			VfxFactory.spawn_burst(_vfx_root, b["position"] + up * 0.5, "forage")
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
	return {"label": "Drop on Planet", "target": "ground"}
