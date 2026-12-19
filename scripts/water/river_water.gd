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
const RiverDetail := preload("res://scripts/water/river_detail.gd")

var _detail := RiverDetail.new()
var _bank_fade := Vector2(0.68, 0.80)
var _sea_radius := 0.0
var _grid_size := Vector2i.ZERO
# Solo se conservan las celdas que rompen. Un registro de dirección y cuatro
# o cinco vértices (altura, pendiente, impacto, distancia a la orilla).
var _spray_cells: Dictionary[int, int] = {}
var _spray_data := PackedVector4Array()

class SpraySample:
	var point: Vector3
	var flow: Vector3
	var slope: float
	var impact: float


## 'sea_radius': radio de la superficie del mar; los tramos que quedan por debajo (desembocaduras) no
## llevan lámina propia, ya los cubre el océano.
func build(field: Dictionary, radius: float, sea_radius: float = 0.0) -> void:
	_detail.finish()
	_detail = RiverDetail.new()
	_sea_radius = sea_radius
	_spray_cells.clear()
	_spray_data.clear()
	for c in get_children():
		c.queue_free()
	var chunks := {}
	var t := Time.get_ticks_msec()
	var river_quads := _build_rivers(field, chunks)
	var lake_quads := _build_lakes(field, radius, chunks)
	for key in chunks:
		var st: Dictionary = chunks[key]
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = st.v
		arrays[Mesh.ARRAY_NORMAL] = st.n
		arrays[Mesh.ARRAY_COLOR] = st.color
		arrays[Mesh.ARRAY_TEX_UV] = st.uv
		arrays[Mesh.ARRAY_TEX_UV2] = st.uv2
		arrays[Mesh.ARRAY_INDEX] = st.i
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		mi.position = st.origin
		mi.material_override = OceanSystem.SURFACE_MATERIAL
		mi.set_instance_shader_parameter(&"river_bank_fade", _bank_fade)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visibility_range_end = VISIBLE_RANGE
		mi.visibility_range_end_margin = 500.0
		_detail.register(mi, arrays, st.get("falls", PackedInt32Array()))
		add_child(mi)
	print("[RiverWater] %d celdas de río y %d celdas de lago en %d mallas (%.1f s)" % [river_quads, lake_quads,
		chunks.size(), (Time.get_ticks_msec() - t) / 1000.0])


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
func _build_rivers(field: Dictionary, chunks: Dictionary) -> int:
	var cells: PackedInt32Array = field.get("surface_cells", PackedInt32Array())
	if cells.is_empty():
		return 0
	var seg: PackedFloat32Array = field.seg
	var dist: Image = field.dist
	var size := dist.get_size()
	_grid_size = size
	var bed: Image = field.bed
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
	var count := 0
	for j in range(0, cells.size(), 2):
		var x := cells[j] % size.x
		var y := cells[j] / size.x
		var east := (x + 1) % size.x
		var edges := (Vector4.ONE - Vector4(dist.get_pixel(x, y).r, dist.get_pixel(east, y).r,
			dist.get_pixel(east, y + 1).r, dist.get_pixel(x, y + 1).r)) * scale
		if edges[edges.min_axis_index()] >= _bank_fade.y:
			continue
		var uv := Vector2(x, y) / Vector2(size)
		var heights := Vector4(RiverField.sample(bed, uv),
			RiverField.sample(bed, uv + Vector2(step.x, 0.0)),
			RiverField.sample(bed, uv + step),
			RiverField.sample(bed, uv + Vector2(0.0, step.y)))
		if heights[heights.max_axis_index()] <= 0.01:
			continue
		var center := _direction(uv + step * 0.5) * _sea_radius
		var key := Vector3i((center / CHUNK).floor())
		if not chunks.has(key):
			chunks[key] = {"origin": (Vector3(key) + Vector3.ONE * 0.5) * CHUNK, "v": PackedVector3Array(),
				"n": PackedVector3Array(), "uv": PackedVector2Array(), "uv2": PackedVector2Array(),
				"color": PackedColorArray(), "i": PackedInt32Array(), "index": {}, "falls": PackedInt32Array()}
		var st: Dictionary = chunks[key]
		var direction := flow[cells[j + 1]]
		var corners := Vector4i()
		for q in 4:
			var p := Vector2i(x + int(q == 1 or q == 2), y + int(q >= 2))
			if not st.index.has(p):
				st.index[p] = _vertex(st, Vector2(p), size, heights[q], edges[q], direction, bed)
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
			m = _vertex(st, Vector2(x + 0.5, y + 0.5), size, heights.dot(Vector4.ONE) * 0.25,
				edges.dot(Vector4.ONE) * 0.25, direction, bed)
			st.i.append_array([a, b, m, b, c, m, c, d, m, d, a, m])
		else:
			st.i.append_array([a, b, c, a, c, d])
		# La pendiente transversal puede dominar en la confluencia con otro río.
		var drop := heights[heights.max_axis_index()] - heights[heights.min_axis_index()]
		var steep := drop > 4.0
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
	return count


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
	var a := _spray_data[offset + 1]
	var b := _spray_data[offset + 2]
	var c := _spray_data[offset + 3]
	var d := _spray_data[offset + 4]
	var p: Vector4
	if info.z == 5.0:
		# El peso del centro es el doble de la distancia al borde más próximo.
		var w := 2.0 * minf(minf(f.x, 1.0 - f.x), minf(f.y, 1.0 - f.y))
		p = _spray_data[offset + 5] * w + a * maxf(0.0, 1.0 - f.x - f.y) \
			+ b * maxf(0.0, f.x - f.y) + c * maxf(0.0, f.x + f.y - 1.0) + d * maxf(0.0, f.y - f.x)
	else:
		p = a * (1.0 - maxf(f.x, f.y)) + c * minf(f.x, f.y) \
			+ b * maxf(0.0, f.x - f.y) + d * maxf(0.0, f.y - f.x)
	if p.w >= SPRAY_EDGE or p.x < MOUTH_HEIGHT or (p.y < SPRAY_SLOPE and p.z < SPRAY_IMPACT):
		return null
	var sample := SpraySample.new()
	sample.point = up * (_sea_radius + p.x)
	sample.flow = _direction(uv + Vector2(info.x, info.y) / Vector2(_grid_size)).slide(up).normalized()
	sample.slope = p.y
	sample.impact = p.z
	return sample


func _vertex(st: Dictionary, pixel: Vector2, size: Vector2i, level: float, edge: float,
		flow: Vector2, bed: Image) -> int:
	var up := _direction(pixel / Vector2(size))
	var idx: int = st.v.size()
	st.v.append(up * (_sea_radius + level) - st.origin)
	st.uv.append(pixel)
	st.uv2.append(flow)
	# Espuma continua entre caras. Al pie del salto queda agua revuelta
	# donde la pendiente entrante es mucho mayor que la saliente.
	var before := RiverField.sample(bed, (pixel - flow) / Vector2(size))
	var after := RiverField.sample(bed, (pixel + flow) / Vector2(size))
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
