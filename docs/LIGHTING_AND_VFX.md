# Lighting, Shaders & VFX

SimFish pairs a custom **WebGL2 (`GL Compatibility`) stylized shader suite** with a **3-Directional + Practical Lights** rig sculpted specifically for a miniature planet diorama (`4x MSAA`, `2048px` soft directional shadows, `TONE_MAPPER_ACES` at `tonemap_exposure = 0.88`).

## 8 Custom Stylized Shaders (`shaders/`)

1. **`stylized_sky.gdshader` (`shader_type sky`)**:
   - Renders the sun disc & soft corona, orbiting crescent/full moon, zenith-to-horizon gradient, twinkling starfield (`day_factor < 0.55`), and subtle cosmic band around the planet.
2. **`planet_atmosphere.gdshader`**:
   - Additive Fresnel outer-wisp glow shell at radius `14.1` around the planet (`cull_front`), softly feathering from bright limb illumination into deep space with sun-aligned day, golden sunset, and cool night rim colors.
3. **`planet_water.gdshader`**:
   - Dual-scrolling Kenney `water.png` ripples and radial vertex waves at `WATER_RADIUS = 11.18`, Fresnel shallow/deep water blend, shoreline foam highlight, specular sparkle, and painterly chromatic `light()` shading.
4. **`planet_voxel.gdshader`**:
   - Combines Kenney `voxel-pack` tile texturing with **procedural micro-bump normal perturbation** from atlas luminance gradients, **per-vertex biome/shore sand tinting** (`(0.82, 0.76, 0.62)` around coves), baked 4-neighbor Voxel AO (`COLOR.a`), and custom `light()` chromatic shadow ramp + horizon rim lighting.
5. **`stylized_prop.gdshader`**:
   - Applied via `ColonyWorld.apply_stylized_materials()` to modular cottages, market stalls, tools, and villagers; preserves texture/albedo/emission properties while unifying shadows and specular rim highlights under the same painterly `light()` response.
6. **`foliage_wind.gdshader`**:
   - Tangent/vertex wind sway + warm translucent `BACKLIGHT` + custom `light()` ramp on Kenney `nature-kit` trees and berry bushes.
7. **`stylized_clouds.gdshader`**:
   - Creamy sunlit / lavender-shadow low-poly shading on 8 orbiting cloud clusters at radius `15.2`.
8. **`post_grade.gdshader` (`shader_type canvas_item`)**:
   - Fullscreen overlay on `CanvasLayer` (`layer = 0`, below the `layer = 2` Kenney HUD) applying subtle warm-highlight / cool-shadow split toning, gentle S-curve contrast, and soft edge vignetting.

## 3-Directional + Practical Light Rig (`scripts/world/village_lighting.gd`)

- **Key Sun / Moon (`SunMoonKeyLight`, `DirectionalLight3D`, shadow-casting)**: Starts in late afternoon (`15:30`–`15:45`, `1.14` day intensity) casting `2048px` soft shadows across the North Cap village and orbits cleanly around the globe through sunset into night (`22:30`) and dawn. Clicking the top-left clock button advances `+4h` on demand.
- **Cool Sky Fill (`CoolSkyFillLight`, `DirectionalLight3D`, no shadows)**: Supplies crisp cool-blue bounce across shadow faces so crevices stay legible without washing out contrast.
- **Warm Upward Bounce (`WarmBounceLight`, `DirectionalLight3D`, no shadows)**: Adds subtle warm bounce on roof eaves and foliage undersides.
- **Local Practical Warm Lights**:
  - Shadow-casting flickering **Village Hearth** `OmniLight3D`.
  - Glowing amber **Cottage Windows**, **Porch Lights**, and **Lantern Posts** illuminating automatically at dusk and night.
  - Warm flickering **Forge Ember** `OmniLight3D` at the Green Village Forge.

## VFX Architecture (`scripts/world/vfx_factory.gd`)

- Uses **native `CPUParticles3D` textured with Kenney `particle-pack` sprites** (`flame_01`, `smoke_04`, `spark_01`, `circle_05`, `star_07`, `dirt_01`), avoiding Web `dlink` dependencies for clean single-threaded GitHub Pages execution with built-in **Jolt Physics**.
- One-shot bursts align their emission transform to `world_pos.normalized()` (local planet zenith); chimney smoke and hearth flames use `local_coords = true`; `NightFireflies` orbit smoothly in a spherical shell (`R = 12.6`); soft radial contact shadows (`attach_contact_shadow`) ground villagers and props along the local planet tangent.
