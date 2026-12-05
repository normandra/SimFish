class_name ColonyActions
extends RefCounted
## Concrete GOAP actions for survival, chores, and socializing in the SimFish colony.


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
		display_name = "Eat at Pantry"
		cost = 1.0
		interaction_range = 1.65
		preconditions = {"camp_has_food": true}
		effects = {"is_hungry": false}

	func check_procedural_precondition(_npc: Node, world: Node) -> bool:
		return world != null

	func get_target_position(_npc: Node, world: Node) -> Vector3:
		return world.pantry_pos + Vector3(-0.9, 0.0, 0.9)

	func on_start(_npc: Node, world: Node) -> bool:
		_elapsed = 0.0
		_vfx_cd = 0.25
		return world.food_stock > 0

	func perform(npc: Node, world: Node, delta: float) -> int:
		_elapsed += delta
		_vfx_cd -= delta
		if _vfx_cd <= 0.0:
			_vfx_cd = 0.85
			VfxFactory.spawn_burst(world.get_vfx_root(), npc.global_position + Vector3(0, 0.85, 0), "eat")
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
		interaction_range = 1.45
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
			VfxFactory.spawn_burst(world.get_vfx_root(), world.get_bush_pos(_bush_id) + Vector3(0, 0.55, 0), "forage")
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
		display_name = "Stock Pantry"
		cost = 1.0
		interaction_range = 1.65
		preconditions = {"has_food_item": true}
		effects = {"camp_has_food": true, "pantry_stocked": true, "has_food_item": false}

	func get_target_position(_npc: Node, world: Node) -> Vector3:
		return world.pantry_pos + Vector3(-0.9, 0.0, 0.9)

	func on_start(npc: Node, _world: Node) -> bool:
		_elapsed = 0.0
		return npc.carried_item == "food"

	func perform(npc: Node, world: Node, delta: float) -> int:
		_elapsed += delta
		if _elapsed >= 0.9:
			npc.set_carried_item("")
			world.add_food(2)
			VfxFactory.spawn_burst(world.get_vfx_root(), world.pantry_pos + Vector3(0, 0.85, 0), "eat")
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
		interaction_range = 1.55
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
			VfxFactory.spawn_burst(world.get_vfx_root(), world.get_tree_pos(_tree_id) + Vector3(0, 0.9, 0), "chop")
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
		display_name = "Stoke Campfire"
		cost = 1.0
		interaction_range = 1.85
		preconditions = {"has_wood": true}
		effects = {"camp_fire_low": false, "fire_stocked": true, "has_wood": false}

	func get_target_position(_npc: Node, world: Node) -> Vector3:
		return world.campfire_pos + Vector3(1.1, 0.0, 0.8)

	func on_start(npc: Node, _world: Node) -> bool:
		_elapsed = 0.0
		return npc.carried_item == "wood"

	func perform(npc: Node, world: Node, delta: float) -> int:
		_elapsed += delta
		if _elapsed >= 1.1:
			npc.set_carried_item("")
			world.add_campfire_fuel(38.0)
			VfxFactory.spawn_burst(world.get_vfx_root(), world.campfire_pos + Vector3(0, 0.4, 0), "stoke")
			return Status.COMPLETED
		return Status.RUNNING

	func get_active_anim() -> String:
		return "pick-up"


class WarmUpAtFireAction extends GoapAction:
	var _elapsed: float = 0.0
	var _angle: float = 0.0

	func _init() -> void:
		id = "warm_fire"
		display_name = "Warm at Fire"
		cost = 1.2
		interaction_range = 1.95
		preconditions = {"camp_fire_low": false}
		effects = {"is_cold": false}

	func get_target_position(npc: Node, world: Node) -> Vector3:
		_angle = float(npc.get_instance_id() % 360) * 0.017453
		return world.campfire_pos + Vector3(cos(_angle) * 1.75, 0.0, sin(_angle) * 1.75)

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
		display_name = "Rest in Bed"
		cost = 1.4
		interaction_range = 1.15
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
			VfxFactory.spawn_burst(world.get_vfx_root(), npc.global_position + Vector3(0, 1.0, 0), "sleep")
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
		display_name = "Chat with Friend"
		cost = 1.5
		interaction_range = 1.95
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
			return world.campfire_pos + Vector3(0.0, 0.0, 1.8)
		return _partner.global_position

	func on_start(npc: Node, world: Node) -> bool:
		_elapsed = 0.0
		_vfx_cd = 0.4
		_partner = _find_partner(npc, world)
		return _partner != null

	func perform(npc: Node, world: Node, delta: float) -> int:
		if _partner == null or not is_instance_valid(_partner) or _partner.is_dragged:
			return Status.FAILED
		# If partner drifted far away, fail cleanly so GOAP re-plans or walks closer
		if npc.global_position.distance_to(_partner.global_position) > 3.6:
			return Status.FAILED
		_elapsed += delta
		_vfx_cd -= delta
		npc.face_toward(_partner.global_position, delta)
		npc.social = minf(100.0, npc.social + 15.0 * delta)
		_partner.social = minf(100.0, _partner.social + 10.0 * delta)
		if _vfx_cd <= 0.0:
			_vfx_cd = 1.15
			var mid: Vector3 = (npc.global_position + _partner.global_position) * 0.5 + Vector3(0, 1.15, 0)
			VfxFactory.spawn_burst(world.get_vfx_root(), mid, "social")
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
		interaction_range = 1.55
		preconditions = {}
		effects = {"worked_forge": true}

	func check_procedural_precondition(_npc: Node, world: Node) -> bool:
		return world != null

	func get_target_position(_npc: Node, world: Node) -> Vector3:
		return world.forge_pos + Vector3(-1.35, 0.0, 0.0)

	func on_start(_npc: Node, _world: Node) -> bool:
		_elapsed = 0.0
		_vfx_cd = 0.25
		return true

	func perform(_npc: Node, world: Node, delta: float) -> int:
		_elapsed += delta
		_vfx_cd -= delta
		if _vfx_cd <= 0.0:
			_vfx_cd = 0.72
			VfxFactory.spawn_burst(world.get_vfx_root(), world.forge_pos + Vector3(-1.05, 0.78, 0.0), "stoke")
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
		interaction_range = 1.65
		preconditions = {}
		effects = {"worked_bakery": true}

	func check_procedural_precondition(_npc: Node, world: Node) -> bool:
		return world != null

	func get_target_position(_npc: Node, world: Node) -> Vector3:
		return world.pantry_pos + Vector3(-1.25, 0.0, 0.1)

	func on_start(_npc: Node, _world: Node) -> bool:
		_elapsed = 0.0
		_vfx_cd = 0.35
		return true

	func perform(_npc: Node, world: Node, delta: float) -> int:
		_elapsed += delta
		_vfx_cd -= delta
		if _vfx_cd <= 0.0:
			_vfx_cd = 0.95
			VfxFactory.spawn_burst(world.get_vfx_root(), world.pantry_pos + Vector3(-0.2, 0.9, 0.0), "eat")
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
		display_name = "Patrol Camp"
		cost = 1.0
		interaction_range = 0.9
		preconditions = {}
		effects = {"patrolled": true}

	func get_target_position(_npc: Node, world: Node) -> Vector3:
		if _target == Vector3.ZERO:
			for _attempt in 10:
				var angle := randf_range(0.0, TAU)
				var r := randf_range(2.0, 6.2)
				var px := cos(angle) * r
				var pz := sin(angle) * r
				if world != null and not world.is_water_at(px, pz) and world.get_ground_y(px, pz) <= 1.1:
					_target = Vector3(px, world.get_ground_y(px, pz), pz)
					break
			if _target == Vector3.ZERO:
				_target = Vector3(1.8, 0.0, 1.8)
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
