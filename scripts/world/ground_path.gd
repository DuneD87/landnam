class_name GroundPath extends RefCounted

## Camino a pie para quien anda en línea recta (Companion) cuando esa línea no avanza: dentro de una
## casa, detrás de una pared, entre rocas. A* sobre una rejilla de CELL m en el plano tangente del sitio
## (a esta escala el planeta es plano), de casilla en casilla y solo por las que explora: cada una mira
## el suelo con un rayo desde la altura de la que viene (escalones de hasta STEP m hacia arriba y de
## hasta DROP m hacia abajo, saltando: de un tejado al que ha subido se baja; una casa de dos plantas
## sigue la planta en la que se está) y si cabe el cuerpo, una cápsula de RADIUS m hasta HEIGHT
## m. El hueco de una puerta cerrada (WoodenDoor) cuenta como paso: quien sigue el camino la abre.
## Busca hasta MAX_NODES casillas a menos de MAX_RANGE m de donde sale. Si no llega (el destino queda
## más lejos, o se acaban las casillas) devuelve el camino a la casilla explorada más cercana al destino,
## siempre que acerque al menos PARTIAL_GAIN m: así se sale de una casa por la puerta hacia algo que está
## lejos, en vez de quedarse empujando la pared o la ventana que da a ello. Sin eso, devuelve [].
## Después se acorta: de cada punto, al más lejano que se ve en línea recta por la rejilla.

const CELL := 0.5
const ROAD_BIN := 6.0
const MAX_NODES := 1500
const MAX_RANGE := 35.0
const RADIUS := 0.3
const HEIGHT := 1.7
const STEP := 0.55
## El rayo del suelo empieza esto (m) por encima de la casilla de la que viene y baja hasta DROP.
const PROBE_UP := 0.8
const DROP := 4.0
## Bajar de un salto más de STEP m cuesta además DROP_COST casillas por metro: prefiere una rampa o una
## escalera a tirarse de un tejado o de un risco.
const DROP_COST := 6.0
## Lo que tiene que acercar (m) un camino que no llega para que valga la pena.
const PARTIAL_GAIN := 1.5
const NEIGHBORS: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1),
	Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1)]

var _space: PhysicsDirectSpaceState3D
var _exclude: Array[RID] = []
var _origin := Vector3.ZERO
var _up := Vector3.UP
var _ax := Vector3.RIGHT
var _az := Vector3.BACK
## Casilla -> su suelo (mundo) o null (no se pisa).
var _ground := {}
## El coste de pisar una calzada terminada. Solo se mira una vez por casilla descubierta.
var _roads: Array = []
var _paved := {}
var _road_bins := {}
var _offset := Vector3.ZERO
## Por qué no se pisan las casillas, de la última búsqueda (para depurar): sin suelo, escalón, choca.
static var last_stats := {}
var _stats := {"expanded": 0, "no_ground": 0, "step": 0, "blocked": 0, "blockers": {}, "partial": false}
var _capsule := CapsuleShape3D.new()
var _query := PhysicsShapeQueryParameters3D.new()


## El camino (puntos en el suelo, mundo) de [from] hasta llegar a menos de [reach] m (en el plano) de
## [to], para [body] (que no cuenta como obstáculo), con [up] el del planeta. [] si no lo hay.
static func find(body: CollisionObject3D, from: Vector3, to: Vector3, up: Vector3, reach: float,
		target: Node3D = null, work_trip := false) -> PackedVector3Array:
	var path := GroundPath.new()
	return path._search(body, from, to, up, reach, target, work_trip)


## A mano desde [feet]: no basta con estar cerca en planta (pared, hoja cerrada u otro piso).
## El primer impacto puede ser el propio objeto o el ancla física de un colocable.
static func accessible(body: CollisionObject3D, feet: Vector3, to: Vector3, up: Vector3, target: Node3D) -> bool:
	var rise := (to - feet).dot(up)
	if absf(rise) > HEIGHT:
		return false
	var end := to + up * 0.45 if rise < 0.3 else to
	var ray := PhysicsRayQueryParameters3D.create(feet + up * 1.15, end, PhysicsLayers.WORLD, [body.get_rid()])
	var hit := body.get_world_3d().direct_space_state.intersect_ray(ray)
	if hit.is_empty():
		return true
	var obstacle := hit.collider as Node
	return obstacle == target or obstacle == target.get_parent() or (obstacle != null and target.is_ancestor_of(obstacle))


func _search(body: CollisionObject3D, from: Vector3, to: Vector3, up: Vector3, reach: float,
		target: Node3D, work_trip: bool) -> PackedVector3Array:
	_space = body.get_world_3d().direct_space_state
	_exclude = [body.get_rid()]
	_origin = from
	_up = up.normalized()
	var toward := (to - from).slide(_up)
	_ax = toward.normalized() if toward.length_squared() > 1e-6 else _up.cross(Vector3.FORWARD).normalized()
	_az = _up.cross(_ax).normalized()
	_capsule.radius = RADIUS
	_capsule.height = HEIGHT - 0.3
	_query.shape = _capsule
	_query.collision_mask = PhysicsLayers.WORLD
	_query.collide_with_areas = false
	var entrance := _prepare_doors(body, from, to, target)
	_query.exclude = _exclude
	if target != null or work_trip:
		_offset = SettlementStreets._offset()
		_roads = SettlementStreets.finished_roads_near(from + _offset, MAX_RANGE)
	# Se sale del suelo que tiene debajo (en el aire, saltando o cayendo, no de sus pies), aunque ahí no
	# quepa (rozando una pared): es para salir de ahí.
	var start := Vector2i.ZERO
	var below := _space.intersect_ray(PhysicsRayQueryParameters3D.create(from + _up * 0.3, from - _up * (DROP + 2.0),
		PhysicsLayers.WORLD, _exclude))
	_ground[start] = below.position as Vector3 if not below.is_empty() else from
	var goal_flat := Vector2((to - _origin).dot(_ax), (to - _origin).dot(_az))
	# Es solo una pista para ordenar la búsqueda. Cada casilla sigue necesitando suelo
	# y espacio, y el único destino válido sigue siendo el objeto al alcance de la mano.
	var guide := goal_flat
	if entrance.is_finite() and not accessible(body, from, to, _up, target):
		guide = Vector2((entrance - _origin).dot(_ax), (entrance - _origin).dot(_az))
	var extra := guide.distance_to(goal_flat)
	var came := {}
	var closed := {}
	var cost := {start: 0.0}
	var heap: Array = []
	_push(heap, goal_flat.length(), start)
	var expanded := 0
	var found := Vector2i(-99999, 0)
	var best := start
	var initial := toward.length()
	var best_left := initial
	while not heap.is_empty() and expanded < MAX_NODES:
		var cell: Vector2i = _pop(heap)
		# El mismo punto puede seguir en el montículo con su coste anterior.
		if closed.has(cell):
			continue
		closed[cell] = true
		expanded += 1
		_stats.expanded = expanded
		var left := ((_ground[cell] as Vector3) - to).slide(_up).length()
		if extra > 0.0 and (Vector2(cell) * CELL).distance_to(guide) <= CELL:
			guide = goal_flat
			extra = 0.0
		if left <= reach and (target == null or accessible(body, _ground[cell], to, _up, target)):
			found = cell
			break
		if left < best_left:
			best_left = left
			best = cell
			# Si es imposible llegar de una vez, basta con despejar el primer obstáculo.
			if initial > MAX_RANGE + reach and initial - left >= MAX_RANGE * 0.5:
				break
		for step in NEIGHBORS:
			var next := cell + step
			if closed.has(next) or next.length_squared() > (MAX_RANGE / CELL) ** 2:
				continue
			if not _walkable(next, cell):
				continue
			# En diagonal, sin cortar esquinas.
			if step.x != 0 and step.y != 0 and (not _walkable(Vector2i(cell.x + step.x, cell.y), cell)
					or not _walkable(Vector2i(cell.x, cell.y + step.y), cell)):
				continue
			var stride := 1.4142 if step.x != 0 and step.y != 0 else 1.0
			if _paved.has(next):
				stride /= Road.PATH_PACE
			var g: float = cost[cell] + stride
			var fall := ((_ground[cell] as Vector3) - (_ground[next] as Vector3)).dot(_up)
			if fall > STEP:
				g += (fall - STEP) * DROP_COST
			if g < float(cost.get(next, INF)):
				cost[next] = g
				came[next] = cell
				var estimate := (Vector2(next) * CELL).distance_to(guide) + extra
				_push(heap, g + estimate / CELL, next)
	_stats.partial = found.x == -99999
	last_stats = _stats
	if found.x == -99999:
		if initial - best_left < PARTIAL_GAIN:
			return PackedVector3Array()
		found = best
	var cells: Array[Vector2i] = [found]
	while came.has(cells.back()):
		cells.append(came[cells.back()])
	cells.reverse()
	return _shorten(cells)


func _prepare_doors(body: CollisionObject3D, from: Vector3, to: Vector3, target: Node3D) -> Vector3:
	# La rejilla no siempre tiene una fila que quepa en una puerta de un metro. Oriéntala con
	# la entrada más próxima a uno de los extremos y haz pasar una fila por su centro.
	var closest := INF
	var via := Vector3.INF
	var best_trip := INF
	var entrance := Transform3D.IDENTITY
	for node in body.get_tree().get_nodes_in_group(WoodenDoor.GROUP):
		var door := node as WoodenDoor
		if door == null or door.global_position.distance_squared_to(from) > (MAX_RANGE + 5.0) ** 2:
			continue
		var frame := door.closed_frame()
		var size := door_size(door)
		if frame.basis.y.dot(_up) < 0.9 or size.y < HEIGHT or size.x < RADIUS * 2.0:
			continue
		# Ignorar solo la hoja que se puede abrir. El marco y lo que haya detrás sí estorban.
		var leaf := door.get_parent() as CollisionObject3D
		if leaf != null and door.open_side == 0:
			_exclude.append(leaf.get_rid())
		# Desde fuera de un almacén, la casilla más cercana suele quedar contra la
		# pared trasera. Una puerta desde la que se ve el destino guía el rodeo.
		var trip := frame.origin.distance_to(from) + frame.origin.distance_to(to)
		if target != null and trip < best_trip and frame.origin.distance_to(to) < MAX_RANGE * 0.5 \
				and absf((frame.origin - to).dot(_up)) < HEIGHT:
			var eye := frame.origin + _up * 1.15
			var ray := PhysicsRayQueryParameters3D.create(eye, to + _up * 1.15, PhysicsLayers.WORLD, _exclude)
			if _space.intersect_ray(ray).is_empty():
				best_trip = trip
				via = frame.origin
				entrance = frame
		var d := minf(frame.origin.distance_squared_to(from), frame.origin.distance_squared_to(to))
		if not via.is_finite() and d < closest:
			closest = d
			entrance = frame
	if via.is_finite() or closest < INF:
		_ax = entrance.basis.x.slide(_up).normalized()
		_az = _up.cross(_ax).normalized()
		var across := (entrance.origin - from).dot(_ax)
		_origin += _ax * (across - roundf(across / CELL) * CELL)
	return via


## Si se pisa [cell] viniendo de [parent] (ya pisable): suelo a un escalón y sitio para el cuerpo.
func _walkable(cell: Vector2i, parent: Vector2i) -> bool:
	if not _ground.has(cell):
		_ground[cell] = _floor_at(cell, _ground[parent])
	if _ground[cell] == null:
		return false
	var rise := ((_ground[cell] as Vector3) - (_ground[parent] as Vector3)).dot(_up)
	return rise <= STEP and rise >= -DROP


## El suelo de [cell] buscado desde la altura de [from] (mundo), o null si no hay o no cabe.
func _floor_at(cell: Vector2i, from: Variant) -> Variant:
	if from == null:
		return null
	var base := from as Vector3
	var flat := _origin + _ax * (cell.x * CELL) + _az * (cell.y * CELL)
	var p := flat + _up * (base - flat).dot(_up)
	var hit := _space.intersect_ray(PhysicsRayQueryParameters3D.create(p + _up * PROBE_UP, p - _up * DROP,
		PhysicsLayers.WORLD, _exclude))
	if hit.is_empty():
		_stats.no_ground += 1
		return null
	var ground: Vector3 = hit.position
	var rise := (ground - base).dot(_up)
	if rise > STEP or rise < -DROP:
		_stats.step += 1
		return null
	var y := _up
	var x := y.cross(_ax).normalized()
	_query.transform = Transform3D(Basis(x, y, x.cross(y)), ground + _up * (0.3 + _capsule.height * 0.5))
	var hits := _space.intersect_shape(_query, 1)
	if hits.is_empty():
		if not _roads.is_empty() and _on_road(ground + _offset):
			_paved[cell] = true
		return ground
	_stats.blocked += 1
	var name := str((hits[0].collider as Object).get_class()) + ":" + str((hits[0].collider as Node).name) \
		if hits[0].collider is Node else "?"
	_stats.blockers[name] = int(_stats.blockers.get(name, 0)) + 1
	return null


## Filtra los tramos una vez por cubo de 6 m, solo donde llega la búsqueda.
func _on_road(point: Vector3) -> bool:
	var bin := Vector3i((point / ROAD_BIN).floor())
	if not _road_bins.has(bin):
		var center := (Vector3(bin) + Vector3.ONE * 0.5) * ROAD_BIN
		var near: Array = []
		for seg: Array in _roads:
			if SettlementStreets._edge(center, seg) <= ROAD_BIN * sqrt(3.0) * 0.5:
				near.append(seg)
		_road_bins[bin] = near
	for seg: Array in _road_bins[bin]:
		if SettlementStreets._edge(point, seg) < 0.0:
			return true
	return false


## Ancho y alto (m) del hueco de [door].
static func door_size(door: WoodenDoor) -> Vector2:
	return Vector2(door._cells) * door.cell


## De cada punto, al más lejano que se ve por la rejilla (todas las casillas de en medio pisables).
func _shorten(cells: Array[Vector2i]) -> PackedVector3Array:
	var out := PackedVector3Array()
	var i := 0
	out.append(_ground[cells[0]])
	while i < cells.size() - 1:
		var j := cells.size() - 1
		# Conserva la entrada y la salida de la calzada elegida por A*.
		if not _paved.is_empty():
			for k in range(i + 1, j):
				if _paved.has(cells[k]) and (not _paved.has(cells[k - 1]) or not _paved.has(cells[k + 1])):
					j = k
					break
		while j > i + 1 and not _clear(cells[i], cells[j]):
			j -= 1
		i = j
		out.append(_ground[cells[i]])
	return out


func _clear(a: Vector2i, b: Vector2i) -> bool:
	var steps := maxi(absi(b.x - a.x), absi(b.y - a.y)) * 2
	var previous := a
	for k in range(1, steps + 1):
		var t := float(k) / steps
		var cell := Vector2i(roundi(lerpf(a.x, b.x, t)), roundi(lerpf(a.y, b.y, t)))
		if cell == previous:
			continue
		if not _walkable(cell, previous):
			return false
		var step := cell - previous
		if step.x != 0 and step.y != 0 and (not _walkable(Vector2i(cell.x, previous.y), previous)
				or not _walkable(Vector2i(previous.x, cell.y), previous)):
			return false
		previous = cell
	# También ha de caber entre las muestras, sobre todo al doblar una esquina o cruzar una jamba.
	_query.transform.origin = (_ground[a] as Vector3) + _up * (0.3 + _capsule.height * 0.5)
	_query.motion = (_ground[b] as Vector3) - (_ground[a] as Vector3)
	var clear := _space.cast_motion(_query)[0] >= 1.0
	_query.motion = Vector3.ZERO
	return clear


# --- Montículo (f mínima arriba) ------------------------------------------------------------------

static func _push(heap: Array, f: float, cell: Vector2i) -> void:
	heap.append([f, cell])
	var i := heap.size() - 1
	while i > 0:
		var parent := (i - 1) >> 1
		if heap[parent][0] <= heap[i][0]:
			break
		var swap: Array = heap[parent]
		heap[parent] = heap[i]
		heap[i] = swap
		i = parent


static func _pop(heap: Array) -> Vector2i:
	var top: Vector2i = heap[0][1]
	var last: Array = heap.pop_back()
	if heap.is_empty():
		return top
	heap[0] = last
	var i := 0
	while true:
		var left := i * 2 + 1
		var right := left + 1
		var smallest := i
		if left < heap.size() and heap[left][0] < heap[smallest][0]:
			smallest = left
		if right < heap.size() and heap[right][0] < heap[smallest][0]:
			smallest = right
		if smallest == i:
			break
		var swap: Array = heap[smallest]
		heap[smallest] = heap[i]
		heap[i] = swap
		i = smallest
	return top
