class_name RiverGenerator extends RefCounted

## Enchufa el campo de ríos horneado en un VoxelGeneratorGraph ya cargado: busca los nodos con
## nombre de river_carve.tres por todas las subfunciones y les mete las imágenes y los parámetros.
##
## El grafo arranca con imágenes neutras. Al conectar el campo de la Tierra se
## instala el perfil de valle desde la cota local del agua, también desde caché.

const DIST_NODE := "river_dist_map"
const BED_NODE := "river_bed_map"
const RANGE_NODE := "river_distance_m"
const SLOPE_NODE := "river_bank_slope"
const WALL_AMP_NODE := "river_wall_amplitude"
const WALL_MASK_NODE := "river_wall_mask"
const WALL_NOISE_NODE := "river_wall_noise"
const BLEND_NODE := "river_blend"
const SPHERE_NODE := "river_planet_sdf"
## Puerta del tallado (tools/gate_river_carve.gd): segunda lectura del mapa de distancias con un
## factor enorme. Sin río cerca el píxel es 0 y la muestra es la altura sobre la esfera (unos km como
## mucho); con río (>= 1/255) baja ~39.000 km. El Select deja el terreno tal cual por encima del
## umbral y el generador se salta el tallado entero en los bloques sin río. Corta donde la distancia
## pasa de alcance * (1 - 20000 / factor) = 99,8 % del alcance: allí el valle ya no talla.
const GATE_NODE := "river_near_gate"
## Tallado v2 (tools/build_river_carve_v2.gd).
const BANK_NODE := "river_bank"
## Subida de la orilla, del fondo del cauce a la ribera (hondo + ribera).
const INCISION_NODE := "river_incision"
const DEPTH_NODE := "river_depth"
const WALL_START_NODE := "river_wall_start"
const WALL_SLOPE_NODE := "river_wall_slope"
const WALL_CURVE_NODE := "river_wall_curve"
const FILL_SLOPE_NODE := "river_fill_slope"
const BANK_HEIGHT_NODE := "river_bank_height"
## Vegetación v2 (tools/patch_vegetation_rivers.gd).
const KEEP_NODE := "river_keep"
const GATE_FACTOR := 1.0e7
const GATE_THRESHOLD := -20000.0

## Índices de parámetro de SdfSphereHeightmap: imagen, radio, factor.
const _P_IMAGE := 0
const _P_RADIUS := 1
const _P_FACTOR := 2


## Perfil de lluvia por latitud por defecto: seco en el ecuador y en los polos, húmedo en las franjas
## templadas. Coincide con los biomas del planeta Tierra del proyecto (desierto ecuatorial), y se
## puede sustituir entero desde el JSON.
const DEFAULT_RAIN := [
	[90.0, 0.15], [65.0, 0.5], [45.0, 1.2], [25.0, 0.5], [10.0, 0.35], [0.0, 0.3],
	[-10.0, 0.35], [-25.0, 0.5], [-45.0, 1.2], [-65.0, 0.5], [-90.0, 0.15],
]


## Hornea el campo de ríos de un planeta a partir de un generador SIN ríos (o con las imágenes
## neutras, que es lo mismo). El resultado se guarda con RiverField.save_to.
##
## Devuelve {} si el planeta no tiene mar (sin nivel base no hay a dónde drenar) o si el generador no
## sabe hornear el mapa de alturas.
static func build_field(generator: VoxelGeneratorGraph, radius: float, sea_level_radius: float,
		height_range: float, cfg: Dictionary) -> Dictionary:
	if generator == null or not generator.has_method("bake_sphere_bumpmap"):
		return {}
	var size: Vector2i = cfg.get("hydrology_size", Vector2i(2048, 1024))
	var img := Image.create(size.x, size.y, false, Image.FORMAT_RF)
	generator.bake_sphere_bumpmap(img, radius, -height_range, height_range)
	# El horneado deja la fila 0 en el polo SUR; el resto del pipeline asume el norte arriba, igual
	# que WorldMapBaker.
	img.flip_y()

	var height_min := -height_range
	var height_span := height_range * 2.0
	var sea_n := (sea_level_radius - radius - height_min) / height_span
	var rain: Array = cfg.get("rain_profile", DEFAULT_RAIN)

	# El valle es una V de pendiente 'bank_slope' que arranca en el lecho: solo puede subir
	# bank_slope * carve_range antes de que se acabe su alcance. Si la incisión es mayor, el valle
	# no llega a alcanzar el terreno y queda un escalón vertical de la diferencia en todo el borde.
	var incision := float(cfg.get("channel_incision", 25.0))
	var climb := float(cfg.get("bank_slope", 0.12)) * float(cfg.get("carve_range", 220.0))
	if incision > climb:
		push_warning(("[rivers] la incisión (%.0f m) supera lo que sube el talud en su alcance " +
			"(%.0f m): el valle acabará en un escalón de %.0f m. Sube bank_slope o carve_range, " +
			"o baja channel_incision.") % [incision, climb, incision - climb])

	# El módulo muestrea en las esquinas. Tras flip_y, la muestra de (x,y) está en
	# (x,y+1), mientras que el drenaje y hydro_dir sitúan la celda en (x+½,y+½).
	var dem := _cell_centers(img.get_data().to_float32_array(), size)
	var sol := RiverHydrology.solve(dem, size, sea_n, radius, rain,
		int(cfg.get("dem_smooth_passes", 1)))
	var net := RiverHydrology.extract_channels(sol, size, sea_n, height_min, height_span, radius,
		cfg)
	if int(net.count) <= 0:
		return {}
	# seg[4..5] pasan de lecho del mapa de hidrología a cota del agua sobre el terreno real.
	# Solo con el tallado v2 (agua propia): con el viejo el lecho baja hasta el mar.
	if bool(cfg.get("water_levels", false)):
		net.pool_start = net.count
		net.seg = RiverLevels.resolve(generator, net.seg, size, radius, sea_level_radius - radius, cfg)
		net.count = net.seg.size() / 8

	var field := RiverField.rasterize(net, size, radius, height_min, height_span, cfg, sea_level_radius - radius)
	if cfg.get("water_levels", false):
		field.sea_radius = sea_level_radius
		field.pool_start = net.pool_start
	if bool(cfg.get("lakes", true)):
		var lakes := RiverHydrology.extract_lakes(sol, size, sea_n, height_min, height_span,
			float(cfg.get("lake_min_depth", 1.5)), int(cfg.get("lake_min_cells", 4)), net.channels)
		field.lake = Image.create_from_data(size.x, size.y, false, Image.FORMAT_RF, lakes.to_byte_array())
	else:
		# Sin lagos (las cuencas se abren con channel_breach): imagen mínima sin agua.
		var none := PackedFloat32Array()
		none.resize(8)
		none.fill(RiverHydrology.NO_LAKE)
		field.lake = Image.create_from_data(4, 2, false, Image.FORMAT_RF, none.to_byte_array())
	field.radius = radius
	field.height_min = height_min
	field.height_span = height_span
	field.carve_range = float(cfg.get("carve_range", 220.0))
	field.bank_slope = float(cfg.get("bank_slope", 0.12))
	field.blend_range = float(cfg.get("blend_range", 60.0))
	field.wall_amplitude = float(cfg.get("wall_amplitude", 18.0))
	field.wall_period = float(cfg.get("wall_period", 140.0))
	field.wall_start = float(cfg.get("wall_start", 25.0))
	field.wall_full = float(cfg.get("wall_full", 90.0))
	field.channel_incision = float(cfg.get("channel_incision", 3.0))
	field.bank_width = float(cfg.get("bank_width", 6.0))
	field.channel_depth = float(cfg.get("channel_depth", 2.5))
	field.bank_height = float(cfg.get("bank_height", 1.5))
	field.valley_slope = float(cfg.get("valley_slope", 0.12))
	field.valley_curve = float(cfg.get("valley_curve", 0.0015))
	field.fill_slope = float(cfg.get("fill_slope", 1.0))
	return field


static func _cell_centers(src: PackedFloat32Array, size: Vector2i) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(src.size())
	for y in size.y:
		var row := y * size.x
		var north := maxi(0, y - 1) * size.x
		for x in size.x:
			var east := (x + 1) % size.x
			out[row + x] = (src[row + x] + src[row + east] + src[north + x] + src[north + east]) * 0.25
	return out


## Máscara de instancias sobre la superficie real de la malla. La versión reducida
## del mapa de vegetación puede desplazar la orilla más que el ancho de un arroyo.
## h es la altura sobre el agua y d la distancia desde el borde del fondo plano.
static func instance_density(field: Dictionary, band: Dictionary) -> VoxelGraphFunction:
	var fn := VoxelGraphFunction.new()
	var sea := fn.create_node(VoxelGraphFunction.NODE_SDF_SPHERE, Vector2.ZERO)
	fn.set_node_default_input_by_name(sea, "radius", field.sea_radius)
	var water := fn.create_node(VoxelGraphFunction.NODE_SDF_SPHERE_HEIGHTMAP, Vector2.ZERO)
	fn.set_node_param(water, _P_IMAGE, field.bed)
	fn.set_node_param(water, _P_RADIUS, field.sea_radius)
	fn.set_node_param(water, _P_FACTOR, 1.0)
	var dist := fn.create_node(VoxelGraphFunction.NODE_SDF_SPHERE_HEIGHTMAP, Vector2.ZERO)
	fn.set_node_param(dist, _P_IMAGE, field.dist)
	fn.set_node_param(dist, _P_RADIUS, field.sea_radius)
	fn.set_node_param(dist, _P_FACTOR, GATE_FACTOR)
	var axes := [VoxelGraphFunction.NODE_INPUT_X, VoxelGraphFunction.NODE_INPUT_Y, VoxelGraphFunction.NODE_INPUT_Z]
	for axis in 3:
		var input := fn.create_node(axes[axis], Vector2.ZERO)
		for node in [sea, water, dist]:
			fn.add_connection(input, 0, node, axis)

	# s - h es la cota del río sobre el mar. El mapa de cotas se extiende
	# por las laderas, así que también se exige proximidad al cauce.
	var distance := fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2.ZERO)
	fn.set_expression_node_inputs(distance, PackedStringArray(["s", "m"]))
	fn.set_node_param(distance, 0, "%.5f-(s-m)*%.10f" % [field.carve_range, field.carve_range / GATE_FACTOR])
	fn.add_connection(sea, 0, distance, 0)
	fn.add_connection(dist, 0, distance, 1)
	var mask := fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2.ZERO)
	fn.set_expression_node_inputs(mask, PackedStringArray(["s", "h", "d", "bottom", "top", "inner", "outer"]))
	fn.set_node_param(mask, 0, "clamp(4*min(s-h-0.15,min(min(h-bottom,top-h),min(d-inner,outer-d))),0,1)")
	fn.add_connection(sea, 0, mask, 0)
	fn.add_connection(water, 0, mask, 1)
	fn.add_connection(distance, 0, mask, 2)
	# Al expandir las expresiones, el módulo solo conserva los puertos conectados.
	var limits := [band.height_m[0], band.height_m[1],
		band.bank_widths[0] * field.bank_width, band.bank_widths[1] * field.bank_width]
	for i in limits.size():
		var value := fn.create_node(VoxelGraphFunction.NODE_CONSTANT, Vector2.ZERO)
		fn.set_node_param(value, 0, limits[i])
		fn.add_connection(value, 0, mask, 3 + i)
	var output := fn.create_node(VoxelGraphFunction.NODE_CUSTOM_OUTPUT, Vector2.ZERO)
	fn.set_node_name(output, "density")
	fn.add_connection(mask, 0, output, 0)
	fn.set("input_definitions", [["x", "InputX", 0], ["y", "InputY", 0], ["z", "InputZ", 0]])
	fn.set("output_definitions", [["density", "CustomOutput", 0]])
	return fn


## Parchea con el campo horneado cualquier grafo que lleve los nodos con nombre: sirve tanto para el
## generador del terreno (que lleva la función de tallado entera) como para los grafos de vegetación,
## que llevan una reconstrucción reducida del valle para saber dónde cae la superficie tallada.
## Devuelve true si encontró algo que parchear.
##
## 'target' puede ser un VoxelGeneratorGraph o una VoxelGraphFunction suelta: los grafos de densidad
## del VoxelInstancer son lo segundo.
static func apply(target, field: Dictionary) -> bool:
	if target == null:
		return false
	var root: VoxelGraphFunction = (target.get_main_function()
		if target is VoxelGeneratorGraph else target)
	if root == null:
		return false
	var functions: Array = [root]
	_gather(root, functions)

	var dist_fn := _owner(functions, DIST_NODE)
	if dist_fn == null:
		return false

	var radius := float(field.radius)
	var span := float(field.height_span)
	var dist := dist_fn.find_node_by_name(DIST_NODE)
	dist_fn.set_node_param(dist, _P_IMAGE, field.dist)
	dist_fn.set_node_param(dist, _P_RADIUS, radius)
	dist_fn.set_node_param(dist, _P_FACTOR, float(field.carve_range))

	var gate_fn := _owner(functions, GATE_NODE)
	if gate_fn != null:
		var gate := gate_fn.find_node_by_name(GATE_NODE)
		gate_fn.set_node_param(gate, _P_IMAGE, field.dist)
		gate_fn.set_node_param(gate, _P_RADIUS, radius)
		gate_fn.set_node_param(gate, _P_FACTOR, GATE_FACTOR)

	# El lecho se mide hacia ABAJO desde el techo del rango (factor negativo), para que el valor
	# neutro sea 0. Si radio y factor no cuadran con los del horneado, los ríos salen a otra altura
	# que el terreno del que se dedujeron. Solo lo lleva el grafo del terreno.
	var bed_fn := _owner(functions, BED_NODE)
	if bed_fn != null:
		var bed := bed_fn.find_node_by_name(BED_NODE)
		bed_fn.set_node_param(bed, _P_IMAGE, field.bed)
		if field.has("sea_radius"):
			bed_fn.set_node_param(bed, _P_RADIUS, field.sea_radius)
			bed_fn.set_node_param(bed, _P_FACTOR, 1.0)
		else:
			bed_fn.set_node_param(bed, _P_RADIUS, radius + float(field.height_min) + span)
			bed_fn.set_node_param(bed, _P_FACTOR, -span)

	# El alcance vive en dos sitios: como factor del muestreo de distancia y como término que
	# reconstruye los metros a partir del valor invertido. Tienen que ser el mismo número.
	var range_fn := _owner(functions, RANGE_NODE)
	if range_fn != null:
		range_fn.set_node_default_input_by_name(
			range_fn.find_node_by_name(RANGE_NODE), "b", float(field.carve_range))

	var slope_fn := _owner(functions, SLOPE_NODE)
	if slope_fn != null:
		slope_fn.set_node_default_input_by_name(
			slope_fn.find_node_by_name(SLOPE_NODE), "b", float(field.bank_slope))

	var blend_fn := _owner(functions, BLEND_NODE)
	if blend_fn != null:
		var blend := blend_fn.find_node_by_name(BLEND_NODE)
		if blend_fn.find_node_by_name(BANK_NODE) > 0:
			# Tallado v2 (valle suave): del final de la llanura (blend_range) al alcance, el terreno
			# vuelve a su altura natural.
			blend_fn.set_node_param(blend, 0, float(field.blend_range))
			blend_fn.set_node_param(blend, 1, float(field.carve_range))
		else:
			blend_fn.set_node_param(blend, 0, 0.0)
			blend_fn.set_node_param(blend, 1, float(field.blend_range))

	# Vegetación v2: sin plantas en el cauce ni en la llanura.
	var keep_fn := _owner(functions, KEEP_NODE)
	if keep_fn != null:
		var keep := keep_fn.find_node_by_name(KEEP_NODE)
		keep_fn.set_node_param(keep, 0, float(field.blend_range))
		keep_fn.set_node_param(keep, 1, float(field.blend_range) + 15.0)

	# Tallado v2: perfil del cauce y del valle sobre la cota del agua.
	var depth := float(field.get("channel_depth", 2.5))
	var bank_h := float(field.get("bank_height", 1.5))
	var bank_w := float(field.get("bank_width", 6.0))
	var bank_fn := _owner(functions, BANK_NODE)
	if bank_fn != null:
		var bank := bank_fn.find_node_by_name(BANK_NODE)
		bank_fn.set_node_param(bank, 0, 0.0)
		bank_fn.set_node_param(bank, 1, bank_w)
	_set_b(functions, INCISION_NODE, "b", depth + bank_h)
	_set_b(functions, DEPTH_NODE, "b", -depth)
	_set_b(functions, WALL_START_NODE, "b", bank_w)
	_set_b(functions, WALL_SLOPE_NODE, "b", float(field.get("valley_slope", 0.12)))
	_set_b(functions, WALL_CURVE_NODE, "b", float(field.get("valley_curve", 0.0015)))
	_set_b(functions, FILL_SLOPE_NODE, "b", float(field.get("fill_slope", 1.0)))
	_set_b(functions, BANK_HEIGHT_NODE, "a", bank_h)

	# Rugosidad de las paredes del valle. Sin ella el talud es una V analítica perfecta.
	var amp_fn := _owner(functions, WALL_AMP_NODE)
	if amp_fn != null:
		amp_fn.set_node_default_input_by_name(amp_fn.find_node_by_name(WALL_AMP_NODE), "b",
			float(field.get("wall_amplitude", 18.0)))
	var mask_fn := _owner(functions, WALL_MASK_NODE)
	if mask_fn != null:
		var mask := mask_fn.find_node_by_name(WALL_MASK_NODE)
		mask_fn.set_node_param(mask, 0, float(field.get("wall_start", 25.0)))
		mask_fn.set_node_param(mask, 1, float(field.get("wall_full", 90.0)))
	var noise_fn := _owner(functions, WALL_NOISE_NODE)
	if noise_fn != null:
		var nid := noise_fn.find_node_by_name(WALL_NOISE_NODE)
		var res = noise_fn.get_node_param(nid, 0)
		if res != null:
			res.period = float(field.get("wall_period", 140.0))

	var sphere_fn := _owner(functions, SPHERE_NODE)
	if sphere_fn != null:
		sphere_fn.set_node_default_input_by_name(
			sphere_fn.find_node_by_name(SPHERE_NODE), "radius", radius)
	if field.has("sea_height") or field.has("sea_radius"):
		_valley_profile(dist_fn, field)
	return true


## El perfil se mide desde la superficie local del agua. Se usa en el terreno y en las
## pruebas de superficie de la vegetación. La distancia y la puerta salen de una sola
## lectura con factor grande, para que el rango por bloque siga siendo estrecho.
static func _valley_profile(fn: VoxelGraphFunction, field: Dictionary) -> void:
	var sphere := fn.find_node_by_name(SPHERE_NODE)
	var dist := fn.find_node_by_name(DIST_NODE)
	var d := fn.find_node_by_name(RANGE_NODE)
	var gate := fn.find_node_by_name("river_gate")
	var carved := fn.find_node_by_name("river_carved_field" if gate > 0 else "river_carved_surface")
	if carved <= 0 or sphere <= 0 or d <= 0:
		return
	var reach := float(field.carve_range)
	fn.set_node_param(dist, _P_FACTOR, GATE_FACTOR)
	var meters := fn.find_node_by_name("river_distance_scale")
	if meters <= 0:
		meters = fn.create_node(VoxelGraphFunction.NODE_MULTIPLY, Vector2.ZERO)
		fn.set_node_name(meters, "river_distance_scale")
		var delta := _replace_input(fn, d, 0, meters)
		fn.add_connection(delta, 0, meters, 0)
	fn.set_node_default_input_by_name(meters, "b", reach / GATE_FACTOR)

	# Fondo, ribera y ladera cada vez más empinada. La última franja devuelve el
	# relieve natural antes de cerrar la puerta, aun si el río atraviesa una cima.
	var profile := fn.find_node_by_name("river_valley_profile")
	if profile <= 0:
		profile = fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2.ZERO)
		fn.set_node_name(profile, "river_valley_profile")
		fn.set_expression_node_inputs(profile, PackedStringArray(["s", "b", "d", "w", "e", "t", "m", "n"]))
		var bank := fn.create_node(VoxelGraphFunction.NODE_SMOOTHSTEP, Vector2.ZERO)
		fn.set_node_name(bank, BANK_NODE)
		var fade := fn.create_node(VoxelGraphFunction.NODE_SMOOTHSTEP, Vector2.ZERO)
		fn.set_node_name(fade, "river_fade")
		fn.add_connection(d, 0, bank, 0)
		fn.add_connection(d, 0, fade, 0)
		var water := fn.find_node_by_name(BED_NODE) if field.has("sea_radius") else sphere
		fn.add_connection(water, 0, profile, 0)
		fn.add_connection(bank, 0, profile, 1)
		fn.add_connection(d, 0, profile, 2)
		fn.add_connection(fade, 0, profile, 5)
		for link in fn.get_connections():
			if link.dst_node_id == carved and link.dst_port_index == 0:
				fn.add_connection(link.src_node_id, link.src_port_index, profile, 4)
		_replace_input(fn, carved, 1, profile)
		if field.has("sea_radius"):
			# Apoyar la lámina sobre el fondo incluso en una depresión. La ribera
			# vuelve a caer hacia fuera y el relleno se desvanece en el estuario.
			var fill := fn.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2.ZERO)
			fn.set_expression_node_inputs(fill, PackedStringArray(["e", "l", "s", "d", "t"]))
			fn.set_node_param(fill, 0, "lerp(e,min(e,l-%.4f+0.65*max(0,d-%.4f)),clamp((s-l+%.4f)*0.5,0,1)*(1-t))" % [
				field.bank_height, field.bank_width, float(field.radius) - float(field.sea_radius)])
			var original := _replace_input(fn, carved, 0, fill)
			fn.add_connection(original, 0, fill, 0)
			fn.add_connection(water, 0, fill, 1)
			fn.add_connection(sphere, 0, fill, 2)
			fn.add_connection(d, 0, fill, 3)
			fn.add_connection(fade, 0, fill, 4)
		if gate > 0:
			# Solo el terreno lleva el ruido de la ladera. La vegetación usa la envolvente.
			var noise: FastNoise2 = fn.get_node_param(fn.find_node_by_name(WALL_NOISE_NODE), 0)
			noise.fractal_octaves = 2
			if field.has("sea_radius"):
				_add_bank_noise(fn, profile)
			fn.add_connection(fn.find_node_by_name(WALL_AMP_NODE), 0, profile, 3)
			fn.add_connection(fn.find_node_by_name(WALL_MASK_NODE), 0, profile, 6)
			_replace_input(fn, gate, 2, dist)
			_replace_input(fn, gate, 0, carved)
	var bank_id := fn.find_node_by_name(BANK_NODE)
	fn.set_node_param(bank_id, 0, 0.0)
	fn.set_node_param(bank_id, 1, field.bank_width)
	var fade_id := fn.find_node_by_name("river_fade")
	fn.set_node_param(fade_id, 0, reach * 0.72)
	fn.set_node_param(fade_id, 1, reach * 0.98)
	# El mismo ruido rompe la regularidad de la orilla, limitado al 20 % del calado.
	var ripple := minf(0.1, 0.2 * float(field.channel_depth) / maxf(absf(field.wall_amplitude), 0.001))
	var expr := "lerp(s+%.4f-%.4f*b-max(0,d-%.4f)*(%.5f+%.6f*max(0,d-%.4f))+w*lerp(%.5f,1,m),e,t)" % [
		float(field.channel_depth) - float(field.get("sea_height", 0.0)), float(field.channel_depth) + float(field.bank_height),
		field.bank_width, field.valley_slope, field.valley_curve, field.bank_width, ripple]
	if gate > 0 and field.has("sea_radius") and field.wall_amplitude > 0.0:
		# La ribera puede entrar en el agua. Dejar libre el fondo plano y
		# limitar el retroceso para que el agua siga cubierta al final de la malla.
		var retreat := minf(0.75, 0.3 * field.bank_height)
		var rise := minf(3.0, field.channel_depth)
		var amplitude := minf(5.0, field.wall_amplitude)
		expr += "-clamp(%.4f*n,0-%.4f,%.4f)*clamp(3*b-0.40,0,1)*clamp(2-d/%.4f,0,1)" % [
			amplitude, retreat, rise, field.bank_width]
	fn.set_node_param(profile, 0, expr)


## Relieve de la ribera por debajo de la resolución del mapa de distancias.
## Comparte las coordenadas planetarias de la ladera para evitar cortes entre bloques.
static func _add_bank_noise(fn: VoxelGraphFunction, profile: int) -> void:
	var erosion := FastNoise2.new()
	erosion.noise_type = FastNoise2.TYPE_SIMPLEX
	erosion.period = 16.0
	erosion.seed = 7381
	erosion.fractal_type = FastNoise2.FRACTAL_FBM
	erosion.fractal_octaves = 2
	var detail := fn.create_node(VoxelGraphFunction.NODE_FAST_NOISE_2_3D, Vector2.ZERO)
	fn.set_node_name(detail, "river_bank_noise")
	fn.set_node_param(detail, 0, erosion)
	var wall := fn.find_node_by_name(WALL_NOISE_NODE)
	for link in fn.get_connections():
		if link.dst_node_id == wall:
			fn.add_connection(link.src_node_id, link.src_port_index, detail, link.dst_port_index)
	fn.add_connection(detail, 0, profile, 7)


## Los nodos de tallado que se sustituyen tienen una sola salida.
static func _replace_input(fn: VoxelGraphFunction, node: int, port: int, source: int) -> int:
	for link in fn.get_connections():
		if link.dst_node_id == node and link.dst_port_index == port:
			fn.remove_connection(link.src_node_id, link.src_port_index, node, port)
			fn.add_connection(source, 0, node, port)
			return link.src_node_id
	return -1


static func _set_b(functions: Array, node_name: String, port: String, value: float) -> void:
	var fn := _owner(functions, node_name)
	if fn != null:
		fn.set_node_default_input_by_name(fn.find_node_by_name(node_name), port, value)


static func _gather(fn: VoxelGraphFunction, acc: Array) -> void:
	for node_id in fn.get_node_ids():
		var info = fn.get_node_type_info(fn.get_node_type_id(node_id))
		if not (info is Dictionary and info.get("name", "") == "Function"):
			continue
		var sub = fn.get_node_param(node_id, 0)
		if sub is VoxelGraphFunction and not acc.has(sub):
			acc.append(sub)
			_gather(sub, acc)


static func _owner(functions: Array, node_name: String) -> VoxelGraphFunction:
	for fn in functions:
		if fn.find_node_by_name(node_name) > 0:
			return fn
	return null
