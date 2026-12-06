extends SceneTree
## Headless verification gate for PlanetTerrain, Jolt Physics, GOAP, professions, radial drag-drop, and responsive UI.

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
	await _test_camera_solar_and_shadows()
	await _test_live_planet_and_drag()
	await _test_all_goap_goals_on_planet()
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
	_assert(p1.size() == 1 and p1[0].id == "eat_pantry", "Single-step eat plan mismatch")

	var g_forge := GoapGoal.new("forge", "Forge Tools", {"worked_forge": true}, 40.0)
	var p_forge := GoapPlanner.plan(dummy_npc, dummy_world, s1, g_forge, actions)
	_assert(p_forge.size() == 1 and p_forge[0].id == "work_forge", "Forge plan mismatch")

	var g_bake := GoapGoal.new("bake", "Bake Bread", {"worked_bakery": true}, 40.0)
	var p_bake := GoapPlanner.plan(dummy_npc, dummy_world, s1, g_bake, actions)
	_assert(p_bake.size() == 1 and p_bake[0].id == "bake_market", "Bakery plan mismatch")

	var s2 := s1.duplicate()
	s2["camp_has_food"] = false
	var p2 := GoapPlanner.plan(dummy_npc, dummy_world, s2, g_eat, actions)
	var ids2 := p2.map(func(a): return a.id)
	_assert(ids2 == ["forage_food", "deliver_food", "eat_pantry"], "3-step food chain mismatch: %s" % str(ids2))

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
	print("[OK] GOAP planner multi-step & profession chains verified")


func _test_camera_solar_and_shadows() -> void:
	var shadow_sz := int(ProjectSettings.get_setting("rendering/lights_and_shadows/directional_shadow/size"))
	_assert(shadow_sz == 4096, "Expected directional_shadow/size == 4096, got %d" % shadow_sz)

	var main := MAIN_SCENE.instantiate()
	root.add_child(main)
	await process_frame
	await process_frame

	var cam: RtsCamera = main.rts_camera
	_assert(cam.global_position.distance_to(Vector3.ZERO) < 0.001, "RtsCamera must pivot on planet center")
	for z in [RtsCamera.MIN_ZOOM, 26.5, RtsCamera.MAX_ZOOM]:
		cam.set_overview_zoom(z)
		await process_frame
		_assert(is_zero_approx(cam.camera.position.x) and is_zero_approx(cam.camera.position.y), "Camera offset non-zero at zoom %.1f" % z)
		var fwd := (-cam.camera.global_basis.z).normalized()
		var to_origin := (-cam.camera.global_position).normalized()
		_assert(fwd.dot(to_origin) > 0.999, "Camera not aimed at planet center at zoom %.1f (dot=%.4f)" % [z, fwd.dot(to_origin)])

	var lighting: VillageLighting = main.world.lighting
	_assert(lighting.sun_body != null and is_instance_valid(lighting.sun_body), "Expected real 3D SunBody")
	var sun_pos_0 := lighting.sun_body.global_position
	_assert(absf(sun_pos_0.length() - VillageLighting.ORBIT_RADIUS) < 0.25, "SunBody radius mismatch: %.2f" % sun_pos_0.length())

	var sun_light := lighting.get_node_or_null("SunKeyLight") as DirectionalLight3D
	_assert(sun_light != null and sun_light.directional_shadow_mode == DirectionalLight3D.SHADOW_ORTHOGONAL, "Expected SHADOW_ORTHOGONAL SunKeyLight")
	if sun_light != null:
		var light_to_sun := (sun_light.global_basis * Vector3.BACK).normalized()
		_assert(light_to_sun.dot(sun_pos_0.normalized()) > 0.995, "SunKeyLight not aligned to 3D SunBody (dot=%.4f)" % light_to_sun.dot(sun_pos_0.normalized()))

	for _i in 20:
		await process_frame
	_assert(lighting.sun_body.global_position.distance_to(sun_pos_0) > 0.005, "SunBody/planet orbit did not advance")

	_assert(not lighting.is_night(), "Expected village to start in sunlight")
	lighting.advance_time_hours(10.0)
	_assert(lighting.is_night(), "Expected village in planetary shadow +10h later")
	lighting.advance_time_hours(14.0)
	_assert(not lighting.is_night(), "Expected village back in sunlight after 24h orbit")

	main.queue_free()
	await process_frame
	print("[OK] Planet-centered zoom, 3D orbital Sun, and 4096px orthogonal shadows verified")


func _test_live_planet_and_drag() -> void:
	var main := MAIN_SCENE.instantiate()
	root.add_child(main)
	await process_frame
	await process_frame

	var world: ColonyWorld = main.world
	_assert(world != null and world.npcs.size() == 5, "Expected 5 spawned villagers")
	_assert(world.planet_terrain != null and world.planet_terrain.vertex_count > 2000, "PlanetTerrain mesh missing or too small")
	_assert(world.lighting is VillageLighting, "Expected VillageLighting system")

	# Verify cross-face AStar3D pathfinding works from North Cap Village to Southern Hemisphere
	var far_path := world.find_path(Vector3(0, 11.5, 0), Vector3(0, -11.5, 0))
	_assert(far_path.size() > 5, "Expected global AStar3D path across planet faces (got %d)" % far_path.size())

	for npc in world.npcs:
		_assert(npc.current_action_name != "Idle" and npc.current_action_name != "Thinking...", "Villager %s should start working: %s" % [npc.npc_name, npc.current_action_name])
		_assert(npc.global_basis.y.dot(npc.global_position.normalized()) > 0.95, "Villager %s not aligned radially to sphere" % npc.npc_name)

	var start_tod := world.lighting.time_of_day
	for _i in 90:
		await physics_frame
		await process_frame

	_assert(world.lighting.time_of_day != start_tod, "Day/night clock did not advance")

	for npc in world.npcs:
		_assert(not is_nan(npc.global_position.x) and not is_nan(npc.global_position.y), "NPC position NaN")
		_assert(npc.global_position.length() >= 10.5 and npc.global_position.length() <= 14.5, "NPC drifted off planet radius: r=%.2f" % npc.global_position.length())

	# Test radial drag-and-drop & Jolt landing
	var dragged: NpcAgent = world.npcs[2]
	var base_r := dragged.global_position.length()
	dragged.begin_drag()
	dragged.update_drag_target(Vector3(-0.27, 0.94, -0.14) * 11.5, 0.1)
	_assert(dragged.is_dragged and dragged.global_position.length() > base_r + 1.0, "Radial drag lift failed")
	dragged.end_drag(world)
	for _j in 55:
		await physics_frame
	_assert(not dragged.is_dragged and dragged.is_on_floor(), "NPC failed to land radially on planet floor after drag")

	main.queue_free()
	await process_frame
	print("[OK] PlanetTerrain, radial Jolt drag-drop, and active village boot verified")


func _test_all_goap_goals_on_planet() -> void:
	var main := MAIN_SCENE.instantiate()
	root.add_child(main)
	await process_frame
	await process_frame

	var world: ColonyWorld = main.world
	main.sim_speed = 2.0

	# 1. Empty market -> ForageFood -> DeliverFood -> EatFromPantry
	world.food_stock = 0
	var forager: NpcAgent = world.npcs[1]
	forager.hunger = 22.0
	forager.energy = 95.0
	forager.warmth = 95.0
	forager.social = 95.0
	forager._abort_current_plan()

	# 2. Low hearth -> ChopWood -> StokeCampfire
	world.campfire_fuel = 18.0
	var chopper: NpcAgent = world.npcs[0]
	chopper.hunger = 95.0
	chopper.energy = 95.0
	chopper.warmth = 95.0
	chopper.social = 95.0
	chopper._abort_current_plan()

	# 3. Tired villager -> SleepAtBed
	var sleeper: NpcAgent = world.npcs[2]
	sleeper.hunger = 95.0
	sleeper.energy = 18.0
	sleeper.warmth = 95.0
	sleeper.social = 95.0
	sleeper._abort_current_plan()

	# 4. Cold villager -> WarmUpAtFire
	var colder: NpcAgent = world.npcs[3]
	colder.hunger = 95.0
	colder.energy = 95.0
	colder.warmth = 20.0
	colder.social = 95.0
	colder._abort_current_plan()

	# 5. Lonely villager -> ChatWithNpc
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

	for _tick in 950:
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

	_assert(food_stocked, "Forage -> Deliver failed on planet (food_stock=%d)" % world.food_stock)
	_assert(fire_stoked, "Chop -> Stoke failed on planet (campfire_fuel=%.1f)" % world.campfire_fuel)
	_assert(forager_fed, "Forager failed EatFromPantry on planet (hunger=%.1f)" % forager.hunger)
	_assert(sleeper_rested, "Sleeper failed SleepAtBed on planet (energy=%.1f)" % sleeper.energy)
	_assert(colder_warmed, "Colder failed WarmUpAtFire on planet (warmth=%.1f)" % colder.warmth)
	_assert(chatter_socialized, "Chatter failed ChatWithNpc on planet (social=%.1f)" % chatter.social)

	main.queue_free()
	await process_frame
	print("[OK] All 6 GOAP goals verified end-to-end on curved Cube-Sphere Planet")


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
		dummy_npc.setup("Bram", "Blacksmith", null, dummy_world, 1.0)
		dummy_world.add_child(dummy_npc)
		dummy_npc.current_goal_name = "Smithing (Forge)"
		dummy_npc.current_action_name = "Forge Tools"
		dummy_npc.planned_action_names = PackedStringArray(["Forge Tools"])

		var hud := ColonyHud.new()
		hud.setup(dummy_world)
		svp.add_child(hud)
		await process_frame
		hud._reflow_layout()
		await process_frame

		hud.set_selected_npc(dummy_npc)
		hud.set_drag_hint(true, "Drop at Village Forge")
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
