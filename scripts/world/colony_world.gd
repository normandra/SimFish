class_name ColonyWorld
extends Node3D
## Living spherical planet world: primitive-to-Iron-Age construction, TechTree, ecological forests, and geological mines.

signal colony_stats_changed
signal villager_spawn_requested(spawn_dir: Vector3, role: String)
signal child_born_requested(parent_a: Node, parent_b: Node)
signal npc_died(npc: Node, cairn: Node)
signal world_history_updated

const SHADER_FOLIAGE := preload("res://shaders/foliage_wind.gdshader")
const SHADER_PROP := preload("res://shaders/stylized_prop.gdshader")
const SHADER_CLOUDS := preload("res://shaders/stylized_clouds.gdshader")
const WorldGenConfigScript := preload("res://scripts/sim/world_gen_config.gd")

const SCENE_CAMPFIRE := preload("res://assets/kenney/survival-kit/campfire-pit.glb")
const SCENE_CAMPFIRE_STAND := preload("res://assets/kenney/survival-kit/campfire-stand.glb")
const SCENE_WORKBENCH := preload("res://assets/kenney/survival-kit/workbench.glb")
const SCENE_ANVIL := preload("res://assets/kenney/survival-kit/workbench-anvil.glb")
const SCENE_CHEST := preload("res://assets/kenney/survival-kit/chest.glb")
const SCENE_BARREL := preload("res://assets/kenney/survival-kit/barrel.glb")
const SCENE_BEDROLL := preload("res://assets/kenney/survival-kit/bedroll.glb")
const SCENE_LOG := preload("res://assets/kenney/survival-kit/tree-log-small.glb")
const SCENE_RES_WOOD := preload("res://assets/kenney/survival-kit/resource-wood.glb")
const SCENE_RES_STONE := preload("res://assets/kenney/survival-kit/resource-stone.glb")
const SCENE_TENT_HALF := preload("res://assets/kenney/survival-kit/tent-canvas-half.glb")
const SCENE_TENT := preload("res://assets/kenney/survival-kit/tent.glb")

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
const MAX_TREES: int = 64
const MAX_FARM_PLOTS: int = 12
const MAX_ANIMALS: int = 16
const MAX_POPULATION: int = 14
const MAX_WORLD_HISTORY: int = 60

const BUILDING_DEFS: Array[Dictionary] = [
	{
		"type": "hearth",
		"name": "Campfire Hearth",
		"req_tech": "fire_making",
		"wood": 2, "stone": 0, "ore": 0,
		"max_count": 1,
		"plots": [Vector3(0.0, 1.0, 0.0)],
		"yaw": 0.0,
		"desc": "Warm firelight & central gathering hearth",
	},
	{
		"type": "stockpile",
		"name": "Camp Stockpile",
		"req_tech": "stone_tools",
		"wood": 2, "stone": 1, "ore": 0,
		"max_count": 1,
		"plots": [Vector3(0.17, 0.98, -0.09)],
		"yaw": -40.0,
		"desc": "Stores food, wood, stone & ore",
	},
	{
		"type": "tent_shelter",
		"name": "Primitive Shelter",
		"req_tech": "stone_tools",
		"wood": 2, "stone": 1, "ore": 0,
		"max_count": 2,
		"plots": [Vector3(-0.23, 0.94, -0.23), Vector3(-0.23, 0.94, 0.23)],
		"yaw": 90.0,
		"desc": "Adds camp beds & attracts a villager",
	},
	{
		"type": "cottage",
		"name": "Timber Cottage",
		"req_tech": "timber_framing",
		"wood": 4, "stone": 2, "ore": 0,
		"max_count": 2,
		"plots": [Vector3(-0.27, 0.95, -0.14), Vector3(-0.27, 0.95, 0.14)],
		"yaw": 0.0,
		"desc": "Warm dwelling, hearth windows & villager",
	},
	{
		"type": "bakery",
		"name": "Market Bakery",
		"req_tech": "hearth_baking",
		"wood": 4, "stone": 2, "ore": 0,
		"max_count": 1,
		"plots": [Vector3(0.25, 0.96, -0.12)],
		"yaw": 0.0,
		"desc": "Bakes bread & expands food pantry",
	},
	{
		"type": "forge",
		"name": "Village Forge",
		"req_tech": "metallurgy",
		"wood": 3, "stone": 3, "ore": 2,
		"max_count": 1,
		"plots": [Vector3(0.25, 0.96, 0.14)],
		"yaw": 0.0,
		"desc": "Smelts iron & speeds all tools",
	},
]

var planet_terrain: PlanetTerrain
var lighting: VillageLighting
var weather: WeatherSystem
var tech_tree: TechTree = TechTree.new()
var npcs: Array = []

var campfire_pos: Vector3 = Vector3.ZERO
var campfire_fuel: float = 0.0
var research_pos: Vector3 = Vector3.ZERO
var stockpile_pos: Vector3 = Vector3.ZERO
var pantry_pos: Vector3 = Vector3.ZERO
var forge_pos: Vector3 = Vector3.ZERO

var food_stock: int = 0
var wood_stock: int = 0
var stone_stock: int = 0
var ore_stock: int = 0

var bed_slots: Array[Dictionary] = []
var trees: Array[TreeEntity] = []
var bushes: Array[BushEntity] = []
var farm_plots: Array[FarmPlotEntity] = []
var fish_schools: Array[FishSchool] = []
var vehicles: Array[VehicleEntity] = []
var animals: Array[AnimalAgent] = []
var mine_nodes: Array[MineNode] = []
var buildings: Array[BuildingEntity] = []
var cairns: Array[CairnEntity] = []

var _pantry_food_visuals: Array[Node3D] = []
var _props_root: Node3D
var _vfx_root: Node3D
var _cloud_ring: Node3D
var _fire_logs_visual: Array[Node3D] = []
var _grass_mm: MultiMeshInstance3D = null
var _grass_cell_ids: PackedInt32Array = PackedInt32Array()
var _pebble_mm: MultiMeshInstance3D = null
var _pebble_cell_ids: PackedInt32Array = PackedInt32Array()

var _next_tree_id: int = 0
var _next_farm_id: int = 0
var _next_fish_id: int = 0
var _next_vehicle_id: int = 0
var _next_animal_id: int = 0
var world_history: Array[Dictionary] = []
var world_history_version: int = 0
var _next_person_id: int = 1
var lineage_records: Dictionary = {} # person_id: int -> Dictionary
var lineage_order: Array[int] = []
var lineage_version: int = 0
var gen_config: WorldGenConfigScript = null
var _suppress_era_recruits: bool = false


func set_gen_config(cfg: WorldGenConfigScript) -> void:
	gen_config = cfg


func get_planet_radius() -> float:
	if planet_terrain != null:
		return planet_terrain.base_radius
	return gen_config.get_planet_radius() if gen_config != null else PlanetTerrain.BASE_RADIUS


func get_water_radius() -> float:
	if planet_terrain != null:
		return planet_terrain.water_radius
	return gen_config.get_water_radius() if gen_config != null else PlanetTerrain.WATER_RADIUS


func _ready() -> void:
	if gen_config == null:
		gen_config = WorldGenConfigScript.create_default()

	planet_terrain = PlanetTerrain.new()
	planet_terrain.configure(gen_config)
	add_child(planet_terrain)

	_props_root = Node3D.new()
	_props_root.name = "Props"
	add_child(_props_root)

	_vfx_root = Node3D.new()
	_vfx_root.name = "VfxLayer"
	add_child(_vfx_root)

	lighting = VillageLighting.new()
	lighting.name = "VillageLighting"
	lighting.set_planet_radius(get_planet_radius())
	add_child(lighting)
	lighting.bind_fireflies(_vfx_root, get_planet_radius())
	lighting.bind_ambient_motes(_vfx_root, get_planet_radius())

	weather = WeatherSystem.new()
	weather.name = "WeatherSystem"
	add_child(weather)
	weather.setup_weather(planet_terrain, gen_config.wetness)

	tech_tree.tech_unlocked.connect(_on_tech_unlocked)

	_init_wild_clearing()
	_build_ecological_forest_and_berries()
	_build_geological_mines()
	_build_aquatic_fish_schools()
	_build_wildlife_animals()
	_build_far_planet_scenery()
	_build_decorations()
	_build_instanced_ground_details()
	_build_orbiting_clouds()


func get_timestamp() -> String:
	if lighting != null:
		return lighting.get_timestamp_string()
	return "D1 15:21"


func record_world_event(category: String, summary: String, subject: Node = null) -> void:
	world_history.append({
		"time": get_timestamp(),
		"category": category,
		"text": summary,
		"subject_ref": weakref(subject) if subject != null else null,
	})
	while world_history.size() > MAX_WORLD_HISTORY:
		world_history.remove_at(0)
	world_history_version += 1
	world_history_updated.emit()


func get_world_history(limit: int = 30) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var stop_idx := maxi(0, world_history.size() - limit)
	for i in range(world_history.size() - 1, stop_idx - 1, -1):
		out.append(world_history[i])
	return out


func register_person(npc: Node, parent_a: Node = null, parent_b: Node = null) -> int:
	if npc == null:
		return 0
	var pid: int = _next_person_id
	_next_person_id += 1
	if "person_id" in npc:
		npc.person_id = pid

	var p_ids: Array[int] = []
	var gen := 0
	for p_node in [parent_a, parent_b]:
		if p_node != null and is_instance_valid(p_node) and ("person_id" in p_node):
			var p_pid: int = int(p_node.person_id)
			if p_pid > 0 and lineage_records.has(p_pid) and not p_ids.has(p_pid):
				p_ids.append(p_pid)
				var prec: Dictionary = lineage_records[p_pid]
				gen = maxi(gen, int(prec.get("generation", 0)) + 1)
	if "generation" in npc:
		npc.generation = gen

	var empty_partners: Array[int] = []
	var empty_children: Array[int] = []
	lineage_records[pid] = {
		"id": pid,
		"name": str(npc.npc_name),
		"generation": gen,
		"parent_ids": p_ids,
		"partner_ids": empty_partners,
		"child_ids": empty_children,
		"alive": true,
		"is_child": bool(npc.is_child) if ("is_child" in npc) else false,
		"cause_of_death": "",
		"npc_ref": weakref(npc),
		"cairn_ref": null,
	}
	lineage_order.append(pid)

	for p_pid in p_ids:
		var prec: Dictionary = lineage_records[p_pid]
		var children_arr: Array[int] = prec["child_ids"]
		if not children_arr.has(pid):
			children_arr.append(pid)

	if p_ids.size() == 2:
		var a_id: int = p_ids[0]
		var b_id: int = p_ids[1]
		var rec_a: Dictionary = lineage_records[a_id]
		var rec_b: Dictionary = lineage_records[b_id]
		var partners_a: Array[int] = rec_a["partner_ids"]
		var partners_b: Array[int] = rec_b["partner_ids"]
		if not partners_a.has(b_id):
			partners_a.append(b_id)
		if not partners_b.has(a_id):
			partners_b.append(a_id)

	lineage_version += 1
	return pid


func mark_person_deceased(npc: Node, cause: String, cairn: Node = null) -> void:
	if npc == null or not ("person_id" in npc):
		return
	var pid: int = int(npc.person_id)
	if not lineage_records.has(pid):
		return
	var rec: Dictionary = lineage_records[pid]
	rec["alive"] = false
	rec["is_child"] = false
	rec["cause_of_death"] = cause
	rec["npc_ref"] = null
	rec["cairn_ref"] = weakref(cairn) if cairn != null else null
	lineage_version += 1


func get_person_entity(pid: int) -> Node3D:
	if not lineage_records.has(pid):
		return null
	var rec: Dictionary = lineage_records[pid]
	var nref: Variant = rec.get("npc_ref", null)
	if nref is WeakRef:
		var nobj: Variant = (nref as WeakRef).get_ref()
		if nobj != null and is_instance_valid(nobj) and nobj is Node3D:
			return nobj as Node3D
	var cref: Variant = rec.get("cairn_ref", null)
	if cref is WeakRef:
		var cobj: Variant = (cref as WeakRef).get_ref()
		if cobj != null and is_instance_valid(cobj) and cobj is Node3D:
			return cobj as Node3D
	return null


func get_surface_point(dir: Vector3) -> Vector3:
	if planet_terrain != null:
		return planet_terrain.get_surface_point(dir)
	return dir.normalized() * get_planet_radius()


func get_surface_radius(dir: Vector3) -> float:
	if planet_terrain != null:
		return planet_terrain.get_surface_radius(dir)
	return get_planet_radius()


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


func find_water_path(from_pos: Vector3, to_pos: Vector3) -> PackedVector3Array:
	if planet_terrain != null:
		return planet_terrain.find_water_path(from_pos, to_pos)
	return PackedVector3Array()


func _set_cast_shadow_recursive(root_node: Node, mode: GeometryInstance3D.ShadowCastingSetting) -> void:
	var stack: Array[Node] = [root_node]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is MeshInstance3D:
			(n as MeshInstance3D).cast_shadow = mode
		for c in n.get_children():
			stack.push_back(c)


func _place_on_planet(node: Node3D, dir: Vector3, yaw_deg: float = 0.0) -> Vector3:
	var n := dir.normalized()
	var pt := get_surface_point(n)
	node.position = pt
	node.basis = get_surface_basis(n, deg_to_rad(yaw_deg))
	return pt


func get_weather_at(world_pos: Vector3) -> Dictionary:
	if weather != null:
		return weather.get_weather_at(world_pos)
	return {"kind": "Clear", "rain_intensity": 0.0, "wind": 0.15}


func get_biome_at(world_pos: Vector3) -> String:
	if planet_terrain != null:
		return planet_terrain.get_biome_name(planet_terrain.get_biome_at_dir(world_pos))
	return "Temperate Grass"


func step(delta: float, sim_scale: float) -> void:
	lighting.time_scale = sim_scale
	lighting.set_campfire_fuel(campfire_fuel)
	lighting.step(delta)

	if sim_scale <= 0.0:
		return

	var sim_dt := delta * sim_scale
	if weather != null:
		weather.step(sim_dt, planet_terrain, lighting.get_sun_direction())
	if is_instance_valid(_cloud_ring):
		_cloud_ring.rotate_y(0.036 * sim_dt)

	if campfire_fuel > 0.0:
		campfire_fuel = maxf(0.0, campfire_fuel - 0.50 * sim_dt)
		_sync_campfire_logs()

	var growth_mult := 1.40 if any_npc_knows("silviculture") else 1.0
	var tree_snapshot := trees.duplicate()
	for t in tree_snapshot:
		if is_instance_valid(t):
			t.step_ecology(sim_dt, self, growth_mult)

	var bush_snapshot := bushes.duplicate()
	for b in bush_snapshot:
		if is_instance_valid(b):
			b.step_ecology(sim_dt, growth_mult, self)

	for fp in farm_plots:
		if is_instance_valid(fp):
			fp.step_ecology(sim_dt, self, growth_mult)

	for fs in fish_schools:
		if is_instance_valid(fs):
			fs.step_ecology(sim_dt, self)

	var anim_snap := animals.duplicate()
	for a in anim_snap:
		if is_instance_valid(a):
			a.step(delta, sim_scale)

	for v in vehicles:
		if is_instance_valid(v):
			v.sync_to_driver(self)

	for bld in buildings:
		if is_instance_valid(bld) and bld.state == BuildingEntity.State.COMPLETED:
			bld.age_days += sim_dt * 0.5


func _on_tech_unlocked(_tech_id: String, _tech_data: Dictionary) -> void:
	colony_stats_changed.emit()


# --- Untouched Dawn Era Clearing ---

func _init_wild_clearing() -> void:
	# Zero pre-built structures, zero tools, zero fire, zero electricity
	campfire_pos = get_surface_point(Vector3.UP)
	research_pos = get_surface_point(Vector3(0.02, 0.99, -0.11))
	stockpile_pos = get_surface_point(Vector3(0.17, 0.98, -0.09))
	pantry_pos = stockpile_pos
	forge_pos = stockpile_pos


func has_food_storage() -> bool:
	return is_building_completed("stockpile") or is_building_completed("bakery")


func _spawn_bedrolls_near(base_dir: Vector3, count: int) -> void:
	var n := base_dir.normalized()
	var b := get_surface_basis(n)
	for i in count:
		if bed_slots.size() >= 6:
			return
		var idx := bed_slots.size()
		var off := (b.x * (0.95 if i == 0 else 1.25)) + (b.z * (-0.45 if i == 0 else 0.45))
		var slot_dir := (n * get_planet_radius() + off).normalized()
		var slot_root := Node3D.new()
		slot_root.name = "BedSlot_%d" % idx
		_props_root.add_child(slot_root)
		var pos := _place_on_planet(slot_root, slot_dir, 90.0)
		var bed := SCENE_BEDROLL.instantiate()
		bed.scale = Vector3.ONE * 2.15
		slot_root.add_child(bed)
		apply_stylized_materials(bed)
		bed_slots.append({"id": idx, "position": pos, "claimed_by": null})


# --- Building Catalog & Multi-Stage Construction ---

func get_building_def(building_type: String) -> Dictionary:
	for bd in BUILDING_DEFS:
		if bd["type"] == building_type:
			return bd
	return {}


func count_buildings_of_type(building_type: String) -> int:
	var n := 0
	for b in buildings:
		if is_instance_valid(b) and b.building_type == building_type:
			n += 1
	return n


func is_building_completed(building_type: String) -> bool:
	for b in buildings:
		if is_instance_valid(b) and b.building_type == building_type and b.state == BuildingEntity.State.COMPLETED:
			return true
	return false


func get_active_construction_site() -> BuildingEntity:
	for b in buildings:
		if is_instance_valid(b) and b.state == BuildingEntity.State.UNDER_CONSTRUCTION:
			return b
	return null


func count_npcs_knowing(tech_id: String) -> int:
	var n := 0
	for npc in npcs:
		if is_instance_valid(npc) and npc.has_method("knows_tech") and npc.knows_tech(tech_id):
			n += 1
	return n


func any_npc_knows(tech_id: String) -> bool:
	return count_npcs_knowing(tech_id) > 0


func get_highest_era_name() -> String:
	var best_rank := 0
	var best_era := "Dawn Era"
	var ranks := {"Dawn Era": 0, "Fire Age": 1, "Stone Age": 2, "Timber Age": 3, "Iron Age": 4}
	for npc in npcs:
		if is_instance_valid(npc) and npc.get("knowledge") != null:
			var era: String = npc.knowledge.get_era_name()
			var r: int = int(ranks.get(era, 0))
			if r > best_rank:
				best_rank = r
				best_era = era
	return best_era


func get_highest_progress_for(tech_id: String) -> float:
	var best := 0.0
	for npc in npcs:
		if is_instance_valid(npc) and npc.get("knowledge") != null:
			best = maxf(best, float(npc.knowledge.progress.get(tech_id, 0.0)))
	return best


func find_study_object_for(npc: Node, study_kind: String) -> Node3D:
	if npc == null or not is_instance_valid(npc):
		return null
	var anchor: Vector3 = npc.home_pos if npc.home_pos != Vector3.ZERO else npc.global_position
	var best: Node3D = null
	var best_d := INF

	if study_kind == "tree" or study_kind == "bush_or_tree":
		for t in trees:
			if is_instance_valid(t) and t.stage != TreeEntity.Stage.STUMP:
				var d := anchor.distance_squared_to(t.global_position)
				if d < best_d:
					best_d = d
					best = t
	if study_kind == "bush_or_tree" or study_kind == "hearth_or_bush":
		for b in bushes:
			if is_instance_valid(b):
				var d := anchor.distance_squared_to(b.global_position)
				if d < best_d:
					best_d = d
					best = b
	if study_kind == "hearth_or_bush":
		for bld in buildings:
			if is_instance_valid(bld) and bld.building_type == "hearth" and bld.state == BuildingEntity.State.COMPLETED:
				var d := anchor.distance_squared_to(bld.global_position)
				if d < best_d:
					best_d = d
					best = bld
	if study_kind == "stone_mine" or study_kind == "ore_mine":
		for mn in mine_nodes:
			if not is_instance_valid(mn) or mn.remaining <= 0:
				continue
			if study_kind == "stone_mine" and mn.kind != MineNode.Kind.STONE:
				continue
			if study_kind == "ore_mine" and mn.kind == MineNode.Kind.STONE:
				continue
			var d := anchor.distance_squared_to(mn.global_position)
			if d < best_d:
				best_d = d
				best = mn
		if best == null:
			for mn2 in mine_nodes:
				if is_instance_valid(mn2) and mn2.remaining > 0:
					var d2 := anchor.distance_squared_to(mn2.global_position)
					if d2 < best_d:
						best_d = d2
						best = mn2
	if study_kind == "fish_school":
		for fs in fish_schools:
			if is_instance_valid(fs) and fs.stock > 0:
				var d := anchor.distance_squared_to(fs.global_position)
				if d < best_d:
					best_d = d
					best = fs
	return best


func can_queue_building(building_type: String, actor: Node = null) -> bool:
	var bd := get_building_def(building_type)
	if bd.is_empty():
		return false
	var req: String = bd["req_tech"]
	if not req.is_empty():
		if actor != null and is_instance_valid(actor) and actor.has_method("knows_tech"):
			if not actor.knows_tech(req):
				return false
		elif not any_npc_knows(req) and not tech_tree.is_unlocked(req):
			return false
	return count_buildings_of_type(building_type) < int(bd["max_count"])


func pick_next_npc_building_type(actor: Node = null) -> String:
	if get_active_construction_site() != null:
		return ""
	for b_type in ["hearth", "stockpile", "tent_shelter", "cottage", "bakery", "forge"]:
		if can_queue_building(b_type, actor):
			return b_type
	return ""


func get_next_plot_pos(building_type: String) -> Vector3:
	var bd := get_building_def(building_type)
	if bd.is_empty():
		return campfire_pos
	var existing_cnt := count_buildings_of_type(building_type)
	var plots: Array = bd["plots"]
	var plot_dir: Vector3 = (plots[existing_cnt % plots.size()] as Vector3).normalized()
	return get_surface_point(plot_dir)


func queue_building(building_type: String, actor_name: String = "") -> BuildingEntity:
	if not can_queue_building(building_type):
		return null
	var bd := get_building_def(building_type)
	var existing_cnt := count_buildings_of_type(building_type)
	var plots: Array = bd["plots"]
	var plot_dir: Vector3 = (plots[existing_cnt % plots.size()] as Vector3).normalized()
	return _spawn_building_site(building_type, bd, existing_cnt, plot_dir, actor_name)


func queue_building_at_camp(building_type: String, camp_pos: Vector3, actor_name: String = "") -> BuildingEntity:
	if not can_queue_building(building_type):
		return null
	var bd := get_building_def(building_type)
	var existing_cnt := count_buildings_of_type(building_type)
	var center := camp_pos.normalized() if camp_pos.length_squared() > 0.01 else Vector3.UP
	var b := get_surface_basis(center)
	var angle := float(existing_cnt) * 1.45 + 0.5
	var offset := (b.x * cos(angle) + b.z * sin(angle)) * (2.6 if building_type != "hearth" else 0.2)
	var plot_dir := (get_surface_point(center) + offset).normalized()
	return _spawn_building_site(building_type, bd, existing_cnt, plot_dir, actor_name)


func _spawn_building_site(building_type: String, bd: Dictionary, existing_cnt: int, plot_dir: Vector3, actor_name: String) -> BuildingEntity:
	var yaw := float(bd["yaw"])

	var site := BuildingEntity.new()
	site.name = "%s_%d" % [building_type.capitalize(), existing_cnt]
	_props_root.add_child(site)
	_place_on_planet(site, plot_dir, yaw)
	site.setup_building(
		"%s_%d" % [building_type, existing_cnt],
		building_type,
		bd["name"],
		BuildingEntity.State.UNDER_CONSTRUCTION,
		int(bd["wood"]),
		int(bd["stone"]),
		int(bd["ore"]),
		plot_dir,
		yaw,
		self,
		2.6
	)
	if not actor_name.is_empty():
		site.history.clear()
		site.record_history("Site staked by %s" % actor_name, self)
	buildings.append(site)
	colony_stats_changed.emit()
	return site


func complete_building(site: BuildingEntity, actor_name: String = "") -> void:
	if not is_instance_valid(site):
		return
	site.state = BuildingEntity.State.COMPLETED
	site.build_progress = 100.0
	site._sync_state_visuals()
	if not actor_name.is_empty():
		site.record_history("Completed by %s" % actor_name, self)
		record_world_event("build", "%s built %s" % [actor_name, site.display_name], site)
	else:
		site.record_history("Construction completed", self)
		record_world_event("build", "%s completed" % site.display_name, site)

	match site.building_type:
		"hearth":
			campfire_pos = site.global_position
			var pit := SCENE_CAMPFIRE.instantiate()
			pit.name = "CampfirePit"
			pit.scale = Vector3.ONE * 2.8
			site.completed_root.add_child(pit)
			apply_stylized_materials(pit)
			_set_cast_shadow_recursive(pit, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)

			var stand := SCENE_CAMPFIRE_STAND.instantiate()
			stand.name = "CampfireStand"
			stand.scale = Vector3.ONE * 2.5
			stand.rotation_degrees.y = 35.0
			site.completed_root.add_child(stand)
			apply_stylized_materials(stand)
			_set_cast_shadow_recursive(stand, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)

			for i in 3:
				var log_node := SCENE_LOG.instantiate()
				log_node.scale = Vector3.ONE * 1.35
				log_node.position = Vector3(-1.05 + i * 0.18, 0.12 + (i % 2) * 0.14, 0.85)
				log_node.rotation_degrees = Vector3(0, 24.0 + i * 11.0, 0)
				site.completed_root.add_child(log_node)
				apply_stylized_materials(log_node)
				_fire_logs_visual.append(log_node)

			_add_static_cylinder_collider(site, 0.65, 0.8)
			lighting.bind_campfire(site)
			campfire_fuel = 65.0
			_sync_campfire_logs()
		"tent_shelter":
			var is_first := count_buildings_of_type("tent_shelter") <= 1
			var tent_m := (SCENE_TENT_HALF if is_first else SCENE_TENT).instantiate()
			tent_m.scale = Vector3.ONE * 2.35
			site.completed_root.add_child(tent_m)
			apply_stylized_materials(tent_m)
			_add_static_box_collider(site, Vector3(1.6, 1.5, 1.6), Vector3(0.0, 0.75, 0.0))
			_spawn_bedrolls_near(site.plot_dir, 2)
			if not _suppress_era_recruits and npcs.size() < MAX_POPULATION:
				villager_spawn_requested.emit(site.plot_dir, "Miner")
		"stockpile":
			stockpile_pos = site.global_position
			if not is_building_completed("bakery"):
				pantry_pos = stockpile_pos
			var wb := SCENE_CHEST.instantiate()
			wb.scale = Vector3.ONE * 2.4
			site.completed_root.add_child(wb)
			apply_stylized_materials(wb)
			var wood_p := SCENE_RES_WOOD.instantiate()
			wood_p.position = Vector3(0.70, 0.0, 0.25)
			wood_p.scale = Vector3.ONE * 1.4
			site.completed_root.add_child(wood_p)
			apply_stylized_materials(wood_p)
			var b1 := SCENE_BARREL.instantiate()
			b1.position = Vector3(-0.65, 0.0, 0.20)
			b1.scale = Vector3.ONE * 2.1
			site.completed_root.add_child(b1)
			apply_stylized_materials(b1)
			for dv in _pantry_food_visuals:
				if is_instance_valid(dv):
					dv.queue_free()
			_pantry_food_visuals.clear()
			for i in 5:
				var dish := FOOD_SCENES[i % FOOD_SCENES.size()].instantiate()
				dish.scale = Vector3.ONE * 1.25
				dish.position = Vector3(-0.65 + float(i) * 0.16, 0.72 if i < 2 else 0.56, 0.20)
				site.completed_root.add_child(dish)
				apply_stylized_materials(dish)
				_pantry_food_visuals.append(dish)
			_sync_pantry_visuals()
			_add_static_box_collider(site, Vector3(1.8, 1.3, 1.6), Vector3(0.0, 0.65, 0.0))
		"cottage":
			_populate_cottage_visuals(site)
			_spawn_bedrolls_near(site.plot_dir, 2)
			if not _suppress_era_recruits and npcs.size() < MAX_POPULATION:
				villager_spawn_requested.emit(site.plot_dir, "Tinkerer")
		"bakery":
			_populate_bakery_visuals(site)
		"forge":
			_populate_forge_visuals(site)

	site.completed_root.scale = Vector3.ONE * 0.25
	var tw := create_tween()
	tw.tween_property(site.completed_root, "scale", Vector3.ONE, 0.55).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	var up := site.global_position.normalized()
	VfxFactory.spawn_burst(_vfx_root, site.global_position + up * 1.2, "social")
	colony_stats_changed.emit()


func _populate_cottage_visuals(site: BuildingEntity) -> void:
	var s := 1.58
	var house := Node3D.new()
	house.scale = Vector3.ONE * s
	site.completed_root.add_child(house)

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
	VfxFactory.create_chimney_smoke(site.completed_root, Vector3(-0.35 * s, 2.25 * s, -0.45 * s))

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
	site.completed_root.add_child(win_core)

	var porch_light := OmniLight3D.new()
	porch_light.position = Vector3(0.85 * s, 0.85 * s, 0.35 * s)
	porch_light.light_color = Color(1.0, 0.72, 0.35)
	porch_light.light_energy = 0.0
	porch_light.omni_range = 4.8
	porch_light.omni_attenuation = 1.4
	site.completed_root.add_child(porch_light)

	lighting.register_window_glow(glow_mat, porch_light)
	_add_static_box_collider(site, Vector3(1.1 * s, 2.0 * s, 2.1 * s), Vector3(0.0, 1.0 * s, 0.0))


func _populate_bakery_visuals(site: BuildingEntity) -> void:
	pantry_pos = site.global_position
	var stall_r := SCENE_STALL_RED.instantiate()
	stall_r.scale = Vector3.ONE * 1.75
	stall_r.rotation_degrees.y = -90.0
	site.completed_root.add_child(stall_r)
	apply_stylized_materials(stall_r)

	var chest := SCENE_CHEST.instantiate()
	chest.scale = Vector3.ONE * 2.2
	chest.position = Vector3(-0.35, 0.0, 1.05)
	chest.rotation_degrees.y = -35.0
	site.completed_root.add_child(chest)
	apply_stylized_materials(chest)

	var barrel_m := SCENE_BARREL.instantiate()
	barrel_m.scale = Vector3.ONE * 2.3
	barrel_m.position = Vector3(0.45, 0.0, 1.05)
	site.completed_root.add_child(barrel_m)
	apply_stylized_materials(barrel_m)
	_add_static_box_collider(site, Vector3(1.8, 1.4, 1.8), Vector3(0.0, 0.7, 0.0))

	for dv in _pantry_food_visuals:
		if is_instance_valid(dv):
			dv.queue_free()
	_pantry_food_visuals.clear()

	var dish_offsets := [
		Vector3(-0.32, 0.78, -0.25), Vector3(0.05, 0.78, -0.22),
		Vector3(-0.30, 0.78, 0.16), Vector3(0.05, 0.78, 0.20),
		Vector3(-0.12, 0.78, -0.02), Vector3(-0.35, 0.42, 1.05),
		Vector3(0.45, 0.76, 1.05), Vector3(0.22, 0.78, -0.04),
	]
	for i in dish_offsets.size():
		var dish := FOOD_SCENES[i % FOOD_SCENES.size()].instantiate()
		dish.scale = Vector3.ONE * 1.35
		dish.position = dish_offsets[i]
		site.completed_root.add_child(dish)
		apply_stylized_materials(dish)
		_pantry_food_visuals.append(dish)
	_sync_pantry_visuals()


func _populate_forge_visuals(site: BuildingEntity) -> void:
	forge_pos = site.global_position
	var stall_g := SCENE_STALL_GREEN.instantiate()
	stall_g.scale = Vector3.ONE * 1.75
	stall_g.rotation_degrees.y = -90.0
	site.completed_root.add_child(stall_g)
	apply_stylized_materials(stall_g)

	var anvil := SCENE_ANVIL.instantiate()
	anvil.scale = Vector3.ONE * 2.7
	anvil.position = Vector3(-1.15, 0.0, 0.0)
	anvil.rotation_degrees.y = -90.0
	site.completed_root.add_child(anvil)
	apply_stylized_materials(anvil)

	var barrel_f := SCENE_BARREL.instantiate()
	barrel_f.scale = Vector3.ONE * 2.4
	barrel_f.position = Vector3(0.15, 0.0, 1.1)
	site.completed_root.add_child(barrel_f)
	apply_stylized_materials(barrel_f)

	var cart := SCENE_CART.instantiate()
	cart.scale = Vector3.ONE * 1.35
	cart.position = Vector3(0.25, 0.0, -1.35)
	cart.rotation_degrees.y = 25.0
	site.completed_root.add_child(cart)
	apply_stylized_materials(cart)

	var forge_light := OmniLight3D.new()
	forge_light.position = Vector3(-0.7, 0.95, 0.0)
	forge_light.light_color = Color(1.0, 0.54, 0.18)
	forge_light.light_energy = 1.2
	forge_light.omni_range = 5.5
	forge_light.omni_attenuation = 1.4
	site.completed_root.add_child(forge_light)
	lighting.register_forge_light(forge_light)
	_add_static_box_collider(site, Vector3(1.8, 1.4, 1.8), Vector3(0.0, 0.7, 0.0))


# --- Ecological Forest & Seed Dispersal ---

func _spawn_tree(dir: Vector3, species: String, stage: int, generation: int, base_scale: float = 2.7) -> TreeEntity:
	var t := TreeEntity.new()
	t.name = "Tree_%s_%d" % [species, _next_tree_id]
	_props_root.add_child(t)
	_place_on_planet(t, dir, randf_range(0.0, 360.0))
	var cell_info := planet_terrain.get_cell_info(dir)
	t.setup_tree(
		_next_tree_id,
		species,
		stage,
		float(cell_info["fertility"]),
		float(cell_info["moisture"]),
		generation,
		self,
		base_scale
	)
	_next_tree_id += 1
	trees.append(t)
	return t


func _build_ecological_forest_and_berries() -> void:
	var target_trees: int = clampi(gen_config.starting_trees if gen_config != null else 16, 4, 40)
	var forest_defs := [
		{"dir": Vector3(-0.15, 0.91, -0.39), "species": "Oak", "stage": TreeEntity.Stage.MATURE, "scale": 2.85},
		{"dir": Vector3(0.09, 0.90, -0.42), "species": "Pine", "stage": TreeEntity.Stage.ANCIENT, "scale": 3.05},
		{"dir": Vector3(0.30, 0.88, -0.36), "species": "Wildwood", "stage": TreeEntity.Stage.MATURE, "scale": 2.75},
		{"dir": Vector3(0.42, 0.89, -0.16), "species": "Oak", "stage": TreeEntity.Stage.MATURE, "scale": 2.95},
		{"dir": Vector3(0.43, 0.90, 0.03), "species": "Pine", "stage": TreeEntity.Stage.ANCIENT, "scale": 3.10},
		{"dir": Vector3(-0.03, 0.89, -0.45), "species": "Pine", "stage": TreeEntity.Stage.SAPLING, "scale": 2.75},
		{"dir": Vector3(0.22, 0.89, -0.42), "species": "Oak", "stage": TreeEntity.Stage.SAPLING, "scale": 2.80},
		{"dir": Vector3(0.38, 0.87, -0.28), "species": "Wildwood", "stage": TreeEntity.Stage.SEED, "scale": 2.70},
	]
	for fd in forest_defs:
		if trees.size() >= target_trees:
			break
		_spawn_tree(fd["dir"], fd["species"], int(fd["stage"]), 1, float(fd["scale"]))

	var bush_dirs := [
		Vector3(0.30, 0.91, 0.27),
		Vector3(0.38, 0.88, 0.28),
		Vector3(0.23, 0.92, 0.34),
		Vector3(0.14, 0.92, 0.36),
		Vector3(0.31, 0.87, 0.38),
	]
	for idx in bush_dirs.size():
		var b := BushEntity.new()
		b.name = "BerryBush_%d" % idx
		_props_root.add_child(b)
		_place_on_planet(b, bush_dirs[idx], idx * 57.0)
		var ci := planet_terrain.get_cell_info(bush_dirs[idx])
		b.setup_bush(idx, 3 + (idx % 2), float(ci["fertility"]), self)
		bushes.append(b)

	# Local forests & berry patches around the two distant clearings (no central tribe privilege)
	var next_bush_id := bushes.size()
	var pr := get_planet_radius()
	for c_idx in [1, 2]:
		var c_dir: Vector3 = PlanetTerrain.SPAWN_CLEARING_DIRS[c_idx].normalized()
		var basis_c: Basis = get_surface_basis(c_dir)
		var center_pt: Vector3 = c_dir * pr
		var tree_offsets := [
			{"off": basis_c.x * 4.4 - basis_c.z * 2.8, "sp": "Oak", "stg": TreeEntity.Stage.MATURE},
			{"off": -basis_c.x * 4.2 - basis_c.z * 3.1, "sp": "Pine", "stg": TreeEntity.Stage.ANCIENT},
			{"off": basis_c.x * 2.2 - basis_c.z * 4.9, "sp": "Wildwood", "stg": TreeEntity.Stage.MATURE},
			{"off": -basis_c.x * 2.5 + basis_c.z * 4.7, "sp": "Oak", "stg": TreeEntity.Stage.SAPLING},
		]
		for td in tree_offsets:
			if trees.size() >= target_trees:
				break
			var t_dir: Vector3 = (center_pt + (td["off"] as Vector3)).normalized()
			if not is_water_at_dir(t_dir):
				_spawn_tree(t_dir, str(td["sp"]), int(td["stg"]), 1, 2.80)

		var bush_offsets := [
			basis_c.x * 3.4 + basis_c.z * 2.6,
			-basis_c.x * 3.8 + basis_c.z * 1.9,
			basis_c.z * 4.1 - basis_c.x * 0.8,
		]
		for b_off in bush_offsets:
			var b_dir: Vector3 = (center_pt + b_off).normalized()
			if is_water_at_dir(b_dir):
				continue
			var b_ent := BushEntity.new()
			b_ent.name = "BerryBush_%d" % next_bush_id
			_props_root.add_child(b_ent)
			_place_on_planet(b_ent, b_dir, next_bush_id * 53.0)
			var ci_b := planet_terrain.get_cell_info(b_dir)
			b_ent.setup_bush(next_bush_id, 3 + (next_bush_id % 2), float(ci_b["fertility"]), self)
			bushes.append(b_ent)
			next_bush_id += 1

	# Scatter any additional requested trees across fertile/habitable cells across the globe
	if trees.size() < target_trees and planet_terrain != null:
		var rng := RandomNumberGenerator.new()
		rng.seed = int(abs(gen_config.world_seed if gen_config != null else 0)) + 101
		var candidates: Array[Dictionary] = []
		for c in planet_terrain.get_cells():
			if bool(c["is_water"]) or bool(c["blocked"]):
				continue
			if int(c.get("biome", PlanetTerrain.Biome.TEMPERATE_GRASS)) == PlanetTerrain.Biome.SNOW_PEAK:
				continue
			var d: Vector3 = c["dir"]
			var near_center := false
			for c_dir in PlanetTerrain.SPAWN_CLEARING_DIRS:
				if (d * pr).distance_to(c_dir.normalized() * pr) < 4.2:
					near_center = true
					break
			if not near_center:
				candidates.append(c)
		candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			return float(a.get("moisture", 0.5)) > float(b.get("moisture", 0.5))
		)
		var species_pool := ["Oak", "Pine", "Wildwood"]
		var attempts := 0
		var pool_cap := maxi(1, mini(candidates.size(), int(candidates.size() * 0.65)))
		while trees.size() < target_trees and attempts < candidates.size() * 2 and not candidates.is_empty():
			attempts += 1
			var pick_i := rng.randi_range(0, pool_cap - 1) if attempts < candidates.size() else (attempts % candidates.size())
			var cd: Dictionary = candidates[pick_i]
			var td_dir: Vector3 = cd["dir"]
			var t_pt := td_dir * pr
			var spaced := true
			for existing in trees:
				if is_instance_valid(existing) and existing.global_position.distance_to(t_pt) < 2.2:
					spaced = false
					break
			if not spaced:
				continue
			var biome_i := int(cd.get("biome", PlanetTerrain.Biome.TEMPERATE_GRASS))
			var sp_name: String = "Pine" if biome_i == PlanetTerrain.Biome.HIGHLAND_ALPINE else str(species_pool[trees.size() % species_pool.size()])
			var stg := TreeEntity.Stage.ANCIENT if (trees.size() % 4 == 0) else (TreeEntity.Stage.MATURE if trees.size() % 3 != 0 else TreeEntity.Stage.SAPLING)
			_spawn_tree(td_dir, sp_name, stg, 1, rng.randf_range(2.55, 3.05))


func count_living_trees() -> int:
	var n := 0
	for t in trees:
		if is_instance_valid(t) and t.stage != TreeEntity.Stage.STUMP:
			n += 1
	return n


func _is_valid_seed_spot(world_pt: Vector3) -> bool:
	var d := world_pt.normalized()
	var ci := planet_terrain.get_cell_info(d)
	if bool(ci["is_water"]) or bool(ci["blocked"]):
		return false
	var bi_seed: int = int(ci.get("biome", PlanetTerrain.Biome.TEMPERATE_GRASS))
	if bi_seed == PlanetTerrain.Biome.ARID_DESERT or bi_seed == PlanetTerrain.Biome.SNOW_PEAK:
		return false
	if float(ci["fertility"]) < 0.38 or float(ci.get("moisture", 0.5)) < 0.25:
		return false
	# Protect all 3 spawn clearings from wild tree encroachment
	for c_dir in PlanetTerrain.SPAWN_CLEARING_DIRS:
		if world_pt.distance_to(c_dir.normalized() * get_planet_radius()) < 4.5:
			return false
	for t in trees:
		if is_instance_valid(t) and t.global_position.distance_to(world_pt) < 2.0:
			return false
	for bld in buildings:
		if is_instance_valid(bld) and bld.global_position.distance_to(world_pt) < 2.4:
			return false
	return true


func try_disperse_seed_from(parent_tree: TreeEntity) -> bool:
	if count_living_trees() >= MAX_TREES or not is_instance_valid(parent_tree):
		return false
	var p_pos := parent_tree.global_position
	var b := get_surface_basis(p_pos.normalized())
	for _attempt in 12:
		var ang := randf_range(0.0, TAU)
		var dist := randf_range(2.4, 5.5)
		var cand_dir := (p_pos + (b.x * cos(ang) + b.z * sin(ang)) * dist).normalized()
		var surf_pt := get_surface_point(cand_dir)
		if _is_valid_seed_spot(surf_pt):
			_spawn_tree(cand_dir, parent_tree.species, TreeEntity.Stage.SEED, parent_tree.generation + 1, parent_tree.base_scale)
			return true
	return false


func plant_seed_near_village() -> TreeEntity:
	if count_living_trees() >= MAX_TREES:
		return null
	for _attempt in 18:
		var ang := randf_range(-PI * 0.85, PI * 0.25)
		var r_rad := randf_range(0.32, 0.50)
		var cand_dir := Vector3(cos(ang) * r_rad, 0.88, sin(ang) * r_rad).normalized()
		var surf_pt := get_surface_point(cand_dir)
		if _is_valid_seed_spot(surf_pt):
			var sp: String = ["Oak", "Pine", "Wildwood"][_next_tree_id % 3]
			return _spawn_tree(cand_dir, sp, TreeEntity.Stage.SEED, 1, 2.75)
	return null


func remove_decayed_tree(t: TreeEntity) -> void:
	if is_instance_valid(t) and planet_terrain != null:
		var cid: int = planet_terrain.get_cell_index(t.global_position)
		var cells := planet_terrain.get_cells()
		if cid >= 0 and cid < cells.size():
			cells[cid]["fertility"] = minf(1.0, float(cells[cid].get("fertility", 0.5)) + 0.08)
	trees.erase(t)
	if is_instance_valid(t):
		t.queue_free()


func remove_dead_bush(b: BushEntity) -> void:
	if is_instance_valid(b) and planet_terrain != null:
		var cid: int = planet_terrain.get_cell_index(b.global_position)
		var cells := planet_terrain.get_cells()
		if cid >= 0 and cid < cells.size():
			cells[cid]["fertility"] = minf(1.0, float(cells[cid].get("fertility", 0.5)) + 0.06)
	bushes.erase(b)
	if is_instance_valid(b):
		b.queue_free()


func handle_npc_death(npc: Node, cause: String = "old age") -> CairnEntity:
	if npc == null:
		return null
	npcs.erase(npc)
	# Release active claims held by deceased villager
	for t in trees:
		if is_instance_valid(t) and t.claimed_by == npc:
			t.claimed_by = null
	for b in bushes:
		if is_instance_valid(b) and b.claimed_by == npc:
			b.claimed_by = null
	for mn in mine_nodes:
		if is_instance_valid(mn) and mn.claimed_by == npc:
			mn.claimed_by = null
	for fp in farm_plots:
		if is_instance_valid(fp) and fp.claimed_by == npc:
			fp.claimed_by = null
	for fs in fish_schools:
		if is_instance_valid(fs) and fs.claimed_by == npc:
			fs.claimed_by = null
	if "mounted_vehicle" in npc and npc.mounted_vehicle != null and is_instance_valid(npc.mounted_vehicle):
		npc.mounted_vehicle.disembark(npc, self)

	var dead_pos: Vector3 = npc.global_position
	var dead_dir := dead_pos.normalized() if dead_pos.length_squared() > 0.01 else Vector3.UP
	if _props_root != null:
		if npc.carried_item == "wood":
			PhysicsProps.spawn_dropped_log(_props_root, dead_pos)
		elif npc.carried_item == "food" or npc.personal_food > 0:
			PhysicsProps.spawn_dropped_food(_props_root, dead_pos)
		elif npc.carried_item == "stone" or npc.carried_item == "ore":
			PhysicsProps.spawn_dropped_mineral(_props_root, dead_pos, npc.carried_item)

	var cairn := CairnEntity.new()
	cairn.name = "Cairn_%s_%d" % [npc.npc_name, cairns.size()]
	_props_root.add_child(cairn)
	_place_on_planet(cairn, dead_dir, float(cairns.size() * 37))
	cairn.setup_cairn(npc, cause, self)
	cairns.append(cairn)
	mark_person_deceased(npc, cause, cairn)
	record_world_event("death", "%s died of %s" % [npc.npc_name, cause], cairn)

	VfxFactory.spawn_burst(get_vfx_root(), dead_pos + dead_dir * 0.75, "chop")

	# Companion & kin grief (zero hardcoded tribes)
	for other in npcs:
		if is_instance_valid(other) and not other.is_dead:
			var rel: float = other.get_relationship(npc)
			if rel >= 25.0:
				other.grief_timer = 18.0
				other.social = maxf(8.0, other.social - 16.0)
				other.record_history("Mourned %s (%s)" % [npc.npc_name, cause], self)

	npc_died.emit(npc, cairn)
	colony_stats_changed.emit()
	npc.queue_free()
	return cairn


func evaluate_habitability(pos: Vector3, actor: Node = null) -> float:
	if planet_terrain == null:
		return 0.5
	var d := pos.normalized() if pos.length_squared() > 0.01 else Vector3.UP
	var ci := planet_terrain.get_cell_info(d)
	if bool(ci["is_water"]) or bool(ci["blocked"]):
		return -1.0
	var w_acc := float(ci.get("water_access", 0.4))
	var moist := float(ci.get("moisture", 0.5))
	var fert := float(ci.get("fertility", 0.5))
	var r2 := 13.5 * 13.5
	var thriving_bushes := 0
	for b in bushes:
		if is_instance_valid(b) and b.hydration_state != BushEntity.HydrationState.WITHERED and pos.distance_squared_to(b.global_position) <= r2:
			thriving_bushes += 1
	var living_trees := 0
	for t in trees:
		if is_instance_valid(t) and t.stage != TreeEntity.Stage.STUMP and t.hydration_state != TreeEntity.HydrationState.DEAD_SNAG and pos.distance_squared_to(t.global_position) <= 15.0 * 15.0:
			living_trees += 1
	var active_farms := count_farm_plots_near(pos, 13.5)
	var coastal_fish := 0
	for fs in fish_schools:
		if is_instance_valid(fs) and fs.stock > 0 and pos.distance_squared_to(fs.global_position) <= 15.0 * 15.0:
			coastal_fish += 1
	var hostile_rivals := 0
	if actor != null and is_instance_valid(actor) and actor.has_method("get_relationship"):
		for other in npcs:
			if other != actor and is_instance_valid(other) and not other.is_dead and pos.distance_squared_to(other.global_position) <= 12.5 * 12.5:
				if actor.get_relationship(other) <= -20.0:
					hostile_rivals += 1
	var score := w_acc * 0.28 + moist * 0.26 + fert * 0.16
	score += clampf(float(thriving_bushes) / 3.0, 0.0, 1.0) * 0.22
	score += clampf(float(living_trees) / 4.0, 0.0, 1.0) * 0.10
	score += clampf(float(active_farms) / 2.0, 0.0, 1.0) * 0.18
	score += minf(0.14, float(coastal_fish) * 0.07)
	score -= clampf(float(hostile_rivals) * 0.16, 0.0, 0.45)
	return score


func find_better_homeland(actor: Node) -> Dictionary:
	if planet_terrain == null or actor == null or not is_instance_valid(actor):
		return {}
	var cur_home: Vector3 = actor.home_pos if actor.home_pos != Vector3.ZERO else actor.global_position
	var cur_score := evaluate_habitability(cur_home, actor)

	# 1. Social cohesion: follow a bonded companion (>= +35 trust) who already moved to better land
	for other in npcs:
		if other == actor or not is_instance_valid(other) or other.is_dead:
			continue
		if actor.get_relationship(other) >= 35.0 and other.home_pos != Vector3.ZERO:
			var dist_homes := cur_home.distance_to(other.home_pos)
			if dist_homes > 10.0:
				var companion_score := evaluate_habitability(other.home_pos, actor)
				if companion_score >= maxf(0.46, cur_score + 0.20):
					if not find_path(actor.global_position, other.home_pos).is_empty():
						return {
							"pos": other.home_pos,
							"biome": get_biome_at(other.home_pos),
							"score": companion_score,
						}

	if cur_score >= 0.42:
		return {}

	var best_pos := Vector3.ZERO
	var best_biome := "Temperate Grass"
	var best_score := cur_score + 0.26
	var cells := planet_terrain.get_cells()
	for i in range(0, cells.size(), 9):
		var c: Dictionary = cells[i]
		if bool(c["is_water"]) or bool(c["blocked"]):
			continue
		if int(c.get("biome", 0)) == PlanetTerrain.Biome.ARID_DESERT:
			continue
		var pt: Vector3 = (c["dir"] as Vector3) * float(c["radius"])
		if pt.distance_to(cur_home) < 10.0:
			continue
		var sc := evaluate_habitability(pt, actor)
		if sc > best_score and not find_path(actor.global_position, pt).is_empty():
			best_score = sc
			best_pos = pt
			best_biome = planet_terrain.get_biome_name(int(c.get("biome", 0)))

	if best_pos == Vector3.ZERO:
		return {}
	return {"pos": best_pos, "biome": best_biome, "score": best_score}


# --- Farming & Agriculture Plots ---

func count_farm_plots_near(pos: Vector3, radius: float = 12.0) -> int:
	var n := 0
	var r2 := radius * radius
	for fp in farm_plots:
		if is_instance_valid(fp) and fp.global_position.distance_squared_to(pos) <= r2:
			n += 1
	return n


func find_arable_plot_dir(near_pos: Vector3) -> Vector3:
	if planet_terrain == null or farm_plots.size() >= MAX_FARM_PLOTS:
		return Vector3.ZERO
	var center := near_pos.normalized() if near_pos.length_squared() > 0.01 else Vector3.UP
	var b := get_surface_basis(center)
	var base_pt := get_surface_point(center)
	var best_dir := Vector3.ZERO
	var best_score := -1.0
	for attempt in 16:
		var ang := float(attempt) * TAU / 16.0
		var dist := 3.2 + float(attempt % 3) * 1.4
		var cand_dir := (base_pt + (b.x * cos(ang) + b.z * sin(ang)) * dist).normalized()
		var ci := planet_terrain.get_cell_info(cand_dir)
		if bool(ci["is_water"]) or bool(ci["blocked"]):
			continue
		if int(ci.get("biome", 0)) == PlanetTerrain.Biome.ARID_DESERT:
			continue
		var surf_pt := get_surface_point(cand_dir)
		var blocked_prop := false
		for fp in farm_plots:
			if is_instance_valid(fp) and fp.global_position.distance_to(surf_pt) < 2.2:
				blocked_prop = true
				break
		if not blocked_prop:
			for bld in buildings:
				if is_instance_valid(bld) and bld.global_position.distance_to(surf_pt) < 2.5:
					blocked_prop = true
					break
		if not blocked_prop:
			for t in trees:
				if is_instance_valid(t) and t.global_position.distance_to(surf_pt) < 1.9:
					blocked_prop = true
					break
		if blocked_prop:
			continue
		var sc := float(ci.get("moisture", 0.5)) * 0.55 + float(ci.get("fertility", 0.5)) * 0.45
		if sc > best_score:
			best_score = sc
			best_dir = cand_dir
	return best_dir


func create_farm_plot(dir: Vector3, actor_name: String = "") -> FarmPlotEntity:
	if farm_plots.size() >= MAX_FARM_PLOTS:
		return null
	var fp := FarmPlotEntity.new()
	fp.name = "FarmPlot_%d" % _next_farm_id
	_props_root.add_child(fp)
	_place_on_planet(fp, dir.normalized(), float(_next_farm_id * 30))
	fp.setup_plot(_next_farm_id, self, actor_name)
	_next_farm_id += 1
	farm_plots.append(fp)
	colony_stats_changed.emit()
	return fp


func find_farm_plot_for(npc: Node, states: Array, max_dist: float = 14.0) -> FarmPlotEntity:
	if npc == null or not is_instance_valid(npc):
		return null
	var best: FarmPlotEntity = null
	var best_d2 := max_dist * max_dist
	for fp in farm_plots:
		if not is_instance_valid(fp):
			continue
		if not states.has(fp.state):
			continue
		if fp.claimed_by != null and is_instance_valid(fp.claimed_by) and fp.claimed_by != npc:
			continue
		var d2: float = (npc as Node3D).global_position.distance_squared_to(fp.global_position)
		if d2 <= best_d2:
			best_d2 = d2
			best = fp
	return best


# --- Wildlife Animals (#5), Fish Schools (#6) & Craftable Vehicles (#7) ---

func _build_aquatic_fish_schools() -> void:
	if planet_terrain == null:
		return
	var fish_species := ["River Trout", "Sea Bass", "Silver Carp"]
	var placed_dirs: Array[Vector3] = []
	var cells := planet_terrain.get_cells()
	# Prefer water cells adjacent to shore first (including North Cap Western Cove)
	for c in cells:
		if not bool(c["is_water"]):
			continue
		var d: Vector3 = c["dir"]
		var is_coastal := false
		for nid_v in c.get("orth_neighbors", []):
			if not bool(cells[int(nid_v)]["is_water"]):
				is_coastal = true
				break
		if not is_coastal:
			continue
		var too_close := false
		for pd in placed_dirs:
			if (pd * get_water_radius()).distance_to(d * get_water_radius()) < 9.5:
				too_close = true
				break
		if too_close:
			continue
		placed_dirs.append(d)
		var fs := FishSchool.new()
		fs.name = "FishSchool_%d" % _next_fish_id
		_props_root.add_child(fs)
		fs.position = d * (get_water_radius() - 0.12)
		fs.basis = get_surface_basis(d, float(_next_fish_id * 0.7))
		fs.setup_school(_next_fish_id, fish_species[_next_fish_id % fish_species.size()], self)
		_next_fish_id += 1
		fish_schools.append(fs)
		if fish_schools.size() >= 6:
			break


func _build_wildlife_animals() -> void:
	var target_animals: int = clampi(gen_config.starting_animals if gen_config != null else 8, 0, MAX_ANIMALS)
	if target_animals <= 0:
		return
	var specs := [
		{"name": "Buck", "sp": AnimalAgent.Species.DEER, "dir": Vector3(0.18, 0.88, 0.44)},
		{"name": "Fawn", "sp": AnimalAgent.Species.DEER, "dir": Vector3(0.24, 0.87, 0.43)},
		{"name": "Clover", "sp": AnimalAgent.Species.RABBIT, "dir": Vector3(-0.32, 0.88, -0.34)},
		{"name": "Pip", "sp": AnimalAgent.Species.RABBIT, "dir": Vector3(-0.28, 0.89, -0.36)},
		{"name": "Rusty", "sp": AnimalAgent.Species.FOX, "dir": Vector3(0.76, -0.20, -0.62)},
		{"name": "Fang", "sp": AnimalAgent.Species.WOLF, "dir": Vector3(-0.72, -0.34, 0.60)},
		{"name": "Ash", "sp": AnimalAgent.Species.WOLF, "dir": Vector3(-0.68, -0.36, 0.63)},
		{"name": "Moss", "sp": AnimalAgent.Species.DEER, "dir": Vector3(0.58, 0.24, 0.78)},
	]
	for sp in specs:
		if animals.size() >= target_animals:
			break
		var raw_d: Vector3 = (sp["dir"] as Vector3).normalized()
		if is_water_at_dir(raw_d):
			for c in planet_terrain.get_cells():
				if not bool(c["is_water"]) and not bool(c["blocked"]) and raw_d.dot(c["dir"]) > 0.85:
					raw_d = c["dir"]
					break
		spawn_animal(str(sp["name"]), int(sp["sp"]), raw_d, false)

	if animals.size() < target_animals and planet_terrain != null:
		var extra_names := ["Bramble", "Fern", "Shadow", "Timber", "Pebble", "Sable", "Gale", "Briar"]
		var extra_species := [AnimalAgent.Species.DEER, AnimalAgent.Species.RABBIT, AnimalAgent.Species.FOX, AnimalAgent.Species.WOLF]
		var dry_cells: Array[Dictionary] = []
		for c in planet_terrain.get_cells():
			if not bool(c["is_water"]) and not bool(c["blocked"]):
				dry_cells.append(c)
		if not dry_cells.is_empty():
			var rng := RandomNumberGenerator.new()
			rng.seed = int(abs(gen_config.world_seed if gen_config != null else 0)) + 307
			while animals.size() < target_animals:
				var idx := animals.size() - specs.size()
				var cell := dry_cells[rng.randi_range(0, dry_cells.size() - 1)]
				spawn_animal(extra_names[idx % extra_names.size()], extra_species[idx % extra_species.size()], cell["dir"], false)


func apply_start_era_setup(spawned_npcs: Array) -> void:
	if gen_config == null or gen_config.start_era == WorldGenConfigScript.StartEra.DAWN:
		return
	var era: int = gen_config.start_era
	var lead_npc: NpcAgent = spawned_npcs[0] as NpcAgent if (not spawned_npcs.is_empty() and spawned_npcs[0] is NpcAgent) else null
	var lead_name: String = lead_npc.npc_name if lead_npc != null else "Founder"
	_suppress_era_recruits = true

	if era == WorldGenConfigScript.StartEra.EARLY_VILLAGE:
		for raw_n in spawned_npcs:
			if is_instance_valid(raw_n) and raw_n is NpcAgent:
				var na := raw_n as NpcAgent
				na.learn_tech("fire_making")
				na.learn_tech("stone_tools")
				na.learn_tech("silviculture")
		if spawned_npcs.size() >= 1 and spawned_npcs[0] is NpcAgent:
			(spawned_npcs[0] as NpcAgent).equip_weapon("stone_axe")
		if spawned_npcs.size() >= 2 and spawned_npcs[1] is NpcAgent:
			(spawned_npcs[1] as NpcAgent).equip_weapon("wood_club")
			(spawned_npcs[0] as NpcAgent).modify_relationship(spawned_npcs[1], 45.0)
			(spawned_npcs[1] as NpcAgent).modify_relationship(spawned_npcs[0], 45.0)
		for bt in ["hearth", "stockpile", "tent_shelter"]:
			var site := queue_building(bt, lead_name)
			if site != null:
				complete_building(site, lead_name)
		wood_stock = 3
		food_stock = 4
		stone_stock = 1
		campfire_fuel = 78.0
	elif era == WorldGenConfigScript.StartEra.THRIVING_SETTLEMENT:
		var thr_techs := ["fire_making", "stone_tools", "silviculture", "timber_framing", "agriculture", "fishing", "transport"]
		for raw_n in spawned_npcs:
			if is_instance_valid(raw_n) and raw_n is NpcAgent:
				var na := raw_n as NpcAgent
				for tid in thr_techs:
					na.learn_tech(tid)
				na.equip_weapon("stone_axe")
		for i in range(0, spawned_npcs.size() - 1, 2):
			var a: NpcAgent = spawned_npcs[i] as NpcAgent
			var b: NpcAgent = spawned_npcs[i + 1] as NpcAgent
			if a != null and b != null:
				a.modify_relationship(b, 55.0)
				b.modify_relationship(a, 55.0)
		for bt in ["hearth", "stockpile", "cottage"]:
			var site := queue_building(bt, lead_name)
			if site != null:
				complete_building(site, lead_name)
		for f_dir in [Vector3(0.14, 0.98, 0.14).normalized(), Vector3(0.08, 0.98, -0.18).normalized()]:
			if not is_water_at_dir(f_dir):
				var fp := create_farm_plot(f_dir, lead_name)
				if fp != null:
					fp.sow(lead_name, self)
					fp.state = FarmPlotEntity.PlotState.SPROUTING
					fp.growth_progress = 0.55
					fp._sync_visuals()
		craft_vehicle(VehicleEntity.VehicleKind.HAND_CART, lead_npc, Vector3(0.08, 0.99, 0.08).normalized())
		if not fish_schools.is_empty() and is_instance_valid(fish_schools[0]):
			craft_vehicle(VehicleEntity.VehicleKind.WOOD_RAFT, lead_npc, fish_schools[0].global_position.normalized())
		wood_stock = 5
		food_stock = 6
		stone_stock = 2
		campfire_fuel = 85.0
	_suppress_era_recruits = false
	colony_stats_changed.emit()


func spawn_animal(p_name: String, p_species: int, dir: Vector3, young: bool = false) -> AnimalAgent:
	var a := AnimalAgent.new()
	a.name = "Animal_%s_%d" % [p_name, _next_animal_id]
	a.is_young = young
	if young:
		a.age_days = 0.0
	a.setup_animal(p_name, p_species, self, float(_next_animal_id + 1))
	_props_root.add_child(a)
	var n := dir.normalized()
	a.global_position = get_surface_point(n) + n * 0.08
	a.global_basis = get_surface_basis(n)
	a.home_pos = a.global_position
	_next_animal_id += 1
	animals.append(a)
	return a


func spawn_animal_offspring(parent_a: AnimalAgent, parent_b: AnimalAgent) -> AnimalAgent:
	if animals.size() >= MAX_ANIMALS or parent_a == null or parent_b == null:
		return null
	var mid_dir := (parent_a.global_position + parent_b.global_position).normalized()
	var pup_name := "%s Jr" % parent_a.animal_name
	var baby := spawn_animal(pup_name, parent_a.species, mid_dir, true)
	baby.modify_relationship(parent_a, 75.0)
	baby.modify_relationship(parent_b, 75.0)
	parent_a.modify_relationship(baby, 75.0)
	parent_b.modify_relationship(baby, 75.0)
	baby.record_history("Born to %s & %s" % [parent_a.animal_name, parent_b.animal_name], self)
	return baby


func handle_animal_death(animal: Node, cause: String = "old age") -> void:
	if animal == null:
		return
	animals.erase(animal)
	var pos: Vector3 = animal.global_position
	if _props_root != null:
		PhysicsProps.spawn_dropped_food(_props_root, pos)
	for other in animals:
		if is_instance_valid(other) and not other.is_dead and other.get_relationship(animal) >= 25.0:
			other.record_history("Lost companion %s (%s)" % [animal.animal_name, cause], self)
	colony_stats_changed.emit()
	animal.queue_free()


func find_fish_shore_for(npc: Node) -> Dictionary:
	if planet_terrain == null or npc == null or not is_instance_valid(npc):
		return {}
	var best_school: FishSchool = null
	var best_shore := Vector3.ZERO
	var best_d2 := INF
	var cells := planet_terrain.get_cells()
	for fs in fish_schools:
		if not is_instance_valid(fs) or not fs.is_fishable_by(npc):
			continue
		var water_cid := planet_terrain.get_cell_index(fs.global_position)
		var shore_pt := Vector3.ZERO
		var shore_best := INF
		for nid_v in cells[water_cid].get("orth_neighbors", []):
			var nc: Dictionary = cells[int(nid_v)]
			if not bool(nc["is_water"]) and not bool(nc["blocked"]):
				var pt: Vector3 = (nc["dir"] as Vector3) * float(nc["radius"])
				var d2 := (npc as Node3D).global_position.distance_squared_to(pt)
				if d2 < shore_best:
					shore_best = d2
					shore_pt = pt
		if shore_pt != Vector3.ZERO and shore_best < best_d2:
			best_d2 = shore_best
			best_school = fs
			best_shore = shore_pt
	if best_school == null:
		return {}
	return {"school": best_school, "shore_pos": best_shore}


func count_vehicles_near(pos: Vector3, radius: float = 14.0) -> int:
	var n := 0
	var r2 := radius * radius
	for v in vehicles:
		if is_instance_valid(v) and v.global_position.distance_squared_to(pos) <= r2:
			n += 1
	return n


func craft_vehicle(v_kind: int, builder_npc: Node, spawn_dir: Vector3) -> VehicleEntity:
	var veh := VehicleEntity.new()
	veh.name = "Vehicle_%d" % _next_vehicle_id
	_props_root.add_child(veh)
	var d := spawn_dir.normalized()
	if v_kind == VehicleEntity.VehicleKind.WOOD_RAFT and is_water_at_dir(d):
		veh.position = d * (get_water_radius() + 0.08)
		veh.basis = get_surface_basis(d)
	else:
		_place_on_planet(veh, d, float(_next_vehicle_id * 35))
	veh.setup_vehicle(_next_vehicle_id, v_kind, builder_npc, self)
	_next_vehicle_id += 1
	vehicles.append(veh)
	colony_stats_changed.emit()
	return veh


# --- Geological Mines ---

func _build_geological_mines() -> void:
	var mine_specs := [
		{"dir": Vector3(-0.40, 0.91, -0.10), "kind": MineNode.Kind.STONE, "name": "West Granite Outcrop", "depth": 1, "amt": 6},
		{"dir": Vector3(-0.36, 0.93, 0.03), "kind": MineNode.Kind.STONE, "name": "Camp Limestone Vein", "depth": 1, "amt": 6},
		{"dir": Vector3(-0.16, 0.90, -0.41), "kind": MineNode.Kind.STONE, "name": "North Ridge Granite", "depth": 2, "amt": 6},
		{"dir": Vector3(-0.46, 0.84, -0.26), "kind": MineNode.Kind.COPPER, "name": "Western Copper Seam", "depth": 4, "amt": 5},
		{"dir": Vector3(0.46, 0.84, -0.20), "kind": MineNode.Kind.COPPER, "name": "Eastern Copper Lode", "depth": 5, "amt": 5},
		{"dir": Vector3(-0.34, 0.74, -0.58), "kind": MineNode.Kind.IRON, "name": "Deep Iron Vein", "depth": 8, "amt": 6},
		{"dir": Vector3(0.32, 0.70, -0.63), "kind": MineNode.Kind.IRON, "name": "Highland Iron Seam", "depth": 9, "amt": 6},
	]
	for idx in mine_specs.size():
		var ms: Dictionary = mine_specs[idx]
		var mn := MineNode.new()
		mn.name = "MineNode_%d" % idx
		_props_root.add_child(mn)
		_place_on_planet(mn, ms["dir"], float(idx * 43))
		mn.setup_mine(idx, int(ms["kind"]), ms["name"], int(ms["depth"]), int(ms["amt"]), self)
		mine_nodes.append(mn)

	var next_mine_id := mine_nodes.size()
	for c_idx in [1, 2]:
		var c_dir: Vector3 = PlanetTerrain.SPAWN_CLEARING_DIRS[c_idx].normalized()
		var basis_c: Basis = get_surface_basis(c_dir)
		var center_pt: Vector3 = c_dir * get_planet_radius()
		var local_stones := [
			{"off": -basis_c.x * 4.8 - basis_c.z * 0.6, "name": "Plateau Granite %d" % c_idx},
			{"off": basis_c.x * 4.9 + basis_c.z * 0.5, "name": "Highland Limestone %d" % c_idx},
		]
		for ls in local_stones:
			var m_dir: Vector3 = (center_pt + (ls["off"] as Vector3)).normalized()
			var mn2 := MineNode.new()
			mn2.name = "MineNode_%d" % next_mine_id
			_props_root.add_child(mn2)
			_place_on_planet(mn2, m_dir, float(next_mine_id * 47))
			mn2.setup_mine(next_mine_id, MineNode.Kind.STONE, str(ls["name"]), 1, 6, self)
			mine_nodes.append(mn2)
			next_mine_id += 1


func _build_far_planet_scenery() -> void:
	var cells := planet_terrain.get_cells()
	var placed := 0
	for i in range(0, cells.size(), 28):
		var c: Dictionary = cells[i]
		var d: Vector3 = c["dir"]
		if c["is_water"] or c["blocked"] or d.y > 0.78:
			continue
		if d.dot(PlanetTerrain.SPAWN_CLEARING_DIRS[1].normalized()) > 0.90 or d.dot(PlanetTerrain.SPAWN_CLEARING_DIRS[2].normalized()) > 0.90:
			continue
		var tile: int = c["tile"]
		var biome: int = int(c.get("biome", PlanetTerrain.Biome.TEMPERATE_GRASS))
		if biome == PlanetTerrain.Biome.ARID_DESERT:
			if placed % 4 == 0:
				var r_dry: Node3D = SCENE_ROCK_SA.instantiate()
				_props_root.add_child(r_dry)
				_place_on_planet(r_dry, d, float((i * 71) % 360))
				r_dry.scale = r_dry.scale * 2.1
				apply_stylized_materials(r_dry, Color(0.74, 0.62, 0.44))
				placed += 1
			continue
		if tile == PlanetTerrain.Tile.GRASS_TOP:
			if placed % 3 == 0:
				var r_grass: Node3D = SCENE_ROCK_SA.instantiate()
				_props_root.add_child(r_grass)
				_place_on_planet(r_grass, d, float((i * 71) % 360))
				r_grass.scale = r_grass.scale * 1.4
				apply_stylized_materials(r_grass, Color(0.54, 0.56, 0.52))
				placed += 1
		elif tile == PlanetTerrain.Tile.ROCK_MOSS or tile == PlanetTerrain.Tile.STONE:
			var r: Node3D = (SCENE_ROCK_L if placed % 2 == 0 else SCENE_ROCK_SA).instantiate()
			_props_root.add_child(r)
			_place_on_planet(r, d, float((i * 71) % 360))
			r.scale = r.scale * 2.0
			apply_stylized_materials(r, Color(0.55, 0.56, 0.58))
			placed += 1


func _build_decorations() -> void:
	# Wild nature only (zero pre-built lanterns, electricity, benches, hedges, or fences)
	for idx in 6:
		var angle := float(idx) * TAU / 6.0 + 0.4
		var dir := Vector3(cos(angle) * 0.34, 0.94, sin(angle) * 0.34)
		if is_water_at_dir(dir):
			continue
		var sc: PackedScene = SCENE_FLOWER_Y if idx % 3 == 0 else (SCENE_FLOWER_R if idx % 3 == 1 else SCENE_MUSHROOM)
		var d: Node3D = sc.instantiate()
		_props_root.add_child(d)
		_place_on_planet(d, dir, idx * 42.0)
		d.scale = d.scale * 1.75
		apply_stylized_materials(d)


func _build_instanced_ground_details() -> void:
	if planet_terrain == null:
		return
	var cells := planet_terrain.get_cells()
	var grass_xforms: Array[Transform3D] = []
	var pebble_xforms: Array[Transform3D] = []
	_grass_cell_ids.clear()
	_pebble_cell_ids.clear()
	_grass_mm = null
	_pebble_mm = null
	for i in range(0, cells.size(), 9):
		var c: Dictionary = cells[i]
		if bool(c["is_water"]) or bool(c["blocked"]):
			continue
		var d: Vector3 = c["dir"]
		var pt: Vector3 = d * float(c["radius"])
		var b: Basis = get_surface_basis(d, float((i * 53) % 360))
		var biome: int = int(c.get("biome", PlanetTerrain.Biome.TEMPERATE_GRASS))
		if biome == PlanetTerrain.Biome.LUSH_WETLAND or biome == PlanetTerrain.Biome.TEMPERATE_GRASS:
			if grass_xforms.size() < 120:
				var xform := Transform3D(b.scaled(Vector3(1.0, 0.8 + float(i % 3) * 0.25, 1.0)), pt + d * 0.14)
				grass_xforms.append(xform)
				_grass_cell_ids.append(int(c["id"]))
		elif pebble_xforms.size() < 80:
			var sc := 0.8 + float(i % 3) * 0.35
			var pxform := Transform3D(b.scaled(Vector3(sc, sc * 0.6, sc)), pt + d * 0.06)
			pebble_xforms.append(pxform)
			_pebble_cell_ids.append(int(c["id"]))

	if not grass_xforms.is_empty():
		var g_mm := MultiMeshInstance3D.new()
		g_mm.name = "GrassBladesMultiMesh"
		g_mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var gm := MultiMesh.new()
		gm.transform_format = MultiMesh.TRANSFORM_3D
		var tuft := CylinderMesh.new()
		tuft.top_radius = 0.02
		tuft.bottom_radius = 0.12
		tuft.height = 0.30
		gm.mesh = tuft
		gm.instance_count = grass_xforms.size()
		for gi in grass_xforms.size():
			gm.set_instance_transform(gi, grass_xforms[gi])
		var g_mat := ShaderMaterial.new()
		g_mat.shader = SHADER_FOLIAGE
		g_mat.set_shader_parameter("albedo_color", Color(0.24, 0.56, 0.20))
		g_mm.multimesh = gm
		g_mm.material_override = g_mat
		_props_root.add_child(g_mm)
		_grass_mm = g_mm

	if not pebble_xforms.is_empty():
		var p_mm := MultiMeshInstance3D.new()
		_pebble_mm = p_mm
		p_mm.name = "TerrainPebblesMultiMesh"
		p_mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var pm := MultiMesh.new()
		pm.transform_format = MultiMesh.TRANSFORM_3D
		var peb := BoxMesh.new()
		peb.size = Vector3(0.24, 0.16, 0.22)
		pm.mesh = peb
		pm.instance_count = pebble_xforms.size()
		for pi in pebble_xforms.size():
			pm.set_instance_transform(pi, pebble_xforms[pi])
		var p_mat := ShaderMaterial.new()
		p_mat.shader = SHADER_PROP
		p_mat.set_shader_parameter("albedo_color", Color(0.58, 0.54, 0.48))
		p_mm.multimesh = pm
		p_mm.material_override = p_mat
		_props_root.add_child(p_mm)


func _build_orbiting_clouds() -> void:
	_cloud_ring = Node3D.new()
	_cloud_ring.name = "OrbitingClouds"
	add_child(_cloud_ring)

	var cloud_mat := ShaderMaterial.new()
	cloud_mat.shader = SHADER_CLOUDS

	var puff_mesh := SphereMesh.new()
	puff_mesh.radius = 1.05
	puff_mesh.height = 1.35
	puff_mesh.radial_segments = 12
	puff_mesh.rings = 8

	var cloud_alt: float = get_planet_radius() + 4.8
	for i in 12:
		var ang := float(i) * TAU / 12.0
		var lat := sin(float(i) * 1.7) * 0.45
		var dir := Vector3(cos(ang) * cos(lat), sin(lat) + 0.18, sin(ang) * cos(lat)).normalized()
		var cloud := Node3D.new()
		cloud.position = dir * cloud_alt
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


func apply_foliage_wind(root: Node3D, variant_idx: int) -> void:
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


func get_props_root() -> Node3D:
	return _props_root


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


func add_wood(amount: int) -> void:
	wood_stock += amount
	colony_stats_changed.emit()


func add_stone(amount: int) -> void:
	stone_stock += amount
	colony_stats_changed.emit()


func add_ore(amount: int) -> void:
	ore_stock += amount
	colony_stats_changed.emit()


func has_material(kind: String, amount: int = 1) -> bool:
	match kind:
		"wood":
			return wood_stock >= amount
		"stone":
			return stone_stock >= amount
		"ore":
			return ore_stock >= amount
	return false


func consume_material(kind: String, amount: int = 1) -> bool:
	if not has_material(kind, amount):
		return false
	match kind:
		"wood":
			wood_stock -= amount
		"stone":
			stone_stock -= amount
		"ore":
			ore_stock -= amount
	colony_stats_changed.emit()
	return true


func add_campfire_fuel(amount: float) -> void:
	campfire_fuel = clampf(campfire_fuel + amount, 0.0, 100.0)
	_sync_campfire_logs()
	colony_stats_changed.emit()


func _sync_pantry_visuals() -> void:
	var shown := mini(_pantry_food_visuals.size(), food_stock)
	for i in _pantry_food_visuals.size():
		if is_instance_valid(_pantry_food_visuals[i]):
			_pantry_food_visuals[i].visible = i < shown


func _sync_campfire_logs() -> void:
	var count := 3 if campfire_fuel > 60.0 else (2 if campfire_fuel > 30.0 else (1 if campfire_fuel > 5.0 else 0))
	for i in _fire_logs_visual.size():
		if is_instance_valid(_fire_logs_visual[i]):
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


func has_free_bed(npc: Node) -> bool:
	for slot in bed_slots:
		if slot["claimed_by"] == null or not is_instance_valid(slot["claimed_by"]) or slot["claimed_by"] == npc:
			return true
	return false


# --- Tree Reservations ---

func _find_tree(tree_id: int) -> TreeEntity:
	for t in trees:
		if is_instance_valid(t) and t.tree_id == tree_id:
			return t
	return null


func claim_nearest_tree(from_pos: Vector3, npc: Node) -> int:
	var best: TreeEntity = null
	var best_dist := INF
	for t in trees:
		if is_instance_valid(t) and t.is_harvestable(npc):
			var d := from_pos.distance_squared_to(t.global_position)
			if d < best_dist:
				best_dist = d
				best = t
	if best != null:
		best.claimed_by = npc
		return best.tree_id
	return -1


func complete_tree_chop(tree_id: int, npc: Node) -> int:
	var t := _find_tree(tree_id)
	if t == null:
		return 1
	var up := t.global_position.normalized()
	VfxFactory.spawn_burst(_vfx_root, t.global_position + up * 0.8, "chop")
	PhysicsProps.spawn_dropped_log(_props_root, t.global_position)
	var actor: String = npc.npc_name if npc != null and is_instance_valid(npc) else ""
	return t.fell_tree(self, actor)


func release_tree(tree_id: int, npc: Node) -> void:
	var t := _find_tree(tree_id)
	if t != null and t.claimed_by == npc:
		t.claimed_by = null


func get_tree_pos(tree_id: int) -> Vector3:
	var t := _find_tree(tree_id)
	return t.global_position if t != null else Vector3.ZERO


func has_available_tree(npc: Node) -> bool:
	for t in trees:
		if is_instance_valid(t) and t.is_harvestable(npc):
			return true
	return false


# --- Berry Bush Reservations ---

func _find_bush(bush_id: int) -> BushEntity:
	for b in bushes:
		if is_instance_valid(b) and b.bush_id == bush_id:
			return b
	return null


func claim_nearest_bush(from_pos: Vector3, npc: Node) -> int:
	var best: BushEntity = null
	var best_dist := INF
	for b in bushes:
		if is_instance_valid(b) and b.is_harvestable(npc):
			var d := from_pos.distance_squared_to(b.global_position)
			if d < best_dist:
				best_dist = d
				best = b
	if best != null:
		best.claimed_by = npc
		return best.bush_id
	return -1


func complete_bush_forage(bush_id: int, npc: Node) -> int:
	var b := _find_bush(bush_id)
	if b == null:
		return 1
	var up := b.global_position.normalized()
	VfxFactory.spawn_burst(_vfx_root, b.global_position + up * 0.5, "forage")
	PhysicsProps.spawn_dropped_food(_props_root, b.global_position)
	var actor: String = npc.npc_name if npc != null and is_instance_valid(npc) else ""
	return b.harvest_berry(self, actor)


func release_bush(bush_id: int, npc: Node) -> void:
	var b := _find_bush(bush_id)
	if b != null and b.claimed_by == npc:
		b.claimed_by = null


func get_bush_pos(bush_id: int) -> Vector3:
	var b := _find_bush(bush_id)
	return b.global_position if b != null else Vector3.ZERO


func has_available_bush(npc: Node) -> bool:
	for b in bushes:
		if is_instance_valid(b) and b.is_harvestable(npc):
			return true
	return false


func has_nearby_bush(pos: Vector3, max_dist: float, npc: Node) -> bool:
	var max_d2 := max_dist * max_dist
	for b in bushes:
		if is_instance_valid(b) and b.is_harvestable(npc) and pos.distance_squared_to(b.global_position) <= max_d2:
			return true
	return false


func claim_nearest_bush_within(from_pos: Vector3, max_dist: float, npc: Node) -> int:
	var best: BushEntity = null
	var best_dist := max_dist * max_dist
	for b in bushes:
		if is_instance_valid(b) and b.is_harvestable(npc):
			var d := from_pos.distance_squared_to(b.global_position)
			if d <= best_dist:
				best_dist = d
				best = b
	if best != null:
		best.claimed_by = npc
		return best.bush_id
	return -1


func request_child_birth(parent_a: Node, parent_b: Node) -> void:
	if npcs.size() < MAX_POPULATION:
		child_born_requested.emit(parent_a, parent_b)


# --- Mine Vein Reservations ---

func _find_mine(mine_id: int) -> MineNode:
	for mn in mine_nodes:
		if is_instance_valid(mn) and mn.mine_id == mine_id:
			return mn
	return null


func claim_nearest_mine(from_pos: Vector3, npc: Node, prefer_kind: String = "") -> int:
	var best: MineNode = null
	var best_score := INF
	for mn in mine_nodes:
		if is_instance_valid(mn) and mn.is_minable_by(npc, tech_tree):
			var d := from_pos.distance_squared_to(mn.global_position)
			if not prefer_kind.is_empty() and mn.get_item_kind() == prefer_kind:
				d *= 0.25
			if d < best_score:
				best_score = d
				best = mn
	if best != null:
		best.claimed_by = npc
		return best.mine_id
	return -1


func complete_mine_dig(mine_id: int, npc: Node) -> String:
	var mn := _find_mine(mine_id)
	if mn == null:
		return "stone"
	var actor: String = npc.npc_name if npc != null and is_instance_valid(npc) else ""
	var knows_deep := npc != null and is_instance_valid(npc) and npc.has_method("knows_tech") and bool(npc.knows_tech("deep_mining"))
	var res_kind: String = mn.extract_one(self, actor, knows_deep)
	if planet_terrain != null:
		var cid: int = planet_terrain.get_cell_index(mn.global_position.normalized())
		var top_l: int = planet_terrain.get_highest_solid_layer(cid)
		if top_l > 2:
			dig_terrain_voxel(cid, top_l, actor)
	return res_kind


func dig_terrain_voxel(cid: int, layer: int, actor_name: String = "") -> Dictionary:
	if planet_terrain == null:
		return {"ok": false}
	var res: Dictionary = planet_terrain.dig_voxel(cid, layer)
	if not bool(res.get("ok", false)):
		return res
	var world_pos: Vector3 = res.get("world_pos", Vector3.ZERO)
	if _vfx_root != null:
		VfxFactory.spawn_burst(_vfx_root, world_pos, "stoke")
	var yk: String = str(res.get("yield_kind", "stone"))
	if yk == "copper" or yk == "iron":
		if _vfx_root != null:
			VfxFactory.spawn_burst(_vfx_root, world_pos + world_pos.normalized() * 0.25, "discover")
		if actor_name.is_empty():
			ore_stock += 1
			colony_stats_changed.emit()
		var who: String = actor_name if not actor_name.is_empty() else "Excavation"
		record_world_event("mining", "%s uncovered a %s" % [who, str(res.get("block_name", "Ore Vein"))])
	elif yk == "stone" and actor_name.is_empty():
		stone_stock += 1
		colony_stats_changed.emit()
	_reground_cell_entities(cid)
	return res


func _reground_cell_entities(cid: int) -> void:
	if planet_terrain == null:
		return
	var groups := [trees, bushes, farm_plots, mine_nodes, cairns, animals, npcs]
	for grp in groups:
		for ent in grp:
			if ent is Node3D and is_instance_valid(ent):
				var n3: Node3D = ent as Node3D
				var d: Vector3 = n3.global_position.normalized()
				if planet_terrain.get_cell_index(d) == cid:
					n3.global_position = d * planet_terrain.get_surface_radius(d)
	var zero_xf := Transform3D(Basis().scaled(Vector3.ZERO), Vector3.ZERO)
	if is_instance_valid(_grass_mm) and _grass_mm.multimesh != null:
		for gi in _grass_cell_ids.size():
			if _grass_cell_ids[gi] == cid:
				_grass_mm.multimesh.set_instance_transform(gi, zero_xf)
	if is_instance_valid(_pebble_mm) and _pebble_mm.multimesh != null:
		for pi in _pebble_cell_ids.size():
			if _pebble_cell_ids[pi] == cid:
				_pebble_mm.multimesh.set_instance_transform(pi, zero_xf)


func has_terrain_quarry_target(npc: Node) -> bool:
	if planet_terrain == null:
		return false
	var pos: Vector3 = (npc as Node3D).global_position if npc is Node3D else Vector3.UP * get_planet_radius()
	var tgt: Dictionary = find_terrain_quarry_target(pos, npc)
	return bool(tgt.get("ok", false))


func find_terrain_quarry_target(from_pos: Vector3, _npc: Node) -> Dictionary:
	if planet_terrain == null:
		return {}
	return planet_terrain.find_nearest_diggable_ore_or_stone(from_pos, 22.0)


func complete_terrain_dig(cid: int, layer: int, npc: Node) -> String:
	var actor: String = npc.npc_name if npc != null and is_instance_valid(npc) else ""
	var knows_deep := npc != null and is_instance_valid(npc) and npc.has_method("knows_tech") and bool(npc.knows_tech("deep_mining"))
	var res: Dictionary = dig_terrain_voxel(cid, layer, actor)
	var yk: String = str(res.get("yield_kind", "stone"))
	if (yk == "copper" or yk == "iron") and knows_deep:
		return "ore"
	return "stone"


func release_mine(mine_id: int, npc: Node) -> void:
	var mn := _find_mine(mine_id)
	if mn != null and mn.claimed_by == npc:
		mn.claimed_by = null


func get_mine_pos(mine_id: int) -> Vector3:
	var mn := _find_mine(mine_id)
	return mn.global_position if mn != null else Vector3.ZERO


func get_mine_hardness(mine_id: int) -> float:
	var mn := _find_mine(mine_id)
	return mn.hardness if mn != null else 0.5


func has_available_mine(npc: Node) -> bool:
	for mn in mine_nodes:
		if is_instance_valid(mn) and mn.is_minable_by(npc, tech_tree):
			return true
	return false


func describe_drop_context(pos: Vector3, dragged_npc: Node) -> Dictionary:
	var site := get_active_construction_site()
	if site != null and pos.distance_to(site.global_position) <= 2.6:
		return {"label": "Drop at %s Site (Build)" % site.display_name, "target": "build"}
	if not tech_tree.active_tech_id.is_empty() and pos.distance_to(research_pos) <= 2.4:
		return {"label": "Drop to Experiment & Research", "target": "research"}
	if is_building_completed("bakery") and pos.distance_to(pantry_pos) <= 2.7:
		return {"label": "Drop at Market Bakery", "target": "pantry"}
	if is_building_completed("forge") and pos.distance_to(forge_pos) <= 2.7:
		return {"label": "Drop at Village Forge", "target": "forge"}
	if is_building_completed("hearth") and pos.distance_to(campfire_pos) <= 2.7:
		return {"label": "Drop at Campfire Hearth", "target": "campfire"}
	if is_building_completed("stockpile") and pos.distance_to(stockpile_pos) <= 2.5:
		return {"label": "Drop at Camp Stockpile", "target": "pantry"}
	for mn in mine_nodes:
		if is_instance_valid(mn) and mn.remaining > 0 and mn.is_minable_by(null, tech_tree) and pos.distance_to(mn.global_position) <= 2.5:
			return {"label": "Drop at %s (Mine)" % mn.formation_name, "target": "mine"}
	for slot in bed_slots:
		if pos.distance_to(slot["position"]) <= 2.3:
			return {"label": "Drop at Camp Bedroll", "target": "bed"}
	for t in trees:
		if is_instance_valid(t) and t.is_harvestable(null) and pos.distance_to(t.global_position) <= 2.6:
			return {"label": "Drop at %s (Chop)" % t.species, "target": "tree"}
	for b in bushes:
		if is_instance_valid(b) and b.is_harvestable(null) and pos.distance_to(b.global_position) <= 2.4:
			return {"label": "Drop at Berry Bush", "target": "bush"}
	for other in npcs:
		if other != dragged_npc and is_instance_valid(other) and pos.distance_to(other.global_position) <= 2.4:
			return {"label": "Drop near %s (Chat)" % other.npc_name, "target": "social"}
	return {"label": "Drop on Planet", "target": "ground"}
