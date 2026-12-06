# Lighting, Shaders & VFX

SimFish drives day, golden sunset/dawn terminator belts, and starry night **dynamically through real orbital geometry** around an actual 3D Sun, paired with **soft PCF13 `4096x4096` orthogonal & positional shadows** and a **multi-bounce WebGL2 Global Illumination approximation** (`GL Compatibility` / WebGL2, `4x MSAA`, `TONE_MAPPER_ACES`).

## Dynamic 3D Orbiting Sun (`scripts/world/village_lighting.gd`)

- **Floating-Origin Orbital Mechanics**: The planet stays centered at `Vector3.ZERO` (`BASE_RADIUS = 24.0`, preserving Jolt collision precision and `AStar3D` navigation) while the tilted orbital frame (`ORBIT_RADIUS = 136.0`, `ORBIT_AXIS_U`, `ORBIT_AXIS_V`, `ORBIT_PERIOD_SECONDS = 120.0`) moves `_solar_origin` (`SunBody` with `SUN_RADIUS = 8.5` + `SunCorona` `r = 16.0` + `128`-segment `OrbitTrack`) continuously around it (`orbit_angle`). `time_of_day` is strictly derived from `orbit_angle`.
- **Constant True Sun Key (`SunKeyLight`, `DirectionalLight3D`)**: Aimed directly from `sun_world_pos` toward `Vector3.ZERO` (`light_color = Color(1.0, 0.94, 0.84)`, `light_energy = 1.38`). The Sun never artificially turns off — half the globe is always sunlit while the opposite hemisphere sits in real planetary shadow.
- **Soft 4096px PCF13 Shadows**:
  - Uses `directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL` at `4096x4096` desktop (`2048` mobile, `soft_shadow_filter_quality = 4` PCF13 on both directional & positional shadows, `light_angular_distance = 1.6`, `shadow_bias = 0.022`, `shadow_normal_bias = 0.42`, `shadow_blur = 2.60`, `directional_shadow_pancake_size = 22.0`).
  - `VillageLighting.set_camera_distance()` dynamically tightens `directional_shadow_max_distance` (`40.0m` to `142.0m`) to match `RtsCamera` zoom (`MIN_ZOOM = 31.5..112.0`) so trees, cottages, and villagers cast soft, velvety penumbras.
  - Non-opaque ocean spheres (`PlanetOcean`) and high-altitude `OrbitingClouds` disable shadow casting (`SHADOW_CASTING_SETTING_OFF`) to keep terrain & building shadows clean.
- **Starlight Fill, Tangent Bounce & Localized Village Practicals**:
  - `StarlightFillLight` aims opposite `-sun_world_dir` (`Color(0.36, 0.54, 0.90)`, `light_energy = 0.22`) so shadows and the night hemisphere stay legible in cool indigo contrast.
  - `TangentBounceLight` adds subtle warm sunlit-side underside bounce (`Color(0.62, 0.72, 0.44)`, `light_energy = 0.16`).
  - Village practicals — stationary soft-shadow **Village Hearth** `OmniLight3D` (`omni_range <= 8.6m`, `shadow_blur = 2.60`, gentle `±7%` organic breathing, with `cast_shadow = OFF` on the hearth pit & wooden tripod stand meshes to eliminate self-shadow spikes), glowing **Cottage Windows** & **Porch Lights**, **Lantern Posts** (`omni_range = 5.2m`), **Forge Embers**, daytime **`AmbientSunMotes`**, and spherical **`NightFireflies`** (`R = 16.2`) — respond organically to the North Cap's actual dot product with `sun_dir` (`VILLAGE_UP.dot(sun_dir)`).
  - **Camera-Hemisphere Culling**: `VillageLighting.update_camera_culling(cam_pos)` and `WeatherSystem.update_camera_culling(cam_pos)` automatically disable far-hemisphere campfire shadow casters (`VILLAGE_UP.dot(cam_dir) > -0.15`) and off-hemisphere storm rain particles (`st_dir.dot(cam_dir) > -0.25`) every frame to preserve WebGL2 draw-call and fillrate budgets.

## Custom Stylized Shader Suite (`shaders/`)

Every planetary and sky shader reads `global uniform vec3 sun_world_dir` updated via `RenderingServer.global_shader_parameter_set("sun_world_dir", sun_dir)`:
1. **`sun_surface.gdshader`, `sun_corona.gdshader` & `orbit_track.gdshader`**:
   - Animated HDR plasma granulation on the 3D `SunCore`, smooth additive Fresnel glow on `SunCorona` (`r = 12.2`), and a subtle `OrbitTrack` ribbon that fades smoothly near the planet (`18m..34m`).
2. **`stylized_sky.gdshader` (`shader_type sky`)**:
   - Deep-space cosmic backdrop with subtle nebula ribbon, twinkling starfield, and gentle atmospheric-space solar glare behind the real 3D Sun.
3. **`planet_atmosphere.gdshader`**:
   - Soft additive Fresnel rim around radius `27.6` (`64x32` mesh, `render_priority = -6` ordered between `OrbitTrack` `-7` and `PlanetOcean` `-2`) shifting naturally per fragment from sunlit azure (`sun_dot > 0`) through sunset coral-orange (`sun_dot ~ 0`) to deep-space indigo (`sun_dot < 0`) via explicit `sun_dir` uniform.
4. **`planet_voxel.gdshader`, `stylized_prop.gdshader`, `foliage_wind.gdshader` (WebGL2 Planetary GI, Moisture Biomes & Weather Wind)**:
   - `planet_voxel.gdshader` samples a live `64x32` equirectangular `moisture_map` (`R = moisture`, `G = wetness`, `B = temperature`) to blend lush grass smoothly into `Dry Savanna` ochre and `Arid Desert` sand while darkening & glossing rain-soaked tiles, and dynamically tints ground bounce radiosity (`bounce_tint`) by local biome climate in `light()`.
   - **Spherical Aerial-Perspective Planetary Fog**: `planet_voxel.gdshader`, `stylized_prop.gdshader`, `foliage_wind.gdshader`, and `planet_water.gdshader` sample `global uniform float fog_density` (driven smoothly between `0.20` and `0.44` by `WeatherSystem`) to apply sunlit azure/sunset limb haze along grazing planetary horizons and distance without washing out the starry night hemisphere.
   - `foliage_wind.gdshader` reads `global uniform float weather_wind` alongside `WeatherSystem` to amplify canopy sway during storms.
   - Feather `ATTENUATION` via `smoothstep(0.04, 0.96, ATTENUATION)` and blend Lambertian + wrap diffuse for smooth matte shading without harsh cel-lines.
   - **Daytime Hemispheric Sky Dome GI**: Uses view-space planet normal (`planet_up_v`) so shadowed areas and upper surfaces receive cool sky-blue (shifting to twilight lavender) bounce scaled by vertex AO and planetary `horizon_mask`.
   - **1-Bounce Sunlit Terrain Color-Bleed Radiosity**: Downward- and side-facing surfaces receive warm grass-green / golden earth light bounced upward from sunlit ground (`ground_gi` / `bounce_gi`), illuminating villagers, eaves, cliffs, and tree undersides.
   - **Foliage Subsurface Translucency**: `foliage_wind.gdshader` adds backlit view-to-sun olive-gold leaf glow (`pow(max(dot(VIEW, -LIGHT), 0.0001), 3.0)`), plus warm wrapped point-light illumination on all shaders.
   - **Night Preservation**: `horizon_mask` keeps the night hemisphere cleanly dark and starry unless lit by Hearth/Windows/Forge practicals.
5. **`planet_water.gdshader`, `stylized_clouds.gdshader`**:
   - Per-vertex `horizon_mask`, warm Rayleigh `twilight` glow synchronized to `sun_world_dir`, enhanced stylized wave-crest whitecaps (`crest * 0.50`), and matching `fog_density` planetary haze.
6. **`post_grade.gdshader` (`shader_type canvas_item`)**:
   - Fullscreen split-tone, soft S-curve (`0.08`) preserving shadow penumbra gradients, and subtle vignette on `CanvasLayer` (`layer = 0`).

## VFX Architecture (`scripts/world/vfx_factory.gd`)

- Uses **native `CPUParticles3D` textured with Kenney `particle-pack` sprites** (`flame_01`, `smoke_04`, `spark_01`, `circle_05`, `star_07`, `dirt_01`), avoiding Web `dlink` dependencies for clean single-threaded GitHub Pages execution with built-in **Jolt Physics**.
- One-shot bursts (`spawn_burst` supporting `chop`, `forage`, `stoke`, `social`, `sleep`, `eat`, `splash` for shoreline fishing, and `step` presets) align their emission transform to `world_pos.normalized()`; chimney smoke and hearth flames use `local_coords = true`; `create_ambient_motes()` (`AmbientSunMotes`) drifts warmly across the sunlit hemisphere while `NightFireflies` orbit after dusk; soft radial contact shadows (`attach_contact_shadow`) ground villagers and props along the local planet tangent.
- **Instanced Ground Foliage & Pebbles (`ColonyWorld._build_instanced_ground_details`)**: Up to `120` low-poly grass tufts (`GrassBladesMultiMesh`) and `80` terrain pebbles (`TerrainPebblesMultiMesh`) render via single-draw-call `MultiMeshInstance3D` batches with shadow casting disabled for WebGL2 efficiency.
