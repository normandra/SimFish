# GOAP AI, Tech Tree & Ecology

Colonists think and act autonomously using a **Goal-Oriented Action Planning (GOAP)** loop (`scripts/ai/` & `scripts/npc/npc_agent.gd`) while advancing a primitive camp through technological eras on a living planet.

## Colonist Needs (`0..100`)

| Need | Decay Rate (1x) | Night Multiplier | Recovery |
| :--- | :--- | :--- | :--- |
| `hunger` | `-1.20 / s` | `1.0x` | `+58` upon completing `EatFromPantryAction` |
| `energy` | `-0.95 / s` | `1.45x` | `+14.0 / s` at camp bedroll (`+17.5 / s` after `Timber Cottage` built) |
| `warmth` | `-1.10 / s` | `1.45x` | Passively near lit hearth & `+16.5 / s` via `WarmUpAtFireAction` |
| `social` | `-0.85 / s` | `1.0x` | `+15.0 / s` (`+10.0 / s` to partner) via `ChatWithNpcAction` |

## Primitive-to-Iron-Age Tech Tree (`scripts/sim/tech_tree.gd`)

Villagers start in the **Primitive Era** with a central Hearth, Research Stone, Camp Cache, Canvas Tent, and Bedrolls (zero cottages, bakery, or forge). Clicking **Tech** lets you direct research priority (or let villagers progress autonomously via `ResearchTechAction`):

| ID | Technology | Era | Cost (RP) | Prereqs | Unlocks / Bonus |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `stone_tools` | Stone Knapping | Stone Age | `18` | None | Storage Yard + `+35%` harvest/dig speed |
| `silviculture` | Seedcraft | Stone Age | `22` | None | `PlantSeedAction` + `+40%` tree/berry growth |
| `timber_framing` | Timber Carpentry | Timber Age | `30` | `stone_tools` | Timber Cottages (warm resting) |
| `deep_mining` | Deep Mining | Timber Age | `34` | `stone_tools` | Copper & Iron Ore excavation + deep seam prospecting |
| `hearth_baking` | Hearth Baking | Timber Age | `34` | `timber_framing` | Red Market Bakery + `BakeAtMarketAction` |
| `metallurgy` | Iron Smelting | Iron Age | `45` | `deep_mining`, `timber_framing` | Green Village Forge + `+40%` tool speed |

## Geological Digging & Mining (`scripts/world/mine_node.gd`)

- Surface **Stone Outcrops** (`GRANITE`, `LIMESTONE`) are minable from Frame 0 (`required_tech = ""`), yielding `Stone` and spawning Jolt `RadialBody` mineral chunks.
- **Copper** and **Iron** veins require `deep_mining`; depleting a surface Granite Outcrop once `deep_mining` is unlocked uncovers an **Uncovered Copper Seam** beneath it (`strata_depth += 1`).
- Villagers run `MineResourceAction -> DeliverMineralAction` to supply `stone_stock` and `ore_stock` for construction.

## Realistic Tree & Berry Lifecycle (`tree_entity.gd`, `bush_entity.gd`)

- Every tree tracks `species` (`Oak`, `Pine`, `Wildwood`), `age_days`, `stage` (`SEED` Sprout -> `SAPLING` -> `MATURE` -> `ANCIENT` -> decaying `STUMP`), `soil_fertility`, `moisture`, `generation`, and `seeds_dropped`.
- Growth speed scales by local cell fertility (`PlanetTerrain.get_cell_info`) and `TechTree.get_growth_mult()`.
- Mature & Ancient trees periodically disperse natural `SEED` `TreeEntity` sprouts (`generation + 1`) onto nearby fertile, unblocked soil outside the village plaza. Felling a mature/ancient tree turns it into a decomposing `STUMP` and drops 1–2 seeds.
- Berry bushes track `berries_count` (`0..4`), `age_days`, and continuous regrowth scaled by soil fertility.

## Multi-Stage Construction & Roles

- Starter roles: **Urist (`Woodcutter`)**, **Mina (`Gatherer`)**, **Bram (`Miner`)**, **Sera (`Tinkerer`)**, and **Dorn (`Firekeeper`)**.
- Queue structures manually via **Build** (`Canvas Tent`, `Storage Yard`, `Timber Cottage`, `Market Bakery`, `Village Forge`), or let the colony auto-stake newly unlocked milestone landmarks. Villagers dynamically plan gathering (`ChopTree`, `MineResource`), hauling (`wood`/`stone`/`ore`), and hammering (`BuildStructureAction`) until operational.
- `BakeAtMarketAction` and `WorkAtForgeAction` unlock seamlessly in GOAP as soon as Market Bakery and Village Forge complete.
