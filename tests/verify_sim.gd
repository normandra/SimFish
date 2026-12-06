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
	await _test_tribes_relationships_weapons_and_stealing()
	await _test_local_knowledge_research_and_teaching()
	await _test_planet_biomes_weather_and_flora_hydration()
	await _test_mortality_cairns_and_lost_knowledge()
	await _test_emergent_migration()
	await _test_emergent_farming()
	await _test_animal_ecosystem_relationships_and_hunting()
	await _test_aquatic_fish_and_shoreline_fishing()
	await _test_craftable_vehicles_and_water_navigation()
	await _test_graphics_fog_multimesh_and_culling()
	await _test_procedural_world_generation()
	await _test_mountains_caves_and_minecraft_digging()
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
	dummy_world.npcs.append(dummy_npc)
	dummy_npc.global_position = dummy_world.get_surface_point(Vector3.UP)
	dummy_npc.home_pos = dummy_npc.global_position
	var actions := ColonyActions.create_all()

	# 1. Dawn Era bare-hands plans (zero buildings)
	var s_dawn := {
		"is_hungry": true,
		"is_tired": true,
		"is_cold": true,
		"camp_has_food": false,
		"has_food_item": false,
		"has_pocket_food": false,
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
	dummy_npc.learn_tech("fire_making")
	dummy_npc.learn_tech("stone_tools")
	dummy_npc.learn_tech("timber_framing")
	dummy_npc.learn_tech("deep_mining")
	dummy_npc.learn_tech("hearth_baking")
	dummy_npc.learn_tech("metallurgy")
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
	var shadow_qual := int(ProjectSettings.get_setting("rendering/lights_and_shadows/directional_shadow/soft_shadow_filter_quality"))
	_assert(shadow_sz == 4096, "Expected directional_shadow/size == 4096, got %d" % shadow_sz)
	_assert(shadow_qual >= 3, "Expected soft_shadow_filter_quality >= 3 (PCF13), got %d" % shadow_qual)

	var main := MAIN_SCENE.instantiate()
	root.add_child(main)
	await process_frame
	await process_frame

	var cam: RtsCamera = main.rts_camera
	_assert(cam.global_position.distance_to(Vector3.ZERO) < 0.001, "RtsCamera must pivot on planet center")
	for z in [RtsCamera.MIN_ZOOM, 46.5, RtsCamera.MAX_ZOOM]:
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
		_assert(sun_light.shadow_blur >= 1.5, "Expected soft shadow_blur >= 1.5, got %.2f" % sun_light.shadow_blur)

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

	# Assert true ultra-minimalist Dawn Era start with 3 distanced primitive pairs (6 people total)
	_assert(PlanetTerrain.BASE_RADIUS == 24.0 and PlanetTerrain.FACE_RES == 20, "Expected enlarged planet (R=24.0, FACE_RES=20)")
	_assert(world.npcs.size() == 6, "Expected 6 primitive people (3 distanced pairs) at start, got %d" % world.npcs.size())
	var pair_0_dist: float = world.npcs[0].global_position.distance_to(world.npcs[1].global_position)
	var pair_0_2_dist: float = world.npcs[0].global_position.distance_to(world.npcs[2].global_position)
	var pair_2_4_dist: float = world.npcs[2].global_position.distance_to(world.npcs[4].global_position)
	_assert(pair_0_dist < 3.5, "Pair 0 partners should start near each other (%.2f)" % pair_0_dist)
	_assert(pair_0_2_dist > 10.0 and pair_2_4_dist > 10.0, "Pairs must start well distanced (%.1f, %.1f)" % [pair_0_2_dist, pair_2_4_dist])
	_assert(world.buildings.is_empty(), "Expected 0 prebuilt buildings at Dawn Era start")
	_assert(world.bed_slots.is_empty(), "Expected 0 prebuilt bedrolls at Dawn Era start")
	_assert(world.food_stock == 0 and world.wood_stock == 0 and world.stone_stock == 0 and world.ore_stock == 0, "Expected 0 starting stockpiles")
	_assert(is_zero_approx(world.campfire_fuel), "Expected 0 campfire fuel (no fire invented yet)")
	_assert(lighting._lantern_entries.is_empty(), "Expected 0 streetlamps/electricity at start")
	_assert(world.get_highest_era_name() == "Dawn Era" and world.npcs[0].knowledge.active_tech_id == "fire_making", "Expected Dawn Era starting on Discover Fire")

	# Stone mining must be locked before Stone Knapping
	var stone_mine: MineNode = world.mine_nodes[0]
	_assert(not stone_mine.is_minable_by(world.npcs[0]), "Stone quarry must be locked before Stone Knapping")

	# Universal Inspection & Camera Focus on Tree, Mine, Bush, NPC
	var sample_tree: TreeEntity = world.trees[0]
	var sample_bush: BushEntity = world.bushes[0]
	for ent in [sample_tree, stone_mine, sample_bush, world.npcs[0]]:
		var d: Dictionary = ent.get_inspect_data()
		_assert(not str(d.get("title", "")).is_empty() and d.get("stats", []).size() > 0, "Invalid inspect data on %s" % ent.name)
		_assert(d.get("history", PackedStringArray()).size() >= 1, "Expected initial object history on %s" % ent.name)

	main.interaction.select_entity(sample_tree)
	_assert(main.hud._inspector_panel.visible, "HUD failed to display Tree inspector")
	cam.set_follow_target(sample_tree)
	for _i in 35:
		await process_frame
	var cam_dir := cam.camera.global_position.normalized()
	_assert(cam_dir.dot(sample_tree.global_position.normalized()) > 0.92, "Camera did not focus onto inspected TreeEntity")

	# Tree ecology & natural seed dispersal + object history tracking
	var age0 := sample_tree.age_days
	world.step(4.0, 2.0)
	_assert(sample_tree.age_days > age0, "Tree age_days did not advance")
	var tree_cnt_before := world.trees.size()
	var yield_amt := sample_tree.fell_tree(world, "Oog")
	_assert(yield_amt >= 2 and sample_tree.stage == TreeEntity.Stage.STUMP, "Felling tree should leave STUMP")
	_assert(world.trees.size() > tree_cnt_before, "Felling mature tree should disperse natural SEED entity")
	var tree_hist := "\n".join(sample_tree.get_history_entries(20))
	_assert("Oog" in tree_hist and "Felled" in tree_hist, "Tree history must record felling actor: %s" % tree_hist)

	# Verify Observer-Only UI & Input + World History Highlights (no Tech/Resource clutter) + Relationship Graph UI
	_assert(main.hud.find_child("BuildToggleBtn", true, false) == null and main.hud.find_child("BuildPanel", true, false) == null, "Observer mode must not expose Build UI")
	_assert(main.hud.find_child("TechToggleBtn", true, false) == null and main.hud.find_child("TechPanel", true, false) == null, "Tech UI must be replaced by History UI")
	_assert(not ("_food_label" in main.hud) and not ("_wood_label" in main.hud) and not ("_stone_label" in main.hud) and not ("_ore_label" in main.hud) and not ("_fire_label" in main.hud), "Resource counters must be removed from Observer HUD")
	_assert(main.hud.find_child("HistoryToggleBtn", true, false) != null, "Expected HistoryToggleBtn")
	_assert(main.hud.find_child("BondsToggleBtn", true, false) != null, "Expected BondsToggleBtn")
	var graph_panel: Node = main.hud.find_child("RelationshipGraphPanel", true, false)
	var graph_view: RelationshipGraphView = main.hud.find_child("RelationshipGraphView", true, false) as RelationshipGraphView
	_assert(graph_panel != null and graph_view != null, "Expected RelationshipGraphPanel & RelationshipGraphView")
	if graph_view != null:
		_assert(graph_view.get_node_layout().size() == world.npcs.size(), "RelationshipGraphView node count mismatch")
	var history_panel: Node = main.hud.find_child("HistoryPanel", true, false)
	_assert(history_panel != null, "Expected HistoryPanel")
	_assert(world.get_world_history(10).size() >= 1 and "Six primitives awoke" in str(world.get_world_history(10)[0]["text"]), "World history missing initial Dawn highlight")
	_assert(not ("_is_dragging" in main.interaction), "Observer NpcInteraction must not support villager dragging")

	# Invent Fire -> NPC autonomously stakes Campfire Hearth (no hidden auto-queue!) -> verify hearth shadows & history
	world.npcs[0].knowledge.add_research_points(15.0)
	_assert(world.npcs[0].knows_tech("fire_making"), "Discover Fire failed to unlock via RP")
	_assert(not world.npcs[2].knows_tech("fire_making"), "Discover Fire must stay local to researcher")
	_assert(world.get_active_construction_site() == null, "Unlocking tech must NOT auto-queue construction without an NPC action")
	var plan_stake := GoapPlanner.plan(world.npcs[0], world, world.npcs[0]._build_world_state(), GoapGoal.new("pb", "Plan Construction", {"staked_building": true}, 45.0), ColonyActions.create_all())
	_assert(plan_stake.size() == 1 and plan_stake[0].id == "stake_building", "Expected NPC GOAP to plan stake_building")
	var stake_act := ColonyActions.StakeBuildingAction.new()
	_assert(stake_act.on_start(world.npcs[0], world), "North Cap adult NPC should start StakeBuildingAction")
	stake_act.perform(world.npcs[0], world, 2.0)
	var hearth_site: BuildingEntity = world.get_active_construction_site()
	_assert(hearth_site != null and hearth_site.building_type == "hearth", "Expected NPC-staked Campfire Hearth construction site")
	while not hearth_site.has_all_materials():
		hearth_site.deliver_material(hearth_site.needs_material(), "Oog")
	hearth_site.add_work(105.0)
	world.complete_building(hearth_site, "Oog")
	var hearth_hist := "\n".join(hearth_site.get_history_entries(20))
	_assert("staked by Oog" in hearth_hist and "Completed by Oog" in hearth_hist, "Building history missing actor trail: %s" % hearth_hist)
	var wh_top: Array[Dictionary] = world.get_world_history(5)
	_assert(wh_top.size() >= 2 and "Oog built Campfire Hearth" in str(wh_top[0]["text"]), "World history missing building completion highlight")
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
	world.npcs[0].knowledge.add_research_points(20.0)
	_assert(world.npcs[0].knows_tech("stone_tools"), "Stone Knapping failed to unlock")
	_assert(stone_mine.is_minable_by(world.npcs[0]), "Stone quarry should unlock locally for Oog after Stone Knapping")
	_assert(not stone_mine.is_minable_by(world.npcs[2]), "Stone quarry should stay locked for ignorant outsider Korg")
	var stone_dug := stone_mine.extract_one(world, "Oog")
	_assert(stone_dug == "stone" and stone_mine.remaining == 5, "Stone extraction failed")
	_assert("Oog" in "\n".join(stone_mine.get_history_entries(20)), "Mine history must record miner actor")

	var shelter := world.queue_building("tent_shelter")
	_assert(shelter != null, "Failed to queue Primitive Shelter")
	while not shelter.has_all_materials():
		shelter.deliver_material(shelter.needs_material())
	shelter.add_work(105.0)
	world.complete_building(shelter)
	await process_frame
	_assert(world.npcs.size() == 7, "Expected 7th villager to join after Primitive Shelter completed (got %d)" % world.npcs.size())
	_assert(world.bed_slots.size() >= 2, "Expected camp bedrolls after completing Primitive Shelter")

	main.queue_free()
	await process_frame
	print("[OK] Multi-pair Dawn start, Fire invention, hearth shadow check, Stone mining, and shelter recruitment verified")


func _test_live_planet_and_drag() -> void:
	var main := MAIN_SCENE.instantiate()
	root.add_child(main)
	await process_frame
	await process_frame

	var world: ColonyWorld = main.world
	_assert(world != null and world.npcs.size() == 6, "Expected 6 starting primitives across 3 pairs")
	_assert(world.planet_terrain != null and world.planet_terrain.vertex_count > 3000, "PlanetTerrain mesh missing")

	var far_path := world.find_path(Vector3(0, PlanetTerrain.BASE_RADIUS, 0), Vector3(0, -PlanetTerrain.BASE_RADIUS, 0))
	var cross_pair_path := world.find_path(world.npcs[0].global_position, world.npcs[2].global_position)
	_assert(far_path.size() > 5 and cross_pair_path.size() > 5, "Expected global AStar3D path across planet faces & clearings")

	for npc in world.npcs:
		_assert(npc.current_action_name != "Idle" and npc.current_action_name != "Thinking...", "Primitive %s should start working: %s" % [npc.npc_name, npc.current_action_name])
		_assert(npc.global_basis.y.dot(npc.global_position.normalized()) > 0.95, "Primitive %s not aligned radially" % npc.npc_name)

	var dragged: NpcAgent = world.npcs[0]
	var base_r := dragged.global_position.length()
	dragged.begin_drag()
	dragged.update_drag_target(Vector3(-0.27, 0.94, -0.14) * PlanetTerrain.BASE_RADIUS, 0.1)
	_assert(dragged.is_dragged and dragged.global_position.length() > base_r + 1.0, "Radial drag lift failed")
	dragged.end_drag(world)
	var landed := false
	for _j in 85:
		await physics_frame
		if not dragged._is_falling_after_drag and dragged.is_on_floor():
			landed = true
			break
	_assert(not dragged.is_dragged and landed, "NPC failed to land radially on planet floor after drag")

	main.queue_free()
	await process_frame
	print("[OK] Enlarged PlanetTerrain, cross-clearing A*, radial Jolt drag-drop, and 6-primitive start verified")


func _test_planet_biomes_weather_and_flora_hydration() -> void:
	var main := MAIN_SCENE.instantiate()
	root.add_child(main)
	await process_frame
	await process_frame

	var world: ColonyWorld = main.world
	var terrain: PlanetTerrain = world.planet_terrain
	var weather: WeatherSystem = world.weather

	# 1. Enlarged hydrology grid & distinct water-driven biomes
	var cells := terrain.get_cells()
	_assert(cells.size() == 2400, "Expected 6 * 20 * 20 = 2400 cells, got %d" % cells.size())
	var seen_biomes: Dictionary = {}
	var dry_idx := -1
	for c in cells:
		var b_id := int(c.get("biome", -1))
		seen_biomes[b_id] = true
		if dry_idx == -1 and (b_id == PlanetTerrain.Biome.ARID_DESERT or b_id == PlanetTerrain.Biome.DRY_SAVANNA) and not bool(c["is_water"]):
			dry_idx = int(c["id"])
	_assert(seen_biomes.has(PlanetTerrain.Biome.OCEAN) and seen_biomes.has(PlanetTerrain.Biome.TEMPERATE_GRASS), "Missing core Ocean/Temperate biomes")
	_assert(seen_biomes.size() >= 4 and dry_idx != -1, "Expected >= 4 water-driven biomes including dry inland savanna/desert, got %s" % str(seen_biomes.keys()))

	# 2. Dynamic WeatherSystem rain hydration & sunlit evaporation
	var dry_dir: Vector3 = cells[dry_idx]["dir"]
	var m_before: float = float(cells[dry_idx]["moisture"])
	weather.force_storm_at(dry_dir, 0)
	var w_storm := weather.get_weather_at(dry_dir * PlanetTerrain.BASE_RADIUS)
	_assert(w_storm["kind"] == "Storm" and float(w_storm["rain_intensity"]) > 0.6, "Forced storm should report active Storm weather: %s" % str(w_storm))
	weather._apply_hydrology_tick(2.5, terrain, dry_dir)
	var m_rained: float = float(cells[dry_idx]["moisture"])
	var w_rained: float = float(cells[dry_idx]["wetness"])
	_assert(m_rained > m_before + 0.08 and w_rained > 0.25, "Storm rain failed to hydrate terrain cell (before=%.2f after=%.2f wet=%.2f)" % [m_before, m_rained, w_rained])

	weather.force_storm_at(-dry_dir, 0)
	weather._apply_hydrology_tick(6.0, terrain, dry_dir)
	var m_evap: float = float(cells[dry_idx]["moisture"])
	_assert(m_evap < m_rained, "Sunlight should gradually evaporate surface moisture when storm passes")

	# 3. Extended Tree & Bush hydration lifecycle: Thriving -> Parched -> Withered -> Dead Snag + Rain Revival
	var drought_tree := TreeEntity.new()
	world._props_root.add_child(drought_tree)
	var dry_pos := dry_dir * PlanetTerrain.BASE_RADIUS
	drought_tree.global_position = dry_pos
	drought_tree.setup_tree(999, "Oak", TreeEntity.Stage.MATURE, 0.5, 0.10, 1, world, 2.7)
	cells[dry_idx]["moisture"] = 0.04
	cells[dry_idx]["water_access"] = 0.04
	weather.force_storm_at(-dry_dir, 0)
	for _k in 24:
		drought_tree.step_ecology(1.5, world, 1.0)
	_assert(drought_tree.hydration_state == TreeEntity.HydrationState.DEAD_SNAG, "Oak on arid dry ground should transition to DEAD_SNAG, got %d (hyd=%.1f)" % [drought_tree.hydration_state, drought_tree.hydration])
	_assert(drought_tree.is_harvestable(null) and drought_tree.get_wood_yield() == 1, "DEAD_SNAG must remain choppable for 1 dry log")
	var dt_hist := "\n".join(drought_tree.get_history_entries(10))
	_assert("Parched" in dt_hist and "Dried up" in dt_hist, "Tree history must log drought progression: %s" % dt_hist)

	# Rain revival before death on a Parched Bush
	var camp_bush: BushEntity = world.bushes[0]
	camp_bush.hydration = 28.0
	camp_bush.step_ecology(0.5, 1.0, world)
	_assert(camp_bush.hydration_state == BushEntity.HydrationState.PARCHED, "Low-hydration bush should enter PARCHED")
	weather.force_storm_at(camp_bush.global_position.normalized(), 0)
	for _k2 in 12:
		camp_bush.step_ecology(1.0, 1.0, world)
	_assert(camp_bush.hydration_state == BushEntity.HydrationState.THRIVING, "Rain should revive PARCHED bush back to THRIVING (hyd=%.1f)" % camp_bush.hydration)
	_assert("Revived by rain" in "\n".join(camp_bush.get_history_entries(10)), "Bush history should record rain revival")
	_assert(not str(camp_bush.get_inspect_data()["subtitle"]).is_empty() and not str(drought_tree.get_inspect_data()["subtitle"]).is_empty(), "Flora inspect data missing biome/hydration subtitle")

	main.queue_free()
	await process_frame
	print("[OK] Enlarged planet biomes, dynamic rain/evaporation weather, & flora drought/revival verified")


func _test_tribes_relationships_weapons_and_stealing() -> void:
	var main := MAIN_SCENE.instantiate()
	root.add_child(main)
	await process_frame
	await process_frame

	var world: ColonyWorld = main.world
	var oog: NpcAgent = world.npcs[0]
	var ada: NpcAgent = world.npcs[1]
	var korg: NpcAgent = world.npcs[2]
	var nara: NpcAgent = world.npcs[3]

	# 1. Proximity bonding organically increases pair relationship without hardcoded tribes
	for _i in 6:
		oog._rel_tick_acc = 0.5
		oog._tick_lifecycle_and_bonds(0.05)
	_assert(oog.get_relationship(ada) >= 2.0, "Proximity should build relationship with nearby companion")
	_assert(is_zero_approx(oog.get_relationship(korg)), "Distant stranger should remain neutral (0.0)")

	# 2. Weapon crafting progression (Wood Club -> Stone Axe -> Iron Axe)
	var craft := ColonyActions.CraftWeaponAction.new()
	_assert(craft.check_procedural_precondition(oog, world), "Primitive should be able to craft wood club")
	craft.perform(oog, world, 3.0)
	_assert(oog.weapon_kind == "wood_club" and oog.get_combat_power() > 1.5, "Expected wood_club weapon equipped")
	korg.learn_tech("fire_making")
	korg.learn_tech("stone_tools")
	craft.perform(korg, world, 3.0)
	_assert(korg.weapon_kind == "stone_axe" and korg.get_combat_power() > oog.get_combat_power(), "Stone axe should overpower wood club")

	# 3. Reproduction between bonded pair spawns child villager with strong kinship bonds
	oog.modify_relationship(ada, 65.0)
	ada.modify_relationship(oog, 65.0)
	oog.repro_cooldown = 0.0
	ada.repro_cooldown = 0.0
	oog.hunger = 80.0; ada.hunger = 80.0
	oog.energy = 80.0; ada.energy = 80.0
	var repro := ColonyActions.ReproduceAction.new()
	_assert(repro.on_start(oog, world), "Bonded healthy pair should start ReproduceAction")
	repro.perform(oog, world, 3.0)
	await process_frame
	_assert(world.npcs.size() == 7, "Reproduction should spawn 7th child villager (got %d)" % world.npcs.size())
	var child: NpcAgent = world.npcs[6]
	_assert(child.is_child and child.get_relationship(oog) >= 50.0 and child.get_relationship(ada) >= 50.0, "Child should bond with both parents")
	_assert(world.lineage_records.size() >= 7 and child.generation == 1, "Expected child generation=1 in lineage_records (size=%d)" % world.lineage_records.size())
	var oog_rec: Dictionary = world.lineage_records[oog.person_id]
	var ada_rec: Dictionary = world.lineage_records[ada.person_id]
	_assert((oog_rec["child_ids"] as Array).has(child.person_id) and (ada_rec["child_ids"] as Array).has(child.person_id), "Both parents must record child in lineage_records")
	_assert((oog_rec["partner_ids"] as Array).has(ada.person_id) and (ada_rec["partner_ids"] as Array).has(oog.person_id), "Co-parents must link in partner_ids")
	main.hud.set_drawer_open("bonds")
	main.hud.set_bonds_view_mode("family")
	await process_frame
	var ftv: Node = main.hud.find_child("FamilyTreeView", true, false)
	_assert(ftv != null and ftv.visible, "Expected visible FamilyTreeView when Family mode active")
	if ftv != null:
		var tree_lay: Dictionary = ftv.call("get_tree_layout")
		_assert((tree_lay["nodes"] as Array).size() >= 7, "FamilyTreeView should plot all lineage nodes")
		_assert((tree_lay["partner_lines"] as Array).size() >= 1 and (tree_lay["descent_lines"] as Array).size() >= 1, "FamilyTreeView must plot partner union & descent brackets")

	# 4. Emergent scarcity-driven stealing: target low-relationship outsider, never close companion
	for b in world.bushes:
		b.berries_count = 0
		b.regrow_progress = 0.0
		b._sync_berry_visuals()
	world.food_stock = 0
	oog.personal_food = 0
	oog.hunger = 25.0
	ada.personal_food = 2
	korg.personal_food = 2
	nara.personal_food = 1

	var chosen_target: Node = ColonyActions.StealResourceAction.find_steal_target(oog, world)
	_assert(chosen_target != null and chosen_target != ada, "Scarcity stealing must target low-relationship outsider, never bonded companion Ada!")

	# Armed Korg (stone_axe) + friend Nara nearby should repel weaker Oog (wood_club)
	korg.modify_relationship(nara, 60.0)
	nara.modify_relationship(korg, 60.0)
	var repelled := not ColonyActions.StealResourceAction.resolve_steal_encounter(oog, korg, world)
	_assert(repelled, "Armed defender with friend should repel weaker thief")
	_assert(korg.get_relationship(oog) < -30.0 and nara.get_relationship(oog) < -15.0, "Victim & nearby friend must lose relationship toward thief")

	# Better-armed thief (iron_axe) succeeds when confronting weaker unarmed victim
	oog.learn_tech("metallurgy")
	oog.equip_weapon("iron_axe")
	nara.equip_weapon("")
	var stole_ok := ColonyActions.StealResourceAction.resolve_steal_encounter(oog, nara, world)
	_assert(stole_ok and nara.personal_food == 0 and oog.hunger > 60.0, "Armed thief should successfully steal food from unarmed outsider")

	# Character history captures lifecycle, weapons, family, & theft events
	var oog_hist := "\n".join(oog.get_history_entries(20))
	var child_hist := "\n".join(child.get_history_entries(20))
	_assert("Born to Oog & Ada" in child_hist, "Child history missing birth record: %s" % child_hist)
	_assert("Equipped" in oog_hist and "Raised child with Ada" in oog_hist and "Stole food from Nara" in oog_hist, "Oog history missing key events: %s" % oog_hist)

	main.queue_free()
	await process_frame
	print("[OK] Emergent bonding, weapon crafting, reproduction, & scarcity stealing/defense verified")


func _test_local_knowledge_research_and_teaching() -> void:
	var main := MAIN_SCENE.instantiate()
	root.add_child(main)
	await process_frame
	await process_frame

	var world: ColonyWorld = main.world
	var oog: NpcAgent = world.npcs[0]
	var ada: NpcAgent = world.npcs[1]
	var korg: NpcAgent = world.npcs[2]
	var nara: NpcAgent = world.npcs[3]

	# 1. Strict local knowledge isolation
	for npc in world.npcs:
		_assert(npc.knowledge.unlocked.is_empty(), "%s must start in Dawn Era with 0 techs" % npc.npc_name)
	oog.learn_tech("fire_making")
	_assert(oog.knows_tech("fire_making") and not ada.knows_tech("fire_making") and not korg.knows_tech("fire_making"), "Tech unlock leaked across villagers")
	_assert(world.count_npcs_knowing("fire_making") == 1, "Expected count_npcs_knowing('fire_making') == 1")

	# 2. Physical object/item study via ResearchTechAction unlocks stone_tools at a real MineNode and records dual history
	var stone_mine: MineNode = null
	for mn in world.mine_nodes:
		if mn.kind == MineNode.Kind.STONE:
			stone_mine = mn
			break
	_assert(stone_mine != null, "Expected Stone MineNode on planet")
	var study_act := ColonyActions.ResearchTechAction.new()
	_assert(study_act.on_start(oog, world), "Oog should start ResearchTechAction targeting Stone MineNode for stone_tools")
	_assert(study_act._study_obj != null and study_act._study_obj is MineNode and study_act._study_obj.kind == MineNode.Kind.STONE, "Expected Stone Knapping study target to be Stone MineNode")
	var studied_target: MineNode = study_act._study_obj as MineNode
	for _s in 4:
		study_act.on_start(oog, world)
		study_act.perform(oog, world, 4.0)
	_assert(oog.knows_tech("stone_tools"), "ResearchTechAction failed to unlock stone_tools after studying quarry")
	_assert(studied_target.is_minable_by(oog) and not studied_target.is_minable_by(korg), "Stone mining must be gated per-human knowledge")
	var stone_hist := "\n".join(studied_target.get_history_entries(10))
	var oog_hist := "\n".join(oog.get_history_entries(10))
	_assert("Studied by Oog" in stone_hist, "Mine history missing study record: %s" % stone_hist)
	_assert("discovered Stone Knapping" in oog_hist, "Oog history missing discovery entry: %s" % oog_hist)

	# 3. Friend gift teaching (high relationship >= 28.0 -> free transfer)
	oog.modify_relationship(ada, 40.0)
	ada.modify_relationship(oog, 40.0)
	var gift_opp := ColonyActions.TeachKnowledgeAction.find_student_opportunity(oog, world)
	_assert(gift_opp.get("student", null) == ada and gift_opp.get("mode", "") == "gift", "Expected Oog to gift knowledge to bonded friend Ada: %s" % str(gift_opp))
	ColonyActions.TeachKnowledgeAction.resolve_knowledge_transfer(oog, ada, str(gift_opp["tech_id"]), "gift", world)
	_assert(ada.knows_tech(str(gift_opp["tech_id"])), "Gift teaching failed to unlock tech on Ada")
	_assert("Taught" in "\n".join(oog.get_history_entries(10)) and "Learned" in "\n".join(ada.get_history_entries(10)), "Gift teaching missing history entries")

	# 4. Neutral stranger food trade (-25 <= rel < 28, student pays 1 personal_food) & rival refusal (rel < -25)
	ada.learn_tech("fire_making")
	ada.learn_tech("stone_tools")
	oog.modify_relationship(korg, -oog.get_relationship(korg))
	korg.modify_relationship(oog, -korg.get_relationship(oog))
	korg.global_position = oog.global_position
	korg.personal_food = 2
	oog.personal_food = 0
	oog.hunger = 80.0
	var trade_opp := ColonyActions.TeachKnowledgeAction.find_student_opportunity(oog, world)
	_assert(trade_opp.get("student", null) == korg and trade_opp.get("mode", "") == "trade", "Expected neutral nearby Korg with food to be offered trade: %s" % str(trade_opp))
	var trade_ok := ColonyActions.TeachKnowledgeAction.resolve_knowledge_transfer(oog, korg, "fire_making", "trade", world)
	_assert(trade_ok and korg.knows_tech("fire_making") and korg.personal_food == 1 and oog.personal_food == 1, "Trade teaching should grant Fire Making in exchange for 1 food")

	# Hostile rival cannot be offered or taught knowledge
	korg.learn_tech("stone_tools")
	oog.modify_relationship(nara, -45.0 - oog.get_relationship(nara))
	nara.modify_relationship(oog, -45.0 - nara.get_relationship(oog))
	nara.global_position = oog.global_position
	nara.personal_food = 3
	var rival_opp := ColonyActions.TeachKnowledgeAction.find_student_opportunity(oog, world)
	_assert(rival_opp.is_empty() and not nara.knows_tech("fire_making"), "Rival (rel < -25) must be refused knowledge transfer: %s" % str(rival_opp))

	main.queue_free()
	await process_frame
	print("[OK] Local per-human knowledge, physical object research, and gift/trade/rival teaching verified")


func _test_mortality_cairns_and_lost_knowledge() -> void:
	var main := MAIN_SCENE.instantiate()
	root.add_child(main)
	await process_frame
	await process_frame

	var world: ColonyWorld = main.world
	var oog: NpcAgent = world.npcs[0]
	var ada: NpcAgent = world.npcs[1]
	var tuka: NpcAgent = world.npcs[4]

	oog.learn_tech("fire_making")
	oog.learn_tech("stone_tools")
	oog.modify_relationship(ada, 65.0)
	ada.modify_relationship(oog, 65.0)
	_assert(world.count_npcs_knowing("stone_tools") == 1, "Oog should be sole knower of stone_tools")

	var oog_pid: int = oog.person_id
	main.interaction.select_entity(oog)
	await process_frame

	# Starvation -> lethal HP loss -> Cairn spawn -> lost unshared knowledge -> companion grief
	oog.hunger = 0.0
	oog.health = 6.0
	for _k in 6:
		oog._tick_needs(0.4)
		if oog.is_dead:
			break
	_assert(oog.is_dead, "Oog should mark is_dead upon fatal starvation")
	await process_frame
	_assert(not is_instance_valid(oog) and world.npcs.size() == 5, "Dead NPC should be freed and removed from world.npcs (pop=%d)" % world.npcs.size())
	_assert(world.cairns.size() == 1, "Expected 1 Memorial Cairn spawned on death")
	_assert(world.count_npcs_knowing("stone_tools") == 0, "Unshared Stone Knapping knowledge should be lost when sole knower dies")
	_assert("Mourned Oog" in "\n".join(ada.get_history_entries(10)), "Bonded companion Ada missing mourning entry")

	var cairn: CairnEntity = world.cairns[0]
	var cd := cairn.get_inspect_data()
	_assert("Oog's Cairn" in str(cd["title"]) and "Died of starvation" in "\n".join(cd["history"]), "Cairn should preserve Oog's history & cause of death")
	_assert(main.interaction.selected_entity == cairn, "Selected entity should transition cleanly to deceased villager's Memorial Cairn")
	_assert(not bool((world.lineage_records[oog_pid] as Dictionary)["alive"]) and world.get_person_entity(oog_pid) == cairn, "Deceased person lineage record must stay linked to Cairn")

	# Old-age mortality on living elder Tuka
	tuka.age_days = tuka.max_lifespan_days - 0.02
	tuka._tick_lifecycle_and_bonds(0.25)
	_assert(tuka.is_dead, "Elder exceeding max_lifespan_days should mark is_dead")
	await process_frame
	_assert(not is_instance_valid(tuka) and world.cairns.size() == 2, "Elder should die of old age and spawn 2nd cairn")
	_assert("old age" in "\n".join(world.cairns[1].get_history_entries(10)), "Elder cairn missing old age death cause")

	# Natural old-age tree & bush decomposition enriches soil fertility
	var old_tree: TreeEntity = world.trees[0]
	var tree_cid: int = world.planet_terrain.get_cell_index(old_tree.global_position)
	var cells := world.planet_terrain.get_cells()
	cells[tree_cid]["fertility"] = 0.40
	old_tree.stage = TreeEntity.Stage.ANCIENT
	old_tree.hydration_state = TreeEntity.HydrationState.THRIVING
	old_tree.hydration = 80.0
	old_tree.age_days = 110.2
	old_tree.step_ecology(0.5, world, 1.0)
	_assert(old_tree.stage == TreeEntity.Stage.STUMP, "Ancient tree >= 110 days should fall into decaying Stump")
	old_tree.stump_decay = 0.1
	old_tree.step_ecology(0.5, world, 1.0)
	_assert(float(cells[tree_cid]["fertility"]) > 0.42, "Decayed tree stump must enrich soil fertility")

	main.queue_free()
	await process_frame
	print("[OK] Mortality (starvation, old age, flora senescence), Memorial Cairns, grief, & lost knowledge verified")


func _test_emergent_migration() -> void:
	var main := MAIN_SCENE.instantiate()
	root.add_child(main)
	await process_frame
	await process_frame

	var world: ColonyWorld = main.world
	var korg: NpcAgent = world.npcs[2]
	var nara: NpcAgent = world.npcs[3]
	korg.modify_relationship(nara, 65.0)
	nara.modify_relationship(korg, 65.0)

	var orig_home: Vector3 = korg.home_pos
	_assert(world.find_better_homeland(korg).is_empty(), "Healthy Clearing 1 should not trigger migration")

	# Degrade Clearing 1 via severe drought & wither local bushes -> score drops < 0.42
	var c1_idx := world.planet_terrain.get_cell_index(orig_home)
	var cells := world.planet_terrain.get_cells()
	cells[c1_idx]["moisture"] = 0.08
	cells[c1_idx]["water_access"] = 0.08
	cells[c1_idx]["fertility"] = 0.12
	for b in world.bushes:
		if is_instance_valid(b) and b.global_position.distance_to(orig_home) <= 15.0:
			b.hydration_state = BushEntity.HydrationState.WITHERED
	for t in world.trees:
		if is_instance_valid(t) and t.global_position.distance_to(orig_home) <= 16.0:
			t.hydration_state = TreeEntity.HydrationState.DEAD_SNAG

	var best_land := world.find_better_homeland(korg)
	_assert(not best_land.is_empty() and korg.needs_migration(), "Degraded drought clearing must trigger emergent migration search")

	var mig_act := ColonyActions.MigrateToBetterLandAction.new()
	_assert(mig_act.on_start(korg, world), "Korg should start MigrateToBetterLandAction")
	mig_act.perform(korg, world, 1.5)
	_assert(korg.home_pos.distance_to(orig_home) > 10.0, "Korg home_pos failed to relocate to fertile land")
	_assert("Migrated to" in "\n".join(korg.get_history_entries(10)), "Korg history missing migration entry")

	# Bonded partner Nara evaluates companion relocation organically (zero hardcoded tribes)
	var nara_dest := world.find_better_homeland(nara)
	_assert(not nara_dest.is_empty() and nara_dest["pos"].distance_to(korg.home_pos) < 1.5, "Bonded companion Nara should follow toward Korg's better homeland")

	main.queue_free()
	await process_frame
	print("[OK] Emergent drought migration & bonded companion relocation verified")


func _test_emergent_farming() -> void:
	var main := MAIN_SCENE.instantiate()
	root.add_child(main)
	await process_frame
	await process_frame

	var world: ColonyWorld = main.world
	var oog: NpcAgent = world.npcs[0]
	var ada: NpcAgent = world.npcs[1]

	var till := ColonyActions.TillFarmPlotAction.new()
	_assert(not till.check_procedural_precondition(oog, world), "TillFarmPlotAction must be locked before Farming tech")

	oog.learn_tech("fire_making")
	oog.learn_tech("stone_tools")
	oog.learn_tech("silviculture")
	oog.learn_tech("agriculture")
	_assert(not ada.knows_tech("agriculture"), "Farming tech must remain local to Oog until taught")
	_assert(till.on_start(oog, world), "Knowledgeable Oog should start TillFarmPlotAction")
	till.perform(oog, world, 3.0)
	_assert(world.farm_plots.size() == 1, "Expected 1 tilled & sowed FarmPlotEntity")

	var fp: FarmPlotEntity = world.farm_plots[0]
	_assert(fp.state == FarmPlotEntity.PlotState.SEEDED, "Expected FarmPlotEntity to start SEEDED after tilling")

	# Drought wilts crop; tending/watering revives & ripens it for harvest
	fp.hydration = 10.0
	var fp_idx := world.planet_terrain.get_cell_index(fp.global_position)
	var cells := world.planet_terrain.get_cells()
	var prev_m := float(cells[fp_idx]["moisture"])
	var prev_w := float(cells[fp_idx]["water_access"])
	cells[fp_idx]["moisture"] = 0.05
	cells[fp_idx]["water_access"] = 0.05
	fp.step_ecology(0.5, world, 1.0)
	_assert(fp.state == FarmPlotEntity.PlotState.WILTED, "Dry crop should transition to WILTED")
	cells[fp_idx]["moisture"] = prev_m
	cells[fp_idx]["water_access"] = prev_w

	var tend := ColonyActions.TendFarmPlotAction.new()
	_assert(tend.on_start(oog, world), "Oog should tend wilted crop")
	tend.perform(oog, world, 2.5)
	_assert(fp.hydration >= 45.0 and fp.state == FarmPlotEntity.PlotState.SPROUTING, "Watering should revive wilted plot")

	for _g in 14:
		fp.step_ecology(1.5, world, 1.2)
	_assert(fp.state == FarmPlotEntity.PlotState.RIPE, "Well-watered plot should ripen (got state=%d prog=%.2f hyd=%.1f)" % [fp.state, fp.growth_progress, fp.hydration])

	var harv := ColonyActions.HarvestFarmPlotAction.new()
	_assert(harv.on_start(oog, world), "Oog should start HarvestFarmPlotAction on ripe plot")
	harv.perform(oog, world, 2.5)
	_assert(fp.harvests_completed == 1 and oog.carried_item == "food" and oog.personal_food >= 1, "Harvest failed to yield food or increment counter")
	var fp_hist := "\n".join(fp.get_history_entries(10))
	_assert("Tilled by Oog" in fp_hist and "Harvested" in fp_hist, "FarmPlot history missing farmer trail: %s" % fp_hist)

	main.queue_free()
	await process_frame
	print("[OK] Emergent Farming tech gating, Till->Sow->Wilt->Tend->Harvest lifecycle, & FarmPlot history verified")


func _test_animal_ecosystem_relationships_and_hunting() -> void:
	var main := MAIN_SCENE.instantiate()
	root.add_child(main)
	await process_frame
	await process_frame

	var world: ColonyWorld = main.world
	_assert(world.animals.size() >= 6, "Expected >= 6 spawned animals across species, got %d" % world.animals.size())

	var deer_a: AnimalAgent = world.animals[0]
	var deer_b: AnimalAgent = world.animals[1]
	var rabbit: AnimalAgent = world.animals[2]
	var wolf: AnimalAgent = null
	for a in world.animals:
		if a.species == AnimalAgent.Species.WOLF:
			wolf = a
			break
	_assert(deer_a.species == AnimalAgent.Species.DEER and wolf != null, "Expected Deer and Wolf species")

	# Same-species proximity organically builds herd bonds (zero hardcoded packs)
	deer_b.global_position = deer_a.global_position
	for _i in 6:
		deer_a._rel_acc = 0.6
		deer_a._tick_animal_bonds(0.6)
	_assert(deer_a.get_relationship(deer_b) >= 2.0, "Proximity should build herd bond between same-species animals")

	# Wolf pack hunt against weak Rabbit -> prey killed, wolf feeds, animal history & carcass drop
	wolf.global_position = rabbit.global_position
	wolf.hunger = 40.0
	var hunted := wolf.resolve_hunt(rabbit, world)
	_assert(hunted and wolf.hunger > 75.0, "Predator Wolf should hunt weaker Rabbit")
	await process_frame
	_assert(not is_instance_valid(rabbit), "Killed prey Rabbit should be cleaned up cleanly")
	_assert("Hunted" in "\n".join(wolf.get_history_entries(10)), "Wolf history missing hunt chronicle")

	# Wildlife toggle on RelationshipGraphView
	var gv: RelationshipGraphView = main.hud.find_child("RelationshipGraphView", true, false) as RelationshipGraphView
	var fauna_btn := main.hud.find_child("FaunaToggleBtn", true, false) as Button
	_assert(gv != null and fauna_btn != null, "Expected RelationshipGraphView & FaunaToggleBtn")
	if gv != null:
		_assert(gv.get_node_layout().size() == world.npcs.size(), "Default graph should show humans only")
		gv.show_wildlife = true
		_assert(gv.get_node_layout().size() > world.npcs.size(), "Wildlife mode should include animal nodes")

	main.queue_free()
	await process_frame
	print("[OK] Deep animal ecosystem, organic bonds, predator-prey hunting, & wildlife graph verified")


func _test_aquatic_fish_and_shoreline_fishing() -> void:
	var main := MAIN_SCENE.instantiate()
	root.add_child(main)
	await process_frame
	await process_frame

	var world: ColonyWorld = main.world
	var oog: NpcAgent = world.npcs[0]
	var ada: NpcAgent = world.npcs[1]
	_assert(world.fish_schools.size() >= 3, "Expected coastal FishSchools, got %d" % world.fish_schools.size())

	var fs: FishSchool = world.fish_schools[0]
	var fd := fs.get_inspect_data()
	_assert("School" in str(fd["title"]) and fs.stock == 5, "Invalid FishSchool initial inspect data")

	var fish_act := ColonyActions.FishAtShoreAction.new()
	_assert(not fish_act.check_procedural_precondition(oog, world), "Fishing must be locked before Shoreline Fishing discovery")

	# Discovering Fire -> studying FishSchool locally unlocks fishing only for Oog
	oog.learn_tech("fire_making")
	oog.knowledge.active_tech_id = "fishing"
	var study := ColonyActions.ResearchTechAction.new()
	_assert(study.on_start(oog, world) and study._study_obj is FishSchool, "Expected Shoreline Fishing study to target a physical FishSchool")
	for _s in 3:
		study.on_start(oog, world)
		study.perform(oog, world, 4.0)
	_assert(oog.knows_tech("fishing") and not ada.knows_tech("fishing"), "Shoreline Fishing must stay local to researcher")

	_assert(fish_act.on_start(oog, world), "Knowledgeable Oog should start FishAtShoreAction")
	fish_act.perform(oog, world, 3.0)
	_assert(fs.stock == 4 and oog.carried_item == "food" and "Caught" in "\n".join(oog.get_history_entries(10)), "Shoreline fishing catch failed")
	_assert("Caught by Oog" in "\n".join(fs.get_history_entries(10)), "FishSchool history missing catch record")

	main.queue_free()
	await process_frame
	print("[OK] Aquatic FishSchools, physical fish study discovery, & shoreline fishing verified")


func _test_craftable_vehicles_and_water_navigation() -> void:
	var main := MAIN_SCENE.instantiate()
	root.add_child(main)
	await process_frame
	await process_frame

	var world: ColonyWorld = main.world
	var oog: NpcAgent = world.npcs[0]
	var ada: NpcAgent = world.npcs[1]
	var korg: NpcAgent = world.npcs[2]

	var craft_v := ColonyActions.CraftVehicleAction.new()
	_assert(not craft_v.check_procedural_precondition(oog, world), "Vehicle crafting must be locked before Carts & Rafts tech")

	oog.learn_tech("fire_making")
	oog.learn_tech("stone_tools")
	oog.learn_tech("timber_framing")
	oog.learn_tech("transport")
	world.wood_stock = 5
	_assert(craft_v.on_start(oog, world), "Knowledgeable Oog should start CraftVehicleAction")
	craft_v.perform(oog, world, 3.0)
	_assert(world.vehicles.size() == 1, "Expected 1 crafted VehicleEntity")

	var cart: VehicleEntity = world.vehicles[0]
	cart.load_cargo("wood", "Oog", world)
	cart.load_cargo("stone", "Oog", world)
	_assert(cart.cargo.size() == 2, "Cart bulk cargo failed")
	var prev_wood := world.wood_stock
	cart.unload_all_cargo(world, "Oog")
	_assert(world.wood_stock == prev_wood + 1 and world.stone_stock >= 1 and cart.cargo.is_empty(), "Cart bulk cargo unload failed")

	# Peaceful companion borrowing vs outsider theft relationship drop
	oog.modify_relationship(ada, 45.0)
	_assert(cart.can_use_peacefully(ada, world), "Bonded companion should borrow vehicle peacefully")
	_assert(not cart.can_use_peacefully(korg, world), "Non-bonded outsider should not have peaceful permission")
	cart.board(korg, world)
	_assert(oog.get_relationship(korg) <= -25.0 and "without consent" in "\n".join(cart.get_history_entries(10)), "Unauthorized vehicle use must reduce relationship & log history")
	cart.disembark(korg, world)

	# Outrigger Raft & aquatic water_astar path across connected sea basin
	var raft: VehicleEntity = world.craft_vehicle(VehicleEntity.VehicleKind.WOOD_RAFT, oog, Vector3(-0.46, 0.86, 0.22).normalized())
	_assert(raft.kind == VehicleEntity.VehicleKind.WOOD_RAFT, "Expected WOOD_RAFT vehicle")
	var start_pos: Vector3 = world.fish_schools[0].global_position
	var cells := world.planet_terrain.get_cells()
	var start_cid: int = world.planet_terrain.get_cell_index(start_pos)
	var visited: Dictionary = {start_cid: true}
	var q: Array[int] = [start_cid]
	var farthest_pos: Vector3 = start_pos
	while not q.is_empty() and visited.size() < 12:
		var cur: int = q.pop_front()
		for nid_v in cells[cur].get("orth_neighbors", []):
			var nid := int(nid_v)
			if not visited.has(nid) and bool(cells[nid]["is_water"]):
				visited[nid] = true
				q.append(nid)
				farthest_pos = (cells[nid]["dir"] as Vector3) * PlanetTerrain.WATER_RADIUS
	var w_path := world.find_water_path(start_pos, farthest_pos)
	_assert(w_path.size() >= 3, "Expected valid water AStar3D path across connected sea (size=%d)" % w_path.size())

	main.queue_free()
	await process_frame
	print("[OK] Craftable Vehicles (Carts & Rafts), bulk cargo, ownership fallout, & ocean A* verified")


func _test_graphics_fog_multimesh_and_culling() -> void:
	var main := MAIN_SCENE.instantiate()
	root.add_child(main)
	await process_frame
	await process_frame
	var world: ColonyWorld = main.world

	var fog_cfg: Variant = ProjectSettings.get_setting("shader_globals/fog_density")
	_assert(fog_cfg is Dictionary and float((fog_cfg as Dictionary).get("value", 0.0)) > 0.15, "Expected shader_globals/fog_density > 0.15")
	var fog_rs: Variant = RenderingServer.global_shader_parameter_get("fog_density")
	if fog_rs != null:
		_assert(float(fog_rs) > 0.15, "Expected live planetary fog_density uniform > 0.15, got %.3f" % float(fog_rs))

	var grass_mm: MultiMeshInstance3D = world._props_root.get_node_or_null("GrassBladesMultiMesh") as MultiMeshInstance3D
	_assert(grass_mm != null and grass_mm.multimesh != null, "Expected GrassBladesMultiMesh under _props_root")
	_assert(grass_mm.multimesh.instance_count >= 60, "Expected at least 60 instanced grass tufts, got %d" % grass_mm.multimesh.instance_count)
	_assert(grass_mm.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "Expected grass MultiMesh shadows disabled for WebGL2 perf")

	var pebble_mm: MultiMeshInstance3D = world._props_root.get_node_or_null("TerrainPebblesMultiMesh") as MultiMeshInstance3D
	_assert(pebble_mm != null and pebble_mm.multimesh != null, "Expected TerrainPebblesMultiMesh under _props_root")
	_assert(pebble_mm.multimesh.instance_count >= 20, "Expected at least 20 instanced terrain pebbles, got %d" % pebble_mm.multimesh.instance_count)

	world.weather.force_storm_at(Vector3.DOWN, 0)
	world.weather.update_camera_culling(Vector3(0.0, 40.0, 0.0))
	var storm_rain: CPUParticles3D = world.weather.storms[0]["rain"] as CPUParticles3D
	_assert(not storm_rain.emitting, "Expected far-hemisphere storm rain particles to be culled when camera faces north pole")

	world.weather.force_storm_at(Vector3.UP, 0)
	world.weather.update_camera_culling(Vector3(0.0, 40.0, 0.0))
	_assert(storm_rain.emitting, "Expected near-hemisphere storm rain particles to resume emitting when camera faces storm")

	world.lighting.update_camera_culling(Vector3(0.0, -40.0, 0.0))
	_assert(not world.lighting._campfire_visible, "Expected distant-hemisphere village campfire light visibility culled")
	world.lighting.update_camera_culling(Vector3(0.0, 40.0, 0.0))
	_assert(world.lighting._campfire_visible, "Expected near-hemisphere village campfire light visibility active")

	var phase_cfg: Variant = ProjectSettings.get_setting("shader_globals/weather_wind_phase")
	_assert(phase_cfg is Dictionary, "Expected shader_globals/weather_wind_phase registered")
	for _s in 600:
		world.weather.step(1.0, world.planet_terrain, Vector3.UP)
	var prev_phase: float = world.weather.wind_phase
	world.weather.step(0.5, world.planet_terrain, Vector3.UP)
	var delta_p: float = fposmod(world.weather.wind_phase - prev_phase, TAU * 400.0)
	_assert(delta_p > 0.3 and delta_p < 1.5, "Wind phase delta must remain bounded after long runs, got %.3f" % delta_p)

	main.queue_free()
	await process_frame
	print("[OK] Graphics Fidelity (Planetary Fog, MultiMesh Grass/Pebbles, Hemisphere Culling) verified")


func _test_procedural_world_generation() -> void:
	var cfg_script := preload("res://scripts/sim/world_gen_config.gd")
	var main := MAIN_SCENE.instantiate()
	root.add_child(main)
	await process_frame
	await process_frame

	# 1. Planet Size: Small (R=18.0, 1536 cells) vs Large (R=30.0, 3456 cells) + Halo/Camera scaling
	var cfg_small: RefCounted = cfg_script.new()
	cfg_small.world_seed = 42
	cfg_small.planet_size = cfg_script.PlanetSize.SMALL
	cfg_small.starting_humans = 4
	cfg_small.starting_animals = 3
	cfg_small.starting_trees = 26
	cfg_small.wetness = 0.05
	main.regenerate_world(cfg_small)
	await process_frame
	await process_frame

	var w1: ColonyWorld = main.world
	_assert(is_equal_approx(w1.get_planet_radius(), 18.0), "Expected Small planet radius 18.0, got %.1f" % w1.get_planet_radius())
	_assert(w1.planet_terrain.get_cells().size() == 1536, "Expected Small planet 1536 cells, got %d" % w1.planet_terrain.get_cells().size())
	_assert(is_equal_approx(main.rts_camera.planet_radius, 18.0), "Expected RtsCamera scaled to 18.0")
	_assert(w1.npcs.size() == 4, "Expected 4 starting humans, got %d" % w1.npcs.size())
	_assert(w1.animals.size() == 3, "Expected 3 starting animals, got %d" % w1.animals.size())
	_assert(w1.trees.size() == 26, "Expected 26 starting trees, got %d" % w1.trees.size())

	var arid_water := 0
	var arid_moist_sum := 0.0
	var arid_land := 0
	for c in w1.planet_terrain.get_cells():
		if bool(c["is_water"]):
			arid_water += 1
		else:
			arid_land += 1
			arid_moist_sum += float(c.get("moisture", 0.5))
	var arid_mean_m := arid_moist_sum / float(maxi(1, arid_land))

	# 2. Large Oceanic + 0 Animals + Early Village Era
	var cfg_wet: RefCounted = cfg_script.new()
	cfg_wet.world_seed = 42
	cfg_wet.planet_size = cfg_script.PlanetSize.LARGE
	cfg_wet.starting_humans = 2
	cfg_wet.starting_animals = 0
	cfg_wet.starting_trees = 12
	cfg_wet.wetness = 0.92
	cfg_wet.start_era = cfg_script.StartEra.EARLY_VILLAGE
	main.regenerate_world(cfg_wet)
	await process_frame
	await process_frame

	var w2: ColonyWorld = main.world
	_assert(is_equal_approx(w2.get_planet_radius(), 30.0), "Expected Large planet radius 30.0, got %.1f" % w2.get_planet_radius())
	_assert(w2.planet_terrain.get_cells().size() == 3456, "Expected Large planet 3456 cells, got %d" % w2.planet_terrain.get_cells().size())
	_assert(w2.npcs.size() == 2 and w2.animals.is_empty() and w2.trees.size() == 12, "Expected 2 humans, 0 animals, 12 trees")
	_assert(w2.lighting._atmos_mesh != null and absf(w2.lighting._atmos_mesh.radius - 34.5) < 0.1, "Atmosphere halo must scale with Large planet")
	_assert(w2.is_building_completed("hearth") and w2.is_building_completed("stockpile") and w2.is_building_completed("tent_shelter"), "Early Village era must pre-build Hearth, Stockpile & Shelter")
	_assert(w2.npcs[0].knows_tech("fire_making") and w2.npcs[0].knows_tech("stone_tools") and w2.npcs[0].knows_tech("silviculture"), "Early Village era must unlock initial starter techs")

	var wet_water := 0
	var wet_moist_sum := 0.0
	var wet_land := 0
	for c2 in w2.planet_terrain.get_cells():
		if bool(c2["is_water"]):
			wet_water += 1
		else:
			wet_land += 1
			wet_moist_sum += float(c2.get("moisture", 0.5))
	var wet_mean_m := wet_moist_sum / float(maxi(1, wet_land))
	_assert(float(wet_water) / 3456.0 > float(arid_water) / 1536.0 + 0.10, "Oceanic wetness must yield higher ocean fraction than Arid")
	_assert(wet_mean_m > arid_mean_m + 0.12, "Oceanic wetness must yield higher land moisture (%.2f vs %.2f)" % [wet_mean_m, arid_mean_m])

	# 3. Thriving Settlement Era
	var cfg_thrive: RefCounted = cfg_script.new()
	cfg_thrive.world_seed = 777
	cfg_thrive.starting_humans = 8
	cfg_thrive.wetness = 0.55
	cfg_thrive.start_era = cfg_script.StartEra.THRIVING_SETTLEMENT
	main.regenerate_world(cfg_thrive)
	await process_frame
	await process_frame

	var w3: ColonyWorld = main.world
	_assert(w3.npcs.size() == 8, "Expected 8 settlers in Thriving config, got %d" % w3.npcs.size())
	_assert(w3.is_building_completed("cottage") and w3.farm_plots.size() >= 1 and w3.vehicles.size() >= 1, "Thriving era must seed Cottage, FarmPlots, and Vehicle")
	_assert(w3.npcs[0].knows_tech("agriculture") and w3.npcs[0].knows_tech("fishing") and w3.npcs[0].knows_tech("transport"), "Thriving era must unlock Agriculture, Fishing, & Transport")

	main.queue_free()
	await process_frame
	print("[OK] Procedural World Generation (Planet Size, Wetness, Life Counts, & Starting Eras) verified")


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

	for _t in 2200:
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
		if float(p0.knowledge.progress.get("fire_making", 0.0)) > 0.0 or float(p1.knowledge.progress.get("fire_making", 0.0)) > 0.0 or p0.knows_tech("fire_making") or p1.knows_tech("fire_making"):
			earned_rp = true
		if p0_ate_berries and p1_rested_grass and p1_warmed_huddle and p1_chatted and earned_rp:
			break

	_assert(p0_ate_berries, "Primitive failed EatWildBerries (hunger=%.1f)" % p0.hunger)
	_assert(p1_rested_grass, "Primitive failed SleepOnGround (energy=%.1f)" % p1.energy)
	_assert(p1_warmed_huddle, "Primitive failed HuddleForWarmth (warmth=%.1f)" % p1.warmth)
	_assert(p1_chatted, "Primitive failed ChatWithNpc (social=%.1f)" % p1.social)
	_assert(earned_rp, "Primitives failed to invent toward Discover Fire (p0=%s/%s w=%.1f p1=%s/%s)" % [p0.current_goal_name, p0.current_action_name, p0.warmth, p1.current_goal_name, p1.current_action_name])

	# Phase B: Verify post-Fire & Stockpile forage->deliver->eat and chop->stoke->warm chains on curved planet
	p0.learn_tech("fire_making")
	p0.learn_tech("stone_tools")
	p1.learn_tech("fire_making")
	p1.learn_tech("stone_tools")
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
	world.campfire_fuel = 26.0
	p0.personal_food = 0; p1.personal_food = 0
	p0.set_carried_item(""); p1.set_carried_item("")
	p0.global_position = world.get_surface_point(p0.home_pos); p0.align_to_planet_up()
	p1.global_position = world.get_surface_point(p1.home_pos); p1.align_to_planet_up()
	p0.hunger = 32.0; p0.energy = 95.0; p0.warmth = 95.0; p0.social = 95.0; p0._abort_current_plan()
	p1.hunger = 95.0; p1.energy = 95.0; p1.warmth = 24.0; p1.social = 95.0; p1._abort_current_plan()

	var food_stored := false
	var fire_stoked := false
	var fed_from_stockpile := false
	var warmed_at_hearth := false
	for _t2 in 2200:
		await physics_frame
		await process_frame
		if world.food_stock >= 1:
			food_stored = true
		if world.campfire_fuel > 40.0:
			fire_stoked = true
		if p0.hunger >= 55.0:
			fed_from_stockpile = true
		if p1.warmth > 58.0:
			warmed_at_hearth = true
		if food_stored and fire_stoked and fed_from_stockpile and warmed_at_hearth:
			break

	_assert(food_stored and fed_from_stockpile, "Upgraded Forage->Deliver->Eat failed on planet (stored=%s fed=%s h=%.1f stock=%d act=%s)" % [str(food_stored), str(fed_from_stockpile), p0.hunger, world.food_stock, p0.current_action_name])
	_assert(fire_stoked and warmed_at_hearth, "Upgraded Chop->Stoke->Warm failed on planet (stoked=%s warmed=%s w=%.1f fuel=%.1f act=%s)" % [str(fire_stoked), str(warmed_at_hearth), p1.warmth, world.campfire_fuel, p1.current_action_name])

	main.queue_free()
	await process_frame
	print("[OK] Dawn-Era survival, Fire invention, & upgraded colony GOAP goals verified end-to-end")


func _test_mountains_caves_and_minecraft_digging() -> void:
	var main := preload("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	await process_frame
	if is_instance_valid(main.setup_modal):
		main.setup_modal.visible = false

	var world: ColonyWorld = main.world
	var pt: PlanetTerrain = world.planet_terrain
	_assert(pt != null, "PlanetTerrain missing in mountain/cave test")

	# 1. Dramatic mountains & snowy alpine peaks
	var max_elev: int = -99
	var snow_cells: int = 0
	for c in pt.get_cells():
		max_elev = maxi(max_elev, int(c["elev"]))
		if int(c.get("biome", -1)) == PlanetTerrain.Biome.SNOW_PEAK:
			snow_cells += 1
	_assert(max_elev >= 4, "Expected towering mountain peaks (elev >= 4), got max_elev=%d" % max_elev)
	_assert(snow_cells >= 2, "Expected Snowy Peak biome cells at mountain summits, got %d" % snow_cells)

	# 2. True volumetric underground caves & visible cave mouths
	_assert(pt.cave_voxel_count >= 25, "Expected >= 25 procedural underground cave voxels, got %d" % pt.cave_voxel_count)
	_assert(pt.cave_mouth_count >= 1, "Expected >= 1 visible mountainside cave mouth, got %d" % pt.cave_mouth_count)
	var overhang_found: bool = false
	for cid in pt.get_cells().size():
		var top_l: int = pt.get_highest_solid_layer(cid)
		for l in range(1, top_l):
			if pt.get_voxel(cid, l) == PlanetTerrain.Block.AIR:
				overhang_found = true
				break
		if overhang_found:
			break
	_assert(overhang_found, "Expected true volumetric overhang (Block.AIR underneath solid roof voxel)")

	# 3. Minecraft-style digging & bedrock protection
	var dig_cid: int = -1
	var dig_l: int = -1
	for c in pt.get_cells():
		if not bool(c["is_water"]) and int(c["elev"]) >= 3:
			dig_cid = int(c["id"])
			dig_l = pt.get_highest_solid_layer(dig_cid)
			break
	_assert(dig_cid != -1 and dig_l > 1, "Expected breakable mountain peak voxel")
	var prev_block: int = pt.get_voxel(dig_cid, dig_l)
	var dig_res: Dictionary = world.dig_terrain_voxel(dig_cid, dig_l)
	_assert(bool(dig_res.get("ok", false)), "dig_terrain_voxel failed on solid mountain block")
	_assert(pt.get_voxel(dig_cid, dig_l) == PlanetTerrain.Block.AIR, "Expected dug voxel to become Block.AIR (was %d)" % prev_block)
	_assert(pt.vertex_count > 3000, "Expected chunked PlanetTerrain vertex_count > 3000 after dig, got %d" % pt.vertex_count)

	var bedrock_res: Dictionary = world.dig_terrain_voxel(dig_cid, 0)
	_assert(not bool(bedrock_res.get("ok", false)) and str(bedrock_res.get("reason", "")) == "bedrock", "Expected Bedrock at layer 0 to refuse digging")
	_assert(pt.get_voxel(dig_cid, 0) == PlanetTerrain.Block.BEDROCK, "Expected layer 0 to stay BEDROCK")

	# 4. Dig Mode HUD toggle & pure-observer invariant
	var dig_btn: Button = main.hud.get_node_or_null("RootMargin/RootVBox/TopRow/LeftCol/StatusPanel/StatusRow/ViewGroup/DigToggleBtn")
	if dig_btn == null:
		for child in main.hud.find_children("DigToggleBtn", "Button", true, false):
			dig_btn = child as Button
			break
	_assert(dig_btn != null, "Expected DigToggleBtn inside ColonyHud")
	_assert(not ("_is_dragging" in main.interaction), "NpcInteraction must never reintroduce _is_dragging")
	if dig_btn != null:
		dig_btn.pressed.emit()
		await process_frame
		_assert(main.interaction.dig_mode == true, "Expected DigToggleBtn press to enable interaction.dig_mode")
		dig_btn.pressed.emit()
		await process_frame
		_assert(main.interaction.dig_mode == false, "Expected second DigToggleBtn press to disable interaction.dig_mode")

	# 5. Autonomous villager quarry target detection
	var p0: Node = world.npcs[0] if not world.npcs.is_empty() else null
	_assert(p0 != null and world.has_terrain_quarry_target(p0), "Expected villager to detect diggable mountain/ore quarry voxel")

	main.queue_free()
	await process_frame
	print("[OK] Dramatic mountains, snowy peaks, volumetric caves, bedrock, & Minecraft-style digging verified")


func _test_responsive_ui_viewports() -> void:
	var viewports := [
		Vector2i(1280, 720),
		Vector2i(1075, 496),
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
		dummy_world.record_world_event("dawn", "Six primitives awoke across three clearings")
		dummy_world.record_world_event("discovery", "Oog discovered Discover Fire", dummy_world.trees[0])
		dummy_world.record_world_event("conflict", "Wolf hunted Deer", dummy_world.trees[0])
		dummy_world.lineage_records = {
			1: {"id": 1, "name": "Oog", "generation": 0, "parent_ids": [], "partner_ids": [2], "child_ids": [3, 4], "alive": true, "is_child": false, "cause_of_death": "", "npc_ref": null, "cairn_ref": null},
			2: {"id": 2, "name": "Ada", "generation": 0, "parent_ids": [], "partner_ids": [1], "child_ids": [3, 4], "alive": true, "is_child": false, "cause_of_death": "", "npc_ref": null, "cairn_ref": null},
			3: {"id": 3, "name": "Bram", "generation": 1, "parent_ids": [1, 2], "partner_ids": [], "child_ids": [], "alive": true, "is_child": true, "cause_of_death": "", "npc_ref": null, "cairn_ref": null},
			4: {"id": 4, "name": "Kira", "generation": 1, "parent_ids": [1, 2], "partner_ids": [], "child_ids": [], "alive": true, "is_child": true, "cause_of_death": "", "npc_ref": null, "cairn_ref": null},
			5: {"id": 5, "name": "Korg", "generation": 0, "parent_ids": [], "partner_ids": [], "child_ids": [], "alive": true, "is_child": false, "cause_of_death": "", "npc_ref": null, "cairn_ref": null},
			6: {"id": 6, "name": "Nara", "generation": 0, "parent_ids": [], "partner_ids": [], "child_ids": [], "alive": true, "is_child": false, "cause_of_death": "", "npc_ref": null, "cairn_ref": null},
		}
		dummy_world.lineage_order = [1, 2, 3, 4, 5, 6]

		var hud := ColonyHud.new()
		hud.setup(dummy_world)
		svp.add_child(hud)
		await process_frame
		hud._reflow_layout()
		await process_frame

		hud.set_selected_entity(dummy_world.trees[0])
		await process_frame
		await process_frame
		_audit_ui_tree(hud, vp_size)

		hud.set_drawer_open("history")
		await process_frame
		_audit_ui_tree(hud, vp_size)

		hud.set_drawer_open("bonds")
		hud.set_bonds_view_mode("bonds")
		await process_frame
		_audit_ui_tree(hud, vp_size)

		hud.set_bonds_view_mode("family")
		await process_frame
		await process_frame
		_audit_ui_tree(hud, vp_size)

		hud.set_drawer_open("help")
		await process_frame
		_audit_ui_tree(hud, vp_size)

		var modal_script := preload("res://scripts/ui/world_setup_modal.gd")
		var modal: CanvasLayer = modal_script.new()
		svp.add_child(modal)
		modal.open_modal(false)
		await process_frame
		await process_frame
		_audit_control_bounds(modal, vp_size)

		svp.queue_free()
		await process_frame
	print("[OK] Observer UI & WorldSetupModal bounds audited across 1280x720, 1075x496, 465x828, and 360x640")


func _audit_control_bounds(root_node: Node, vp_size: Vector2i) -> void:
	var vp_rect := Rect2(Vector2.ZERO, Vector2(vp_size))
	var stack: Array[Node] = [root_node]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is Control:
			var c := n as Control
			if c.is_visible_in_tree():
				var gr := c.get_global_rect()
				if c is PanelContainer or c is BaseButton or c is Label:
					_assert(gr.position.x >= -BOUND_EPS, "%s x<0 at %s (%s)" % [c.name, str(vp_size), str(gr)])
					_assert(gr.position.y >= -BOUND_EPS, "%s y<0 at %s (%s)" % [c.name, str(vp_size), str(gr)])
					_assert(gr.end.x <= vp_rect.end.x + BOUND_EPS, "%s overflows right at %s (%s)" % [c.name, str(vp_size), str(gr)])
					_assert(gr.end.y <= vp_rect.end.y + BOUND_EPS, "%s overflows bottom at %s (%s)" % [c.name, str(vp_size), str(gr)])
				if c is BaseButton:
					_assert(gr.size.x >= 24.0 and gr.size.y >= 24.0, "Button %s too small at %s: %s" % [c.name, str(vp_size), str(gr.size)])
				if c is ScrollContainer:
					var sr := gr
					for sch in c.get_children():
						if sch is Control and (sch as Control).visible:
							var sc_ctrl := sch as Control
							_assert(sc_ctrl.get_combined_minimum_size().x <= sr.size.x + BOUND_EPS, "Scroll child %s min_w overflows %s at %s" % [sc_ctrl.name, c.name, str(vp_size)])
		for child in n.get_children():
			stack.push_back(child)


func _audit_ui_tree(hud: ColonyHud, vp_size: Vector2i) -> void:
	var status_panel: Control = hud.get_node_or_null("RootMargin/RootVBox/TopRow/LeftCol/StatusPanel")
	var inspector_panel: Control = hud.get_node_or_null("RootMargin/RootVBox/TopRow/InspectorPanel")
	_assert(status_panel != null and inspector_panel != null, "HUD panels missing at %s" % str(vp_size))
	if status_panel == null or inspector_panel == null:
		return

	_audit_control_bounds(hud, vp_size)

	if inspector_panel.visible:
		var sr := status_panel.get_global_rect().grow(-2.0)
		var ir := inspector_panel.get_global_rect().grow(-2.0)
		_assert(not sr.intersects(ir), "StatusPanel and InspectorPanel overlap at %s (%s vs %s)" % [str(vp_size), str(sr), str(ir)])
