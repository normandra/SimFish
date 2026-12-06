class_name InspectableEntity
extends Node3D
## Base class for clickable/focusable planet entities (trees, bushes, mine veins, buildings).

const SHADER_RING := preload("res://shaders/selection_ring.gdshader")
const MAX_HISTORY: int = 40

var history: PackedStringArray = PackedStringArray()
var _pick_body: StaticBody3D
var _ring_mesh: MeshInstance3D
var _ring_mat: ShaderMaterial
var _is_selected: bool = false
var _is_hovered: bool = false


func setup_pick_collider(radius: float, height: float, ring_size: float = 1.6) -> void:
	if is_instance_valid(_pick_body):
		_pick_body.queue_free()

	_pick_body = StaticBody3D.new()
	_pick_body.name = "PickCollider"
	_pick_body.collision_layer = 16
	_pick_body.collision_mask = 0
	_pick_body.set_meta("inspect_owner", self)
	var col := CollisionShape3D.new()
	var shape := CylinderShape3D.new()
	shape.radius = radius
	shape.height = height
	col.shape = shape
	col.position = Vector3(0.0, height * 0.45, 0.0)
	_pick_body.add_child(col)
	add_child(_pick_body)

	if not is_instance_valid(_ring_mesh):
		_ring_mesh = MeshInstance3D.new()
		var quad := QuadMesh.new()
		quad.size = Vector2(ring_size, ring_size)
		_ring_mesh.mesh = quad
		_ring_mesh.rotation_degrees.x = -90.0
		_ring_mesh.position = Vector3(0.0, 0.06, 0.0)
		_ring_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_ring_mat = ShaderMaterial.new()
		_ring_mat.shader = SHADER_RING
		_ring_mesh.material_override = _ring_mat
		_ring_mesh.visible = false
		add_child(_ring_mesh)


func set_selected(selected: bool) -> void:
	_is_selected = selected
	_refresh_ring()


func set_hovered(hovered: bool) -> void:
	_is_hovered = hovered
	_refresh_ring()


func _refresh_ring() -> void:
	if not is_instance_valid(_ring_mesh):
		return
	_ring_mesh.visible = _is_selected or _is_hovered
	if _is_selected:
		_ring_mat.set_shader_parameter("ring_color", Color(1.0, 0.80, 0.24, 0.95))
	elif _is_hovered:
		_ring_mat.set_shader_parameter("ring_color", Color(0.35, 0.90, 0.88, 0.72))


func record_history(event_text: String, world_ref: Node = null) -> void:
	var ts: String = "D1 15:21"
	if world_ref != null and world_ref.has_method("get_timestamp"):
		ts = str(world_ref.get_timestamp())
	history.append("[%s] %s" % [ts, event_text])
	while history.size() > MAX_HISTORY:
		history.remove_at(0)


func get_history_entries(limit: int = 20) -> PackedStringArray:
	var out := PackedStringArray()
	var stop_idx := maxi(0, history.size() - limit)
	for i in range(history.size() - 1, stop_idx - 1, -1):
		out.append(history[i])
	return out


func get_inspect_data() -> Dictionary:
	return {
		"kind": "entity",
		"title": name,
		"subtitle": "Planet Entity",
		"icon_key": "target",
		"bars": [],
		"stats": [],
		"history": get_history_entries(20),
	}
