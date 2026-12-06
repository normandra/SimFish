# GOAP AI & Colony Needs

Colonists think and act autonomously using a **Goal-Oriented Action Planning (GOAP)** loop implemented in `scripts/ai/` and `scripts/npc/npc_agent.gd`, operating across a curved spherical planet.

## Colonist Needs (`0..100`)

| Need | Decay Rate (1x) | Night Multiplier | Recovery |
| :--- | :--- | :--- | :--- |
| `hunger` | `-1.35 / s` | `1.0x` | `+58` upon completing `EatFromPantryAction` |
| `energy` | `-1.05 / s` | `1.45x` | `+14.0 / s` while sleeping at a claimed bedroll |
| `warmth` | `-1.25 / s` | `1.45x` | Passively near lit fire & `+16.5 / s` via `WarmUpAtFireAction` |
| `social` | `-0.95 / s` | `1.0x` | `+15.0 / s` (`+10.0 / s` to partner) via `ChatWithNpcAction` |

## Symbolic World State Keys

Every planning pass builds a compact dictionary from the colonist and `ColonyWorld`:
- `is_hungry`, `is_tired`, `is_cold`, `is_lonely`
- `camp_has_food`: `world.food_stock > 0`
- `pantry_stocked`: `world.food_stock >= 4`
- `camp_fire_low`: `world.campfire_fuel < 45.0`
- `fire_stocked`: `world.campfire_fuel >= 52.0`
- `has_wood`: `carried_item == "wood"`
- `has_food_item`: `carried_item == "food"`

## Planner & Multi-Step Action Chains

`GoapPlanner.plan(...)` runs a bounded (`MAX_PLAN_DEPTH = 6`) lowest-cost Dijkstra search from the current symbolic state toward the highest-priority feasible goal.

Examples of emergent multi-step plans:
- **Hungry with empty bakery/pantry**: `ForageFoodAction` -> `DeliverFoodAction` -> `EatFromPantryAction`.
- **Cold with dying hearth**: `ChopWoodAction` -> `StokeCampfireAction` -> `WarmUpAtFireAction`.
- **Camp upkeep chores**: When survival needs are healthy, colonists proactively run `ForageFoodAction -> DeliverFoodAction` (`Stock Pantry`) or `ChopWoodAction -> StokeCampfireAction` (`Tend Campfire`).

## Spherical Planet Navigation & Radial Jumping (`AStar3D` + Jolt Physics)

Colonists navigate the Cube-Sphere `PlanetTerrain` (`FACE_RES = 12`, `BASE_RADIUS = 11.5`, `STEP_H = 0.55`, `WATER_RADIUS = 11.18`) using a 3D radial pipeline:
1. **Cross-Face `AStar3D` Graph (`planet_terrain.gd`)**: Connects dry surface voxel cells across all 6 cube-sphere faces where `dot_val > 0.968` and `abs(elev_a - elev_b) <= 1`.
2. **Radial Alignment & Jolt Jumping (`npc_agent.gd`)**: Gravity acts inward (`-up_dir`, `up_direction = global_position.normalized()`), orienting each colonist via `PlanetTerrain.get_surface_basis(...)`. Tangential velocity steers along great-circle arcs toward `AStar3D` waypoints; when approaching a stepped terrace or stalled against a ledge, colonists trigger a radial jump along `up_dir` (`"jump"` animation) and repath cleanly if obstructed.
3. **3D Station Arrival**: Station arrival checks separate tangential surface distance from radial height difference relative to planet center so colonists align cleanly with the local curvature.

## Professions & Active Village Start

Every villager holds a signature profession (`npc_agent.gd`) and spawns directly at their workplace on the North Cap village with an active GOAP plan on Frame 0 (`start_working_immediately()`):
- **Urist (`Lumberjack`)**: Harvests timber in the forest and stokes the Village Hearth.
- **Mina (`Forager`)**: Gathers berries from the orchard and stocks the Red Market Bakery (`food_stock = 3` at boot).
- **Bram (`Blacksmith`)**: Hammers tools with spark bursts at the Green Village Forge (`WorkAtForgeAction`).
- **Sera (`Baker`)**: Bakes bread and maintains food reserves at the Red Market Bakery (`BakeAtMarketAction`).
- **Dorn (`Hearth Keeper`)**: Tends the central Village Hearth (`campfire_fuel = 44.0` at boot) and socializes around the square.

Whenever survival needs (`hunger`, `energy`, `warmth`, `social`) drop, GOAP seamlessly interrupts craft work to satisfy urgent survival goals and resumes craft work afterward.

## Contextual Drag-and-Drop Reprioritization

When the player drops a colonist near a station or another colonist (`NpcAgent.end_drag`), `ColonyWorld.describe_drop_context` injects a priority boost for the matching goal (`rest`, `feed`/`stock_food`, `warm`/`stoke_fire`, or `socialize`) and triggers an immediate replan.
