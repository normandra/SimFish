class_name RtsCamera
extends Node3D
## Smooth orbital RTS camera with WASD/Arrow pan, middle-drag pan, right-drag/Q-E orbit, zoom, and NPC follow.

const PAN_BOUNDS: float = 13.0
const MIN_ZOOM: float = 7.5
const MAX_ZOOM: float = 28.0
const MIN_PITCH_DEG: float = 24.0
const MAX_PITCH_DEG: float = 72.0

var _yaw_pivot: Node3D
var _pitch_pivot: Node3D
var camera: Camera3D

var _target_pos: Vector3 = Vector3(0.0, 0.0, 0.0)
var _target_yaw: float = deg_to_rad(32.0)
var _target_pitch: float = deg_to_rad(-42.0)
var _target_zoom: float = 15.5

var _curr_yaw: float = deg_to_rad(32.0)
var _curr_pitch: float = deg_to_rad(-42.0)
var _curr_zoom: float = 15.5

var _is_orbiting: bool = false
var _is_panning: bool = false
var _follow_target: Node3D = null


func _ready() -> void:
	_yaw_pivot = Node3D.new()
	_yaw_pivot.name = "YawPivot"
	add_child(_yaw_pivot)

	_pitch_pivot = Node3D.new()
	_pitch_pivot.name = "PitchPivot"
	_yaw_pivot.add_child(_pitch_pivot)

	camera = Camera3D.new()
	camera.name = "MainCamera"
	camera.fov = 46.0
	camera.near = 0.2
	camera.far = 120.0
	camera.current = true
	_pitch_pivot.add_child(camera)

	global_position = _target_pos
	_yaw_pivot.rotation.y = _curr_yaw
	_pitch_pivot.rotation.x = _curr_pitch
	camera.position = Vector3(0.0, 0.0, _curr_zoom)


func set_follow_target(node: Node3D) -> void:
	_follow_target = node


func clear_follow_target() -> void:
	_follow_target = null


func is_following() -> bool:
	return _follow_target != null and is_instance_valid(_follow_target)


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
			var pan_scale := _curr_zoom * 0.0018
			var right := Vector3(cos(_curr_yaw), 0.0, -sin(_curr_yaw))
			var forward := Vector3(sin(_curr_yaw), 0.0, cos(_curr_yaw))
			_target_pos -= right * mm.relative.x * pan_scale
			_target_pos -= forward * mm.relative.y * pan_scale
			_clamp_target()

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
		var speed := lerpf(7.5, 16.5, (_curr_zoom - MIN_ZOOM) / (MAX_ZOOM - MIN_ZOOM))
		var right := Vector3(cos(_curr_yaw), 0.0, -sin(_curr_yaw))
		var forward := Vector3(sin(_curr_yaw), 0.0, cos(_curr_yaw))
		_target_pos += (right * move_input.x + forward * move_input.y) * speed * delta
		_clamp_target()

	if Input.is_action_pressed("cam_rotate_left"):
		_target_yaw += 1.75 * delta
	if Input.is_action_pressed("cam_rotate_right"):
		_target_yaw -= 1.75 * delta

	if _follow_target != null and is_instance_valid(_follow_target):
		_target_pos = Vector3(_follow_target.global_position.x, 0.0, _follow_target.global_position.z)
		_clamp_target()

	var smooth := minf(1.0, delta * 12.0)
	global_position = global_position.lerp(_target_pos, smooth)
	_curr_yaw = lerp_angle(_curr_yaw, _target_yaw, smooth)
	_curr_pitch = lerpf(_curr_pitch, _target_pitch, smooth)
	_curr_zoom = lerpf(_curr_zoom, _target_zoom, smooth)

	_yaw_pivot.rotation.y = _curr_yaw
	_pitch_pivot.rotation.x = _curr_pitch
	camera.position = Vector3(0.0, 0.0, _curr_zoom)


func _clamp_target() -> void:
	_target_pos.x = clampf(_target_pos.x, -PAN_BOUNDS, PAN_BOUNDS)
	_target_pos.z = clampf(_target_pos.z, -PAN_BOUNDS, PAN_BOUNDS)
	_target_pos.y = 0.0
