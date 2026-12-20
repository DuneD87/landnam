class_name SettlementRampart
extends RefCounted

## La muralla de piedra de un poblado: la de B → Murallas (WallDesign), trazada sola alrededor de lo que
## ocupa el poblado, sin terreno cargado. Como SettlementLayout, no toca la escena: lee el suelo con
## [ground] (el radio del terreno bajo una dirección, NAN si no lo hay), así que corre en los hilos del
## trazado (SettlementField).
##
## - **El recinto**: un polígono convexo de MIN_CORNERS a MAX_CORNERS lados circunscrito a las huellas y a
##   la plaza, apartado lo bastante para que ni los lienzos ni las torres pisen nada (OFFSET_CLEAR). Sus
##   lados son las tangentes a esa envolvente en unos rumbos repartidos con algo de azar; los que salen
##   cortos se quitan. Torre en cada esquina.
## - **Los portones**: donde sale cada calle ([ways]), uno por lado; si dos calles salen por el mismo lado,
##   se parte con una torre entre ellas. Se prueban varios giros del polígono y gana el que deja cada
##   portón más cerca de su calle (lejos de las esquinas: el portón y sus torres tienen que caber).
## - **Los postigos**: uno en medio de cada lado sin portón que mida POSTERN_SIDE m o más.
## - **El zócalo**: WallDesign asienta cada columna en el perfil suavizado de su lado; donde el terreno
##   queda más bajo, piedra hasta EMBED m por debajo (como el de las casas, SettlementLayout._fill).
##
## Las obras ("parts") se guardan en poco sitio ("source") y su blueprint se rehace con part_blueprint.
## Ver docs/settlements.md (La muralla de piedra).

## Las medidas de serie (como las de B → Murallas, WallDesign.DEFAULT).
const DESIGN := {"floors": 2, "thickness": 3, "tower_shape": "round", "tower_size": 9, "tower_above": 1,
	"tower_top": "battlements", "gate_width": 4, "gate_height": 4}
## Lo que queda libre entre lo del poblado y la cara de dentro del muro o de una torre (m).
const OFFSET_CLEAR := 2.5
const MIN_CORNERS := 5
const MAX_CORNERS := 12
## Lo que mide de media un lado para empezar (m); se suman lados si alguno pasa de WallDesign.MAX_SIDE.
const SIDE_GOAL := 70.0
## Cuántos giros del polígono se prueban por número de lados.
const PHASES := 10
## Un lado sin portón de este largo o más lleva un postigo en medio (m).
const POSTERN_SIDE := 36.0
## La piedra del zócalo bajo el muro, hasta EMBED m bajo el terreno.
const EMBED := 0.5
## Lo que puede quedar el terreno por encima del suelo de un paso (el portón, un postigo) o de una torre
## (m): más, y quedarían enterrados. En el resto del lienzo, macizo, hasta MAX_RUN_BURY: solo se ve más bajo.
const MAX_BURY := 1.2
const MAX_RUN_BURY := 3.0
## El paso de la rejilla en que se lee el suelo bajo cada obra para su zócalo (m).
const FOOT_STEP := 2.0

const _CUBE := BlockDatabase.BLOCK_CUBE_ID


## La muralla del poblado de centro [c] (dirección; [right] y [fwd] su plano) alrededor de las huellas
## [rects] (rectángulos en ese plano, m) y de la plaza de [plaza] m, con portones donde salen las calles
## [ways] (líneas en el plano, de la plaza hacia fuera). [cfg]: "radius", "sea_radius". Lo de build, con
## los puestos de los guardias y su ronda; o {"problem": WallDesign.Problem, "kind": &"stone"} si no se
## puede.
static func plan(c: Vector3, right: Vector3, fwd: Vector3, rects: Array, plaza: float, ways: Array,
		ground: Callable, cfg: Dictionary, rng: RandomNumberGenerator, design := DESIGN) -> Dictionary:
	var d := WallDesign.normalize(design)
	var reach := WallDesign.tower_reach(d)
	var offset := maxf(reach, int(d.thickness) * 0.5) + OFFSET_CLEAR
	var cloud := PackedVector2Array()
	for rect: Array in rects:
		for q: Vector2 in rect:
			cloud.append(q)
	for k in 24:
		cloud.append(Vector2.from_angle(TAU * k / 24.0) * plaza)
	var hull := Geometry2D.convex_hull(cloud)
	var gate_room := WallDesign.gate_length(d) * 0.5 + WallDesign.MIN_RUN + reach
	var min_side := 2.0 * reach + WallDesign.MIN_RUN + 2.0

	# El polígono: el que mejor deja los portones en sus calles, de los giros y números de lados probados.
	var perimeter := 0.0
	for i in hull.size() - 1:
		perimeter += hull[i].distance_to(hull[i + 1])
	perimeter += TAU * offset
	var first := clampi(ceili(perimeter / SIDE_GOAL), MIN_CORNERS, MAX_CORNERS)
	var best := {}
	for k in range(first, MAX_CORNERS + 1):
		for attempt in PHASES:
			var phase := rng.randf() * TAU
			var corners := _circumscribe(hull, offset, k, phase, rng, min_side)
			if corners.size() < 3 or _longest(corners) > WallDesign.MAX_SIDE:
				continue
			var placed := _gates(corners, ways, gate_room)
			if placed.is_empty():
				continue
			if best.is_empty() or float(placed.miss) < float(best.miss):
				best = placed
		if not best.is_empty():
			break
	if best.is_empty():
		return {"kind": &"stone", "problem": WallDesign.Problem.SIDE_LONG}
	var plane: PackedVector2Array = best.corners
	var posterns := {}
	for s in plane.size():
		var length := plane[s].distance_to(plane[(s + 1) % plane.size()])
		if not (best.gates as Dictionary).has(s) and length >= POSTERN_SIDE:
			posterns[s] = [length * 0.5]
	var out := build(c, right, fwd, plane, best.gates, posterns, ground, cfg, d)
	if not out.has("problem"):
		_guards(out, c, right, fwd, ground, cfg)
	return out


## La muralla de medidas [design] por las esquinas [plane] (en el plano del poblado de centro [c], en
## orden antihorario: de [right] a [fwd]), cerrada y con torre en cada esquina, con los portones [gates]
## (lado → m desde su esquina) y los postigos [posterns] (lado → [m]). {"kind": &"stone", "design",
## "plane", "points": las esquinas en el suelo (marco del terreno), "gates", "gate_plane": [{"side", "at"
## (el centro del portón en el plano), "out" (hacia fuera), "half" (medio largo con sus torres)}],
## "gate_points": su centro en el suelo, "posterns", "parts": [{"kind": "run", "tower" o "gate",
## "placement" (marco del terreno), "source" (part_blueprint), "extra": el zócalo (x, y, z, bloque,
## cuartos de vuelta)}], "stats", "length"}; o {"problem", "kind"} si no se puede.
static func build(c: Vector3, right: Vector3, fwd: Vector3, plane: PackedVector2Array, gates: Dictionary,
		posterns: Dictionary, ground: Callable, cfg: Dictionary, design: Dictionary) -> Dictionary:
	var d := WallDesign.normalize(design)
	var radius := float(cfg.radius)
	var sea := float(cfg.get("sea_radius", 0.0))
	var height_at := func(at: Vector3, _up: Vector3) -> float:
		var g: float = ground.call(at.normalized())
		return g - at.length() if not is_nan(g) else NAN
	var points := PackedVector3Array()
	for q in plane:
		var dir := SettlementLayout._at(c, right, fwd, q.x, q.y, radius)
		var g: float = ground.call(dir)
		if is_nan(g) or g < sea + 1.0:
			return {"kind": &"stone", "problem": WallDesign.Problem.IN_WATER if not is_nan(g) else WallDesign.Problem.NOT_GROUND}
		points.append(dir * g)
	var n := points.size()
	var edges: Array[Dictionary] = []
	for s in n:
		edges.append(Road.sample_with(height_at, points[s], points[(s + 1) % n], WallDesign.strip_width(d)))
	var towers := PackedByteArray()
	towers.resize(n)
	towers.fill(1)
	var layout := WallDesign.plan(null, points, edges, true, towers, gates, false, d, sea, true, posterns,
		height_at)
	# La franja y las explanadas no se abren a pico: el terreno ya viene aplanado, y lo que falta lo pone el
	# zócalo. Solo importa lo que hace imposible la muralla.
	var problem := int(layout.problem)
	if problem in [WallDesign.Problem.TOO_DEEP, WallDesign.Problem.TOO_STEEP]:
		problem = WallDesign.Problem.NONE
	if problem != WallDesign.Problem.NONE:
		return {"kind": &"stone", "problem": problem}

	var parts: Array = []
	var stats := {"blocks": 0, "footing": 0, "buried": 0.0, "buried_run": 0.0, "lifted": 0.0}
	for part: Dictionary in layout.parts:
		var out := {"kind": StringName(part.kind), "placement": part.placement, "source": _source(part)}
		# Lo que es paso: todo el portón y la torre; en un lienzo, las columnas de sus postigos.
		var passes := {}
		if str(part.kind) == "run":
			var packed: PackedInt32Array = part.columns
			for i in range(0, packed.size(), 4):
				if packed[i + 3] & 2:
					passes[packed[i]] = true
		var footing := _footing(part.data, part.placement, ground, stats, str(part.kind) != "run", passes)
		out.extra = footing
		stats.blocks = int(stats.blocks) + int(part.data.block_count) + footing.size() / 5
		stats.footing = int(stats.footing) + footing.size() / 5
		parts.append(out)
	# En la primera pasada del trazado (cfg.rampart_loose), sobre el terreno sin aplanar, no cuenta: solo
	# sirve para saber dónde aplanar (SettlementField.build); la segunda, sobre el aplanado, sí.
	if not bool(cfg.get("rampart_loose", false)) \
			and (float(stats.buried) > MAX_BURY or float(stats.buried_run) > MAX_RUN_BURY):
		return {"kind": &"stone", "problem": WallDesign.Problem.TOO_DEEP, "stats": stats}
	var gate_points := PackedVector3Array()
	var gate_plane: Array = []
	for s: int in gates:
		var side: Dictionary = layout.sides[s]
		var mid := (float(side.gate.a) + float(side.gate.b)) * 0.5
		gate_points.append(WallDesign.axis_at(side, mid).normalized() * WallDesign.profile_at(side, mid))
		var a := plane[s]
		var b := plane[(s + 1) % n]
		var along := (b - a).normalized()
		gate_plane.append({"side": s, "at": a + along * (mid / maxf(float(side.length), 0.01)) * a.distance_to(b),
			"out": Vector2(along.y, -along.x), "half": (float(side.gate.b) - float(side.gate.a)) * 0.5})
	return {"kind": &"stone", "design": d, "plane": plane, "points": points, "gates": gates,
		"gate_plane": gate_plane, "gate_points": gate_points, "posterns": posterns, "parts": parts,
		"stats": stats, "length": float(layout.length)}


## Las obras de la muralla [wall] (de build) como construcciones del plano (las de SettlementLayout.plan):
## cada una con su prefab hecho en memoria (prefab), su pose, su zócalo y lo que la rehace ("part").
static func as_buildings(wall: Dictionary) -> Array:
	var out: Array = []
	for part: Dictionary in wall.get("parts", []):
		var placement: Transform3D = part.placement
		var info := {"kind": StringName(part.kind), "source": part.source, "design": wall.design}
		out.append({"prefab": StringName("wall_%x" % hash([info.kind, info.source, info.design])),
			"kind": &"wall", "origin": placement.origin, "basis": placement.basis, "door": placement.origin,
			"extra": part.extra, "work": [], "props": [], "part": info})
	return out


## El prefab en memoria de la obra de muralla [info] (una construcción de as_buildings): su blueprint ya
## hecho, el zócalo de piedra seca y, en las torres, sus medidas de casa (llevan sus remates: House).
static func prefab(info: Dictionary) -> SettlementPrefab:
	var part: Dictionary = info.part
	var p := SettlementPrefab.new()
	p.id = StringName(info.prefab)
	p.kind = &"wall"
	p.foundation_material = WallDesign.WALL
	p.built_data = part_blueprint(part.design, part)
	if StringName(part.kind) == &"tower":
		p.design = part.source.design
	return p


## Los guardias de la muralla [wall] (de build): dos puestos por portón, por dentro a cada lado y mirando
## fuera (wall.posts, como los de la empalizada: SettlementLayout._guard_posts), y la ronda (wall.patrol):
## puntos por dentro de los lienzos, lejos de las torres y de los portones.
static func _guards(wall: Dictionary, c: Vector3, right: Vector3, fwd: Vector3, ground: Callable,
		cfg: Dictionary) -> void:
	var d: Dictionary = wall.design
	var radius := float(cfg.radius)
	var plane: PackedVector2Array = wall.plane
	var n := plane.size()
	var inner := int(d.thickness) * 0.5 + 2.5
	var to_ground := func(q: Vector2) -> Vector3:
		return SettlementLayout._grounded(SettlementLayout._at(c, right, fwd, q.x, q.y, radius), ground, cfg)
	var posts: Array = []
	for gate: Dictionary in wall.gate_plane:
		var at: Vector2 = gate.at
		var out: Vector2 = gate.out
		var along := Vector2(-out.y, out.x)
		var stands := PackedVector3Array()
		var looks := PackedVector3Array()
		for side: float in [-1.0, 1.0]:
			var q := at - out * inner + along * side * (int(d.gate_width) * 0.5 + 1.3)
			var stand: Vector3 = to_ground.call(q)
			var look: Vector3 = to_ground.call(q + out * 6.0)
			if stand.is_finite() and look.is_finite():
				stands.append(stand)
				looks.append(look)
		var mid: Vector3 = to_ground.call(at - out * inner)
		if stands.is_empty() or not mid.is_finite():
			continue
		var up := mid.normalized()
		var dir3 := (right * along.x + fwd * along.y).slide(up).normalized()
		posts.append({"kind": &"guard", "pose": Transform3D(Basis(dir3, up, dir3.cross(up)), mid),
			"stands": stands, "looks": looks, "plants": PackedVector3Array(), "indoor": false})
	var reach := WallDesign.tower_reach(d) + 2.0
	var patrol := PackedVector3Array()
	for s in n:
		var a := plane[s]
		var b := plane[(s + 1) % n]
		var length := a.distance_to(b)
		var along := (b - a) / maxf(length, 0.01)
		var inward := Vector2(-along.y, along.x)
		var t := reach
		while t <= length - reach:
			var q := a + along * t + inward * inner
			var near_gate := false
			for gate: Dictionary in wall.gate_plane:
				near_gate = near_gate or (gate.at as Vector2).distance_to(a + along * t) < float(gate.half) + 2.0
			if not near_gate:
				var p: Vector3 = to_ground.call(q)
				if p.is_finite():
					patrol.append(p)
			t += 14.0
	wall.posts = posts
	wall.patrol = patrol


## El blueprint de la obra [part] (de plan) de una muralla de medidas [d], sin su zócalo.
static func part_blueprint(d: Dictionary, part: Dictionary) -> Dictionary:
	var source: Dictionary = part.source
	match StringName(part.kind):
		&"run":
			return WallDesign.run_blueprint_from(d, source.columns)
		&"tower":
			return HouseDesign.blueprint(source.design)
		&"gate":
			return WallDesign.gate_blueprint(source.design)
	return {}


## Lo justo para rehacer el blueprint de [part] (de WallDesign.plan con full).
static func _source(part: Dictionary) -> Dictionary:
	match str(part.kind):
		"run":
			return {"columns": part.columns}
		"tower", "gate":
			return {"design": part.design}
	return {}


## El zócalo de la obra de blueprint [data] puesta en [placement]: bajo la celda más baja de cada columna
## (x, z) de su grid principal, piedra hasta EMBED m bajo el terreno. Apunta en [stats] lo más enterrado
## (m de terreno sobre la cara de arriba de la fila de abajo, el suelo del paso o de la torre: "buried" en
## lo que es paso, toda la obra con [all_pass] o las columnas x de [passes], y "buried_run" en lo demás) y
## lo más alto ("lifted": m de aire bajo la cara de abajo de una columna, lo que tapa el zócalo).
static func _footing(data: Dictionary, placement: Transform3D, ground: Callable, stats: Dictionary,
		all_pass := true, passes := {}) -> PackedInt32Array:
	var main: Dictionary = (data.grids as Array)[0]
	var cell := float(main.get("cell_size", 1.0))
	var lowest := {}
	for key: String in (main.blocks as Dictionary):
		var at: Variant = GridBlueprint.parse_cell(key)
		if at == null:
			continue
		var c: Vector3i = at
		var col := Vector2i(c.x, c.z)
		if not lowest.has(col) or c.y < int(lowest[col]):
			lowest[col] = c.y
	# El suelo en una rejilla de FOOT_STEP m sobre la obra (en su marco), y en cada columna, interpolado:
	# leer el suelo cuesta, y una muralla tiene miles de columnas.
	var lo := Vector2i(1 << 30, 1 << 30)
	var hi := -lo
	for col: Vector2i in lowest:
		lo = lo.min(col)
		hi = hi.max(col)
	var span := Vector2(hi - lo + Vector2i.ONE) * cell
	var nx := maxi(2, ceili(span.x / FOOT_STEP) + 1)
	var nz := maxi(2, ceili(span.y / FOOT_STEP) + 1)
	var base := placement.origin
	var up := base.normalized()
	var heights := PackedFloat32Array()
	for iz in nz:
		for ix in nx:
			var q := Vector3(lo.x * cell + span.x * ix / (nx - 1), 0.0, lo.y * cell + span.y * iz / (nz - 1))
			var d := (placement * q).normalized()
			var g: float = ground.call(d)
			heights.append((d * g - base).dot(up) if not is_nan(g) else NAN)
	var extra := PackedInt32Array()
	for col: Vector2i in lowest:
		var y: int = lowest[col]
		var p := placement * (Vector3(col.x + 0.5, y, col.y + 0.5) * cell)
		var h := SettlementLayout._bilinear(heights, nx, nz, (Vector2(col - lo) + Vector2(0.5, 0.5)) * cell, span)
		if is_nan(h):
			continue
		var gap := (p - base).dot(up) - h
		if all_pass or passes.has(col.x):
			stats.buried = maxf(float(stats.buried), -gap - cell)
		else:
			stats.buried_run = maxf(float(stats.buried_run), -gap - cell)
		stats.lifted = maxf(float(stats.lifted), gap)
		var count := ceili((gap + EMBED) / cell)
		for k in count:
			extra.append_array([col.x, y - 1 - k, col.y, _CUBE, 0])
	return extra


## El polígono de [k] lados circunscrito a [hull] apartado [offset] m: las tangentes a la envolvente en
## rumbos repartidos desde [phase] (con algo de azar), cortadas entre sí. Quita las que dejan lados más
## cortos que [min_side] mientras no se pasen los demás de WallDesign.MAX_SIDE. Las esquinas en orden
## (antihorario), o [] si no sale.
static func _circumscribe(hull: PackedVector2Array, offset: float, k: int, phase: float,
		rng: RandomNumberGenerator, min_side: float) -> PackedVector2Array:
	var normals: Array[Vector2] = []
	var heights: Array[float] = []
	for i in k:
		var theta := phase + TAU * (i + rng.randf_range(-0.2, 0.2)) / k
		var nrm := Vector2.from_angle(theta)
		var h := -INF
		for p in hull:
			h = maxf(h, p.dot(nrm))
		normals.append(nrm)
		heights.append(h + offset)
	for _pass in k:
		var corners := _corners(normals, heights)
		if corners.is_empty():
			return corners
		var shortest := -1
		var length := INF
		for i in corners.size():
			var l := corners[i].distance_to(corners[(i + 1) % corners.size()])
			if l < length:
				length = l
				shortest = i
		if length >= min_side or normals.size() <= 3:
			return corners
		# El lado i va de la esquina i (tangentes i, i + 1) a la i + 1: es la tangente i + 1. Se quita.
		var drop := (shortest + 1) % normals.size()
		var trial_n := normals.duplicate()
		var trial_h := heights.duplicate()
		trial_n.remove_at(drop)
		trial_h.remove_at(drop)
		var trial := _corners(trial_n, trial_h)
		if trial.is_empty() or _longest(trial) > WallDesign.MAX_SIDE:
			return PackedVector2Array()
		normals = trial_n
		heights = trial_h
	return _corners(normals, heights)


## Las esquinas de las tangentes ([normals] en orden de rumbo, a [heights]): la i, donde se cortan la i y
## la i + 1. [] si dos seguidas se abren media vuelta o más (el polígono no se cierra).
static func _corners(normals: Array[Vector2], heights: Array[float]) -> PackedVector2Array:
	var out := PackedVector2Array()
	var n := normals.size()
	for i in n:
		var a := normals[i]
		var b := normals[(i + 1) % n]
		var det := a.x * b.y - a.y * b.x
		if det <= 0.05:
			return PackedVector2Array()
		var ha := heights[i]
		var hb := heights[(i + 1) % n]
		out.append(Vector2((ha * b.y - hb * a.y) / det, (a.x * hb - b.x * ha) / det))
	return out


static func _longest(corners: PackedVector2Array) -> float:
	var out := 0.0
	for i in corners.size():
		out = maxf(out, corners[i].distance_to(corners[(i + 1) % corners.size()]))
	return out


## Los portones de las calles [ways] en el polígono [corners]: el lado por el que sale cada una y dónde
## (m desde su esquina), dentro de lo que deja [room] (medio portón, su lienzo y la torre) a cada punta.
## Dos en el mismo lado lo parten con una esquina entre ellos. {"corners" (con las que se añaden),
## "gates": lado → m, "miss": lo que se apartan en total los portones de sus calles} o {} si no caben.
static func _gates(corners: PackedVector2Array, ways: Array, room: float) -> Dictionary:
	var hits: Array = []
	for way: PackedVector2Array in ways:
		var hit := _exit(corners, way)
		if not hit.is_empty():
			hits.append(hit)
	# Por lado, de su principio a su final; si dos caen en el mismo, una esquina nueva entre ellas.
	hits.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a.side) < int(b.side) or int(a.side) == int(b.side) and float(a.at) < float(b.at))
	var out := PackedVector2Array()
	var gates := {}
	var miss := 0.0
	var h := 0
	for s in corners.size():
		var a := corners[s]
		var b := corners[(s + 1) % corners.size()]
		var along := (b - a).normalized()
		out.append(a)
		var start := a
		while h < hits.size() and int(hits[h].side) == s:
			var at: float = float(hits[h].at) - start.distance_to(a)
			var next_at := INF
			if h + 1 < hits.size() and int(hits[h + 1].side) == s:
				next_at = float(hits[h + 1].at) - start.distance_to(a)
			var end := minf(start.distance_to(b), (at + next_at) * 0.5)
			if end - room < room:
				return {}
			var placed := clampf(at, room, end - room)
			miss += absf(placed - at)
			gates[out.size() - 1] = placed
			if next_at < INF:
				start = start + along * end
				out.append(start)
			h += 1
	return {"corners": out, "gates": gates, "miss": miss}


## Por dónde sale la línea [way] (del centro hacia fuera) del polígono [corners]: {"side", "at" (m desde
## su esquina)} o {} si no sale.
static func _exit(corners: PackedVector2Array, way: PackedVector2Array) -> Dictionary:
	var line := way.duplicate()
	# Se alarga la última recta, por si la calle acaba antes de la muralla.
	var last := line[line.size() - 1]
	line.append(last + (last - line[line.size() - 2]).normalized() * 500.0)
	for i in line.size() - 1:
		for s in corners.size():
			var a := corners[s]
			var b := corners[(s + 1) % corners.size()]
			var hit: Variant = Geometry2D.segment_intersects_segment(line[i], line[i + 1], a, b)
			if hit != null:
				return {"side": s, "at": a.distance_to(hit as Vector2)}
	return {}
