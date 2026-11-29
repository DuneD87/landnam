extends SceneTree

## Construye el SDF del terreno v2 junto al viejo, sin tocarlo:
## - data/graph_functions/earth_relief.tres: earth_field = relieve grande horneado (PlanetRelief) +
##   octavas 3-6 de la montaña en vivo, solo donde hay montaña.
## - data/graph_functions/cave_field_v2.tres: cave_field con galerías que siguen el relieve y bocas en
##   rampa (ver _build_caves).
## - data/graph_functions/earth_terrain_v2.tres: earth_terrain_terraces con esas dos funciones y el
##   tallado de ríos v2 (river_carve_v2.tres, de tools/build_river_carve_v2.gd: ejecutarlo antes).
##   godot --headless --path . -s res://tools/build_terrain_v2.gd   (-- caves: solo las cuevas)
##
## Por qué así (medido con build/ab/relief_proto.gd, bloques de superficie 16^3): la base vieja cuesta
## ~450 us (6 octavas de ruido celular 3D en cada vóxel) y las cuevas otros ~235 us en todo bloque que
## toque el suelo. El relieve horneado cuesta ~107 us y las octavas finas ~180 más solo en montaña; la
## puerta de profundidad deja que la poda se salte las cuevas en los bloques de superficie.

const BASE := "res://data/graph_functions/earth_terrain_base.tres"
const CAVE := "res://data/graph_functions/cave_field.tres"
const MAIN := "res://data/graph_functions/earth_terrain_terraces.tres"
const OUT_RELIEF := "res://data/graph_functions/earth_relief.tres"
const OUT_CAVE := "res://data/graph_functions/cave_field_v2.tres"
const OUT_MAIN := "res://data/graph_functions/earth_terrain_v2.tres"
const RIVER := "res://data/graph_functions/river_carve.tres"
const OUT_RIVER := "res://data/graph_functions/river_carve_v2.tres"


func _initialize() -> void:
	# "-- caves": solo cave_field_v2.tres (no toca el relieve ni el grafo principal).
	if "caves" in OS.get_cmdline_user_args():
		_build_caves()
		quit()
		return
	_build_relief()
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

	# Octavas 3-6 del mismo ruido de montaña: misma semilla por octava (FastNoise2 suma 1 por octava),
	# frecuencia de la tercera octava, 4 octavas. Amplitud: la parte de esas octavas en la suma
	# normalizada de 6, por los 250 m de la montaña.
	var detail_noise: Resource = mountains.duplicate()
	detail_noise.seed = int(mountains.seed) + PlanetRelief.BAKED_OCTAVES
	detail_noise.period = float(mountains.period) / pow(float(mountains.fractal_lacunarity), PlanetRelief.BAKED_OCTAVES)
	detail_noise.fractal_octaves = int(mountains.fractal_octaves) - PlanetRelief.BAKED_OCTAVES
	var det := f.create_node(VoxelGraphFunction.NODE_FAST_NOISE_2_3D, Vector2(-250, 350))
	f.set_node_name(det, "relief_detail")
	f.set_node_param(det, 0, detail_noise)
	f.add_connection(x, 0, det, 0)
	f.add_connection(y, 0, det, 1)
	f.add_connection(z, 0, det, 2)
	var damp := f.create_node(VoxelGraphFunction.NODE_MULTIPLY, Vector2(-50, 350))
	f.set_node_name(damp, "relief_detail_amplitude")
	f.set_node_default_input_by_name(damp, "b", PlanetRelief.detail_amplitude(mountains))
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


## --- Cuevas: galerías que siguen el relieve ---
## Antes (cave_field.tres) eran las aristas de una red de Voronoi 3D: la franja jugable (30-100 m de
## hondo) la cortaba en trozos sueltos y solo salía al exterior el que pasaba por una boca, así que la
## mayoría quedaban cerradas. Ahora son los bordes de las celdas de Voronoi SOBRE LA ESFERA (ruido
## celular F2-F1 en el punto proyectado a radio PLANET_RADIUS): una red de galerías casi horizontales
## de una sola pieza, a CAVE_DEPTH ± CAVE_DEPTH_VAR metros bajo la superficie. Toda galería conecta
## con todas, y en las zonas de boca la galería sube en rampa hasta salir fuera.
const PLANET_RADIUS := 30000.0          # planet_earth.json: solo fija la escala de la proyección
const CAVE_CELL := 900.0                # periodo del ruido celular: celdas de ~800 m entre galerías
const CAVE_WARP_PERIOD := 437.5
const CAVE_WARP_AMP := 35.0
const CAVE_RADIUS := 8.75               # radio horizontal (×1,75 del de antes: 5)
const CAVE_WALL_AMP := 6.125            # rugosidad de pared (×1,75: 3,5), periodo 25 como antes
const CAVE_HEIGHT := 0.7                # alto / ancho de la galería
const CAVE_DEPTH := 50.0                # centro de la galería bajo la superficie
const CAVE_DEPTH_VAR := 9.0             # sube y baja ± esto (ruido de periodo CAVE_DEPTH_PERIOD)
const CAVE_DEPTH_PERIOD := 600.0
## Roca que el gate siempre deja sobre el centro de la galería: más que el techo más alto (0,7 ×
## 14,9 m), para que no lo aplane; y con CAVE_DEPTH - CAVE_DEPTH_VAR - esto = 29 m la poda sigue
## saltándose las cuevas en los bloques de superficie (lo que medía la puerta de 30 m de antes).
const CAVE_GATE_MARGIN := 12.0
## Zonas de boca: suma de MOUTH_WAVES senos 3D de longitud de onda MOUTH_WAVELENGTH en direcciones
## fijas (no ruido: su rango se acota bien por bloque y la poda sabe que fuera de ellas no hay boca).
## Entre q = MOUTH_Q0 y MOUTH_Q1 la galería sube suave de su hondura a la superficie.
const MOUTH_WAVES := 6
const MOUTH_WAVELENGTH := 900.0
const MOUTH_Q0 := 2.2
const MOUTH_Q1 := 3.6
const MOUTH_SEED := 909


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
		f.set_node_default_input_by_name(m, "b", PLANET_RADIUS)
		f.add_connection(nrm, a, m, 0)
		proj.append(m)
	# Serpenteo: las tres FastNoise2 de cave_mask (periodo ×1,75).
	var warped: Array[int] = []
	for a in 3:
		var src: FastNoise2 = mask.get_node_param(mask.find_node_by_name("cave_warp_%d" % a), 0)
		var nz: FastNoise2 = src.duplicate()
		nz.period = CAVE_WARP_PERIOD
		var n := _noise_node(f, nz, proj, Vector2(600, a * 100))
		var amp := f.create_node(VoxelGraphFunction.NODE_MULTIPLY, Vector2(800, a * 100))
		f.set_node_default_input_by_name(amp, "b", CAVE_WARP_AMP)
		f.add_connection(n, 0, amp, 0)
		var add := f.create_node(VoxelGraphFunction.NODE_ADD, Vector2(1000, a * 100))
		f.add_connection(proj[a], 0, add, 0)
		f.add_connection(amp, 0, add, 1)
		warped.append(add)
	# Distancia a la galería: F2-F1 (las caras de Voronoi; cortadas por la esfera, una red de curvas).
	var cell: FastNoise2 = (mask.get_node_param(mask.find_node_by_name("cave_tunnels"), 0) as FastNoise2).duplicate()
	cell.period = CAVE_CELL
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
	dn.period = CAVE_DEPTH_PERIOD
	dn.fractal_type = 1
	dn.fractal_octaves = 2
	var depth_n := _noise_node(f, dn, proj, Vector2(1200, 500))
	f.set_node_name(depth_n, "cave_depth_noise")
	# Zonas de boca.
	var rng := RandomNumberGenerator.new()
	rng.seed = MOUTH_SEED
	var k := TAU / MOUTH_WAVELENGTH
	var terms := PackedStringArray()
	for i in MOUTH_WAVES:
		var d := Vector3(rng.randfn(), rng.randfn(), rng.randfn()).normalized() * k
		# Sin menos unario: el parser de Expression no lo admite.
		terms.append("sin(%.4f%s%.7f*px%s%.7f*py%s%.7f*pz)" % [rng.randf() * TAU,
			"-" if d.x < 0 else "+", absf(d.x), "-" if d.y < 0 else "+", absf(d.y),
			"-" if d.z < 0 else "+", absf(d.z)])
	var mouth := f.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(1200, 700))
	f.set_node_name(mouth, "cave_mouth")
	f.set_node_param(mouth, 0, "clamp((%s-%.3f)/%.3f,0,1)" % ["+".join(terms), MOUTH_Q0, MOUTH_Q1 - MOUTH_Q0])
	f.set_expression_node_inputs(mouth, PackedStringArray(["px", "py", "pz"]))
	for a in 3:
		f.add_connection(proj[a], 0, mouth, a)
	# t -> smoothstep -> m
	var sm := f.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(1400, 700))
	f.set_node_param(sm, 0, "t*t*(3-2*t)")
	f.set_expression_node_inputs(sm, PackedStringArray(["t"]))
	f.add_connection(mouth, 0, sm, 0)
	# Galería y gate.
	var sdf := f.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2(1700, 300))
	f.set_node_name(sdf, "cave_sum")
	var expr := ("sqrt((h*%.1f)*(h*%.1f) + ((0 - e - (%.1f+%.1f*n)*(1-m))/%.2f)*((0 - e - (%.1f+%.1f*n)*(1-m))/%.2f))"
		+ " - (%.3f+%.3f*w) + 100*max(0, e + r + max(0, (%.1f+%.1f*n)*(1-m) - %.1f))") % [
		CAVE_CELL, CAVE_CELL, CAVE_DEPTH, CAVE_DEPTH_VAR, CAVE_HEIGHT, CAVE_DEPTH, CAVE_DEPTH_VAR, CAVE_HEIGHT,
		CAVE_RADIUS, CAVE_WALL_AMP, CAVE_DEPTH, CAVE_DEPTH_VAR, CAVE_GATE_MARGIN]
	f.set_node_param(sdf, 0, expr)
	f.set_expression_node_inputs(sdf, PackedStringArray(["h", "w", "n", "m", "e", "r"]))
	f.add_connection(tunnels, 0, sdf, 0)
	f.add_connection(wall_n, 0, sdf, 1)
	f.add_connection(depth_n, 0, sdf, 2)
	f.add_connection(sm, 0, sdf, 3)
	f.add_connection(earth, 0, sdf, 4)
	f.add_connection(roof, 0, sdf, 5)
	var carve := f.create_node(VoxelGraphFunction.NODE_SDF_SMOOTH_SUBTRACT, Vector2(1900, 300))
	f.set_node_name(carve, "cave_carve")
	f.set_node_param_by_name(carve, "smoothness", 1.0)
	f.add_connection(earth, 0, carve, 0)
	f.add_connection(sdf, 0, carve, 1)
	var out := f.create_node(VoxelGraphFunction.NODE_CUSTOM_OUTPUT, Vector2(2100, 300))
	f.set_node_name(out, "cave_field")
	f.add_connection(carve, 0, out, 0)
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
	for pair in [[BASE, OUT_RELIEF], [CAVE, OUT_CAVE], [RIVER, OUT_RIVER]]:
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
