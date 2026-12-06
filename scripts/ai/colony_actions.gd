class_name ColonyActions
extends RefCounted
## Concrete GOAP actions for survival, chores, professions, and socializing on the planet.


static func create_all() -> Array[GoapAction]:
	return [
		EatFromPantryAction.new(),
		ForageFoodAction.new(),
		DeliverFoodAction.new(),
		ChopWoodAction.new(),
		StokeCampfireAction.new(),
		WarmUpAtFireAction.new(),
		SleepAtBedAction.new(),
		ChatWithNpcAction.new(),
		WorkAtForgeAction.new(),
		BakeAtMarketAction.new(),
		WanderCampAction.new(),
	]


class EatFromPantryAction extends GoapAction:
	var _elapsed: float = 0.0
	var _vfx_cd: float = 0.0

	func _init() -> void:
		id = "eat_pantry"
		display_name = "Eat at Market"
		cost = 1.0
		interaction_range = 1.75
		preconditions = {"camp_has_food": true}
		effects = {"is_hungry": false}

	func check_procedural_precondition(_npc: Node, world: Node) -> bool:
		return world != null

	func get_target_position(_npc: Node, world: Node) -> Vector3:
		var b: Basis = world.get_surface_basis(world.pantry_pos)
		return world.get_surface_point(world.pantry_pos - b.x * 1.45 + b.z * 0.35)

	func on_start(_npc: Node, world: Node) -> bool:
		_elapsed = 0.0
		_vfx_cd = 0.25
		return world.food_stock > 0

	func perform(npc: Node, world: Node, delta: float) -> int:
		_elapsed += delta
		_vfx_cd -= delta
		if _vfx_cd <= 0.0:
			_vfx_cd = 0.85
			var up: Vector3 = npc.global_position.normalized()
			VfxFactory.spawn_burst(world.get_vfx_root(), npc.global_position + up * 0.85, "eat")
		if _elapsed >= 2.6:
			if not world.consume_food(1):
				return Status.FAILED
			npc.hunger = minf(100.0, npc.hunger + 58.0)
			return Status.COMPLETED
		return Status.RUNNING

	func get_active_anim() -> String:
		return "interact-right"


class ForageFoodAction extends GoapAction:
	var _bush_id: int = -1
	var _elapsed: float = 0.0
	var _vfx_cd: float = 0.0

	func _init() -> void:
		id = "forage_food"
		display_name = "Forage Berries"
		cost = 2.0
		interaction_range = 1.60
		preconditions = {}
		effects = {"has_food_item": true}

	func check_procedural_precondition(npc: Node, world: Node) -> bool:
		return world != null and world.has_available_bush(npc)

	func get_target_position(npc: Node, world: Node) -> Vector3:
		if _bush_id == -1:
			_bush_id = world.claim_nearest_bush(npc.global_position, npc)
		if _bush_id == -1:
			return npc.global_position
		return world.get_bush_pos(_bush_id)

	func on_start(npc: Node, world: Node) -> bool:
		_elapsed = 0.0
		_vfx_cd = 0.35
		if _bush_id == -1:
			_bush_id = world.claim_nearest_bush(npc.global_position, npc)
		return _bush_id != -1

	func perform(npc: Node, world: Node, delta: float) -> int:
		_elapsed += delta
		_vfx_cd -= delta
		if _vfx_cd <= 0.0:
			_vfx_cd = 0.9
			var bp: Vector3 = world.get_bush_pos(_bush_id)
			VfxFactory.spawn_burst(world.get_vfx_root(), bp + bp.normalized() * 0.55, "forage")
		if _elapsed >= 3.0:
			world.complete_bush_forage(_bush_id, npc)
			npc.set_carried_item("food")
			_bush_id = -1
			return Status.COMPLETED
		return Status.RUNNING

	func on_abort(npc: Node, world: Node) -> void:
		if _bush_id != -1:
			world.release_bush(_bush_id, npc)
			_bush_id = -1

	func get_active_anim() -> String:
		return "interact-right"


class DeliverFoodAction extends GoapAction:
	var _elapsed: float = 0.0

	func _init() -> void:
		id = "deliver_food"
		display_name = "Stock Market"
		cost = 1.0
		interaction_range = 1.75
		preconditions = {"has_food_item": true}
		effects = {"camp_has_food": true, "pantry_stocked": true, "has_food_item": false}

	func get_target_position(_npc: Node, world: Node) -> Vector3:
		var b: Basis = world.get_surface_basis(world.pantry_pos)
		return world.get_surface_point(world.pantry_pos - b.x * 1.45)

	func on_start(npc: Node, _world: Node) -> bool:
		_elapsed = 0.0
		return npc.carried_item == "food"

	func perform(npc: Node, world: Node, delta: float) -> int:
		_elapsed += delta
		if _elapsed >= 0.9:
			npc.set_carried_item("")
			world.add_food(2)
			var up: Vector3 = world.pantry_pos.normalized()
			VfxFactory.spawn_burst(world.get_vfx_root(), world.pantry_pos + up * 0.85, "eat")
			return Status.COMPLETED
		return Status.RUNNING

	func get_active_anim() -> String:
		return "pick-up"


class ChopWoodAction extends GoapAction:
	var _tree_id: int = -1
	var _elapsed: float = 0.0
	var _vfx_cd: float = 0.0

	func _init() -> void:
		id = "chop_wood"
		display_name = "Chop Firewood"
		cost = 2.2
		interaction_range = 1.75
		preconditions = {}
		effects = {"has_wood": true}

	func check_procedural_precondition(npc: Node, world: Node) -> bool:
		return world != null and world.has_available_tree(npc)

	func get_target_position(npc: Node, world: Node) -> Vector3:
		if _tree_id == -1:
			_tree_id = world.claim_nearest_tree(npc.global_position, npc)
		if _tree_id == -1:
			return npc.global_position
		return world.get_tree_pos(_tree_id)

	func on_start(npc: Node, world: Node) -> bool:
		_elapsed = 0.0
		_vfx_cd = 0.3
		if _tree_id == -1:
			_tree_id = world.claim_nearest_tree(npc.global_position, npc)
		return _tree_id != -1

	func perform(npc: Node, world: Node, delta: float) -> int:
		_elapsed += delta
		_vfx_cd -= delta
		if _vfx_cd <= 0.0:
			_vfx_cd = 0.75
			var tp: Vector3 = world.get_tree_pos(_tree_id)
			VfxFactory.spawn_burst(world.get_vfx_root(), tp + tp.normalized() * 0.9, "chop")
		if _elapsed >= 3.4:
			world.complete_tree_chop(_tree_id, npc)
			npc.set_carried_item("wood")
			_tree_id = -1
			return Status.COMPLETED
		return Status.RUNNING

	func on_abort(npc: Node, world: Node) -> void:
		if _tree_id != -1:
			world.release_tree(_tree_id, npc)
			_tree_id = -1

	func get_active_anim() -> String:
		return "attack-melee-right"


class StokeCampfireAction extends GoapAction:
	var _elapsed: float = 0.0

	func _init() -> void:
		id = "stoke_fire"
		display_name = "Stoke Hearth"
		cost = 1.0
		interaction_range = 1.95
		preconditions = {"has_wood": true}
		effects = {"camp_fire_low": false, "fire_stocked": true, "has_wood": false}

	func get_target_position(_npc: Node, world: Node) -> Vector3:
		var b: Basis = world.get_surface_basis(world.campfire_pos)
		return world.get_surface_point(world.campfire_pos + b.x * 1.2 + b.z * 0.8)

	func on_start(npc: Node, _world: Node) -> bool:
		_elapsed = 0.0
		return npc.carried_item == "wood"

	func perform(npc: Node, world: Node, delta: float) -> int:
		_elapsed += delta
		if _elapsed >= 1.1:
			npc.set_carried_item("")
			world.add_campfire_fuel(38.0)
			var up: Vector3 = world.campfire_pos.normalized()
			VfxFactory.spawn_burst(world.get_vfx_root(), world.campfire_pos + up * 0.45, "stoke")
			return Status.COMPLETED
		return Status.RUNNING

	func get_active_anim() -> String:
		return "pick-up"


class WarmUpAtFireAction extends GoapAction:
	var _elapsed: float = 0.0
	var _angle: float = 0.0

	func _init() -> void:
		id = "warm_fire"
		display_name = "Warm at Hearth"
		cost = 1.2
		interaction_range = 2.0
		preconditions = {"camp_fire_low": false}
		effects = {"is_cold": false}

	func get_target_position(npc: Node, world: Node) -> Vector3:
		_angle = float(npc.get_instance_id() % 360) * 0.017453
		var b: Basis = world.get_surface_basis(world.campfire_pos)
		return world.get_surface_point(world.campfire_pos + (b.x * cos(_angle) + b.z * sin(_angle)) * 1.85)

	func on_start(_npc: Node, world: Node) -> bool:
		_elapsed = 0.0
		return world.campfire_fuel > 8.0

	func perform(npc: Node, world: Node, delta: float) -> int:
		if world.campfire_fuel <= 4.0:
			return Status.FAILED
		_elapsed += delta
		npc.warmth = minf(100.0, npc.warmth + 16.5 * delta)
		if _elapsed >= 3.6 or npc.warmth >= 94.0:
			return Status.COMPLETED
		return Status.RUNNING

	func get_active_anim() -> String:
		return "idle"


class SleepAtBedAction extends GoapAction:
	var _bed_id: int = -1
	var _elapsed: float = 0.0
	var _vfx_cd: float = 0.0

	func _init() -> void:
		id = "sleep_bed"
		display_name = "Rest at Cottage"
		cost = 1.4
		interaction_range = 1.35
		preconditions = {}
		effects = {"is_tired": false}

	func check_procedural_precondition(npc: Node, world: Node) -> bool:
		return world != null and world.has_free_bed(npc)

	func get_target_position(npc: Node, world: Node) -> Vector3:
		if _bed_id == -1:
			_bed_id = world.claim_free_bed(npc)
		if _bed_id == -1:
			return npc.global_position
		return world.bed_slots[_bed_id]["position"]

	func on_start(npc: Node, world: Node) -> bool:
		_elapsed = 0.0
		_vfx_cd = 0.5
		if _bed_id == -1:
			_bed_id = world.claim_free_bed(npc)
		return _bed_id != -1

	func perform(npc: Node, world: Node, delta: float) -> int:
		_elapsed += delta
		_vfx_cd -= delta
		npc.energy = minf(100.0, npc.energy + 14.0 * delta)
		if _vfx_cd <= 0.0:
			_vfx_cd = 1.35
			var up: Vector3 = npc.global_position.normalized()
			VfxFactory.spawn_burst(world.get_vfx_root(), npc.global_position + up * 1.0, "sleep")
		if _elapsed >= 4.8 or npc.energy >= 94.0:
			world.release_bed(_bed_id, npc)
			_bed_id = -1
			return Status.COMPLETED
		return Status.RUNNING

	func on_abort(npc: Node, world: Node) -> void:
		if _bed_id != -1:
			world.release_bed(_bed_id, npc)
			_bed_id = -1

	func get_active_anim() -> String:
		return "sit"


class ChatWithNpcAction extends GoapAction:
	var _partner: Node = null
	var _elapsed: float = 0.0
	var _vfx_cd: float = 0.0

	func _init() -> void:
		id = "chat_npc"
		display_name = "Chat with Villager"
		cost = 1.5
		interaction_range = 2.05
		preconditions = {}
		effects = {"is_lonely": false}

	func check_procedural_precondition(npc: Node, world: Node) -> bool:
		return _find_partner(npc, world) != null

	func _find_partner(npc: Node, world: Node) -> Node:
		if world == null:
			return null
		var best: Node = null
		var best_dist := INF
		for other in world.npcs:
			if other == npc or not is_instance_valid(other):
				continue
			if other.is_dragged or other.is_sleeping():
				continue
			var d: float = npc.global_position.distance_squared_to(other.global_position)
			if d < best_dist:
				best_dist = d
				best = other
		return best

	func get_target_position(npc: Node, world: Node) -> Vector3:
		if _partner == null or not is_instance_valid(_partner):
			_partner = _find_partner(npc, world)
		if _partner == null:
			var b: Basis = world.get_surface_basis(world.campfire_pos)
			return world.get_surface_point(world.campfire_pos + b.z * 1.8)
		return _partner.global_position

	func on_start(npc: Node, world: Node) -> bool:
		_elapsed = 0.0
		_vfx_cd = 0.4
		_partner = _find_partner(npc, world)
		return _partner != null

	func perform(npc: Node, world: Node, delta: float) -> int:
		if _partner == null or not is_instance_valid(_partner) or _partner.is_dragged:
			return Status.FAILED
		if npc.global_position.distance_to(_partner.global_position) > 3.8:
			return Status.FAILED
		_elapsed += delta
		_vfx_cd -= delta
		npc.face_toward(_partner.global_position, delta)
		npc.social = minf(100.0, npc.social + 15.0 * delta)
		_partner.social = minf(100.0, _partner.social + 10.0 * delta)
		if _vfx_cd <= 0.0:
			_vfx_cd = 1.15
			var mid: Vector3 = (npc.global_position + _partner.global_position) * 0.5
			VfxFactory.spawn_burst(world.get_vfx_root(), mid + mid.normalized() * 1.15, "social")
		if _elapsed >= 3.2 or npc.social >= 92.0:
			return Status.COMPLETED
		return Status.RUNNING

	func on_abort(_npc: Node, _world: Node) -> void:
		_partner = null

	func get_active_anim() -> String:
		return "emote-yes"


class WorkAtForgeAction extends GoapAction:
	var _elapsed: float = 0.0
	var _vfx_cd: float = 0.0

	func _init() -> void:
		id = "work_forge"
		display_name = "Forge Tools"
		cost = 1.4
		interaction_range = 1.65
		preconditions = {}
		effects = {"worked_forge": true}

	func check_procedural_precondition(_npc: Node, world: Node) -> bool:
		return world != null

	func get_target_position(_npc: Node, world: Node) -> Vector3:
		var b: Basis = world.get_surface_basis(world.forge_pos)
		return world.get_surface_point(world.forge_pos - b.x * 1.35)

	func on_start(_npc: Node, _world: Node) -> bool:
		_elapsed = 0.0
		_vfx_cd = 0.25
		return true

	func perform(_npc: Node, world: Node, delta: float) -> int:
		_elapsed += delta
		_vfx_cd -= delta
		if _vfx_cd <= 0.0:
			_vfx_cd = 0.72
			var b: Basis = world.get_surface_basis(world.forge_pos)
			var up: Vector3 = world.forge_pos.normalized()
			VfxFactory.spawn_burst(world.get_vfx_root(), world.forge_pos - b.x * 1.05 + up * 0.78, "stoke")
		if _elapsed >= 4.2:
			return Status.COMPLETED
		return Status.RUNNING

	func get_active_anim() -> String:
		return "attack-melee-right"


class BakeAtMarketAction extends GoapAction:
	var _elapsed: float = 0.0
	var _vfx_cd: float = 0.0

	func _init() -> void:
		id = "bake_market"
		display_name = "Bake Bread"
		cost = 1.4
		interaction_range = 1.75
		preconditions = {}
		effects = {"worked_bakery": true}

	func check_procedural_precondition(_npc: Node, world: Node) -> bool:
		return world != null

	func get_target_position(_npc: Node, world: Node) -> Vector3:
		var b: Basis = world.get_surface_basis(world.pantry_pos)
		return world.get_surface_point(world.pantry_pos - b.x * 1.30)

	func on_start(_npc: Node, _world: Node) -> bool:
		_elapsed = 0.0
		_vfx_cd = 0.35
		return true

	func perform(_npc: Node, world: Node, delta: float) -> int:
		_elapsed += delta
		_vfx_cd -= delta
		if _vfx_cd <= 0.0:
			_vfx_cd = 0.95
			var b: Basis = world.get_surface_basis(world.pantry_pos)
			var up: Vector3 = world.pantry_pos.normalized()
			VfxFactory.spawn_burst(world.get_vfx_root(), world.pantry_pos - b.x * 0.2 + up * 0.9, "eat")
		if _elapsed >= 4.0:
			if world.food_stock < 8:
				world.add_food(1)
			return Status.COMPLETED
		return Status.RUNNING

	func get_active_anim() -> String:
		return "interact-right"


class WanderCampAction extends GoapAction:
	var _target: Vector3 = Vector3.ZERO
	var _elapsed: float = 0.0

	func _init() -> void:
		id = "wander"
		display_name = "Stroll Village"
		cost = 1.0
		interaction_range = 1.0
		preconditions = {}
		effects = {"patrolled": true}

	func get_target_position(_npc: Node, world: Node) -> Vector3:
		if _target == Vector3.ZERO:
			var b: Basis = world.get_surface_basis(world.campfire_pos)
			for _attempt in 10:
				var angle := randf_range(0.0, TAU)
				var r := randf_range(2.2, 5.2)
				var cand: Vector3 = world.campfire_pos + (b.x * cos(angle) + b.z * sin(angle)) * r
				if world != null and not world.is_water_at_dir(cand):
					_target = world.get_surface_point(cand)
					break
			if _target == Vector3.ZERO:
				_target = world.get_surface_point(world.campfire_pos + b.x * 2.2)
		return _target

	func on_start(_npc: Node, _world: Node) -> bool:
		_elapsed = 0.0
		return true

	func perform(_npc: Node, _world: Node, delta: float) -> int:
		_elapsed += delta
		if _elapsed >= 1.8:
			_target = Vector3.ZERO
			return Status.COMPLETED
		return Status.RUNNING

	func on_abort(_npc: Node, _world: Node) -> void:
		_target = Vector3.ZERO

	func get_active_anim() -> String:
		return "idle"
