class_name TreeEntity
extends InspectableEntity
## Ecological tree entity with Seed -> Sapling -> Mature -> Ancient -> Stump lifecycle & natural seed dispersal.

enum Stage { SEED, SAPLING, MATURE, ANCIENT, STUMP }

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
var claimed_by: Node = null
var base_scale: float = 2.6

var _visual_root: Node3D
var _visual_stage: int = -1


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
	_rebuild_visual(p_world)
	_sync_scale()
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
	var rate := sim_dt * soil_fertility * growth_mult
	if stage == Stage.STUMP:
		stump_decay -= sim_dt
		if stump_decay <= 0.0 and world != null and world.has_method("remove_decayed_tree"):
			world.remove_decayed_tree(self)
		return

	age_days += sim_dt * 0.5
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
			seed_timer -= rate
			if seed_timer <= 0.0:
				seed_timer = 26.0
				if world != null and world.has_method("try_disperse_seed_from"):
					if world.try_disperse_seed_from(self):
						seeds_dropped += 1
						record_history("Dispersed seed #%d" % seeds_dropped, world)
		Stage.ANCIENT:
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
	if stage == Stage.SAPLING:
		status_txt = "Growing toward canopy"
	elif stage == Stage.MATURE or stage == Stage.ANCIENT:
		status_txt = "Next seed in %ds" % int(maxf(1.0, ceilf(seed_timer)))
	elif stage == Stage.STUMP:
		status_txt = "Decomposes in %ds" % int(maxf(1.0, ceilf(stump_decay)))

	return {
		"kind": "tree",
		"title": "%s (%s)" % [species, _stage_name()],
		"subtitle": "Tree • Generation %d" % generation,
		"icon_key": "wood",
		"bars": [
			{"label": bar_label, "value": growth_pct, "color": bar_color},
			{"label": "Fertility", "value": soil_fertility * 100.0, "color": "blue"},
		],
		"stats": [
			"Age: %.1f days" % age_days,
			"Moisture: %d%%" % int(round(moisture * 100.0)),
			"Wood Yield: %d logs" % (get_wood_yield() if (stage == Stage.MATURE or stage == Stage.ANCIENT) else 0),
			"Seeds Dropped: %d" % seeds_dropped,
			status_txt,
		],
		"history": get_history_entries(20),
	}
