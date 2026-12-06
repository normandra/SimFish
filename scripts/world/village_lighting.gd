class_name VillageLighting
extends Node3D
## Planetary 3-light PBR rig + procedural starry sky shader + atmosphere rim halo + screen-space grade.

const DAY_CYCLE_SECONDS: float = 120.0

const SHADER_SKY := preload("res://shaders/stylized_sky.gdshader")
const SHADER_ATMOS := preload("res://shaders/planet_atmosphere.gdshader")
const SHADER_POST := preload("res://shaders/post_grade.gdshader")

var time_of_day: float = 15.75 # Golden afternoon (15:45)
var time_scale: float = 1.0

var _sun_light: DirectionalLight3D
var _sky_fill_light: DirectionalLight3D
var _ground_bounce_light: DirectionalLight3D
var _world_env: WorldEnvironment
var _sky_mat: ShaderMaterial
var _env: Environment
var _atmos_mat: ShaderMaterial
var _cloud_mat: ShaderMaterial

var _campfire_light: OmniLight3D
var _campfire_particles: Dictionary = {}
var _lantern_entries: Array[Dictionary] = []
var _window_entries: Array[Dictionary] = []
var _forge_lights: Array[OmniLight3D] = []
var _fireflies: CPUParticles3D
var _flicker_t: float = 0.0
var _campfire_fuel: float = 48.0


func _ready() -> void:
	_setup_environment()
	_setup_lights()
	_setup_atmosphere_halo()
	_setup_post_grade()
	_apply_lighting(0.0)


func _setup_environment() -> void:
	_sky_mat = ShaderMaterial.new()
	_sky_mat.shader = SHADER_SKY

	var sky := Sky.new()
	sky.sky_material = _sky_mat

	_env = Environment.new()
	_env.background_mode = Environment.BG_SKY
	_env.sky = sky
	_env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	_env.ambient_light_sky_contribution = 0.45
	_env.ambient_light_color = Color(0.28, 0.36, 0.56)
	_env.ambient_light_energy = 0.24

	_env.tonemap_mode = Environment.TONE_MAPPER_ACES
	_env.tonemap_exposure = 0.88
	_env.glow_enabled = true
	_env.glow_intensity = 0.45
	_env.glow_bloom = 0.14
	_env.glow_hdr_threshold = 1.15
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
	_sun_light.shadow_normal_bias = 0.90
	_sun_light.shadow_blur = 1.35
	_sun_light.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	_sun_light.directional_shadow_max_distance = 46.0
	add_child(_sun_light)

	_sky_fill_light = DirectionalLight3D.new()
	_sky_fill_light.name = "CoolSkyFillLight"
	_sky_fill_light.shadow_enabled = false
	_sky_fill_light.light_color = Color(0.45, 0.66, 1.0)
	_sky_fill_light.light_energy = 0.30
	add_child(_sky_fill_light)

	_ground_bounce_light = DirectionalLight3D.new()
	_ground_bounce_light.name = "WarmBounceLight"
	_ground_bounce_light.shadow_enabled = false
	_ground_bounce_light.light_color = Color(0.60, 0.65, 0.42)
	_ground_bounce_light.light_energy = 0.16
	add_child(_ground_bounce_light)


func _setup_atmosphere_halo() -> void:
	var halo := MeshInstance3D.new()
	halo.name = "PlanetAtmosphereHalo"
	var sphere := SphereMesh.new()
	sphere.radius = 14.1
	sphere.height = 28.2
	sphere.radial_segments = 48
	sphere.rings = 24
	halo.mesh = sphere
	halo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	_atmos_mat = ShaderMaterial.new()
	_atmos_mat.shader = SHADER_ATMOS
	halo.material_override = _atmos_mat
	add_child(halo)


func _setup_post_grade() -> void:
	var layer := CanvasLayer.new()
	layer.name = "PostGradeLayer"
	layer.layer = 0
	add_child(layer)

	var rect := ColorRect.new()
	rect.name = "PostGradeRect"
	rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var mat := ShaderMaterial.new()
	mat.shader = SHADER_POST
	rect.material = mat
	layer.add_child(rect)


func register_cloud_material(mat: ShaderMaterial) -> void:
	_cloud_mat = mat


func bind_campfire(campfire_node: Node3D) -> void:
	_campfire_light = OmniLight3D.new()
	_campfire_light.name = "CampfireOmniLight"
	_campfire_light.position = Vector3(0, 0.85, 0)
	_campfire_light.light_color = Color(1.0, 0.50, 0.16)
	_campfire_light.light_energy = 1.2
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


func register_window_glow(mat: ShaderMaterial, porch_light: OmniLight3D = null) -> void:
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

	# Orbiting Sun direction over the small planet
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
	_sky_fill_light.rotation_degrees = Vector3(-40.0, yaw_deg + 165.0, 0.0)
	_ground_bounce_light.rotation_degrees = Vector3(26.0, yaw_deg + 45.0, 0.0)

	# Light direction vector points FROM origin TOWARD light source = +Z of DirectionalLight3D basis
	var sun_dir := (_sun_light.global_basis * Vector3.BACK).normalized()
	var moon_dir := Vector3(-sun_dir.x, absf(sun_dir.y) * 0.6 + 0.3, -sun_dir.z).normalized()

	var dawn_gold := maxf(0.0, 1.0 - absf(time_of_day - 6.7) / 1.5)
	var dusk_gold := maxf(0.0, 1.0 - absf(time_of_day - 18.0) / 1.8)
	var golden := clampf(maxf(dawn_gold, dusk_gold), 0.0, 1.0)

	var noon_col := Color(1.0, 0.92, 0.76)
	var gold_col := Color(1.0, 0.56, 0.28)
	var moon_col := Color(0.46, 0.62, 0.96)
	_sun_light.light_color = noon_col.lerp(gold_col, golden).lerp(moon_col, night_f)
	_sun_light.light_energy = lerpf(0.46, 1.14, daylight) * (1.0 - golden * 0.10)

	_sky_fill_light.light_color = Color(0.45, 0.66, 1.0).lerp(Color(0.24, 0.34, 0.66), night_f)
	_sky_fill_light.light_energy = lerpf(0.14, 0.32, daylight)

	_ground_bounce_light.light_color = Color(0.62, 0.66, 0.40).lerp(Color(0.68, 0.46, 0.28), golden * 0.7)
	_ground_bounce_light.light_energy = lerpf(0.04, 0.18, daylight)

	_env.ambient_light_color = Color(0.28, 0.36, 0.56).lerp(Color(0.06, 0.09, 0.20), night_f)
	_env.ambient_light_energy = lerpf(0.14, 0.24, daylight)

	# Drive stylized sky dome + stars + atmosphere halo + clouds
	var day_top := Color(0.12, 0.36, 0.74)
	var day_hor := Color(0.56, 0.78, 0.96)
	var day_bot := Color(0.14, 0.28, 0.52)
	var gold_top := Color(0.18, 0.20, 0.48)
	var gold_hor := Color(0.96, 0.50, 0.28)
	var night_top := Color(0.02, 0.03, 0.09)
	var night_hor := Color(0.06, 0.10, 0.22)
	var night_bot := Color(0.01, 0.02, 0.06)

	_sky_mat.set_shader_parameter("sun_dir", sun_dir)
	_sky_mat.set_shader_parameter("moon_dir", moon_dir)
	_sky_mat.set_shader_parameter("day_factor", daylight)
	_sky_mat.set_shader_parameter("sunset_factor", golden)
	_sky_mat.set_shader_parameter("sky_top", day_top.lerp(gold_top, golden * 0.85).lerp(night_top, night_f))
	_sky_mat.set_shader_parameter("sky_horizon", day_hor.lerp(gold_hor, golden * 0.9).lerp(night_hor, night_f))
	_sky_mat.set_shader_parameter("sky_bottom", day_bot.lerp(gold_top, golden * 0.7).lerp(night_bot, night_f))

	if _atmos_mat != null:
		_atmos_mat.set_shader_parameter("sun_dir", sun_dir)
		_atmos_mat.set_shader_parameter("day_factor", daylight)
		_atmos_mat.set_shader_parameter("sunset_factor", golden)

	if _cloud_mat != null:
		var c_lit := Color(1.0, 0.97, 0.92).lerp(Color(1.0, 0.68, 0.48), golden * 0.85).lerp(Color(0.32, 0.42, 0.68), night_f)
		var c_shd := Color(0.62, 0.70, 0.88).lerp(Color(0.45, 0.34, 0.56), golden * 0.75).lerp(Color(0.12, 0.16, 0.30), night_f)
		_cloud_mat.set_shader_parameter("cloud_lit", c_lit)
		_cloud_mat.set_shader_parameter("cloud_shadow", c_shd)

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
			var base_energy := lerpf(0.65, 1.45, fuel_norm) + night_f * 3.6 + golden * 1.15
			_campfire_light.light_energy = maxf(0.25, base_energy * (1.0 + flicker))
			_campfire_light.omni_range = lerpf(6.5, 13.0, fuel_norm) + night_f * 2.5
			_campfire_light.position = Vector3(
				sin(_flicker_t * 9.1) * 0.035,
				0.85 + cos(_flicker_t * 11.3) * 0.025,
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

	# Warm practical dusk/night lights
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
		var wm: ShaderMaterial = win["mat"]
		var pl: OmniLight3D = win["light"]
		if wm != null:
			wm.set_shader_parameter("emission_energy", lerpf(0.22, 2.5, warm_practical))
		if pl != null and is_instance_valid(pl):
			pl.light_energy = warm_practical * 1.45

	for fl in _forge_lights:
		if is_instance_valid(fl):
			fl.light_energy = (1.1 + night_f * 1.5) * (1.0 + flicker * 0.8)

	if is_instance_valid(_fireflies):
		_fireflies.emitting = night_f > 0.30
