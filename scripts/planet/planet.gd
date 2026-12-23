@tool
class_name Planet extends Node3D

## Nodo de un planeta: configura el terreno voxel y su shader de biomas, genera la vegetación
## (VoxelInstancer) con sus colisiones, y parchea el VoxelGraph (radio, ores) desde datos JSON.

const LavaField = preload("res://scripts/planet/volcano/lava_field.gd")
const Volcano = preload("res://scripts/planet/volcano/volcano.gd")
const GrassGeometryLods = preload("res://scripts/planet/grass_geometry_lods.gd")
const CAVE_PLANT_THRESHOLD := 0.30
var _grass_lod_cache: Dictionary = {}
## Campo de ríos para la vegetación, con la distancia reducida. Ver _vegetation_river_field.
var _vegetation_field: Dictionary = {}
var _sea_relief: Image
@export var definition: PlanetDefinition = PlanetDefinition.new()

@export_group("Terrain Settings")
@export var radius: float

@export var wind_direction : Vector3
## Velocidad física de referencia; los valores visuales de los shaders no son m/s.
@export var wind_speed_mps: float = 8.0

@export var item_transparent_materials : Array[Dictionary]
## Materiales planetarios ajenos a la vegetación (ver register_planet_material). Van en una
## lista aparte porque _load_vegetation vacía item_transparent_materials en cada carga del
## planeta y estos tienen que sobrevivir a ella (el jugador se registra una sola vez).
var external_planet_materials: Array[ShaderMaterial] = []
var _material_uniforms_initialized := false
var _last_material_sun := Vector3.ZERO
var _last_material_position := Vector3.ZERO
var _last_material_wind := Vector3.ZERO
var _last_external_material_count := -1
var _last_material_count := -1
var _last_wind_gain := -1.0
## Reloj del viento de la hierba (ver _advance_wind_clock) y el instante de su último avance.
var _wind_clock := 0.0
var _wind_clock_usec := 0
var _grass_wind_offset := Vector3.ZERO
var _grass_trail_end := Vector3.INF
## Periodo del campo mayor (8 m por celda). El campo fino se repite cuatro veces.
const GRASS_WIND_PERIOD := 8.0 * GrassGeometryLods.FIELD_SIZE
## Vuelta del reloj, como el rollover de TIME: el salto de fase es el mismo una vez por hora.
const WIND_CLOCK_WRAP := 3600.0
## Materiales de la vegetación cuyo shader declara light_direction (ver _update_planet).
var _sun_materials: Array[ShaderMaterial] = []
var _frames_to_sweep := 0
const MATERIAL_SWEEP_FRAMES := 60
var _sun_parameter_shaders: Dictionary = {}
@export var shader_material: ShaderMaterial
@export var caustics_material: ShaderMaterial
@export var multi_mesh_array: Array[Dictionary] = []

@export var sun_dir: Vector3
@export var planet_position: Vector3
@export var voxel_terrain: VoxelLodTerrain
@export var voxel_instancer: VoxelInstancer
@export var sun : DirectionalLight3D
@export var has_water: bool
@export var water_radius: float
## Identificador del planeta, para nombrar el caché del campo de ríos.
@export var entity_id: String = ""
## Campo de frío del planeta, la réplica en CPU del de los shaders. Siempre existe; sin
## climate_settings está apagado (enabled = false).
var climate: ClimateField = ClimateField.new()

## Campo de ríos horneado. Lo consume el terreno y también los grafos de densidad de vegetación,
## que sin él confunden un cauce hondo con una cueva.
var _river_field: Dictionary = {}
## Campo de sendas horneado (TrailField), o {} sin sendas.
var _trail_field: Dictionary = {}
## Poblados (SettlementField) con la imagen de su claro ("clear"), o {} sin ellos.
var _settlement_field: Dictionary = {}
## Las imágenes del aplanado de los poblados (SettlementFlatten.images), para los grafos de vegetación.
var _flatten_images: Dictionary = {}

var planet_item_scenes: Dictionary
## library_id -> PackedScene plantilla de los items interactivos (los que se talan) sin instanciar
## nada en el módulo (ver _register_multi_mesh_item).
var planet_item_packed_scenes: Dictionary
## library_id -> baked local branch anchors and wood BVH, shared across instances.
var tree_perch_catalog: Dictionary = {}
## library_id -> id del item que da al recogerlo con la tecla de acción ("pickup" y "pickup_item" en
## el JSON: ramas caídas y piedras pequeñas). Llevan colisión solo cerca, en PhysicsLayers.PICKUP.
var pickup_library_ids: Dictionary = {}
## Geometría cercana de los árboles Branching (ver _register_tree_item).
var tree_detail_renderer: TreeDetailRenderer = null
## Tala de los árboles: hachazos, caídas y tocones.
var tree_felling: TreeFelling = null
## Picar las rocas: se parten en trozos que se pican en piedras.
var rock_mining: RockMining = null
var _next_library_id: int = 0
## Si hay items de flora sumergida ("underwater"): entonces vive un MarineFloraView.
var _has_marine_flora := false
var _marine_view: MarineFloraView
## Items de impostores lejanos pendientes: se registran al final (ver _register_far_tree_items).
var _far_tree_items: Array[Callable] = []

## Shader de follaje de doble cara (LOD cercano) y su variante de una cara (LOD lejano).
const TreeCache := preload("res://scripts/planet/tree_cache.gd")
const _TWIG_SHADER_PATH := "res://shaders/transparent_material_shader.gdshader"
var _twig_singleside_shader: Shader = null

var _vegetation_baker: VegetationBaker

## Multiplicador global de viento sobre la vegetación, con rachas, controlado por el WeatherController.
## Llega a los shaders como el global wind_gain, no dentro del wind_speed de cada material.
var weather_wind_multiplier: float = 1.0
## Multiplicador físico del aire: permite navegar con buen tiempo y mar tranquila.
var weather_wind_speed_multiplier: float = 1.0

## VoxelTool propio de get_underground_depth: cambia de canal en cada lectura y no debe pisar el de
## nadie.
var _depth_tool: VoxelTool = null
## Vóxeles sueltos pedidos al generador (get_underground_depth_generated).
var _depth_buffer: VoxelBuffer = null
## El generador sin cuevas (get_rock_depth) y su vóxel suelto, con el SDF en float.
var _ground_generator: VoxelGeneratorGraph = null
var _ground_buffer: VoxelBuffer = null
## El vóxel suelto de get_generated_sdf.
var _generated_buffer: VoxelBuffer = null
## Grafo de densidad -> tarea que lo compila (_compile_density_graphs).
var _density_tasks: Dictionary = {}

func _build_generator(generator_config: Dictionary, graph_functions: Array, lod_index: int = 0,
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
		generator.max_height = radius + generator_config.max_height
	if generator_config.has("min_height"):
		generator.min_height = radius + generator_config.min_height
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
	var key := _density_graph_key(generator_config, lod_index)
	var graph: VoxelGraphFunction = graph_cache.get(key)
	if graph == null:
		graph = _build_density_graph(generator_config, graph_functions, lod_index, patch_noise)
		generator.noise_graph = graph
		if graph != null and generator.has_method("set_precompiled_noise_graph"):
			graph_cache[key] = graph
	else:
		_wait_density_graph(graph)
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
		elif not _trail_field.is_empty() and not generator_config.has("trail_clearance") \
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
static func _density_graph_key(generator_config: Dictionary, lod_index: int) -> Array:
	return [generator_config.get("name", ""), lod_index if generator_config.has("trail_clearance") else -1]


static func _has_patch_noise(generator_config: Dictionary) -> bool:
	return float(generator_config.get("noise", {}).get("threshold", 0.0)) != 0.0


## Compila en hilos los grafos de densidad de toda la vegetación y los deja en [graph_cache]. Cada
## compilación recorre enteras las imágenes del relieve, los ríos y los claros (0,2-0,7 s): una tras
## otra eran ~27 s de carga. Montar los grafos cuesta ~0,3 s y se hace aquí antes de lanzar ninguna:
## los hilos solo leen. _build_generator espera al suyo; lo que falte lo compila él.
func _compile_density_graphs(graph_functions: Array, graph_cache: Dictionary) -> void:
	if not ClassDB.class_has_method("VoxelInstanceGenerator", "set_precompiled_noise_graph"):
		return
	var graphs: Array[VoxelGraphFunction] = []
	for item in definition.vegetation.items:
		var lods: Array = [int(item.tree_lods.get("band", 4))] if item.has("tree_lods") \
			else _normalize_lod_indices(item.get("lod_index", 0))
		for config in _item_generator_configs(item, definition.vegetation.generators):
			for lod in lods:
				var key := _density_graph_key(config, lod)
				if graph_cache.has(key):
					continue
				var graph := _build_density_graph(config, graph_functions, lod, _has_patch_noise(config))
				# Un recurso sin copiar puede ser el de varios generadores: no se compila a la vez.
				if graph == null or graph.resource_path != "" or graph in graphs:
					continue
				graph_cache[key] = graph
				graphs.append(graph)
	for graph in graphs:
		_density_tasks[graph] = WorkerThreadPool.add_task(_compile_density_graph.bind(graph), true,
			"Grafo de densidad")


## El módulo no expone compile() en VoxelGraphFunction: lo hace asignar el grafo a un generador.
static func _compile_density_graph(graph: VoxelGraphFunction) -> void:
	VoxelInstanceGenerator.new().noise_graph = graph


func _wait_density_graph(graph: VoxelGraphFunction) -> void:
	if _density_tasks.has(graph):
		WorkerThreadPool.wait_for_task_completion(_density_tasks[graph])
		_density_tasks.erase(graph)


func _build_density_graph(generator_config: Dictionary, graph_functions: Array, lod_index: int,
		patch_noise: bool) -> VoxelGraphFunction:
	var noise_graph: VoxelGraphFunction = null
	if generator_config.has("river_band"):
		noise_graph = RiverGenerator.instance_density(_river_field, generator_config.river_band)
	elif generator_config.has("noise_graph"):
		for graph_func in graph_functions:
			if graph_func.name == generator_config.noise_graph:
				noise_graph = _load_vegetation_graph(graph_func.path)
	# Donde termina el bosque queda pradera hasta el límite de frío. Solo la hierba
	# abre esa parte de la máscara, antes de filtrar cuevas, ríos, manchas y clima.
	# El grafo verde mide la latitud con abs(sin(y / radio)).
	if noise_graph != null and generator_config.has("meadow_from_latitude"):
		if noise_graph.resource_path != "":
			noise_graph = noise_graph.duplicate_deep(Resource.DEEP_DUPLICATE_ALL)
		var latitude := deg_to_rad(float(generator_config.meadow_from_latitude))
		_set_graph_value([noise_graph], "open_meadow", "threshold", sin(sin(latitude)))
	# Banda de roca encima de un grafo de cueva (cave_gem_field: nodos cave_depth_lo/hi), en metros:
	# "cave_depth": {"min": 35, "max": 200, "soft": 3}. Es el mismo relieve sin tallar que mide
	# UndergroundDepth, así que casa con la oscuridad de las cuevas y con los espectros (WraithDirector).
	if noise_graph != null and generator_config.has("cave_depth"):
		noise_graph = _with_cave_depth(noise_graph, generator_config.cave_depth)
	# Con noise_threshold puesto, el módulo deja de aplicar el noise_graph (y el propio ruido): la
	# máscara de bioma no filtraba nada y la hierba y los árboles del bioma verde salían en el
	# desierto y en la nieve. Esas manchas se evalúan entonces dentro del grafo.
	if noise_graph != null and patch_noise:
		noise_graph = _with_patch_noise(noise_graph, generator_config.noise)
	# Banda del campo de frío: "climate": {"min": 41, "max": 53, "soft": 1.5} (grados, ver
	# ClimateField). Sin "min" o "max" ese lado queda abierto: el bioma verde lleva solo "max" y se
	# para donde empieza la taiga.
	if noise_graph != null and generator_config.has("climate") and climate.enabled:
		var band: Dictionary = generator_config.climate
		var region: String = generator_config.get("region", "river" if generator_config.has("river_band") else "native")
		noise_graph = ClimateGraph.gate(noise_graph, climate, float(band.get("min", -100.0)),
			float(band.get("max", 200.0)), float(band.get("soft", 1.5)), region)
	# Sendas (TrailGenerator): lo que brota en una malla fina deja libre la senda con el filtro por
	# textura, que no cuesta nada al cargar; lo de LOD grueso (los árboles) lleva "trail_clearance"
	# (m al eje) y se aparta en su grafo, que lee las imágenes de las sendas y cuesta compilarlo.
	# Los impostores repiten el filtro del árbol. "trail_filter": false para lo que no es de superficie.
	if noise_graph != null and not _trail_field.is_empty():
		if generator_config.has("trail_clearance"):
			if lod_index <= int(definition.trail_settings.get("clearance_max_lod", 4)):
				noise_graph = TrailGenerator.clear_vegetation(noise_graph, _trail_field,
					float(generator_config.trail_clearance), definition.trail_settings)
				# Y el claro de los poblados (SettlementField), en el mismo grafo y con las mismas bandas.
				if not _settlement_field.is_empty() and bool(generator_config.get("settlement_clearance", true)):
					noise_graph = SettlementField.clear_vegetation(noise_graph, _settlement_field.clear, radius)
	# Probabilidad de quedarse con cada instancia: "chance": 0.2. Por área (EMIT_FROM_FACES), el módulo
	# no sortea: suma el área de los triángulos de cada bloque de malla y pone una instancia cada
	# 1/density m², con la cuenta a cero en cada bloque; una densidad por debajo de 1 / (área del
	# bloque) no da ninguna (un bloque de LOD 1 de cueva tiene ~2000-3000 m²). Para lo escaso, density
	# alta y chance baja. Sin umbral, el módulo se queda con cada una con probabilidad salida²: se
	# multiplica la salida por √chance.
	if noise_graph != null and generator_config.has("chance"):
		noise_graph = _with_chance(noise_graph, float(generator_config.chance))
	return noise_graph


func _build_tree_collision(trunk_inst: MeshInstance3D, radius: float) -> CollisionShape3D:

	var aabb: AABB = trunk_inst.mesh.get_aabb()
	var height: float = aabb.size.y

	var shape := CylinderShape3D.new()
	shape.height = height
	shape.radius = radius
	var collision_shape: CollisionShape3D = CollisionShape3D.new()
	collision_shape.shape = shape

	return collision_shape


func _build_rock_collision(rock_inst: MeshInstance3D) -> CollisionShape3D:
	var shape: ConvexPolygonShape3D = rock_inst.mesh.create_convex_shape(true, false)
	if shape == null:
		return null
	var collision_shape: CollisionShape3D = CollisionShape3D.new()
	collision_shape.shape = shape

	return collision_shape


## Cilindro con el ancho y el alto de [mesh] (una mata), para encontrarla al recogerla.
static func _pickup_shape(mesh: Mesh) -> Array:
	var box := mesh.get_aabb()
	var shape := CylinderShape3D.new()
	shape.radius = maxf(0.1, maxf(box.size.x, box.size.z) * 0.4)
	shape.height = maxf(0.1, box.size.y)
	return [shape, Transform3D(Basis.IDENTITY, Vector3(0.0, box.get_center().y, 0.0))]

func _build_item_shared_data(i: int, item) -> Dictionary:
	# Un árbol ya generado no se instancia: solo crear su Tree3D cuesta ~0,4 s.
	var cached_tree := TreeCache.fetch(str(item.scene))
	if not cached_tree.is_empty():
		cached_tree.perch_data = TreePerchBaker.bake(cached_tree.mesh, cached_tree.perch_points)
		return _tree_shared_data(cached_tree)

	var scene: PackedScene = load(item.scene)
	var scene_instantiated: Node = scene.instantiate()
	var source_node = scene_instantiated.get_child(0)

	var result: Dictionary = {
		"packed_scene": null,
		"effective_mesh": null,
		"registered_scene": null,
		"lod_meshes": [],
		"collision_shapes": [],
	}

	if source_node is MeshInstance3D:
		result.packed_scene = scene
		result.effective_mesh = (source_node as MeshInstance3D).mesh
		if item.has("understory_lods") and source_node.has_method("bake_lods"):
			result.lod_meshes = source_node.bake_lods()
		if item.has("material_type"):
			result.registered_scene = scene_instantiated
		else:
			scene_instantiated.queue_free()

	elif source_node is Tree3D or source_node is Bush3D:
		var tree_data := _build_tree_packed_scene(scene_instantiated, source_node)
		scene_instantiated.queue_free()
		if source_node is Tree3D:
			TreeCache.store(str(item.scene), tree_data)
		return _tree_shared_data(tree_data)

	elif source_node is ProceduralRock:
		var rock_data := _build_rock_packed_scene(scene_instantiated, source_node)
		scene_instantiated.queue_free()
		result.packed_scene = rock_data.scene
		result.effective_mesh = rock_data.mesh
		result.registered_scene = rock_data.scene.instantiate()
	else:
		push_error("Tipo de vegetación desconocido en item %d: %s" % [i, source_node])
		scene_instantiated.queue_free()
		return {}

	return result
	
## [tree]: lo que devuelve _build_tree_packed_scene, recién hecho o de TreeCache.
func _tree_shared_data(tree: Dictionary) -> Dictionary:
	return {
		"packed_scene": tree.scene,
		"effective_mesh": tree.mesh,
		"registered_scene": tree.scene.instantiate(),
		"lod_meshes": tree.lod_meshes,
		"collision_shapes": tree.collision_shapes,
		"perch_data": tree.perch_data,
	}


## Escribe los 4 mesh_lodN_distance_ratio tal cual, sin conversión ni clamp.
## Sirve para calibrar empíricamente cómo interpreta el módulo estos ratios.
func _apply_mesh_lod_ratios_raw(multi_mesh_item, lod_index: int, r: Array) -> void:
	_set_mesh_lod_ratios(multi_mesh_item, r)


## El módulo recorta cada ratio al intervalo [anterior, siguiente] con los valores que
## tiene en ese momento. Asignados en orden, un ratio mayor que el valor por defecto del
## siguiente quedaba recortado (la hierba pedía LOD0 hasta 40 m y usaba 0,35 · 48 m).
## Una pasada inversa y otra directa dejan cualquier secuencia creciente tal cual.
func _set_mesh_lod_ratios(multi_mesh_item, ratios: Array) -> void:
	for order in [[3, 2, 1, 0], [0, 1, 2, 3]]:
		for k in order:
			multi_mesh_item.set("mesh_lod%d_distance_ratio" % k, float(ratios[k]))
	for k in 4:
		if not is_equal_approx(multi_mesh_item.get("mesh_lod%d_distance_ratio" % k), float(ratios[k])):
			push_error("Vegetación: el módulo no aceptó los ratios de LOD %s" % str(ratios))
			return
	

## Alcance en metros de una banda de voxel-LOD. Prefiere get_lod_distances() del
## módulo (es lo que el propio módulo usa para cortar) y cae al cálculo manual.
func _get_lod_view_distance(lod_index: int) -> float:
	if voxel_terrain.has_method("get_lod_distances"):
		var d = voxel_terrain.get_lod_distances()
		if d != null and lod_index < d.size():
			return float(d[lod_index])
	return float(voxel_terrain.lod_distance) * float(1 << lod_index)

## Fija los 4 mesh_lodN_distance_ratio del item a partir de distancias de salto en metros.
## distances_m: [fin_LOD0, fin_LOD1, fin_LOD2] y opcionalmente [.., corte_LOD3].
## El módulo elige el mesh-LOD por bloque (cam->centro del bloque) y corta en
## ratio · get_lod_distances()[lod_index]. clamp a [0,1] y orden estrictamente creciente.
func _apply_mesh_lod_distances(multi_mesh_item, lod_index: int, distances_m: Array) -> void:
	if voxel_terrain == null:
		return
	var view_distance: float = _get_lod_view_distance(lod_index)
	if view_distance <= 0.0:
		return

	# 4º ratio por defecto = 1.0 (LOD3 hasta el final del alcance de este lod_index)
	var ratios: Array = [1.0, 1.0, 1.0, 1.0]
	for k in range(min(distances_m.size(), 4)):
		ratios[k] = float(distances_m[k]) / view_distance

	# clamp y forzar creciente para no romper el orden que espera el módulo
	var prev := 0.0
	for k in 4:
		var r: float = clampf(ratios[k], 0.0, 1.0)
		if r <= prev:
			r = minf(prev + 0.001, 1.0)
		ratios[k] = r
		prev = r

	_set_mesh_lod_ratios(multi_mesh_item, ratios)

## Si [scene] trae algo con física (un cuerpo o una forma de colisión): entonces el item necesita la
## escena para que el módulo saque sus formas.
static func _scene_has_physics(scene: PackedScene) -> bool:
	if scene == null:
		return false
	var state := scene.get_state()
	for i in state.get_node_count():
		var type := state.get_node_type(i)
		if type != &"" and (ClassDB.is_parent_class(type, &"CollisionObject3D") \
				or ClassDB.is_parent_class(type, &"CollisionShape3D")):
			return true
	return false


func _register_multi_mesh_item(i: int, item, shared_data: Dictionary, generator: VoxelInstanceGenerator, lod_index: int) -> void:
	var multi_mesh_item := VoxelInstanceLibraryMultiMeshItem.new()
	multi_mesh_item.generator = generator
	multi_mesh_item.lod_index = lod_index

	# 'instance_as_scene': false marca decorado estático: hierba y parches, que no se talan ni se
	# recogen. Los items que no traen la clave son interactivos, como hasta ahora.
	var interactive: bool = item.get("instance_as_scene", true)

	# Opciones gráficas: sin sombras de vegetación, o solo las de los árboles cercanos (las del
	# impostor, que es lo que proyecta a partir del LOD2, se quitan; ver TreeDetailRenderer).
	var shadows_level: int = SettingsManager.vegetation_shadows()
	var casts: bool = item.get("cast_shadow", true) and shadows_level > 0 \
		and not (shadows_level == 1 and item.has("tree_lods"))

	var lm: Array = shared_data.get("lod_meshes", [])
	if lm.size() == 4:
		# 4 mesh-LOD: cerca lm[0], lejos lm[3] (geometría simple o impostor según item).
		# El near->far lo hace el módulo
		# eligiendo la malla por bloque según distancia (cuidado: por CENTRO de bloque -> salta a
		# saltos, más notorio cuanto mayor el lod_index; es by-design del multimesh).
		multi_mesh_item.set_mesh(lm[0], 0)
		multi_mesh_item.set_mesh(lm[1], 1)
		multi_mesh_item.set_mesh(lm[2], 2)
		multi_mesh_item.set_mesh(lm[3], 3)

		var cs: Array = shared_data.get("collision_shapes", [])
		if item.get("pickup", false):
			# Se recoge (los arbustos dan fibra): solo cerca (collision_distance_m), un cuerpo en
			# PhysicsLayers.PICKUP del tamaño de la mata, para encontrarla y quitarla al cogerla. La
			# envolvente de sus miles de triángulos no hace falta.
			multi_mesh_item.collision_shapes = _pickup_shape(lm[0])
			multi_mesh_item.collision_layer = PhysicsLayers.PICKUP
			multi_mesh_item.collision_mask = 0
		elif not cs.is_empty():
			multi_mesh_item.collision_shapes = cs

		# Hierba y sotobosque traen los ratios de su banda ya calculados (ver
		# _build_grass_band). "mesh_lod_ratios" (4 valores) se escribe crudo, para
		# calibrar la semántica real del módulo sin la conversión desde metros.
		var band_ratios: Array = shared_data.get("lod_ratios", [])
		var raw_ratios: Array = item.get("mesh_lod_ratios", [])
		if shared_data.has("impostor_fade_end"):
			_set_impostor_block_range(multi_mesh_item, lod_index, shared_data.impostor_fade_end, generator)
		elif band_ratios.size() == 4:
			if shared_data.has("band_range"):
				multi_mesh_item.set("mesh_lod_range_from_bounds", shared_data.band_range)
			_set_mesh_lod_ratios(multi_mesh_item, band_ratios)
			multi_mesh_item.hide_beyond_max_lod = true
		elif raw_ratios.size() == 4:
			_apply_mesh_lod_ratios_raw(multi_mesh_item, lod_index, raw_ratios)
		else:
			# Los árboles no traen distancias: son las que venían usando de hecho. Antes
			# se pedían [384, 768, 2500], pero el orden de asignación de los ratios las
			# recortaba a 0,35 / 0,6 / 1,0 de su banda (768 m).
			var dists: Array = item.get("mesh_lod_distances_m", [270, 460, 768])
			_apply_mesh_lod_distances(multi_mesh_item, lod_index, dists)
	else:
		# items sin LOD (MeshInstance directa, ProceduralRock): sin collision_shapes, dependen de
		# 'scene' para que el módulo instancie el nodo físico cerca del jugador.
		if item.get("pickup", false):
			# Se recoge: la malla y, solo cerca (collision_distance_m), un cuerpo en PhysicsLayers.PICKUP que
			# no estorba a nadie, para encontrarla y quitarla de la multimalla al cogerla.
			var mesh: Mesh = shared_data.effective_mesh
			multi_mesh_item.set_mesh(mesh, 0)
			multi_mesh_item.collision_shapes = [mesh.create_convex_shape(true, true), Transform3D.IDENTITY]
			multi_mesh_item.collision_layer = PhysicsLayers.PICKUP
			multi_mesh_item.collision_mask = 0
		elif item.get("collision", true) and (casts or _scene_has_physics(shared_data.packed_scene)):
			multi_mesh_item.scene = shared_data.packed_scene
		else:
			# Decorado sin física: solo la malla. Con la escena, el módulo crea un cuerpo por
			# instancia al cargar cada bloque: unas 2300 piedras pequeñas solo alrededor del spawn.
			# También lo que no proyecta sombra y no trae física (la flora sumergida): con 'scene' el
			# módulo toma la sombra del MeshInstance3D de la escena (encendida) y no la del item, y
			# las ~45.000 matas de pradera marina junto a la costa la proyectaban (con el sol bajo,
			# de cara a él, ~60 M de triángulos y 5 ms de GPU más).
			multi_mesh_item.set_mesh(shared_data.effective_mesh, 0)


	# Flora sumergida: en su capa (la cercana o la lejana, según la banda), que la cámara deja de pintar
	# fuera del agua (MarineFloraView).
	if item.get("underwater", false):
		multi_mesh_item.render_layer = RenderLayers.MARINE_NEAR if lod_index == 0 else RenderLayers.MARINE_FAR
		_has_marine_flora = true
	elif item.has("tree_lods"):
		# El impostor, en la capa que los fuegos dejan fuera de sus sombras (VolumetricFire).
		multi_mesh_item.render_layer = RenderLayers.TREES_FAR

	if not casts:
		if "cast_shadow" in multi_mesh_item:
			multi_mesh_item.cast_shadow = RenderingServer.SHADOW_CASTING_SETTING_OFF
		else:
			push_warning("VoxelInstanceLibraryMultiMeshItem sin 'cast_shadow' en esta versión del módulo")

	# Radio (m) dentro del cual el módulo crea colliders, independiente del alcance visual: un
	# árbol de la banda 4 se sigue viendo a 700 m pero deja de llevar cuerpo físico. Además pasa
	# el alta y baja de colliders a la vía presupuestada por distancia
	# (collision_update_budget_microseconds del instancer), que la reparte entre frames en vez de
	# tirar miles de nodos en uno. El módulo compara contra la distancia al CHUNK, no a la
	# instancia, así que el corte real es más grueso que este número.
	var collision_distance: float = float(item.get("collision_distance_m", -1.0))
	if collision_distance > 0.0:
		if "collision_distance" in multi_mesh_item:
			multi_mesh_item.collision_distance = collision_distance
		else:
			push_warning("VoxelInstanceLibraryMultiMeshItem sin 'collision_distance' en esta versión del módulo")

	var library_id = _next_library_id
	_next_library_id += 1
	voxel_instancer.library.add_item(library_id, multi_mesh_item)
	if not shared_data.get("perch_data", {}).is_empty():
		tree_perch_catalog[library_id] = shared_data.perch_data
	if item.get("pickup", false):
		pickup_library_ids[library_id] = StringName(item.get("pickup_item", "stone_01"))

	# Plantilla del item, que marca lo que se tala (TreeFelling). Va en un dict aparte
	# y NO en multi_mesh_item.scene: ponerla ahí haría que el módulo instancie un nodo por
	# árbol cercano en cada banda de LOD (bajón de rendimiento). La colisión de los árboles
	# con LOD ya la dan collision_shapes. El decorado estático no se registra: sin plantilla,
	# no se tala aunque se le dé un hachazo.
	if interactive:
		planet_item_packed_scenes[library_id] = shared_data.packed_scene

	var wind_speed: float = item.wind_speed if item.has("wind_speed") else 0.0
	multi_mesh_array.append({"mesh_item": multi_mesh_item, "wind_speed": wind_speed})

	if shared_data.registered_scene != null:
		planet_item_scenes[library_id] = shared_data.registered_scene

	if shared_data.effective_mesh:
		for surface_idx in shared_data.effective_mesh.get_surface_count():
			var mat = shared_data.effective_mesh.surface_get_material(surface_idx)
			if mat is ShaderMaterial:
				item_transparent_materials.append({"shader": mat as ShaderMaterial, "wind_speed": wind_speed})

## LOD0 conserva la doble cara; LOD1/2 usan una cara. LOD3 tiene su propio material.
## Registra los duplicados para actualizar el sol y el viento.
func _apply_lod_material_variants(lm: Array, wind_speed: float) -> void:
	if _twig_singleside_shader == null:
		_twig_singleside_shader = load("res://shaders/transparent_material_shader_singleside.gdshader")
	# clave: [material original, lod] -> duplicado, para no crear uno por superficie
	var cache: Dictionary = {}
	for lod_i in range(min(3, lm.size())):
		var mesh: Mesh = lm[lod_i]
		if mesh == null:
			continue
		var want_singleside: bool = lod_i > 0 and _twig_singleside_shader != null
		if not want_singleside:
			continue  # LOD0 conserva el material original.
		for s in mesh.get_surface_count():
			var mat = mesh.surface_get_material(s)
			if not (mat is ShaderMaterial):
				continue
			var sm := mat as ShaderMaterial
			if sm.shader == null or sm.shader.resource_path != _TWIG_SHADER_PATH:
				continue  # tronco u otro shader: no tocar
			var key: Array = [sm, lod_i]
			var dup: ShaderMaterial = cache.get(key)
			if dup == null:
				dup = sm.duplicate()
				if want_singleside:
					dup.shader = _twig_singleside_shader
				cache[key] = dup
				item_transparent_materials.append({"shader": dup, "wind_speed": wind_speed})
			mesh.surface_set_material(s, dup)

func _register_scene_item(item, shared_data: Dictionary, generator: VoxelInstanceGenerator, lod_index: int) -> void:
	var scene_item := VoxelInstanceLibrarySceneItem.new()
	scene_item.generator = generator
	scene_item.lod_index = lod_index
	scene_item.scene = shared_data.packed_scene

	var library_id = _next_library_id
	_next_library_id += 1
	voxel_instancer.library.add_item(library_id, scene_item)

func _load_vegetation() -> void:
	var generators = definition.vegetation.generators
	var graph_functions = definition.vegetation.hemisphere_graph_function
	voxel_instancer.library.clear()
	planet_item_scenes.clear()
	planet_item_packed_scenes.clear()
	tree_perch_catalog.clear()
	pickup_library_ids.clear()
	tree_felling.clear_species()
	if tree_detail_renderer != null:
		tree_detail_renderer.queue_free()
		tree_detail_renderer = null
	multi_mesh_array.clear()
	item_transparent_materials.clear()
	_grass_lod_cache.clear()
	_vegetation_field = {}
	_next_library_id = 0
	_far_tree_items.clear()
	_has_marine_flora = false
	_register_sea_rocks()

	# async: _load_vegetation_item hornea el impostor LOD3 de los árboles con await
	# (render-to-texture). _load_vegetation se lanza como corrutina desde planet_loader
	# (fire-and-forget): la vegetación se registra en los primeros frames sin bloquear la
	# carga del planeta. Los items sin impostor (rocas, arbustos, grass) no suspenden.
	var generator_cache := {}
	var graph_cache := {}
	_compile_density_graphs(graph_functions, graph_cache)
	var extra_grass: Array[Callable] = []
	for i in definition.vegetation.items.size():
		await _load_vegetation_item(i, definition.vegetation.items[i], generators, graph_functions,
			generator_cache, graph_cache, extra_grass.append)
	_register_far_tree_items()
	for register in extra_grass:
		register.call()
	for graph in _density_tasks.keys():
		_wait_density_graph(graph)
	rock_mining.prepare()
	_setup_marine_view()


## Antes del horneado asíncrono de árboles para tener las colisiones al cargar el mar.
func _register_sea_rocks() -> void:
	var cfg := definition.reef_settings
	if not has_water or not cfg.get("enabled", false):
		return
	if _sea_relief == null:
		return
	var band := int(cfg.get("lod_index", 4))
	var material := load("res://data/resources/rocks/rock_reef.tres").duplicate() as ShaderMaterial
	item_transparent_materials.append({"shader": material, "wind_speed": 0.0})
	for variant in SeaRocks.PROFILES.size():
		var entry := SeaRocks.library_item(variant, cfg, radius, water_radius, _sea_relief, material, band)
		voxel_instancer.library.add_item(SeaRocks.FIRST_ID + variant, entry)


## La flora sumergida se pinta según dónde está la cámara (MarineFloraView): un nodo por planeta, solo
## en juego y si el planeta tiene mar y flora en él.
func _setup_marine_view() -> void:
	if Engine.is_editor_hint():
		return
	var wanted := _has_marine_flora and has_water
	if wanted and _marine_view == null:
		_marine_view = MarineFloraView.new()
		_marine_view.name = "MarineFloraView"
		add_child(_marine_view)
	if _marine_view != null:
		_marine_view.setup(voxel_instancer.get_parent() as Node3D, radius - water_radius, wanted)


## Los generadores de un item que tienen sitio en este planeta.
func _item_generator_configs(item: Dictionary, generators: Array) -> Array[Dictionary]:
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

		if generator_config.has("river_band") and (not _river_field.has("sea_radius") \
				or not definition.river_settings.get("river_water", false)):
			continue
		if generator_config.get("region") == "jungle" and climate.jungle.is_empty():
			continue
		if generator_config.get("region") == "volcanic" and climate.volcanic.is_empty():
			continue
		configs.append(generator_config)
	return configs


func _load_vegetation_item(i: int, item, generators, graph_functions, generator_cache: Dictionary = {},
		graph_cache: Dictionary = {}, defer_patch: Callable = Callable()) -> void:
	var configs := _item_generator_configs(item, generators)
	if configs.is_empty():
		return

	var lod_indices: Array = _normalize_lod_indices(item.get("lod_index", 0))

	var shared_data = _build_item_shared_data(i, item)
	if shared_data.is_empty():
		return

	# Item de tarjeta de parche: la malla registrada no es la mata sino el parche
	# horneado, y su material ya se registra dentro del bake. La mata original solo
	# sirve de fuente para el horneado, así que deja de registrarse.
	var patch_cfg: Dictionary = item.get("grass_patch", {})
	# El sotobosque trae sus propias mallas; comparte con la hierba solo el relevo
	# de bandas, material, viento e iluminación.
	var grass_cfg: Dictionary = item.get("grass_lods", item.get("understory_lods", {}))
	var patches := grass_cfg.has("patch_mesh")
	if item.has("grass_lods") and not patches:
		var source_mesh: Mesh = shared_data.effective_mesh
		if not _grass_lod_cache.has(source_mesh):
			_grass_lod_cache[source_mesh] = GrassGeometryLods.build(source_mesh)
		shared_data.lod_meshes = _grass_lod_cache[source_mesh]
		if shared_data.lod_meshes.size() != 4:
			return
	if item.has("understory_lods") and shared_data.lod_meshes.size() != 4:
		push_error("El sotobosque necesita cuatro LODs: " + str(item.scene))
		return
	if not patch_cfg.is_empty():
		var card := await _vegetation_baker.bake_grass_patch(shared_data.effective_mesh, patch_cfg)
		if card == null:
			return
		shared_data.lod_meshes = [card, card, card, card]
		shared_data.effective_mesh = null

	# Fuera de las rutas de hierba, LOD3 = impostor (aspa) para árboles Tree3D.
	# Se hornea UNA vez por item, antes del bucle
	# de registro, para que set_mesh(lm[3], 3) instale el impostor directamente (sin hot-swap).
	var lm: Array = shared_data.lod_meshes
	if patch_cfg.is_empty() and grass_cfg.is_empty():
		var octa_impostor: bool = item.has("tree_lods") \
			and TreeOctaImpostor.has_atlases(str(item.scene).get_file().get_basename())
		if lm.size() == 4 and item.get("lod3_impostor", true) and not octa_impostor:
			var impostor := await _vegetation_baker.bake_tree_impostor(lm[0])
			if impostor != null:
				lm[3] = impostor

		# Variantes de material por mesh-LOD (una cara en los lejanos, tinte de debug).
		# Aquí y no en el registro: el item se registra una vez por banda y duplicaría.
		if lm.size() == 4 and not item.has("tree_lods"):
			_apply_lod_material_variants(lm, item.wind_speed if item.has("wind_speed") else 0.0)

	var emit_as_scene: bool = item.get("instance_as_scene", false)

	# Hierba y sotobosque siguen las opciones gráficas: menos densidad y, de cerca a lejos, se
	# quitan bandas enteras (la última que queda ya se desvanece en su propio alcance).
	var ground_cover: bool = not grass_cfg.is_empty() or not patch_cfg.is_empty()
	var cover_density: float = 1.0
	if ground_cover:
		cover_density = SettingsManager.grass_density_scale()
		var last_band := SettingsManager.grass_max_band(patches)
		lod_indices = lod_indices.filter(func(lod: int) -> bool: return lod <= last_band)
		if lod_indices.is_empty():
			return
		# Los arbustos y las plantas de ribera conservan una sola raíz desde
		# los pies de la cámara hasta la distancia elegida.
		if grass_cfg.get("single_band", false):
			lod_indices = [lod_indices.max()]

	for generator_config in configs:
		if item.has("tree_lods"):
			_register_tree_item(i, item, shared_data, generator_config, graph_functions, graph_cache)
			continue

		for lod_index in lod_indices:
			# Las variantes de roca y rama comparten el generador ya compilado durante esta
			# carga. La semilla depende del id del item. Con height_m la escala depende de
			# la malla, así que cada variante necesita su propio generador.
			var key := [generator_config.name, lod_index, cover_density, patches]
			var generator: VoxelInstanceGenerator
			if not item.has("height_m"):
				generator = generator_cache.get(key)
			if generator == null:
				generator = _build_generator(generator_config, graph_functions, lod_index, graph_cache)
				generator.density *= cover_density
				if patches:
					# Una tarjeta cubre varias matas. La más lejana se ensancha
					# sin aumentar la altura y necesita menos instancias.
					generator.density /= 4.0 if lod_index == 2 else 8.0
					generator.vertical_alignment = 0.25
				if item.has("height_m"):
					_apply_item_height(generator, item, shared_data)
				else:
					generator_cache[key] = generator
			var band_data: Dictionary = shared_data
			if patches:
				band_data = _grass_patch_band(shared_data, grass_cfg, lod_index, float(item.get("wind_speed", 0.2)))
				# Conservar los ids (y las semillas) del resto del planeta. Solo
				# la banda 2 de Larga ya tenía un sitio entre los demás items.
				if defer_patch.is_valid() and (lod_index == 3 or SettingsManager.grass_max_band() < 2):
					defer_patch.call(_register_multi_mesh_item.bind(i, item, band_data, generator, lod_index))
					continue
			elif not grass_cfg.is_empty():
				band_data = shared_data.duplicate()
				var band: Dictionary = _build_grass_band(shared_data.lod_meshes, grass_cfg, lod_index,
					float(item.get("wind_speed", 0.2)),
					GrassGeometryLods.WIDTH_GROWTH if item.has("grass_lods") else -1.0)
				band_data.lod_meshes = band.meshes
				band_data.lod_ratios = band.ratios
				if band.has("range_from_bounds"):
					band_data.band_range = band.range_from_bounds
				# El material de la banda ya se ha registrado en _build_grass_band.
				band_data.effective_mesh = null
			if emit_as_scene:
				_register_scene_item(item, band_data, generator, lod_index)
			else:
				_register_multi_mesh_item(i, item, band_data, generator, lod_index)


## Árboles Branching ("tree_lods": {}): un solo item en la banda lejana (4) con el impostor
## octaédrico, la colisión, la tala y los posaderos. La geometría cercana la dibuja
## TreeDetailRenderer en las posiciones de los cuerpos que el instancer crea para cada árbol
## cercano, con el LOD elegido por la distancia real de cada árbol y fundidos por árbol
## (TreeDetailRenderer.LOD_FADES, impostor más allá).
## Más allá del alcance de la banda 4, items solo de impostores en las bandas siguientes (sin
## colisión) prolongan el bosque. "far_bands" en tree_lods activa por defecto las bandas 5 y
## 6 (hasta ~1,3 km con bloques de 512 m en la banda 4). Con 0 se desactivan.
## Antes había una banda cercana aparte: el instancer genera posiciones distintas en cada
## item (su semilla lleva el id), así que en el relevo unos árboles se cambiaban por otros.
## La distancia de colisión (por chunk) debe cubrir el último fundido del detalle.
func _register_tree_item(i: int, item: Dictionary, shared_data: Dictionary, generator_config: Dictionary,
		graph_functions: Array, graph_cache: Dictionary) -> void:
	var lm: Array = shared_data.lod_meshes
	if lm.size() != 4:
		push_error("Árbol sin cuatro LODs: " + str(item.scene))
		return
	var wind_speed: float = float(item.get("wind_speed", 0.0))
	var band: int = int(item.tree_lods.get("band", 4))
	var impostor: Mesh = lm[3]
	var scene_name: String = str(item.scene).get_file().get_basename()
	if TreeOctaImpostor.has_atlases(scene_name):
		var foliage: ShaderMaterial = null
		for s in lm[0].get_surface_count():
			var material = lm[0].surface_get_material(s)
			if material is ShaderMaterial and material.shader.resource_path.ends_with("tree_foliage.gdshader"):
				foliage = material
		impostor = TreeOctaImpostor.build_mesh(lm[TreeOctaImpostor.SOURCE_LOD], scene_name, foliage)
	var far_bands: int = SettingsManager.forest_far_bands(int(item.tree_lods.get("far_bands", 2)))
	var fade: Dictionary = TreeDetailRenderer.impostor_fade()
	var handoff := _tree_band_reach(band)
	fade["fade_out_start"] = handoff.x
	fade["fade_out_end"] = handoff.y
	fade["fade_out_spread"] = handoff.y * FAR_TREE_SPREAD
	var data: Dictionary = shared_data.duplicate()
	data.lod_meshes = _tree_band_meshes([impostor, impostor, impostor, impostor], fade, wind_speed)
	data.impostor_fade_end = handoff.y + fade.fade_out_spread
	data.effective_mesh = null
	var generator := _build_generator(generator_config, graph_functions, band, graph_cache)
	_apply_item_height(generator, item, shared_data)
	_use_tree_lattice(generator, item, generator_config)
	var library_id: int = _next_library_id
	_register_multi_mesh_item(i, item, data, generator, band)

	var far_density: Array = item.tree_lods.get("far_density", FAR_TREE_DENSITY)
	for k in far_bands:
		_far_tree_items.append(_register_far_tree_item.bind(i, item, shared_data, generator_config,
			graph_functions, graph_cache, impostor, band, band + k + 1, float(far_density[mini(k, far_density.size() - 1)])))

	var detail: Array = []
	for lod in 3:
		detail.append(_tree_band_meshes([lm[lod]], TreeDetailRenderer.lod_fade(lod), wind_speed)[0])
	if tree_detail_renderer == null:
		tree_detail_renderer = TreeDetailRenderer.new(voxel_instancer)
		voxel_terrain.add_child(tree_detail_renderer)
	tree_detail_renderer.register_item(library_id, detail)


## Paso radial de la rejilla del SDF. Las tres bandas deben probar las mismas alturas.
const TREE_SDF_STEP := 4.0


## Árboles en las tres bandas con la misma siembra: EMIT_FROM_SURFACE_LATTICE (fork del módulo,
## rama mejoras-landnam) saca las posiciones de una rejilla fija sobre la esfera, no de la malla
## de cada LOD, y los aleatorios de cada árbol (filtros, giro, escala) de su punto. Con la misma
## semilla y densidad, las bandas 4, 5 y 6 dibujan los mismos árboles: antes cada banda sembraba
## al azar sobre su malla y en los relevos entre bandas unos árboles se desvanecían y
## aparecían otros en otro sitio. La semilla sale de la escena y del generador: estable aunque
## cambie el orden de los items. Sin el modo (motor sin el fork) se queda la siembra de antes.
func _use_tree_lattice(generator: VoxelInstanceGenerator, item: Dictionary, generator_config: Dictionary) -> void:
	if not ClassDB.class_has_integer_constant("VoxelInstanceGenerator", "EMIT_FROM_SURFACE_LATTICE"):
		return
	generator.emit_mode = ClassDB.class_get_integer_constant("VoxelInstanceGenerator", "EMIT_FROM_SURFACE_LATTICE")
	generator.set("lattice_seed", hash([str(item.scene), str(generator_config.name)]) & 0x7fffffff)
	generator.set("lattice_radius", radius)
	if generator.snap_to_generator_sdf_enabled:
		# El módulo redondea la primera muestra al múltiplo del paso más próximo. Un
		# intervalo extra cubre el desplazamiento de hasta medio paso en cada extremo.
		var reach := generator.snap_to_generator_sdf_search_distance
		var intervals := ceili(2.0 * reach / TREE_SDF_STEP) + 1
		generator.snap_to_generator_sdf_search_distance = 0.5 * intervals * TREE_SDF_STEP
		generator.snap_to_generator_sdf_sample_count = intervals + 1


## Registra los items de impostores lejanos después de toda la vegetación. La semilla del
## instancer lleva el id del item: intercalados, desplazaban los ids de los siguientes y
## cambiaban las posiciones de todos los árboles (y de lo que se registra después) al añadir o
## quitar bandas lejanas. Con ids fuera de la secuencia (10000+) el instancer no generaba nada.
func _register_far_tree_items() -> void:
	for register in _far_tree_items:
		register.call()
	_far_tree_items.clear()


## Densidad de cada banda de impostores lejanos respecto a la del bosque (la última se repite).
const FAR_TREE_DENSITY := [1.0, 1.0]

## Dispersión de los relevos y del límite exterior, como fracción del alcance de cada banda.
const FAR_TREE_SPREAD := 0.1

## Sombra de la primera banda lejana: empieza a apagarse en x (m, o 50 m después del relevo si
## queda más lejos) y tarda y metros en desaparecer.
const FAR_SHADOW_FADE := Vector2(500.0, 150.0)


## Alcance de diseño de los árboles. El borde visible termina media diagonal antes para
## cubrir incluso un árbol situado en la esquina del bloque más cercana a la cámara.
func _tree_band_reach(band: int) -> Vector2:
	var end := voxel_terrain.lod_distance * (1 << band) - _instancer_block_size(band) * sqrt(3.0) * 0.5
	return Vector2(end - 40.0, end)


## Los cuatro slots dibujan el mismo impostor. Mantener el bloque mientras alguna instancia
## pueda seguir en el fundido. Reservar el desplazamiento del ajuste al SDF y otros 8 m
## para el barrido de bloques del instancer al volar.
func _set_impostor_block_range(item, band: int, fade_end: float, generator: VoxelInstanceGenerator) -> void:
	var reach := fade_end + 8.0
	if generator.snap_to_generator_sdf_enabled:
		reach += generator.snap_to_generator_sdf_search_distance + TREE_SDF_STEP * 0.5
	if "mesh_lod_range_from_bounds" in item:
		item.set("mesh_lod_range_from_bounds", reach)
		_set_mesh_lod_ratios(item, [1.0, 1.0, 1.0, 1.0])
		item.hide_beyond_max_lod = true
		return

	# Motores anteriores miden desde el centro. VoxelLodTerrain::get_lod_distances
	# usa 496 m en banda 4 con detalle medio, frente a los 768 m de diseño.
	var base := voxel_terrain.lod_distance
	if voxel_terrain.streaming_system == VoxelLodTerrain.STREAMING_SYSTEM_CLIPBOX:
		base += voxel_terrain.secondary_lod_distance * (1 << band)
	var ratio := (reach + _instancer_block_size(band) * sqrt(3.0) * 0.5) / base
	item.hide_beyond_max_lod = ratio <= 2.0
	ratio = minf(2.0, ratio)
	_set_mesh_lod_ratios(item, [ratio, ratio, ratio, ratio])


## Impostores sin cuerpos ni tala. Entran donde sale la banda anterior y se desvanecen
## antes del borde escalonado de sus propios bloques.
func _register_far_tree_item(i: int, item: Dictionary, shared_data: Dictionary,
		generator_config: Dictionary, graph_functions: Array, graph_cache: Dictionary,
		impostor: Mesh, band: int, far_band: int, density_factor: float) -> void:
	var handoff: Vector2 = _tree_band_reach(far_band - 1)
	var reach: Vector2 = _tree_band_reach(far_band)
	# La primera banda lejana empieza donde la banda 4 todavía se ve grande (285-325 m con sus
	# bloques de 512 m): conserva la paralaje y la sombra, que recoge del relevo con el mismo
	# tramado y apaga poco a poco (FAR_SHADOW_FADE). Sin ella, en el relevo se cortaban la sombra
	# en el suelo y la de las copas y se veía un anillo más claro. La siguiente banda, ni lo uno
	# ni lo otro: a esa distancia cada árbol son pocos píxeles.
	var first_far: bool = far_band == band + 1
	var fade := {"fade_in_start": handoff.x, "fade_in_end": handoff.y,
		"fade_in_spread": handoff.y * FAR_TREE_SPREAD,
		"fade_out_start": reach.x, "fade_out_end": reach.y,
		"fade_out_spread": reach.y * FAR_TREE_SPREAD, "depth_parallax": first_far}
	if first_far:
		var shadow_start: float = maxf(FAR_SHADOW_FADE.x, handoff.y + 50.0)
		fade["shadow_fade_out_start"] = shadow_start
		fade["shadow_fade_out_end"] = shadow_start + FAR_SHADOW_FADE.y
	var data: Dictionary = shared_data.duplicate()
	data.lod_meshes = _tree_band_meshes([impostor, impostor, impostor, impostor], fade, 0.0)
	data.impostor_fade_end = reach.y + fade.fade_out_spread
	data.effective_mesh = null
	data.collision_shapes = []
	data.perch_data = {}
	var far_item: Dictionary = item.duplicate()
	far_item.erase("collision_distance_m")
	far_item.instance_as_scene = false
	far_item.cast_shadow = first_far and item.get("cast_shadow", true)
	# La banda de dibujo cambia, la de siembra no. De lo contrario el límite de LOD de los
	# claros de sendas y poblados deja pasar árboles lejanos que desaparecen al acercarse.
	var generator := _build_generator(generator_config, graph_functions, band, graph_cache)
	_apply_item_height(generator, item, shared_data)
	# La malla de cada banda se separa del SDF el doble que la anterior: la búsqueda de la
	# superficie crece igual o los árboles lejanos flotaban sobre las lomas.
	if generator.snap_to_generator_sdf_enabled:
		generator.snap_to_generator_sdf_search_distance *= float(1 << (far_band - band))
	_use_tree_lattice(generator, item, generator_config)
	# Menos árboles y más grandes, con la misma cobertura (densidad x escala²): la caja de la
	# banda llega hasta la cámara y la mayoría de sus instancias quedan colapsadas fuera de su
	# tramo, pero cuestan igual en la GPU.
	if density_factor <= 0.0:
		generator.density = 0.0
	elif density_factor < 1.0:
		# Con otra densidad la rejilla es otra: esta banda ya no repite los árboles de la anterior.
		push_warning("far_density < 1: la banda %d no repite los árboles de la anterior" % far_band)
		generator.density *= density_factor
		generator.min_scale /= sqrt(density_factor)
		generator.max_scale /= sqrt(density_factor)
	_register_multi_mesh_item(i, far_item, data, generator, far_band)


## Copia las mallas con materiales propios (fundido por distancia) y los registra para
## recibir sol, planeta y viento. Una malla repetida comparte copia.
func _tree_band_meshes(meshes: Array, fade: Dictionary, wind_speed: float) -> Array:
	var mesh_copies: Dictionary = {}
	var material_copies: Dictionary = {}
	var result: Array = []
	for mesh in meshes:
		if mesh_copies.has(mesh):
			result.append(mesh_copies[mesh])
			continue
		var copy: ArrayMesh = mesh.duplicate()
		for s in copy.get_surface_count():
			var material = copy.surface_get_material(s)
			if not (material is ShaderMaterial):
				continue
			var dup: ShaderMaterial = material_copies.get(material)
			if dup == null:
				dup = material.duplicate()
				for key in fade:
					dup.set_shader_parameter(key, fade[key])
				material_copies[material] = dup
				item_transparent_materials.append({"shader": dup, "wind_speed": wind_speed})
			copy.surface_set_material(s, dup)
		mesh_copies[mesh] = copy
		result.append(copy)
	return result


## Atlas común, material propio por banda y bioma. El recurso horneado no se modifica.
func _grass_patch_band(data: Dictionary, cfg: Dictionary, band: int, wind: float) -> Dictionary:
	var card: ArrayMesh = load(cfg.patch_mesh)
	var material: ShaderMaterial = card.surface_get_material(0).duplicate()
	var source: ShaderMaterial = data.effective_mesh.surface_get_material(0)
	for key in ["base_color", "tip_color", "ground_tint", "ground_tint_amount", "meadow_value",
			"base_occlusion", "wind_sheen", "transmission_strength"]:
		var value = source.get_shader_parameter(key)
		if value != null:
			material.set_shader_parameter(key, value)
	GrassGeometryLods.setup_meadow(material)
	var limits := _grass_band_limits(cfg, band)
	material.set_shader_parameter("fade_in_start", limits.in_start)
	material.set_shader_parameter("fade_in_end", limits.in_end)
	material.set_shader_parameter("fade_start", limits.out_start)
	material.set_shader_parameter("fade_end", limits.out_end)
	material.set_shader_parameter("patch_width", 1.0 if band == 2 else 1.55)
	item_transparent_materials.append({"shader": material, "wind_speed": wind})
	var mesh := _band_mesh(card, material)
	var result := data.duplicate()
	result.lod_meshes = [mesh, mesh, mesh, mesh]
	result.effective_mesh = null
	result.impostor_fade_end = limits.out_end
	return result


## Las bandas del instancer son cajas anidadas que llegan todas hasta la cámara: la
## banda 2 genera matas a 5 m aunque solo se vean a partir de 64 m. Cada banda recibe
## su propio material para entrar cuando sale la anterior, sin duplicar densidad, y
## los bloques más allá de su último relevo no se dibujan.
## Las bandas empiezan en la malla que corresponde al final de su entrada.
## Con distancia a la caja, las de hierba y la de arbustos de alcance largo
## retiran la geometría sobrante después del morph. En los demás casos se
## conserva una sola malla por banda para evitar cambios de bloque costosos.
func _build_grass_band(lods: Array, cfg: Dictionary, lod_index: int, wind_speed: float,
		width_growth: float) -> Dictionary:
	var material: ShaderMaterial = lods[0].surface_get_material(0).duplicate()
	var limits: Dictionary = _grass_band_limits(cfg, lod_index)
	material.set_shader_parameter("fade_in_start", limits.in_start)
	material.set_shader_parameter("fade_in_end", limits.in_end)
	material.set_shader_parameter("fade_start", limits.out_start)
	material.set_shader_parameter("fade_end", limits.out_end)
	var morph_start: Array = cfg.get("lod_morph_start_m", [])
	var morph_end: Array = cfg.get("lod_morph_end_m", [])
	var morph: bool = morph_start.size() == 3 and morph_end.size() == 3
	material.set_shader_parameter("lod_morph_enabled", morph)
	if cfg.get("single_band", false):
		material.set_shader_parameter("fade_width_only", true)
	if morph:
		material.set_shader_parameter("lod_morph_start", Vector3(morph_start[0], morph_start[1], morph_start[2]))
		material.set_shader_parameter("lod_morph_end", Vector3(morph_end[0], morph_end[1], morph_end[2]))
	if width_growth > 0.0:
		material.set_shader_parameter("lod_width_growth", width_growth)
		GrassGeometryLods.setup_meadow(material)
	# Cada material decide su suavizado de normales; no imponer el de la hierba
	# a las hojas y ramas del sotobosque. El shader conserva 0.25 por defecto.
	item_transparent_materials.append({"shader": material, "wind_speed": wind_speed})

	# Del centro del bloque a su esquina más lejana: una mata puede estar así de lejos
	# (o de cerca) de la distancia con la que el instancer elige la malla del bloque.
	var block: float = float(_instancer_block_size(lod_index))
	var reach: float = block * 0.866 + 2.0
	var hide_distance: float = limits.out_end + reach
	# Sin morph (configuración incompleta) los niveles cambian a distancias fijas.
	var lod_ends: Array = morph_end if morph else cfg.get("mesh_lod_distances_m", [24, 55, 100])
	var band_lod: int = 0
	while band_lod < 3 and float(lod_ends[band_lod]) <= limits.in_end:
		band_lod += 1
	var mesh: ArrayMesh = _band_mesh(lods[band_lod], material)
	# Con la distancia a la caja, el cambio de malla espera a que incluso
	# la mata más cercana termine el morph. Margen para el ajuste al SDF
	# y el tiempo que tarda el instancer en volver a revisar el bloque.
	var single_band := lod_index >= 2 and bool(cfg.get("single_band", false))
	if (width_growth > 0.0 or single_band) and morph and ClassDB.class_has_method(
			"VoxelInstanceLibraryMultiMeshItem", "set_mesh_lod_range_from_bounds"):
		var margin := 8.0 if single_band else 4.0 + lod_index
		var extent: float = limits.out_end + margin
		var meshes := [mesh]
		var steps := []
		for k in range(band_lod, 3):
			if float(morph_end[k]) >= limits.out_end:
				break
			steps.append((float(morph_end[k]) + margin) / extent)
			meshes.append(_band_mesh(lods[k + 1], material))
		# Cuatro ranuras obligatorias. Repetir la última malla hasta el corte.
		while steps.size() < 4:
			steps.append(1.0 - 0.001 * (3 - steps.size()))
			if meshes.size() < 4:
				meshes.append(meshes.back())
		return {"meshes": meshes, "ratios": steps, "range_from_bounds": extent}
	var view: float = _get_lod_view_distance(lod_index)
	var ratios: Array = []
	for k in 4:
		ratios.append(maxf(hide_distance / view, 0.004) - 0.001 * (3 - k))
	return {"meshes": [mesh, mesh, mesh, mesh], "ratios": ratios}


func _band_mesh(original: ArrayMesh, material: Material) -> ArrayMesh:
	var mesh: ArrayMesh = original.duplicate()
	mesh.surface_set_material(0, material)
	return mesh


## Lado de los bloques del instancer en una banda (mesh_block_size · 2^banda).
func _instancer_block_size(lod_index: int) -> int:
	return int(voxel_terrain.mesh_block_size) << lod_index


## Relevo de una banda: entra mientras sale la anterior. La banda 0 cede a la 1 en
## split_m; las demás terminan en max_distance_m o 8 m antes de su alcance. Medido con
## la cámara en distintos puntos de su bloque, la caja de la banda N cubre en todas
## direcciones al menos ese alcance (banda 1 ≥ 132 m, 2 ≥ 196 m, 3 ≥ 388 m).
func _grass_band_limits(cfg: Dictionary, lod_index: int) -> Dictionary:
	var ends: Array = []
	var widths: Array = []
	for band in lod_index + 1:
		var end: float
		var width: float = float(cfg.get("fade_width_m", 24.0))
		if band == 0:
			end = float(cfg.get("split_m", 40.0))
			width = float(cfg.get("split_fade_m", 12.0))
		elif band == 1:
			end = _get_lod_view_distance(1) - 8.0
		elif band == 2 and cfg.has("patch_split_m"):
			end = minf(float(cfg.patch_split_m), _get_lod_view_distance(band) - 8.0)
		else:
			end = minf(float(cfg.get("max_distance_m", 320.0)), _get_lod_view_distance(band) - 8.0)
		ends.append(end)
		widths.append(minf(width, end - 1.0))
	var limits := {"in_start": 0.0, "in_end": 0.0,
		"out_start": maxf(ends[lod_index] - widths[lod_index], 1.0), "out_end": ends[lod_index]}
	if lod_index > 0 and not cfg.get("single_band", false):
		limits.in_start = maxf(ends[lod_index - 1] - widths[lod_index - 1], 1.0)
		limits.in_end = ends[lod_index - 1]
	return limits


## "height_m": [min, max] fija la altura real del item en metros y sustituye la escala del
## generador. Los árboles comparten generador y sus mallas miden de 3 a 14 m: una escala
## común de 2,5 a 7,5 dejaba pinos de 90 m y olivos de 22 m, con la corteza y las hojas
## estiradas en la misma proporción.
func _apply_item_height(generator: VoxelInstanceGenerator, item: Dictionary, shared_data: Dictionary) -> void:
	var heights: Array = item.get("height_m", [])
	if heights.size() != 2:
		return
	var lm: Array = shared_data.get("lod_meshes", [])
	var mesh: Mesh = lm[0] if not lm.is_empty() else shared_data.get("effective_mesh")
	if mesh == null or mesh.get_aabb().end.y <= 0.0:
		push_warning("Vegetación: height_m sin malla con altura en " + str(item.scene))
		return
	var mesh_height: float = mesh.get_aabb().end.y
	generator.min_scale = float(heights[0]) / mesh_height
	generator.max_scale = float(heights[1]) / mesh_height


## Normaliza un entero o lista de enteros a una lista de enteros no vacía.
func _normalize_lod_indices(raw) -> Array:
	var result: Array = []
	if raw is Array:
		for v in raw:
			result.append(int(v))
	else:
		result.append(int(raw))
	if result.is_empty():
		result.append(0)
	return result

func _build_tree_packed_scene(scene_instantiated: Node, tree3d) -> Dictionary:
	var trunk: MeshInstance3D = tree3d.get_trunk_instance()
	var twig: MeshInstance3D = tree3d.get_twig_instance()

	var lod_meshes: Array = []
	var combined_mesh: ArrayMesh
	if tree3d is Tree3D:
		lod_meshes = TreeCrownShading.bake_lods(tree3d, scene_instantiated.scene_file_path.get_file().get_basename())
		combined_mesh = lod_meshes[0]
	else:
		combined_mesh = ArrayMesh.new()
		if trunk and trunk.mesh:
			combined_mesh.add_surface_from_arrays(
				Mesh.PRIMITIVE_TRIANGLES, trunk.mesh.surface_get_arrays(0))
			var trunk_mat = tree3d.get_material_trunk()
			if trunk_mat:
				combined_mesh.surface_set_material(combined_mesh.get_surface_count() - 1, trunk_mat)
		if twig and twig.mesh:
			var twig_mesh: Mesh = twig.mesh
			for i in range(twig_mesh.get_surface_count()):
				combined_mesh.add_surface_from_arrays(
					Mesh.PRIMITIVE_TRIANGLES, twig_mesh.surface_get_arrays(i))
				var dst_idx := combined_mesh.get_surface_count() - 1
				var twig_mats := _get_twig_materials_array(tree3d)
				if i < twig_mats.size() and twig_mats[i] != null:
					combined_mesh.surface_set_material(dst_idx, twig_mats[i])


	var new_root := scene_instantiated.duplicate(4) as Node3D
	var tree_mesh_child := MeshInstance3D.new()
	tree_mesh_child.name = "TreeMesh"
	tree_mesh_child.mesh = combined_mesh
	new_root.add_child(tree_mesh_child)
	tree_mesh_child.owner = new_root

	var collision_child: CollisionShape3D
	if tree3d is Tree3D and tree3d.shape in [Tree3D.SHAPE_BRANCHING, Tree3D.SHAPE_PALM]:
		# Solo el tronco, del suelo a la copa: el cilindro con la altura de toda la malla,
		# centrado en el origen, dejaba media colisión bajo tierra y cortaba el paso bajo la copa.
		# El estípite de la palmera se curva hacia arriba (hasta 2-3 m en el ápice): un cilindro
		# recto hasta el penacho quedaría en el aire; llega a media altura.
		var height: float = tree3d.get_collision_height()
		if tree3d.shape == Tree3D.SHAPE_PALM:
			height *= 0.5
		var shape := CylinderShape3D.new()
		shape.height = height
		shape.radius = tree3d.get_collision_radius()
		collision_child = CollisionShape3D.new()
		collision_child.shape = shape
		collision_child.position.y = height * 0.5
	else:
		var col_radius: float = (tree3d.get_stem_origin_radius() * 1.1) if tree3d is Bush3D else (tree3d.trunk_max_radius * 1.1)
		collision_child = _build_tree_collision(trunk, col_radius)
	new_root.add_child(collision_child)
	_set_owner_recursive(collision_child, new_root)

	# collision_shapes = lista alternada [Shape3D, Transform3D, ...]
	var collision_shapes: Array = []
	if collision_child.shape != null:
		collision_shapes = [collision_child.shape, collision_child.transform]

	var tree_scene := PackedScene.new()
	var perch_data: Dictionary = {}
	var manual: Array[Vector3] = []
	if tree3d is Tree3D:
		for marker in scene_instantiated.find_children("BirdPerch*", "Marker3D", true, false):
			var xf := (marker as Node3D).transform
			var parent := marker.get_parent()
			while parent != scene_instantiated and parent is Node3D:
				xf = (parent as Node3D).transform * xf
				parent = parent.get_parent()
			manual.append(xf.origin)
		perch_data = TreePerchBaker.bake(combined_mesh, manual)
	var err := tree_scene.pack(new_root)
	if err != OK:
		push_error("No se pudo empaquetar el árbol: %s" % err)
	new_root.queue_free()

	return {
		"scene": tree_scene,
		"mesh": combined_mesh,
		"lod_meshes": lod_meshes,
		"collision_shapes": collision_shapes,
		"perch_data": perch_data,
		"perch_points": manual,
	}


## Devuelve el array de materiales del foliage según el tipo (Tree3D/Bush3D).
func _get_twig_materials_array(tree3d) -> Array:
	if tree3d is Bush3D:
		var arr = tree3d.foliage_materials
		return arr if arr != null else []
	else:
		var arr = tree3d.twig_materials
		return arr if arr != null else []


func _build_rock_packed_scene(scene_instantiated: Node, rock_source: ProceduralRock) -> Dictionary:
	var rock: MeshInstance3D = rock_source.get_rock_instance()
	var new_root := scene_instantiated.duplicate(4) as Node3D
	var rock_child := rock.duplicate() as MeshInstance3D
	if rock_child.mesh:
		rock_child.mesh = rock_child.mesh.duplicate()
		rock_child.mesh.surface_set_material(0, rock_source.material_rock)
	new_root.add_child(rock_child)
	rock_child.owner = new_root

	var collision_child := _build_rock_collision(rock_child)
	new_root.add_child(collision_child)
	_set_owner_recursive(collision_child, new_root)

	var rock_scene := PackedScene.new()
	var err := rock_scene.pack(new_root)
	if err != OK:
		push_error("No se pudo empaquetar la roca: %s" % err)
	new_root.queue_free()

	return {
		"scene": rock_scene,
		"mesh": rock_child.mesh,
	}

func _set_owner_recursive(node: Node, new_owner: Node) -> void:
	node.owner = new_owner
	for child in node.get_children():
		_set_owner_recursive(child, new_owner)


## Microsegundos por fotograma para quitar la vegetación de los bloques de terreno descargados (solo con
## el módulo parcheado; ver _init).
const INSTANCER_EXIT_BUDGET_USEC := 1000


func _init(_voxel_terrain: VoxelLodTerrain) -> void:
	_vegetation_baker = VegetationBaker.new(self)
	voxel_terrain = _voxel_terrain
	voxel_instancer = VoxelInstancer.new()
	voxel_instancer.library = VoxelInstanceLibrary.new()
	voxel_instancer.up_mode = VoxelInstancer.UP_MODE_SPHERE
	voxel_terrain.add_child(voxel_instancer)
	# Módulo parcheado (~/godot-build, rama mejoras-landnam): quitar la vegetación de los bloques de terreno
	# que se descargan, repartido. Antes, todos en un fotograma: 4-16 ms con 100-300 bloques a la vez.
	if "block_exit_budget_microseconds" in voxel_instancer:
		voxel_instancer.set("block_exit_budget_microseconds", INSTANCER_EXIT_BUDGET_USEC)
	tree_felling = TreeFelling.new(self)
	voxel_terrain.add_child(tree_felling)
	rock_mining = RockMining.new(self)
	voxel_terrain.add_child(rock_mining)
	shader_material = ShaderMaterial.new()
	shader_material.shader = load("res://shaders/terrain/planet_biomes.gdshader")


func setup_shader_parameters() -> void:
	voxel_terrain.material = shader_material
	definition.apply_shader_parameters(shader_material)

	update_world_center()

	shader_material.set_shader_parameter("center", planet_position)
	shader_material.set_shader_parameter("radius", radius)
	# Con esto el shader estima el vóxel de cada LOD para no leer profundidad bajo tierra en laderas
	# lejanas (ver UndergroundDepth y el vertex() del shader).
	shader_material.set_shader_parameter("underground_lod_distance",
		minf(voxel_terrain.lod_distance, voxel_terrain.secondary_lod_distance))

	var means := PackedFloat32Array()
	means.resize(8)
	for i in mini(definition.textures.size(), means.size()):
		means[i] = TerrainMaterialData.mean_luma(definition.textures[i])
	shader_material.set_shader_parameter("texture_mean_luma", means)
	shader_material.set_shader_parameter("slope_mean_luma", TerrainMaterialData.mean_luma(definition.slope_texture))
	shader_material.set_shader_parameter("albedo_means_ready", true)

	# El uniform es un array fijo de MAX_TEXTURES (8): sin rellenar, las que falten valdrían 0 (negro).
	var albedo_adjust := definition.texture_albedo_adjust.duplicate()
	while albedo_adjust.size() < 8:
		albedo_adjust.append(Vector4.ONE)
	shader_material.set_shader_parameter("texture_albedo_adjust", albedo_adjust)

	shader_material.set_shader_parameter("has_water", 1 if has_water else 0)
	shader_material.set_shader_parameter("water_radius", radius - water_radius)

	climate = ClimateField.new(definition.climate_settings, radius)
	if climate.enabled:
		climate.push_shader_globals()
	shader_material.set_shader_parameter("climate_enabled", climate.enabled)
	climate.apply_regions(shader_material)
	# Índices en "textures" de la nieve que pinta el frío y del hielo glaciar de las laderas.
	var climate_terrain: Dictionary = definition.climate_settings.get("terrain", {})
	shader_material.set_shader_parameter("snow_texture_index", int(climate_terrain.get("snow_texture", 2)))
	# Cuánto sigue cada textura a la pradera con las estaciones (índice en "textures": peso).
	var meadow := PackedFloat32Array()
	meadow.resize(8)
	var meadow_cfg: Dictionary = climate_terrain.get("meadow_textures", {})
	for key in meadow_cfg:
		meadow[int(key)] = float(meadow_cfg[key])
	shader_material.set_shader_parameter("texture_meadow", meadow)
	shader_material.set_shader_parameter("glacier_texture_index", int(climate_terrain.get("glacier_texture", -1)))
	# Vista de depuración de la nieve (ver planet_biomes.gdshader). Tiene que ir antes del primer
	# mallado: los bloques ya mallados guardan su copia del material y no ven cambios posteriores.
	if OS.get_cmdline_user_args().has("--debug-snow"):
		shader_material.set_shader_parameter("debug_snow_view", 1)

	_setup_ore_shader_parameters()
	_setup_trail_shader_parameters()


## El material de las sendas en planet_biomes.gdshader: un índice de las texturas del terreno con su
## calibración ("albedo", como texture_albedo), el borde contra el suelo, hasta dónde las resuelve la
## malla y se dibujan de lejos, y cómo quedan en la nieve. Sin sendas, -1.
func _setup_trail_shader_parameters() -> void:
	var cfg := definition.trail_settings
	var index := int(cfg.get("texture_index", -1))
	if cfg.is_empty() or not bool(cfg.get("enabled", true)) or index < 0 or index >= definition.textures.size():
		shader_material.set_shader_parameter("trail_texture_index", -1)
		return
	shader_material.set_shader_parameter("trail_texture_index", index)
	shader_material.set_shader_parameter("trail_albedo_adjust", PlanetParser.parse_albedo_adjust(cfg.get("albedo", {})))
	shader_material.set_shader_parameter("trail_fade_start", float(cfg.get("fade_start", 70.0)))
	shader_material.set_shader_parameter("trail_fade_end", float(cfg.get("fade_end", 130.0)))
	shader_material.set_shader_parameter("trail_edge_blend", float(cfg.get("edge_blend", 0.7)))
	shader_material.set_shader_parameter("trail_edge_sharpness", float(cfg.get("edge_sharpness", 0.25)))
	shader_material.set_shader_parameter("trail_far_max_distance", float(cfg.get("far_distance", 1500.0)))
	shader_material.set_shader_parameter("trail_half_width", float(cfg.get("half_width", 1.2)))
	shader_material.set_shader_parameter("trail_edge_softness", float(cfg.get("edge_softness", 0.35)))
	shader_material.set_shader_parameter("trail_width_variation", float(cfg.get("width_variation", 0.3)))
	shader_material.set_shader_parameter("trail_edge_noise_period", float(cfg.get("edge_noise_period", 30.0)))
	shader_material.set_shader_parameter("trail_snow_clear", float(cfg.get("snow_clear", 0.5)))
	var tint: Array = cfg.get("snow_tint", [0.86, 0.84, 0.81])
	shader_material.set_shader_parameter("trail_snow_tint", Color(float(tint[0]), float(tint[1]), float(tint[2])))


func _setup_ore_shader_parameters() -> void:
	var ore_albedo: Array[Texture2D] = []
	var ore_normal: Array[Texture2D] = []
	var ore_roughness: Array[Texture2D] = []

	for ore in definition.ore_settings:
		var albedo := load(ore.get("texture", "")) as Texture2D
		var nrm := load(ore.get("normal_texture", "")) as Texture2D
		var rough := load(ore.get("roughness_texture", "")) as Texture2D
		if albedo and nrm and rough:
			ore_albedo.append(albedo)
			ore_normal.append(nrm)
			ore_roughness.append(rough)
		else:
			push_warning("OreSettings: missing texture for ore '%s'" % ore.get("name", "?"))

	shader_material.set_shader_parameter("ore_count", ore_albedo.size())
	if not ore_albedo.is_empty():
		shader_material.set_shader_parameter("ore_albedo_textures", ore_albedo)
		shader_material.set_shader_parameter("ore_normal_textures", ore_normal)
		shader_material.set_shader_parameter("ore_roughness_textures", ore_roughness)


func setup_voxel_generator() -> void:
	_sea_relief = null
	# El generador se prepara ENTERO antes de colgarlo del terreno. Los ríos necesitan hornear el
	# relieve del propio generador para deducir por dónde corren, y si el terreno ya estuviera
	# mallando se vería el planeta rehacerse a medias.
	#
	# La copia tiene que ser DEEP_DUPLICATE_ALL, no duplicate(true): en Godot 4.6 duplicate(true)
	# equivale a DEEP_DUPLICATE_INTERNAL y NO copia las subfunciones que vienen de otro fichero, así
	# que el grafo preparado comparte river_carve.tres con la caché del ResourceLoader. Al aplicarle
	# RiverGenerator.apply, las imágenes horneadas se escriben en el recurso de DISCO: el editor lo
	# ve sucio, lo guarda, y river_carve.tres acabó pesando 173 MB en el repositorio.
	var prepared: VoxelGenerator
	if !definition.terrain_generator_path.is_empty():
		prepared = load(definition.terrain_generator_path).duplicate_deep(Resource.DEEP_DUPLICATE_ALL)
	else:
		prepared = voxel_terrain.generator.duplicate_deep(Resource.DEEP_DUPLICATE_ALL)

	if not prepared is VoxelGeneratorGraph:
		voxel_terrain.generator = prepared
		return

	var graph_generator: VoxelGeneratorGraph = prepared

	var graph_generator_function: VoxelGraphFunction = graph_generator.get_main_function()
	var all_functions: Array = [graph_generator_function]
	_gather_subfunctions(graph_generator_function, all_functions)

	var needs_compile := false
	for fn in all_functions:
		if _apply_radius(fn, radius):
			needs_compile = true

	# Relieve horneado del terreno v2 (si el grafo lo lleva). Antes que ríos, sendas y poblados, que se
	# hornean a partir del relieve ya definitivo.
	if PlanetRelief.setup(graph_generator, radius, entity_id if entity_id != "" else "planet", climate):
		_sea_relief = PlanetRelief.last_data.relief
		needs_compile = true

	if not definition.ore_settings.is_empty():
		_apply_ore_params(all_functions, definition.ore_settings)
		needs_compile = true

	if _setup_rivers(graph_generator):
		needs_compile = true

	# Después de los ríos: las sendas se trazan sobre el relieve con los valles ya tallados.
	if _setup_trails(graph_generator):
		needs_compile = true

	# Los poblados de la caché aplanan su terreno en el grafo antes de compilar. Sin caché se trazan
	# después, sobre el suelo ya definitivo con los ríos y las sendas (_trace_settlements).
	var settlements := _load_settlements(graph_generator)
	if settlements == 1:
		needs_compile = true

	if needs_compile:
		_compile(graph_generator)

	if settlements == 0:
		_trace_settlements(graph_generator)

	# El mismo terreno sin cuevas, para medir la roca encima más allá del tope de la capa de
	# profundidad (get_rock_depth). La copia conserva las imágenes y aísla los ruidos.
	_ground_generator = WorldMapBaker._ground_only_generator(graph_generator)
	if _ground_generator == graph_generator:
		_ground_generator = null
	else:
		# Sin recorte: un vóxel suelto muy por debajo de la superficie volvería con el SDF recortado.
		_ground_generator.set_sdf_clip_threshold(1e9)

	voxel_terrain.generator = graph_generator

	if not definition.ore_settings.is_empty():
		_publish_ore_drop_table()

	_setup_river_water()
	_setup_volcanoes()


func _setup_volcanoes() -> void:
	var previous := voxel_terrain.get_node_or_null("Volcanoes")
	if previous != null:
		previous.free()
	if shader_material == null:
		return
	if climate.volcanic.is_empty():
		shader_material.set_shader_parameter("cone_fraction", 0.0)
		return
	shader_material.set_shader_parameter("cone_fraction", PlanetRelief.CONE_FRACTION)
	shader_material.set_shader_parameter("lava_channels", LavaField.texture(climate.volcanic))
	var group := Node3D.new()
	group.name = "Volcanoes"
	voxel_terrain.add_child(group)
	for i in climate.volcanic.size():
		var volcano := Volcano.new()
		volcano.name = "Volcano%d" % (i + 1)
		volcano.build(self, climate.volcanic[i], climate.vents[i])
		group.add_child(volcano)


## Lámina de agua a la altura de cada cauce.
func _setup_river_water() -> void:
	if _river_field.is_empty() or voxel_terrain == null:
		return
	# Apagada con el tallado viejo (ríos a la cota del mar, que los llena el océano).
	if not bool(definition.river_settings.get("river_water", false)):
		return
	var water := voxel_terrain.get_node_or_null("RiverWater") as RiverWater
	if water == null:
		water = RiverWater.new()
		water.name = "RiverWater"
		voxel_terrain.add_child(water)
	water.build(_river_field, radius, radius - water_radius if has_water else 0.0,
		"user://maps/%s_river_water.bin" % (entity_id if entity_id != "" else "planet"))


## Hornea (o recupera del caché) el campo de ríos y lo enchufa al grafo. Devuelve true si el grafo
## cambió y hay que recompilar.
##
## Red de cauces horneada, o {} si este planeta no tiene rios. Trae la sopa de segmentos en
## coordenadas del mapa de hidrologia y su semianchura, que es lo que consume el audio del agua.
func get_river_network() -> Dictionary:
	return _river_field


## Sendas horneadas (TrailField: sus trazos e imágenes), o {} si este planeta no tiene.
func get_trail_network() -> Dictionary:
	return _trail_field


## Los poblados (SettlementField: el plano de cada uno), o {} si este planeta no tiene.
func get_settlements() -> Dictionary:
	return _settlement_field


## Metros de roca sobre `world_pos` contra la superficie sin cuevas (ver UndergroundDepth): 0 al aire
## libre, en valles y cumbres incluidos; -1 si el terreno de ahí no está cargado a LOD 0.
func get_underground_depth(world_pos: Vector3) -> float:
	if voxel_terrain == null:
		return -1.0
	if _depth_tool == null:
		_depth_tool = voxel_terrain.get_voxel_tool()
	return UndergroundDepth.at(voxel_terrain, _depth_tool, world_pos)


## Como get_underground_depth, pero si el vóxel cargado no trae la capa (da 0) se la pide al generador
## en ese punto: lo generado y sin editar no se guarda entero en memoria, y al leerlo solo vuelve la
## forma (el SDF), sin las capas; la malla sí las lleva (por eso las cuevas se ven oscuras). Un vóxel
## del grafo cada vez: para consultas sueltas (WraithDirector), no para cada fotograma.
func get_underground_depth_generated(world_pos: Vector3) -> float:
	var depth := get_underground_depth(world_pos)
	if depth != 0.0 or voxel_terrain == null or voxel_terrain.generator == null:
		return depth
	if _depth_buffer == null:
		_depth_buffer = VoxelBuffer.new()
		_depth_buffer.set_channel_depth(VoxelBuffer.CHANNEL_INDICES, VoxelBuffer.DEPTH_16_BIT)
		_depth_buffer.set_channel_depth(VoxelBuffer.CHANNEL_WEIGHTS, VoxelBuffer.DEPTH_16_BIT)
		_depth_buffer.create(1, 1, 1)
	var origin := Vector3i(voxel_terrain.to_local(world_pos).round())
	voxel_terrain.generator.generate_block(_depth_buffer, origin, 0)
	return UndergroundDepth.decode(_depth_buffer.get_voxel(0, 0, 0, VoxelBuffer.CHANNEL_INDICES),
		_depth_buffer.get_voxel(0, 0, 0, VoxelBuffer.CHANNEL_WEIGHTS))


## Metros de roca sobre [world_pos], como get_underground_depth_generated pero sin su tope
## (UndergroundDepth.RANGE, 64 m): más abajo se le pide el SDF al generador sin cuevas, que es lo
## que mide la capa (la superficie sin cuevas y con los ríos ya tallados). Para consultas sueltas (el
## pico, CaveGuardian), no para cada fotograma. -1 si no se sabe.
func get_rock_depth(world_pos: Vector3) -> float:
	var depth := get_underground_depth_generated(world_pos)
	if depth < UndergroundDepth.RANGE * 0.85 and depth >= 0.0:
		return depth
	var deep := get_ground_sdf(world_pos)
	if is_nan(deep):
		return depth
	return maxf(0.0, -deep)


## Roca (m, SDF del terreno sin cuevas) que tiene que haber encima de un punto, y lo que la superficie
## de encima tiene que quedar sobre el mar, para que el mar no llegue ahí (is_sea_blocked).
const SEA_BLOCK_ROOF := 4.0
const SEA_BLOCK_LAND := 1.0
## Celda (m) de la caché de is_sea_blocked, y cuántas guarda antes de vaciarse.
const _SEA_BLOCK_CELL := 2.0
const _SEA_BLOCK_KEEP := 20000
var _sea_block_cache: Dictionary = {}


## Si el mar NO llega a [world_pos], esté por encima o por debajo de su nivel: dentro de la roca de tierra
## firme (una cueva, un hoyo cavado), con SEA_BLOCK_ROOF m de roca encima y la superficie de encima
## a SEA_BLOCK_LAND m o más sobre el mar. El mar es una esfera en todo el planeta: sin esto, un
## quinto de las galerías del nivel 1 y casi la mitad del nivel 2 (las de tierras bajas) se llenaban
## de agua a nado. Bajo el fondo del mar (superficie por debajo del mar) siguen inundadas. Mide con
## el terreno sin cuevas (get_ground_sdf), un vóxel del generador por celda de _SEA_BLOCK_CELL m: el
## resultado se guarda, así que se puede preguntar cada fotograma. Lo usan el nado, el oxígeno, el
## sonido y la vista bajo el agua, la lámina del mar (OceanSystem) y la IA.
func is_sea_blocked(world_pos: Vector3) -> bool:
	if not has_water or voxel_terrain == null or _ground_generator == null:
		return false
	var local := voxel_terrain.to_local(world_pos)
	var key := Vector3i((local / _SEA_BLOCK_CELL).floor())
	var known: Variant = _sea_block_cache.get(key)
	if known != null:
		return known
	var sdf := get_ground_sdf(world_pos)
	var blocked := not is_nan(sdf) and sdf <= -SEA_BLOCK_ROOF \
		and local.length() - sdf >= radius - water_radius + SEA_BLOCK_LAND
	if _sea_block_cache.size() >= _SEA_BLOCK_KEEP:
		_sea_block_cache.clear()
	_sea_block_cache[key] = blocked
	return blocked


## SDF del terreno sin cuevas en [world_pos] (m; negativo bajo la superficie), o NAN si no hay
## generador de grafo.
func get_ground_sdf(world_pos: Vector3) -> float:
	if _ground_generator == null or voxel_terrain == null:
		return NAN
	if _ground_buffer == null:
		_ground_buffer = VoxelBuffer.new()
		_ground_buffer.set_channel_depth(VoxelBuffer.CHANNEL_SDF, VoxelBuffer.DEPTH_32_BIT)
		_ground_buffer.create(1, 1, 1)
	var origin := Vector3i(voxel_terrain.to_local(world_pos).round())
	_ground_generator.generate_block(_ground_buffer, origin, 0)
	return _ground_buffer.get_voxel_f(0, 0, 0, VoxelBuffer.CHANNEL_SDF)


## SDF de lo que genera el terreno en [world_pos] (m; negativo dentro de la roca): con las cuevas y los
## techos que les ponen los poblados y las sendas, sin lo cavado ni lo construido. NAN sin generador. Un
## vóxel del generador entero: para consultas sueltas (CaveMouthGoblins mira si una boca está abierta).
func get_generated_sdf(world_pos: Vector3) -> float:
	if voxel_terrain == null or voxel_terrain.generator == null:
		return NAN
	if _generated_buffer == null:
		_generated_buffer = VoxelBuffer.new()
		_generated_buffer.set_channel_depth(VoxelBuffer.CHANNEL_SDF, VoxelBuffer.DEPTH_32_BIT)
		_generated_buffer.create(1, 1, 1)
	var origin := Vector3i(voxel_terrain.to_local(world_pos).round())
	voxel_terrain.generator.generate_block(_generated_buffer, origin, 0)
	return _generated_buffer.get_voxel_f(0, 0, 0, VoxelBuffer.CHANNEL_SDF)


## La copia sin cuevas ya sale compilada. Si no había cuevas, el grafo original todavía
## tiene cambios pendientes (relieve, ríos) y aún no está conectado al terreno.
func _bake_source(generator: VoxelGeneratorGraph) -> VoxelGeneratorGraph:
	var source: VoxelGeneratorGraph = WorldMapBaker._ground_only_generator(generator)
	if source == generator:
		_compile(source)
	return source


## El horneado necesita el relieve del propio generador, así que se hace sobre una copia limpia: la
## que se hornea lleva las imágenes neutras y no talla nada, que es justo el terreno "sin ríos" del
## que hay que deducir por dónde corre el agua.
func _setup_rivers(graph_generator: VoxelGeneratorGraph) -> bool:
	if definition.river_settings.is_empty() or not bool(definition.river_settings.get("enabled", true)):
		return false
	if not has_water:
		push_warning("Planet: los ríos necesitan mar como nivel base; se quedan sin generar.")
		return false

	var height_range := float(definition.river_settings.get("height_range", 2000.0))
	var sea_level_radius := radius - water_radius
	var key := _river_cache_key(height_range)
	var path := "user://maps/%s_rivers.bin" % (entity_id if entity_id != "" else "planet")

	var field := RiverField.load_from(path, key)
	if field.is_empty():
		var started := Time.get_ticks_msec()
		# Sin cuevas, como el mapa del mundo: horneado a radio R, bajo las montañas el SDF
		# de los túneles sustituía a la altura del terreno y los cauces salían a cientos de metros por
		# debajo (luego el tallado abría un tajo hasta ellos).
		var source := _bake_source(graph_generator)
		field = RiverGenerator.build_field(source, radius, sea_level_radius, height_range,
			definition.river_settings)
		if field.is_empty():
			push_warning("Planet: no salió ningún cauce; el terreno se queda sin ríos.")
			return false
		RiverField.save_to(field, path, key)
		print("[rivers] %d tramos horneados en %.1f s"
			% [int(field.get("segments", 0)), (Time.get_ticks_msec() - started) / 1000.0])

	# También en una carga de caché. La altura del agua es relativa al radio de referencia.
	if definition.river_settings.get("water_levels", false):
		field.sea_radius = sea_level_radius
	elif definition.river_settings.get("coastal_profile", false):
		field.sea_height = sea_level_radius - radius
	RiverField.index_channels(field)
	field.cache_key = key
	_river_field = field
	return RiverGenerator.apply(graph_generator, field)


## Hornea (o recupera del caché) el campo de sendas y lo enchufa al grafo. Devuelve true si el grafo
## cambió y hay que recompilar. Se hornea sobre una copia con los ríos ya tallados (las sendas los
## cruzan por vados) y sin cuevas, como los ríos.
func _setup_trails(graph_generator: VoxelGeneratorGraph) -> bool:
	var cfg := definition.trail_settings
	if cfg.is_empty() or not bool(cfg.get("enabled", true)):
		return false
	var height_range := float(cfg.get("height_range", definition.river_settings.get("height_range", 2000.0)))
	var sea_height := -water_radius if has_water else -height_range
	var key := _trail_cache_key(height_range)
	var path := "user://maps/%s_trails.bin" % (entity_id if entity_id != "" else "planet")
	var field := TrailField.load_from(path, key)
	if field.is_empty():
		var started := Time.get_ticks_msec()
		# Sin cuevas, como los ríos: con los túneles el relieve de las montañas salía
		# hundido y las sendas lo seguían.
		var source := _bake_source(graph_generator)
		field = TrailGenerator.build_field(source, radius, sea_height, height_range, _river_field, cfg)
		if field.is_empty():
			push_warning("Planet: no salió ninguna senda.")
			return false
		TrailField.save_to(field, path, key)
		var stats: Dictionary = field.get("stats", {})
		print("[trails] %d sendas (%d ramales, %d cruces), %.0f km, %d trozos en %d capas (%d sin capa libre) en %.1f s" % [
			int(stats.get("strokes", 0)), int(stats.get("spurs", 0)), int(stats.get("junctions", 0)),
			float(stats.get("km", 0.0)), int(field.pieces),
			int(field.layers), int(field.unresolved), (Time.get_ticks_msec() - started) / 1000.0])
	_trail_field = field
	_setup_trail_far_images(field)
	return TrailGenerator.apply(graph_generator, field, "terrain", cfg)


## Las sendas de lejos de planet_biomes.gdshader (trail_far.gdshaderinc): el juego de imágenes de los
## árboles del campo, subido como un Texture2DArray (U, V y D de cada capa seguidas; ~48 MB de
## vídeo), con lo que hace falta para leerlo. Antes de mallar: el material se copia por bloque.
func _setup_trail_far_images(field: Dictionary) -> void:
	if shader_material == null or int(shader_material.get_shader_parameter("trail_texture_index")) < 0:
		return
	var group: Dictionary = field.trees
	var images: Array[Image] = []
	for layer: Dictionary in group.images:
		for c in ["u", "v", "d"]:
			images.append(layer[c])
	var array := Texture2DArray.new()
	if images.is_empty() or array.create_from_images(images) != OK:
		push_warning("[trails] no se pudieron subir las imágenes: sin sendas de lejos.")
		shader_material.set_shader_parameter("trail_far_layers", 0)
		return
	shader_material.set_shader_parameter("trail_far_images", array)
	shader_material.set_shader_parameter("trail_far_layers", (group.images as Array).size())
	shader_material.set_shader_parameter("trail_far_size", Vector2(images[0].get_size()))
	shader_material.set_shader_parameter("trail_far_params",
		Vector4(float(group.rb), float(group.dmax), float(group.g0), float(group.g1)))


func _compile(graph_generator: VoxelGeneratorGraph) -> void:
	var compile_result = graph_generator.compile()
	if compile_result is Dictionary and not compile_result.get("success", true):
		push_error("Planet: VoxelGraph compile falló: %s (nodo %s)" % [
			compile_result.get("message", ""), compile_result.get("node_id", -1)])


## Los poblados de la caché, con su aplanado metido en el grafo de [generator] (aún sin compilar).
## -1 si este planeta no tiene, 0 si no están en la caché (hay que trazarlos: _trace_settlements) y 1
## si se cargaron (y el grafo cambió).
func _load_settlements(generator: VoxelGeneratorGraph) -> int:
	var cfg := SettlementField.settings(definition.settlement_settings)
	if definition.settlement_settings.is_empty() or not bool(cfg.enabled) or _trail_field.is_empty():
		return -1
	if SettlementField.load_templates().is_empty():
		return -1
	var field := SettlementField.load_from(_settlements_path(), _settlements_key())
	if field.is_empty():
		return 0
	_use_settlements(field, cfg)
	_apply_flatten(generator, field)
	return 1


## Traza los poblados de las puntas de las sendas con el suelo de [generator] (ya compilado), aplana su
## terreno en el grafo (recompilándolo) y los vuelve a trazar sobre él para que las casas se asienten
## en el suelo aplanado; los guarda en la caché.
func _trace_settlements(generator: VoxelGeneratorGraph) -> void:
	var cfg := SettlementField.settings(definition.settlement_settings)
	var templates := SettlementField.load_templates()
	var started := Time.get_ticks_msec()
	var sea_radius := radius - water_radius if has_water else radius - 4096.0
	# Con el aplanado en el grafo se traza dos veces (ver SettlementField.replan): los campos de labor, que
	# leen mucho suelo, solo en la segunda.
	var two_passes := SettlementFlatten.present(generator)
	var field := SettlementField.build(generator, _trail_field, radius, sea_radius, templates, cfg, _river_field,
		climate.volcanic, not two_passes)
	var flat := _apply_flatten(generator, field)
	if flat:
		_compile(generator)
	if flat or two_passes:
		field = SettlementField.replan(field, generator, _trail_field, sea_radius, templates, cfg)
	SettlementField.save_to(field, _settlements_path(), _settlements_key())
	var stats: Dictionary = field.stats
	print("[settlements] %d poblados con %d construcciones (de %d puntas sueltas y %d sitios junto a la senda: %d sorteados, %d con llano, %d separados), %d aplanados, en %.1f s" % [
		int(stats.villages), int(stats.buildings), int(stats.ends), int(stats.roadside), int(stats.rolled),
		int(stats.usable), int(stats.picked), (field.get("flats", []) as Array).size(),
		(Time.get_ticks_msec() - started) / 1000.0])
	_use_settlements(field, cfg)


func _use_settlements(field: Dictionary, cfg: Dictionary) -> void:
	if (field.villages as Array).is_empty():
		return
	field.clear = SettlementField.clearance_image(field, float(cfg.clear_margin))
	if float(cfg.villager_distance) > 0.0:
		field.navs = _settlement_navs(field)
	_settlement_field = field


## Los planos de paso de los poblados de [field] (SettlementNav), de su caché o hechos ahora. Van aparte de
## los poblados: así se pueden rehacer sin trazarlos otra vez.
func _settlement_navs(field: Dictionary) -> Array:
	var path := _settlements_path().replace("_settlements.bin", "_settlement_navs.bin")
	var key := "%s|nav%d" % [_settlements_key(), SettlementNav.VERSION]
	var navs := SettlementNav.load_from(path, key)
	if navs.size() == (field.villages as Array).size():
		return navs
	var started := Time.get_ticks_msec()
	var prefabs := {}
	for t in SettlementField.load_templates():
		for p: SettlementPrefab in t.all_prefabs():
			if p != null:
				prefabs[p.id] = p
	navs = SettlementNav.build_all(field, prefabs)
	SettlementNav.save_to(navs, path, key)
	print("[settlements] planos de paso de %d poblados en %.1f s" % [navs.size(), (Time.get_ticks_msec() - started) / 1000.0])
	return navs


## Mete en el grafo de [generator] el aplanado de los poblados de [field] (SettlementFlatten). true si
## el grafo lo lleva y algún poblado aplana (hay que compilar).
func _apply_flatten(generator: VoxelGeneratorGraph, field: Dictionary) -> bool:
	var imgs := SettlementFlatten.images(field)
	if imgs.is_empty():
		return false
	_flatten_images = imgs
	return SettlementFlatten.apply(generator, imgs, radius)


func _settlements_path() -> String:
	return "user://maps/%s_settlements.bin" % (entity_id if entity_id != "" else "planet")


func _settlements_key() -> String:
	var height_range := float(definition.trail_settings.get("height_range",
		definition.river_settings.get("height_range", 2000.0)))
	return "|".join(PackedStringArray([
		"v%d" % SettlementField.FILE_VERSION,
		_trail_cache_key(height_range),
		JSON.stringify(definition.settlement_settings),
		SettlementField.signature(SettlementField.load_templates()),
	])).sha256_text()


## Como _river_cache_key: la huella del generador y la configuración de los ríos y de las sendas
## (sin lo que solo toca el grafo o el shader).
func _trail_cache_key(height_range: float) -> String:
	var parts := PackedStringArray([
		"v%d" % TrailField.FILE_VERSION,
		"rivers%d" % RiverField.FILE_VERSION,
		"r%.3f" % radius,
		"w%.3f" % water_radius,
		"h%.3f" % height_range,
		JSON.stringify(TrailGenerator.field_settings(definition.trail_settings)),
		JSON.stringify(definition.river_settings),
		relief_fingerprint(),
	])
	return "|".join(parts).sha256_text()


## Copia del grafo de densidad con las manchas de "noise" multiplicadas a su salida, para los
## generadores con threshold (ver _build_generator). Reproduce la regla que aplica el módulo al
## ruido cuando no hay grafo, medida contando instancias: cada punto se queda con probabilidad
## clamp((ruido + threshold) / falloff, 0, 1)², o si ruido + threshold > 0 cuando falloff es 0.
## El azar por punto sale de un hash de la posición. Se pierde "on_scale": el grafo solo filtra.
static func _with_patch_noise(source: VoxelGraphFunction, noise_config: Dictionary) -> VoxelGraphFunction:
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

	# Mismo ruido que el FastNoiseLite de _build_generator (OpenSimplex2S, FBm, lacunarity 2, gain 0.5).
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
	var patch := _graph_op(graph, VoxelGraphFunction.NODE_ADD, noise_node, float(noise_config.get("threshold", 0.0)))

	var falloff := float(noise_config.get("falloff", 0.0))
	if falloff > 0.0:
		var ramp := _graph_op(graph, VoxelGraphFunction.NODE_MULTIPLY, patch, 1.0 / falloff)
		ramp = _graph_op(graph, VoxelGraphFunction.NODE_MIN, _graph_op(graph, VoxelGraphFunction.NODE_MAX, ramp, 0.0), 1.0)
		var chance := _graph_op(graph, VoxelGraphFunction.NODE_MULTIPLY, ramp, ramp)
		# fract(sin(x·12.9898 + y·78.233 + z·37.719) · 43758.5453), en [0, 1).
		var h := _graph_op(graph, VoxelGraphFunction.NODE_ADD,
			_graph_op(graph, VoxelGraphFunction.NODE_MULTIPLY, x, 12.9898),
			_graph_op(graph, VoxelGraphFunction.NODE_MULTIPLY, y, 78.233))
		h = _graph_op(graph, VoxelGraphFunction.NODE_ADD, h, _graph_op(graph, VoxelGraphFunction.NODE_MULTIPLY, z, 37.719))
		h = _graph_op(graph, VoxelGraphFunction.NODE_MULTIPLY, _graph_op(graph, VoxelGraphFunction.NODE_SIN, h), 43758.5453)
		var dice := _graph_op(graph, VoxelGraphFunction.NODE_SUBTRACT, h, _graph_op(graph, VoxelGraphFunction.NODE_FLOOR, h))
		patch = _graph_op(graph, VoxelGraphFunction.NODE_SUBTRACT, chance, dice)

	# La máscara nunca es negativa: el signo del producto es el de la mancha y fuera del bioma da 0.
	var result := _graph_op(graph, VoxelGraphFunction.NODE_MULTIPLY, mask.src_node_id, patch,
		mask.src_port_index)
	graph.add_connection(result, 0, output, 0)
	return graph


## [graph] con su salida por √[chance] (ver "chance" en _build_generator).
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
			var scaled := _graph_op(graph, VoxelGraphFunction.NODE_MULTIPLY, c.src_node_id,
				sqrt(clampf(chance, 0.0, 1.0)), c.src_port_index)
			graph.add_connection(scaled, 0, output, 0)
			return graph
	push_error("Vegetación: el grafo de densidad no tiene salida; chance sin aplicar.")
	return source


## Nodo conectado a `a` por su primera entrada; `b` (segunda entrada) es un id de nodo si es int,
## una constante si es float y nada en los nodos de una entrada (Sin, Floor).
static func _graph_op(graph: VoxelGraphFunction, type: int, a: int, b = null, a_port: int = 0) -> int:
	var node := graph.create_node(type, Vector2())
	graph.add_connection(a, a_port, node, 0)
	if b is int:
		graph.add_connection(b, 0, node, 1)
	elif b != null:
		graph.set_node_default_input(node, 1, float(b))
	return node


## Carga un grafo de densidad de vegetación con el campo de ríos ya metido. Se duplica porque
## varios generadores comparten el mismo recurso y aquí se le escriben parámetros: sin duplicar, el
## parcheo se propagaría al recurso cacheado por el ResourceLoader.
##
## Una copia por compilación. Asignar otra vez el mismo recurso a noise_graph recompila y espera
## a los hilos que ya lo usan. Los árboles reutilizan el programa con set_precompiled_noise_graph.
##
## Aplicar también el aplanado de los poblados a los grafos que reconstruyen la superficie.
## Las setas y el musgo de cueva leen la profundidad directamente de la malla.
func _load_vegetation_graph(path: String) -> VoxelGraphFunction:
	var graph: VoxelGraphFunction = load(path)
	if graph == null:
		return graph
	var copy: VoxelGraphFunction = null
	if not _river_field.is_empty():
		copy = graph.duplicate_deep(Resource.DEEP_DUPLICATE_ALL)
		if not RiverGenerator.apply(copy, _vegetation_river_field()):
			copy = null
	# Los grafos v2 reconstruyen el terreno con el relieve horneado: sin sus imágenes quedaría una
	# esfera lisa y la compuerta de superficie descartaría plantas donde no toca.
	if not PlanetRelief.last_data.is_empty() \
			and PlanetRelief._owner(PlanetRelief._functions_of(graph), PlanetRelief.RELIEF_NODE) != null:
		if copy == null:
			copy = graph.duplicate_deep(Resource.DEEP_DUPLICATE_ALL)
		PlanetRelief.apply(PlanetRelief._functions_of(copy), PlanetRelief.last_data, radius)
	if not _flatten_images.is_empty() and SettlementFlatten.present(graph):
		if copy == null:
			copy = graph.duplicate_deep(Resource.DEEP_DUPLICATE_ALL)
		SettlementFlatten.apply(copy, _flatten_images, radius)
	return copy if copy != null else graph


## El campo de ríos con la imagen de distancias reducida, para los grafos de vegetación. El módulo
## procesa la imagen entera cada vez que se asigna el grafo a un generador (~0.44 s a 16384x8192,
## ~0.03 s a 4096x2048) y hay unos 60 generadores. La vegetación solo reconstruye la ladera del valle
## para sus compuertas de profundidad, y el tallado del terreno usa la resolución fina.
func _vegetation_river_field() -> Dictionary:
	if _vegetation_field.is_empty():
		_vegetation_field = _river_field.duplicate()
		var width := int(definition.river_settings.get("vegetation_dist_width", 4096))
		var dist: Image = _river_field.dist
		if width > 0 and width < dist.get_width():
			var small: Image = dist.duplicate()
			small.resize(width, width * dist.get_height() / dist.get_width(), Image.INTERPOLATE_BILINEAR)
			_vegetation_field.dist = small
		var bed: Image = _river_field.bed
		if width > 0 and width < bed.get_width():
			var levels: Image = bed.duplicate()
			levels.resize(width, width * bed.get_height() / bed.get_width(), Image.INTERPOLATE_BILINEAR)
			_vegetation_field.bed = levels
	return _vegetation_field


## Identifica la configuración con la que se horneó el campo. Incluye la huella del generador, así
## que tocar el grafo del terreno invalida el caché de los ríos por su cuenta.
func _river_cache_key(height_range: float) -> String:
	var parts := PackedStringArray([
		"v%d" % RiverField.FILE_VERSION,
		"r%.3f" % radius,
		"w%.3f" % water_radius,
		"h%.3f" % height_range,
		JSON.stringify(definition.river_settings),
		relief_fingerprint(),
	])
	return "|".join(parts).sha256_text()


func relief_fingerprint() -> String:
	var key := PlanetRelief.resource_fingerprint(definition.terrain_generator_path)
	if not climate.volcanic.is_empty():
		key += "|cones-v3|" + JSON.stringify(definition.climate_settings.regions.volcanic)
	return key

## Empuja los parámetros de ore del JSON a los nodos nombrados del VoxelGraph (earth_ore_field.tres lo
## genera tools/terrain/build_ore_field.py desde el mismo JSON; ver docs/terrain_materials.md#menas).
## Las vetas de un "spot_group" comparten manchas y profundidad (las pone la primera del grupo) y se
## reparten las alturas en franjas seguidas.
func _apply_ore_params(functions: Array, ores: Array) -> void:
	var groups := {}
	for ore in ores:
		if ore.has("spot_group"):
			var key := String(ore.spot_group)
			if not groups.has(key):
				groups[key] = []
			groups[key].append(ore)
			continue
		var type_id := int(ore.get("type_id", 1))
		_push_ore_spots(functions, "ore_spots_%d" % type_id, ore)
		if ore.has("depth_min"):
			_apply_cave_ore_band(functions, type_id, ore)
			continue
		_push_ore_depth(functions, "ore_depth_%d" % type_id, ore)
		if ore.has("min_height") or ore.has("max_height"):
			var soft: float = maxf(float(ore.get("height_softness", 20.0)), 0.001)
			var low: float = radius + float(ore.get("min_height", -1.0e6))
			var high: float = radius + float(ore.get("max_height", 1.0e6))
			_set_smoothstep(functions, "ore_alt_lo_%d" % type_id, low - soft, low)
			_set_smoothstep(functions, "ore_alt_hi_%d" % type_id, high + soft, high)
	for key: String in groups:
		var members: Array = groups[key]
		var first: Dictionary = members[0]
		_push_ore_spots(functions, "ore_spots_%s" % key, first)
		_push_ore_depth(functions, "ore_depth_%s" % key, first)
		var ordered := members.duplicate()
		ordered.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			return float(a.get("min_height", 0.0)) < float(b.get("min_height", 0.0)))
		var edges: Array[float] = []
		for ore: Dictionary in ordered:
			edges.append(float(ore.get("min_height", 0.0)))
		edges.append(float(ordered.back().get("max_height", 4000.0)))
		var soft: float = maxf(float(first.get("height_softness", 12.0)), 0.001)
		for k in edges.size():
			_set_smoothstep(functions, "ore_step_%s_%d" % [key, k], radius + edges[k] - soft * 0.5,
				radius + edges[k] + soft * 0.5)


func _push_ore_spots(functions: Array, spots_name: String, ore: Dictionary) -> void:
	var spots_fn := _find_owner(functions, spots_name)
	if spots_fn == null:
		push_warning("Planet: no se encontró el nodo Spots3D '%s' en ninguna función." % spots_name)
		return
	var spots := spots_fn.find_node_by_name(spots_name)
	_push_param(spots_fn, spots, VoxelGraphFunction.NODE_SPOTS_3D, "seed", int(ore.get("noise_seed", 0)))
	_push_param(spots_fn, spots, VoxelGraphFunction.NODE_SPOTS_3D, "cell_size", float(ore.get("cell_size", 40.0)))
	_push_param(spots_fn, spots, VoxelGraphFunction.NODE_SPOTS_3D, "spot_radius", float(ore.get("spot_radius", 12.0)))
	_push_param(spots_fn, spots, VoxelGraphFunction.NODE_SPOTS_3D, "jitter", float(ore.get("jitter", 0.9)))


## La profundidad bajo la superficie hasta la que llega la veta (el Divide del gate).
func _push_ore_depth(functions: Array, depth_name: String, ore: Dictionary) -> void:
	var depth_fn := _find_owner(functions, depth_name)
	if depth_fn == null:
		push_warning("Planet: no se encontró el nodo Divide '%s' del gate de profundidad." % depth_name)
		return
	var depth_node := depth_fn.find_node_by_name(depth_name)
	var depth: float = maxf(float(ore.get("surface_depth", 10.0)), 0.001)
	_push_param(depth_fn, depth_node, VoxelGraphFunction.NODE_DIVIDE, "b", depth)

## Empuja los params de un ore de cueva: banda de profundidad radial + gate de proximidad a la cueva.
func _apply_cave_ore_band(functions: Array, type_id: int, ore: Dictionary) -> void:
	var depth_min: float = maxf(float(ore.get("depth_min", 10.0)), 0.0)
	var depth_max: float = maxf(float(ore.get("depth_max", 60.0)), depth_min + 0.001)
	var soft: float = maxf(float(ore.get("band_softness", 10.0)), 0.001)
	var alt_high: float = radius - depth_min
	var alt_low: float = radius - depth_max

	_set_smoothstep(functions, "ore_band_lo_%d" % type_id, alt_low, alt_low + soft)
	_set_smoothstep(functions, "ore_band_hi_%d" % type_id, alt_high + soft, alt_high)

	var shell: float = maxf(float(ore.get("cave_shell", 12.0)), 0.001)
	_set_smoothstep(functions, "cave_gate_%d" % type_id, -shell, 0.0)

## Localiza un nodo por nombre en cualquier (sub)función y le fija ese ajuste, sea un input por
## defecto o un param del nodo. Devuelve false si el nodo no está en ninguna.
func _set_graph_value(functions: Array, node_name: String, setting: String, value) -> bool:
	var fn := _find_owner(functions, node_name)
	if fn == null:
		push_warning("Planet: no se encontró el nodo '%s' del grafo." % node_name)
		return false
	var node_id := fn.find_node_by_name(node_name)
	_push_param(fn, node_id, fn.get_node_type_id(node_id), setting, value)
	return true


## [graph] con su banda de roca encima (cave_depth_lo/hi) en [band].min..max m, con [band].soft de borde.
## El SDF del relieve es negativo bajo la superficie: las aristas van con el signo cambiado.
func _with_cave_depth(graph: VoxelGraphFunction, band: Dictionary) -> VoxelGraphFunction:
	if graph.resource_path != "":
		graph = graph.duplicate_deep(Resource.DEEP_DUPLICATE_ALL)
	var functions: Array = [graph]
	_gather_subfunctions(graph, functions)
	var soft := maxf(float(band.get("soft", 1.5)), 0.01)
	var low := float(band.get("min", 10.0))
	var high := float(band.get("max", 1000.0))
	_set_smoothstep(functions, "cave_depth_lo", -(low - soft), -(low + soft))
	_set_smoothstep(functions, "cave_depth_hi", -(high + soft), -(high - soft))
	return graph


## Localiza un Smoothstep por nombre en cualquier (sub)función y le fija edge0/edge1.
func _set_smoothstep(functions: Array, node_name: String, edge0: float, edge1: float) -> void:
	var fn := _find_owner(functions, node_name)
	if fn == null:
		push_warning("Planet: no se encontró el Smoothstep '%s'." % node_name)
		return
	var node_id := fn.find_node_by_name(node_name)
	var tid := fn.get_node_type_id(node_id)
	_push_param(fn, node_id, tid, "edge0", edge0)
	_push_param(fn, node_id, tid, "edge1", edge1)

## Recorre la función principal y todas las sub-funciones (nodos Function) recursivamente.
func _gather_subfunctions(fn: VoxelGraphFunction, acc: Array) -> void:
	for node_id in fn.get_node_ids():
		var info = fn.get_node_type_info(fn.get_node_type_id(node_id))
		if not (info is Dictionary and info.get("name", "") == "Function"):
			continue
		var sub = fn.get_node_param(node_id, 0)
		if sub is VoxelGraphFunction and not acc.has(sub):
			acc.append(sub)
			_gather_subfunctions(sub, acc)

## Devuelve la (sub)función que contiene un nodo con ese nombre, o null.
func _find_owner(functions: Array, node_name: String) -> VoxelGraphFunction:
	for fn in functions:
		if fn.find_node_by_name(node_name) > 0:
			return fn
	return null

## Parchea el 'radius' del SdfSphere donde esté; devuelve true si parcheó algo.
func _apply_radius(fn: VoxelGraphFunction, radius_value: float) -> bool:
	var patched := false
	for node_id in fn.get_node_ids():
		if fn.get_node_type_id(node_id) == VoxelGraphFunction.NODE_SDF_SPHERE:
			fn.set_node_default_input_by_name(node_id, "radius", radius_value)
			patched = true
	return patched

func _push_param(fn: VoxelGraphFunction, node_id: int, type_id: int, setting: String, value) -> void:
	var info = fn.get_node_type_info(type_id)
	var in_idx := _input_index(info, setting)
	if in_idx >= 0:
		if fn.has_method("set_node_default_input"):
			fn.set_node_default_input(node_id, in_idx, value)
		else:
			push_warning("Planet: '%s' es input (idx %d) pero set_node_default_input no existe; ponlo a mano en el editor." % [setting, in_idx])
	else:
		fn.set_node_param_by_name(node_id, setting, value)

func _input_index(info, setting: String) -> int:
	if info is Dictionary and info.has("inputs"):
		var i := 0
		for desc in info["inputs"]:
			if _desc_name(desc) == setting:
				return i
			i += 1
	return -1

func _desc_name(desc) -> String:
	if desc is Dictionary:
		if desc.has("name") and desc["name"] is String:
			return desc["name"]
		for k in desc:
			if desc[k] is String:
				return desc[k]
	return ""

func _publish_ore_drop_table() -> void:
	var table := {}
	for ore in definition.ore_settings:
		var tid := int(ore.get("type_id", 0))
		if tid <= 0:
			continue
		table[tid] = {
			"item_id": StringName(ore.get("drop_item", "stone_01")),
			"min_count": int(ore.get("drop_count_min", 1)),
			"max_count": int(ore.get("drop_count_max", 1)),
			# Nivel de pico que pide (ItemData.mining_power): con menos, la veta solo da piedra.
			"tier": int(ore.get("pick_tier", 1)),
		}
	voxel_terrain.set_meta("ore_drops", table)

func update_world_center() -> void:
	planet_position = voxel_terrain.get_parent().position

func _update_planet() -> void:
	var sun_changed := not _material_uniforms_initialized or sun_dir != _last_material_sun
	var position_changed := not _material_uniforms_initialized or planet_position != _last_material_position
	var wind_changed := not _material_uniforms_initialized or wind_direction != _last_material_wind
	# El sol se mueve en cada frame, y solo lo leen los shaders antiguos (_sun_materials). La lista
	# entera se recorre si cambia algo más o la propia lista, y cada MATERIAL_SWEEP_FRAMES por los
	# materiales sustituidos dentro de su entrada (desde el inspector).
	_frames_to_sweep -= 1
	var sweep := not _material_uniforms_initialized or position_changed or wind_changed \
		or item_transparent_materials.size() != _last_material_count or _frames_to_sweep <= 0
	if sweep:
		_frames_to_sweep = MATERIAL_SWEEP_FRAMES
		_sun_materials.clear()
		for mat_struct in item_transparent_materials:
			var mat = mat_struct.shader as ShaderMaterial
			# Los materiales que se añaden o reemplazan reciben todo en su primer barrido.
			var fresh: bool = mat_struct.get("_updated_material") != mat or mat_struct.get("_updated_shader") != mat.shader
			var uses_sun := _shader_uses_sun_parameter(mat.shader)
			if uses_sun:
				_sun_materials.append(mat)
			if (fresh or sun_changed) and uses_sun:
				mat.set_shader_parameter("light_direction", sun_dir)
			if fresh or position_changed:
				mat.set_shader_parameter("planet_position", planet_position)
			if fresh or wind_changed:
				mat.set_shader_parameter("wind_direction", wind_direction)
			var speed: float = mat_struct.wind_speed
			if fresh or speed != mat_struct.get("_updated_wind_speed"):
				mat.set_shader_parameter("wind_speed", speed)
				mat_struct["_updated_wind_speed"] = speed
			if fresh:
				mat_struct["_updated_material"] = mat
				mat_struct["_updated_shader"] = mat.shader
	elif sun_changed:
		for mat in _sun_materials:
			mat.set_shader_parameter("light_direction", sun_dir)
	_advance_wind_clock()
	_offer_ground_frame()
	_last_material_count = item_transparent_materials.size()
	var external_changed := external_planet_materials.size() != _last_external_material_count
	if sun_changed or position_changed or external_changed:
		for mat in external_planet_materials:
			if (sun_changed or external_changed) and _shader_uses_sun_parameter(mat.shader):
				mat.set_shader_parameter("light_direction", sun_dir)
			if position_changed or external_changed:
				mat.set_shader_parameter("planet_position", planet_position)
	_last_material_sun = sun_dir
	_last_material_position = planet_position
	_last_material_wind = wind_direction
	_last_external_material_count = external_planet_materials.size()
	_material_uniforms_initialized = true


## Ofrece la vertical de la cámara al marco de la proyección cenital del suelo (GroundFrame), que es
## global: de varios planetas manda el que tiene la cámara más cerca de su superficie.
func _offer_ground_frame() -> void:
	if voxel_terrain == null or not voxel_terrain.is_inside_tree():
		return
	var camera := voxel_terrain.get_viewport().get_camera_3d()
	if camera == null and Engine.is_editor_hint() and Engine.has_singleton(&"EditorInterface"):
		camera = Engine.get_singleton(&"EditorInterface").get_editor_viewport_3d(0).get_camera_3d()
	if camera == null:
		return
	var rel: Vector3 = camera.global_position - voxel_terrain.get_parent().global_position
	var dist := rel.length()
	if dist > 1.0:
		GroundFrame.offer(rel / dist, dist - radius)


## El campo viaja algo más despacio que el aire. Acumular distancias permite
## cambiar de rumbo sin girar de golpe las ráfagas que ya cruzan la pradera.
func _move_grass_wind(dt: float, up: Vector3) -> void:
	var velocity := WindField.velocity(wind_direction, wind_speed_mps, weather_wind_speed_multiplier, up)
	# El frente de flexión se aproxima a 7 m/s incluso en un temporal.
	var speed_factor := 0.55 / sqrt(1.0 + velocity.length_squared() / 162.0)
	_grass_wind_offset = (_grass_wind_offset + velocity * (speed_factor * dt)).posmod(GRASS_WIND_PERIOD)


## Segmento desde los pies hasta su posición filtrada, relativo al planeta.
## Al detenerse el jugador la estela se recoge sola. No se guardan pisadas.
func update_grass_contact(dt: float, foot: Vector3) -> void:
	if _grass_lod_cache.is_empty():
		return
	if not foot.is_finite():
		_grass_trail_end = Vector3.INF
		RenderingServer.global_shader_parameter_set(&"grass_trail", Vector4.ZERO)
		return
	if _grass_trail_end.distance_squared_to(foot) > 25.0:
		_grass_trail_end = foot
	var trail := ((_grass_trail_end - foot) * exp(-3.2 * dt)).limit_length(2.2)
	_grass_trail_end = foot + trail
	RenderingServer.global_shader_parameter_set(&"grass_foot", foot)
	RenderingServer.global_shader_parameter_set(&"grass_trail",
		Vector4(trail.x, trail.y, trail.z, 1.0 / maxf(trail.length_squared(), 0.01)))


## Un envío global por fotograma. El sotobosque y los cultivos conservan wind_clock.
func _advance_wind_clock() -> void:
	# La Luna también se actualiza cada fotograma. No debe pisar el viento de la Tierra.
	if _grass_lod_cache.is_empty():
		return
	var now := Time.get_ticks_usec()
	if _wind_clock_usec > 0:
		var dt := minf(float(now - _wind_clock_usec) / 1000000.0, 0.25)
		_wind_clock = fmod(_wind_clock + dt * weather_wind_multiplier, WIND_CLOCK_WRAP)
		var camera := voxel_terrain.get_viewport().get_camera_3d() if voxel_terrain.is_inside_tree() else null
		if camera != null:
			_move_grass_wind(dt, camera.global_position - planet_position)
	_wind_clock_usec = now
	RenderingServer.global_shader_parameter_set(&"grass_wind_offset", _grass_wind_offset)
	RenderingServer.global_shader_parameter_set(&"wind_clock", _wind_clock)
	if weather_wind_multiplier != _last_wind_gain:
		RenderingServer.global_shader_parameter_set(&"wind_gain", weather_wind_multiplier)
		_last_wind_gain = weather_wind_multiplier


## Los shaders modernos usan LIGHT; los antiguos que declaran el uniform conservan
## su actualización. Consultar una vez por shader evita invalidar materiales que no lo usan.
func _shader_uses_sun_parameter(shader: Shader) -> bool:
	if not _sun_parameter_shaders.has(shader):
		var uses_sun := false
		if shader != null:
			for uniform in shader.get_shader_uniform_list():
				if uniform.name == "light_direction":
					uses_sun = true
					break
			var on_changed := _on_planet_shader_changed.bind(shader)
			if not shader.changed.is_connected(on_changed):
				shader.changed.connect(on_changed)
		_sun_parameter_shaders[shader] = uses_sun
	return _sun_parameter_shaders[shader]


func _on_planet_shader_changed(shader: Shader) -> void:
	_sun_parameter_shaders.erase(shader)
	_material_uniforms_initialized = false


## Da de alta un material con iluminación planetaria que no viene de la vegetación
## (equipo del jugador, props colocados). Recibe el centro del planeta y, en los shaders
## antiguos que la necesitan, la dirección del sol.
func register_planet_material(mat: ShaderMaterial) -> void:
	if mat != null and not external_planet_materials.has(mat):
		external_planet_materials.append(mat)
		if _shader_uses_sun_parameter(mat.shader):
			mat.set_shader_parameter("light_direction", sun_dir)
		mat.set_shader_parameter("planet_position", planet_position)


func unregister_planet_material(mat: ShaderMaterial) -> void:
	external_planet_materials.erase(mat)
