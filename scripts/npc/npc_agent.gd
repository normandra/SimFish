class_name NpcAgent
extends CharacterBody3D
## Autonomous GOAP-driven colonist with Jolt Physics body, Kenney animations, needs, and drag-and-drop.

const SHADER_RING := preload("res://shaders/selection_ring.gdshader")
const PROP_LOG := preload("res://assets/kenney/survival-kit/tree-log-small.glb")
const PROP_FOOD := preload("res://assets/kenney/food-kit/apple.glb")

const MOVE_SPEED: float = 2.65
const GRAVITY: float = 22.0

var npc_name: String = "Urist"
var trait_name: String = "Blacksmith"
var profession: String = "Blacksmith"
var model_scene: PackedScene

# Survival & social needs (0..100)
var hunger: float = 78.0
var energy: float = 82.0
var warmth: float = 80.0
var social: float = 76.0
var carried_item: String = "" # "", "wood", "food"

# GOAP runtime state
var current_goal_name: String = "Idle"
var current_action_name: String = "Thinking..."
var planned_action_names: PackedStringArray = PackedStringArray()

var _actions: Array[GoapAction] = []
var _plan: Array[GoapAction] = []
var _active_action: GoapAction = null
var _action_started: bool = false
var _replan_cooldown: float = 0.0
var _context_boost_goal: String = ""
var _context_boost_timer: float = 0.0

# A* voxel navigation & jump state
var _waypoints: PackedVector3Array = PackedVector3Array()
var _waypoint_idx: int = 0
var _path_target: Vector3 = Vector3(999, 999, 999)
var _path_refresh_t: float = 0.0
var _jump_cooldown: float = 0.0
var _stuck_timer: float = 0.0
var _last_progress_pos: Vector3 = Vector3.ZERO

# Drag & physics drop state
var is_dragged: bool = false
var _is_falling_after_drag: bool = false
var _drag_velocity: Vector3 = Vector3.ZERO
var _was_in_air: bool = false
var _squash_t: float = 0.0

# Visual & selection state
var _visual_root: Node3D
var _anim_player: AnimationPlayer
var _current_anim: String = ""
var _carried_node: Node3D
var _ring_mesh: MeshInstance3D
var _ring_mat: ShaderMaterial
var _is_selected: bool = false
var _is_hovered: bool = false
var _world: Node


func setup(p_name: String, p_profession: String, p_scene: PackedScene, p_world: Node, seed_offset: float) -> void:
	npc_name = p_name
	profession = p_profession
	trait_name = p_profession
	model_scene = p_scene
	_world = p_world
	# Stagger healthy starting needs so villagers begin actively working their professions
	hunger = clampf(78.0 + sin(seed_offset * 1.7) * 10.0, 64.0, 92.0)
	energy = clampf(82.0 + cos(seed_offset * 2.1) * 10.0, 66.0, 94.0)
	warmth = clampf(80.0 + sin(seed_offset * 2.9) * 10.0, 65.0, 92.0)
	social = clampf(74.0 + cos(seed_offset * 1.3) * 12.0, 60.0, 90.0)


func start_working_immediately() -> void:
	_build_new_plan()
	if not _plan.is_empty():
		_active_action = _plan[0]
		_plan.remove_at(0)
		_action_started = false
		current_action_name = _active_action.display_name
		_refresh_plan_labels()
		var target := _active_action.get_target_position(self, _world)
		var dist_xz := Vector2(global_position.x - target.x, global_position.z - target.z).length()
		if dist_xz <= _active_action.interaction_range and absf(global_position.y - target.y) <= 0.78:
			if _active_action.on_start(self, _world):
				_action_started = true
				face_toward(target, 1.0)
				_play_anim(_active_action.get_active_anim())


func _ready() -> void:
	collision_layer = 2
	collision_mask = 1
	floor_max_angle = deg_to_rad(50.0)

	var col := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.34
	cap.height = 1.25
	col.shape = cap
	col.position = Vector3(0, 0.625, 0)
	add_child(col)

	_visual_root = Node3D.new()
	_visual_root.name = "VisualRoot"
	add_child(_visual_root)

	if model_scene != null:
		var char_inst := model_scene.instantiate()
		char_inst.scale = Vector3.ONE * 1.35
		_visual_root.add_child(char_inst)
		_anim_player = _find_anim_player(char_inst)
		if _world != null and _world.has_method("sanitize_pbr_materials"):
			_world.sanitize_pbr_materials(char_inst)

	VfxFactory.attach_contact_shadow(self, 0.44)

	_carried_node = Node3D.new()
	_carried_node.name = "CarriedProp"
	_carried_node.position = Vector3(0.28, 0.62, 0.24)
	_visual_root.add_child(_carried_node)

	_setup_selection_ring()
	_actions = ColonyActions.create_all()
	_play_anim("idle")


func _setup_selection_ring() -> void:
	_ring_mesh = MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2(1.15, 1.15)
	_ring_mesh.mesh = quad
	_ring_mesh.rotation_degrees.x = -90.0
	_ring_mesh.position = Vector3(0, 0.03, 0)
	_ring_mat = ShaderMaterial.new()
	_ring_mat.shader = SHADER_RING
	_ring_mesh.material_override = _ring_mat
	_ring_mesh.visible = false
	add_child(_ring_mesh)


func _find_anim_player(root: Node) -> AnimationPlayer:
	if root is AnimationPlayer:
		return root as AnimationPlayer
	for c in root.get_children():
		var found := _find_anim_player(c)
		if found != null:
			return found
	return null


func _play_anim(anim_name: String) -> void:
	if _anim_player == null:
		return
	var resolved := anim_name
	if not _anim_player.has_animation(resolved):
		resolved = "idle" if _anim_player.has_animation("idle") else ""
	if resolved.is_empty() or _current_anim == resolved:
		return
	_current_anim = resolved
	var anim := _anim_player.get_animation(resolved)
	if anim != null and resolved in ["idle", "walk", "sit", "fall", "interact-right", "attack-melee-right", "emote-yes"]:
		anim.loop_mode = Animation.LOOP_LINEAR
	_anim_player.play(resolved, 0.14)


func set_selected(selected: bool) -> void:
	_is_selected = selected
	_refresh_ring()


func set_hovered(hovered: bool) -> void:
	_is_hovered = hovered
	_refresh_ring()


func _refresh_ring() -> void:
	if not is_instance_valid(_ring_mesh):
		return
	_ring_mesh.visible = _is_selected or _is_hovered
	if _is_selected:
		_ring_mat.set_shader_parameter("ring_color", Color(1.0, 0.80, 0.24, 0.95))
	elif _is_hovered:
		_ring_mat.set_shader_parameter("ring_color", Color(0.35, 0.90, 0.88, 0.72))


func set_carried_item(item_kind: String) -> void:
	carried_item = item_kind
	for c in _carried_node.get_children():
		c.queue_free()
	if item_kind == "wood":
		var log_mesh := PROP_LOG.instantiate()
		log_mesh.scale = Vector3.ONE * 0.72
		log_mesh.rotation_degrees = Vector3(15, 35, 75)
		_carried_node.add_child(log_mesh)
	elif item_kind == "food":
		var food_mesh := PROP_FOOD.instantiate()
		food_mesh.scale = Vector3.ONE * 0.95
		_carried_node.add_child(food_mesh)


func is_sleeping() -> bool:
	return _active_action != null and _active_action.id == "sleep_bed" and _action_started


func face_toward(target_pos: Vector3, delta: float) -> void:
	var dir := target_pos - global_position
	dir.y = 0.0
	if dir.length_squared() < 0.001:
		return
	var target_yaw := atan2(dir.x, dir.z)
	_visual_root.rotation.y = lerp_angle(_visual_root.rotation.y, target_yaw, minf(1.0, delta * 9.0))


# --- Drag and Drop Lifecycle ---

func begin_drag() -> void:
	is_dragged = true
	_is_falling_after_drag = false
	_was_in_air = true
	_abort_current_plan()
	current_goal_name = "Picked Up"
	current_action_name = "Dangling..."
	planned_action_names = PackedStringArray()
	_play_anim("fall")


func update_drag_target(target_world_pos: Vector3, delta: float) -> void:
	var surface_y := target_world_pos.y
	if _world != null:
		surface_y = maxf(surface_y, _world.get_ground_y(target_world_pos.x, target_world_pos.z))
	var desired := Vector3(
		clampf(target_world_pos.x, -12.5, 12.5),
		surface_y + 1.85,
		clampf(target_world_pos.z, -12.5, 12.5)
	)
	var prev := global_position
	global_position = global_position.lerp(desired, minf(1.0, delta * 18.0))
	if delta > 0.0001:
		_drag_velocity = (global_position - prev) / delta
	# Gentle tilt in direction of drag velocity
	_visual_root.rotation.z = clampf(-_drag_velocity.x * 0.028, -0.32, 0.32)
	_visual_root.rotation.x = clampf(_drag_velocity.z * 0.028, -0.32, 0.32)


func end_drag(world: Node) -> void:
	is_dragged = false
	_is_falling_after_drag = true
	_visual_root.rotation.x = 0.0
	_visual_root.rotation.z = 0.0
	velocity = Vector3(
		clampf(_drag_velocity.x * 0.35, -4.5, 4.5),
		-0.5,
		clampf(_drag_velocity.z * 0.35, -4.5, 4.5)
	)
	_drag_velocity = Vector3.ZERO

	# Contextual boost based on where the user dropped the colonist
	var ctx: Dictionary = world.describe_drop_context(global_position, self)
	match ctx["target"]:
		"bed":
			_context_boost_goal = "rest"
		"pantry":
			_context_boost_goal = "feed" if hunger < 88.0 else "bake_bread"
		"forge":
			_context_boost_goal = "forge_tools"
		"campfire":
			_context_boost_goal = "warm" if warmth < 88.0 else "stoke_fire"
		"tree":
			_context_boost_goal = "stoke_fire"
		"bush":
			_context_boost_goal = "stock_food"
		"social":
			_context_boost_goal = "socialize"
		_:
			_context_boost_goal = ""
	_context_boost_timer = 5.0 if not _context_boost_goal.is_empty() else 0.0
	_replan_cooldown = 0.1


# --- Simulation Step ---

func step(delta: float, sim_scale: float) -> void:
	# Animate squash & stretch recovery even on pause
	if _squash_t > 0.0:
		_squash_t = maxf(0.0, _squash_t - delta * 4.5)
		var s := sin(_squash_t * PI)
		_visual_root.scale = Vector3(1.0 + s * 0.18, 1.0 - s * 0.22, 1.0 + s * 0.18)
	else:
		_visual_root.scale = Vector3.ONE

	if is_dragged:
		return

	# Handle Jolt Physics gravity fall ONLY after drag-drop release
	if _is_falling_after_drag:
		velocity.y -= GRAVITY * delta
		move_and_slide()
		if is_on_floor():
			_was_in_air = false
			_is_falling_after_drag = false
			velocity = Vector3.ZERO
			_squash_t = 1.0
			_play_anim("idle")
			if _world != null:
				VfxFactory.spawn_burst(_world.get_vfx_root(), global_position + Vector3(0, 0.08, 0), "land")
		return

	if sim_scale <= 0.0:
		if _anim_player != null:
			_anim_player.speed_scale = 0.0
		return

	var sim_dt := delta * sim_scale
	if _anim_player != null:
		_anim_player.speed_scale = minf(2.0, sim_scale)

	_tick_needs(sim_dt)
	if _context_boost_timer > 0.0:
		_context_boost_timer -= sim_dt
		if _context_boost_timer <= 0.0:
			_context_boost_goal = ""

	_replan_cooldown = maxf(0.0, _replan_cooldown - sim_dt)
	_jump_cooldown = maxf(0.0, _jump_cooldown - sim_dt)
	_path_refresh_t = maxf(0.0, _path_refresh_t - sim_dt)
	_tick_goap(sim_dt)


func _tick_needs(sim_dt: float) -> void:
	var night_mult := 1.45 if (_world != null and _world.lighting.is_night()) else 1.0
	var is_eating := _active_action != null and _active_action.id == "eat_pantry" and _action_started
	var is_sleeping_now := is_sleeping()

	if not is_eating:
		hunger = maxf(0.0, hunger - 1.35 * sim_dt)
	if not is_sleeping_now:
		energy = maxf(0.0, energy - 1.05 * night_mult * sim_dt)

	# Campfire ambient warmth gradient
	var near_lit_fire := false
	if _world != null and _world.campfire_fuel > 8.0:
		var fire_dist := global_position.distance_to(_world.campfire_pos)
		if fire_dist < 3.6:
			near_lit_fire = true
			warmth = minf(100.0, warmth + 6.5 * sim_dt)

	if not near_lit_fire:
		warmth = maxf(0.0, warmth - 1.25 * night_mult * sim_dt)

	social = maxf(0.0, social - 0.95 * sim_dt)


func _tick_goap(sim_dt: float) -> void:
	# Interrupt low-priority wander or chores immediately if a survival need becomes critical
	if _active_action != null and _active_action.id in ["wander", "work_forge", "bake_market"]:
		if hunger < 40.0 or energy < 36.0 or warmth < 38.0 or social < 38.0:
			_abort_current_plan()

	if _active_action == null and _plan.is_empty():
		if _replan_cooldown <= 0.0:
			_build_new_plan()
		return

	if _active_action == null and not _plan.is_empty():
		_active_action = _plan[0]
		_plan.remove_at(0)
		_action_started = false
		current_action_name = _active_action.display_name
		_refresh_plan_labels()

	if _active_action == null:
		return

	var target := _active_action.get_target_position(self, _world)
	var dist_xz := Vector2(global_position.x - target.x, global_position.z - target.z).length()

	if not _action_started:
		if dist_xz > _active_action.interaction_range or absf(global_position.y - target.y) > 0.78:
			_move_toward(target, sim_dt)
			return
		# Arrived in range
		velocity = Vector3.ZERO
		face_toward(target, sim_dt * 4.0)
		if not _active_action.on_start(self, _world):
			_abort_current_plan()
			_replan_cooldown = 0.25
			return
		_action_started = true
		_play_anim(_active_action.get_active_anim())

	var status := _active_action.perform(self, _world, sim_dt)
	if status == GoapAction.Status.RUNNING:
		_play_anim(_active_action.get_active_anim())
	elif status == GoapAction.Status.COMPLETED:
		_active_action = null
		_action_started = false
		_refresh_plan_labels()
		if _plan.is_empty():
			_play_anim("idle")
			current_action_name = "Idle"
	else:
		_abort_current_plan()
		_replan_cooldown = 0.35


func _move_toward(target: Vector3, sim_dt: float) -> void:
	# Recompute A* voxel path when target changes or refresh interval elapses
	if _world != null and (_path_refresh_t <= 0.0 or _path_target.distance_to(target) > 0.75 or _waypoints.is_empty()):
		_path_target = target
		_path_refresh_t = 0.85
		_waypoints = _world.find_path(global_position, target)
		_waypoint_idx = 0
		# Skip waypoints we already stand inside
		while _waypoint_idx < _waypoints.size() - 1:
			var wp := _waypoints[_waypoint_idx]
			if Vector2(global_position.x - wp.x, global_position.z - wp.z).length() < 0.55:
				_waypoint_idx += 1
			else:
				break

	var steer_target := target
	if _waypoint_idx < _waypoints.size():
		var wp := _waypoints[_waypoint_idx]
		if Vector2(global_position.x - wp.x, global_position.z - wp.z).length() < 0.48 and _waypoint_idx < _waypoints.size() - 1:
			_waypoint_idx += 1
			wp = _waypoints[_waypoint_idx]
		if _waypoint_idx < _waypoints.size() - 1:
			steer_target = wp

	var to_target := steer_target - global_position
	to_target.y = 0.0
	var len_xz := to_target.length()
	if len_xz < 0.01:
		return
	var dir := to_target / len_xz

	# Gentle separation from campfire center and other colonists
	if _world != null:
		var from_fire: Vector3 = global_position - _world.campfire_pos
		from_fire.y = 0.0
		var fire_d: float = from_fire.length()
		if fire_d > 0.01 and fire_d < 1.05:
			dir += from_fire.normalized() * (1.05 - fire_d) * 1.4
		for other in _world.npcs:
			if other == self or not is_instance_valid(other) or other.is_dragged:
				continue
			var sep: Vector3 = global_position - other.global_position
			sep.y = 0.0
			var d: float = sep.length()
			if d > 0.01 and d < 0.75:
				dir += sep.normalized() * (0.75 - d) * 1.0

	dir.y = 0.0
	if dir.length_squared() > 0.001:
		dir = dir.normalized()

	# Detect stuck condition and recover with hop + repath
	if Vector2(global_position.x - _last_progress_pos.x, global_position.z - _last_progress_pos.z).length() < 0.14:
		_stuck_timer += sim_dt
		if _stuck_timer >= 0.85:
			_stuck_timer = 0.0
			_path_refresh_t = 0.0
			if is_on_floor() and _jump_cooldown <= 0.0:
				velocity.y = 8.4
				_jump_cooldown = 0.45
	else:
		_stuck_timer = 0.0
		_last_progress_pos = global_position

	# Real Jolt Physics jumping up 0.5m step slabs and 1.0m voxel ledges
	if _world != null and is_on_floor() and _jump_cooldown <= 0.0:
		var here_y: float = _world.get_ground_y(global_position.x, global_position.z)
		var ahead_y: float = _world.get_ground_y(global_position.x + dir.x * 0.56, global_position.z + dir.z * 0.56)
		var next_wp_y: float = steer_target.y
		var climb_dh := maxf(ahead_y - here_y, next_wp_y - global_position.y)
		if climb_dh > 0.10 and climb_dh <= 1.12:
			velocity.y = 6.5 if climb_dh <= 0.56 else 8.8
			_jump_cooldown = 0.42

	velocity.x = dir.x * MOVE_SPEED
	velocity.z = dir.z * MOVE_SPEED
	var phys_dt := minf(0.05, get_process_delta_time())
	if is_on_floor() and velocity.y <= 0.0:
		velocity.y = -1.5
	else:
		velocity.y -= GRAVITY * phys_dt
	move_and_slide()

	# Keep inside diorama meadow bounds
	global_position.x = clampf(global_position.x, -12.2, 12.2)
	global_position.z = clampf(global_position.z, -12.2, 12.2)

	face_toward(global_position + dir, sim_dt)
	_play_anim("jump" if not is_on_floor() and velocity.y > 0.5 else "walk")


func _abort_current_plan() -> void:
	if _active_action != null:
		_active_action.on_abort(self, _world)
	_active_action = null
	_action_started = false
	_plan.clear()
	_waypoints.clear()
	_waypoint_idx = 0
	current_action_name = "Re-planning"
	_refresh_plan_labels()


func _build_world_state() -> Dictionary:
	return {
		"is_hungry": hunger < 62.0,
		"is_tired": energy < 58.0,
		"is_cold": warmth < 60.0,
		"is_lonely": social < 58.0,
		"camp_has_food": _world != null and _world.food_stock > 0,
		"pantry_stocked": _world != null and _world.food_stock >= 4,
		"camp_fire_low": _world != null and _world.campfire_fuel < 45.0,
		"fire_stocked": _world != null and _world.campfire_fuel >= 52.0,
		"has_wood": carried_item == "wood",
		"has_food_item": carried_item == "food",
		"worked_forge": false,
		"worked_bakery": false,
		"patrolled": false,
	}


func _build_candidate_goals() -> Array[GoapGoal]:
	var goals: Array[GoapGoal] = []

	var hunger_prio := maxf(0.0, 100.0 - hunger) * (1.35 if hunger < 35.0 else 1.0)
	if _context_boost_goal == "feed":
		hunger_prio += 48.0
	if hunger < 72.0 or _context_boost_goal == "feed":
		goals.append(GoapGoal.new("feed", "Stay Fed", {"is_hungry": false}, hunger_prio))

	var night_sleep_bonus := 16.0 if (_world != null and _world.lighting.is_night()) else 0.0
	var energy_prio := maxf(0.0, 100.0 - energy) + night_sleep_bonus
	if _context_boost_goal == "rest":
		energy_prio += 48.0
	if energy < 68.0 or _context_boost_goal == "rest":
		goals.append(GoapGoal.new("rest", "Rest & Sleep", {"is_tired": false}, energy_prio))

	var warmth_prio := maxf(0.0, 100.0 - warmth) * (1.25 if warmth < 35.0 else 0.98)
	if _context_boost_goal == "warm":
		warmth_prio += 48.0
	if warmth < 70.0 or _context_boost_goal == "warm":
		goals.append(GoapGoal.new("warm", "Warm Up", {"is_cold": false}, warmth_prio))

	var social_prio := maxf(0.0, 100.0 - social) * 0.92
	if _context_boost_goal == "socialize":
		social_prio += 52.0
	if social < 68.0 or _context_boost_goal == "socialize":
		goals.append(GoapGoal.new("socialize", "Socialize", {"is_lonely": false}, social_prio))

	# Camp upkeep chores (stock pantry & stoke fire)
	if _world != null and (_world.food_stock < 4 or carried_item == "food" or _context_boost_goal == "stock_food"):
		var stock_prio := 42.0 - float(_world.food_stock) * 5.0
		if carried_item == "food":
			stock_prio += 35.0
		if _context_boost_goal == "stock_food":
			stock_prio += 55.0
		goals.append(GoapGoal.new("stock_food", "Stock Pantry", {"pantry_stocked": true}, maxf(18.0, stock_prio)))

	if _world != null and (_world.campfire_fuel < 52.0 or carried_item == "wood" or _context_boost_goal == "stoke_fire"):
		var fire_prio: float = (55.0 - float(_world.campfire_fuel)) * 0.85
		if carried_item == "wood":
			fire_prio += 38.0
		if _context_boost_goal == "stoke_fire":
			fire_prio += 55.0
		goals.append(GoapGoal.new("stoke_fire", "Tend Hearth", {"fire_stocked": true}, maxf(16.0, fire_prio)))

	if carried_item == "wood":
		goals.append(GoapGoal.new("deliver_wood", "Stoke Hearth", {"has_wood": false}, 42.0))
	if carried_item == "food":
		goals.append(GoapGoal.new("deliver_food_carry", "Stock Market", {"has_food_item": false}, 42.0))

	# Signature profession crafts keep the village bustling when needs are healthy
	match profession:
		"Blacksmith":
			var fp := 36.0 + (45.0 if _context_boost_goal == "forge_tools" else 0.0)
			goals.append(GoapGoal.new("forge_tools", "Smithing (Forge)", {"worked_forge": true}, fp))
		"Baker":
			var bp := 36.0 + (45.0 if _context_boost_goal == "bake_bread" else 0.0)
			goals.append(GoapGoal.new("bake_bread", "Baking (Market)", {"worked_bakery": true}, bp))
		"Lumberjack":
			goals.append(GoapGoal.new("stoke_fire", "Logging (Forest)", {"fire_stocked": true}, 36.0))
			goals.append(GoapGoal.new("chop_wood", "Chop Timber", {"has_wood": true}, 28.0))
		"Forager":
			goals.append(GoapGoal.new("stock_food", "Foraging (Orchard)", {"pantry_stocked": true}, 36.0))
			goals.append(GoapGoal.new("forage_berries", "Gather Berries", {"has_food_item": true}, 28.0))
		"Hearth Keeper":
			goals.append(GoapGoal.new("stoke_fire", "Tend Hearth", {"fire_stocked": true}, 34.0))
			goals.append(GoapGoal.new("socialize", "Greet Villagers", {"is_lonely": false}, 30.0))

	if _context_boost_goal == "forge_tools":
		goals.append(GoapGoal.new("forge_tools", "Forge Tools", {"worked_forge": true}, 82.0))
	elif _context_boost_goal == "bake_bread":
		goals.append(GoapGoal.new("bake_bread", "Bake Bread", {"worked_bakery": true}, 82.0))

	# Fallback leisurely stroll
	goals.append(GoapGoal.new("patrol", "Explore Camp", {"patrolled": true}, 5.0))

	goals.sort_custom(func(a: GoapGoal, b: GoapGoal) -> bool:
		return a.priority > b.priority
	)
	return goals


func _build_new_plan() -> void:
	var state := _build_world_state()
	var goals := _build_candidate_goals()
	for g in goals:
		var candidate_plan := GoapPlanner.plan(self, _world, state, g, _actions)
		if not candidate_plan.is_empty():
			_plan = candidate_plan
			current_goal_name = g.display_name
			_refresh_plan_labels()
			return
	current_goal_name = "Idle"
	current_action_name = "Waiting"
	planned_action_names = PackedStringArray()
	_play_anim("idle")


func _refresh_plan_labels() -> void:
	var names := PackedStringArray()
	if _active_action != null:
		names.append(_active_action.display_name)
	for a in _plan:
		names.append(a.display_name)
	planned_action_names = names
