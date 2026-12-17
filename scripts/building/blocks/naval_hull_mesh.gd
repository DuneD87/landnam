class_name NavalHullMesh
extends RefCounted

## Casco de superficies curvas. Se corta la cáscara en celdas para conservar edición y daño;
## cada celda guarda sus caras reales, volumen y una envolvente convexa para la física.
const PARTIAL_ID := 9
const FULL_ID := 10
const WOOD := preload("res://data/building/naval_wood.tres")
const EPS := 0.00001
const ARC_STEPS := 12
## Bits de surface_custom: el bit i marca que la cara hacia _HORIZONTAL[i] (+X, -X, +Z, -Z) da a la
## bodega; RAIL_CAP, que la cara de arriba es la regala.
const _HORIZONTAL: Array[Vector3i] = [Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 0, 1), Vector3i(0, 0, -1)]
const RAIL_CAP := 16
## Metros bajo la regala en los que se busca su altura: la franja de barandilla del shader
## (rail_band en naval_planks.gdshader) no puede ser más alta.
const RAIL_REACH := 0.6
## Celdas que se baja desde el aire de delante de una cara buscando el fondo: el alto máximo de una pieza.
const INSIDE_REACH := 64


static func generate(kind: int, size: Vector3i, rounded: bool) -> Dictionary:
	var pieces := {}
	var width := float(size.x) * 0.5
	var height := float(size.y)
	var length := float(size.z)
	var steps := maxi(16, size.z * 3) if kind == 0 else 1
	var start := 1.0 if kind == 2 else 0.0
	for z in steps:
		var a := _station(kind, width, height, length, start, float(z) / steps, rounded)
		var b := _station(kind, width, height, length, start, float(z + 1) / steps, rounded)
		var outer_a: Array = a[0]
		var inner_a: Array = a[1]
		var outer_b: Array = b[0]
		var inner_b: Array = b[1]
		for u in outer_a.size() - 1:
			var points := [outer_a[u], outer_a[u + 1], inner_a[u + 1], inner_a[u],
				outer_b[u], outer_b[u + 1], inner_b[u + 1], inner_b[u]]
			_add_part(pieces, points)
	if kind == 2:
		var outline := _profile(width, height, minf(width * 0.8, height * 0.6), 0.0)
		var polygon := PackedVector2Array()
		for point: Vector2 in outline:
			polygon.append(point)
		var indices := Geometry2D.triangulate_polygon(polygon)
		for i in range(0, indices.size(), 3):
			var points := []
			for z: float in [0.0, 1.0]:
				for j in 3:
					var point := polygon[indices[i + j]]
					points.append(Vector3(point.x + width, point.y, z))
			_add_part(pieces, points, true)
	var result := {}
	for cell: Vector3i in pieces:
		var faces: Dictionary = pieces[cell]
		var saved := []
		var volume := 0.0
		for face: Array in faces.values():
			if face.size() < 3:
				continue
			var polygon := []
			for point: Vector3 in face:
				var local := point - Vector3(cell)
				polygon.append_array([local.x, local.y, local.z])
			for j in range(1, face.size() - 1):
				volume += (face[0] as Vector3).dot((face[j] as Vector3).cross(face[j + 1])) / 6.0
			saved.append(polygon)
		volume = absf(volume)
		if volume < EPS:
			continue
		if absf(volume - 1.0) < 0.0001:
			result[cell] = {"block_id": FULL_ID, "material_id": "wood", "rotation_basis": Basis.IDENTITY}
		else:
			result[cell] = {"block_id": PARTIAL_ID, "material_id": "wood", "rotation_basis": Basis.IDENTITY,
				"naval_shape": {"faces": saved, "volume": minf(volume, 1.0)}}
	return result


static func _station(kind: int, width: float, height: float, length: float, start: float,
	t: float, rounded: bool) -> Array:
	var half := width
	var z := lerpf(start, length, t)
	var inner_z := z
	var inner_half := width - 1.0
	if kind == 0:
		# El perfil elíptico enlaza tangencialmente con el tramo recto y cierra con nariz redonda.
		var angle := t * PI * 0.5
		if rounded:
			half = width * cos(angle)
			z = length * sin(angle)
			var normal := Vector2(cos(angle) / width, sin(angle) / length).normalized()
			inner_half = maxf(0.0, half - normal.x)
			inner_z = maxf(0.0, z - normal.y)
		else:
			half = width * (1.0 - t)
			var normal := Vector2(length, width).normalized()
			inner_half = maxf(0.0, half - normal.x)
			inner_z = maxf(0.0, z - normal.y)
	var radius := minf(half * 0.8, height * 0.6)
	var outer_profile := _profile(half, height, radius, 0.0)
	var inner_profile := _profile(inner_half, height, maxf(0.0, radius - 1.0), 1.0)
	var outer := []
	var inner := []
	for i in outer_profile.size():
		outer.append(Vector3(outer_profile[i].x + width, outer_profile[i].y, z))
		inner.append(Vector3(inner_profile[i].x + width, inner_profile[i].y, inner_z))
	return [outer, inner]


static func _profile(half: float, height: float, radius: float, floor_y: float) -> Array[Vector2]:
	radius = minf(radius, half)
	var result: Array[Vector2] = [Vector2(-half, height)]
	for i in ARC_STEPS + 1:
		var angle := float(i) / ARC_STEPS * PI * 0.5
		result.append(Vector2(-half + radius - radius * cos(angle), floor_y + radius - radius * sin(angle)))
	for i in ARC_STEPS + 1:
		var angle := float(i) / ARC_STEPS * PI * 0.5
		result.append(Vector2(half - radius + radius * sin(angle), floor_y + radius - radius * cos(angle)))
	result.append(Vector2(half, height))
	return result


static func _add_part(cells: Dictionary, points: Array, prism: bool = false) -> void:
	var topology := [[0, 3, 2, 1], [4, 5, 6, 7], [0, 1, 5, 4], [1, 2, 6, 5], [2, 3, 7, 6], [3, 0, 4, 7]]
	if prism:
		topology = [[0, 2, 1], [3, 4, 5], [0, 1, 4, 3], [1, 2, 5, 4], [2, 0, 3, 5]]
	var center := Vector3.ZERO
	var minimum := Vector3.INF
	var maximum := -Vector3.INF
	for point: Vector3 in points:
		center += point / points.size()
		minimum = minimum.min(point)
		maximum = maximum.max(point)
	if (maximum - minimum).x * (maximum - minimum).y * (maximum - minimum).z < EPS:
		return
	var faces := []
	for indices: Array in topology:
		var face := []
		for index: int in indices:
			face.append(points[index])
		face = _clean(face)
		if face.size() < 3:
			continue
		var normal: Vector3 = (face[1] - face[0]).cross(face[2] - face[0])
		if normal.dot(face[0] - center) < 0:
			face.reverse()
		faces.append(face)
	var low := Vector3i((minimum + Vector3.ONE * EPS).floor())
	var high := Vector3i((maximum - Vector3.ONE * EPS).floor())
	for x in range(low.x, high.x + 1):
		for y in range(low.y, high.y + 1):
			for z in range(low.z, high.z + 1):
				var cell := Vector3i(x, y, z)
				var clipped := faces
				for axis in 3:
					clipped = _clip(clipped, axis, float(cell[axis]), false)
					clipped = _clip(clipped, axis, float(cell[axis] + 1), true)
					if clipped.is_empty():
						break
				if clipped.is_empty():
					continue
				if not cells.has(cell):
					cells[cell] = {}
				var stored: Dictionary = cells[cell]
				for face: Array in clipped:
					var keys := PackedStringArray()
					for point: Vector3 in face:
						keys.append("%d,%d,%d" % [roundi(point.x * 100000), roundi(point.y * 100000), roundi(point.z * 100000)])
					keys.sort()
					var key := "|".join(keys)
					if stored.has(key):
						stored.erase(key)
					else:
						stored[key] = face


static func _clip(faces: Array, axis: int, limit: float, less: bool) -> Array:
	var inside := false
	var outside := false
	for face: Array in faces:
		for point: Vector3 in face:
			var distance := (point[axis] - limit) * (1.0 if less else -1.0)
			inside = inside or distance < -EPS
			outside = outside or distance > EPS
	if not outside:
		return faces
	if not inside:
		return []
	var result := []
	var cuts := []
	for face: Array in faces:
		var polygon := []
		for i in face.size():
			var a: Vector3 = face[i]
			var b: Vector3 = face[(i + 1) % face.size()]
			var da := (a[axis] - limit) * (1.0 if less else -1.0)
			var db := (b[axis] - limit) * (1.0 if less else -1.0)
			if da <= EPS:
				polygon.append(a)
			if (da < -EPS and db > EPS) or (da > EPS and db < -EPS):
				var point := a.lerp(b, da / (da - db))
				point[axis] = limit
				polygon.append(point)
		polygon = _clean(polygon)
		for point: Vector3 in polygon:
			if absf(point[axis] - limit) < EPS:
				var unique := true
				for other: Vector3 in cuts:
					if other.distance_squared_to(point) < EPS * EPS:
						unique = false
						break
				if unique:
					cuts.append(point)
		if polygon.size() >= 3:
			result.append(polygon)
	if cuts.size() >= 3:
		var center := Vector3.ZERO
		for point: Vector3 in cuts:
			center += point / cuts.size()
		var u := (axis + 1) % 3
		var v := (axis + 2) % 3
		cuts.sort_custom(func(a: Vector3, b: Vector3) -> bool:
			return atan2(a[v] - center[v], a[u] - center[u]) < atan2(b[v] - center[v], b[u] - center[u]))
		if not less:
			cuts.reverse()
		result.append(cuts)
	return result


static func _clean(points: Array) -> Array:
	var result := []
	for point: Vector3 in points:
		if result.is_empty() or point.distance_squared_to(result[-1]) > EPS * EPS:
			result.append(point)
	if result.size() > 1 and (result[0] as Vector3).distance_squared_to(result[-1]) < EPS * EPS:
		result.pop_back()
	return result


static func block_data(base: BlockData, shape: Dictionary) -> BlockData:
	if shape.is_empty() or shape.get("faces", []).is_empty():
		return base
	var result := base.duplicate() as BlockData
	var points := PackedVector3Array()
	for face: Array in shape["faces"]:
		for i in range(0, face.size(), 3):
			points.append(Vector3(face[i], face[i + 1], face[i + 2]) - Vector3.ONE * 0.5)
	var collision := ConvexPolygonShape3D.new()
	collision.points = points
	collision.set_meta("naval_volume", float(shape["volume"]))
	result.collision_shape = collision
	return result


static func same_shape(a: Dictionary, b: Dictionary) -> bool:
	if int(a["block_id"]) == FULL_ID and int(b["block_id"]) == FULL_ID:
		return true
	return _shape_points(a) == _shape_points(b)


static func _shape_points(info: Dictionary) -> PackedStringArray:
	var rotation: Basis = info.get("rotation_basis", Basis.IDENTITY)
	if info.get("mirrored", false):
		var scale := Vector3.ONE
		scale[int(info["mirror_axis"])] = -1.0
		rotation *= Basis.from_scale(scale)
	var points := {}
	for face: Array in info.get("naval_shape", {}).get("faces", []):
		for i in range(0, face.size(), 3):
			var point := rotation * (Vector3(face[i], face[i + 1], face[i + 2]) - Vector3.ONE * 0.5)
			points["%d,%d,%d" % [roundi(point.x * 10000), roundi(point.y * 10000), roundi(point.z * 10000)]] = true
	var result := PackedStringArray(points.keys())
	result.sort()
	return result


static func emit(st, shape: Dictionary, offset: Vector3, rotation: Basis, size: float, flip: bool) -> void:
	var center := Vector3.ONE * 0.5
	for face: Array in shape.get("faces", []):
		var polygon := PackedVector3Array()
		for i in range(0, face.size(), 3):
			polygon.append(Vector3(face[i], face[i + 1], face[i + 2]))
		for j in range(1, polygon.size() - 1):
			var a := polygon[0]
			var b := polygon[j]
			var c := polygon[j + 1]
			var normal := (b - a).cross(c - a)
			if normal.length_squared() < EPS * EPS:
				continue
			normal = (rotation * normal.normalized()).normalized()
			var tangent := ChunkMeshBuilder.uv_tangent(normal)
			if st is MeshBuffers:
				var pa := (rotation * (a - center) + center) * size + offset
				var pb := (rotation * (b - center) + center) * size + offset
				var pc := (rotation * (c - center) + center) * size + offset
				if flip:
					(st as MeshBuffers).triangle(pa, pb, pc, normal, tangent, tangent.cross(normal))
				else:
					(st as MeshBuffers).triangle(pa, pc, pb, normal, tangent, tangent.cross(normal))
				continue
			for point: Vector3 in [a, b, c] if flip else [a, c, b]:
				var position := (rotation * (point - center) + center) * size + offset
				st.set_normal(normal)
				st.set_uv(ChunkMeshBuilder.planar_uv(position, tangent, normal))
				st.add_vertex(position)


## Caras ya giradas de cada forma de celda, por forma, giro y reflejo, para MeshBuffers. Las caras de
## corte entre dos celdas del casco están repetidas en las dos (son la sección del sólido en esa pared)
## y eran el 70 % de los triángulos de un barco: con la firma de cada lado se reconoce la vecina que
## pone el mismo polígono y se quitan las dos. Lo comparten los hilos que mallan chunks.
static var _prepared := {}
static var _prepared_mutex := Mutex.new()
const PREPARED_LIMIT := 8192


## {tris: PackedVector3Array ([a, b, c, n, u, v] por triángulo, en unidades de celda y orden de dibujo),
## sides: PackedInt32Array (la cara de la celda en la que cae su polígono, índice de
## ChunkMeshBuilder.FACE_DIRS en el marco de la GRID, o -1), sig: PackedStringArray (por lado, los
## polígonos que caen en él, en coordenadas del plano: dos celdas con la misma firma en la pared que
## comparten la tapan entera las dos)}.
static func prepared(shape: Dictionary, rotation: Basis, flip: bool) -> Dictionary:
	var faces: Array = shape.get("faces", [])
	var key := [faces, rotation, flip]
	_prepared_mutex.lock()
	var hit: Variant = _prepared.get(key)
	_prepared_mutex.unlock()
	if hit != null:
		return hit
	var center := Vector3.ONE * 0.5
	var tris := PackedVector3Array()
	var sides := PackedInt32Array()
	var side_polys: Array[PackedStringArray] = []
	for i in 6:
		side_polys.append(PackedStringArray())
	for face: Array in faces:
		var polygon := PackedVector3Array()
		var turned := PackedVector3Array()
		for i in range(0, face.size(), 3):
			var p := Vector3(face[i], face[i + 1], face[i + 2])
			polygon.append(p)
			turned.append(rotation * (p - center) + center)
		var side := ChunkMeshBuilder.polygon_side(turned)
		var emitted := false
		for j in range(1, polygon.size() - 1):
			var a := polygon[0]
			var b := polygon[j]
			var c := polygon[j + 1]
			var normal := (b - a).cross(c - a)
			if normal.length_squared() < EPS * EPS:
				continue
			normal = (rotation * normal.normalized()).normalized()
			var tangent := ChunkMeshBuilder.uv_tangent(normal)
			tris.append(turned[0])
			if flip:
				tris.append(turned[j])
				tris.append(turned[j + 1])
			else:
				tris.append(turned[j + 1])
				tris.append(turned[j])
			tris.append(normal)
			tris.append(tangent)
			tris.append(tangent.cross(normal))
			sides.append(side)
			emitted = true
		if side >= 0 and emitted:
			side_polys[side].append(_plane_key(turned, side))
	var sig := PackedStringArray()
	for polys in side_polys:
		polys.sort()
		sig.append("|".join(polys))
	var result := {"tris": tris, "sides": sides, "sig": sig}
	_prepared_mutex.lock()
	if _prepared.size() >= PREPARED_LIMIT:
		_prepared.clear()
	_prepared[key] = result
	_prepared_mutex.unlock()
	return result


## Un polígono de la pared [side] en las dos coordenadas del plano, a 0,1 mm y sin orden: el de la vecina
## lo recorre al revés.
static func _plane_key(points: PackedVector3Array, side: int) -> String:
	var axis := ChunkMeshBuilder.FACE_AXIS[side]
	var keys := PackedStringArray()
	for p in points:
		keys.append("%d,%d" % [roundi(p[(axis + 1) % 3] * 10000.0), roundi(p[(axis + 2) % 3] * 10000.0)])
	keys.sort()
	return ";".join(keys)


## Emite una celda ya preparada en MeshBuffers, sin los triángulos de los lados de [cull_mask] (bits por
## índice de FACE_DIRS en el marco de la grid).
static func emit_prepared(st: MeshBuffers, prep: Dictionary, offset: Vector3, size: float,
		cull_mask: int = 0) -> void:
	var tris: PackedVector3Array = prep.tris
	var sides: PackedInt32Array = prep.sides
	for i in sides.size():
		var side := sides[i]
		if side >= 0 and cull_mask & (1 << side):
			continue
		var k := i * 6
		st.triangle(tris[k] * size + offset, tris[k + 1] * size + offset, tris[k + 2] * size + offset,
			tris[k + 3], tris[k + 4], tris[k + 5])


## Datos de superficie de una celda del casco para naval_planks.gdshader (CUSTOM0): r = bits de las
## caras que dan a la bodega y de la regala, g = altura de la regala que corona su pared (metros de la
## grid) o un valor enorme si queda lejos, b = tamaño de celda.
## Una cara da a la bodega si bajo el aire de delante está el fondo del casco: bajo el aire de fuera no
## hay nada, porque el pantoque se mete hacia dentro. `memo` se comparte entre las celdas de una
## misma malla para no bajar dos veces por la misma columna.
static func surface_custom(blocks: Dictionary, cell: Vector3i, cell_size: float, memo: Dictionary) -> Color:
	var bits := 0
	for i in _HORIZONTAL.size():
		if _faces_inside(blocks, cell, _HORIZONTAL[i], memo):
			bits |= 1 << i
	var rail_top := 1.0e6
	var top := cell
	for k in ceili(RAIL_REACH / cell_size) + 1:
		if _is_rail(blocks, top, memo):
			rail_top = float(top.y + 1) * cell_size
			if k == 0:
				bits |= RAIL_CAP
			break
		top += Vector3i.UP
		if not _hull_at(blocks, top):
			break
	return Color(float(bits), rail_top, cell_size, 0.0)


static func _hull_at(blocks: Dictionary, cell: Vector3i) -> bool:
	var info = blocks.get(cell)
	return info != null and NavalCubeMerge.is_hull(info)


static func _faces_inside(blocks: Dictionary, cell: Vector3i, dir: Vector3i, memo: Dictionary) -> bool:
	# En una curva la cáscara cruza más de una celda: el aire empieza tras ellas.
	var air := cell + dir
	for i in 3:
		if not _hull_at(blocks, air):
			break
		air += dir
	if _hull_at(blocks, air):
		return false
	return _floor_below(blocks, air, memo)


## Si bajo una celda de aire está el fondo del casco: es aire de la bodega.
static func _floor_below(blocks: Dictionary, air: Vector3i, memo: Dictionary) -> bool:
	var path: Array[Vector3i] = []
	var below := false
	var probe := air
	for i in INSIDE_REACH:
		if memo.has(probe):
			below = memo[probe]
			break
		path.append(probe)
		probe += Vector3i.DOWN
		if _hull_at(blocks, probe):
			below = true
			break
	for visited in path:
		memo[visited] = below
	return below


## Celda de arriba de una pared: nada encima, pared debajo, el aire de fuera a un lado y el de la
## bodega al contrario. El fondo no tiene pared debajo y un escalón del pantoque tiene la pared encima
## por fuera. A lo largo de la eslora solo cuenta una pared que corre de costado a costado (el espejo):
## en el extremo abierto de un tramo, el escalón da al aire de fuera y la cáscara no es igual en cada
## estación, así que detrás puede asomar la bodega.
static func _is_rail(blocks: Dictionary, cell: Vector3i, memo: Dictionary) -> bool:
	if not _is_wall_top(blocks, cell):
		return false
	if _rail_across(blocks, cell, memo):
		return true
	# Canto de fuera de una cima ancha (la punta de la proa, donde se juntan los costados): la bodega
	# queda en diagonal, pero la celda de al lado sí es regala.
	var outside := false
	for dir in _HORIZONTAL:
		if not _hull_at(blocks, cell + dir) and not _floor_below(blocks, cell + dir, memo):
			outside = true
	if outside:
		for dir in _HORIZONTAL:
			if _is_wall_top(blocks, cell + dir) and _rail_across(blocks, cell + dir, memo):
				return true
	return false


static func _is_wall_top(blocks: Dictionary, cell: Vector3i) -> bool:
	return _hull_at(blocks, cell) and not _hull_at(blocks, cell + Vector3i.UP) and _hull_at(blocks, cell + Vector3i.DOWN)


static func _rail_across(blocks: Dictionary, cell: Vector3i, memo: Dictionary) -> bool:
	var keel := (blocks[cell].get("rotation_basis", Basis.IDENTITY) as Basis) * Vector3.BACK
	var beam := Vector3i(Vector3.UP.cross(keel).round())
	var across_wall := _hull_at(blocks, cell + beam) and _hull_at(blocks, cell - beam)
	for dir in _HORIZONTAL:
		if dir != beam and dir != -beam and not across_wall:
			continue
		var outside = _air_across_top(blocks, cell, dir)
		var inside = _air_across_top(blocks, cell, -dir)
		if outside != null and inside != null and not _floor_below(blocks, outside, memo) \
				and _floor_below(blocks, inside, memo):
			return true
	return false


## Aire al que se sale de lado cruzando celdas de la cima, que en una pared curva ocupa dos y en la
## punta de la proa, donde se juntan los costados, unas cuantas; null si alguna tiene pared encima o
## no se sale de la cáscara.
static func _air_across_top(blocks: Dictionary, cell: Vector3i, dir: Vector3i) -> Variant:
	var air := cell + dir
	for i in 6:
		if not _hull_at(blocks, air):
			return air
		if _hull_at(blocks, air + Vector3i.UP):
			return null
		air += dir
	return null
