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
## levantadas. Se guarda como un objeto del planeta: sus calzadas, las grids de sus obras y lo que espera
## cada una. Ver docs/walls.md.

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

## Las calzadas ya encontradas (entity_id → Road).
var _roads := {}


## Una muralla nueva en [planet] (el nodo del planeta, con voxel_terrain) con lo que sale de
## WallDesign.plan(..., full = true) en [layout]: sus calzadas, sus obras y, con las torres, sus casas.
static func create(planet: Node3D, layout: Dictionary, points: PackedVector3Array, is_closed: bool) -> Wall:
	var wall := (load(SCENE) as PackedScene).instantiate() as Wall
	wall.design = layout.design
	wall.vertices = points
	wall.closed = is_closed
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
		var deps: Array = []
		for dep: Array in part.deps:
			if str(dep[0]) == "side":
				deps.append([side_roads[int(dep[1])], int(dep[2])])
			elif str(pad_roads[int(dep[1])]) != "":
				deps.append([pad_roads[int(dep[1])], 0])
		parts.append({"kind": str(part.kind), "grid": grid_id, "deps": deps, "ready": BuildingSystem.free_build})
	_register()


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
			if site != null and not site.is_queued_for_deletion() and site.get_grid_id() == id:
				var deposited := site.take_deposited()
				for item: StringName in deposited:
					BuildCost.add(back, item, int(deposited[item]))
				site.remove()
	queue_free()
	return back


# --- Guardado --------------------------------------------------------------------------------------

func get_save_data() -> Dictionary:
	var points: Array = []
	for p in vertices:
		points.append_array([p.x, p.y, p.z])
	return {"design": design, "vertices": points, "closed": closed, "side_roads": side_roads,
		"pad_roads": pad_roads, "parts": parts}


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
		parts.append({"kind": str(part.get("kind", "run")), "grid": str(part.get("grid", "")), "deps": deps,
			"ready": bool(part.get("ready", false))})
	_roads.clear()
	_register()
