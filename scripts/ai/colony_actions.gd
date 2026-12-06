class_name ColonyActions
extends RefCounted
## Concrete GOAP actions for survival, resource gathering, geological mining, research, and construction.


static func create_all() -> Array[GoapAction]:
	return [
		EatFromPantryAction.new(),
		EatPocketFoodAction.new(),
		EatWildBerriesAction.new(),
		FishAtShoreAction.new(),
		HuntAnimalAction.new(),
		StealResourceAction.new(),
		ShareFoodAction.new(),
		ForageFoodAction.new(),
		DeliverFoodAction.new(),
		ChopWoodAction.new(),
		DeliverWoodAction.new(),
		StokeCampfireAction.new(),
		MineResourceAction.new(),
		DeliverMineralAction.new(),
		CraftWeaponAction.new(),
		ResearchTechAction.new(),
		StakeBuildingAction.new(),
		BuildStructureAction.new(),
		PlantSeedAction.new(),
		TillFarmPlotAction.new(),
		TendFarmPlotAction.new(),
		HarvestFarmPlotAction.new(),
		CraftVehicleAction.new(),
		TeachKnowledgeAction.new(),
		MigrateToBetterLandAction.new(),
		WarmUpAtFireAction.new(),
		HuddleForWarmthAction.new(),
		SleepAtBedAction.new(),
		SleepOnGroundAction.new(),
		ChatWithNpcAction.new(),
		ReproduceAction.new(),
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

	func check_procedural_precondition(npc: Node, world: Node) -> bool:
		if world == null or npc == null or not world.has_food_storage():
			return false
		var anchor: Vector3 = npc.home_pos if npc.home_pos != Vector3.ZERO else npc.global_position
		return anchor.distance_to(world.pantry_pos) <= 12.0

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
			npc.record_history("Ate food from camp pantry", world)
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
		if world == null or npc == null:
			return false
		var anchor: Vector3 = npc.home_pos if npc.home_pos != Vector3.ZERO else npc.global_position
		var has_local_pantry: bool = world.has_food_storage() and anchor.distance_to(world.pantry_pos) <= 12.0
		return (not has_local_pantry) and world.has_nearby_bush(anchor, 13.5, npc)

	func get_target_position(npc: Node, world: Node) -> Vector3:
		if _bush_id == -1:
			var anchor: Vector3 = npc.home_pos if npc.home_pos != Vector3.ZERO else npc.global_position
			_bush_id = world.claim_nearest_bush_within(anchor, 13.5, npc)
		if _bush_id == -1:
			return npc.global_position
		return world.get_bush_pos(_bush_id)

	func on_start(npc: Node, world: Node) -> bool:
		_elapsed = 0.0
		_vfx_cd = 0.3
		if _bush_id == -1:
			var anchor: Vector3 = npc.home_pos if npc.home_pos != Vector3.ZERO else npc.global_position
			_bush_id = world.claim_nearest_bush_within(anchor, 13.5, npc)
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
			npc.personal_food = mini(3, npc.personal_food + 1)
			npc.record_history("Foraged & ate wild berries", world)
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
		if _elapsed >= 3.0 / maxf(1.0, float(npc.get_work_speed_mult()) * 0.85):
			world.complete_bush_forage(_bush_id, npc)
			npc.set_carried_item("food")
			npc.record_history("Foraged berries", world)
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

	func check_procedural_precondition(npc: Node, world: Node) -> bool:
		if world == null or npc == null or not world.has_food_storage():
			return false
		var anchor: Vector3 = npc.home_pos if npc.home_pos != Vector3.ZERO else npc.global_position
		return anchor.distance_to(world.pantry_pos) <= 12.0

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
			npc.record_history("Stored food at camp", world)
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
		var dur: float = 3.4 / float(npc.get_work_speed_mult())
		if _elapsed >= dur:
			world.complete_tree_chop(_tree_id, npc)
			npc.set_carried_item("wood")
			npc.record_history("Chopped timber", world)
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
			npc.record_history("Stored timber", world)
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
			npc.record_history("Stoked campfire hearth", world)
			var up: Vector3 = world.campfire_pos.normalized()
			VfxFactory.spawn_burst(world.get_vfx_root(), world.campfire_pos + up * 0.45, "stoke")
			return Status.COMPLETED
		return Status.RUNNING

	func get_active_anim() -> String:
		return "pick-up"


class MineResourceAction extends GoapAction:
	var _mine_id: int = -1
	var _quarry_target: Dictionary = {}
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
		if world == null:
			return false
		return world.has_available_mine(npc) or world.has_terrain_quarry_target(npc)

	func _preferred_kind(npc: Node, world: Node) -> String:
		var site: BuildingEntity = world.get_active_construction_site()
		if site != null and site.needs_material() == "ore" and npc.knows_tech("deep_mining"):
			return "ore"
		if npc.knows_tech("deep_mining") and world.ore_stock < 3:
			return "ore"
		return "stone"

	func get_target_position(npc: Node, world: Node) -> Vector3:
		if _mine_id == -1 and _quarry_target.is_empty():
			_mine_id = world.claim_nearest_mine(npc.global_position, npc, _preferred_kind(npc, world))
			if _mine_id == -1:
				_quarry_target = world.find_terrain_quarry_target(npc.global_position, npc)
		if _mine_id != -1:
			return world.get_mine_pos(_mine_id)
		if not _quarry_target.is_empty():
			return _quarry_target.get("stand_pos", npc.global_position)
		return npc.global_position

	func on_start(npc: Node, world: Node) -> bool:
		_elapsed = 0.0
		_vfx_cd = 0.3
		if _mine_id == -1 and _quarry_target.is_empty():
			_mine_id = world.claim_nearest_mine(npc.global_position, npc, _preferred_kind(npc, world))
			if _mine_id == -1:
				_quarry_target = world.find_terrain_quarry_target(npc.global_position, npc)
		return _mine_id != -1 or not _quarry_target.is_empty()

	func perform(npc: Node, world: Node, delta: float) -> int:
		_elapsed += delta
		_vfx_cd -= delta
		if _vfx_cd <= 0.0:
			_vfx_cd = 0.72
			var mp: Vector3 = world.get_mine_pos(_mine_id) if _mine_id != -1 else _quarry_target.get("world_pos", npc.global_position)
			VfxFactory.spawn_burst(world.get_vfx_root(), mp + mp.normalized() * 0.45, "stoke")
		var hard: float = world.get_mine_hardness(_mine_id) if _mine_id != -1 else 0.55
		var dur: float = (2.6 + hard * 1.4) / float(npc.get_work_speed_mult())
		if _elapsed >= dur:
			if _mine_id != -1:
				var kind: String = world.complete_mine_dig(_mine_id, npc)
				npc.set_carried_item(kind)
				npc.record_history("Mined %s" % kind, world)
				_mine_id = -1
			else:
				var q_kind: String = world.complete_terrain_dig(int(_quarry_target.get("cid", -1)), int(_quarry_target.get("layer", -1)), npc)
				npc.set_carried_item(q_kind)
				npc.record_history("Excavated %s block" % q_kind, world)
				_quarry_target.clear()
			return Status.COMPLETED
		return Status.RUNNING

	func on_abort(npc: Node, world: Node) -> void:
		if _mine_id != -1:
			world.release_mine(_mine_id, npc)
			_mine_id = -1
		_quarry_target.clear()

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
			var m_kind: String = npc.carried_item
			if m_kind == "ore":
				world.add_ore(2)
			else:
				world.add_stone(2)
			npc.set_carried_item("")
			npc.record_history("Stored %s" % m_kind, world)
			var up: Vector3 = world.stockpile_pos.normalized()
			VfxFactory.spawn_burst(world.get_vfx_root(), world.stockpile_pos + up * 0.85, "stoke")
			return Status.COMPLETED
		return Status.RUNNING

	func get_active_anim() -> String:
		return "pick-up"


class ResearchTechAction extends GoapAction:
	var _elapsed: float = 0.0
	var _vfx_cd: float = 0.0
	var _study_obj: Node3D = null

	func _init() -> void:
		id = "research_tech"
		display_name = "Study Object"
		cost = 1.6
		interaction_range = 2.15
		preconditions = {}
		effects = {"researched_tech": true}

	func check_procedural_precondition(npc: Node, world: Node) -> bool:
		if world == null or npc == null or npc.get("knowledge") == null:
			return false
		var tid: String = npc.knowledge.active_tech_id
		return not tid.is_empty() and npc.knowledge.can_research(tid)

	func _resolve_study_object(npc: Node, world: Node) -> Node3D:
		if world == null or npc == null or npc.get("knowledge") == null:
			return null
		var tid: String = npc.knowledge.active_tech_id
		var td: Dictionary = npc.knowledge.get_tech_def(tid)
		var sk: String = str(td.get("study_object", "tree"))
		return world.find_study_object_for(npc, sk)

	func get_target_position(npc: Node, world: Node) -> Vector3:
		if _study_obj == null or not is_instance_valid(_study_obj):
			_study_obj = _resolve_study_object(npc, world)
		if _study_obj != null and is_instance_valid(_study_obj):
			return world.get_surface_point(_study_obj.global_position)
		var anchor: Vector3 = npc.home_pos if npc.home_pos != Vector3.ZERO else world.research_pos
		var b: Basis = world.get_surface_basis(anchor)
		return world.get_surface_point(anchor + b.z * 1.25)

	func on_start(npc: Node, world: Node) -> bool:
		_elapsed = 0.0
		_vfx_cd = 0.35
		if _study_obj == null or not is_instance_valid(_study_obj):
			_study_obj = _resolve_study_object(npc, world)
		var tid: String = npc.knowledge.active_tech_id
		return not tid.is_empty() and npc.knowledge.can_research(tid)

	func perform(npc: Node, world: Node, delta: float) -> int:
		_elapsed += delta
		_vfx_cd -= delta
		if _vfx_cd <= 0.0:
			_vfx_cd = 0.95
			var fx_pos: Vector3 = _study_obj.global_position if (_study_obj != null and is_instance_valid(_study_obj)) else npc.global_position
			var up: Vector3 = fx_pos.normalized()
			VfxFactory.spawn_burst(world.get_vfx_root(), fx_pos + up * 1.05, "social")
		if _elapsed >= 3.2:
			var cur_tid: String = npc.knowledge.active_tech_id
			var cur_def: Dictionary = npc.knowledge.get_tech_def(cur_tid)
			var cur_name: String = str(cur_def.get("name", cur_tid))
			var obj_label: String = _study_obj.name if (_study_obj != null and is_instance_valid(_study_obj)) else "Nature"
			var unlocked_id: String = npc.knowledge.add_research_points(6.5)
			if not unlocked_id.is_empty():
				var udef: Dictionary = npc.knowledge.get_tech_def(unlocked_id)
				var uname: String = str(udef.get("name", unlocked_id))
				npc.record_history("Studied %s & discovered %s!" % [obj_label, uname], world)
				if _study_obj != null and is_instance_valid(_study_obj) and _study_obj.has_method("record_history"):
					_study_obj.record_history("Studied by %s (discovered %s!)" % [npc.npc_name, uname], world)
				if world.has_method("record_world_event"):
					world.record_world_event("discovery", "%s discovered %s" % [npc.npc_name, uname], npc)
			elif not cur_name.is_empty():
				npc.record_history("Studied %s (%s)" % [obj_label, cur_name], world)
			_study_obj = null
			return Status.COMPLETED
		return Status.RUNNING

	func on_abort(_npc: Node, _world: Node) -> void:
		_study_obj = null

	func get_active_anim() -> String:
		return "interact-right"


class StakeBuildingAction extends GoapAction:
	var _building_type: String = ""
	var _elapsed: float = 0.0
	var _vfx_cd: float = 0.0

	func _init() -> void:
		id = "stake_building"
		display_name = "Stake Build Site"
		cost = 1.5
		interaction_range = 2.0
		preconditions = {}
		effects = {"staked_building": true}

	func check_procedural_precondition(npc: Node, world: Node) -> bool:
		if world == null or npc == null or npc.is_child:
			return false
		var anchor: Vector3 = npc.home_pos if npc.home_pos != Vector3.ZERO else npc.global_position
		if anchor.distance_to(world.campfire_pos) > 12.0:
			return false
		return not str(world.pick_next_npc_building_type(npc)).is_empty()

	func get_target_position(npc: Node, world: Node) -> Vector3:
		if _building_type.is_empty():
			_building_type = world.pick_next_npc_building_type(npc)
		if _building_type.is_empty():
			return world.campfire_pos
		return world.get_next_plot_pos(_building_type)

	func on_start(npc: Node, world: Node) -> bool:
		_elapsed = 0.0
		_vfx_cd = 0.25
		_building_type = world.pick_next_npc_building_type(npc)
		return not _building_type.is_empty()

	func perform(npc: Node, world: Node, delta: float) -> int:
		if _building_type.is_empty() or world.get_active_construction_site() != null:
			_building_type = ""
			return Status.FAILED
		_elapsed += delta
		_vfx_cd -= delta
		if _vfx_cd <= 0.0:
			_vfx_cd = 0.70
			var pt: Vector3 = world.get_next_plot_pos(_building_type)
			VfxFactory.spawn_burst(world.get_vfx_root(), pt + pt.normalized() * 0.75, "chop")
		if _elapsed >= 1.8:
			if world.get_active_construction_site() == null and world.can_queue_building(_building_type, npc):
				var site: BuildingEntity = world.queue_building(_building_type, npc.npc_name)
				if site != null:
					npc.record_history("Staked %s site" % site.display_name, world)
			_building_type = ""
			return Status.COMPLETED
		return Status.RUNNING

	func on_abort(_npc: Node, _world: Node) -> void:
		_building_type = ""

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
				site.deliver_material(need, npc.npc_name)
				npc.set_carried_item("")
			elif world.consume_material(need, 1):
				site.deliver_material(need, npc.npc_name)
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
					world.complete_building(site, npc.npc_name)
					npc.record_history("Completed %s" % site.display_name, world)
				else:
					npc.record_history("Built %s" % site.display_name, world)
			else:
				site.add_work(12.0)
				npc.record_history("Worked on %s" % site.display_name, world)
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

	func check_procedural_precondition(npc: Node, world: Node) -> bool:
		return world != null and npc != null and npc.knows_tech("silviculture") and world.count_living_trees() < 12

	func get_target_position(_npc: Node, world: Node) -> Vector3:
		if _target == Vector3.ZERO:
			var ang := randf_range(-PI * 0.75, 0.2)
			_target = world.get_surface_point(Vector3(cos(ang) * 0.56, 0.82, sin(ang) * 0.56))
		return _target

	func on_start(_npc: Node, _world: Node) -> bool:
		_elapsed = 0.0
		return true

	func perform(npc: Node, world: Node, delta: float) -> int:
		_elapsed += delta
		if _elapsed >= 2.0:
			var spawned: TreeEntity = world.plant_seed_near_village()
			if spawned != null:
				VfxFactory.spawn_burst(world.get_vfx_root(), spawned.global_position + spawned.global_position.normalized() * 0.4, "forage")
				npc.record_history("Planted %s seed" % spawned.species, world)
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
			npc.record_history("Warmed by campfire", world)
			return Status.COMPLETED
		return Status.RUNNING

	func get_active_anim() -> String:
		return "idle"


class HuddleForWarmthAction extends GoapAction:
	var _elapsed: float = 0.0
	var _partner: Node = null

	func _init() -> void:
		id = "huddle_warmth"
		display_name = "Huddle for Warmth"
		cost = 3.0
		interaction_range = 1.85
		preconditions = {}
		effects = {"is_cold": false}

	func check_procedural_precondition(_npc: Node, world: Node) -> bool:
		return world != null and (not world.is_building_completed("hearth") or world.campfire_fuel <= 8.0)

	func _find_warmth_partner(npc: Node, world: Node) -> Node:
		var best: Node = null
		var best_score := -INF
		for other in world.npcs:
			if other == npc or not is_instance_valid(other) or other.is_dragged:
				continue
			var rel: float = npc.get_relationship(other)
			if rel < -10.0:
				continue
			var d: float = npc.global_position.distance_to(other.global_position)
			var score: float = rel * 0.4 - d * 2.0
			if score > best_score:
				best_score = score
				best = other
		return best

	func get_target_position(npc: Node, world: Node) -> Vector3:
		if _partner == null or not is_instance_valid(_partner):
			_partner = _find_warmth_partner(npc, world)
		if _partner != null:
			return world.get_surface_point(_partner.global_position)
		return npc.home_pos if npc.home_pos != Vector3.ZERO else world.campfire_pos

	func on_start(npc: Node, world: Node) -> bool:
		_elapsed = 0.0
		if _partner == null or not is_instance_valid(_partner):
			_partner = _find_warmth_partner(npc, world)
		return true

	func perform(npc: Node, world: Node, delta: float) -> int:
		_elapsed += delta
		npc.warmth = minf(100.0, npc.warmth + 12.5 * delta)
		if _elapsed >= 3.5 or npc.warmth >= 82.0:
			if _partner != null and is_instance_valid(_partner) and npc.global_position.distance_to(_partner.global_position) <= 3.2:
				npc.modify_relationship(_partner, 10.0)
				_partner.modify_relationship(npc, 10.0)
				npc.record_history("Huddled with %s" % _partner.npc_name, world)
			_partner = null
			return Status.COMPLETED
		return Status.RUNNING

	func on_abort(_npc: Node, _world: Node) -> void:
		_partner = null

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
			npc.record_history("Rested in camp bed", world)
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
			var anchor: Vector3 = npc.home_pos if npc.home_pos != Vector3.ZERO else world.campfire_pos
			var b: Basis = world.get_surface_basis(anchor)
			_spot = world.get_surface_point(anchor + (b.x * cos(ang) + b.z * sin(ang)) * 1.9)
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
			npc.record_history("Slept on wild grass", world)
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
		var best_score := -INF
		for other in world.npcs:
			if other == npc or not is_instance_valid(other):
				continue
			if other.is_dragged or other.is_sleeping():
				continue
			var d: float = npc.global_position.distance_to(other.global_position)
			if d > 11.0:
				continue
			var rel: float = npc.get_relationship(other)
			if rel < -15.0:
				continue
			var score: float = rel * 0.35 - d * 1.5
			if score > best_score:
				best_score = score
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
		if npc.global_position.distance_to(_partner.global_position) > 4.5:
			return Status.FAILED
		_elapsed += delta
		_vfx_cd -= delta
		npc.face_toward(_partner.global_position, delta)
		npc.social = minf(100.0, npc.social + 18.0 * delta)
		_partner.social = minf(100.0, _partner.social + 12.0 * delta)
		if _vfx_cd <= 0.0:
			_vfx_cd = 1.15
			var mid: Vector3 = (npc.global_position + _partner.global_position) * 0.5
			VfxFactory.spawn_burst(world.get_vfx_root(), mid + mid.normalized() * 1.15, "social")
		if _elapsed >= 3.2 or npc.social >= 92.0:
			npc.modify_relationship(_partner, 16.0)
			_partner.modify_relationship(npc, 16.0)
			npc.record_history("Bonded with %s" % _partner.npc_name, world)
			_partner.record_history("Bonded with %s" % npc.npc_name, world)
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

	func get_target_position(npc: Node, world: Node) -> Vector3:
		if _target == Vector3.ZERO:
			var anchor: Vector3 = npc.home_pos if npc.home_pos != Vector3.ZERO else world.campfire_pos
			var b: Basis = world.get_surface_basis(anchor)
			for _attempt in 10:
				var angle := randf_range(0.0, TAU)
				var r := randf_range(2.0, 5.0)
				var cand: Vector3 = anchor + (b.x * cos(angle) + b.z * sin(angle)) * r
				if world != null and not world.is_water_at_dir(cand):
					_target = world.get_surface_point(cand)
					break
			if _target == Vector3.ZERO:
				_target = world.get_surface_point(anchor + b.x * 1.8)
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


class EatPocketFoodAction extends GoapAction:
	var _elapsed: float = 0.0
	var _vfx_cd: float = 0.0

	func _init() -> void:
		id = "eat_pocket"
		display_name = "Eat Rations"
		cost = 0.6
		interaction_range = 999.0
		preconditions = {"has_pocket_food": true}
		effects = {"is_hungry": false}

	func check_procedural_precondition(npc: Node, _world: Node) -> bool:
		return npc != null and npc.personal_food > 0

	func get_target_position(npc: Node, _world: Node) -> Vector3:
		return npc.global_position

	func on_start(npc: Node, _world: Node) -> bool:
		_elapsed = 0.0
		_vfx_cd = 0.2
		return npc.personal_food > 0

	func perform(npc: Node, world: Node, delta: float) -> int:
		_elapsed += delta
		_vfx_cd -= delta
		if _vfx_cd <= 0.0:
			_vfx_cd = 0.8
			var up: Vector3 = npc.global_position.normalized()
			VfxFactory.spawn_burst(world.get_vfx_root(), npc.global_position + up * 0.8, "eat")
		if _elapsed >= 1.6:
			if npc.personal_food <= 0:
				return Status.FAILED
			npc.personal_food -= 1
			npc.hunger = minf(100.0, npc.hunger + 48.0)
			npc.record_history("Ate pocket rations", world)
			return Status.COMPLETED
		return Status.RUNNING

	func get_active_anim() -> String:
		return "interact-right"


class ShareFoodAction extends GoapAction:
	var _recipient: Node = null
	var _elapsed: float = 0.0

	func _init() -> void:
		id = "share_food"
		display_name = "Share Food"
		cost = 1.1
		interaction_range = 1.9
		preconditions = {}
		effects = {"shared_food": true}

	func check_procedural_precondition(npc: Node, world: Node) -> bool:
		return npc != null and npc.personal_food >= 2 and _find_hungry_friend(npc, world) != null

	func _find_hungry_friend(npc: Node, world: Node) -> Node:
		if world == null:
			return null
		var best: Node = null
		var best_score := -INF
		for other in world.npcs:
			if other == npc or not is_instance_valid(other) or other.is_dragged:
				continue
			var rel: float = npc.get_relationship(other)
			if rel < 25.0 or other.hunger >= 55.0:
				continue
			var d: float = npc.global_position.distance_to(other.global_position)
			if d > 8.0:
				continue
			var score: float = rel - d * 2.0 + (60.0 - other.hunger)
			if score > best_score:
				best_score = score
				best = other
		return best

	func get_target_position(npc: Node, world: Node) -> Vector3:
		if _recipient == null or not is_instance_valid(_recipient):
			_recipient = _find_hungry_friend(npc, world)
		return _recipient.global_position if _recipient != null else npc.global_position

	func on_start(npc: Node, world: Node) -> bool:
		_elapsed = 0.0
		_recipient = _find_hungry_friend(npc, world)
		return _recipient != null and npc.personal_food >= 2

	func perform(npc: Node, world: Node, delta: float) -> int:
		if _recipient == null or not is_instance_valid(_recipient) or _recipient.is_dragged:
			return Status.FAILED
		_elapsed += delta
		npc.face_toward(_recipient.global_position, delta)
		if _elapsed >= 1.2:
			if npc.personal_food <= 0:
				return Status.FAILED
			npc.personal_food -= 1
			_recipient.hunger = minf(100.0, _recipient.hunger + 48.0)
			npc.modify_relationship(_recipient, 14.0)
			_recipient.modify_relationship(npc, 18.0)
			npc.record_history("Shared food with %s" % _recipient.npc_name, world)
			_recipient.record_history("Received food from %s" % npc.npc_name, world)
			var mid: Vector3 = (npc.global_position + _recipient.global_position) * 0.5
			VfxFactory.spawn_burst(world.get_vfx_root(), mid + mid.normalized() * 0.9, "social")
			_recipient = null
			return Status.COMPLETED
		return Status.RUNNING

	func on_abort(_npc: Node, _world: Node) -> void:
		_recipient = null

	func get_active_anim() -> String:
		return "pick-up"


class CraftWeaponAction extends GoapAction:
	var _elapsed: float = 0.0
	var _vfx_cd: float = 0.0
	var _craft_pos: Vector3 = Vector3.ZERO

	func _init() -> void:
		id = "craft_weapon"
		display_name = "Craft Weapon"
		cost = 1.8
		interaction_range = 1.9
		preconditions = {}
		effects = {"has_best_weapon": true}

	func check_procedural_precondition(npc: Node, world: Node) -> bool:
		if world == null or npc == null or npc.is_child:
			return false
		return npc.weapon_kind != npc.get_desired_weapon_kind()

	func get_target_position(npc: Node, world: Node) -> Vector3:
		if _craft_pos == Vector3.ZERO:
			var desired: String = npc.get_desired_weapon_kind()
			if desired == "iron_axe" and world.is_building_completed("forge") and npc.home_pos.distance_to(world.forge_pos) <= 12.0:
				var b: Basis = world.get_surface_basis(world.forge_pos)
				_craft_pos = world.get_surface_point(world.forge_pos - b.x * 1.4)
			else:
				var anchor: Vector3 = npc.home_pos if npc.home_pos != Vector3.ZERO else world.campfire_pos
				var best_tree_pos: Vector3 = Vector3.ZERO
				var best_d := 11.0 * 11.0
				for t in world.trees:
					if is_instance_valid(t) and t.stage != TreeEntity.Stage.STUMP:
						var d: float = anchor.distance_squared_to(t.global_position)
						if d < best_d:
							best_d = d
							best_tree_pos = t.global_position
				_craft_pos = best_tree_pos if best_tree_pos != Vector3.ZERO else anchor
		return _craft_pos

	func on_start(npc: Node, _world: Node) -> bool:
		_elapsed = 0.0
		_vfx_cd = 0.25
		return npc.weapon_kind != npc.get_desired_weapon_kind()

	func perform(npc: Node, world: Node, delta: float) -> int:
		_elapsed += delta
		_vfx_cd -= delta
		if _vfx_cd <= 0.0:
			_vfx_cd = 0.75
			var up: Vector3 = npc.global_position.normalized()
			VfxFactory.spawn_burst(world.get_vfx_root(), npc.global_position + up * 0.85, "chop")
		if _elapsed >= 2.6:
			var desired: String = npc.get_desired_weapon_kind()
			npc.equip_weapon(desired)
			if world.has_method("record_world_event"):
				world.record_world_event("craft", "%s crafted a %s" % [npc.npc_name, npc.get_weapon_display_name()], npc)
			_craft_pos = Vector3.ZERO
			return Status.COMPLETED
		return Status.RUNNING

	func on_abort(_npc: Node, _world: Node) -> void:
		_craft_pos = Vector3.ZERO

	func get_active_anim() -> String:
		return "attack-melee-right"


class ReproduceAction extends GoapAction:
	var _partner: Node = null
	var _elapsed: float = 0.0
	var _vfx_cd: float = 0.0

	func _init() -> void:
		id = "reproduce"
		display_name = "Raise Child"
		cost = 1.5
		interaction_range = 1.9
		preconditions = {}
		effects = {"reproduced": true}

	func check_procedural_precondition(npc: Node, world: Node) -> bool:
		if world == null or npc == null or npc.is_child or npc.repro_cooldown > 0.0:
			return false
		if world.npcs.size() >= ColonyWorld.MAX_POPULATION:
			return false
		return _find_bonded_partner(npc, world) != null

	func _find_bonded_partner(npc: Node, world: Node) -> Node:
		if world == null:
			return null
		var best: Node = null
		var best_rel := 54.9
		for other in world.npcs:
			if other == npc or not is_instance_valid(other) or other.is_child or other.is_dragged:
				continue
			if other.repro_cooldown > 0.0 or other.hunger < 50.0 or other.energy < 42.0:
				continue
			if npc.global_position.distance_to(other.global_position) > 9.5:
				continue
			var r1: float = npc.get_relationship(other)
			var r2: float = other.get_relationship(npc)
			if r1 >= 55.0 and r2 >= 55.0 and r1 > best_rel:
				best_rel = r1
				best = other
		return best

	func get_target_position(npc: Node, world: Node) -> Vector3:
		if _partner == null or not is_instance_valid(_partner):
			_partner = _find_bonded_partner(npc, world)
		return _partner.global_position if _partner != null else npc.global_position

	func on_start(npc: Node, world: Node) -> bool:
		_elapsed = 0.0
		_vfx_cd = 0.3
		_partner = _find_bonded_partner(npc, world)
		return _partner != null

	func perform(npc: Node, world: Node, delta: float) -> int:
		if _partner == null or not is_instance_valid(_partner) or _partner.is_dragged:
			return Status.FAILED
		_elapsed += delta
		_vfx_cd -= delta
		npc.face_toward(_partner.global_position, delta)
		if _vfx_cd <= 0.0:
			_vfx_cd = 0.85
			var mid: Vector3 = (npc.global_position + _partner.global_position) * 0.5
			VfxFactory.spawn_burst(world.get_vfx_root(), mid + mid.normalized() * 1.1, "social")
		if _elapsed >= 2.5:
			npc.repro_cooldown = 55.0
			_partner.repro_cooldown = 55.0
			npc.modify_relationship(_partner, 12.0)
			_partner.modify_relationship(npc, 12.0)
			npc.record_history("Raised child with %s" % _partner.npc_name, world)
			_partner.record_history("Raised child with %s" % npc.npc_name, world)
			world.request_child_birth(npc, _partner)
			_partner = null
			return Status.COMPLETED
		return Status.RUNNING

	func on_abort(_npc: Node, _world: Node) -> void:
		_partner = null

	func get_active_anim() -> String:
		return "emote-yes"


class StealResourceAction extends GoapAction:
	var _target_npc: Node = null
	var _elapsed: float = 0.0
	var _vfx_cd: float = 0.0

	func _init() -> void:
		id = "steal_food"
		display_name = "Steal Food"
		cost = 3.5
		interaction_range = 1.95
		preconditions = {}
		effects = {"is_hungry": false}

	func check_procedural_precondition(npc: Node, world: Node) -> bool:
		if world == null or npc == null or npc.personal_food > 0 or npc.hunger >= 52.0:
			return false
		var anchor: Vector3 = npc.home_pos if npc.home_pos != Vector3.ZERO else npc.global_position
		if world.has_food_storage() and world.food_stock > 0 and anchor.distance_to(world.pantry_pos) <= 12.0:
			return false
		if world.has_nearby_bush(anchor, 10.5, npc):
			return false
		return find_steal_target(npc, world) != null

	static func find_steal_target(npc: Node, world: Node) -> Node:
		if world == null or npc == null:
			return null
		var best: Node = null
		var best_score := -INF
		for other in world.npcs:
			if other == npc or not is_instance_valid(other) or other.is_dragged:
				continue
			if other.personal_food <= 0 and other.carried_item != "food":
				continue
			var rel: float = npc.get_relationship(other)
			# Strongly protects companions/family; only desperate starvation overrides high affinity
			if rel >= 25.0 and npc.hunger >= 8.0:
				continue
			var d: float = npc.global_position.distance_to(other.global_position)
			var pwr_diff: float = npc.get_combat_power() - other.get_combat_power()
			var score: float = (100.0 - rel * 1.6) + pwr_diff * 18.0 - d * 0.45
			if score > best_score:
				best_score = score
				best = other
		return best

	func get_target_position(npc: Node, world: Node) -> Vector3:
		if _target_npc == null or not is_instance_valid(_target_npc):
			_target_npc = find_steal_target(npc, world)
		return _target_npc.global_position if _target_npc != null else npc.global_position

	func on_start(npc: Node, world: Node) -> bool:
		_elapsed = 0.0
		_vfx_cd = 0.25
		_target_npc = find_steal_target(npc, world)
		return _target_npc != null

	func perform(npc: Node, world: Node, delta: float) -> int:
		if _target_npc == null or not is_instance_valid(_target_npc) or _target_npc.is_dragged:
			return Status.FAILED
		if _target_npc.personal_food <= 0 and _target_npc.carried_item != "food":
			return Status.FAILED
		_elapsed += delta
		_vfx_cd -= delta
		npc.face_toward(_target_npc.global_position, delta)
		_target_npc.face_toward(npc.global_position, delta)
		if _vfx_cd <= 0.0:
			_vfx_cd = 0.55
			var mid: Vector3 = (npc.global_position + _target_npc.global_position) * 0.5
			VfxFactory.spawn_burst(world.get_vfx_root(), mid + mid.normalized() * 0.9, "stoke")
		if _elapsed >= 1.5:
			var outcome: bool = resolve_steal_encounter(npc, _target_npc, world)
			_target_npc = null
			return Status.COMPLETED if outcome else Status.FAILED
		return Status.RUNNING

	static func resolve_steal_encounter(thief: Node, victim: Node, world: Node) -> bool:
		var thief_pwr: float = thief.get_combat_power() + 0.15
		var victim_pwr: float = victim.get_combat_power()
		# Emergent group solidarity: nearby allies of the victim help defend!
		for witness in world.npcs:
			if witness == thief or witness == victim or not is_instance_valid(witness) or witness.is_dragged:
				continue
			var w_rel: float = witness.get_relationship(victim)
			var w_dist: float = witness.global_position.distance_to(victim.global_position)
			if w_dist <= 5.5 and w_rel >= 25.0:
				victim_pwr += 0.45
			if w_dist <= 7.5 and w_rel >= 20.0:
				witness.modify_relationship(thief, -24.0)
				thief.modify_relationship(witness, -12.0)

		victim.modify_relationship(thief, -45.0)
		thief.modify_relationship(victim, -22.0)

		var up: Vector3 = victim.global_position.normalized()
		if thief_pwr >= victim_pwr:
			if victim.personal_food > 0:
				victim.personal_food -= 1
			elif victim.carried_item == "food":
				victim.set_carried_item("")
			thief.hunger = minf(100.0, thief.hunger + 50.0)
			thief.record_history("Stole food from %s" % victim.npc_name, world)
			victim.record_history("Robbed of food by %s" % thief.npc_name, world)
			if world.has_method("record_world_event"):
				world.record_world_event("conflict", "%s stole food from %s" % [thief.npc_name, victim.npc_name], thief)
			VfxFactory.spawn_burst(world.get_vfx_root(), victim.global_position + up * 0.95, "chop")
			if victim.has_method("take_damage"):
				victim.take_damage(minf(34.0, thief_pwr * 10.0), "raid by %s" % thief.npc_name, thief)
			return true
		else:
			thief.record_history("Repelled robbing %s" % victim.npc_name, world)
			victim.record_history("Fended off %s's raid" % thief.npc_name, world)
			if world.has_method("record_world_event"):
				world.record_world_event("conflict", "%s fended off %s's raid" % [victim.npc_name, thief.npc_name], victim)
			VfxFactory.spawn_burst(world.get_vfx_root(), thief.global_position + up * 0.95, "land")
			if thief.has_method("take_damage"):
				thief.take_damage(minf(30.0, victim_pwr * 9.0), "defended by %s" % victim.npc_name, victim)
			return false

	func on_abort(_npc: Node, _world: Node) -> void:
		_target_npc = null

	func get_active_anim() -> String:
		return "attack-melee-right"


class TeachKnowledgeAction extends GoapAction:
	var _student: Node = null
	var _tech_id: String = ""
	var _mode: String = ""
	var _elapsed: float = 0.0
	var _vfx_cd: float = 0.0

	func _init() -> void:
		id = "teach_knowledge"
		display_name = "Teach / Trade Idea"
		cost = 1.6
		interaction_range = 2.0
		preconditions = {}
		effects = {"shared_knowledge": true}

	static func find_student_opportunity(teacher: Node, world: Node) -> Dictionary:
		if world == null or teacher == null or teacher.is_child:
			return {}
		var best: Dictionary = {}
		var best_score := -INF
		for student in world.npcs:
			if student == teacher or not is_instance_valid(student) or student.is_dragged:
				continue
			var tid: String = teacher.get_teachable_tech_for(student)
			if tid.is_empty():
				continue
			var d: float = teacher.global_position.distance_to(student.global_position)
			if d > 11.5:
				continue
			var rel: float = teacher.get_relationship(student)
			if rel < -25.0:
				continue
			var mode := ""
			var score := 0.0
			if rel >= 28.0:
				mode = "gift"
				score = 60.0 + rel - d * 2.0
			elif student.personal_food >= 1 and (teacher.hunger < 82.0 or teacher.personal_food < 2):
				mode = "trade"
				score = 50.0 + (100.0 - teacher.hunger) * 0.4 - d * 1.5
			else:
				continue
			if score > best_score:
				best_score = score
				best = {"student": student, "tech_id": tid, "mode": mode}
		return best

	func check_procedural_precondition(npc: Node, world: Node) -> bool:
		return not find_student_opportunity(npc, world).is_empty()

	func get_target_position(npc: Node, world: Node) -> Vector3:
		if _student == null or not is_instance_valid(_student):
			var opp := find_student_opportunity(npc, world)
			_student = opp.get("student", null)
			_tech_id = str(opp.get("tech_id", ""))
			_mode = str(opp.get("mode", ""))
		return _student.global_position if _student != null else npc.global_position

	func on_start(npc: Node, world: Node) -> bool:
		_elapsed = 0.0
		_vfx_cd = 0.3
		var opp := find_student_opportunity(npc, world)
		if opp.is_empty():
			_student = null
			return false
		_student = opp["student"]
		_tech_id = str(opp["tech_id"])
		_mode = str(opp["mode"])
		return _student != null and not _tech_id.is_empty()

	func perform(npc: Node, world: Node, delta: float) -> int:
		if _student == null or not is_instance_valid(_student) or _student.is_dragged:
			return Status.FAILED
		_elapsed += delta
		_vfx_cd -= delta
		npc.face_toward(_student.global_position, delta)
		_student.face_toward(npc.global_position, delta)
		if _vfx_cd <= 0.0:
			_vfx_cd = 0.85
			var mid: Vector3 = (npc.global_position + _student.global_position) * 0.5
			VfxFactory.spawn_burst(world.get_vfx_root(), mid + mid.normalized() * 0.95, "social")
		if _elapsed >= 2.2:
			var ok := resolve_knowledge_transfer(npc, _student, _tech_id, _mode, world)
			_student = null
			_tech_id = ""
			_mode = ""
			return Status.COMPLETED if ok else Status.FAILED
		return Status.RUNNING

	static func resolve_knowledge_transfer(teacher: Node, student: Node, tid: String, mode: String, world: Node) -> bool:
		if teacher == null or student == null or not is_instance_valid(student):
			return false
		if student.knows_tech(tid) or not teacher.knows_tech(tid):
			return false
		var td: Dictionary = teacher.knowledge.get_tech_def(tid)
		var t_name: String = str(td.get("name", tid))
		if mode == "trade":
			if student.personal_food < 1:
				return false
			student.personal_food -= 1
			if teacher.hunger < 70.0:
				teacher.hunger = minf(100.0, teacher.hunger + 42.0)
			else:
				teacher.personal_food = mini(3, teacher.personal_food + 1)
			student.learn_tech(tid)
			teacher.modify_relationship(student, 14.0)
			student.modify_relationship(teacher, 14.0)
			teacher.record_history("Traded %s to %s for food" % [t_name, student.npc_name], world)
			student.record_history("Traded food to %s for %s" % [teacher.npc_name, t_name], world)
			if world.has_method("record_world_event"):
				world.record_world_event("teach", "%s traded %s to %s" % [teacher.npc_name, t_name, student.npc_name], teacher)
			return true
		elif mode == "gift":
			student.learn_tech(tid)
			teacher.modify_relationship(student, 12.0)
			student.modify_relationship(teacher, 15.0)
			teacher.record_history("Taught %s to %s (gift)" % [t_name, student.npc_name], world)
			student.record_history("Learned %s from %s (gift)" % [t_name, teacher.npc_name], world)
			if world.has_method("record_world_event"):
				world.record_world_event("teach", "%s taught %s to %s" % [teacher.npc_name, t_name, student.npc_name], teacher)
			return true
		return false

	func on_abort(_npc: Node, _world: Node) -> void:
		_student = null
		_tech_id = ""
		_mode = ""

	func get_active_anim() -> String:
		return "interact-right" if _mode == "trade" else "emote-yes"


class MigrateToBetterLandAction extends GoapAction:
	var _dest_pos: Vector3 = Vector3.ZERO
	var _dest_biome: String = "Temperate Grass"
	var _elapsed: float = 0.0

	func _init() -> void:
		id = "migrate_land"
		display_name = "Migrate Homeland"
		cost = 2.5
		interaction_range = 2.4
		preconditions = {}
		effects = {"has_good_homeland": true}

	func check_procedural_precondition(npc: Node, world: Node) -> bool:
		if world == null or npc == null or npc.is_child or not world.has_method("find_better_homeland"):
			return false
		return not world.find_better_homeland(npc).is_empty()

	func get_target_position(npc: Node, world: Node) -> Vector3:
		if _dest_pos == Vector3.ZERO:
			var d: Dictionary = world.find_better_homeland(npc)
			if not d.is_empty():
				_dest_pos = d["pos"]
				_dest_biome = str(d["biome"])
		return _dest_pos if _dest_pos != Vector3.ZERO else npc.global_position

	func on_start(npc: Node, world: Node) -> bool:
		_elapsed = 0.0
		if _dest_pos == Vector3.ZERO:
			var d: Dictionary = world.find_better_homeland(npc)
			if d.is_empty():
				return false
			_dest_pos = d["pos"]
			_dest_biome = str(d["biome"])
		return _dest_pos != Vector3.ZERO

	func perform(npc: Node, world: Node, delta: float) -> int:
		_elapsed += delta
		if _elapsed >= 1.0:
			npc.home_pos = _dest_pos
			npc.social = minf(100.0, npc.social + 15.0)
			npc.record_history("Migrated to %s clearing" % _dest_biome, world)
			if world.has_method("record_world_event"):
				world.record_world_event("migration", "%s migrated to %s" % [npc.npc_name, _dest_biome], npc)
			VfxFactory.spawn_burst(world.get_vfx_root(), _dest_pos + _dest_pos.normalized() * 0.9, "social")
			_dest_pos = Vector3.ZERO
			return Status.COMPLETED
		return Status.RUNNING

	func on_abort(_npc: Node, _world: Node) -> void:
		_dest_pos = Vector3.ZERO

	func get_active_anim() -> String:
		return "emote-yes"


class TillFarmPlotAction extends GoapAction:
	var _plot_dir: Vector3 = Vector3.ZERO
	var _elapsed: float = 0.0
	var _vfx_cd: float = 0.0

	func _init() -> void:
		id = "till_farm"
		display_name = "Till Farm Plot"
		cost = 2.0
		interaction_range = 1.85
		preconditions = {}
		effects = {"farmed_crop": true}

	func check_procedural_precondition(npc: Node, world: Node) -> bool:
		if world == null or npc == null or npc.is_child or not npc.knows_tech("agriculture"):
			return false
		var anchor: Vector3 = npc.home_pos if npc.home_pos != Vector3.ZERO else npc.global_position
		if world.count_farm_plots_near(anchor, 12.0) >= 2:
			return false
		return world.find_arable_plot_dir(anchor) != Vector3.ZERO

	func get_target_position(npc: Node, world: Node) -> Vector3:
		if _plot_dir == Vector3.ZERO:
			var anchor: Vector3 = npc.home_pos if npc.home_pos != Vector3.ZERO else npc.global_position
			_plot_dir = world.find_arable_plot_dir(anchor)
		return world.get_surface_point(_plot_dir) if _plot_dir != Vector3.ZERO else npc.global_position

	func on_start(npc: Node, world: Node) -> bool:
		_elapsed = 0.0
		_vfx_cd = 0.25
		if _plot_dir == Vector3.ZERO:
			var anchor: Vector3 = npc.home_pos if npc.home_pos != Vector3.ZERO else npc.global_position
			_plot_dir = world.find_arable_plot_dir(anchor)
		return _plot_dir != Vector3.ZERO and npc.knows_tech("agriculture")

	func perform(npc: Node, world: Node, delta: float) -> int:
		_elapsed += delta
		_vfx_cd -= delta
		if _vfx_cd <= 0.0:
			_vfx_cd = 0.75
			var pt: Vector3 = world.get_surface_point(_plot_dir)
			VfxFactory.spawn_burst(world.get_vfx_root(), pt + pt.normalized() * 0.5, "chop")
		if _elapsed >= 2.2 / maxf(1.0, float(npc.get_work_speed_mult())):
			var fp: FarmPlotEntity = world.create_farm_plot(_plot_dir, npc.npc_name)
			if fp != null:
				fp.sow(npc.npc_name, world)
				npc.record_history("Tilled & sowed Farm Plot #%d" % (fp.plot_id + 1), world)
			_plot_dir = Vector3.ZERO
			return Status.COMPLETED
		return Status.RUNNING

	func on_abort(_npc: Node, _world: Node) -> void:
		_plot_dir = Vector3.ZERO

	func get_active_anim() -> String:
		return "interact-right"


class TendFarmPlotAction extends GoapAction:
	var _plot: FarmPlotEntity = null
	var _elapsed: float = 0.0

	func _init() -> void:
		id = "tend_farm"
		display_name = "Tend & Water Crops"
		cost = 1.6
		interaction_range = 1.85
		preconditions = {}
		effects = {"farmed_crop": true}

	func _pick_plot(npc: Node, world: Node) -> FarmPlotEntity:
		if world == null or not world.has_method("find_farm_plot_for"):
			return null
		for fp in world.farm_plots:
			if is_instance_valid(fp) and fp.needs_tending(npc) and npc.global_position.distance_to(fp.global_position) <= 14.0:
				return fp
		return null

	func check_procedural_precondition(npc: Node, world: Node) -> bool:
		return world != null and npc != null and not npc.is_child and npc.knows_tech("agriculture") and _pick_plot(npc, world) != null

	func get_target_position(npc: Node, world: Node) -> Vector3:
		if _plot == null or not is_instance_valid(_plot):
			_plot = _pick_plot(npc, world)
		return _plot.global_position if _plot != null else npc.global_position

	func on_start(npc: Node, world: Node) -> bool:
		_elapsed = 0.0
		_plot = _pick_plot(npc, world)
		if _plot == null:
			return false
		_plot.claimed_by = npc
		return true

	func perform(npc: Node, world: Node, delta: float) -> int:
		if _plot == null or not is_instance_valid(_plot):
			return Status.FAILED
		_elapsed += delta
		if _elapsed >= 1.8:
			if _plot.state == FarmPlotEntity.PlotState.TILLED:
				_plot.sow(npc.npc_name, world)
				npc.record_history("Sowed Farm Plot #%d" % (_plot.plot_id + 1), world)
			else:
				_plot.tend_water(npc.npc_name, world)
				npc.record_history("Watered Farm Plot #%d" % (_plot.plot_id + 1), world)
			VfxFactory.spawn_burst(world.get_vfx_root(), _plot.global_position + _plot.global_position.normalized() * 0.55, "forage")
			_plot = null
			return Status.COMPLETED
		return Status.RUNNING

	func on_abort(npc: Node, _world: Node) -> void:
		if _plot != null and is_instance_valid(_plot) and _plot.claimed_by == npc:
			_plot.claimed_by = null
		_plot = null

	func get_active_anim() -> String:
		return "interact-right"

class HarvestFarmPlotAction extends GoapAction:
	var _plot: FarmPlotEntity = null
	var _elapsed: float = 0.0

	func _init() -> void:
		id = "harvest_farm"
		display_name = "Harvest Crops"
		cost = 1.4
		interaction_range = 1.85
		preconditions = {}
		effects = {"farmed_crop": true, "has_food_item": true}

	func check_procedural_precondition(npc: Node, world: Node) -> bool:
		if world == null or npc == null or not npc.knows_tech("agriculture") or not world.has_method("find_farm_plot_for"):
			return false
		return world.find_farm_plot_for(npc, [FarmPlotEntity.PlotState.RIPE], 14.0) != null

	func get_target_position(npc: Node, world: Node) -> Vector3:
		if _plot == null or not is_instance_valid(_plot):
			_plot = world.find_farm_plot_for(npc, [FarmPlotEntity.PlotState.RIPE], 14.0)
		return _plot.global_position if _plot != null else npc.global_position

	func on_start(npc: Node, world: Node) -> bool:
		_elapsed = 0.0
		_plot = world.find_farm_plot_for(npc, [FarmPlotEntity.PlotState.RIPE], 14.0)
		if _plot == null:
			return false
		_plot.claimed_by = npc
		return true

	func perform(npc: Node, world: Node, delta: float) -> int:
		if _plot == null or not is_instance_valid(_plot) or _plot.state != FarmPlotEntity.PlotState.RIPE:
			return Status.FAILED
		_elapsed += delta
		if _elapsed >= 2.0 / maxf(1.0, float(npc.get_work_speed_mult())):
			var crop_yield: int = _plot.harvest(npc.npc_name, world)
			npc.personal_food = mini(3, npc.personal_food + maxi(1, crop_yield - 1))
			npc.set_carried_item("food")
			VfxFactory.spawn_burst(world.get_vfx_root(), _plot.global_position + _plot.global_position.normalized() * 0.65, "forage")
			npc.record_history("Harvested %d food from Farm Plot #%d" % [crop_yield, _plot.plot_id + 1], world)
			_plot = null
			return Status.COMPLETED
		return Status.RUNNING

	func on_abort(npc: Node, _world: Node) -> void:
		if _plot != null and is_instance_valid(_plot) and _plot.claimed_by == npc:
			_plot.claimed_by = null
		_plot = null

	func get_active_anim() -> String:
		return "interact-right"


class FishAtShoreAction extends GoapAction:
	var _school: FishSchool = null
	var _shore_pos: Vector3 = Vector3.ZERO
	var _elapsed: float = 0.0

	func _init() -> void:
		id = "fish_shore"
		display_name = "Fish at Shore"
		cost = 3.6
		interaction_range = 2.05
		preconditions = {}
		effects = {"is_hungry": false, "has_food_item": true}

	func check_procedural_precondition(npc: Node, world: Node) -> bool:
		if world == null or npc == null or not npc.knows_tech("fishing"):
			return false
		return not world.find_fish_shore_for(npc).is_empty()

	func get_target_position(npc: Node, world: Node) -> Vector3:
		if _school == null or not is_instance_valid(_school):
			var d: Dictionary = world.find_fish_shore_for(npc)
			if not d.is_empty():
				_school = d["school"]
				_shore_pos = d["shore_pos"]
		return _shore_pos if _shore_pos != Vector3.ZERO else npc.global_position

	func on_start(npc: Node, world: Node) -> bool:
		_elapsed = 0.0
		var d: Dictionary = world.find_fish_shore_for(npc)
		if d.is_empty():
			return false
		_school = d["school"]
		_shore_pos = d["shore_pos"]
		_school.claimed_by = npc
		return true

	func perform(npc: Node, world: Node, delta: float) -> int:
		if _school == null or not is_instance_valid(_school) or _school.stock <= 0:
			return Status.FAILED
		_elapsed += delta
		npc.face_toward(_school.global_position, delta)
		if _elapsed >= 2.6 / maxf(1.0, float(npc.get_work_speed_mult())):
			if not _school.catch_one(world, npc.npc_name):
				return Status.FAILED
			npc.hunger = minf(100.0, npc.hunger + 50.0)
			npc.personal_food = mini(3, npc.personal_food + 1)
			npc.set_carried_item("food")
			VfxFactory.spawn_burst(world.get_vfx_root(), _school.global_position + _school.global_position.normalized() * 0.4, "splash")
			npc.record_history("Caught %s at shoreline" % _school.species, world)
			_school = null
			return Status.COMPLETED
		return Status.RUNNING

	func on_abort(npc: Node, _world: Node) -> void:
		if _school != null and is_instance_valid(_school) and _school.claimed_by == npc:
			_school.claimed_by = null
		_school = null

	func get_active_anim() -> String:
		return "interact-right"


class HuntAnimalAction extends GoapAction:
	var _prey: AnimalAgent = null
	var _elapsed: float = 0.0

	func _init() -> void:
		id = "hunt_animal"
		display_name = "Hunt Wildlife"
		cost = 4.6
		interaction_range = 2.0
		preconditions = {}
		effects = {"is_hungry": false, "has_food_item": true}

	func _find_prey(npc: Node, world: Node) -> AnimalAgent:
		if world == null or npc == null:
			return null
		var best: AnimalAgent = null
		var best_d2 := 16.0 * 16.0
		for a in world.animals:
			if is_instance_valid(a) and not a.is_dead:
				var d2: float = (npc as Node3D).global_position.distance_squared_to(a.global_position)
				if d2 <= best_d2:
					best_d2 = d2
					best = a
		return best

	func check_procedural_precondition(npc: Node, world: Node) -> bool:
		if world == null or npc == null or npc.is_child or npc.weapon_kind.is_empty():
			return false
		return _find_prey(npc, world) != null

	func get_target_position(npc: Node, world: Node) -> Vector3:
		if _prey == null or not is_instance_valid(_prey) or _prey.is_dead:
			_prey = _find_prey(npc, world)
		return _prey.global_position if _prey != null else npc.global_position

	func on_start(npc: Node, world: Node) -> bool:
		_elapsed = 0.0
		_prey = _find_prey(npc, world)
		return _prey != null

	func perform(npc: Node, world: Node, delta: float) -> int:
		if _prey == null or not is_instance_valid(_prey) or _prey.is_dead:
			return Status.FAILED
		_elapsed += delta
		npc.face_toward(_prey.global_position, delta)
		if _elapsed >= 1.6:
			var pwr: float = npc.get_combat_power()
			var p_name: String = _prey.animal_name
			_prey.take_damage(pwr * 48.0, "hunted by %s" % npc.npc_name, npc)
			npc.hunger = minf(100.0, npc.hunger + 54.0)
			npc.personal_food = mini(3, npc.personal_food + 2)
			npc.set_carried_item("food")
			npc.record_history("Hunted %s" % p_name, world)
			_prey = null
			return Status.COMPLETED
		return Status.RUNNING

	func on_abort(_npc: Node, _world: Node) -> void:
		_prey = null

	func get_active_anim() -> String:
		return "attack-melee-right"


class CraftVehicleAction extends GoapAction:
	var _elapsed: float = 0.0

	func _init() -> void:
		id = "craft_vehicle"
		display_name = "Craft Vehicle"
		cost = 2.2
		interaction_range = 2.2
		preconditions = {}
		effects = {"crafted_vehicle": true}

	func check_procedural_precondition(npc: Node, world: Node) -> bool:
		if world == null or npc == null or npc.is_child or not npc.knows_tech("transport"):
			return false
		var anchor: Vector3 = npc.home_pos if npc.home_pos != Vector3.ZERO else npc.global_position
		return world.wood_stock >= 2 and world.count_vehicles_near(anchor, 14.0) < 2

	func get_target_position(npc: Node, world: Node) -> Vector3:
		return world.stockpile_pos if world.has_food_storage() else npc.home_pos

	func on_start(npc: Node, world: Node) -> bool:
		_elapsed = 0.0
		return npc.knows_tech("transport") and world.wood_stock >= 2

	func perform(npc: Node, world: Node, delta: float) -> int:
		_elapsed += delta
		if _elapsed >= 2.4:
			if world.wood_stock < 2:
				return Status.FAILED
			world.wood_stock -= 2
			var v_kind := VehicleEntity.VehicleKind.HAND_CART if (world.vehicles.size() % 2 == 0) else VehicleEntity.VehicleKind.WOOD_RAFT
			var veh: VehicleEntity = world.craft_vehicle(v_kind, npc, npc.global_position.normalized())
			if veh != null:
				npc.record_history("Built %s #%d" % [veh.display_name, veh.vehicle_id + 1], world)
				if world.has_method("record_world_event"):
					world.record_world_event("craft", "%s built a %s" % [npc.npc_name, veh.display_name], veh)
			return Status.COMPLETED
		return Status.RUNNING

	func get_active_anim() -> String:
		return "interact-right"
