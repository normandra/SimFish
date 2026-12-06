class_name TreeEntity
extends InspectableEntity
## Ecological tree entity with Seed -> Sapling -> Mature -> Ancient -> Stump lifecycle, hydration states & seed dispersal.

enum Stage { SEED, SAPLING, MATURE, ANCIENT, STUMP }
enum HydrationState { THRIVING, PARCHED, WITHERED, DEAD_SNAG }

const SCENE_OAK := preload("res://assets/kenney/nature-kit/tree_oak.glb")
const SCENE_PINE := preload("res://assets/kenney/nature-kit/tree_pineDefaultA.glb")
const SCENE_DET := preload("res://assets/kenney/nature-kit/tree_detailed.glb")
const SCENE_STUMP := preload("res://assets/kenney/nature-kit/stump_roundDetailed.glb")
const SCENE_SPROUT := preload("res://assets/kenney/nature-kit/plant_bushDetailed.glb")

var tree_id: int = 0
var species: String = "Oak"
var stage: int = Stage.MATURE
var age_days: float = 0.0
var stage_progress: float = 0.0
var soil_fertility: float = 0.8
var moisture: float = 0.75
var generation: int = 1
var seeds_dropped: int = 0
var seed_timer: float = 20.0
var stump_decay: float = 34.0
var hydration: float = 84.0
var hydration_state: int = HydrationState.THRIVING
var biome_name: String = "Temperate Grass"
var claimed_by: Node = null
var base_scale: float = 2.6

var _visual_root: Node3D
var _visual_stage: int = -1
var _visual_hyd_state: int = -1


func setup_tree(
	p_id: int,
	p_species: String,
	p_stage: int,
	p_fertility: float,
	p_moisture: float,
	p_gen: int,
	p_world: Node,
	p_base_scale: float = 2.65
) -> void:
	tree_id = p_id
	species = p_species
	stage = p_stage
	soil_fertility = clampf(p_fertility, 0.2, 1.0)
	moisture = clampf(p_moisture, 0.15, 1.0)
	generation = p_gen
	base_scale = p_base_scale

	match stage:
		Stage.SEED:
			age_days = 0.2
			stage_progress = 0.0
		Stage.SAPLING:
			age_days = randf_range(5.0, 11.0)
			stage_progress = randf_range(0.15, 0.65)
		Stage.MATURE:
			age_days = randf_range(18.0, 32.0)
			stage_progress = randf_range(0.1, 0.7)
			seed_timer = randf_range(10.0, 24.0)
		Stage.ANCIENT:
			age_days = randf_range(42.0, 68.0)
			stage_progress = 1.0
			seed_timer = randf_range(6.0, 16.0)
		Stage.STUMP:
			age_days = 25.0
			stump_decay = 34.0

	_visual_root = Node3D.new()
	_visual_root.name = "VisualRoot"
	add_child(_visual_root)

	setup_pick_collider(0.75, 2.8, 1.85)
	if p_world != null and p_world.get("planet_terrain") != null:
		var ci: Dictionary = p_world.planet_terrain.get_cell_info(global_position)
		biome_name = str(ci.get("biome_name", "Temperate Grass"))
		var init_m: float = float(ci.get("moisture", moisture))
		var init_w: float = float(ci.get("water_access", 0.6))
		hydration = clampf((init_m * 0.7 + init_w * 0.3) * 105.0, 20.0, 100.0)
	_rebuild_visual(p_world)
	_sync_scale()
	_apply_hydration_visual()
	if stage == Stage.SEED:
		record_history("Sprouted from seed (Gen %d)" % generation, p_world)
	else:
		record_history("Grew wild (%s, Gen %d)" % [_stage_name(), generation], p_world)


func _rebuild_visual(world: Node) -> void:
	if _visual_stage == stage:
		return
	_visual_stage = stage
	for c in _visual_root.get_children():
		c.queue_free()

	if stage == Stage.SEED:
		var sprout := SCENE_SPROUT.instantiate()
		sprout.scale = Vector3.ONE * 0.55
		_visual_root.add_child(sprout)
		if world != null and world.has_method("apply_foliage_wind"):
			world.apply_foliage_wind(sprout, tree_id)
	elif stage == Stage.STUMP:
		var stump := SCENE_STUMP.instantiate()
		stump.scale = Vector3.ONE * 1.75
		_visual_root.add_child(stump)
		if world != null and world.has_method("apply_stylized_materials"):
			world.apply_stylized_materials(stump, Color(0.45, 0.30, 0.18))
	else:
		var sc: PackedScene = SCENE_OAK
		if species == "Pine":
			sc = SCENE_PINE
		elif species == "Wildwood":
			sc = SCENE_DET
		var mesh_inst := sc.instantiate()
		_visual_root.add_child(mesh_inst)
		if world != null and world.has_method("apply_foliage_wind"):
			world.apply_foliage_wind(mesh_inst, tree_id)
	_visual_hyd_state = -1
	_apply_hydration_visual()


func _water_need_factor() -> float:
	if species == "Pine":
		return 0.46
	if species == "Wildwood":
		return 0.62
	return 0.72


func _apply_hydration_visual() -> void:
	if _visual_hyd_state == hydration_state or not is_instance_valid(_visual_root):
		return
	_visual_hyd_state = hydration_state
	if stage == Stage.STUMP:
		return
	var target_tint := Color(0.22, 0.48, 0.18)
	var has_override := false
	match hydration_state:
		HydrationState.THRIVING:
			var pal := [
				Color(0.22, 0.48, 0.18),
				Color(0.16, 0.40, 0.20),
				Color(0.28, 0.52, 0.19),
				Color(0.20, 0.44, 0.16),
			]
			target_tint = pal[tree_id % pal.size()]
			has_override = true
		HydrationState.PARCHED:
			target_tint = Color(0.56, 0.48, 0.20)
			has_override = true
		HydrationState.WITHERED:
			target_tint = Color(0.46, 0.30, 0.16)
			has_override = true
		HydrationState.DEAD_SNAG:
			target_tint = Color(0.38, 0.34, 0.30)
			has_override = true
	if not has_override:
		return
	var stack: Array[Node] = [_visual_root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is MeshInstance3D:
			var mi := n as MeshInstance3D
			var m_cnt := mi.mesh.get_surface_count() if mi.mesh != null else 0
			for si in m_cnt:
				var mat := mi.get_surface_override_material(si)
				if mat is ShaderMaterial:
					var sm := mat as ShaderMaterial
					var col_v: Variant = sm.get_shader_parameter("albedo_color")
					if col_v is Color:
						var cur_c: Color = col_v as Color
						if cur_c.g > cur_c.r * 0.90 or hydration_state == HydrationState.DEAD_SNAG:
							sm.set_shader_parameter("albedo_color", target_tint)
		for ch in n.get_children():
			stack.push_back(ch)


func _sync_scale() -> void:
	if not is_instance_valid(_visual_root):
		return
	var s := 1.0
	match stage:
		Stage.SEED:
			s = lerpf(0.60, 1.05, stage_progress)
		Stage.SAPLING:
			s = base_scale * lerpf(0.38, 0.75, stage_progress)
		Stage.MATURE:
			s = base_scale * lerpf(0.88, 1.05, stage_progress)
		Stage.ANCIENT:
			s = base_scale * lerpf(1.15, 1.28, clampf((age_days - 35.0) / 40.0, 0.0, 1.0))
		Stage.STUMP:
			s = 1.0
	_visual_root.scale = Vector3.ONE * s


func step_ecology(sim_dt: float, world: Node, growth_mult: float) -> void:
	if world != null and world.get("planet_terrain") != null:
		var ci: Dictionary = world.planet_terrain.get_cell_info(global_position)
		moisture = float(ci.get("moisture", moisture))
		soil_fertility = float(ci.get("fertility", soil_fertility))
		biome_name = str(ci.get("biome_name", biome_name))
		var rain := 0.0
		if world.has_method("get_weather_at"):
			var w: Dictionary = world.get_weather_at(global_position)
			rain = float(w.get("rain_intensity", 0.0))
		var w_acc := float(ci.get("water_access", 0.5))
		var supply := moisture * 0.72 + w_acc * 0.36 + rain * 0.65
		var effective := maxf(0.0, supply - 0.12) / 0.88
		var target_hyd := clampf(effective / _water_need_factor(), 0.0, 1.0) * 100.0
		if hydration_state != HydrationState.DEAD_SNAG:
			var move_spd := (8.5 if rain > 0.18 else 3.2) * sim_dt
			hydration = move_toward(hydration, target_hyd, move_spd)

	if stage == Stage.STUMP:
		stump_decay -= sim_dt
		if stump_decay <= 0.0 and world != null and world.has_method("remove_decayed_tree"):
			world.remove_decayed_tree(self)
		return

	if hydration_state != HydrationState.DEAD_SNAG:
		var prev_h := hydration_state
		if hydration >= 45.0:
			hydration_state = HydrationState.THRIVING
			if prev_h == HydrationState.PARCHED or prev_h == HydrationState.WITHERED:
				record_history("Revived by rain/moisture", world)
		elif hydration >= 15.0:
			hydration_state = HydrationState.PARCHED
			if prev_h == HydrationState.THRIVING:
				record_history("Parched by drought", world)
		elif hydration >= 2.0:
			hydration_state = HydrationState.WITHERED
			if prev_h != HydrationState.WITHERED:
				record_history("Withered in severe drought", world)
		else:
			hydration_state = HydrationState.DEAD_SNAG
			record_history("Dried up into dead snag", world)
		_apply_hydration_visual()

	var hyd_mult := 1.0
	if hydration_state == HydrationState.PARCHED:
		hyd_mult = 0.35
	elif hydration_state == HydrationState.WITHERED:
		hyd_mult = 0.0
	elif hydration_state == HydrationState.DEAD_SNAG:
		stump_decay -= sim_dt
		if stump_decay <= 0.0 and world != null and world.has_method("remove_decayed_tree"):
			world.remove_decayed_tree(self)
		return

	var rate := sim_dt * soil_fertility * growth_mult * hyd_mult
	age_days += sim_dt * 0.5
	if stage == Stage.ANCIENT and age_days >= 110.0:
		stage = Stage.STUMP
		stage_progress = 0.0
		stump_decay = 34.0
		claimed_by = null
		_rebuild_visual(world)
		_sync_scale()
		record_history("Fell of old age (110+ days)", world)
		return
	if hyd_mult <= 0.0:
		_sync_scale()
		return

	match stage:
		Stage.SEED:
			stage_progress += rate / 10.0
			if stage_progress >= 1.0:
				stage = Stage.SAPLING
				stage_progress = 0.0
				_rebuild_visual(world)
				record_history("Grew into Sapling", world)
		Stage.SAPLING:
			stage_progress += rate / 18.0
			if stage_progress >= 1.0:
				stage = Stage.MATURE
				stage_progress = 0.0
				seed_timer = 16.0
				record_history("Matured into adult %s" % species, world)
		Stage.MATURE:
			stage_progress += rate / 38.0
			if stage_progress >= 1.0:
				stage = Stage.ANCIENT
				stage_progress = 1.0
				record_history("Became an Ancient %s" % species, world)
			if hydration_state == HydrationState.THRIVING:
				seed_timer -= rate
				if seed_timer <= 0.0:
					seed_timer = 26.0
					if world != null and world.has_method("try_disperse_seed_from"):
						if world.try_disperse_seed_from(self):
							seeds_dropped += 1
							record_history("Dispersed seed #%d" % seeds_dropped, world)
		Stage.ANCIENT:
			if hydration_state == HydrationState.THRIVING:
				seed_timer -= rate
				if seed_timer <= 0.0:
					seed_timer = 18.0
					if world != null and world.has_method("try_disperse_seed_from"):
						if world.try_disperse_seed_from(self):
							seeds_dropped += 1
							record_history("Dispersed seed #%d" % seeds_dropped, world)

	_sync_scale()


func is_harvestable(npc: Node) -> bool:
	if stage != Stage.MATURE and stage != Stage.ANCIENT:
		return false
	return claimed_by == null or not is_instance_valid(claimed_by) or claimed_by == npc


func get_wood_yield() -> int:
	if hydration_state == HydrationState.DEAD_SNAG:
		return 1
	return 3 if stage == Stage.ANCIENT else 2


func fell_tree(world: Node, actor_name: String = "") -> int:
	var wood_yield := get_wood_yield()
	stage = Stage.STUMP
	stage_progress = 0.0
	stump_decay = 34.0
	claimed_by = null
	_rebuild_visual(world)
	_sync_scale()
	if not actor_name.is_empty():
		record_history("Felled by %s (yielded %d wood)" % [actor_name, wood_yield], world)
	else:
		record_history("Felled (yielded %d wood)" % wood_yield, world)
	if world != null and world.has_method("try_disperse_seed_from"):
		var count := 2 if wood_yield >= 3 else 1
		for _i in count:
			if world.try_disperse_seed_from(self):
				seeds_dropped += 1
				record_history("Dispersed seed #%d" % seeds_dropped, world)
	return wood_yield


func _stage_name() -> String:
	match stage:
		Stage.SEED:
			return "Sprout"
		Stage.SAPLING:
			return "Sapling"
		Stage.MATURE:
			return "Mature"
		Stage.ANCIENT:
			return "Ancient"
		Stage.STUMP:
			return "Stump"
	return "Tree"


func _hydration_name() -> String:
	match hydration_state:
		HydrationState.THRIVING:
			return "Thriving"
		HydrationState.PARCHED:
			return "Parched"
		HydrationState.WITHERED:
			return "Withered"
		HydrationState.DEAD_SNAG:
			return "Dead Snag"
	return "Thriving"


func get_inspect_data() -> Dictionary:
	var growth_pct := 100.0
	var bar_label := "Growth"
	var bar_color := "green"
	if stage == Stage.SEED or stage == Stage.SAPLING or stage == Stage.MATURE:
		growth_pct = stage_progress * 100.0
	elif stage == Stage.STUMP:
		bar_label = "Decay"
		bar_color = "yellow"
		growth_pct = clampf((1.0 - stump_decay / 34.0) * 100.0, 0.0, 100.0)

	var status_txt := "Sprouting"
	if stage == Stage.STUMP:
		status_txt = "Decomposes in %ds" % int(maxf(1.0, ceilf(stump_decay)))
	elif hydration_state == HydrationState.DEAD_SNAG:
		status_txt = "Dried out (dead wood snag)"
	elif hydration_state == HydrationState.WITHERED:
		status_txt = "Withered (needs rain)"
	elif hydration_state == HydrationState.PARCHED:
		status_txt = "Parched (growth slowed)"
	elif stage == Stage.SAPLING:
		status_txt = "Growing toward canopy"
	elif stage == Stage.MATURE or stage == Stage.ANCIENT:
		status_txt = "Next seed in %ds" % int(maxf(1.0, ceilf(seed_timer)))

	var hyd_color := "blue" if hydration_state == HydrationState.THRIVING else ("yellow" if hydration_state == HydrationState.PARCHED else "red")
	return {
		"kind": "tree",
		"title": "%s (%s)" % [species, _stage_name()],
		"subtitle": "%s • Gen %d • %s" % [biome_name, generation, _hydration_name()],
		"icon_key": "wood",
		"bars": [
			{"label": bar_label, "value": growth_pct, "color": bar_color},
			{"label": "Hydrat", "value": hydration, "color": hyd_color},
		],
		"stats": [
			"Age: %.1f days | Biome: %s" % [age_days, biome_name],
			"Moisture: %d%% | Hydration: %d%%" % [int(round(moisture * 100.0)), int(round(hydration))],
			"Wood Yield: %d logs" % (get_wood_yield() if (stage == Stage.MATURE or stage == Stage.ANCIENT) else 0),
			"Seeds Dropped: %d" % seeds_dropped,
			status_txt,
		],
		"history": get_history_entries(20),
	}
