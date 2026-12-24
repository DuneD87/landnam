extends Node3D
## godot --headless --rendering-method gl_compatibility --path . res://tests/planet/test_sea_rocks.tscn

var failures := 0


func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	for suffix in ["v2", "terraces"]:
		var path := "res://data/graph_functions/earth_terrain_%s.tres" % suffix
		var graph := load(path) as VoxelGeneratorGraph
		check(graph.compile().get("success", false), "compila el grafo " + suffix)
		check(not "reef" in FileAccess.get_file_as_string(path), "sin etapa de arrecifes en " + suffix)

	var cfg: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(
		"res://data/planet/planet_earth.json")).reef_settings
	var world := Node3D.new()
	var terrain := VoxelLodTerrain.new()
	world.add_child(terrain)
	var planet := Planet.new(terrain)
	planet.radius = 30000.0
	planet.water_radius = 50.0
	planet.definition.reef_settings = cfg
	var relief := Image.create(64, 32, false, Image.FORMAT_RF)
	relief.fill(Color(0.475, 0, 0))
	planet.vegetation.sea_relief = relief
	var library := planet.voxel_instancer.library
	planet.has_water = false
	planet.vegetation.register_sea_rocks()
	check(library.get_all_item_ids().size() == 0, "planeta seco")
	planet.has_water = true
	cfg.enabled = false
	planet.vegetation.register_sea_rocks()
	check(library.get_all_item_ids().size() == 0, "arrecifes desactivados")
	cfg.enabled = true
	planet.vegetation.register_sea_rocks()
	check(library.get_all_item_ids().size() == SeaRocks.PROFILES.size(), "registro de variantes")
	for i in SeaRocks.PROFILES.size():
		var item := library.get_item(SeaRocks.FIRST_ID + i) as VoxelInstanceLibrarySceneItem
		check(item != null, "item de escena %d" % i)
		if item == null:
			continue
		var generator := item.generator
		check(generator.min_height == 29905 and generator.max_height == 29945, "banda de profundidad")
		check(generator.vertical_alignment == 1 and generator.density > 0, "alineación radial y densidad")
		var group := item.scene.instantiate() as SeaRocks
		var other := item.scene.instantiate() as SeaRocks
		check(group.mesh == other.mesh and group.shape == other.shape, "geometría compartida")
		other.free()
		var up := Vector3(1, i - 1, -0.5).normalized()
		var distance := 29950.0 - float([5.0, 25.0, 45.0][i])
		for step in 64:
			group.position = up * distance
			if SeaRocks.profile_at(group.position) == i:
				break
			up = up.rotated(Vector3.UP, 0.02)
		var adjacent := library.get_item(SeaRocks.FIRST_ID + (i + 1) % SeaRocks.PROFILES.size()).scene.instantiate() as SeaRocks
		adjacent.position = group.position
		add_child(adjacent)
		check(not adjacent.has_node("Reef"), "un solo perfil en el mismo vértice")
		adjacent.free()
		group.basis = Basis(Quaternion(Vector3.UP, up)).scaled(Vector3.ONE * (0.72 + 0.21 * i))
		add_child(group)
		var body := group.get_node_or_null("Reef") as StaticBody3D
		check(body != null, "aparece en alta mar")
		if body != null:
			check(absf(body.global_position.length() - 29950.0) < 0.01, "cota del agua en distintas latitudes")
			check(body.collision_layer == PhysicsLayers.WORLD, "colisión del mundo")
			var faces := group.mesh.get_faces()
			check(faces.size() == group.shape.get_faces().size(), "colisión fiel a la malla")
			check(faces.size() < 3 * 6500, "presupuesto de triángulos")
			print("REEF ", i, " triangles=", faces.size() / 3, " bounds=", group.mesh.get_aabb())
			for f in range(0, faces.size(), 3):
				var normal := (faces[f + 2] - faces[f]).cross(faces[f + 1] - faces[f])
				check(normal.is_finite() and normal.length_squared() > 0.00000001, "cara válida")
			await get_tree().physics_frame
			await get_tree().physics_frame
			_check_channels(body, group.mesh.get_aabb())
		group.free()
	await _check_streaming(planet, world)
	relief.fill(Color(0.55, 0, 0))
	var anchor := Vector3.UP * 29925.0
	var inland_id := SeaRocks.FIRST_ID + SeaRocks.profile_at(anchor)
	var inland := library.get_item(inland_id).scene.instantiate() as SeaRocks
	inland.position = anchor
	add_child(inland)
	check(not inland.has_node("Reef"), "sin escollos dentro de cuevas bajo tierra")
	inland.free()
	planet.free()
	world.free()
	print("SEA ROCKS: %d failures" % failures)
	get_tree().quit(1 if failures else 0)


func _check_channels(body: StaticBody3D, box: AABB) -> void:
	var space := get_world_3d().direct_space_state
	var solid := 0
	var gaps := 0
	var water := 0
	for x in range(ceili(box.position.x), floori(box.end.x)):
		var query := PhysicsRayQueryParameters3D.create(body.to_global(Vector3(x, 22, 0)),
			body.to_global(Vector3(x, 0, 0)), PhysicsLayers.WORLD)
		if space.intersect_ray(query).is_empty():
			water += 1
		else:
			if solid > 0 and water >= 2:
				gaps += 1
			solid += 1
			water = 0
	check(solid > 8 and gaps > 0, "hay crestas sólidas y canales de agua sin colisión en superficie")


## Un lecho plano junto al polo permite probar el instancer real sin cargar la Tierra.
func _check_streaming(planet: Planet, world: Node3D) -> void:
	var terrain := planet.voxel_terrain
	terrain.lod_count = 5
	terrain.view_distance = 512
	terrain.secondary_lod_distance = 32.0
	terrain.streaming_system = 1
	terrain.generate_collisions = false
	var flat := VoxelGeneratorFlat.new()
	flat.height = 29925.0
	terrain.position.y = -29950.0
	terrain.generator = flat
	terrain.mesher = VoxelMesherTransvoxel.new()
	var viewer := VoxelViewer.new()
	viewer.view_distance = 512
	viewer.requires_collisions = false
	viewer.requires_visuals = true
	world.add_child(viewer)
	world.add_child(Camera3D.new())
	add_child(world)
	var started := Time.get_ticks_msec()
	var count := 0
	while Time.get_ticks_msec() - started < 6000:
		await get_tree().process_frame
		for child in planet.voxel_instancer.get_children():
			if child is SeaRocks and child.has_node("Reef"):
				count += 1
				check(absf(child.get_node("Reef").global_position.distance_to(terrain.position) - 29950.0)
					< 0.02, "instancia del módulo centrada en el mar")
		if count > 0:
			break
	check(count > 0, "instancias cargadas por VoxelInstancer sobre el lecho")
	print("REEF STREAMING ", count, " in ", Time.get_ticks_msec() - started, " ms")
