class_name VillageLighting
extends Node3D
## Dynamic planetary lighting driven by an actual 3D orbiting Sun, real terminator geometry, and 4096px orthogonal shadows.

const ORBIT_RADIUS: float = 136.0
const SUN_RADIUS: float = 8.5
const ORBIT_PERIOD_SECONDS: float = 120.0
const ORBIT_AXIS_U: Vector3 = Vector3(1.0, 0.0, 0.0)
const ORBIT_AXIS_V: Vector3 = Vector3(0.0, 0.924909, 0.380188) # Vector3(0.0, 0.925, 0.38).normalized()
const VILLAGE_UP: Vector3 = Vector3.UP

const SHADER_SKY := preload("res://shaders/stylized_sky.gdshader")
const SHADER_ATMOS := preload("res://shaders/planet_atmosphere.gdshader")
const SHADER_POST := preload("res://shaders/post_grade.gdshader")
const SHADER_SUN := preload("res://shaders/sun_surface.gdshader")
const SHADER_CORONA := preload("res://shaders/sun_corona.gdshader")
const SHADER_ORBIT := preload("res://shaders/orbit_track.gdshader")

var orbit_angle: float = -PI * 0.22 # Golden afternoon over North Cap village (~15:21)
var time_of_day: float = 15.35 # Strictly derived from orbit_angle
var day_count: int = 1
var time_scale: float = 1.0

var sun_body: Node3D
var _solar_origin: Node3D

var _sun_light: DirectionalLight3D
var _sky_fill_light: DirectionalLight3D
var _ground_bounce_light: DirectionalLight3D
var _world_env: WorldEnvironment
var _sky_mat: ShaderMaterial
var _env: Environment
var _atmos_mat: ShaderMaterial
var _atmosphere: MeshInstance3D
var _atmos_mesh: SphereMesh
var _planet_radius: float = PlanetTerrain.BASE_RADIUS

var _campfire_light: OmniLight3D
var _campfire_particles: Dictionary = {}
var _lantern_entries: Array[Dictionary] = []
var _window_entries: Array[Dictionary] = []
var _forge_lights: Array[OmniLight3D] = []
var _fireflies: CPUParticles3D
var _ambient_motes: CPUParticles3D
var _flicker_t: float = 0.0
var _campfire_fuel: float = 48.0
var _campfire_visible: bool = true


func _ready() -> void:
	_sync_time_of_day()
	_setup_environment()
	_setup_lights()
	_setup_solar_system()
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
	_env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	_env.ambient_light_color = Color(0.18, 0.25, 0.42)
	_env.ambient_light_energy = 0.24

	_env.tonemap_mode = Environment.TONE_MAPPER_ACES
	_env.tonemap_exposure = 0.96
	_env.glow_enabled = true
	_env.glow_intensity = 0.46
	_env.glow_bloom = 0.05
	_env.glow_hdr_threshold = 1.25
	_env.fog_enabled = false

	_world_env = WorldEnvironment.new()
	_world_env.name = "WorldEnvironment"
	_world_env.environment = _env
	add_child(_world_env)


func _setup_lights() -> void:
	_sun_light = DirectionalLight3D.new()
	_sun_light.name = "SunKeyLight"
	_sun_light.light_color = Color(1.0, 0.94, 0.84)
	_sun_light.light_energy = 1.26
	_sun_light.light_angular_distance = 1.6
	_sun_light.shadow_enabled = true
	_sun_light.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	_sun_light.directional_shadow_max_distance = 52.0
	_sun_light.directional_shadow_pancake_size = 32.0
	_sun_light.directional_shadow_fade_start = 0.90
	_sun_light.shadow_bias = 0.022
	_sun_light.shadow_normal_bias = 0.42
	_sun_light.shadow_blur = 2.60
	add_child(_sun_light)

	_sky_fill_light = DirectionalLight3D.new()
	_sky_fill_light.name = "StarlightFillLight"
	_sky_fill_light.shadow_enabled = false
	_sky_fill_light.light_color = Color(0.36, 0.54, 0.90)
	_sky_fill_light.light_energy = 0.22
	add_child(_sky_fill_light)

	_ground_bounce_light = DirectionalLight3D.new()
	_ground_bounce_light.name = "TangentBounceLight"
	_ground_bounce_light.shadow_enabled = false
	_ground_bounce_light.light_color = Color(0.62, 0.72, 0.44)
	_ground_bounce_light.light_energy = 0.16
	add_child(_ground_bounce_light)


func _setup_solar_system() -> void:
	_solar_origin = Node3D.new()
	_solar_origin.name = "SolarOrigin"
	add_child(_solar_origin)

	sun_body = Node3D.new()
	sun_body.name = "SunBody"
	_solar_origin.add_child(sun_body)

	var core := MeshInstance3D.new()
	core.name = "SunCore"
	var core_sphere := SphereMesh.new()
	core_sphere.radius = SUN_RADIUS
	core_sphere.height = SUN_RADIUS * 2.0
	core_sphere.radial_segments = 48
	core_sphere.rings = 24
	core.mesh = core_sphere
	core.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var core_mat := ShaderMaterial.new()
	core_mat.shader = SHADER_SUN
	core.material_override = core_mat
	sun_body.add_child(core)

	var corona := MeshInstance3D.new()
	corona.name = "SunCorona"
	var corona_sphere := SphereMesh.new()
	corona_sphere.radius = 16.0
	corona_sphere.height = 32.0
	corona_sphere.radial_segments = 40
	corona_sphere.rings = 20
	corona.mesh = corona_sphere
	corona.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var corona_mat := ShaderMaterial.new()
	corona_mat.shader = SHADER_CORONA
	corona_mat.render_priority = -5
	corona.material_override = corona_mat
	sun_body.add_child(corona)

	_build_orbit_track()


func _build_orbit_track() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var plane_nrm := ORBIT_AXIS_U.cross(ORBIT_AXIS_V).normalized()
	var segs := 128
	var half_w := 0.14
	for i in segs:
		var a0 := float(i) * TAU / float(segs)
		var a1 := float(i + 1) * TAU / float(segs)
		var d0 := (ORBIT_AXIS_U * cos(a0) + ORBIT_AXIS_V * sin(a0)).normalized()
		var d1 := (ORBIT_AXIS_U * cos(a1) + ORBIT_AXIS_V * sin(a1)).normalized()
		var p0_in := d0 * (ORBIT_RADIUS - half_w)
		var p0_out := d0 * (ORBIT_RADIUS + half_w)
		var p1_in := d1 * (ORBIT_RADIUS - half_w)
		var p1_out := d1 * (ORBIT_RADIUS + half_w)
		for pt in [p0_in, p0_out, p1_out, p0_in, p1_out, p1_in]:
			st.set_normal(plane_nrm)
			st.add_vertex(pt)

	var track := MeshInstance3D.new()
	track.name = "OrbitTrack"
	track.mesh = st.commit()
	track.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var track_mat := ShaderMaterial.new()
	track_mat.shader = SHADER_ORBIT
	track_mat.render_priority = -7
	track.material_override = track_mat
	_solar_origin.add_child(track)


func _setup_atmosphere_halo() -> void:
	var halo := MeshInstance3D.new()
	halo.name = "PlanetAtmosphereHalo"
	_atmos_mesh = SphereMesh.new()
	_atmos_mesh.radius = _planet_radius * 1.15
	_atmos_mesh.height = _planet_radius * 2.30
	_atmos_mesh.radial_segments = 64
	_atmos_mesh.rings = 32
	halo.mesh = _atmos_mesh
	halo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	_atmos_mat = ShaderMaterial.new()
	_atmos_mat.shader = SHADER_ATMOS
	_atmos_mat.render_priority = -6
	halo.material_override = _atmos_mat
	_atmosphere = halo
	add_child(halo)


func set_planet_radius(r: float) -> void:
	_planet_radius = maxf(10.0, r)
	if _atmos_mesh != null:
		_atmos_mesh.radius = _planet_radius * 1.15
		_atmos_mesh.height = _planet_radius * 2.30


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


func register_cloud_material(_mat: ShaderMaterial) -> void:
	pass


func set_camera_distance(cam_dist: float) -> void:
	if is_instance_valid(_sun_light):
		var min_z := _planet_radius + 7.5
		var zoom_t := clampf((cam_dist - min_z) / 36.0, 0.0, 1.0)
		_sun_light.directional_shadow_max_distance = clampf(cam_dist + lerpf(10.0, 28.0, zoom_t), 40.0, 155.0)


func bind_campfire(campfire_node: Node3D) -> void:
	_campfire_light = OmniLight3D.new()
	_campfire_light.name = "CampfireOmniLight"
	_campfire_light.position = Vector3(0.0, 0.78, 0.0)
	_campfire_light.light_color = Color(1.0, 0.50, 0.16)
	_campfire_light.light_energy = 1.2
	_campfire_light.omni_range = 7.5
	_campfire_light.omni_attenuation = 1.35
	_campfire_light.shadow_enabled = true
	_campfire_light.shadow_bias = 0.05
	_campfire_light.shadow_normal_bias = 0.35
	_campfire_light.shadow_blur = 2.60
	campfire_node.add_child(_campfire_light)
	_campfire_particles = VfxFactory.create_campfire_bundle(campfire_node)


func bind_fireflies(parent: Node3D, planet_r: float = PlanetTerrain.BASE_RADIUS) -> void:
	_fireflies = VfxFactory.create_fireflies(parent, planet_r)


func bind_ambient_motes(parent: Node3D, planet_r: float = PlanetTerrain.BASE_RADIUS) -> void:
	_ambient_motes = VfxFactory.create_ambient_motes(parent, planet_r)


func update_camera_culling(cam_pos: Vector3) -> void:
	if cam_pos.length_squared() < 0.01:
		return
	var cam_dir := cam_pos.normalized()
	_campfire_visible = VILLAGE_UP.dot(cam_dir) > -0.15
	if is_instance_valid(_campfire_light):
		_campfire_light.shadow_enabled = _campfire_visible and _campfire_fuel > 1.0


func register_lantern(lantern_node: Node3D) -> void:
	var light := OmniLight3D.new()
	light.position = Vector3(0, 1.72, 0)
	light.light_color = Color(1.0, 0.70, 0.30)
	light.light_energy = 0.0
	light.omni_range = 5.2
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


func _sync_time_of_day(track_day_wrap: bool = false) -> void:
	var prev_tod := time_of_day
	time_of_day = fposmod((orbit_angle / TAU) * 24.0 + 18.0, 24.0)
	if track_day_wrap and time_of_day + 1.0 < prev_tod:
		day_count += 1


func advance_time_hours(hours: float) -> void:
	var prev_angle := orbit_angle
	orbit_angle = wrapf(orbit_angle + (hours / 24.0) * TAU, -PI, PI)
	_sync_time_of_day(hours > 0.0 and orbit_angle != prev_angle)
	_apply_lighting(0.0)


func step(delta: float) -> void:
	if time_scale > 0.0:
		orbit_angle = wrapf(orbit_angle + (delta * time_scale * TAU) / ORBIT_PERIOD_SECONDS, -PI, PI)
		_sync_time_of_day(true)
	_flicker_t += delta * (1.0 if time_scale <= 0.0 else time_scale)
	_apply_lighting(delta)


func get_sun_direction() -> Vector3:
	var planet_helio := (ORBIT_AXIS_U * cos(orbit_angle) + ORBIT_AXIS_V * sin(orbit_angle)) * ORBIT_RADIUS
	return (-planet_helio).normalized()


func is_night() -> bool:
	return VILLAGE_UP.dot(get_sun_direction()) < -0.02


func get_night_factor() -> float:
	return 1.0 - smoothstep(-0.16, 0.20, VILLAGE_UP.dot(get_sun_direction()))


func get_time_string() -> String:
	var h := int(floor(time_of_day)) % 24
	var m := int(floor((time_of_day - floor(time_of_day)) * 60.0))
	return "%02d:%02d" % [h, m]


func get_timestamp_string() -> String:
	return "D%d %s" % [day_count, get_time_string()]


func _apply_lighting(_delta: float) -> void:
	var planet_helio := (ORBIT_AXIS_U * cos(orbit_angle) + ORBIT_AXIS_V * sin(orbit_angle)) * ORBIT_RADIUS
	var sun_world_pos := -planet_helio
	var sun_dir := sun_world_pos.normalized()

	if is_instance_valid(_solar_origin):
		_solar_origin.global_position = sun_world_pos
	if is_instance_valid(sun_body):
		sun_body.rotate_y(0.002)

	RenderingServer.global_shader_parameter_set("sun_world_dir", sun_dir)
	if _atmos_mat != null:
		_atmos_mat.set_shader_parameter("sun_dir", sun_dir)

	var safe_up := Vector3.UP if absf(sun_dir.y) < 0.95 else Vector3.FORWARD
	_sun_light.look_at_from_position(sun_dir * 30.0, Vector3.ZERO, safe_up)
	_sun_light.light_color = Color(1.0, 0.94, 0.84)
	_sun_light.light_energy = 1.26

	var fill_dir := -sun_dir
	var fill_up := Vector3.UP if absf(fill_dir.y) < 0.95 else Vector3.FORWARD
	_sky_fill_light.look_at_from_position(fill_dir * 30.0, Vector3.ZERO, fill_up)

	var bounce_dir := (sun_dir * 0.35 + Vector3(0.15, -0.78, 0.25)).normalized()
	var bounce_up := Vector3.UP if absf(bounce_dir.y) < 0.95 else Vector3.FORWARD
	_ground_bounce_light.look_at_from_position(bounce_dir * 30.0, Vector3.ZERO, bounce_up)

	# Practical village lights respond purely to sun geometry over the North Cap
	var village_sun_dot := VILLAGE_UP.dot(sun_dir)
	var night_f := 1.0 - smoothstep(-0.16, 0.20, village_sun_dot)
	var village_twilight := exp(-pow(village_sun_dot / 0.25, 2.0))

	# Gentle campfire organic breathing (localized to village square)
	var fuel_norm := clampf(_campfire_fuel / 100.0, 0.0, 1.0)
	var flicker := sin(_flicker_t * 3.6) * 0.045 + sin(_flicker_t * 6.4 + 1.1) * 0.025
	if is_instance_valid(_campfire_light):
		if _campfire_fuel <= 1.0:
			_campfire_light.light_energy = 0.0
		else:
			var base_energy := lerpf(0.65, 1.45, fuel_norm) + night_f * 3.4 + village_twilight * 1.15
			_campfire_light.light_energy = maxf(0.25, base_energy * (1.0 + flicker))
			_campfire_light.omni_range = lerpf(4.8, 7.2, fuel_norm) + night_f * 1.4

	if not _campfire_particles.is_empty():
		var active := _campfire_fuel > 1.0
		var flames: CPUParticles3D = _campfire_particles["flames"]
		var embers: CPUParticles3D = _campfire_particles["embers"]
		var smoke: CPUParticles3D = _campfire_particles["smoke"]
		flames.emitting = active
		embers.emitting = active
		smoke.emitting = active
		flames.scale = Vector3.ONE * lerpf(0.45, 1.15, fuel_norm)

	var warm_practical := smoothstep(0.12, 0.78, maxf(night_f, village_twilight * 0.70))
	var lantern_energy := warm_practical * (2.4 + flicker * 0.25)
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
			fl.light_energy = (1.1 + night_f * 1.4) * (1.0 + flicker * 0.4)

	if is_instance_valid(_fireflies):
		_fireflies.emitting = night_f > 0.30
	if is_instance_valid(_ambient_motes):
		_ambient_motes.emitting = night_f <= 0.45
