# Camera, Interaction & UI

## Quaternion Globe RTS Camera (`scripts/camera/rts_camera.gd`)

Hierarchy: `RtsCamera (Node3D)` -> rotated via gimbal-lock-free quaternions (`_target_rot` / `_curr_rot`) -> `Camera3D`.
- **Globe Pan / Glide**: `WASD`, Arrow keys, Middle-Mouse drag, or `Shift + Right-Mouse` drag rotate the camera's local forward/right axes as quaternion turns around the planet center, letting you glide continuously around all 360° of the globe pole-to-pole.
- **Orbit & Tilt**: Right-Mouse drag or `Q`/`E` adjust yaw around the local planet normal and pitch between `MIN_PITCH_DEG = 16.0` and `MAX_PITCH_DEG = 76.0`.
- **Zoom**: Mouse wheel or trackpad gestures smoothly interpolate distance between `MIN_ZOOM = 6.5` and `MAX_ZOOM = 28.0`, with `set_overview_zoom()` framing the full planet cleanly.
- **Follow Mode**: Double-clicking a colonist or pressing `F` smoothly tracks the colonist's spherical orientation around the globe until unlocked by panning or `Esc`.
- **UI Respect**: Camera scroll/click inputs yield whenever `get_viewport().gui_get_hovered_control() != null`.

## Radial Jolt Raycast Selection & Drag-and-Drop (`scripts/world/npc_interaction.gd`)

- **Hover & Selection**: Casts Jolt physics rays on collision layer `2` (`NpcAgent`) to highlight hovered colonists (teal ring oriented to the local surface tangent) and select clicked colonists (gold ring).
- **Spherical Drag-and-Drop**: Moving more than `6px` with Left-Mouse held raycasts against the planet sphere/terrain, lifts the colonist `1.85m` radially outward along `up_dir`, tilts their model proportionally to drag velocity, projects a surface-tangent drop ring on the curved ground below, and displays a contextual drop hint (`Drop at Bedroll`, `Drop at Food Pantry`, `Drop at Campfire`, `Drop near <Name>`, etc.).
- **Radial Landing & Reprioritization**: Releasing hands control back to inward radial planet gravity, triggering squash-and-stretch + radial landing dust VFX on surface contact (`is_on_floor()`), followed by an immediate contextual GOAP replan.

## Minimalist Kenney UI (`scripts/ui/`)

- `kenney_theme_builder.gd` constructs a `Theme` solely from Kenney assets (`ui-pack-rpg-expansion`, `game-icons`, `board-game-icons`, and `Kenney Future Narrow.ttf`) with zero default unstyled Godot buttons.
- `colony_hud.gd` lives on `CanvasLayer` `layer = 2` (above the `layer = 0` `post_grade` overlay) with a compact top-left status & speed bar (`Time`, `Campfire`, `Food`, `Pause`, `1x`, `2x`, `?` help toggle) and an on-demand Character Inspector (`Food`, `Rest`, `Warm`, `Chat` bars + live GOAP `Goal`, `Doing`, `Plan`, and `Carrying` readouts).
- Layout containers use `MOUSE_FILTER_IGNORE` so 3D clicks and drags are never swallowed by invisible spacers, and reflow vertically below `680px` width to stay within desktop and mobile viewports (`1280x720`, `465x828`, `360x640`).
