extends SceneTree

## godot --headless --path . -s res://tests/world/test_river_profile.gd
## Un río meridiano sobre una montaña de 800 m. Prueba el grafo y su frontera con la
## zona sin tallar, sin esperar al horneado del planeta.

const R := 30000.0
const SEA := R - 50.0
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)


func _run() -> void:
	_test_channel_index()
	var centers := RiverGenerator._cell_centers(PackedFloat32Array([0, 4, 8, 12, 16, 20]), Vector2i(3, 2))
	_check(centers == PackedFloat32Array([2, 6, 4, 8, 12, 10]), "Centros y costura de la rejilla")
	_profile(_field(), SEA)
	var high := _field()
	high.erase("sea_height")
	high.sea_radius = SEA
	high.bed.fill(Color(125.0, 0, 0))
	high.bed.set_pixel(0, 0, Color.BLACK)
	_profile(high, SEA + 125.0)
	_check(is_equal_approx(RiverField.surface_at(high, Vector3.RIGHT * (SEA + 124.0)), SEA + 125.0),
		"El jugador encuentra el río a 125 m sobre el mar")
	_check(RiverField.surface_at(high, Vector3.RIGHT * (SEA + 90.0)) == 0.0, "Cueva seca bajo el río")
	_check(RiverField.surface_at(high, Vector3.RIGHT * (SEA + 125.0) + Vector3.BACK * 40.0) == 0.0,
		"Fuera de la ribera no se nada")
	print("RIVER PROFILE: %d failures" % failures)
	quit(1 if failures else 0)


func _test_channel_index() -> void:
	# Tramos contiguos que cruzan la costura, con distintas anchuras y un empate en el extremo.
	var field := {"radius": R, "hydro_size": Vector2i(1024, 512), "seg": PackedFloat32Array([
		1023, 256, 0, 256, 0, 0, 5, 15,
		0, 256, 1, 256, 0, 0, 15, 25,
	])}
	var indexed := field.duplicate()
	RiverField.index_channels(indexed)
	for x: float in [1023.5, 0.0, 0.5]:
		for offset: float in [-75.0, 0.0, 18.0, 120.0, 900.0]:
			var up := (RiverField.hydro_dir(x, 256, 1024, 512) * R + Vector3.UP * offset).normalized()
			for reach: float in [3.0, 32.0, 64.0, 1000.0]:
				var expected := RiverField.nearby_channel_at(field, up, reach)
				_check(RiverField.nearby_channel_at(indexed, up, reach) == expected,
					"El índice conserva el cauce y la orilla en x=%s, desplazamiento %s, alcance %s" % [x, offset, reach])


func _profile(field: Dictionary, level: float) -> void:
	var river: VoxelGraphFunction = load("res://data/graph_functions/river_carve.tres").duplicate_deep(Resource.DEEP_DUPLICATE_ALL)
	_check(RiverGenerator.apply(river, field), "Se instala el perfil")
	var gen := VoxelGeneratorGraph.new()
	var fn := gen.get_main_function()
	var carve := fn.create_function_node(river, Vector2.ZERO)
	var mountain := fn.create_node(VoxelGraphFunction.NODE_SDF_SPHERE, Vector2.ZERO)
	fn.set_node_default_input_by_name(mountain, "radius", SEA + 800.0)
	var inputs := [VoxelGraphFunction.NODE_INPUT_X, VoxelGraphFunction.NODE_INPUT_Y, VoxelGraphFunction.NODE_INPUT_Z]
	for axis in 3:
		var n := fn.create_node(inputs[axis], Vector2.ZERO)
		fn.add_connection(n, 0, mountain, axis)
		fn.add_connection(n, 0, carve, axis)
	fn.add_connection(mountain, 0, carve, 3)
	fn.add_connection(carve, 0, fn.create_node(VoxelGraphFunction.NODE_OUTPUT_SDF, Vector2.ZERO), 0)
	gen.sdf_clip_threshold = 1e9
	_check(gen.compile().get("success", false), "Compila el perfil de montaña")
	var buf := VoxelBuffer.new()
	buf.set_channel_depth(VoxelBuffer.CHANNEL_SDF, VoxelBuffer.DEPTH_32_BIT)
	buf.create(1, 1, 1)
	for side in [-1, 1]:
		var last := -INF
		for i in range(0, 342, 2):
			var p := Vector3i(int(level), 0, i * side)
			gen.generate_block(buf, p, 0)
			var height := Vector3(p).length() - level - buf.get_voxel_f(0, 0, 0, VoxelBuffer.CHANNEL_SDF)
			_check(height >= last - 0.02 and (i == 0 or height < last + 35.0), "Continuidad en %d m" % i)
			if i <= 8:
				_check(absf(height + field.channel_depth) < 0.1, "Lecho bajo el agua")
			if i == 38:
				_check(absf(height - field.bank_height) < 1.8, "Ribera junto al agua")
			if i >= 320:
				_check(absf(height + level - SEA - 800.0) < 0.05, "El relieve original vuelve antes del corte")
			last = height
	for path in ["earth_terrain_surface", "cave_gem_field"]:
		var veg: VoxelGraphFunction = load("res://data/graph_functions/%s.tres" % path).duplicate_deep(Resource.DEEP_DUPLICATE_ALL)
		_check(RiverGenerator.apply(veg, field), "Perfil para " + path)
		_check(PlanetRelief._wrap(veg).compile().get("success", false), "Compila " + path)


func _field() -> Dictionary:
	var cfg: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/planet/planet_earth.json")).river_settings
	cfg.carve_range = 300.0
	var width := 16384
	var dist := Image.create(width, 8, false, Image.FORMAT_R8)
	for i in range(-32, 33):
		var d := maxf(0.0, absi(i) * TAU * SEA / width - 20.0)
		var value := clampf(1.0 - d / float(cfg.carve_range), 0.0, 1.0)
		for y in 8:
			dist.set_pixel(width / 2 + i, y, Color(value, 0, 0))
	cfg.merge({"radius": R, "sea_height": SEA - R, "dist": dist, "height_min": -500.0,
		"height_span": 1000.0, "bed": Image.create(4, 2, false, Image.FORMAT_RF)})
	cfg.wall_amplitude = 0.0
	return cfg
