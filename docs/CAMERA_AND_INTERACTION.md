# Camera, Free-Roam & Voxel Interaction

## Double-Precision Camera (`src/camera/mod.rs`)

`CameraController` stores world position (`DVec3`), velocity (`DVec3`), and orientation (`DQuat`) in **64-bit float** so orbiting bodies at `r = 330m+` never suffer jitter. Each frame, the renderer subtracts `camera.pos` in `f64` before casting to `Mat4` / `Vec3` (`f32`), keeping local coordinates near `0.0`.

### 1. Planet Orbit Mode (`CameraMode::PlanetOrbit`)
- Tracks any focused celestial body (`1` = `Helios`, `2` = `Dune`, `3` = `Terra Minor`, `4` = `Ember`, `5` = `Rime`).
- **Orbit**: `Right-Drag` (or `Left-Drag` when Dig Mode is off) and `WASD` / Arrow keys rotate smoothly in the camera's local frame; `Q` / `E` roll around the look axis.
- **Zoom**: Scroll wheel scales `orbit_distance` from close surface voxel inspection (`surface_outer_radius + 3.5m`) out to solar-system overview (`820m`).

### 2. Outer Wilds 6-DOF Free-Roam Mode (`CameraMode::FreeRoam6Dof`, `Tab`)
- Switching from Orbit -> Free-Roam automatically inherits the focused planet's orbital velocity (`vel = body.vel`, `match_velocity_enabled = true`) so the world remains steady next to the camera while orbiting Helios.
- **6-DOF Thrusters**: `W/S` forward/back, `A/D` strafe, `Space`/`C`/`Ctrl` up/down, `Q`/`E` roll, `Shift` 4× boost, `Right-Drag` (or `Left-Drag` outside Dig Mode) pitch/yaw look.
- **Match Velocity (`V`)**: Re-synchronizes camera velocity with the nearest or focused orbiting world so landing and cave exploration feel effortless.
- **N-Body Gravity (`G`)**: Engages real multi-body `compute_gravity_at(pos)` acceleration on the camera with radial soft-collision against the nearest planet's voxel terrain heightfield; when gravity is off, inertial suit damping slows drift relative to the matched world.
- **Telemetry Strip**: Bottom-left HUD displays `NEAR` body & altitude, `REL VEL` relative speed (`m/s`), local `GRAV` (`g`), and live chunk/triangle counters.

## Minecraft-Style Voxel Dig & Place Mode (`X` / `Dig` Button)

- Toggling **Dig Mode** (`X` key or HUD `Dig` button; `Esc` exits) casts an **Amanatides–Woo 3D DDA ray** (`SolarSystem::raycast_planets`) through the planet's local rotated voxel grid on mouse hover.
- Renders a **3D wireframe voxel box cursor** (`amber` on breakable blocks, `red` on unbreakable core `Bedrock`) and displays block type + integer chunk coordinates in the Excavation panel.
- **Left-Click / Tap**: Breaks the targeted voxel (`dig_voxel`), marks only the touched `16³` chunk (+ face neighbors if on chunk edge) dirty for instant remeshing, and ejects **2 rotating `DynamicProp` mineral chunks** that fall and bounce under planetary gravity. When `Place` is toggled on mobile Dig Mode (or on desktop **Right-Click**), places the selected block from the palette onto the hit face normal (`coord + normal`).

## Mobile & Multi-Touch Controls (`src/camera/touch.rs`, `src/ui/mod.rs`, `web/index.html`)

- **Auto-Detection & WebGL2 Compatibility**: Mobile/touch browsers (`innerWidth < 820px` or `maxTouchPoints > 0`, or upon receiving `WindowEvent::Touch`) enable larger touch buttons, compact planetary voxel detail (`DetailLevel::Compact`) for smooth mobile frame rates, and clamp backing canvas DPR to `<= 2x` (capping surface dimensions within WebGL2 limits).
- **Multi-Touch Gestures (`TouchTracker`)**:
  - **1-Finger Drag**: Orbits the camera around the focused planet or steers pitch/yaw in Free-Roam (automatically resets anchor on `2 -> 1` transitions so lifting one finger never jerks the camera, and ignores UI-started touches).
  - **2-Finger Pinch**: Smoothly zooms in/out in Orbit mode or pulses forward/back thrust in Free-Roam.
  - **2-Finger Twist**: Rolls the camera smoothly around its look axis.
  - **Quick Tap (<= 14 px movement)**: Breaks or places the targeted block when **Dig Mode** is active.
- **On-Screen Virtual Flight & Zoom Pads**:
  - In **Free-Roam (`FreeRoam6Dof`)**: Displays a bottom-left **virtual analog thumbstick** (forward/back + strafe) and bottom-right **`UP` / `DN` / `BOOST`** thruster cluster alongside one-tap **`Match [V]`** and **`Grav [G]`** toggles.
  - In **Planet Orbit (`PlanetOrbit`)**: Displays compact bottom-right **`+` / `-`** zoom buttons for comfortable one-handed mobile viewing.
