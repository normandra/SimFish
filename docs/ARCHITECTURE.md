# Architecture Overview

SimFish is structured as a minimal, self-contained Godot 4.7.2 (`GL Compatibility` / WebGL2 + `Jolt Physics`) project assembled cleanly from typed GDScript modules around an untouched spherical Cube-Sphere planet orbiting a 3D Sun.

## Directory Layout

- `scenes/main.tscn` — Root scene attaching `scripts/main.gd`.
- `scripts/main.gd` — Orchestrates `ColonyWorld`, `RtsCamera`, `NpcInteraction`, `ColonyHud`, simulation speed (`0x`, `1x`, `2x`), universal inspection/focus, spawning 3 distanced primitive pairs (`Oog & Ada`, `Korg & Nara`, `Tuka & Luma`) across 3 habitable clearings, plus handling organic child births (`_on_child_born_requested`) and shelter recruitment.
- `scripts/sim/`
  - `tech_tree.gd` (`TechTree`) — Instantiated per villager as `NpcAgent.knowledge`, tracking independent 10-tech progression (`fire_making`, `stone_tools`, `fishing`, `silviculture`, `agriculture`, `timber_framing`, `transport`, `deep_mining`, `hearth_baking`, `metallurgy`) with `study_object` hints starting in `"Dawn Era"` (`0.70x` bare-hands speed).
- `scripts/world/`
  - `planet_terrain.gd` — Volumetric 6-face Cube-Sphere voxel planet (`FACE_RES = 20`, `BASE_RADIUS = 24.0`, `STEP_H = 0.62`, `WATER_RADIUS = 23.62`, `MIN_ELEV = -3 .. MAX_ELEV = +6`, `10` radial voxel strata per column across `2400` columns), ridged FBM mountain chains + procedural underground caverns & cliff cave mouths, `4x4` synthesized Kenney voxel atlas (`Snow`, `Cave Stone`, `Copper Ore`, `Iron Ore`, `Bedrock`), `24` fast-rebuildable `2x2` chunks with exposed tops, cave ceilings, & side walls, `O(1)` analytical cell/voxel lookup (`pick_voxel_from_hit`, `dig_voxel`), BFS hydrology, `7` dynamic biomes including `Snowy Peak`, cell-accurate ocean surface (dry caves/quarries), live `64x32` GPU `moisture_map`, `AStar3D` with `<= 2` steep mountain-pass support + incremental `_refresh_astar_cell()`, and Jolt per-chunk `create_trimesh_shape()` colliders.
  - `weather_system.gd` (`WeatherSystem`) — Drifting spherical storm fronts, darkened storm clouds, radial rain curtain `CPUParticles3D`, wind gust modulation (`weather_wind`), terrain rain hydration, and sunlight evaporation ticks.
  - `inspectable_entity.gd` (`InspectableEntity`) — Base `Node3D` providing physics layer `16` raycast colliders (`inspect_owner` metadata), ground selection/hover shader rings, timestamped `record_history()` / `get_history_entries()` logs, and `get_inspect_data()`.
  - `tree_entity.gd` (`TreeEntity`) — Ecological lifecycle (`SEED` -> `SAPLING` -> `MATURE` -> `ANCIENT` -> `STUMP` decay) paired with live hydration states (`THRIVING` -> `PARCHED` -> `WITHERED` -> `DEAD_SNAG`), species water demand, drought foliage transitions, rain revival, and biome-filtered seed dispersal.
  - `cairn_entity.gd` (`CairnEntity`) — Inspectable Memorial Cairns spawned when villagers die, preserving deceased characters' life chronicles and cause of death.
  - `farm_plot_entity.gd` (`FarmPlotEntity`) — Cultivated soil plots with `TILLED -> SEEDED -> SPROUTING -> RIPE -> WILTED` crop lifecycles driven by cell hydrology, rain, and farmer tending.
  - `bush_entity.gd` (`BushEntity`) — Ecological berry shrubs with discrete fruit count, live hydration/drought states (`THRIVING` -> `PARCHED` -> `WITHERED`), withered mortality/fertility enrichment, and moisture-scaled berry regrowth.
  - `fish_school.gd` (`FishSchool`) — Swimming aquatic shoals beneath `WATER_RADIUS` with sustainable `stock >= 1` regrowth and catch History.
  - `vehicle_entity.gd` (`VehicleEntity`) — Craftable `Hand Cart`s & `Outrigger Raft`s with bulk cargo slots, driver mounting, and companion borrowing / outsider theft rules.
  - `mine_node.gd` (`MineNode`) — Excavatable `STONE` (`stone_tools` required), `COPPER`, and `IRON` (`deep_mining` required) veins with deeper `COPPER` seam prospecting on granite exhaustion.
  - `building_entity.gd` (`BuildingEntity`) — Multi-stage buildings with scaffold/signpost phase (`UNDER_CONSTRUCTION`), material delivery (`wood`, `stone`, `ore`), hammer work progress, and completed visual roots.
  - `village_lighting.gd` — Floating-origin tilted orbit (`ORBIT_RADIUS = 136.0`) around a real 3D Sun (`SunBody` + `SunCorona` + `OrbitTrack`), global `day_count` + `get_timestamp_string()` clock, `sun_world_dir` global uniform, `4096x4096` `SHADOW_ORTHOGONAL` `SunKeyLight`, geometric terminator practicals, `27.6m` atmosphere halo, and `post_grade.gdshader`.
  - `colony_world.gd` — Initializes the untouched Dawn clearings (`food/wood/stone/ore = 0`, `campfire_fuel = 0`, zero prebuilt structures/bedrolls/lanterns), local clearing forests/berries/stone outcrops, geological mines, `6`-building `BUILDING_DEFS` catalog (queued exclusively by knowledgeable NPCs via `pick_next_npc_building_type(actor)`), per-human knowledge census helpers (`count_npcs_knowing`, `get_highest_era_name`, `find_study_object_for`), `child_born_requested` / `villager_spawn_requested` signals, and `MAX_POPULATION = 14`.
  - `vfx_factory.gd` — Radial `CPUParticles3D` bursts, hearth/chimney smoke, spherical `NightFireflies`, and contact shadows.
  - `physics_props.gd` — Jolt `RadialBody` (`RigidBody3D` with `gravity_scale = 0.0` + inward planet gravity) dropped logs, food, stone, and ore chunks.
  - `npc_interaction.gd` — Jolt raycast selection across Layer `2` (`NpcAgent` & `AnimalAgent`) and Layer `16` (`InspectableEntity`), hover highlight, double-click camera focus, plus optional Minecraft-style **Dig Mode** (`dig_mode`, Layer `1` terrain voxel picking, curved `ImmediateMesh` wireframe cursor, and block excavation via `dig_terrain_voxel`).
- `scripts/ai/`
  - `goap_goal.gd`, `goap_action.gd`, `goap_planner.gd`, `colony_actions.gd` — Forward Dijkstra GOAP planner and 34 actions covering Dawn-Era survival, object research (`ResearchTechAction`), gift/trade teaching (`TeachKnowledgeAction`), emergent homeland migration (`MigrateToBetterLandAction`), farming (`TillFarmPlotAction`, `TendFarmPlotAction`, `HarvestFarmPlotAction`), shoreline fishing (`FishAtShoreAction`), hunting (`HuntAnimalAction`), vehicle crafting (`CraftVehicleAction`), social/group conflict (`CraftWeaponAction`, `ReproduceAction`, `ShareFoodAction`, `StealResourceAction`), construction staking (`StakeBuildingAction`), and Fire/Stone/Timber/Iron work.
- `scripts/npc/`
  - `npc_agent.gd` — Jolt `CharacterBody3D` colonist applying radial gravity, tangent surface locomotion, radial ledge jumping, needs decay, GOAP planning, local `knowledge: TechTree` (`knows_tech`, `learn_tech`, `get_teachable_tech_for`), organic `relationships` (`-100..+100`) with zero hardcoded tribe IDs, child/adult growth lifecycle, weapon equipping (`wood_club`, `stone_axe`, `iron_axe`), `personal_food` pockets, carried props, mounted vehicles, and `get_inspect_data()`.
  - `animal_agent.gd` (`AnimalAgent`) — Radial `CharacterBody3D` wildlife (`Deer`, `Rabbit`, `Fox`, `Wolf`) with organic per-animal relationships, herds/packs, drinking, grazing, predator-prey hunting (`resolve_hunt`), mortality, and inspectable History.
- `scripts/camera/rts_camera.gd` — Planet-centered quaternion orbital camera (`Vector3.ZERO` pivot, zoom `31.5..112.0`).
- `scripts/ui/`
  - `kenney_theme_builder.gd`, `colony_hud.gd`, `relationship_graph_view.gd` — 100% Kenney RPG Observer UI (`CanvasLayer` `layer = 2`), 2-row compact `StatusPanel`, read-only 10-tech `TechPanel` drawer, interactive `RelationshipGraphPanel` (`RelationshipGraphView` with `Fauna` wildlife toggle), `HelpPanel`, and Universal `InspectorPanel` with scrollable Dwarf-Fortress object `HistoryScroll`.
- `tests/verify_sim.gd` — Automated headless verification suite.

## Physics Layers

| Layer | Purpose |
| :--- | :--- |
| `1` | Cube-Sphere `PlanetTerrain` trimesh ground (`StaticBody3D`) |
| `2` | Colonist `CharacterBody3D` hulls (targeted first by click raycasts) |
| `4` | Obstacle colliders on hearth, trees, buildings (`StaticBody3D`) |
| `8` | Temporary Jolt `RadialBody` (`RigidBody3D`) dropped wood, food, stone & ore chunks |
| `16` | Universal inspection hitboxes (`InspectableEntity`: Trees, Bushes, Mine Veins, Buildings) |
