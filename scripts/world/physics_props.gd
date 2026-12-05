class_name PhysicsProps
extends RefCounted
## Spawns physical Jolt RigidBody3D props (firewood logs & berry/food bundles) that bounce and settle naturally.

const LOG_SCENE := preload("res://assets/kenney/survival-kit/tree-log-small.glb")
const FOOD_SCENE := preload("res://assets/kenney/food-kit/apple.glb")


static func spawn_dropped_log(parent: Node3D, origin: Vector3) -> RigidBody3D:
	var body := RigidBody3D.new()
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

	parent.add_child(body)
	body.global_position = origin + Vector3(randf_range(-0.35, 0.35), 0.75, randf_range(-0.35, 0.35))
	body.apply_central_impulse(Vector3(randf_range(-1.8, 1.8), randf_range(2.2, 3.6), randf_range(-1.8, 1.8)))
	body.apply_torque_impulse(Vector3(randf_range(-1.2, 1.2), randf_range(-1.2, 1.2), randf_range(-1.2, 1.2)))
	_auto_despawn(body, 7.5)
	return body


static func spawn_dropped_food(parent: Node3D, origin: Vector3) -> RigidBody3D:
	var body := RigidBody3D.new()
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

	parent.add_child(body)
	body.global_position = origin + Vector3(randf_range(-0.25, 0.25), 0.65, randf_range(-0.25, 0.25))
	body.apply_central_impulse(Vector3(randf_range(-1.4, 1.4), randf_range(1.8, 2.9), randf_range(-1.4, 1.4)))
	_auto_despawn(body, 6.0)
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
