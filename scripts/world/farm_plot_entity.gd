class_name FarmPlotEntity
extends InspectableEntity
## Arable farm plot with Tilled -> Seeded -> Sprouting -> Ripe -> Wilted lifecycle & farmer chronicle.

enum PlotState { TILLED, SEEDED, SPROUTING, RIPE, WILTED }

const SCENE_BUSH := preload("res://assets/kenney/nature-kit/plant_bushDetailed.glb")
const SCENE_WHEAT := preload("res://assets/kenney/food-kit/apple.glb")

var plot_id: int = 0
var state: int = PlotState.TILLED
var growth_progress: float = 0.0
var hydration: float = 78.0
var soil_fertility: float = 0.78
var moisture: float = 0.65
var biome_name: String = "Temperate Grass"
var harvests_completed: int = 0
var claimed_by: Node = null

var _soil_mesh: MeshInstance3D
var _crop_root: Node3D
var _crop_mats: Array[StandardMaterial3D] = []
var _last_visual_state: int = -1


func setup_plot(p_id: int, p_world: Node, actor_name: String = "") -> void:
	plot_id = p_id
	_soil_mesh = MeshInstance3D.new()
	_soil_mesh.name = "TilledSoil"
	var soil_box := BoxMesh.new()
	soil_box.size = Vector3(1.55, 0.14, 1.55)
	_soil_mesh.mesh = soil_box
	_soil_mesh.position = Vector3(0.0, 0.05, 0.0)
	var sm := StandardMaterial3D.new()
	sm.albedo_color = Color(0.32, 0.21, 0.12)
	sm.roughness = 0.94
	_soil_mesh.material_override = sm
	add_child(_soil_mesh)

	_crop_root = Node3D.new()
	_crop_root.name = "CropsRoot"
	_crop_root.position = Vector3(0.0, 0.12, 0.0)
	add_child(_crop_root)

	_crop_mats.clear()
	for rx in [-0.42, 0.0, 0.42]:
		for rz in [-0.38, 0.38]:
			var tuft := MeshInstance3D.new()
			var cone := CylinderMesh.new()
			cone.top_radius = 0.03
			cone.bottom_radius = 0.11
			cone.height = 0.56
			tuft.mesh = cone
			tuft.position = Vector3(rx, 0.24, rz)
			var cm := StandardMaterial3D.new()
			cm.albedo_color = Color(0.28, 0.62, 0.22)
			cm.roughness = 0.85
			tuft.material_override = cm
			_crop_mats.append(cm)
			_crop_root.add_child(tuft)

	if p_world != null and p_world.get("planet_terrain") != null:
		var ci: Dictionary = p_world.planet_terrain.get_cell_info(global_position)
		biome_name = str(ci.get("biome_name", "Temperate Grass"))
		moisture = float(ci.get("moisture", 0.65))
		soil_fertility = clampf(float(ci.get("fertility", 0.78)), 0.20, 1.0)
		hydration = clampf((moisture * 0.7 + float(ci.get("water_access", 0.6)) * 0.3) * 105.0, 20.0, 100.0)

	setup_pick_collider(0.95, 1.15, 1.2)
	_sync_visuals()
	if actor_name.is_empty():
		record_history("Plot tilled", p_world)
	else:
		record_history("Tilled by %s" % actor_name, p_world)
		if p_world != null and p_world.has_method("record_world_event"):
			p_world.record_world_event("build", "%s tilled a farm plot" % actor_name, self)


func _sync_visuals() -> void:
	if not is_instance_valid(_crop_root):
		return
	_last_visual_state = state
	match state:
		PlotState.TILLED:
			_crop_root.visible = false
		PlotState.SEEDED:
			_crop_root.visible = true
			_crop_root.scale = Vector3(1.0, 0.26, 1.0)
			for cm in _crop_mats:
				cm.albedo_color = Color(0.36, 0.52, 0.22)
		PlotState.SPROUTING:
			_crop_root.visible = true
			_crop_root.scale = Vector3(1.0, lerpf(0.45, 0.90, clampf(growth_progress, 0.0, 1.0)), 1.0)
			for cm in _crop_mats:
				cm.albedo_color = Color(0.26, 0.64, 0.24)
		PlotState.RIPE:
			_crop_root.visible = true
			_crop_root.scale = Vector3(1.05, 1.18, 1.05)
			for cm in _crop_mats:
				cm.albedo_color = Color(0.90, 0.74, 0.22)
		PlotState.WILTED:
			_crop_root.visible = true
			_crop_root.scale = Vector3(0.92, 0.45, 0.92)
			for cm in _crop_mats:
				cm.albedo_color = Color(0.48, 0.34, 0.16)


func step_ecology(sim_dt: float, world: Node, growth_mult: float) -> void:
	if world != null and world.get("planet_terrain") != null:
		var ci: Dictionary = world.planet_terrain.get_cell_info(global_position)
		moisture = float(ci.get("moisture", moisture))
		soil_fertility = clampf(float(ci.get("fertility", soil_fertility)), 0.20, 1.0)
		biome_name = str(ci.get("biome_name", biome_name))
		var rain := 0.0
		if world.has_method("get_weather_at"):
			var w: Dictionary = world.get_weather_at(global_position)
			rain = float(w.get("rain_intensity", 0.0))
		var w_acc := float(ci.get("water_access", 0.5))
		var supply := moisture * 0.72 + w_acc * 0.36 + rain * 0.68
		var effective := maxf(0.0, supply - 0.10) / 0.90
		var target_hyd := clampf(effective / 0.62, 0.0, 1.0) * 100.0
		var rate_spd := (10.0 if rain > 0.18 else 2.4) * sim_dt
		hydration = move_toward(hydration, target_hyd, rate_spd)

	if state == PlotState.TILLED or state == PlotState.RIPE:
		_sync_visuals()
		return

	if hydration < 18.0:
		if state != PlotState.WILTED:
			state = PlotState.WILTED
			record_history("Crops wilted from drought", world)
		_sync_visuals()
		return

	if state == PlotState.WILTED and hydration >= 38.0:
		state = PlotState.SPROUTING
		record_history("Crops revived by water", world)

	var hyd_factor := clampf(hydration / 65.0, 0.35, 1.25)
	growth_progress += (sim_dt / 14.0) * soil_fertility * growth_mult * hyd_factor
	if state == PlotState.SEEDED and growth_progress >= 0.25:
		state = PlotState.SPROUTING
	if growth_progress >= 1.0:
		growth_progress = 1.0
		if state != PlotState.RIPE:
			state = PlotState.RIPE
			record_history("Crops ripened for harvest", world)
	_sync_visuals()


func sow(actor_name: String, world: Node) -> bool:
	if state != PlotState.TILLED:
		return false
	state = PlotState.SEEDED
	growth_progress = 0.0
	claimed_by = null
	_sync_visuals()
	record_history("Sown by %s" % actor_name, world)
	return true


func tend_water(actor_name: String, world: Node) -> bool:
	hydration = minf(100.0, hydration + 55.0)
	if state == PlotState.WILTED:
		state = PlotState.SPROUTING
	claimed_by = null
	_sync_visuals()
	record_history("Watered by %s" % actor_name, world)
	return true


func harvest(actor_name: String, world: Node) -> int:
	if state != PlotState.RIPE:
		return 0
	harvests_completed += 1
	state = PlotState.TILLED
	growth_progress = 0.0
	claimed_by = null
	_sync_visuals()
	var yield_amt := 3
	record_history("Harvested %d food by %s" % [yield_amt, actor_name], world)
	return yield_amt


func needs_tending(npc: Node) -> bool:
	if claimed_by != null and is_instance_valid(claimed_by) and claimed_by != npc:
		return false
	if state == PlotState.TILLED or state == PlotState.WILTED:
		return true
	return (state == PlotState.SEEDED or state == PlotState.SPROUTING) and hydration < 48.0


func is_ripe_for(npc: Node) -> bool:
	if state != PlotState.RIPE:
		return false
	return claimed_by == null or not is_instance_valid(claimed_by) or claimed_by == npc


func _state_label() -> String:
	match state:
		PlotState.TILLED: return "Tilled"
		PlotState.SEEDED: return "Seeded"
		PlotState.SPROUTING: return "Growing"
		PlotState.RIPE: return "Ripe"
		PlotState.WILTED: return "Wilted"
	return "Plot"


func get_inspect_data() -> Dictionary:
	var hyd_col := "blue" if hydration >= 45.0 else ("yellow" if hydration >= 18.0 else "red")
	return {
		"kind": "farm",
		"title": "Farm Plot #%d (%s)" % [plot_id + 1, _state_label()],
		"subtitle": "Cultivated Field • %s" % biome_name,
		"icon_key": "food",
		"bars": [
			{"label": "Growth", "value": growth_progress * 100.0, "color": "green"},
			{"label": "Hydrat", "value": hydration, "color": hyd_col},
		],
		"stats": [
			"State: %s | Fertility: %d%%" % [_state_label(), int(round(soil_fertility * 100.0))],
			"Biome: %s | Moist: %d%%" % [biome_name, int(round(moisture * 100.0))],
			"Harvests Completed: %d" % harvests_completed,
		],
		"history": get_history_entries(20),
	}
