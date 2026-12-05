# Lighting, Shaders & VFX

SimFish targets high visual contrast and crisp readability on **both desktop and single-threaded WebGL2 (HTML5)** using `GL Compatibility`, `4x MSAA`, `2048px` directional shadow maps, and `TONE_MAPPER_ACES`.

## 3-Point Day/Night Lighting (`scripts/world/day_night_lighting.gd`)

- **Cycle**: Starts at `15:30` (warm golden afternoon with raking shadows across the voxel terraces) and completes a 24-hour cycle every `120s` at `1x`. Clicking the top-left clock button skips forward `+4h` to preview Afternoon, Sunset, Night, and Morning on demand.
- **Key Sun/Moon (`DirectionalLight3D`)**: Casts `2048px` `SHADOW_PARALLEL_2_SPLITS` shadows across a tight `38m` frustum (`shadow_bias = 0.03`, `shadow_normal_bias = 1.05`). Shifts from warm sunlit gold to deep sunset amber and cool moonlight.
- **Cool Sky Rim Fill (`DirectionalLight3D`, no shadows)** & **Indigo Shadow Ambient**: Opposite-azimuth cool sky bounce paired with `AMBIENT_SOURCE_COLOR` (`Color(0.28, 0.36, 0.54)` day, `Color(0.08, 0.11, 0.24)` night) and zero close-range fog so voxel crevices have crisp warm-vs-cool contrast without milky haze.
- **Shadow-Casting Campfire (`OmniLight3D`)**: Casts real-time flickering shadows (`shadow_enabled = true`, `shadow_bias = 0.08`, 3-frequency sine flicker + subtle positional jitter) scaled by `campfire_fuel` (`0..100%`) and amplified at night.
- **Dusk/Night Lanterns**: Three Kenney `lantern.glb` posts illuminate warm `OmniLight3D` pools and glowing emissive bulbs at dusk and night.
- **Color Grading**: `TONE_MAPPER_ACES` (`exposure = 0.84`), `adjustment_contrast = 1.08`, `adjustment_saturation = 1.08`, and selective HDR glow (`glow_hdr_threshold = 1.28`) so fire, embers, and lantern bulbs glow softly without blowing out sunlit terrain.

## Custom WebGL2-Safe Shaders & Voxel Mesher

1. **`scripts/world/voxel_terrain.gd` + `shaders/voxel_terrain.gdshader`**:
   - Generates a culled `28×28` multi-elevation voxel mesh (`0.5m` step slabs, strata cutaway sides, cobblestone hearth, gravel trails, Western Shelter Bluff, North-East Forest Ridge, South-East Berry Knoll, and sunken pond basin).
   - Packs 11 Kenney `voxel-pack` `128×128` tiles into a mipmapped 2D atlas (alpha-compositing `rock_moss` over `stone` to prevent transparent seams) with `1.5px` UV insets and classic 4-neighbor per-vertex **Voxel Ambient Occlusion** (`AO_CURVE = [0.42, 0.66, 0.84, 1.0]`).
   - Generates an exact Jolt `create_trimesh_shape()` collider on layer `1`.
2. **`shaders/voxel_water.gdshader`**: Gentle wave displacement + dual-scrolling Kenney `water.png` ripples over the sunken pond.
3. **`shaders/foliage_wind.gdshader`**: Vertex-space wind sway on Kenney `nature-kit` trees & bushes, with natural forest-green and bark palette remapping in `colony_world.gd`.
4. **`shaders/selection_ring.gdshader`**: Additive unshaded dashed ring for hover (teal), selection (gold), and drop-target preview (green).

## VFX Architecture Decision (Native `CPUParticles3D` vs. Effekseer)

We evaluated `EffekseerForGodot4` against the HTML5/GitHub Pages requirement:
- `EffekseerForGodot4` is a native GDExtension requiring Web dynamic linking (`dlink`) templates and external binary `.efkefc` files authored in the standalone Effekseer GUI tool.
- Godot 4.7.2's built-in **Jolt Physics** is compiled directly into the single-threaded WebAssembly export template (`web_nothreads_release.zip`), requiring no `dlink` or `Cross-Origin-Opener-Policy` headers on GitHub Pages.
- SimFish therefore uses **native `CPUParticles3D` textured with Kenney's `particle-pack` sprites** (`flame_01`, `smoke_04`, `spark_01`, `circle_05`, `star_07`, `dirt_01`) for campfire flames, embers, smoke, wood-chop chips, foraging leaves, social sparkles, sleep puffs, landing dust, and night fireflies.
