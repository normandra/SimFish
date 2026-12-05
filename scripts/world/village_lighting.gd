class_name VillageLighting
extends Node3D
## Sculpted 3-directional PBR lighting rig (key sun/moon, cool sky fill, upward ground bounce) + practical warm lights.

const DAY_CYCLE_SECONDS: float = 120.0

var time_of_day: float = 15.75 # Start in golden late afternoon (15:45) for sculptural shadows
var time_scale: float = 1.0

var _sun_light: DirectionalLight3D
var _sky_fill_light: DirectionalLight3D
var _ground_bounce_light: DirectionalLight3D
var _world_env: WorldEnvironment
var _sky_mat: ProceduralSkyMaterial
var _env: Environment

var _campfire_light: OmniLight3D
var _campfire_particles: Dictionary = {}
var _lantern_entries: Array[Dictionary] = []
var _window_entries: Array[Dictionary] = []
var _forge_lights: Array[OmniLight3D] = []
var _fireflies: CPUParticles3D
var _flicker_t: float = 0.0
var _campfire_fuel: float = 78.0


func _ready() -> void:
	_setup_environment()
	_setup_lights()
	_apply_lighting(0.0)


func _setup_environment() -> void:
	_sky_mat = ProceduralSkyMaterial.new()
	_sky_mat.sky_curve = 0.14
	_sky_mat.ground_curve = 0.10
	_sky_mat.sun_angle_max = 16.0
	_sky_mat.sun_curve = 0.12

	var sky := Sky.new()
	sky.sky_material = _sky_mat

	_env = Environment.new()
	_env.background_mode = Environment.BG_SKY
	_env.sky = sky
	_env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	_env.ambient_light_sky_contribution = 0.50
	_env.ambient_light_color = Color(0.28, 0.36, 0.54)
	_env.ambient_light_energy = 0.26

	_env.tonemap_mode = Environment.TONE_MAPPER_ACES
	_env.tonemap_exposure = 0.88
	_env.adjustment_enabled = true
	_env.adjustment_contrast = 1.12
	_env.adjustment_saturation = 1.06

	_env.glow_enabled = true
	_env.glow_intensity = 0.42
	_env.glow_bloom = 0.14
	_env.glow_hdr_threshold = 1.18

	_env.fog_enabled = true
	_env.fog_mode = Environment.FOG_MODE_DEPTH
	_env.fog_depth_begin = 32.0
	_env.fog_depth_end = 85.0
	_env.fog_sky_affect = 0.25

	_world_env = WorldEnvironment.new()
	_world_env.name = "WorldEnvironment"
	_world_env.environment = _env
	add_child(_world_env)


func _setup_lights() -> void:
	# 1. Key Sun / Moon with tight 2048px soft shadows
	_sun_light = DirectionalLight3D.new()
	_sun_light.name = "SunMoonKeyLight"
	_sun_light.shadow_enabled = true
	_sun_light.shadow_bias = 0.02
	_sun_light.shadow_normal_bias = 0.85
	_sun_light.shadow_blur = 1.35
	_sun_light.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	_sun_light.directional_shadow_max_distance = 36.0
	add_child(_sun_light)

	# 2. Cool Sky Fill from opposite azimuth (no shadows)
	_sky_fill_light = DirectionalLight3D.new()
	_sky_fill_light.name = "CoolSkyFillLight"
	_sky_fill_light.shadow_enabled = false
	_sky_fill_light.light_color = Color(0.45, 0.66, 1.0)
	_sky_fill_light.light_energy = 0.34
	add_child(_sky_fill_light)

	# 3. Warm Upward Ground Bounce (aimed UP +28 deg so eaves, chins & shaded cliff sides catch bounced warmth)
	_ground_bounce_light = DirectionalLight3D.new()
	_ground_bounce_light.name = "WarmGroundBounceLight"
	_ground_bounce_light.shadow_enabled = false
	_ground_bounce_light.light_color = Color(0.62, 0.66, 0.40)
	_ground_bounce_light.light_energy = 0.22
	_ground_bounce_light.rotation_degrees = Vector3(28.0, 25.0, 0.0)
	add_child(_ground_bounce_light)


func bind_campfire(campfire_node: Node3D) -> void:
	_campfire_light = OmniLight3D.new()
	_campfire_light.name = "CampfireOmniLight"
	_campfire_light.position = Vector3(0, 0.78, 0)
	_campfire_light.light_color = Color(1.0, 0.50, 0.16)
	_campfire_light.light_energy = 1.2
	_campfire_light.omni_range = 12.0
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
	light.light_color = Color(1.0, 0.70, 0.30)
	light.light_energy = 0.0
	light.omni_range = 6.5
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


func register_window_glow(mat: StandardMaterial3D, porch_light: OmniLight3D = null) -> void:
	_window_entries.append({"mat": mat, "light": porch_light})


func register_forge_light(light: OmniLight3D) -> void:
	_forge_lights.append(light)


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

	# Raking sun angle (pitch -24..-150) and dramatic moonlight angle at night
	var sun_phase := clampf((time_of_day - 5.5) / 14.0, 0.0, 1.0)
	var pitch_deg: float
	var yaw_deg: float
	if night_f < 0.85:
		pitch_deg = clampf(-lerpf(22.0, 152.0, sun_phase), -152.0, -22.0)
		yaw_deg = lerpf(-56.0, 64.0, sun_phase)
	else:
		pitch_deg = -38.0
		yaw_deg = 128.0
	_sun_light.rotation_degrees = Vector3(pitch_deg, yaw_deg, 0.0)
	_sky_fill_light.rotation_degrees = Vector3(-42.0, yaw_deg + 165.0, 0.0)
	_ground_bounce_light.rotation_degrees = Vector3(28.0, yaw_deg + 45.0, 0.0)

	var dawn_gold := maxf(0.0, 1.0 - absf(time_of_day - 6.7) / 1.5)
	var dusk_gold := maxf(0.0, 1.0 - absf(time_of_day - 18.0) / 1.8)
	var golden := clampf(maxf(dawn_gold, dusk_gold), 0.0, 1.0)

	var noon_col := Color(1.0, 0.91, 0.74)
	var gold_col := Color(1.0, 0.56, 0.28)
	var moon_col := Color(0.46, 0.62, 0.96)
	_sun_light.light_color = noon_col.lerp(gold_col, golden).lerp(moon_col, night_f)
	_sun_light.light_energy = lerpf(0.44, 1.24, daylight) * (1.0 - golden * 0.12)

	_sky_fill_light.light_color = Color(0.45, 0.66, 1.0).lerp(Color(0.24, 0.34, 0.66), night_f)
	_sky_fill_light.light_energy = lerpf(0.14, 0.36, daylight)

	_ground_bounce_light.light_color = Color(0.62, 0.66, 0.40).lerp(Color(0.68, 0.46, 0.28), golden * 0.7)
	_ground_bounce_light.light_energy = lerpf(0.03, 0.24, daylight)

	_env.ambient_light_color = Color(0.28, 0.36, 0.54).lerp(Color(0.07, 0.10, 0.22), night_f)
	_env.ambient_light_energy = lerpf(0.15, 0.28, daylight)

	# Sky & luminous mist backdrop
	var day_top := Color(0.22, 0.52, 0.88)
	var day_hor := Color(0.74, 0.86, 0.96)
	var gold_top := Color(0.28, 0.34, 0.64)
	var gold_hor := Color(0.98, 0.56, 0.32)
	var night_top := Color(0.03, 0.05, 0.14)
	var night_hor := Color(0.09, 0.14, 0.26)

	_sky_mat.sky_top_color = day_top.lerp(gold_top, golden * 0.8).lerp(night_top, night_f)
	_sky_mat.sky_horizon_color = day_hor.lerp(gold_hor, golden * 0.9).lerp(night_hor, night_f)
	_sky_mat.ground_horizon_color = _sky_mat.sky_horizon_color * 0.86
	_sky_mat.ground_bottom_color = Color(0.46, 0.64, 0.80).lerp(Color(0.42, 0.34, 0.40), golden * 0.7).lerp(Color(0.05, 0.08, 0.17), night_f)
	_env.fog_light_color = _sky_mat.sky_horizon_color

	# Campfire organic flicker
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
			var base_energy := lerpf(0.55, 1.35, fuel_norm) + night_f * 3.5 + golden * 1.15
			_campfire_light.light_energy = maxf(0.25, base_energy * (1.0 + flicker))
			_campfire_light.omni_range = lerpf(6.5, 13.0, fuel_norm) + night_f * 2.5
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

	# Practical warm dusk/night lights: lanterns, cottage windows & porches, smithy forge
	var warm_practical := smoothstep(0.12, 0.78, maxf(night_f, golden * 0.65))
	var lantern_energy := warm_practical * (2.6 + flicker * 0.45)
	for entry in _lantern_entries:
		var l: OmniLight3D = entry["light"]
		var m: StandardMaterial3D = entry["mat"]
		if is_instance_valid(l):
			l.light_energy = lantern_energy
		if m != null:
			m.emission_energy_multiplier = warm_practical * 2.8

	for win in _window_entries:
		var wm: StandardMaterial3D = win["mat"]
		var pl: OmniLight3D = win["light"]
		if wm != null:
			wm.emission_energy_multiplier = lerpf(0.25, 2.6, warm_practical)
		if pl != null and is_instance_valid(pl):
			pl.light_energy = warm_practical * 1.45

	for fl in _forge_lights:
		if is_instance_valid(fl):
			fl.light_energy = (1.1 + night_f * 1.5) * (1.0 + flicker * 0.8)

	if is_instance_valid(_fireflies):
		_fireflies.emitting = night_f > 0.30
