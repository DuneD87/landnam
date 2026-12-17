class_name ThatchRoofMesh
extends RefCounted

## Faldón a 45° y cumbrera de una celda, extruidos sobre X. Los cantos de unión mantienen
## exactamente su perfil: la cara inferior sigue la pendiente de la grid y el grosor sube
## sobre ella, dejando el espacio completo para los triángulos y los muros de madera.
## La misma geometría alimenta iconos, fantasmas y chunks; la colisión usa su envolvente convexa.
const THICKNESS := 0.18
const COURSE_LIFT := 0.035
const COURSES := 4


static func generate_mesh(ridge: bool = false) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_color(Color.WHITE)
	emit(st, ridge, Vector3(-0.5, 0.0, -0.5), Basis.IDENTITY, 1.0)
	st.generate_tangents()
	return st.commit()


static func generate_collision(ridge: bool = false) -> ConvexPolygonShape3D:
	var points := PackedVector3Array()
	for p: Vector2 in profile(ridge):
		for x: float in [-0.5, 0.5]:
			points.append(Vector3(x, p.y - 0.5, p.x - 0.5))
	var shape := ConvexPolygonShape3D.new()
	shape.points = points
	return shape


## Perfil (Z, Y), antihorario. La cumbrera une dos faldones separados por una celda:
## su cara inferior queda a Y=0 y el caballete a Y=0,5 + THICKNESS.
static func profile(ridge: bool = false) -> PackedVector2Array:
	var result := PackedVector2Array([Vector2(0, 0)])
	if ridge:
		result.append(Vector2(1, 0))
		result.append(Vector2(1, THICKNESS))
		result.append(Vector2(0.8, 0.31 + THICKNESS))
		result.append(Vector2(0.6, 0.48 + THICKNESS))
		result.append(Vector2(0.5, 0.5 + THICKNESS))
		result.append(Vector2(0.4, 0.48 + THICKNESS))
		result.append(Vector2(0.2, 0.31 + THICKNESS))
	else:
		result.append(Vector2(1, 1))
		result.append(Vector2(1, 1.0 + THICKNESS))
		for i in range(COURSES - 1, 0, -1):
			var z := float(i) / COURSES
			result.append(Vector2(z, z + COURSE_LIFT + THICKNESS))
			result.append(Vector2(z, z + THICKNESS))
	result.append(Vector2(0, THICKNESS))
	return result


static func volume_factor(ridge: bool = false) -> float:
	var outline := profile(ridge)
	var area := 0.0
	for i in outline.size():
		area += outline[i].cross(outline[(i + 1) % outline.size()])
	return absf(area) * 0.5


static func emit(st, ridge: bool, offset: Vector3, rot: Basis,
	size: float, flip: bool = false) -> void:
	var outline := profile(ridge)
	for i in outline.size():
		var a := outline[i]
		var b := outline[(i + 1) % outline.size()]
		_quad(st, Vector3(0, a.y, a.x), Vector3(1, a.y, a.x),
			Vector3(1, b.y, b.x), Vector3(0, b.y, b.x), offset, rot, size, flip)

	# Las capas hacen cóncavo el perfil del faldón; un abanico de triángulos lo rellenaría mal.
	var indices := Geometry2D.triangulate_polygon(outline)
	for i in range(0, indices.size(), 3):
		var a := outline[indices[i]]
		var b := outline[indices[i + 1]]
		var c := outline[indices[i + 2]]
		_triangle(st, Vector3(0, a.y, a.x), Vector3(0, b.y, b.x), Vector3(0, c.y, c.x),
			offset, rot, size, flip)
		_triangle(st, Vector3(1, c.y, c.x), Vector3(1, b.y, b.x), Vector3(1, a.y, a.x),
			offset, rot, size, flip)


## Triángulos ya girados de cada pieza (6 y 7, faldón y cumbrera; HIP_IDS), en unidades de celda y por
## giro y reflejo, para MeshBuffers: [a, b, c, n, u, v] por triángulo en orden de dibujo, con la UV
## planar uv = (p · u, p · v). Cada malla de un tejado los recalculaba triángulo a triángulo. Los
## comparten los hilos que mallan chunks, de ahí el mutex.
static var _prepared := {}
static var _prepared_mutex := Mutex.new()
const PREPARED_LIMIT := 4096


## {tris: PackedVector3Array (6 por triángulo), sides: PackedInt32Array (la cara de la celda, índice de
## ChunkMeshBuilder.FACE_DIRS en el marco LOCAL, en la que cae el triángulo, o -1), inside:
## PackedByteArray (1 si además cabe en el cuadrado de esa cara: un cubo vecino lo tapa entero)}.
static func prepared(id: int, rot: Basis, flip: bool) -> Dictionary:
	var key := [id, rot, flip]
	# Todo bajo el mutex: piece_triangles rellena _pieces la primera vez, y dos hilos a la vez lo
	# romperían. Solo se calcula una vez por pieza y giro.
	_prepared_mutex.lock()
	var hit: Variant = _prepared.get(key)
	if hit != null:
		_prepared_mutex.unlock()
		return hit
	var tris := PackedVector3Array()
	var sides := PackedInt32Array()
	var inside := PackedByteArray()
	var center := Vector3.ONE * 0.5
	for t in _local_triangles(id):
		var a := t[0]
		var b := t[1]
		var c := t[2]
		var local_normal := (b - a).cross(c - a).normalized()
		var local_u := ChunkMeshBuilder.uv_tangent(local_normal)
		var pa := rot * (a - center) + center
		var pb := rot * (b - center) + center
		var pc := rot * (c - center) + center
		if flip:
			tris.append(pa)
			tris.append(pb)
			tris.append(pc)
		else:
			tris.append(pa)
			tris.append(pc)
			tris.append(pb)
		tris.append((rot * local_normal).normalized())
		tris.append(rot * local_u)
		tris.append(rot * local_u.cross(local_normal))
		var side := ChunkMeshBuilder.cell_side(a, b, c)
		sides.append(side)
		inside.append(1 if side >= 0 and ChunkMeshBuilder.within_cell(a, b, c) else 0)
	var result := {"tris": tris, "sides": sides, "inside": inside}
	if _prepared.size() >= PREPARED_LIMIT:
		_prepared.clear()
	_prepared[key] = result
	_prepared_mutex.unlock()
	return result


## Los triángulos sin girar de una pieza, en el orden y con el giro con que los emite emit/emit_piece.
static func _local_triangles(id: int) -> Array[PackedVector3Array]:
	if id in HIP_IDS:
		return piece_triangles(id)
	var out: Array[PackedVector3Array] = []
	var outline := profile(id == 7)
	for i in outline.size():
		var a := outline[i]
		var b := outline[(i + 1) % outline.size()]
		var qa := Vector3(0, a.y, a.x)
		var qb := Vector3(1, a.y, a.x)
		var qc := Vector3(1, b.y, b.x)
		var qd := Vector3(0, b.y, b.x)
		out.append(PackedVector3Array([qa, qb, qc]))
		out.append(PackedVector3Array([qa, qc, qd]))
	var indices := Geometry2D.triangulate_polygon(outline)
	for i in range(0, indices.size(), 3):
		var a := outline[indices[i]]
		var b := outline[indices[i + 1]]
		var c := outline[indices[i + 2]]
		out.append(PackedVector3Array([Vector3(0, a.y, a.x), Vector3(0, b.y, b.x), Vector3(0, c.y, c.x)]))
		out.append(PackedVector3Array([Vector3(1, c.y, c.x), Vector3(1, b.y, b.x), Vector3(1, a.y, a.x)]))
	return out


## Emite la pieza [id] ya preparada en MeshBuffers. Se quitan los triángulos de las caras de la celda
## (bits por índice local de FACE_DIRS) de [same_mask], donde la vecina es una pieza idéntica y los
## tapa enteros, y los de [solid_mask] que caben en el cuadrado de la cara, donde hay un cubo opaco.
static func emit_prepared(st: MeshBuffers, id: int, offset: Vector3, rot: Basis, size: float, flip: bool,
		solid_mask: int = 0, same_mask: int = 0) -> bool:
	var prep := prepared(id, rot, flip)
	var tris: PackedVector3Array = prep.tris
	var sides: PackedInt32Array = prep.sides
	var inside: PackedByteArray = prep.inside
	var emitted := false
	for i in sides.size():
		var side := sides[i]
		if side >= 0:
			var bit := 1 << side
			if same_mask & bit or (solid_mask & bit and inside[i] == 1):
				continue
		var k := i * 6
		st.triangle(tris[k] * size + offset, tris[k + 1] * size + offset, tris[k + 2] * size + offset,
			tris[k + 3], tris[k + 4], tris[k + 5])
		emitted = true
	return emitted


static func _quad(st, a: Vector3, b: Vector3, c: Vector3, d: Vector3,
	offset: Vector3, rot: Basis, size: float, flip: bool) -> void:
	_triangle(st, a, b, c, offset, rot, size, flip)
	_triangle(st, a, c, d, offset, rot, size, flip)


static func _triangle(st, a: Vector3, b: Vector3, c: Vector3,
	offset: Vector3, rot: Basis, size: float, flip: bool) -> void:
	var local_normal := (b - a).cross(c - a).normalized()
	var normal := (rot * local_normal).normalized()
	# Proyectar sobre los ejes girados conserva las fibras a favor de la pendiente incluso
	# al girar o reflejar la pieza. Las UV en metros continúan entre módulos vecinos.
	var local_u := ChunkMeshBuilder.uv_tangent(local_normal)
	var u := rot * local_u
	var v := rot * local_u.cross(local_normal)
	var center := Vector3.ONE * size * 0.5
	if st is MeshBuffers:
		var pa := rot * (a * size - center) + center + offset
		var pb := rot * (b * size - center) + center + offset
		var pc := rot * (c * size - center) + center + offset
		if flip:
			(st as MeshBuffers).triangle(pa, pb, pc, normal, u, v)
		else:
			(st as MeshBuffers).triangle(pa, pc, pb, normal, u, v)
		return
	var vertices := [a, b, c] if flip else [a, c, b]
	for p: Vector3 in vertices:
		var position := rot * (p * size - center) + center + offset
		st.set_normal(normal)
		st.set_uv(Vector2(position.dot(u), position.dot(v)))
		st.add_vertex(position)


# --- Tejado a cuatro aguas -----------------------------------------------------------------------

## Las piezas del tejado a cuatro aguas, por el id de su bloque (BlockDatabase):
## - HIP_ID, la esquina de limatesa: donde se juntan el faldón del lado largo y el del testero. Baja
##   hacia -X y hacia -Z (su punta alta es la esquina +X +Z). Es el faldón (que sube hacia +Z) en la
##   mitad x ≥ z de la celda y su reflejo por el plano x = z en la otra: el alto es el del menor de
##   los dos, con las mismas hiladas, así que casa con los faldones de los dos lados.
## - RIDGE_END_ID, el remate de la cumbrera: la cumbrera con la punta de -X cortada por el plano del
##   faldón del testero (que sube hacia +X), donde llegan las dos limatesas.
## - APEX_ID, la cúspide: la cumbrera cortada por los dos lados, la de un tejado de base cuadrada.
## Y las de los tejados de planta en L o redonda (HouseDesign), donde dos faldones se juntan en un rincón:
## - VALLEY_ID, la limahoya: solo la celda de la diagonal -X -Z queda más baja; el faldón de -Z y el de -X
##   se juntan en la diagonal formando un canal;
## - VALLEYS_ID, dos limahoyas: las diagonales -X -Z y -X +Z (una cresta corta entre dos rincones);
## - CROSS_ID, las cuatro diagonales: la punta de un tejado redondo, con un canal hacia cada esquina;
## - HIP_VALLEY_ID, limatesa y limahoya: bajan -X y -Z (como la limatesa) y también la diagonal +X +Z (el
##   cruce de dos cumbreras en el rincón de una L).
const HIP_ID := 16
const RIDGE_END_ID := 17
const APEX_ID := 18
const VALLEY_ID := 19
const VALLEYS_ID := 20
const CROSS_ID := 21
const HIP_VALLEY_ID := 22
const HIP_IDS: Array[int] = [HIP_ID, RIDGE_END_ID, APEX_ID, VALLEY_ID, VALLEYS_ID, CROSS_ID, HIP_VALLEY_ID]
## Los ocho vecinos de una celda del tejado (dx, dz), por el bit de cada uno en las máscaras.
const NEIGHBORS: Array[Vector2i] = [Vector2i(0, -1), Vector2i(1, -1), Vector2i(1, 0), Vector2i(1, 1),
	Vector2i(0, 1), Vector2i(-1, 1), Vector2i(-1, 0), Vector2i(-1, -1)]
## Qué vecinos quedan más bajos (bits de NEIGHBORS) en cada pieza sin girar. La cara de arriba de la
## pieza está a la distancia (la mayor de las de los dos ejes) a lo más bajo: con eso, los faldones,
## limatesas, limahoyas y cumbreras de celdas vecinas casan siempre (HouseDesign las elige así).
const PIECE_MASKS := {
	6: 0b00000001, 7: 0b00010001, HIP_ID: 0b01000001, RIDGE_END_ID: 0b01010001, APEX_ID: 0b01010101,
	VALLEY_ID: 0b10000000, VALLEYS_ID: 0b10100000, CROSS_ID: 0b10101010, HIP_VALLEY_ID: 0b01001001,
}
const _EPS := 1e-5

## Los triángulos de cada pieza ya hechos (id → Array[PackedVector3Array]).
static var _pieces := {}


static func generate_piece_mesh(id: int) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_color(Color.WHITE)
	emit_piece(st, id, Vector3(-0.5, 0.0, -0.5), Basis.IDENTITY, 1.0)
	st.generate_tangents()
	return st.commit()


## La envolvente convexa de la pieza, centrada en la celda como las demás formas.
static func generate_piece_collision(id: int) -> ConvexPolygonShape3D:
	var points := PackedVector3Array()
	var seen := {}
	for t in piece_triangles(id):
		for p: Vector3 in t:
			var key := p.snapped(Vector3.ONE * _EPS)
			if not seen.has(key):
				seen[key] = true
				points.append(p - Vector3.ONE * 0.5)
	var shape := ConvexPolygonShape3D.new()
	shape.points = points
	return shape


## Fracción de la celda que ocupa la pieza (la malla es cerrada: teorema de la divergencia).
static func piece_volume(id: int) -> float:
	var volume := 0.0
	for t in piece_triangles(id):
		volume += t[0].dot(t[1].cross(t[2]))
	return absf(volume) / 6.0


static func emit_piece(st, id: int, offset: Vector3, rot: Basis, size: float,
		flip: bool = false) -> void:
	for t in piece_triangles(id):
		_triangle(st, t[0], t[1], t[2], offset, rot, size, flip)


## Los triángulos de la pieza [id] en la celda (0-1), con la normal de fuera en (b - a) × (c - a),
## como los de emit.
static func piece_triangles(id: int) -> Array[PackedVector3Array]:
	if _pieces.has(id):
		return _pieces[id]
	var out: Array[PackedVector3Array] = []
	match id:
		HIP_ID:
			# Las dos mitades se tocan en x = z con el mismo corte: juntas, la pieza queda cerrada.
			var half := _clip(_solid(false), Plane(Vector3(1, 0, -1).normalized(), 0.0))
			out.append_array(half)
			for t in half:
				out.append(PackedVector3Array([_swap_xz(t[0]), _swap_xz(t[2]), _swap_xz(t[1])]))
		RIDGE_END_ID, APEX_ID:
			# El faldón del testero de -X sigue en esta celda por y = x + THICKNESS; el de +X, por
			# y = 1 - x + THICKNESS. La cumbrera es convexa: cada corte se tapa con su sección.
			out = _clip_capped(_solid(true), Plane(Vector3(1, -1, 0).normalized(), -THICKNESS / sqrt(2.0)))
			if id == APEX_ID:
				out = _clip_capped(out, Plane(Vector3(-1, -1, 0).normalized(), -(1.0 + THICKNESS) / sqrt(2.0)))
		VALLEY_ID, VALLEYS_ID, CROSS_ID, HIP_VALLEY_ID:
			out = mask_triangles(PIECE_MASKS[id])
	_pieces[id] = out
	return out


## El alto de la cara de abajo de una pieza con los vecinos más bajos de [mask] en el punto ([x], [z]) de
## la celda (0-1): la distancia, por el mayor de los dos ejes, a la celda más baja más cercana.
static func mask_height(mask: int, x: float, z: float) -> float:
	var h := 1.0
	for i in 8:
		if mask & (1 << i) == 0:
			continue
		var n := NEIGHBORS[i]
		var fx := x if n.x < 0 else 1.0 - x
		var fz := z if n.y < 0 else 1.0 - z
		var f := fz if n.x == 0 else (fx if n.y == 0 else maxf(fx, fz))
		h = minf(h, f)
	return h


## La pieza de los vecinos más bajos [mask], cerrada: una capa de THICKNESS sobre mask_height, con las
## mismas hiladas que el faldón (cada una levanta su borde de abajo COURSE_LIFT), que siguen las curvas
## de nivel. La celda se parte en ocho triángulos (por sus diagonales y medianas): en cada uno el alto es
## lineal, y cada hilada es un polígono convexo con la cara de arriba plana.
static func mask_triangles(mask: int) -> Array[PackedVector3Array]:
	var out: Array[PackedVector3Array] = []
	var center := Vector2(0.5, 0.5)
	var corners: Array[Vector2] = [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]
	for side in 4:
		var a := corners[side]
		var b := corners[(side + 1) % 4]
		var mid := (a + b) * 0.5
		for tri: Array in [[a, mid, center], [mid, b, center]]:
			for course in COURSES:
				var poly: Array[Vector2] = []
				poly.assign(tri)
				poly = _band_clip(poly, mask, float(course) / COURSES, 1.0)
				poly = _band_clip(poly, mask, float(course + 1) / COURSES, -1.0)
				# Una cresta de alto justo en el límite de una hilada deja un polígono sin área: nada.
				if poly.size() >= 3 and absf(_area(poly)) > 1e-6:
					_emit_band(out, poly, mask, course)
	return out


static func _area(poly: Array[Vector2]) -> float:
	var area := 0.0
	for i in poly.size():
		area += poly[i].cross(poly[(i + 1) % poly.size()])
	return area * 0.5


## Lo de [poly] (donde el alto es lineal) con el alto a un lado de [level]: [side] 1, por encima; -1, por
## debajo.
static func _band_clip(poly: Array[Vector2], mask: int, level: float, side: float) -> Array[Vector2]:
	var out: Array[Vector2] = []
	for i in poly.size():
		var a := poly[i]
		var b := poly[(i + 1) % poly.size()]
		var da := (mask_height(mask, a.x, a.y) - level) * side
		var db := (mask_height(mask, b.x, b.y) - level) * side
		if da >= -_EPS:
			out.append(a)
		if (da > _EPS and db < -_EPS) or (da < -_EPS and db > _EPS):
			out.append(a.lerp(b, da / (da - db)))
	return out


## El alto de la cara de arriba en la hilada [course] donde la de abajo está a [h].
static func _top(h: float, course: int) -> float:
	var lift := float(course + 1) - h * COURSES if course > 0 else 0.0
	return h + THICKNESS + COURSE_LIFT * lift


## La hilada [course] sobre el polígono [poly]: arriba, abajo, los lados en el borde de la celda y el
## escalón de su borde de abajo.
static func _emit_band(out: Array[PackedVector3Array], poly: Array[Vector2], mask: int, course: int) -> void:
	var low: Array[Vector3] = []
	var high: Array[Vector3] = []
	var mid := Vector2.ZERO
	for p in poly:
		var h := mask_height(mask, p.x, p.y)
		low.append(Vector3(p.x, h, p.y))
		high.append(Vector3(p.x, _top(h, course), p.y))
		mid += p
	mid /= poly.size()
	for i in range(1, poly.size() - 1):
		_face(out, [high[0], high[i], high[i + 1]], Vector3.UP)
		_face(out, [low[0], low[i], low[i + 1]], Vector3.DOWN)
	var floor_level := float(course) / COURSES
	for i in poly.size():
		var j := (i + 1) % poly.size()
		var a := poly[i]
		var b := poly[j]
		var outward := Vector3.ZERO
		for axis in 2:
			if absf(a[axis]) < _EPS and absf(b[axis]) < _EPS:
				outward = Vector3(-1, 0, 0) if axis == 0 else Vector3(0, 0, -1)
			elif absf(a[axis] - 1.0) < _EPS and absf(b[axis] - 1.0) < _EPS:
				outward = Vector3(1, 0, 0) if axis == 0 else Vector3(0, 0, 1)
		var step_i := course > 0 and absf(low[i].y - floor_level) <= _EPS
		var step_j := course > 0 and absf(low[j].y - floor_level) <= _EPS
		if outward != Vector3.ZERO:
			# El lado, en abanico desde su centro: donde llega el escalón, la arista vertical se parte en la
			# cara de arriba de la hilada de debajo (que no quede una T con su lado y el escalón).
			var side: Array[Vector3] = [low[i], low[j]]
			if step_j:
				side.append(Vector3(b.x, low[j].y + THICKNESS, b.y))
			side.append(high[j])
			side.append(high[i])
			if step_i:
				side.append(Vector3(a.x, low[i].y + THICKNESS, a.y))
			var hub := Vector3.ZERO
			for p in side:
				hub += p
			hub /= side.size()
			for k in side.size():
				_face(out, [hub, side[k], side[(k + 1) % side.size()]], outward)
			continue
		# El escalón: el borde de abajo de la hilada, de la cara de arriba de la de debajo a la suya.
		if not step_i or not step_j:
			continue
		var edge := b - a
		var away := Vector2(edge.y, -edge.x)
		if away.dot((a + b) * 0.5 - mid) < 0.0:
			away = -away
		var under_i := Vector3(a.x, low[i].y + THICKNESS, a.y)
		var under_j := Vector3(b.x, low[j].y + THICKNESS, b.y)
		var hint := Vector3(away.x, 0.0, away.y)
		_face(out, [under_i, under_j, high[j]], hint)
		_face(out, [under_i, high[j], high[i]], hint)


## Añade el triángulo [tri] a [out] con la normal de fuera ((b - a) × (c - a)) hacia [outward].
static func _face(out: Array[PackedVector3Array], tri: Array, outward: Vector3) -> void:
	var a: Vector3 = tri[0]
	var b: Vector3 = tri[1]
	var c: Vector3 = tri[2]
	var normal := (b - a).cross(c - a)
	if normal.length_squared() <= 1e-12:
		return
	if normal.dot(outward) < 0.0:
		out.append(PackedVector3Array([a, c, b]))
	else:
		out.append(PackedVector3Array([a, b, c]))


## El faldón o la cumbrera enteros como triángulos (los mismos que emit).
static func _solid(ridge: bool) -> Array[PackedVector3Array]:
	var out: Array[PackedVector3Array] = []
	var outline := profile(ridge)
	for i in outline.size():
		var a := outline[i]
		var b := outline[(i + 1) % outline.size()]
		var p0 := Vector3(0, a.y, a.x)
		var p1 := Vector3(1, a.y, a.x)
		var p2 := Vector3(1, b.y, b.x)
		var p3 := Vector3(0, b.y, b.x)
		out.append(PackedVector3Array([p0, p1, p2]))
		out.append(PackedVector3Array([p0, p2, p3]))
	var indices := Geometry2D.triangulate_polygon(outline)
	for i in range(0, indices.size(), 3):
		var a := outline[indices[i]]
		var b := outline[indices[i + 1]]
		var c := outline[indices[i + 2]]
		out.append(PackedVector3Array([Vector3(0, a.y, a.x), Vector3(0, b.y, b.x), Vector3(0, c.y, c.x)]))
		out.append(PackedVector3Array([Vector3(1, c.y, c.x), Vector3(1, b.y, b.x), Vector3(1, a.y, a.x)]))
	return out


static func _swap_xz(p: Vector3) -> Vector3:
	return Vector3(p.z, p.y, p.x)


## Lo de [tris] que queda del lado de la normal de [plane] (o en él), sin tapar el corte.
static func _clip(tris: Array[PackedVector3Array], plane: Plane) -> Array[PackedVector3Array]:
	var out: Array[PackedVector3Array] = []
	for t in tris:
		var poly := PackedVector3Array()
		for i in 3:
			var a := t[i]
			var b := t[(i + 1) % 3]
			var da := plane.distance_to(a)
			var db := plane.distance_to(b)
			if da >= -_EPS:
				poly.append(a)
			if (da > _EPS and db < -_EPS) or (da < -_EPS and db > _EPS):
				poly.append(a.lerp(b, da / (da - db)))
		for i in range(1, poly.size() - 1):
			var tri := PackedVector3Array([poly[0], poly[i], poly[i + 1]])
			if (tri[1] - tri[0]).cross(tri[2] - tri[0]).length_squared() > 1e-12:
				out.append(tri)
	return out


## Como _clip, y tapa el corte con la sección: solo vale para un sólido convexo, cuya sección es un
## polígono convexo con los puntos del corte en su borde.
static func _clip_capped(tris: Array[PackedVector3Array], plane: Plane) -> Array[PackedVector3Array]:
	var out := _clip(tris, plane)
	var points: Array[Vector3] = []
	var seen := {}
	for t in out:
		for p: Vector3 in t:
			if absf(plane.distance_to(p)) <= _EPS:
				var key := p.snapped(Vector3.ONE * _EPS)
				if not seen.has(key):
					seen[key] = true
					points.append(p)
	if points.size() < 3:
		return out
	var center := Vector3.ZERO
	for p in points:
		center += p
	center /= points.size()
	var u := plane.normal.cross(Vector3.UP if absf(plane.normal.y) < 0.9 else Vector3.RIGHT).normalized()
	var v := plane.normal.cross(u)
	points.sort_custom(func(a: Vector3, b: Vector3) -> bool:
		return atan2((a - center).dot(v), (a - center).dot(u)) < atan2((b - center).dot(v), (b - center).dot(u)))
	for i in points.size():
		var tri := PackedVector3Array([center, points[i], points[(i + 1) % points.size()]])
		var normal := (tri[1] - tri[0]).cross(tri[2] - tri[0])
		if normal.length_squared() <= 1e-12:
			continue
		# La tapa mira hacia lo que se ha quitado: contra la normal del plano.
		if normal.dot(plane.normal) > 0.0:
			tri = PackedVector3Array([tri[0], tri[2], tri[1]])
		out.append(tri)
	return out
