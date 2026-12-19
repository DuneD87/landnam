class_name TrailGenerator extends RefCounted

## Las sendas del mundo en el generador del terreno: hornea el campo (TrailNetwork traza, TrailField
## rasteriza) y lo enchufa por nombre en las funciones de trail_carve.tres y trail_clearance.tres
## (las genera tools/build_trail_carve.gd), como RiverGenerator con los ríos.
##
## El terreno saca dos pesos de vóxel: TRAIL_LAYER, cuánto es senda (lo pinta planet_biomes.gdshader),
## y OPEN_LAYER, cuánto es suelo libre (1 fuera de las sendas, 0 sobre ellas). La vegetación de suelo
## filtra por OPEN_LAYER (voxel_texture_filter del VoxelInstanceGenerator: solo brota donde pesa ≥ 0,5)
## sin coste de carga; la que va en un LOD grueso, como los árboles, no ve una senda de 4 m en una
## malla de 16 y se aparta en su grafo de densidad con clear_vegetation. Ninguno de los dos pesos es
## una mena: is_trail_layer.

const TRAIL_LAYER := 14
const OPEN_LAYER := 13

const CLEARANCE_GRAPH := "res://data/graph_functions/trail_clearance.tres"
const SPHERE_NODE := "trail_planet_sdf"
## Al restar la esfera, el análisis de intervalos ensancha la distancia de la compuerta
## en ~diagonal del bloque × dmax / FACTOR. Con 1000 se activaban las dos capas de
## sendas incluso lejos de ellas en LOD 6. trail_scale_* deshace el factor al leer.
const FACTOR := 1.0e6
## Claves de trail_settings que solo tocan el grafo (apply, clear_vegetation), la vegetación o el
## shader: cambiarlas no pide trazar otra vez la red.
const LOOK_KEYS := ["half_width", "edge_softness", "width_variation", "edge_noise_period", "dip",
	"clearance_max_lod", "texture_index", "albedo", "edge_blend", "edge_sharpness", "fade_start", "fade_end",
	"snow_clear", "snow_tint", "far_distance", "bench_margin", "bank_slope", "grade_reach", "grade_blend", "grade_blend_quad", "fill_slope"]
## Índices de parámetro de SdfSphereHeightmap: imagen, radio, factor.
const _P_IMAGE := 0
const _P_RADIUS := 1
const _P_FACTOR := 2


## Si la capa de pesos [layer] es de las sendas (y no una mena).
static func is_trail_layer(layer: int) -> bool:
	return layer == TRAIL_LAYER or layer == OPEN_LAYER


## [cfg] sin LOOK_KEYS: lo que decide el campo, para la clave de su caché.
static func field_settings(cfg: Dictionary) -> Dictionary:
	var out := cfg.duplicate()
	for key in LOOK_KEYS:
		out.erase(key)
	return out


## Hornea el campo de sendas con el relieve de [generator], que tiene que llevar ya los ríos tallados y
## las sendas neutras. [sea_height] es la altura del mar sobre el radio. {} si no sale ninguna.
static func build_field(generator: VoxelGeneratorGraph, radius: float, sea_height: float,
		height_range: float, rivers: Dictionary, cfg: Dictionary) -> Dictionary:
	if generator == null or not generator.has_method("bake_sphere_bumpmap"):
		return {}
	var size: Vector2i = cfg.get("routing_size", Vector2i(2048, 1024))
	var img := Image.create(size.x, size.y, false, Image.FORMAT_RF)
	generator.bake_sphere_bumpmap(img, radius, -height_range, height_range)
	# Como en RiverGenerator: el horneado deja la fila 0 en el polo sur.
	img.flip_y()
	var net := TrailNetwork.build(img.get_data().to_float32_array(), size, radius, -height_range,
		height_range * 2.0, sea_height, rivers, cfg)
	var strokes: Array[PackedVector3Array] = net.strokes
	if strokes.is_empty():
		return {}
	var grade := {}
	if TrailGrade.enabled(cfg):
		grade = _grade(strokes, generator, radius, sea_height, rivers, cfg)
		# Donde la rasante no cabe (riscos que el relieve de 92 m no ve, laderas que no dejan bajar de
		# la pendiente), esas celdas pasan a costar grade_reroute_penalty veces más y se traza de nuevo.
		var penalty := PackedFloat32Array()
		var factor := float(cfg.get("grade_reroute_penalty", 8.0))
		for round_ in int(cfg.get("grade_reroute", 0)):
			var bad := TrailGrade.trouble_cells(strokes, grade, size, radius, cfg)
			if bad.is_empty():
				break
			if penalty.is_empty():
				penalty.resize(size.x * size.y)
				penalty.fill(1.0)
			var fresh := 0
			for c: int in bad:
				if penalty[c] <= 1.0:
					fresh += 1
				penalty[c] *= factor
			print("[trails] rasante: %d celdas donde no cabe (%d nuevas), se traza de nuevo" % [bad.size(), fresh])
			net = TrailNetwork.build(img.get_data().to_float32_array(), size, radius, -height_range,
				height_range * 2.0, sea_height, rivers, cfg, penalty)
			strokes = net.strokes
			if strokes.is_empty():
				return {}
			grade = _grade(strokes, generator, radius, sea_height, rivers, cfg)
		if not grade.is_empty():
			print("[trails] rasante: al final, %d celdas donde no cabe" % TrailGrade.trouble_cells(
				strokes, grade, size, radius, cfg).size())
	var field := TrailField.build(strokes, radius, cfg, grade)
	field.stats = net.stats
	return field


static func _grade(strokes: Array[PackedVector3Array], generator: VoxelGenerator, radius: float,
		sea_height: float, rivers: Dictionary, cfg: Dictionary) -> Dictionary:
	var started := Time.get_ticks_msec()
	var grade := TrailGrade.profiles(strokes, generator, radius, radius + sea_height, rivers, cfg)
	var gs: Dictionary = grade.stats
	print("[trails] rasante: %d puntos, %d cruces enganchados, %d tramos aún por encima de la pendiente, %.1f s" % [
		int(gs.points), int(gs.contacts), int(gs.steep), (Time.get_ticks_msec() - started) / 1000.0])
	return grade


## Mete en [target] (un VoxelGeneratorGraph o una VoxelGraphFunction) el juego [group] del campo
## ("terrain" o "trees") y los parámetros de forma de [cfg]. true si encontró las sendas.
static func apply(target, field: Dictionary, group: String, cfg: Dictionary) -> bool:
	var functions := _functions(target)
	if _owner(functions, SPHERE_NODE) == null:
		return false
	var radius := float(field.radius)
	var images: Dictionary = field[group]
	var layers: Array = images.images
	var k := 0
	while _owner(functions, "trail_u_%d" % k) != null:
		if k < layers.size():
			for c in ["u", "v", "d"]:
				var fn := _owner(functions, "trail_%s_%d" % [c, k])
				var node := fn.find_node_by_name("trail_%s_%d" % [c, k])
				fn.set_node_param(node, _P_IMAGE, layers[k][c])
				fn.set_node_param(node, _P_RADIUS, radius)
				fn.set_node_param(node, _P_FACTOR, FACTOR)
				var scale := -2.0 * float(images.rb) if c != "d" else -float(images.dmax)
				_set_input(functions, "trail_scale_%s_%d" % [c, k], "b", scale / FACTOR)
			_set_input(functions, "trail_u_bias_%d" % k, "b", -float(images.rb))
			_set_input(functions, "trail_v_bias_%d" % k, "b", -float(images.rb))
			_set_input(functions, "trail_d_range_%d" % k, "a", float(images.dmax))
			_set_smoothstep(functions, "trail_gate_%d" % k, float(images.g1), float(images.g0))
			var sel_fn := _owner(functions, "trail_select_%d" % k)
			if sel_fn != null:
				sel_fn.set_node_param(sel_fn.find_node_by_name("trail_select_%d" % k), 0, float(images.g1))
		k += 1
	if layers.size() > k:
		push_warning("[trails] el campo trae %d capas y el grafo, %d: sobran sendas." % [layers.size(), k])
	_set_input(functions, SPHERE_NODE, "radius", radius)
	if group == "terrain":
		_apply_grade(functions, field, cfg)

	var half := float(cfg.get("half_width", 1.2))
	var soft := float(cfg.get("edge_softness", 0.35))
	_set_smoothstep(functions, "trail_core", half + soft, half - soft)
	_set_smoothstep(functions, "trail_open", half - 0.15, half + 0.25)
	_set_input(functions, "trail_dip", "b", float(cfg.get("dip", 0.12)))
	_set_input(functions, "trail_width_noise", "b", half * float(cfg.get("width_variation", 0.3)))
	var noise_fn := _owner(functions, "trail_edge_noise")
	if noise_fn != null:
		var noise = noise_fn.get_node_param(noise_fn.find_node_by_name("trail_edge_noise"), 0)
		if noise != null:
			noise.period = float(cfg.get("edge_noise_period", 30.0))
	return true


## La rasante del campo (su juego "grade") en los nodos trail_gh_k y trail_gw_k, o imágenes neutras
## (peso 0: el terreno tal cual) si el campo no la trae; y la forma de la explanación: plana hasta
## half_width + bench_margin m del eje, taludes de bank_slope y hasta grade_reach m, sin mover el
## terreno más de h · (grade_blend + grade_blend_quad · h), con h lo que queda hasta grade_reach.
static func _apply_grade(functions: Array, field: Dictionary, cfg: Dictionary) -> void:
	var radius := float(field.radius)
	var graded: Dictionary = field.get("grade", {})
	var layers: Array = graded.get("images", [])
	var g1 := float(field.terrain.g1)
	var k := 0
	while _owner(functions, "trail_gh_%d" % k) != null:
		var h: Image
		var w: Image
		if k < layers.size():
			h = layers[k].h
			w = layers[k].w
		else:
			h = Image.create(4, 2, false, Image.FORMAT_RF)
			w = Image.create(4, 2, false, Image.FORMAT_R8)
		var fn := _owner(functions, "trail_gh_%d" % k)
		var node := fn.find_node_by_name("trail_gh_%d" % k)
		fn.set_node_param(node, _P_IMAGE, h)
		fn.set_node_param(node, _P_RADIUS, radius)
		fn.set_node_param(node, _P_FACTOR, TrailField.GRADE_FACTOR)
		fn = _owner(functions, "trail_gw_%d" % k)
		node = fn.find_node_by_name("trail_gw_%d" % k)
		fn.set_node_param(node, _P_IMAGE, w)
		fn.set_node_param(node, _P_RADIUS, radius)
		fn.set_node_param(node, _P_FACTOR, FACTOR)
		_set_input(functions, "trail_scale_gw_%d" % k, "b", -1.0 / FACTOR)
		for sel in ["trail_gh_select_%d" % k, "trail_gw_select_%d" % k]:
			var sel_fn := _owner(functions, sel)
			if sel_fn != null:
				sel_fn.set_node_param(sel_fn.find_node_by_name(sel), 0, g1)
		k += 1
	var bench := float(cfg.get("half_width", 1.2)) + float(cfg.get("bench_margin", 0.8))
	_set_input(functions, "trail_bench", "b", bench)
	_set_input(functions, "trail_bank", "b", float(cfg.get("bank_slope", 1.5)))
	_set_input(functions, "trail_fill_bank", "b", float(cfg.get("fill_slope", 0.8)))
	# Hasta grade_reach m, sin pasar de la compuerta: más allá la distancia salta a mil y la holgura
	# caería a 0 de golpe.
	var outer := minf(float(cfg.get("grade_reach", 20.0)), float(field.terrain.g0) - 1.0)
	_set_input(functions, "trail_grade_blend", "b", float(cfg.get("grade_blend", 0.6)))
	_set_input(functions, "trail_grade_blend_quad", "b", float(cfg.get("grade_blend_quad", 0.1)))
	var room_fn := _owner(functions, "trail_grade_room")
	if room_fn != null:
		room_fn.set_node_default_input(room_fn.find_node_by_name("trail_grade_room"), 0, outer)
	var sel_fn := _owner(functions, "trail_grade_select")
	if sel_fn != null:
		sel_fn.set_node_param(sel_fn.find_node_by_name("trail_grade_select"), 0, outer)


## Copia de [graph] (el grafo de densidad de un generador de vegetación) con la densidad a 0 hasta
## [clearance] m del eje de las sendas y entera a un metro más. Lee el juego "trees" del campo.
static func clear_vegetation(graph: VoxelGraphFunction, field: Dictionary, clearance: float,
		cfg: Dictionary) -> VoxelGraphFunction:
	var clear: VoxelGraphFunction = load(CLEARANCE_GRAPH).duplicate_deep(Resource.DEEP_DUPLICATE_ALL)
	apply(clear, field, "trees", cfg)
	_set_smoothstep([clear], "trail_clear", clearance, clearance + 1.0)
	return multiply_density(graph, clear)


## Copia de [graph] (un grafo de densidad de vegetación) con su salida multiplicada por la de [factor],
## una función de x, y, z (también la usan los poblados, SettlementField.clear_vegetation).
static func multiply_density(graph: VoxelGraphFunction, factor: VoxelGraphFunction) -> VoxelGraphFunction:
	if graph.resource_path != "":
		graph = graph.duplicate_deep(Resource.DEEP_DUPLICATE_ALL)
	var output := -1
	var inputs := {}
	for id in graph.get_node_ids():
		var type := graph.get_node_type_id(id)
		if type == VoxelGraphFunction.NODE_CUSTOM_OUTPUT:
			output = id
		elif type in [VoxelGraphFunction.NODE_INPUT_X, VoxelGraphFunction.NODE_INPUT_Y, VoxelGraphFunction.NODE_INPUT_Z]:
			inputs[type] = id
	var density := {}
	for c in graph.get_connections():
		if c.dst_node_id == output:
			density = c
	if density.is_empty():
		push_error("[trails] el grafo de densidad no tiene salida; la vegetación no se aparta.")
		return graph
	for type in [VoxelGraphFunction.NODE_INPUT_X, VoxelGraphFunction.NODE_INPUT_Y, VoxelGraphFunction.NODE_INPUT_Z]:
		if not inputs.has(type):
			inputs[type] = graph.create_node(type, Vector2())

	var node := graph.create_function_node(factor, Vector2())
	graph.add_connection(inputs[VoxelGraphFunction.NODE_INPUT_X], 0, node, 0)
	graph.add_connection(inputs[VoxelGraphFunction.NODE_INPUT_Y], 0, node, 1)
	graph.add_connection(inputs[VoxelGraphFunction.NODE_INPUT_Z], 0, node, 2)
	graph.remove_connection(density.src_node_id, density.src_port_index, output, density.dst_port_index)
	var product := graph.create_node(VoxelGraphFunction.NODE_MULTIPLY, Vector2())
	graph.add_connection(density.src_node_id, density.src_port_index, product, 0)
	graph.add_connection(node, 0, product, 1)
	graph.add_connection(product, 0, output, density.dst_port_index)
	return graph


static func _functions(target) -> Array:
	var root: VoxelGraphFunction = target.get_main_function() if target is VoxelGeneratorGraph else target
	var functions: Array = [root]
	_gather(root, functions)
	return functions


static func _gather(fn: VoxelGraphFunction, acc: Array) -> void:
	for node_id in fn.get_node_ids():
		if fn.get_node_type_id(node_id) != VoxelGraphFunction.NODE_FUNCTION:
			continue
		var sub = fn.get_node_param(node_id, 0)
		if sub is VoxelGraphFunction and not acc.has(sub):
			acc.append(sub)
			_gather(sub, acc)


static func _owner(functions: Array, node_name: String) -> VoxelGraphFunction:
	for fn: VoxelGraphFunction in functions:
		if fn.find_node_by_name(node_name) > 0:
			return fn
	return null


static func _set_input(functions: Array, node_name: String, input: String, value: float) -> void:
	var fn := _owner(functions, node_name)
	if fn != null:
		fn.set_node_default_input_by_name(fn.find_node_by_name(node_name), input, value)


static func _set_smoothstep(functions: Array, node_name: String, edge0: float, edge1: float) -> void:
	var fn := _owner(functions, node_name)
	if fn != null:
		var node := fn.find_node_by_name(node_name)
		fn.set_node_param(node, 0, edge0)
		fn.set_node_param(node, 1, edge1)
