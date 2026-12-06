# GOAP AI, Tech Tree & Ecology

Colonists think and act autonomously using a **Goal-Oriented Action Planning (GOAP)** loop (`scripts/ai/` & `scripts/npc/npc_agent.gd`) while bootstrapping a wild planet from **2 bare-handed primitives** up to an Iron Age village.

## Colonist Needs (`0..100`)

| Need | Decay Rate (1x) | Night Multiplier | Dawn Recovery -> Upgraded Recovery |
| :--- | :--- | :--- | :--- |
| `hunger` | `-1.20 / s` | `1.0x` | `EatWildBerriesAction` (`+52`) -> `EatFromPantryAction` (`+58`) |
| `energy` | `-0.95 / s` | `1.45x` | `SleepOnGroundAction` (`+10.5/s`) -> `SleepAtBedAction` (`+14.0/s` / `+17.5/s` in Cottage) |
| `warmth` | `-1.10 / s` | `1.45x` | `HuddleForWarmthAction` (`+10.5/s`) -> `WarmUpAtFireAction` (`+16.5/s`) + passive Hearth aura |
| `social` | `-0.85 / s` | `1.0x` | `ChatWithNpcAction` (`+15.0/s`, `+10.0/s` partner) |

## Dawn-Era-to-Iron-Age Tech Tree (`scripts/sim/tech_tree.gd`)

Simulation starts in **Dawn Era** (`Oog` & `Ada` as `Primitive`s with zero tools, zero fire, zero buildings, and `0.70x` bare-hands speed) immediately experimenting to invent **Discover Fire**:

| ID | Technology | Era | Cost (RP) | Prereqs | Unlocks / Bonus |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `fire_making` | Discover Fire | Fire Age | `14` | None | Unlocks `Campfire Hearth` & firelight |
| `stone_tools` | Stone Knapping | Stone Age | `18` | `fire_making` | Stone Mining (`1.05x` speed), `Camp Stockpile`, `Primitive Shelter` |
| `silviculture` | Seedcraft | Stone Age | `22` | `stone_tools` | `PlantSeedAction` + `+40%` tree/berry growth |
| `timber_framing` | Timber Carpentry | Timber Age | `30` | `stone_tools` | `Timber Cottage`s & new villagers |
| `deep_mining` | Deep Mining | Timber Age | `32` | `stone_tools` | Copper & Iron Ore excavation + deep seam prospecting |
| `hearth_baking` | Hearth Baking | Timber Age | `34` | `timber_framing` | `Market Bakery` + `BakeAtMarketAction` |
| `metallurgy` | Iron Smelting | Iron Age | `45` | `deep_mining`, `timber_framing` | `Village Forge` + `1.45x` iron tool speed |

## Geological Digging & Mining (`scripts/world/mine_node.gd`)

- Surface **Stone Outcrops** require `stone_tools` (*Stone Knapping*), yielding `Stone` and spawning Jolt `RadialBody` mineral chunks.
- **Copper** and **Iron** veins require `deep_mining`; depleting a surface Granite Outcrop once `deep_mining` is unlocked uncovers an **Uncovered Copper Seam** beneath it (`strata_depth += 1`).
- Villagers run `MineResourceAction -> DeliverMineralAction` to supply `stone_stock` and `ore_stock` for construction.

## Realistic Tree & Berry Lifecycle (`tree_entity.gd`, `bush_entity.gd`)

- Every tree tracks `species` (`Oak`, `Pine`, `Wildwood`), `age_days`, `stage` (`SEED` Sprout -> `SAPLING` -> `MATURE` -> `ANCIENT` -> decaying `STUMP`), `soil_fertility`, `moisture`, `generation`, and `seeds_dropped`.
- Mature & Ancient trees disperse natural `SEED` `TreeEntity` sprouts (`generation + 1`) onto nearby fertile, unblocked soil; felling a mature tree turns it into a decomposing `STUMP` and drops 1–2 seeds.
- Berry bushes track discrete fruit counts (`0..4`), `age_days`, and continuous regrowth scaled by soil fertility.

## Multi-Stage Construction & Population Growth

- Constructing `Primitive Shelter`s and `Timber Cottage`s adds camp bedrolls and recruits up to 3 new tribe members (`Urist` / `Miner`, `Mina` / `Gatherer`, `Bram` / `Tinkerer`) so the colony grows organically from **2 to 5 villagers**.
- Queue buildings via **Build** (`Campfire Hearth`, `Camp Stockpile`, `Primitive Shelter`, `Timber Cottage`, `Market Bakery`, `Village Forge`) or let villagers auto-stake milestones as techs unlock.
