extends Node

const SLOPE_SETTINGS := [
	"slope_smoothness", "slope_breakup_scale", "slope_breakup_strength", "slope_breakup_anisotropy",
]

var failures := 0


func _ready() -> void:
	_run.call_deferred()


func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)


func _run() -> void:
	for name in ["earth", "moon"]:
		var path := "res://data/planet/planet_%s.json" % name
		var json: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
		var parser := PlanetParser.new(null)
		parser.load_config(path)
		var terrain := VoxelLodTerrain.new()
		var world := Node3D.new()
		world.add_child(terrain)
		var planet := Planet.new(terrain)
		var loader: Node = load("res://scripts/planet/planet_loader.gd").new()
		loader.planet = planet
		loader._copy_parsed_data(parser)
		check(planet.definition == parser.definition, "%s: el cargador comparte la definición" % name)
		_check_ground(planet, name == "earth")
		if name == "earth":
			_check_cave_plants(planet)
			_check_density_graphs(planet)
		check(planet.radius == float(json.terrain_settings.radius), "%s: se conserva el radio" % name)
		var fn := VoxelGraphFunction.new()
		var sphere := fn.create_node(VoxelGraphFunction.NODE_SDF_SPHERE, Vector2.ZERO)
		var radius_port := VoxelGraphTools.input_index(fn.get_node_type_info(VoxelGraphFunction.NODE_SDF_SPHERE), "radius")
		check(VoxelGraphTools.apply_radius(fn, planet.radius) and radius_port >= 0
			and is_equal_approx(fn.get_node_default_input(sphere, radius_port), planet.radius),
			"%s: el radio se aplica a la entrada de la esfera del terreno" % name)
		check(planet.water_radius == float(json.terrain_settings.water_level), "%s: se conserva el nivel del agua" % name)
		check(planet.definition.biome_count == int(json.biome_settings.biome_count), "%s: se conservan los biomas" % name)
		check(planet.definition.textures.size() == json.biome_settings.textures.size(), "%s: se cargan las texturas" % name)
		planet.setup_shader_parameters()
		check(is_equal_approx(planet.shader_material.get_shader_parameter("slope_threshold"),
			float(json.biome_settings.get("slope_threshold", 0.35))), "%s: el shader recibe la pendiente" % name)
		var paint: Dictionary = json.biome_settings.get("painted_ground", {})
		var painted := bool(paint.get("enabled", false))
		var palette: Dictionary = paint if painted else json.biome_settings
		check(planet.shader_material.get_shader_parameter("painted_ground") == painted,
			"%s: el acabado se selecciona por planeta" % name)
		check(is_equal_approx(planet.shader_material.get_shader_parameter("normal_strength"),
			float(palette.get("normal_strength", 1.0))), "%s: intensidad de las normales" % name)
		check(planet.definition.slope_albedo_adjust.is_equal_approx(
			PlanetParser.parse_albedo_adjust(palette.get("slope_albedo", {}))),
			"%s: color de pendiente del acabado activo" % name)
		if painted:
			for key in SLOPE_SETTINGS:
				check(is_equal_approx(planet.shader_material.get_shader_parameter(key),
					float(paint.get(key, json.biome_settings[key]))),
					"%s: el material pintado recibe %s" % [name, key])
			_check_base_palette(json, planet.definition)
		parser.free()
		check(not planet.definition.textures.is_empty(), "%s: la definición sobrevive al lector" % name)
		loader.free()
		world.free()
		planet.free()
	var first := PlanetDefinition.new()
	var second := PlanetDefinition.new()
	first.max_heights.append(123.0)
	first.climate_settings["enabled"] = true
	check(second.max_heights.is_empty() and second.climate_settings.is_empty(),
		"Los planetas no comparten arrays o diccionarios por defecto")
	print("PLANET DEFINITION: %d failures" % failures)
	get_tree().quit(1 if failures else 0)


func _check_cave_plants(planet: Planet) -> void:
	var vegetation := planet.definition.vegetation
	var count := 0
	for cfg in vegetation.generators:
		if cfg.name not in ["cave_mushroom_generator", "cave_moss_generator"]:
			continue
		count += 1
		for lod in 3:
			var gen := planet.vegetation.generators.build(cfg, vegetation.hemisphere_graph_function, lod)
			check(gen.voxel_texture_filter_enabled and gen.voxel_texture_filter_array ==
				PackedInt32Array([UndergroundDepth.LAYER]) and
				is_equal_approx(gen.voxel_texture_filter_threshold, VegetationGenerators.CAVE_PLANT_THRESHOLD),
				"%s LOD %d exige roca encima" % [cfg.name, lod])
			check(gen.noise_graph != null and gen.noise_graph.find_node_by_name(RiverGenerator.DIST_NODE) <= 0
				and PlanetRelief._wrap(gen.noise_graph).compile().get("success", false),
				"%s LOD %d distribuye manchas sin reconstruir el valle" % [cfg.name, lod])
	check(count == 2, "Se prueban setas y musgo")


## Compilar los grafos de densidad en hilos y compartirlos entre bandas no puede cambiar qué crece.
func _check_density_graphs(planet: Planet) -> void:
	var vegetation := planet.definition.vegetation
	var cache := {}
	planet.vegetation.generators.compile_graphs(vegetation.hemisphere_graph_function, cache)
	check(cache.size() > 20, "Se preparan los grafos que no son un recurso compartido (%d)" % cache.size())
	for cfg in vegetation.generators:
		var graph: VoxelGraphFunction = cache.get(VegetationGenerators.graph_key(cfg, 0))
		if graph == null:
			continue
		for lod in 3:
			var alone := planet.vegetation.generators.build(cfg, vegetation.hemisphere_graph_function, lod)
			check(_graph_text(graph) == _graph_text(alone.noise_graph), "%s LOD %d: mismo grafo" % [cfg.name, lod])
			var gen := planet.vegetation.generators.build(cfg, vegetation.hemisphere_graph_function, lod, cache)
			check(gen.noise_graph == graph and gen.density == alone.density and (gen.noise == null) == (alone.noise == null)
				and gen.noise_threshold == alone.noise_threshold, "%s LOD %d: usa el compilado" % [cfg.name, lod])
	for graph in planet.vegetation.generators.tasks.keys():
		planet.vegetation.generators.wait(graph)


## Nodos, conexiones y valores de un grafo; de los recursos, sus propiedades.
func _graph_text(graph: VoxelGraphFunction) -> String:
	var lines := PackedStringArray([str(graph.get_connections())])
	for id in graph.get_node_ids():
		var info := graph.get_node_type_info(graph.get_node_type_id(id))
		lines.append("%d %s %s" % [id, info.name, graph.get_node_name(id)])
		for k in info.inputs.size():
			lines.append(str(graph.get_node_default_input(id, k)))
		for k in info.params.size():
			var value = graph.get_node_param(id, k)
			if value is VoxelGraphFunction:
				lines.append(_graph_text(value))
			elif value is Image:
				lines.append("%s %d" % [value.get_size(), hash(value.get_data())])
			elif value is Resource:
				for property in value.get_property_list():
					if property.usage & PROPERTY_USAGE_STORAGE and property.type != TYPE_OBJECT:
						lines.append("%s=%s" % [property.name, value.get(property.name)])
			else:
				lines.append(str(value))
	return "\n".join(lines)


func _check_ground(planet: Planet, caves: bool) -> void:
	var graph: VoxelGeneratorGraph = load(planet.definition.terrain_generator_path).duplicate(false)
	graph.sdf_clip_threshold = 42.0
	var main := graph.get_main_function()
	var before := main.graph_data
	var ground := planet.networks.bake_source(graph)
	check((ground != graph) == caves, "Solo el planeta con cuevas necesita otro generador")
	check(ground.sdf_clip_threshold == graph.sdf_clip_threshold, "Se conserva el recorte de distancia")
	check(main.graph_data == before, "La copia no modifica el terreno que genera el mundo")
	if caves:
		var fn := ground.get_main_function()
		var outputs := []
		for id in fn.get_node_ids():
			outputs.append(fn.get_node_type_id(id))
		check(VoxelGraphFunction.NODE_OUTPUT_WEIGHT not in outputs and VoxelGraphFunction.NODE_OUTPUT_SDF in outputs,
			"Las consultas de profundidad conservan el relieve sin evaluar materiales")


func _check_base_palette(config: Dictionary, painted: PlanetDefinition) -> void:
	config.biome_settings.painted_ground.enabled = false
	var file := FileAccess.create_temp(FileAccess.WRITE, "landnam_palette", "json")
	file.store_string(JSON.stringify(config))
	file.flush()
	var parser := PlanetParser.new(null)
	parser.load_config(file.get_path())
	var base := parser.definition
	check(not base.painted_ground and is_equal_approx(base.normal_strength, 1.0),
		"Desactivar el acabado recupera las normales originales")
	check(base.slope_albedo_adjust.is_equal_approx(
		PlanetParser.parse_albedo_adjust(config.biome_settings.slope_albedo)),
		"Desactivar el acabado recupera el color de pendiente original")
	for key in SLOPE_SETTINGS:
		check(is_equal_approx(base.get(key), float(config.biome_settings[key])),
			"Desactivar el acabado recupera %s" % key)
	check(base.textures == painted.textures and base.terrain_generator_path == painted.terrain_generator_path,
		"La paleta comparte las texturas y el generador")
	parser.free()
