# Architecture Overview

SimFish is structured as a minimal, self-contained Godot 4.7.2 (`GL Compatibility` / WebGL2 + `Jolt Physics`) project assembled cleanly from typed GDScript modules around a spherical Cube-Sphere planet.

## Directory Layout

- `scenes/main.tscn` — Root scene attaching `scripts/main.gd`.
- `scripts/main.gd` — Orchestrates `ColonyWorld`, `RtsCamera`, `NpcInteraction`, `ColonyHud`, simulation speed (`0x`, `1x`, `2x`), and colonist spawning on the planet's North Cap village.
- `scripts/world/`
  - `planet_terrain.gd` — Generates the seamless 6-face Cube-Sphere voxel planet (`FACE_RES = 12`, `BASE_RADIUS = 11.5`, `STEP_H = 0.55`, `WATER_RADIUS = 11.18`), global `AStar3D` cross-face navigation graph (`find_path`), 4-neighbor baked Voxel AO (`COLOR.a`), spherical animated ocean mesh, right-handed `get_surface_basis`, and Jolt `create_trimesh_shape()` collider.
  - `village_lighting.gd` — Drives the stylized cosmic sky (`stylized_sky.gdshader`), atmospheric halo (`planet_atmosphere.gdshader`), orbiting cloud tinting, 3-directional PBR light rig (`SunMoonKeyLight`, `CoolSkyFillLight`, `WarmBounceLight`), shadow-casting flickering campfire, glowing cottage windows/lanterns/forge embers, spherical night fireflies, and `post_grade.gdshader` canvas grading.
  - `colony_world.gd` — Builds the modular `fantasy-town-kit` cottages, Red Market Bakery, Green Village Forge, Village Hearth, harvestable trees & berry bushes, far-hemisphere planet scenery, 8 orbiting `OrbitingClouds`, and applies custom stylized shaders (`apply_stylized_materials`).
  - `vfx_factory.gd` — Creates radial-up `CPUParticles3D` bursts, `local_coords = true` chimney/hearth smoke, spherical `NightFireflies`, and ground contact shadows (`attach_contact_shadow`).
  - `physics_props.gd` — Spawns Jolt `RadialBody` (`RigidBody3D` with `gravity_scale = 0.0` and custom radial planet gravity toward the planet center) logs and food bundles.
  - `npc_interaction.gd` — Performs Jolt 3D raycasts for hover, click selection, double-click follow, and radial drag-and-drop across the curved planet surface.
- `scripts/ai/`
  - `goap_goal.gd` — Goal data model (`id`, `display_name`, `desired_state`, `priority`).
  - `goap_action.gd` — Base action lifecycle (`on_start`, `perform`, `on_abort`).
  - `goap_planner.gd` — Lowest-cost forward Dijkstra planner over symbolic world state dictionaries.
  - `colony_actions.gd` — Survival, chore, and profession actions adapted to radial/tangent planet movement.
- `scripts/npc/npc_agent.gd` — Jolt `CharacterBody3D` colonist applying radial gravity along `-up_dir`, tangent surface locomotion, radial ledge jumping, needs decay, GOAP planning, Kenney animations, carried props, and drag/drop physics.
- `scripts/camera/rts_camera.gd` — Quaternion globe RTS camera (`_target_rot` / `_curr_rot`) that glides cleanly around the sphere without gimbal lock.
- `scripts/ui/`
  - `kenney_theme_builder.gd` — Generates a 100% Kenney-textured Godot `Theme`.
  - `colony_hud.gd` — Minimalist responsive HUD and Character Inspector (`CanvasLayer` `layer = 2`).
- `shaders/` — Custom WebGL2-safe GLSL shaders:
  - `stylized_sky.gdshader` (`shader_type sky`)
  - `planet_atmosphere.gdshader`
  - `planet_water.gdshader`
  - `planet_voxel.gdshader`
  - `stylized_prop.gdshader`
  - `foliage_wind.gdshader`
  - `stylized_clouds.gdshader`
  - `post_grade.gdshader` (`shader_type canvas_item`)
  - `selection_ring.gdshader`
- `tests/verify_sim.gd` — Headless verification gate covering Jolt Physics, `PlanetTerrain` navigation & radial drag-drop, multi-step GOAP & profession chains, all 6 survival/chore goals end-to-end, and responsive UI invariants.

## Physics Layers

| Layer | Purpose |
| :--- | :--- |
| `1` | Cube-Sphere `PlanetTerrain` trimesh ground (`StaticBody3D`) |
| `2` | Colonist `CharacterBody3D` hulls (targeted by mouse raycasts) |
| `4` | Campfire, market bakery, trees, and bushes (`StaticBody3D`) |
| `8` | Temporary Jolt `RadialBody` (`RigidBody3D`) dropped logs & food props |
