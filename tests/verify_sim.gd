extends SceneTree
## Headless verification gate for 2-person Dawn Era start, Fire invention, Tech Tree, Mining, Tree Ecology, Building, Inspection, and UI.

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
	await _test_dawn_start_and_progression()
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

	# 1. Dawn Era bare-hands plans (zero buildings)
	var s_dawn := {
		"is_hungry": true,
		"is_tired": true,
		"is_cold": true,
		"camp_has_food": false,
		"has_food_item": false,
		"camp_fire_low": true,
		"has_wood": false,
		"has_mineral": false,
		"researched_tech": false,
	}
	var p_berry := GoapPlanner.plan(dummy_npc, dummy_world, s_dawn, GoapGoal.new("f", "Feed", {"is_hungry": false}, 50.0), actions)
	_assert(p_berry.size() == 1 and p_berry[0].id == "eat_wild_berries", "Dawn hunger should use eat_wild_berries")
	var p_sleep := GoapPlanner.plan(dummy_npc, dummy_world, s_dawn, GoapGoal.new("r", "Rest", {"is_tired": false}, 50.0), actions)
	_assert(p_sleep.size() == 1 and p_sleep[0].id == "sleep_ground", "Dawn sleep should use sleep_ground")
	var p_cold := GoapPlanner.plan(dummy_npc, dummy_world, s_dawn, GoapGoal.new("w", "Warm", {"is_cold": false}, 50.0), actions)
	_assert(p_cold.size() == 1 and p_cold[0].id == "huddle_warmth", "Dawn cold should use huddle_warmth")
	var p_res := GoapPlanner.plan(dummy_npc, dummy_world, s_dawn, GoapGoal.new("t", "Tech", {"researched_tech": true}, 50.0), actions)
	_assert(p_res.size() == 1 and p_res[0].id == "research_tech", "Dawn research should use research_tech")

	# 2. Upgraded Stone / Timber / Iron Era plans
	dummy_world.tech_tree.unlock_tech("fire_making")
	dummy_world.tech_tree.unlock_tech("stone_tools")
	dummy_world.tech_tree.unlock_tech("timber_framing")
	dummy_world.tech_tree.unlock_tech("deep_mining")
	dummy_world.tech_tree.unlock_tech("hearth_baking")
	dummy_world.tech_tree.unlock_tech("metallurgy")
	for b_type in ["hearth", "stockpile", "bakery", "forge"]:
		var ex := dummy_world.get_active_construction_site()
		if ex != null and ex.building_type == b_type:
			dummy_world.complete_building(ex)
		else:
			var s := dummy_world.queue_building(b_type)
			if s != null:
				dummy_world.complete_building(s)

	var p_food := GoapPlanner.plan(dummy_npc, dummy_world, s_dawn, GoapGoal.new("f2", "Feed", {"is_hungry": false}, 50.0), actions)
	_assert(p_food.map(func(a): return a.id) == ["forage_food", "deliver_food", "eat_pantry"], "Upgraded 3-step food chain mismatch: %s" % str(p_food.map(func(a): return a.id)))

	var p_warm := GoapPlanner.plan(dummy_npc, dummy_world, s_dawn, GoapGoal.new("w2", "Warm", {"is_cold": false}, 50.0), actions)
	_assert(p_warm.map(func(a): return a.id) == ["chop_wood", "stoke_fire", "warm_fire"], "Upgraded 3-step warmth chain mismatch")

	var p_mine := GoapPlanner.plan(dummy_npc, dummy_world, s_dawn, GoapGoal.new("m", "Mine", {"mineral_stocked": true}, 40.0), actions)
	_assert(p_mine.map(func(a): return a.id) == ["mine_resource", "deliver_mineral"], "Mine chain mismatch")

	var p_forge := GoapPlanner.plan(dummy_npc, dummy_world, s_dawn, GoapGoal.new("fg", "Forge", {"worked_forge": true}, 40.0), actions)
	_assert(p_forge.size() == 1 and p_forge[0].id == "work_forge", "Forge plan mismatch")

	var p_bake := GoapPlanner.plan(dummy_npc, dummy_world, s_dawn, GoapGoal.new("bk", "Bake", {"worked_bakery": true}, 40.0), actions)
	_assert(p_bake.size() == 1 and p_bake[0].id == "bake_market", "Bakery plan mismatch")

	dummy_world.queue_free()
	print("[OK] Dawn-Era & upgraded GOAP planner chains verified")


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

	_assert(not lighting.is_night(), "Expected North Cap to start in sunlight")
	lighting.advance_time_hours(10.0)
	_assert(lighting.is_night(), "Expected North Cap in planetary shadow +10h later")
	lighting.advance_time_hours(14.0)
	_assert(not lighting.is_night(), "Expected North Cap back in sunlight after 24h orbit")

	var halo_mi := lighting.get_node_or_null("PlanetAtmosphereHalo") as MeshInstance3D
	_assert(halo_mi != null and halo_mi.material_override != null, "PlanetAtmosphereHalo missing material")
	if halo_mi != null and halo_mi.material_override != null:
		_assert(halo_mi.material_override.render_priority < main.world.planet_terrain.water_material.render_priority, "Atmosphere render_priority must precede water_material")

	main.queue_free()
	await process_frame
	print("[OK] Planet-centered zoom, 3D orbital Sun, 4096px orthogonal shadows, & render order verified")


func _test_dawn_start_and_progression() -> void:
	var main := MAIN_SCENE.instantiate()
	root.add_child(main)
	await process_frame
	await process_frame

	var world: ColonyWorld = main.world
	var cam: RtsCamera = main.rts_camera
	var lighting: VillageLighting = world.lighting

	# Assert true ultra-minimalist Dawn Era start
	_assert(world.npcs.size() == 2, "Expected 2 primitive people at start, got %d" % world.npcs.size())
	_assert(world.buildings.is_empty(), "Expected 0 prebuilt buildings at Dawn Era start")
	_assert(world.bed_slots.is_empty(), "Expected 0 prebuilt bedrolls at Dawn Era start")
	_assert(world.food_stock == 0 and world.wood_stock == 0 and world.stone_stock == 0 and world.ore_stock == 0, "Expected 0 starting stockpiles")
	_assert(is_zero_approx(world.campfire_fuel), "Expected 0 campfire fuel (no fire invented yet)")
	_assert(lighting._lantern_entries.is_empty(), "Expected 0 streetlamps/electricity at start")
	_assert(world.tech_tree.get_era_name() == "Dawn Era" and world.tech_tree.active_tech_id == "fire_making", "Expected Dawn Era starting on Discover Fire")

	# Stone mining must be locked before Stone Knapping
	var stone_mine: MineNode = world.mine_nodes[0]
	_assert(not stone_mine.is_minable_by(null, world.tech_tree), "Stone quarry must be locked before Stone Knapping")

	# Universal Inspection & Camera Focus on Tree, Mine, Bush, NPC
	var sample_tree: TreeEntity = world.trees[0]
	var sample_bush: BushEntity = world.bushes[0]
	for ent in [sample_tree, stone_mine, sample_bush, world.npcs[0]]:
		var d: Dictionary = ent.get_inspect_data()
		_assert(not str(d.get("title", "")).is_empty() and d.get("stats", []).size() > 0, "Invalid inspect data on %s" % ent.name)

	main.interaction.select_entity(sample_tree)
	_assert(main.hud._inspector_panel.visible, "HUD failed to display Tree inspector")
	cam.set_follow_target(sample_tree)
	for _i in 35:
		await process_frame
	var cam_dir := cam.camera.global_position.normalized()
	_assert(cam_dir.dot(sample_tree.global_position.normalized()) > 0.92, "Camera did not focus onto inspected TreeEntity")

	# Tree ecology & natural seed dispersal
	var age0 := sample_tree.age_days
	world.step(4.0, 2.0)
	_assert(sample_tree.age_days > age0, "Tree age_days did not advance")
	var tree_cnt_before := world.trees.size()
	var yield_amt := sample_tree.fell_tree(world)
	_assert(yield_amt >= 2 and sample_tree.stage == TreeEntity.Stage.STUMP, "Felling tree should leave STUMP")
	_assert(world.trees.size() > tree_cnt_before, "Felling mature tree should disperse natural SEED entity")

	# Invent Fire -> Build Campfire Hearth (and verify non-self-shadowing hearth stand/pit)
	world.tech_tree.add_research_points(15.0)
	_assert(world.tech_tree.is_unlocked("fire_making"), "Discover Fire failed to unlock via RP")
	var hearth_site: BuildingEntity = world.get_active_construction_site()
	if hearth_site == null or hearth_site.building_type != "hearth":
		hearth_site = world.queue_building("hearth")
	_assert(hearth_site != null, "Expected Campfire Hearth construction site")
	while not hearth_site.has_all_materials():
		hearth_site.deliver_material(hearth_site.needs_material())
	hearth_site.add_work(105.0)
	world.complete_building(hearth_site)
	_assert(hearth_site.state == BuildingEntity.State.COMPLETED and world.campfire_fuel > 40.0, "Campfire Hearth completion failed")

	var fire_light := hearth_site.get_node_or_null("CampfireOmniLight") as OmniLight3D
	_assert(fire_light != null and fire_light.omni_range <= 9.5, "CampfireOmniLight omni_range too wide")
	for part_name in ["CampfirePit", "CampfireStand"]:
		var part: Node = hearth_site.completed_root.get_node_or_null(part_name)
		_assert(part != null, "Expected %s under completed Hearth" % part_name)
		if part != null:
			var stk: Array[Node] = [part]
			while not stk.is_empty():
				var n: Node = stk.pop_back()
				if n is MeshInstance3D:
					_assert((n as MeshInstance3D).cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "%s mesh should not cast shadow" % part_name)
				for c in n.get_children():
					stk.push_back(c)

	# Invent Stone Knapping -> Stone Mining unlocks -> Build Primitive Shelter -> 3rd villager arrives
	world.tech_tree.add_research_points(20.0)
	_assert(world.tech_tree.is_unlocked("stone_tools"), "Stone Knapping failed to unlock")
	_assert(stone_mine.is_minable_by(null, world.tech_tree), "Stone quarry should unlock after Stone Knapping")
	var dug := stone_mine.extract_one(world)
	_assert(dug == "stone" and stone_mine.remaining == 5, "Stone extraction failed")

	var shelter := world.queue_building("tent_shelter")
	_assert(shelter != null, "Failed to queue Primitive Shelter")
	while not shelter.has_all_materials():
		shelter.deliver_material(shelter.needs_material())
	shelter.add_work(105.0)
	world.complete_building(shelter)
	await process_frame
	_assert(world.npcs.size() == 3, "Expected 3rd villager to join after Primitive Shelter completed (got %d)" % world.npcs.size())
	_assert(world.bed_slots.size() >= 2, "Expected camp bedrolls after completing Primitive Shelter")

	main.queue_free()
	await process_frame
	print("[OK] 2-person Dawn start, Fire invention, hearth shadow check, Stone mining, and shelter recruitment verified")


func _test_live_planet_and_drag() -> void:
	var main := MAIN_SCENE.instantiate()
	root.add_child(main)
	await process_frame
	await process_frame

	var world: ColonyWorld = main.world
	_assert(world != null and world.npcs.size() == 2, "Expected 2 starting primitives")
	_assert(world.planet_terrain != null and world.planet_terrain.vertex_count > 2000, "PlanetTerrain mesh missing")

	var far_path := world.find_path(Vector3(0, 11.5, 0), Vector3(0, -11.5, 0))
	_assert(far_path.size() > 5, "Expected global AStar3D path across planet faces")

	for npc in world.npcs:
		_assert(npc.current_action_name != "Idle" and npc.current_action_name != "Thinking...", "Primitive %s should start working: %s" % [npc.npc_name, npc.current_action_name])
		_assert(npc.global_basis.y.dot(npc.global_position.normalized()) > 0.95, "Primitive %s not aligned radially" % npc.npc_name)

	var dragged: NpcAgent = world.npcs[0]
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
	print("[OK] Untouched PlanetTerrain, radial Jolt drag-drop, and 2-primitive active start verified")


func _test_all_goap_goals_on_planet() -> void:
	var main := MAIN_SCENE.instantiate()
	root.add_child(main)
	await process_frame
	await process_frame

	var world: ColonyWorld = main.world
	main.sim_speed = 2.0

	# Phase A: Verify the 2 primitives survive bare-hands & invent toward Discover Fire
	var p0: NpcAgent = world.npcs[0]
	var p1: NpcAgent = world.npcs[1]
	p0.hunger = 25.0; p0.energy = 95.0; p0.warmth = 95.0; p0.social = 95.0; p0._abort_current_plan()
	p1.hunger = 95.0; p1.energy = 24.0; p1.warmth = 24.0; p1.social = 24.0; p1._abort_current_plan()

	var p0_ate_berries := false
	var p1_rested_grass := false
	var p1_warmed_huddle := false
	var p1_chatted := false
	var earned_rp := false

	for _t in 850:
		await physics_frame
		await process_frame
		if p0.hunger > 62.0:
			p0_ate_berries = true
		if p1.energy > 55.0:
			p1_rested_grass = true
		if p1.warmth > 55.0:
			p1_warmed_huddle = true
		if p1.social > 55.0:
			p1_chatted = true
		if float(world.tech_tree.progress.get("fire_making", 0.0)) > 0.0 or world.tech_tree.is_unlocked("fire_making"):
			earned_rp = true
		if p0_ate_berries and p1_rested_grass and p1_warmed_huddle and p1_chatted and earned_rp:
			break

	_assert(p0_ate_berries, "Primitive failed EatWildBerries (hunger=%.1f)" % p0.hunger)
	_assert(p1_rested_grass, "Primitive failed SleepOnGround (energy=%.1f)" % p1.energy)
	_assert(p1_warmed_huddle, "Primitive failed HuddleForWarmth (warmth=%.1f)" % p1.warmth)
	_assert(p1_chatted, "Primitive failed ChatWithNpc (social=%.1f)" % p1.social)
	_assert(earned_rp, "Primitives failed to invent toward Discover Fire")

	# Phase B: Verify post-Fire & Stockpile forage->deliver->eat and chop->stoke->warm chains on curved planet
	world.tech_tree.unlock_tech("fire_making")
	world.tech_tree.unlock_tech("stone_tools")
	var hs := world.get_active_construction_site()
	if hs != null and hs.building_type == "hearth":
		world.complete_building(hs)
	elif world.can_queue_building("hearth"):
		world.complete_building(world.queue_building("hearth"))
	var ss := world.get_active_construction_site()
	if ss != null and ss.building_type == "stockpile":
		world.complete_building(ss)
	elif world.can_queue_building("stockpile"):
		world.complete_building(world.queue_building("stockpile"))
	world.food_stock = 0
	world.campfire_fuel = 18.0
	p0.hunger = 25.0; p0.energy = 95.0; p0.warmth = 95.0; p0.social = 95.0; p0._abort_current_plan()
	p1.hunger = 95.0; p1.energy = 95.0; p1.warmth = 24.0; p1.social = 95.0; p1._abort_current_plan()

	var food_stored := false
	var fire_stoked := false
	var fed_from_stockpile := false
	var warmed_at_hearth := false
	for _t2 in 950:
		await physics_frame
		await process_frame
		if world.food_stock >= 1:
			food_stored = true
		if world.campfire_fuel > 40.0:
			fire_stoked = true
		if p0.hunger > 62.0:
			fed_from_stockpile = true
		if p1.warmth > 58.0:
			warmed_at_hearth = true
		if food_stored and fire_stoked and fed_from_stockpile and warmed_at_hearth:
			break

	_assert(food_stored and fed_from_stockpile, "Upgraded Forage->Deliver->Eat failed on planet")
	_assert(fire_stoked and warmed_at_hearth, "Upgraded Chop->Stoke->Warm failed on planet")

	main.queue_free()
	await process_frame
	print("[OK] Dawn-Era survival, Fire invention, & upgraded colony GOAP goals verified end-to-end")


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
		hud.set_drag_hint(true, "Drop at West Granite Outcrop")
		await process_frame
		await process_frame
		_audit_ui_tree(hud, vp_size)

		hud.set_drawer_open("tech")
		await process_frame
		_audit_ui_tree(hud, vp_size)

		hud.set_drawer_open("build")
		await process_frame
		_audit_ui_tree(hud, vp_size)

		svp.queue_free()
		await process_frame
	print("[OK] Responsive UI bounds (Dawn Tech, Build, & Inspector) audited across 1280x720, 465x828, and 360x640")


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

	if inspector_panel.visible:
		var sr := status_panel.get_global_rect().grow(-2.0)
		var ir := inspector_panel.get_global_rect().grow(-2.0)
		_assert(not sr.intersects(ir), "StatusPanel and InspectorPanel overlap at %s (%s vs %s)" % [str(vp_size), str(sr), str(ir)])
