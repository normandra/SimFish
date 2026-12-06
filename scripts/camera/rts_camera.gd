class_name RtsCamera
extends Node3D
## Planet-centered spherical orbital camera: zoom around planet center, 360° globe orbit, roll, and follow villagers.

const MIN_ZOOM: float = 31.5
const MAX_ZOOM: float = 112.0

var planet_radius: float = PlanetTerrain.BASE_RADIUS
var min_zoom: float = MIN_ZOOM
var max_zoom: float = MAX_ZOOM

var camera: Camera3D

var _target_rot: Quaternion = Quaternion.IDENTITY
var _curr_rot: Quaternion = Quaternion.IDENTITY

var _target_zoom: float = 46.5
var _curr_zoom: float = 46.5

var _is_orbiting: bool = false
var _follow_target: Node3D = null


func _ready() -> void:
	global_position = Vector3.ZERO

	var init_dir := Vector3(0.16, 0.94, 0.30).normalized()
	_target_rot = Basis.looking_at(-init_dir, Vector3(0.0, 0.0, -1.0)).get_rotation_quaternion().normalized()
	_curr_rot = _target_rot

	camera = Camera3D.new()
	camera.name = "MainCamera"
	camera.fov = 46.0
	camera.near = 0.25
	camera.far = 620.0
	camera.current = true
	add_child(camera)

	quaternion = _curr_rot
	camera.position = Vector3(0.0, 0.0, _curr_zoom)


func set_follow_target(node: Node3D) -> void:
	_follow_target = node


func clear_follow_target() -> void:
	_follow_target = null


func is_following() -> bool:
	return _follow_target != null and is_instance_valid(_follow_target)


func configure_for_planet(radius: float) -> void:
	planet_radius = radius
	min_zoom = radius + 7.5
	max_zoom = radius * 4.65
	set_overview_zoom(radius * 1.94)


func set_overview_zoom(zoom_dist: float) -> void:
	_target_zoom = clampf(zoom_dist, min_zoom, max_zoom)
	_curr_zoom = _target_zoom
	if is_instance_valid(camera):
		camera.position = Vector3(0.0, 0.0, _curr_zoom)


func get_camera_distance() -> float:
	return _curr_zoom


func _orbit_planet(delta_right: float, delta_up: float) -> void:
	if absf(delta_right) < 0.000001 and absf(delta_up) < 0.000001:
		return
	var b := Basis(_target_rot)
	_target_rot = (Quaternion(b.y, delta_right) * Quaternion(-b.x, delta_up) * _target_rot).normalized()


func _unhandled_input(event: InputEvent) -> void:
	var ui_hovered := get_viewport().gui_get_hovered_control() != null

	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_RIGHT or mb.button_index == MOUSE_BUTTON_MIDDLE:
			_is_orbiting = mb.pressed and not ui_hovered
		elif mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed and not ui_hovered:
			_target_zoom = clampf(_target_zoom * 0.90, min_zoom, max_zoom)
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed and not ui_hovered:
			_target_zoom = clampf(_target_zoom * 1.11, min_zoom, max_zoom)

	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if _is_orbiting:
			_follow_target = null
			var sens := lerpf(0.0032, 0.0055, clampf((_curr_zoom - min_zoom) / maxf(1.0, max_zoom - min_zoom), 0.0, 1.0))
			_orbit_planet(-mm.relative.x * sens, mm.relative.y * sens)

	elif event is InputEventPanGesture and not ui_hovered:
		var pg := event as InputEventPanGesture
		_target_zoom = clampf(_target_zoom + pg.delta.y * 0.55, min_zoom, max_zoom)
	elif event is InputEventMagnifyGesture and not ui_hovered:
		var mg := event as InputEventMagnifyGesture
		_target_zoom = clampf(_target_zoom / maxf(0.5, mg.factor), min_zoom, max_zoom)


func _process(delta: float) -> void:
	var move_input := Vector2.ZERO
	if Input.is_action_pressed("cam_right"):
		move_input.x += 1.0
	if Input.is_action_pressed("cam_left"):
		move_input.x -= 1.0
	if Input.is_action_pressed("cam_back"):
		move_input.y += 1.0
	if Input.is_action_pressed("cam_forward"):
		move_input.y -= 1.0

	if move_input.length_squared() > 0.01:
		_follow_target = null
		move_input = move_input.normalized()
		var ang_speed := lerpf(0.60, 1.45, clampf((_curr_zoom - min_zoom) / maxf(1.0, max_zoom - min_zoom), 0.0, 1.0))
		_orbit_planet(move_input.x * ang_speed * delta, -move_input.y * ang_speed * delta)

	var roll_dir := 0.0
	if Input.is_action_pressed("cam_rotate_left"):
		roll_dir += 1.0
	if Input.is_action_pressed("cam_rotate_right"):
		roll_dir -= 1.0
	if absf(roll_dir) > 0.01:
		var b := Basis(_target_rot)
		_target_rot = (Quaternion(b.z, roll_dir * 1.75 * delta) * _target_rot).normalized()

	if _follow_target != null and is_instance_valid(_follow_target) and _follow_target.global_position.length_squared() > 0.01:
		var curr_out := (_target_rot * Vector3.BACK).normalized()
		var target_out := _follow_target.global_position.normalized()
		var delta_q := Quaternion(curr_out, target_out)
		_target_rot = (delta_q * _target_rot).normalized()

	var smooth := minf(1.0, delta * 11.0)
	_curr_rot = _curr_rot.slerp(_target_rot, smooth).normalized()
	_curr_zoom = lerpf(_curr_zoom, _target_zoom, smooth)

	quaternion = _curr_rot
	camera.position = Vector3(0.0, 0.0, _curr_zoom)
