# Architecture Overview (Rust + wgpu Engine)

SimFish is a custom **Rust + `wgpu` + `egui` + `glam`** 3D voxel solar-system engine designed for Native macOS (Metal) and WebAssembly (WebGL2/WebGPU) with zero external runtime asset dependencies.

## Module Layout

- `Cargo.toml` — Shared `rlib` + `cdylib` crate (`wgpu 24`, `winit 0.30`, `egui 0.31`, `egui-wgpu 0.31`, `egui-winit 0.31`, `glam 0.29`, `bytemuck`, plus `wasm-bindgen` for `wasm32-unknown-unknown` and `image` for native PNG capture).
- `src/lib.rs` — Exports core modules and `#[wasm_bindgen(start)] pub fn start_wasm()`.
- `src/main.rs` — Native desktop entry point + `--screenshot-suite <dir>` headless Metal PNG capture runner.
- `src/app.rs` — Cross-platform `winit` `ApplicationHandler` (`SimAppState`), keyboard/mouse/wheel input routing, `egui-winit` state, fixed-clamp frame loop, and canvas mounting (`#simfish-canvas` on Web).
- `src/sim/`
  - `world_config.rs` — `WorldGenConfig` (`seed`, `wetness`, `DetailLevel`: `Compact` / `Standard` / `Fine`).
  - `gravity.rs` — Inverse-square multi-body `compute_gravity_accel(world_pos, sources, ignore_idx)` and `DynamicProp` rigid debris obeying N-body gravity + local voxel surface bounce.
  - `solar_system.rs` — `SolarSystem` managing 5 bodies (`Helios`, `Dune`, `Terra Minor`, `Ember`, `Rime`) via hierarchical symplectic Velocity-Verlet (`rel_pos`, `rel_vel`, `rel_acc`), axial rotation, orbital trail buffers, cross-planet DDA `raycast_planets()`, `dig_voxel()`, and `place_voxel()`.
- `src/voxel/`
  - `block.rs` — `BlockId` enum (`Air`, `Bedrock`, `Stone`, `CaveStone`, `Dirt`, `Grass`, `Sand`, `RedSandstone`, `Snow`, `Ice`, `Basalt`, `Magma`, `OreCopper`, `OreIron`, `Crystal`, `Wood`, `Leaves`), colors, emissive intensity, and breakability rules.
  - `chunk.rs` — `16³` `VoxelChunk` with flat storage, `dirty` flag, and `solid_count`.
  - `volume.rs` — `PlanetVoxelVolume` sparse `HashMap<IVec3, VoxelChunk>` per world, 3D ridged-FBM biome & cave carving, voxel trees, radial `surface_radius_at_dir()`, single-chunk/boundary dirty propagation, and analytical bounding-sphere + **Amanatides–Woo 3D DDA** `raycast_voxel()`.
  - `mesher.rs` — Fast culled face mesher emitting CCW outward `VoxelVertex` quads with 4-corner smooth ambient occlusion (`ao_value`) and AO diagonal flipping.
- `src/camera/mod.rs` — Double-precision (`DVec3`, `DQuat`) `CameraController` supporting `PlanetOrbit` and `FreeRoam6Dof` (`Match Velocity`, `Gravity`, thruster boost, surface soft-collision guard, and `screen_ray`).
- `src/render/`
  - `shaders.rs` — Embedded WGSL shaders (`SKY_WGSL`, `VOXEL_WGSL`, `SUN_SPHERE_WGSL`, `WATER_ATMO_WGSL`, `LINES_WGSL`) strictly compatible with WebGL2 (`uniform` buffers, 16-byte aligned structs).
  - `mesh_gen.rs` — Unit UV sphere, dynamic prop unit voxel cube, and wireframe cursor box geometry helpers.
  - `mod.rs` — `GpuRenderer` managing dirty chunk uploads, dynamic-offset model uniforms (`model_stride` padded pool), camera-relative transforms, `Depth32Float` rendering, `egui-wgpu` overlay pass, and `render_to_png()` readback.
- `src/ui/mod.rs` — Translucent `egui` HUD (`TopToolbar`, `Dig` palette + block readout, `Free-Roam` telemetry bar, `Controls` drawer, `New System` modal).
- `tests/engine_tests.rs` — Automated Rust integration tests for orbital stability, multi-body gravity, voxel worlds/caves/raycast/digging, dynamic debris gravity, and Free-Roam 6-DOF kinematics.
- `web/index.html` & `scripts/deploy_web.sh` — Single-page WASM loader and automated `wasm32` build/publish pipeline for `gh-pages`.
