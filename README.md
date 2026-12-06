# SimFish

A minimalist, high-craft 3D Dwarf-Fortress-inspired mini-colony simulation prototype built on a **small spherical Cube-Sphere Voxel Planet** in **Godot 4.7.2** using **Jolt Physics**, **Goal-Oriented Action Planning (GOAP)** AI, custom stylized WebGL2 shaders, dynamic day/night lighting, and **100% CC0 Kenney.nl assets**.

- **Live HTML5 Demo:** https://normandra.github.io/SimFish/
- **Repository:** https://github.com/normandra/SimFish

## Features

- **Cube-Sphere Voxel Planet**: Seam-free 6-face voxel globe (`PlanetTerrain`) featuring a North Cap cobblestone Village Square, terraced mossy cliffs, sandy coastal coves, a spherical animated ocean shell, far-hemisphere wilderness, and orbiting low-poly clouds.
- **Living Profession Village**: Villagers start actively working at their crafts on Frame 0 (`Lumberjack`, `Forager`, `Blacksmith`, `Baker`, `Hearth Keeper`) across two timber cottages, a Red Market/Bakery, a Green Village Forge, and a cobblestone Village Hearth, while autonomously balancing `Food`, `Rest`, `Warmth`, and `Social` via GOAP and `AStar3D` + radial jumping.
- **Stylized Shader Pipeline & 3-Light Day/Night Rig**: Custom `GL Compatibility` / WebGL2 shaders (`stylized_sky`, `planet_atmosphere`, `planet_water`, `planet_voxel`, `stylized_prop`, `foliage_wind`, `stylized_clouds`, `post_grade`) combined with a raking sun/moon key light, cool sky fill, warm ground bounce, shadow-casting flickering campfire, glowing windows & lanterns, fireflies, and subtle ACES + split-tone grading. Click the top-left clock button to skip `+4h` through Afternoon, Sunset, and Night.
- **360° Quaternion Globe Camera**: Orbit seamlessly around the entire planet pole-to-pole, pitch, zoom, and follow any colonist.
- **100% Kenney-Stylized Minimalist UI**: Custom RPG parchment/wood theme, stylized bars/buttons/icons, and a live Character Inspector showing GOAP Goals, current Action, and multi-step Plan chains.

## Controls

| Input | Action |
| :--- | :--- |
| `WASD` / `Arrow Keys` / `Middle-Drag` / `Shift + Right-Drag` | Glide camera smoothly around the planet globe |
| `Right-Drag` or `Q` / `E` | Rotate & tilt camera around local planet normal |
| `Mouse Wheel` / Trackpad pinch | Zoom in / out (`6.5m` to `28.0m`) |
| `Left-Click` colonist | Select & open Character Inspector |
| `Left-Drag` colonist | Pick up & drop anywhere on the planet surface (reprioritizes nearby station/friend) |
| `Double-Click` colonist or `F` | Toggle camera follow |
| `Space` | Pause / resume simulation |
| `Esc` | Deselect colonist |
| Click top-left clock (`15:30`) | Advance time `+4h` (Afternoon / Dusk / Night / Morning) |

## Running & Exporting Locally

```bash
# Run automated headless verification (Jolt + Planet + GOAP + Sim + Responsive UI)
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
