extends Node3D
## Root controller for SimFish: distanced primitive pairs building relationships, weapons, families, and emergent scarcity conflicts.

const PAIR_NAMES_AND_MODELS := [
	{"name": "Oog", "scene": preload("res://assets/kenney/mini-characters/character-worker.glb"), "clearing": 0, "side": -1.1},
	{"name": "Ada", "scene": preload("res://assets/kenney/mini-characters/character-female-a.glb"), "clearing": 0, "side": 1.1},
	{"name": "Korg", "scene": preload("res://assets/kenney/mini-characters/character-male-a.glb"), "clearing": 1, "side": -1.1},
	{"name": "Nara", "scene": preload("res://assets/kenney/mini-characters/character-female-c.glb"), "clearing": 1, "side": 1.1},
	{"name": "Tuka", "scene": preload("res://assets/kenney/mini-characters/character-male-d.glb"), "clearing": 2, "side": -1.1},
	{"name": "Luma", "scene": preload("res://assets/kenney/mini-characters/character-female-a.glb"), "clearing": 2, "side": 1.1},
]

const CHILD_NAMES := ["Bram", "Kira", "Dorn", "Sora", "Milo", "Vex", "Tala", "Orin", "Zuri", "Niko"]

const RECRUIT_SPECS := [
	{"name": "Urist", "profession": "Miner", "scene": preload("res://assets/kenney/mini-characters/character-male-a.glb")},
	{"name": "Mina", "profession": "Gatherer", "scene": preload("res://assets/kenney/mini-characters/character-female-c.glb")},
	{"name": "Hal", "profession": "Tinkerer", "scene": preload("res://assets/kenney/mini-characters/character-male-d.glb")},
]

var world: ColonyWorld
var rts_camera: RtsCamera
var interaction: NpcInteraction
var hud: ColonyHud
var sim_speed: float = 1.0
var _last_nonzero_speed: float = 1.0
var _npcs_root: Node3D
var _recruit_idx: int = 0
var _child_idx: int = 0


func _ready() -> void:
	world = ColonyWorld.new()
	world.name = "ColonyWorld"
	add_child(world)

	rts_camera = RtsCamera.new()
	rts_camera.name = "RtsCamera"
	add_child(rts_camera)

	interaction = NpcInteraction.new()
	interaction.name = "NpcInteraction"
	interaction.rts_camera = rts_camera
	interaction.colony_world = world
	add_child(interaction)

	_spawn_colonists()
	world.villager_spawn_requested.connect(_on_villager_spawn_requested)
	world.child_born_requested.connect(_on_child_born_requested)
	world.npc_died.connect(_on_npc_died)

	hud = ColonyHud.new()
	hud.name = "ColonyHud"
	hud.setup(world)
	add_child(hud)

	interaction.selection_changed.connect(_on_entity_selected)
	hud.speed_selected.connect(_on_speed_selected)
	hud.time_skip_requested.connect(func() -> void: world.lighting.advance_time_hours(4.0))
	hud.follow_requested.connect(_on_follow_requested)
	hud.close_inspector_requested.connect(func() -> void: interaction.select_entity(null))
	hud.entity_selected_from_ui.connect(func(ent: Node) -> void: interaction.select_entity(ent as Node3D))
	hud.entity_focus_requested.connect(func(ent: Node) -> void:
		interaction.select_entity(ent as Node3D)
		rts_camera.set_follow_target(ent as Node3D)
	)


func _spawn_colonists() -> void:
	_npcs_root = Node3D.new()
	_npcs_root.name = "Colonists"
	add_child(_npcs_root)

	for i in PAIR_NAMES_AND_MODELS.size():
		var spec: Dictionary = PAIR_NAMES_AND_MODELS[i]
		var c_dir: Vector3 = PlanetTerrain.SPAWN_CLEARING_DIRS[int(spec["clearing"])].normalized()
		var c_basis: Basis = world.get_surface_basis(c_dir)
		var spawn_dir := (c_dir * PlanetTerrain.BASE_RADIUS + c_basis.x * float(spec["side"])).normalized()
		var npc := _create_npc(str(spec["name"]), "Primitive", spec["scene"], spawn_dir, float(i + 1))
		npc.home_pos = world.get_surface_point(c_dir)
	world.record_world_event("dawn", "Six primitives awoke across three clearings")


func _create_npc(
	p_name: String,
	p_prof: String,
	p_scene: PackedScene,
	p_dir: Vector3,
	seed_off: float,
	parent_a: Node = null,
	parent_b: Node = null,
	start_as_child: bool = false
) -> NpcAgent:
	var npc := NpcAgent.new()
	npc.name = "Colonist_%s" % p_name
	npc.is_child = start_as_child
	npc.setup(p_name, p_prof, p_scene, world, seed_off)
	_npcs_root.add_child(npc)
	var dir: Vector3 = p_dir.normalized()
	npc.global_position = world.get_surface_point(dir) + dir * 0.06
	npc.global_basis = world.get_surface_basis(dir)
	npc.home_pos = npc.global_position
	world.npcs.append(npc)
	world.register_person(npc, parent_a, parent_b)
	npc.start_working_immediately()
	return npc


func _on_villager_spawn_requested(spawn_dir: Vector3, role: String) -> void:
	if world.npcs.size() >= ColonyWorld.MAX_POPULATION or _recruit_idx >= RECRUIT_SPECS.size():
		return
	var spec: Dictionary = RECRUIT_SPECS[_recruit_idx]
	_recruit_idx += 1
	var chosen_role: String = spec["profession"] if role.is_empty() else role
	var npc := _create_npc(spec["name"], chosen_role, spec["scene"], spawn_dir, float(world.npcs.size() + 1))
	var up := npc.global_position.normalized()
	VfxFactory.spawn_burst(world.get_vfx_root(), npc.global_position + up * 1.0, "social")
	world.record_world_event("birth", "%s joined the settlement" % npc.npc_name, npc)


func _on_child_born_requested(parent_a: Node, parent_b: Node) -> void:
	if world.npcs.size() >= ColonyWorld.MAX_POPULATION:
		return
	if not is_instance_valid(parent_a) or not is_instance_valid(parent_b):
		return
	var c_name: String = CHILD_NAMES[_child_idx % CHILD_NAMES.size()]
	var spec: Dictionary = PAIR_NAMES_AND_MODELS[(_child_idx + 1) % PAIR_NAMES_AND_MODELS.size()]
	_child_idx += 1
	var pa := parent_a as Node3D
	var pb := parent_b as Node3D
	var mid_dir: Vector3 = ((pa.global_position + pb.global_position) * 0.5).normalized()
	var child := _create_npc(c_name, parent_a.profession, spec["scene"], mid_dir, float(world.npcs.size() + 1), parent_a, parent_b, true)
	child.is_child = true
	child.age_days = 0.0
	child.home_pos = parent_a.home_pos
	child.hunger = 82.0
	child.energy = 85.0
	child.warmth = 85.0
	child.social = 90.0
	child.apply_age_scale()
	child.history.clear()
	child.record_history("Born to %s & %s" % [parent_a.npc_name, parent_b.npc_name], world)

	# Organic kinship: child bonds strongly with parents and warmly with parents' close companions
	child.modify_relationship(parent_a, 70.0)
	child.modify_relationship(parent_b, 70.0)
	parent_a.modify_relationship(child, 70.0)
	parent_b.modify_relationship(child, 70.0)
	for other in world.npcs:
		if other == child or other == parent_a or other == parent_b or not is_instance_valid(other):
			continue
		if parent_a.get_relationship(other) >= 35.0 or parent_b.get_relationship(other) >= 35.0:
			child.modify_relationship(other, 30.0)
			other.modify_relationship(child, 30.0)

	var up := child.global_position.normalized()
	VfxFactory.spawn_burst(world.get_vfx_root(), child.global_position + up * 0.95, "social")
	world.record_world_event("birth", "%s born to %s & %s" % [c_name, parent_a.npc_name, parent_b.npc_name], child)
	world.colony_stats_changed.emit()


func _process(delta: float) -> void:
	world.lighting.set_camera_distance(rts_camera.get_camera_distance())
	if is_instance_valid(rts_camera.camera):
		var cam_pos := rts_camera.camera.global_position
		world.lighting.update_camera_culling(cam_pos)
		if world.weather != null:
			world.weather.update_camera_culling(cam_pos)
	world.step(delta, sim_speed)
	for npc in world.npcs:
		if is_instance_valid(npc):
			npc.step(delta, sim_speed)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("sim_toggle_pause"):
		if sim_speed > 0.0:
			_last_nonzero_speed = sim_speed
			_on_speed_selected(0.0)
		else:
			_on_speed_selected(_last_nonzero_speed)
		hud.set_speed_indicator(sim_speed)
	elif event.is_action_pressed("cam_focus_selected"):
		_on_follow_requested()
	elif event.is_action_pressed("ui_deselect"):
		interaction.select_entity(null)


func _on_entity_selected(entity: Node) -> void:
	hud.set_selected_entity(entity)


func _on_npc_died(npc: Node, cairn: Node) -> void:
	if interaction.selected_entity == npc:
		interaction.select_entity(cairn as Node3D)
		if rts_camera.is_following() and is_instance_valid(cairn):
			rts_camera.set_follow_target(cairn as Node3D)
	elif rts_camera.is_following():
		rts_camera.set_follow_target(cairn as Node3D) if interaction.selected_entity == cairn else null


func _on_speed_selected(scale_value: float) -> void:
	sim_speed = scale_value
	if scale_value > 0.0:
		_last_nonzero_speed = scale_value


func _on_follow_requested() -> void:
	if interaction.selected_entity != null and is_instance_valid(interaction.selected_entity):
		if rts_camera.is_following():
			rts_camera.clear_follow_target()
		else:
			rts_camera.set_follow_target(interaction.selected_entity)
