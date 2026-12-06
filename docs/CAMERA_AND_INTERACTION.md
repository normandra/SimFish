# Camera, Universal Inspection & UI

## Planet-Centered Quaternion Camera (`scripts/camera/rts_camera.gd`)

Hierarchy: `RtsCamera (Node3D fixed at Vector3.ZERO, quaternion = _curr_rot)` -> `Camera3D (position = Vector3(0.0, 0.0, _curr_zoom), FOV 46)`.
- **Planet-Centered Zoom**: Mouse wheel or pinch/trackpad zooming scales `_target_zoom` smoothly between `MIN_ZOOM = 21.5` (`6.5m` above `R=15.0` surface) and `MAX_ZOOM = 78.0` (solar-orbit overview), always centered around `Vector3.ZERO`.
- **360° Globe Orbit & Roll**: `WASD`, Arrow keys, `Right-Drag`, or `Middle-Drag` orbit seamlessly pole-to-pole around the planet center; `Q` / `E` roll around the view axis.
- **Universal Focus / Follow (`F` or Double-Click)**: Focuses smoothly on **any** selected entity (`NpcAgent`, `TreeEntity`, `BushEntity`, `MineNode`, or `BuildingEntity`) via shortest-arc quaternion slerp until unlocked by orbiting or `Esc`.
- **UI Respect**: Camera scroll/click inputs yield whenever `get_viewport().gui_get_hovered_control() != null`.

## Pure Observer Selection & Focus (`scripts/world/npc_interaction.gd`)

- **Observer-Only Model**: Players cannot place buildings, steer tech priorities, or drag villagers around; the simulation runs purely autonomously.
- **Prioritized Dual-Layer Raycast**: Casts Layer `2` (`NpcAgent`, `145.0m` range) first, then Layer `16` (`InspectableEntity` pick colliders carrying `inspect_owner` metadata).
- **Selection & Hover Rings**: Highlights hovered entities (teal) and selected entities (gold) using tangent-aligned `selection_ring.gdshader` quads; double-click or press `F` to follow/focus.

## Minimalist Kenney Observer HUD (`scripts/ui/colony_hud.gd`)

- Styled 100% with Kenney assets (`ui-pack-rpg-expansion`, `game-icons`, `board-game-icons`, and `Kenney Future Narrow.ttf`) on `CanvasLayer` `layer = 2`.
- **2-Row Compact `StatusPanel`**:
  - Row 1: Orbit Clock (`+4h`), Hearth Fuel % (`--` until Hearth built), Food stock, Speed (`Pause`, `1x`, `2x`), Help `?`.
  - Row 2: `Pop`, `Wood`, `Stone`, `Ore` counters + read-only **Tech** & interactive **Bonds** drawer toggles.
- **Collapsible Drawers (`TechPanel`, `RelationshipGraphPanel`, `HelpPanel`)**:
  - Read-only 7-tech census rows displaying highest Era reached across the planet, discovered-tech progress bar, and per-tech knower counts (`knowers/pop`, e.g. `2/6`).
  - **Human Relationship Graph (`RelationshipGraphView`)**: Elliptical node-and-edge canvas plotting all humans (`12.5px` adults, `9.5px` children, weapon pip) with green affinity edges, crimson hostility edges, numeric midpoint pills, hover edge highlighting + directional bond & known-tech count summary (`Name (Weapon, X tech): ...`), and click-to-inspect / double-click-to-focus.
  - All drawers stay `<= 268px` wide and mutually exclusive with `InspectorPanel` on narrow (`< 680px`) mobile screens down to `360x640`.
- **Universal `InspectorPanel` (Top-Right)**: Dynamically renders entity icons, progress bars (`Needs`, `Tree Growth & Hydration`, `Crop Growth & Hydration`, `Mine Reserves & Hardness`, `Build Progress`, `Memorial Age`), live stat readouts (`Age`, `Seeds`, `Strata Depth`, `Materials`, `Harvests`, or Villager `Goal/Doing/HP/Weapon/Knows/Bonds`), and a scrollable **`History`** chronicle (`[D1 15:21] ...`, newest-first up to `40` stored events per object, including object study, knowledge gifts/trades, migrations, farm harvests, mourning, and Memorial Cairns), alongside Focus (`F`) and Close (`Esc`) buttons.
