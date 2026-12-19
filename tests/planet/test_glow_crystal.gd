extends Node3D
## godot --headless --rendering-method gl_compatibility --path . res://tests/planet/test_glow_crystal.tscn
## Cristales luminosos de las cuevas: mallas, colisión, luz a escala 1 y el registro en planet_earth.json.

const COLORS := ["blue", "violet", "green"]

var failures := 0


func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	# Mallas: todas las variantes con caras hacia fuera y la punta arriba.
	for variant in GlowCrystal.VARIANTS:
		var mesh := GlowCrystal.get_mesh(variant)
		check(mesh != null and mesh.get_surface_count() == 1, "malla de la variante %d" % variant)
		var aabb := mesh.get_aabb()
		check(aabb.end.y > 1.0 and aabb.end.y < 2.6, "alto de la variante %d: %.2f" % [variant, aabb.end.y])
		check(aabb.position.y > -0.5, "la base no baja de -0,5 m (%d)" % variant)
		var arrays := mesh.surface_get_arrays(0)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
		check(verts.size() % 3 == 0 and verts.size() > 200, "triángulos de la variante %d" % variant)
		var inward := 0
		for t in verts.size() / 3:
			var a := verts[t * 3]
			var b := verts[t * 3 + 1]
			var c := verts[t * 3 + 2]
			# Godot dibuja la cara de delante en sentido horario: la normal sale de ese orden.
			if (c - a).cross(b - a).dot(normals[t * 3]) <= 0.0:
				inward += 1
		check(inward == 0, "normales coherentes con el orden (%d al revés)" % inward)
		var hmax := 0.0
		for col in colors:
			hmax = maxf(hmax, col.r)
		check(is_equal_approx(hmax, 1.0), "COLOR.r llega a 1 en las puntas")
		var shape := GlowCrystal.get_shape(variant) as ConvexPolygonShape3D
		check(shape != null and shape.points.size() > 20, "forma de colisión de la variante %d" % variant)
	check(GlowCrystal.get_mesh(2) == GlowCrystal.get_mesh(2), "mallas compartidas")

	# Escenas: el instancer escala la raíz; la luz queda a escala 1 con el alcance escalado.
	for color in COLORS:
		var scene := load("res://scenes/planet/planet_items/rocks/glow_crystal_%s.tscn" % color) as PackedScene
		check(scene != null, "escena " + color)
		var node := scene.instantiate() as GlowCrystal
		check(node.get_child(0) is MeshInstance3D, "el primer hijo es la malla (lo exige Planet)")
		node.transform = Transform3D(Basis(Vector3(0.3, 1, 0.2).normalized(), 0.7).scaled(Vector3.ONE * 1.25),
			Vector3(10, -40, 3))
		add_child(node)
		var light := node.get_node("Glow") as OmniLight3D
		check(absf(light.global_basis.get_scale().x - 1.0) < 1e-4, "luz a escala 1 (%s)" % color)
		check(absf(light.omni_range - node.light_range * 1.25) < 1e-3, "alcance escalado (%s)" % color)
		check(not light.shadow_enabled and light.distance_fade_enabled, "luz sin sombra y con desvanecido")
		check(light.global_position.distance_to(node.global_position) > 1.0, "la luz va en el aire")
		var crystals := node.get_node("Crystals") as MeshInstance3D
		check(crystals.mesh == GlowCrystal.get_mesh(GlowCrystal.variant_at(node.global_position)),
			"malla por la posición")
		var mat := crystals.material_override as ShaderMaterial
		check(mat != null and mat.shader.resource_path.ends_with("glow_crystal.gdshader"), "material " + color)
		check((node.get_node("Shape") as CollisionShape3D).shape != null, "colisión " + color)
		node.queue_free()

	# Variantes repartidas por la posición.
	var seen := {}
	for i in 200:
		seen[GlowCrystal.variant_at(Vector3(i * 7.3, -50.0 + i, i * 3.1))] = true
	check(seen.size() == GlowCrystal.VARIANTS, "salen todas las variantes (%d)" % seen.size())

	# Registro en el planeta.
	var veg: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(
		"res://data/planet/planet_earth.json")).vegetation_settings
	for color in COLORS:
		var name: String = "glow_crystal_%s_generator" % color
		var gen: Dictionary = {}
		for g in veg.generators:
			if g.name == name:
				gen = g
		check(not gen.is_empty(), "generador " + name)
		check(gen.get("max_slope_degrees", 0.0) >= 180.0, "también en techos (%s)" % color)
		check(gen.has("cave_depth") and gen.cave_depth.min >= 15.0, "solo bajo tierra (%s)" % color)
		var item: Dictionary = {}
		for it in veg.items:
			if it.get("generator", []) is Array and name in it.generator:
				item = it
		check(item.get("instance_as_scene", false), "item de escena (%s)" % color)
		check(ResourceLoader.exists(item.get("scene", "")), "escena del item (%s)" % color)

	print("GLOW CRYSTAL TEST ", "OK" if failures == 0 else "FAILED (%d)" % failures)
	get_tree().quit(1 if failures > 0 else 0)
