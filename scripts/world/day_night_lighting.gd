class_name DayNightLighting
extends Node3D
## Dynamic 3D Voxel GI + soft directional sun/moon shadows + flickering campfire & dusk/night lanterns.

const DAY_CYCLE_SECONDS: float = 120.0

var time_of_day: float = 15.5
var time_scale: float = 1.0

var _sun_light: DirectionalLight3D
var _world_env: WorldEnvironment
var _sky_mat: ProceduralSkyMaterial
var _env: Environment
var _campfire_light: OmniLight3D
var _campfire_particles: Dictionary = {}
var _lantern_entries: Array[Dictionary] = []
var _fireflies: CPUParticles3D
var _flicker_t: float = 0.0
var _campfire_fuel: float = 78.0

var gi_volume: VoxelGiVolume
var _gi_materials: Array[ShaderMaterial] = []


func _ready() -> void:
	_setup_environment()
	_setup_lights()
	_apply_lighting(0.0)


func _setup_environment() -> void:
	_sky_mat = ProceduralSkyMaterial.new()
	_sky_mat.sky_curve = 0.16
	_sky_mat.ground_curve = 0.12
	_sky_mat.sun_angle_max = 18.0
	_sky_mat.sun_curve = 0.14

	var sky := Sky.new()
	sky.sky_material = _sky_mat

	_env = Environment.new()
	_env.background_mode = Environment.BG_SKY
	_env.sky = sky
	# Keep flat constant ambient minimal so spatially varying 3D Voxel GI dominates shadow fill!
	_env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	_env.ambient_light_color = Color(0.24, 0.30, 0.45)
	_env.ambient_light_energy = 0.08
	_env.tonemap_mode = Environment.TONE_MAPPER_ACES
	_env.tonemap_exposure = 0.90
	_env.adjustment_enabled = true
	_env.adjustment_contrast = 1.06
	_env.adjustment_saturation = 1.06
	_env.glow_enabled = true
	_env.glow_intensity = 0.34
	_env.glow_bloom = 0.10
	_env.glow_hdr_threshold = 1.28
	_env.fog_enabled = false

	_world_env = WorldEnvironment.new()
	_world_env.name = "WorldEnvironment"
	_world_env.environment = _env
	add_child(_world_env)


func _setup_lights() -> void:
	_sun_light = DirectionalLight3D.new()
	_sun_light.name = "SunMoonKeyLight"
	_sun_light.shadow_enabled = true
	_sun_light.shadow_bias = 0.025
	_sun_light.shadow_normal_bias = 0.95
	_sun_light.shadow_blur = 1.6
	_sun_light.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	_sun_light.directional_shadow_max_distance = 40.0
	add_child(_sun_light)


func set_gi_volume(vol: VoxelGiVolume) -> void:
	gi_volume = vol
	for mat in _gi_materials:
		if is_instance_valid(mat):
			_bind_gi_textures(mat)
	_apply_lighting(0.0)


func register_gi_material(mat: ShaderMaterial) -> void:
	if mat == null or _gi_materials.has(mat):
		return
	_gi_materials.append(mat)
	_bind_gi_textures(mat)
	_apply_lighting(0.0)


func _bind_gi_textures(mat: ShaderMaterial) -> void:
	if gi_volume == null:
		return
	if gi_volume.bounce_sky_tex != null:
		mat.set_shader_parameter("gi_bounce_tex", gi_volume.bounce_sky_tex)
	if gi_volume.local_light_tex != null:
		mat.set_shader_parameter("gi_local_tex", gi_volume.local_light_tex)


func bind_campfire(campfire_node: Node3D) -> void:
	_campfire_light = OmniLight3D.new()
	_campfire_light.name = "CampfireOmniLight"
	_campfire_light.position = Vector3(0, 0.78, 0)
	_campfire_light.light_color = Color(1.0, 0.50, 0.16)
	_campfire_light.light_energy = 2.5
	_campfire_light.omni_range = 12.5
	_campfire_light.omni_attenuation = 1.35
	_campfire_light.shadow_enabled = true
	_campfire_light.shadow_bias = 0.08
	campfire_node.add_child(_campfire_light)
	_campfire_particles = VfxFactory.create_campfire_bundle(campfire_node)


func bind_fireflies(parent: Node3D) -> void:
	_fireflies = VfxFactory.create_fireflies(parent)


func register_lantern(lantern_node: Node3D) -> void:
	var light := OmniLight3D.new()
	light.position = Vector3(0, 1.72, 0)
	light.light_color = Color(1.0, 0.70, 0.32)
	light.light_energy = 0.0
	light.omni_range = 6.2
	light.omni_attenuation = 1.35
	light.shadow_enabled = false
	lantern_node.add_child(light)

	var bulb := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.09
	sphere.height = 0.18
	bulb.mesh = sphere
	bulb.position = Vector3(0, 1.34, 0)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(1.0, 0.85, 0.50)
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.65, 0.22)
	mat.emission_energy_multiplier = 0.0
	bulb.material_override = mat
	lantern_node.add_child(bulb)

	_lantern_entries.append({"light": light, "mat": mat})


func set_campfire_fuel(fuel: float) -> void:
	_campfire_fuel = clampf(fuel, 0.0, 100.0)


func advance_time_hours(hours: float) -> void:
	time_of_day = fmod(time_of_day + hours + 24.0, 24.0)
	_apply_lighting(0.0)


func step(delta: float) -> void:
	if time_scale > 0.0:
		time_of_day = fmod(time_of_day + (delta * time_scale * 24.0) / DAY_CYCLE_SECONDS, 24.0)
	_flicker_t += delta * (1.0 if time_scale <= 0.0 else time_scale)
	_apply_lighting(delta)


func is_night() -> bool:
	return time_of_day < 6.0 or time_of_day >= 19.0


func get_night_factor() -> float:
	if time_of_day >= 7.5 and time_of_day <= 17.2:
		return 0.0
	if time_of_day < 5.2 or time_of_day > 19.8:
		return 1.0
	if time_of_day < 7.5:
		return 1.0 - smoothstep(5.2, 7.5, time_of_day)
	return smoothstep(17.2, 19.8, time_of_day)


func get_time_string() -> String:
	var h := int(floor(time_of_day)) % 24
	var m := int(floor((time_of_day - floor(time_of_day)) * 60.0))
	return "%02d:%02d" % [h, m]


func _apply_lighting(_delta: float) -> void:
	var night_f := get_night_factor()
	var daylight := 1.0 - night_f

	var sun_phase := clampf((time_of_day - 5.5) / 14.0, 0.0, 1.0)
	var pitch_deg: float
	var yaw_deg: float
	if night_f < 0.85:
		pitch_deg = clampf(-lerpf(24.0, 150.0, sun_phase), -150.0, -24.0)
		yaw_deg = lerpf(-52.0, 62.0, sun_phase)
	else:
		pitch_deg = -44.0
		yaw_deg = 132.0
	_sun_light.rotation_degrees = Vector3(pitch_deg, yaw_deg, 0.0)

	var dawn_gold := maxf(0.0, 1.0 - absf(time_of_day - 6.7) / 1.5)
	var dusk_gold := maxf(0.0, 1.0 - absf(time_of_day - 18.0) / 1.8)
	var golden := clampf(maxf(dawn_gold, dusk_gold), 0.0, 1.0)

	var noon_col := Color(1.0, 0.92, 0.76)
	var gold_col := Color(1.0, 0.56, 0.28)
	var moon_col := Color(0.48, 0.64, 0.96)
	_sun_light.light_color = noon_col.lerp(gold_col, golden).lerp(moon_col, night_f)
	_sun_light.light_energy = lerpf(0.32, 0.95, daylight)

	# Keep constant ambient low; spatial 3D Voxel GI supplies true sky & bounce illumination
	_env.ambient_light_color = Color(0.24, 0.30, 0.45).lerp(Color(0.06, 0.09, 0.20), night_f)
	_env.ambient_light_energy = lerpf(0.06, 0.09, daylight)

	# Luminous sky & lower hemisphere mist around the floating island (no black void backdrop)
	var day_top := Color(0.20, 0.50, 0.86)
	var day_hor := Color(0.68, 0.84, 0.97)
	var gold_top := Color(0.28, 0.34, 0.64)
	var gold_hor := Color(0.96, 0.56, 0.34)
	var night_top := Color(0.03, 0.05, 0.14)
	var night_hor := Color(0.10, 0.15, 0.28)

	_sky_mat.sky_top_color = day_top.lerp(gold_top, golden * 0.8).lerp(night_top, night_f)
	_sky_mat.sky_horizon_color = day_hor.lerp(gold_hor, golden * 0.9).lerp(night_hor, night_f)
	_sky_mat.ground_horizon_color = _sky_mat.sky_horizon_color * 0.88
	_sky_mat.ground_bottom_color = Color(0.46, 0.64, 0.80).lerp(Color(0.42, 0.34, 0.40), golden * 0.7).lerp(Color(0.05, 0.08, 0.17), night_f)

	# Campfire flicker
	var fuel_norm := clampf(_campfire_fuel / 100.0, 0.0, 1.0)
	var flicker := (
		sin(_flicker_t * 7.3) * 0.11
		+ sin(_flicker_t * 13.7 + 1.4) * 0.07
		+ sin(_flicker_t * 21.1 + 0.5) * 0.04
	)
	if is_instance_valid(_campfire_light):
		if _campfire_fuel <= 1.0:
			_campfire_light.light_energy = 0.0
		else:
			var base_energy := lerpf(0.45, 1.15, fuel_norm) + night_f * 2.9 + golden * 0.85
			_campfire_light.light_energy = maxf(0.25, base_energy * (1.0 + flicker))
			_campfire_light.omni_range = lerpf(6.5, 13.0, fuel_norm) + night_f * 2.2
			_campfire_light.position = Vector3(
				sin(_flicker_t * 9.1) * 0.035,
				0.82 + cos(_flicker_t * 11.3) * 0.025,
				cos(_flicker_t * 8.4) * 0.035
			)

	if not _campfire_particles.is_empty():
		var active := _campfire_fuel > 1.0
		var flames: CPUParticles3D = _campfire_particles["flames"]
		var embers: CPUParticles3D = _campfire_particles["embers"]
		var smoke: CPUParticles3D = _campfire_particles["smoke"]
		flames.emitting = active
		embers.emitting = active
		smoke.emitting = active
		flames.scale = Vector3.ONE * lerpf(0.45, 1.15, fuel_norm)

	var lantern_t := smoothstep(0.15, 0.78, maxf(night_f, golden * 0.55))
	var lantern_energy := lantern_t * (2.4 + flicker * 0.45)
	for entry in _lantern_entries:
		var l: OmniLight3D = entry["light"]
		var m: StandardMaterial3D = entry["mat"]
		if is_instance_valid(l):
			l.light_energy = lantern_energy
		if m != null:
			m.emission_energy_multiplier = lantern_t * 2.6

	if is_instance_valid(_fireflies):
		_fireflies.emitting = night_f > 0.30

	# Drive real-time 3D Voxel GI uniforms across terrain, foliage, props, and NPCs
	var gi_sky := Color(0.52, 0.70, 1.0).lerp(Color(0.84, 0.52, 0.46), golden * 0.65).lerp(Color(0.14, 0.22, 0.44), night_f)
	var gi_ground := Color(0.24, 0.32, 0.20).lerp(Color(0.30, 0.22, 0.18), golden * 0.6).lerp(Color(0.06, 0.09, 0.14), night_f)
	var sky_e := lerpf(0.28, 0.58, daylight)
	var bounce_e := lerpf(0.04, 0.62, daylight)
	var fire_e := (0.28 + night_f * 0.95 + golden * 0.42) * fuel_norm * (1.0 + flicker * 0.65)
	var lant_e := lantern_t * 0.62

	for mat in _gi_materials:
		if not is_instance_valid(mat):
			continue
		mat.set_shader_parameter("gi_sky_color", gi_sky)
		mat.set_shader_parameter("gi_ground_color", gi_ground)
		mat.set_shader_parameter("gi_sky_energy", sky_e)
		mat.set_shader_parameter("gi_bounce_energy", bounce_e)
		mat.set_shader_parameter("gi_fire_energy", fire_e)
		mat.set_shader_parameter("gi_lantern_energy", lant_e)
