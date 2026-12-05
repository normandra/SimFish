# SimFish

A minimalist, high-craft 3D Dwarf-Fortress-inspired mini-colony simulation prototype built in **Godot 4.7.2** using **Jolt Physics**, **Goal-Oriented Action Planning (GOAP)** AI, dynamic day/night lighting, and **100% CC0 Kenney.nl assets**.

- **Live HTML5 Demo:** https://normandra.github.io/SimFish/
- **Repository:** https://github.com/normandra/SimFish

## Features

- **Living Profession Village**: Villagers start actively working at their crafts on Frame 0 (`Lumberjack`, `Forager`, `Blacksmith`, `Baker`, `Hearth Keeper`) across two timber cottages, a Red Market/Bakery, a Green Village Forge, and a cobblestone Village Hearth, while autonomously balancing `Food`, `Rest`, `Warmth`, and `Social` via GOAP.
- **3-Light PBR Lighting & Micro-Bumped Voxels**: Warm raking key sun/moon (`2048px` soft shadows), cool sky fill, upward ground-bounce light, glowing cottage windows & lanterns, shadow-casting flickering campfire, distant depth fog, soft contact shadows, and beveled micro-bumped Kenney `voxel-pack` terrain. Click the top-left clock button to skip `+4h` through Afternoon, Sunset, and Night.
- **Smooth Orbital RTS Camera**: Pan, orbit, zoom, and follow any colonist.
- **100% Kenney-Stylized Minimalist UI**: Custom RPG parchment/wood theme, stylized bars/buttons/icons, and a live Character Inspector showing GOAP Goals, current Action, and multi-step Plan chains.

## Controls

| Input | Action |
| :--- | :--- |
| `WASD` / `Arrow Keys` / `Middle-Drag` / `Shift + Right-Drag` | Pan camera |
| `Right-Drag` or `Q` / `E` | Orbit & tilt camera |
| `Mouse Wheel` / Trackpad pinch | Zoom in / out |
| `Left-Click` colonist | Select & open Character Inspector |
| `Left-Drag` colonist | Pick up & drop anywhere (reprioritizes nearby station/friend) |
| `Double-Click` colonist or `F` | Toggle camera follow |
| `Space` | Pause / resume simulation |
| `Esc` | Deselect colonist |
| Click top-left clock (`15:30`) | Advance time `+4h` (Afternoon / Dusk / Night / Morning) |

## Running & Exporting Locally

```bash
# Run automated headless verification (Jolt + GOAP + Sim + Responsive UI)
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
