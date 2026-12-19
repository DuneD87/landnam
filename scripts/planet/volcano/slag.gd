extends MultiMeshInstance3D

## Un solo lote de fragmentos por impacto. Las lascas usan la misma malla
## de basalto facetado, con escala, orientación y calor propios.
const MATERIAL = preload("res://shaders/volcano/slag.gdshader")
const COUNT := 40
static var _stone: ArrayMesh


func _init() -> void:
	if _stone == null:
		_stone = _broken_basalt()
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_custom_data = true
	multimesh.mesh = _stone
	multimesh.instance_count = COUNT
	multimesh.visible_instance_count = 0
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


static func _broken_basalt() -> ArrayMesh:
	# Base enterrada y dos cortes inclinados. Caras planas en el shader.
	var vertices := PackedVector3Array([
		Vector3(0,-1.7,0),
		Vector3(-0.88,0.12,-0.52), Vector3(0.07,-0.1,-1.0), Vector3(0.94,0.22,-0.41),
		Vector3(0.76,0.05,0.48), Vector3(-0.34,0.35,0.92), Vector3(-1,0.01,0.14),
		Vector3(-0.56,0.96,-0.25), Vector3(0.53,0.65,-0.46), Vector3(0.36,0.57,0.37),
		Vector3(-0.23,0.86,0.62)
	])
	var indices := PackedInt32Array([
		0,2,1, 0,3,2, 0,4,3, 0,5,4, 0,6,5, 0,1,6,
		1,2,7, 2,8,7, 2,3,8, 3,4,8, 4,9,8, 4,5,9, 5,10,9, 5,6,10, 6,7,10, 6,1,7,
		7,8,9, 7,9,10
	])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var material := ShaderMaterial.new()
	material.shader = MATERIAL
	mesh.surface_set_material(0, material)
	return mesh


func scatter(seed_value: int, space: PhysicsDirectSpaceState3D, ground: Callable, oblique: float) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var count := 0
	# La parte más pesada queda semienterrada. La proyección del golpe
	# arrastra los fragmentos ligeros en la dirección del proyectil.
	for i in COUNT:
		var angle := rng.randf_range(0, TAU)
		var distance := rng.randf_range(0.7, 1.65)
		var size := rng.randf_range(0.26, 0.68)
		var heat := rng.randf_range(0.65, 1.0)
		if i == 0:
			distance = 0.0
			size = 1.18
			heat = 1.0
		elif i >= 9 and i < 28:
			distance = rng.randf_range(1.2, 3.9)
			size = rng.randf_range(0.16, 0.62)
			heat *= rng.randf_range(0.04, 0.43)
		elif i >= 28:
			distance = rng.randf_range(3.5, 6.7)
			size = rng.randf_range(0.08, 0.28)
			heat *= rng.randf()
		var p := Vector3(cos(angle), 0.0, sin(angle)) * distance
		p.x += distance * oblique * 0.76
		if space != null:
			# Cada fragmento toca la superficie aunque cambie la pendiente.
			var query := PhysicsRayQueryParameters3D.create(to_global(p + Vector3.UP * 2.5),
				to_global(p - Vector3.UP * 2.5), PhysicsLayers.WORLD)
			var hit := space.intersect_ray(query)
			if not hit.is_empty():
				p = to_local(hit.position)
			elif ground.is_valid():
				# Al observar desde lejos puede faltar el colisionador.
				var depth: float = ground.call(to_global(p))
				if not is_finite(depth) or absf(depth) > 2.5 * global_basis.y.length():
					continue
				p.y -= depth / global_basis.y.length()
			else:
				continue
		var scale_xyz := Vector3(rng.randf_range(0.68, 1.25), rng.randf_range(0.52, 1.26), rng.randf_range(0.48, 0.84)) * size
		var rotation_y := -angle + rng.randf_range(-0.9, 0.9)
		var axes := Basis(Vector3.UP, rotation_y) * Basis(Vector3.RIGHT, rng.randf_range(-0.42, 0.42))
		multimesh.set_instance_transform(count, Transform3D(axes * Basis.from_scale(scale_xyz), p))
		multimesh.set_instance_custom_data(count, Color(heat, rng.randf(), 0, 1))
		count += 1
	multimesh.visible_instance_count = count
