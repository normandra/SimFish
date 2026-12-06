# Lighting, Shaders & VFX

SimFish drives day, golden sunset/dawn terminator belts, and starry night **dynamically through real orbital geometry** around an actual 3D Sun, paired with **`4096x4096` orthogonal shadows** (`GL Compatibility` / WebGL2, `4x MSAA`, PCF5 filtering, `TONE_MAPPER_ACES`).

## Dynamic 3D Orbiting Sun (`scripts/world/village_lighting.gd`)

- **Floating-Origin Orbital Mechanics**: The planet stays centered at `Vector3.ZERO` (preserving Jolt collision precision and `AStar3D` navigation) while the tilted orbital frame (`ORBIT_RADIUS = 85.0`, `ORBIT_AXIS_U`, `ORBIT_AXIS_V`, `ORBIT_PERIOD_SECONDS = 120.0`) moves `_solar_origin` (`SunBody` with `SUN_RADIUS = 6.5` + `SunCorona` + `128`-segment `OrbitTrack`) continuously around it (`orbit_angle`). `time_of_day` is strictly derived from `orbit_angle`.
- **Constant True Sun Key (`SunKeyLight`, `DirectionalLight3D`)**: Aimed directly from `sun_world_pos` toward `Vector3.ZERO` (`light_color = Color(1.0, 0.94, 0.84)`, `light_energy = 1.38`). The Sun never artificially turns off — half the globe is always sunlit while the opposite hemisphere sits in real planetary shadow.
- **4096px Dynamic Orthogonal Shadows**:
  - Uses `directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL` at `4096x4096` desktop (`2048` mobile, `soft_shadow_filter_quality = 2`, `shadow_bias = 0.015`, `shadow_normal_bias = 0.35`, `shadow_blur = 0.65`, `directional_shadow_pancake_size = 22.0`).
  - `VillageLighting.set_camera_distance()` dynamically tightens `directional_shadow_max_distance` (`23.0m` to `88.0m`) to match `RtsCamera` zoom so village roofs, fences, lampposts, and villagers cast crisp, artifact-free shadows.
  - Non-opaque ocean spheres (`PlanetOcean`) and high-altitude `OrbitingClouds` disable shadow casting (`SHADOW_CASTING_SETTING_OFF`) to keep terrain & building shadows clean.
- **Starlight Fill, Tangent Bounce & Localized Village Practicals**:
  - `StarlightFillLight` aims opposite `-sun_world_dir` (`Color(0.32, 0.48, 0.85)`, `light_energy = 0.22`) so shadows and the night hemisphere stay legible in cool indigo contrast.
  - `TangentBounceLight` adds subtle warm underside bounce (`light_energy = 0.12`).
  - Village practicals — stationary soft-shadow **Village Hearth** `OmniLight3D` (`omni_range <= 8.6m`, `shadow_blur = 1.80`, gentle `±7%` organic breathing, with `cast_shadow = OFF` on the hearth pit & wooden tripod stand meshes to eliminate self-shadow spikes), glowing **Cottage Windows** & **Porch Lights**, **Lantern Posts** (`omni_range = 5.2m`), **Forge Embers**, and spherical **NightFireflies** — respond organically to the North Cap's actual dot product with `sun_dir` (`VILLAGE_UP.dot(sun_dir)`).

## Custom Stylized Shader Suite (`shaders/`)

Every planetary and sky shader reads `global uniform vec3 sun_world_dir` updated via `RenderingServer.global_shader_parameter_set("sun_world_dir", sun_dir)`:
1. **`sun_surface.gdshader`, `sun_corona.gdshader` & `orbit_track.gdshader`**:
   - Animated HDR plasma granulation on the 3D `SunCore`, smooth additive Fresnel glow on `SunCorona` (`r = 12.2`), and a subtle `OrbitTrack` ribbon that fades smoothly near the planet (`18m..34m`).
2. **`stylized_sky.gdshader` (`shader_type sky`)**:
   - Deep-space cosmic backdrop with subtle nebula ribbon, twinkling starfield, and gentle atmospheric-space solar glare behind the real 3D Sun.
3. **`planet_atmosphere.gdshader`**:
   - Soft additive Fresnel rim around radius `14.1` (`64x32` mesh, `render_priority = -6` ordered between `OrbitTrack` `-7` and `PlanetOcean` `-2`) shifting naturally per fragment from sunlit azure (`sun_dot > 0`) through sunset coral-orange (`sun_dot ~ 0`) to deep-space indigo (`sun_dot < 0`) via explicit `sun_dir` uniform.
4. **`planet_voxel.gdshader`, `stylized_prop.gdshader`, `foliage_wind.gdshader`, `planet_water.gdshader`, `stylized_clouds.gdshader`**:
   - View-space `sun_view_dir` identification in `light()` (`is_sun` vs fill/point lights) plus per-vertex planetary horizon masking (`horizon_mask`) and warm Rayleigh terminator glow (`twilight`) so sunlit roofs, cliffs, rippling water, foliage, and clouds transition continuously across the globe while point lights (`Campfire`, lanterns, windows, forge) illuminate the night side cleanly.
5. **`post_grade.gdshader` (`shader_type canvas_item`)**:
   - Fullscreen split-tone, subtle S-curve, and vignette on `CanvasLayer` (`layer = 0`).

## VFX Architecture (`scripts/world/vfx_factory.gd`)

- Uses **native `CPUParticles3D` textured with Kenney `particle-pack` sprites** (`flame_01`, `smoke_04`, `spark_01`, `circle_05`, `star_07`, `dirt_01`), avoiding Web `dlink` dependencies for clean single-threaded GitHub Pages execution with built-in **Jolt Physics**.
- One-shot bursts align their emission transform to `world_pos.normalized()`; chimney smoke and hearth flames use `local_coords = true`; `NightFireflies` orbit in a spherical shell (`R = 12.6`); soft radial contact shadows (`attach_contact_shadow`) ground villagers and props along the local planet tangent.
