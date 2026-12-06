class_name NpcAgent
extends CharacterBody3D
## Spherical-planet GOAP villager with radial Jolt Physics body, health/mortality, local knowledge, and migration.

signal died(npc: Node, cause: String)

const SHADER_RING := preload("res://shaders/selection_ring.gdshader")
const PROP_LOG := preload("res://assets/kenney/survival-kit/tree-log-small.glb")
const PROP_FOOD := preload("res://assets/kenney/food-kit/apple.glb")
const PROP_STONE := preload("res://assets/kenney/survival-kit/resource-stone.glb")
const WEAPON_CLUB := preload("res://assets/kenney/survival-kit/tree-log-small.glb")
const WEAPON_STONE_AXE := preload("res://assets/kenney/survival-kit/tool-axe.glb")
const WEAPON_IRON_AXE := preload("res://assets/kenney/survival-kit/tool-axe-upgraded.glb")

const MOVE_SPEED: float = 2.65
const GRAVITY: float = 22.0
const MAX_HISTORY: int = 40

var history: PackedStringArray = PackedStringArray()

var npc_name: String = "Urist"
var trait_name: String = "Tinkerer"
var profession: String = "Tinkerer"
var model_scene: PackedScene

# Survival & social needs (0..100)
var hunger: float = 78.0
var energy: float = 82.0
var warmth: float = 80.0
var social: float = 76.0
var carried_item: String = "" # "", "wood", "food", "stone", "ore"

# Emergent relationships, lifecycle, mortality, local knowledge, pockets, and weapons (zero hardcoded tribes)
var health: float = 100.0
var is_dead: bool = false
var max_lifespan_days: float = 84.0
var grief_timer: float = 0.0
var knowledge: TechTree = TechTree.new()
var relationships: Dictionary = {} # instance_id: int -> affinity float [-100..100]
var age_days: float = 16.0
var is_child: bool = false
var person_id: int = 0
var generation: int = 0
var repro_cooldown: float = 22.0
var personal_food: int = 0
var weapon_kind: String = "" # "", "wood_club", "stone_axe", "iron_axe"
var home_pos: Vector3 = Vector3.ZERO
var mounted_vehicle: Node = null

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

# A* spherical navigation & jump state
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
var _weapon_node: Node3D
var _ring_mesh: MeshInstance3D
var _ring_mat: ShaderMaterial
var _is_selected: bool = false
var _is_hovered: bool = false
var _world: Node
var _rel_tick_acc: float = 0.0


func setup(p_name: String, p_profession: String, p_scene: PackedScene, p_world: Node, seed_offset: float) -> void:
	npc_name = p_name
	profession = p_profession
	trait_name = p_profession
	model_scene = p_scene
	_world = p_world
	hunger = clampf(78.0 + sin(seed_offset * 1.7) * 10.0, 64.0, 92.0)
	energy = clampf(82.0 + cos(seed_offset * 2.1) * 10.0, 66.0, 94.0)
	warmth = clampf(80.0 + sin(seed_offset * 2.9) * 10.0, 65.0, 92.0)
	social = clampf(74.0 + cos(seed_offset * 1.3) * 12.0, 60.0, 90.0)
	max_lifespan_days = 76.0 + fposmod(seed_offset * 3.7, 20.0)


func start_working_immediately() -> void:
	align_to_planet_up()
	_build_new_plan()
	if not _plan.is_empty():
		_active_action = _plan[0]
		_plan.remove_at(0)
		_action_started = false
		current_action_name = _active_action.display_name
		_refresh_plan_labels()
		var target := _active_action.get_target_position(self, _world)
		if _is_in_action_range(target, _active_action.interaction_range):
			if _active_action.on_start(self, _world):
				_action_started = true
				face_toward(target, 1.0)
				_play_anim(_active_action.get_active_anim())


func _ready() -> void:
	collision_layer = 2
	collision_mask = 1
	floor_max_angle = deg_to_rad(52.0)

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
		if _world != null and _world.has_method("apply_stylized_materials"):
			_world.apply_stylized_materials(char_inst)

	VfxFactory.attach_contact_shadow(self, 0.44)

	_carried_node = Node3D.new()
	_carried_node.name = "CarriedProp"
	_carried_node.position = Vector3(0.28, 0.62, 0.24)
	_visual_root.add_child(_carried_node)

	_weapon_node = Node3D.new()
	_weapon_node.name = "EquippedWeapon"
	_weapon_node.position = Vector3(-0.34, 0.54, 0.18)
	_visual_root.add_child(_weapon_node)

	if home_pos == Vector3.ZERO:
		home_pos = global_position
	apply_age_scale()

	_setup_selection_ring()
	_actions = ColonyActions.create_all()
	_play_anim("idle")
	align_to_planet_up()
	if history.is_empty():
		record_history("Awoke in the wild", _world)


func _setup_selection_ring() -> void:
	_ring_mesh = MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2(1.15, 1.15)
	_ring_mesh.mesh = quad
	_ring_mesh.rotation_degrees.x = -90.0
	_ring_mesh.position = Vector3(0, 0.05, 0)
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
		if _world != null and _world.has_method("apply_stylized_materials"):
			_world.apply_stylized_materials(log_mesh)
		_carried_node.add_child(log_mesh)
	elif item_kind == "food":
		var food_mesh := PROP_FOOD.instantiate()
		food_mesh.scale = Vector3.ONE * 0.95
		if _world != null and _world.has_method("apply_stylized_materials"):
			_world.apply_stylized_materials(food_mesh)
		_carried_node.add_child(food_mesh)
	elif item_kind == "stone" or item_kind == "ore":
		var st_mesh := PROP_STONE.instantiate()
		st_mesh.scale = Vector3.ONE * 0.85
		if _world != null and _world.has_method("apply_stylized_materials"):
			var tint := Color(0.58, 0.56, 0.52) if item_kind == "stone" else Color(0.76, 0.45, 0.28)
			_world.apply_stylized_materials(st_mesh, tint)
		_carried_node.add_child(st_mesh)


func get_age_scale() -> float:
	if not is_child:
		return 1.0
	return lerpf(0.66, 1.0, clampf(age_days / 6.0, 0.0, 1.0))


func apply_age_scale() -> void:
	if is_instance_valid(_visual_root):
		_visual_root.scale = Vector3.ONE * get_age_scale()


func get_relationship(other: Node) -> float:
	if other == null or not is_instance_valid(other):
		return 0.0
	return float(relationships.get(other.get_instance_id(), 0.0))


func modify_relationship(other: Node, delta_val: float) -> void:
	if other == null or not is_instance_valid(other) or other == self:
		return
	var oid: int = other.get_instance_id()
	var cur: float = float(relationships.get(oid, 0.0))
	relationships[oid] = clampf(cur + delta_val, -100.0, 100.0)


func get_lowest_relationship() -> float:
	if _world == null:
		return 0.0
	var lowest := 0.0
	for other in _world.npcs:
		if other == self or not is_instance_valid(other):
			continue
		var r: float = get_relationship(other)
		if r < lowest:
			lowest = r
	return lowest


func get_top_bonds_text() -> String:
	if _world == null:
		return "None yet"
	var entries: Array[Dictionary] = []
	for other in _world.npcs:
		if other == self or not is_instance_valid(other):
			continue
		var val: float = get_relationship(other)
		if absf(val) >= 4.0:
			entries.append({"name": other.npc_name, "val": val, "abs": absf(val)})
	if entries.is_empty():
		return "Neutral strangers"
	entries.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["abs"]) > float(b["abs"])
	)
	var parts: PackedStringArray = PackedStringArray()
	for i in mini(2, entries.size()):
		var v: int = roundi(float(entries[i]["val"]))
		var sign_str := "+" if v >= 0 else ""
		parts.append("%s %s%d" % [str(entries[i]["name"]), sign_str, v])
	return ", ".join(parts)


func knows_tech(tech_id: String) -> bool:
	return knowledge.is_unlocked(tech_id)


func learn_tech(tech_id: String, reason: String = "") -> bool:
	if knowledge.is_unlocked(tech_id):
		return false
	knowledge.unlock_tech(tech_id)
	if not reason.is_empty():
		record_history(reason, _world)
	return knowledge.is_unlocked(tech_id)


func get_work_speed_mult() -> float:
	return knowledge.get_work_speed_mult()


func get_known_tech_summary() -> String:
	var names := PackedStringArray()
	for td in TechTree.TECH_DEFS:
		var tid: String = td["id"]
		if knowledge.is_unlocked(tid):
			names.append(str(td["name"]))
	if names.is_empty():
		return "None (Primitive)"
	return ", ".join(names)


func get_teachable_tech_for(student: Node) -> String:
	if student == null or not is_instance_valid(student):
		return ""
	for td in TechTree.TECH_DEFS:
		var tid: String = td["id"]
		if knowledge.is_unlocked(tid) and not student.knows_tech(tid) and student.knowledge.can_research(tid):
			return tid
	return ""


func get_desired_weapon_kind() -> String:
	if knows_tech("metallurgy"):
		return "iron_axe"
	if knows_tech("stone_tools"):
		return "stone_axe"
	return "wood_club"


func equip_weapon(kind: String) -> void:
	weapon_kind = kind
	if not is_instance_valid(_weapon_node):
		return
	for c in _weapon_node.get_children():
		c.queue_free()
	var mesh_inst: Node3D = null
	if kind == "wood_club":
		mesh_inst = WEAPON_CLUB.instantiate()
		mesh_inst.scale = Vector3.ONE * 0.72
		mesh_inst.rotation_degrees = Vector3(12, 0, -22)
	elif kind == "stone_axe":
		mesh_inst = WEAPON_STONE_AXE.instantiate()
		mesh_inst.scale = Vector3.ONE * 1.35
		mesh_inst.rotation_degrees = Vector3(25, -20, -15)
	elif kind == "iron_axe":
		mesh_inst = WEAPON_IRON_AXE.instantiate()
		mesh_inst.scale = Vector3.ONE * 1.45
		mesh_inst.rotation_degrees = Vector3(25, -20, -15)
	if mesh_inst != null:
		if _world != null and _world.has_method("apply_stylized_materials"):
			_world.apply_stylized_materials(mesh_inst)
		_weapon_node.add_child(mesh_inst)
		record_history("Equipped %s" % get_weapon_display_name(), _world)


func get_weapon_display_name() -> String:
	match weapon_kind:
		"wood_club": return "Wood Club"
		"stone_axe": return "Stone Axe"
		"iron_axe": return "Iron Axe"
	return "Bare Hands"


func get_combat_power() -> float:
	var base_pwr := 1.0
	match weapon_kind:
		"wood_club": base_pwr = 1.65
		"stone_axe": base_pwr = 2.35
		"iron_axe": base_pwr = 3.25
	return base_pwr * (0.6 if is_child else 1.0)


func record_history(event_text: String, world_ref: Node = null) -> void:
	var w_ref: Node = world_ref if world_ref != null else _world
	var ts: String = "D1 15:21"
	if w_ref != null and w_ref.has_method("get_timestamp"):
		ts = str(w_ref.get_timestamp())
	history.append("[%s] %s" % [ts, event_text])
	while history.size() > MAX_HISTORY:
		history.remove_at(0)


func get_history_entries(limit: int = 20) -> PackedStringArray:
	var out := PackedStringArray()
	var stop_idx := maxi(0, history.size() - limit)
	for i in range(history.size() - 1, stop_idx - 1, -1):
		out.append(history[i])
	return out


func get_inspect_data() -> Dictionary:
	var stage_txt := "Child" if is_child else "Adult"
	var act_txt: String = current_action_name if not current_action_name.is_empty() else current_goal_name
	var hp_line := "HP %d%%" % int(round(health))
	if not weapon_kind.is_empty():
		hp_line += " · %s" % get_weapon_display_name()
	var stats_out: Array[String] = [
		"Now: %s" % act_txt,
		hp_line,
	]
	if not knowledge.unlocked.is_empty():
		stats_out.append("Knows: %s" % get_known_tech_summary())
	var bonds_txt := get_top_bonds_text()
	if bonds_txt != "Neutral strangers":
		stats_out.append("Bonds: %s" % bonds_txt)
	return {
		"kind": "npc",
		"title": npc_name,
		"subtitle": "%s · %s" % [stage_txt, knowledge.get_era_name()],
		"icon_key": "colonist",
		"bars": [
			{"label": "Food", "value": hunger, "color": "green"},
			{"label": "Rest", "value": energy, "color": "blue"},
			{"label": "Warm", "value": warmth, "color": "yellow"},
			{"label": "Chat", "value": social, "color": "red"},
		],
		"stats": stats_out,
		"history": get_history_entries(20),
	}


func is_sleeping() -> bool:
	return _active_action != null and (_active_action.id == "sleep_bed" or _active_action.id == "sleep_ground") and _action_started


func align_to_planet_up() -> void:
	if global_position.length_squared() < 0.01:
		return
	var new_up := global_position.normalized()
	up_direction = new_up
	var cur_up := global_basis.y
	if cur_up.dot(new_up) < 0.9999:
		var rot_q := Quaternion(cur_up, new_up)
		global_basis = Basis(rot_q * global_basis.get_rotation_quaternion()).orthonormalized()


func face_toward(target_pos: Vector3, delta: float) -> void:
	var local_target := to_local(target_pos)
	local_target.y = 0.0
	if local_target.length_squared() < 0.001:
		return
	var target_yaw := atan2(local_target.x, local_target.z)
	_visual_root.rotation.y = lerp_angle(_visual_root.rotation.y, target_yaw, minf(1.0, delta * 9.0))


func _tangent_distance(a: Vector3, b: Vector3) -> float:
	var up := a.normalized() if a.length_squared() > 0.01 else Vector3.UP
	var diff := b - a
	diff -= up * diff.dot(up)
	return diff.length()


func _is_in_action_range(target: Vector3, max_range: float) -> bool:
	return _tangent_distance(global_position, target) <= max_range and absf(global_position.length() - target.length()) <= 0.85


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
	var dir := target_world_pos.normalized() if target_world_pos.length_squared() > 0.01 else Vector3.UP
	var surf_r := PlanetTerrain.BASE_RADIUS
	if _world != null:
		surf_r = _world.get_surface_radius(dir)
	var desired := dir * (surf_r + 1.85)
	var prev := global_position
	global_position = global_position.lerp(desired, minf(1.0, delta * 18.0))
	align_to_planet_up()
	if delta > 0.0001:
		_drag_velocity = (global_position - prev) / delta
	var local_v := global_basis.inverse() * _drag_velocity
	_visual_root.rotation.z = clampf(-local_v.x * 0.025, -0.32, 0.32)
	_visual_root.rotation.x = clampf(local_v.z * 0.025, -0.32, 0.32)


func end_drag(world: Node) -> void:
	is_dragged = false
	_is_falling_after_drag = true
	_visual_root.rotation.x = 0.0
	_visual_root.rotation.z = 0.0
	var up := global_position.normalized()
	var tang_v := _drag_velocity - up * _drag_velocity.dot(up)
	velocity = tang_v.limit_length(4.5) - up * 0.5
	_drag_velocity = Vector3.ZERO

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
		"mine":
			_context_boost_goal = "mine"
		"research":
			_context_boost_goal = "research"
		"build":
			_context_boost_goal = "build"
		"social":
			_context_boost_goal = "socialize"
		_:
			_context_boost_goal = ""
	_context_boost_timer = 5.0 if not _context_boost_goal.is_empty() else 0.0
	_replan_cooldown = 0.1


# --- Simulation Step ---

func step(delta: float, sim_scale: float) -> void:
	if is_dead:
		return
	var base_sc := get_age_scale()
	if _squash_t > 0.0:
		_squash_t = maxf(0.0, _squash_t - delta * 4.5)
		var s := sin(_squash_t * PI)
		_visual_root.scale = Vector3(1.0 + s * 0.18, 1.0 - s * 0.22, 1.0 + s * 0.18) * base_sc
	else:
		_visual_root.scale = Vector3.ONE * base_sc

	if is_dragged:
		return

	align_to_planet_up()
	var up := up_direction

	if _is_falling_after_drag:
		velocity -= up * GRAVITY * delta
		move_and_slide()
		align_to_planet_up()
		if is_on_floor():
			_was_in_air = false
			_is_falling_after_drag = false
			velocity = Vector3.ZERO
			_squash_t = 1.0
			_play_anim("idle")
			if _world != null:
				VfxFactory.spawn_burst(_world.get_vfx_root(), global_position + up * 0.08, "land")
		return

	if sim_scale <= 0.0:
		if _anim_player != null:
			_anim_player.speed_scale = 0.0
		return

	var sim_dt := delta * sim_scale
	if _anim_player != null:
		_anim_player.speed_scale = minf(2.0, sim_scale)

	_tick_needs(sim_dt)
	_tick_lifecycle_and_bonds(sim_dt)
	if _context_boost_timer > 0.0:
		_context_boost_timer -= sim_dt
		if _context_boost_timer <= 0.0:
			_context_boost_goal = ""

	_replan_cooldown = maxf(0.0, _replan_cooldown - sim_dt)
	_jump_cooldown = maxf(0.0, _jump_cooldown - sim_dt)
	_path_refresh_t = maxf(0.0, _path_refresh_t - sim_dt)
	_tick_goap(sim_dt)
	if mounted_vehicle != null and is_instance_valid(mounted_vehicle) and mounted_vehicle.has_method("sync_to_driver"):
		mounted_vehicle.sync_to_driver(_world)


func _tick_needs(sim_dt: float) -> void:
	var night_mult := 1.45 if (_world != null and _world.lighting.is_night()) else 1.0
	var is_eating := _active_action != null and (_active_action.id in ["eat_pantry", "eat_wild_berries", "eat_pocket", "steal_food"]) and _action_started
	var is_sleeping_now := is_sleeping()

	if not is_eating:
		hunger = maxf(0.0, hunger - 1.20 * sim_dt)
	if not is_sleeping_now:
		energy = maxf(0.0, energy - 0.95 * night_mult * sim_dt)

	var near_lit_fire := false
	if _world != null and _world.is_building_completed("hearth") and _world.campfire_fuel > 8.0:
		var fire_dist := global_position.distance_to(_world.campfire_pos)
		if fire_dist < 3.6:
			near_lit_fire = true
			warmth = minf(100.0, warmth + 6.5 * sim_dt)

	var rain_chill := 0.0
	if _world != null and _world.has_method("get_weather_at"):
		var w_info: Dictionary = _world.get_weather_at(global_position)
		var rain_i: float = float(w_info.get("rain_intensity", 0.0))
		if rain_i > 0.25 and not near_lit_fire:
			rain_chill = 0.65 * rain_i

	if not near_lit_fire:
		warmth = maxf(0.0, warmth - (1.10 * night_mult + rain_chill) * sim_dt)

	social = maxf(0.0, social - 0.85 * sim_dt)

	if hunger <= 0.0:
		take_damage(4.5 * sim_dt, "starvation")
		if is_dead:
			return
	if warmth <= 0.0:
		take_damage(3.8 * sim_dt, "hypothermia")
		if is_dead:
			return
	if hunger >= 45.0 and warmth >= 40.0 and energy >= 25.0 and health < 100.0:
		health = minf(100.0, health + 1.8 * sim_dt)


func take_damage(amount: float, cause: String, _attacker: Node = null) -> void:
	if is_dead or amount <= 0.0:
		return
	health = maxf(0.0, health - amount)
	if health <= 0.0:
		die(cause)


func die(cause: String = "old age") -> void:
	if is_dead:
		return
	is_dead = true
	_abort_current_plan()
	current_goal_name = "Deceased"
	current_action_name = cause
	record_history("Died of %s (Age %.1f days)" % [cause, age_days], _world)
	died.emit(self, cause)
	if _world != null and _world.has_method("handle_npc_death"):
		_world.handle_npc_death(self, cause)


func needs_migration() -> bool:
	if _world == null or is_child or is_dead:
		return false
	if not _world.has_method("find_better_homeland"):
		return false
	return not _world.find_better_homeland(self).is_empty()


func _tick_lifecycle_and_bonds(sim_dt: float) -> void:
	if is_dead:
		return
	grief_timer = maxf(0.0, grief_timer - sim_dt)
	age_days += sim_dt * 0.25
	if is_child and age_days >= 6.0:
		is_child = false
		apply_age_scale()
		record_history("Came of age (Adult)", _world)
	if age_days >= max_lifespan_days:
		die("old age")
		return
	repro_cooldown = maxf(0.0, repro_cooldown - sim_dt)

	if _world == null:
		return
	_rel_tick_acc += sim_dt
	if _rel_tick_acc < 0.5:
		return
	var step_t := _rel_tick_acc
	_rel_tick_acc = 0.0
	for other in _world.npcs:
		if other == self or not is_instance_valid(other) or other.is_dragged:
			continue
		if global_position.distance_squared_to(other.global_position) <= 4.8 * 4.8:
			var cur: float = get_relationship(other)
			if cur >= -10.0 and cur < 48.0:
				modify_relationship(other, 0.75 * step_t)


func _tick_goap(sim_dt: float) -> void:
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

	if not _action_started:
		if not _is_in_action_range(target, _active_action.interaction_range):
			_move_toward(target, sim_dt)
			return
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
	if _world != null and (_path_refresh_t <= 0.0 or _path_target.distance_to(target) > 0.85 or _waypoints.is_empty()):
		_path_target = target
		_path_refresh_t = 0.85
		var on_raft: bool = mounted_vehicle != null and is_instance_valid(mounted_vehicle) and (mounted_vehicle as VehicleEntity) != null and (mounted_vehicle as VehicleEntity).kind == VehicleEntity.VehicleKind.WOOD_RAFT
		_waypoints = _world.find_water_path(global_position, target) if on_raft else _world.find_path(global_position, target)
		_waypoint_idx = 0
		while _waypoint_idx < _waypoints.size() - 1:
			if _tangent_distance(global_position, _waypoints[_waypoint_idx]) < 0.65:
				_waypoint_idx += 1
			else:
				break

	var steer_target := target
	if _waypoint_idx < _waypoints.size():
		if _tangent_distance(global_position, _waypoints[_waypoint_idx]) < 0.55 and _waypoint_idx < _waypoints.size() - 1:
			_waypoint_idx += 1
		if _waypoint_idx < _waypoints.size() - 1:
			steer_target = _waypoints[_waypoint_idx]

	var up := up_direction
	var to_target := steer_target - global_position
	var tang := to_target - up * to_target.dot(up)
	if tang.length_squared() < 0.0004:
		return
	var dir := tang.normalized()

	# Gentle tangent separation from hearth center and other colonists
	if _world != null:
		var from_fire: Vector3 = global_position - _world.campfire_pos
		from_fire -= up * from_fire.dot(up)
		var fire_d: float = from_fire.length()
		if fire_d > 0.01 and fire_d < 1.05:
			dir += from_fire.normalized() * (1.05 - fire_d) * 1.4
		for other in _world.npcs:
			if other == self or not is_instance_valid(other) or other.is_dragged:
				continue
			var sep: Vector3 = global_position - other.global_position
			sep -= up * sep.dot(up)
			var d: float = sep.length()
			if d > 0.01 and d < 0.75:
				dir += sep.normalized() * (0.75 - d) * 1.0

	dir -= up * dir.dot(up)
	if dir.length_squared() > 0.0004:
		dir = dir.normalized()

	# Stuck recovery on curved terrain
	if _tangent_distance(global_position, _last_progress_pos) < 0.14:
		_stuck_timer += sim_dt
		if _stuck_timer >= 0.85:
			_stuck_timer = 0.0
			_path_refresh_t = 0.0
			if is_on_floor() and _jump_cooldown <= 0.0:
				velocity += up * 8.4
				_jump_cooldown = 0.45
	else:
		_stuck_timer = 0.0
		_last_progress_pos = global_position

	# Radial Jolt jump when climbing +0.55m / +1.10m voxel ledges
	var v_rad := velocity.dot(up)
	if _world != null and is_on_floor() and _jump_cooldown <= 0.0:
		var here_r: float = _world.get_surface_radius(global_position)
		var ahead_r: float = _world.get_surface_radius(global_position + dir * 0.60)
		var wp_r: float = steer_target.length()
		var climb_dr := maxf(ahead_r - here_r, wp_r - global_position.length())
		if climb_dr > 0.12 and climb_dr <= 1.25:
			v_rad = 6.6 if climb_dr <= 0.62 else 9.0
			_jump_cooldown = 0.42

	var phys_dt := minf(0.05, get_process_delta_time())
	if is_on_floor() and v_rad <= 0.0:
		v_rad = -1.5
	else:
		v_rad -= GRAVITY * phys_dt

	velocity = dir * MOVE_SPEED + up * v_rad
	move_and_slide()
	align_to_planet_up()

	face_toward(global_position + dir, sim_dt)
	_play_anim("jump" if not is_on_floor() and velocity.dot(up_direction) > 0.5 else "walk")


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
		"wood_stocked": _world != null and _world.wood_stock >= 4,
		"mineral_stocked": _world != null and _world.stone_stock >= 4,
		"has_wood": carried_item == "wood",
		"has_food_item": carried_item == "food",
		"has_mineral": carried_item == "stone" or carried_item == "ore",
		"has_pocket_food": personal_food > 0,
		"has_best_weapon": is_child or weapon_kind == get_desired_weapon_kind(),
		"reproduced": false,
		"shared_food": false,
		"shared_knowledge": false,
		"researched_tech": false,
		"staked_building": false,
		"built_progress": false,
		"planted_seed": false,
		"farmed_crop": false,
		"crafted_vehicle": false,
		"has_good_homeland": not needs_migration(),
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

	var is_local_to_camp := _world == null or home_pos.distance_to(_world.campfire_pos) <= 12.0

	if _world != null and is_local_to_camp and _world.has_food_storage() and (_world.food_stock < 4 or carried_item == "food" or _context_boost_goal == "stock_food"):
		var stock_prio := 42.0 - float(_world.food_stock) * 5.0
		if carried_item == "food":
			stock_prio += 35.0
		if _context_boost_goal == "stock_food":
			stock_prio += 55.0
		goals.append(GoapGoal.new("stock_food", "Stock Food", {"pantry_stocked": true}, maxf(18.0, stock_prio)))

	if _world != null and is_local_to_camp and _world.is_building_completed("hearth") and (_world.campfire_fuel < 52.0 or carried_item == "wood" or _context_boost_goal == "stoke_fire"):
		var fire_prio: float = (55.0 - float(_world.campfire_fuel)) * 0.85
		if carried_item == "wood":
			fire_prio += 38.0
		if _context_boost_goal == "stoke_fire":
			fire_prio += 55.0
		goals.append(GoapGoal.new("stoke_fire", "Tend Hearth", {"fire_stocked": true}, maxf(16.0, fire_prio)))

	if carried_item == "wood":
		goals.append(GoapGoal.new("deliver_wood_carry", "Store Timber", {"has_wood": false}, 42.0))
	if carried_item == "food":
		goals.append(GoapGoal.new("deliver_food_carry", "Store Food", {"has_food_item": false}, 42.0))
	if carried_item == "stone" or carried_item == "ore":
		goals.append(GoapGoal.new("deliver_mineral_carry", "Store Minerals", {"has_mineral": false}, 42.0))

	# Emergent group care, weapon crafting, and reproduction
	if personal_food >= 2 and _world != null:
		for other in _world.npcs:
			if other != self and is_instance_valid(other) and not other.is_dragged:
				if other.hunger < 55.0 and get_relationship(other) >= 25.0 and global_position.distance_to(other.global_position) < 7.5:
					goals.append(GoapGoal.new("share_food", "Share Food", {"shared_food": true}, 44.0))
					break

	if not is_child and weapon_kind != get_desired_weapon_kind():
		var w_prio := 26.0 + (24.0 if get_lowest_relationship() <= -18.0 else 0.0)
		goals.append(GoapGoal.new("craft_weapon", "Craft Weapon", {"has_best_weapon": true}, w_prio))

	if not is_child and repro_cooldown <= 0.0 and hunger >= 55.0 and energy >= 48.0 and _world != null and _world.npcs.size() < ColonyWorld.MAX_POPULATION:
		for other in _world.npcs:
			if other != self and is_instance_valid(other) and not other.is_child and not other.is_dragged:
				if get_relationship(other) >= 55.0 and other.get_relationship(self) >= 55.0 and other.repro_cooldown <= 0.0 and global_position.distance_to(other.global_position) <= 9.5:
					goals.append(GoapGoal.new("reproduce", "Start Family", {"reproduced": true}, 41.0))
					break

	# Construction pipeline (100% NPC-initiated & built)
	var site: BuildingEntity = _world.get_active_construction_site() if _world != null else null
	if site != null and (_context_boost_goal == "build" or home_pos.distance_to(site.global_position) <= 12.0):
		var b_prio := 46.0 + (45.0 if _context_boost_goal == "build" else 0.0)
		var need := site.needs_material()
		if site.has_all_materials() or _world.has_material(need, 1) or carried_item == need:
			goals.append(GoapGoal.new("build_site", "Build %s" % site.display_name, {"built_progress": true}, b_prio))
		elif need == "wood":
			goals.append(GoapGoal.new("gather_wood_build", "Gather Timber", {"wood_stocked": true}, b_prio + 2.0))
		else:
			goals.append(GoapGoal.new("mine_build_mat", "Mine Stone / Ore", {"mineral_stocked": true}, b_prio + 2.0))
	elif site == null and not is_child and is_local_to_camp and _world != null and not _world.pick_next_npc_building_type(self).is_empty():
		goals.append(GoapGoal.new("plan_building", "Plan Construction", {"staked_building": true}, 45.0))

	if not is_child and _world != null and not ColonyActions.TeachKnowledgeAction.find_student_opportunity(self, _world).is_empty():
		goals.append(GoapGoal.new("teach_knowledge", "Teach / Trade Idea", {"shared_knowledge": true}, 39.0))

	if needs_migration():
		goals.append(GoapGoal.new("migrate", "Migrate to Better Land", {"has_good_homeland": true}, 43.0))

	if not is_child and knows_tech("agriculture") and _world != null:
		var anchor_f: Vector3 = home_pos if home_pos != Vector3.ZERO else global_position
		var ripe_p: Variant = _world.find_farm_plot_for(self, [FarmPlotEntity.PlotState.RIPE], 14.0) if _world.has_method("find_farm_plot_for") else null
		var farm_prio := 41.5 if ripe_p != null else 36.5
		if _world.count_farm_plots_near(anchor_f, 12.0) < 2 or _world.find_farm_plot_for(self, [FarmPlotEntity.PlotState.TILLED, FarmPlotEntity.PlotState.SEEDED, FarmPlotEntity.PlotState.SPROUTING, FarmPlotEntity.PlotState.WILTED, FarmPlotEntity.PlotState.RIPE], 14.0) != null:
			goals.append(GoapGoal.new("farm_crops", "Tend Farm Crops", {"farmed_crop": true}, farm_prio))

	if not is_child and knows_tech("transport") and _world != null and mounted_vehicle == null:
		var anchor_v: Vector3 = home_pos if home_pos != Vector3.ZERO else global_position
		if _world.count_vehicles_near(anchor_v, 14.0) < 2 and _world.wood_stock >= 2:
			goals.append(GoapGoal.new("craft_vehicle", "Craft Cart / Raft", {"crafted_vehicle": true}, 37.5))

	match profession:
		"Primitive":
			if not knowledge.active_tech_id.is_empty():
				goals.append(GoapGoal.new("research_tech", "Study & Experiment", {"researched_tech": true}, 40.0))
			if _world != null and is_local_to_camp and knows_tech("fire_making"):
				goals.append(GoapGoal.new("gather_wood", "Gather Timber", {"wood_stocked": true}, 32.0))
		"Woodcutter", "Lumberjack":
			goals.append(GoapGoal.new("gather_wood", "Logging (Forest)", {"wood_stocked": true}, 37.0))
			if _world != null and knows_tech("silviculture") and _world.count_living_trees() < 12:
				goals.append(GoapGoal.new("plant_tree", "Replant Forest", {"planted_seed": true}, 38.5))
			goals.append(GoapGoal.new("stoke_fire", "Tend Hearth", {"fire_stocked": true}, 33.0))
		"Gatherer", "Forager":
			if _world != null and _world.is_building_completed("bakery"):
				var bp := 38.0 + (45.0 if _context_boost_goal == "bake_bread" else 0.0)
				goals.append(GoapGoal.new("bake_bread", "Baking (Market)", {"worked_bakery": true}, bp))
			goals.append(GoapGoal.new("stock_food", "Foraging (Orchard)", {"pantry_stocked": true}, 36.0))
		"Miner":
			var mp := 39.0 + (45.0 if _context_boost_goal == "mine" else 0.0)
			goals.append(GoapGoal.new("mine_vein", "Excavate Stone/Ore", {"mineral_stocked": true}, mp))
		"Tinkerer", "Blacksmith":
			if _world != null and _world.is_building_completed("forge"):
				var fp := 40.0 + (45.0 if _context_boost_goal == "forge_tools" else 0.0)
				goals.append(GoapGoal.new("forge_tools", "Smithing (Forge)", {"worked_forge": true}, fp))
			goals.append(GoapGoal.new("research_tech", "Study Object", {"researched_tech": true}, 38.0))
		"Baker":
			if _world != null and _world.is_building_completed("bakery"):
				goals.append(GoapGoal.new("bake_bread", "Baking (Market)", {"worked_bakery": true}, 39.0))
			goals.append(GoapGoal.new("stock_food", "Foraging (Orchard)", {"pantry_stocked": true}, 35.0))
		"Firekeeper", "Hearth Keeper":
			goals.append(GoapGoal.new("stoke_fire", "Tend Hearth", {"fire_stocked": true}, 35.0))
			goals.append(GoapGoal.new("research_tech", "Ponder Craft", {"researched_tech": true}, 33.0))

	if not knowledge.active_tech_id.is_empty():
		var rp := 24.0 + (60.0 if _context_boost_goal == "research" else 0.0)
		goals.append(GoapGoal.new("research_tech", "Study Object", {"researched_tech": true}, rp))

	if _context_boost_goal == "mine":
		goals.append(GoapGoal.new("mine_vein", "Mine Resource", {"mineral_stocked": true}, 84.0))
	elif _context_boost_goal == "forge_tools":
		goals.append(GoapGoal.new("forge_tools", "Forge Tools", {"worked_forge": true}, 82.0))
	elif _context_boost_goal == "bake_bread":
		goals.append(GoapGoal.new("bake_bread", "Bake Bread", {"worked_bakery": true}, 82.0))

	goals.append(GoapGoal.new("patrol", "Stroll Village", {"patrolled": true}, 5.0))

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
