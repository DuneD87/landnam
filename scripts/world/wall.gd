class_name Wall
extends Node3D

## Una muralla trazada (WallPlacer, B → Murallas; las medidas y lo que sale de ellas: WallDesign). No se
## ve por sí misma: es lo que ata sus piezas.
## - Su terreno son calzadas (Road con wall_id): la franja de cada lado y la explanada de cada torre. Se
##   abren a pico, con el replanteo de las calzadas (RoadGuide), y quedan pintadas de tierra pisada.
## - Sus obras (BlueprintSite): cada lienzo, cada torre (con su House, de forma torre) y el portón. Se les
##   aporta la piedra con E cuando se quiera, pero no se levantan (ni el jugador ni los colonos) hasta que
##   están hechos los tramos de terreno que pisan (waits_for_ground).
## - Las grids de los lienzos y del portón cuentan como apoyadas en el suelo, como las de una casa
##   (anchors: PlanetGrid.standing_columns); las de las torres ya lo hacen por su casa.
##
## Construyendo gratis (BuildingSystem.free_build) sale entera al trazarla: el terreno abierto y las obras
## levantadas. Se guarda como un objeto del planeta: su trazado, sus calzadas, las grids de sus obras y lo
## que espera cada una.
##
## Se reforma (apply_edit, desde el trazado: WallPlacer.begin_edit): se le ponen o quitan torres, portones
## y postigos. Lo que sobra se derriba al momento y lo que valía va a la mochila; lo nuevo sale como obras.
## Ver docs/walls.md.

const GROUP := &"wall"
const SCENE := "res://scenes/world/wall.tscn"

## Las grids de las obras de las murallas (grid_id → Wall) y las que cuentan como apoyadas.
static var _by_grid := {}
static var _anchored := {}

## Las medidas (WallDesign) y el trazado (marco del terreno).
var design := {}
var vertices := PackedVector3Array()
var closed := false
## Las calzadas de su terreno (entity_id): la franja de cada lado y la explanada de cada punto ("" sin torre).
var side_roads: Array = []
var pad_roads: Array = []
## Las obras: {"kind": "run", "gate" o "tower", "grid": su grid_id, "deps": [[entity_id de la calzada,
## tramo], ...], "ready": si ya está hecho lo que pisa}.
var parts: Array = []

var entity_id := ""
var save_category := "planet"
var discard_on_load := true

## El trazado, para reformarla: lo medido bajo cada lado (Road.sample; en un recinto, también el que
## vuelve al primer punto), si lleva torre cada punto, el portón de cada lado (lado → m desde su
## principio, o {"at", "width", "height"} con sus medidas: WallDesign.gate_design), los postigos (lado →
## [m]) y si el parapeto va al otro lado. Las murallas de antes no lo
## guardaban: se saca de lo que hay la primera vez que se reforman (_recover_trace).
var edges: Array[Dictionary] = []
var towers := PackedByteArray()
var gates := {}
var posterns := {}
var flip := false

## Las calzadas ya encontradas (entity_id → Road).
var _roads := {}

## Lo que se aparta del perfil de antes un tramo de franja que se rehace sin cambiarlo (m), y lo que se
## aparta un tramo de la obra de al lado para que no la estorbe al abrirlo (m, PlayerFarming.CLEAR_RADIUS
## y algo más).
const SAME_PROFILE := 0.05
const STRIP_CLEAR := 0.8


## Una muralla nueva en [planet] (el nodo del planeta, con voxel_terrain) con lo que sale de
## WallDesign.plan(..., full = true) en [layout]: sus calzadas, sus obras y, con las torres, sus casas.
## [trace]: lo que se le dio a plan, para reformarla ({"edges", "towers", "gates", "posterns", "flip"}).
static func create(planet: Node3D, layout: Dictionary, points: PackedVector3Array, is_closed: bool,
		trace: Dictionary = {}) -> Wall:
	var wall := (load(SCENE) as PackedScene).instantiate() as Wall
	wall.design = layout.design
	wall.vertices = points
	wall.closed = is_closed
	for edge: Dictionary in trace.get("edges", []):
		wall.edges.append(edge)
	wall.towers = (trace.get("towers", PackedByteArray()) as PackedByteArray).duplicate()
	wall.gates = (trace.get("gates", {}) as Dictionary).duplicate(true)
	wall.posterns = (trace.get("posterns", {}) as Dictionary).duplicate(true)
	wall.flip = bool(trace.get("flip", false))
	planet.add_child(wall)
	wall._build(planet, layout)
	return wall


func _build(planet: Node3D, layout: Dictionary) -> void:
	var terrain := voxel_terrain()
	if terrain == null:
		return
	var width := WallDesign.strip_width(design)
	for side: Dictionary in layout.sides:
		var road := Road.create(planet, side.road, width)
		road.wall_id = entity_id
		side_roads.append(road.entity_id)
		_roads[road.entity_id] = road
	for tower: Dictionary in layout.towers:
		if tower.is_empty():
			pad_roads.append("")
			continue
		var pad := Road.create(planet, tower.pad, float(tower.pad_width))
		pad.wall_id = entity_id
		pad_roads.append(pad.entity_id)
		_roads[pad.entity_id] = pad
	if BuildingSystem.free_build:
		for id: String in side_roads + pad_roads:
			if _roads.has(id):
				(_roads[id] as Road).complete_all()
	for part: Dictionary in layout.parts:
		_add_part(planet, terrain, part)
	_register()


## Pone la obra de [part] (una de las de WallDesign.plan con full) y la apunta en parts; con las torres,
## también su casa.
func _add_part(planet: Node3D, terrain: VoxelLodTerrain, part: Dictionary) -> void:
	var placement := terrain.global_transform * (part.placement as Transform3D)
	var title := part_name(str(part.kind))
	var grid_id := ""
	if BuildingSystem.free_build:
		var grids := GridBlueprint.instantiate(part.data, planet, placement.origin, placement.basis, true, title)
		if not grids.is_empty():
			grid_id = (grids[0] as GridBase).grid_id
	else:
		grid_id = BlueprintSite.create(part.data, planet, placement, title, true).get_grid_id()
	if str(part.kind) == "tower":
		House.create(planet, placement, part.design, grid_id)
	var entry := {"kind": str(part.kind), "grid": grid_id, "deps": _deps(part.deps),
		"ready": BuildingSystem.free_build}
	if part.has("side"):
		entry.side = int(part.side)
	if part.has("vertex"):
		entry.vertex = int(part.vertex)
	if part.has("span"):
		entry.span = [float(part.span.x), float(part.span.y)]
	parts.append(entry)


## Lo que espera una obra ([raw], como en WallDesign.plan: ["side", lado, tramo] o ["pad", punto]), con
## las calzadas de la muralla: [[entity_id, tramo], ...].
func _deps(raw: Array) -> Array:
	var out: Array = []
	for dep: Array in raw:
		if str(dep[0]) == "side":
			if int(dep[1]) < side_roads.size():
				out.append([side_roads[int(dep[1])], int(dep[2])])
		elif int(dep[1]) < pad_roads.size() and str(pad_roads[int(dep[1])]) != "":
			out.append([pad_roads[int(dep[1])], 0])
	return out


## El nombre de la obra de una pieza [kind].
static func part_name(kind: String) -> String:
	match kind:
		"tower":
			return TranslationServer.translate("WALL_SITE_TOWER")
		"gate":
			return TranslationServer.translate("WALL_SITE_GATE")
	return TranslationServer.translate("WALL_SITE_RUN")


func _ready() -> void:
	add_to_group(GROUP)
	add_to_group(GameManager.SAVEABLE_GROUP)
	if entity_id == "":
		entity_id = "wall_%d_%d" % [Time.get_unix_time_from_system(), randi()]
	set_process(false)


func _enter_tree() -> void:
	_register()


func _exit_tree() -> void:
	_unregister()


func _unregister() -> void:
	for part: Dictionary in parts:
		var id := str(part.grid)
		if _by_grid.get(id) == self:
			_by_grid.erase(id)
			_anchored.erase(id)


func _register() -> void:
	if not is_inside_tree():
		return
	for part: Dictionary in parts:
		var id := str(part.grid)
		if id == "":
			continue
		_by_grid[id] = self
		if str(part.kind) != "tower":
			_anchored[id] = true


## El terreno de vóxeles del planeta en que está.
func voxel_terrain() -> VoxelLodTerrain:
	var planet := get_parent()
	return planet.get("voxel_terrain") as VoxelLodTerrain if planet != null else null


# --- Lo que se pregunta desde fuera ----------------------------------------------------------------

## Si la grid [id] es la de un lienzo o un portón: cuenta como apoyada en el suelo.
static func anchors(id: String) -> bool:
	return _anchored.has(id) and is_instance_valid(_by_grid.get(id))


## Si la obra de la grid [id] es de una muralla y aún no está hecho el terreno que pisa: no se levanta.
static func waits_for_ground(id: String) -> bool:
	var wall: Variant = _by_grid.get(id)
	if wall == null or not is_instance_valid(wall):
		return false
	return not (wall as Wall)._part_ready(id)


## La muralla de la que es obra la grid [id], o null.
static func of_grid(id: String) -> Wall:
	var wall: Variant = _by_grid.get(id)
	return wall as Wall if wall != null and is_instance_valid(wall) else null


## La muralla de [id] (su entity_id), o null.
static func of(tree: SceneTree, id: String) -> Wall:
	if id == "":
		return null
	for node in tree.get_nodes_in_group(GROUP):
		var wall := node as Wall
		if wall != null and wall.entity_id == id and not wall.is_queued_for_deletion():
			return wall
	return null


## La muralla cuyo terreno (franja o explanada) cae en [point] (mundo), o null.
static func at(tree: SceneTree, point: Vector3) -> Wall:
	var spot := Road.aimed(tree, point)
	if spot.is_empty():
		return null
	return of(tree, (spot[0] as Road).wall_id)


## Lo del terreno de toda la muralla: [tramos hechos, tramos, golpes de pico que faltan].
func ground_totals() -> Array[int]:
	var done := 0
	var total := 0
	var left := 0
	for id: String in side_roads + pad_roads:
		var road := _road(id)
		if road == null:
			continue
		done += road.finished_pieces()
		total += road.pieces()
		left += road.hits_left()
	return [done, total, left]


## Las obras que ya se pueden levantar y las que hay.
func ready_parts() -> Array[int]:
	var count := 0
	for part: Dictionary in parts:
		if _part_ready(str(part.grid)):
			count += 1
	return [count, parts.size()]


## Los tramos de terreno sin abrir que pisa la obra de la grid [id]: [[Road, tramo], ...] ([] si no es
## de una muralla o ya puede levantarse).
static func pending_ground(id: String) -> Array:
	var wall: Variant = _by_grid.get(id)
	if wall == null or not is_instance_valid(wall):
		return []
	var out: Array = []
	for part: Dictionary in (wall as Wall).parts:
		if str(part.grid) != id or bool(part.ready):
			continue
		for dep: Array in part.deps:
			var road := (wall as Wall)._road(str(dep[0]))
			var k := int(dep[1])
			if road != null and k < road.pieces() and road.progress[k] < 1.0:
				out.append([road, k])
	return out


## Si el tramo [k] de la calzada [road] lo espera alguna obra de su muralla (para abrirlo antes).
static func awaited(tree: SceneTree, road: Road, k: int) -> bool:
	var wall := of(tree, road.wall_id)
	if wall == null:
		return false
	for part: Dictionary in wall.parts:
		if bool(part.ready):
			continue
		for dep: Array in part.deps:
			if str(dep[0]) == road.entity_id and int(dep[1]) == k:
				return true
	return false


func _part_ready(id: String) -> bool:
	for part: Dictionary in parts:
		if str(part.grid) != id:
			continue
		if bool(part.ready):
			return true
		for dep: Array in part.deps:
			var road := _road(str(dep[0]))
			var k := int(dep[1])
			# Una calzada que ya no está (o un tramo que no tiene) no espera nada.
			if road != null and k < road.pieces() and road.progress[k] < 1.0:
				return false
		part.ready = true
		return true
	return true


func _road(id: String) -> Road:
	if id == "":
		return null
	var cached: Variant = _roads.get(id)
	if cached != null and is_instance_valid(cached) and not (cached as Road).is_queued_for_deletion():
		return cached
	_roads.erase(id)
	for node in get_tree().get_nodes_in_group(Road.GROUP):
		var road := node as Road
		if road != null and road.entity_id == id and not road.is_queued_for_deletion():
			_roads[id] = road
			return road
	return null


## Quita la muralla trazada: su terreno (lo cavado se queda como está) y las obras sin acabar (lo que se
## les había aportado, de vuelta: lo devuelve). Lo ya levantado se queda en pie, como cualquier
## construcción.
func dismantle() -> Dictionary:
	var back := {}
	for id: String in side_roads + pad_roads:
		var road := _road(id)
		if road != null:
			road.queue_free()
	for part: Dictionary in parts:
		var id := str(part.grid)
		for node in get_tree().get_nodes_in_group(BlueprintSite.GROUP):
			var site := node as BlueprintSite
			if site != null and not site.is_queued_for_deletion() and site.raises(id):
				var deposited := site.take_deposited()
				for item: StringName in deposited:
					BuildCost.add(back, item, int(deposited[item]))
				site.remove()
	queue_free()
	return back


# --- Reformarla -----------------------------------------------------------------------------------

## El trazado, para seguir con él en WallPlacer.begin_edit: {"edges", "towers", "gates", "posterns",
## "flip"} (copias).
func trace() -> Dictionary:
	_recover_trace()
	return {"edges": edges.duplicate(), "towers": towers.duplicate(), "gates": gates.duplicate(true),
		"posterns": posterns.duplicate(true), "flip": flip}


## Por qué no se puede reformar como dice [layout] (WallDesign.plan con el trazado nuevo), o
## WallDesign.Problem.NONE: lo de sus lados, y lo de las torres nuevas (las que ya están no se miran: su
## explanada ya está abierta o puede estar lejos, sin cargar).
func edit_problem(layout: Dictionary) -> int:
	for side: Dictionary in layout.get("sides", []):
		if int(side.problem) != WallDesign.Problem.NONE:
			return int(side.problem)
	var list: Array = layout.get("towers", [])
	for i in list.size():
		var tower: Dictionary = list[i]
		var had := i < towers.size() and towers[i] == 1
		if not had and not tower.is_empty() and int(tower.problem) != WallDesign.Problem.NONE:
			return int(tower.problem)
	return WallDesign.Problem.NONE


## Reforma la muralla con las torres [new_towers], los portones [new_gates] y los postigos [new_posterns]
## (como en el trazado; los puntos y las medidas se quedan). [sea_radius]: el del mar en el marco del
## terreno. Devuelve {"problem" (WallDesign.Problem; con uno, no cambia nada), "layout" (el plan nuevo),
## "refund" (lo que vale lo derribado, para la mochila), "works" (obras nuevas)}.
## - Lo que sobra se derriba al momento: las torres y los portones quitados, enteros (y lo aportado a sus
##   obras); de los lienzos, los bloques que ya no van.
## - Torres y portones nuevos: obras como al trazarla, con su explanada nueva las torres.
## - Lo que les falta a los lienzos: una reparación (RepairSite) en su misma grid. No se parten: el hueco del
##   portón se abre en la grid de siempre, y al quitarlo, la grid de cada lado rellena su mitad.
## - La franja de un lado cuyo portón cambia se rehace (_reshape_strip): los tramos cuyo perfil cambia se
##   vuelven a abrir a pico y las columnas que los pisan se derriban y se levantan otra vez con ellos.
func apply_edit(new_towers: PackedByteArray, new_gates: Dictionary, new_posterns: Dictionary,
		sea_radius := 0.0) -> Dictionary:
	var terrain := voxel_terrain()
	var planet := get_parent() as Node3D
	if terrain == null or planet == null:
		return {"problem": WallDesign.Problem.NOT_GROUND, "layout": {}}
	_recover_trace()
	var before := WallDesign.plan(terrain, vertices, edges, closed, towers, gates, flip, design, sea_radius,
		false, posterns)
	var after := WallDesign.plan(terrain, vertices, edges, closed, new_towers, new_gates, flip, design,
		sea_radius, true, new_posterns)
	var problem := edit_problem(after)
	if problem != WallDesign.Problem.NONE:
		return {"problem": problem, "layout": after}
	var free := BuildingSystem.free_build
	var refund := {}
	var works := 0
	var n := vertices.size()
	var d: Dictionary = after.design
	_unregister()

	# La franja de los lados cuyo portón cambia.
	var reopened: Array = []
	for s in edges.size():
		var road := _road(str(side_roads[s])) if s < side_roads.size() else null
		if road == null or _same_gate(gates, new_gates, s):
			reopened.append([])
			continue
		var keep: Array[Vector2] = []
		var reach := WallDesign.pad_radius(d)
		var lh: float = after.sides[s].length
		if _tower_stays(s, new_towers):
			keep.append(Vector2(-INF, reach))
		if _tower_stays((s + 1) % n, new_towers):
			keep.append(Vector2(lh - reach, INF))
		reopened.append(_reshape_strip(road, after.sides[s], keep, sea_radius))
		if free:
			road.complete_all()

	# Las torres: las quitadas se derriban con su explanada; las nuevas, su explanada (su obra, luego).
	for i in n:
		var had := i < towers.size() and towers[i] == 1
		var has := i < new_towers.size() and new_towers[i] == 1
		if had and not has:
			for part: Dictionary in parts.duplicate():
				if str(part.kind) == "tower" and int(part.get("vertex", -1)) == i:
					_demolish(part, refund)
			var pad := _road(str(pad_roads[i])) if i < pad_roads.size() else null
			if pad != null:
				pad.queue_free()
			if i < pad_roads.size():
				pad_roads[i] = ""
		elif has and not had:
			var tower: Dictionary = after.towers[i]
			var pad := Road.create(planet, tower.pad, float(tower.pad_width))
			pad.wall_id = entity_id
			while pad_roads.size() <= i:
				pad_roads.append("")
			pad_roads[i] = pad.entity_id
			_roads[pad.entity_id] = pad
			if free:
				pad.complete_all()
	# Los portones que cambian: el de antes, fuera.
	for s in edges.size():
		if _same_gate(gates, new_gates, s):
			continue
		for part: Dictionary in parts.duplicate():
			if str(part.kind) == "gate" and int(part.get("side", -1)) == s:
				_demolish(part, refund)

	# Los lienzos, antes que las obras nuevas: lo que les sobra deja sitio a las torres y los portones.
	var to_terrain := terrain.global_transform.affine_inverse()
	for s in edges.size():
		works += _rework_side(s, before, after, reopened[s], refund, planet, terrain, to_terrain)

	# Las torres y los portones nuevos.
	for part: Dictionary in after.parts:
		var kind := str(part.kind)
		if kind == "tower" and not (int(part.vertex) < towers.size() and towers[int(part.vertex)] == 1) \
				or kind == "gate" and not _same_gate(gates, new_gates, int(part.side)):
			_add_part(planet, terrain, part)
			works += 1

	towers = new_towers.duplicate()
	gates = new_gates.duplicate(true)
	posterns = new_posterns.duplicate(true)
	_register()
	print("[Wall] Reformada: %d obras nuevas, devuelve %s" % [works, BuildCost.describe(refund)])
	return {"problem": WallDesign.Problem.NONE, "layout": after, "refund": refund, "works": works}


static func _same_gate(old: Dictionary, now: Dictionary, s: int) -> bool:
	return WallDesign.same_gate(old.get(s), now.get(s))


## Si la torre del punto [i] estaba y sigue con [new_towers].
func _tower_stays(i: int, new_towers: PackedByteArray) -> bool:
	return i < towers.size() and towers[i] == 1 and i < new_towers.size() and new_towers[i] == 1


## Rehace la franja [road] de un lado con su perfil nuevo [side] (de WallDesign.plan). Un tramo que ya
## estaba igual guarda lo hecho; uno cuyo perfil cambia se abre otra vez, y su trabajo se cuenta contra el
## suelo que hay ahora (lo abierto, el perfil de antes). En [keep] (m a lo largo del lado: bajo una torre
## que se queda, que lo estorba) no se vuelve a abrir nada. Devuelve lo que se abre otra vez: [Vector2(desde,
## hasta) m a lo largo del lado].
func _reshape_strip(road: Road, side: Dictionary, keep: Array[Vector2], sea_radius: float) -> Array:
	var line: PackedVector3Array = side.line
	var at: PackedFloat32Array = side.s
	var center: PackedFloat32Array = (side.center as PackedFloat32Array).duplicate()
	var beside: PackedVector2Array = (side.sides as PackedVector2Array).duplicate()
	var heights := PackedFloat32Array()
	var was: Array[Vector2] = []
	for j in line.size():
		heights.append(float(side.radius[j]) - line[j].length())
		var old := _profile_on(road, line[j])
		was.append(old)
		var ground := line[j].length() + center[j]
		var shift := lerpf(ground, old.x, clampf(old.y, 0.0, 1.0)) - ground
		center[j] += shift
		beside[j] += Vector2(shift, shift)
	var layout := Road.layout(line, center, beside, side.missing, heights, road.width, sea_radius)
	var work: PackedFloat32Array = layout.work
	var cut: PackedFloat32Array = layout.cut
	var progress := PackedFloat32Array()
	progress.resize(work.size())
	var nodes: PackedVector3Array = layout.nodes
	var reopened: Array = []
	for k in work.size():
		var same := -1
		for m in road.pieces():
			if road.nodes[m].distance_to(nodes[k]) < 0.02 and road.nodes[m + 1].distance_to(nodes[k + 1]) < 0.02:
				same = m
				break
		if same >= 0:
			work[k] = road.work[same]
			cut[k] = road.cut[same]
			progress[k] = road.progress[same]
			continue
		var kept := absf(nodes[k].length() - was[k].x) < SAME_PROFILE \
			and absf(nodes[k + 1].length() - was[k + 1].x) < SAME_PROFILE
		for zone in keep:
			if at[k] >= zone.x and at[k + 1] <= zone.y:
				kept = true
		if kept:
			progress[k] = minf(was[k].y, was[k + 1].y)
		else:
			reopened.append(Vector2(at[k], at[k + 1]))
	road.reshape(nodes, work, cut, progress)
	return reopened


## La altura (radio) del perfil de [road] sobre [p] (marco del terreno) y lo hecho del tramo en que cae:
## Vector2(radio, hecho).
## Se mide en horizontal (según la vertical de [p]): en una cuesta, el punto del tramo más cerca en el
## espacio cae corrido a lo largo.
static func _profile_on(road: Road, p: Vector3) -> Vector2:
	var best := Vector2(p.length(), 0.0)
	var best_d := INF
	var up := p.normalized()
	for k in road.pieces():
		var a := road.nodes[k]
		var b := road.nodes[k + 1]
		var run := (b - a) - up * (b - a).dot(up)
		var to_p := (p - a) - up * (p - a).dot(up)
		var t := clampf(to_p.dot(run) / maxf(run.length_squared(), 0.000001), 0.0, 1.0)
		var off := (p - a.lerp(b, t))
		var dist := (off - up * off.dot(up)).length()
		if dist < best_d - 0.0001:
			best_d = dist
			best = Vector2(lerpf(a.length(), b.length(), t), road.progress[k])
	return best


## Derriba la obra [part] entera, con todas sus grids, y la quita de parts: lo que vale lo que tiene en pie
## (con la vida de cada bloque, como el martillo) y lo aportado a su obra, a [refund]. Con su casa, si es
## una torre.
func _demolish(part: Dictionary, refund: Dictionary) -> void:
	parts.erase(part)
	var id := str(part.grid)
	var group := GridManager.get_grid_group(id) if id != "" else []
	for site: BlueprintSite in RepairSite.sites_on(get_tree(), group):
		_take_deposit(site, refund)
	if not group.is_empty():
		if not BuildingSystem.free_build:
			var worth := BuildCost.of_grids(group, true)
			for item: StringName in worth:
				BuildCost.add(refund, item, int(worth[item]))
		GridManager.remove_grid_group(id)
	for node in get_tree().get_nodes_in_group(House.GROUP):
		var house := node as House
		if house != null and house.grid_id == id:
			house.queue_free()


func _take_deposit(site: BlueprintSite, refund: Dictionary) -> void:
	var deposited := site.take_deposited()
	if not BuildingSystem.free_build:
		for item: StringName in deposited:
			BuildCost.add(refund, item, int(deposited[item]))
	site.remove()


## Los lienzos del lado [s] con el plan de antes [before] y el nuevo [after]: lo de cada uno, en su propia
## grid. Cada grid se queda con lo que cae hacia ella (la mitad de lo que hay hasta la de al lado). Sin
## ningún lienzo puesto en el lado, los del plan nuevo salen como obras nuevas. Devuelve las obras nuevas.
func _rework_side(s: int, before: Dictionary, after: Dictionary, reopened: Array, refund: Dictionary,
		planet: Node3D, terrain: VoxelLodTerrain, to_terrain: Transform3D) -> int:
	var side: Dictionary = after.sides[s]
	var frames: Array = []
	for part: Dictionary in parts.duplicate():
		if str(part.kind) != "run" or int(part.get("side", -1)) != s:
			continue
		var grid := GridManager.get_grid(str(part.grid))
		if grid == null:
			parts.erase(part)
			continue
		var frame := to_terrain * grid.get_grid_world_transform()
		var span := _part_span(part, side, frame, grid)
		if span.x > span.y:
			# Ni bloques ni obra: no queda nada de él.
			GridManager.remove_grid(grid.grid_id)
			parts.erase(part)
			continue
		frames.append({"part": part, "grid": grid, "frame": frame, "span": span})
	var works := 0
	if frames.is_empty():
		for part: Dictionary in after.parts:
			if str(part.kind) == "run" and int(part.side) == s:
				_add_part(planet, terrain, part)
				works += 1
		return works
	frames.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.span.x < b.span.x)
	for f in frames.size():
		var lo := -INF if f == 0 else ((frames[f - 1].span as Vector2).y + (frames[f].span as Vector2).x) * 0.5
		var hi := INF if f == frames.size() - 1 else ((frames[f].span as Vector2).y + (frames[f + 1].span as Vector2).x) * 0.5
		works += _rework_run(frames[f], Vector2(lo, hi), s, before, after, reopened, refund)
	return works


## Lo que abarca a lo largo de [side] (m) el lienzo [part] puesto en [grid] con el marco [frame]: lo apuntado
## al ponerlo o, en una muralla de antes, lo de sus bloques (o lo de su obra, si aún no hay ninguno).
## Vector2(INF, -INF) si no hay nada.
func _part_span(part: Dictionary, side: Dictionary, frame: Transform3D, grid: GridBase) -> Vector2:
	var span: Array = part.get("span", [])
	if span.size() == 2:
		return Vector2(float(span[0]), float(span[1]))
	var lo := 1 << 30
	var hi := -(1 << 30)
	for cell: Vector3i in grid.get_all_blocks():
		lo = mini(lo, cell.x)
		hi = maxi(hi, cell.x + 1)
	if lo > hi:
		for site: BlueprintSite in RepairSite.sites_on(get_tree(), [grid], false):
			lo = mini(lo, floori(site._box.position.x))
			hi = maxi(hi, ceili(site._box.end.x))
	if lo > hi:
		return Vector2(INF, -INF)
	var at := WallDesign.frame_s(side, frame)
	var e0 := at.x + at.y * lo
	var e1 := at.x + at.y * hi
	part.span = [minf(e0, e1), maxf(e0, e1)]
	return Vector2(minf(e0, e1), maxf(e0, e1))


## Un lienzo puesto ([entry]: {"part", "grid", "frame", "span"}) con lo que le toca del lado [s] ([own], m a
## lo largo del lado): lo que pedía el plan de antes y lo que pide el nuevo, en su propia grid.
## - Se derriba lo que el plan ya no quiere (o quiere distinto) y las columnas enteras que pisan la franja
##   que se vuelve a abrir ([reopened]).
## - Lo que falta va en una reparación (RepairSite) en la grid; su obra de antes, si seguía, se quita (lo
##   aportado, a [refund]) y la nueva pide todo lo que le falta al lienzo.
## Devuelve 1 si sale obra nueva.
func _rework_run(entry: Dictionary, own: Vector2, s: int, before: Dictionary, after: Dictionary,
		reopened: Array, refund: Dictionary) -> int:
	var part: Dictionary = entry.part
	var grid: GridBase = entry.grid
	var frame: Transform3D = entry.frame
	var d: Dictionary = after.design
	var was := WallDesign.frame_cells(d, before.sides[s], before.runs[s], frame, own)
	var now := WallDesign.frame_cells(d, after.sides[s], after.runs[s], frame, own)
	# Las columnas que pisan lo que se vuelve a abrir, enteras.
	var redo := {}
	for spans: Dictionary in [was.spans, now.spans]:
		for x: int in spans:
			var span: Vector2 = spans[x]
			for open: Vector2 in reopened:
				if span.y > open.x - STRIP_CLEAR and span.x < open.y + STRIP_CLEAR:
					redo[x] = true
	var changed: bool = not redo.is_empty() or (was.props as Dictionary).size() != (now.props as Dictionary).size()
	if not changed:
		for cell: Vector3i in now.blocks:
			if not _same_block(now.blocks[cell], was.blocks.get(cell)):
				changed = true
				break
	if not changed:
		for cell: Vector3i in was.blocks:
			if not now.blocks.has(cell):
				changed = true
				break
	if not changed:
		for key: String in now.props:
			if not was.props.has(key):
				changed = true
				break
	if not changed:
		return 0
	var whole := false
	for site: BlueprintSite in RepairSite.sites_on(get_tree(), [grid], false):
		_take_deposit(site, refund)
		whole = true
	# Lo que sobra, fuera.
	grid.begin_bulk_edit()
	var blocks := grid.get_all_blocks()
	for cell: Vector3i in blocks.keys():
		var want: Variant = now.blocks.get(cell)
		var drop := redo.has(cell.x)
		if not drop and not _same_block(want, was.blocks.get(cell)):
			drop = not _same_block(want, blocks[cell])
		if drop:
			_take_block(grid, cell, refund)
	var present := grid.get_all_props()
	for key: String in was.props:
		if not now.props.has(key) and present.has(key):
			var info := grid.remove_prop(key)
			if not info.is_empty() and not BuildingSystem.free_build:
				var price := BuildCost.prop_cost(info)
				for item: StringName in price:
					BuildCost.add(refund, item, int(price[item]))
	grid.end_bulk_edit()
	# Lo que falta.
	var put := {}
	var low := Vector3.INF
	var high := -Vector3.INF
	var from := INF
	var to := -INF
	for cell: Vector3i in now.blocks:
		if grid.has_block(cell):
			continue
		if not (whole or redo.has(cell.x) or not _same_block(now.blocks[cell], was.blocks.get(cell))):
			continue
		put[HouseDesign._key(cell)] = now.blocks[cell]
		low = low.min(Vector3(cell))
		high = high.max(Vector3(cell + Vector3i.ONE))
		var span: Vector2 = now.spans.get(cell.x, Vector2(INF, -INF))
		from = minf(from, span.x)
		to = maxf(to, span.y)
	var props: Array = []
	for key: String in now.props:
		var prop: Dictionary = now.props[key]
		var cell := GridBase._array_to_vec3i(prop.cell)
		if grid.has_prop(cell, GridBase._array_to_vec3i(prop.face)):
			continue
		props.append(prop)
		low = low.min(Vector3(cell))
		high = high.max(Vector3(cell + Vector3i.ONE))
		var span: Vector2 = now.spans.get(cell.x + 1, now.spans.get(cell.x, Vector2(INF, -INF)))
		from = minf(from, span.x)
		to = maxf(to, span.y)
	var reach := Vector2(INF, -INF)
	for x: int in now.spans:
		reach = Vector2(minf(reach.x, now.spans[x].x), maxf(reach.y, now.spans[x].y))
	if reach.x <= reach.y:
		part.span = [reach.x, reach.y]
	if put.is_empty() and props.is_empty():
		if grid.get_block_count() == 0 and grid.get_all_props().is_empty():
			GridManager.remove_grid(grid.grid_id)
			parts.erase(part)
		return 0
	var plan := {
		"plan": {"version": GridBlueprint.FORMAT_VERSION, "dynamic": false,
			"bounds_min": GridBase._vec3_to_array(low * WallDesign.CELL),
			"bounds_max": GridBase._vec3_to_array(high * WallDesign.CELL),
			"grids": [{"cell_size": WallDesign.CELL, "blocks": put, "props": props, "materials": {}}]},
		"grids": [grid],
	}
	var site := RepairSite.create_on(plan, [grid], part_name("run"))
	if BuildingSystem.free_build:
		while not site.is_complete():
			if int(site.work()["placed"]) == 0:
				break
	part.deps = _deps(WallDesign.ground_deps(d, after.sides[s], s, from, to, after.towers, vertices.size()))
	part.ready = BuildingSystem.free_build
	return 1


## Si dos bloques (como en un blueprint o como en una grid; null, sin bloque) son el mismo.
static func _same_block(a: Variant, b: Variant) -> bool:
	if a == null or b == null:
		return a == null and b == null
	var x: Dictionary = a
	var y: Dictionary = b
	if int(x.get("block_id", -1)) != int(y.get("block_id", -1)) \
			or str(x.get("material_id", "")) != str(y.get("material_id", "")):
		return false
	return _basis_of(x).is_equal_approx(_basis_of(y))


static func _basis_of(info: Dictionary) -> Basis:
	var value: Variant = info.get("rotation_basis", Basis.IDENTITY)
	return value if value is Basis else GridBase._array_to_basis(value)


## Quita el bloque [cell] de [grid] y apunta en [refund] lo que devuelve, como el martillo: la parte de su
## coste que le queda de vida y los colocables que llevaba.
func _take_block(grid: GridBase, cell: Vector3i, refund: Dictionary) -> void:
	var info := grid.remove_block(cell)
	if info.is_empty() or BuildingSystem.free_build:
		return
	for prop: Dictionary in info.get("detached_prop_data", []):
		var price := BuildCost.prop_cost(prop)
		for item: StringName in price:
			BuildCost.add(refund, item, int(price[item]))
	var mat := BlockDatabase.get_material_by_id(str(info.get("material_id", "")))
	if mat == null or mat.item == null:
		return
	var cost := mat.get_cost_for_size(grid.cell_size)
	BuildCost.add(refund, mat.item.id, mini(cost, ceili(cost * clampf(float(info.get("hp", 1.0)), 0.0, 1.0))))


## Una muralla de antes no guardaba su trazado: se saca de lo que hay. Lo medido de cada lado es el perfil
## de su franja (marcado "profile": no se vuelve a suavizar, y así el plan da lo mismo que se trazó), las
## torres son los puntos con explanada, y cada obra dice de qué lado o de qué punto es por dónde cae; el
## portón, dónde está, y el parapeto, hacia dónde mira un lienzo.
func _recover_trace() -> void:
	if not edges.is_empty() or vertices.size() < 2:
		return
	var n := vertices.size()
	var count := n if closed else n - 1
	var terrain := voxel_terrain()
	var width := WallDesign.strip_width(design)
	towers = PackedByteArray()
	for i in n:
		towers.append(1 if i < pad_roads.size() and str(pad_roads[i]) != "" else 0)
	var geometry: Array = []
	for s in count:
		var a := vertices[s]
		var b := vertices[(s + 1) % n]
		var up := ((a + b) * 0.5).normalized()
		geometry.append({"a": a, "b": b, "length": WallDesign._flat(b - a, up).length()})
		var road := _road(str(side_roads[s])) if s < side_roads.size() else null
		if road == null or road.pieces() == 0:
			edges.append(Road.sample(terrain, a, b, width))
			continue
		var steps := maxi(1, ceili(a.distance_to(b) / Road.PIECE))
		var edge := {"line": PackedVector3Array(), "along": (b - a).normalized(), "center": PackedFloat32Array(),
			"sides": PackedVector2Array(), "missing": PackedByteArray(), "profile": true}
		for j in steps + 1:
			var p := a.lerp(b, float(j) / steps)
			var h := _profile_on(road, p).x - p.length()
			edge.line.append(p)
			edge.center.append(h)
			edge.sides.append(Vector2(h, h))
			edge.missing.append(0)
		edges.append(edge)
	var corners: Array[int] = []
	for i in n:
		if towers[i] == 1:
			corners.append(i)
	var next := 0
	var to_terrain := terrain.global_transform.affine_inverse() if terrain != null else Transform3D()
	gates = {}
	flip = false
	var inward := WallDesign._inward(vertices, count, closed, false)
	for part: Dictionary in parts:
		if str(part.kind) == "tower":
			if not part.has("vertex") and next < corners.size():
				part.vertex = corners[next]
			next += 1
			continue
		var grid := GridManager.get_grid(str(part.grid))
		if grid == null:
			continue
		var frame := to_terrain * grid.get_grid_world_transform()
		var box := _cells_box(grid)
		var middle := frame * box.get_center()
		var best := 0
		var best_d := INF
		for s in count:
			var on := Geometry3D.get_closest_point_to_segment(middle, geometry[s].a, geometry[s].b)
			var off := middle - on
			var up := on.normalized()
			var dist := (off - up * off.dot(up)).length()
			if dist < best_d:
				best_d = dist
				best = s
		if not part.has("side"):
			part.side = best
		var s: int = part.side
		if str(part.kind) == "gate":
			var at := WallDesign.frame_s(geometry[s], frame)
			gates[s] = at.x + at.y * WallDesign.gate_length(design) * 0.5
		elif not closed and frame.basis.z.dot(inward[s]) < 0.0:
			flip = true
	print("[Wall] Trazado recuperado de lo puesto: %d lados, %d torres, %d portones%s" % [count, corners.size(),
		gates.size(), ", parapeto al otro lado" if flip else ""])


## La caja de las celdas de [grid] (en su marco, m), o la de su obra si aún no tiene bloques.
func _cells_box(grid: GridBase) -> AABB:
	var low := Vector3.INF
	var high := -Vector3.INF
	for cell: Vector3i in grid.get_all_blocks():
		low = low.min(Vector3(cell))
		high = high.max(Vector3(cell + Vector3i.ONE))
	if low.x <= high.x:
		return AABB(low * grid.cell_size, (high - low) * grid.cell_size)
	for site: BlueprintSite in RepairSite.sites_on(get_tree(), [grid], false):
		return site._box
	return AABB()


# --- Guardado --------------------------------------------------------------------------------------

func get_save_data() -> Dictionary:
	var points: Array = []
	for p in vertices:
		points.append_array([p.x, p.y, p.z])
	var out := {"design": design, "vertices": points, "closed": closed, "side_roads": side_roads,
		"pad_roads": pad_roads, "parts": parts}
	if not edges.is_empty():
		var measured: Array = []
		for edge: Dictionary in edges:
			measured.append(_edge_to_save(edge))
		var gate_list: Array = []
		for s: int in gates:
			var gate: Variant = gates[s]
			if gate is Dictionary:
				gate_list.append([s, WallDesign.gate_at(gate), int(gate.width), int(gate.height)])
			else:
				gate_list.append([s, float(gate)])
		var postern_list: Array = []
		for s: int in posterns:
			postern_list.append([s, Array(posterns[s])])
		out.trace = {"edges": measured, "towers": Array(towers), "gates": gate_list, "posterns": postern_list,
			"flip": flip}
	return out


static func _edge_to_save(edge: Dictionary) -> Dictionary:
	var line: Array = []
	for p: Vector3 in edge.line:
		line.append_array([p.x, p.y, p.z])
	var sides: Array = []
	for v: Vector2 in edge.sides:
		sides.append_array([v.x, v.y])
	var out := {"line": line, "center": Array(edge.center), "sides": sides, "missing": Array(edge.missing)}
	if edge.get("profile", false):
		out.profile = true
	return out


static func _edge_from_save(data: Dictionary) -> Dictionary:
	var line := PackedVector3Array()
	var raw: Array = data.get("line", [])
	for i in range(0, raw.size() - 2, 3):
		line.append(Vector3(float(raw[i]), float(raw[i + 1]), float(raw[i + 2])))
	var sides := PackedVector2Array()
	raw = data.get("sides", [])
	for i in range(0, raw.size() - 1, 2):
		sides.append(Vector2(float(raw[i]), float(raw[i + 1])))
	var center := PackedFloat32Array(data.get("center", []))
	var missing := PackedByteArray()
	for value: Variant in data.get("missing", []):
		missing.append(int(value))
	var count := line.size()
	center.resize(count)
	sides.resize(count)
	missing.resize(count)
	var along := (line[count - 1] - line[0]).normalized() if count >= 2 else Vector3.ZERO
	return {"line": line, "along": along, "center": center, "sides": sides, "missing": missing,
		"profile": bool(data.get("profile", false))}


func restore_save_data(data: Dictionary) -> void:
	_exit_tree()
	design = WallDesign.normalize(data.get("design", {}))
	var points: Array = data.get("vertices", [])
	vertices = PackedVector3Array()
	for i in range(0, points.size() - 2, 3):
		vertices.append(Vector3(float(points[i]), float(points[i + 1]), float(points[i + 2])))
	closed = bool(data.get("closed", false))
	side_roads = (data.get("side_roads", []) as Array).duplicate()
	pad_roads = (data.get("pad_roads", []) as Array).duplicate()
	parts = []
	for part: Dictionary in data.get("parts", []):
		var deps: Array = []
		for dep: Array in part.get("deps", []):
			deps.append([str(dep[0]), int(dep[1])])
		var entry := {"kind": str(part.get("kind", "run")), "grid": str(part.get("grid", "")), "deps": deps,
			"ready": bool(part.get("ready", false))}
		if part.has("side"):
			entry.side = int(part.side)
		if part.has("vertex"):
			entry.vertex = int(part.vertex)
		var span: Array = part.get("span", [])
		if span.size() == 2:
			entry.span = [float(span[0]), float(span[1])]
		parts.append(entry)
	edges.clear()
	towers = PackedByteArray()
	gates = {}
	posterns = {}
	flip = false
	var trace: Dictionary = data.get("trace", {})
	if not trace.is_empty():
		for edge: Dictionary in trace.get("edges", []):
			edges.append(_edge_from_save(edge))
		for value: Variant in trace.get("towers", []):
			towers.append(int(value))
		for entry: Array in trace.get("gates", []):
			if entry.size() >= 4:
				gates[int(entry[0])] = {"at": float(entry[1]), "width": int(entry[2]), "height": int(entry[3])}
			else:
				gates[int(entry[0])] = float(entry[1])
		for entry: Array in trace.get("posterns", []):
			var marks: Array = []
			for value: Variant in entry[1]:
				marks.append(float(value))
			posterns[int(entry[0])] = marks
		flip = bool(trace.get("flip", false))
	_roads.clear()
	_register()
