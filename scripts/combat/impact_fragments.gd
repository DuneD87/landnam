extends RefCounted

## Fragmentos pequeños de un impacto. Se reparten tres mallas húmedas entre los
## cuerpos y solo chocan con el escenario, incluso si nacen dentro de la víctima.
const MAX_ALIVE := 32
static var _alive: Array[RigidBody3D] = []
static var _meshes: Array[ArrayMesh] = []


static func prepare() -> void:
	if not _meshes.is_empty():
		return
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.26
	mat.clearcoat_enabled = true
	mat.clearcoat = 0.8
	mat.clearcoat_roughness = 0.18
	var sphere := SphereMesh.new()
	sphere.radius = 1.0
	sphere.height = 2.0
	sphere.radial_segments = 8
	sphere.rings = 5
	for i in 3:
		var arrays := sphere.get_mesh_arrays()
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var colors := PackedColorArray()
		for j in vertices.size():
			var p := vertices[j]
			var ridge := sin(5.0 * p.y + p.x * 4.0 + i) * cos(4.0 * p.z + i)
			var radius := 0.85 + 0.24 * ridge - 0.24 * p.y
			vertices[j] = Vector3(p.x * radius + 0.22 * p.y * p.y, p.y * (1.1 + 0.3 * i), p.z * radius)
			colors.append(Color(0.13, 0.002, 0.004).lerp(Color(0.62, 0.06, 0.035), smoothstep(0.1, 0.9, ridge)))
		arrays[Mesh.ARRAY_VERTEX] = vertices
		arrays[Mesh.ARRAY_COLOR] = colors
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		mesh.surface_set_material(0, mat)
		_meshes.append(mesh)


static func burst(host: Node, point: Vector3, dir: Vector3, up: Vector3, power: float) -> void:
	if up.is_zero_approx() or SettingsManager.gore_level() != SettingsManager.GORE_FULL:
		return
	prepare()
	for i in range(_alive.size() - 1, -1, -1):
		if not is_instance_valid(_alive[i]):
			_alive.remove_at(i)
	var amount := clampi(roundi(3.0 * power), 1, 6)
	var across := dir.cross(up).normalized()
	for i in amount:
		if _alive.size() >= MAX_ALIVE:
			_alive.pop_front().queue_free()
		var body := RigidBody3D.new()
		body.name = "ImpactFragment"
		body.collision_layer = 0
		body.collision_mask = PhysicsLayers.WORLD
		body.gravity_scale = 0.0
		body.mass = 0.045
		body.continuous_cd = true
		var radius := randf_range(0.029, 0.055) * clampf(sqrt(power), 0.8, 1.35)
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(1.3, 1.95, 1.3) * radius
		shape.shape = box
		body.add_child(shape)
		var piece := MeshInstance3D.new()
		piece.mesh = _meshes.pick_random()
		piece.scale = Vector3.ONE * radius
		piece.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		body.add_child(piece)
		host.add_child(body)
		body.add_to_group(&"floating_origin")
		body.global_position = point
		body.reset_physics_interpolation()
		body.constant_force = -up * 9.8 * body.mass
		body.max_contacts_reported = 1
		body.contact_monitor = true
		body.body_entered.connect(_land.bind(body, up, radius), CONNECT_ONE_SHOT | CONNECT_DEFERRED)
		body.linear_velocity = dir * randf_range(1.2, 3.2) + up * randf_range(0.6, 2.1) + across * randf_range(-1.6, 1.6)
		body.angular_velocity = Vector3(randf_range(-17, 17), randf_range(-17, 17), randf_range(-17, 17))
		_alive.append(body)
		var tween := body.create_tween()
		tween.tween_interval(randf_range(2.4, 3.8))
		tween.tween_property(piece, "scale", Vector3.ZERO, 0.38)
		tween.tween_callback(body.queue_free)


static func _land(_surface: Node, piece: RigidBody3D, up: Vector3, radius: float) -> void:
	if not is_instance_valid(piece) or not piece.is_inside_tree():
		return
	piece.linear_damp = 8.0
	piece.angular_damp = 12.0
	BloodPool.spawn(piece, piece.global_position, -up, radius * 8.0, 0.09, PhysicsLayers.WORLD, true)
