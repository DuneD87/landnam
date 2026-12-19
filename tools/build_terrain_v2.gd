extends SceneTree

## Construye el SDF del terreno v2 junto al viejo, sin tocarlo:
## - data/graph_functions/earth_relief.tres: earth_field = relieve grande horneado (PlanetRelief) +
##   detalle de crestas en vivo, solo donde hay montaña.
## - data/graph_functions/cave_field_v2.tres: cave_field con galerías que siguen el relieve y bocas en
##   rampa (ver _build_caves).
## - data/graph_functions/earth_terrain_v2.tres: earth_terrain_terraces con esas dos funciones.
##   godot --headless --path . -s res://tools/build_terrain_v2.gd   (-- caves o -- relief)

const BASE := "res://data/graph_functions/earth_terrain_base.tres"
const CAVE := "res://data/graph_functions/cave_field.tres"
const MAIN := "res://data/graph_functions/earth_terrain_terraces.tres"
const OUT_RELIEF := "res://data/graph_functions/earth_relief.tres"
const OUT_CAVE := "res://data/graph_functions/cave_field_v2.tres"
const OUT_MAIN := "res://data/graph_functions/earth_terrain_v2.tres"


func _initialize() -> void:
	# "-- caves": solo cave_field_v2.tres (no toca el relieve ni el grafo principal).
	if "caves" in OS.get_cmdline_user_args():
		_build_caves()
		quit()
		return
	_build_relief()
	if "relief" in OS.get_cmdline_user_args():
		quit()
		return
	_build_caves()
	_build_main()
	quit()


func _build_relief() -> void:
	var base: VoxelGraphFunction = load(BASE)
	var mountains = base.get_node_param(base.find_node_by_name("fast_noise_mountains"), 0)
	var f := VoxelGraphFunction.new()
	var x := f.create_node(VoxelGraphFunction.NODE_INPUT_X, Vector2(-900, 0))
	var y := f.create_node(VoxelGraphFunction.NODE_INPUT_Y, Vector2(-900, 80))
	var z := f.create_node(VoxelGraphFunction.NODE_INPUT_Z, Vector2(-900, 160))

	# Relieve horneado. Imagen, radio y factor los pone PlanetRelief.apply al cargar el planeta.
	var low := f.create_node(VoxelGraphFunction.NODE_SDF_SPHERE_HEIGHTMAP, Vector2(-600, -100))
	f.set_node_name(low, PlanetRelief.RELIEF_NODE)
	f.set_node_param(low, 0, _neutral(Image.FORMAT_RF))
	f.set_node_param(low, 1, 30000.0)
	f.set_node_param(low, 2, 1.0)

	# Máscara de montaña horneada, leída con el truco del factor enorme: (esfera - muestra) / F.
	var mmap := f.create_node(VoxelGraphFunction.NODE_SDF_SPHERE_HEIGHTMAP, Vector2(-600, 100))
	f.set_node_name(mmap, PlanetRelief.MASK_NODE)
	f.set_node_param(mmap, 0, _neutral(Image.FORMAT_R8))
	f.set_node_param(mmap, 1, 30000.0)
	f.set_node_param(mmap, 2, PlanetRelief.MASK_FACTOR)
	var sph := f.create_node(VoxelGraphFunction.NODE_SDF_SPHERE, Vector2(-600, 250))
	f.set_node_name(sph, "relief_planet_sdf")
	f.set_node_default_input_by_name(sph, "radius", 30000.0)
	for n in [low, mmap, sph]:
		f.add_connection(x, 0, n, 0)
		f.add_connection(y, 0, n, 1)
		f.add_connection(z, 0, n, 2)
	var msub := f.create_node(VoxelGraphFunction.NODE_SUBTRACT, Vector2(-400, 150))
	f.add_connection(sph, 0, msub, 0)
	f.add_connection(mmap, 0, msub, 1)
	var mscale := f.create_node(VoxelGraphFunction.NODE_MULTIPLY, Vector2(-250, 150))
	f.set_node_name(mscale, "relief_mask")
	f.set_node_default_input_by_name(mscale, "b", 1.0 / PlanetRelief.MASK_FACTOR)
	f.add_connection(msub, 0, mscale, 0)
	# Por debajo de un escalón de la máscara (1/255) el producto es 0 exacto y la poda se salta el ruido.
	var moff := f.create_node(VoxelGraphFunction.NODE_SUBTRACT, Vector2(-100, 150))
	f.set_node_default_input_by_name(moff, "b", 0.004)
	f.add_connection(mscale, 0, moff, 0)
	var mgate := f.create_node(VoxelGraphFunction.NODE_MAX, Vector2(50, 150))
	f.set_node_name(mgate, "relief_mask_gate")
	f.set_node_default_input_by_name(mgate, "b", 0.0)
	f.add_connection(moff, 0, mgate, 0)

	# La silueta celular ya está en el mapa. Para la roca cercana, crestas de simplex en
	# tres escalas (99, 41 y 17 m) con la amplitud que queda tras el horneado.
	var detail_noise := FastNoise2.new()
	detail_noise.noise_type = FastNoise2.TYPE_SIMPLEX
	detail_noise.seed = int(mountains.seed) + PlanetRelief.BAKED_OCTAVES
	detail_noise.period = float(mountains.period) / pow(float(mountains.fractal_lacunarity), PlanetRelief.BAKED_OCTAVES)
	detail_noise.fractal_type = FastNoise2.FRACTAL_RIDGED
	detail_noise.fractal_octaves = 3
	detail_noise.fractal_lacunarity = 2.4
	detail_noise.fractal_gain = 0.37
	var det := f.create_node(VoxelGraphFunction.NODE_FAST_NOISE_2_3D, Vector2(-250, 350))
	f.set_node_name(det, "relief_detail")
	f.set_node_param(det, 0, detail_noise)
	f.add_connection(x, 0, det, 0)
	f.add_connection(y, 0, det, 1)
	f.add_connection(z, 0, det, 2)
	var damp := f.create_node(VoxelGraphFunction.NODE_MULTIPLY, Vector2(-50, 350))
	f.set_node_name(damp, "relief_detail_amplitude")
	# Ridged tiene máximos afilados. En un SDF esos máximos deben restarse para elevar la roca.
	f.set_node_default_input_by_name(damp, "b", -PlanetRelief.detail_amplitude(mountains))
	f.add_connection(det, 0, damp, 0)
	var dm := f.create_node(VoxelGraphFunction.NODE_MULTIPLY, Vector2(150, 250))
	f.add_connection(damp, 0, dm, 0)
	f.add_connection(mgate, 0, dm, 1)
	var sum := f.create_node(VoxelGraphFunction.NODE_ADD, Vector2(300, 0))
	f.add_connection(low, 0, sum, 0)
	f.add_connection(dm, 0, sum, 1)
	var out := f.create_node(VoxelGraphFunction.NODE_CUSTOM_OUTPUT, Vector2(450, 0))
	f.set_node_name(out, "earth_field")
	f.add_connection(sum, 0, out, 0)
	f.set("input_definitions", [["x", "InputX", 0], ["y", "InputY", 0], ["z", "InputZ", 0]])
	f.set("output_definitions", [["earth_field", "CustomOutput", 0]])
	print("relieve: ", error_string(ResourceSaver.save(f, OUT_RELIEF)), "  amplitud del detalle ",
		PlanetRelief.detail_amplitude(mountains), " m, periodo ", detail_noise.period)


## --- Cuevas: galerías que siguen el relieve, en dos niveles ---
## Antes (cave_field.tres) eran las aristas de una red de Voronoi 3D: la franja jugable (30-100 m de
## hondo) la cortaba en trozos sueltos y solo salía al exterior el que pasaba por una boca, así que la
## mayoría quedaban cerradas. Ahora son los bordes de las celdas de Voronoi SOBRE LA ESFERA (ruido
## celular F2-F1 en el punto proyectado a radio PLANET_RADIUS): una red de galerías casi horizontales
## de una sola pieza. Toda galería conecta con todas, y en las zonas de boca la galería sube en rampa
## hasta salir fuera.
## Dos niveles con la misma red (ver CaveLevels, que tiene las constantes y el espejo en GDScript): el 1
## a ~50 m y el 2 a ~110 m, más ancho. En las zonas de bajada la galería del nivel 1 se hunde en rampa
## hasta fundirse con la del 2, con una sala llana a media bajada (la del guardián).
##
## Bocas y bajadas usan simplex en la esfera, con semillas y umbrales independientes.
const C := preload("res://scripts/planet/cave_levels.gd")


func _ss(x: String) -> String:
	return "clamp(%s,0,1)*clamp(%s,0,1)*(3-2*clamp(%s,0,1))" % [x, x, x]


func _expr_node(f: VoxelGraphFunction, node_name: String, expr: String, inputs: Array, pos: Vector2) -> int:
	var n := f.create_node(VoxelGraphFunction.NODE_EXPRESSION, pos)
	if node_name != "":
		f.set_node_name(n, node_name)
	f.set_node_param(n, 0, expr)
	var names := PackedStringArray()
	for i in inputs:
		names.append(i[0])
	f.set_expression_node_inputs(n, names)
	for k in inputs.size():
		f.add_connection(inputs[k][1], 0, n, k)
	return n


func _zone(f: VoxelGraphFunction, zone: String, proj: Array, noise_seed: int, period: float,
		lo: float, hi: float, pos: Vector2) -> int:
	var noise := FastNoise2.new()
	noise.noise_type = FastNoise2.TYPE_SIMPLEX
	noise.seed = noise_seed
	noise.period = period
	var n := _noise_node(f, noise, proj, pos)
	f.set_node_name(n, zone + "_noise")
	return _expr_node(f, zone, "clamp((v-%.3f)/%.3f,0,1)" % [lo, hi - lo],
		[["v", n]], pos + Vector2(180, 0))


func _build_caves() -> void:
	var mask: VoxelGraphFunction = load("res://data/graph_functions/cave_mask.tres")
	var f := VoxelGraphFunction.new()
	var ix := f.create_node(VoxelGraphFunction.NODE_INPUT_X, Vector2(0, 0))
	var iy := f.create_node(VoxelGraphFunction.NODE_INPUT_Y, Vector2(0, 100))
	var iz := f.create_node(VoxelGraphFunction.NODE_INPUT_Z, Vector2(0, 200))
	var earth := f.create_node(VoxelGraphFunction.NODE_CUSTOM_INPUT, Vector2(0, 400))
	f.set_node_name(earth, "earth_field")
	var roof := f.create_node(VoxelGraphFunction.NODE_CUSTOM_INPUT, Vector2(0, 500))
	f.set_node_name(roof, "cave_roof")
	# Punto proyectado a la esfera: lo de las galerías no depende de la hondura (paredes verticales).
	var nrm := f.create_node(VoxelGraphFunction.NODE_NORMALIZE_3D, Vector2(200, 100))
	f.add_connection(ix, 0, nrm, 0)
	f.add_connection(iy, 0, nrm, 1)
	f.add_connection(iz, 0, nrm, 2)
	var proj: Array[int] = []
	for a in 3:
		var m := f.create_node(VoxelGraphFunction.NODE_MULTIPLY, Vector2(400, a * 100))
		f.set_node_default_input_by_name(m, "b", C.PLANET_RADIUS)
		f.add_connection(nrm, a, m, 0)
		proj.append(m)
	# Serpenteo: las tres FastNoise2 de cave_mask (periodo ×1,75). Con nombre: CaveLevels las lee.
	var warped: Array[int] = []
	for a in 3:
		var src: FastNoise2 = mask.get_node_param(mask.find_node_by_name("cave_warp_%d" % a), 0)
		var nz: FastNoise2 = src.duplicate()
		nz.period = C.WARP_PERIOD
		var n := _noise_node(f, nz, proj, Vector2(600, a * 100))
		f.set_node_name(n, "cave_warp_%d" % a)
		var amp := f.create_node(VoxelGraphFunction.NODE_MULTIPLY, Vector2(800, a * 100))
		f.set_node_default_input_by_name(amp, "b", C.WARP_AMP)
		f.add_connection(n, 0, amp, 0)
		var add := f.create_node(VoxelGraphFunction.NODE_ADD, Vector2(1000, a * 100))
		f.add_connection(proj[a], 0, add, 0)
		f.add_connection(amp, 0, add, 1)
		warped.append(add)
	# Distancia a la galería: F2-F1 (las caras de Voronoi; cortadas por la esfera, una red de curvas).
	var cell: FastNoise2 = (mask.get_node_param(mask.find_node_by_name("cave_tunnels"), 0) as FastNoise2).duplicate()
	cell.period = C.CELL
	cell.cellular_index0 = 1
	cell.cellular_index1 = 0
	var tunnels := _noise_node(f, cell, warped, Vector2(1200, 100))
	f.set_node_name(tunnels, "cave_tunnels")
	# Rugosidad en el punto real (3D), como antes.
	var wall: FastNoise2 = mask.get_node_param(mask.find_node_by_name("cave_wall_noise"), 0)
	var wall_n := _noise_node(f, wall, [ix, iy, iz], Vector2(1200, 300))
	f.set_node_name(wall_n, "cave_wall_noise")
	# Hondura de la galería.
	var dn := FastNoise2.new()
	dn.noise_type = 1
	dn.seed = 7411
	dn.period = C.DEPTH_PERIOD
	dn.fractal_type = 1
	dn.fractal_octaves = 2
	var depth_n := _noise_node(f, dn, proj, Vector2(1200, 500))
	f.set_node_name(depth_n, "cave_depth_noise")
	# Dos campos de bocas con semillas distintas, juntos con max: el doble de zonas de boca con las rampas
	# igual de tendidas (bajar los umbrales o el periodo las empinaba).
	# Varios campos de boca con semillas distintas, juntos con max (CaveLevels.MOUTH_SEEDS).
	var mouth := -1
	for k in C.MOUTH_SEEDS.size():
		var zone := _zone(f, C.mouth_zone(k), proj, C.MOUTH_SEEDS[k], C.MOUTH_PERIOD,
			C.MOUTH_Q0, C.MOUTH_Q1, Vector2(1200, 700 + 80 * k))
		mouth = zone if mouth < 0 else _expr_node(f, "cave_mouth_max" if k == 1 else "cave_mouth_max_%d" % k,
			"max(a,b)", [["a", mouth], ["b", zone]], Vector2(1400, 740 + 80 * k))
	var sm := _expr_node(f, "", "t*t*(3-2*t)", [["t", mouth]], Vector2(1550, 700))
	var desc := _zone(f, "cave_descent", proj, C.DESC_SEED, C.DESC_PERIOD,
		C.DESC_Q0, C.DESC_Q1, Vector2(1200, 900))
	# "(1-m)*q" y no "q*(1-m)": el parser del módulo toma "q*(" por una llamada a la función q.
	var u := _expr_node(f, "cave_descent_u", "(1-m)*q", [["q", desc], ["m", sm]], Vector2(1400, 900))
	# Perfil de la bajada (CaveLevels.descent_profile) y sala (hall_amount).
	var g := _expr_node(f, "cave_descent_profile", "%.3f*%s + %.3f*%s" % [
		C.HALL_FRACTION, _ss("u/%.3f" % C.HALL_U0), 1.0 - C.HALL_FRACTION,
		_ss("(u-%.3f)/%.3f" % [C.HALL_U1, 1.0 - C.HALL_U1])], [["u", u]], Vector2(1600, 900))
	var hall := _expr_node(f, "cave_hall", _ss("min((u-%.3f)/%.3f,(%.3f-u)/%.3f)" % [
		C.HALL_U0 - C.HALL_EDGE, C.HALL_EDGE, C.HALL_U1 + C.HALL_EDGE, C.HALL_EDGE]), [["u", u]], Vector2(1600, 1000))
	# Centro de cada nivel (m bajo la superficie): c2 el del nivel 2, c1 el del 1 (baja a c2 en la bajada).
	var c2 := _expr_node(f, "cave_level2_depth", "%.1f-%.1f*n" % [C.L2_DEPTH, C.L2_DEPTH_VAR],
		[["n", depth_n]], Vector2(1600, 600))
	var c1 := _expr_node(f, "cave_level1_depth", "lerp(%.1f+%.1f*n, c, g)*(1-m)" % [C.L1_DEPTH, C.L1_DEPTH_VAR],
		[["n", depth_n], ["c", c2], ["g", g], ["m", sm]], Vector2(1800, 600))
	# Las dos galerías y el gate. -e es la hondura bajo la superficie sin cuevas.
	var expr := ("min("
		+ "sqrt((h*%.1f)*(h*%.1f) + ((0-e-a)/%.2f)*((0-e-a)/%.2f)) - (%.3f+%.3f*w)*(1+%.2f*s), "
		+ "sqrt((h*%.1f)*(h*%.1f) + ((0-e-b)/%.2f)*((0-e-b)/%.2f)) - (%.3f+%.3f*w))"
		+ " + 100*max(0, e + r + max(0, a - %.1f*(1+%.2f*s)))") % [
		C.CELL, C.CELL, C.L1_HEIGHT, C.L1_HEIGHT, C.L1_RADIUS, C.L1_WALL_AMP, C.HALL_WIDEN,
		C.CELL, C.CELL, C.L2_HEIGHT, C.L2_HEIGHT, C.L2_RADIUS, C.L2_WALL_AMP,
		C.GATE_MARGIN, C.HALL_WIDEN]
	var sdf := _expr_node(f, "cave_sum", expr, [["h", tunnels], ["w", wall_n], ["a", c1], ["b", c2],
		["s", hall], ["e", earth], ["r", roof]], Vector2(2000, 300))
	var carve := f.create_node(VoxelGraphFunction.NODE_SDF_SMOOTH_SUBTRACT, Vector2(2200, 300))
	f.set_node_name(carve, "cave_carve")
	f.set_node_param_by_name(carve, "smoothness", 1.0)
	f.add_connection(earth, 0, carve, 0)
	f.add_connection(sdf, 0, carve, 1)
	var out := f.create_node(VoxelGraphFunction.NODE_CUSTOM_OUTPUT, Vector2(2400, 300))
	f.set_node_name(out, "cave_field")
	f.add_connection(carve, 0, out, 0)
	for id in f.get_node_ids():
		f.set_node_default_inputs_autoconnect(id, false)
	f.set("input_definitions", [["x", "InputX", 0], ["y", "InputY", 0], ["z", "InputZ", 0],
		["earth_field", "CustomInput", 0], ["cave_roof", "CustomInput", 0]])
	f.set("output_definitions", [["cave_field", "CustomOutput", 0]])
	print("cuevas: ", error_string(ResourceSaver.save(f, OUT_CAVE)), "  ", expr.length(), " car.")


func _noise_node(f: VoxelGraphFunction, noise: FastNoise2, xyz: Array, pos: Vector2) -> int:
	var n := f.create_node(VoxelGraphFunction.NODE_FAST_NOISE_2_3D, pos)
	f.set_node_param_by_name(n, "noise", noise)
	f.set_node_default_inputs_autoconnect(n, false)
	for a in 3:
		f.add_connection(xyz[a], 0, n, a)
	return n


## El grafo principal se copia como TEXTO cambiando solo las rutas de la base y de las cuevas: cambiar
## la función de un nodo Function por la API borra sus conexiones, y rehacerlas choca con aserciones del
## módulo. Las funciones nuevas tienen los mismos puertos que las que sustituyen.
func _build_main() -> void:
	var text := FileAccess.get_file_as_string(MAIN)
	var lines := text.split("\n")
	# Sin uid propio (el original lo tiene; Godot asigna uno nuevo).
	lines[0] = lines[0].replace(" uid=\"%s\"" % ResourceUID.id_to_text(ResourceLoader.get_resource_uid(MAIN)), "")
	text = "\n".join(lines)
	for pair in [[BASE, OUT_RELIEF], [CAVE, OUT_CAVE]]:
		var uid := ResourceUID.id_to_text(ResourceLoader.get_resource_uid(pair[0]))
		text = text.replace("uid=\"%s\" path=\"%s\"" % [uid, pair[0]], "path=\"%s\"" % pair[1])
		if not ("path=\"%s\"" % pair[1]) in text:
			push_error("no se encontró la referencia a %s" % pair[0])
	var f := FileAccess.open(OUT_MAIN, FileAccess.WRITE)
	f.store_string(text)
	f.close()
	var check: VoxelGeneratorGraph = ResourceLoader.load(OUT_MAIN, "", ResourceLoader.CACHE_MODE_IGNORE)
	print("principal: ", check.compile(), "  conexiones ", check.get_main_function().get_connections().size())


func _neutral(format: int) -> Image:
	return Image.create(4, 2, false, format)
