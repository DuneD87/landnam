class_name Fence
extends Node3D

## Una cerca de postes y varas sobre el terreno, puesta poste a poste con el martillo (PlayerFencing).
## Es una fila de postes (posts, en su marco: los pies en el suelo); entre cada uno y el siguiente va un
## tramo de varas o un portillo (FenceGate). Cerrada (closed), el último poste se une al primero y lo de
## dentro es un cercado: el ganado que espera dentro pasea por él (FarmAnimal). Choca con todo (capa
## WORLD): el ganado no sale salvo por un portillo abierto.
##
## Se guarda como un objeto más del planeta (save_category "planet"). Ver docs/livestock.md.

const GROUP := &"fence"
const SCENE := "res://scenes/world/fence.tscn"
## Lo más largo de una cerca, en postes.
const MAX_POSTS := 96

## Los pies de cada poste (marco de la cerca).
var posts: Array[Vector3] = []
## Si el último poste se une al primero.
var closed := false
## Tramo con portillo -> hacia dónde está abierto (0 cerrado, 1 o -1). El tramo i va del poste i al
## i + 1 (cerrada, el último al primero).
var gates := {}

var entity_id := ""
var save_category := "planet"
var discard_on_load := true

var _mesh: MeshInstance3D
var _body: StaticBody3D
var _gate_nodes := {}


## Una cerca nueva colgada de [parent] (el planeta) con un primer poste en [foot] (mundo) y la
## vertical [up].
static func create(parent: Node, foot: Vector3, up: Vector3) -> Fence:
	var fence := (load(SCENE) as PackedScene).instantiate() as Fence
	var y := up.normalized()
	var x := y.cross(Vector3.FORWARD if absf(y.z) < 0.9 else Vector3.RIGHT).normalized()
	parent.add_child(fence)
	fence.global_transform = Transform3D(Basis(x, y, x.cross(y)), foot)
	fence.posts = [Vector3.ZERO]
	fence.rebuild()
	return fence


func _ready() -> void:
	add_to_group(GROUP)
	add_to_group(GameManager.SAVEABLE_GROUP)
	if entity_id == "":
		entity_id = "fence_%d_%d" % [Time.get_unix_time_from_system(), randi()]
	_mesh = MeshInstance3D.new()
	_mesh.name = "Mesh"
	add_child(_mesh)
	_body = StaticBody3D.new()
	_body.name = "Body"
	_body.collision_layer = PhysicsLayers.WORLD
	_body.collision_mask = 0
	add_child(_body)
	if not posts.is_empty():
		rebuild()


# --- Lo que es ------------------------------------------------------------------------------------

func segment_count() -> int:
	if posts.size() < 2:
		return 0
	return posts.size() if closed else posts.size() - 1


## Los dos postes del tramo [i].
func segment_posts(i: int) -> Vector2i:
	return Vector2i(i, (i + 1) % posts.size())


## Los pies del poste [i] (mundo).
func post_world(i: int) -> Vector3:
	return global_transform * posts[i]


## La vertical del poste [i] (marco de la cerca): hacia fuera desde el centro del planeta.
func up_at(i: int) -> Vector3:
	return _up_local(posts[i])


func _up_local(local: Vector3) -> Vector3:
	var terrain := get_parent().get("voxel_terrain") as Node3D if get_parent() != null else null
	if terrain == null:
		return Vector3.UP
	var center := global_transform.affine_inverse() * terrain.global_position
	var up := (local - center).normalized()
	return up if up.is_finite() and not up.is_zero_approx() else Vector3.UP


## Si [i] es un poste de una punta (de una cerca abierta).
func is_end(i: int) -> bool:
	return not closed and (i == 0 or i == posts.size() - 1)


## Lo de la cerca más cerca de [point] (mundo) a menos de [reach] m: {"kind": &"post" o &"segment",
## "index", "distance"}, o vacío. Un poste gana a un tramo si está a menos de [post_reach].
func part_at(point: Vector3, reach: float, post_reach := 0.45) -> Dictionary:
	var local := global_transform.affine_inverse() * point
	var best := {}
	for i in posts.size():
		var up := up_at(i)
		var flat := (local - posts[i]).slide(up)
		var rise := (local - posts[i]).dot(up)
		if rise < -1.0 or rise > FenceMesh.POST_HEIGHT + 0.6:
			continue
		var d := flat.length()
		if d <= post_reach and (best.is_empty() or d < float(best.distance)):
			best = {"kind": &"post", "index": i, "distance": d}
	if not best.is_empty():
		return best
	for s in segment_count():
		var ends := segment_posts(s)
		var a := posts[ends.x]
		var b := posts[ends.y]
		var up := up_at(ends.x)
		var on := Geometry3D.get_closest_point_to_segment(local, a, b)
		var flat := (local - on).slide(up)
		var rise := (local - on).dot(up)
		if rise < -1.0 or rise > FenceMesh.POST_HEIGHT + 0.6:
			continue
		var d := flat.length()
		if d <= reach and (best.is_empty() or d < float(best.distance)):
			best = {"kind": &"segment", "index": s, "distance": d}
	return best


## Si [point] (mundo) está dentro del cercado (solo cerrada).
func contains(point: Vector3) -> bool:
	if not closed or posts.size() < 3:
		return false
	var local := global_transform.affine_inverse() * point
	var polygon := _polygon()
	return Geometry2D.is_point_in_polygon(Vector2(local.x, local.z), polygon)


## Lo que mide lo de dentro (m²), o 0 si no está cerrada.
func area() -> float:
	if not closed or posts.size() < 3:
		return 0.0
	var polygon := _polygon()
	var sum := 0.0
	for i in polygon.size():
		var a := polygon[i]
		var b := polygon[(i + 1) % polygon.size()]
		sum += a.x * b.y - b.x * a.y
	return absf(sum) * 0.5


## Un sitio al azar dentro del cercado, a más de [margin] m de la cerca (mundo), o INF.
func random_inside(rng: RandomNumberGenerator, margin := 1.0) -> Vector3:
	var polygon := _polygon()
	if not closed or polygon.size() < 3:
		return Vector3.INF
	var low := polygon[0]
	var high := polygon[0]
	var height := 0.0
	for i in polygon.size():
		low = low.min(polygon[i])
		high = high.max(polygon[i])
		height += posts[i].y
	height /= polygon.size()
	for attempt in 24:
		var p := Vector2(rng.randf_range(low.x, high.x), rng.randf_range(low.y, high.y))
		if not Geometry2D.is_point_in_polygon(p, polygon):
			continue
		var clear := true
		for i in polygon.size():
			var b := polygon[(i + 1) % polygon.size()]
			if Geometry2D.get_closest_point_to_segment(p, polygon[i], b).distance_to(p) < margin:
				clear = false
				break
		if clear:
			return global_transform * Vector3(p.x, height, p.y)
	return Vector3.INF


func _polygon() -> PackedVector2Array:
	var out := PackedVector2Array()
	for p in posts:
		out.append(Vector2(p.x, p.z))
	return out


## El cercado que contiene [point] (mundo), o null.
static func pen_at(tree: SceneTree, point: Vector3) -> Fence:
	for node in tree.get_nodes_in_group(GROUP):
		var fence := node as Fence
		if fence != null and fence.closed and fence.is_inside_tree() and not fence.is_queued_for_deletion() \
				and fence.contains(point):
			return fence
	return null


# --- Cambiarla ------------------------------------------------------------------------------------

## Añade un poste en [foot] (mundo) a la punta [at_end] (la última; si no, la primera).
func add_post(foot: Vector3, at_end := true) -> void:
	var local := global_transform.affine_inverse() * foot
	if at_end:
		posts.append(local)
	else:
		posts.push_front(local)
		# Los tramos se corren uno.
		var moved := {}
		for s: int in gates:
			moved[s + 1] = gates[s]
		gates = moved
	rebuild()


## Une el último poste con el primero.
func close_loop() -> void:
	if posts.size() >= 3:
		closed = true
		rebuild()


## Pone o quita el portillo del tramo [s].
func set_gate(s: int, on: bool) -> void:
	if on:
		gates[s] = 0
	else:
		gates.erase(s)
	rebuild()


## Lo que tiene el tramo [s]: lo que cuesta (varas o portillo).
func segment_cost(s: int) -> Dictionary:
	return FenceMesh.GATE_COST if gates.has(s) else FenceMesh.RAIL_COST


## Quita el poste [i]: lo que devuelve (el poste y los tramos que se apoyaban en él). Una cerca abierta
## se parte en dos (la segunda, nueva); una cerrada se abre por ahí.
func remove_post(i: int) -> Dictionary:
	var refund := FenceMesh.POST_COST.duplicate()
	var n := posts.size()
	for s in segment_count():
		var ends := segment_posts(s)
		if ends.x == i or ends.y == i:
			refund = FenceMesh.add_cost(refund, segment_cost(s))
	if closed:
		# Empieza en el siguiente y acaba en el anterior: el tramo que los unía (ninguno) ya no está.
		_rotate_to(i + 1)
		posts.remove_at(n - 1)
		_drop_gates_from(posts.size() - 1)
		closed = false
		_finish()
		return refund
	var tail := posts.slice(i + 1)
	var tail_gates := {}
	for s: int in gates:
		if s > i:
			tail_gates[s - i - 1] = gates[s]
	posts = posts.slice(0, i)
	_drop_gates_from(i - 1)
	if tail.size() > 0:
		_spawn_part(tail, tail_gates)
	_finish()
	return refund


## Quita el tramo [s] (sus varas o su portillo): lo que devuelve. Una cerrada se abre por ahí; una abierta
## se parte en dos.
func remove_segment(s: int) -> Dictionary:
	var refund := segment_cost(s).duplicate()
	if closed:
		_rotate_to(s + 1)
		closed = false
		gates.erase(posts.size() - 1)
		_finish()
		return refund
	var tail := posts.slice(s + 1)
	var tail_gates := {}
	for g: int in gates:
		if g > s:
			tail_gates[g - s - 1] = gates[g]
	posts = posts.slice(0, s + 1)
	_drop_gates_from(s)
	_spawn_part(tail, tail_gates)
	_finish()
	return refund


## Lo que vale entera (lo que devuelve al quitarla toda).
func total_cost() -> Dictionary:
	var cost := {}
	cost = FenceMesh.add_cost(cost, FenceMesh.POST_COST, posts.size())
	for s in segment_count():
		cost = FenceMesh.add_cost(cost, segment_cost(s))
	return cost


## Pone primero el poste [first] (y corre los tramos con él).
func _rotate_to(first: int) -> void:
	var n := posts.size()
	first = posmod(first, n)
	var turned: Array[Vector3] = []
	for k in n:
		turned.append(posts[(first + k) % n])
	posts = turned
	var moved := {}
	for s: int in gates:
		moved[posmod(s - first, n)] = gates[s]
	gates = moved


func _drop_gates_from(first: int) -> void:
	for s: int in gates.keys():
		if s >= first:
			gates.erase(s)


func _spawn_part(part: Array[Vector3], part_gates: Dictionary) -> void:
	if part.is_empty() or get_parent() == null:
		return
	var other := (load(SCENE) as PackedScene).instantiate() as Fence
	get_parent().add_child(other)
	other.global_transform = global_transform
	other.posts = part
	other.gates = part_gates
	other.rebuild()


func _finish() -> void:
	if posts.is_empty():
		queue_free()
		return
	rebuild()


## Un portillo se ha abierto o cerrado.
func gate_changed(s: int, open_side: int) -> void:
	if gates.has(s):
		gates[s] = open_side


# --- Lo que se ve y la colisión --------------------------------------------------------------------

func rebuild() -> void:
	if _mesh == null:
		return
	var builder := ProcMesh.Builder.new()
	for i in posts.size():
		FenceMesh.post(builder, posts[i], up_at(i), hash([entity_id, i]) & 0x7fffffff)
	for s in segment_count():
		if gates.has(s):
			continue
		var ends := segment_posts(s)
		FenceMesh.rails(builder, posts[ends.x], up_at(ends.x), posts[ends.y], up_at(ends.y))
	_mesh.mesh = FenceMesh.commit(builder) if not posts.is_empty() else null
	for child in _body.get_children():
		_body.remove_child(child)
		child.queue_free()
	for i in posts.size():
		var shape := CollisionShape3D.new()
		var cylinder := CylinderShape3D.new()
		cylinder.radius = FenceMesh.POST_RADIUS.x + 0.02
		cylinder.height = FenceMesh.POST_HEIGHT + FenceMesh.COLLIDE_LOW
		shape.shape = cylinder
		var up := up_at(i)
		shape.transform = Transform3D(_frame(up, Vector3.ZERO),
			posts[i] + up * (FenceMesh.POST_HEIGHT - FenceMesh.COLLIDE_LOW) * 0.5)
		_body.add_child(shape)
	for s in segment_count():
		if gates.has(s):
			continue
		var ends := segment_posts(s)
		var a := posts[ends.x]
		var b := posts[ends.y]
		var up := up_at(ends.x).lerp(up_at(ends.y), 0.5).normalized()
		var along := b - a
		var length := along.length()
		if length < 0.1:
			continue
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		var tall := FenceMesh.COLLIDE_HIGH + FenceMesh.COLLIDE_LOW
		box.size = Vector3(length, tall, FenceMesh.COLLIDE_THICK)
		shape.shape = box
		var x := along / length
		var y := (up - x * up.dot(x)).normalized()
		shape.transform = Transform3D(Basis(x, y, x.cross(y)),
			(a + b) * 0.5 + y * (FenceMesh.COLLIDE_HIGH - FenceMesh.COLLIDE_LOW) * 0.5)
		_body.add_child(shape)
	_rebuild_gates()


func _rebuild_gates() -> void:
	for s: int in _gate_nodes.keys():
		var node: FenceGate = _gate_nodes[s]
		if is_instance_valid(node):
			node.queue_free()
	_gate_nodes.clear()
	for s: int in gates:
		if s >= segment_count():
			continue
		var ends := segment_posts(s)
		var a := posts[ends.x]
		var b := posts[ends.y]
		var up := up_at(ends.x)
		var gate := FenceGate.new()
		add_child(gate)
		var x := (b - a).slide(up).normalized()
		gate.setup(self, s, Transform3D(Basis(x, up, x.cross(up)), a + x * FenceMesh.POST_RADIUS.x),
			FenceMesh.gate_length(a, b - (b - a).dot(up) * up), int(gates[s]))
		_gate_nodes[s] = gate


## Una base con [up] como Y.
static func _frame(up: Vector3, _unused: Vector3) -> Basis:
	var x := up.cross(Vector3.FORWARD if absf(up.z) < 0.9 else Vector3.RIGHT).normalized()
	return Basis(x, up, x.cross(up))


# --- Guardar --------------------------------------------------------------------------------------

func get_save_data() -> Dictionary:
	var t := transform
	var list: Array = []
	for p in posts:
		list.append([snappedf(p.x, 0.001), snappedf(p.y, 0.001), snappedf(p.z, 0.001)])
	var gate_list: Array = []
	for s: int in gates:
		gate_list.append([s, int(gates[s])])
	return {"basis": [t.basis.x.x, t.basis.x.y, t.basis.x.z, t.basis.y.x, t.basis.y.y,
		t.basis.y.z, t.basis.z.x, t.basis.z.y, t.basis.z.z], "origin": [t.origin.x, t.origin.y, t.origin.z],
		"posts": list, "closed": closed, "gates": gate_list}


func restore_save_data(data: Dictionary) -> void:
	var b: Array = data.get("basis", [])
	var o: Array = data.get("origin", [])
	if b.size() == 9 and o.size() == 3:
		transform = Transform3D(Basis(Vector3(b[0], b[1], b[2]), Vector3(b[3], b[4], b[5]),
			Vector3(b[6], b[7], b[8])), Vector3(o[0], o[1], o[2]))
	posts.clear()
	for p in data.get("posts", []):
		if p is Array and p.size() == 3:
			posts.append(Vector3(p[0], p[1], p[2]))
	closed = bool(data.get("closed", false)) and posts.size() >= 3
	gates.clear()
	for g in data.get("gates", []):
		if g is Array and g.size() == 2:
			gates[int(g[0])] = int(g[1])
	rebuild()
