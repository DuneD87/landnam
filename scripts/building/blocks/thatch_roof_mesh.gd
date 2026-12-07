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


static func emit(st: SurfaceTool, ridge: bool, offset: Vector3, rot: Basis,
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


static func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3,
	offset: Vector3, rot: Basis, size: float, flip: bool) -> void:
	_triangle(st, a, b, c, offset, rot, size, flip)
	_triangle(st, a, c, d, offset, rot, size, flip)


static func _triangle(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3,
	offset: Vector3, rot: Basis, size: float, flip: bool) -> void:
	var local_normal := (b - a).cross(c - a).normalized()
	var normal := (rot * local_normal).normalized()
	# Proyectar sobre los ejes girados conserva las fibras a favor de la pendiente incluso
	# al girar o reflejar la pieza. Las UV en metros continúan entre módulos vecinos.
	var local_u := ChunkMeshBuilder.uv_tangent(local_normal)
	var u := rot * local_u
	var v := rot * local_u.cross(local_normal)
	var center := Vector3.ONE * size * 0.5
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
const HIP_ID := 16
const RIDGE_END_ID := 17
const APEX_ID := 18
const HIP_IDS: Array[int] = [HIP_ID, RIDGE_END_ID, APEX_ID]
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


static func emit_piece(st: SurfaceTool, id: int, offset: Vector3, rot: Basis, size: float,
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
	_pieces[id] = out
	return out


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
