# Architecture Overview

SimFish is structured as a minimal, self-contained Godot 4.7.2 (`GL Compatibility` / WebGL2 + `Jolt Physics`) project assembled cleanly from typed GDScript modules around an untouched spherical Cube-Sphere planet orbiting a 3D Sun.

## Directory Layout

- `scenes/main.tscn` — Root scene attaching `scripts/main.gd`.
- `scripts/main.gd` — Orchestrates `ColonyWorld`, `RtsCamera`, `NpcInteraction`, `ColonyHud`, simulation speed (`0x`, `1x`, `2x`), universal inspection/focus, spawning 3 distanced primitive pairs (`Oog & Ada`, `Korg & Nara`, `Tuka & Luma`) across 3 habitable clearings, plus handling organic child births (`_on_child_born_requested`) and shelter recruitment.
- `scripts/sim/`
  - `tech_tree.gd` (`TechTree`) — Instantiated per villager as `NpcAgent.knowledge`, tracking independent 7-tech progression (`fire_making`, `stone_tools`, `silviculture`, `timber_framing`, `deep_mining`, `hearth_baking`, `metallurgy`) with `study_object` hints starting in `"Dawn Era"` (`0.70x` bare-hands speed).
- `scripts/world/`
  - `planet_terrain.gd` — Watertight 6-face Cube-Sphere voxel planet (`FACE_RES = 14`, `BASE_RADIUS = 15.0`, `STEP_H = 0.55`, `WATER_RADIUS = 14.65`), 3 carved habitable grassy clearings (`SPAWN_CLEARING_DIRS`) connected by land bridges, global `AStar3D` cross-face navigation (`find_path`), per-cell soil `fertility`/`moisture` queries (`get_cell_info`), baked Voxel AO (`COLOR.a`), spherical ocean mesh (`cast_shadow = OFF`), and Jolt `create_trimesh_shape()` collider.
  - `inspectable_entity.gd` (`InspectableEntity`) — Base `Node3D` providing physics layer `16` raycast colliders (`inspect_owner` metadata), ground selection/hover shader rings, timestamped `record_history()` / `get_history_entries()` logs, and `get_inspect_data()`.
  - `tree_entity.gd` (`TreeEntity`) — Full ecological lifecycle (`SEED` -> `SAPLING` -> `MATURE` -> `ANCIENT` -> `STUMP` decay) with per-cell fertility/moisture growth and natural seed dispersal.
  - `bush_entity.gd` (`BushEntity`) — Ecological berry shrubs with discrete fruit count and soil-fertility regrowth.
  - `mine_node.gd` (`MineNode`) — Excavatable `STONE` (`stone_tools` required), `COPPER`, and `IRON` (`deep_mining` required) veins with deeper `COPPER` seam prospecting on granite exhaustion.
  - `building_entity.gd` (`BuildingEntity`) — Multi-stage buildings with scaffold/signpost phase (`UNDER_CONSTRUCTION`), material delivery (`wood`, `stone`, `ore`), hammer work progress, and completed visual roots.
  - `village_lighting.gd` — Floating-origin tilted orbit (`ORBIT_RADIUS = 96.0`) around a real 3D Sun (`SunBody` + `SunCorona` + `OrbitTrack`), global `day_count` + `get_timestamp_string()` clock, `sun_world_dir` global uniform, `4096x4096` `SHADOW_ORTHOGONAL` `SunKeyLight`, geometric terminator practicals, `18.2m` atmosphere halo, and `post_grade.gdshader`.
  - `colony_world.gd` — Initializes the untouched Dawn clearings (`food/wood/stone/ore = 0`, `campfire_fuel = 0`, zero prebuilt structures/bedrolls/lanterns), local clearing forests/berries/stone outcrops, geological mines, `6`-building `BUILDING_DEFS` catalog (queued exclusively by knowledgeable NPCs via `pick_next_npc_building_type(actor)`), per-human knowledge census helpers (`count_npcs_knowing`, `get_highest_era_name`, `find_study_object_for`), `child_born_requested` / `villager_spawn_requested` signals, and `MAX_POPULATION = 14`.
  - `vfx_factory.gd` — Radial `CPUParticles3D` bursts, hearth/chimney smoke, spherical `NightFireflies`, and contact shadows.
  - `physics_props.gd` — Jolt `RadialBody` (`RigidBody3D` with `gravity_scale = 0.0` + inward planet gravity) dropped logs, food, stone, and ore chunks.
  - `npc_interaction.gd` — Pure Observer Jolt raycast selection across Layer `2` (`NpcAgent`) and Layer `16` (`InspectableEntity`), hover highlight, and double-click camera focus (zero villager dragging or player world manipulation).
- `scripts/ai/`
  - `goap_goal.gd`, `goap_action.gd`, `goap_planner.gd`, `colony_actions.gd` — Forward Dijkstra GOAP planner and 27 actions covering Dawn-Era bare-hands survival (`EatWildBerriesAction`, `EatPocketFoodAction`, `SleepOnGroundAction`, `HuddleForWarmthAction`), physical item/object research (`ResearchTechAction`), emergent teaching/trade (`TeachKnowledgeAction`), social/group actions (`CraftWeaponAction`, `ReproduceAction`, `ShareFoodAction`, `StealResourceAction`), autonomous construction staking (`StakeBuildingAction`), and upgraded Fire/Stone/Timber/Iron work.
- `scripts/npc/npc_agent.gd` — Jolt `CharacterBody3D` colonist applying radial gravity, tangent surface locomotion, radial ledge jumping, needs decay, GOAP planning, local `knowledge: TechTree` (`knows_tech`, `learn_tech`, `get_teachable_tech_for`), organic `relationships` (`-100..+100`) with zero hardcoded tribe IDs, child/adult growth lifecycle, weapon equipping (`wood_club`, `stone_axe`, `iron_axe`), `personal_food` pockets, carried props, and `get_inspect_data()`.
- `scripts/camera/rts_camera.gd` — Planet-centered quaternion orbital camera (`Vector3.ZERO` pivot, zoom `21.5..78.0`).
- `scripts/ui/`
  - `kenney_theme_builder.gd`, `colony_hud.gd`, `relationship_graph_view.gd` — 100% Kenney RPG Observer UI (`CanvasLayer` `layer = 2`), 2-row compact `StatusPanel`, read-only 7-tech `TechPanel` drawer, interactive `RelationshipGraphPanel` (`RelationshipGraphView`), `HelpPanel`, and Universal `InspectorPanel` with scrollable Dwarf-Fortress object `HistoryScroll`.
- `tests/verify_sim.gd` — Automated headless verification suite.

## Physics Layers

| Layer | Purpose |
| :--- | :--- |
| `1` | Cube-Sphere `PlanetTerrain` trimesh ground (`StaticBody3D`) |
| `2` | Colonist `CharacterBody3D` hulls (targeted first by click raycasts) |
| `4` | Obstacle colliders on hearth, trees, buildings (`StaticBody3D`) |
| `8` | Temporary Jolt `RadialBody` (`RigidBody3D`) dropped wood, food, stone & ore chunks |
| `16` | Universal inspection hitboxes (`InspectableEntity`: Trees, Bushes, Mine Veins, Buildings) |
