extends Node3D
## Root controller for SimFish: wires spherical planet world, primitive-to-Iron-Age villagers, globe camera, universal inspection, and HUD.

const COLONIST_SPECS := [
	{"name": "Urist", "profession": "Woodcutter", "scene": preload("res://assets/kenney/mini-characters/character-worker.glb"), "dir": Vector3(-0.18, 0.90, -0.44)},
	{"name": "Mina", "profession": "Gatherer", "scene": preload("res://assets/kenney/mini-characters/character-female-a.glb"), "dir": Vector3(0.36, 0.86, 0.34)},
	{"name": "Bram", "profession": "Miner", "scene": preload("res://assets/kenney/mini-characters/character-male-a.glb"), "dir": Vector3(-0.34, 0.91, -0.10)},
	{"name": "Sera", "profession": "Tinkerer", "scene": preload("res://assets/kenney/mini-characters/character-female-c.glb"), "dir": Vector3(0.04, 0.96, -0.22)},
	{"name": "Dorn", "profession": "Firekeeper", "scene": preload("res://assets/kenney/mini-characters/character-male-d.glb"), "dir": Vector3(0.06, 0.99, 0.14)},
]

var world: ColonyWorld
var rts_camera: RtsCamera
var interaction: NpcInteraction
var hud: ColonyHud
var sim_speed: float = 1.0
var _last_nonzero_speed: float = 1.0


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

	hud = ColonyHud.new()
	hud.name = "ColonyHud"
	hud.setup(world)
	add_child(hud)

	interaction.selection_changed.connect(_on_entity_selected)
	interaction.drag_hint_changed.connect(_on_drag_hint_changed)
	hud.speed_selected.connect(_on_speed_selected)
	hud.time_skip_requested.connect(func() -> void: world.lighting.advance_time_hours(4.0))
	hud.follow_requested.connect(_on_follow_requested)
	hud.close_inspector_requested.connect(func() -> void: interaction.select_entity(null))
	hud.tech_selected.connect(_on_tech_selected)
	hud.build_requested.connect(_on_build_requested)


func _spawn_colonists() -> void:
	var npcs_root := Node3D.new()
	npcs_root.name = "Colonists"
	add_child(npcs_root)

	for i in COLONIST_SPECS.size():
		var spec: Dictionary = COLONIST_SPECS[i]
		var npc := NpcAgent.new()
		npc.name = "Colonist_%s" % spec["name"]
		npc.setup(spec["name"], spec["profession"], spec["scene"], world, float(i + 1))
		npcs_root.add_child(npc)
		var dir: Vector3 = (spec["dir"] as Vector3).normalized()
		npc.global_position = world.get_surface_point(dir) + dir * 0.06
		npc.global_basis = world.get_surface_basis(dir)
		world.npcs.append(npc)
		npc.start_working_immediately()


func _process(delta: float) -> void:
	world.lighting.set_camera_distance(rts_camera.get_camera_distance())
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


func _on_drag_hint_changed(is_visible: bool, hint_text: String) -> void:
	hud.set_drag_hint(is_visible, hint_text)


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


func _on_tech_selected(tech_id: String) -> void:
	if world != null and world.tech_tree != null:
		world.tech_tree.set_active_tech(tech_id)


func _on_build_requested(building_type: String) -> void:
	if world != null:
		var site := world.queue_building(building_type)
		if site != null:
			interaction.select_entity(site)
