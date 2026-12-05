# GOAP AI & Colony Needs

Colonists think and act autonomously using a **Goal-Oriented Action Planning (GOAP)** loop implemented in `scripts/ai/` and `scripts/npc/npc_agent.gd`.

## Colonist Needs (`0..100`)

| Need | Decay Rate (1x) | Night Multiplier | Recovery |
| :--- | :--- | :--- | :--- |
| `hunger` | `-1.35 / s` | `1.0x` | `+58` upon completing `EatFromPantryAction` |
| `energy` | `-1.05 / s` | `1.45x` | `+14.0 / s` while sleeping at a claimed bedroll |
| `warmth` | `-1.25 / s` | `1.45x` | `+6.5 / s` passively within `3.6m` of lit fire, `+16.5 / s` via `WarmUpAtFireAction` |
| `social` | `-0.95 / s` | `1.0x` | `+15.0 / s` (`+10.0 / s` to partner) via `ChatWithNpcAction` |

## Symbolic World State Keys

Every planning pass builds a compact dictionary from the colonist and `ColonyWorld`:
- `is_hungry`: `hunger < 62.0`
- `is_tired`: `energy < 58.0`
- `is_cold`: `warmth < 60.0`
- `is_lonely`: `social < 58.0`
- `camp_has_food`: `world.food_stock > 0`
- `pantry_stocked`: `world.food_stock >= 4`
- `camp_fire_low`: `world.campfire_fuel < 45.0`
- `fire_stocked`: `world.campfire_fuel >= 52.0`
- `has_wood`: `carried_item == "wood"`
- `has_food_item`: `carried_item == "food"`

## Planner & Multi-Step Action Chains

`GoapPlanner.plan(...)` runs a bounded (`MAX_PLAN_DEPTH = 6`) lowest-cost Dijkstra search from the current symbolic state toward the highest-priority feasible goal.

Examples of emergent multi-step plans:
- **Hungry with empty pantry**: `ForageFoodAction` -> `DeliverFoodAction` (`+2 food_stock`) -> `EatFromPantryAction`.
- **Cold with dying fire**: `ChopWoodAction` -> `StokeCampfireAction` (`+38% fuel`) -> `WarmUpAtFireAction`.
- **Camp upkeep chores**: When survival needs are healthy, colonists proactively run `ForageFoodAction -> DeliverFoodAction` (`Stock Pantry`) or `ChopWoodAction -> StokeCampfireAction` (`Tend Campfire`).

## Voxel Navigation & Jumping (`AStar2D` + Jolt Physics)

Colonists navigate the multi-elevation `VoxelTerrain` using a two-layer movement pipeline:
1. **`AStar2D` Grid Pathfinding (`voxel_terrain.gd`)**: Builds a walkable graph over `[-12..12]` columns (excluding pond water, campfire pit, and pantry footprint) linking 4-directional neighbors up to `1.05m` elevation change and safe `<= 0.55m` diagonal steps.
2. **Jolt Physics Jumping & Stuck Recovery (`npc_agent.gd`)**: When approaching a `0.5m` step slab or `1.0m` voxel ledge, grounded colonists trigger a real Jolt Physics jump (`velocity.y = 6.5` for steps, `8.8` for full ledges) with Kenney `"jump"` animation while preserving horizontal waypoint momentum across the ledge. A `0.85s` progress watchdog triggers a recovery hop and repath if blocked.
3. **3D Arrival Guard**: Actions do not begin until both XZ distance (`<= interaction_range`) and vertical alignment (`abs(y - target.y) <= 0.78`) match, preventing colonists from interacting through cliff walls.

## Professions & Active Village Start

Every villager holds a signature profession (`npc_agent.gd`) and spawns directly at their workplace with an active GOAP plan on Frame 0 (`start_working_immediately()`):
- **Urist (`Lumberjack`)**: Harvests timber on the North-East Forest Ridge and stokes the Village Hearth.
- **Mina (`Forager`)**: Gathers berries on the South-East Orchard and stocks the Market Bakery.
- **Bram (`Blacksmith`)**: Hammers tools with spark bursts at the Green Village Forge (`WorkAtForgeAction`).
- **Sera (`Baker`)**: Bakes bread and maintains food reserves at the Red Market Bakery (`BakeAtMarketAction`).
- **Dorn (`Hearth Keeper`)**: Tends the central Village Hearth and socializes around the square.

Whenever survival needs (`hunger`, `energy`, `warmth`, `social`) drop, GOAP seamlessly interrupts craft work to satisfy urgent survival goals and resumes craft work afterward.

## Contextual Drag-and-Drop Reprioritization

When the player drops a colonist near a station or another colonist (`NpcAgent.end_drag`), `ColonyWorld.describe_drop_context` injects a 5-second priority boost for the matching goal (`rest`, `feed`/`stock_food`, `warm`/`stoke_fire`, or `socialize`) and triggers an immediate replan.
