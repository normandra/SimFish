class_name PhysicsProps
extends RefCounted
## Spawns physical Jolt RigidBody3D logs & food bundles with radial planet gravity.

const LOG_SCENE := preload("res://assets/kenney/survival-kit/tree-log-small.glb")
const FOOD_SCENE := preload("res://assets/kenney/food-kit/apple.glb")
const STONE_SCENE := preload("res://assets/kenney/survival-kit/resource-stone.glb")


class RadialBody extends RigidBody3D:
	func _ready() -> void:
		gravity_scale = 0.0

	func _physics_process(_delta: float) -> void:
		if global_position.length_squared() > 0.01:
			apply_central_force(-global_position.normalized() * mass * 16.0)


static func spawn_dropped_log(parent: Node3D, origin: Vector3) -> RigidBody3D:
	var body := RadialBody.new()
	body.name = "DroppedLog_%d" % (randi() % 10000)
	body.mass = 3.5
	body.linear_damp = 0.35
	body.angular_damp = 0.45
	body.collision_layer = 8
	body.collision_mask = 1 | 8

	var col := CollisionShape3D.new()
	var shape := CylinderShape3D.new()
	shape.radius = 0.16
	shape.height = 0.62
	col.shape = shape
	col.rotation_degrees = Vector3(90, 0, 0)
	body.add_child(col)

	var mesh := LOG_SCENE.instantiate()
	mesh.scale = Vector3.ONE * 1.1
	body.add_child(mesh)

	var up := origin.normalized() if origin.length_squared() > 0.01 else Vector3.UP
	var tangent := (Vector3.RIGHT if absf(up.x) < 0.8 else Vector3.FORWARD).cross(up).normalized()
	var bitangent := up.cross(tangent).normalized()

	parent.add_child(body)
	body.global_position = origin + up * 0.75 + tangent * randf_range(-0.3, 0.3) + bitangent * randf_range(-0.3, 0.3)
	body.apply_central_impulse(up * randf_range(2.2, 3.4) + tangent * randf_range(-1.6, 1.6) + bitangent * randf_range(-1.6, 1.6))
	body.apply_torque_impulse(Vector3(randf_range(-1.2, 1.2), randf_range(-1.2, 1.2), randf_range(-1.2, 1.2)))
	_auto_despawn(body, 7.5)
	return body


static func spawn_dropped_food(parent: Node3D, origin: Vector3) -> RigidBody3D:
	var body := RadialBody.new()
	body.name = "DroppedFood_%d" % (randi() % 10000)
	body.mass = 1.2
	body.linear_damp = 0.4
	body.collision_layer = 8
	body.collision_mask = 1 | 8

	var col := CollisionShape3D.new()
	var shape := SphereShape3D.new()
	shape.radius = 0.16
	col.shape = shape
	body.add_child(col)

	var mesh := FOOD_SCENE.instantiate()
	mesh.scale = Vector3.ONE * 1.5
	body.add_child(mesh)

	var up := origin.normalized() if origin.length_squared() > 0.01 else Vector3.UP
	var tangent := (Vector3.RIGHT if absf(up.x) < 0.8 else Vector3.FORWARD).cross(up).normalized()
	var bitangent := up.cross(tangent).normalized()

	parent.add_child(body)
	body.global_position = origin + up * 0.65 + tangent * randf_range(-0.25, 0.25)
	body.apply_central_impulse(up * randf_range(1.8, 2.8) + tangent * randf_range(-1.3, 1.3) + bitangent * randf_range(-1.3, 1.3))
	_auto_despawn(body, 6.0)
	return body


static func spawn_dropped_mineral(parent: Node3D, origin: Vector3, kind: String) -> RigidBody3D:
	var body := RadialBody.new()
	body.name = "DroppedMineral_%d" % (randi() % 10000)
	body.mass = 4.0
	body.linear_damp = 0.4
	body.angular_damp = 0.5
	body.collision_layer = 8
	body.collision_mask = 1 | 8

	var col := CollisionShape3D.new()
	var shape := SphereShape3D.new()
	shape.radius = 0.18
	col.shape = shape
	body.add_child(col)

	var mesh := STONE_SCENE.instantiate()
	mesh.scale = Vector3.ONE * 1.15
	body.add_child(mesh)

	var up := origin.normalized() if origin.length_squared() > 0.01 else Vector3.UP
	var tangent := (Vector3.RIGHT if absf(up.x) < 0.8 else Vector3.FORWARD).cross(up).normalized()
	var bitangent := up.cross(tangent).normalized()

	parent.add_child(body)
	body.global_position = origin + up * 0.72 + tangent * randf_range(-0.25, 0.25)
	body.apply_central_impulse(up * randf_range(2.0, 3.0) + tangent * randf_range(-1.4, 1.4) + bitangent * randf_range(-1.4, 1.4))
	body.apply_torque_impulse(Vector3(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0), randf_range(-1.0, 1.0)))
	_auto_despawn(body, 6.5)
	return body


static func _auto_despawn(body: RigidBody3D, delay: float) -> void:
	var tree := body.get_tree()
	if tree == null:
		return
	var wr: WeakRef = weakref(body)
	var timer := tree.create_timer(delay)
	timer.timeout.connect(func() -> void:
		var obj: Variant = wr.get_ref()
		if obj != null and is_instance_valid(obj) and obj is Node:
			(obj as Node).queue_free()
	)
