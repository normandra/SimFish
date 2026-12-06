# SimFish

A minimalist, high-craft 3D Dwarf-Fortress-inspired mini-colony simulation prototype built on a **small spherical Cube-Sphere Voxel Planet** in **Godot 4.7.2** using **Jolt Physics**, **Goal-Oriented Action Planning (GOAP)** AI, dynamic **3D orbiting Sun** planetary lighting, `4096px` orthogonal shadows, custom stylized WebGL2 shaders, and **100% CC0 Kenney.nl assets**.

- **Live HTML5 Demo:** https://normandra.github.io/SimFish/
- **Repository:** https://github.com/normandra/SimFish

## Features

- **Ultra-Minimalist Multi-Pair Dawn Era Start**: Begin on an enlarged (`R=15.0`, `FACE_RES=14`) wild grassy planet with **3 distanced pairs (6 primitives total: `Oog & Ada`, `Korg & Nara`, `Tuka & Luma`)**, zero tools, zero fire, zero stockpiles, zero buildings, and zero streetlamps/electricity. Each pair starts in its own local clearing with berries, trees, and stone outcrops.
- **Emergent Tribal Dynamics (Zero Hardcoded Factions)**: Living and interacting nearby builds organic per-character **Relationships (`-100..+100`)**; bonded pairs **reproduce** (spawning growing child villagers with kinship bonds); villagers **craft weapons** (`Wood Club` -> `Stone Axe` -> `Iron Axe`) for deterrence and raiding; and during **scarcity**, desperate villagers **steal food** from low-relationship outsiders rather than trusted companions, triggering collective defense and trust fallout.
- **Tech Tree & Civilization Progression**: Advance from `Dawn Era` -> `Fire Age` -> `Stone Age` -> `Timber Age` -> `Iron Age` (`Discover Fire`, `Stone Knapping`, `Seedcraft`, `Timber Carpentry`, `Deep Mining`, `Hearth Baking`, `Iron Smelting`). Both reproduction and housing scale population organically up to `14` villagers.
- **Universal Entity Inspection & Camera Focus**: Left-click **anything** — Villagers (viewing Weapon, Power, Pockets, & Bonds), Trees, Berry Bushes, Stone/Copper/Iron Mine Veins, Construction Sites, or Completed Buildings — to inspect live data, and double-click or press `F` to focus the camera on it.
- **Realistic Tree & Berry Ecology**: Trees (`TreeEntity`) grow from `Sprout` (`SEED`) -> `Sapling` -> `Mature` -> `Ancient` -> decaying `Stump` based on per-cell `soil_fertility` & `moisture`, naturally dispersing seeds onto valid fertile soil across the planet.
- **Geological Digging & Mining (`MineNode`)**: Surface Stone quarries unlock with `Stone Knapping`, while `Deep Mining` unlocks Copper & Iron Ore excavation and deeper copper seam prospecting.
- **Pure Observer Mode**: Players observe the living planet smoothly — zoom/orbit/roll around the globe, click any entity to inspect live stats, double-click/`F` to focus the camera, toggle read-only Tech overview, or adjust speed (`0x`, `1x`, `2x`, `+4h`). Villager dragging and player construction menus are disabled; **NPCs decide, stake, and construct all buildings autonomously** via GOAP (`StakeBuildingAction` -> `BuildStructureAction`).
- **Dynamic 3D Orbiting Sun & 4096px Orthogonal Shadows**: An actual 3D glowing Sun on a `96.0m` tilted orbit drives simultaneous day, twilight, night, and crisp `4096x4096` shadows across the planet globe.

## Controls

| Input | Action |
| :--- | :--- |
| `Mouse Wheel` / Trackpad pinch | Zoom in / out centered on the planet (`21.5m` to `78.0m`) |
| `WASD` / `Arrow Keys` / `Right-Drag` / `Middle-Drag` | Orbit camera 360° around the planet center |
| `Q` / `E` | Roll camera smoothly around view axis |
| `Left-Click` anything | Select & inspect Villager, Tree, Bush, Mine Vein, or Building |
| `Double-Click` anything or `F` | Focus / follow selected entity with the camera |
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
