class_name DayNightLighting
extends Node3D
## Dynamic day/night sky, ACES tone-mapped sun/moon shadows, flickering campfire light, and night lanterns/fireflies.

const DAY_CYCLE_SECONDS: float = 110.0

var time_of_day: float = 9.5 # Start in bright pleasant morning light
var time_scale: float = 1.0

var _sun_light: DirectionalLight3D
var _world_env: WorldEnvironment
var _sky_mat: ProceduralSkyMaterial
var _env: Environment
var _campfire_light: OmniLight3D
var _campfire_particles: Dictionary = {}
var _lantern_lights: Array[OmniLight3D] = []
var _fireflies: CPUParticles3D
var _flicker_t: float = 0.0
var _campfire_fuel: float = 78.0


func _ready() -> void:
	_setup_environment()
	_setup_sun_light()
	_apply_lighting(0.0)


func _setup_environment() -> void:
	_sky_mat = ProceduralSkyMaterial.new()
	_sky_mat.sky_curve = 0.16
	_sky_mat.ground_curve = 0.09
	_sky_mat.sun_angle_max = 18.0
	_sky_mat.sun_curve = 0.14

	var sky := Sky.new()
	sky.sky_material = _sky_mat

	_env = Environment.new()
	_env.background_mode = Environment.BG_SKY
	_env.sky = sky
	_env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	_env.ambient_light_sky_contribution = 0.38
	_env.tonemap_mode = Environment.TONE_MAPPER_ACES
	_env.tonemap_exposure = 0.72
	_env.glow_enabled = true
	_env.glow_intensity = 0.22
	_env.glow_bloom = 0.06
	_env.glow_hdr_threshold = 1.45
	_env.fog_enabled = true
	_env.fog_density = 0.0055
	_env.fog_sky_affect = 0.35

	_world_env = WorldEnvironment.new()
	_world_env.name = "WorldEnvironment"
	_world_env.environment = _env
	add_child(_world_env)


func _setup_sun_light() -> void:
	_sun_light = DirectionalLight3D.new()
	_sun_light.name = "SunMoonLight"
	_sun_light.shadow_enabled = true
	_sun_light.shadow_bias = 0.04
	_sun_light.shadow_normal_bias = 1.25
	_sun_light.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	_sun_light.directional_shadow_max_distance = 52.0
	add_child(_sun_light)


func bind_campfire(campfire_node: Node3D) -> void:
	_campfire_light = OmniLight3D.new()
	_campfire_light.name = "CampfireOmniLight"
	_campfire_light.position = Vector3(0, 0.72, 0)
	_campfire_light.light_color = Color(1.0, 0.56, 0.22)
	_campfire_light.light_energy = 4.2
	_campfire_light.omni_range = 10.5
	_campfire_light.omni_attenuation = 1.25
	_campfire_light.shadow_enabled = false
	campfire_node.add_child(_campfire_light)
	_campfire_particles = VfxFactory.create_campfire_bundle(campfire_node)


func bind_fireflies(parent: Node3D) -> void:
	_fireflies = VfxFactory.create_fireflies(parent)


func register_lantern(lantern_node: Node3D) -> void:
	var light := OmniLight3D.new()
	light.position = Vector3(0, 1.7, 0)
	light.light_color = Color(1.0, 0.72, 0.35)
	light.light_energy = 0.0
	light.omni_range = 5.5
	light.omni_attenuation = 1.4
	light.shadow_enabled = false
	lantern_node.add_child(light)
	_lantern_lights.append(light)


func set_campfire_fuel(fuel: float) -> void:
	_campfire_fuel = clampf(fuel, 0.0, 100.0)


func step(delta: float) -> void:
	if time_scale > 0.0:
		time_of_day = fmod(time_of_day + (delta * time_scale * 24.0) / DAY_CYCLE_SECONDS, 24.0)
	_flicker_t += delta * (1.0 if time_scale <= 0.0 else time_scale)
	_apply_lighting(delta)


func is_night() -> bool:
	return time_of_day < 6.0 or time_of_day >= 19.2


func get_night_factor() -> float:
	# 0.0 in bright daytime, 1.0 in deep night
	if time_of_day >= 7.5 and time_of_day <= 17.5:
		return 0.0
	if time_of_day < 5.2 or time_of_day > 20.2:
		return 1.0
	if time_of_day < 7.5:
		return 1.0 - smoothstep(5.2, 7.5, time_of_day)
	return smoothstep(17.5, 20.2, time_of_day)


func get_time_string() -> String:
	var h := int(floor(time_of_day)) % 24
	var m := int(floor((time_of_day - floor(time_of_day)) * 60.0))
	return "%02d:%02d" % [h, m]


func _apply_lighting(_delta: float) -> void:
	var night_f := get_night_factor()
	var daylight := 1.0 - night_f

	# Smooth sun elevation during day, gentle moon angle at night
	var sun_phase := clampf((time_of_day - 5.5) / 14.5, 0.0, 1.0)
	var pitch_deg: float
	var yaw_deg: float
	if night_f < 0.85:
		pitch_deg = -lerpf(18.0, 162.0, sun_phase)
		if pitch_deg > -22.0:
			pitch_deg = -22.0
		if pitch_deg < -158.0:
			pitch_deg = -158.0
		yaw_deg = lerpf(-55.0, 65.0, sun_phase)
	else:
		pitch_deg = -52.0
		yaw_deg = 135.0
	_sun_light.rotation_degrees = Vector3(pitch_deg, yaw_deg, 0.0)

	# Warm golden hour around dawn (5.5..8.0) and dusk (16.8..19.5)
	var dawn_gold := maxf(0.0, 1.0 - absf(time_of_day - 6.7) / 1.5)
	var dusk_gold := maxf(0.0, 1.0 - absf(time_of_day - 18.2) / 1.6)
	var golden := clampf(maxf(dawn_gold, dusk_gold), 0.0, 1.0)

	var noon_col := Color(1.0, 0.96, 0.89)
	var gold_col := Color(1.0, 0.64, 0.36)
	var moon_col := Color(0.55, 0.68, 0.95)
	_sun_light.light_color = noon_col.lerp(gold_col, golden).lerp(moon_col, night_f)
	_sun_light.light_energy = lerpf(0.24, 0.78, daylight)

	# Sky & ambient colors
	var day_top := Color(0.24, 0.56, 0.88)
	var day_hor := Color(0.76, 0.87, 0.96)
	var gold_hor := Color(0.95, 0.58, 0.38)
	var night_top := Color(0.04, 0.07, 0.16)
	var night_hor := Color(0.11, 0.16, 0.28)

	_sky_mat.sky_top_color = day_top.lerp(night_top, night_f)
	_sky_mat.sky_horizon_color = day_hor.lerp(gold_hor, golden * 0.85).lerp(night_hor, night_f)
	_sky_mat.ground_horizon_color = _sky_mat.sky_horizon_color * 0.78
	_sky_mat.ground_bottom_color = Color(0.14, 0.13, 0.11).lerp(Color(0.03, 0.04, 0.08), night_f)
	_env.ambient_light_energy = lerpf(0.16, 0.26, daylight)
	_env.fog_light_color = _sky_mat.sky_horizon_color

	# Campfire organic multi-sine flicker scaled by fuel & boosted visually at night
	var fuel_norm := clampf(_campfire_fuel / 100.0, 0.0, 1.0)
	var flicker := (
		sin(_flicker_t * 7.3) * 0.10
		+ sin(_flicker_t * 13.7 + 1.4) * 0.06
		+ sin(_flicker_t * 21.1 + 0.5) * 0.04
	)
	if is_instance_valid(_campfire_light):
		if _campfire_fuel <= 1.0:
			_campfire_light.light_energy = 0.0
		else:
			var base_energy := lerpf(0.85, 2.6, fuel_norm) + night_f * 1.35
			_campfire_light.light_energy = maxf(0.2, base_energy * (1.0 + flicker))
			_campfire_light.omni_range = lerpf(4.5, 11.8, fuel_norm) + night_f * 1.5

	if not _campfire_particles.is_empty():
		var active := _campfire_fuel > 1.0
		var flames: CPUParticles3D = _campfire_particles["flames"]
		var embers: CPUParticles3D = _campfire_particles["embers"]
		var smoke: CPUParticles3D = _campfire_particles["smoke"]
		flames.emitting = active
		embers.emitting = active
		smoke.emitting = active
		flames.scale = Vector3.ONE * lerpf(0.45, 1.15, fuel_norm)

	# Lanterns illuminate smoothly at dusk & night
	var lantern_energy := smoothstep(0.18, 0.82, night_f) * (2.1 + flicker * 0.45)
	for l in _lantern_lights:
		if is_instance_valid(l):
			l.light_energy = lantern_energy

	if is_instance_valid(_fireflies):
		_fireflies.emitting = night_f > 0.35
