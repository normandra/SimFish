# Lighting, Shaders & VFX

SimFish targets high visual fidelity on **both desktop and single-threaded WebGL2 (HTML5)** using `GL Compatibility` + `4x MSAA` + `TONE_MAPPER_ACES`.

## Dynamic Day/Night Cycle (`scripts/world/day_night_lighting.gd`)

- **Cycle**: Starts at `09:30` (crisp morning sunlight) and completes a 24-hour cycle every `110s` at `1x` simulation speed.
- **Sun & Moon Shadows**: A single shadow-casting `DirectionalLight3D` (`SHADOW_PARALLEL_2_SPLITS`, `shadow_bias = 0.04`, `shadow_normal_bias = 1.25`) arcs across the sky by day, tints warm amber at dawn (`~06:40`) and dusk (`~18:10`), and transitions to cool moonlight at night.
- **Atmosphere**: `ProceduralSkyMaterial` sky/horizon/ground colors interpolate in lockstep with directional light color and exponential distance fog, paired with subtle HDR glow (`glow_intensity = 0.35`, `glow_bloom = 0.18`).
- **Campfire & Lanterns**:
  - Central campfire `OmniLight3D` flickers using three incommensurate sine waves (`7.3 Hz`, `13.7 Hz`, `21.1 Hz`) and scales range (`4.5m..11.8m`) and energy dynamically with `campfire_fuel` (`0..100%`).
  - Three Kenney `lantern.glb` posts fade in smoothly between dusk and night.

## Custom WebGL2-Safe Shaders (`shaders/`)

1. **`diorama_terrain.gdshader`**: Procedural 2-octave value noise blending mossy grass tones, worn dirt paths toward the pantry and sleeping camp, a central dirt clearing around `(0, 0)`, and a subtle diorama rim vignette.
2. **`foliage_wind.gdshader`**: Vertex-space wind sway applied to Kenney `nature-kit` trees and bushes with world-origin phase offsets so foliage sways asynchronously.
3. **`selection_ring.gdshader`**: Additive unshaded dashed ring used for hover (teal), selection (gold), and drop-target preview (green).

## VFX Architecture Decision (Native `CPUParticles3D` vs. Effekseer)

We evaluated `EffekseerForGodot4` against the HTML5/GitHub Pages requirement:
- `EffekseerForGodot4` is a native GDExtension requiring Web dynamic linking (`dlink`) templates and external binary `.efkefc` files authored in the standalone Effekseer GUI tool.
- Meanwhile, Godot 4.7.2's built-in **Jolt Physics** is compiled directly into the single-threaded WebAssembly export template (`web_nothreads_release.zip`), requiring no `dlink` or `Cross-Origin-Opener-Policy` headers on GitHub Pages.
- Therefore, SimFish uses **native `CPUParticles3D` textured with Kenney's `particle-pack` sprites** (`flame_01`, `smoke_04`, `spark_01`, `circle_05`, `star_07`, `dirt_01`) for campfire flames, embers, smoke, wood-chop chips, foraging leaves, social sparkles, sleep puffs, landing dust, and night fireflies—guaranteeing reliable 60fps WebGL2 rendering everywhere.
