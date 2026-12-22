class_name RiverWater extends Node3D

## Lámina de agua propia de los ríos y lagos, a su altura (no la del mar).
##
## La rejilla comparte altura y proyección con el tallado. Cuelga del
## VoxelLodTerrain para seguir al planeta y al origen flotante.

## Metros sobre el mar hasta que el movimiento lo gobierna por completo la corriente.
const MOUTH_HEIGHT := 3.0
## Lado de la celda con que se agrupan las mallas (m).
const CHUNK := 1500.0
const VISIBLE_RANGE := 8000.0
const SPRAY_SLOPE := 0.10
const SPRAY_IMPACT := 0.03
## Solo el fondo del cauce y el primer cuarto de la orilla, aún sumergido.
const SPRAY_EDGE := 0.25
## Pendiente del agua (desnivel entre avance) desde la que cae en vez de correr. Por debajo es un rápido.
const FALL_SLOPE := 0.65
## Junto a una celda que cae, desnivel (m) desde el que la vecina también es parte del salto.
const FALL_DROP := 4.0
## Partes por lado de una celda de salto. Con RiverDetail.STEPS / FALL_PARTS cortes en cada una, sus
## aristas coinciden con las de las celdas vecinas sin partir.
const FALL_PARTS := 6
## En un salto el agua corre más y baja pegada a la roca: metros que pierde la lámina.
const FALL_THIN := 2.0
## Metros a cada lado del labio en los que el agua dobla antes de caer.
const LIP_RADIUS := 4.5
## Un río solo moja lo que está a su altura (m). Junto a un salto el mapa de cotas, de unos 20 m por
## píxel, tiende una falda hasta la orilla del río de abajo que no es agua de ninguno de los dos.
const HANG := 1.0
const RiverDetail := preload("res://scripts/water/river_detail.gd")
## Las mallas guardadas solo valen para el código que las hizo.
const CACHE_SOURCES: Array[String] = ["res://scripts/water/river_water.gd", "res://scripts/water/river_detail.gd",
	"res://scripts/world/river_field.gd"]

var _detail := RiverDetail.new()
var _bank_fade := Vector2(0.68, 0.80)
var _sea_radius := 0.0
var _grid_size := Vector2i.ZERO
# Solo se conservan las celdas que rompen. Un registro de dirección y cuatro
# o cinco vértices (altura, pendiente, impacto, distancia a la orilla).
var _spray_cells: Dictionary[int, int] = {}
var _spray_data := PackedVector4Array()

## El mapa de cotas en píxeles de la retícula de celdas, con la misma interpolación que
## RiverField.sample. Leer la Image píxel a píxel costaba más que el resto de la malla, y los hilos se
## frenaban unos a otros: cada uno lleva su copia, que comparte los datos.
class Levels:
	var _data: PackedFloat32Array
	var _size: Vector2i
	var _scale: Vector2

	func open(image: Image, grid: Vector2i) -> void:
		_data = image.get_data().to_float32_array()
		_size = image.get_size()
		_scale = Vector2(_size) / Vector2(grid)

	func copy() -> Levels:
		var out := Levels.new()
		out._data = _data
		out._size = _size
		out._scale = _scale
		return out

	func at(pixel: Vector2) -> float:
		var x := pixel.x * _scale.x
		var y := pixel.y * _scale.y
		var column := floori(x)
		var line := floori(y)
		var across := x - column
		var row := clampi(line, 0, _size.y - 1) * _size.x
		var next_row := clampi(line + 1, 0, _size.y - 1) * _size.x
		column = posmod(column, _size.x)
		var next := column + 1 if column + 1 < _size.x else 0
		return lerpf(lerpf(_data[row + column], _data[row + next], across),
			lerpf(_data[next_row + column], _data[next_row + next], across), y - line)


	## Media de la cota en ±'spread' píxeles: redondea las aristas y deja igual los planos.
	func soft(pixel: Vector2, spread: Vector2) -> float:
		var x := pixel.x * _scale.x
		var y := pixel.y * _scale.y
		var rx := spread.x * _scale.x
		var ry := spread.y * _scale.y
		var total := 0.0
		for j in range(floori(y - ry), floori(y + ry) + 2):
			var wy := _ramp(y + ry - j) - _ramp(y - ry - j)
			var row := clampi(j, 0, _size.y - 1) * _size.x
			for i in range(floori(x - rx), floori(x + rx) + 2):
				total += wy * (_ramp(x + rx - i) - _ramp(x - rx - i)) * _data[row + posmod(i, _size.x)]
		return total / (4.0 * rx * ry)

	## Integral del peso lineal de un píxel hasta 't'.
	static func _ramp(t: float) -> float:
		t = clampf(t, -1.0, 1.0)
		return 0.5 * (t + 1.0) * (t + 1.0) if t < 0.0 else 1.0 - 0.5 * (1.0 - t) * (1.0 - t)


class SpraySample:
	var point: Vector3
	var flow: Vector3
	var slope: float
	var impact: float


## 'sea_radius': radio de la superficie del mar; los tramos que quedan por debajo (desembocaduras) no
## llevan lámina propia, ya los cubre el océano. Con 'cache_path' las mallas se guardan ahí y se vuelven a
## leer mientras no cambien los ríos (field.cache_key) ni CACHE_SOURCES: hacerlas cuesta 10-12 s.
func build(field: Dictionary, radius: float, sea_radius: float = 0.0, cache_path: String = "") -> void:
	_detail.finish()
	_detail = RiverDetail.new()
	_sea_radius = sea_radius
	_spray_cells.clear()
	_spray_data.clear()
	for c in get_children():
		c.queue_free()
	var t := Time.get_ticks_msec()
	var key := _cache_key(field, radius) if cache_path != "" else ""
	var data := _load_cache(cache_path, key)
	var cached := not data.is_empty()
	if not cached:
		data = _build_parts(field, radius)
		_save_cache(cache_path, key, data)
	_bank_fade = data.bank_fade
	_grid_size = data.grid_size
	_spray_cells.assign(data.spray_cells)
	_spray_data = data.spray_data
	for part: Dictionary in data.parts:
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, part.arrays)
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		mi.position = part.origin
		mi.material_override = OceanSystem.SURFACE_MATERIAL
		mi.set_instance_shader_parameter(&"river_bank_fade", _bank_fade)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visibility_range_end = VISIBLE_RANGE
		mi.visibility_range_end_margin = 500.0
		_detail.register(mi, part.arrays, part.falls, part.fine, part.feet.map(_unpack_foot))
		add_child(mi)
	print("[RiverWater] %d celdas de río y %d celdas de lago en %d mallas%s (%.1f s)" % [data.river_quads,
		data.lake_quads, data.parts.size(), " guardadas" if cached else "", (Time.get_ticks_msec() - t) / 1000.0])


## Todo lo que sale de la red de cauces, solo con datos: es lo que se guarda en la caché.
func _build_parts(field: Dictionary, radius: float) -> Dictionary:
	var chunks := {}
	var river_quads := _build_rivers(field, radius, chunks)
	var lake_quads := _build_lakes(field, radius, chunks)
	var parts := []
	for st: Dictionary in chunks.values():
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = st.v
		arrays[Mesh.ARRAY_NORMAL] = st.n
		arrays[Mesh.ARRAY_COLOR] = st.color
		arrays[Mesh.ARRAY_TEX_UV] = st.uv
		arrays[Mesh.ARRAY_TEX_UV2] = st.uv2
		arrays[Mesh.ARRAY_INDEX] = st.i
		parts.append({"origin": st.origin, "arrays": arrays, "falls": st.get("falls", PackedInt32Array()),
			"fine": st.get("fine", {}), "feet": st.get("feet", []).map(_pack_foot)})
	return {"parts": parts, "river_quads": river_quads, "lake_quads": lake_quads, "bank_fade": _bank_fade,
		"grid_size": _grid_size, "spray_cells": _spray_cells.duplicate(), "spray_data": _spray_data.duplicate()}


static func _pack_foot(foot: RiverDetail.Impact) -> Array:
	return [foot.start, foot.end, foot.outward, foot.strength, foot.bank, foot.height]


static func _unpack_foot(values: Array) -> RiverDetail.Impact:
	var foot := RiverDetail.Impact.new()
	foot.start = values[0]
	foot.end = values[1]
	foot.outward = values[2]
	foot.strength = values[3]
	foot.bank = values[4]
	foot.height = values[5]
	return foot


func _cache_key(field: Dictionary, radius: float) -> String:
	if not field.has("cache_key"):
		return ""
	var parts := PackedStringArray([field.cache_key, "%.3f" % radius, "%.3f" % _sea_radius])
	for source in CACHE_SOURCES:
		parts.append(PlanetRelief.content_hash(source))
	return "|".join(parts).sha256_text()


## {} si no hay caché o es de otros ríos.
static func _load_cache(path: String, key: String) -> Dictionary:
	if key == "" or not FileAccess.file_exists(path):
		return {}
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null or f.get_pascal_string() != key:
		return {}
	var size := f.get_64()
	var bytes := f.get_buffer(f.get_length() - f.get_position()).decompress(size, FileAccess.COMPRESSION_ZSTD)
	var data: Variant = bytes_to_var(bytes) if bytes.size() == size else null
	return data if data is Dictionary else {}


static func _save_cache(path: String, key: String, data: Dictionary) -> void:
	if key == "":
		return
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	# Con otro nombre hasta que está entero: puede haber otro proceso del juego leyéndolo.
	var pending := "%s.%d.tmp" % [path, OS.get_process_id()]
	var f := FileAccess.open(pending, FileAccess.WRITE)
	if f == null:
		push_warning("[RiverWater] no se pudo escribir la caché en %s" % path)
		return
	var bytes := var_to_bytes(data)
	f.store_pascal_string(key)
	f.store_64(bytes.size())
	f.store_buffer(bytes.compress(FileAccess.COMPRESSION_ZSTD))
	f.close()
	DirAccess.rename_absolute(pending, path)


func _process(_delta: float) -> void:
	var camera := get_viewport().get_camera_3d()
	if camera != null:
		_detail.update(to_local(camera.global_position))


func _exit_tree() -> void:
	_detail.finish()


## Agrega un cuadrilátero (4 vértices en orden a-b-c-d alrededor) a la malla de su celda.
static func _quad(chunks: Dictionary, pts: Array, ups: Array, uvs: Array, uv2s: Array) -> void:
	var center: Vector3 = (pts[0] + pts[2]) * 0.5
	var key := Vector3i((center / CHUNK).floor())
	if not chunks.has(key):
		chunks[key] = {"origin": (Vector3(key) + Vector3.ONE * 0.5) * CHUNK, "v": PackedVector3Array(),
			"n": PackedVector3Array(), "uv": PackedVector2Array(), "uv2": PackedVector2Array(),
			"color": PackedColorArray(), "i": PackedInt32Array()}
	var st: Dictionary = chunks[key]
	var base: int = st.v.size()
	for k in 4:
		st.v.append(pts[k] - st.origin)
		st.n.append(ups[k])
		st.color.append(Color(0, 0, 1))
		st.uv.append(uvs[k])
		st.uv2.append(uv2s[k])
	st.i.append_array([base, base + 1, base + 2, base, base + 2, base + 3])


## Las celdas que tocan agua las identifica el rasterizador, incluidas las orillas,
## las cabeceras y los cruces. Una sola superficie por celda evita huecos y solapes
## entre afluentes. Los vértices se comparten dentro de cada malla.
func _build_rivers(field: Dictionary, radius: float, chunks: Dictionary) -> int:
	var cells: PackedInt32Array = field.get("surface_cells", PackedInt32Array())
	if cells.is_empty():
		return 0
	var seg: PackedFloat32Array = field.seg
	var dist: Image = field.dist
	var size := dist.get_size()
	_grid_size = size
	var bed := Levels.new()
	bed.open(field.bed, size)
	# Distancia desde el fondo plano en unidades de anchura de la ribera.
	# Invertir el smoothstep de RiverField.surface_at donde el fondo corta el agua.
	# Dejar un margen bajo la orilla para el ruido y el mallado de los vóxeles,
	# pero terminar la lámina ANTES de la cresta, donde vuelve a caer el terreno.
	var depth := float(field.channel_depth)
	var shore := 0.5 - sin(asin(1.0 - 2.0 * depth / (depth + float(field.bank_height))) / 3.0)
	_bank_fade = Vector2(lerpf(shore, 1.0, 0.32), lerpf(shore, 1.0, 0.56))
	var scale := float(field.carve_range) / float(field.bank_width)
	var step := Vector2.ONE / Vector2(size)
	var hs: Vector2i = field.hydro_size
	var flow := PackedVector2Array()
	var pool_start := int(field.get("pool_start", seg.size() / 8))
	for k in seg.size() / 8:
		var o := k * 8
		var delta := Vector2((seg[o + 2] - seg[o]) * size.x / hs.x,
			(RiverField.node_v(cos(PI * seg[o + 3] / hs.y)) - RiverField.node_v(cos(PI * seg[o + 1] / hs.y))) * size.y)
		# La laguna se remansa antes de la salida al cauce.
		flow.append(delta.normalized() * (0.12 if k >= pool_start else 1.0))
	var owner_of := {}
	for j in range(0, cells.size(), 2):
		owner_of[cells[j]] = cells[j + 1]
	var sea_h := _sea_radius - radius
	var falling := {}
	var levels := PackedVector4Array()
	levels.resize(cells.size() / 2)
	var thin := _thin_falls(cells, size, bed, falling, levels)
	var count := 0
	var jobs := {}
	for j in range(0, cells.size(), 2):
		var x := cells[j] % size.x
		var y := cells[j] / size.x
		var east := (x + 1) % size.x
		var edges := (Vector4.ONE - Vector4(dist.get_pixel(x, y).r, dist.get_pixel(east, y).r,
			dist.get_pixel(east, y + 1).r, dist.get_pixel(x, y + 1).r)) * scale
		if edges[edges.min_axis_index()] >= _bank_fade.y:
			continue
		var uv := Vector2(x, y) / Vector2(size)
		var heights := levels[j / 2]
		if heights[heights.max_axis_index()] <= 0.01:
			continue
		var drop := heights[heights.max_axis_index()] - heights[heights.min_axis_index()]
		# También en las celdas llanas de aguas arriba, que comparten el labio del salto.
		var sink := Vector4()
		for q in 4:
			sink[q] = thin.get(Vector2i((x + int(q == 1 or q == 2)) % size.x, y + int(q >= 2)), 0.0)
		heights -= sink
		var center := _direction(uv + step * 0.5) * _sea_radius
		var key := Vector3i((center / CHUNK).floor())
		if not chunks.has(key):
			chunks[key] = {"origin": (Vector3(key) + Vector3.ONE * 0.5) * CHUNK, "v": PackedVector3Array(),
				"n": PackedVector3Array(), "uv": PackedVector2Array(), "uv2": PackedVector2Array(),
				"color": PackedColorArray(), "i": PackedInt32Array(), "index": {}, "falls": PackedInt32Array(), "fine": {}, "feet": []}
		var st: Dictionary = chunks[key]
		var direction := flow[cells[j + 1]]
		var near_fall := falling.has(Vector2i(x, y))
		if near_fall and (drop > FALL_DROP or sink != Vector4.ZERO):
			if not jobs.has(key):
				jobs[key] = []
			jobs[key].append([Vector2i(x, y), heights + sink, sink, direction])
			count += 1
			continue
		var corners := Vector4i()
		for q in 4:
			var p := Vector2i(x + int(q == 1 or q == 2), y + int(q >= 2))
			if not st.index.has(p):
				st.index[p] = _vertex(st, Vector2(p), size, heights[q], edges[q],
					_downhill(Vector2(p), size, direction, bed) if near_fall else direction, bed)
			corners[q] = st.index[p]
		# Tanto la cota como la distancia se interpolan de forma bilineal en el
		# terreno. En saltos y curvas cerradas, una diagonal corta demasiado
		# la esquina. Añadir el centro reduce a la cuarta parte el error máximo.
		var a := corners.x
		var b := corners.y
		var c := corners.z
		var d := corners.w
		var bend := edges[edges.max_axis_index()] > _bank_fade.x and absf(edges.x + edges.z - edges.y - edges.w) > 0.25
		var m := -1
		if bend or absf(heights.x + heights.z - heights.y - heights.w) > 0.8:
			var middle := Vector2(x + 0.5, y + 0.5)
			m = _vertex(st, middle, size, heights.dot(Vector4.ONE) * 0.25, edges.dot(Vector4.ONE) * 0.25,
				_downhill(middle, size, direction, bed) if near_fall else direction, bed)
			st.i.append_array([a, b, m, b, c, m, c, d, m, d, a, m])
		else:
			st.i.append_array([a, b, c, a, c, d])
		var steep := false
		var colors: PackedColorArray = st.color
		if not steep:
			for i in (5 if m >= 0 else 4):
				var signal_color := colors[m if i == 4 else corners[i]]
				if maxf(signal_color.r, signal_color.g) > 0.25:
					steep = true
					break
		# Incluir el arranque del remanso junto al mar. Si termina aquí
		# la retícula, el último pliegue queda anclado a una línea recta.
		if steep:
			var end: int = st.i.size()
			for k in range(end - (12 if m >= 0 else 6), end, 3):
				st.falls.append(k)
		if edges[edges.min_axis_index()] < SPRAY_EDGE and direction.length_squared() > 0.5:
			_index_spray(cells[j], st.color, corners, m, heights, direction)
		count += 1
	# Los saltos llevan la mitad de los vértices: cada hilo completa los de un sector.
	if jobs.is_empty():
		return count
	var sectors := jobs.keys()
	var sprays := []
	sprays.resize(sectors.size())
	var build_sector := func(k: int) -> void:
		var spray := {}
		var own := bed.copy()
		for job: Array in jobs[sectors[k]]:
			spray[job[0].y * size.x + job[0].x] = _build_fall(chunks[sectors[k]], job[0], size, job[1], job[2], job[3], own,
				owner_of, seg, hs, sea_h, float(field.bank_width))
		sprays[k] = spray
	WorkerThreadPool.wait_for_group_task_completion(
		WorkerThreadPool.add_group_task(build_sector, sectors.size(), -1, true, "saltos de los ríos"))
	for spray: Dictionary in sprays:
		for cell: int in spray:
			_spray_cells[cell] = _spray_data.size()
			_spray_data.append_array(spray[cell])
	return count


## Celda de un salto, partida en FALL_PARTS² cuadros. La cota sigue siendo la del mapa, que es la que
## usa el tallado, pero la orilla se mide contra los cauces de verdad. Devuelve las muestras de
## rocío de la celda. Corre en un hilo: solo escribe en 'st'.
func _build_fall(st: Dictionary, cell: Vector2i, size: Vector2i, heights: Vector4, sink: Vector4, flow: Vector2, bed: Levels,
		owner_of: Dictionary, seg: PackedFloat32Array, hs: Vector2i, sea_h: float, bank: float) -> PackedVector4Array:
	var near := {}
	for dy in range(-3, 4):
		for dx in range(-3, 4):
			var k: int = owner_of.get((cell.y + dy) * size.x + posmod(cell.x + dx, size.x), -1)
			if k >= 0:
				near[k] = true
	var streams := []
	for k: int in near:
		var o := k * 8
		var a := RiverField.hydro_dir(seg[o], seg[o + 1], hs.x, hs.y) * _sea_radius
		var b := RiverField.hydro_dir(seg[o + 2], seg[o + 3], hs.x, hs.y) * _sea_radius
		streams.append([a, b - a, seg[o + 4] - sea_h, seg[o + 5] - sea_h, seg[o + 6], seg[o + 7],
			seg[o + 4] - seg[o + 5] > maxf(FALL_DROP, 0.25 * a.distance_to(b))])
	var row := FALL_PARTS + 1
	var ids := PackedInt32Array()
	var surface := PackedFloat32Array()
	var pixel_m := _pixel_metres((cell.y + 0.5) / size.y, size.y)
	var spread := (Vector2.ONE * LIP_RADIUS / pixel_m).minf(0.6)
	for v in row:
		for u in row:
			var f := Vector2(u, v) / FALL_PARTS
			var level := lerpf(lerpf(heights.x, heights.y, f.x), lerpf(heights.w, heights.z, f.x), f.y)
			var pixel := Vector2(cell) + f
			var up := _direction(pixel / Vector2(size))
			# El labio: el agua se hunde antes del borde y dobla con curva, con lenguas a lo ancho.
			# Junto a una celda normal 'low' es cero y los dos lados casan.
			var low := lerpf(lerpf(sink.x, sink.y, f.x), lerpf(sink.w, sink.z, f.x), f.y)
			var crest := 0.0
			if low > 0.0:
				crest = maxf(0.0, level - bed.soft(pixel, spread)) * minf(low / 0.3, 1.0)
				var tongues := sin(pixel.x * 5.1 + pixel.y * 2.3) * sin(pixel.x * 2.7 - pixel.y * 4.4)
				level = maxf(level - sqrt(low * low + crest * crest) * (1.0 + 0.26 * tongues), minf(level, 0.0))
			surface.append(level)
			var edge := 4.0
			for s: Array in streams:
				var ab: Vector3 = s[1]
				var from: Vector3 = up * _sea_radius - s[0]
				var t := clampf(from.dot(ab) / maxf(ab.length_squared(), 1.0e-6), 0.0, 1.0)
				var out := maxf(0.0, from.distance_to(ab * t) - RiverField.flat_half(lerpf(s[4], s[5], t), up.y)) / bank
				if not s[6]:
					out += maxf(0.0, level - lerpf(s[2], s[3], t) - HANG)
				edge = minf(edge, out)
			var course := _downhill(pixel, size, flow, bed)
			var id := _vertex(st, pixel, size, level, edge, course, bed)
			ids.append(id)
			# Una corriente de longitud mayor que uno marca el labio: el shader lo deja liso, con
			# cuerpo, y el agua blanquea ya cayendo. Empieza unos metros río arriba de la curva.
			if low > 0.0:
				var onward := pixel + course * 0.22
				st.uv2[id] = course * (1.0 + smoothstep(0.04, 0.6, bed.at(onward) - bed.soft(onward, spread * 1.6)))
			# La pendiente de aquí mismo, no la de la celda.
			var ahead := course * 0.35
			var slope := maxf(0.0, bed.at(pixel - ahead) - bed.at(pixel + ahead)) / maxf(0.1, 2.0 * (ahead * pixel_m).length())
			var downstream := _direction((pixel + course) / Vector2(size)) - up
			st.n[id] = (up + downstream.slide(up).normalized() * slope).normalized()
			st.color[id].r = minf(slope, 1.0)
	for v in FALL_PARTS:
		for u in FALL_PARTS:
			var a := ids[v * row + u]
			var b := ids[v * row + u + 1]
			var c := ids[(v + 1) * row + u + 1]
			var d := ids[(v + 1) * row + u]
			for k in 2:
				st.falls.append(st.i.size() + k * 3)
				st.fine[st.i.size() + k * 3] = true
			st.i.append_array([a, b, c, a, c, d])
	_find_foot(st, cell, size, bed, ids)
	# Salpican las mismas caras que se dibujan.
	var colors: PackedColorArray = st.color
	flow = _downhill(Vector2(cell) + Vector2.ONE * 0.5, size, flow, bed)
	var spray := PackedVector4Array([Vector4(flow.x, flow.y, ids.size(), 0.0)])
	for v in row:
		for u in row:
			var color := colors[ids[v * row + u]]
			spray.append(Vector4(surface[v * row + u],
				color.r, color.g, (1.0 - color.a) * 4.0))
	return spray


## Metros que baja la lámina en cada vértice donde el agua se despeña. Cuenta solo el lado de abajo:
## el pie del salto se queda a la altura del remanso. Rellena 'falling' con las celdas que caen y sus
## vecinas, y 'corners' con las cotas de las esquinas de cada celda.
func _thin_falls(cells: PackedInt32Array, size: Vector2i, bed: Levels, falling: Dictionary,
		corners: PackedVector4Array) -> Dictionary[Vector2i, float]:
	var out: Dictionary[Vector2i, float] = {}
	var step := Vector2.ONE / Vector2(size)
	for j in range(0, cells.size(), 2):
		var cell := Vector2i(cells[j] % size.x, cells[j] / size.x)
		var uv := Vector2(cell) / Vector2(size)
		var pixel := Vector2(cell)
		var levels := Vector4(bed.at(pixel), bed.at(pixel + Vector2.RIGHT), bed.at(pixel + Vector2.ONE),
			bed.at(pixel + Vector2.DOWN))
		corners[j / 2] = levels
		if levels[levels.max_axis_index()] - levels[levels.min_axis_index()] <= 1.0:
			continue
		var corner := _direction(uv)
		var run := Vector2(corner.distance_to(_direction(uv + Vector2(step.x, 0.0))),
			corner.distance_to(_direction(uv + Vector2(0.0, step.y)))) * _sea_radius
		if maxf(maxf(absf(levels.y - levels.x), absf(levels.z - levels.w)) / run.x,
				maxf(absf(levels.w - levels.x), absf(levels.z - levels.y)) / run.y) < FALL_SLOPE:
			continue
		for dy in range(-1, 2):
			for dx in range(-1, 2):
				falling[Vector2i(posmod(cell.x + dx, size.x), cell.y + dy)] = true
		for q in 4:
			var p := Vector2i((cell.x + int(q == 1 or q == 2)) % size.x, cell.y + int(q >= 2))
			if out.has(p):
				continue
			var at := Vector2(p) / Vector2(size)
			var up := _direction(at)
			var slope := 0.0
			var above := 0.0
			for side: Vector2 in [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN]:
				var rise := (bed.at(Vector2(p) + side) - levels[q]) / (_sea_radius * up.distance_to(_direction(at + side * step)))
				slope = maxf(slope, -rise)
				above = maxf(above, rise)
			# En el labio la curva ya baja la lámina: menos, o el agua roza la roca y se transparenta.
			out[p] = minf(levels[q], FALL_THIN * smoothstep(0.3, 1.0, slope) * lerpf(0.4, 1.0, smoothstep(0.2, 0.8, above)))
	return out


## Pie del salto en los lados de la celda: donde la caída se frena de golpe. Con el agua del mar
## debajo no hay lámina al otro lado, así que se busca en el mapa de cotas y no en la malla.
func _find_foot(st: Dictionary, cell: Vector2i, size: Vector2i, bed: Levels, ids: PackedInt32Array) -> void:
	var row := FALL_PARTS + 1
	var pixels := Vector2(size)
	var colors: PackedColorArray = st.color
	for side: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
		var out := Vector2(side)
		var along := Vector2i(absi(side.y), absi(side.x))
		var corner := Vector2i(maxi(side.x, 0), maxi(side.y, 0)) * FALL_PARTS
		for part in FALL_PARTS:
			var from := corner + along * part
			var to := from + along
			var a := ids[from.y * row + from.x]
			var b := ids[to.y * row + to.x]
			if maxf(colors[a].a, colors[b].a) < RiverDetail.IMPACT_WET:
				continue
			var mid := Vector2(cell) + Vector2(from + to) * 0.5 / FALL_PARTS
			var level := bed.at(mid)
			var up := _direction(mid / pixels)
			var ahead := _direction((mid + out) / pixels) - up
			var width := _sea_radius * ahead.length()
			var entry := (bed.at(mid - out) - level) / width
			var exit := (level - bed.at(mid + out)) / width
			if entry < FALL_SLOPE * 0.8 or exit > 0.3 * entry:
				continue
			# Altura de toda la caída, no solo la de esta celda.
			var top := level
			for back in range(1, 7):
				var next := bed.at(mid - out * back)
				if next < top + 0.5:
					break
				top = next
			var hit := RiverDetail.Impact.new()
			hit.start = st.origin + st.v[a]
			hit.end = st.origin + st.v[b]
			hit.outward = ahead.slide(up).normalized()
			hit.height = top - level
			hit.strength = maxf(1.0 - smoothstep(0.38, 0.9, 1.0 / sqrt(1.0 + entry * entry)),
				smoothstep(4.0, 20.0, hit.height))
			hit.bank = Vector2(maxf(colors[a].a, RiverDetail.IMPACT_EDGE), maxf(colors[b].a, RiverDetail.IMPACT_EDGE))
			st.feet.append(hit)


func _index_spray(cell: int, colors: PackedColorArray, corners: Vector4i, center: int,
		heights: Vector4, flow: Vector2) -> void:
	var count := 5 if center >= 0 else 4
	for i in count:
		var c := colors[center if i == 4 else corners[i]]
		if c.r < SPRAY_SLOPE and c.g < SPRAY_IMPACT:
			continue
		_spray_cells[cell] = _spray_data.size()
		_spray_data.append(Vector4(flow.x, flow.y, float(count), 0.0))
		for j in count:
			var color := colors[center if j == 4 else corners[j]]
			var level := heights.dot(Vector4.ONE) * 0.25 if j == 4 else heights[j]
			_spray_data.append(Vector4(level, color.r, color.g, (1.0 - color.a) * 4.0))
		return


## Líneas del pie de las cascadas cercanas, en coordenadas del planeta.
func nearby_impacts() -> Array[RiverDetail.Impact]:
	return _detail.impacts


## Mismo triángulo que pisa el agua visible. En los saltos la altura bilineal
## del mapa puede quedar varios metros por encima o por debajo de esa cara.
func spray_at(up: Vector3) -> SpraySample:
	if _spray_cells.is_empty():
		return null
	var uv := Vector2(fposmod(0.5 - atan2(up.z, up.x) / TAU, 1.0), RiverField.node_v(up.y))
	var pixel := uv * Vector2(_grid_size)
	var cell := Vector2i(pixel.floor())
	var offset: int = _spray_cells.get(cell.y * _grid_size.x + posmod(cell.x, _grid_size.x), -1)
	if offset < 0:
		return null
	var info := _spray_data[offset]
	var f := pixel - pixel.floor()
	var row := 0
	var first := offset + 1
	if info.z > 5.0:
		row = FALL_PARTS + 1
		var part := (f * FALL_PARTS).floor()
		first += int(part.y) * row + int(part.x)
		f = f * FALL_PARTS - part
	var a := _spray_data[first]
	var b := _spray_data[first + 1]
	var c := _spray_data[first + (row + 1 if row > 0 else 2)]
	var d := _spray_data[first + (row if row > 0 else 3)]
	var p: Vector4
	if info.z == 5.0:
		# El peso del centro es el doble de la distancia al borde más próximo.
		var w := 2.0 * minf(minf(f.x, 1.0 - f.x), minf(f.y, 1.0 - f.y))
		p = _spray_data[offset + 5] * w + a * maxf(0.0, 1.0 - f.x - f.y) \
			+ b * maxf(0.0, f.x - f.y) + c * maxf(0.0, f.x + f.y - 1.0) + d * maxf(0.0, f.y - f.x)
	else:
		p = a * (1.0 - maxf(f.x, f.y)) + c * minf(f.x, f.y) \
			+ b * maxf(0.0, f.x - f.y) + d * maxf(0.0, f.y - f.x)
	# Una desembocadura tendida no salpica en los últimos metros; un salto que cae al mar, sí.
	if p.w >= SPRAY_EDGE or (row == 0 and p.x < MOUTH_HEIGHT) or (p.y < SPRAY_SLOPE and p.z < SPRAY_IMPACT):
		return null
	var sample := SpraySample.new()
	sample.point = up * (_sea_radius + p.x)
	sample.flow = _direction(uv + Vector2(info.x, info.y) / Vector2(_grid_size)).slide(up).normalized()
	sample.slope = p.y
	sample.impact = p.z
	return sample


## Metros de un píxel de la retícula hacia el este y hacia el sur, en la fila 'v' (0 a 1).
func _pixel_metres(v: float, rows: int) -> Vector2:
	var y := RiverField.inv_node_v(v)
	var yy := minf(y * y, 0.999)
	var tall := _sea_radius * 4.0 / ((1.0 + 3.0 * yy) * sqrt(1.0 - yy) * rows)
	return Vector2(tall * PI * 0.25 * (1.0 - yy) * (1.0 + 3.0 * yy), tall)


## Corriente en un punto, en la proyección del mapa. Donde el agua se despeña baja por la pendiente:
## con la del cauce de cada celda caía torcida, y al pie seguía la del río que la recibe.
func _downhill(pixel: Vector2, size: Vector2i, flow: Vector2, bed: Levels) -> Vector2:
	var pixels := Vector2(size)
	var drop := Vector2(bed.at(pixel - Vector2.RIGHT) - bed.at(pixel + Vector2.RIGHT),
		bed.at(pixel - Vector2.DOWN) - bed.at(pixel + Vector2.DOWN)) * 0.5
	var metres := _pixel_metres(pixel.y / pixels.y, size.y)
	var tall := metres.y
	var wide := metres.x / tall
	var steep := smoothstep(0.3, 0.65, Vector2(drop.x / wide, drop.y).length() / tall)
	if steep <= 0.0:
		return flow
	var down := Vector2(drop.x / (wide * wide), drop.y).normalized()
	return flow.lerp(down, steep).normalized() * lerpf(flow.length(), 1.0, steep)


func _vertex(st: Dictionary, pixel: Vector2, size: Vector2i, level: float, edge: float,
		flow: Vector2, bed: Levels) -> int:
	var up := _direction(pixel / Vector2(size))
	var idx: int = st.v.size()
	st.v.append(up * (_sea_radius + level) - st.origin)
	st.uv.append(pixel)
	st.uv2.append(flow)
	# Espuma continua entre caras. Al pie del salto queda agua revuelta
	# donde la pendiente entrante es mucho mayor que la saliente.
	var before := bed.at(pixel - flow)
	var after := bed.at(pixel + flow)
	var downstream := _direction((pixel + flow) / Vector2(size)) - up
	var step_m := maxf(1.0, _sea_radius * downstream.length())
	var slope := maxf(0.0, (before - after) / (2.0 * step_m))
	# La misma pendiente a ambos lados de cada arista. Las normales de cara
	# dejaban ver la diagonal de los triángulos en los reflejos de las cascadas.
	st.n.append((up + downstream.slide(up).normalized() * slope).normalized())
	var splash := smoothstep(0.18, 0.9, (before + after - 2.0 * level) / step_m)
	# Guardar también el lado seco de la celda para interpolar el límite en el
	# fragmento. El alfa 1 de los lagos independientes los deja intactos.
	st.color.append(Color(minf(slope, 1.0), splash, clampf(level / MOUTH_HEIGHT, 0.0, 1.0), maxf(0.0, 1.0 - edge * 0.25)))
	return idx


static func _direction(uv: Vector2) -> Vector3:
	var y := RiverField.inv_node_v(uv.y)
	var st := sqrt(maxf(0.0, 1.0 - y * y))
	var lon := (uv.x - 0.5) * TAU
	return Vector3(st * cos(lon), y, -st * sin(lon))


func _build_lakes(field: Dictionary, radius: float, chunks: Dictionary) -> int:
	var img: Image = field.get("lake")
	if img == null:
		return 0
	var w := img.get_width()
	var h := img.get_height()
	var levels := img.get_data().to_float32_array()
	# Lago más una celda alrededor (con la cota del vecino), que queda bajo la orilla.
	var cover := PackedFloat32Array()
	cover.resize(w * h)
	cover.fill(RiverHydrology.NO_LAKE)
	var cells := 0
	for i in w * h:
		var lv := levels[i]
		if lv == RiverHydrology.NO_LAKE:
			continue
		cells += 1
		var y := i / w
		var x := i - y * w
		for dy in range(-1, 2):
			var yy := y + dy
			if yy < 0 or yy >= h:
				continue
			for dx in range(-1, 2):
				var j := yy * w + posmod(x + dx, w)
				cover[j] = maxf(cover[j], lv)
	for i in w * h:
		var lv := cover[i]
		if lv == RiverHydrology.NO_LAKE:
			continue
		var y := i / w
		var x := i - y * w
		var r := radius + lv
		var d00 := RiverField.hydro_dir(x, y, w, h)
		var d10 := RiverField.hydro_dir(x + 1, y, w, h)
		var d11 := RiverField.hydro_dir(x + 1, y + 1, w, h)
		var d01 := RiverField.hydro_dir(x, y + 1, w, h)
		var pts := [d00 * r, d10 * r, d11 * r, d01 * r]
		var uvs := []
		for p in pts:
			uvs.append(Vector2(p.x + p.z, p.y) / 10.0)
		_quad(chunks, pts, [d00, d10, d11, d01], uvs,
			[Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO])
	return cells
