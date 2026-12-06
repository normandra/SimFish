class_name VehicleEntity
extends InspectableEntity
## Craftable Hand Cart & Wood Raft enabling bulk cargo hauling, sea crossings, and relationship-gated access.

enum VehicleKind { HAND_CART, WOOD_RAFT }

const SCENE_CART := preload("res://assets/kenney/fantasy-town-kit/cart.glb")
const SCENE_LOG := preload("res://assets/kenney/survival-kit/tree-log-small.glb")

var vehicle_id: int = 0
var kind: int = VehicleKind.HAND_CART
var display_name: String = "Hand Cart"
var builder_name: String = "Oog"
var owner_id: int = 0
var driver: Node = null
var cargo: Array[String] = []
var max_cargo: int = 4
var trips_completed: int = 0
var durability: float = 100.0


func setup_vehicle(p_id: int, p_kind: int, builder_npc: Node, world: Node) -> void:
	vehicle_id = p_id
	kind = p_kind
	builder_name = builder_npc.npc_name if builder_npc != null else "Unknown"
	owner_id = builder_npc.get_instance_id() if builder_npc != null else 0
	max_cargo = 4 if kind == VehicleKind.HAND_CART else 3
	display_name = "Hand Cart" if kind == VehicleKind.HAND_CART else "Outrigger Raft"

	if kind == VehicleKind.HAND_CART:
		var cart := SCENE_CART.instantiate()
		cart.scale = Vector3.ONE * 1.15
		add_child(cart)
		if world != null and world.has_method("apply_stylized_materials"):
			world.apply_stylized_materials(cart)
	else:
		var raft_root := Node3D.new()
		for lx in [-0.26, 0.0, 0.26]:
			var log_m := SCENE_LOG.instantiate()
			log_m.position = Vector3(lx, 0.08, 0.0)
			log_m.rotation_degrees = Vector3(90.0, 0.0, 0.0)
			log_m.scale = Vector3(0.95, 1.35, 0.95)
			raft_root.add_child(log_m)
		add_child(raft_root)
		if world != null and world.has_method("apply_stylized_materials"):
			world.apply_stylized_materials(raft_root, Color(0.46, 0.30, 0.16))

	setup_pick_collider(0.90, 1.25, 1.35)
	record_history("Crafted by %s" % builder_name, world)


func can_use_peacefully(npc: Node, world: Node) -> bool:
	if npc == null or owner_id == 0 or npc.get_instance_id() == owner_id:
		return true
	if world != null:
		for other in world.npcs:
			if is_instance_valid(other) and other.get_instance_id() == owner_id:
				return other.get_relationship(npc) >= 25.0
	return true


func board(npc: Node, world: Node) -> bool:
	if npc == null or (driver != null and is_instance_valid(driver) and driver != npc):
		return false
	if not can_use_peacefully(npc, world) and world != null:
		for other in world.npcs:
			if is_instance_valid(other) and other.get_instance_id() == owner_id:
				other.modify_relationship(npc, -30.0)
				npc.modify_relationship(other, -15.0)
				other.record_history("%s took %s without permission!" % [npc.npc_name, display_name], world)
				record_history("Taken without consent by %s" % npc.npc_name, world)
				if world.has_method("record_world_event"):
					world.record_world_event("conflict", "%s took %s's %s" % [npc.npc_name, other.npc_name, display_name], self)
				break
	driver = npc
	if "mounted_vehicle" in npc:
		npc.mounted_vehicle = self
	record_history("Boarded by %s" % npc.npc_name, world)
	return true


func disembark(npc: Node, world: Node = null) -> void:
	if driver == npc:
		driver = null
		trips_completed += 1
		durability = maxf(25.0, durability - 1.5)
		if npc != null and is_instance_valid(npc) and "mounted_vehicle" in npc and npc.mounted_vehicle == self:
			npc.mounted_vehicle = null
		record_history("Parked by %s" % (npc.npc_name if npc != null else "driver"), world)


func load_cargo(item: String, actor_name: String, world: Node) -> bool:
	if cargo.size() >= max_cargo or item.is_empty():
		return false
	cargo.append(item)
	record_history("Loaded %s by %s (%d/%d)" % [item, actor_name, cargo.size(), max_cargo], world)
	return true


func unload_all_cargo(world: Node, actor_name: String) -> int:
	var n := cargo.size()
	if n == 0:
		return 0
	if world != null:
		for item in cargo:
			match item:
				"food":
					world.food_stock = mini(ColonyWorld.MAX_FOOD_STOCK, world.food_stock + 1)
				"wood":
					world.wood_stock += 1
				"stone":
					world.stone_stock += 1
				"ore":
					world.ore_stock += 1
	cargo.clear()
	trips_completed += 1
	record_history("Unloaded %d cargo by %s" % [n, actor_name], world)
	return n


func sync_to_driver(world: Node) -> void:
	if driver == null or not is_instance_valid(driver) or ("is_dead" in driver and driver.is_dead):
		driver = null
		return
	var d_pos: Vector3 = driver.global_position
	var d_dir := d_pos.normalized()
	if kind == VehicleKind.WOOD_RAFT and world != null and world.is_water_at_dir(d_dir):
		var wr: float = world.get_water_radius() if world.has_method("get_water_radius") else PlanetTerrain.WATER_RADIUS
		global_position = d_dir * (wr + 0.08)
	else:
		global_position = d_pos
	global_basis = driver.global_basis


func get_inspect_data() -> Dictionary:
	var driver_txt: String = str(driver.npc_name) if (driver != null and is_instance_valid(driver)) else "Parked"
	return {
		"kind": "building",
		"title": "%s #%d" % [display_name, vehicle_id + 1],
		"subtitle": "Vehicle • %s" % ("Watercraft" if kind == VehicleKind.WOOD_RAFT else "Land Hauler"),
		"icon_key": "wood",
		"bars": [
			{"label": "Cargo", "value": (float(cargo.size()) / float(max_cargo)) * 100.0, "color": "blue"},
			{"label": "Durab", "value": durability, "color": "green"},
		],
		"stats": [
			"Builder: %s | Driver: %s" % [builder_name, driver_txt],
			"Cargo (%d/%d): %s" % [cargo.size(), max_cargo, ", ".join(cargo) if not cargo.is_empty() else "Empty"],
			"Trips Completed: %d" % trips_completed,
		],
		"history": get_history_entries(20),
	}
