extends Node

## godot --headless --path . res://tests/planet/benchmark_terrain.tscn
## Mediana de tres pasadas de bloques de superficie de 16³ con el grafo real.
## La preparación, el muestreo de centros y la comprobación de ríos quedan fuera del reloj.

const COUNT := 1024
var _point := VoxelBuffer.new()
var _ground: VoxelGeneratorGraph


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var parser := PlanetParser.new(null)
	parser.load_config("res://data/planet/planet_earth.json")
	var terrain := VoxelLodTerrain.new()
	var planet := Planet.new(terrain)
	planet.definition = parser.definition
	planet.radius = parser.radius
	planet.water_radius = parser.water_level
	planet.has_water = parser.has_water
	planet.entity_id = "bench_terrain"
	planet.shader_material = null
	planet.setup_voxel_generator()
	_ground = planet.ground.generator
	_point.set_channel_depth(VoxelBuffer.CHANNEL_SDF, VoxelBuffer.DEPTH_32_BIT)
	_point.create(1, 1, 1)
	var centers := PackedVector3Array()
	# Espiral de Fibonacci. Las mismas direcciones en cada versión, aunque cambie la cota.
	for i in COUNT:
		var y := 2.0 * (i + 0.5) / COUNT - 1.0
		var r := sqrt(1.0 - y * y)
		var dir := Vector3(r * cos(i * 2.39996323), y, r * sin(i * 2.39996323))
		var p := dir * planet.radius
		for j in 3:
			p -= dir * _sdf(p)
		centers.append(p)
	var block := VoxelBuffer.new()
	block.create(16, 16, 16)
	var times := {0: [], 2: [], 4: [], 6: []}
	var generator := terrain.generator
	for trial in 3:
		for lod: int in times:
			var start := Time.get_ticks_usec()
			for p in centers:
				generator.generate_block(block, Vector3i(p) - Vector3i.ONE * (8 << lod), lod)
			times[lod].append(float(Time.get_ticks_usec() - start) / COUNT)
	for lod: int in times:
		times[lod].sort()
		print("LOD %d: %.1f us/bloque (%d bloques por pasada)" % [lod, times[lod][1], COUNT])
	var rivers := planet.get_river_network()
	var ok := _check_rivers(rivers, planet.radius - planet.water_radius)
	if ok and rivers.has("pool_start"):
		ok = _check_pools(rivers) and _check_water_mesh(rivers, terrain.get_node("RiverWater"))
		for lod in 3:
			ok = _check_bank_meshes(rivers, generator, lod) and ok
	planet.free()
	terrain.free()
	parser.free()
	get_tree().quit(0 if ok else 1)


func _sdf(p: Vector3) -> float:
	_ground.generate_block(_point, Vector3i(p.round()), 0)
	return _point.get_voxel_f(0, 0, 0, VoxelBuffer.CHANNEL_SDF)


func _node_key(x: float, y: float, width: int) -> Vector2i:
	return Vector2i(posmod(roundi(x * 64.0), width * 64), roundi(y * 64.0))


func _check_pools(field: Dictionary) -> bool:
	var seg: PackedFloat32Array = field.seg
	var hs: Vector2i = field.hydro_size
	var starts := {}
	var first := int(field.pool_start) * 8
	for i in range(0, first, 8):
		starts[_node_key(seg[i], seg[i + 1], hs.x)] = i
	for i in range(0, first, 8):
		starts.erase(_node_key(seg[i + 2], seg[i + 3], hs.x))
	var count := starts.size()
	for i in range(first, seg.size(), 16):
		var tip := RiverField.hydro_dir(seg[i], seg[i + 1], hs.x, hs.y)
		var center := RiverField.hydro_dir(seg[i + 2], seg[i + 3], hs.x, hs.y)
		if absf(RiverField.level_at(field, tip) - RiverField.level_at(field, center)) > 0.05:
			push_error("Laguna inclinada en el tramo %d" % (i / 8))
			return false
		var key := _node_key(seg[i + 10], seg[i + 11], hs.x)
		if not starts.has(key):
			return false
		var outlet: int = starts[key]
		if seg[i + 4] != seg[outlet + 4] or seg[i + 15] != seg[outlet + 6] or seg[i + 7] < 2.0 * seg[i + 15]:
			return false
		starts.erase(key)
	print("CABECERAS: %d lagunas conectadas, %d nacimientos sin laguna" % [count - starts.size(), starts.size()])
	return count > 0 and starts.is_empty()


## Comprobar el recorte sobre los colores que devuelve ArrayMesh, ya cuantizados.
## Los centros de los triángulos también cuentan. Una celda parcialmente mojada
## puede asomar por la cara exterior de la ribera aunque su eje esté bien. Las celdas de los saltos
## quedan fuera: allí la orilla se mide contra los cauces y no contra la imagen de distancias.
func _check_water_mesh(field: Dictionary, water: RiverWater) -> bool:
	var fade := water._bank_fade
	var dist: Image = field.dist
	var size := Vector2(dist.get_size())
	var bank := float(field.bank_width)
	var wet := 0
	var dry := 0
	var leaks := 0
	var gaps := 0
	var mouth := 0
	var inland := 0
	var falls := 0
	for part: MeshInstance3D in water.get_children():
		if part.material_override != OceanSystem.SURFACE_MATERIAL \
				or part.get_instance_shader_parameter(&"river_bank_fade") != fade:
			push_error("La malla del río no comparte el material del mar o ha perdido el recorte")
			return false
		var arrays := part.mesh.surface_get_arrays(0)
		var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
		var color: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var fine: Dictionary = water._detail._sources[part][2] if water._detail._sources.has(part) else {}
		var falling := {}
		for face: int in fine:
			for q in 3:
				falling[indices[face + q]] = true
		falls += fine.size()
		for i in uv.size() + indices.size() / 3:
			if falling.has(i) if i < uv.size() else fine.has((i - uv.size()) * 3):
				continue
			var p: Vector2
			var alpha: float
			if i < uv.size():
				p = uv[i]
				alpha = color[i].a
				var level := (part.position + vertices[i]).length() - float(field.sea_radius)
				var expected := clampf(level / RiverWater.MOUTH_HEIGHT, 0.0, 1.0)
				# Un paso de la cuantización y el redondeo de unas posiciones de 30 km.
				if absf(color[i].b - expected) > 1.5 / 255.0:
					push_error("La transición al mar no sigue la cota del agua")
					return false
				if color[i].b >= 1.0:
					inland += 1
				elif color[i].b > 0.0:
					mouth += 1
			else:
				var j := (i - uv.size()) * 3
				var a := indices[j]
				var b := indices[j + 1]
				var c := indices[j + 2]
				p = (uv[a] + uv[b] + uv[c]) / 3.0
				alpha = (color[a].a + color[b].a + color[c].a) / 3.0
			var edge := (1.0 - RiverField.sample(dist, p / size)) * float(field.carve_range)
			var mask := 1.0 - smoothstep(fade.x, fade.y, (1.0 - alpha) * 4.0)
			if edge >= bank:
				dry += 1
				leaks += int(mask > 0.0)
			elif lerpf(-field.channel_depth, field.bank_height, smoothstep(0.0, bank, edge)) <= 0.0:
				wet += 1
				gaps += int(mask < 1.0)
	print("RECORTE: %d de %d muestras fuera de la ribera visibles, %d de %d mojadas recortadas" % [
		leaks, dry, gaps, wet])
	print("SALTOS: %d caras en celdas partidas" % falls)
	print("MATERIAL: %d vértices de transición al mar y %d de interior" % [mouth, inland])
	return dry > 0 and wet > 0 and leaks == 0 and gaps == 0 and mouth > 0 and inland > 0 and falls > 0


## Leer los pesos interpolados de la malla, igual que el filtro de instancias.
## Comprobar la profundidad de forma independiente con el grafo sin cuevas.
func _check_bank_meshes(field: Dictionary, generator: VoxelGenerator, lod: int) -> bool:
	var step := 1 << lod
	var mesher := VoxelMesherTransvoxel.new()
	mesher.texturing_mode = VoxelMesherTransvoxel.TEXTURES_MIXEL4_S4
	var buf := VoxelBuffer.new()
	var pad := mesher.get_minimum_padding()
	var side := 16 + pad + mesher.get_maximum_padding()
	buf.create(side, side, side)
	var seg: PackedFloat32Array = field.seg
	var hs: Vector2i = field.hydro_size
	var banks := 0
	var caves := 0
	var leaks := 0
	for i in range(0, seg.size(), 8 * 97):
		var a := RiverField.hydro_dir(seg[i], seg[i + 1], hs.x, hs.y)
		var b := RiverField.hydro_dir(seg[i + 2], seg[i + 3], hs.x, hs.y)
		var across := a.cross(b).normalized()
		for sign_x: float in [-1.0, 1.0]:
			var up := (a * float(field.radius) + across * (seg[i + 6] + 9.0) * sign_x).normalized()
			var surface := up * (float(field.sea_radius) + RiverField.level_at(field, up))
			for depth: float in [0.0, 50.0]:
				var pos := Vector3i((surface - up * depth).round()) - Vector3i.ONE * 8 * step
				generator.generate_block(buf, pos - Vector3i.ONE * pad * step, lod)
				var mesh := mesher.build_mesh(buf, [])
				if mesh == null or mesh.get_surface_count() == 0:
					continue
				var arrays := mesh.surface_get_arrays(0)
				var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
				var packed: PackedFloat32Array = arrays[Mesh.ARRAY_CUSTOM1]
				var data := packed.to_byte_array().to_int32_array()
				for v in vertices.size():
					var eligible := false
					for slot in 4:
						if ((data[2 * v] >> (slot * 8)) & 255) == UndergroundDepth.LAYER:
							eligible = ((data[2 * v + 1] >> (slot * 8)) & 255) > VegetationGenerators.CAVE_PLANT_THRESHOLD * 255
							break
					var cover := -_sdf(Vector3(pos) + vertices[v] * step)
					if absf(cover) < 3.0:
						banks += 1
						leaks += int(eligible)
					elif cover > 12.0 and eligible:
						caves += 1
	print("SETAS LOD %d: %d de %d vértices exteriores admitidos, %d subterráneos admitidos" % [lod, leaks, banks, caves])
	return leaks == 0 and banks > 0 and caves > 0


## Un saliente puede tapar el eje. Exigir paso en el mismo lado del cauce,
## a uno, dos y tres metros del eje, tanto en el mapa de agua como en el terreno.
func _has_side_channel(field: Dictionary, point: Vector3, across: Vector3) -> bool:
	for side: int in [-1, 1]:
		for offset in range(1, 4):
			var up := (point + across * (side * offset)).normalized()
			var water := up * (float(field.sea_radius) + RiverField.level_at(field, up))
			var clearance := _sdf(water)
			if RiverField.surface_at(field, water) <= 0.0 or not is_finite(clearance) or clearance <= 0.0:
				break
			if offset == 3:
				return true
	return false


func _check_rivers(field: Dictionary, sea: float) -> bool:
	if field.is_empty():
		push_error("La Tierra no tiene ríos")
		return false
	var seg: PackedFloat32Array = field.seg
	var size: Vector2i = field.hydro_size
	var dry := 0
	var blocked := 0
	var raised := 0
	var uphill := 0
	var falls := 0
	var streams := 0
	var highest := 0.0
	var backflow := 0
	var missing := 0
	var depth := PackedFloat32Array()
	for i in range(0, seg.size(), 8):
		var a := RiverField.hydro_dir(seg[i], seg[i + 1], size.x, size.y)
		var b := RiverField.hydro_dir(seg[i + 2], seg[i + 3], size.x, size.y)
		if field.has("sea_radius"):
			if seg[i + 5] > seg[i + 4] + 0.01:
				uphill += 1
			var start := RiverField.level_at(field, a)
			if start > 0.1:
				raised += 1
				if seg[i + 6] < 6.0:
					streams += 1
			if start - RiverField.level_at(field, b) >= maxf(10.0, a.distance_to(b) * sea * 0.25):
				falls += 1
		var previous := INF
		for t in [0.0, 0.25, 0.5, 0.75, 1.0]:
			var up := a.lerp(b, t).normalized()
			var level := RiverField.level_at(field, up)
			if level > previous + 0.05:
				backflow += 1
			if level > 0.05 and RiverField.surface_at(field, up * (sea + level)) <= 0.0:
				missing += 1
			previous = level
			highest = maxf(highest, level)
			var sdf := _sdf(up * (sea + level))
			depth.append(sdf)
			if not is_finite(sdf) or sdf <= 0.0:
				dry += 1
				if not is_finite(sdf) or not field.has("sea_radius") \
						or not _has_side_channel(field, up * (sea + level), a.cross(b).normalized()):
					blocked += 1
	depth.sort()
	print("TRAMOS: %d elevados, %d estrechos, %d saltos, %d ascendentes. Máxima %.1f m" % [
		raised, streams, falls, uphill, highest])
	print("RÍOS: %d de %d muestras secas en el eje, %d sin paso. SDF mín %.2f m, mediana %.2f m" % [
		dry, depth.size(), blocked, depth[0], depth[depth.size() / 2]])
	print("SUPERFICIE: %d remontes, %d puntos sin agua jugable" % [backflow, missing])
	return blocked == 0 and uphill == 0 and backflow == 0 and missing == 0 \
		and (not field.has("sea_radius") or (raised > 0 and streams > 0 and falls > 0))
