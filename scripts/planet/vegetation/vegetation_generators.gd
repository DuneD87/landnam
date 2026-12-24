@tool
class_name VegetationGenerators
extends RefCounted

## De los generadores del JSON a los VoxelInstanceGenerator: densidad, escala, alturas y el grafo que dice
## dónde brota cada cosa (bioma, cuevas, ríos, clima, sendas y poblados). Los grafos se compilan en hilos.

## Profundidad mínima (0-1 de la capa de UndergroundDepth) para lo que solo brota en cuevas.
const CAVE_PLANT_THRESHOLD := 0.30

## Grafo de densidad -> tarea que lo compila (compile_graphs).
var tasks: Dictionary = {}

var _planet: Planet
## Campo de ríos para la vegetación, con la distancia reducida. Ver _rivers.
var _reduced_rivers: Dictionary = {}


func _init(planet: Planet) -> void:
	_planet = planet


## Antes de cargar otra vez la vegetación.
func clear() -> void:
	_reduced_rivers = {}


## Los generadores de un item que tienen sitio en este planeta.
func configs_for(item: Dictionary, generators: Array) -> Array[Dictionary]:
	var generator_names: Array = []
	if item.generator is Array:
		generator_names = item.generator
	else:
		generator_names = [item.generator]

	var configs: Array[Dictionary] = []
	for generator_name in generator_names:
		var generator_config = null
		for gc in generators:
			if gc.name == generator_name:
				generator_config = gc
				break
		if generator_config == null:
			push_error("Error parsing vegetation, generator with name %s not found." % generator_name)
			continue

		if generator_config.has("river_band") and (not _planet.networks.rivers.has("sea_radius") \
				or not _planet.definition.river_settings.get("river_water", false)):
			continue
		if generator_config.get("region") == "jungle" and _planet.climate.jungle.is_empty():
			continue
		if generator_config.get("region") == "volcanic" and _planet.climate.volcanic.is_empty():
			continue
		configs.append(generator_config)
	return configs


func build(generator_config: Dictionary, graph_functions: Array, lod_index: int = 0,
		graph_cache: Dictionary = {}) -> VoxelInstanceGenerator:
	var generator : VoxelInstanceGenerator = VoxelInstanceGenerator.new()

	# El modo llega como string del JSON y se resuelve contra el enum real del módulo, así
	# quedan disponibles también los modos por área (EMIT_FROM_FACES*), que reparten por
	# superficie en vez de por vértice. Vía ClassDB para no romper el script si la build
	# del módulo no trae alguno de los modos.
	var mode_name: String = generator_config.get("emit_mode", "EMIT_FROM_VERTICES")
	if ClassDB.class_has_integer_constant("VoxelInstanceGenerator", mode_name):
		generator.emit_mode = ClassDB.class_get_integer_constant("VoxelInstanceGenerator", mode_name)
	else:
		push_error("Vegetación: emit_mode '%s' no existe en VoxelInstanceGenerator." % mode_name)
	# Ojo: la unidad de 'density' depende del modo. Por vértices es la fracción de
	# vértices del bloque (y entonces cae 4x por m² en cada banda de LOD); por área es
	# instancias por m², independiente de la resolución de la malla.
	if generator_config.has("density"):
		var density: float = generator_config.density
		if lod_index > 0:
			var falloff: float = generator_config.get("lod_density_falloff", 0.5)
			density *= pow(falloff, lod_index)
		generator.density = density

	if generator_config.has("offset_along_normal"):
		generator.offset_along_normal = generator_config.offset_along_normal
	if generator_config.has("max_height"):
		generator.max_height = _planet.radius + generator_config.max_height
	if generator_config.has("min_height"):
		generator.min_height = _planet.radius + generator_config.min_height
	if generator_config.has("min_height_falloff"):
		generator.min_height_falloff = float(generator_config.min_height_falloff)
	if generator_config.has("max_slope_degrees"):
		generator.max_slope_degrees = generator_config.max_slope_degrees
	if generator_config.has("vertical_alignment"):
		generator.vertical_alignment = generator_config.vertical_alignment
	# Las instancias salen sobre la malla del LOD de su item. En LOD 4 esa malla se separa del
	# terreno que se ve de cerca (LOD 0) hasta ~1,5 m: los árboles flotaban o se hundían.
	# El módulo puede buscar la superficie del SDF del generador a lo largo de la normal.
	# "snap_to_sdf": {"search_distance": 4.0, "samples": 8}
	if generator_config.has("snap_to_sdf"):
		var snap: Dictionary = generator_config.snap_to_sdf
		generator.snap_to_generator_sdf_enabled = true
		generator.snap_to_generator_sdf_search_distance = float(snap.get("search_distance", 4.0))
		generator.snap_to_generator_sdf_sample_count = int(snap.get("samples", 8))
	# Un bloque de LOD N tiene los mismos vóxeles pero cubre 4x más área, así que
	# EMIT_FROM_VERTICES da 4x menos instancias por m² en cada banda. lod_scale_gain
	# las agranda para compensar parte de esa pérdida de cobertura (1.0 = sin cambio).
	var scale_gain: float = pow(float(generator_config.get("lod_scale_gain", 1.0)), lod_index)
	if generator_config.has("min_scale"):
		generator.min_scale = generator_config.min_scale * scale_gain
	if generator_config.has("max_scale"):
		generator.max_scale = generator_config.max_scale * scale_gain
	# Ruido simple de parcheo: praderas y manchas sin montar un grafo de vóxel entero.
	# "noise": {"frequency": 0.01, "octaves": 2, "dimension": "2D", "on_scale": 0.3}
	# threshold (-1..1) desplaza qué parte del suelo queda dentro de las manchas y
	# falloff suaviza su borde: la densidad baja hacia fuera en vez de cortarse.
	if generator_config.has("noise"):
		var noise_config: Dictionary = generator_config.noise
		var noise := FastNoiseLite.new()
		noise.seed = int(noise_config.get("seed", 0))
		noise.frequency = float(noise_config.get("frequency", 0.01))
		noise.fractal_octaves = int(noise_config.get("octaves", 2))
		generator.noise = noise
		generator.noise_dimension = (VoxelInstanceGenerator.DIMENSION_3D
				if noise_config.get("dimension", "2D") == "3D"
				else VoxelInstanceGenerator.DIMENSION_2D)
		if noise_config.has("on_scale"):
			generator.noise_on_scale = float(noise_config.on_scale)
		if noise_config.has("threshold"):
			generator.noise_threshold = float(noise_config.threshold)
		if noise_config.has("falloff"):
			generator.noise_falloff = float(noise_config.falloff)

	# La altura, la semilla y el ajuste al SDF son propios de cada item. El grafo de
	# densidad es común a todas las variantes del mismo generador y banda de siembra.
	# La caché solo vive durante esta carga del planeta. Asignar noise_graph de nuevo
	# recompilaría el grafo y volvería a procesar todas las imágenes de los claros.
	var patch_noise := _has_patch_noise(generator_config)
	var key := graph_key(generator_config, lod_index)
	var graph: VoxelGraphFunction = graph_cache.get(key)
	if graph == null:
		graph = _build_graph(generator_config, graph_functions, lod_index, patch_noise)
		generator.noise_graph = graph
		if graph != null and generator.has_method("set_precompiled_noise_graph"):
			graph_cache[key] = graph
	else:
		wait(graph)
		generator.call("set_precompiled_noise_graph", graph)
	if graph != null:
		if patch_noise:
			generator.noise = null
			generator.noise_threshold = 0.0
			generator.noise_falloff = 0.0
		if generator_config.get("underground_only", false):
			# La malla ya lleva la profundidad del terreno tras ríos, sendas y
			# poblados. Exigir el nivel 5 de 15 evita interpretar como cueva una
			# ribera o una cara interpolada justo en la superficie.
			generator.voxel_texture_filter_enabled = true
			generator.voxel_texture_filter_array = PackedInt32Array([UndergroundDepth.LAYER])
			generator.voxel_texture_filter_threshold = CAVE_PLANT_THRESHOLD
		elif not _planet.networks.trails.is_empty() and not generator_config.has("trail_clearance") \
				and bool(generator_config.get("trail_filter", true)):
			generator.voxel_texture_filter_enabled = true
			generator.voxel_texture_filter_array = PackedInt32Array([TrailGenerator.OPEN_LAYER])
			generator.voxel_texture_filter_threshold = 0.5

		var noise_id = graph.find_node_by_name(&"Noise_01")
		if noise_id:
			if graph.get_node_type_id(noise_id) != VoxelGraphFunction.NODE_FAST_NOISE_3D:
				push_error("El nodo 'Noise_01' no es de tipo FastNoise3D")
				return

	return generator


## El LOD solo cambia el grafo de densidad en los claros de sendas y poblados ("trail_clearance"):
## los demás generadores usan el mismo en todas sus bandas.
static func graph_key(generator_config: Dictionary, lod_index: int) -> Array:
	return [generator_config.get("name", ""), lod_index if generator_config.has("trail_clearance") else -1]


static func _has_patch_noise(generator_config: Dictionary) -> bool:
	return float(generator_config.get("noise", {}).get("threshold", 0.0)) != 0.0


## Compila en hilos los grafos de densidad de toda la vegetación y los deja en [graph_cache]. Cada
## compilación recorre enteras las imágenes del relieve, los ríos y los claros (0,2-0,7 s): una tras
## otra eran ~27 s de carga. Montar los grafos cuesta ~0,3 s y se hace aquí antes de lanzar ninguna:
## los hilos solo leen. build espera al suyo; lo que falte lo compila él.
func compile_graphs(graph_functions: Array, graph_cache: Dictionary) -> void:
	if not ClassDB.class_has_method("VoxelInstanceGenerator", "set_precompiled_noise_graph"):
		return
	var graphs: Array[VoxelGraphFunction] = []
	for item in _planet.definition.vegetation.items:
		var lods: Array = [int(item.tree_lods.get("band", 4))] if item.has("tree_lods") \
			else PlanetVegetation.normalize_lod_indices(item.get("lod_index", 0))
		for config in configs_for(item, _planet.definition.vegetation.generators):
			for lod in lods:
				var key := graph_key(config, lod)
				if graph_cache.has(key):
					continue
				var graph := _build_graph(config, graph_functions, lod, _has_patch_noise(config))
				# Un recurso sin copiar puede ser el de varios generadores: no se compila a la vez.
				if graph == null or graph.resource_path != "" or graph in graphs:
					continue
				graph_cache[key] = graph
				graphs.append(graph)
	for graph in graphs:
		tasks[graph] = WorkerThreadPool.add_task(_compile_graph.bind(graph), true,
			"Grafo de densidad")


## El módulo no expone compile() en VoxelGraphFunction: lo hace asignar el grafo a un generador.
static func _compile_graph(graph: VoxelGraphFunction) -> void:
	VoxelInstanceGenerator.new().noise_graph = graph


func wait(graph: VoxelGraphFunction) -> void:
	if tasks.has(graph):
		WorkerThreadPool.wait_for_task_completion(tasks[graph])
		tasks.erase(graph)


func wait_all() -> void:
	for graph in tasks.keys():
		wait(graph)


func _build_graph(generator_config: Dictionary, graph_functions: Array, lod_index: int,
		patch_noise: bool) -> VoxelGraphFunction:
	var noise_graph: VoxelGraphFunction = null
	if generator_config.has("river_band"):
		noise_graph = RiverGenerator.instance_density(_planet.networks.rivers, generator_config.river_band)
	elif generator_config.has("noise_graph"):
		for graph_func in graph_functions:
			if graph_func.name == generator_config.noise_graph:
				noise_graph = _load_graph(graph_func.path)
	# Donde termina el bosque queda pradera hasta el límite de frío. Solo la hierba
	# abre esa parte de la máscara, antes de filtrar cuevas, ríos, manchas y clima.
	# El grafo verde mide la latitud con abs(sin(y / radio)).
	if noise_graph != null and generator_config.has("meadow_from_latitude"):
		if noise_graph.resource_path != "":
			noise_graph = noise_graph.duplicate_deep(Resource.DEEP_DUPLICATE_ALL)
		var latitude := deg_to_rad(float(generator_config.meadow_from_latitude))
		VoxelGraphTools.set_value([noise_graph], "open_meadow", "threshold", sin(sin(latitude)))
	# Banda de roca encima de un grafo de cueva (cave_gem_field: nodos cave_depth_lo/hi), en metros:
	# "cave_depth": {"min": 35, "max": 200, "soft": 3}. Es el mismo relieve sin tallar que mide
	# UndergroundDepth, así que casa con la oscuridad de las cuevas y con los espectros (WraithDirector).
	if noise_graph != null and generator_config.has("cave_depth"):
		noise_graph = _with_cave_depth(noise_graph, generator_config.cave_depth)
	# Con noise_threshold puesto, el módulo deja de aplicar el noise_graph (y el propio ruido): la
	# máscara de bioma no filtraba nada y la hierba y los árboles del bioma verde salían en el
	# desierto y en la nieve. Esas manchas se evalúan entonces dentro del grafo.
	if noise_graph != null and patch_noise:
		noise_graph = with_patch_noise(noise_graph, generator_config.noise)
	# Banda del campo de frío: "climate": {"min": 41, "max": 53, "soft": 1.5} (grados, ver
	# ClimateField). Sin "min" o "max" ese lado queda abierto: el bioma verde lleva solo "max" y se
	# para donde empieza la taiga.
	if noise_graph != null and generator_config.has("climate") and _planet.climate.enabled:
		var band: Dictionary = generator_config.climate
		var region: String = generator_config.get("region", "river" if generator_config.has("river_band") else "native")
		noise_graph = ClimateGraph.gate(noise_graph, _planet.climate, float(band.get("min", -100.0)),
			float(band.get("max", 200.0)), float(band.get("soft", 1.5)), region)
	# Sendas (TrailGenerator): lo que brota en una malla fina deja libre la senda con el filtro por
	# textura, que no cuesta nada al cargar; lo de LOD grueso (los árboles) lleva "trail_clearance"
	# (m al eje) y se aparta en su grafo, que lee las imágenes de las sendas y cuesta compilarlo.
	# Los impostores repiten el filtro del árbol. "trail_filter": false para lo que no es de superficie.
	if noise_graph != null and not _planet.networks.trails.is_empty():
		if generator_config.has("trail_clearance"):
			if lod_index <= int(_planet.definition.trail_settings.get("clearance_max_lod", 4)):
				noise_graph = TrailGenerator.clear_vegetation(noise_graph, _planet.networks.trails,
					float(generator_config.trail_clearance), _planet.definition.trail_settings)
				# Y el claro de los poblados (SettlementField), en el mismo grafo y con las mismas bandas.
				if not _planet.networks.settlements.is_empty() and bool(generator_config.get("settlement_clearance", true)):
					noise_graph = SettlementField.clear_vegetation(noise_graph, _planet.networks.settlements.clear, _planet.radius)
	# Probabilidad de quedarse con cada instancia: "chance": 0.2. Por área (EMIT_FROM_FACES), el módulo
	# no sortea: suma el área de los triángulos de cada bloque de malla y pone una instancia cada
	# 1/density m², con la cuenta a cero en cada bloque; una densidad por debajo de 1 / (área del
	# bloque) no da ninguna (un bloque de LOD 1 de cueva tiene ~2000-3000 m²). Para lo escaso, density
	# alta y chance baja. Sin umbral, el módulo se queda con cada una con probabilidad salida²: se
	# multiplica la salida por √chance.
	if noise_graph != null and generator_config.has("chance"):
		noise_graph = _with_chance(noise_graph, float(generator_config.chance))
	return noise_graph


## Copia del grafo de densidad con las manchas de "noise" multiplicadas a su salida, para los
## generadores con threshold (ver build). Reproduce la regla que aplica el módulo al
## ruido cuando no hay grafo, medida contando instancias: cada punto se queda con probabilidad
## clamp((ruido + threshold) / falloff, 0, 1)², o si ruido + threshold > 0 cuando falloff es 0.
## El azar por punto sale de un hash de la posición. Se pierde "on_scale": el grafo solo filtra.
static func with_patch_noise(source: VoxelGraphFunction, noise_config: Dictionary) -> VoxelGraphFunction:
	var graph := source
	# Sin campo de ríos llega el recurso cacheado del ResourceLoader, que no se puede tocar.
	if graph.resource_path != "":
		graph = source.duplicate_deep(Resource.DEEP_DUPLICATE_ALL)
	var output := -1
	var inputs := {}
	for id in graph.get_node_ids():
		var type := graph.get_node_type_id(id)
		if type == VoxelGraphFunction.NODE_CUSTOM_OUTPUT:
			output = id
		elif type in [VoxelGraphFunction.NODE_INPUT_X, VoxelGraphFunction.NODE_INPUT_Y, VoxelGraphFunction.NODE_INPUT_Z]:
			inputs[type] = id
	var mask := {}
	for c in graph.get_connections():
		if c.dst_node_id == output:
			mask = c
	if mask.is_empty() or inputs.size() != 3:
		push_error("Vegetación: el grafo de densidad no tiene salida o entradas x, y, z; manchas sin aplicar.")
		return source
	graph.remove_connection(mask.src_node_id, mask.src_port_index, output, mask.dst_port_index)
	var x: int = inputs[VoxelGraphFunction.NODE_INPUT_X]
	var y: int = inputs[VoxelGraphFunction.NODE_INPUT_Y]
	var z: int = inputs[VoxelGraphFunction.NODE_INPUT_Z]

	# Mismo ruido que el FastNoiseLite de build (OpenSimplex2S, FBm, lacunarity 2, gain 0.5).
	var noise := ZN_FastNoiseLite.new()
	noise.noise_type = ZN_FastNoiseLite.TYPE_OPEN_SIMPLEX_2S
	noise.seed = int(noise_config.get("seed", 0))
	noise.period = 1.0 / float(noise_config.get("frequency", 0.01))
	noise.fractal_type = ZN_FastNoiseLite.FRACTAL_FBM
	noise.fractal_octaves = int(noise_config.get("octaves", 2))
	noise.fractal_lacunarity = 2.0
	noise.fractal_gain = 0.5
	var noise_node: int
	if noise_config.get("dimension", "2D") == "3D":
		noise_node = graph.create_node(VoxelGraphFunction.NODE_FAST_NOISE_3D, Vector2())
		graph.add_connection(x, 0, noise_node, 0)
		graph.add_connection(y, 0, noise_node, 1)
		graph.add_connection(z, 0, noise_node, 2)
	else:
		noise_node = graph.create_node(VoxelGraphFunction.NODE_FAST_NOISE_2D, Vector2())
		graph.add_connection(x, 0, noise_node, 0)
		graph.add_connection(z, 0, noise_node, 1)
	graph.set_node_param(noise_node, 0, noise)
	var patch := VoxelGraphTools.op(graph, VoxelGraphFunction.NODE_ADD, noise_node, float(noise_config.get("threshold", 0.0)))

	var falloff := float(noise_config.get("falloff", 0.0))
	if falloff > 0.0:
		var ramp := VoxelGraphTools.op(graph, VoxelGraphFunction.NODE_MULTIPLY, patch, 1.0 / falloff)
		ramp = VoxelGraphTools.op(graph, VoxelGraphFunction.NODE_MAX, ramp, 0.0)
		ramp = VoxelGraphTools.op(graph, VoxelGraphFunction.NODE_MIN, ramp, 1.0)
		var chance := VoxelGraphTools.op(graph, VoxelGraphFunction.NODE_MULTIPLY, ramp, ramp)
		# fract(sin(x·12.9898 + y·78.233 + z·37.719) · 43758.5453), en [0, 1).
		var hx := VoxelGraphTools.op(graph, VoxelGraphFunction.NODE_MULTIPLY, x, 12.9898)
		var hy := VoxelGraphTools.op(graph, VoxelGraphFunction.NODE_MULTIPLY, y, 78.233)
		var h := VoxelGraphTools.op(graph, VoxelGraphFunction.NODE_ADD, hx, hy)
		var hz := VoxelGraphTools.op(graph, VoxelGraphFunction.NODE_MULTIPLY, z, 37.719)
		h = VoxelGraphTools.op(graph, VoxelGraphFunction.NODE_ADD, h, hz)
		h = VoxelGraphTools.op(graph, VoxelGraphFunction.NODE_SIN, h)
		h = VoxelGraphTools.op(graph, VoxelGraphFunction.NODE_MULTIPLY, h, 43758.5453)
		var whole := VoxelGraphTools.op(graph, VoxelGraphFunction.NODE_FLOOR, h)
		var dice := VoxelGraphTools.op(graph, VoxelGraphFunction.NODE_SUBTRACT, h, whole)
		patch = VoxelGraphTools.op(graph, VoxelGraphFunction.NODE_SUBTRACT, chance, dice)

	# La máscara nunca es negativa: el signo del producto es el de la mancha y fuera del bioma da 0.
	var result := VoxelGraphTools.op(graph, VoxelGraphFunction.NODE_MULTIPLY, mask.src_node_id, patch,
		mask.src_port_index)
	graph.add_connection(result, 0, output, 0)
	return graph


## [graph] con su salida por √[chance] (ver "chance" en build).
static func _with_chance(source: VoxelGraphFunction, chance: float) -> VoxelGraphFunction:
	var graph := source
	if graph.resource_path != "":
		graph = source.duplicate_deep(Resource.DEEP_DUPLICATE_ALL)
	var output := -1
	for id in graph.get_node_ids():
		if graph.get_node_type_id(id) == VoxelGraphFunction.NODE_CUSTOM_OUTPUT:
			output = id
	for c in graph.get_connections():
		if c.dst_node_id == output:
			graph.remove_connection(c.src_node_id, c.src_port_index, output, c.dst_port_index)
			var scaled := VoxelGraphTools.op(graph, VoxelGraphFunction.NODE_MULTIPLY, c.src_node_id,
				sqrt(clampf(chance, 0.0, 1.0)), c.src_port_index)
			graph.add_connection(scaled, 0, output, 0)
			return graph
	push_error("Vegetación: el grafo de densidad no tiene salida; chance sin aplicar.")
	return source


## [graph] con su banda de roca encima (cave_depth_lo/hi) en [band].min..max m, con [band].soft de borde.
## El SDF del relieve es negativo bajo la superficie: las aristas van con el signo cambiado.
func _with_cave_depth(graph: VoxelGraphFunction, band: Dictionary) -> VoxelGraphFunction:
	if graph.resource_path != "":
		graph = graph.duplicate_deep(Resource.DEEP_DUPLICATE_ALL)
	var functions := VoxelGraphTools.functions(graph)
	var soft := maxf(float(band.get("soft", 1.5)), 0.01)
	var low := float(band.get("min", 10.0))
	var high := float(band.get("max", 1000.0))
	VoxelGraphTools.set_smoothstep(functions, "cave_depth_lo", -(low - soft), -(low + soft))
	VoxelGraphTools.set_smoothstep(functions, "cave_depth_hi", -(high + soft), -(high - soft))
	return graph


## Carga un grafo de densidad de vegetación con el campo de ríos ya metido. Se duplica porque
## varios generadores comparten el mismo recurso y aquí se le escriben parámetros: sin duplicar, el
## parcheo se propagaría al recurso cacheado por el ResourceLoader.
##
## Una copia por compilación. Asignar otra vez el mismo recurso a noise_graph recompila y espera
## a los hilos que ya lo usan. Los árboles reutilizan el programa con set_precompiled_noise_graph.
##
## Aplicar también el aplanado de los poblados a los grafos que reconstruyen la superficie.
## Las setas y el musgo de cueva leen la profundidad directamente de la malla.
func _load_graph(path: String) -> VoxelGraphFunction:
	var graph: VoxelGraphFunction = load(path)
	if graph == null:
		return graph
	var copy: VoxelGraphFunction = null
	if not _planet.networks.rivers.is_empty():
		copy = graph.duplicate_deep(Resource.DEEP_DUPLICATE_ALL)
		if not RiverGenerator.apply(copy, _rivers()):
			copy = null
	# Los grafos v2 reconstruyen el terreno con el relieve horneado: sin sus imágenes quedaría una
	# esfera lisa y la compuerta de superficie descartaría plantas donde no toca.
	if not PlanetRelief.last_data.is_empty() \
			and VoxelGraphTools.owner(VoxelGraphTools.functions(graph), PlanetRelief.RELIEF_NODE) != null:
		if copy == null:
			copy = graph.duplicate_deep(Resource.DEEP_DUPLICATE_ALL)
		PlanetRelief.apply(VoxelGraphTools.functions(copy), PlanetRelief.last_data, _planet.radius)
	if not _planet.networks.flatten_images.is_empty() and SettlementFlatten.present(graph):
		if copy == null:
			copy = graph.duplicate_deep(Resource.DEEP_DUPLICATE_ALL)
		SettlementFlatten.apply(copy, _planet.networks.flatten_images, _planet.radius)
	return copy if copy != null else graph


## El campo de ríos con la imagen de distancias reducida, para los grafos de vegetación. El módulo
## procesa la imagen entera cada vez que se asigna el grafo a un generador (~0.44 s a 16384x8192,
## ~0.03 s a 4096x2048) y hay unos 60 generadores. La vegetación solo reconstruye la ladera del valle
## para sus compuertas de profundidad, y el tallado del terreno usa la resolución fina.
func _rivers() -> Dictionary:
	if _reduced_rivers.is_empty():
		_reduced_rivers = _planet.networks.rivers.duplicate()
		var width := int(_planet.definition.river_settings.get("vegetation_dist_width", 4096))
		var dist: Image = _planet.networks.rivers.dist
		if width > 0 and width < dist.get_width():
			var small: Image = dist.duplicate()
			small.resize(width, width * dist.get_height() / dist.get_width(), Image.INTERPOLATE_BILINEAR)
			_reduced_rivers.dist = small
		var bed: Image = _planet.networks.rivers.bed
		if width > 0 and width < bed.get_width():
			var levels: Image = bed.duplicate()
			levels.resize(width, width * bed.get_height() / bed.get_width(), Image.INTERPOLATE_BILINEAR)
			_reduced_rivers.bed = levels
	return _reduced_rivers
