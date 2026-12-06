extends SceneTree
## Headless verification gate for PlanetTerrain, Jolt, GOAP, TechTree, Tree Ecology, Mining, Building, Universal Inspection, and UI.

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
	await _test_primitive_ecology_mining_tech_build()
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
		"has_mineral": false,
	}
	var g_eat := GoapGoal.new("feed", "Stay Fed", {"is_hungry": false}, 50.0)
	var p1 := GoapPlanner.plan(dummy_npc, dummy_world, s1, g_eat, actions)
	_assert(p1.size() == 1 and p1[0].id == "eat_pantry", "Single-step eat plan mismatch")

	# Bakery and Forge actions stay gated until buildings exist
	var g_forge := GoapGoal.new("forge", "Forge Tools", {"worked_forge": true}, 40.0)
	var p_forge_locked := GoapPlanner.plan(dummy_npc, dummy_world, s1, g_forge, actions)
	_assert(p_forge_locked.is_empty(), "Forge should be locked before building Forge")

	dummy_world.tech_tree.unlock_tech("stone_tools")
	dummy_world.tech_tree.unlock_tech("timber_framing")
	dummy_world.tech_tree.unlock_tech("deep_mining")
	dummy_world.tech_tree.unlock_tech("hearth_baking")
	dummy_world.tech_tree.unlock_tech("metallurgy")
	var b_site := dummy_world.queue_building("bakery")
	dummy_world.complete_building(b_site)
	var f_site := dummy_world.queue_building("forge")
	dummy_world.complete_building(f_site)

	var p_forge := GoapPlanner.plan(dummy_npc, dummy_world, s1, g_forge, actions)
	_assert(p_forge.size() == 1 and p_forge[0].id == "work_forge", "Forge plan mismatch after build")

	var g_bake := GoapGoal.new("bake", "Bake Bread", {"worked_bakery": true}, 40.0)
	var p_bake := GoapPlanner.plan(dummy_npc, dummy_world, s1, g_bake, actions)
	_assert(p_bake.size() == 1 and p_bake[0].id == "bake_market", "Bakery plan mismatch after build")

	var g_mine := GoapGoal.new("mine", "Store Minerals", {"mineral_stocked": true}, 40.0)
	var p_mine := GoapPlanner.plan(dummy_npc, dummy_world, s1, g_mine, actions)
	_assert(p_mine.map(func(a): return a.id) == ["mine_resource", "deliver_mineral"], "Mine chain mismatch")

	var s2 := s1.duplicate()
	s2["camp_has_food"] = false
	var p2 := GoapPlanner.plan(dummy_npc, dummy_world, s2, g_eat, actions)
	_assert(p2.map(func(a): return a.id) == ["forage_food", "deliver_food", "eat_pantry"], "3-step food chain mismatch")

	var s3 := {"is_cold": true, "camp_fire_low": true, "has_wood": false}
	var g_warm := GoapGoal.new("warm", "Warm Up", {"is_cold": false}, 50.0)
	var p3 := GoapPlanner.plan(dummy_npc, dummy_world, s3, g_warm, actions)
	_assert(p3.map(func(a): return a.id) == ["chop_wood", "stoke_fire", "warm_fire"], "3-step warmth chain mismatch")

	dummy_world.queue_free()
	print("[OK] GOAP planner multi-step, mining, tech, & build-gated chains verified")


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
		_assert(fwd.dot(to_origin) > 0.999, "Camera not aimed at planet center at zoom %.1f" % z)

	var lighting: VillageLighting = main.world.lighting
	_assert(lighting.sun_body != null and is_instance_valid(lighting.sun_body), "Expected real 3D SunBody")
	var sun_pos_0 := lighting.sun_body.global_position
	_assert(absf(sun_pos_0.length() - VillageLighting.ORBIT_RADIUS) < 0.25, "SunBody radius mismatch: %.2f" % sun_pos_0.length())

	var sun_light := lighting.get_node_or_null("SunKeyLight") as DirectionalLight3D
	_assert(sun_light != null and sun_light.directional_shadow_mode == DirectionalLight3D.SHADOW_ORTHOGONAL, "Expected SHADOW_ORTHOGONAL SunKeyLight")
	if sun_light != null:
		var light_to_sun := (sun_light.global_basis * Vector3.BACK).normalized()
		_assert(light_to_sun.dot(sun_pos_0.normalized()) > 0.995, "SunKeyLight not aligned to 3D SunBody")

	for _i in 20:
		await process_frame
	_assert(lighting.sun_body.global_position.distance_to(sun_pos_0) > 0.005, "SunBody/planet orbit did not advance")

	_assert(not lighting.is_night(), "Expected village to start in sunlight")
	lighting.advance_time_hours(10.0)
	_assert(lighting.is_night(), "Expected village in planetary shadow +10h later")
	lighting.advance_time_hours(14.0)
	_assert(not lighting.is_night(), "Expected village back in sunlight after 24h orbit")

	# Verify deterministic atmosphere/ocean render priority & non-self-shadowing campfire
	var halo_mi := lighting.get_node_or_null("PlanetAtmosphereHalo") as MeshInstance3D
	_assert(halo_mi != null and halo_mi.material_override != null, "PlanetAtmosphereHalo missing material")
	if halo_mi != null and halo_mi.material_override != null:
		_assert(halo_mi.material_override.render_priority < main.world.planet_terrain.water_material.render_priority, "Atmosphere render_priority must precede water_material")
	var hearth: BuildingEntity = main.world.buildings[0]
	var fire_light := hearth.get_node_or_null("CampfireOmniLight") as OmniLight3D
	_assert(fire_light != null and fire_light.omni_range <= 9.5, "CampfireOmniLight omni_range too wide: %.2f" % (fire_light.omni_range if fire_light else -1.0))
	for part_name in ["CampfirePit", "CampfireStand"]:
		var part: Node = hearth.completed_root.get_node_or_null(part_name)
		_assert(part != null, "Expected %s under VillageHearth" % part_name)
		if part != null:
			var stk: Array[Node] = [part]
			while not stk.is_empty():
				var n: Node = stk.pop_back()
				if n is MeshInstance3D:
					_assert((n as MeshInstance3D).cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "%s mesh should not cast shadow" % part_name)
				for c in n.get_children():
					stk.push_back(c)

	main.queue_free()
	await process_frame
	print("[OK] Planet-centered zoom, 3D orbital Sun, and 4096px orthogonal shadows verified")


func _test_primitive_ecology_mining_tech_build() -> void:
	var main := MAIN_SCENE.instantiate()
	root.add_child(main)
	await process_frame
	await process_frame

	var world: ColonyWorld = main.world
	var cam: RtsCamera = main.rts_camera
	_assert(world.tech_tree.get_era_name() == "Primitive Era", "Expected Primitive Era at boot")
	_assert(not world.is_building_completed("cottage") and not world.is_building_completed("bakery") and not world.is_building_completed("forge"), "Expected primitive camp without cottages/bakery/forge at boot")
	_assert(world.trees.size() >= 8 and world.mine_nodes.size() >= 7 and world.bushes.size() >= 5, "Missing ecological trees, mines, or bushes")

	# Universal Inspection & Camera Focus on Tree, Mine, Bush, and Building
	var sample_tree: TreeEntity = world.trees[0]
	var sample_mine: MineNode = world.mine_nodes[0]
	var sample_bush: BushEntity = world.bushes[0]
	var sample_bld: BuildingEntity = world.buildings[0]
	for ent in [sample_tree, sample_mine, sample_bush, sample_bld]:
		var d: Dictionary = ent.get_inspect_data()
		_assert(not str(d.get("title", "")).is_empty() and d.get("stats", []).size() > 0, "Invalid inspect data on %s" % ent.name)

	main.interaction.select_entity(sample_tree)
	_assert(main.hud._inspector_panel.visible, "HUD failed to display Tree inspector")
	cam.set_follow_target(sample_tree)
	for _i in 35:
		await process_frame
	var cam_dir := (cam.camera.global_position).normalized()
	_assert(cam_dir.dot(sample_tree.global_position.normalized()) > 0.92, "Camera did not focus onto inspected TreeEntity")

	# Ecological Seed & Felling Lifecycle
	var age0 := sample_tree.age_days
	world.step(4.0, 2.0)
	_assert(sample_tree.age_days > age0, "Tree age_days did not advance")
	var tree_cnt_before := world.trees.size()
	var yield_amt := sample_tree.fell_tree(world)
	_assert(yield_amt >= 2 and sample_tree.stage == TreeEntity.Stage.STUMP, "Felling tree should leave STUMP")
	_assert(world.trees.size() > tree_cnt_before, "Felling mature tree should disperse natural SEED entity")

	# Geological Mining & Tech Gate
	var copper_mine: MineNode = world.mine_nodes[3] # COPPER requires deep_mining
	_assert(copper_mine.kind == MineNode.Kind.COPPER and not copper_mine.is_minable_by(null, world.tech_tree), "Copper should require Deep Mining")
	var stone_mine: MineNode = world.mine_nodes[0]
	var rem0 := stone_mine.remaining
	var dug_kind := stone_mine.extract_one(world)
	_assert(dug_kind == "stone" and stone_mine.remaining == rem0 - 1, "Stone mine extraction failed")

	# Tech Tree progression -> Construction Site -> Completion
	world.tech_tree.add_research_points(19.0) # Unlocks stone_tools
	_assert(world.tech_tree.is_unlocked("stone_tools"), "stone_tools failed to unlock via RP")
	_assert(world.tech_tree.is_unlocked("deep_mining") == false, "deep_mining shouldn't unlock early")
	world.tech_tree.set_active_tech("timber_framing")
	world.tech_tree.add_research_points(32.0)
	_assert(world.tech_tree.is_unlocked("timber_framing"), "timber_framing failed to unlock")

	var site: BuildingEntity = world.get_active_construction_site()
	if site == null:
		site = world.queue_building("cottage")
	_assert(site != null and site.state == BuildingEntity.State.UNDER_CONSTRUCTION, "Expected active construction site")
	while not site.has_all_materials():
		site.deliver_material(site.needs_material())
	site.add_work(105.0)
	world.complete_building(site)
	_assert(site.state == BuildingEntity.State.COMPLETED, "Building site failed to complete")

	main.queue_free()
	await process_frame
	print("[OK] Primitive camp, universal inspection, tree ecology, mining, Tech Tree, and building verified")


func _test_live_planet_and_drag() -> void:
	var main := MAIN_SCENE.instantiate()
	root.add_child(main)
	await process_frame
	await process_frame

	var world: ColonyWorld = main.world
	_assert(world != null and world.npcs.size() == 5, "Expected 5 spawned villagers")
	_assert(world.planet_terrain != null and world.planet_terrain.vertex_count > 2000, "PlanetTerrain mesh missing or too small")

	var far_path := world.find_path(Vector3(0, 11.5, 0), Vector3(0, -11.5, 0))
	_assert(far_path.size() > 5, "Expected global AStar3D path across planet faces (got %d)" % far_path.size())

	for npc in world.npcs:
		_assert(npc.current_action_name != "Idle" and npc.current_action_name != "Thinking...", "Villager %s should start working: %s" % [npc.npc_name, npc.current_action_name])
		_assert(npc.global_basis.y.dot(npc.global_position.normalized()) > 0.95, "Villager %s not aligned radially to sphere" % npc.npc_name)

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
	print("[OK] PlanetTerrain, radial Jolt drag-drop, and active primitive camp boot verified")


func _test_all_goap_goals_on_planet() -> void:
	var main := MAIN_SCENE.instantiate()
	root.add_child(main)
	await process_frame
	await process_frame

	var world: ColonyWorld = main.world
	main.sim_speed = 2.0

	world.food_stock = 0
	var forager: NpcAgent = world.npcs[1]
	forager.hunger = 22.0
	forager.energy = 95.0
	forager.warmth = 95.0
	forager.social = 95.0
	forager._abort_current_plan()

	world.campfire_fuel = 18.0
	var chopper: NpcAgent = world.npcs[0]
	chopper.hunger = 95.0
	chopper.energy = 95.0
	chopper.warmth = 95.0
	chopper.social = 95.0
	chopper._abort_current_plan()

	var sleeper: NpcAgent = world.npcs[2]
	sleeper.hunger = 95.0
	sleeper.energy = 18.0
	sleeper.warmth = 95.0
	sleeper.social = 95.0
	sleeper._abort_current_plan()

	var colder: NpcAgent = world.npcs[3]
	colder.hunger = 95.0
	colder.energy = 95.0
	colder.warmth = 20.0
	colder.social = 95.0
	colder._abort_current_plan()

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

	for _tick in 1150:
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

		var hud := ColonyHud.new()
		hud.setup(dummy_world)
		svp.add_child(hud)
		await process_frame
		hud._reflow_layout()
		await process_frame

		hud.set_selected_entity(dummy_world.trees[0])
		hud.set_drawer_open("tech")
		hud.set_drag_hint(true, "Drop at West Granite Outcrop (Mine)")
		await process_frame
		await process_frame
		_audit_ui_tree(hud, vp_size)

		hud.set_drawer_open("build")
		await process_frame
		_audit_ui_tree(hud, vp_size)

		svp.queue_free()
		await process_frame
	print("[OK] Responsive UI bounds (Tech, Build, & Universal Inspector) audited across 1280x720, 465x828, and 360x640")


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
