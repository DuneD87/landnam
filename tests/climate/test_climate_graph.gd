extends SceneTree

## La banda de frío de los grafos de vegetación (ClimateGraph) tiene que decidir lo mismo que
## ClimateField: evalúa el frío del grafo en puntos sueltos y lo compara con la CPU, y comprueba
## que un generador con "climate" solo deja puntos dentro de su banda.
##   godot --headless --path . -s res://tests/climate/test_climate_graph.gd

const CONFIG := "res://data/planet/planet_earth.json"
var failures := 0


func _initialize() -> void:
	var config: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(CONFIG))
	var radius: float = config.terrain_settings.radius
	var climate := ClimateField.new(config.climate_settings, radius)

	# Grafo que saca el frío en crudo: la máscara de superficie (trae las entradas declaradas) con
	# la salida recableada.
	var fn := _rewired(func(g: VoxelGraphFunction, x: int, y: int, z: int) -> int:
		# El canal SDF recorta los valores grandes: el frío sale en centésimas.
		var scaled := g.create_node(VoxelGraphFunction.NODE_MULTIPLY, Vector2())
		g.set_node_default_inputs_autoconnect(scaled, false)
		g.add_connection(ClimateGraph.coldness_node(g, climate, x, y, z), 0, scaled, 0)
		g.set_node_default_input(scaled, 1, 0.01)
		return scaled)
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var worst := 0.0
	for i in 200:
		var dir := Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1)).normalized()
		var p := dir * (radius + rng.randf_range(-60.0, 700.0))
		var voxel := Vector3(roundi(p.x), roundi(p.y), roundi(p.z))
		var graph_cold := _eval(fn, voxel) * 100.0
		worst = maxf(worst, absf(graph_cold - climate.coldness(voxel)))
	print("frío del grafo contra la CPU: diferencia máxima %.4f grados" % worst)
	_check(worst < 0.05, "el grafo reproduce el frío de ClimateField")

	# Banda sobre una máscara de 1: dentro 1, fuera 0.
	var ones := _rewired(func(g: VoxelGraphFunction, _x: int, _y: int, _z: int) -> int:
		var one := g.create_node(VoxelGraphFunction.NODE_CONSTANT, Vector2())
		g.set_node_param(one, 0, 1.0)
		return one)
	var banded := ClimateGraph.gate(ones, climate, 41.0, 53.0, 1.5)
	var wrong := 0
	for i in 400:
		var dir := Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1)).normalized()
		var p := dir * (radius + rng.randf_range(-40.0, 500.0))
		var c := climate.coldness(p)
		var v := _eval(banded, p)
		if (c < 39.0 or c > 55.0) and v > 0.0:
			wrong += 1
		if c > 43.0 and c < 51.0 and v < 0.99:
			wrong += 1
	_check(wrong == 0, "la banda de frío deja pasar solo su franja (%d fallos)" % wrong)
	_regions(climate)
	print("CLIMATE GRAPH: %d failures" % failures)
	quit(1 if failures > 0 else 0)


func _regions(climate: ClimateField) -> void:
	var r := climate.radius
	_check(climate.jungle.size() == 4 and climate.volcanic.size() == 3, "Centros regionales de la Tierra")
	var wet := WorldMapData.latlon_to_dir(4, -131)
	var dry := WorldMapData.latlon_to_dir(4, -80)
	_check(climate.region_weights(wet * r).x > 0.99 and climate.region_weights(dry * r) == Vector2.ZERO,
		"Misma latitud, distinta longitud")
	_check(climate.region_weights(wet * (r + 300)).x == 0.0 and climate.region_weights(wet * (r - 55)).x == 0.0,
		"La jungla respeta la costa y la cota superior")
	var west := climate.region_weights(WorldMapData.latlon_to_dir(-2, -179.999) * r)
	var east := climate.region_weights(WorldMapData.latlon_to_dir(-2, 179.999) * r)
	_check(west.x > 0.99 and west.distance_to(east) < 0.01, "Jungla continua en el antimeridiano")
	for region in ["jungle", "volcanic", "native", "river"]:
		var ones := _rewired(func(g: VoxelGraphFunction, _x: int, _y: int, _z: int) -> int:
			var one := g.create_node(VoxelGraphFunction.NODE_CONSTANT, Vector2())
			g.set_node_param(one, 0, 1.0)
			return one)
		var fn := ClimateGraph.gate(ones, climate, -100.0, 180.0, 1.5, region)
		var worst := 0.0
		for c in climate.jungle + climate.volcanic:
			var dir := Vector3(c.x, c.y, c.z).normalized()
			for i in 12:
				var angle := (c.w + (i - 7) * 230.0) / r if i > 0 else 0.0
				var p := (dir.rotated(Vector3.UP, angle) * (r + i * 22)).round()
				var w := climate.region_weights(p)
				var expected: float = {"jungle": w.x, "volcanic": w.y, "native": 1.0 - w.x - w.y, "river": 1.0 - w.y}[region]
				worst = maxf(worst, absf(_eval(fn, p) - expected))
		_check(worst < 0.002, "Máscara %s, error máximo CPU/grafo %.5f" % [region, worst])
	var image := Image.create(2048, 1024, false, Image.FORMAT_RF)
	image.fill(Color(0.5, 0, 0))
	PlanetRelief._raise_cone(image, r, Vector4(r, 0, 0, 3200), 400)
	var floor_h := image.get_pixel(1024, 512).r
	_check(floor_h > 0.54 and image.get_pixel(1028, 512).r > floor_h + 0.02 and image.get_pixel(1050, 512).r == 0.5,
		"Caldera con borde elevado y relieve intacto fuera del cono")


## Copia de la máscara de superficie con la salida conectada a lo que construya `build`.
func _rewired(build: Callable) -> VoxelGraphFunction:
	var g: VoxelGraphFunction = load("res://data/graph_functions/earth_terrain_surface.tres").duplicate_deep(Resource.DEEP_DUPLICATE_ALL)
	var output := -1
	var inputs := {}
	for id in g.get_node_ids():
		var type := g.get_node_type_id(id)
		if type == VoxelGraphFunction.NODE_CUSTOM_OUTPUT:
			output = id
		elif type in [VoxelGraphFunction.NODE_INPUT_X, VoxelGraphFunction.NODE_INPUT_Y, VoxelGraphFunction.NODE_INPUT_Z]:
			inputs[type] = id
	for c in g.get_connections():
		if c.dst_node_id == output:
			g.remove_connection(c.src_node_id, c.src_port_index, c.dst_node_id, c.dst_port_index)
	var node: int = build.call(g, inputs[VoxelGraphFunction.NODE_INPUT_X], inputs[VoxelGraphFunction.NODE_INPUT_Y],
		inputs[VoxelGraphFunction.NODE_INPUT_Z])
	g.add_connection(node, 0, output, 0)
	return g


## Evalúa una función de grafo en un punto: la envuelve en un generador que la saca por el SDF.
func _eval(fn: VoxelGraphFunction, p: Vector3) -> float:
	var g := VoxelGeneratorGraph.new()
	var m := g.get_main_function()
	var ix := m.create_node(VoxelGraphFunction.NODE_INPUT_X, Vector2())
	var iy := m.create_node(VoxelGraphFunction.NODE_INPUT_Y, Vector2())
	var iz := m.create_node(VoxelGraphFunction.NODE_INPUT_Z, Vector2())
	var f := m.create_function_node(fn, Vector2())
	var out := m.create_node(VoxelGraphFunction.NODE_OUTPUT_SDF, Vector2())
	m.add_connection(ix, 0, f, 0)
	m.add_connection(iy, 0, f, 1)
	m.add_connection(iz, 0, f, 2)
	m.add_connection(f, 0, out, 0)
	var result = g.compile()
	if result is Dictionary and not result.get("success", false):
		push_error("no compila: %s" % result)
		return NAN
	var buffer := VoxelBuffer.new()
	buffer.set_channel_depth(VoxelBuffer.CHANNEL_SDF, VoxelBuffer.DEPTH_32_BIT)
	buffer.create(1, 1, 1)
	g.generate_block(buffer, Vector3i(roundi(p.x), roundi(p.y), roundi(p.z)), 0)
	return buffer.get_voxel_f(0, 0, 0, VoxelBuffer.CHANNEL_SDF)


func _check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		push_error("FALLO: " + what)
	else:
		print("ok: ", what)
