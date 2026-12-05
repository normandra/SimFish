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

## Contextual Drag-and-Drop Reprioritization

When the player drops a colonist near a station or another colonist (`NpcAgent.end_drag`), `ColonyWorld.describe_drop_context` injects a 5-second priority boost for the matching goal (`rest`, `feed`/`stock_food`, `warm`/`stoke_fire`, or `socialize`) and triggers an immediate replan.
