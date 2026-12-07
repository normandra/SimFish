# SimFish

A high-performance 3D **Dwarf-Fortress × Outer-Wilds** voxel solar-system simulation engine rewritten from scratch in **Rust + `wgpu` + `egui` + `glam`**, targeting both **Native macOS (Metal)** and **WebAssembly (WebGL2/WebGPU on GitHub Pages)**.

> **Legacy Godot 4.7.2 Prototype:** Archived cleanly at git branch [`godot-archive`](https://github.com/normandra/SimFish/tree/godot-archive) and tag `v1-godot-archive`.

- **Live HTML5 / WebAssembly PWA:** https://normandra.github.io/SimFish/ *(installable offline Progressive Web App on Desktop, Android, and iOS)*
- **Repository:** https://github.com/normandra/SimFish
- **Rewrite Milestones Completed:** `#11` – `#16`

## Engine & Simulation Architecture (Milestones 1 – 6)

- **Multi-Planet Voxel Solar System & Symplectic Physics** ([solar_system.rs](src/sim/solar_system.rs), [gravity.rs](src/sim/gravity.rs)):
  - Orbiting **Helios** plasma star with hierarchical symplectic Velocity-Verlet dynamics (`DVec3`, `DQuat`) across 4 distinct voxel worlds: **Dune** (desert canyons), **Terra Minor** (oceans, ridged snowy peaks, caves, ores, colony homeworld), **Ember** (volcanic moon orbiting Terra Minor), and **Rime** (glacial crystal spires).
  - Multi-body `1/r²` gravity field drives `DynamicProp` excavated debris and 6-DOF spacecraft flight.
- **2-Level Streaming Voxel Engine & Planetary Scale** ([volume.rs](src/voxel/volume.rs), [mesher.rs](src/voxel/mesher.rs), [voxel_art.rs](src/render/voxel_art.rs)):
  - **180m-diameter Terra Minor** (`0.28m` base voxels, `640+` fine voxels across, `~212` colonists across diameter) powered by an analytical procedural field with always-loaded `8×8×8` Macro-Chunks + on-demand `16³` Fine Chunks streamed around the camera with automatic distance eviction and persistent `edits`.
  - Exact **Amanatides–Woo 3D DDA raycast**, 16 breakable/placeable block types plus planetary `Bedrock`, and continuous Macro-Voxel Planet LOD up to `12,000m`.
  - **100% Procedural Kenney-Style Micro-Voxel Art** ([voxel_art.rs](src/render/voxel_art.rs)): zero external `.glb`/`.png` assets — every colonist (6 hairstyles/hats, carried packs, swinging limbs & tools), tree (`Oak`, `Pine`, `BerryBush`), cottage shelter, campfire, cairn, wildlife creature, and vehicle is procedurally varied.
- **Autonomous Colonists, Spherical A\* & GOAP AI** ([colonist.rs](src/sim/colonist.rs), [goap.rs](src/sim/goap.rs), [tech.rs](src/sim/tech.rs)):
  - Colonists live directly in planet-local frames on rotating/orbiting worlds, navigating via Cube-Sphere geodesic surface A\* (`spherical_surface_path`) and Forward-Dijkstra GOAP plans.
  - Strictly personal local knowledge across 10 technologies (`Foraging`, `Knapping`, `Firemaking`, `Carpentry`, `Masonry`, `ShelterBuilding`, `Metallurgy`, `Agriculture`, `Cartwright`, `Seafaring`) discovered from physical voxels and taught face-to-face.
- **Emergent Tribes, Bonds, Reproduction, Mortality, History & Family Tree** ([society.rs](src/sim/society.rs)):
  - Organic `-100..+100` relationships (`Friend`, `Partner`, `ParentChild`, `Rival`), emergent tribes, Gen+1 reproduction, `WoodClub` -> `StoneAxe` -> `IronAxe` weapon crafting, scarcity skirmishes, and mortality spawning permanent inspectable **Memorial Cairns**.
  - **World Chronicle (`History`)** highlights drawer + **Society (`Bonds`)** drawer featuring an interactive **Bonds Graph** and **Family Tree** pedigree view.
- **Dynamic Weather, Soil Hydrology, Flora Lifecycles & Farming** ([weather.rs](src/sim/weather.rs), [flora.rs](src/sim/flora.rs)):
  - Rotating planetary `StormFront`s (`Rain`, `Blizzard`, `DustStorm`, `AshSquall`), `24×12` spherical `soil_grids`, flora hydration lifecycles with bounded `.rem_euclid(TAU)` wind sway, `Till -> Sow -> Harvest` farming plots, and drought migration.
- **Multi-Species Wildlife, Fish Schools & Vehicles** ([wildlife.rs](src/sim/wildlife.rs), [vehicles.rs](src/sim/vehicles.rs)):
  - Grazing/hunting/fleeing `Deer`, `Rabbit`, `Fox`, `Wolf` packs, `IceHare` (Rime), and `DuneBeetle` (Dune); coastal `FishSchool`s with shoreline fishing; craftable `HandCart`s and `OutriggerRaft`s with borrowing & scarcity theft.
- **Shadows, Volumetric Fog, Particle VFX & Frustum/LOD Culling** ([render/mod.rs](src/render/mod.rs), [particles.rs](src/render/particles.rs), [shaders.rs](src/render/shaders.rs)):
  - `1024×1024` `Depth32Float` directional solar shadow pass (`textureSampleCompare` PCF), Rayleigh/Mie volumetric limb haze, camera-aligned billboard particles (dig bursts, campfire embers, rain/snow), and Gribb-Hartmann frustum + distance LOD culling.

## Controls

| Input | Action |
| :--- | :--- |
| `Tab` or `Orbit / Free-Roam` | Toggle Planet Orbit vs Outer Wilds 6-DOF Free-Roam camera |
| `Click / Tap` (outside Dig Mode) | Select & inspect Colonists or Structures (`Campfire`, `Shelter`, `Cairn`, `CropPlot`) |
| `Possess` / `P` / `Esc` | Take direct control of a colonist (`WASD` walk, `Shift` sprint, `E` work, `R` chat, `Space` attack) |
| `F` or `Follow [F]` | Smoothly follow selected colonist across rotating/orbiting terrain |
| `1` – `5` | Focus camera on `Helios`, `Dune`, `Terra Minor`, `Ember`, or `Rime` |
| `WASD` / Arrows | Orbit focused world (`Orbit`) or fire forward/strafe thrusters (`Free-Roam`) |
| `Space` / `C` / `Ctrl`, `Q` / `E`, `Shift` | Up/Down thrusters, Roll camera, 4× boost (`Free-Roam`) |
| `V` / `G` | Match nearest world velocity / Toggle N-body gravity (`Free-Roam`) |
| `X` or `Dig` | Toggle Voxel Dig (`LMB`) & Place (`RMB`) mode (`Esc` exits) |
| `1-Finger Drag` / `2-Finger Pinch & Twist` | Mobile multi-touch Orbit/Look, Zoom/Thrust, and Camera Roll via direct DOM TouchEvent bridge |
| `Thumbstick + UP/DN/BOOST` | Simultaneous touch 6-DOF flight controls on mobile/touch viewports |

## Building, Testing & Deploying Locally

```bash
# Run full simulation, pathing, AI, society, weather, wildlife, & rendering test suite
cargo test

# Run native macOS Metal desktop build
cargo run --release

# Capture offscreen Metal verification PNGs
cargo run --release -- --screenshot-suite build/screenshots

# Build & deploy WebAssembly (WebGL2/WebGPU) to GitHub Pages
./scripts/deploy_web.sh
```

## Documentation

- [Architecture Overview](docs/ARCHITECTURE.md)
- [Camera, Free-Roam & Touch Interaction](docs/CAMERA_AND_INTERACTION.md)
