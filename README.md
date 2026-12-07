# SimFish

A high-performance 3D **Dwarf-Fortress × Outer-Wilds** voxel solar-system simulation engine rewritten from scratch in **Rust + `wgpu` + `egui` + `glam`**, targeting both **Native macOS (Metal)** and **WebAssembly (WebGL2/WebGPU on GitHub Pages)**.

> **Legacy Godot 4.7.2 Prototype:** Archived cleanly at git branch [`godot-archive`](https://github.com/normandra/SimFish/tree/godot-archive) and tag `v1-godot-archive`.

- **Live HTML5 / WebAssembly Demo:** https://normandra.github.io/SimFish/
- **Repository:** https://github.com/normandra/SimFish
- **Rewrite Roadmap (Milestones):** Tracked in GitHub Issues `#11` – `#16`.

## Features (Milestone 1 — Issue #11)

- **Multi-Planet Solar System & Hierarchical Symplectic Physics** ([solar_system.rs](src/sim/solar_system.rs), [gravity.rs](src/sim/gravity.rs)):
  - Orbiting **Helios** (blazing procedural plasma star with animated solar corona) in double-precision (`DVec3`, `DQuat`) Velocity-Verlet dynamics:
    - **Dune**: Inner arid desert planet (`R = 14m`) with terraced red sandstone canyons & mesas.
    - **Terra Minor**: Verdant colony homeworld (`R = 20m`, **80 fine `0.50m` voxels across diameter**), featuring oceans, ridged snowy alpine peaks, deep winding caves, copper/iron/crystal deposits, and voxel surface trees.
    - **Ember**: Volcanic moon orbiting `Terra Minor` in stable hierarchical Verlet motion, complete with basalt calderas and emissive magma veins.
    - **Rime**: Outer frozen world (`R = 16m`) with glacial ice spires and luminous crystal caverns.
  - True multi-body `1/r²` gravity field (`compute_gravity_at`) drives dynamic falling voxel debris (`DynamicProp`) and free-roam spacecraft flight.
- **Fine 3D Voxel Engine (`16³` Sparse Chunks + Smooth Baked AO)** ([volume.rs](src/voxel/volume.rs), [mesher.rs](src/voxel/mesher.rs)):
  - **16 breakable/placeable block types** (`Stone`, `CaveStone`, `Dirt`, `Grass`, `Sand`, `RedSandstone`, `Snow`, `Ice`, `Basalt`, `Magma`, `OreCopper`, `OreIron`, `Crystal`, `Wood`, `Leaves`) plus an indestructible planetary `Bedrock` core.
  - Exact **Amanatides–Woo 3D DDA raycast** picks individual blocks on any rotated/orbiting world; digging and placing only re-mesh the touched `16³` chunk and its edge neighbors.
- **Dual Camera System: Planet Orbit + Outer Wilds 6-DOF Free-Roam** ([camera/mod.rs](src/camera/mod.rs)):
  - **Planet Orbit (`Orbit`)**: Smooth quaternion orbit centered on any selected body (`1`–`5`), `Q`/`E` roll, `WASD`/right-drag orbit, scroll zoom out to full solar system view.
  - **6-DOF Free-Roam (`Tab`)**: Fly freely between orbiting worlds using full 3D thrusters (`WASD` + `Space`/`C` + `Q`/`E` + `Shift` 4× boost), **`V` Match Velocity** to synchronize frame with the nearest/focused orbiting world, and **`G` N-Body Gravity** toggle with soft surface boundary collision and live telemetry (`NEAR`, `REL VEL`, `GRAV`).
- **Camera-Relative `wgpu` Rendering** ([render/mod.rs](src/render/mod.rs), [shaders.rs](src/render/shaders.rs)):
  - Double-precision camera-relative vertex offsets eliminate `f32` jitter across the entire `330m+` solar system, paired with procedural 8×8 voxel surface grain, ore flecks, emissive glow pulses, Fresnel oceans & atmospheric scattering halos, orbital trails, and pinpoint twinkling starfields.
- **Adaptive `egui` HUD & World Generator** ([ui/mod.rs](src/ui/mod.rs)):
  - Sim speed controls (`||`, `1x`, `2x`, `5x`), quick planet focus buttons, **Dig (`X`)** excavation/placement palette, Free-Roam telemetry strip, **Controls (`?`)**, **New System** generator modal (`Seed`, `Wetness`, `Voxel Detail`), and responsive narrow-viewport (`360×640`) layout.

## Controls

| Input | Action |
| :--- | :--- |
| `Tab` or `Orbit / Free-Roam` | Toggle Planet Orbit vs Outer Wilds 6-DOF Free-Roam camera |
| `1` – `5` | Focus camera on `Helios`, `Dune`, `Terra Minor`, `Ember`, or `Rime` |
| `WASD` / Arrows | Orbit focused world (`Orbit`) or fire forward/strafe thrusters (`Free-Roam`) |
| `Space` / `C` / `Ctrl` | Up / Down thrusters (`Free-Roam`) |
| `Q` / `E` | Roll camera |
| `Shift` | 4× thruster boost (`Free-Roam`) |
| `V` | Match velocity to nearest/focused orbiting planet (`Free-Roam`) |
| `G` | Toggle N-body solar & planetary gravity on Free-Roam camera |
| `X` or `Dig` button | Toggle Minecraft-style Voxel Dig & Place mode (`Esc` exits) |
| `Left-Click` (in Dig Mode) | Excavate targeted voxel block & spawn gravity debris |
| `Right-Click` (in Dig Mode) | Place selected palette block on hit face normal |
| `Right-Drag` / `Scroll` | Look / orbit camera & zoom or apply impulse |
| `1-Finger Drag` (Mobile) | Orbit world or Free-Roam look |
| `2-Finger Pinch / Twist` | Zoom / thrust forward & roll camera |
| `Tap` (Mobile `Dig` Mode) | Break or Place block (`Break` / `Place` toggle in Dig panel) |
| `Thumbstick + UP/DN/BOOST` | On-screen 6-DOF Free-Roam flight controls on mobile/touch viewports |

## Building, Testing & Deploying Locally

```bash
# Run automated physics, gravity, voxel DDA raycast, & free-roam camera tests
cargo test

# Run native macOS Metal desktop build
cargo run --release

# Capture offscreen Metal verification PNGs
cargo run --release -- --screenshot-suite build/screenshots

# Build & deploy WebAssembly (WebGL2/WebGPU) to GitHub Pages (requires wasm32-unknown-unknown + wasm-bindgen)
./scripts/deploy_web.sh
```

## Documentation

- [Architecture Overview](docs/ARCHITECTURE.md)
- [Camera, Free-Roam & Interaction](docs/CAMERA_AND_INTERACTION.md)
