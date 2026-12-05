extends Node3D
## Root controller for SimFish: wires diorama world, colonists, orbital camera, Jolt drag-drop, and HUD.

const COLONIST_SPECS := [
	{"name": "Urist", "trait": "Stout Woodcutter", "scene": preload("res://assets/kenney/mini-characters/character-worker.glb"), "pos": Vector3(-1.8, 0.05, 1.5)},
	{"name": "Mina", "trait": "Cheerful Forager", "scene": preload("res://assets/kenney/mini-characters/character-female-a.glb"), "pos": Vector3(1.9, 0.05, 1.3)},
	{"name": "Bram", "trait": "Hearth Keeper", "scene": preload("res://assets/kenney/mini-characters/character-male-a.glb"), "pos": Vector3(-1.5, 0.05, -1.8)},
	{"name": "Sera", "trait": "Night Owl", "scene": preload("res://assets/kenney/mini-characters/character-female-c.glb"), "pos": Vector3(2.2, 0.05, -0.9)},
	{"name": "Dorn", "trait": "Kindred Spirit", "scene": preload("res://assets/kenney/mini-characters/character-male-d.glb"), "pos": Vector3(0.2, 0.05, 2.3)},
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

	interaction.selection_changed.connect(_on_npc_selected)
	interaction.drag_hint_changed.connect(_on_drag_hint_changed)
	hud.speed_selected.connect(_on_speed_selected)
	hud.time_skip_requested.connect(func() -> void: world.lighting.advance_time_hours(4.0))
	hud.follow_requested.connect(_on_follow_requested)
	hud.close_inspector_requested.connect(func() -> void: interaction.select_npc(null))


func _spawn_colonists() -> void:
	var npcs_root := Node3D.new()
	npcs_root.name = "Colonists"
	add_child(npcs_root)

	for i in COLONIST_SPECS.size():
		var spec: Dictionary = COLONIST_SPECS[i]
		var npc := NpcAgent.new()
		npc.name = "Colonist_%s" % spec["name"]
		npc.setup(spec["name"], spec["trait"], spec["scene"], world, float(i + 1))
		npcs_root.add_child(npc)
		var p: Vector3 = spec["pos"]
		npc.global_position = Vector3(p.x, world.get_ground_y(p.x, p.z) + 0.05, p.z)
		world.npcs.append(npc)


func _process(delta: float) -> void:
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
		interaction.select_npc(null)


func _on_npc_selected(npc: Node) -> void:
	hud.set_selected_npc(npc as NpcAgent)


func _on_drag_hint_changed(is_visible: bool, hint_text: String) -> void:
	hud.set_drag_hint(is_visible, hint_text)


func _on_speed_selected(scale_value: float) -> void:
	sim_speed = scale_value
	if scale_value > 0.0:
		_last_nonzero_speed = scale_value


func _on_follow_requested() -> void:
	if interaction.selected_npc != null and is_instance_valid(interaction.selected_npc):
		if rts_camera.is_following():
			rts_camera.clear_follow_target()
		else:
			rts_camera.set_follow_target(interaction.selected_npc)
