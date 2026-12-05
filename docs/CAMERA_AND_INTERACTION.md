# Camera, Interaction & UI

## Orbital RTS Camera (`scripts/camera/rts_camera.gd`)

Hierarchy: `RtsCamera (Node3D)` -> `YawPivot` -> `PitchPivot` -> `Camera3D (FOV 46)`.
- **Pan**: `WASD`, Arrow keys, Middle-Mouse drag, or `Shift + Right-Mouse` drag; movement rotates into camera yaw space, scales smoothly with zoom distance, and clamps within `[-13, 13]` X/Z.
- **Orbit**: Right-Mouse drag or `Q`/`E`, with pitch clamped between `24 deg` and `72 deg`.
- **Zoom**: Mouse wheel or trackpad gestures between `7.5m` and `28.0m` with exponential smoothing.
- **Follow Mode**: Double-clicking a colonist or pressing `F` locks the target pivot onto that colonist until unlocked by panning or `Esc`.
- **UI Respect**: Camera scroll/click inputs yield whenever `get_viewport().gui_get_hovered_control() != null`.

## Jolt Raycast Selection & Drag-and-Drop (`scripts/world/npc_interaction.gd`)

- **Hover & Selection**: Casts Jolt physics rays on collision layer `2` (`NpcAgent`) to highlight hovered colonists (teal ring) and select clicked colonists (gold ring).
- **Drag-and-Drop**: Moving more than `6px` with Left-Mouse held lifts the colonist `1.85m` above the ground plane, tilts their model proportionally to drag velocity, renders a ground drop-target ring, and displays a contextual drop hint (`Drop at Bedroll`, `Drop at Food Pantry`, `Drop at Campfire`, `Drop near <Name>`, etc.).
- **Landing & Reprioritization**: Releasing hands control back to Jolt gravity (`GRAVITY = 22.0`), triggering squash-and-stretch + landing dust VFX on floor contact (`is_on_floor()`), followed by an immediate contextual GOAP replan.

## Minimalist Kenney UI (`scripts/ui/`)

- `kenney_theme_builder.gd` constructs a `Theme` solely from Kenney assets (`ui-pack-rpg-expansion`, `game-icons`, `board-game-icons`, and `Kenney Future Narrow.ttf`) with zero default unstyled Godot buttons.
- `colony_hud.gd` places a compact top-left status & speed bar (`Pause`, `1x`, `2x`, `?` help toggle) and an on-demand Character Inspector (`Food`, `Rest`, `Warm`, `Chat` bars + live GOAP `Goal`, `Doing`, `Plan`, and `Carrying` readouts).
- Layout containers use `MOUSE_FILTER_IGNORE` so 3D clicks and drags are never swallowed by invisible spacers, and reflow vertically below `680px` width to stay within mobile and desktop viewports cleanly.
