class_name AnimalAgent
extends CharacterBody3D
## Wildlife agent with radial planet locomotion, organic per-animal relationships, packs/herds, and predator-prey hunting.

enum Species { DEER, RABBIT, WOLF, FOX }

const SHADER_RING := preload("res://shaders/selection_ring.gdshader")
const GRAVITY: float = 22.0
const MAX_HISTORY: int = 40

var animal_name: String = "Buck"
var species: int = Species.DEER
var current_action_name: String = "Roaming"

var health: float = 100.0
var hunger: float = 82.0
var thirst: float = 84.0
var energy: float = 86.0
var age_days: float = 10.0
var max_lifespan_days: float = 48.0
var is_young: bool = false
var is_dead: bool = false
var repro_cooldown: float = 26.0

var relationships: Dictionary = {} # instance_id: int -> affinity float [-100..100]
var history: PackedStringArray = PackedStringArray()
var home_pos: Vector3 = Vector3.ZERO

var _world: Node
var _visual_root: Node3D
var _ring_mesh: MeshInstance3D
var _ring_mat: ShaderMaterial
var _is_selected: bool = false
var _is_hovered: bool = false
var _wander_dir: Vector3 = Vector3.FORWARD
var _ai_timer: float = 0.0
var _rel_acc: float = 0.0
var _hunt_cooldown: float = 0.0
var _jump_cooldown: float = 0.0
var _target_point: Vector3 = Vector3.ZERO
var _flee_timer: float = 0.0


func setup_animal(p_name: String, p_species: int, p_world: Node, seed_off: float = 1.0) -> void:
	animal_name = p_name
	species = p_species
	_world = p_world
	health = 60.0 if species == Species.RABBIT else 100.0
	hunger = clampf(76.0 + sin(seed_off * 1.9) * 14.0, 56.0, 96.0)
	thirst = clampf(78.0 + cos(seed_off * 2.3) * 12.0, 58.0, 95.0)
	energy = clampf(82.0 + sin(seed_off * 1.4) * 10.0, 62.0, 96.0)
	max_lifespan_days = 42.0 + fposmod(seed_off * 3.1, 18.0)


func is_predator() -> bool:
	return species == Species.WOLF or species == Species.FOX


func get_species_name() -> String:
	match species:
		Species.DEER: return "Deer"
		Species.RABBIT: return "Rabbit"
		Species.WOLF: return "Wolf"
		Species.FOX: return "Fox"
	return "Animal"


func get_combat_power() -> float:
	var p := 1.0
	match species:
		Species.RABBIT: p = 0.45
		Species.DEER: p = 1.25
		Species.FOX: p = 1.60
		Species.WOLF: p = 2.40
	return p * (0.55 if is_young else 1.0)


func record_history(event_text: String, world: Node = null) -> void:
	var w := world if world != null else _world
	var ts := "D1 15:21"
	if w != null and w.has_method("get_timestamp"):
		ts = str(w.get_timestamp())
	history.insert(0, "[%s] %s" % [ts, event_text])
	if history.size() > MAX_HISTORY:
		history.resize(MAX_HISTORY)


func get_history_entries(max_count: int = 24) -> PackedStringArray:
	if history.size() <= max_count:
		return history.duplicate()
	return history.slice(0, max_count)


func get_relationship(other: Node) -> float:
	if other == null or not is_instance_valid(other):
		return 0.0
	return float(relationships.get(other.get_instance_id(), 0.0))


func modify_relationship(other: Node, delta_val: float) -> void:
	if other == null or other == self or not is_instance_valid(other):
		return
	var oid := other.get_instance_id()
	var prev := float(relationships.get(oid, 0.0))
	relationships[oid] = clampf(prev + delta_val, -100.0, 100.0)


func get_top_bonds_text() -> String:
	if _world == null:
		return "Solitary"
	var entries: Array[Dictionary] = []
	for list in [_world.animals, _world.npcs]:
		for other in list:
			if other == self or not is_instance_valid(other):
				continue
			var r := get_relationship(other)
			if absf(r) >= 4.0:
				var o_name: String = other.animal_name if "animal_name" in other else str(other.npc_name)
				entries.append({"name": o_name, "r": r})
	if entries.is_empty():
		return "Solitary"
	entries.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return absf(float(a["r"])) > absf(float(b["r"]))
	)
	var parts := PackedStringArray()
	for i in mini(2, entries.size()):
		var rv := roundi(float(entries[i]["r"]))
		parts.append("%s %s%d" % [str(entries[i]["name"]), "+" if rv >= 0 else "", rv])
	return ", ".join(parts)


func _ready() -> void:
	collision_layer = 2
	collision_mask = 1
	floor_max_angle = deg_to_rad(52.0)

	var col := CollisionShape3D.new()
	var sph := SphereShape3D.new()
	sph.radius = 0.28 if species == Species.RABBIT else 0.40
	col.shape = sph
	col.position = Vector3(0.0, sph.radius, 0.0)
	add_child(col)

	_visual_root = Node3D.new()
	_visual_root.name = "VisualRoot"
	add_child(_visual_root)
	_build_visual_rig()

	VfxFactory.attach_contact_shadow(self, 0.36 if species == Species.RABBIT else 0.48)
	_setup_selection_ring()
	if home_pos == Vector3.ZERO:
		home_pos = global_position
	apply_age_scale()
	if history.is_empty():
		record_history("Roamed into the wild (%s)" % get_species_name(), _world)


func _build_visual_rig() -> void:
	var body_col := Color(0.58, 0.40, 0.24)
	var accent_col := Color(0.78, 0.68, 0.56)
	var sc_base := 1.0
	match species:
		Species.DEER:
			body_col = Color(0.62, 0.42, 0.24)
			accent_col = Color(0.84, 0.74, 0.60)
			sc_base = 1.05
		Species.RABBIT:
			body_col = Color(0.76, 0.72, 0.64)
			accent_col = Color(0.92, 0.90, 0.86)
			sc_base = 0.62
		Species.WOLF:
			body_col = Color(0.36, 0.39, 0.44)
			accent_col = Color(0.70, 0.72, 0.76)
			sc_base = 0.96
		Species.FOX:
			body_col = Color(0.80, 0.38, 0.16)
			accent_col = Color(0.94, 0.90, 0.84)
			sc_base = 0.80

	var mat_b := StandardMaterial3D.new()
	mat_b.albedo_color = body_col
	var mat_a := StandardMaterial3D.new()
	mat_a.albedo_color = accent_col

	var rig := Node3D.new()
	rig.scale = Vector3.ONE * sc_base
	_visual_root.add_child(rig)

	var body := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.42, 0.36, 0.72)
	body.mesh = bm
	body.position = Vector3(0.0, 0.44, 0.0)
	body.material_override = mat_b
	rig.add_child(body)

	var head := MeshInstance3D.new()
	var hm := BoxMesh.new()
	hm.size = Vector3(0.28, 0.26, 0.34)
	head.mesh = hm
	head.position = Vector3(0.0, 0.62, -0.40)
	head.material_override = mat_b
	rig.add_child(head)

	var tail := MeshInstance3D.new()
	var tm := BoxMesh.new()
	tm.size = Vector3(0.14, 0.14, 0.28)
	tail.mesh = tm
	tail.position = Vector3(0.0, 0.48, 0.42)
	tail.material_override = mat_a
	rig.add_child(tail)

	for lx in [-0.14, 0.14]:
		for lz in [-0.22, 0.22]:
			var leg := MeshInstance3D.new()
			var lm := BoxMesh.new()
			lm.size = Vector3(0.10, 0.34, 0.10)
			leg.mesh = lm
			leg.position = Vector3(lx, 0.17, lz)
			leg.material_override = mat_b
			rig.add_child(leg)

	for ex in [-0.09, 0.09]:
		var ear := MeshInstance3D.new()
		var em := BoxMesh.new()
		em.size = Vector3(0.07, 0.22 if species == Species.RABBIT else 0.14, 0.07)
		ear.mesh = em
		ear.position = Vector3(ex, 0.79, -0.36)
		ear.material_override = mat_a
		rig.add_child(ear)

	if _world != null and _world.has_method("apply_stylized_materials"):
		_world.apply_stylized_materials(rig)


func _setup_selection_ring() -> void:
	_ring_mesh = MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2(1.45, 1.45)
	_ring_mesh.mesh = quad
	_ring_mesh.rotation_degrees.x = -90.0
	_ring_mesh.position.y = 0.07
	_ring_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ring_mesh.visible = false

	_ring_mat = ShaderMaterial.new()
	_ring_mat.shader = SHADER_RING
	_ring_mesh.material_override = _ring_mat
	add_child(_ring_mesh)


func apply_age_scale() -> void:
	if not is_instance_valid(_visual_root):
		return
	var s := lerpf(0.62, 1.0, clampf(age_days / 6.0, 0.0, 1.0)) if is_young else 1.0
	_visual_root.scale = Vector3.ONE * s


func set_selected(selected: bool) -> void:
	_is_selected = selected
	_sync_ring()


func set_hovered(hovered: bool) -> void:
	_is_hovered = hovered
	_sync_ring()


func _sync_ring() -> void:
	if not is_instance_valid(_ring_mesh) or _ring_mat == null:
		return
	_ring_mesh.visible = _is_selected or _is_hovered
	if _is_selected:
		_ring_mat.set_shader_parameter("ring_color", Color(1.0, 0.85, 0.22, 1.0))
	elif _is_hovered:
		_ring_mat.set_shader_parameter("ring_color", Color(0.35, 0.90, 0.85, 0.85))


func align_to_planet_up() -> void:
	if global_position.length_squared() < 0.01:
		return
	var new_up := global_position.normalized()
	up_direction = new_up
	var cur_up := global_basis.y
	if cur_up.dot(new_up) < 0.9999:
		var rot := Quaternion(cur_up, new_up)
		global_basis = (Basis(rot) * global_basis).orthonormalized()


func _face_toward(target: Vector3, sim_dt: float) -> void:
	var up := up_direction
	var dir := target - global_position
	dir -= up * dir.dot(up)
	if dir.length_squared() < 0.001:
		return
	dir = dir.normalized()
	var right := dir.cross(up).normalized()
	var desired_fwd := -dir
	var cur_fwd := global_basis.z
	cur_fwd -= up * cur_fwd.dot(up)
	if cur_fwd.length_squared() < 0.001:
		cur_fwd = desired_fwd
	else:
		cur_fwd = cur_fwd.normalized()
	var blended := cur_fwd.lerp(desired_fwd, minf(1.0, sim_dt * 9.0)).normalized()
	var b_right := up.cross(blended).normalized()
	global_basis = Basis(b_right, up, blended).orthonormalized()


func take_damage(amount: float, cause: String, attacker: Node = null) -> void:
	if is_dead or amount <= 0.0:
		return
	health = maxf(0.0, health - amount)
	if attacker != null and is_instance_valid(attacker):
		modify_relationship(attacker, -45.0)
	if health <= 0.0:
		die(cause)


func die(cause: String = "old age") -> void:
	if is_dead:
		return
	is_dead = true
	current_action_name = cause
	record_history("Died of %s (Age %.1f days)" % [cause, age_days], _world)
	if _world != null and _world.has_method("handle_animal_death"):
		_world.handle_animal_death(self, cause)


func step(delta: float, sim_scale: float) -> void:
	if is_dead or sim_scale <= 0.0:
		return
	align_to_planet_up()
	var sim_dt := delta * sim_scale

	hunger = maxf(0.0, hunger - 0.85 * sim_dt)
	thirst = maxf(0.0, thirst - 0.72 * sim_dt)
	energy = maxf(0.0, energy - 0.55 * sim_dt)
	age_days += sim_dt * 0.25
	repro_cooldown = maxf(0.0, repro_cooldown - sim_dt)
	_hunt_cooldown = maxf(0.0, _hunt_cooldown - sim_dt)
	_flee_timer = maxf(0.0, _flee_timer - sim_dt)
	_jump_cooldown = maxf(0.0, _jump_cooldown - sim_dt)

	if is_young and age_days >= 6.0:
		is_young = false
		apply_age_scale()
		record_history("Grew into Adult %s" % get_species_name(), _world)
	if age_days >= max_lifespan_days:
		die("old age")
		return
	if hunger <= 0.0:
		take_damage(4.2 * sim_dt, "starvation")
		if is_dead:
			return
	if thirst <= 0.0:
		take_damage(4.5 * sim_dt, "dehydration")
		if is_dead:
			return
	if hunger >= 45.0 and thirst >= 45.0 and health < 100.0:
		health = minf(100.0, health + 1.4 * sim_dt)

	_tick_animal_bonds(sim_dt)
	_tick_animal_behavior(sim_dt, delta)


func _tick_animal_bonds(sim_dt: float) -> void:
	if _world == null:
		return
	_rel_acc += sim_dt
	if _rel_acc < 0.6:
		return
	var step_t := _rel_acc
	_rel_acc = 0.0

	for other in _world.animals:
		if other == self or not is_instance_valid(other) or other.is_dead:
			continue
		if global_position.distance_squared_to(other.global_position) <= 5.5 * 5.5:
			if other.species == species:
				var cur := get_relationship(other)
				if cur >= -10.0 and cur < 65.0:
					modify_relationship(other, 0.90 * step_t)
			elif is_predator() and not other.is_predator():
				modify_relationship(other, -0.45 * step_t)

	if not is_predator():
		for h in _world.npcs:
			if is_instance_valid(h) and not h.is_dead and global_position.distance_squared_to(h.global_position) <= 4.2 * 4.2:
				var cur_h := get_relationship(h)
				if cur_h >= -5.0 and cur_h < 22.0:
					modify_relationship(h, 0.30 * step_t)


func _tick_animal_behavior(sim_dt: float, phys_dt_raw: float) -> void:
	if _world == null:
		return
	var up := up_direction

	# 1. Herbivore predator avoidance
	if not is_predator():
		for pred in _world.animals:
			if is_instance_valid(pred) and not pred.is_dead and pred.is_predator():
				var d := global_position.distance_to(pred.global_position)
				if d < 7.2:
					current_action_name = "Fleeing %s" % pred.animal_name
					_flee_timer = 2.5
					var away: Vector3 = (global_position - pred.global_position)
					away -= up * away.dot(up)
					if away.length_squared() > 0.001:
						_target_point = _world.get_surface_point(global_position + away.normalized() * 6.0)
					_steer_toward(_target_point, sim_dt, phys_dt_raw, 3.2)
					return

	_ai_timer -= sim_dt
	if _ai_timer <= 0.0:
		_ai_timer = 1.15
		_choose_ai_action()

	# Execute immediate interaction when close to target
	if _target_point != Vector3.ZERO and global_position.distance_to(_target_point) <= 2.1:
		if current_action_name == "Drinking Water":
			thirst = minf(100.0, thirst + 48.0)
			record_history("Drank at shoreline", _world)
			_target_point = Vector3.ZERO
			current_action_name = "Roaming"
		elif current_action_name == "Grazing Flora":
			_graze_nearby()
			_target_point = Vector3.ZERO
		elif current_action_name == "Mating":
			_try_mate_nearby()
			_target_point = Vector3.ZERO

	if is_predator() and hunger < 72.0 and _hunt_cooldown <= 0.0:
		var prey := _find_nearest_prey(12.0)
		if prey != null:
			_target_point = prey.global_position
			current_action_name = "Hunting %s" % prey.animal_name
			if global_position.distance_to(prey.global_position) <= 1.85:
				resolve_hunt(prey, _world)
				_hunt_cooldown = 4.5
				return

	if _target_point == Vector3.ZERO or global_position.distance_to(_target_point) < 1.2:
		var b: Basis = _world.get_surface_basis(up)
		var ang := randf_range(0.0, TAU)
		_wander_dir = (b.x * cos(ang) + b.z * sin(ang)).normalized()
		var cand: Vector3 = _world.get_surface_point(global_position + _wander_dir * 4.5)
		if not _world.is_water_at_dir(cand):
			_target_point = cand
		current_action_name = "Roaming"

	_steer_toward(_target_point, sim_dt, phys_dt_raw, 2.35 if is_predator() else 2.10)


func _choose_ai_action() -> void:
	if _world == null:
		return
	if thirst < 52.0:
		var drink_pt := _find_shoreline_point()
		if drink_pt != Vector3.ZERO:
			_target_point = drink_pt
			current_action_name = "Drinking Water"
			return

	if not is_predator() and hunger < 64.0:
		var bush_pt := _find_food_browse_point()
		if bush_pt != Vector3.ZERO:
			_target_point = bush_pt
			current_action_name = "Grazing Flora"
			return

	if not is_young and repro_cooldown <= 0.0 and hunger >= 60.0 and thirst >= 55.0 and _world.animals.size() < 16:
		for other in _world.animals:
			if other != self and is_instance_valid(other) and not other.is_dead and not other.is_young:
				if other.species == species and get_relationship(other) >= 48.0 and other.repro_cooldown <= 0.0:
					if global_position.distance_to(other.global_position) <= 11.0:
						_target_point = other.global_position
						current_action_name = "Mating"
						return


func _find_shoreline_point() -> Vector3:
	if _world == null or _world.planet_terrain == null:
		return Vector3.ZERO
	var best_pt := Vector3.ZERO
	var best_d2 := 24.0 * 24.0
	for c in _world.planet_terrain.get_cells():
		if bool(c["is_water"]) or int(c.get("water_dist", 9)) != 1:
			continue
		var pt: Vector3 = (c["dir"] as Vector3) * float(c["radius"])
		var d2 := global_position.distance_squared_to(pt)
		if d2 < best_d2:
			best_d2 = d2
			best_pt = pt
	return best_pt


func _find_food_browse_point() -> Vector3:
	if _world == null:
		return Vector3.ZERO
	for b in _world.bushes:
		if is_instance_valid(b) and b.berries_count > 0 and global_position.distance_to(b.global_position) <= 12.0:
			return b.global_position
	for fp in _world.farm_plots:
		if is_instance_valid(fp) and fp.state == FarmPlotEntity.PlotState.RIPE and global_position.distance_to(fp.global_position) <= 12.0:
			return fp.global_position
	return Vector3.ZERO


func _graze_nearby() -> void:
	for b in _world.bushes:
		if is_instance_valid(b) and b.berries_count > 0 and global_position.distance_to(b.global_position) <= 2.4:
			b.harvest_berry(_world, animal_name)
			hunger = minf(100.0, hunger + 46.0)
			record_history("Grazed wild berries", _world)
			return
	for fp in _world.farm_plots:
		if is_instance_valid(fp) and fp.state == FarmPlotEntity.PlotState.RIPE and global_position.distance_to(fp.global_position) <= 2.4:
			fp.harvest(animal_name, _world)
			hunger = minf(100.0, hunger + 55.0)
			record_history("Raided Farm Plot #%d crops" % (fp.plot_id + 1), _world)
			return


func _try_mate_nearby() -> void:
	if _world == null or is_young or repro_cooldown > 0.0:
		return
	for other in _world.animals:
		if other != self and is_instance_valid(other) and not other.is_dead and not other.is_young:
			if other.species == species and get_relationship(other) >= 48.0 and other.repro_cooldown <= 0.0 and global_position.distance_to(other.global_position) <= 3.2:
				repro_cooldown = 45.0
				other.repro_cooldown = 45.0
				record_history("Bred offspring with %s" % other.animal_name, _world)
				other.record_history("Bred offspring with %s" % animal_name, _world)
				if _world.has_method("spawn_animal_offspring"):
					_world.spawn_animal_offspring(self, other)
				return


func _find_nearest_prey(max_dist: float) -> Node:
	if _world == null:
		return null
	var best: Node = null
	var best_d2 := max_dist * max_dist
	for a in _world.animals:
		if is_instance_valid(a) and not a.is_dead and not a.is_predator():
			var d2 := global_position.distance_squared_to(a.global_position)
			if d2 < best_d2:
				best_d2 = d2
				best = a
	if best == null and hunger < 25.0:
		for h in _world.npcs:
			if is_instance_valid(h) and not h.is_dead and get_relationship(h) < 10.0:
				var d2 := global_position.distance_squared_to(h.global_position)
				if d2 < best_d2:
					best_d2 = d2
					best = h
	return best


func resolve_hunt(prey: Node, world: Node) -> bool:
	if prey == null or not is_instance_valid(prey):
		return false
	var hunter_pwr := get_combat_power()
	var def_pwr := float(prey.get_combat_power()) if prey.has_method("get_combat_power") else 1.0

	if world != null:
		for ally in world.animals:
			if ally == self or ally == prey or not is_instance_valid(ally) or ally.is_dead:
				continue
			var d: float = ally.global_position.distance_to(global_position)
			if ally.species == species and d <= 7.0 and get_relationship(ally) >= 30.0:
				hunter_pwr += 0.50
			elif ally != self and ally.get_relationship(prey) >= 30.0 and ally.global_position.distance_to(prey.global_position) <= 6.5:
				def_pwr += 0.45

	if prey.has_method("modify_relationship"):
		prey.modify_relationship(self, -55.0)
	modify_relationship(prey, -30.0)

	var up: Vector3 = prey.global_position.normalized()
	if hunter_pwr >= def_pwr:
		var dmg := hunter_pwr * 42.0
		if prey.has_method("take_damage"):
			prey.take_damage(dmg, "hunted by %s" % animal_name, self)
		hunger = minf(100.0, hunger + 58.0)
		var p_name: String = prey.animal_name if "animal_name" in prey else str(prey.npc_name)
		record_history("Hunted %s" % p_name, world)
		if world != null and world.has_method("record_world_event"):
			world.record_world_event("conflict", "%s hunted %s" % [animal_name, p_name], self)
		VfxFactory.spawn_burst(world.get_vfx_root(), prey.global_position + up * 0.7, "chop")
		return true
	else:
		take_damage(24.0, "repelled by prey")
		record_history("Repelled while hunting", world)
		VfxFactory.spawn_burst(world.get_vfx_root(), global_position + up * 0.7, "land")
		return false


func _steer_toward(target: Vector3, sim_dt: float, phys_dt_raw: float, speed: float) -> void:
	var up := up_direction
	var to_t := target - global_position
	to_t -= up * to_t.dot(up)
	var dir := to_t.normalized() if to_t.length_squared() > 0.001 else Vector3.ZERO
	var v_rad := velocity.dot(up)
	if _world != null and is_on_floor() and _jump_cooldown <= 0.0 and dir != Vector3.ZERO:
		var here_r: float = _world.get_surface_radius(global_position)
		var ahead_r: float = _world.get_surface_radius(global_position + dir * 0.65)
		var dr := ahead_r - here_r
		if dr > 0.14 and dr <= 1.25:
			v_rad = 6.8
			_jump_cooldown = 0.45
	var p_dt := minf(0.05, phys_dt_raw)
	if is_on_floor() and v_rad <= 0.0:
		v_rad = -1.5
	else:
		v_rad -= GRAVITY * p_dt
	velocity = dir * speed + up * v_rad
	move_and_slide()
	align_to_planet_up()
	if dir != Vector3.ZERO:
		_face_toward(global_position + dir, sim_dt)


func get_inspect_data() -> Dictionary:
	var age_txt := "Young" if is_young else "Adult"
	var role_txt := "Predator" if is_predator() else "Herbivore"
	return {
		"kind": "animal",
		"title": "%s (%s)" % [animal_name, get_species_name()],
		"subtitle": "%s • %s" % [role_txt, age_txt],
		"icon_key": "food" if not is_predator() else "wood",
		"bars": [
			{"label": "Food", "value": hunger, "color": "green"},
			{"label": "Drink", "value": thirst, "color": "blue"},
			{"label": "HP", "value": health, "color": "yellow"},
		],
		"stats": [
			"Doing: %s | Age: %.1fd" % [current_action_name, age_days],
			"Power: %.1f | Species: %s" % [get_combat_power(), get_species_name()],
			"Bonds: %s" % get_top_bonds_text(),
		],
		"history": get_history_entries(20),
	}
