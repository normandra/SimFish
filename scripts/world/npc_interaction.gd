class_name NpcInteraction
extends Node3D
## Pure Observer Jolt 3D raycast hover/selection + explicit Minecraft-style Dig Mode voxel cursor & mining.

signal selection_changed(entity: Node)
signal block_dug(result: Dictionary)

var rts_camera: RtsCamera
var colony_world: ColonyWorld

var dig_mode: bool = false
var selected_entity: Node3D = null
var selected_npc: NpcAgent:
	get:
		return selected_entity as NpcAgent

var _hovered_entity: Node3D = null
var _hovered_voxel: Dictionary = {}
var _dig_cursor: MeshInstance3D = null
var _dig_cursor_mat: StandardMaterial3D = null
var _last_click_time_ms: int = 0
var _last_clicked_entity: Node3D = null


func _ready() -> void:
	_ensure_dig_cursor()


func _ensure_dig_cursor() -> void:
	if _dig_cursor != null and is_instance_valid(_dig_cursor):
		return
	_dig_cursor = MeshInstance3D.new()
	_dig_cursor.name = "DigVoxelCursor"
	_dig_cursor.visible = false
	_dig_cursor.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_dig_cursor.mesh = ImmediateMesh.new()
	_dig_cursor_mat = StandardMaterial3D.new()
	_dig_cursor_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_dig_cursor_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_dig_cursor_mat.albedo_color = Color(1.0, 0.90, 0.34, 0.96)
	_dig_cursor_mat.no_depth_test = false
	_dig_cursor.material_override = _dig_cursor_mat
	add_child(_dig_cursor)


func set_dig_mode(enabled: bool) -> void:
	dig_mode = enabled
	if not dig_mode:
		_hovered_voxel.clear()
		if _dig_cursor != null:
			_dig_cursor.visible = false
	elif _hovered_entity != null and is_instance_valid(_hovered_entity) and _hovered_entity.has_method("set_hovered"):
		_hovered_entity.set_hovered(false)
		_hovered_entity = null


func select_entity(entity: Node3D) -> void:
	if selected_entity == entity:
		return
	if selected_entity != null and is_instance_valid(selected_entity) and selected_entity.has_method("set_selected"):
		selected_entity.set_selected(false)
	selected_entity = entity
	if selected_entity != null and is_instance_valid(selected_entity) and selected_entity.has_method("set_selected"):
		selected_entity.set_selected(true)
	else:
		if rts_camera != null:
			rts_camera.clear_follow_target()
	selection_changed.emit(selected_entity)


func select_npc(npc: NpcAgent) -> void:
	select_entity(npc)


func _unhandled_input(event: InputEvent) -> void:
	if rts_camera == null or rts_camera.camera == null:
		return

	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
			if get_viewport().gui_get_hovered_control() != null:
				return
			if dig_mode:
				_handle_dig_click(mb.position)
				return
			var hit := _raycast_inspectable(mb.position)
			if hit != null:
				select_entity(hit)
				var now := Time.get_ticks_msec()
				if _last_clicked_entity == hit and now - _last_click_time_ms < 360:
					rts_camera.set_follow_target(hit)
				_last_clicked_entity = hit
				_last_click_time_ms = now
			else:
				select_entity(null)

	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if get_viewport().gui_get_hovered_control() == null:
			if dig_mode:
				var v_hit := _raycast_terrain_voxel(mm.position)
				_update_dig_cursor(v_hit)
				return
			var hover := _raycast_inspectable(mm.position)
			if hover != _hovered_entity:
				if _hovered_entity != null and is_instance_valid(_hovered_entity) and _hovered_entity.has_method("set_hovered"):
					_hovered_entity.set_hovered(false)
				_hovered_entity = hover
				if _hovered_entity != null and _hovered_entity.has_method("set_hovered"):
					_hovered_entity.set_hovered(true)
		elif _dig_cursor != null:
			_dig_cursor.visible = false


func _handle_dig_click(screen_pos: Vector2) -> void:
	var v_hit := _raycast_terrain_voxel(screen_pos)
	if not bool(v_hit.get("ok", false)) or colony_world == null:
		return
	var res: Dictionary = colony_world.dig_terrain_voxel(int(v_hit["cid"]), int(v_hit["layer"]))
	if bool(res.get("ok", false)):
		block_dug.emit(res)
	_update_dig_cursor(_raycast_terrain_voxel(screen_pos))


func _raycast_terrain_voxel(screen_pos: Vector2) -> Dictionary:
	if rts_camera == null or rts_camera.camera == null or colony_world == null or colony_world.planet_terrain == null:
		return {"ok": false}
	var cam := rts_camera.camera
	var from := cam.project_ray_origin(screen_pos)
	var to := from + cam.project_ray_normal(screen_pos) * 230.0
	var space := get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(from, to, 1)
	q.collide_with_areas = false
	q.collide_with_bodies = true
	var res := space.intersect_ray(q)
	if res.is_empty():
		return {"ok": false}
	return colony_world.planet_terrain.pick_voxel_from_hit(res.get("position", Vector3.ZERO), res.get("normal", Vector3.UP))


func _update_dig_cursor(v_info: Dictionary) -> void:
	_ensure_dig_cursor()
	_hovered_voxel = v_info
	if not dig_mode or not bool(v_info.get("ok", false)):
		_dig_cursor.visible = false
		return
	var corners: Array = v_info.get("corners", [])
	if corners.size() < 4:
		_dig_cursor.visible = false
		return
	var r_in: float = float(v_info.get("r_inner", 23.0)) - 0.018
	var r_out: float = float(v_info.get("r_outer", 24.0)) + 0.022
	var im := _dig_cursor.mesh as ImmediateMesh
	im.clear_surfaces()
	var can_break: bool = bool(v_info.get("breakable", true))
	if _dig_cursor_mat != null:
		_dig_cursor_mat.albedo_color = Color(1.0, 0.90, 0.34, 0.98) if can_break else Color(0.95, 0.30, 0.25, 0.92)
	im.surface_begin(Mesh.PRIMITIVE_LINES)
	for i in 4:
		var ni: int = (i + 1) % 4
		var a: Vector3 = corners[i]
		var b: Vector3 = corners[ni]
		im.surface_add_vertex(a * r_out)
		im.surface_add_vertex(b * r_out)
		im.surface_add_vertex(a * r_in)
		im.surface_add_vertex(b * r_in)
		im.surface_add_vertex(a * r_in)
		im.surface_add_vertex(a * r_out)
	im.surface_end()
	_dig_cursor.visible = true


func _raycast_inspectable(screen_pos: Vector2) -> Node3D:
	var cam := rts_camera.camera
	var from := cam.project_ray_origin(screen_pos)
	var to := from + cam.project_ray_normal(screen_pos) * 230.0
	var space := get_world_3d().direct_space_state

	# Layer 2: Villagers & Wildlife (priority)
	var q_npc := PhysicsRayQueryParameters3D.create(from, to, 2)
	q_npc.collide_with_areas = false
	q_npc.collide_with_bodies = true
	var res_npc := space.intersect_ray(q_npc)
	if not res_npc.is_empty():
		var col: Object = res_npc.get("collider")
		if col is NpcAgent or col is AnimalAgent:
			return col as Node3D

	# Layer 16: Inspectable Trees, Bushes, Mine Veins, and Buildings
	var q_ent := PhysicsRayQueryParameters3D.create(from, to, 16)
	q_ent.collide_with_areas = false
	q_ent.collide_with_bodies = true
	var res_ent := space.intersect_ray(q_ent)
	if not res_ent.is_empty():
		var col: Object = res_ent.get("collider")
		if col != null and col.has_meta("inspect_owner"):
			var owner: Variant = col.get_meta("inspect_owner")
			if owner is Node3D and is_instance_valid(owner):
				return owner as Node3D
	return null
