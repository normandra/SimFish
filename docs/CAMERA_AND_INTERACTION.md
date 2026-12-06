# Camera, Interaction & UI

## Planet-Centered Quaternion Camera (`scripts/camera/rts_camera.gd`)

Hierarchy: `RtsCamera (Node3D fixed at Vector3.ZERO, quaternion = _curr_rot)` -> `Camera3D (position = Vector3(0.0, 0.0, _curr_zoom), FOV 46)`.
- **Planet-Centered Zoom**: Scrolling the mouse wheel or pinch/trackpad zooming scales `_target_zoom` smoothly between `MIN_ZOOM = 17.5` (`6m` above the North Cap village) and `MAX_ZOOM = 68.0` (wide solar-orbit overview). Because `RtsCamera` always pivots at `Vector3.ZERO` and `Camera3D` looks directly along `-Z`, zooming always centers strictly on the planet without framing drift.
- **360° Globe Orbit**: `WASD`, Arrow keys, `Right-Drag`, or `Middle-Drag` rotate `_target_rot` around camera-local tangent axes centered on `Vector3.ZERO`, letting you orbit smoothly over every hemisphere and pole with zero gimbal lock.
- **Roll**: `Q` / `E` roll the view smoothly around the camera view axis.
- **Follow Mode**: Double-clicking a colonist or pressing `F` aligns the radial view axis onto that colonist's spherical direction via shortest-arc quaternion slerp until unlocked by orbiting or `Esc`.
- **UI Respect**: Camera scroll/click inputs yield whenever `get_viewport().gui_get_hovered_control() != null`.

## Radial Jolt Raycast Selection & Drag-and-Drop (`scripts/world/npc_interaction.gd`)

- **Hover & Selection**: Casts Jolt physics rays (`120.0m` range) on collision layer `2` (`NpcAgent`) to highlight hovered colonists (teal ring oriented to the local surface tangent) and select clicked colonists (gold ring).
- **Spherical Drag-and-Drop**: Moving more than `6px` with Left-Mouse held raycasts against the planet sphere/terrain, lifts the colonist `1.85m` radially outward along `up_dir`, tilts their model proportionally to drag velocity, projects a surface-tangent drop ring on the curved ground below, and displays a contextual drop hint (`Drop at Market Bakery`, `Drop at Village Forge`, `Drop at Village Hearth`, `Drop near <Name>`, etc.).
- **Radial Landing & Reprioritization**: Releasing hands control back to inward radial planet gravity, triggering squash-and-stretch + radial landing dust VFX on surface contact (`is_on_floor()`), followed by an immediate contextual GOAP replan.

## Minimalist Kenney UI (`scripts/ui/`)

- `kenney_theme_builder.gd` constructs a `Theme` solely from Kenney assets (`ui-pack-rpg-expansion`, `game-icons`, `board-game-icons`, and `Kenney Future Narrow.ttf`) with zero default unstyled Godot buttons.
- `colony_hud.gd` lives on `CanvasLayer` `layer = 2` (above the `layer = 0` `post_grade` overlay) with a compact top-left status & speed bar (`Time`, `Campfire`, `Food`, `Pause`, `1x`, `2x`, `?` help toggle) and an on-demand Character Inspector (`Food`, `Rest`, `Warm`, `Chat` bars + live GOAP `Goal`, `Doing`, `Plan`, and `Carrying` readouts).
- Layout containers use `MOUSE_FILTER_IGNORE` so 3D clicks and drags are never swallowed by invisible spacers, and reflow vertically below `680px` width to stay within desktop and mobile viewports (`1280x720`, `465x828`, `360x640`).
