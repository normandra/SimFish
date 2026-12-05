extends SceneTree
## Headless verification gate for Jolt Physics, GOAP planner, simulation loop, drag-drop, and responsive UI.

const MAIN_SCENE := preload("res://scenes/main.tscn")
const BOUND_EPS: float = 2.0

var _failures: PackedStringArray = PackedStringArray()


func _init() -> void:
	call_deferred("_run_all")


func _assert(cond: bool, msg: String) -> void:
	if not cond:
		_failures.append(msg)
		printerr("[FAIL] ", msg)


func _run_all() -> void:
	_test_jolt_setting()
	_test_goap_planner_chains()
	await _test_live_simulation_and_drag()
	await _test_all_goap_goals_on_voxel_terrain()
	await _test_responsive_ui_viewports()

	if _failures.is_empty():
		print("[PASS] All SimFish verification checks passed!")
		quit(0)
	else:
		printerr("[FAIL] %d verification check(s) failed." % _failures.size())
		quit(1)


func _test_jolt_setting() -> void:
	var engine := str(ProjectSettings.get_setting("physics/3d/physics_engine"))
	_assert(engine == "Jolt Physics", "Expected physics/3d/physics_engine == 'Jolt Physics', got '%s'" % engine)
	print("[OK] Physics engine verified: ", engine)


func _test_goap_planner_chains() -> void:
	var dummy_world := ColonyWorld.new()
	root.add_child(dummy_world)
	var dummy_npc := NpcAgent.new()
	dummy_world.add_child(dummy_npc)
	var actions := ColonyActions.create_all()

	# 1. Single-step eat when camp has food
	var s1 := {
		"is_hungry": true,
		"camp_has_food": true,
		"has_food_item": false,
		"is_cold": false,
		"camp_fire_low": false,
		"has_wood": false,
	}
	var g_eat := GoapGoal.new("feed", "Stay Fed", {"is_hungry": false}, 50.0)
	var p1 := GoapPlanner.plan(dummy_npc, dummy_world, s1, g_eat, actions)
	_assert(p1.size() == 1 and p1[0].id == "eat_pantry", "Single-step eat plan mismatch: %s" % str(p1.map(func(a): return a.id)))

	var g_forge := GoapGoal.new("forge", "Forge Tools", {"worked_forge": true}, 40.0)
	var p_forge := GoapPlanner.plan(dummy_npc, dummy_world, s1, g_forge, actions)
	_assert(p_forge.size() == 1 and p_forge[0].id == "work_forge", "Forge plan mismatch")
	var g_bake := GoapGoal.new("bake", "Bake Bread", {"worked_bakery": true}, 40.0)
	var p_bake := GoapPlanner.plan(dummy_npc, dummy_world, s1, g_bake, actions)
	_assert(p_bake.size() == 1 and p_bake[0].id == "bake_market", "Bakery plan mismatch")

	# 2. Multi-step chain: ForageFood -> DeliverFood -> EatFromPantry when camp has NO food
	var s2 := s1.duplicate()
	s2["camp_has_food"] = false
	var p2 := GoapPlanner.plan(dummy_npc, dummy_world, s2, g_eat, actions)
	var ids2 := p2.map(func(a): return a.id)
	_assert(ids2 == ["forage_food", "deliver_food", "eat_pantry"], "3-step food chain mismatch: %s" % str(ids2))

	# 3. Multi-step warmth chain: ChopWood -> StokeCampfire -> WarmUpAtFire when fire is low
	var s3 := {
		"is_cold": true,
		"camp_fire_low": true,
		"has_wood": false,
	}
	var g_warm := GoapGoal.new("warm", "Warm Up", {"is_cold": false}, 50.0)
	var p3 := GoapPlanner.plan(dummy_npc, dummy_world, s3, g_warm, actions)
	var ids3 := p3.map(func(a): return a.id)
	_assert(ids3 == ["chop_wood", "stoke_fire", "warm_fire"], "3-step warmth chain mismatch: %s" % str(ids3))

	dummy_world.queue_free()
	print("[OK] GOAP planner multi-step chains verified")


func _test_live_simulation_and_drag() -> void:
	var main := MAIN_SCENE.instantiate()
	root.add_child(main)
	await process_frame
	await process_frame

	var world: ColonyWorld = main.world
	_assert(world != null and world.npcs.size() == 5, "Expected 5 spawned colonists")
	_assert(world.voxel_terrain != null and world.voxel_terrain.vertex_count > 1000, "VoxelTerrain mesh missing or too small")
	_assert(world.lighting is VillageLighting, "Expected VillageLighting system")
	for npc in world.npcs:
		_assert(npc.current_action_name != "Idle" and npc.current_action_name != "Thinking...", "Villager %s should start actively working: %s" % [npc.npc_name, npc.current_action_name])
	_assert(is_equal_approx(world.get_ground_y(0.0, 0.0), 0.0), "Center hearth should be at y=0.0")
	_assert(is_equal_approx(world.get_ground_y(0.0, -7.0), 1.0), "Forest ridge should be at y=1.0")
	_assert(is_equal_approx(world.get_ground_y(7.0, 6.0), 0.5), "Berry knoll should be at y=0.5")
	_assert(world.is_water_at(-8.5, 7.5), "Pond basin should be marked as water")

	var start_tod := world.lighting.time_of_day
	var start_positions: Array[Vector3] = []
	for npc in world.npcs:
		start_positions.append(npc.global_position)

	# Step 120 simulation ticks
	for _i in 120:
		await physics_frame
		await process_frame

	_assert(world.lighting.time_of_day != start_tod, "Day/night clock did not advance")

	var any_moved := false
	for idx in world.npcs.size():
		var npc: NpcAgent = world.npcs[idx]
		_assert(not is_nan(npc.global_position.x) and not is_nan(npc.global_position.z), "NPC position NaN")
		_assert(npc.global_position.y >= -0.5, "NPC fell through floor: y=%f" % npc.global_position.y)
		_assert(npc.current_goal_name != "Idle" or not npc.current_action_name.is_empty(), "NPC has empty goal/action")
		if npc.global_position.distance_to(start_positions[idx]) > 0.15:
			any_moved = true
	_assert(any_moved, "Expected colonists to move toward GOAP targets")

	# Test drag-and-drop & Jolt drop landing
	var dragged: NpcAgent = world.npcs[0]
	dragged.begin_drag()
	dragged.update_drag_target(Vector3(-5.6, 0.0, -1.0), 0.1) # near bedroll
	_assert(dragged.is_dragged and dragged.global_position.y > 0.5, "Drag lift failed")
	dragged.end_drag(world)
	for _j in 45:
		await physics_frame
	_assert(not dragged.is_dragged and dragged.is_on_floor(), "NPC failed to land cleanly on Jolt floor after drag")

	main.queue_free()
	await process_frame
	print("[OK] Live simulation (5 colonists, GOAP, drag-drop, lighting) verified")


func _test_all_goap_goals_on_voxel_terrain() -> void:
	var main := MAIN_SCENE.instantiate()
	root.add_child(main)
	await process_frame
	await process_frame

	var world: ColonyWorld = main.world
	main.sim_speed = 2.0

	# 1. Empty pantry -> force ForageFood (Berry Knoll +0.5m) -> DeliverFood -> EatFromPantry
	world.food_stock = 0
	var forager: NpcAgent = world.npcs[1]
	forager.hunger = 22.0
	forager.energy = 95.0
	forager.warmth = 95.0
	forager.social = 95.0
	forager._abort_current_plan()

	# 2. Low campfire -> force ChopWood (Forest Ridge +1.0m) -> StokeCampfire
	world.campfire_fuel = 18.0
	var chopper: NpcAgent = world.npcs[0]
	chopper.hunger = 95.0
	chopper.energy = 95.0
	chopper.warmth = 95.0
	chopper.social = 95.0
	chopper._abort_current_plan()

	# 3. Tired colonist -> SleepAtBed
	var sleeper: NpcAgent = world.npcs[2]
	sleeper.hunger = 95.0
	sleeper.energy = 18.0
	sleeper.warmth = 95.0
	sleeper.social = 95.0
	sleeper._abort_current_plan()

	# 4. Cold colonist -> WarmUpAtFire
	var colder: NpcAgent = world.npcs[3]
	colder.hunger = 95.0
	colder.energy = 95.0
	colder.warmth = 20.0
	colder.social = 95.0
	colder._abort_current_plan()

	# 5. Lonely colonist -> ChatWithNpc
	var chatter: NpcAgent = world.npcs[4]
	chatter.hunger = 95.0
	chatter.energy = 95.0
	chatter.warmth = 95.0
	chatter.social = 18.0
	chatter._abort_current_plan()

	var food_stocked := false
	var fire_stoked := false
	var forager_fed := false
	var sleeper_rested := false
	var colder_warmed := false
	var chatter_socialized := false

	# Run up to 900 real physics frames (~30s sim time @ 2x) so Jolt collisions & jumps resolve authentically
	for _tick in 900:
		await physics_frame
		await process_frame
		if world.food_stock >= 1:
			food_stocked = true
		if world.campfire_fuel > 40.0:
			fire_stoked = true
		if forager.hunger > 65.0:
			forager_fed = true
		if sleeper.energy > 55.0:
			sleeper_rested = true
		if colder.warmth > 55.0:
			colder_warmed = true
		if chatter.social > 55.0:
			chatter_socialized = true
		if food_stocked and fire_stoked and forager_fed and sleeper_rested and colder_warmed and chatter_socialized:
			break

	_assert(food_stocked, "Forage -> Deliver failed to stock pantry on voxel terrain (food_stock=%d)" % world.food_stock)
	_assert(fire_stoked, "Chop -> Stoke failed on +1.0m Forest Ridge (campfire_fuel=%.1f)" % world.campfire_fuel)
	_assert(forager_fed, "Forager failed to complete EatFromPantry (hunger=%.1f)" % forager.hunger)
	_assert(sleeper_rested, "Sleeper failed to complete SleepAtBed (energy=%.1f)" % sleeper.energy)
	_assert(colder_warmed, "Colder failed to complete WarmUpAtFire (warmth=%.1f)" % colder.warmth)
	_assert(chatter_socialized, "Chatter failed to complete ChatWithNpc (social=%.1f)" % chatter.social)

	main.queue_free()
	await process_frame
	print("[OK] All 6 GOAP goals verified end-to-end on real multi-elevation VoxelTerrain")


func _test_responsive_ui_viewports() -> void:
	var viewports := [
		Vector2i(1280, 720),
		Vector2i(465, 828),
		Vector2i(360, 640),
	]
	for vp_size in viewports:
		var svp := SubViewport.new()
		svp.size = vp_size
		svp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		root.add_child(svp)

		var dummy_world := ColonyWorld.new()
		svp.add_child(dummy_world)

		var dummy_npc := NpcAgent.new()
		dummy_npc.setup("Urist", "Stout Woodcutter", null, dummy_world, 1.0)
		dummy_world.add_child(dummy_npc)
		dummy_npc.current_goal_name = "Warm Up"
		dummy_npc.current_action_name = "Chop Firewood"
		dummy_npc.planned_action_names = PackedStringArray(["Chop Firewood", "Stoke Campfire", "Warm at Fire"])

		var hud := ColonyHud.new()
		hud.setup(dummy_world)
		svp.add_child(hud)
		await process_frame
		hud._reflow_layout()
		await process_frame

		# Open inspector too so crowded state is audited
		hud.set_selected_npc(dummy_npc)
		hud.set_drag_hint(true, "Drop at Bedroll")
		await process_frame
		await process_frame

		_audit_ui_tree(hud, vp_size)

		svp.queue_free()
		await process_frame
	print("[OK] Responsive UI bounds audited across 1280x720, 465x828, and 360x640")


func _audit_ui_tree(hud: ColonyHud, vp_size: Vector2i) -> void:
	var vp_rect := Rect2(Vector2.ZERO, Vector2(vp_size))
	var status_panel: Control = hud.get_node_or_null("RootMargin/RootVBox/TopRow/LeftCol/StatusPanel")
	var inspector_panel: Control = hud.get_node_or_null("RootMargin/RootVBox/TopRow/InspectorPanel")
	_assert(status_panel != null and inspector_panel != null, "HUD panels missing at %s" % str(vp_size))
	if status_panel == null or inspector_panel == null:
		return

	var stack: Array[Node] = [hud]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is Control:
			var c := n as Control
			if c.visible:
				var gr := c.get_global_rect()
				if c is PanelContainer or c is BaseButton or c is Label:
					_assert(gr.position.x >= -BOUND_EPS, "%s x<0 at %s (%s)" % [c.name, str(vp_size), str(gr)])
					_assert(gr.position.y >= -BOUND_EPS, "%s y<0 at %s (%s)" % [c.name, str(vp_size), str(gr)])
					_assert(gr.end.x <= vp_rect.end.x + BOUND_EPS, "%s overflows right at %s (%s)" % [c.name, str(vp_size), str(gr)])
					_assert(gr.end.y <= vp_rect.end.y + BOUND_EPS, "%s overflows bottom at %s (%s)" % [c.name, str(vp_size), str(gr)])
				if c is BaseButton:
					_assert(gr.size.x >= 24.0 and gr.size.y >= 24.0, "Button %s too small at %s: %s" % [c.name, str(vp_size), str(gr.size)])
		for child in n.get_children():
			stack.push_back(child)

	var sr := status_panel.get_global_rect().grow(-2.0)
	var ir := inspector_panel.get_global_rect().grow(-2.0)
	_assert(not sr.intersects(ir), "StatusPanel and InspectorPanel overlap at %s (%s vs %s)" % [str(vp_size), str(sr), str(ir)])
