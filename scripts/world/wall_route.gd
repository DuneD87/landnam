extends RefCounted

## Tramos largos entre el pueblo y el campo. La rejilla de GroundPath puede no abarcar el
## portón ni aunque se explore entera. Aquí solo se resuelve por qué hueco y por qué esquinas
## ir. Cada tramo se anda con la física y el buscador local de siempre.
## Puntos en el marco del terreno, como Wall.vertices y los caminos del compañero.

const MARGIN := 1.4

var _origin: Vector3
var _x: Vector3
var _y: Vector3
var _points := PackedVector3Array()
var _graph := AStar2D.new()
var _sides: Array[Vector2] = []
var _corners: Array[Vector2] = []
var _radii := PackedFloat32Array()
var _along: Array[Vector2i] = []


func find(terrain: Node3D, from: Vector3, to: Vector3) -> PackedVector3Array:
	var tree := terrain.get_tree()
	_origin = from
	var up := from.normalized()
	_x = (to - from).slide(up).normalized()
	_y = up.cross(_x)
	if _x.is_zero_approx():
		return PackedVector3Array()
	_add(from)
	_add(to)
	var goal := _flat(to)
	var walls := {}
	for node in tree.get_nodes_in_group(Wall.GROUP):
		var wall := node as Wall
		if wall == null or wall.is_queued_for_deletion() or wall.vertices.size() < 2:
			continue
		var vertices := wall.vertices
		var count := vertices.size() if wall.closed else vertices.size() - 1
		# La proyección de la otra cara del planeta también cae aquí.
		if vertices[0].distance_to(from) > from.distance_to(to) + WallDesign.MAX_SIDE * count:
			continue
		for i in count:
			var a := _flat(vertices[i])
			var b := _flat(vertices[(i + 1) % vertices.size()])
			if Geometry2D.segment_intersects_segment(Vector2.ZERO, goal, a, b) != null:
				walls[wall] = true
				_outline(wall, count)
				break
	if walls.is_empty():
		return PackedVector3Array()
	var first_passage := _points.size()
	_passages(terrain, walls)
	# Solo desde el origen, el destino y los pasos se mira a todas las esquinas.
	# Entre esquinas basta seguir el perímetro, sin probar todas las parejas.
	for edge in _along:
		_link(edge.x, edge.y)
	for i in range(2, first_passage):
		_link(i, 0)
		_link(i, 1)
	for i in range(first_passage, _points.size()):
		for j in i:
			_link(i, j)
	var route := PackedVector3Array()
	for id in _graph.get_id_path(0, 1):
		if id > 1:
			route.append(_points[id])
	return route


func _flat(point: Vector3) -> Vector2:
	var offset := point - _origin
	return Vector2(offset.dot(_x), offset.dot(_y))


func _add(point: Vector3) -> int:
	var id := _points.size()
	_points.append(point)
	_graph.add_point(id, _flat(point))
	return id


func _outline(wall: Wall, count: int) -> void:
	var vertices := wall.vertices
	var n := vertices.size()
	var normals := WallDesign._inward(vertices, count, wall.closed, wall.flip)
	var half := float(wall.design.thickness) * 0.5
	var first := _points.size()
	for i in count:
		var a := first + 2 * i
		var b := first + 2 * ((i + 1) % n)
		_along.append(Vector2i(a, b))
		_along.append(Vector2i(a + 1, b + 1))
		_sides.append(_flat(vertices[i]))
		_sides.append(_flat(vertices[(i + 1) % n]))
	for i in n:
		var radius := half
		# Los guardados anteriores al trazado editable solo conservan la explanada
		# de cada torre. Evita reconstruir todas las calzadas para conocer su radio.
		var tower := wall.towers[i] == 1 if i < wall.towers.size() else (
			i < wall.pad_roads.size() and str(wall.pad_roads[i]) != "")
		if tower:
			radius = WallDesign.tower_reach(wall.design)
		var corner := vertices[i]
		_corners.append(_flat(corner))
		_radii.append(radius + GroundPath.RADIUS)
		var margin := radius + MARGIN
		if not wall.closed and (i == 0 or i == n - 1):
			var tip := _points.size()
			_along.append(Vector2i(tip, tip + 1))
			var end := (corner - vertices[1 if i == 0 else n - 2]).normalized()
			corner += end * margin
			var normal := normals[0 if i == 0 else count - 1]
			_add(corner + normal * margin)
			_add(corner - normal * margin)
		else:
			var bisector := (normals[i - 1] + normals[i]).normalized()
			var offset := bisector * margin / maxf(0.35, bisector.dot(normals[i]))
			_add(corner + offset)
			_add(corner - offset)


func _passages(terrain: Node3D, walls: Dictionary) -> void:
	var local := terrain.global_transform.affine_inverse()
	var leaves: Array[RID] = []
	var passages: Array[Array] = []
	for node in terrain.get_tree().get_nodes_in_group(WoodenDoor.GROUP):
		var door := node as WoodenDoor
		if door == null or door.get_parent().is_queued_for_deletion():
			continue
		var id := str(door.get_parent().get_meta(&"grid_id", ""))
		var wall := Wall.of_grid(id)
		# Las puertas de una torre dan al interior de la torre o al adarve.
		if wall == null or not walls.has(wall) or not Wall.anchors(id):
			continue
		var frame := door.passage_frame()
		var size := GroundPath.door_size(door)
		if size.y < GroundPath.HEIGHT or size.x < GroundPath.RADIUS * 2.0 \
				or frame.basis.y.dot((frame.origin - terrain.global_position).normalized()) < 0.9:
			continue
		var leaf := door.get_parent() as CollisionObject3D
		if leaf != null:
			leaves.append(leaf.get_rid())
		# En WallDesign +Z apunta hacia dentro. La hoja va a ras de la cara interior
		# de la primera fila. El portón tiene dos hojas y sus torres sobresalen 1 m.
		if door.paired and door.hinge > 0:
			continue
		var extra := 1.0 if door.paired else 0.0
		var outer := frame.origin - frame.basis.z * (1.0 + extra)
		var inner := frame.origin + frame.basis.z * (float(wall.design.thickness) - 1.0 + extra)
		passages.append([frame.basis, outer, inner])

	# Comprueba el hueco físico una vez por viaje. Puede haber un bloque puesto en el
	# paso. Las dos hojas del portón se abren juntas y no deben taparse una a otra.
	if passages.is_empty():
		return
	var space := terrain.get_world_3d().direct_space_state
	var capsule := CapsuleShape3D.new()
	capsule.radius = GroundPath.RADIUS
	capsule.height = GroundPath.HEIGHT - 0.3
	var query := PhysicsShapeQueryParameters3D.new()
	query.collision_mask = PhysicsLayers.WORLD
	query.shape = capsule
	query.exclude = leaves
	for passage in passages:
		var basis: Basis = passage[0]
		var outer: Vector3 = passage[1]
		var inner: Vector3 = passage[2]
		query.transform = Transform3D(basis, outer + basis.y * (0.3 + capsule.height * 0.5))
		query.motion = Vector3.ZERO
		if not space.intersect_shape(query, 1).is_empty():
			continue
		query.motion = inner - outer
		if space.cast_motion(query)[0] < 1.0:
			continue
		var outside := _add(local * (outer - basis.z * MARGIN))
		var inside := _add(local * (inner + basis.z * MARGIN))
		_graph.connect_points(outside, inside)


func _link(start: int, end: int) -> void:
	var a := _graph.get_point_position(start)
	var b := _graph.get_point_position(end)
	for i in range(0, _sides.size(), 2):
		if Geometry2D.segment_intersects_segment(a, b, _sides[i], _sides[i + 1]) != null:
			return
	for i in _corners.size():
		var corner := _corners[i]
		if Geometry2D.get_closest_point_to_segment(corner, a, b).distance_to(corner) < _radii[i]:
			return
	_graph.connect_points(start, end)
