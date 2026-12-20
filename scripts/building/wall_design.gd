class_name WallDesign
extends RefCounted

## Las medidas de una muralla (B → Murallas, WallBuildPanel) y lo que sale de ellas al trazarla
## (WallPlacer): el perfil del terreno, la franja que se abre a pico, y las obras de piedra seca que se
## levantan con el martillo.
##
## Una muralla es una polilínea de puntos sobre el terreno, abierta o cerrada (un recinto). En cada punto
## va una torre o, sin ella, los dos lienzos se juntan a inglete. Cada lado es un lienzo de muro de
## "thickness" m de grueso y "floors" pisos de alto (3 m cada uno), con el adarve por arriba (se camina por
## él) y un parapeto almenado en el lado de fuera. En un lado puede ir el portón: un paso de
## "gate_width" × "gate_height" m entre dos torres macizas (GATE_TOWER m a lo largo del muro), cada una con
## una sala almenada a la altura del adarve, y cerrado con dos hojas de madera curtida que se abren juntas.
##
## Las torres de las esquinas son casas de HouseDesign (redondas o cuadradas: "tower_shape" de
## "tower_size" m, con los pisos del muro y "tower_above" más, y almenas o tejado de paja), con la puerta
## de abajo hacia dentro del recinto y una puerta al adarve por cada lienzo que llega, en el piso que está
## a la altura del muro ("openings"). Se sube al adarve por su escalera.
##
## El terreno: bajo cada lado, una franja de calzada (Road, marcada con la muralla: wall_id) de
## strip_width m, y bajo cada torre su explanada (una calzada de un tramo, redonda). Se abren a pico; las
## obras de lo que pisan no se levantan hasta que estén hechas (Wall.waits_for_ground). El perfil de cada
## lado sigue el suelo suavizado y no pasa de Road.MAX_GRADE, como una calzada, pero sus extremos y el
## tramo del portón van fijos a "niveles": radios a un número entero de metros del suelo del primer punto
## (r0). Así el suelo de las torres, el del portón y la base de los lienzos casan fila con fila, y el
## adarve llega justo al piso de cada torre.
##
## En una ladera el lienzo baja escalonado: cada columna de 1 m se asienta en el perfil (su fila de abajo,
## medio enterrada, como el suelo de una casa) y sube los pisos del muro; donde la de al lado sube una
## fila, el adarve lleva una rampa. El grid de cada lienzo va a lo largo de su lado, con +Z hacia dentro
## del recinto (la fila 0 es la del parapeto). Ver docs/walls.md.

const CELL := 1.0
const WALL := "drystone"
const DECK := HouseDesign.UPPER_FLOOR
const STOREY := HouseDesign.STOREY
## Lo que se elige (WallBuildPanel) y lo que sale.
const FLOORS := Vector2i(1, 3)
const THICKNESS := Vector2i(2, 4)
const TOWER_SHAPES: Array[String] = ["round", "tower"]
## Lado o diámetro de las torres (impar, con escalera: HouseDesign.STAIR_WIDTH y ROUND_STAIRS).
const TOWER_SIZE := {"round": Vector2i(9, 15), "tower": Vector2i(7, 11)}
const TOWER_ABOVE := Vector2i(1, 3)
## El hueco del portón (m): ancho par (dos hojas iguales) y alto, que deja encima a lo menos una fila de
## dintel bajo el adarve (gate_height_max).
const GATE_WIDTH := Vector2i(2, 6)
const GATE_HEIGHT := Vector2i(2, 6)
const DEFAULT := {"floors": 2, "thickness": 3, "tower_shape": "round", "tower_size": 9, "tower_above": 1,
	"tower_top": "battlements", "gate_width": 4, "gate_height": 4}
## Lo que mide a lo largo del muro cada torre del portón (m).
const GATE_TOWER := 4
## La franja: lo que sobra a cada lado del muro (m). La explanada de una torre: lo que sobra de su radio.
const MARGIN := 1.0
const PAD_APRON := 1.5
## El lado más largo (m) y el lienzo más corto que se levanta (m).
const MAX_SIDE := 120.0
const MIN_RUN := 1.0
## Lo que pasa un lienzo de la línea del inglete (m) y lo que se mete en el muro de una torre (m, del
## centro de su última celda; el muro es de un bloque).
const MITER_OVERLAP := 0.5
const TOWER_BITE := 0.4
## La cara de arriba de la fila de abajo, sobre el suelo (m), como el suelo de una casa
## (BlueprintPlacer.HOUSE_FLOOR_LIFT).
const FLOOR_LIFT := 0.15
## Lo que cuesta por metro de lienzo (piedras), para el panel y el trazado: el muro y el parapeto.
const PARAPET_PER_M := 1.5
## El postigo: una puerta de una hoja de una columna de ancho y POSTERN_HEIGHT filas de alto que atraviesa
## el lienzo. Va a POSTERN_MARGIN m como poco de las puntas de su lienzo (que quede la jamba) y a
## POSTERN_GAP m de otro.
const POSTERN_HEIGHT := 2
const POSTERN_MARGIN := 1.5
const POSTERN_GAP := 3.0
## Lo que tiene que caer una columna dentro de lo que se le pide a un lienzo para que vaya en él (m).
const COLUMN_OVERLAP := 0.05

## Por qué no se puede (plan).
enum Problem { NONE, NOT_GROUND, TOO_STEEP, TOO_DEEP, IN_WATER, SIDE_LONG, SIDE_SHORT, GATE_ROOM, POSTERN_ROOM }

const _CUBE := BlockDatabase.BLOCK_CUBE_ID
const _SLAB := BlockDatabase.BLOCK_SLAB_ID
const _SLOPE := BlockDatabase.BLOCK_SLOPE_ID

static var _gate_memo := {}
static var _tower_memo := {}
## Guarda los dos memos: los poblados trazan murallas en hilos (SettlementWalls).
static var _memo_lock := Mutex.new()


# --- Medidas ---------------------------------------------------------------------------------------

## [config] con las medidas dentro de los límites.
static func normalize(config: Dictionary) -> Dictionary:
	var d := {}
	d.floors = clampi(int(config.get("floors", DEFAULT.floors)), FLOORS.x, FLOORS.y)
	d.thickness = clampi(int(config.get("thickness", DEFAULT.thickness)), THICKNESS.x, THICKNESS.y)
	var shape := str(config.get("tower_shape", DEFAULT.tower_shape))
	if shape not in TOWER_SHAPES:
		shape = DEFAULT.tower_shape
	d.tower_shape = shape
	var sizes: Vector2i = TOWER_SIZE[shape]
	var size := clampi(int(config.get("tower_size", DEFAULT.tower_size)), sizes.x, sizes.y)
	if size % 2 == 0:
		size = size + 1 if size + 1 <= sizes.y else size - 1
	d.tower_size = size
	d.tower_above = clampi(int(config.get("tower_above", DEFAULT.tower_above)), TOWER_ABOVE.x, TOWER_ABOVE.y)
	var top := str(config.get("tower_top", DEFAULT.tower_top))
	if top not in HouseDesign.TOPS:
		top = DEFAULT.tower_top
	d.tower_top = top
	var gw := clampi(int(config.get("gate_width", DEFAULT.gate_width)), GATE_WIDTH.x, GATE_WIDTH.y)
	if gw % 2 == 1:
		gw = gw + 1 if gw + 1 <= GATE_WIDTH.y else gw - 1
	d.gate_width = gw
	d.gate_height = clampi(int(config.get("gate_height", DEFAULT.gate_height)), GATE_HEIGHT.x,
		gate_height_max(int(d.floors)))
	return d


## Entre qué valores puede ir la medida [axis] con las demás de [d].
static func limit(d: Dictionary, axis: String) -> Vector2i:
	match axis:
		"floors":
			return FLOORS
		"thickness":
			return THICKNESS
		"tower_size":
			return TOWER_SIZE[str(d.get("tower_shape", DEFAULT.tower_shape))]
		"tower_above":
			return TOWER_ABOVE
		"gate_width":
			return GATE_WIDTH
		"gate_height":
			return Vector2i(GATE_HEIGHT.x, gate_height_max(int(d.get("floors", DEFAULT.floors))))
	return Vector2i.ZERO


## El portón más alto con un muro de [floors] pisos: una fila de dintel bajo el adarve, y no más de lo que
## da una hoja de puerta (DoorDesign.MAX_SIZE).
static func gate_height_max(floors: int) -> int:
	return maxi(GATE_HEIGHT.x, mini(mini(GATE_HEIGHT.y, DoorDesign.MAX_SIZE.y), STOREY * floors - 1))


## Lo alto del muro (m), del suelo al adarve.
static func height(d: Dictionary) -> int:
	return STOREY * int(d.floors)


## El ancho de la franja que se abre bajo el muro (m).
static func strip_width(d: Dictionary) -> float:
	return int(d.thickness) + MARGIN * 2.0


## La casa (HouseDesign) de las torres de las esquinas, con los huecos [openings] (celdas [x, y, z]).
static func tower_design(d: Dictionary, openings: Array = []) -> Dictionary:
	var t := {"shape": d.tower_shape, "floors": int(d.floors) + int(d.tower_above), "top": d.tower_top,
		"width": d.tower_size, "diameter": d.tower_size, "length": d.tower_size}
	if not openings.is_empty():
		t["openings"] = openings
	return HouseDesign.normalize(t)


## Lo que se aparta del centro una torre a lo largo de un lado (m): su radio, o la media diagonal de la
## cuadrada, que puede ir girada.
static func tower_reach(d: Dictionary) -> float:
	var half := int(d.tower_size) * 0.5
	return half + 0.5 if str(d.tower_shape) == "round" else half * sqrt(2.0)


## El radio de la explanada de una torre (m).
static func pad_radius(d: Dictionary) -> float:
	return tower_reach(d) + PAD_APRON


## Las medidas de un portón [gate] (como en los gates de plan) en una muralla de medidas [d]: las de [d]
## con el ancho y el alto del portón, si los lleva (dentro de lo que admite el muro).
static func gate_design(d: Dictionary, gate: Variant) -> Dictionary:
	if not gate is Dictionary:
		return d
	var out := d.duplicate()
	out.gate_width = int((gate as Dictionary).get("width", d.gate_width))
	out.gate_height = int((gate as Dictionary).get("height", d.gate_height))
	return normalize(out)


## Dónde va el centro del portón [gate] (como en los gates de plan), m desde el principio de su lado.
static func gate_at(gate: Variant) -> float:
	return float((gate as Dictionary).get("at", 0.0)) if gate is Dictionary else float(gate)


## Si dos portones (como en los gates de plan, o null sin portón) son el mismo: en el mismo sitio y con
## las mismas medidas.
static func same_gate(a: Variant, b: Variant) -> bool:
	if a == null or b == null:
		return a == null and b == null
	if not is_equal_approx(gate_at(a), gate_at(b)):
		return false
	var size_a := Vector2i(int(a.get("width", -1)), int(a.get("height", -1))) if a is Dictionary else Vector2i(-1, -1)
	var size_b := Vector2i(int(b.get("width", -1)), int(b.get("height", -1))) if b is Dictionary else Vector2i(-1, -1)
	return size_a == size_b


## Lo que mide a lo largo del lado el portón con sus torres (m).
static func gate_length(d: Dictionary) -> int:
	return GATE_TOWER * 2 + int(d.gate_width)


# --- El trazado ------------------------------------------------------------------------------------

## Lo que sale de trazar una muralla de medidas [design] por los puntos [vertices] (marco del terreno de
## [terrain], sobre el suelo), con lo medido bajo cada lado en [edges] (Road.sample con strip_width; en un
## recinto [closed], también el que vuelve al primer punto). [towers]: 1 en los puntos con torre. [gates]:
## lado → el portón: dónde va su centro (m desde el principio del lado) o {"at": eso, "width", "height"},
## con sus propias medidas (gate_design). [flip]: en una muralla abierta,
## el parapeto al otro lado (en un recinto va siempre hacia fuera). [sea_radius]: el del mar en el marco
## del terreno (0, sin mar). Con [full], también las obras ("parts", con su blueprint). [posterns]: lado →
## dónde va cada postigo (m desde el principio del lado).
##
## {"r0": el radio del nivel 0, "levels": el nivel de cada punto, "sides": [por lado: {"a", "b", "length"
## (m, en horizontal), "s": la distancia de cada punto del perfil, "line": los puntos del perfil (marco del
## terreno), "radius": la altura del perfil en cada uno (radio), "road": la franja (Road.layout), "gate":
## {"a", "b", "level"} o {}, "posterns": los postigos (m), "inward": hacia dentro, "problem"}], "towers":
## [por punto: {} o {"center", "placement" (marco del terreno), "design" (HouseDesign, con sus huecos),
## "pad" (como Road.layout, un tramo), "pad_width", "problem"}], "runs": [por lado, sus lienzos (_runs)],
## "parts": [{"kind": "run", "gate" o "tower", "placement", "data", "deps": [["side", lado, tramo] o
## ["pad", punto]], "side" (lienzos y portón), "span" (lienzos: Vector2 de lo que abarcan sus columnas, m
## a lo largo del lado), "vertex" y "design" (las torres)}], "problem", "length", "hits", "stones"}.
## [ground_at]: el suelo, como Road.terrain_ground (sin él, el de [terrain]) para las explanadas de las torres.
static func plan(terrain: VoxelLodTerrain, vertices: PackedVector3Array, edges: Array[Dictionary], closed: bool,
		towers: PackedByteArray, gates: Dictionary, flip: bool, design: Dictionary, sea_radius := 0.0,
		full := false, posterns := {}, ground_at := Callable()) -> Dictionary:
	if not ground_at.is_valid():
		ground_at = Road.terrain_ground(terrain)
	var d := normalize(design)
	var out := {"r0": 0.0, "levels": PackedInt32Array(), "sides": [], "towers": [], "runs": [], "parts": [],
		"problem": Problem.NONE, "length": 0.0, "hits": 0, "stones": 0, "closed": closed, "design": d}
	var n := vertices.size()
	var side_count := edges.size()
	if n < 2 or side_count < 1:
		return out
	var inward := _inward(vertices, side_count, closed, flip)

	# El nivel de cada punto: el suelo medido allí, redondeado a metros desde el del primero.
	var ground := PackedFloat64Array()
	for i in n:
		var values: Array[float] = []
		var e_out := i if i < side_count else -1
		var e_in := i - 1 if i > 0 else (side_count - 1 if closed else -1)
		if e_out >= 0 and edges[e_out].missing[0] == 0:
			values.append(edges[e_out].line[0].length() + edges[e_out].center[0])
		if e_in >= 0:
			var last := (edges[e_in].line as PackedVector3Array).size() - 1
			if edges[e_in].missing[last] == 0:
				values.append(edges[e_in].line[last].length() + edges[e_in].center[last])
		var sum := 0.0
		for v in values:
			sum += v
		ground.append(sum / values.size() if not values.is_empty() else vertices[i].length())
	var r0 := ground[0]
	var levels := PackedInt32Array()
	for i in n:
		levels.append(roundi(ground[i] - r0))
	out.r0 = r0
	out.levels = levels

	var has_tower := func(i: int) -> bool: return i < towers.size() and towers[i] == 1
	var reach := tower_reach(d)
	var width := strip_width(d)
	var problem := Problem.NONE
	var length := 0.0
	var hits := 0

	# Los lados: el perfil, con sus extremos y el portón fijos a su nivel.
	var sides: Array = []
	for s in side_count:
		var a := vertices[s]
		var b := vertices[(s + 1) % n]
		var edge: Dictionary = edges[s]
		var side := _side_profile(edge, a, b, r0 + levels[s], r0 + levels[(s + 1) % n])
		side.inward = inward[s]
		side.r0 = r0
		side.problem = Problem.NONE
		var marks: Array = (posterns.get(s, []) as Array).duplicate()
		marks.sort()
		side.posterns = PackedFloat32Array(marks)
		var lh: float = side.length
		length += lh
		var lo := reach if has_tower.call(s) else 0.0
		var hi := lh - (reach if has_tower.call((s + 1) % n) else 0.0)
		side.gate = {}
		if gates.has(s):
			var gd := gate_design(d, gates[s])
			var half := gate_length(gd) * 0.5
			var first := lo + half + MIN_RUN
			var last := hi - half - MIN_RUN
			if first > last:
				side.problem = Problem.GATE_ROOM
				if not out.has("gate_room"):
					# Lo que pediría el lado y lo que mide (m), para el aviso.
					out.gate_room = Vector2(lh + first - last, lh)
			else:
				var c := clampf(gate_at(gates[s]), first, last)
				_pin_gate(side, c - half, c + half, r0)
				side.gate.design = gd
		if lh > MAX_SIDE:
			side.problem = Problem.SIDE_LONG
		elif hi - lo < MIN_RUN and side.problem == Problem.NONE:
			side.problem = Problem.SIDE_SHORT
		_shape_profile(side)
		var heights := PackedFloat32Array()
		var line: PackedVector3Array = side.line
		for j in line.size():
			heights.append(float(side.radius[j]) - line[j].length())
		side.road = Road.layout(line, side.center, side.sides, side.missing, heights, width, sea_radius)
		hits += int(side.road.hits)
		if side.problem == Problem.NONE:
			for value in (side.road.problems as PackedInt32Array):
				if value != Road.Problem.NONE:
					side.problem = _from_road(value)
					break
		if problem == Problem.NONE:
			problem = side.problem
		sides.append(side)
	out.sides = sides

	# Las torres: mirando hacia dentro, a su nivel, con una puerta al adarve por cada lienzo que llega.
	var tower_list: Array = []
	for i in n:
		if not has_tower.call(i):
			tower_list.append({})
			continue
		var tower := _tower(d, vertices, sides, i, closed, r0 + levels[i])
		tower.pad_width = pad_radius(d) * 2.0
		tower.pad = _pad(ground_at, tower.center, (tower.placement as Transform3D).basis.x,
			pad_radius(d), sea_radius)
		tower.problem = _from_road(int(tower.pad.problems[0]))
		hits += int(tower.pad.hits)
		if problem == Problem.NONE:
			problem = tower.problem
		tower_list.append(tower)
	out.towers = tower_list

	# Los lienzos de cada lado, y los postigos en ellos: lejos de sus puntas y unos de otros.
	var runs_by_side: Array = []
	for s in sides.size():
		var side: Dictionary = sides[s]
		var runs := _runs(d, vertices, sides, tower_list, s, closed)
		runs_by_side.append(runs)
		var marks: PackedFloat32Array = side.posterns
		for m in marks.size():
			var fits := m == 0 or marks[m] - marks[m - 1] >= POSTERN_GAP
			var inside := false
			for run: Dictionary in runs:
				if marks[m] >= float(run.s0) + POSTERN_MARGIN and marks[m] <= float(run.s1) - POSTERN_MARGIN:
					inside = true
			if not (fits and inside):
				if side.problem == Problem.NONE:
					side.problem = Problem.POSTERN_ROOM
				if problem == Problem.NONE:
					problem = Problem.POSTERN_ROOM
	out.runs = runs_by_side
	out.problem = problem
	out.length = length
	out.hits = hits

	# Lo que cuesta y, con [full], las obras.
	var stones := 0
	var tower_cost := _tower_stones(d)
	for tower: Dictionary in tower_list:
		if not tower.is_empty():
			stones += tower_cost
			if full:
				out.parts.append({"kind": "tower", "placement": tower.placement, "design": tower.design,
					"data": HouseDesign.blueprint(tower.design), "deps": _tower_deps(sides, tower, n, closed),
					"vertex": tower.vertex})
	for s in sides.size():
		var side: Dictionary = sides[s]
		for run: Dictionary in runs_by_side[s]:
			stones += ceili((float(run.s1) - float(run.s0)) * (int(d.thickness) * (height(d) + 1) + PARAPET_PER_M))
			if full:
				var part := _run_part(d, side, run)
				if not part.is_empty():
					part.side = s
					part.deps = _span_deps(side, s, float(run.s0) - 1.5, float(run.s1) + 1.5)
					for i: int in run.pads:
						part.deps.append(["pad", i])
					out.parts.append(part)
		if not (side.gate as Dictionary).is_empty():
			stones += _gate_stones(side.gate.design)
			if full:
				var gate := _gate_part(side.gate.design, side, r0)
				gate.side = s
				gate.deps = _span_deps(side, s, float(side.gate.a) - 1.0, float(side.gate.b) + 1.0)
				out.parts.append(gate)
	if full:
		stones = 0
		for part: Dictionary in out.parts:
			stones += int(BuildCost.of_blueprint(part.data).get(&"stone_01", 0))
	out.stones = stones
	return out


static func _from_road(problem: int) -> Problem:
	match problem:
		Road.Problem.NOT_GROUND:
			return Problem.NOT_GROUND
		Road.Problem.TOO_STEEP:
			return Problem.TOO_STEEP
		Road.Problem.TOO_DEEP:
			return Problem.TOO_DEEP
		Road.Problem.IN_WATER:
			return Problem.IN_WATER
		Road.Problem.TOO_LONG:
			return Problem.SIDE_LONG
	return Problem.NONE


## Hacia dónde queda dentro cada lado (horizontal, en su medio): en un recinto, el lado de la izquierda si
## se ha trazado al revés de las agujas del reloj (visto desde arriba) y la derecha si no; en una muralla
## abierta, la izquierda del sentido del trazado, o la derecha con [flip].
static func _inward(vertices: PackedVector3Array, side_count: int, closed: bool, flip: bool) -> Array[Vector3]:
	var n := vertices.size()
	var sign := -1.0 if flip else 1.0
	if closed and n >= 3:
		var c := Vector3.ZERO
		for v in vertices:
			c += v
		c /= n
		var up := c.normalized()
		var area := 0.0
		for i in n:
			area += (vertices[i] - c).cross(vertices[(i + 1) % n] - c).dot(up)
		sign = 1.0 if area > 0.0 else -1.0
	var out: Array[Vector3] = []
	for s in side_count:
		var a := vertices[s]
		var b := vertices[(s + 1) % n]
		var up := ((a + b) * 0.5).normalized()
		var along := _flat(b - a, up).normalized()
		out.append(up.cross(along) * sign)
	return out


## [v] sin lo que tiene de [up].
static func _flat(v: Vector3, up: Vector3) -> Vector3:
	return v - up * v.dot(up)


## El perfil de un lado de [a] a [b] con lo medido [edge]: los puntos, su distancia en horizontal desde
## [a], lo medido en cada uno, y su altura (radio) de partida, el suelo, con los extremos fijos a
## [from_level] y [to_level].
static func _side_profile(edge: Dictionary, a: Vector3, b: Vector3, from_level: float, to_level: float) -> Dictionary:
	var up := ((a + b) * 0.5).normalized()
	var lh := _flat(b - a, up).length()
	var line: PackedVector3Array = (edge.line as PackedVector3Array).duplicate()
	var count := line.size()
	var s := PackedFloat32Array()
	var radius := PackedFloat64Array()
	var pinned := PackedByteArray()
	for j in count:
		s.append(lh * j / maxf(count - 1, 1))
		radius.append(line[j].length() + float(edge.center[j]))
		pinned.append(0)
	radius[0] = from_level
	radius[count - 1] = to_level
	pinned[0] = 1
	pinned[count - 1] = 1
	return {"a": a, "b": b, "length": lh, "s": s, "line": line, "radius": radius, "pinned": pinned,
		"smooth": not bool(edge.get("profile", false)), "center": (edge.center as PackedFloat32Array).duplicate(), "sides": (edge.sides as PackedVector2Array).duplicate(),
		"missing": (edge.missing as PackedByteArray).duplicate()}


## El portón de [side] de [from] a [to] (m desde su principio): mete puntos en sus dos caras y fija todo
## lo de entre ellas al nivel (de [r0], en metros) del suelo medio de ahí.
static func _pin_gate(side: Dictionary, from: float, to: float, r0: float) -> void:
	for at: float in [from, to]:
		_insert(side, at)
	var s: PackedFloat32Array = side.s
	var sum := 0.0
	var count := 0
	for j in s.size():
		if s[j] >= from - 0.01 and s[j] <= to + 0.01:
			sum += side.radius[j]
			count += 1
	var level := roundi(sum / maxi(count, 1) - r0)
	for j in s.size():
		if s[j] >= from - 0.01 and s[j] <= to + 0.01:
			side.radius[j] = r0 + level
			side.pinned[j] = 1
	side.gate = {"a": from, "b": to, "level": level}


## Mete en el perfil de [side] un punto a [at] m de su principio (lo medido, interpolado), si no lo hay ya.
static func _insert(side: Dictionary, at: float) -> void:
	var s: PackedFloat32Array = side.s
	for j in s.size() - 1:
		if absf(s[j] - at) < 0.02 or absf(s[j + 1] - at) < 0.02:
			return
		if s[j] < at and at < s[j + 1]:
			var t := (at - s[j]) / (s[j + 1] - s[j])
			var k := j + 1
			var line: PackedVector3Array = side.line
			var center: PackedFloat32Array = side.center
			var sides: PackedVector2Array = side.sides
			var missing: PackedByteArray = side.missing
			var radius: PackedFloat64Array = side.radius
			var pinned: PackedByteArray = side.pinned
			s.insert(k, at)
			line.insert(k, line[j].lerp(line[k], t))
			# El suelo: el de antes, en la recta nueva (la altura va según la vertical de cada punto).
			center.insert(k, lerpf(center[j], center[k], t))
			sides.insert(k, sides[j].lerp(sides[k], t))
			missing.insert(k, maxi(missing[j], missing[k]))
			radius.insert(k, line[k].length() + center[k])
			pinned.insert(k, 0)
			side.s = s
			side.line = line
			side.center = center
			side.sides = sides
			side.missing = missing
			side.radius = radius
			side.pinned = pinned
			return


## Suaviza el perfil de [side] (sin mover lo fijo) y lo deja sin pasar de Road.MAX_GRADE: donde se pasa,
## lo que no está fijo se acerca a lo de al lado (los dos a medias si ninguno lo está). Si dos fijos
## seguidos se pasan, se queda así (la franja sale roja: TOO_STEEP). Lo medido que ya es un perfil (el de
## la franja de una muralla de antes, Wall._recover_trace: "profile" en el lado medido) no se suaviza.
static func _shape_profile(side: Dictionary) -> void:
	var s: PackedFloat32Array = side.s
	var radius: PackedFloat64Array = side.radius
	var pinned: PackedByteArray = side.pinned
	var count := radius.size()
	for _pass in (Road.SMOOTH_PASSES if side.get("smooth", true) else 0):
		var before := radius.duplicate()
		for i in range(1, count - 1):
			if pinned[i] == 0:
				radius[i] = (before[i - 1] + before[i] * 2.0 + before[i + 1]) * 0.25
	for pass_index in Road.GRADE_PASSES:
		var worst := 0.0
		var order: Array = range(count - 1) if pass_index % 2 == 0 else range(count - 2, -1, -1)
		for i: int in order:
			var rise := radius[i + 1] - radius[i]
			var excess := absf(rise) - (s[i + 1] - s[i]) * Road.MAX_GRADE
			if excess <= 0.0:
				continue
			var pa := pinned[i] == 1
			var pb := pinned[i + 1] == 1
			if pa and pb:
				continue
			worst = maxf(worst, excess)
			if pa:
				radius[i + 1] -= signf(rise) * excess
			elif pb:
				radius[i] += signf(rise) * excess
			else:
				radius[i] += signf(rise) * excess * 0.5
				radius[i + 1] -= signf(rise) * excess * 0.5
		if worst < 0.01:
			break
	side.radius = radius


## El radio del perfil de [side] a [at] m de su principio.
static func profile_at(side: Dictionary, at: float) -> float:
	var s: PackedFloat32Array = side.s
	var radius: PackedFloat64Array = side.radius
	if at <= s[0]:
		return radius[0]
	for j in s.size() - 1:
		if at <= s[j + 1]:
			return lerpf(radius[j], radius[j + 1], (at - s[j]) / maxf(s[j + 1] - s[j], 0.001))
	return radius[radius.size() - 1]


## El punto del eje de [side] a [at] m de su principio (en la recta entre sus puntos, marco del terreno).
static func axis_at(side: Dictionary, at: float) -> Vector3:
	return (side.a as Vector3).lerp(side.b, clampf(at / maxf(float(side.length), 0.001), 0.0, 1.0))


# --- Las torres ------------------------------------------------------------------------------------

## La torre del punto [i] a su nivel ([level], el radio de su suelo): de cara hacia dentro, entre los
## lienzos que llegan, con una puerta al adarve hacia cada uno.
static func _tower(d: Dictionary, vertices: PackedVector3Array, sides: Array, i: int, closed: bool,
		level: float) -> Dictionary:
	var n := vertices.size()
	var v := vertices[i]
	var up := v.normalized()
	var inward := Vector3.ZERO
	var toward: Array[Vector3] = []
	for s in _sides_at(i, n, sides.size(), closed):
		var side: Dictionary = sides[s]
		inward += side.inward
		var other: Vector3 = side.b if s == i else side.a
		toward.append(_flat(other - v, up).normalized())
	inward = _flat(inward, up)
	if inward.length_squared() < 1e-4:
		inward = _flat(sides[_sides_at(i, n, sides.size(), closed)[0]].inward, up)
	var z := inward.normalized()
	var x := up.cross(z).normalized()
	var basis := Basis(x, up, z)
	var plain := tower_design(d)
	var openings: Array = []
	for dir in toward:
		openings.append_array(tower_opening(plain, Vector2(dir.dot(x), dir.dot(z)), int(d.floors)))
	var house := tower_design(d, openings)
	var outer := HouseDesign.outer_size(house)
	var origin := up * (level - CELL + FLOOR_LIFT) - x * (outer.x * 0.5) - z * (outer.z * 0.5)
	return {"center": up * level, "placement": Transform3D(basis, origin), "design": house, "vertex": i}


## Los lados que llegan al punto [i] (de [n] puntos y [side_count] lados).
static func _sides_at(i: int, n: int, side_count: int, closed: bool) -> Array[int]:
	var out: Array[int] = []
	if i < side_count:
		out.append(i)
	if i > 0:
		out.append(i - 1)
	elif closed:
		out.append(side_count - 1)
	return out


## La puerta al adarve de la torre [tower] (HouseDesign, sin huecos) hacia [toward] (x, z en su marco):
## la celda de muro que cae en esa dirección desde el centro, en las dos filas del piso [floors] (el
## del adarve), con la de dentro libre (ni el hueco ni las rampas de la escalera). [[x, y, z], ...].
static func tower_opening(tower: Dictionary, toward: Vector2, floors: int) -> Array:
	var walls := HouseDesign.walls(tower)
	var inside := HouseDesign.inside_cells(tower)
	var outer := HouseDesign.outer_size(tower)
	var center := Vector2(outer.x, outer.z) * 0.5 / CELL
	var dir := toward.normalized() if toward.length_squared() > 1e-6 else Vector2(1, 0)
	var blocked := _stair_cells(tower, floors)
	var best: Array = []
	var best_angle := INF
	for c: Vector2i in walls:
		var at := Vector2(c) + Vector2.ONE * 0.5 - center
		var angle := absf(at.angle_to(dir))
		if angle >= best_angle:
			continue
		# La de dentro: la vecina (de lado) más cerca del centro.
		var inner := Vector2i(-9999, -9999)
		var near := INF
		for step: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var o := c + step
			if inside.has(o) and (Vector2(o) + Vector2.ONE * 0.5).distance_to(center) < near:
				near = (Vector2(o) + Vector2.ONE * 0.5).distance_to(center)
				inner = o
		if not inside.has(inner) or blocked.has(inner):
			continue
		best_angle = angle
		best = [c.x, c.y]
	if best.is_empty():
		return []
	var row := STOREY * floors + 1
	return [[best[0], row, best[1]], [best[0], row + 1, best[1]]]


## Lo que ocupa la escalera en el piso [floors] de [tower]: el hueco del tramo que llega y las rampas y el
## rellano del que sale (celdas x, z).
static func _stair_cells(tower: Dictionary, floors: int) -> Dictionary:
	var out := {}
	for flight in HouseDesign.stair_flights(tower):
		var x: int = flight.x
		var z: int = flight.z
		if int(flight.row) == 1 + STOREY * (floors - 1):
			for c: int in [x, int(flight.beside)]:
				out[Vector2i(c, z)] = true
				out[Vector2i(c, z + 1)] = true
		elif int(flight.row) == 1 + STOREY * floors:
			for j in range(-1, 3):
				out[Vector2i(x, z + j)] = true
	return out


## La explanada de una torre: una calzada de un tramo ([along], 1 m) en [center] (marco del terreno, a su
## nivel) de [radius] m, con lo que hay que mover (como Road.layout): el suelo medido en el centro y en dos
## anillos.
static func _pad(ground: Callable, center: Vector3, along: Vector3, radius: float,
		sea_radius: float) -> Dictionary:
	var up := center.normalized()
	var x := _flat(along, up).normalized()
	var z := up.cross(x).normalized()
	var diffs: Array[float] = []
	var missing := 0
	for ring: Array in [[0.0, 1], [radius * 0.45, 6], [radius * 0.85, 10]]:
		for k in int(ring[1]):
			var angle := TAU * k / float(ring[1])
			var p := center + (x * cos(angle) + z * sin(angle)) * float(ring[0])
			var h := float(ground.call(p, up))
			if is_nan(h):
				missing += 1
			else:
				diffs.append(h)
	var area := PI * radius * radius
	var moved := 0.0
	var removed := 0.0
	var deepest := 0.0
	for h in diffs:
		moved += absf(h)
		removed += maxf(h, 0.0)
		deepest = maxf(deepest, absf(h))
	var volume := maxf(moved / maxi(diffs.size(), 1) * area, area * Road.MIN_WORK)
	var problem := Road.Problem.NONE
	if missing * 2 > diffs.size() + missing:
		problem = Road.Problem.NOT_GROUND
	elif sea_radius > 0.0 and center.length() < sea_radius:
		problem = Road.Problem.IN_WATER
	elif deepest > Road.MAX_CUT:
		problem = Road.Problem.TOO_DEEP
	return {"nodes": PackedVector3Array([center - x * 0.5, center + x * 0.5]),
		"work": PackedFloat32Array([volume]), "cut": PackedFloat32Array([removed / moved if moved > 0.0001 else 0.0]),
		"problems": PackedInt32Array([problem]), "length": 1.0, "hits": ceili(volume / Road.HIT_VOLUME - 0.001)}


## Lo que espera la obra de la torre [tower]: su explanada y los tramos de los lados que llegan que caen
## en ella.
static func _tower_deps(sides: Array, tower: Dictionary, n: int, closed: bool) -> Array:
	var i: int = tower.vertex
	var out: Array = [["pad", i]]
	var reach := float(tower.pad_width) * 0.5 + 1.0
	for s in _sides_at(i, n, sides.size(), closed):
		var side: Dictionary = sides[s]
		if s == i:
			out.append_array(_span_deps(side, s, -1.0, reach))
		else:
			out.append_array(_span_deps(side, s, float(side.length) - reach, float(side.length) + 1.0))
	return out


## Los tramos de la franja del lado [s] que caen entre [from] y [to] (m desde su principio).
static func _span_deps(side: Dictionary, s: int, from: float, to: float) -> Array:
	var out: Array = []
	var at: PackedFloat32Array = side.s
	for k in at.size() - 1:
		if at[k + 1] >= from and at[k] <= to:
			out.append(["side", s, k])
	return out


static func _tower_stones(d: Dictionary) -> int:
	var key := str(tower_design(d))
	_memo_lock.lock()
	var known: int = _tower_memo.get(key, -1)
	_memo_lock.unlock()
	if known < 0:
		known = int(HouseDesign.cost(tower_design(d)).get(&"stone_01", 0))
		_memo_lock.lock()
		_tower_memo[key] = known
		_memo_lock.unlock()
	return known


static func _gate_stones(d: Dictionary) -> int:
	var key := str(d)
	_memo_lock.lock()
	var known: int = _gate_memo.get(key, -1)
	_memo_lock.unlock()
	if known < 0:
		known = int(BuildCost.of_blueprint(gate_blueprint(d)).get(&"stone_01", 0))
		_memo_lock.lock()
		_gate_memo[key] = known
		_memo_lock.unlock()
	return known


# --- Los lienzos -----------------------------------------------------------------------------------

## Los lienzos del lado [s]: {"s0", "s1" (m desde su principio), "start" y "end" (cómo acaba cada punta:
## {"kind": "tower", "tower"}, {"kind": "miter", "vertex", "normal"}, {"kind": "square"} o {"kind":
## "gate"}), "pads": los puntos de las torres de sus puntas}. Uno, o dos si lleva el portón.
static func _runs(d: Dictionary, vertices: PackedVector3Array, sides: Array, towers: Array, s: int,
		closed: bool) -> Array:
	var side: Dictionary = sides[s]
	var n := vertices.size()
	var i0 := s
	var i1 := (s + 1) % n
	var lh: float = side.length
	var start := _end_kind(vertices, sides, towers, i0, s, closed)
	var end := _end_kind(vertices, sides, towers, i1, s, closed)
	var pads: Array[int] = []
	var lo := 0.0
	var hi := lh
	if str(start.kind) == "tower":
		pads.append(i0)
		lo = tower_reach(d)
	if str(end.kind) == "tower":
		pads.append(i1)
		hi = lh - tower_reach(d)
	if hi - lo < MIN_RUN:
		return []
	var gate: Dictionary = side.gate
	if gate.is_empty():
		return [{"s0": lo, "s1": hi, "start": start, "end": end, "pads": pads}]
	var out: Array = []
	var gate_end := {"kind": "gate"}
	if float(gate.a) - lo >= MIN_RUN:
		out.append({"s0": lo, "s1": float(gate.a), "start": start, "end": gate_end,
			"pads": [i0] if str(start.kind) == "tower" else []})
	if hi - float(gate.b) >= MIN_RUN:
		out.append({"s0": float(gate.b), "s1": hi, "start": gate_end, "end": end,
			"pads": [i1] if str(end.kind) == "tower" else []})
	return out


## Cómo acaba en el punto [i] el lado [s]: contra su torre, a inglete con el otro lado que llega, o
## en punta.
static func _end_kind(vertices: PackedVector3Array, sides: Array, towers: Array, i: int, s: int, closed: bool) -> Dictionary:
	if i < towers.size() and not (towers[i] as Dictionary).is_empty():
		return {"kind": "tower", "tower": towers[i]}
	var n := vertices.size()
	var others := _sides_at(i, n, sides.size(), closed)
	others.erase(s)
	if others.is_empty():
		return {"kind": "square"}
	var v := vertices[i]
	var up := v.normalized()
	var mine: Dictionary = sides[s]
	var other: Dictionary = sides[others[0]]
	var this_dir := _flat((mine.b if (mine.a as Vector3).is_equal_approx(v) else mine.a) - v, up).normalized()
	var other_dir := _flat((other.b if (other.a as Vector3).is_equal_approx(v) else other.a) - v, up).normalized()
	var normal := other_dir - this_dir
	if normal.length_squared() < 1e-4:
		return {"kind": "square"}
	return {"kind": "miter", "vertex": v, "normal": normal.normalized()}


## La obra de un lienzo [run] de [side]: su marco (a lo largo del lado, +Z hacia dentro, con las filas a
## los niveles) y su blueprint, o {} si no le queda ninguna celda. Contra una torre llega hasta su centro y
## se recorta en su muro; a inglete pasa del punto el grueso del muro y se recorta en el inglete; contra
## el portón o en punta, las columnas van a ras de él. "span": lo que abarcan sus columnas (m a lo largo
## del lado).
static func _run_part(d: Dictionary, side: Dictionary, run: Dictionary) -> Dictionary:
	var start: Dictionary = run.start
	var end: Dictionary = run.end
	var flush_start := str(start.kind) in ["gate", "square"]
	var flush_end := str(end.kind) in ["gate", "square"]
	var extent := run_extent(d, side, run)
	var count: int
	var first: float
	if flush_start and flush_end:
		first = extent.x
		count = maxi(1, roundi(extent.y - extent.x))
	elif flush_end:
		count = ceili(extent.y - extent.x)
		first = extent.y - count
	else:
		first = extent.x
		count = ceili(extent.y - first)
	if count <= 0:
		return {}
	var mid_s := first + count * 0.5
	var up := axis_at(side, mid_s).normalized()
	var along := _flat((side.b as Vector3) - (side.a as Vector3), up).normalized()
	var inward: Vector3 = side.inward
	# +Z hacia dentro con la base a derechas: X va con el lado o al revés.
	var sigma := 1.0 if along.cross(up).dot(inward) > 0.0 else -1.0
	var x_axis := along * sigma
	var z_axis := x_axis.cross(up).normalized()
	# El plano de abajo de la fila 0: el del nivel 0 de la muralla bajo el medio del lienzo.
	var mid := up * (float(side.r0) - CELL + FLOOR_LIFT)
	var origin_s := first if sigma > 0.0 else first + count
	var origin := mid + along * (origin_s - mid_s) - z_axis * (int(d.thickness) * 0.5)
	var frame := Transform3D(Basis(x_axis, up, z_axis), origin)
	var columns := _columns_in(d, side, run, frame, origin_s, sigma, 0, count, Vector2(-INF, INF))
	if columns.is_empty():
		return {}
	# Todo desde la fila 0: el marco sube lo que baje la columna más baja.
	var low := 1 << 30
	for x: int in columns:
		low = mini(low, int(columns[x].b))
	frame.origin += up * (low * CELL)
	for x: int in columns:
		columns[x].b = int(columns[x].b) - low
	var cells := _column_cells(d, columns)
	var span := Vector2(INF, -INF)
	for x: int in columns:
		var e0 := origin_s + sigma * x
		var e1 := origin_s + sigma * (x + 1)
		span = Vector2(minf(span.x, minf(e0, e1)), maxf(span.y, maxf(e0, e1)))
	return {"kind": "run", "placement": frame, "data": _wrap(cells.blocks, cells.props), "span": span,
		"columns": pack_columns(columns)}


## Las columnas de un lienzo (x → como en _columns_in) en poco sitio, para guardarlas y rehacer su
## blueprint con unpack_columns y run_blueprint_from: por columna, x, b, las filas (bit z) y 1 la almena
## + 2 el postigo.
static func pack_columns(columns: Dictionary) -> PackedInt32Array:
	var out := PackedInt32Array()
	var keys := columns.keys()
	keys.sort()
	for x: int in keys:
		var col: Dictionary = columns[x]
		var rows: PackedByteArray = col.rows
		var mask := 0
		for z in rows.size():
			if rows[z] == 1:
				mask |= 1 << z
		out.append_array([x, int(col.b), mask, (1 if col.merlon else 0) | (2 if col.get("door", false) else 0)])
	return out


## Las columnas de pack_columns, como las de _columns_in, en un muro de [thickness] m.
static func unpack_columns(packed: PackedInt32Array, thickness: int) -> Dictionary:
	var out := {}
	for i in range(0, packed.size(), 4):
		var rows := PackedByteArray()
		rows.resize(thickness)
		for z in thickness:
			rows[z] = 1 if packed[i + 2] & (1 << z) else 0
		out[packed[i]] = {"b": packed[i + 1], "rows": rows, "merlon": packed[i + 3] & 1 != 0,
			"door": packed[i + 3] & 2 != 0}
	return out


## El blueprint de un lienzo de medidas [d] con sus columnas guardadas con pack_columns.
static func run_blueprint_from(d: Dictionary, packed: PackedInt32Array) -> Dictionary:
	var cells := _column_cells(d, unpack_columns(packed, int(d.thickness)))
	return _wrap(cells.blocks, cells.props)


## Lo que puede abarcar el lienzo [run] de [side] (m a lo largo del lado): contra el portón o en punta, a
## ras; contra una torre, hasta su centro (luego se recorta en su muro); a inglete, el grueso del muro y
## un metro más allá del punto (luego se recorta en el inglete).
static func run_extent(d: Dictionary, side: Dictionary, run: Dictionary) -> Vector2:
	var past := int(d.thickness) + 1.0
	var lo := 0.0
	var hi: float = side.length
	match str(run.start.kind):
		"gate", "square":
			lo = float(run.s0)
		"miter":
			lo = -past
	match str(run.end.kind):
		"gate", "square":
			hi = float(run.s1)
		"miter":
			hi += past
	return Vector2(lo, hi)


## Las columnas de 1 m del lienzo [run] de [side] en el marco [frame] (marco del terreno, +Y arriba, +Z
## hacia dentro; la columna x va de [origin_s] + [sigma]·x a [origin_s] + [sigma]·(x + 1) m a lo largo del
## lado), de la x [from] a la [to] (sin ella), las que caen en [limits] (m a lo largo del lado) más de
## COLUMN_OVERLAP: {x: {"b": la fila de abajo, medio enterrada, en el marco; "rows": 1 en las filas de Z
## que lleva, desde la de fuera; "merlon": si su parapeto lleva almena; "door": si lleva un postigo}}.
static func _columns_in(d: Dictionary, side: Dictionary, run: Dictionary, frame: Transform3D, origin_s: float,
		sigma: float, from: int, to: int, limits: Vector2) -> Dictionary:
	var t := int(d.thickness)
	var lh: float = side.length
	var forward := frame.basis.x.normalized() * sigma
	var inverse := frame.affine_inverse()
	var marks: PackedFloat32Array = side.get("posterns", PackedFloat32Array())
	var out := {}
	for x in range(from, to):
		var e0 := origin_s + sigma * x
		var e1 := origin_s + sigma * (x + 1)
		var lo := minf(e0, e1)
		var hi := maxf(e0, e1)
		if minf(hi, limits.y) - maxf(lo, limits.x) <= COLUMN_OVERLAP:
			continue
		var s_c := (lo + hi) * 0.5
		var rows := PackedByteArray()
		rows.resize(t)
		var any := false
		for z in t:
			var p := frame * Vector3(x + 0.5, 0.0, z + 0.5)
			if _keeps(p, s_c, side, run.start, true, forward) and _keeps(p, s_c, side, run.end, false, forward):
				rows[z] = 1
				any = true
		if not any:
			continue
		var ground := axis_at(side, s_c).normalized() * profile_at(side, clampf(s_c, 0.0, lh))
		var door := false
		for m in marks:
			if m >= lo and m < hi:
				door = true
		out[x] = {"b": roundi((inverse * ground).y - CELL + FLOOR_LIFT), "rows": rows,
			"merlon": posmod(floori(s_c), 2) == 0, "door": door}
	return out


## Si la celda de centro [p] (marco del terreno), en la columna a [s_c] m del principio del lado, se
## queda en el lienzo por la punta [cap] (la del principio con [at_start]). [forward]: hacia donde crece
## [s_c] (del principio del lado a su final).
static func _keeps(p: Vector3, s_c: float, side: Dictionary, cap: Dictionary, at_start: bool, forward: Vector3) -> bool:
	var toward_cap := -forward if at_start else forward
	match str(cap.kind):
		"tower":
			# No pasa del centro de la torre, y se mete en su muro: se queda la celda cuyo centro cae fuera de
			# la planta o dentro a menos de TOWER_BITE m (sin rendija entre el lienzo y la torre).
			if at_start and s_c < 0.0 or not at_start and s_c > float(side.length):
				return false
			var tower: Dictionary = cap.tower
			var local := (tower.placement as Transform3D).affine_inverse() * (p - toward_cap * TOWER_BITE)
			var c := Vector2i(floori(local.x / CELL), floori(local.z / CELL))
			return not HouseDesign.footprint(tower.design).has(c)
		"miter":
			return (p - (cap.vertex as Vector3)).dot(cap.normal) <= MITER_OVERLAP
	return true


## El blueprint de un lienzo de [columns] columnas de 1 m ({} vacía, o como en _columns_in), en línea
## desde la x 0.
static func run_blueprint(d: Dictionary, columns: Array) -> Dictionary:
	var by_x := {}
	for x in columns.size():
		if not (columns[x] as Dictionary).is_empty():
			by_x[x] = columns[x]
	var cells := _column_cells(d, by_x)
	return _wrap(cells.blocks, cells.props)


## Los bloques y los colocables de las columnas [columns] (x → como en _columns_in): de la fila b a la del
## adarve (b + height()), el parapeto en la fila de fuera (una fila entera y la almena encima), en el
## adarve una rampa donde la columna de al lado sube una fila, y en la del postigo, el paso (filas b + 1 a
## b + POSTERN_HEIGHT de todo el grueso) con su hoja en la fila de fuera. {"blocks": como en un blueprint,
## "props": [...]}.
static func _column_cells(d: Dictionary, columns: Dictionary) -> Dictionary:
	var b := {}
	var props := []
	var t := int(d.thickness)
	var h := height(d)
	var to_next := Basis(Vector3.UP, PI * 0.5)
	var to_prev := Basis(Vector3.UP, -PI * 0.5)
	for x: int in columns:
		var col: Dictionary = columns[x]
		var base: int = col.b
		var top := base + h
		var rows: PackedByteArray = col.rows
		var door := bool(col.get("door", false))
		for z in t:
			if rows[z] == 0:
				continue
			for y in range(base, top + 1):
				if door and y > base and y <= base + POSTERN_HEIGHT:
					continue
				HouseDesign._put(b, Vector3i(x, y, z), _CUBE, WALL)
			if z == 0:
				HouseDesign._put(b, Vector3i(x, top + 1, z), _CUBE, WALL)
				if col.merlon:
					HouseDesign._put(b, Vector3i(x, top + 2, z), _CUBE, WALL)
				continue
			var up_next := _rises(columns, x + 1, z, base)
			var up_prev := _rises(columns, x - 1, z, base)
			if up_next and up_prev:
				HouseDesign._put(b, Vector3i(x, top + 1, z), _CUBE, WALL)
			elif up_next:
				HouseDesign._put(b, Vector3i(x, top + 1, z), _SLOPE, WALL, to_next)
			elif up_prev:
				HouseDesign._put(b, Vector3i(x, top + 1, z), _SLOPE, WALL, to_prev)
		if door and rows[0] == 1:
			props.append(_postern_leaf(x, base))
	return {"blocks": b, "props": props}


## Si la columna [other] lleva la fila [z] y está una fila más alta que [base].
static func _rises(columns: Dictionary, other: int, z: int, base: int) -> bool:
	var col: Dictionary = columns.get(other, {})
	return not col.is_empty() and (col.rows as PackedByteArray)[z] == 1 and int(col.b) == base + 1


## La hoja del postigo de la columna [x] con la fila de abajo [base]: de madera curtida, de una columna por
## POSTERN_HEIGHT filas, a ras de la cara de dentro de la fila de fuera (z 0), colgada de la columna de -X.
static func _postern_leaf(x: int, base: int) -> Dictionary:
	var flush := (1.0 - DoorMesh.THICKNESS) * 0.5
	var origin := Vector3(x + 0.5, base + 1.0, 0.5 + flush) * CELL
	return {
		"cell": [x - 1, base + POSTERN_HEIGHT, 0],
		"face": [1, 0, 0],
		"item_id": String(DoorDesign.DOOR),
		"local_transform": GridBase._transform_to_array(Transform3D(Basis.IDENTITY, origin)),
		"state": {"cell": CELL, "width": 1, "height": POSTERN_HEIGHT, "hinge": -1,
			"finish": String(DoorMesh.WEATHERED)},
	}


static func _wrap(b: Dictionary, props: Array) -> Dictionary:
	return {
		"version": GridBlueprint.FORMAT_VERSION,
		"dynamic": false,
		"bounds_min": [0.0, 0.0, 0.0],
		"bounds_max": HouseDesign._bounds_max(b),
		"block_count": b.size(),
		"prop_count": props.size(),
		"grids": [{"cell_size": CELL, "blocks": b, "props": props, "materials": {}}],
	}


# --- Reformar una muralla en pie ---------------------------------------------------------------------

## Dónde cae, a lo largo de [side], el marco [frame] de un lienzo (marco del terreno, como el que da
## _run_part): Vector2(lo que mide desde el principio del lado su esquina de la x 0, 1 si su +X va hacia
## el final del lado y -1 si no).
static func frame_s(side: Dictionary, frame: Transform3D) -> Vector2:
	var up := frame.basis.y.normalized()
	var forward := _flat((side.b as Vector3) - (side.a as Vector3), up).normalized()
	var sigma := 1.0 if frame.basis.x.dot(forward) > 0.0 else -1.0
	return Vector2(forward.dot(frame.origin - (side.a as Vector3)), sigma)


## Lo que piden los lienzos [runs] de [side] (los de plan) en el marco [frame] de la grid de un lienzo ya
## puesto, en las columnas que caen en [own] (m a lo largo del lado): {"blocks": {Vector3i: info del
## bloque, como en un blueprint}, "props": {GridBase.prop_key: colocable, como en un blueprint}, "spans":
## {x: Vector2 de lo que abarca la columna, m a lo largo del lado}}.
static func frame_cells(d: Dictionary, side: Dictionary, runs: Array, frame: Transform3D, own: Vector2) -> Dictionary:
	var at := frame_s(side, frame)
	var columns := {}
	for run: Dictionary in runs:
		var extent := run_extent(d, side, run)
		var lo := maxf(extent.x, own.x)
		var hi := minf(extent.y, own.y)
		if hi - lo <= COLUMN_OVERLAP:
			continue
		var xa := (lo - at.x) * at.y
		var xb := (hi - at.x) * at.y
		columns.merge(_columns_in(d, side, run, frame, at.x, at.y, floori(minf(xa, xb)) - 1,
			ceili(maxf(xa, xb)) + 1, Vector2(lo, hi)))
	var cells := _column_cells(d, columns)
	var blocks := {}
	for key: String in cells.blocks:
		blocks[GridBlueprint.parse_cell(key)] = cells.blocks[key]
	var props := {}
	for prop: Dictionary in cells.props:
		props[GridBase.prop_key(GridBase._array_to_vec3i(prop.cell), GridBase._array_to_vec3i(prop.face))] = prop
	var spans := {}
	for x: int in columns:
		var e0 := at.x + at.y * x
		var e1 := at.x + at.y * (x + 1)
		spans[x] = Vector2(minf(e0, e1), maxf(e0, e1))
	return {"blocks": blocks, "props": props, "spans": spans}


## Lo que espera del terreno lo de [side] (lado [s]) entre [from] y [to] (m a lo largo del lado): sus
## tramos de franja y la explanada de cada torre de sus puntas que lo pise ([towers] de plan; [n] puntos).
static func ground_deps(d: Dictionary, side: Dictionary, s: int, from: float, to: float, towers: Array,
		n: int) -> Array:
	var out := _span_deps(side, s, from - 1.5, to + 1.5)
	var reach := pad_radius(d) + 1.0
	var i0 := s
	var i1 := (s + 1) % n
	if i0 < towers.size() and not (towers[i0] as Dictionary).is_empty() and from < reach:
		out.append(["pad", i0])
	if i1 < towers.size() and not (towers[i1] as Dictionary).is_empty() and to > float(side.length) - reach:
		out.append(["pad", i1])
	return out


# --- El portón -------------------------------------------------------------------------------------

## La obra del portón de [side]: su marco (como el de un lienzo, a su nivel, una celda más ancho por cada
## lado que el muro) y su blueprint.
static func _gate_part(d: Dictionary, side: Dictionary, r0: float) -> Dictionary:
	var gate: Dictionary = side.gate
	var depth := int(d.thickness) + 2
	var mid_s := (float(gate.a) + float(gate.b)) * 0.5
	var up := axis_at(side, mid_s).normalized()
	var along := _flat((side.b as Vector3) - (side.a as Vector3), up).normalized()
	var sigma := 1.0 if along.cross(up).dot(side.inward) > 0.0 else -1.0
	var x_axis := along * sigma
	var z_axis := x_axis.cross(up).normalized()
	var level := r0 + int(gate.level)
	var mid := up * (level - CELL + FLOOR_LIFT)
	var origin := mid - x_axis * (gate_length(d) * 0.5) - z_axis * (depth * 0.5)
	return {"kind": "gate", "placement": Transform3D(Basis(x_axis, up, z_axis), origin), "data": gate_blueprint(d),
		"design": d}


## El blueprint del portón (X a lo largo del muro, +Z hacia dentro): dos torres de GATE_TOWER × (grueso
## + 2) m, macizas hasta el adarve, con una sala encima (el adarve pasa por ella: puertas en sus dos caras
## de X), su losa de tablas y el parapeto almenado alrededor; entre ellas el paso de gate_width ×
## gate_height con el dintel y el adarve por encima, y las dos hojas de madera curtida (que se abren
## juntas: "gate" en su estado) en la fila de fuera del muro, colgadas de las torres.
static func gate_blueprint(d: Dictionary) -> Dictionary:
	var b := {}
	var t := int(d.thickness)
	var depth := t + 2
	var w := int(d.gate_width)
	var gh := int(d.gate_height)
	var h := height(d)
	var total := gate_length(d)
	var room_top := h + STOREY
	for x in total:
		var tower_x := -1
		if x < GATE_TOWER:
			tower_x = x
		elif x >= GATE_TOWER + w:
			tower_x = x - GATE_TOWER - w
		for z in depth:
			if tower_x >= 0:
				var edge_x := tower_x == 0 or tower_x == GATE_TOWER - 1
				var edge_z := z == 0 or z == depth - 1
				for y in range(0, h + 1):
					HouseDesign._put(b, Vector3i(x, y, z), _CUBE, WALL)
				if edge_x or edge_z:
					for y in range(h + 1, room_top + 1):
						HouseDesign._put(b, Vector3i(x, y, z), _CUBE, WALL)
					HouseDesign._put(b, Vector3i(x, room_top + 1, z), _CUBE, WALL)
					var merlon := tower_x % 2 == 0 if edge_z else z % 2 == 0
					if merlon:
						HouseDesign._put(b, Vector3i(x, room_top + 2, z), _CUBE, WALL)
				else:
					HouseDesign._put(b, Vector3i(x, room_top, z), _SLAB, DECK, HouseDesign._UPPER_HALF)
				# El adarve pasa por la sala: sus caras de X, abiertas en las filas del adarve.
				if edge_x and z >= 2 and z <= t:
					for y in [h + 1, h + 2]:
						b.erase(HouseDesign._key(Vector3i(x, y, z)))
				# Saeteras en las caras de fuera y de dentro.
				if edge_z and tower_x in [(GATE_TOWER - 1) / 2, GATE_TOWER / 2]:
					b.erase(HouseDesign._key(Vector3i(x, h + 2, z)))
			elif z >= 1 and z <= t:
				HouseDesign._put(b, Vector3i(x, 0, z), _CUBE, WALL)
				for y in range(gh + 1, h + 1):
					HouseDesign._put(b, Vector3i(x, y, z), _CUBE, WALL)
				if z == 1:
					HouseDesign._put(b, Vector3i(x, h + 1, z), _CUBE, WALL)
					if x % 2 == 0:
						HouseDesign._put(b, Vector3i(x, h + 2, z), _CUBE, WALL)
	var leaf := w / 2
	var props := [_leaf(GATE_TOWER, leaf, gh, 1, -1), _leaf(GATE_TOWER + leaf, leaf, gh, 1, 1)]
	return _wrap(b, props)


## Una hoja del portón de [width] × [tall] celdas desde la columna [dx], a ras de la cara de dentro de
## la fila [z], colgada de la torre de su lado ([hinge] -1, la de -X; +1, la de +X).
static func _leaf(dx: int, width: int, tall: int, z: int, hinge: int) -> Dictionary:
	var flush := (1.0 - DoorMesh.THICKNESS) * 0.5
	var origin := Vector3(dx + width * 0.5, 1.0, z + 0.5 + flush) * CELL
	var jamb := dx - 1 if hinge < 0 else dx + width
	return {
		"cell": [jamb, tall, z],
		"face": [1 if hinge < 0 else -1, 0, 0],
		"item_id": String(DoorDesign.DOOR),
		"local_transform": GridBase._transform_to_array(Transform3D(Basis.IDENTITY, origin)),
		"state": {"cell": CELL, "width": width, "height": tall, "hinge": hinge,
			"finish": String(DoorMesh.WEATHERED), "gate": "gate"},
	}


# --- La vista del panel ----------------------------------------------------------------------------

## Una muestra para la vista del menú, en llano: una torre, un lienzo, el portón y otro lienzo, en línea
## a lo largo de X. [[blueprint, posición de su esquina (m)], ...], centrada en el origen.
static func sample(design: Dictionary) -> Array:
	var d := normalize(design)
	var t := int(d.thickness)
	var house := tower_design(d, tower_opening(tower_design(d), Vector2(1, 0), int(d.floors)))
	var outer := HouseDesign.outer_size(house)
	var parts: Array = []
	var run := 6
	var span := int(d.tower_size)
	var x := 0.0
	parts.append([HouseDesign.blueprint(house), Vector3(x, 0.0, -outer.z * 0.5)])
	x += outer.x * 0.5 + span * 0.5 - 0.5
	var columns: Array = []
	for i in run:
		var rows := PackedByteArray()
		rows.resize(t)
		rows.fill(1)
		columns.append({"b": 0, "rows": rows, "merlon": i % 2 == 0})
	parts.append([run_blueprint(d, columns), Vector3(x, 0.0, -t * 0.5)])
	x += run
	parts.append([gate_blueprint(d), Vector3(x, 0.0, -(t + 2) * 0.5)])
	x += gate_length(d)
	parts.append([run_blueprint(d, columns), Vector3(x, 0.0, -t * 0.5)])
	x += run
	var shift := Vector3(x * 0.5, 0.0, 0.0)
	for part: Array in parts:
		part[1] = (part[1] as Vector3) - shift
	return parts
