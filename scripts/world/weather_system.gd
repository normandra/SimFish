class_name WeatherSystem
extends Node3D
## Dynamic spherical planetary weather: drifting storm fronts, rain curtains, wind gusts, solar evaporation & soil hydration.

const SHADER_CLOUDS := preload("res://shaders/stylized_clouds.gdshader")

var storms: Array[Dictionary] = []
var global_wind: float = 0.16
var wind_phase: float = 0.0
var _planet_radius: float = PlanetTerrain.BASE_RADIUS

var _hydro_acc: float = 0.0
var _gust_t: float = 0.0
var _storm_mat: ShaderMaterial
var _rain_mat: StandardMaterial3D


func setup_weather(terrain: PlanetTerrain, wetness: float = 0.50) -> void:
	for c in get_children():
		c.queue_free()
	storms.clear()
	_planet_radius = terrain.base_radius if terrain != null else PlanetTerrain.BASE_RADIUS

	_storm_mat = ShaderMaterial.new()
	_storm_mat.shader = SHADER_CLOUDS
	_storm_mat.set_shader_parameter("storm_darkness", 0.76)

	_rain_mat = StandardMaterial3D.new()
	_rain_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_rain_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_rain_mat.albedo_color = Color(0.68, 0.86, 1.0, 0.56)
	_rain_mat.disable_receive_shadows = true

	var drop_mesh := BoxMesh.new()
	drop_mesh.size = Vector3(0.055, 0.58, 0.055)

	var puff_mesh := SphereMesh.new()
	puff_mesh.radius = 1.15
	puff_mesh.height = 1.35
	puff_mesh.radial_segments = 12
	puff_mesh.rings = 8

	var base_specs := [
		{"dir": Vector3(0.44, 0.62, -0.64), "axis": Vector3(0.2, 0.94, 0.25), "speed": 0.052, "rad": 0.34, "int": 0.92},
		{"dir": Vector3(-0.78, -0.22, 0.58), "axis": Vector3(-0.35, 0.85, 0.38), "speed": 0.044, "rad": 0.32, "int": 0.84},
		{"dir": Vector3(0.68, -0.46, 0.56), "axis": Vector3(0.45, 0.72, -0.52), "speed": 0.048, "rad": 0.30, "int": 0.80},
		{"dir": Vector3(-0.28, 0.54, 0.79), "axis": Vector3(0.62, 0.55, -0.55), "speed": 0.046, "rad": 0.33, "int": 0.88},
	]
	var storm_cnt := 1 if wetness < 0.22 else (2 if wetness < 0.42 else (3 if wetness < 0.72 else 4))
	var int_mult := lerpf(0.55, 1.25, clampf(wetness, 0.0, 1.0))

	var alt_r: float = _planet_radius + 4.2
	for idx in storm_cnt:
		var sp: Dictionary = base_specs[idx]
		var s_dir: Vector3 = (sp["dir"] as Vector3).normalized()
		var s_axis: Vector3 = (sp["axis"] as Vector3).normalized()
		if absf(s_dir.dot(s_axis)) > 0.95:
			s_axis = Vector3.RIGHT.cross(s_dir).normalized()

		var s_node := Node3D.new()
		s_node.name = "StormCell_%d" % idx
		s_node.position = s_dir * alt_r
		s_node.basis = terrain.get_surface_basis(s_dir, float(idx) * 1.1) if terrain != null else Basis.IDENTITY
		add_child(s_node)

		for off in [Vector3.ZERO, Vector3(1.15, -0.14, 0.35), Vector3(-1.10, -0.18, -0.32), Vector3(0.28, 0.22, -0.95)]:
			var m := MeshInstance3D.new()
			m.mesh = puff_mesh
			m.position = off
			m.scale = Vector3(1.35, 0.62, 1.15) if off == Vector3.ZERO else Vector3(0.95, 0.52, 0.88)
			m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			m.material_override = _storm_mat
			s_node.add_child(m)

		var rain := CPUParticles3D.new()
		rain.name = "RainCurtain"
		rain.position = Vector3(0.0, -0.35, 0.0)
		rain.amount = 34
		rain.lifetime = 0.85
		rain.local_coords = true
		rain.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		rain.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
		rain.emission_box_extents = Vector3(2.8, 0.2, 2.8)
		rain.direction = Vector3(0.0, -1.0, 0.0)
		rain.spread = 4.0
		rain.gravity = Vector3.ZERO
		rain.initial_velocity_min = 4.6
		rain.initial_velocity_max = 6.2
		rain.mesh = drop_mesh
		rain.material_override = _rain_mat
		s_node.add_child(rain)

		storms.append({
			"dir": s_dir,
			"axis": s_axis,
			"speed": float(sp["speed"]),
			"radius_rad": float(sp["rad"]),
			"intensity": float(sp["int"]) * int_mult,
			"node": s_node,
			"rain": rain,
		})

	wind_phase = 0.0
	RenderingServer.global_shader_parameter_set("weather_wind", global_wind)
	RenderingServer.global_shader_parameter_set("weather_wind_phase", wind_phase)
	RenderingServer.global_shader_parameter_set("fog_density", 0.24)


func step(sim_dt: float, terrain: PlanetTerrain, sun_dir: Vector3) -> void:
	if terrain == null:
		return
	_gust_t += sim_dt
	var alt_r: float = (terrain.base_radius if terrain != null else _planet_radius) + 4.2
	var max_int := 0.0
	for st in storms:
		var axis: Vector3 = st["axis"]
		var spd: float = float(st["speed"])
		var d: Vector3 = (st["dir"] as Vector3).rotated(axis, spd * sim_dt).normalized()
		st["dir"] = d
		var s_node: Node3D = st["node"]
		if is_instance_valid(s_node):
			s_node.position = d * alt_r
			s_node.basis = terrain.get_surface_basis(d)
		max_int = maxf(max_int, float(st["intensity"]))

	global_wind = clampf(0.14 + max_int * 0.26 + sin(_gust_t * 0.7) * 0.08, 0.05, 0.85)
	wind_phase = fposmod(wind_phase + sim_dt * (1.0 + global_wind * 0.9), TAU * 400.0)
	RenderingServer.global_shader_parameter_set("weather_wind", global_wind)
	RenderingServer.global_shader_parameter_set("weather_wind_phase", wind_phase)
	RenderingServer.global_shader_parameter_set("fog_density", clampf(0.20 + max_int * 0.22, 0.20, 0.44))

	_hydro_acc += sim_dt
	if _hydro_acc >= 0.45:
		var hydro_dt := _hydro_acc
		_hydro_acc = 0.0
		_apply_hydrology_tick(hydro_dt, terrain, sun_dir)


func _apply_hydrology_tick(hydro_dt: float, terrain: PlanetTerrain, sun_dir: Vector3) -> void:
	var cells := terrain.get_cells()
	var sun_n := sun_dir.normalized() if sun_dir.length_squared() > 0.01 else Vector3.UP
	for i in cells.size():
		var c: Dictionary = cells[i]
		if bool(c["is_water"]):
			continue
		var c_dir: Vector3 = c["dir"]
		var rain := 0.0
		for st in storms:
			var rad: float = float(st["radius_rad"])
			var dot_v := clampf(c_dir.dot(st["dir"]), -1.0, 1.0)
			if dot_v > cos(rad):
				var ang := acos(dot_v)
				rain = maxf(rain, (1.0 - ang / rad) * float(st["intensity"]))
		if rain > 0.04:
			terrain.modify_cell_moisture(i, 0.16 * rain * hydro_dt, 0.42 * rain * hydro_dt)
		else:
			var sun_dot := maxf(0.0, c_dir.dot(sun_n))
			var water_acc := float(c.get("water_access", 0.5))
			var evap := -0.014 * hydro_dt * (0.25 + 0.75 * sun_dot) * (1.0 - water_acc * 0.78)
			var wet_decay := -0.22 * hydro_dt
			terrain.modify_cell_moisture(i, evap, wet_decay)
	terrain.flush_moisture_texture()


func force_storm_at(dir: Vector3, idx: int = 0) -> void:
	if storms.is_empty():
		return
	var clamped_i := clampi(idx, 0, storms.size() - 1)
	var d := dir.normalized()
	storms[clamped_i]["dir"] = d
	var s_node: Node3D = storms[clamped_i]["node"]
	if is_instance_valid(s_node):
		s_node.position = d * (_planet_radius + 4.2)


func update_camera_culling(cam_pos: Vector3) -> void:
	if cam_pos.length_squared() < 0.01:
		return
	var cam_dir := cam_pos.normalized()
	for st in storms:
		var rain: CPUParticles3D = st.get("rain", null)
		if is_instance_valid(rain):
			var st_dir: Vector3 = st["dir"]
			rain.emitting = st_dir.dot(cam_dir) > -0.25


func get_weather_at(world_pos: Vector3) -> Dictionary:
	var dir := world_pos.normalized() if world_pos.length_squared() > 0.01 else Vector3.UP
	var best_rain := 0.0
	var closest_ang := 99.0
	for st in storms:
		var rad: float = float(st["radius_rad"])
		var ang := acos(clampf(dir.dot(st["dir"]), -1.0, 1.0))
		closest_ang = minf(closest_ang, ang)
		if ang < rad:
			best_rain = maxf(best_rain, (1.0 - ang / rad) * float(st["intensity"]))

	var kind := "Clear"
	if best_rain >= 0.62:
		kind = "Storm"
	elif best_rain >= 0.14:
		kind = "Rain"
	elif closest_ang < 0.48:
		kind = "Overcast"
	return {
		"kind": kind,
		"rain_intensity": best_rain,
		"wind": clampf(global_wind + best_rain * 0.45, 0.05, 1.0),
	}
