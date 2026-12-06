# SimFish

A minimalist, high-craft 3D Dwarf-Fortress-inspired mini-colony simulation prototype built on a **small spherical Cube-Sphere Voxel Planet** in **Godot 4.7.2** using **Jolt Physics**, **Goal-Oriented Action Planning (GOAP)** AI, dynamic **3D orbiting Sun** planetary lighting, `4096px` orthogonal shadows, custom stylized WebGL2 shaders, and **100% CC0 Kenney.nl assets**.

- **Live HTML5 Demo:** https://normandra.github.io/SimFish/
- **Repository:** https://github.com/normandra/SimFish

## Features

- **Ultra-Minimalist Multi-Pair Dawn Era Start**: Begin on an enlarged (`R=24.0`, `FACE_RES=20`, `2400` columns, `10` radial voxel strata `MIN_ELEV=-3..MAX_ELEV=+6`) multi-biome Cube-Sphere planet with **3 distanced pairs (6 primitives total: `Oog & Ada`, `Korg & Nara`, `Tuka & Luma`)**, zero tools, zero fire, zero stockpiles, zero buildings, and zero streetlamps/electricity. Multi-octave ridged FBM sculpting creates rugged cliffs, towering mountain spines, visible mountainside cave mouths, and subterranean cavern chambers across `Ocean`, `Lush Wetland`, `Temperate Grass`, `Dry Savanna`, `Arid Desert`, `Alpine Highland`, and `Snowy Peak`.
- **Volumetric Caves & Minecraft-Style Digging**: Toggle **Dig** in the top HUD (or press `X`) to target individual curved spherical-voxel blocks (`Grass`, `Dirt`, `Sand`, `Stone`, `Mossy Rock`, `Snow`, `Deep Cave Stone`, `Copper Vein`, `Iron Vein`) with a glowing voxel wireframe box cursor and click to carve tunnels, quarries, or chambers through mountains while an indestructible planetary `Bedrock` floor protects the core. Rebuilds only touching chunks (`24` fast-rebuildable chunks) and re-grounds entities cleanly; villagers also autonomously quarry nearby mountain & cave stone/ore voxels via `MineResourceAction`.
- **Dynamic Planetary Weather & Hydrology**: Drifting spherical storm fronts (`WeatherSystem`) carry darkened storm clouds, wind gusts (`weather_wind`), and radially falling rain curtains that hydrate terrain soil (`moisture_map`) and reverse droughts, while sunlight gradually evaporates unprotected inland moisture.
- **Emergent Tribal Dynamics (Zero Hardcoded Factions)**: Living and interacting nearby builds organic per-character **Relationships (`-100..+100`)**; bonded pairs **reproduce** (spawning growing child villagers with kinship bonds); villagers **craft weapons** (`Wood Club` -> `Stone Axe` -> `Iron Axe`) for deterrence and raiding; and during **scarcity**, desperate villagers **steal food** from low-relationship outsiders rather than trusted companions, triggering collective defense and trust fallout.
- **Local Per-Human Knowledge & Discovery (`NpcAgent.knowledge`)**: Every villager owns an independent personal `TechTree` starting in `Dawn Era` (`Discover Fire` -> `Stone Knapping` -> `Seedcraft` -> `Timber Carpentry` -> `Deep Mining` -> `Hearth Baking` -> `Iron Smelting`). Discovering a tech never leaks globally across the planet; individuals earn discoveries by physically studying matching world objects (**Trees**, **Stone Quarries**, **Ore Veins**, **Berry Bushes**, or **Hearth**), and only knowledgeable individuals gain those mining, planting, crafting, and building abilities.
- **Emergent Knowledge Sharing & Trade (`TeachKnowledgeAction`)**: Knowledgeable adults spread discoveries face-to-face based on social bonds — gifting knowledge for free (`+12/+15` trust) to bonded companions (`rel >= 28`), trading a lesson for `1` pocket food with neutral or distant acquaintances (`-25 <= rel < 28`), and refusing hostile rivals (`rel < -25`). Both reproduction and housing scale population organically up to `14` villagers.
- **Universal Entity Inspection, History & Camera Focus**: Left-click **anything** — Villagers (viewing Weapon, Power, Pockets, & Bonds), Trees, Berry Bushes, Stone/Copper/Iron Mine Veins, Construction Sites, or Completed Buildings — to inspect live data alongside a **Dwarf-Fortress-style chronological History log** of past actions & ownership, and double-click or press `F` to focus the camera on it.
- **Interactive Relationship Graph & Family Tree (`Bonds` / `Family`)**: Toggle the HUD **Bonds** drawer to switch between the live human/wildlife **Relationship Graph** (emerald bonds, coral rivalries, numeric affinity pills) and a clickable multi-generation **Family Tree** pedigree (co-parent unions, descent lines, and deceased ancestors linked to Memorial Cairns).
- **Extended Tree & Flora Hydration Lifecycle**: Trees (`TreeEntity`) and berry shrubs (`BushEntity`) grow from `Sprout` (`SEED`) -> `Sapling` -> `Mature` -> `Ancient` -> decaying `Stump`, while dynamically tracking `hydration` (`Thriving` -> `Parched` -> `Withered` -> `Dead Snag`) against cell `water_access`, biome climate, and active rainfall. Drought shifts foliage colors, halts fruiting & seed dispersal, and logs transitions in entity History — while returning rain revives parched flora, and decomposed plants enrich local `soil_fertility`.
- **Emergent Farming & Agriculture (`FarmPlotEntity`)**: Villagers who independently discover `Farming` (`agriculture`, studied from nature & shareable face-to-face) autonomously till soil, sow seeds, water/tend growing crops, and harvest food across `Tilled -> Seeded -> Sprouting -> Ripe -> Wilted` lifecycles driven by cell hydrology and weather.
- **Mortality, Memorial Cairns & Emergent Migration**: Living humans age, starve, freeze, or fall in raids, leaving inspectable **Memorial Cairns (`CairnEntity`)** preserving full life History, causing bonded companions to grieve, and permanently losing unshared personal tech discoveries when an elder dies. When drought or scarcity degrades a clearing, villagers autonomously migrate via `MigrateToBetterLandAction` toward fertile, watered lands alongside bonded companions.
- **Deep Animal Ecosystem, Aquatic Fishing & Craftable Vehicles**:
  - **Wildlife (`AnimalAgent`)**: `Deer`, `Rabbit`, `Fox`, and `Wolf` track organic per-animal relationships (`-100..+100`) without hardcoded packs, grazing flora, drinking at shorelines, breeding offspring, fleeing predators, or executing pack-assisted hunts; toggle **Fauna** in the **Bonds** drawer to inspect inter-animal & human-animal relationships.
  - **Fish Schools & Shoreline Fishing (`FishSchool`)**: Coastal shoals swim beneath the surface and replenish sustainably; humans discover `Shoreline Fishing` (`fishing`) by studying coastal fish schools (`ResearchTechAction`) and catch fish (`FishAtShoreAction`).
  - **Craftable Vehicles (`VehicleEntity`)**: Timber-era crafters build `Hand Cart`s (bulk hauling) and `Outrigger Raft`s (navigating oceans via `_water_astar`) with companion borrowing vs outsider theft fallout.
- **Geological Digging & Mining (`MineNode`)**: Surface Stone quarries unlock with `Stone Knapping`, while `Deep Mining` unlocks Copper & Iron Ore excavation and deeper copper seam prospecting.
- **Procedural World Generation Setup (`WorldSetupModal`)**: Choose planet size (`Small`, `Medium`, `Large`), ocean & climate wetness (`Arid` to `Oceanic`), starting living counts (`Humans`, `Animals`, `Trees`), world seed, and starting era (`Dawn Era`, `Early Village`, `Thriving Settlement`) on startup or via the **New World** button.
- **Pure Observer & Optional Terrain Excavation**: Players explore the living planet smoothly — zoom/orbit/roll around the globe, click any entity to inspect decluttered live stats and recent history, double-click/`F` to focus the camera, toggle the **History** highlights drawer or **Bonds** relationship graph, toggle **Dig** (`X`) to carve voxel blocks through mountains and caves, or adjust speed (`0x`, `1x`, `2x`, `+4h`). Villager dragging and player building placement remain omitted; **NPCs decide, stake, and construct all buildings autonomously** via GOAP (`StakeBuildingAction` -> `BuildStructureAction`).
- **Soft PCF13 Shadows, Planetary Fog, Radiosity GI & Instanced Details**: `4096x4096` `SHADOW_ORTHOGONAL` directional + positional `PCF13` soft shadows (`shadow_blur = 2.60`, `light_angular_distance = 1.6`), paired with custom WebGL2 shaders providing spherical aerial-perspective limb fog (`global uniform float fog_density` dynamically coupled to `WeatherSystem` storm fronts), hemispheric Sky Dome GI, biome-reactive `moisture_map` ground color-bleed radiosity, backlit foliage subsurface translucency, enhanced wave crest whitecaps, `MultiMeshInstance3D` instanced grass tufts/pebbles, contextual VFX (`AmbientSunMotes`, `"splash"`, `"step"`), and camera-hemisphere culling across the `136.0m` orbital Sun.

## Controls

| Input | Action |
| :--- | :--- |
| `Mouse Wheel` / Trackpad pinch | Zoom in / out centered on the planet (`31.5m` to `112.0m`) |
| `WASD` / `Arrow Keys` / `Right-Drag` / `Middle-Drag` | Orbit camera 360° around the planet center |
| `Q` / `E` | Roll camera smoothly around view axis |
| `Left-Click` anything | Select & inspect Villager, Tree, Bush, Mine Vein, or Building (or excavate targeted block when **Dig** mode is active) |
| `X` or HUD `Dig` button | Toggle Minecraft-style Voxel Dig Mode (`Esc` exits Dig Mode) |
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
