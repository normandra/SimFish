class_name VfxFactory
extends RefCounted
## Factory for stylized WebGL2-safe CPUParticles3D effects and contact shadows oriented radially on the planet.

const TEX_FLAME := preload("res://assets/kenney/particles/flame_01.png")
const TEX_FIRE := preload("res://assets/kenney/particles/fire_01.png")
const TEX_SMOKE := preload("res://assets/kenney/particles/smoke_04.png")
const TEX_SPARK := preload("res://assets/kenney/particles/spark_01.png")
const TEX_CIRCLE := preload("res://assets/kenney/particles/circle_05.png")
const TEX_STAR := preload("res://assets/kenney/particles/star_07.png")
const TEX_DIRT := preload("res://assets/kenney/particles/dirt_01.png")


static func _make_particle_material(tex: Texture2D, additive: bool = true) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD if additive else BaseMaterial3D.BLEND_MODE_MIX
	mat.vertex_color_use_as_albedo = true
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.billboard_keep_scale = true
	mat.no_depth_test = false
	mat.albedo_texture = tex
	return mat


static func _make_quad_mesh(size: Vector2) -> QuadMesh:
	var q := QuadMesh.new()
	q.size = size
	return q


static func _make_scale_curve(start_s: float, mid_s: float, end_s: float) -> Curve:
	var c := Curve.new()
	c.add_point(Vector2(0.0, start_s))
	c.add_point(Vector2(0.35, mid_s))
	c.add_point(Vector2(1.0, end_s))
	return c


static func _make_color_ramp(colors: Array[Color], offsets: Array[float]) -> Gradient:
	var g := Gradient.new()
	g.offsets = PackedFloat32Array(offsets)
	g.colors = PackedColorArray(colors)
	return g


static func create_campfire_bundle(parent: Node3D) -> Dictionary:
	var flames := CPUParticles3D.new()
	flames.name = "CampfireFlames"
	flames.amount = 18
	flames.lifetime = 0.72
	flames.randomness = 0.35
	flames.local_coords = true
	flames.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	flames.emission_sphere_radius = 0.22
	flames.direction = Vector3(0, 1, 0)
	flames.spread = 16.0
	flames.gravity = Vector3(0, 1.35, 0)
	flames.initial_velocity_min = 0.5
	flames.initial_velocity_max = 1.05
	flames.angular_velocity_min = -45.0
	flames.angular_velocity_max = 45.0
	flames.mesh = _make_quad_mesh(Vector2(0.62, 0.75))
	flames.material_override = _make_particle_material(TEX_FLAME, true)
	flames.scale_amount_curve = _make_scale_curve(0.55, 1.05, 0.15)
	flames.color_ramp = _make_color_ramp(
		[Color(1.0, 0.92, 0.45, 0.0), Color(1.0, 0.58, 0.14, 0.92), Color(0.9, 0.22, 0.05, 0.0)],
		[0.0, 0.28, 1.0]
	)
	flames.position = Vector3(0, 0.18, 0)
	parent.add_child(flames)

	var embers := CPUParticles3D.new()
	embers.name = "CampfireEmbers"
	embers.amount = 12
	embers.lifetime = 1.5
	embers.randomness = 0.45
	embers.local_coords = true
	embers.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	embers.emission_sphere_radius = 0.28
	embers.direction = Vector3(0, 1, 0)
	embers.spread = 28.0
	embers.gravity = Vector3(0.18, 0.65, -0.1)
	embers.initial_velocity_min = 0.85
	embers.initial_velocity_max = 1.65
	embers.mesh = _make_quad_mesh(Vector2(0.14, 0.14))
	embers.material_override = _make_particle_material(TEX_CIRCLE, true)
	embers.scale_amount_curve = _make_scale_curve(0.7, 1.0, 0.1)
	embers.color_ramp = _make_color_ramp(
		[Color(1.0, 0.85, 0.3, 0.0), Color(1.0, 0.55, 0.15, 0.95), Color(1.0, 0.25, 0.05, 0.0)],
		[0.0, 0.25, 1.0]
	)
	embers.position = Vector3(0, 0.25, 0)
	parent.add_child(embers)

	var smoke := CPUParticles3D.new()
	smoke.name = "CampfireSmoke"
	smoke.amount = 10
	smoke.lifetime = 2.6
	smoke.randomness = 0.35
	smoke.local_coords = true
	smoke.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	smoke.emission_sphere_radius = 0.18
	smoke.direction = Vector3(0.08, 1, 0.04)
	smoke.spread = 14.0
	smoke.gravity = Vector3(0.16, 0.32, 0.05)
	smoke.initial_velocity_min = 0.42
	smoke.initial_velocity_max = 0.68
	smoke.mesh = _make_quad_mesh(Vector2(0.75, 0.75))
	smoke.material_override = _make_particle_material(TEX_SMOKE, false)
	smoke.scale_amount_curve = _make_scale_curve(0.38, 0.95, 1.45)
	smoke.color_ramp = _make_color_ramp(
		[Color(0.55, 0.52, 0.50, 0.0), Color(0.65, 0.62, 0.60, 0.26), Color(0.75, 0.73, 0.72, 0.0)],
		[0.0, 0.25, 1.0]
	)
	smoke.position = Vector3(0, 0.65, 0)
	parent.add_child(smoke)

	return {"flames": flames, "embers": embers, "smoke": smoke}


static func create_fireflies(parent: Node3D, planet_r: float = PlanetTerrain.BASE_RADIUS) -> CPUParticles3D:
	var fireflies := CPUParticles3D.new()
	fireflies.name = "NightFireflies"
	fireflies.amount = 36
	fireflies.lifetime = 3.2
	fireflies.randomness = 0.6
	fireflies.local_coords = false
	fireflies.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	fireflies.emission_sphere_radius = planet_r + 1.2
	fireflies.direction = Vector3(0, 1, 0)
	fireflies.spread = 180.0
	fireflies.gravity = Vector3.ZERO
	fireflies.initial_velocity_min = 0.10
	fireflies.initial_velocity_max = 0.28
	fireflies.mesh = _make_quad_mesh(Vector2(0.24, 0.24))
	fireflies.material_override = _make_particle_material(TEX_CIRCLE, true)
	fireflies.scale_amount_curve = _make_scale_curve(0.2, 1.0, 0.1)
	fireflies.color_ramp = _make_color_ramp(
		[Color(0.75, 1.0, 0.45, 0.0), Color(0.85, 1.0, 0.48, 0.88), Color(0.6, 0.95, 0.4, 0.0)],
		[0.0, 0.5, 1.0]
	)
	fireflies.position = Vector3.ZERO
	fireflies.emitting = false
	parent.add_child(fireflies)
	return fireflies


static func create_ambient_motes(parent: Node3D, planet_r: float = PlanetTerrain.BASE_RADIUS) -> CPUParticles3D:
	var motes := CPUParticles3D.new()
	motes.name = "AmbientSunMotes"
	motes.amount = 28
	motes.lifetime = 3.6
	motes.randomness = 0.65
	motes.local_coords = false
	motes.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	motes.emission_sphere_radius = planet_r + 0.9
	motes.direction = Vector3(0.4, 0.2, 0.3)
	motes.spread = 180.0
	motes.gravity = Vector3.ZERO
	motes.initial_velocity_min = 0.12
	motes.initial_velocity_max = 0.34
	motes.mesh = _make_quad_mesh(Vector2(0.18, 0.18))
	motes.material_override = _make_particle_material(TEX_CIRCLE, true)
	motes.scale_amount_curve = _make_scale_curve(0.25, 0.95, 0.15)
	motes.color_ramp = _make_color_ramp(
		[Color(0.95, 0.96, 0.68, 0.0), Color(1.0, 0.96, 0.72, 0.55), Color(0.85, 0.92, 0.60, 0.0)],
		[0.0, 0.5, 1.0]
	)
	motes.position = Vector3.ZERO
	motes.emitting = true
	parent.add_child(motes)
	return motes


static func create_chimney_smoke(parent: Node3D, local_pos: Vector3) -> CPUParticles3D:
	var smoke := CPUParticles3D.new()
	smoke.name = "ChimneySmoke"
	smoke.amount = 7
	smoke.lifetime = 3.0
	smoke.randomness = 0.35
	smoke.local_coords = true
	smoke.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	smoke.emission_sphere_radius = 0.12
	smoke.direction = Vector3(0.12, 1.0, 0.05)
	smoke.spread = 12.0
	smoke.gravity = Vector3(0.18, 0.28, 0.04)
	smoke.initial_velocity_min = 0.35
	smoke.initial_velocity_max = 0.58
	smoke.mesh = _make_quad_mesh(Vector2(0.55, 0.55))
	smoke.material_override = _make_particle_material(TEX_SMOKE, false)
	smoke.scale_amount_curve = _make_scale_curve(0.35, 0.85, 1.35)
	smoke.color_ramp = _make_color_ramp(
		[Color(0.78, 0.76, 0.74, 0.0), Color(0.82, 0.80, 0.78, 0.24), Color(0.86, 0.85, 0.84, 0.0)],
		[0.0, 0.25, 1.0]
	)
	smoke.position = local_pos
	parent.add_child(smoke)
	return smoke


static func attach_contact_shadow(parent: Node3D, radius: float = 0.52) -> MeshInstance3D:
	var shadow := MeshInstance3D.new()
	shadow.name = "ContactShadow"
	var quad := QuadMesh.new()
	quad.size = Vector2(radius * 2.0, radius * 2.0)
	shadow.mesh = quad
	shadow.rotation_degrees.x = -90.0
	shadow.position = Vector3(0.0, 0.03, 0.0)
	shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_texture = TEX_CIRCLE
	mat.albedo_color = Color(0.05, 0.07, 0.14, 0.42)
	shadow.material_override = mat
	parent.add_child(shadow)
	return shadow


static func spawn_burst(parent: Node3D, world_pos: Vector3, kind: String) -> void:
	if parent == null or not is_instance_valid(parent):
		return
	var radial_up := world_pos.normalized() if world_pos.length_squared() > 0.01 else Vector3.UP

	var p := CPUParticles3D.new()
	p.one_shot = true
	p.explosiveness = 0.85
	p.local_coords = false

	match kind:
		"chop":
			p.amount = 10
			p.lifetime = 0.55
			p.direction = radial_up
			p.spread = 65.0
			p.gravity = -radial_up * 6.5
			p.initial_velocity_min = 1.6
			p.initial_velocity_max = 3.1
			p.mesh = _make_quad_mesh(Vector2(0.22, 0.22))
			p.material_override = _make_particle_material(TEX_DIRT, false)
			p.scale_amount_curve = _make_scale_curve(0.8, 1.0, 0.2)
			p.color_ramp = _make_color_ramp(
				[Color(0.82, 0.62, 0.36, 0.95), Color(0.55, 0.38, 0.20, 0.0)],
				[0.0, 1.0]
			)
		"forage":
			p.amount = 9
			p.lifetime = 0.65
			p.direction = radial_up
			p.spread = 70.0
			p.gravity = -radial_up * 2.5
			p.initial_velocity_min = 1.1
			p.initial_velocity_max = 2.1
			p.mesh = _make_quad_mesh(Vector2(0.24, 0.24))
			p.material_override = _make_particle_material(TEX_CIRCLE, false)
			p.scale_amount_curve = _make_scale_curve(0.6, 1.0, 0.1)
			p.color_ramp = _make_color_ramp(
				[Color(0.42, 0.85, 0.38, 0.92), Color(0.95, 0.32, 0.32, 0.0)],
				[0.0, 1.0]
			)
		"stoke":
			p.amount = 14
			p.lifetime = 0.85
			p.direction = radial_up
			p.spread = 35.0
			p.gravity = radial_up * 1.2
			p.initial_velocity_min = 1.4
			p.initial_velocity_max = 2.8
			p.mesh = _make_quad_mesh(Vector2(0.32, 0.32))
			p.material_override = _make_particle_material(TEX_SPARK, true)
			p.scale_amount_curve = _make_scale_curve(0.8, 1.2, 0.1)
			p.color_ramp = _make_color_ramp(
				[Color(1.0, 0.92, 0.45, 1.0), Color(1.0, 0.35, 0.05, 0.0)],
				[0.0, 1.0]
			)
		"social":
			p.amount = 6
			p.lifetime = 1.05
			p.direction = radial_up
			p.spread = 35.0
			p.gravity = radial_up * 0.45
			p.initial_velocity_min = 0.55
			p.initial_velocity_max = 1.05
			p.mesh = _make_quad_mesh(Vector2(0.28, 0.28))
			p.material_override = _make_particle_material(TEX_STAR, true)
			p.scale_amount_curve = _make_scale_curve(0.4, 1.0, 0.1)
			p.color_ramp = _make_color_ramp(
				[Color(1.0, 0.52, 0.72, 0.95), Color(1.0, 0.85, 0.4, 0.0)],
				[0.0, 1.0]
			)
		"sleep":
			p.amount = 4
			p.lifetime = 1.25
			p.direction = radial_up
			p.spread = 20.0
			p.gravity = radial_up * 0.25
			p.initial_velocity_min = 0.35
			p.initial_velocity_max = 0.65
			p.mesh = _make_quad_mesh(Vector2(0.3, 0.3))
			p.material_override = _make_particle_material(TEX_SMOKE, true)
			p.scale_amount_curve = _make_scale_curve(0.4, 0.95, 0.2)
			p.color_ramp = _make_color_ramp(
				[Color(0.68, 0.84, 1.0, 0.65), Color(0.68, 0.84, 1.0, 0.0)],
				[0.0, 1.0]
			)
		"eat":
			p.amount = 7
			p.lifetime = 0.6
			p.direction = radial_up
			p.spread = 55.0
			p.gravity = -radial_up * 3.2
			p.initial_velocity_min = 0.8
			p.initial_velocity_max = 1.6
			p.mesh = _make_quad_mesh(Vector2(0.2, 0.2))
			p.material_override = _make_particle_material(TEX_CIRCLE, false)
			p.scale_amount_curve = _make_scale_curve(0.65, 0.9, 0.1)
			p.color_ramp = _make_color_ramp(
				[Color(0.98, 0.78, 0.32, 0.9), Color(0.98, 0.62, 0.2, 0.0)],
				[0.0, 1.0]
			)
		"splash":
			p.amount = 12
			p.lifetime = 0.58
			p.direction = radial_up
			p.spread = 65.0
			p.gravity = -radial_up * 7.5
			p.initial_velocity_min = 1.6
			p.initial_velocity_max = 3.2
			p.mesh = _make_quad_mesh(Vector2(0.22, 0.22))
			p.material_override = _make_particle_material(TEX_CIRCLE, true)
			p.scale_amount_curve = _make_scale_curve(0.65, 1.05, 0.15)
			p.color_ramp = _make_color_ramp(
				[Color(0.55, 0.90, 1.0, 0.95), Color(0.82, 0.96, 1.0, 0.0)],
				[0.0, 1.0]
			)
		"step":
			p.amount = 4
			p.lifetime = 0.42
			p.direction = radial_up
			p.spread = 45.0
			p.gravity = -radial_up * 2.0
			p.initial_velocity_min = 0.4
			p.initial_velocity_max = 0.9
			p.mesh = _make_quad_mesh(Vector2(0.18, 0.18))
			p.material_override = _make_particle_material(TEX_SMOKE, false)
			p.scale_amount_curve = _make_scale_curve(0.4, 0.8, 0.1)
			p.color_ramp = _make_color_ramp(
				[Color(0.76, 0.70, 0.58, 0.45), Color(0.76, 0.70, 0.58, 0.0)],
				[0.0, 1.0]
			)
		_:
			p.amount = 12
			p.lifetime = 0.65
			p.direction = radial_up
			p.spread = 80.0
			p.gravity = radial_up * 0.15
			p.initial_velocity_min = 0.75
			p.initial_velocity_max = 1.55
			p.mesh = _make_quad_mesh(Vector2(0.42, 0.42))
			p.material_override = _make_particle_material(TEX_SMOKE, false)
			p.scale_amount_curve = _make_scale_curve(0.5, 1.0, 1.35)
			p.color_ramp = _make_color_ramp(
				[Color(0.76, 0.70, 0.60, 0.55), Color(0.76, 0.70, 0.60, 0.0)],
				[0.0, 1.0]
			)

	parent.add_child(p)
	p.global_position = world_pos
	p.emitting = true
	var tree := parent.get_tree()
	if tree != null:
		var wr: WeakRef = weakref(p)
		var timer := tree.create_timer(p.lifetime + 0.45)
		timer.timeout.connect(func() -> void:
			var obj: Variant = wr.get_ref()
			if obj != null and is_instance_valid(obj) and obj is Node:
				(obj as Node).queue_free()
		)
