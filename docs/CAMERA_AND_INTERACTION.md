# Camera, Free-Roam & Touch Interaction

## Double-Precision Camera (`src/camera/mod.rs`)

`CameraController` stores world position (`DVec3`), velocity (`DVec3`), and orientation (`DQuat`) in **64-bit float** so orbiting bodies at `r = 330m+` never suffer jitter. Each frame, the renderer subtracts `camera.pos` in `f64` before casting to `Mat4` / `Vec3` (`f32`), keeping local coordinates near `0.0`.

### 1. Planet Orbit & Follow Mode (`CameraMode::PlanetOrbit`)
- Tracks any focused celestial body (`1` = `Helios`, `2` = `Dune`, `3` = `Terra Minor`, `4` = `Ember`, `5` = `Rime`) or tracks a selected colonist seamlessly (`F` / `Follow [F]`) as the planet spins and orbits Helios.
- **Orbit**: `Right-Drag` (or `Left-Drag` outside Dig Mode) and `WASD` / Arrow keys rotate smoothly in the camera's local frame; `Q` / `E` roll around the look axis.
- **Zoom**: Scroll wheel scales `orbit_distance` cleanly down to close inspection (`3.5m` when following a colonist) or out to solar-system overview (`820m`).

### 2. Outer Wilds 6-DOF Free-Roam Mode (`CameraMode::FreeRoam6Dof`, `Tab`)
- Switching from Orbit -> Free-Roam automatically inherits the focused planet's orbital velocity (`vel = body.vel`, `match_velocity_enabled = true`) so the world remains steady next to the camera while orbiting Helios.
- **6-DOF Thrusters**: `W/S` forward/back, `A/D` strafe, `Space`/`C`/`Ctrl` up/down, `Q`/`E` roll, `Shift` 4× boost, `Right-Drag` (or `Left-Drag` outside Dig Mode) pitch/yaw look.
- **Match Velocity (`V`)** & **N-Body Gravity (`G`)**: Re-synchronize velocity with the nearest world or engage true inverse-square multi-body gravity with radial terrain soft-collision and live chunk/culled-chunk telemetry.

## Entity Inspection & Voxel Dig Mode
- **Inspect (`Click / Tap` outside Dig Mode)**: Casts a ray against planet-local colonists and structures (`Campfire`, `Shelter`, `Cairn`, `CropPlot`) to open the compact Inspector card (Goal/Action, color-coded need bars, known personal techs, biography, `Follow [F]`).
- **Dig Mode (`X` / `Dig`)**: Casts an **Amanatides–Woo 3D DDA ray** through rotated planet chunks, highlighting breakable voxels in amber and indestructible `Bedrock` in red, and bursts particle debris + bouncy `DynamicProp` mineral chunks on excavation.

## Mobile & Multi-Touch Architecture (`src/app.rs`, `src/camera/touch.rs`, `web/index.html`)

- **Direct DOM `TouchEvent` Bridge on WebAssembly**: Rather than relying on `winit`'s `PointerEvent::getCoalescedEvents()` (which drops move events on some mobile browsers), `src/app.rs` attaches `{ passive: false }` DOM listeners (`touchstart`, `touchmove`, `touchend`, `touchcancel`) to `#simfish-canvas` with exact CSS bounding-rect coordinates and matches `egui` `pixels_per_point` 1:1 with canvas pixel dimensions.
- **Fresh Per-Finger Ownership Routing**: On `TouchPhase::Started`, `layer_id_at(pt_pos)` checks whether a finger landed on an `egui` widget (`over_ui`). World touches bypass `egui` completely (preventing stale button focus from blocking subsequent drags), while UI touches explicitly inject pointer events with `PointerGone` cleanup on release. Holding a virtual thumbstick while dragging the 3D world with a second finger works simultaneously without interference.
