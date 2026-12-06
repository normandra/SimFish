# SimFish

A minimalist, high-craft 3D Dwarf-Fortress-inspired mini-colony simulation prototype built on a **small spherical Cube-Sphere Voxel Planet** in **Godot 4.7.2** using **Jolt Physics**, **Goal-Oriented Action Planning (GOAP)** AI, dynamic **3D orbiting Sun** planetary lighting, `4096px` orthogonal shadows, custom stylized WebGL2 shaders, and **100% CC0 Kenney.nl assets**.

- **Live HTML5 Demo:** https://normandra.github.io/SimFish/
- **Repository:** https://github.com/normandra/SimFish

## Features

- **Universal Entity Inspection & Camera Focus**: Left-click **anything** — Villagers, Trees, Berry Bushes, Stone/Copper/Iron Mine Veins, or Buildings (under construction or operational) — to inspect live ecological/geological/construction data, and double-click or press `F` to focus the camera on it.
- **Primitive-to-Iron-Age Tech Tree**: Colonists begin as a primitive campfire camp (`Primitive Era`) with bedrolls, a canvas lean-to, a camp cache, and a Research Stone, then research `Stone Knapping`, `Seedcraft`, `Timber Carpentry`, `Deep Mining`, `Hearth Baking`, and `Iron Smelting` to unlock `Stone Age`, `Timber Age`, and `Iron Age`.
- **Realistic Tree & Berry Ecology**: Trees (`TreeEntity`) progress from `Sprout` (`SEED`) -> `Sapling` -> `Mature` -> `Ancient` -> decaying `Stump` based on per-cell `soil_fertility` & `moisture`, naturally dispersing seeds onto valid fertile soil across the planet (and replantable once `Seedcraft` is unlocked).
- **Geological Digging & Mining (`MineNode`)**: Villagers excavate `Stone`, `Copper`, and `Iron` veins (discovering deeper copper seams when surface granite outcrops deplete after `Deep Mining` is researched) and haul resources back to stockpiles.
- **Multi-Stage Village Construction**: Queue `Canvas Tent`, `Storage Yard`, `Timber Cottage`, `Market Bakery`, and `Village Forge` from the Build menu (or watch colonists unlock and build landmarks autonomously) as villagers deliver `Wood`, `Stone`, and `Ore` and hammer scaffolds to completion.
- **Dynamic 3D Orbiting Sun & 4096px Orthogonal Shadows**: An actual 3D glowing Sun (`SunCore` + `SunCorona`) on a `85.0m` tilted orbit drives simultaneous day, twilight, night, and crisp `4096x4096` shadows across the planet globe.

## Controls

| Input | Action |
| :--- | :--- |
| `Mouse Wheel` / Trackpad pinch | Zoom in / out centered on the planet (`17.5m` to `68.0m`) |
| `WASD` / `Arrow Keys` / `Right-Drag` / `Middle-Drag` | Orbit camera 360° around the planet center |
| `Q` / `E` | Roll camera smoothly around view axis |
| `Left-Click` anything | Select & inspect Villager, Tree, Bush, Mine Vein, or Building |
| `Double-Click` anything or `F` | Focus / follow selected entity with the camera |
| `Left-Drag` villager | Pick up & drop anywhere on the planet surface (reprioritizes nearby work/station) |
| `Space` | Pause / resume simulation |
| `Esc` | Deselect current entity |
| Click top-left clock (`15:21`) | Advance planet along orbit by `+4h` |

## Running & Exporting Locally

```bash
# Run automated headless verification
"/Applications/Godot 2.app/Contents/MacOS/Godot" --headless --path . --script res://tests/verify_sim.gd

# Export single-threaded HTML5 build (WebGL2)
"/Applications/Godot 2.app/Contents/MacOS/Godot" --headless --path . --export-release "Web" build/web/index.html

# Serve locally and open http://localhost:8765/
python3 -m http.server 8765 --directory build/web
```

## System Documentation

- [Architecture Overview](docs/ARCHITECTURE.md)
- [GOAP AI, Tech Tree & Ecology](docs/GOAP_AI.md)
- [Lighting, Shaders & VFX](docs/LIGHTING_AND_VFX.md)
- [Camera, Universal Inspection & UI](docs/CAMERA_AND_INTERACTION.md)
- [Kenney Assets & HTML5 Build](docs/ASSETS_AND_BUILD.md)
