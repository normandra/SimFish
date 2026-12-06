# Camera, Universal Inspection & UI

## Planet-Centered Quaternion Camera (`scripts/camera/rts_camera.gd`)

Hierarchy: `RtsCamera (Node3D fixed at Vector3.ZERO, quaternion = _curr_rot)` -> `Camera3D (position = Vector3(0.0, 0.0, _curr_zoom), FOV 46)`.
- **Planet-Centered Zoom**: Mouse wheel or pinch/trackpad zooming scales `_target_zoom` smoothly between `MIN_ZOOM = 21.5` (`6.5m` above `R=15.0` surface) and `MAX_ZOOM = 78.0` (solar-orbit overview), always centered around `Vector3.ZERO`.
- **360° Globe Orbit & Roll**: `WASD`, Arrow keys, `Right-Drag`, or `Middle-Drag` orbit seamlessly pole-to-pole around the planet center; `Q` / `E` roll around the view axis.
- **Universal Focus / Follow (`F` or Double-Click)**: Focuses smoothly on **any** selected entity (`NpcAgent`, `TreeEntity`, `BushEntity`, `MineNode`, or `BuildingEntity`) via shortest-arc quaternion slerp until unlocked by orbiting or `Esc`.
- **UI Respect**: Camera scroll/click inputs yield whenever `get_viewport().gui_get_hovered_control() != null`.

## Observer Inspection & Minecraft-Style Voxel Digging (`scripts/world/npc_interaction.gd`)

- **Default Observer Model**: Players cannot place buildings, steer tech priorities, or drag villagers around; the colony simulation runs autonomously.
- **Prioritized Dual-Layer Raycast (Inspect Mode)**: Casts Layer `2` (`NpcAgent` & `AnimalAgent`) first, then Layer `16` (`InspectableEntity` pick colliders carrying `inspect_owner` metadata).
- **Minecraft-Style Dig Mode (`Dig` Button / `X` Key / `Esc`)**: Activating **Dig Mode** (`NpcInteraction.set_dig_mode(true)`) switches pointer raycasting to Layer `1` (`PlanetTerrain`), highlights the targeted 3D radial voxel prism with a curved amber wireframe cursor (`_dig_cursor`, crimson on unbreakable `Bedrock`), and breaks individual blocks on left-click (`ColonyWorld.dig_terrain_voxel`) — revealing cave interiors, overhangs, copper/iron ore veins, and particle bursts while immediately rebuilding the touching terrain chunk + Jolt collider and re-grounding overlying entities.
- **Selection & Hover Rings**: Highlights hovered entities (teal) and selected entities (gold) using tangent-aligned `selection_ring.gdshader` quads; double-click or press `F` to follow/focus.

## Translucent Minimalist Observer HUD (`scripts/ui/colony_hud.gd` & `kenney_theme_builder.gd`)

- Styled with a clean dark warm-espresso translucent `StyleBoxFlat` theme (`ThemeDB.fallback_font` mixed-case typography + Kenney vector/pixel icons) on `CanvasLayer` `layer = 2`, intentionally omitting gathered-resource counters to minimize text clutter.
- **Compact Adaptive `StatusPanel`**:
  - Single-row bar (`>= 620px`) wrapping into two neat groups (`< 620px`) containing the Orbit Clock (`+4h`), living human population chip, Speed controls (`Pause`, `1x`, `2x`), **History**, **Bonds**, **Dig** (`X`), **Controls (`?`)**, and **New World (`★`)** triggers.
- **Procedural World Setup Modal (`scripts/ui/world_setup_modal.gd`)**: Opens on boot (and via **New World**) allowing the observer to customize seed, **Planet Size** (`Small` `R=18`, `Medium` `R=24`, `Large` `R=30`), **Wetness** (`Arid`..`Oceanic`), **Starting Life** (`Humans`, `Animals`, `Trees`), and **Starting Era** (`Dawn Era`, `Early Village`, `Thriving Settlement`).
- **Collapsible Drawers (`HistoryPanel`, `RelationshipGraphPanel`, `HelpPanel`)**:
  - **World History Highlights (`HistoryPanel`)**: Displays the planet's chronological milestone feed (`ColonyWorld.world_history`: dawn awakening, discoveries, births, construction, crafting, lessons, migrations, wildlife hunts, conflicts, deaths) with color-coded category icons and click-to-inspect / click-to-focus navigation onto live subjects.
  - **Human & Wildlife Relationship Graph & Family Tree (`RelationshipGraphView` / `FamilyTreeView`)**: Inside the Bonds drawer, toggle between **Bonds** (elliptical affinity/rivalry graph for humans plus optional **Fauna** wildlife) and **Family** (scrollable multi-generation pedigree showing co-parent unions, parent-child brackets, living children, and deceased ancestors linked to their Memorial Cairns), both supporting click-to-inspect and double-click-to-focus.
  - All drawers stay `<= 276px` wide, cap scroll heights cleanly on short landscape (`1075x496`), and remain mutually exclusive with `InspectorPanel` on narrow (`< 680px`) viewports down to `360x640`.
- **Decluttered `InspectorPanel` (Top-Right)**: Dynamically renders entity icons, slim progress bars (`Needs`, `Tree Growth & Hydration`, `Crop Growth & Hydration`, `Fish Stock`, `Vehicle Cargo/Durability`, `Mine Reserves & Hardness`, `Build Progress`, `Memorial Age`), concise contextual stat lines (hiding empty weapon/tech/bond noise), and a scrollable **`Recent History`** chronicle (`[D1 15:21] ...`), alongside Focus (`F`) and Close (`Esc`) buttons.
