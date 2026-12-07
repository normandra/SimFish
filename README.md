# SimFish

A 3D **Planetary Physics Sandbox** built from scratch in **Rust + `wgpu` + `egui` + `glam`**, targeting **Native macOS (Metal)** and **WebAssembly / Offline PWA (WebGL2)**.

> **Archives:**
> - Legacy Godot 4.7.2 prototype: branch [`godot-archive`](https://github.com/normandra/SimFish/tree/godot-archive), tag `v1-godot-archive`.
> - Previous Voxel Planet & Colony simulation (living colonists, flora, wildlife): branch [`v2-voxel-colony-archive`](https://github.com/normandra/SimFish/tree/v2-voxel-colony-archive), tag `v2-voxel-colony-archive`.

- **Live HTML5 / WebAssembly PWA:** https://normandra.github.io/SimFish/ *(installable offline Progressive Web App on Desktop, Android, and iOS)*
- **Repository:** https://github.com/normandra/SimFish

## Planetary Physics & Rendering Architecture

- **Hybrid Cube-Sphere Adaptive Quadtree Planets** ([src/planet/](src/planet/mod.rs), [quadtree.rs](src/planet/quadtree.rs)):
  - Spherified equal-area tangent-warped 6-face cube-sphere worlds (`Helios`, `Dune`, `Terra Minor`, `Ember`, `Rime`, plus dynamically spawned rogue worlds and moons).
  - Crack-free adaptive quadtree LOD patches with edge skirts, smooth central-difference terrain normals, and multi-biome elevation/slope/damage shading.
  - Persistent planetary fields for **elevation**, **temperature (K)**, **crust damage**, **expanding shockwave rings**, and **ocean boiling**.
- **Giant Bombs, Asteroid Impacts & Planet-Planet Collisions** ([solar_system.rs](src/sim/solar_system.rs), [debris_sph.rs](src/sim/debris_sph.rs), [gravity.rs](src/sim/gravity.rs)):
  - **Thermonuclear & Antimatter Planet-Cracker Bombs**: carve physically shaped bowls, central rebound peaks, and uplifted rims seamlessly across cube faces while injecting blackbody molten heat (`4500 K`), radial plasma shockwaves, and ballistic ejecta.
  - **Self-Gravitating SPH/PBF Debris & Moon Coalescence**: spatial-hash SPH pressure + viscosity + mutual self-gravity drives molten collision plumes, swirling planetary rings, secondary crater impacts, and natural moon formation outside the Roche limit.
  - **Roche Tidal Stretching & Disruption**: close-orbiting worlds deform along the quadrupole tidal axis (`compute_tidal_stretch`) and shed incandescent tidal streams when exceeding the Roche limit.
  - **`Collide Worlds!` Scenario**: spawns Mars-sized protoplanet **Theia** on an oblique intercept with **Terra Minor**.
- **Outer Wilds 6-DOF Free-Roam & Mobile Touch Controls** ([camera/](src/camera/mod.rs), [touch.rs](src/camera/touch.rs), [ui/](src/ui/mod.rs)):
  - Seamless switching between `Orbit Cam` and `Free-Roam` 6-DOF flight (`Match V`, `Grav`), plus responsive desktop/mobile HUD and direct DOM `TouchEvent` pinch/twist/orbit gestures.

## Controls

| Input | Action |
| :--- | :--- |
| `Tab` or `Orbit Cam / Free-Roam` | Toggle Planet Orbit vs 6-DOF Free-Roam camera |
| `Click / Tap` | Apply active tool (`Inspect`, `Nuke`, `Giant Bomb`, `Asteroid`, `Rogue Planet`) |
| `B` / `C` | Toggle `Giant Bomb` tool / Launch `Collide Worlds!` (`Theia` → `Terra Minor`) |
| `1` – `5` | Focus camera on `Helios`, `Dune`, `Terra Minor`, `Ember`, or `Rime` |
| `WASD` / Arrows, `Q` / `E`, `Shift` | Orbit or Free-Roam thrusters, roll, and boost |
| `V` / `G` | Match nearest world velocity / Toggle N-body gravity (`Free-Roam`) |
| `1-Finger Drag` / `2-Finger Pinch & Twist` | Mobile touch Orbit/Look, Zoom, and Camera Roll |

## Building, Testing & Deploying Locally

```bash
# Run physics, cube-sphere, collision & touch test suite
cargo test

# Run native macOS Metal desktop build
cargo run --release

# Capture offscreen Metal verification PNGs
cargo run --release -- --screenshot-suite build/screenshots

# Build & deploy WebAssembly PWA to GitHub Pages
./scripts/deploy_web.sh
```
