# Lighting, Shaders & VFX

SimFish targets high-craft, WebGL2-safe **3D Voxel Global Illumination (GI)** on both desktop and HTML5 using `GL Compatibility`, `4x MSAA`, `2048px` soft directional shadows, and `TONE_MAPPER_ACES`.

## Real-Time 3D Voxel GI (`scripts/world/voxel_gi_volume.gd`)

Because Godot's Vulkan-only `VoxelGI` and `SDFGI` are unavailable in `GL Compatibility` (WebGL2), SimFish solves its own **28 × 14 × 28 3D Voxel Radiance Volume** (`0.5m` vertical resolution over `y = -3.0m .. +4.0m`) packed into two WebGL2-universal `392 × 28` `RGBA8` horizontal slice-strip `ImageTexture`s:

- **`bounce_sky_tex`**:
  - `A`: 6-pass 3D multi-bounce **sky visibility** (with soft canopy attenuation under trees).
  - `RGB`: 5-pass 3D multi-bounce **sunlit ground color bleed** (warm olive-green above grass, ochre above dirt/sand, slate above stone, aqua above pond).
- **`local_light_tex`**:
  - `R`: 12-pass 3D multi-bounce **campfire radiance** (occluded by solid cliff walls).
  - `G`: 7-pass 3D multi-bounce **lantern radiance**.

Every spatial shader (`voxel_terrain.gdshader`, `foliage_wind.gdshader`, `gi_prop.gdshader`) performs hardware-bilinear + vertical trilinear slice interpolation (`mix(slice0, slice1, fract(slice_f))`) and feeds dynamic sky, ground-bounce, campfire, and lantern indirect illumination into `EMISSION` as time-of-day and campfire fuel evolve.

## Dynamic Day/Night Pipeline (`scripts/world/day_night_lighting.gd`)

- **Cycle**: Starts at `15:30` (warm golden afternoon) and completes a 24-hour cycle every `120s` at `1x`. Clicking the top-left clock button advances `+4h` (`Afternoon -> Sunset -> Night -> Morning`).
- **Soft Key Shadows**: `2048px` `SHADOW_PARALLEL_2_SPLITS` `DirectionalLight3D` (`shadow_blur = 1.6`, `soft_shadow_filter_quality = 3`) over a `40m` frustum.
- **Luminous Backdrop**: `ProceduralSkyMaterial` sky and lower-hemisphere mist smoothly shift from airy blue daytime mist to sunset amber and twilight indigo (eliminating harsh black void behind the diorama).
- **Campfire & Lanterns**: Shadow-casting flickering campfire `OmniLight3D` (`shadow_enabled = true`) plus 3 dusk/night lanterns with emissive bulbs and night fireflies.

## VFX Architecture Decision (Native `CPUParticles3D` vs. Effekseer)

We evaluated `EffekseerForGodot4` against the single-threaded HTML5/GitHub Pages requirement:
- `EffekseerForGodot4` is a native GDExtension requiring Web `dlink` templates and external `.efkefc` binaries.
- Built-in **Jolt Physics** is compiled directly into `web_nothreads_release.zip`, requiring zero `dlink` or `Cross-Origin-Opener-Policy` headers on GitHub Pages.
- SimFish therefore uses **native `CPUParticles3D` textured with Kenney's `particle-pack` sprites** (`flame_01`, `smoke_04`, `spark_01`, `circle_05`, `star_07`, `dirt_01`).
