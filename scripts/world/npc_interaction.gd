class_name NpcInteraction
extends Node3D
## Pure Observer Jolt 3D raycast hover, selection, and double-click camera focus.

signal selection_changed(entity: Node)

var rts_camera: RtsCamera
var colony_world: ColonyWorld

var selected_entity: Node3D = null
var selected_npc: NpcAgent:
	get:
		return selected_entity as NpcAgent

var _hovered_entity: Node3D = null
var _last_click_time_ms: int = 0
var _last_clicked_entity: Node3D = null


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
			var hover := _raycast_inspectable(mm.position)
			if hover != _hovered_entity:
				if _hovered_entity != null and is_instance_valid(_hovered_entity) and _hovered_entity.has_method("set_hovered"):
					_hovered_entity.set_hovered(false)
				_hovered_entity = hover
				if _hovered_entity != null and _hovered_entity.has_method("set_hovered"):
					_hovered_entity.set_hovered(true)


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
