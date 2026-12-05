# Lighting, Shaders & VFX

SimFish uses a sculpted **3-Directional PBR + Practical Lights** rig built specifically for crisp depth and contrast on both desktop and WebGL2 (`GL Compatibility`, `4x MSAA`, `2048px` soft directional shadows, `TONE_MAPPER_ACES`).

## 3-Directional PBR Light Rig (`scripts/world/village_lighting.gd`)

- **Key Sun / Moon (`DirectionalLight3D`, shadow-casting)**: Starts at `15:45` (raking late-afternoon angle) casting `2048px` `SHADOW_PARALLEL_2_SPLITS` shadows (`shadow_blur = 1.35`) across a `36m` frustum. Transitions smoothly through golden sunset (`18:15`) to cool moonlight (`22:30`). Clicking the top-left clock button advances `+4h` on demand.
- **Cool Sky Fill (`DirectionalLight3D`, no shadows)**: Opposite-azimuth cool sky light (`Color(0.45, 0.66, 1.0)`) sculpting shadow faces without flattening contrast.
- **Warm Upward Ground Bounce (`DirectionalLight3D`, no shadows, aimed `+28 deg` upward)**: Illuminates downward-facing roof eaves, undersides of foliage canopies, and villager chins with realistic ground-bounce warmth.
- **Sky IBL & Distant Depth Fog**: `AMBIENT_SOURCE_SKY` supplies subtle sky reflections across roofs, tools, and water; `FOG_MODE_DEPTH` (`32m..85m`) keeps the village razor sharp while softening distant edges.
- **Local Practical Warm Lights**:
  - Shadow-casting flickering **Village Hearth** `OmniLight3D`.
  - Glowing amber **Cottage Windows** (`emission` + porch spill `OmniLight3D`) and **Lantern Posts** illuminating automatically at sunset/night.
  - Warm flickering **Forge Ember** `OmniLight3D` at the Village Smithy.

## Beveled Micro-Bumped Shaders & Contact Shadows

1. **`shaders/voxel_terrain.gdshader`**:
   - Pure PBR `ALBEDO` (zero flat `EMISSION` washout) with natural meadow color balance, **procedural micro-bump normal perturbation** derived from atlas tile luminance gradients, **voxel seam bevels**, and baked 4-neighbor Voxel AO fed directly into Godot's `AO` & `AO_LIGHT_AFFECT` channels.
2. **`shaders/foliage_wind.gdshader`**:
   - Vertex-space wind sway + PBR `BACKLIGHT` translucency on Kenney `nature-kit` trees and berry bushes.
3. **Native PBR Materials & Contact Shadows**:
   - All cottages, stalls, props, and colonists use standard Godot PBR `StandardMaterial3D` (`metallic = 0.0`, calibrated roughness) paired with soft radial ground contact shadows (`VfxFactory.attach_contact_shadow`).

## VFX Architecture Decision (Native `CPUParticles3D` vs. Effekseer)

We evaluated `EffekseerForGodot4` against the single-threaded HTML5/GitHub Pages requirement:
- `EffekseerForGodot4` requires Web `dlink` templates and external `.efkefc` binaries.
- Built-in **Jolt Physics** is compiled directly into `web_nothreads_release.zip`, requiring zero `dlink` or `COOP`/`COEP` headers on GitHub Pages.
- SimFish therefore uses **native `CPUParticles3D` textured with Kenney's `particle-pack` sprites** (`flame_01`, `smoke_04`, `spark_01`, `circle_05`, `star_07`, `dirt_01`) for hearth fire, chimney smoke, forge sparks, wood-chop chips, forage bursts, social sparkles, and night fireflies.
