class_name UseTarget
extends RefCounted

## Lo que la E usa cuando se apunta directamente a algo: el rayo del centro de la pantalla se prueba
## contra el volumen de cada cosa usable al alcance y gana la primera que atraviesa. Muchas de ellas no
## tienen colisión, así que no basta el raycast físico; este solo sirve para saber si algo se interpone
## (una pared).
##
## Para que algo se use con la E no hay que tocar este fichero: entra en el grupo GROUP (los
## PlacedStructure con use() entran solos) y tiene
## - use(player: PlayerController) -> bool: lo que hace; false si no ha podido.
## y, si le hace falta,
## - can_use() -> bool: si ahora se puede apuntar (sin él, siempre).
## - use_box() -> AABB: su caja, en su marco (sin él, la que ocupan sus mallas, medida una vez).
## - use_segment() -> PackedVector3Array y use_radius() -> float: en vez de una caja, una cápsula entre dos
##   puntos (mundo): los cuerpos.
## - use_reach() -> float: desde cuánto se alcanza (sin él, REACH).
## Aparte van lo que se recoge del suelo del planeta (GroundPickup), que son cuerpos del motor sin script, y
## los objetos con física propia (ItemPhysics), que se cogen solo si el rayo da en ellos.

const GROUP := &"usable"
## Alcance desde el pecho hasta el punto más cercano del volumen (m).
const REACH := 2.6
## Lo que se agranda cada caja, para que lo pequeño no exija puntería de píxel (m).
const PAD := 0.12
## A más de esto (m) del alcance ni se mira la caja: nada usable es tan grande.
const FAR := 4.0
## Personas (colonos, aldeanos): cápsula vertical desde los pies.
const PERSON_LOW := 0.2
const PERSON_HIGH := 1.7
const PERSON_RADIUS := 0.4
## Cadáveres: esfera alrededor del centro del cuerpo, como mínimo de este radio.
const CORPSE_RADIUS := 0.6
## Cambiar la clave invalida las cajas antiguas si el script se recarga durante la partida.
const BOX_META := &"use_target_geometry_box_v2"


## Lo que se apunta y está al alcance, o null. [ray_hit] es el raycast físico de la cámara (vacío si
## no da en nada cerca).
static func aimed(player: PlayerController, from: Vector3, dir: Vector3, ray_hit: Dictionary) -> Node:
	var chest := player.global_position - player.gravity_direction * 1.0
	# En tercera persona la cámara va detrás: lo que el rayo cruza antes de llegar a la altura del
	# jugador (un colono a su espalda) no se está mirando: el rayo arranca ahí.
	from += dir * maxf((chest - from).dot(dir) - 0.5, 0.0)
	var best: Node = null
	var best_t := INF
	var wall := struck(ray_hit)
	var wall_t := INF
	if not ray_hit.is_empty():
		wall_t = (ray_hit["position"] - from).dot(dir)
		if ray_hit.get("collider") is ItemPhysics and chest.distance_to(ray_hit["position"]) <= REACH:
			best = ray_hit["collider"]
			best_t = wall_t
	for node in _around(player):
		var t := _touch(node, from, dir, chest)
		if t < 0.0 or t >= best_t or blocked(t, wall_t, wall, node):
			continue
		best = node
		best_t = t
	return best


## Usa [target] (lo que devuelve aimed). true si ha hecho algo.
static func use(player: PlayerController, target: Node) -> bool:
	if not is_instance_valid(target) or target.is_queued_for_deletion():
		return false
	if target is VoxelInstancerRigidBody:
		return GroundPickup.pick_body(player, player.inventory, target)
	return target.has_method(&"use") and target.call(&"use", player)


## En qué da el raycast físico [hit], o null. En un barco muchas piezas comparten cuerpo físico: solo la
## forma golpeada puede pertenecer al objeto, no cualquier pared del casco que sea ancestro suyo.
static func struck(hit: Dictionary) -> Node:
	var body := hit.get("collider") as CollisionObject3D
	if body != null and hit.has("shape"):
		var shape := body.shape_owner_get_owner(body.shape_find_owner(int(hit["shape"]))) as Node
		if shape != null:
			return shape
	return hit.get("collider") as Node


## La cápsula de una persona de pie en [node] (use_segment, con PERSON_RADIUS).
static func person(node: Node3D) -> PackedVector3Array:
	var up := node.global_basis.y.normalized()
	return PackedVector3Array([node.global_position + up * PERSON_LOW, node.global_position + up * PERSON_HIGH])


## Lo que se puede usar ahora, esté donde esté, y lo que hay para recoger cerca de [player].
static func _around(player: PlayerController) -> Array[Node3D]:
	var found: Array[Node3D] = []
	for node: Node3D in player.get_tree().get_nodes_in_group(GROUP):
		if not node.is_queued_for_deletion() and (not node.has_method(&"can_use") or node.call(&"can_use")):
			found.append(node)
	found.append_array(GroundPickup.nearby(player, REACH + 1.0))
	return found


## Dónde entra el rayo en el volumen de [node] (m), o -1 si no lo toca o [chest] no llega hasta él.
static func _touch(node: Node3D, from: Vector3, dir: Vector3, chest: Vector3) -> float:
	var reach: float = node.call(&"use_reach") if node.has_method(&"use_reach") else REACH
	if node.has_method(&"use_segment"):
		var ends: PackedVector3Array = node.call(&"use_segment")
		var radius: float = node.call(&"use_radius")
		if chest.distance_to(Geometry3D.get_closest_point_to_segment(chest, ends[0], ends[1])) > reach + radius:
			return -1.0
		return ray_capsule(from, dir, ends[0], ends[1], radius)
	if node.global_position.distance_to(chest) > reach + FAR:
		return -1.0
	var box := box_of(node)
	var xf := node.global_transform
	var inv := xf.affine_inverse()
	if chest.distance_to(xf * _closest_in_box(inv * chest, box)) > reach:
		return -1.0
	return ray_box(inv * from, xf.basis.inverse() * dir, box)


## Si el raycast físico da en algo ajeno a [node] antes de llegar a él. Lo que lo contiene (el
## cuerpo de la pieza a la que va pegado) o lo que cuelga de él cuenta como suyo.
static func blocked(t: float, wall_t: float, wall: Node, node: Node) -> bool:
	if wall == null or wall_t >= t - 0.05:
		return false
	if wall == node or node.is_ancestor_of(wall):
		return false
	# El terreno cuelga del planeta como lo colocado, pero no lo contiene.
	return wall is VoxelLodTerrain or wall is VoxelTerrain or not wall.is_ancestor_of(node)


## La caja de [node] en su espacio local: la suya (use_box) o la que ocupa (measure), que se mide una vez;
## lo colocado no cambia de forma.
static func box_of(node: Node3D) -> AABB:
	if node.has_method(&"use_box"):
		return node.call(&"use_box")
	if node.has_meta(BOX_META):
		return node.get_meta(BOX_META)
	var box := measure(node)
	# Los cuerpos sueltos se miden cada vez: su malla puede cambiar de sitio.
	if not node is RigidBody3D:
		node.set_meta(BOX_META, box)
	return box


## Lo que ocupan ahora las mallas de [node] (o sus formas de colisión), en su espacio local y agrandado.
static func measure(node: Node3D) -> AABB:
	var inv := node.global_transform.affine_inverse()
	var box := AABB()
	var found := false
	var stack: Array[Node] = [node]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		var part := AABB()
		var has := false
		# VisualInstance3D incluye luces y calcos: su AABB mide el área iluminada/proyectada,
		# no el objeto. Una OmniLight de la hoguera abarcaba toda la cabaña y ganaba con t = 0.
		if (n is MeshInstance3D or n is MultiMeshInstance3D) and (n as Node3D).is_visible_in_tree():
			part = (inv * (n as Node3D).global_transform) * (n as VisualInstance3D).get_aabb()
			has = part.size != Vector3.ZERO
		elif n is CollisionShape3D and (n as CollisionShape3D).shape != null:
			var mesh := (n as CollisionShape3D).shape.get_debug_mesh()
			if mesh != null:
				part = (inv * (n as Node3D).global_transform) * mesh.get_aabb()
				has = true
		if has:
			box = part if not found else box.merge(part)
			found = true
		for child in n.get_children():
			stack.append(child)
	if not found:
		box = AABB(Vector3(-0.25, 0.0, -0.25), Vector3(0.5, 0.5, 0.5))
	return box.grow(PAD)


## Distancia a lo largo del rayo hasta la entrada en [box] (0 si empieza dentro); -1 si no la toca.
static func ray_box(origin: Vector3, dir: Vector3, box: AABB) -> float:
	var t_min := 0.0
	var t_max := INF
	for axis in 3:
		var o := origin[axis]
		var d := dir[axis]
		var lo := box.position[axis]
		var hi := box.end[axis]
		if absf(d) < 1e-6:
			if o < lo or o > hi:
				return -1.0
			continue
		var t1 := (lo - o) / d
		var t2 := (hi - o) / d
		if t1 > t2:
			var tmp := t1
			t1 = t2
			t2 = tmp
		t_min = maxf(t_min, t1)
		t_max = minf(t_max, t2)
		if t_min > t_max:
			return -1.0
	# La dirección local puede no ser unitaria (escala): se devuelve en metros del mundo.
	return t_min


static func _closest_in_box(p: Vector3, box: AABB) -> Vector3:
	return p.clamp(box.position, box.end)


## Distancia a lo largo del rayo hasta la cápsula de [a] a [b] (el mismo punto: una esfera); -1 si no la
## toca. Aproximación: el punto del rayo más cercano a su eje, si queda dentro del radio.
static func ray_capsule(origin: Vector3, dir: Vector3, a: Vector3, b: Vector3, radius: float) -> float:
	if a.is_equal_approx(b):
		var t := maxf((a - origin).dot(dir), 0.0)
		return t if (origin + dir * t).distance_to(a) <= radius else -1.0
	var far := origin + dir * 100.0
	var pts := Geometry3D.get_closest_points_between_segments(origin, far, a, b)
	if pts[0].distance_to(pts[1]) > radius:
		return -1.0
	return origin.distance_to(pts[0])
