class_name Road
extends Node3D

## Una calzada del jugador: una polilínea trazada por puntos sobre el terreno (RoadPlacer, B →
## Calzadas), partida en tramos de unos PIECE m, que se abre a picazos. El perfil se saca al trazarla
## (plan): a lo largo sigue el suelo suavizado y, donde pasa de MAX_GRADE de pendiente, corta el bulto y
## rellena el hoyo; de lado queda llana. Cada golpe de pico en un tramo (ActionController.dig_ahead → work) acerca el suelo de ese
## tramo a su perfil: corta lo que sobra y rellena lo hundido, con talud a los lados, hasta quedar
## en él. Lo que cuesta un tramo sale del volumen de tierra que hay que mover (HIT_VOLUME m³ por golpe
## de pico de piedra; como poco, un desbroce de MIN_WORK m). Un tramo con un árbol, una roca o algo
## construido encima no se trabaja hasta quitarlo.
##
## Lo trabajado lo pinta el propio terreno con el material de las sendas, como las calles de las
## villas (SettlementStreets): un tramo a medias, a medias; uno terminado, entero, sin hierba encima.
## Se anda más deprisa por ella y suena a tierra pisada (on_path).
##
## Los puntos (nodes) van en el marco del terreno de vóxeles (su centro, el del planeta): no se
## mueven con el origen flotante. El nodo cuelga del planeta y se guarda como un objeto más de él.
## Ver docs/roads.md.

const GROUP := &"road"
const SCENE := "res://scenes/world/road.tscn"
## Largo de cada tramo (m, como mucho; cada lado de la polilínea se parte en tramos iguales).
const PIECE := 2.0
## Ancho (m): límites, paso y el de partida.
const WIDTH_LIMITS := Vector2(2.0, 6.0)
const WIDTH_STEP := 0.5
const DEFAULT_WIDTH := 3.0
## Pendiente máxima a lo largo (alto / largo): el perfil no pasa de ella (lo que sobra de un bulto se
## corta y lo que falta en un hoyo se rellena: _limit_grade). Lo más que se corta o se rellena el suelo
## (m) y lo más larga que puede ser una calzada (m).
const MAX_GRADE := 0.35
const MAX_CUT := 3.0
## Pasadas del limitador de pendiente.
const GRADE_PASSES := 64
const MAX_LENGTH := 400.0
## Lo que mueve un golpe de pico de piedra (m³; con más fuerza, más) y el trabajo mínimo de un tramo
## (m de suelo por su área: el desbroce y el apisonado, aunque ya esté llano).
const HIT_VOLUME := 0.6
const MIN_WORK := 0.12
## Talud a los lados (m de alto por m) y dónde se funde con el terreno de antes (m del borde).
const BANK := 1.0
const FADE := Vector2(2.0, 3.0)
## Suavizado del perfil: pasadas de [1, 2, 1] / 4 sobre las alturas del suelo.
const SMOOTH_PASSES := 4
## Hasta dónde se busca el suelo sobre y bajo la recta entre dos puntos (m).
const GROUND_SEARCH := 40.0
## Lo que se pasa del borde un golpe que aún cuenta como de la calzada (m), y lo que puede quedar por
## encima o por debajo del perfil (m).
const AIM_MARGIN := 0.5
const AIM_HEIGHT := MAX_CUT + 1.0
## Lo que se mira si estorba algo encima: una esfera de este radio cada tanto (m).
const CLEAR_STEP := 1.0
## Hasta dónde fuera del tramo (m, a lo largo y a los lados) arranca el pico los tocones (Road._uproot).
const STUMP_MARGIN := 0.6
## La pintura (SettlementStreets): hasta dónde de la cámara (m), cada cuánto se rehace (s) y lo que
## se puede apartar de la recta un tramo terminado sin partirlo (m).
const PAINT_REACH := 450.0
const PAINT_REFRESH := 0.5
const SIMPLIFY := 0.25
## Velocidad sobre calzadas, calles y sendas (Movement.path_scale).
const PATH_PACE := 1.15

## Por qué no se puede un tramo (plan).
enum Problem { NONE, NOT_GROUND, TOO_STEEP, TOO_DEEP, IN_WATER, TOO_LONG }

## Los pinceles ya hechos, por medidas y lo que avanza el golpe.
static var _brushes := {}
## La pintura: lo que falta para rehacerla, si hay que rehacerla ya y el último fotograma en que se miró.
static var _paint_left := 0.0
static var _paint_dirty := true
static var _paint_frame := -1

var width := DEFAULT_WIDTH
## Los extremos de los tramos en el marco del terreno, a la altura del perfil.
var nodes := PackedVector3Array()
## Por tramo: el trabajo (m³), la parte que es corte (0-1: da piedra) y lo hecho (0-1).
var work := PackedFloat32Array()
var cut := PackedFloat32Array()
var progress := PackedFloat32Array()

## La muralla (Wall) de la que es la franja o la explanada de una torre, o "": no se quita con Supr al
## trazar calzadas y lo que dice el pico al cavarla es de la muralla.
var wall_id := ""

var entity_id := ""
var save_category := "planet"
var discard_on_load := true

## Los tramos pintados, en coordenadas canónicas (SettlementStreets): [[a, b, medio ancho, hecho]], y
## la esfera que los abarca (centro canónico, radio). Se rehacen al cambiar lo hecho.
var _segments: Array = []
var _bounds := Vector4.ZERO
var _segments_dirty := true


## Una calzada nueva en [planet] (el nodo del planeta, con voxel_terrain) con el perfil [layout]
## (plan).
static func create(planet: Node3D, layout: Dictionary, road_width: float) -> Road:
	var road := (load(SCENE) as PackedScene).instantiate() as Road
	road.width = road_width
	road.nodes = layout.nodes
	road.work = layout.work
	road.cut = layout.cut
	var none := PackedFloat32Array()
	none.resize(road.work.size())
	road.progress = none
	planet.add_child(road)
	return road


func _ready() -> void:
	add_to_group(GROUP)
	add_to_group(GameManager.SAVEABLE_GROUP)
	if entity_id == "":
		entity_id = "road_%d_%d" % [Time.get_unix_time_from_system(), randi()]
	_paint_dirty = true


func _exit_tree() -> void:
	_paint_dirty = true
	for node in get_tree().get_nodes_in_group(GROUP):
		if node != self and not node.is_queued_for_deletion():
			return
	SettlementStreets.set_roads([])


func _process(delta: float) -> void:
	# Una sola vez por fotograma entre todas.
	var frame := Engine.get_process_frames()
	if frame == _paint_frame:
		return
	_paint_frame = frame
	_paint_left -= delta
	if _paint_left > 0.0 and not _paint_dirty:
		return
	_paint_left = PAINT_REFRESH
	_paint_dirty = false
	_paint(get_tree())


func pieces() -> int:
	return work.size()


## Lo hecho de toda la calzada (0-1), por trabajo.
func done() -> float:
	var total := 0.0
	var made := 0.0
	for k in work.size():
		total += work[k]
		made += work[k] * progress[k]
	return made / total if total > 0.0 else 1.0


## Los tramos terminados.
func finished_pieces() -> int:
	var count := 0
	for value in progress:
		if value >= 1.0:
			count += 1
	return count


## Golpes de pico de piedra que faltan.
func hits_left() -> int:
	var left := 0
	for k in work.size():
		if progress[k] < 1.0:
			left += ceili(work[k] * (1.0 - progress[k]) / HIT_VOLUME - 0.001)
	return left


## El terreno de vóxeles del planeta en que está.
func voxel_terrain() -> VoxelLodTerrain:
	var planet := get_parent()
	return planet.get("voxel_terrain") as VoxelLodTerrain if planet != null else null


# --- El trazado -----------------------------------------------------------------------------------

## El perfil de una calzada de [road_width] m por los puntos [vertices] (marco del terreno) sobre
## [terrain] (sample de cada lado y profile). [sea_radius]: el radio del mar en el marco del terreno
## (0, sin mar).
static func plan(terrain: VoxelLodTerrain, vertices: PackedVector3Array, road_width: float,
		sea_radius := 0.0) -> Dictionary:
	var edges: Array[Dictionary] = []
	for i in vertices.size() - 1:
		edges.append(sample(terrain, vertices[i], vertices[i + 1], road_width))
	return profile(edges, road_width, sea_radius)


## El suelo bajo el lado de [a] a [b] (marco del terreno) de una calzada de [road_width] m: un punto
## cada PIECE m como mucho, con los dos extremos, y en cada uno la altura del suelo en el eje
## ("center", la mediana del eje y los dos lados: un hoyo o un bulto solos no tiran) y en cada lado
## ("sides"), y si no lo hay ("missing"). Se mide al poner el punto: luego el terreno puede no estar
## cargado.
static func sample(terrain: VoxelLodTerrain, a: Vector3, b: Vector3, road_width: float) -> Dictionary:
	return sample_with(terrain_ground(terrain), a, b, road_width)


## El suelo de [terrain] como lo mide _ground: (at, up) -> altura del suelo (m según [up]) sobre o bajo
## [at] (marco del terreno), o NAN. Sin terreno, siempre NAN.
static func terrain_ground(terrain: VoxelLodTerrain) -> Callable:
	var tool := TerrainLeveling.voxel_tool(terrain) if terrain != null else null
	var to_world := terrain.global_transform if terrain != null else Transform3D()
	return func(at: Vector3, up: Vector3) -> float: return _ground(tool, to_world, at, up)


## Como sample, con el suelo de [ground] (como terrain_ground): sirve sin terreno cargado, con el suelo
## leído del generador (los poblados lo trazan en hilos, SettlementWalls).
static func sample_with(ground: Callable, a: Vector3, b: Vector3, road_width: float) -> Dictionary:
	var out := {"line": PackedVector3Array(), "along": (b - a).normalized(), "center": PackedFloat32Array(),
		"sides": PackedVector2Array(), "missing": PackedByteArray()}
	var steps := maxi(1, ceili(a.distance_to(b) / PIECE))
	for s in steps + 1:
		var p := a.lerp(b, float(s) / steps)
		var up := p.normalized()
		var across := (out.along as Vector3).cross(up).normalized() * road_width * 0.4
		var h := PackedFloat32Array()
		for offset: Vector3 in [Vector3.ZERO, across, -across]:
			h.append(float(ground.call(p + offset, up)))
		var known: Array[float] = []
		for value in h:
			if not is_nan(value):
				known.append(value)
		known.sort()
		var middle: float = known[floori(known.size() * 0.5)] if not known.is_empty() else 0.0
		out.line.append(p)
		out.center.append(middle)
		out.sides.append(Vector2(h[1] if not is_nan(h[1]) else middle, h[2] if not is_nan(h[2]) else middle))
		out.missing.append(1 if known.is_empty() else 0)
	return out


## El perfil de una calzada de [road_width] m por los lados [edges] (sample, seguidos): {"nodes": los
## extremos de los tramos (marco del terreno, a la altura del perfil), "work", "cut" (por tramo, como
## en Road), "problems": PackedInt32Array (Problem de cada tramo), "length" (m), "hits" (golpes de
## pico de piedra)}. A lo largo, las alturas del suelo suavizadas con los extremos fijos. Sin lados,
## sin tramos.
static func profile(edges: Array[Dictionary], road_width: float, sea_radius := 0.0) -> Dictionary:
	var out := {"nodes": PackedVector3Array(), "work": PackedFloat32Array(), "cut": PackedFloat32Array(),
		"problems": PackedInt32Array(), "length": 0.0, "hits": 0}
	var line := PackedVector3Array()
	var center := PackedFloat32Array()
	var sides := PackedVector2Array()
	var missing := PackedByteArray()
	for e in edges.size():
		var edge := edges[e]
		# El primer punto de cada lado es el último del anterior.
		for i in range(0 if e == 0 else 1, (edge.line as PackedVector3Array).size()):
			line.append(edge.line[i])
			center.append(edge.center[i])
			sides.append(edge.sides[i])
			missing.append(edge.missing[i])
	if line.size() < 2:
		return out
	var heights := center.duplicate()
	for _pass in SMOOTH_PASSES:
		var before := heights.duplicate()
		for i in range(1, heights.size() - 1):
			heights[i] = (before[i - 1] + before[i] * 2.0 + before[i + 1]) * 0.25
	heights = _limit_grade(line, heights)
	return layout(line, center, sides, missing, heights, road_width, sea_radius)


## Lo que sale de un perfil ya hecho: los puntos [line] (marco del terreno), lo medido en cada uno
## ([center], [sides], [missing], como en sample) y la altura del perfil en cada uno ([heights], m según
## su vertical): {"nodes", "work", "cut", "problems", "length", "hits"}, como profile. También lo usa la
## muralla (WallDesign), que fija sus propias alturas.
static func layout(line: PackedVector3Array, center: PackedFloat32Array, sides: PackedVector2Array,
		missing: PackedByteArray, heights: PackedFloat32Array, road_width: float, sea_radius := 0.0) -> Dictionary:
	var out := {"nodes": PackedVector3Array(), "work": PackedFloat32Array(), "cut": PackedFloat32Array(),
		"problems": PackedInt32Array(), "length": 0.0, "hits": 0}
	for i in line.size():
		out.nodes.append(line[i] + line[i].normalized() * heights[i])
	var length := 0.0
	var hits := 0
	for k in line.size() - 1:
		var a: Vector3 = out.nodes[k]
		var b: Vector3 = out.nodes[k + 1]
		var up := ((a + b) * 0.5).normalized()
		var rise := absf((b - a).dot(up))
		var run := ((b - a) - up * (b - a).dot(up)).length()
		length += run
		# Lo que hay que mover: en los dos extremos, el eje y los lados contra el perfil.
		var diffs: Array[float] = [center[k] - heights[k], sides[k].x - heights[k], sides[k].y - heights[k],
			center[k + 1] - heights[k + 1], sides[k + 1].x - heights[k + 1], sides[k + 1].y - heights[k + 1]]
		var moved := 0.0
		var removed := 0.0
		var deepest := 0.0
		for d in diffs:
			moved += absf(d)
			removed += maxf(d, 0.0)
			deepest = maxf(deepest, absf(d))
		var area := maxf(run, 0.1) * road_width
		var volume := maxf(moved / diffs.size() * area, area * MIN_WORK)
		out.work.append(volume)
		out.cut.append(removed / moved if moved > 0.0001 else 0.0)
		hits += ceili(volume / HIT_VOLUME - 0.001)
		# La pendiente del suelo de antes: si hay que cortar o rellenar de más por ella, es que la ladera
		# es demasiado empinada para subirla de frente.
		var ground_rise := absf(line[k + 1].length() + center[k + 1] - line[k].length() - center[k])
		var problem := Problem.NONE
		if missing[k] == 1 or missing[k + 1] == 1:
			problem = Problem.NOT_GROUND
		elif sea_radius > 0.0 and minf(a.length(), b.length()) < sea_radius:
			problem = Problem.IN_WATER
		elif rise > run * MAX_GRADE + 0.05:
			problem = Problem.TOO_STEEP
		elif deepest > MAX_CUT:
			problem = Problem.TOO_STEEP if ground_rise > run * MAX_GRADE else Problem.TOO_DEEP
		elif length > MAX_LENGTH:
			problem = Problem.TOO_LONG
		out.problems.append(problem)
	out.length = length
	out.hits = hits
	return out


## Las alturas [heights] (m sobre los puntos [line], según su vertical) sin pasar de MAX_GRADE entre
## dos seguidos: donde se pasa, se acercan los dos a la vez, la mitad cada uno (un bulto se rebaja y el
## hoyo de al lado se rellena), una y otra vez hasta que no se pasa ninguno (o GRADE_PASSES pasadas).
## Las cotas van en radio (la longitud de cada punto más su altura), que es lo que sube y baja.
static func _limit_grade(line: PackedVector3Array, heights: PackedFloat32Array) -> PackedFloat32Array:
	var count := line.size()
	var level := PackedFloat64Array()
	var limit := PackedFloat32Array()
	for i in count:
		level.append(line[i].length() + heights[i])
		if i < count - 1:
			var step := line[i + 1] - line[i]
			var up := ((line[i] + line[i + 1]) * 0.5).normalized()
			limit.append((step - up * step.dot(up)).length() * MAX_GRADE)
	for pass_index in GRADE_PASSES:
		var worst := 0.0
		var order: Array = range(count - 1) if pass_index % 2 == 0 else range(count - 2, -1, -1)
		for i: int in order:
			var rise := level[i + 1] - level[i]
			var excess := absf(rise) - limit[i]
			if excess <= 0.0:
				continue
			worst = maxf(worst, excess)
			var half := signf(rise) * excess * 0.5
			level[i] += half
			level[i + 1] -= half
		if worst < 0.01:
			break
	var out := PackedFloat32Array()
	for i in count:
		out.append(level[i] - line[i].length())
	return out


## Altura del suelo (m según [up], marco del terreno) sobre o bajo [at] (marco del terreno): el primer
## suelo bajando desde GROUND_SEARCH m por encima. NAN si no lo hay o no está cargado.
static func _ground(tool: VoxelTool, to_world: Transform3D, at: Vector3, up: Vector3) -> float:
	if tool == null:
		return NAN
	var world_up := (to_world.basis * up).normalized()
	var hit := tool.raycast(to_world * at + world_up * GROUND_SEARCH, -world_up, GROUND_SEARCH * 2.0)
	if hit == null:
		return NAN
	return GROUND_SEARCH - hit.distance


# --- Cavar ----------------------------------------------------------------------------------------

## La calzada y el tramo que toca un golpe de pico que da en [point] (mundo): [Road, tramo], o [] si
## no cae en ninguna. Cuenta lo que cae sobre el tramo y AIM_MARGIN m más por los lados, hasta
## AIM_HEIGHT m por encima o por debajo del perfil. El más cercano al eje.
static func aimed(tree: SceneTree, point: Vector3) -> Array:
	var best: Array = []
	var best_distance := INF
	for node in tree.get_nodes_in_group(GROUP):
		var road := node as Road
		if road == null or not road.is_inside_tree() or road.is_queued_for_deletion():
			continue
		var terrain := road.voxel_terrain()
		if terrain == null:
			continue
		var p := terrain.to_local(point)
		var half := road.width * 0.5
		for k in road.pieces():
			var a := road.nodes[k]
			var b := road.nodes[k + 1]
			var on_axis := Geometry3D.get_closest_point_to_segment(p, a, b)
			var offset := p - on_axis
			var up := on_axis.normalized()
			var vertical := offset.dot(up)
			var across := (offset - up * vertical).length()
			if across <= half + AIM_MARGIN and absf(vertical) <= AIM_HEIGHT and across < best_distance:
				best = [road, k]
				best_distance = across
	return best


## Un golpe de pico con la fuerza [strength] (1 con un pico de piedra) en el tramo [k], dado desde
## [body] (que sube con el suelo si le rellena bajo los pies). Devuelve {"status": &"work" (avanza),
## &"piece" (ha terminado el tramo), &"road" (ha terminado la calzada), &"done" (ya estaba: lo
## repasa), &"blocked" (algo estorba encima) o &"far" (el terreno no está cargado), "point": el
## centro del tramo en el suelo nuevo (mundo), "up", "cut": la parte del golpe que es corte}.
func work_hit(k: int, strength: float, body: Node3D = null) -> Dictionary:
	var terrain := voxel_terrain()
	var out := {"status": &"far", "point": global_position, "up": Vector3.UP, "cut": 0.0}
	if terrain == null or k < 0 or k >= pieces():
		return out
	var mid := (nodes[k] + nodes[k + 1]) * 0.5
	out.point = terrain.to_global(mid)
	out.up = (terrain.global_basis * mid.normalized()).normalized()
	if progress[k] >= 1.0:
		# Terminado: el golpe lo repasa (lo que se haya hundido o amontonado encima vuelve al perfil).
		if _level(terrain, k, 1.0):
			out.status = &"done"
			_lift(terrain, k, body)
		return out
	_uproot(terrain, k)
	if _cluttered(terrain, k, body):
		out.status = &"blocked"
		return out
	var before := progress[k]
	var after := minf(1.0, before + HIT_VOLUME * maxf(strength, 0.1) / maxf(work[k], 0.001))
	if after > 0.995:
		after = 1.0
	if not _level(terrain, k, (after - before) / (1.0 - before)):
		return out
	progress[k] = after
	_lift(terrain, k, body)
	_segments_dirty = true
	_paint_dirty = true
	out.cut = cut[k]
	if after < 1.0:
		out.status = &"work"
	elif finished_pieces() == pieces():
		out.status = &"road"
	else:
		out.status = &"piece"
	return out


## Quita el tramo [k]: lo de antes se queda en esta calzada y lo de después pasa a otra nueva, cada una
## con lo hecho; sin tramos, se va. Lo cavado se queda en el terreno. Devuelve la calzada nueva de lo de
## después, o null.
func remove_piece(k: int) -> Road:
	if k < 0 or k >= pieces():
		return null
	var tail: Road = null
	if k < pieces() - 1:
		tail = Road.create(get_parent() as Node3D, {"nodes": nodes.slice(k + 1), "work": work.slice(k + 1),
			"cut": cut.slice(k + 1)}, width)
		tail.progress = progress.slice(k + 1)
		tail.wall_id = wall_id
	if k == 0:
		queue_free()
	else:
		nodes = nodes.slice(0, k + 1)
		work = work.slice(0, k)
		cut = cut.slice(0, k)
		progress = progress.slice(0, k)
		_segments_dirty = true
		_paint_dirty = true
	return tail


## Cambia los tramos por [new_nodes] (marco del terreno, a la altura del perfil), con el trabajo [new_work],
## la parte de corte [new_cut] y lo hecho [new_progress] de cada uno (al reformar una muralla:
## Wall._reshape_strip). Lo cavado se queda en el terreno.
func reshape(new_nodes: PackedVector3Array, new_work: PackedFloat32Array, new_cut: PackedFloat32Array,
		new_progress: PackedFloat32Array) -> void:
	nodes = new_nodes
	work = new_work
	cut = new_cut
	progress = new_progress
	_segments_dirty = true
	_paint_dirty = true


## Construyendo gratis (BuildingSystem.free_build): todos los tramos de golpe, los que tengan el terreno
## cargado.
func complete_all() -> void:
	var terrain := voxel_terrain()
	if terrain == null:
		return
	for k in pieces():
		if progress[k] < 1.0 and _level(terrain, k, 1.0):
			progress[k] = 1.0
	_segments_dirty = true
	_paint_dirty = true


## Arranca los tocones de los árboles talados (TreeFelling) que pisan el tramo [k]: el pico los saca
## al allanar, en vez de dejar el tramo estorbado para siempre.
func _uproot(terrain: VoxelLodTerrain, k: int) -> void:
	var a := nodes[k]
	var b := nodes[k + 1]
	var along := b - a
	var length := along.length()
	if length < 0.001:
		return
	along /= length
	var reach := width * 0.5 + STUMP_MARGIN
	for node in get_tree().get_nodes_in_group(TreeFelling.STUMP_GROUP):
		var stump := node as Node3D
		if stump == null or stump.is_queued_for_deletion() or not stump.is_inside_tree():
			continue
		var p := terrain.to_local(stump.global_position)
		var d := (p - a).dot(along)
		if d < -STUMP_MARGIN or d > length + STUMP_MARGIN:
			continue
		var off := p - a - along * d
		# Lo de lado (sin la altura): el tocón está en el suelo de antes, no en el perfil.
		off -= off.project(((a + b) * 0.5).normalized())
		if off.length() <= reach:
			# Fuera del árbol ya, para que su colisión no estorbe en este mismo golpe (_cluttered).
			stump.get_parent().remove_child(stump)
			stump.queue_free()


## Si en el tramo [k] hay algo que no deja trabajarlo: un árbol, una roca, un mueble o lo construido
## (como al arar: PlayerFarming.blocked_at), mirado cada CLEAR_STEP m.
func _cluttered(terrain: VoxelLodTerrain, k: int, body: Node3D) -> bool:
	var space := get_world_3d().direct_space_state
	var exclude: Array[RID] = []
	if body is CollisionObject3D:
		exclude.append((body as CollisionObject3D).get_rid())
	var a := nodes[k]
	var b := nodes[k + 1]
	var up := ((a + b) * 0.5).normalized()
	var across := (b - a).cross(up).normalized()
	var half := width * 0.5 - PlayerFarming.CLEAR_RADIUS
	var steps_along := maxi(1, roundi(a.distance_to(b) / CLEAR_STEP))
	var steps_across := maxi(1, roundi(half * 2.0 / CLEAR_STEP))
	for i in steps_along + 1:
		for j in steps_across + 1:
			var p := a.lerp(b, float(i) / steps_along) + across * lerpf(-half, half, float(j) / steps_across)
			if PlayerFarming.blocked_at(space, terrain.to_global(p), (terrain.global_basis * up).normalized(), exclude):
				return true
	return false


## Pasa el pincel del tramo [k]: acerca el suelo una parte [t] (0-1) de lo que le falta a su perfil.
## false si ese trozo de terreno no está cargado.
func _level(terrain: VoxelLodTerrain, k: int, t: float) -> bool:
	var tool := terrain.get_voxel_tool() as VoxelToolLodTerrain
	if tool == null:
		return false
	var a := nodes[k]
	var b := nodes[k + 1]
	var x := (b - a).normalized()
	var up := ((a + b) * 0.5).normalized()
	var z := x.cross(up).normalized()
	var y := z.cross(x).normalized()
	var basis := Basis(x, y, z)
	var origin := (a + b) * 0.5
	var half_length := a.distance_to(b) * 0.5
	var half := width * 0.5
	var extent := Vector3(half_length + half + FADE.y, AIM_HEIGHT + FADE.y, half + FADE.y)
	# La caja del pincel en el marco del terreno, como Well.carve y TerrainLeveling.level_pad.
	var box := Vector3.ZERO
	for axis in 3:
		box += basis[axis].abs() * extent[axis]
	var area := box * 2.0 + Vector3.ONE * 2.0
	if not tool.is_area_editable(AABB(origin - area * 0.5, area)):
		return false
	tool.channel = VoxelBuffer.CHANNEL_SDF
	tool.do_graph(_brush(half_length, half, t), Transform3D(basis, origin), basis.inverse() * area)
	GridManager.mark_collapse_checks_near(terrain.to_global(origin), half_length + half + FADE.y)
	return true


## Si el golpe ha rellenado bajo los pies de [body], lo sube al suelo nuevo.
func _lift(terrain: VoxelLodTerrain, k: int, body: Node3D) -> void:
	if body == null:
		return
	var feet := terrain.to_local(body.global_position)
	var on_axis := Geometry3D.get_closest_point_to_segment(feet, nodes[k], nodes[k + 1])
	var offset := feet - on_axis
	var up := on_axis.normalized()
	if (offset - up * offset.dot(up)).length() > width * 0.5 + 0.5:
		return
	TerrainLeveling.lift_onto_ground(terrain, body, body.global_position, (terrain.global_basis * up).normalized())


## El pincel de un tramo de medio largo [half_length] y medio ancho [half] que avanza [t]: en el marco
## del tramo (X a lo largo, Y perpendicular a su plano, Z de lado), con d lo que se sale de la cápsula
## del tramo (de punta redonda, para que los tramos y los quiebros empalmen sin huecos), el suelo
## objetivo es el de TerrainLeveling._pad_graph (llano dentro, talud BANK fuera, fundido con lo de antes
## entre FADE.x y FADE.y), y el golpe lleva la SDF una parte t hacia él. La SDF entra y sale entre √3.
static func _brush(half_length: float, half: float, t: float) -> VoxelGeneratorGraph:
	t = clampf(ceilf(t * 64.0) / 64.0, 1.0 / 64.0, 1.0)
	var key := "%.3f|%.3f|%.4f" % [half_length, half, t]
	if _brushes.has(key):
		return _brushes[key]
	if _brushes.size() > 256:
		_brushes.clear()
	var ik := 1.0 / sqrt(3.0)
	var graph := VoxelGeneratorGraph.new()
	var fn := graph.get_main_function()
	var x := fn.create_node(VoxelGraphFunction.NODE_INPUT_X, Vector2.ZERO)
	var y := fn.create_node(VoxelGraphFunction.NODE_INPUT_Y, Vector2.ZERO)
	var z := fn.create_node(VoxelGraphFunction.NODE_INPUT_Z, Vector2.ZERO)
	var sdf := fn.create_node(VoxelGraphFunction.NODE_INPUT_SDF, Vector2.ZERO)
	var dx := TerrainLeveling._expression(fn, "max(abs(x) - %f, 0.0)" % half_length, {"x": x})
	var d := TerrainLeveling._expression(fn, "max(sqrt(a * a + z * z) - %f, 0.0)" % half, {"a": dx, "z": z})
	var cut_node := TerrainLeveling._expression(fn, "max(sdf, y * %f - d * %f)" % [ik, BANK * ik],
		{"sdf": sdf, "y": y, "d": d})
	var fill := TerrainLeveling._expression(fn, "min(c, y * %f + d * %f)" % [ik, BANK * ik],
		{"c": cut_node, "y": y, "d": d})
	var w := TerrainLeveling._expression(fn, "clamp(%f - d * %f, 0.0, 1.0) * %f" % [
		FADE.y / (FADE.y - FADE.x), 1.0 / (FADE.y - FADE.x), t], {"d": d})
	var out := TerrainLeveling._expression(fn, "sdf + f * w - sdf * w", {"sdf": sdf, "f": fill, "w": w})
	fn.add_connection(out, 0, fn.create_node(VoxelGraphFunction.NODE_OUTPUT_SDF, Vector2.ZERO), 0)
	var result: Dictionary = graph.compile()
	if not result.get("success", false):
		push_error("Road: el pincel no compila: %s" % result)
	_brushes[key] = graph
	return graph


# --- Lo que se ve ---------------------------------------------------------------------------------

## Pasa a SettlementStreets los tramos de las calzadas a menos de PAINT_REACH m de la cámara, de la
## más cercana a la más lejana.
static func _paint(tree: SceneTree) -> void:
	var camera := tree.root.get_camera_3d() if tree != null else null
	if camera == null:
		return
	var eye := camera.global_position + SettlementStreets._offset()
	var near: Array = []
	for node in tree.get_nodes_in_group(GROUP):
		var road := node as Road
		if road == null or road.is_queued_for_deletion() or not road.is_inside_tree():
			continue
		road._rebuild_segments()
		if road._segments.is_empty():
			continue
		var bounds := road._bounds
		var distance := eye.distance_to(Vector3(bounds.x, bounds.y, bounds.z)) - bounds.w
		if distance <= PAINT_REACH:
			near.append([maxf(distance, 0.0), road])
	near.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	var segments: Array = []
	for entry: Array in near:
		segments.append_array((entry[1] as Road)._segments)
	SettlementStreets.set_roads(segments)


## Los tramos que se pintan (canónicos): cada racha de tramos terminados, simplificada como las calles
## (SIMPLIFY), y cada tramo a medias por su cuenta, con lo hecho.
func _rebuild_segments() -> void:
	if not _segments_dirty:
		return
	var terrain := voxel_terrain()
	if terrain == null:
		return
	_segments_dirty = false
	_segments = []
	var to := Transform3D(terrain.global_basis, terrain.global_position + SettlementStreets._offset())
	var half := width * 0.5
	var run := PackedVector3Array()
	for k in pieces() + 1:
		var finished := k < pieces() and progress[k] >= 1.0
		if finished:
			if run.is_empty():
				run.append(to * nodes[k])
			run.append(to * nodes[k + 1])
			continue
		if run.size() >= 2:
			var line := SettlementStreets._simplify(run, SIMPLIFY)
			for i in line.size() - 1:
				_segments.append([line[i], line[i + 1], half, 1.0])
		run = PackedVector3Array()
		if k < pieces() and progress[k] > 0.0:
			_segments.append([to * nodes[k], to * nodes[k + 1], half, progress[k]])
	var low := Vector3.INF
	var high := -Vector3.INF
	for seg: Array in _segments:
		low = low.min((seg[0] as Vector3).min(seg[1]))
		high = high.max((seg[0] as Vector3).max(seg[1]))
	_bounds = Vector4.ZERO
	if not _segments.is_empty():
		var middle := (low + high) * 0.5
		_bounds = Vector4(middle.x, middle.y, middle.z, (high - low).length() * 0.5 + half)


## Si [world_pos] pisa una calzada o una calle terminadas (SettlementStreets) o una senda del mundo
## (TrailField) de [planet_root] (el nodo del planeta): se anda más deprisa y suena a tierra pisada.
static func on_path(planet_root: Node3D, world_pos: Vector3) -> bool:
	if SettlementStreets.edge_at(world_pos + SettlementStreets._offset()) < 0.0:
		return true
	if planet_root == null:
		return false
	var planet: Planet = planet_root.get(&"planet")
	if planet == null:
		return false
	var cfg: Dictionary = planet.definition.trail_settings
	var field := planet.get_trail_network()
	if field.is_empty() or cfg.is_empty() or not bool(cfg.get("enabled", true)):
		return false
	# Solo en la superficie: las sendas no bajan a las cuevas.
	var up := (world_pos - planet_root.global_position).normalized()
	return TrailField.distance_at(field, up) < float(cfg.get("half_width", 1.2))


## La calzada que hay bajo [world_pos] (a menos de [margin] m del borde de algún tramo), o null.
static func at(tree: SceneTree, world_pos: Vector3, margin := 0.0) -> Road:
	for node in tree.get_nodes_in_group(GROUP):
		var road := node as Road
		if road == null or road.is_queued_for_deletion() or not road.is_inside_tree():
			continue
		var terrain := road.voxel_terrain()
		if terrain == null:
			continue
		var p := terrain.to_local(world_pos)
		for k in road.pieces():
			var on_axis := Geometry3D.get_closest_point_to_segment(p, road.nodes[k], road.nodes[k + 1])
			var offset := p - on_axis
			var up := on_axis.normalized()
			var vertical := offset.dot(up)
			if absf(vertical) <= AIM_HEIGHT and (offset - up * vertical).length() <= road.width * 0.5 + margin:
				return road
	return null


# --- Guardar --------------------------------------------------------------------------------------

func get_save_data() -> Dictionary:
	var points: Array = []
	for p in nodes:
		points.append_array([p.x, p.y, p.z])
	return {"width": width, "nodes": points, "work": Array(work), "cut": Array(cut),
		"progress": Array(progress), "wall": wall_id}


func restore_save_data(data: Dictionary) -> void:
	width = float(data.get("width", width))
	wall_id = str(data.get("wall", ""))
	var points: Array = data.get("nodes", [])
	nodes = PackedVector3Array()
	for i in range(0, points.size() - 2, 3):
		nodes.append(Vector3(float(points[i]), float(points[i + 1]), float(points[i + 2])))
	work = PackedFloat32Array(data.get("work", []))
	cut = PackedFloat32Array(data.get("cut", []))
	progress = PackedFloat32Array(data.get("progress", []))
	var count := maxi(nodes.size() - 1, 0)
	work.resize(count)
	cut.resize(count)
	progress.resize(count)
	_segments_dirty = true
	_paint_dirty = true
