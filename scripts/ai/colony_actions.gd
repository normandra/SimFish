class_name ColonyActions
extends RefCounted
## Concrete GOAP actions for survival, resource gathering, geological mining, research, and construction.


static func create_all() -> Array[GoapAction]:
	return [
		EatFromPantryAction.new(),
		EatWildBerriesAction.new(),
		ForageFoodAction.new(),
		DeliverFoodAction.new(),
		ChopWoodAction.new(),
		DeliverWoodAction.new(),
		StokeCampfireAction.new(),
		MineResourceAction.new(),
		DeliverMineralAction.new(),
		ResearchTechAction.new(),
		BuildStructureAction.new(),
		PlantSeedAction.new(),
		WarmUpAtFireAction.new(),
		HuddleForWarmthAction.new(),
		SleepAtBedAction.new(),
		SleepOnGroundAction.new(),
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
		display_name = "Eat Food"
		cost = 1.0
		interaction_range = 1.85
		preconditions = {"camp_has_food": true}
		effects = {"is_hungry": false}

	func check_procedural_precondition(_npc: Node, world: Node) -> bool:
		return world != null and world.has_food_storage()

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


class EatWildBerriesAction extends GoapAction:
	var _bush_id: int = -1
	var _elapsed: float = 0.0
	var _vfx_cd: float = 0.0

	func _init() -> void:
		id = "eat_wild_berries"
		display_name = "Eat Wild Berries"
		cost = 2.6
		interaction_range = 1.65
		preconditions = {}
		effects = {"is_hungry": false}

	func check_procedural_precondition(npc: Node, world: Node) -> bool:
		return world != null and not world.has_food_storage() and world.has_available_bush(npc)

	func get_target_position(npc: Node, world: Node) -> Vector3:
		if _bush_id == -1:
			_bush_id = world.claim_nearest_bush(npc.global_position, npc)
		if _bush_id == -1:
			return npc.global_position
		return world.get_bush_pos(_bush_id)

	func on_start(npc: Node, world: Node) -> bool:
		_elapsed = 0.0
		_vfx_cd = 0.3
		if _bush_id == -1:
			_bush_id = world.claim_nearest_bush(npc.global_position, npc)
		return _bush_id != -1

	func perform(npc: Node, world: Node, delta: float) -> int:
		_elapsed += delta
		_vfx_cd -= delta
		if _vfx_cd <= 0.0:
			_vfx_cd = 0.85
			var up: Vector3 = npc.global_position.normalized()
			VfxFactory.spawn_burst(world.get_vfx_root(), npc.global_position + up * 0.75, "eat")
		if _elapsed >= 2.8:
			world.complete_bush_forage(_bush_id, npc)
			npc.hunger = minf(100.0, npc.hunger + 52.0)
			_bush_id = -1
			return Status.COMPLETED
		return Status.RUNNING

	func on_abort(npc: Node, world: Node) -> void:
		if _bush_id != -1:
			world.release_bush(_bush_id, npc)
			_bush_id = -1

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
		interaction_range = 1.65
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
		if _elapsed >= 3.0 / maxf(1.0, world.tech_tree.get_work_speed_mult() * 0.85):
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
		display_name = "Store Food"
		cost = 1.0
		interaction_range = 1.85
		preconditions = {"has_food_item": true}
		effects = {"camp_has_food": true, "pantry_stocked": true, "has_food_item": false}

	func check_procedural_precondition(_npc: Node, world: Node) -> bool:
		return world != null and world.has_food_storage()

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
		display_name = "Chop Tree"
		cost = 2.2
		interaction_range = 1.80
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
		var dur: float = 3.4 / float(world.tech_tree.get_work_speed_mult())
		if _elapsed >= dur:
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


class DeliverWoodAction extends GoapAction:
	var _elapsed: float = 0.0

	func _init() -> void:
		id = "deliver_wood"
		display_name = "Store Timber"
		cost = 1.0
		interaction_range = 1.85
		preconditions = {"has_wood": true}
		effects = {"wood_stocked": true, "has_wood": false}

	func get_target_position(_npc: Node, world: Node) -> Vector3:
		var b: Basis = world.get_surface_basis(world.stockpile_pos)
		return world.get_surface_point(world.stockpile_pos - b.x * 1.4)

	func on_start(npc: Node, _world: Node) -> bool:
		_elapsed = 0.0
		return npc.carried_item == "wood"

	func perform(npc: Node, world: Node, delta: float) -> int:
		_elapsed += delta
		if _elapsed >= 0.85:
			npc.set_carried_item("")
			world.add_wood(2)
			var up: Vector3 = world.stockpile_pos.normalized()
			VfxFactory.spawn_burst(world.get_vfx_root(), world.stockpile_pos + up * 0.8, "chop")
			return Status.COMPLETED
		return Status.RUNNING

	func get_active_anim() -> String:
		return "pick-up"


class StokeCampfireAction extends GoapAction:
	var _elapsed: float = 0.0

	func _init() -> void:
		id = "stoke_fire"
		display_name = "Stoke Hearth"
		cost = 1.0
		interaction_range = 1.95
		preconditions = {"has_wood": true}
		effects = {"camp_fire_low": false, "fire_stocked": true, "has_wood": false}

	func check_procedural_precondition(_npc: Node, world: Node) -> bool:
		return world != null and world.is_building_completed("hearth")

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


class MineResourceAction extends GoapAction:
	var _mine_id: int = -1
	var _elapsed: float = 0.0
	var _vfx_cd: float = 0.0

	func _init() -> void:
		id = "mine_resource"
		display_name = "Mine Rock / Ore"
		cost = 2.0
		interaction_range = 1.90
		preconditions = {}
		effects = {"has_mineral": true}

	func check_procedural_precondition(npc: Node, world: Node) -> bool:
		return world != null and world.has_available_mine(npc)

	func _preferred_kind(world: Node) -> String:
		var site: BuildingEntity = world.get_active_construction_site()
		if site != null and site.needs_material() == "ore" and world.tech_tree.is_unlocked("deep_mining"):
			return "ore"
		if world.tech_tree.is_unlocked("deep_mining") and world.ore_stock < 3:
			return "ore"
		return "stone"

	func get_target_position(npc: Node, world: Node) -> Vector3:
		if _mine_id == -1:
			_mine_id = world.claim_nearest_mine(npc.global_position, npc, _preferred_kind(world))
		if _mine_id == -1:
			return npc.global_position
		return world.get_mine_pos(_mine_id)

	func on_start(npc: Node, world: Node) -> bool:
		_elapsed = 0.0
		_vfx_cd = 0.3
		if _mine_id == -1:
			_mine_id = world.claim_nearest_mine(npc.global_position, npc, _preferred_kind(world))
		return _mine_id != -1

	func perform(npc: Node, world: Node, delta: float) -> int:
		_elapsed += delta
		_vfx_cd -= delta
		if _vfx_cd <= 0.0:
			_vfx_cd = 0.72
			var mp: Vector3 = world.get_mine_pos(_mine_id)
			VfxFactory.spawn_burst(world.get_vfx_root(), mp + mp.normalized() * 0.75, "stoke")
		var hard: float = world.get_mine_hardness(_mine_id)
		var dur: float = (2.6 + hard * 1.4) / float(world.tech_tree.get_work_speed_mult())
		if _elapsed >= dur:
			var kind: String = world.complete_mine_dig(_mine_id, npc)
			npc.set_carried_item(kind)
			_mine_id = -1
			return Status.COMPLETED
		return Status.RUNNING

	func on_abort(npc: Node, world: Node) -> void:
		if _mine_id != -1:
			world.release_mine(_mine_id, npc)
			_mine_id = -1

	func get_active_anim() -> String:
		return "attack-melee-right"


class DeliverMineralAction extends GoapAction:
	var _elapsed: float = 0.0

	func _init() -> void:
		id = "deliver_mineral"
		display_name = "Store Minerals"
		cost = 1.0
		interaction_range = 1.85
		preconditions = {"has_mineral": true}
		effects = {"mineral_stocked": true, "has_mineral": false}

	func get_target_position(_npc: Node, world: Node) -> Vector3:
		var b: Basis = world.get_surface_basis(world.stockpile_pos)
		return world.get_surface_point(world.stockpile_pos - b.x * 1.35)

	func on_start(npc: Node, _world: Node) -> bool:
		_elapsed = 0.0
		return npc.carried_item == "stone" or npc.carried_item == "ore"

	func perform(npc: Node, world: Node, delta: float) -> int:
		_elapsed += delta
		if _elapsed >= 0.85:
			if npc.carried_item == "ore":
				world.add_ore(2)
			else:
				world.add_stone(2)
			npc.set_carried_item("")
			var up: Vector3 = world.stockpile_pos.normalized()
			VfxFactory.spawn_burst(world.get_vfx_root(), world.stockpile_pos + up * 0.85, "stoke")
			return Status.COMPLETED
		return Status.RUNNING

	func get_active_anim() -> String:
		return "pick-up"


class ResearchTechAction extends GoapAction:
	var _elapsed: float = 0.0
	var _vfx_cd: float = 0.0

	func _init() -> void:
		id = "research_tech"
		display_name = "Experiment / Study"
		cost = 1.6
		interaction_range = 1.85
		preconditions = {}
		effects = {"researched_tech": true}

	func check_procedural_precondition(_npc: Node, world: Node) -> bool:
		if world == null or world.tech_tree == null:
			return false
		var tid: String = world.tech_tree.active_tech_id
		return not tid.is_empty() and world.tech_tree.can_research(tid)

	func get_target_position(_npc: Node, world: Node) -> Vector3:
		var b: Basis = world.get_surface_basis(world.research_pos)
		return world.get_surface_point(world.research_pos + b.z * 1.25)

	func on_start(_npc: Node, world: Node) -> bool:
		_elapsed = 0.0
		_vfx_cd = 0.35
		return not world.tech_tree.active_tech_id.is_empty()

	func perform(_npc: Node, world: Node, delta: float) -> int:
		_elapsed += delta
		_vfx_cd -= delta
		if _vfx_cd <= 0.0:
			_vfx_cd = 0.95
			var up: Vector3 = world.research_pos.normalized()
			VfxFactory.spawn_burst(world.get_vfx_root(), world.research_pos + up * 1.1, "social")
		if _elapsed >= 3.2:
			world.tech_tree.add_research_points(6.5)
			return Status.COMPLETED
		return Status.RUNNING

	func get_active_anim() -> String:
		return "interact-right"


class BuildStructureAction extends GoapAction:
	var _elapsed: float = 0.0
	var _vfx_cd: float = 0.0

	func _init() -> void:
		id = "build_structure"
		display_name = "Build Structure"
		cost = 1.4
		interaction_range = 2.05
		preconditions = {}
		effects = {"built_progress": true}

	func check_procedural_precondition(npc: Node, world: Node) -> bool:
		if world == null:
			return false
		var site: BuildingEntity = world.get_active_construction_site()
		if site == null:
			return false
		if site.has_all_materials():
			return true
		var need := site.needs_material()
		return npc.carried_item == need or world.has_material(need, 1)

	func get_target_position(_npc: Node, world: Node) -> Vector3:
		var site: BuildingEntity = world.get_active_construction_site()
		if site == null:
			return world.campfire_pos
		var b: Basis = world.get_surface_basis(site.global_position)
		return world.get_surface_point(site.global_position + b.x * 1.35)

	func on_start(_npc: Node, world: Node) -> bool:
		_elapsed = 0.0
		_vfx_cd = 0.3
		return world.get_active_construction_site() != null

	func perform(npc: Node, world: Node, delta: float) -> int:
		var site: BuildingEntity = world.get_active_construction_site()
		if site == null:
			return Status.COMPLETED
		while not site.has_all_materials():
			var need := site.needs_material()
			if npc.carried_item == need:
				site.deliver_material(need)
				npc.set_carried_item("")
			elif world.consume_material(need, 1):
				site.deliver_material(need)
			else:
				break
		_elapsed += delta
		_vfx_cd -= delta
		if _vfx_cd <= 0.0:
			_vfx_cd = 0.70
			var up: Vector3 = site.global_position.normalized()
			VfxFactory.spawn_burst(world.get_vfx_root(), site.global_position + up * 0.9, "chop")
		if _elapsed >= 2.8:
			if site.has_all_materials():
				if site.add_work(36.0):
					world.complete_building(site)
			else:
				site.add_work(12.0)
			return Status.COMPLETED
		return Status.RUNNING

	func get_active_anim() -> String:
		return "attack-melee-right"


class PlantSeedAction extends GoapAction:
	var _target: Vector3 = Vector3.ZERO
	var _elapsed: float = 0.0

	func _init() -> void:
		id = "plant_seed"
		display_name = "Plant Tree Seed"
		cost = 2.0
		interaction_range = 1.6
		preconditions = {}
		effects = {"planted_seed": true}

	func check_procedural_precondition(_npc: Node, world: Node) -> bool:
		return world != null and world.tech_tree.is_unlocked("silviculture") and world.count_living_trees() < 12

	func get_target_position(_npc: Node, world: Node) -> Vector3:
		if _target == Vector3.ZERO:
			var ang := randf_range(-PI * 0.75, 0.2)
			_target = world.get_surface_point(Vector3(cos(ang) * 0.56, 0.82, sin(ang) * 0.56))
		return _target

	func on_start(_npc: Node, _world: Node) -> bool:
		_elapsed = 0.0
		return true

	func perform(_npc: Node, world: Node, delta: float) -> int:
		_elapsed += delta
		if _elapsed >= 2.0:
			var spawned: TreeEntity = world.plant_seed_near_village()
			if spawned != null:
				VfxFactory.spawn_burst(world.get_vfx_root(), spawned.global_position + spawned.global_position.normalized() * 0.4, "forage")
			_target = Vector3.ZERO
			return Status.COMPLETED
		return Status.RUNNING

	func on_abort(_npc: Node, _world: Node) -> void:
		_target = Vector3.ZERO

	func get_active_anim() -> String:
		return "interact-right"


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

	func check_procedural_precondition(_npc: Node, world: Node) -> bool:
		return world != null and world.is_building_completed("hearth")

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


class HuddleForWarmthAction extends GoapAction:
	var _elapsed: float = 0.0

	func _init() -> void:
		id = "huddle_warmth"
		display_name = "Huddle for Warmth"
		cost = 3.0
		interaction_range = 1.85
		preconditions = {}
		effects = {"is_cold": false}

	func check_procedural_precondition(_npc: Node, world: Node) -> bool:
		return world != null and (not world.is_building_completed("hearth") or world.campfire_fuel <= 8.0)

	func get_target_position(npc: Node, world: Node) -> Vector3:
		for other in world.npcs:
			if other != npc and is_instance_valid(other) and not other.is_dragged:
				return world.get_surface_point(other.global_position)
		return world.campfire_pos

	func on_start(_npc: Node, _world: Node) -> bool:
		_elapsed = 0.0
		return true

	func perform(npc: Node, _world: Node, delta: float) -> int:
		_elapsed += delta
		npc.warmth = minf(100.0, npc.warmth + 10.5 * delta)
		if _elapsed >= 3.2 or npc.warmth >= 82.0:
			return Status.COMPLETED
		return Status.RUNNING

	func get_active_anim() -> String:
		return "sit"


class SleepAtBedAction extends GoapAction:
	var _bed_id: int = -1
	var _elapsed: float = 0.0
	var _vfx_cd: float = 0.0

	func _init() -> void:
		id = "sleep_bed"
		display_name = "Rest at Camp"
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
		var rate := 17.5 if world.is_building_completed("cottage") else 14.0
		npc.energy = minf(100.0, npc.energy + rate * delta)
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


class SleepOnGroundAction extends GoapAction:
	var _elapsed: float = 0.0
	var _vfx_cd: float = 0.0
	var _spot: Vector3 = Vector3.ZERO

	func _init() -> void:
		id = "sleep_ground"
		display_name = "Rest on Grass"
		cost = 2.8
		interaction_range = 1.5
		preconditions = {}
		effects = {"is_tired": false}

	func check_procedural_precondition(npc: Node, world: Node) -> bool:
		return world != null and not world.has_free_bed(npc)

	func get_target_position(npc: Node, world: Node) -> Vector3:
		if _spot == Vector3.ZERO:
			var ang := float(npc.get_instance_id() % 360) * 0.017453
			var b: Basis = world.get_surface_basis(world.campfire_pos)
			_spot = world.get_surface_point(world.campfire_pos + (b.x * cos(ang) + b.z * sin(ang)) * 2.1)
		return _spot

	func on_start(_npc: Node, _world: Node) -> bool:
		_elapsed = 0.0
		_vfx_cd = 0.5
		return true

	func perform(npc: Node, world: Node, delta: float) -> int:
		_elapsed += delta
		_vfx_cd -= delta
		npc.energy = minf(100.0, npc.energy + 10.5 * delta)
		if _vfx_cd <= 0.0:
			_vfx_cd = 1.4
			var up: Vector3 = npc.global_position.normalized()
			VfxFactory.spawn_burst(world.get_vfx_root(), npc.global_position + up * 0.9, "sleep")
		if _elapsed >= 4.2 or npc.energy >= 86.0:
			_spot = Vector3.ZERO
			return Status.COMPLETED
		return Status.RUNNING

	func on_abort(_npc: Node, _world: Node) -> void:
		_spot = Vector3.ZERO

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
		interaction_range = 1.75
		preconditions = {}
		effects = {"worked_forge": true}

	func check_procedural_precondition(_npc: Node, world: Node) -> bool:
		return world != null and world.is_building_completed("forge")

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
		return world != null and world.is_building_completed("bakery")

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
