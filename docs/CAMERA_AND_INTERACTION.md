# Camera, Universal Inspection & UI

## Planet-Centered Quaternion Camera (`scripts/camera/rts_camera.gd`)

Hierarchy: `RtsCamera (Node3D fixed at Vector3.ZERO, quaternion = _curr_rot)` -> `Camera3D (position = Vector3(0.0, 0.0, _curr_zoom), FOV 46)`.
- **Planet-Centered Zoom**: Mouse wheel or pinch/trackpad zooming scales `_target_zoom` smoothly between `MIN_ZOOM = 21.5` (`6.5m` above `R=15.0` surface) and `MAX_ZOOM = 78.0` (solar-orbit overview), always centered around `Vector3.ZERO`.
- **360° Globe Orbit & Roll**: `WASD`, Arrow keys, `Right-Drag`, or `Middle-Drag` orbit seamlessly pole-to-pole around the planet center; `Q` / `E` roll around the view axis.
- **Universal Focus / Follow (`F` or Double-Click)**: Focuses smoothly on **any** selected entity (`NpcAgent`, `TreeEntity`, `BushEntity`, `MineNode`, or `BuildingEntity`) via shortest-arc quaternion slerp until unlocked by orbiting or `Esc`.
- **UI Respect**: Camera scroll/click inputs yield whenever `get_viewport().gui_get_hovered_control() != null`.

## Universal Raycast Selection & Villager Drag-Drop (`scripts/world/npc_interaction.gd`)

- **Prioritized Dual-Layer Raycast**: Casts Layer `2` (`NpcAgent`, `120.0m` range) first, then Layer `16` (`InspectableEntity` pick colliders carrying `inspect_owner` metadata).
- **Selection & Hover Rings**: Highlights hovered entities (teal) and selected entities (gold) using tangent-aligned `selection_ring.gdshader` quads.
- **Villager Drag-and-Drop**: Left-dragging a `NpcAgent` past `6px` lifts them radially (`+1.85m`), projects a surface drop ring, displays drop context (`Mine`, `Research Stone`, `Construction Site`, `Tree`, `Berry Bush`, `Hearth`, `Bedroll`, or `Villager`), and triggers radial Jolt landing + contextual GOAP replan.

## Minimalist Kenney UI (`scripts/ui/colony_hud.gd`)

- Styled 100% with Kenney assets (`ui-pack-rpg-expansion`, `game-icons`, `board-game-icons`, and `Kenney Future Narrow.ttf`) on `CanvasLayer` `layer = 2`.
- **2-Row Compact `StatusPanel`**:
  - Row 1: Orbit Clock (`+4h`), Hearth Fuel % (`--` until Hearth built), Food stock, Speed (`Pause`, `1x`, `2x`), Help `?`.
  - Row 2: `Pop` counter, `Wood`, `Stone`, `Ore` counters + **Tech** (7 technologies) & **Build** (6 structures) drawer toggles.
- **Collapsible Drawers (`TechPanel`, `BuildPanel`, `HelpPanel`)**: Compact `24px` buttons (`<= 268px` wide) cleanly mutual-exclusive with Inspector on narrow (`< 680px`) mobile screens down to `360x640`.
- **Universal `InspectorPanel` (Top-Right)**: Dynamically renders entity icons, progress bars (`Needs`, `Tree Growth & Fertility`, `Mine Reserves & Hardness`, `Build Progress`), and live stat readouts (`Age`, `Seeds`, `Strata Depth`, `Materials`, or Villager `Goal/Doing/Weapon/Pockets/Bonds`), alongside Focus (`F`) and Close (`Esc`) buttons.
