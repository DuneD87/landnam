class_name SettlementNav extends RefCounted

## Por dónde se anda en un poblado: el plano que siguen sus vecinos (Villager) y sus perros
## (SettlementAnimal). Se calcula una vez, al trazar los poblados (PlanetNetworks._settlement_navs), se guarda en
## disco y en el juego solo se lee: nadie busca camino. Tiene tres capas:
##
## - **Las casillas** (CELL m, en el plano del poblado): qué se pisa (Ground: calle, campo abierto, huerto,
##   suelo de una casa) y qué no (paredes, muralla, cercados, decorado), ya con el ancho del cuerpo quitado;
##   y a qué altura está el suelo de lo construido. Con eso nadie se sube a un tejado: donde el plano dice
##   terreno, un bloque por encima no es suelo (ground_at).
## - **Los puntos**: puertas, puestos, calles, plaza y los que hacen falta para que cada casilla vea alguno
##   en línea recta. Cada casilla sabe el suyo (near).
## - **La tabla** (_next): de cada punto a cada otro, cuál es el siguiente. Andar es leerla (Walk). La calle
##   cuesta menos que lo demás (COST), así que se va por ella.
##
## Las puertas de las casas cuentan como pared: dentro y fuera son dos zonas, y de una a otra se pasa solo
## por el tramo de la puerta, que lleva Villager (la abre y la cierra).
##
## Lo que el jugador toca o levanta en un poblado va en su partida, no en el plano común: SettlementManager
## rehace el de ese poblado con lo que hay de verdad (build con [own]). Ver docs/villagers.md.

## Va en la clave de la caché: hay que subirla al cambiar cómo se hace.
const VERSION := 2
const Furniture := preload("res://scripts/world/furniture.gd")
const FILE_MAGIC := "GVNV"
const CELL := 0.5
## Lo que llega el plano más allá de lo más lejano del poblado (m).
const MARGIN := 6.0
## Lo que se aparta de las paredes el centro del cuerpo (m).
const BODY := 0.35
## Lo que se mira desde cada punto (casillas).
const SEE := 20
## Cada cuánto lleva punto una calle (m).
const STREET_STEP := 8.0
## Hasta dónde se busca una casilla que pisar cerca de un sitio que no lo es (m).
const SNAP := 2.5
enum Ground { BLOCKED, STREET, OPEN, SLOW, FLOOR }
const COST: Array[float] = [0.0, 1.0, 1.8, 6.0, 1.3]
## Lo que sube de golpe quien anda por el terreno (m): más, si es de una construcción, no es suelo.
const STEP := 0.55
const NO_FLOOR := -32768
## Las construcciones abiertas: se entra por delante (el tramo de la puerta) y lo demás no se pisa.
const OPEN_KINDS: Array[StringName] = [&"stall", &"smithy"]
## Lo que estorba cada adorno (medio ancho y medio fondo, m).
const PROPS := {&"barrel": Vector2(0.3, 0.3), &"crate": Vector2(0.3, 0.3), &"sack": Vector2(0.24, 0.24),
	&"chest": Vector2(0.45, 0.28), &"fish_rack": Vector2(0.95, 0.15), &"hide_rack": Vector2(0.7, 0.1),
	&"anvil": Vector2(0.25, 0.2), &"long_table": Vector2(0.9, 0.34), &"ale_barrel": Vector2(0.3, 0.3)}
const FIRE := 0.6
const _RAMP := BlockDatabase.BLOCK_SLOPE_ID
## La planta de una construcción, por columna: pared, suelo, lo que cierra sin apartar (la puerta, los lados
## de una rampa) y rampa.
enum _Col { NONE, WALL, FLOOR, SHUT, RAMP }

## El marco: centro (dirección), radio de su suelo y ejes del plano.
var center := Vector3.UP
var ground := 0.0
var right := Vector3.RIGHT
var fwd := Vector3.BACK
## Medio lado y lado, en casillas.
var half := 0
var side := 0
var cells := PackedByteArray()
## La altura del suelo construido de cada casilla (cm sobre [ground], s16), o NO_FLOOR si es terreno.
var _floors := PackedByteArray()
## El punto que ve cada casilla (s16), o -1.
var _near := PackedByteArray()
var nodes := PackedVector2Array()
## [destino · puntos + punto] -> el siguiente punto (s16), o -1 si no se llega.
var _next := PackedByteArray()
## Un punto de la plaza: lo que se alcanza desde él es la zona de todos.
var hub := -1

static var _off_x := PackedInt32Array()
static var _off_z := PackedInt32Array()
static var _before := PackedInt32Array()
static var _stride := PackedFloat32Array()
static var _far := PackedInt32Array()
## Casilla relativa (Vector2i) -> su índice en las listas de arriba.
static var _ring := {}
static var _shapes := {}
## Plantilla -> radio de su plaza.
static var _plazas := {}
static var _lock := Mutex.new()


func _init(plan: Dictionary) -> void:
	center = plan.center
	ground = float(plan.ground)
	fwd = (plan.into as Vector3).slide(center).normalized()
	right = center.cross(fwd).normalized()


# --- Leer el plano ---------------------------------------------------------------------------------

## [p] (marco del terreno) en el plano (m desde el centro).
func plane_of(p: Vector3) -> Vector2:
	var d := p - center * ground
	return Vector2(d.dot(right), d.dot(fwd))


## El punto [q] del plano a [radius] m del centro del planeta.
func point_at(q: Vector2, radius: float) -> Vector3:
	return (center * ground + right * q.x + fwd * q.y).normalized() * radius


func _index(q: Vector2) -> int:
	var x := roundi(q.x / CELL) + half
	var z := roundi(q.y / CELL) + half
	return z * side + x if x >= 0 and z >= 0 and x < side and z < side else -1


func _spot(i: int) -> Vector2:
	return Vector2(i % side - half, i / side - half) * CELL


## Qué hay en [p] (Ground). Fuera del plano, campo abierto.
func kind_at(p: Vector3) -> int:
	var i := _index(plane_of(p))
	return cells[i] if i >= 0 else Ground.OPEN


## El radio del suelo construido en [p], o NAN si ahí se pisa el terreno.
func floor_at(p: Vector3) -> float:
	var i := _index(plane_of(p))
	if i < 0:
		return NAN
	var h := _floors.decode_s16(i * 2)
	return ground + h * 0.01 if h != NO_FLOOR else NAN


## El punto que ve la casilla de [q], o el de la más cercana que tenga alguno a menos de SNAP m; -1 si no hay.
func _node_near(q: Vector2) -> int:
	var i := _index(q)
	if i < 0:
		return -1
	var n := _near.decode_s16(i * 2)
	if n >= 0:
		return n
	q = _snapped(q)
	return _near.decode_s16(_index(q) * 2) if q.is_finite() else -1


## La casilla que se pisa (con punto a la vista) más cercana a [q], a menos de SNAP m, o INF.
func _snapped(q: Vector2, open := false) -> Vector2:
	var x0 := roundi(q.x / CELL) + half
	var z0 := roundi(q.y / CELL) + half
	var reach := int(SNAP / CELL)
	var best := Vector2.INF
	var best_d := INF
	for z in range(maxi(z0 - reach, 0), mini(z0 + reach, side - 1) + 1):
		for x in range(maxi(x0 - reach, 0), mini(x0 + reach, side - 1) + 1):
			var i := z * side + x
			if cells[i] == Ground.BLOCKED or _near.decode_s16(i * 2) < 0 or (open and not _is_open(i)):
				continue
			var spot := _spot(i)
			var d := spot.distance_squared_to(q)
			if d < best_d:
				best_d = d
				best = spot
	return best if best_d <= SNAP * SNAP else Vector2.INF


## Si la casilla [i] está al aire libre y se llega a ella desde la plaza.
func _is_open(i: int) -> bool:
	if cells[i] != Ground.STREET and cells[i] != Ground.OPEN:
		return false
	return linked(hub, _near.decode_s16(i * 2))


## Si del punto [a] se llega al [b].
func linked(a: int, b: int) -> bool:
	return a >= 0 and b >= 0 and (a == b or _next.decode_s16((b * nodes.size() + a) * 2) >= 0)


## Si en [p] se puede estar de pie al aire libre y se llega desde la plaza.
func is_open(p: Vector3) -> bool:
	var i := _index(plane_of(p))
	return i >= 0 and _is_open(i)


## [p], o el sitio al aire libre más cercano a él; INF si no hay ninguno a mano.
func open_near(p: Vector3) -> Vector3:
	if is_open(p):
		return p
	var q := _snapped(plane_of(p), true)
	return point_at(q, p.length()) if q.is_finite() else Vector3.INF


## Si de [a] a [b] (plano) se va en línea recta sin dar con nada; con [street], sin salirse de la calle.
func clear(a: Vector2, b: Vector2, street := false) -> bool:
	var steps := ceili(a.distance_to(b) / 0.4)
	var from := a / CELL + Vector2.ONE * (half + 0.5)
	var step := (b - a) / CELL / maxi(steps, 1)
	for k in steps + 1:
		var x := int(from.x)
		var z := int(from.y)
		if x < 0 or z < 0 or x >= side or z >= side:
			return false
		var kind := cells[z * side + x]
		if kind == Ground.BLOCKED or (street and kind != Ground.STREET):
			return false
		from += step
	return true


## Dónde pone los pies quien está en [pos] (marco del terreno, [frame]), o INF si no hay nada debajo: un rayo
## de [above] m sobre él a [below] m por debajo. Sobre lo construido, a la altura del plano; en el terreno,
## un bloque más alto que un escalón (un alero, un tejado) no cuenta.
func ground_at(space: PhysicsDirectSpaceState3D, frame: Transform3D, pos: Vector3, above: float, below: float) -> Vector3:
	var up := pos.normalized()
	var built := floor_at(pos)
	var from := pos + up * above
	var to := pos - up * below
	if not is_nan(built):
		from = up * (built + 0.9)
		to = up * (built - 1.6)
	var query := PhysicsRayQueryParameters3D.create(frame * from, frame * to, PhysicsLayers.WORLD)
	var skip: Array[RID] = []
	for attempt in 6:
		var hit := space.intersect_ray(query)
		if hit.is_empty():
			return Vector3.INF
		var at := frame.affine_inverse() * (hit.position as Vector3)
		if not is_nan(built) or (at - pos).dot(up) <= STEP or not (hit.collider as Object).has_meta(&"grid_id"):
			return at
		skip.append(hit.rid)
		query.exclude = skip
	return Vector3.INF


## Un paseo por el plano: a dónde ir ahora en línea recta ([way]) para acabar en su destino. Se pide el
## siguiente al llegar a cada uno (advance).
class Walk extends RefCounted:
	var nav: SettlementNav
	## A dónde se va ahora (marco del terreno), y si ya es el destino.
	var way := Vector3.ZERO
	var last := false
	## Si hay camino; si no, va derecho.
	var found := false
	var _to := Vector3.ZERO
	var _goal := -1
	var _node := -1
	## Lo que se aparta de los puntos (m, a su derecha), para no ir todos por la misma raya.
	var _lane := 0.0

	func _init(plan: SettlementNav, from: Vector3, to: Vector3, lane := 0.0) -> void:
		nav = plan
		_lane = lane
		_start(from, to)

	## El destino se mueve (perseguir a alguien): ahora está en [to]. Se llama cada poco, sin advance, y sigue
	## desde el punto al que iba: eligiendo otro cada vez, dudaría entre dos.
	func follow(from: Vector3, to: Vector3) -> void:
		var a := nav.plane_of(from)
		var goal := nav._node_near(nav.plane_of(to))
		if last and (to.distance_squared_to(_to) < 0.25 or nav.clear(a, nav.plane_of(to))):
			# Ya iba derecho: rozar una esquina por el camino no es para volver a empezar.
			way = to
			return
		if last or not nav.linked(_node, goal):
			_start(from, to)
			return
		_to = to
		_goal = goal
		if nav.clear(a, nav.plane_of(to)):
			_finish()
			return
		var node := _node
		if a.distance_squared_to(nav.nodes[node]) < 0.16:
			if node == goal:
				_finish()
				return
			node = nav._next.decode_s16((goal * nav.nodes.size() + node) * 2)
		_head(a, node)

	func _start(from: Vector3, to: Vector3) -> void:
		_to = to
		last = false
		var a := nav.plane_of(from)
		_goal = nav._node_near(nav.plane_of(to))
		var start := nav._node_near(a)
		found = nav.linked(start, _goal)
		if not found or nav.clear(a, nav.plane_of(to), nav.kind_at(from) == Ground.STREET):
			_finish()
			return
		_head(a, start)

	func advance(from: Vector3) -> void:
		if last:
			return
		if _node == _goal:
			_finish()
			return
		_head(nav.plane_of(from), nav._next.decode_s16((_goal * nav.nodes.size() + _node) * 2))

	func _finish() -> void:
		way = _to
		last = true

	## Hacia [node] o, si se ve, alguno de los que le siguen.
	func _head(from: Vector2, node: int) -> void:
		var i := nav._index(from)
		var on_street := i >= 0 and nav.cells[i] == Ground.STREET
		for skip in 3:
			var street := on_street and _street(node)
			# Ya encima de él, toca el siguiente aunque desde aquí roce algo.
			var here := from.distance_squared_to(nav.nodes[node]) < 0.25
			if node == _goal:
				if here or nav.clear(from, nav.plane_of(_to), street):
					_finish()
					return
				break
			var after := nav._next.decode_s16((_goal * nav.nodes.size() + node) * 2)
			if not here and not nav.clear(from, nav.nodes[after], street):
				break
			node = after
		_node = node
		var q := nav.nodes[node]
		if _lane != 0.0 and from.distance_squared_to(q) > 4.0:
			var dir := (q - from).normalized()
			var beside := q + Vector2(-dir.y, dir.x) * _lane
			var next := nav.plane_of(_to) if node == _goal \
				else nav.nodes[nav._next.decode_s16((_goal * nav.nodes.size() + node) * 2)]
			var keep := on_street and _street(node)
			if nav.clear(from, beside, keep) and nav.clear(beside, next):
				q = beside
		way = nav.point_at(q, _to.length())

	func _street(node: int) -> bool:
		return nav.cells[nav._index(nav.nodes[node])] == Ground.STREET


# --- Hacerlo -----------------------------------------------------------------------------------------

## Lo común a todos, antes de repartir build en hilos.
static func prepare(prefabs: Dictionary) -> void:
	_lock.lock()
	if _off_x.is_empty():
		# Las casillas a la vista de un punto, por anillos: cada una con la que hay antes en la recta.
		for ring in SEE + 1:
			for z in range(-ring, ring + 1):
				for x in range(-ring, ring + 1):
					if maxi(absi(x), absi(z)) != ring or x * x + z * z > SEE * SEE:
						continue
					_ring[Vector2i(x, z)] = _off_x.size()
					var back := Vector2i((Vector2(x, z) * (ring - 1) / maxi(ring, 1)).round()) if ring > 0 else Vector2i.ZERO
					_off_x.append(x)
					_off_z.append(z)
					_before.append(_ring[back] if ring > 0 else -1)
					_stride.append(Vector2(x, z).length() / maxi(ring, 1))
					_far.append(x * x + z * z)
		for t in SettlementField.load_templates():
			_plazas[t.id] = t.plaza_radius
	_lock.unlock()
	for id in prefabs:
		_shape_of(prefabs[id])


## El plano del poblado [plan] con sus [prefabs] (id -> SettlementPrefab). [own]: lo que el jugador tiene
## ahí, {"claimed": casas del plano que ya son suyas (índice -> true; no se cuentan), "grids": [own_grid]}.
static func build(plan: Dictionary, prefabs: Dictionary, own := {}) -> SettlementNav:
	prepare({})
	var nav := SettlementNav.new(plan)
	nav._rasterize(plan, prefabs, own)
	nav._link(plan, prefabs, own)
	return nav


func _rasterize(plan: Dictionary, prefabs: Dictionary, own: Dictionary) -> void:
	half = ceili((float(plan.extent) + MARGIN) / CELL)
	side = half * 2 + 1
	cells.resize(side * side)
	cells.fill(Ground.OPEN)
	_floors.resize(side * side * 2)
	for i in side * side:
		_floors.encode_s16(i * 2, NO_FLOOR)
	for i in side:
		for j: int in [i, (side - 1) * side + i, i * side, i * side + side - 1]:
			cells[j] = Ground.BLOCKED
	for block: Dictionary in plan.get("fields", []):
		var size := Vector2(block.size) * CropField.CELL
		_box(Transform3D(block.basis, block.origin), size * 0.5, size * 0.5, Ground.SLOW)
	for street: Dictionary in plan.get("streets", []):
		var points: PackedVector3Array = street.points
		for i in points.size() - 1:
			_stroke(plane_of(points[i]), plane_of(points[i + 1]), float(street.width) * 0.5, Ground.STREET)
	var plaza := float(_plazas.get(StringName(plan.template), 8.0))
	_stroke(Vector2.ZERO, Vector2.ZERO, plaza, Ground.STREET)
	var claimed: Dictionary = own.get("claimed", {})
	var buildings: Array = plan.buildings
	# Primero los sitios de trabajo y los adornos (un huerto no tapa la pared de al lado) y luego las casas.
	for b in buildings.size():
		if not claimed.has(b):
			_place_decor(buildings[b], prefabs)
	for b in buildings.size():
		if not claimed.has(b):
			var prefab := _prefab_of(buildings[b], prefabs)
			if prefab != null:
				_place_building(buildings[b], prefab)
	for grid: Dictionary in own.get("grids", []):
		_place_own(grid, plan)
	var wall: Dictionary = plan.get("wall", {})
	if not wall.is_empty() and StringName(wall.kind) != &"stone":
		_fence(wall.points, wall.open)
	_stroke(Vector2.ZERO, Vector2.ZERO, FIRE + BODY, Ground.BLOCKED)
	# Los bancos de la plaza se rodean, pero se puede llegar a ellos a sentarse.
	for bench in Furniture.plaza_benches(center * ground):
		_box(bench, Vector2.ZERO, Vector2(0.85, 0.17), Ground.SLOW, BODY)


static func _prefab_of(info: Dictionary, prefabs: Dictionary) -> SettlementPrefab:
	var prefab: SettlementPrefab = prefabs.get(info.prefab)
	return SettlementRampart.prefab(info) if prefab == null and info.has("part") else prefab


func _place_decor(info: Dictionary, prefabs: Dictionary) -> void:
	for work: Dictionary in info.get("work", []):
		var pose: Transform3D = work.pose
		match StringName(work.kind):
			&"woodpile":
				var pile := Vector2(SettlementDecor.PILE_SIZE.x, SettlementDecor.PILE_SIZE.z) * 0.5
				_box(pose, Vector2(SettlementDecor.PILE_CENTER.x, SettlementDecor.PILE_CENTER.z), pile, Ground.BLOCKED, BODY)
				_box(pose, Vector2(SettlementDecor.STUMP_AT.x, SettlementDecor.STUMP_AT.z),
					Vector2.ONE * SettlementDecor.STUMP_RADIUS, Ground.BLOCKED, BODY)
			&"garden":
				var plants: PackedVector3Array = work.plants
				for i in plants.size():
					_stroke(plane_of(plants[i]), plane_of(plants[i]), 0.6, Ground.SLOW)
			&"bench":
				_box(pose, Vector2.ZERO, Vector2(SettlementDecor.BENCH_SIZE.x, SettlementDecor.BENCH_SIZE.z) * 0.5, Ground.BLOCKED, BODY)
	for prop: Dictionary in info.get("props", []):
		var kind := StringName(prop.kind)
		if kind == &"pen":
			var outline: PackedVector3Array = prop.get("outline", PackedVector3Array())
			var open := PackedByteArray()
			open.resize(outline.size())
			_fence(outline, open)
		elif PROPS.has(kind):
			_box(prop.pose, Vector2.ZERO, PROPS[kind] * float(prop.get("scale", 1.0)), Ground.BLOCKED, BODY)


func _fence(points: PackedVector3Array, open: PackedByteArray) -> void:
	for i in points.size():
		if open[i] == 0:
			_stroke(plane_of(points[i]), plane_of(points[(i + 1) % points.size()]), SettlementWall.THICKNESS * 0.5 + BODY,
				Ground.BLOCKED)


## Pone [kind] a menos de [reach] m del segmento [a]-[b]. Lo que ya está cerrado se queda cerrado.
func _stroke(a: Vector2, b: Vector2, reach: float, kind: int) -> void:
	var lo := Vector2i(((a.min(b) - Vector2.ONE * reach) / CELL).ceil()) + Vector2i.ONE * half
	var hi := Vector2i(((a.max(b) + Vector2.ONE * reach) / CELL).floor()) + Vector2i.ONE * half
	for z in range(maxi(lo.y, 0), mini(hi.y, side - 1) + 1):
		for x in range(maxi(lo.x, 0), mini(hi.x, side - 1) + 1):
			var i := z * side + x
			var q := Vector2(x - half, z - half) * CELL
			if cells[i] != Ground.BLOCKED and Geometry2D.get_closest_point_to_segment(q, a, b).distance_squared_to(q) <= reach * reach:
				cells[i] = kind


## Pone [kind] en la caja de [half_size] m centrada en [at] (X y Z de [pose]), ensanchada [grow] m.
func _box(pose: Transform3D, at: Vector2, half_size: Vector2, kind: int, grow := 0.0) -> void:
	var c := plane_of(pose * Vector3(at.x, 0.0, at.y))
	var ax := Vector2(pose.basis.x.dot(right), pose.basis.x.dot(fwd)).normalized()
	var az := Vector2(pose.basis.z.dot(right), pose.basis.z.dot(fwd)).normalized()
	var h := half_size + Vector2.ONE * grow
	var reach := h.length()
	var lo := Vector2i(((c - Vector2.ONE * reach) / CELL).ceil()) + Vector2i.ONE * half
	var hi := Vector2i(((c + Vector2.ONE * reach) / CELL).floor()) + Vector2i.ONE * half
	for z in range(maxi(lo.y, 0), mini(hi.y, side - 1) + 1):
		for x in range(maxi(lo.x, 0), mini(hi.x, side - 1) + 1):
			var d := Vector2(x - half, z - half) * CELL - c
			var i := z * side + x
			if cells[i] != Ground.BLOCKED and absf(d.dot(ax)) <= h.x and absf(d.dot(az)) <= h.y:
				cells[i] = kind


## La planta de [prefab]: {"lo" (la primera columna), "nx", "nz", "cols" (_Col), "tops": lo alto del suelo de
## cada una (m, en su grid)}. Se hace una vez por prefab; las obras de la muralla, cada vez.
static func _shape_of(prefab: SettlementPrefab) -> Dictionary:
	var keep := prefab.built_data.is_empty()
	_lock.lock()
	var known: Dictionary = _shapes.get(prefab.id, {}) if keep else {}
	_lock.unlock()
	if not known.is_empty():
		return known
	var data := prefab.load_data()
	if data.is_empty():
		return {}
	var main: Dictionary = (data.grids as Array)[0]
	var cell := float(main.get("cell_size", 1.0))
	var filled := {}
	var lowest := {}
	var floor_y := 1 << 30
	for key: String in main.blocks:
		var at: Variant = GridBlueprint.parse_cell(key)
		if at == null:
			continue
		var p: Vector3i = at
		filled[p] = true
		var col := Vector2i(p.x, p.z)
		lowest[col] = mini(int(lowest.get(col, 1 << 30)), p.y)
		floor_y = mini(floor_y, p.y)
	# Cada columna de un lienzo de muralla se asienta a su altura; en lo demás, el suelo es la capa de abajo.
	var loose := prefab.kind == &"wall" and prefab.design.is_empty() and lowest.values().any(func(y: int) -> bool: return y != floor_y)
	var lo := Vector2i(1 << 30, 1 << 30)
	var hi := -lo
	for col: Vector2i in lowest:
		lo = lo.min(col)
		hi = hi.max(col)
	var out := _blank(lo, hi, cell)
	for col: Vector2i in lowest:
		var base: int = lowest[col] if loose else floor_y
		var wall := filled.has(Vector3i(col.x, base + 1, col.y)) or filled.has(Vector3i(col.x, base + 2, col.y))
		var paved := filled.has(Vector3i(col.x, base, col.y))
		if not wall and not paved:
			continue
		var i: int = (col.y - lo.y) * int(out.nx) + col.x - lo.x
		out.cols[i] = _Col.WALL if wall or prefab.kind in OPEN_KINDS else _Col.FLOOR
		if paved:
			out.tops[i] = (base + 1) * cell
	if prefab.kind != &"wall":
		var door: int = (prefab.door_cell.y - lo.y) * int(out.nx) + prefab.door_cell.x - lo.x
		out.cols[door] = _Col.SHUT
	if keep:
		_lock.lock()
		_shapes[prefab.id] = out
		_lock.unlock()
	return out


static func _blank(lo: Vector2i, hi: Vector2i, cell: float) -> Dictionary:
	var size := hi - lo + Vector2i.ONE
	var cols := PackedByteArray()
	cols.resize(size.x * size.y)
	var tops := PackedFloat32Array()
	tops.resize(size.x * size.y)
	tops.fill(NAN)
	return {"lo": lo, "nx": size.x, "nz": size.y, "cell": cell, "cols": cols, "tops": tops}


func _place_building(info: Dictionary, prefab: SettlementPrefab) -> void:
	var shape := _shape_of(prefab)
	if shape.is_empty():
		return
	# Con las celdas de la rampa que baja de la puerta, y sus lados cerrados: no se sube por ellos.
	var extra: PackedInt32Array = info.extra
	var ramps: Array[Vector3i] = []
	for i in range(0, extra.size(), 5):
		if extra[i + 3] == _RAMP:
			ramps.append(Vector3i(extra[i], extra[i + 1], extra[i + 2]))
	if not ramps.is_empty():
		var lo: Vector2i = shape.lo
		var hi := lo + Vector2i(int(shape.nx) - 1, int(shape.nz) - 1)
		var grown_lo := lo
		var grown_hi := hi
		for r in ramps:
			grown_lo = grown_lo.min(Vector2i(r.x - 1, r.z - 1))
			grown_hi = grown_hi.max(Vector2i(r.x + 1, r.z + 1))
		var grown := _blank(grown_lo, grown_hi, shape.cell)
		for z in int(shape.nz):
			for x in int(shape.nx):
				var from: int = z * int(shape.nx) + x
				var to: int = (z + lo.y - grown_lo.y) * int(grown.nx) + x + lo.x - grown_lo.x
				grown.cols[to] = shape.cols[from]
				grown.tops[to] = shape.tops[from]
		var across := Vector2i(absi(prefab.door.z), absi(prefab.door.x))
		for k in ramps.size():
			var at := Vector2i(ramps[k].x, ramps[k].z) - grown_lo
			var i: int = at.y * int(grown.nx) + at.x
			grown.cols[i] = _Col.RAMP
			grown.tops[i] = (ramps[k].y + 0.5) * float(shape.cell)
			if k < ramps.size() - 1:
				for beside: Vector2i in [at + across, at - across]:
					var j: int = beside.y * int(grown.nx) + beside.x
					if grown.cols[j] == _Col.NONE:
						grown.cols[j] = _Col.SHUT
		shape = grown
	_stamp(shape, Transform3D(info.basis, info.origin), Ground.FLOOR)


## Pinta la planta [shape] puesta en [pose]; su suelo, como [kind].
func _stamp(shape: Dictionary, pose: Transform3D, kind: int) -> void:
	var cell := float(shape.cell)
	var lo: Vector2i = shape.lo
	var nx := int(shape.nx)
	var nz := int(shape.nz)
	var cols: PackedByteArray = shape.cols
	var tops: PackedFloat32Array = shape.tops
	var up := pose.origin.normalized()
	var rise := pose.basis.y.normalized().dot(up)
	var base := pose.origin.length() - ground
	# De casilla a columna, en el plano.
	var ex := Vector2(pose.basis.x.dot(right), pose.basis.x.dot(fwd)) * cell
	var ez := Vector2(pose.basis.z.dot(right), pose.basis.z.dot(fwd)) * cell
	var back := Transform2D(ex, ez, plane_of(pose * Vector3(0.0, cell, 0.0)) + ex * lo.x + ez * lo.y).affine_inverse()
	var grow := BODY / cell
	var there := back.affine_inverse()
	var box := Rect2(there * Vector2(-grow, -grow), Vector2.ZERO)
	for q: Vector2 in [Vector2(nx + grow, -grow), Vector2(nx + grow, nz + grow), Vector2(-grow, nz + grow)]:
		box = box.expand(there * q)
	var from := Vector2i((box.position / CELL).ceil()) + Vector2i.ONE * half
	var to := Vector2i((box.end / CELL).floor()) + Vector2i.ONE * half
	for z in range(maxi(from.y, 0), mini(to.y, side - 1) + 1):
		for x in range(maxi(from.x, 0), mini(to.x, side - 1) + 1):
			var q := back * (Vector2(x - half, z - half) * CELL)
			var cx := floori(q.x)
			var cz := floori(q.y)
			var col := _Col.NONE
			var i := z * side + x
			if cx >= 0 and cz >= 0 and cx < nx and cz < nz:
				col = cols[cz * nx + cx]
				var top := tops[cz * nx + cx]
				if not is_nan(top):
					_floors.encode_s16(i * 2, clampi(roundi((base + top * rise) * 100.0), -32000, 32000))
			var shut := col == _Col.WALL or col == _Col.SHUT
			if not shut:
				for corner in 4:
					var wx := floori(q.x + (grow if corner & 1 else -grow))
					var wz := floori(q.y + (grow if corner & 2 else -grow))
					if wx >= 0 and wz >= 0 and wx < nx and wz < nz and cols[wz * nx + wx] == _Col.WALL:
						shut = true
						break
			if shut:
				cells[i] = Ground.BLOCKED
			elif col != _Col.NONE and cells[i] != Ground.BLOCKED:
				cells[i] = kind


## Una grid del jugador para build: {"pose" (marco del terreno), "cell", "blocks": sus celdas, "doors": las de
## sus puertas}. En el hilo principal: es una copia, y el plano se hace en otro.
static func own_grid(grid: GridBase, terrain: Node3D) -> Dictionary:
	var doors: Array[Vector3i] = []
	for prop: Dictionary in grid.get_all_props().values():
		if String(prop.get("item_id", "")).contains("door") and prop.get("cell") is Vector3i:
			doors.append(prop.cell)
	return {"pose": terrain.global_transform.affine_inverse() * grid.get_grid_world_transform(), "cell": grid.cell_size,
		"blocks": grid.get_all_blocks().keys(), "doors": doors}


## Lo que ha levantado el jugador: se pisa lo que queda a un paso del suelo con sitio encima; lo que estorba al
## cuerpo, no. El suelo de ahí es el del sitio conocido más cercano del poblado.
func _place_own(grid: Dictionary, plan: Dictionary) -> void:
	var pose: Transform3D = grid.pose
	var cell := float(grid.cell)
	var columns := {}
	var lo := Vector2i(1 << 30, 1 << 30)
	var hi := -lo
	for p: Vector3i in grid.blocks:
		var col := Vector2i(p.x, p.z)
		(columns.get_or_add(col, {}) as Dictionary)[p.y] = true
		lo = lo.min(col)
		hi = hi.max(col)
	if columns.is_empty() or pose.basis.y.normalized().dot(pose.origin.normalized()) < 0.9:
		return
	var known := _known_ground(plan)
	var heights := {}
	var shape := _blank(lo, hi, cell)
	var room := ceili(1.7 / cell)
	for col: Vector2i in columns:
		var patch := col / maxi(1, roundi(8.0 / cell))
		if not heights.has(patch):
			heights[patch] = _nearest_ground(known, pose * (Vector3(col.x, 0, col.y) * cell)) - pose.origin.length()
		var g: float = heights[patch]
		var ys: Dictionary = columns[col]
		var i: int = (col.y - lo.y) * int(shape.nx) + col.x - lo.x
		var best := NAN
		var blocked := false
		for y: int in ys:
			var top := (y + 1) * cell
			if top > g + 0.35 and y * cell < g + 1.7:
				blocked = true
			if absf(top - g) > 0.6 or (not is_nan(best) and absf(best - g) < absf(top - g)):
				continue
			var free := true
			for k in room:
				free = free and not ys.has(y + 1 + k)
			if free:
				best = top
		if not is_nan(best):
			shape.cols[i] = _Col.FLOOR
			shape.tops[i] = best
		elif blocked:
			shape.cols[i] = _Col.WALL
	for door: Vector3i in grid.get("doors", []):
		var at := Vector2i(door.x, door.z) - lo
		if at.x >= 0 and at.y >= 0 and at.x < int(shape.nx) and at.y < int(shape.nz):
			shape.cols[at.y * int(shape.nx) + at.x] = _Col.SHUT
	_stamp(shape, pose, Ground.SLOW)


## Sitios del plano [plan] que están en el suelo.
static func _known_ground(plan: Dictionary) -> PackedVector3Array:
	var out := PackedVector3Array([(plan.center as Vector3) * float(plan.ground)])
	for street: Dictionary in plan.get("streets", []):
		out.append_array(street.points)
	var wall: Dictionary = plan.get("wall", {})
	out.append_array(wall.get("points", PackedVector3Array()))
	out.append_array(wall.get("patrol", PackedVector3Array()))
	for info: Dictionary in plan.buildings:
		for work: Dictionary in info.get("work", []):
			if not bool(work.get("indoor", false)):
				out.append_array(work.stands)
	return out


static func _nearest_ground(known: PackedVector3Array, p: Vector3) -> float:
	var best := known[0]
	for q in known:
		if q.distance_squared_to(p) < best.distance_squared_to(p):
			best = q
	return best.length()


# --- Los puntos y la tabla -----------------------------------------------------------------------------

## Los puntos mientras se hacen: su casilla, sus vecinos (punto -> coste) y si son de los que importan.
var _at := PackedInt32Array()
var _near_of := PackedInt32Array()
var _near_d := PackedInt32Array()
var _spots := PackedInt32Array()
var _edges: Array[Dictionary] = []
var _keys := {}


func _link(plan: Dictionary, prefabs: Dictionary, own: Dictionary) -> void:
	var count := side * side
	_at.resize(count)
	_at.fill(-1)
	_near_of.resize(count)
	_near_of.fill(-1)
	_near_d.resize(count)
	_near_d.fill(1 << 30)
	for q: Vector2 in _key_spots(plan, prefabs, own):
		_add_key(q)
	_cover()
	_join()
	_table()
	_at = PackedInt32Array()
	_near_of = PackedInt32Array()
	_near_d = PackedInt32Array()
	_spots = PackedInt32Array()
	_edges = []
	_keys = {}


## Donde se va de verdad: la plaza (los primeros), las calles, las puertas por fuera y por dentro, los puestos
## y la ronda.
func _key_spots(plan: Dictionary, prefabs: Dictionary, own: Dictionary) -> PackedVector2Array:
	var out := PackedVector2Array()
	var plaza := float(_plazas.get(StringName(plan.template), 8.0))
	for k in 6:
		out.append(Vector2.from_angle(TAU * k / 6.0) * plaza * 0.5)
	for street: Dictionary in plan.get("streets", []):
		var points: PackedVector3Array = street.points
		var walked := STREET_STEP
		for i in points.size():
			walked += points[i].distance_to(points[i - 1]) if i > 0 else 0.0
			if walked >= STREET_STEP or i == points.size() - 1:
				out.append(plane_of(points[i]))
				walked = 0.0
	var claimed: Dictionary = own.get("claimed", {})
	var buildings: Array = plan.buildings
	for b in buildings.size():
		var info: Dictionary = buildings[b]
		var prefab: SettlementPrefab = prefabs.get(info.prefab)
		if claimed.has(b) or prefab == null:
			continue
		var way := ((info.basis as Basis) * Vector3(prefab.door)).normalized()
		out.append(plane_of((info.door as Vector3) + way * SettlementVillage.OUTSIDE))
		if prefab.kind not in OPEN_KINDS:
			out.append(plane_of((info.door as Vector3) - way * SettlementVillage.INSIDE))
		for work: Dictionary in info.get("work", []):
			if not bool(work.get("indoor", false)):
				for stand in (work.stands as PackedVector3Array):
					out.append(plane_of(stand))
	var wall: Dictionary = plan.get("wall", {})
	for post: Dictionary in wall.get("posts", []):
		for stand in (post.stands as PackedVector3Array):
			out.append(plane_of(stand))
	for p in (wall.get("patrol", PackedVector3Array()) as PackedVector3Array):
		out.append(plane_of(p))
	return out


func _add_key(q: Vector2) -> void:
	var x0 := roundi(q.x / CELL) + half
	var z0 := roundi(q.y / CELL) + half
	var best := -1
	var best_d := INF
	for z in range(maxi(z0 - 3, 0), mini(z0 + 3, side - 1) + 1):
		for x in range(maxi(x0 - 3, 0), mini(x0 + 3, side - 1) + 1):
			var i := z * side + x
			var d := _spot(i).distance_squared_to(q)
			if cells[i] != Ground.BLOCKED and d < best_d:
				best = i
				best_d = d
	if best >= 0:
		# Con uno ya al lado, ese vale.
		var near := _near_of[best]
		_keys[near if near >= 0 and _near_d[best] <= 9 else _add(best)] = true


## Un punto en la casilla [i]: mira lo que se ve desde él, se une a los puntos a la vista y se apunta en las
## casillas que lo tienen más cerca que a ningún otro.
func _add(i: int) -> int:
	if _at[i] >= 0:
		return _at[i]
	var node := _spots.size()
	_spots.append(i)
	_edges.append({})
	_at[i] = node
	var cx := i % side
	var cz := i / side
	var seen := PackedFloat32Array()
	seen.resize(_off_x.size())
	for k in _off_x.size():
		seen[k] = -1.0
		var before := _before[k]
		if before >= 0 and seen[before] < 0.0:
			continue
		var x := cx + _off_x[k]
		var z := cz + _off_z[k]
		if x < 0 or z < 0 or x >= side or z >= side:
			continue
		var j := z * side + x
		var kind := cells[j]
		if kind == Ground.BLOCKED:
			continue
		seen[k] = (seen[before] if before >= 0 else 0.0) + _stride[k] * COST[kind]
		if _far[k] < _near_d[j]:
			_near_d[j] = _far[k]
			_near_of[j] = node
		var other := _at[j]
		# Lo que se ve por casillas puede rozar una esquina: entre puntos, la recta de verdad.
		if other >= 0 and other != node and clear(_spot(i), _spot(j)):
			_edges[node][other] = seen[k]
			_edges[other][node] = seen[k]
	return node


## Puntos hasta que cada casilla vea alguno.
func _cover() -> void:
	var ahead: Array[Vector2i] = [Vector2i(9, 9), Vector2i(0, 12), Vector2i(7, 7), Vector2i(-6, 8), Vector2i(0, 7),
		Vector2i(4, 4), Vector2i(0, 4), Vector2i(2, 2)]
	for i in side * side:
		if cells[i] == Ground.BLOCKED or _near_of[i] >= 0:
			continue
		var x := i % side
		var z := i / side
		# Las rendijas junto a las paredes no llevan punto propio (abajo).
		var room := 0
		for d: int in [1, side - 1, side, side + 1]:
			if i + d < cells.size() and cells[i + d] != Ground.BLOCKED:
				room += 1
		if room < 3:
			continue
		var spot := i
		for step in ahead:
			var at := Vector2i(x, z) + step
			if at.x < 0 or at.y < 0 or at.x >= side or at.y >= side:
				continue
			var j := at.y * side + at.x
			if cells[j] != Ground.BLOCKED and clear(_spot(i), _spot(j)):
				spot = j
				break
		_add(spot)
		if _near_of[i] < 0:
			_add(i)
	for sweep in 3:
		for i in range(side, side * side - side):
			if cells[i] != Ground.BLOCKED and _near_of[i] < 0:
				for d: int in [1, -1, side, -side]:
					if _near_of[i + d] >= 0:
						_near_of[i] = _near_of[i + d]
						break


## Une los puntos de casillas vecinas que no se ven entre sí, con otro en medio: así, lo que se toca está unido.
func _join() -> void:
	for i in range(side, side * side - side):
		var a := _near_of[i]
		if a < 0:
			continue
		for d: int in [1, side]:
			var b := _near_of[i + d]
			if b < 0 or a == b or _edges[a].has(b):
				continue
			var shared := false
			for c: int in _edges[a]:
				if _edges[c].has(b):
					shared = true
					break
			if shared:
				continue
			var here := _add(i)
			var there := _add(i + d)
			_tie(here, there)
			_reach(a, here)
			_reach(b, there)
			a = _near_of[i]


func _tie(a: int, b: int) -> void:
	if a == b or _edges[a].has(b):
		return
	var cost := _spot(_spots[a]).distance_to(_spot(_spots[b])) / CELL * COST[cells[_spots[a]]]
	_edges[a][b] = cost
	_edges[b][a] = cost


## Une el punto [a] con el [b], que ve por casillas, por esas mismas casillas: con otro punto donde la recta de
## verdad roce algo.
func _reach(a: int, b: int) -> void:
	var from := Vector2i(_spots[a] % side, _spots[a] / side)
	var k: int = _ring.get(Vector2i(_spots[b] % side, _spots[b] / side) - from, -1)
	var chain := PackedInt32Array()
	while k > 0:
		chain.append((from.y + _off_z[k]) * side + from.x + _off_x[k])
		k = _before[k]
	# De [b] hacia [a]; se recorre al revés.
	var last := a
	var i := chain.size() - 1
	while i > 0 and not _edges[last].has(b) and last != b:
		if clear(_spot(_spots[last]), _spot(chain[i - 1])):
			i -= 1
			continue
		if chain[i] == _spots[last]:
			i -= 1
		var step := _add(chain[i])
		_tie(last, step)
		last = step
	_tie(last, b)


## Se queda con los puntos de las zonas a las que se va, y saca la tabla: desde cada destino, por dónde se
## llega a él desde todos los demás (Dijkstra, con los costes en enteros y una cola de cubos).
func _table() -> void:
	var zone := PackedInt32Array()
	zone.resize(_spots.size())
	zone.fill(-1)
	for key: int in _keys:
		if zone[key] >= 0:
			continue
		var open := PackedInt32Array([key])
		zone[key] = key
		while not open.is_empty():
			var a := open[open.size() - 1]
			open.resize(open.size() - 1)
			for b: int in _edges[a]:
				if zone[b] < 0:
					zone[b] = key
					open.append(b)
	var renamed := PackedInt32Array()
	renamed.resize(_spots.size())
	renamed.fill(-1)
	for i in _spots.size():
		if zone[i] >= 0:
			renamed[i] = nodes.size()
			nodes.append(_spot(_spots[i]))
	hub = renamed[0] if not renamed.is_empty() else -1
	_near.resize(side * side * 2)
	for i in side * side:
		_near.encode_s16(i * 2, renamed[_near_of[i]] if _near_of[i] >= 0 else -1)
	var n := nodes.size()
	# Las uniones que ya salen por otro punto sobran.
	var links: Array[PackedInt32Array] = []
	links.resize(n)
	for i in _spots.size():
		if renamed[i] < 0:
			continue
		var list := PackedInt32Array()
		var mine := _edges[i]
		for j: int in mine:
			var cost: float = mine[j]
			var spare := false
			for c: int in mine:
				var half_way: float = mine[c]
				if half_way < cost and _edges[c].has(j) and half_way + float(_edges[c][j]) <= cost * 1.01 \
						and float(_edges[c][j]) < cost:
					spare = true
					break
			if not spare:
				list.append(renamed[j])
				list.append(maxi(1, roundi(cost * 4.0)))
		links[renamed[i]] = list
	_next.resize(n * n * 2)
	for i in n * n:
		_next.encode_s16(i * 2, -1)
	for goal in n:
		var best := PackedInt32Array()
		best.resize(n)
		best.fill(1 << 30)
		best[goal] = 0
		var row := goal * n
		var cursor := 0
		var pending := {0: [goal]}
		var top := 0
		while cursor <= top:
			var bucket: Variant = pending.get(cursor)
			if bucket == null:
				cursor += 1
				continue
			pending.erase(cursor)
			for a: int in bucket:
				if best[a] != cursor:
					continue
				var list := links[a]
				for e in range(0, list.size(), 2):
					var b := list[e]
					var cost := cursor + list[e + 1]
					if cost < best[b]:
						best[b] = cost
						_next.encode_s16((row + b) * 2, a)
						if pending.has(cost):
							(pending[cost] as Array).append(b)
						else:
							pending[cost] = [b]
						top = maxi(top, cost)
			cursor += 1


# --- Guardarlo --------------------------------------------------------------------------------------------

## El plano comprimido (~100 KB el de la villa mayor), como va en disco y en memoria mientras el poblado no
## tiene gente.
func pack() -> Dictionary:
	var raw := cells + _floors + _near + _next
	return {"half": half, "hub": hub, "nodes": nodes, "size": raw.size(), "raw": raw.compress(FileAccess.COMPRESSION_ZSTD)}


## El plano de [plan] a partir de lo de pack, o null si no lo hay.
static func unpack(plan: Dictionary, data: Dictionary) -> SettlementNav:
	if data.is_empty():
		return null
	var nav := SettlementNav.new(plan)
	nav.half = int(data.half)
	nav.side = nav.half * 2 + 1
	nav.hub = int(data.hub)
	nav.nodes = data.nodes
	var raw := (data.raw as PackedByteArray).decompress(int(data.size), FileAccess.COMPRESSION_ZSTD)
	var count := nav.side * nav.side
	if raw.size() != count * 5 + nav.nodes.size() * nav.nodes.size() * 2:
		return null
	nav.cells = raw.slice(0, count)
	nav._floors = raw.slice(count, count * 3)
	nav._near = raw.slice(count * 3, count * 5)
	nav._next = raw.slice(count * 5)
	return nav


## Los planos (pack) de todos los poblados de [field], en hilos.
static func build_all(field: Dictionary, prefabs: Dictionary) -> Array:
	prepare(prefabs)
	var villages: Array = field.villages
	# Los mayores primero: si no, el del castillo empezaría el último y todos lo esperarían.
	var order := range(villages.size())
	order.sort_custom(func(a: int, b: int) -> bool: return float(villages[a].extent) > float(villages[b].extent))
	var out: Array = []
	out.resize(villages.size())
	var lock := Mutex.new()
	var task := WorkerThreadPool.add_group_task(func(k: int) -> void:
		var packed := build(villages[order[k]], prefabs).pack()
		lock.lock()
		out[order[k]] = packed
		lock.unlock(), villages.size(), -1, true, "SettlementNav")
	WorkerThreadPool.wait_for_group_task_completion(task)
	return out


static func save_to(navs: Array, path: String, key: String) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		push_warning("[settlements] no se pudo escribir la caché en %s" % path)
		return
	f.store_string(FILE_MAGIC)
	f.store_pascal_string(key)
	f.store_var(navs)
	f.close()


## Los planos guardados, o [] si no hay o su clave no coincide.
static func load_from(path: String, key: String) -> Array:
	var f := FileAccess.open(path, FileAccess.READ) if FileAccess.file_exists(path) else null
	if f == null or f.get_buffer(4).get_string_from_ascii() != FILE_MAGIC or f.get_pascal_string() != key:
		return []
	var data: Variant = f.get_var()
	return data if data is Array else []
