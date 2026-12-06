# SimFish

A minimalist, high-craft 3D Dwarf-Fortress-inspired mini-colony simulation prototype built on a **small spherical Cube-Sphere Voxel Planet** in **Godot 4.7.2** using **Jolt Physics**, **Goal-Oriented Action Planning (GOAP)** AI, dynamic **3D orbiting Sun** planetary lighting, `4096px` orthogonal shadows, custom stylized WebGL2 shaders, and **100% CC0 Kenney.nl assets**.

- **Live HTML5 Demo:** https://normandra.github.io/SimFish/
- **Repository:** https://github.com/normandra/SimFish

## Features

- **Cube-Sphere Voxel Planet**: Seam-free 6-face voxel globe (`PlanetTerrain`) featuring a North Cap cobblestone Village Square, terraced mossy cliffs, sandy coastal coves, a spherical animated ocean shell, far-hemisphere wilderness, and orbiting low-poly clouds.
- **Dynamic 3D Orbiting Sun & Planetary Terminator**: An actual 3D glowing Sun (`SunCore` + `SunCorona`) on a `85.0m` tilted orbital track illuminates half the globe at a time, producing simultaneous day, warm sunset/dawn terminator belts, deep indigo night, and real `4096x4096` orthogonal shadows fitted dynamically to zoom distance. Click the top-left clock button to advance the planet `+4h` along its orbit.
- **Living Profession Village**: Villagers start actively working at their crafts on Frame 0 (`Lumberjack`, `Forager`, `Blacksmith`, `Baker`, `Hearth Keeper`) across two timber cottages, a Red Market/Bakery, a Green Village Forge, and a cobblestone Village Hearth, while autonomously balancing `Food`, `Rest`, `Warmth`, and `Social` via GOAP and `AStar3D` + radial jumping.
- **Planet-Centered Spherical Camera**: Zoom smoothly around the planet center from close-up village detail (`17.5m`) out to full solar-orbit scale (`68.0m`), orbit 360° around the globe, roll, and follow any colonist.
- **100% Kenney-Stylized Minimalist UI**: Custom RPG parchment/wood theme, stylized bars/buttons/icons, and a live Character Inspector showing GOAP Goals, current Action, and multi-step Plan chains.

## Controls

| Input | Action |
| :--- | :--- |
| `Mouse Wheel` / Trackpad pinch | Zoom in / out centered on the planet (`17.5m` to `68.0m`) |
| `WASD` / `Arrow Keys` / `Right-Drag` / `Middle-Drag` | Orbit camera 360° around the planet center |
| `Q` / `E` | Roll camera smoothly around view axis |
| `Left-Click` colonist | Select & open Character Inspector |
| `Left-Drag` colonist | Pick up & drop anywhere on the planet surface (reprioritizes nearby station/friend) |
| `Double-Click` colonist or `F` | Toggle camera follow |
| `Space` | Pause / resume simulation |
| `Esc` | Deselect colonist |
| Click top-left clock (`15:21`) | Advance planet along orbit by `+4h` |

## Running & Exporting Locally

```bash
# Run automated headless verification (Jolt + Planet + Sun Orbit + Shadows + GOAP + Responsive UI)
"/Applications/Godot 2.app/Contents/MacOS/Godot" --headless --path . --script res://tests/verify_sim.gd

# Export single-threaded HTML5 build (WebGL2)
"/Applications/Godot 2.app/Contents/MacOS/Godot" --headless --path . --export-release "Web" build/web/index.html

# Serve locally and open http://localhost:8765/
python3 -m http.server 8765 --directory build/web
```

## System Documentation

- [Architecture Overview](docs/ARCHITECTURE.md)
- [GOAP AI & Colony Needs](docs/GOAP_AI.md)
- [Lighting, Shaders & VFX](docs/LIGHTING_AND_VFX.md)
- [Camera, Drag-Drop & UI](docs/CAMERA_AND_INTERACTION.md)
- [Kenney Assets & HTML5 Build](docs/ASSETS_AND_BUILD.md)
