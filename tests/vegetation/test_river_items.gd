extends Node

## godot --headless --path . res://tests/vegetation/test_river_items.tscn
const SEA := 29950
const LEVEL := 120
var failures := 0


func _ready() -> void:
	_run.call_deferred()


func _check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)


func _run() -> void:
	var parser := PlanetParser.new(null)
	parser.load_config("res://data/planet/planet_earth.json")
	var terrain := VoxelLodTerrain.new()
	var planet := Planet.new(terrain)
	planet.definition = parser.definition
	planet.radius = parser.radius
	var vegetation := planet.definition.vegetation
	var settings := planet.definition.river_settings
	var bed := Image.create(16, 8, false, Image.FORMAT_RF)
	var dist := Image.create(16, 8, false, Image.FORMAT_RF)
	bed.fill(Color(LEVEL, 0, 0))
	bed.set_pixel(4, 4, Color.BLACK)
	var field := {"sea_radius": SEA, "bed": bed, "dist": dist,
		"bank_width": settings.bank_width, "carve_range": settings.carve_range}
	var names := {}
	var buf := VoxelBuffer.new()
	buf.set_channel_depth(VoxelBuffer.CHANNEL_SDF, VoxelBuffer.DEPTH_32_BIT)
	buf.create(1, 1, 1)
	for config in vegetation.generators:
		if not config.has("river_band"):
			continue
		var band: Dictionary = config.river_band
		names[config.name] = true
		var edge: float = (band.bank_widths[0] + band.bank_widths[1]) * 0.5 * field.bank_width
		var height := roundi((band.height_m[0] + band.height_m[1]) * 0.5)
		var value := Color(1.0 - edge / field.carve_range, 0, 0)
		dist.fill_rect(Rect2i(7, 4, 3, 1), value)
		dist.set_pixel(4, 4, value)
		var graph := PlanetRelief._wrap(RiverGenerator.instance_density(field, band))
		_check(graph.compile().get("success", false), "Compila " + config.name)
		for point in [Vector3i.RIGHT * (SEA + LEVEL + height), Vector3i.RIGHT * (SEA + LEVEL - 20),
				Vector3i.FORWARD * (SEA + LEVEL + height), Vector3i.BACK * (SEA + height)]:
			graph.generate_block(buf, point, 0)
			var present := buf.get_voxel_f(0, 0, 0, VoxelBuffer.CHANNEL_SDF) > 0.0
			_check(present == (point.x == SEA + LEVEL + height), "%s en %s" % [config.name, point])

		# La mancha procedural ha de dejar algunas instancias vivas sobre la ribera.
		var patches := PlanetRelief._wrap(VegetationGenerators.with_patch_noise(RiverGenerator.instance_density(field, band), config.noise))
		_check(patches.compile().get("success", false), "Ruido de " + config.name)
		var found := false
		for z in range(-100, 101):
			patches.generate_block(buf, Vector3i(SEA + LEVEL + height, 0, z), 0)
			if buf.get_voxel_f(0, 0, 0, VoxelBuffer.CHANNEL_SDF) > 0.0:
				found = true
				break
		_check(found, "Hay manchas de " + config.name)

	planet.networks.rivers = field
	var cache := {}
	var graphs := {}
	var distance_setting = SettingsManager.value("graphics/grass_distance")
	Settings.set_value("graphics/grass_distance", 1)
	for i in vegetation.items.size():
		var item: Dictionary = vegetation.items[i]
		if not names.has(item.generator[0]):
			continue
		var first := planet.vegetation.next_library_id
		await planet.vegetation.load_item(i, item, vegetation.generators, vegetation.hemisphere_graph_function, cache, graphs)
		if item.has("understory_lods"):
			_check_cover(planet, first, 0 if item.generator[0] == "river_weed" else 1)
	var count := planet.vegetation.next_library_id
	_check(names.size() == 5 and count == 6, "Registro de las bandas fluviales")
	for id in planet.vegetation.next_library_id:
		var entry := planet.voxel_instancer.library.get_item(id) as VoxelInstanceLibraryMultiMeshItem
		_check(entry != null and entry.generator.noise_graph != null and (entry.get_mesh(0) != null or entry.scene != null),
			"Multimalla de ribera con máscara propia")
	# Con distancia corta las mismas plantas deben seguir visibles a los pies.
	Settings.set_value("graphics/grass_distance", 0)
	for i in vegetation.items.size():
		var item: Dictionary = vegetation.items[i]
		if item.has("understory_lods") and names.has(item.generator[0]):
			var first := planet.vegetation.next_library_id
			await planet.vegetation.load_item(i, item, vegetation.generators, vegetation.hemisphere_graph_function, cache, graphs)
			_check_cover(planet, first, 0)
	Settings.set_value("graphics/grass_distance", distance_setting)
	for scene in planet.vegetation.item_scenes.values():
		if is_instance_valid(scene):
			scene.free()
	await get_tree().process_frame
	terrain.free()
	planet.free()
	parser.free()
	print("RIVER ITEMS: %d layers, %d failures" % [count, failures])
	get_tree().quit(1 if failures else 0)


func _check_cover(planet: Planet, first: int, band: int) -> void:
	_check(planet.vegetation.next_library_id == first + 1, "Una única siembra por planta de ribera")
	if planet.vegetation.next_library_id == first:
		return
	var entry := planet.voxel_instancer.library.get_item(first) as VoxelInstanceLibraryMultiMeshItem
	_check(entry.lod_index == band, "Alcance según el ajuste de distancia")
	var mesh := entry.get_mesh(0)
	var mat := mesh.surface_get_material(0) as ShaderMaterial
	var custom: PackedFloat32Array = mesh.surface_get_arrays(0)[Mesh.ARRAY_CUSTOM0]
	_check(int(custom[3]) >> 2 == 0 and mat.get_shader_parameter("lod_morph_enabled"),
		"El detalle empieza en LOD 0 incluso en la banda de mayor alcance")
	_check(mat.get_shader_parameter("fade_in_end") == 0.0 and mat.get_shader_parameter("fade_width_only"),
		"Las matas son visibles desde cerca y conservan la altura al alejarse")
	var start: float = mat.get_shader_parameter("fade_start")
	var end: float = mat.get_shader_parameter("fade_end")
	_check(start >= (40.0 if band == 1 else 20.0) and end - start >= 16.0
		and end <= planet.vegetation.lod_view_distance(band), "Fundido antes de descargar el bloque")
	for lod in range(1, 4):
		_check(entry.get_mesh(lod) == mesh, "El bloque no cambia de malla al cruzar el límite de LOD")
