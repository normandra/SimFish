# Architecture Overview (Rust + wgpu Engine)

SimFish is a custom **Rust + `wgpu` + `egui` + `glam`** 3D voxel solar-system engine designed for Native macOS (Metal) and WebAssembly (WebGL2/WebGPU) with zero external runtime asset dependencies.

## Module Layout

- `Cargo.toml` — Shared `rlib` + `cdylib` crate (`wgpu 24`, `winit 0.30`, `egui 0.31`, `egui-wgpu 0.31`, `egui-winit 0.31`, `glam 0.29`, `bytemuck`, plus `wasm-bindgen` + `web-sys` DOM touch bindings for `wasm32-unknown-unknown` and `image` for native PNG capture).
- `src/lib.rs` — Exports core modules and `#[wasm_bindgen(start)] pub fn start_wasm()`.
- `src/main.rs` — Native desktop entry point + `--screenshot-suite <dir>` headless Metal PNG capture runner.
- `src/app.rs` — Cross-platform `winit` `ApplicationHandler` (`SimAppState`), direct DOM `TouchEvent` bridge (`attach_dom_touch_bridge`), fresh geometric UI hit-testing (`layer_id_at`), click/tap entity selection, and fixed-clamp frame loop.
- `src/sim/`
  - `world_config.rs` — Procedural generator config (`seed`, `wetness`, `planet_scale`, `start_humans`, `start_animals`, `start_trees_density`, `StartEra`, `DetailLevel`).
  - `gravity.rs` — Inverse-square multi-body `compute_gravity_accel()` and `DynamicProp` physics debris.
  - `solar_system.rs` — `SolarSystem` managing 5 bodies (`Helios`, `Dune`, `Terra Minor`, `Ember`, `Rime`) via hierarchical symplectic Velocity-Verlet, entity picking, chronicle log, and orchestration of colonists, society, weather, flora, wildlife, and vehicles.
  - `tech.rs` — 10 per-colonist technologies with prerequisites, physical voxel inspection research, and zero global sharing.
  - `goap.rs` — Forward-Dijkstra GOAP planner producing multi-step goal chains.
  - `colonist.rs` — Planet-local colonists, Cube-Sphere geodesic surface A\* (`spherical_surface_path`), radial voxel ground snapping, autonomous quarrying/woodchopping/building, and face-to-face teaching.
  - `society.rs` — Emergent tribes, organic affinities (`-100..+100`), partner reproduction, weapon crafting, skirmishes, and mortality spawning permanent Memorial Cairns.
  - `weather.rs` & `flora.rs` — Spherical `StormFront`s, `24×12` spherical soil moisture grids, hydration lifecycles, bounded `.rem_euclid(TAU)` wind sway, farming `CropPlot`s, and drought migration.
  - `wildlife.rs` & `vehicles.rs` — Multi-species fauna (`Deer`, `Rabbit`, `Fox`, `Wolf`, `IceHare`, `DuneBeetle`), coastal `FishSchool`s, shoreline fishing, and `HandCart` / `OutriggerRaft` crafting, borrowing, and theft.
- `src/voxel/`
  - `block.rs`, `chunk.rs`, `volume.rs`, `mesher.rs` — Analytical + 2-level streaming voxel volume (`180m`-diameter Terra Minor at `0.28m` voxels), always-loaded `8×8×8` Macro-Chunks (`mesh_macro_chunk`), camera-streamed `16³` Fine Chunks (`ensure_chunk` / `evict_chunk`) with persistent `edits`, and Amanatides–Woo 3D DDA raycasting.
- `src/camera/`
  - `mod.rs` — Double-precision (`DVec3`, `DQuat`) `CameraController` (`PlanetOrbit`, colonist `Follow [F]`, and `FreeRoam6Dof`).
  - `touch.rs` — DPI-independent logical coordinate `TouchTracker` handling UI-vs-world finger ownership, simultaneous UI thumbstick + world drag, 1-finger orbit, 2-finger pinch/twist, and tap selection.
- `src/render/`
  - `shaders.rs` — WebGL2-safe WGSL shaders (`SKY_WGSL`, `SHADOW_WGSL`, `VOXEL_WGSL`, `SUN_SPHERE_WGSL`, `WATER_ATMO_WGSL`, `LINES_WGSL`, `PARTICLE_WGSL`) with terrain texel grain and crisp micro-voxel bevels.
  - `voxel_art.rs` — 100% procedural Kenney-style micro-voxel generators with per-ID variation for colonists, Oak/Pine/Berry flora, cottages, campfires, cairns, wildlife, and watercraft.
  - `mesh_gen.rs` — Dynamic batched planet-local mesh builder calling `voxel_art` plus storm clouds and coastal fish schools.
  - `particles.rs` — Camera-facing alpha-blended VFX billboard particle pool.
  - `mod.rs` — `GpuRenderer` with dynamic camera-focused `1024×1024` directional solar shadow pass, Gribb-Hartmann frustum culling + seamless 2-level Macro-Chunk / Fine-Chunk streaming, 3D pass, particle pass, and `egui-wgpu` overlay.
- `src/ui/mod.rs` — Adaptive `egui` HUD (`TopToolbar`, `History` chronicle, `Bonds Graph` / `Family Tree` / `Roster`, Colonist & Structure Inspector cards, `Dig` palette, `Free-Roam` telemetry, mobile touch pads, and World Generator modal).
