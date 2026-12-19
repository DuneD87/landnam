class_name PlanetRelief extends RefCounted
const LavaField = preload("res://scripts/planet/volcano/lava_field.gd")

## Relieve grande del terreno v2 (data/graph_functions/earth_relief.tres), horneado en mapas esféricos.
##
## earth_terrain_base.tres deforma las coordenadas del ruido continental en los tres ejes
## con simplex de dos escalas y suaviza la franja costera a 50 m bajo el radio nominal.
## Ese trabajo, las dos primeras octavas celulares y las aristas de montaña se hornean una vez.
## En vivo solo quedan la lectura del mapa y las crestas de simplex en zonas montañosas.
##
## Se guarda en user://maps/<planeta>_relief.bin con una clave que incluye la huella del
## grafo fuente. El mapa del mundo y los cauces dependen también de esa huella.

const RELIEF_NODE := "relief_map"
const MASK_NODE := "relief_mask_map"
## Factor de la lectura de la máscara: (esfera - muestra) / F devuelve el valor del píxel con un rango
## por bloque casi exacto (la resta de la esfera solo lo ensancha tamaño_del_bloque / F).
const MASK_FACTOR := 1.0e6
## Octavas celulares horneadas. El detalle conserva la amplitud restante de la suma original.
const BAKED_OCTAVES := 2
## Multiplicador de la montaña en la base (nodo Multiply detrás de mountains_masked).
const MOUNTAIN_AMPLITUDE := 250.0

const SOURCE := "res://data/graph_functions/earth_terrain_base.tres"
const RELIEF_SIZE := Vector2i(8192, 4096)
const MASK_SIZE := Vector2i(4096, 2048)
## Alturas horneadas en [-H_RANGE, H_RANGE] m sobre el radio, incluidas las cumbres.
const H_RANGE := 1500.0
const FILE_VERSION := 5
const CONE_FRACTION := 0.55

## Último relieve preparado por setup(), para enchufarlo también en los grafos de vegetación.
static var last_data: Dictionary = {}


## Suma de gain^i para i en [0, n): la normalización de FastNoise2 en FBm y Ridged.
static func _gain_sum(gain: float, n: int) -> float:
	var s := 0.0
	for i in n:
		s += pow(gain, i)
	return s


## Amplitud en metros del ruido de detalle (octavas BAKED_OCTAVES.. de la montaña con su propia
## normalización) para que valga lo mismo que esas octavas dentro de la suma de todas.
static func detail_amplitude(mountains: Resource) -> float:
	var g := float(mountains.fractal_gain)
	var n := int(mountains.fractal_octaves)
	return MOUNTAIN_AMPLITUDE * pow(g, BAKED_OCTAVES) * _gain_sum(g, n - BAKED_OCTAVES) / _gain_sum(g, n)


## Hornea (o lee del caché) y enchufa los mapas en el grafo. Devuelve true si el grafo lleva relieve
## horneado y se ha parcheado (hay que recompilar).
static func setup(generator: VoxelGeneratorGraph, radius: float, cache_name: String, climate: ClimateField = null) -> bool:
	var functions := _functions(generator)
	if _owner(functions, RELIEF_NODE) == null:
		return false
	var path := "user://maps/%s_relief.bin" % cache_name
	var key := _cache_key(radius)
	var data := _load(path, key)
	if data.is_empty():
		var t := Time.get_ticks_msec()
		data = bake(radius)
		_save(path, key, data)
		print("[relief] horneado en %.1f s" % ((Time.get_ticks_msec() - t) / 1000.0))
	# El caché guarda la base intacta. Solo se modifican los texeles de los
	# conos antes de hornear cauces, rutas, poblados y máscaras de superficie.
	if climate != null:
		for i in climate.volcanic.size():
			_raise_cone(data.relief, radius, climate.volcanic[i], climate.vents[i])
	apply(functions, data, radius)
	last_data = data
	return true


## Cono estriado con una caldera más baja que su borde. El mapa de
## SdfSphereHeightmap usa v = 0.5 - (y³ + y) / 4, no latitud lineal.
static func _raise_cone(image: Image, radius: float, focus: Vector4, rim: float) -> void:
	var axis := Vector3(focus.x, focus.y, focus.z).normalized()
	var width := image.get_width()
	var height := image.get_height()
	var size := focus.w * CONE_FRACTION
	var tangent := LavaField.frame(axis)
	var angle := 1.25 * size / radius
	var lat := asin(axis.y)
	var north := sin(minf(PI * 0.5, lat + angle))
	var south := sin(maxf(-PI * 0.5, lat - angle))
	var y0 := floori(height * (0.5 - (north * north * north + north) * 0.25))
	var y1 := ceili(height * (0.5 - (south * south * south + south) * 0.25))
	var x0 := roundi(width * (0.5 - atan2(axis.z, axis.x) / TAU))
	var arc := PI if absf(lat) + angle >= PI * 0.5 else asin(sin(angle) / cos(lat))
	var dx := ceili(width * arc / TAU)
	var east := Vector3(axis.z, 0, -axis.x).normalized()
	var up := axis.cross(east)
	var rough := ClimateField.make_noise(340.0, 6703)
	var fine := ClimateField.make_noise(102.0, 6709)
	var columns := mini(dx * 2 + 1, width)
	for y in range(y0, mini(y1 + 1, height)):
		# Inversa de la proyección cúbica, una vez por fila.
		var ny := 2.0 / sqrt(3.0) * sinh(asinh(3.0 * sqrt(3.0) * (1.0 - 2.0 * y / height)) / 3.0)
		var horizontal := sqrt(maxf(0.0, 1.0 - ny * ny))
		for ix in range(x0 - dx, x0 - dx + columns):
			var x := posmod(ix, width)
			var lon := (0.5 - float(x) / width) * TAU
			var p := Vector3(horizontal * cos(lon), ny, horizontal * sin(lon)) * radius
			var d := p.distance_to(axis * radius) / size
			if d >= 1.25:
				continue
			var a := atan2(p.dot(east), p.dot(up))
			var n := rough.get_noise_3d(p.x, p.y, p.z)
			var grit := fine.get_noise_3d(p.x, p.y, p.z)
			d *= 1.0 + 0.085 * sin(5.0 * a) + 0.04 * cos(9.0 * a) + 0.055 * n
			if d >= 1.0:
				continue
			var base := (image.get_pixel(x, y).r * 2.0 - 1.0) * H_RANGE
			var flank := pow(clampf((1.0 - d) / 0.82, 0.0, 1.0), 1.65)
			var crater := 1.0 - smoothstep(0.07, 0.18, d)
			var ridges := sin(23.0 * a + n * 1.8) * smoothstep(0.14, 0.35, d)
			var peak := rim * (1.0 - 0.42 * crater) + 28.0 * n + 12.0 * grit + 32.0 * ridges
			var h := lerpf(base, peak, flank)
			var point := Vector2(p.dot(tangent.x), p.dot(tangent.z))
			h = LavaField.carve(focus, rim, point, point.length() / size, h)
			image.set_pixel(x, y, Color(0.5 + h / (2.0 * H_RANGE), 0, 0))


static func apply(functions: Array, data: Dictionary, radius: float) -> void:
	var fn := _owner(functions, RELIEF_NODE)
	var node := fn.find_node_by_name(RELIEF_NODE)
	fn.set_node_param(node, 0, data.relief)
	fn.set_node_param(node, 1, radius - H_RANGE)
	fn.set_node_param(node, 2, 2.0 * H_RANGE)
	var mfn := _owner(functions, MASK_NODE)
	if mfn != null:
		var mnode := mfn.find_node_by_name(MASK_NODE)
		mfn.set_node_param(mnode, 0, data.mask)
		mfn.set_node_param(mnode, 1, radius)
		mfn.set_node_param(mnode, 2, MASK_FACTOR)


## Hornea el relieve y la máscara con el grafo de la base vieja, envuelto como función (sus ruidos
## toman x, y, z por conexión automática a las entradas de la función).
##
## La base vieja evalúa el ruido en el punto 3D, así que su superficie está donde h = -perfil(d * (R + h)),
## no donde h = -perfil(d * R). El horneado itera esa condición (BAKE_ITERATIONS evaluaciones más) para
## que el relieve horneado caiga donde caía el viejo también en las montañas.
static func bake(radius: float) -> Dictionary:
	var relief_gen := _iterated(radius, null)
	relief_gen.compile()
	var relief := Image.create(RELIEF_SIZE.x, RELIEF_SIZE.y, false, Image.FORMAT_RF)
	relief_gen.bake_sphere_heightmap(relief, radius, -H_RANGE, H_RANGE)

	# Máscara de montaña (0-1) en el mismo punto convergido: el horneado guarda -sdf = continent_mask.
	var mf := _source_copy(radius)
	var out := mf.find_node_by_name("earth_field")
	for c in mf.get_connections():
		if c.dst_node_id == out:
			mf.remove_connection(c.src_node_id, c.src_port_index, out, c.dst_port_index)
	var neg := mf.create_node(VoxelGraphFunction.NODE_MULTIPLY, Vector2.ZERO)
	mf.set_node_default_input_by_name(neg, "b", -1.0)
	mf.add_connection(mf.find_node_by_name("continent_mask"), 0, neg, 0)
	mf.add_connection(neg, 0, out, 0)
	var mask_gen := _iterated(radius, mf)
	mask_gen.compile()
	var mask := Image.create(MASK_SIZE.x, MASK_SIZE.y, false, Image.FORMAT_R8)
	mask_gen.bake_sphere_heightmap(mask, radius, 0.0, 1.0)
	return {"relief": relief, "mask": mask}


const BAKE_ITERATIONS := 2


## Generador para hornear a radio R: evalúa el relieve reducido (BAKED_OCTAVES) en p, y luego otra vez
## en p * (R + h) / R con la altura h estimada, BAKE_ITERATIONS veces. Con e_i = salida de la evaluación
## i, la altura base tras la iteración n es -(e_0 + ... + e_n). Al hornear las alturas se añaden
## las aristas a esa base. Para la máscara se evalúa 'final' en el punto convergido.
static func _iterated(radius: float, final: VoxelGraphFunction) -> VoxelGeneratorGraph:
	var gen := VoxelGeneratorGraph.new()
	var m := gen.get_main_function()
	var xyz := [m.create_node(VoxelGraphFunction.NODE_INPUT_X, Vector2.ZERO),
		m.create_node(VoxelGraphFunction.NODE_INPUT_Y, Vector2.ZERO),
		m.create_node(VoxelGraphFunction.NODE_INPUT_Z, Vector2.ZERO)]
	var total := -1
	for i in BAKE_ITERATIONS + 2:
		var last := i == BAKE_ITERATIONS + 1
		if last and final == null:
			break
		var fn := final if last else _reduced_relief(radius)
		var f := m.create_function_node(fn, Vector2.ZERO)
		for axis in 3:
			if total < 0:
				m.add_connection(xyz[axis], 0, f, axis)
			else:
				# p * (1 - suma / R)
				var k := m.create_node(VoxelGraphFunction.NODE_MULTIPLY, Vector2.ZERO)
				m.set_node_default_input_by_name(k, "b", -1.0 / radius)
				m.add_connection(total, 0, k, 0)
				var k1 := m.create_node(VoxelGraphFunction.NODE_ADD, Vector2.ZERO)
				m.set_node_default_input_by_name(k1, "b", 1.0)
				m.add_connection(k, 0, k1, 0)
				var q := m.create_node(VoxelGraphFunction.NODE_MULTIPLY, Vector2.ZERO)
				m.add_connection(xyz[axis], 0, q, 0)
				m.add_connection(k1, 0, q, 1)
				m.add_connection(q, 0, f, axis)
		if last:
			total = f
			break
		if total < 0:
			total = f
		else:
			var add := m.create_node(VoxelGraphFunction.NODE_ADD, Vector2.ZERO)
			m.add_connection(total, 0, add, 0)
			m.add_connection(f, 0, add, 1)
			total = add
	if final == null:
		total = _with_ridges(m, xyz, total)
	var o := m.create_node(VoxelGraphFunction.NODE_OUTPUT_SDF, Vector2.ZERO)
	m.add_connection(total, 0, o, 0)
	return gen


## Las aristas se muestrean una sola vez sobre la esfera nominal. Así, al levantar una
## cumbre, la siguiente iteración de altura no puede desplazar su cresta hacia un valle.
static func _with_ridges(m: VoxelGraphFunction, xyz: Array, base: int) -> int:
	var noise := FastNoise2.new()
	noise.noise_type = FastNoise2.TYPE_SIMPLEX
	noise.seed = 856
	noise.period = 1400.0
	noise.fractal_type = FastNoise2.FRACTAL_RIDGED
	noise.fractal_octaves = 3
	noise.fractal_lacunarity = 2.35
	noise.fractal_gain = 0.46
	var ridge := m.create_node(VoxelGraphFunction.NODE_FAST_NOISE_2_3D, Vector2.ZERO)
	m.set_node_param(ridge, 0, noise)
	for axis in 3:
		m.add_connection(xyz[axis], 0, ridge, axis)

	# La altura sobre el mar es 50 - base. Transición desde 75 m hasta 340 m.
	var weight := m.create_node(VoxelGraphFunction.NODE_SMOOTHSTEP, Vector2.ZERO)
	m.set_node_param(weight, 0, -25.0)
	m.set_node_param(weight, 1, -290.0)
	m.add_connection(base, 0, weight, 0)

	# El término cuadrático acentúa la punta y suaviza el fondo de los valles.
	# Restar al SDF eleva la superficie. Para n = 1 se añaden hasta 196 m.
	var peaks := m.create_node(VoxelGraphFunction.NODE_EXPRESSION, Vector2.ZERO)
	m.set_node_param(peaks, 0, "base - w * n * (140 + 56 * n)")
	m.set_expression_node_inputs(peaks, PackedStringArray(["base", "w", "n"]))
	m.add_connection(base, 0, peaks, 0)
	m.add_connection(weight, 0, peaks, 1)
	m.add_connection(ridge, 0, peaks, 2)
	return peaks


## La base con BAKED_OCTAVES octavas de montaña. La normalización de FastNoise2 depende del número de
## octavas; se compensa en el multiplicador de la montaña para que valgan lo mismo que dentro de las 6.
static func _reduced_relief(radius: float) -> VoxelGraphFunction:
	var rf := _source_copy(radius)
	var rnoise_id := rf.find_node_by_name("fast_noise_mountains")
	var rnoise: Resource = rf.get_node_param(rnoise_id, 0)
	var n := int(rnoise.fractal_octaves)
	var g := float(rnoise.fractal_gain)
	rnoise.fractal_octaves = BAKED_OCTAVES
	var amp_id := _downstream(rf, rf.find_node_by_name("mountains_masked"))
	rf.set_node_default_input_by_name(amp_id, "b",
		MOUNTAIN_AMPLITUDE * _gain_sum(g, BAKED_OCTAVES) / _gain_sum(g, n))
	return rf


## Copia de la base con el radio del planeta en sus esferas.
static func _source_copy(radius: float) -> VoxelGraphFunction:
	var f: VoxelGraphFunction = load(SOURCE).duplicate_deep(Resource.DEEP_DUPLICATE_ALL)
	for id in f.get_node_ids():
		if f.get_node_type_id(id) == VoxelGraphFunction.NODE_SDF_SPHERE:
			f.set_node_default_input_by_name(id, "radius", radius)
	return f


## Generador X, Y, Z -> función -> SDF.
static func _wrap(fn: VoxelGraphFunction) -> VoxelGeneratorGraph:
	var gen := VoxelGeneratorGraph.new()
	var m := gen.get_main_function()
	var x := m.create_node(VoxelGraphFunction.NODE_INPUT_X, Vector2.ZERO)
	var y := m.create_node(VoxelGraphFunction.NODE_INPUT_Y, Vector2.ZERO)
	var z := m.create_node(VoxelGraphFunction.NODE_INPUT_Z, Vector2.ZERO)
	var f := m.create_function_node(fn, Vector2.ZERO)
	var o := m.create_node(VoxelGraphFunction.NODE_OUTPUT_SDF, Vector2.ZERO)
	m.add_connection(x, 0, f, 0)
	m.add_connection(y, 0, f, 1)
	m.add_connection(z, 0, f, 2)
	m.add_connection(f, 0, o, 0)
	return gen


## Primer nodo que recibe la salida de 'node_id'.
static func _downstream(fn: VoxelGraphFunction, node_id: int) -> int:
	for c in fn.get_connections():
		if c.src_node_id == node_id:
			return c.dst_node_id
	return -1


static func _cache_key(radius: float) -> String:
	return "v%d|r%.3f|%s|%s|%d|%d|%.1f|%s" % [FILE_VERSION, radius, str(RELIEF_SIZE), str(MASK_SIZE),
		BAKED_OCTAVES, BAKE_ITERATIONS, H_RANGE, resource_fingerprint(SOURCE)]


static func _load(path: String, key: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null or f.get_var() != key:
		return {}
	var relief := Image.create_from_data(RELIEF_SIZE.x, RELIEF_SIZE.y, false, Image.FORMAT_RF,
		f.get_buffer(RELIEF_SIZE.x * RELIEF_SIZE.y * 4))
	var mask := Image.create_from_data(MASK_SIZE.x, MASK_SIZE.y, false, Image.FORMAT_R8,
		f.get_buffer(MASK_SIZE.x * MASK_SIZE.y))
	return {"relief": relief, "mask": mask}


static func _save(path: String, key: String, data: Dictionary) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		push_warning("[relief] no se pudo guardar el caché en %s" % path)
		return
	f.store_var(key)
	f.store_buffer((data.relief as Image).get_data())
	f.store_buffer((data.mask as Image).get_data())


static func _functions(generator: VoxelGeneratorGraph) -> Array:
	return _functions_of(generator.get_main_function())


## La función y todas sus subfunciones.
static func _functions_of(main: VoxelGraphFunction) -> Array:
	var out: Array = [main]
	_gather(main, out)
	return out


static func _gather(fn: VoxelGraphFunction, acc: Array) -> void:
	for id in fn.get_node_ids():
		if fn.get_node_type_id(id) != VoxelGraphFunction.NODE_FUNCTION:
			continue
		var sub = fn.get_node_param(id, 0)
		if sub is VoxelGraphFunction and not acc.has(sub):
			acc.append(sub)
			_gather(sub, acc)


static func _owner(functions: Array, node_name: String) -> VoxelGraphFunction:
	for fn in functions:
		if fn.find_node_by_name(node_name) > 0:
			return fn
	return null


## Ruta y contenido de un recurso y de todo lo que arrastra, en orden estable. Por contenido y no
## por fecha: un checkout o un guardado sin cambios no tira el caché (y los ~7 s de ríos), y en un
## build exportado, donde la fecha de lo empaquetado no dice nada, una actualización del terreno sí.
static func resource_fingerprint(path: String) -> String:
	var seen := {}
	var pending: Array[String] = [path]
	var parts := PackedStringArray()
	while not pending.is_empty():
		var p: String = pending.pop_back()
		if p == "" or seen.has(p):
			continue
		seen[p] = true
		# La base horneada se inyecta al cargar. También determina ríos, sendas y poblados.
		if p == "res://data/graph_functions/earth_relief.tres":
			pending.append(SOURCE)
			parts.append("relief-v%d" % FILE_VERSION)
		parts.append("%s@%s" % [p, _content_hash(p)])
		for dep in ResourceLoader.get_dependencies(p):
			# El formato de cada dependencia varía ("uid::tipo::ruta", "ruta::tipo"...): se busca
			# el trozo que es una ruta de recurso en vez de asumir una posición.
			for slice in dep.split("::"):
				if slice.begins_with("res://"):
					pending.append(slice)
	parts.sort()
	return "|".join(parts)


## md5 del fichero. Al exportar, el .tres puede quedar convertido a binario detrás de un .remap y
## el original no existe en el paquete: entonces se hashea el fichero al que apunta.
static func _content_hash(path: String) -> String:
	if FileAccess.file_exists(path):
		return FileAccess.get_md5(path)
	var remap := ConfigFile.new()
	if remap.load(path + ".remap") == OK:
		var target := str(remap.get_value("remap", "path", ""))
		if target != "" and FileAccess.file_exists(target):
			return FileAccess.get_md5(target)
	return ""
