# Kenney Assets & HTML5 Build Guide

## Staged Kenney.nl Packs (`assets/kenney/`)

All visual assets are **CC0 1.0 Public Domain** from [kenney.nl](https://kenney.nl/assets), selectively staged via the global `kenney-assets` skill (`~/.gemini/config/skills/kenney-assets/scripts/fetch_kenney.py`):

| Local Folder | Kenney Pack | Contents Used |
| :--- | :--- | :--- |
| `assets/kenney/mini-characters/` | `mini-characters` | 5 animated villager GLBs + `Textures/colormap.png` |
| `assets/kenney/survival-kit/` | `survival-kit` | Campfire pit/stand, workbench, anvil bench, chest, barrel, bedroll, tents, signpost stake, resource-wood, resource-stone, logs, weapons/tools (`tool-axe.glb`, `tool-axe-upgraded.glb`, `tool-hammer.glb`, `tool-pickaxe.glb`) + `Textures/colormap.png` |
| `assets/kenney/fantasy-town-kit/` | `fantasy-town-kit` | Timber cottage walls/doors/windows/roofs/chimneys, red & green stalls, benches, cart, fences, hedges, lantern + `Textures/colormap.png` |
| `assets/kenney/nature-kit/` | `nature-kit` | Oak/pine/detailed trees, stump, bushes, rocks, mushrooms, flowers |
| `assets/kenney/food-kit/` | `food-kit` | Apple, bread, soup bowl, cheese + `Textures/colormap.png` |
| `assets/kenney/ui/` | `ui-pack-rpg-expansion` | 9-slice parchment/wood panels, buttons, progress bar segments |
| `assets/kenney/icons/` | `game-icons` & `board-game-icons` | White/color HUD, resource (`apple`, `wood`, `lumber`, `iron`), tech (`book_open`, `flask_full`, `star`, `locked`, `checkmark`), combat (`sword`, `shield`), & build (`wrench`, `structure_house`) icons |
| `assets/kenney/fonts/` | `kenney-fonts` | `Kenney Future Narrow.ttf` |
| `assets/kenney/voxel-pack/` | `voxel-pack` | Terrain block face tiles (`grass_top`, `dirt_grass`, `dirt`, `gravel_dirt`, `gravel_stone`, `stone`, `greystone`, `rock_moss`, `stone_grass`, `sand`, `water`) |
| `assets/kenney/particles/` | `particle-pack` | Flame, smoke, spark, star, circle, dirt sprites |

## Web (HTML5) Export & GitHub Pages Deployment

- **Preset (`export_presets.cfg`)**: Single-threaded Web (`variant/thread_support=false`, `variant/extensions_support=false`) using `GL Compatibility` + built-in `Jolt Physics` so GitHub Pages serves it without requiring `COOP`/`COEP` isolation headers.
- **Helper Script**: Run `./scripts/deploy_web.sh` to re-export `build/web/index.html` and publish an orphan `gh-pages` branch update (with `.nojekyll`).
