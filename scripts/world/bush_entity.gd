class_name BushEntity
extends InspectableEntity
## Ecological berry shrub entity tracking fruit count, hydration/drought state, soil fertility, age, and regrowth.

enum HydrationState { THRIVING, PARCHED, WITHERED }

const SCENE_BUSH := preload("res://assets/kenney/nature-kit/plant_bushDetailed.glb")
const SCENE_BUSH_LARGE := preload("res://assets/kenney/nature-kit/plant_bushLarge.glb")
const SCENE_BERRY := preload("res://assets/kenney/food-kit/apple.glb")

var bush_id: int = 0
var age_days: float = 12.0
var berries_count: int = 4
var max_berries: int = 4
var regrow_progress: float = 0.0
var soil_fertility: float = 0.85
var moisture: float = 0.72
var hydration: float = 84.0
var hydration_state: int = HydrationState.THRIVING
var biome_name: String = "Temperate Grass"
var wither_timer: float = 0.0
var claimed_by: Node = null

var _berry_visuals: Array[Node3D] = []
var _foliage_node: Node3D
var _visual_hyd_state: int = -1


func setup_bush(p_id: int, initial_berries: int, p_fertility: float, p_world: Node) -> void:
	bush_id = p_id
	berries_count = clampi(initial_berries, 0, max_berries)
	soil_fertility = clampf(p_fertility, 0.25, 1.0)
	age_days = randf_range(10.0, 22.0)

	var sc := SCENE_BUSH_LARGE if p_id % 2 == 0 else SCENE_BUSH
	var b := sc.instantiate()
	b.scale = Vector3.ONE * 1.45
	_foliage_node = b
	add_child(b)
	if p_world != null and p_world.has_method("apply_foliage_wind"):
		p_world.apply_foliage_wind(b, p_id)
	if p_world != null and p_world.get("planet_terrain") != null:
		var ci: Dictionary = p_world.planet_terrain.get_cell_info(global_position)
		biome_name = str(ci.get("biome_name", "Temperate Grass"))
		moisture = float(ci.get("moisture", 0.72))
		hydration = clampf((moisture * 0.72 + float(ci.get("water_access", 0.6)) * 0.35) * 105.0, 20.0, 100.0)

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
	_apply_hydration_visual()
	setup_pick_collider(0.75, 1.45, 1.50)
	record_history("Took root (%d berries)" % berries_count, p_world)


func _apply_hydration_visual() -> void:
	if _visual_hyd_state == hydration_state or not is_instance_valid(_foliage_node):
		return
	_visual_hyd_state = hydration_state
	var target_tint := Color(0.20, 0.44, 0.16)
	if hydration_state == HydrationState.PARCHED:
		target_tint = Color(0.54, 0.46, 0.18)
	elif hydration_state == HydrationState.WITHERED:
		target_tint = Color(0.42, 0.28, 0.14)
	var stk: Array[Node] = [_foliage_node]
	while not stk.is_empty():
		var n: Node = stk.pop_back()
		if n is MeshInstance3D:
			var mi := n as MeshInstance3D
			var cnt := mi.mesh.get_surface_count() if mi.mesh != null else 0
			for si in cnt:
				var mat := mi.get_surface_override_material(si)
				if mat is ShaderMaterial:
					(mat as ShaderMaterial).set_shader_parameter("albedo_color", target_tint)
		for ch in n.get_children():
			stk.push_back(ch)


func _sync_berry_visuals() -> void:
	for i in _berry_visuals.size():
		if is_instance_valid(_berry_visuals[i]):
			_berry_visuals[i].visible = i < berries_count


func step_ecology(sim_dt: float, growth_mult: float, world: Node = null) -> void:
	age_days += sim_dt * 0.5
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
		var target_hyd := clampf(effective / 0.65, 0.0, 1.0) * 100.0
		hydration = move_toward(hydration, target_hyd, (9.0 if rain > 0.18 else 3.6) * sim_dt)

	var prev_h := hydration_state
	if hydration >= 42.0:
		hydration_state = HydrationState.THRIVING
		if prev_h == HydrationState.PARCHED or prev_h == HydrationState.WITHERED:
			record_history("Revived by rain/moisture", world)
	elif hydration >= 16.0:
		hydration_state = HydrationState.PARCHED
		if prev_h == HydrationState.THRIVING:
			record_history("Parched in drought", world)
	else:
		hydration_state = HydrationState.WITHERED
		if prev_h != HydrationState.WITHERED:
			record_history("Withered from lack of water", world)
	_apply_hydration_visual()

	if hydration_state == HydrationState.WITHERED:
		wither_timer += sim_dt
	else:
		wither_timer = 0.0
	if (wither_timer >= 45.0 or age_days >= 95.0) and world != null and world.has_method("remove_dead_bush"):
		world.remove_dead_bush(self)
		return

	var hyd_mult := 1.0 if hydration_state == HydrationState.THRIVING else (0.30 if hydration_state == HydrationState.PARCHED else 0.0)
	if hyd_mult > 0.0 and berries_count < max_berries:
		regrow_progress += sim_dt * 0.14 * soil_fertility * growth_mult * hyd_mult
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
	var hyd_name := "Thriving" if hydration_state == HydrationState.THRIVING else ("Parched" if hydration_state == HydrationState.PARCHED else "Withered")
	var hyd_col := "blue" if hydration_state == HydrationState.THRIVING else ("yellow" if hydration_state == HydrationState.PARCHED else "red")
	var next_txt := "Bountiful (%d/%d)" % [berries_count, max_berries]
	if hydration_state == HydrationState.WITHERED:
		next_txt = "Withered (needs rain to fruit)"
	elif berries_count < max_berries:
		var eff_rate := maxf(0.02, 0.14 * soil_fertility * (0.30 if hydration_state == HydrationState.PARCHED else 1.0))
		var rem_sec := int(ceilf((1.0 - regrow_progress) / eff_rate))
		next_txt = "Next berry in ~%ds" % maxi(1, rem_sec)
	return {
		"kind": "bush",
		"title": "Berry Shrub",
		"subtitle": "%s • %s" % [biome_name, hyd_name],
		"icon_key": "food",
		"bars": [
			{"label": "Berries", "value": berry_pct, "color": "green"},
			{"label": "Hydrat", "value": hydration, "color": hyd_col},
		],
		"stats": [
			"Age: %.1f days | Biome: %s" % [age_days, biome_name],
			"Moisture: %d%% | Hydration: %d%%" % [int(round(moisture * 100.0)), int(round(hydration))],
			"Ripe Fruit: %d / %d" % [berries_count, max_berries],
			next_txt,
		],
		"history": get_history_entries(20),
	}
