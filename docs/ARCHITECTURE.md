# Architecture Overview

SimFish is structured as a minimal, self-contained Godot 4.7.2 (`GL Compatibility` / WebGL2 + `Jolt Physics`) project assembled cleanly from typed GDScript modules.

## Directory Layout

- `scenes/main.tscn` — Root scene attaching `scripts/main.gd`.
- `scripts/main.gd` — Orchestrates `ColonyWorld`, `RtsCamera`, `NpcInteraction`, `ColonyHud`, simulation speed (`0x`, `1x`, `2x`), and colonist spawning.
- `scripts/world/`
  - `voxel_terrain.gd` — Builds the `28×28` multi-elevation voxel diorama mesh, `AStar2D` navigation graph (`find_path`), 4-neighbor baked Voxel Ambient Occlusion, animated pond water, and a Jolt trimesh collider.
  - `voxel_gi_volume.gd` — Solves WebGL2-safe 3D Voxel Global Illumination (`28×14×28` volume packed into `392×28` slice-strip `ImageTexture`s for multi-bounce sky occlusion, sunlit ground color bleed, and campfire/lantern radiance).
  - `colony_world.gd` — Snaps stations, bedrolls/tents, elevated forest trees, berry knoll bushes, lanterns, rocks, and fences onto `VoxelTerrain`, bakes `VoxelGiVolume`, and applies GI shaders to props/colonists.
  - `day_night_lighting.gd` — Drives the `DirectionalLight3D` sun/moon cycle, `ProceduralSkyMaterial` + `ACES` `WorldEnvironment`, campfire flicker, dusk/night lanterns, and fireflies.
  - `vfx_factory.gd` — Creates Kenney-textured `CPUParticles3D` bundles and one-shot bursts.
  - `physics_props.gd` — Spawns Jolt `RigidBody3D` logs and food bundles on harvest.
  - `npc_interaction.gd` — Performs Jolt 3D raycasts for hover, click selection, double-click follow, and drag-and-drop relocation.
- `scripts/ai/`
  - `goap_goal.gd` — Goal data model (`id`, `display_name`, `desired_state`, `priority`).
  - `goap_action.gd` — Base action lifecycle (`on_start`, `perform`, `on_abort`).
  - `goap_planner.gd` — Lowest-cost forward Dijkstra planner over symbolic world state dictionaries.
  - `colony_actions.gd` — 9 concrete survival, chore, and social actions.
- `scripts/npc/npc_agent.gd` — Jolt `CharacterBody3D` colonist driving needs decay, GOAP planning, Kenney animations, carried props, and drag/drop physics.
- `scripts/camera/rts_camera.gd` — Smoothed orbital RTS camera rig.
- `scripts/ui/`
  - `kenney_theme_builder.gd` — Generates a 100% Kenney-textured Godot `Theme`.
  - `colony_hud.gd` — Minimalist responsive HUD and Character Inspector.
- `shaders/` — Custom WebGL2-safe GLSL spatial shaders (`voxel_terrain.gdshader`, `voxel_water.gdshader`, `foliage_wind.gdshader`, `gi_prop.gdshader`, `selection_ring.gdshader`).
- `tests/verify_sim.gd` — Headless verification gate covering Jolt Physics, GOAP chains, simulation stability, drag-drop, and responsive UI invariants.

## Physics Layers

| Layer | Purpose |
| :--- | :--- |
| `1` | Diorama meadow ground (`StaticBody3D`) |
| `2` | Colonist `CharacterBody3D` hulls (targeted by mouse raycasts) |
| `4` | Campfire, pantry, trees, and bushes (`StaticBody3D`) |
| `8` | Temporary Jolt `RigidBody3D` dropped logs & apples |
