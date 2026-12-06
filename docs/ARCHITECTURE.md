# Architecture Overview

SimFish is structured as a minimal, self-contained Godot 4.7.2 (`GL Compatibility` / WebGL2 + `Jolt Physics`) project assembled cleanly from typed GDScript modules around a spherical Cube-Sphere planet orbiting a 3D Sun.

## Directory Layout

- `scenes/main.tscn` — Root scene attaching `scripts/main.gd`.
- `scripts/main.gd` — Orchestrates `ColonyWorld`, `RtsCamera`, `NpcInteraction`, `ColonyHud`, simulation speed (`0x`, `1x`, `2x`), camera shadow-distance updates, and colonist spawning on the planet's North Cap village.
- `scripts/world/`
  - `planet_terrain.gd` — Generates the seamless 6-face Cube-Sphere voxel planet (`FACE_RES = 12`, `BASE_RADIUS = 11.5`, `STEP_H = 0.55`, `WATER_RADIUS = 11.18`), global `AStar3D` cross-face navigation graph (`find_path`), 4-neighbor baked Voxel AO (`COLOR.a`), spherical animated ocean mesh (`cast_shadow = OFF`), right-handed `get_surface_basis`, and Jolt `create_trimesh_shape()` collider.
  - `village_lighting.gd` — Simulates the planet's tilted orbit (`ORBIT_RADIUS = 85.0`) around a real 3D Sun (`SunBody` + `SunCorona` + `OrbitTrack`), updates global uniform `sun_world_dir`, aligns the `4096x4096` `SHADOW_ORTHOGONAL` `SunKeyLight`, drives practical village lights from true `VILLAGE_UP.dot(sun_dir)` terminator geometry, and attaches `post_grade.gdshader`.
  - `colony_world.gd` — Builds the modular `fantasy-town-kit` cottages, Red Market Bakery, Green Village Forge, Village Hearth, harvestable trees & berry bushes, far-hemisphere planet scenery, 8 non-shadow-casting `OrbitingClouds`, and applies custom stylized shaders (`apply_stylized_materials`).
  - `vfx_factory.gd` — Creates radial-up `CPUParticles3D` bursts, `local_coords = true` chimney/hearth smoke, spherical `NightFireflies`, and ground contact shadows (`attach_contact_shadow`).
  - `physics_props.gd` — Spawns Jolt `RadialBody` (`RigidBody3D` with `gravity_scale = 0.0` and custom radial planet gravity toward the planet center) logs and food bundles.
  - `npc_interaction.gd` — Performs Jolt 3D raycasts for hover, click selection, double-click follow, and radial drag-and-drop across the curved planet surface.
- `scripts/ai/`
  - `goap_goal.gd` — Goal data model (`id`, `display_name`, `desired_state`, `priority`).
  - `goap_action.gd` — Base action lifecycle (`on_start`, `perform`, `on_abort`).
  - `goap_planner.gd` — Lowest-cost forward Dijkstra planner over symbolic world state dictionaries.
  - `colony_actions.gd` — Survival, chore, and profession actions adapted to radial/tangent planet movement.
- `scripts/npc/npc_agent.gd` — Jolt `CharacterBody3D` colonist applying radial gravity along `-up_dir`, tangent surface locomotion, radial ledge jumping, needs decay, GOAP planning, Kenney animations, carried props, and drag/drop physics.
- `scripts/camera/rts_camera.gd` — Planet-centered quaternion orbital camera (`_target_rot` / `_curr_rot`, pivot at `Vector3.ZERO`) that zooms radially toward the planet center and orbits smoothly pole-to-pole without gimbal lock.
- `scripts/ui/`
  - `kenney_theme_builder.gd` — Generates a 100% Kenney-textured Godot `Theme`.
  - `colony_hud.gd` — Minimalist responsive HUD and Character Inspector (`CanvasLayer` `layer = 2`).
- `shaders/` — Custom WebGL2-safe GLSL shaders using `global uniform vec3 sun_world_dir`:
  - `stylized_sky.gdshader` (`shader_type sky`)
  - `sun_surface.gdshader`, `sun_corona.gdshader`, `orbit_track.gdshader`
  - `planet_atmosphere.gdshader`
  - `planet_water.gdshader`
  - `planet_voxel.gdshader`
  - `stylized_prop.gdshader`
  - `foliage_wind.gdshader`
  - `stylized_clouds.gdshader`
  - `post_grade.gdshader` (`shader_type canvas_item`)
  - `selection_ring.gdshader`
- `tests/verify_sim.gd` — Headless verification gate covering Jolt Physics, planet-centered zoom, 3D orbiting Sun, `4096px` orthogonal shadows, `PlanetTerrain` navigation & radial drag-drop, multi-step GOAP & profession chains, all 6 survival/chore goals end-to-end, and responsive UI invariants.

## Physics Layers

| Layer | Purpose |
| :--- | :--- |
| `1` | Cube-Sphere `PlanetTerrain` trimesh ground (`StaticBody3D`) |
| `2` | Colonist `CharacterBody3D` hulls (targeted by mouse raycasts) |
| `4` | Campfire, market bakery, trees, and bushes (`StaticBody3D`) |
| `8` | Temporary Jolt `RadialBody` (`RigidBody3D`) dropped logs & food props |
