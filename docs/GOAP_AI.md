# GOAP AI, Tech Tree & Ecology

Colonists think and act autonomously using a **Goal-Oriented Action Planning (GOAP)** loop (`scripts/ai/` & `scripts/npc/npc_agent.gd`) while bootstrapping a wild planet from **3 distanced pairs (6 bare-handed primitives)** into emergent tribal groups, families, and Iron Age settlements.

## Colonist Needs (`0..100`)

| Need | Decay Rate (1x) | Night Multiplier | Dawn Recovery -> Upgraded Recovery |
| :--- | :--- | :--- | :--- |
| `hunger` | `-1.20 / s` | `1.0x` | `EatWildBerriesAction` (`+52` & `+1` pocket) / `EatPocketFoodAction` (`+48`) / `StealResourceAction` (`+50`) -> `EatFromPantryAction` (`+58`) |
| `energy` | `-0.95 / s` | `1.45x` | `SleepOnGroundAction` (`+10.5/s`) -> `SleepAtBedAction` (`+14.0/s` / `+17.5/s` in Cottage) |
| `warmth` | `-1.10 / s` | `1.45x` | `HuddleForWarmthAction` (`+10.5/s`) -> `WarmUpAtFireAction` (`+16.5/s`) + passive Hearth aura |
| `social` | `-0.85 / s` | `1.0x` | `ChatWithNpcAction` (`+15.0/s`, `+10.0/s` partner) |

## Per-Human Local Knowledge Tree & Object Research (`scripts/sim/tech_tree.gd`)

Simulation starts in **Dawn Era** (`Oog & Ada`, `Korg & Nara`, `Tuka & Luma` as `Primitive`s with zero tools, zero fire, zero buildings, and `0.70x` bare-hands speed). **Every villager maintains an independent `knowledge: TechTree`** — unlocking a technology on one person never shares it automatically across the planet. Instead, each villager experiments with **physical world objects** matching `study_object` via `ResearchTechAction` (`Study Object`), logging study discoveries on both the villager's and the studied object's History:

| ID | Technology | Era | Cost (RP) | Prereqs | Study Object | Unlocks / Bonus |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| `fire_making` | Discover Fire | Fire Age | `14` | None | `tree` (`TreeEntity`) | `Campfire Hearth` & firelight |
| `stone_tools` | Stone Knapping | Stone Age | `18` | `fire_making` | `stone_mine` (`MineNode`) | Stone Mining (`1.05x` speed), `Stone Axe`, `Camp Stockpile`, `Primitive Shelter` |
| `fishing` | Shoreline Fishing | Stone Age | `16` | `fire_making` | `fish_school` (`FishSchool`) | Unlocks `FishAtShoreAction` coastal fishing |
| `silviculture` | Seedcraft | Stone Age | `22` | `stone_tools` | `bush_or_tree` (`BushEntity` / `TreeEntity`) | `PlantSeedAction` + `+40%` tree/berry growth when researched |
| `agriculture` | Farming | Stone Age | `24` | `silviculture` | `bush_or_tree` (`BushEntity` / `TreeEntity`) | Unlocks `TillFarmPlotAction`, `TendFarmPlotAction`, `HarvestFarmPlotAction` |
| `timber_framing` | Timber Carpentry | Timber Age | `30` | `stone_tools` | `tree` (`TreeEntity`) | `Timber Cottage`s & new villagers |
| `transport` | Carts & Rafts | Timber Age | `28` | `timber_framing` | `tree` (`TreeEntity`) | Unlocks `CraftVehicleAction` (`Hand Cart`, `Outrigger Raft`) |
| `deep_mining` | Deep Mining | Timber Age | `32` | `stone_tools` | `ore_mine` (`MineNode`) | Copper & Iron Ore excavation + deep seam prospecting |
| `hearth_baking` | Hearth Baking | Timber Age | `34` | `timber_framing` | `hearth_or_bush` (`Hearth` / `BushEntity`) | `Market Bakery` + `BakeAtMarketAction` |
| `metallurgy` | Iron Smelting | Iron Age | `45` | `deep_mining`, `timber_framing` | `ore_mine` (`MineNode`) | `Village Forge`, `Iron Axe` & `1.45x` iron tool speed |

## Emergent Knowledge Teaching & Trade (`TeachKnowledgeAction`)

Knowledge spreads organically from human to human instead of globally:
- **Friend Gift (`rel >= 28.0`)**: Knowledgeable adults walk up and teach an unknown prerequisite-met tech to a bonded friend for free, building mutual trust (`+12` / `+15`) and recording `"Taught ... (gift)"` / `"Learned ... (gift)"` in both histories.
- **Food-for-Knowledge Trade (`-25.0 <= rel < 28.0`)**: Neutral neighbors or distant acquaintances with `personal_food >= 1` barter `1` pocket food in exchange for a lesson (`+14` mutual trust), allowing peaceful cross-group diffusion when hunger/scarcity makes knowledge valuable.
- **Rival Refusal (`rel < -25.0`)**: Villagers never share or trade discoveries with bitter rivals.

## Geological Digging & Mining (`scripts/world/mine_node.gd`)

- Surface **Stone Outcrops** require `stone_tools` (*Stone Knapping*), yielding `Stone` and spawning Jolt `RadialBody` mineral chunks.
- **Copper** and **Iron** veins require `deep_mining`; depleting a surface Granite Outcrop once `deep_mining` is unlocked uncovers an **Uncovered Copper Seam** beneath it (`strata_depth += 1`).
- Villagers run `MineResourceAction -> DeliverMineralAction` to supply `stone_stock` and `ore_stock` for construction.

## Extended Tree, Flora Hydration & Weather Lifecycle (`tree_entity.gd`, `bush_entity.gd`, `weather_system.gd`)

- Every tree tracks `species` (`Oak`, `Pine`, `Wildwood`), `age_days`, `stage` (`SEED` Sprout -> `SAPLING` -> `MATURE` -> `ANCIENT` -> decaying `STUMP`), `hydration` (`0..100`), `hydration_state` (`THRIVING` -> `PARCHED` -> `WITHERED` -> `DEAD_SNAG`), `biome_name`, `generation`, and `seeds_dropped`.
- Drifting spherical storm fronts (`WeatherSystem`) rain onto terrain cells to raise live `moisture` & `wetness`, while direct sunlight gradually evaporates unprotected dry zones.
- Drought transitions shift foliage colors toward parched amber/brown, slow or halt berry regrowth and seed dispersal (`0.35x` when `PARCHED`, `0.0x` when `WITHERED`), and log `"Parched by drought"` / `"Revived by rain"` / `"Dried up into dead snag"` in `InspectableEntity` History (`DEAD_SNAG` trees remain choppable for `1` dry wood log).
- Seeds refuse germination in `Arid Desert` terrain (`Biome.ARID_DESERT` / `moisture < 0.25`), while berry bushes (`BushEntity`) similarly track `hydration`, `hydration_state`, and drought-paused fruiting.

## Mortality, Emergent Migration & Agriculture

- **Organic Mortality (`NpcAgent`, `CairnEntity`, Flora)**:
  - Humans track `health` (`0..100`) and organic `max_lifespan_days`. Prolonged starvation (`hunger <= 0`), hypothermia (`warmth <= 0`), fatal combat raids, or elder old age kills a villager cleanly: dropping carried items/food via `PhysicsProps`, leaving an inspectable **Memorial Cairn (`CairnEntity`)** preserving their full `history`, triggering mourning on bonded companions (`rel >= 25`), and **permanently losing unshared local tech** from living memory until rediscovered.
  - Ancient trees (`>= 110` days) fall into decaying stumps, and dead snags / prolonged-withered bushes decompose to enrich host cell `soil_fertility`.
- **Emergent Human Migration (`MigrateToBetterLandAction`)**:
  - `ColonyWorld.evaluate_habitability()` scores local water access, moisture, soil fertility, living flora, active farm plots, and rival threat (`rel <= -20`). Degraded drought clearings push villagers (`< 0.42`) to relocate `home_pos` across `AStar3D` toward healthier biomes, while closely bonded companions (`rel >= 35`) naturally follow toward the same new homeland.
- **Emergent Farming (`FarmPlotEntity`)**:
  - Farmers knowing `agriculture` till watered soil (`TillFarmPlotAction`), sow & irrigate crops (`TendFarmPlotAction`), and harvest `3` food (`HarvestFarmPlotAction`). Plots wilt below `18%` hydration without rain/watering and recover when tended or rained on.
- **Wildlife Ecosystem, Fishing & Vehicles (`AnimalAgent`, `FishSchool`, `VehicleEntity`)**:
  - Animals (`Deer`, `Rabbit`, `Fox`, `Wolf`) form proximity bonds (`-100..+100`), mate with bonded companions (`rel >= 48`), graze flora or drink at shorelines, flee predators, or execute pack-boosted hunts (`resolve_hunt`) leaving carcass drops (`PhysicsProps`). Armed humans can also hunt wildlife (`HuntAnimalAction`).
  - Discovering `fishing` unlocks coastal `FishAtShoreAction` on `FishSchool`s; discovering `transport` unlocks `CraftVehicleAction` building land `Hand Cart`s (`4` cargo) and seagoing `Outrigger Raft`s (`find_water_path`), with unauthorized borrowing dropping owner trust (`-30`).

Tribal behavior is **never hardcoded** (there are no `tribe_id` or `faction_id` fields anywhere in the codebase); instead, it emerges naturally from spatial localization and base simulation rules:

- **Per-Character Relationships (`-100..+100`)**:
  - Passive proximity within `4.8m` gently builds familiarity (`+0.75/s` up to `+48`) among people living together.
  - `ChatWithNpcAction` (`+16.0`) and `HuddleForWarmthAction` (`+10.0`) deepen mutual trust.
  - Sharing surplus pocket berries (`ShareFoodAction`) lifts bonds (`+14..+18`).
- **Reproduction & Child Lifecycle (`ReproduceAction`)**:
  - Healthy, rested adult pairs with mutual affinity `>= 55.0` reproduce (up to `ColonyWorld.MAX_POPULATION = 14`), spawning a smaller child villager (`0.66x` growing smoothly into `1.0x` adult) with strong inherited parent/companion bonds (`+70` parents, `+30` family friends).
- **Weapon Crafting (`CraftWeaponAction`)**:
  - Villagers equip visual Kenney weapons scaling with tech: `Wood Club` (Power `1.65`) -> `Stone Axe` (`stone_tools`, Power `2.35`) -> `Iron Axe` (`metallurgy`, Power `3.25`). Seeing hostile (`<= -18`) neighbors boosts priority on crafting better weapons.
- **Scarcity-Driven Stealing & Collective Defense (`StealResourceAction`)**:
  - When a hungry character has zero pocket berries and no ripe local bushes within `9.5m`, `StealResourceAction` scores potential food-carrying targets strongly toward **lowest relationship** (refusing to target companions `>= 25.0` unless starving `< 8.0`).
  - Combat power + nearby allies (`<= 5.5m` with `rel >= 25.0`, `+0.45` each) determines whether the thief succeeds or is **repelled**, and theft triggers steep negative relationship penalties on both the victim (`-45.0`) and witnesses loyal to the victim (`-24.0`).

- **Per-Character & Per-Object History (`MAX_HISTORY = 40`)**:
  - Every `NpcAgent`, `TreeEntity`, `BushEntity`, `MineNode`, and `BuildingEntity` maintains a timestamped chronicle (`[D<day> HH:MM] ...`) recording births, maturation, weapon crafting, foraging, tree felling, seed dispersal, excavations, deep-seam discoveries, site staking, material deliveries, social bonding, reproduction, and theft raids/defenses.

## Autonomous NPC Construction & Population Growth

- Constructing buildings is **100% NPC-initiated** (players are pure observers with no Build menu). Once an individual adult villager personally knows a building's prerequisite technology, they plan `Plan Construction` (`StakeBuildingAction`) to walk to the next plot and stake a construction site (`hearth`, `stockpile`, `tent_shelter`, `cottage`, `bakery`, `forge`), then gather materials and hammer it to completion (`BuildStructureAction`).
- Completing `Primitive Shelter`s and `Timber Cottage`s adds camp bedrolls and recruits additional specialists alongside organic family reproduction (capped at `ColonyWorld.MAX_POPULATION = 14`).
