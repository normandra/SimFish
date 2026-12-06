class_name RtsCamera
extends Node3D
## Spherical globe orbital camera: glide 360 deg around the planet, orbit, tilt, zoom, and follow villagers.

const MIN_ZOOM: float = 6.5
const MAX_ZOOM: float = 28.0
const MIN_PITCH_DEG: float = 16.0
const MAX_PITCH_DEG: float = 76.0

var planet_radius: float = 11.5

var _surface_pivot: Node3D
var _yaw_pivot: Node3D
var _pitch_pivot: Node3D
var camera: Camera3D

var _target_rot: Quaternion = Quaternion.IDENTITY
var _curr_rot: Quaternion = Quaternion.IDENTITY

var _target_yaw: float = deg_to_rad(28.0)
var _target_pitch: float = deg_to_rad(-38.0)
var _target_zoom: float = 16.5

var _curr_yaw: float = deg_to_rad(28.0)
var _curr_pitch: float = deg_to_rad(-38.0)
var _curr_zoom: float = 16.5

var _is_orbiting: bool = false
var _is_panning: bool = false
var _follow_target: Node3D = null


func _ready() -> void:
	global_position = Vector3.ZERO

	_surface_pivot = Node3D.new()
	_surface_pivot.name = "SurfacePivot"
	_surface_pivot.position = Vector3(0.0, planet_radius, 0.0)
	add_child(_surface_pivot)

	_yaw_pivot = Node3D.new()
	_yaw_pivot.name = "YawPivot"
	_surface_pivot.add_child(_yaw_pivot)

	_pitch_pivot = Node3D.new()
	_pitch_pivot.name = "PitchPivot"
	_yaw_pivot.add_child(_pitch_pivot)

	camera = Camera3D.new()
	camera.name = "MainCamera"
	camera.fov = 46.0
	camera.near = 0.2
	camera.far = 160.0
	camera.current = true
	_pitch_pivot.add_child(camera)

	quaternion = _curr_rot
	_yaw_pivot.rotation.y = _curr_yaw
	_pitch_pivot.rotation.x = _curr_pitch
	camera.position = Vector3(0.0, 0.0, _curr_zoom)


func set_follow_target(node: Node3D) -> void:
	_follow_target = node


func clear_follow_target() -> void:
	_follow_target = null


func is_following() -> bool:
	return _follow_target != null and is_instance_valid(_follow_target)


func set_overview_zoom(zoom_dist: float) -> void:
	_target_zoom = clampf(zoom_dist, MIN_ZOOM, MAX_ZOOM)
	_curr_zoom = _target_zoom
	camera.position = Vector3(0.0, 0.0, _curr_zoom)


func _glide_planet(local_move: Vector2) -> void:
	if local_move.length_squared() < 0.000001:
		return
	var b := Basis(_target_rot).rotated(_target_rot * Vector3.UP, _curr_yaw)
	var world_right := b.x
	var world_fwd := b.z
	# Moving right rotates around -world_fwd; moving forward (up) rotates around +world_right
	var axis := (-world_fwd * local_move.x + world_right * local_move.y).normalized()
	var angle := local_move.length()
	_target_rot = (Quaternion(axis, angle) * _target_rot).normalized()


func _unhandled_input(event: InputEvent) -> void:
	var ui_hovered := get_viewport().gui_get_hovered_control() != null

	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			if mb.pressed and not ui_hovered:
				if mb.shift_pressed:
					_is_panning = true
				else:
					_is_orbiting = true
			elif not mb.pressed:
				_is_orbiting = false
				_is_panning = false
		elif mb.button_index == MOUSE_BUTTON_MIDDLE:
			_is_panning = mb.pressed and not ui_hovered
		elif mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed and not ui_hovered:
			_target_zoom = clampf(_target_zoom * 0.90, MIN_ZOOM, MAX_ZOOM)
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed and not ui_hovered:
			_target_zoom = clampf(_target_zoom * 1.11, MIN_ZOOM, MAX_ZOOM)

	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if _is_orbiting:
			_target_yaw -= mm.relative.x * 0.0065
			_target_pitch = clampf(
				_target_pitch - mm.relative.y * 0.0055,
				deg_to_rad(-MAX_PITCH_DEG),
				deg_to_rad(-MIN_PITCH_DEG)
			)
		elif _is_panning:
			_follow_target = null
			var ang_scale := _curr_zoom * 0.00016
			_glide_planet(Vector2(-mm.relative.x * ang_scale, -mm.relative.y * ang_scale))

	elif event is InputEventPanGesture and not ui_hovered:
		var pg := event as InputEventPanGesture
		_target_zoom = clampf(_target_zoom + pg.delta.y * 0.45, MIN_ZOOM, MAX_ZOOM)
	elif event is InputEventMagnifyGesture and not ui_hovered:
		var mg := event as InputEventMagnifyGesture
		_target_zoom = clampf(_target_zoom / maxf(0.5, mg.factor), MIN_ZOOM, MAX_ZOOM)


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
		var ang_speed := lerpf(0.55, 1.35, (_curr_zoom - MIN_ZOOM) / (MAX_ZOOM - MIN_ZOOM))
		_glide_planet(move_input * ang_speed * delta)

	if Input.is_action_pressed("cam_rotate_left"):
		_target_yaw += 1.75 * delta
	if Input.is_action_pressed("cam_rotate_right"):
		_target_yaw -= 1.75 * delta

	if _follow_target != null and is_instance_valid(_follow_target) and _follow_target.global_position.length_squared() > 0.01:
		var target_up := _follow_target.global_position.normalized()
		_target_rot = Quaternion(Vector3.UP, target_up)

	var smooth := minf(1.0, delta * 11.0)
	_curr_rot = _curr_rot.slerp(_target_rot, smooth).normalized()
	_curr_yaw = lerp_angle(_curr_yaw, _target_yaw, smooth)
	_curr_pitch = lerpf(_curr_pitch, _target_pitch, smooth)
	_curr_zoom = lerpf(_curr_zoom, _target_zoom, smooth)

	quaternion = _curr_rot
	_yaw_pivot.rotation.y = _curr_yaw
	_pitch_pivot.rotation.x = _curr_pitch
	# Pull pivot slightly toward planet center when zoomed far out so full planet stays centered in frame
	var zoom_t := clampf((_curr_zoom - 18.0) / (MAX_ZOOM - 18.0), 0.0, 1.0)
	_surface_pivot.position.y = lerpf(planet_radius, 0.0, zoom_t * 0.88)
	camera.position = Vector3(0.0, 0.0, _curr_zoom)
