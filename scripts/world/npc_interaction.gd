class_name NpcInteraction
extends Node3D
## Handles Jolt 3D raycast hover, selection, and radial drag-and-drop relocation on the planet.

signal selection_changed(npc: Node)
signal drag_hint_changed(visible: bool, hint_text: String)

const SHADER_RING := preload("res://shaders/selection_ring.gdshader")
const DRAG_THRESHOLD_PX: float = 6.0

var rts_camera: RtsCamera
var colony_world: ColonyWorld

var selected_npc: NpcAgent = null
var _hovered_npc: NpcAgent = null
var _pressed_npc: NpcAgent = null
var _press_screen_pos: Vector2 = Vector2.ZERO
var _is_dragging: bool = false
var _last_click_time_ms: int = 0
var _last_clicked_npc: NpcAgent = null

var _drop_ring: MeshInstance3D
var _drop_ring_mat: ShaderMaterial


func _ready() -> void:
	_drop_ring = MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2(1.45, 1.45)
	_drop_ring.mesh = quad
	_drop_ring_mat = ShaderMaterial.new()
	_drop_ring_mat.shader = SHADER_RING
	_drop_ring_mat.set_shader_parameter("ring_color", Color(0.45, 0.96, 0.56, 0.92))
	_drop_ring.material_override = _drop_ring_mat
	_drop_ring.visible = false
	add_child(_drop_ring)


func select_npc(npc: NpcAgent) -> void:
	if selected_npc == npc:
		return
	if selected_npc != null and is_instance_valid(selected_npc):
		selected_npc.set_selected(false)
	selected_npc = npc
	if selected_npc != null and is_instance_valid(selected_npc):
		selected_npc.set_selected(true)
	else:
		if rts_camera != null:
			rts_camera.clear_follow_target()
	selection_changed.emit(selected_npc)


func _unhandled_input(event: InputEvent) -> void:
	if rts_camera == null or rts_camera.camera == null:
		return

	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				if get_viewport().gui_get_hovered_control() != null:
					return
				var hit_npc := _raycast_npc(mb.position)
				_pressed_npc = hit_npc
				_press_screen_pos = mb.position
				_is_dragging = false
				if hit_npc != null:
					select_npc(hit_npc)
					var now := Time.get_ticks_msec()
					if _last_clicked_npc == hit_npc and now - _last_click_time_ms < 360:
						rts_camera.set_follow_target(hit_npc)
					_last_clicked_npc = hit_npc
					_last_click_time_ms = now
				else:
					select_npc(null)
			else:
				if _is_dragging and _pressed_npc != null and is_instance_valid(_pressed_npc):
					_pressed_npc.end_drag(colony_world)
				_is_dragging = false
				_pressed_npc = null
				_drop_ring.visible = false
				drag_hint_changed.emit(false, "")

	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if _pressed_npc != null and is_instance_valid(_pressed_npc):
			if not _is_dragging and mm.position.distance_to(_press_screen_pos) >= DRAG_THRESHOLD_PX:
				_is_dragging = true
				rts_camera.clear_follow_target()
				_pressed_npc.begin_drag()
				_drop_ring.visible = true
		elif get_viewport().gui_get_hovered_control() == null:
			var hover := _raycast_npc(mm.position)
			if hover != _hovered_npc:
				if _hovered_npc != null and is_instance_valid(_hovered_npc):
					_hovered_npc.set_hovered(false)
				_hovered_npc = hover
				if _hovered_npc != null:
					_hovered_npc.set_hovered(true)


func _process(delta: float) -> void:
	if _is_dragging and _pressed_npc != null and is_instance_valid(_pressed_npc):
		var mouse_pos := get_viewport().get_mouse_position()
		var surface_hit := _raycast_planet_surface(mouse_pos)
		_pressed_npc.update_drag_target(surface_hit, delta)
		var up := surface_hit.normalized() if surface_hit.length_squared() > 0.01 else Vector3.UP
		_drop_ring.global_position = surface_hit + up * 0.06
		if colony_world != null:
			_drop_ring.global_basis = colony_world.get_surface_basis(up).rotated(colony_world.get_surface_basis(up).x, -PI * 0.5)
			var ctx := colony_world.describe_drop_context(surface_hit, _pressed_npc)
			drag_hint_changed.emit(true, ctx["label"])


func _raycast_npc(screen_pos: Vector2) -> NpcAgent:
	var cam := rts_camera.camera
	var from := cam.project_ray_origin(screen_pos)
	var to := from + cam.project_ray_normal(screen_pos) * 120.0
	var query := PhysicsRayQueryParameters3D.create(from, to, 2)
	query.collide_with_areas = false
	query.collide_with_bodies = true
	var result := get_world_3d().direct_space_state.intersect_ray(query)
	if not result.is_empty():
		var col: Object = result.get("collider")
		if col is NpcAgent:
			return col as NpcAgent
	return null


func _raycast_planet_surface(screen_pos: Vector2) -> Vector3:
	var cam := rts_camera.camera
	var from := cam.project_ray_origin(screen_pos)
	var dir := cam.project_ray_normal(screen_pos)
	var query := PhysicsRayQueryParameters3D.create(from, from + dir * 120.0, 1)
	query.collide_with_areas = false
	query.collide_with_bodies = true
	var result := get_world_3d().direct_space_state.intersect_ray(query)
	if not result.is_empty():
		return result["position"] as Vector3
	# Analytic sphere fallback if cursor is near horizon edge
	var r := 11.5
	var b := from.dot(dir)
	var c := from.length_squared() - r * r
	var disc := b * b - c
	if disc >= 0.0:
		var t := -b - sqrt(disc)
		if t > 0.0:
			return from + dir * t
	return Vector3(0.0, r, 0.0)
