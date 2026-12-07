class_name Well
extends Node3D

## Un pozo: el brocal (una obra de piedra seca: WellDesign, BlueprintSite) y el hueco que cava el jugador
## dentro de él, a picazos, hasta dar con el agua. El golpe del pico dentro de la boca (ActionController
## .dig_ahead) no hace una mella: baja todo el fondo a la vez (dig), así que el hueco sale recto, de la
## medida de la boca, y lo cavado se lleva en m (dug). El agua está a entre WATER_DEPTH m bajo el suelo,
## según el sitio (water_depth_at): siempre la misma en el mismo sitio, más cerca en lo bajo y junto al
## mar. Al llegar, el fondo baja WATER_COLUMN m más y ahí se junta el agua.
##
## Con agua guarda tragos (como el bebedero, WaterTrough): SIPS_PER_M2 por m² de boca. Lleno, el agua
## llega a la base del brocal; al sacarla baja por el hueco. Se rellena sola, despacio (PASSIVE_HOURS),
## y deprisa con la lluvia (RAIN_HOURS). La E mirando a la boca llena los odres y bebe
## (SurvivalActions.use_well); el aguador (SettlerWater) llena ahí sus odres. Lo de mayor boca cuesta
## más de cavar (cada golpe saca HIT_VOLUME m³) pero da más agua.
##
## El marco del nodo es el de la grid del brocal: la esquina de fuera, abajo, con Y en la vertical. La
## boca va de [cell, cell + inner] en X y Z; el suelo de referencia es Y = 0 (la base del brocal) y el
## fondo, -dug. Su grid (grid_id) cuenta siempre como apoyada en el suelo (anchors): el hueco no la
## derrumba. Se guarda como un objeto más del planeta. Ver docs/wells.md.

const GROUP := &"well"
const SCENE := "res://scenes/world/well.tscn"
const WATER_SHADER := preload("res://shaders/liquid/well_water.gdshader")
## Lo que se riza el agua (well_water.gdshader): quieta y con lluvia.
const RIPPLE := Vector2(0.35, 1.0)
## A qué profundidad está el agua (m bajo la base del brocal): de lo más bajo y húmedo a lo más alto.
const WATER_DEPTH := Vector2(5.0, 10.0)
## Lo que baja el fondo al dar con el agua (m).
const WATER_COLUMN := 1.0
## Lo que asoma la lámina sobre el fondo con el pozo vacío (m): no se cruza con él.
const SURFACE_LIFT := 0.03
## Lo que queda la lámina bajo la base del brocal con el pozo lleno (m): se ve el agua hasta la piedra.
const SURFACE_FULL_BELOW := 0.08
## Lo que se pasa la lámina de la boca por cada lado (m), hasta las paredes del hueco (_scale_surface);
## en el último SPILL_TOP m bajo el brocal, solo lo que tapa el brocal (un bloque).
const SURFACE_SPILL := 0.9
const SPILL_TOP := 1.5
## Para nadar (swim_surface): lo que se pasa de la boca el hueco en que se nada (m, además de
## CARVE_MARGIN; el centro del cuerpo no llega a la pared) y hasta dónde sobre la lámina cuenta.
const SWIM_MARGIN := 0.3
const SWIM_ABOVE := 3.0
const SIPS_PER_M2 := 40.0
## Cómo se rellena: solo, despacio, de vacío a lleno en PASSIVE_HOURS horas de juego; con la lluvia más
## fuerte, además, en RAIN_HOURS (la nieve, SNOW_SHARE). Con el día de 1 h real: solo, una hora real;
## con lluvia fuerte, unos 2,5 min. La lluvia solo cuenta a menos de RAIN_REACH m de la cámara (el tiempo
## es el del sitio del jugador, como en el bebedero) y se mira cada RAIN_CHECK s.
const PASSIVE_HOURS := 24.0
const RAIN_HOURS := 1.0
const SNOW_SHARE := 0.5
const RAIN_REACH := 200.0
const RAIN_CHECK := 1.0
## Lo que saca un golpe de pico de piedra (m³; con más fuerza, más) y lo que baja el fondo como mucho y
## como poco por golpe (m).
const HIT_VOLUME := 0.6
const HIT_STEP := Vector2(0.08, 0.5)
## Lo que el hueco se mete bajo el brocal por cada lado (m): con vóxeles de 1 m, las esquinas del
## hueco salen redondeadas, y así la boca queda despejada hasta las suyas.
const CARVE_MARGIN := 0.15
## Hasta dónde por encima de la base del brocal se vacía la boca (m sobre su borde): la tierra de la
## ladera que quede dentro.
const CLEAR_ABOVE := 0.5
## Lo que se pasa de la boca un golpe que aún cuenta como dentro (m), y hasta dónde por encima del
## borde del brocal llega la columna que se apunta (m): se mira hacia la boca desde fuera, por encima.
const AIM_MARGIN := 0.25
const COLUMN_ABOVE := 1.0
## Sin su brocal (se desmontó la obra o se le quitaron todos los bloques), el pozo se va, con su agua,
## aunque esté cavado: el hueco queda como terreno. Se mira cada ORPHAN_CHECK s, pasados
## ORPHAN_GRACE s desde que aparece (lo cargado tarda) y con el jugador a menos de ORPHAN_REACH m.
const ORPHAN_CHECK := 3.0
const ORPHAN_GRACE := 10.0
const ORPHAN_REACH := 80.0
## Por dónde cambia la profundidad del agua: el ruido (1/m) y lo que pesa la altura sobre el mar
## (hasta ALTITUDE_SPAN m).
const NOISE_FREQUENCY := 1.0 / 90.0
const NOISE_SEED := 7151
const ALTITUDE_SHARE := 0.4
const ALTITUDE_SPAN := 120.0

## Las grids de brocal: no se derrumban por el hueco (PlanetGrid.compute_anchor_cells).
static var _anchored := {}
static var _noise: FastNoiseLite
## La textura de normales del rizado del agua (well_water.gdshader), la misma para todos.
static var _ripple_texture: NoiseTexture2D
## Los pinceles del hueco, por medidas (se rehacen al cambiar; uno por golpe).
static var _brush_key := ""
static var _brush: VoxelGeneratorGraph

## Bloques de [cell] m de la boca (X, Z) y del alto del brocal.
var cell := 0.5
var inner := Vector2i(3, 3)
var height := 2
var grid_id := "":
	set(value):
		if grid_id != "" and _anchored.get(grid_id) == self:
			_anchored.erase(grid_id)
		grid_id = value
		if grid_id != "" and is_inside_tree():
			_anchored[grid_id] = self
var dug := 0.0
var water_depth := 7.5
## Si ya se ha dado con el agua, y los tragos que tiene.
var found := false
var water := 0.0:
	set(value):
		water = clampf(value, 0.0, float(capacity()))
		_update_surface()

var entity_id := ""
var save_category := "planet"
var discard_on_load := true

var _surface: MeshInstance3D
var _water_material: ShaderMaterial
var _raining := false
## Lo que llueve encima (0-1) y lo que falta para volver a mirarlo (s).
var _rain := 0.0
var _rain_left := 0.0
var _orphan_left := ORPHAN_GRACE


## Un pozo nuevo en [planet] (el nodo del planeta, con voxel_terrain), con el marco de su brocal en
## [placement] (mundo) y las medidas [design] (WellDesign) a [cell_size] m por bloque. [brocal_grid]:
## la grid del brocal.
static func create(planet: Node3D, placement: Transform3D, design: Dictionary, cell_size: float,
		brocal_grid: String) -> Well:
	var well := (load(SCENE) as PackedScene).instantiate() as Well
	well.cell = cell_size
	well.inner = Vector2i(int(design.width), int(design.length))
	well.height = int(design.height)
	planet.add_child(well)
	well.global_transform = placement
	well.grid_id = brocal_grid
	well.water_depth = water_depth_at(planet, well.mouth_center(0.0))
	well._update_box()
	return well


func _ready() -> void:
	add_to_group(GROUP)
	add_to_group(GameManager.SAVEABLE_GROUP)
	if entity_id == "":
		entity_id = "well_%d_%d" % [Time.get_unix_time_from_system(), randi()]
	_make_surface()
	_update_surface()
	_update_box()


func _enter_tree() -> void:
	if grid_id != "":
		_anchored[grid_id] = self


func _exit_tree() -> void:
	if _anchored.get(grid_id) == self:
		_anchored.erase(grid_id)


func _process(delta: float) -> void:
	if found:
		_rain_left -= delta
		if _rain_left <= 0.0:
			_rain_left = RAIN_CHECK
			_rain = _precipitation()
			_update_ripple()
		if water < capacity():
			_refill(WorldTime.hours_elapsed(delta), _rain)
	_orphan_left -= delta
	if _orphan_left > 0.0:
		return
	_orphan_left = ORPHAN_CHECK
	var camera := get_viewport().get_camera_3d()
	if camera != null and camera.global_position.distance_to(global_position) <= ORPHAN_REACH \
			and not _has_brocal():
		queue_free()


## Lo que entra en [hours] horas de juego, con [rain] de lluvia (0-1): solo, PASSIVE_HOURS de vacío a
## lleno; la lluvia, a RAIN_HOURS.
func _refill(hours: float, rain := 0.0) -> void:
	if hours > 0.0:
		water += float(capacity()) * hours * (1.0 / PASSIVE_HOURS + clampf(rain, 0.0, 1.0) / RAIN_HOURS)


## Cuánto llueve (0-1) encima, si está cerca del jugador; la nieve cuenta SNOW_SHARE.
func _precipitation() -> float:
	var camera := get_viewport().get_camera_3d() if is_inside_tree() else null
	if camera == null or camera.global_position.distance_to(global_position) > RAIN_REACH:
		return 0.0
	var weather := get_tree().get_first_node_in_group("weather") as WeatherController
	if weather == null:
		return 0.0
	var local := weather.get_local_precipitation()
	return clampf(local.x + local.y * SNOW_SHARE, 0.0, 1.0)


## Si la grid [id] es el brocal de un pozo: cuenta como apoyada en el suelo.
static func anchors(id: String) -> bool:
	var well: Variant = _anchored.get(id)
	return well != null and is_instance_valid(well)


func _has_brocal() -> bool:
	if grid_id == "":
		return false
	# Quitando los bloques con el martillo la grid se queda, vacía.
	var grid := GridManager.get_grid(grid_id)
	if grid != null:
		return grid.get_block_count() > 0
	for node in get_tree().get_nodes_in_group(BlueprintSite.GROUP):
		var site := node as BlueprintSite
		if site != null and site.get_grid_id() == grid_id:
			return true
	return false


# --- Medidas --------------------------------------------------------------------------------------

## La boca (m, X y Z).
func inner_size() -> Vector2:
	return Vector2(inner) * cell


## El alto del brocal (m).
func top() -> float:
	return height * cell


## Los tragos que caben: SIPS_PER_M2 por m² de boca.
func capacity() -> int:
	var size := inner_size()
	return roundi(size.x * size.y * SIPS_PER_M2)


## Los tragos enteros que tiene.
func sips() -> int:
	return floori(water + 0.001)


## Saca hasta [amount] tragos; devuelve los que había.
func take(amount: int) -> int:
	var taken := mini(maxi(amount, 0), sips())
	water -= taken
	return taken


## El centro de la boca a [y] m sobre la base del brocal (mundo).
func mouth_center(y: float) -> Vector3:
	return global_transform * _local_center(y)


func _local_center(y: float) -> Vector3:
	return Vector3(cell + inner.x * cell * 0.5, y, cell + inner.y * cell * 0.5)


## Si [world_pos] cae en la boca o en el hueco (con [margin] m de más por los lados).
func contains(world_pos: Vector3, margin := AIM_MARGIN) -> bool:
	return _column(margin).has_point(global_transform.affine_inverse() * world_pos)


## La columna de la boca (marco del pozo): la boca más [margin] por lado, de un metro bajo el fondo a
## COLUMN_ABOVE m sobre el borde del brocal.
func _column(margin: float) -> AABB:
	var size := inner_size()
	var low := Vector3(cell - margin, -dug - 1.0, cell - margin)
	var high := Vector3(cell + size.x + margin, top() + COLUMN_ABOVE, cell + size.y + margin)
	return AABB(low, high - low)


## El pozo que cava un golpe de pico lanzado desde [origin] hacia [direction] (mundo): el cavado va
## ajustado a la boca, así que no hace falta acertar al fondo. Vale si el rayo entra en la columna de
## la boca (_column) a menos de [reach] m, dé luego en el brocal, en una pared o en un fondo ya lejos,
## o si [feet] está dentro del hueco (se cava mire adonde mire). El más cercano; null si ninguno.
static func aimed(tree: SceneTree, origin: Vector3, direction: Vector3, reach: float, feet: Vector3) -> Well:
	var best: Well = null
	var best_distance := INF
	for node in tree.get_nodes_in_group(GROUP):
		var well := node as Well
		if well == null or not well.is_inside_tree() or well.is_queued_for_deletion():
			continue
		var distance := 0.0 if well._in_shaft(feet) else well._ray_entry(origin, direction)
		if distance <= reach and distance < best_distance:
			best = well
			best_distance = distance
	return best


## Si [feet] (mundo) está en el hueco: dentro de la boca y por debajo del borde del brocal.
func _in_shaft(feet: Vector3) -> bool:
	var p := global_transform.affine_inverse() * feet
	var size := inner_size()
	return p.x >= cell and p.x <= cell + size.x and p.z >= cell and p.z <= cell + size.y \
		and p.y >= -dug - 1.0 and p.y <= top()


## A cuántos m de [origin] entra en la columna de la boca el rayo hacia [direction] (mundo): 0 si ya
## sale de dentro, INF si no la corta.
func _ray_entry(origin: Vector3, direction: Vector3) -> float:
	var inverse := global_transform.affine_inverse()
	var o := inverse * origin
	var d := (inverse.basis * direction).normalized()
	var box := _column(AIM_MARGIN)
	var near := 0.0
	var far := INF
	for axis in 3:
		if absf(d[axis]) < 0.000001:
			if o[axis] < box.position[axis] or o[axis] > box.end[axis]:
				return INF
			continue
		var a := (box.position[axis] - o[axis]) / d[axis]
		var b := (box.end[axis] - o[axis]) / d[axis]
		near = maxf(near, minf(a, b))
		far = minf(far, maxf(a, b))
		if near > far:
			return INF
	return near


## El pozo en cuya boca o hueco cae [world_pos], o null.
static func at(tree: SceneTree, world_pos: Vector3) -> Well:
	for node in tree.get_nodes_in_group(GROUP):
		var well := node as Well
		if well != null and well.is_inside_tree() and not well.is_queued_for_deletion() and well.contains(world_pos):
			return well
	return null


## La altura de la lámina del agua sobre la base del brocal (m, negativa): del fondo (vacío) a
## SURFACE_FULL_BELOW bajo la base del brocal (lleno).
func surface_height() -> float:
	var level := water / maxf(1.0, float(capacity()))
	return lerpf(-dug + SURFACE_LIFT, -SURFACE_FULL_BELOW, level)


## La superficie del agua de pozo en que está [world_pos], para nadar en ella como en el mar
## (PlayerController._check_needs_swimming): la distancia de [center] (el centro del planeta) a la
## lámina del pozo en cuyo hueco cae [world_pos], o -1 si no está en ninguno con agua. El hueco cuenta
## hasta SWIM_ABOVE m sobre la lámina (al salir trepando deja de estar en el agua).
static func swim_surface(tree: SceneTree, world_pos: Vector3, center: Vector3) -> float:
	for node in tree.get_nodes_in_group(GROUP):
		var well := node as Well
		if well == null or not well.found or well.water <= 0.0 or not well.is_inside_tree():
			continue
		var p := well.global_transform.affine_inverse() * world_pos
		var size := well.inner_size()
		var margin := CARVE_MARGIN + SWIM_MARGIN
		var y := well.surface_height()
		if p.x >= well.cell - margin and p.x <= well.cell + size.x + margin and p.z >= well.cell - margin \
				and p.z <= well.cell + size.y + margin and p.y >= -well.dug - 1.0 and p.y <= y + SWIM_ABOVE:
			return center.distance_to(well.global_transform * well._local_center(y))
	return -1.0


## Los pozos con agua a menos de [reach] m de [at] (mundo), del más cercano a [from] al más lejano.
static func around(tree: SceneTree, at: Vector3, reach: float, from: Vector3) -> Array[Well]:
	var out: Array[Well] = []
	for node in tree.get_nodes_in_group(GROUP):
		var well := node as Well
		if well != null and well.is_inside_tree() and not well.is_queued_for_deletion() and well.found \
				and well.mouth_center(0.0).distance_to(at) <= reach:
			out.append(well)
	out.sort_custom(func(a: Well, b: Well) -> bool:
		return a.mouth_center(0.0).distance_to(from) < b.mouth_center(0.0).distance_to(from))
	return out


## Dónde se pone quien saca agua viniendo de [from] (mundo): en el suelo, a un paso del lado del
## brocal que tiene más cerca.
func draw_spot(from: Vector3) -> Vector3:
	var local := global_transform.affine_inverse() * from
	var outer := Vector2(inner.x + 2, inner.y + 2) * cell
	var center := _local_center(0.0)
	var offset := Vector2(local.x - center.x, local.z - center.z)
	var spot := center
	if absf(offset.x) / outer.x > absf(offset.y) / outer.y:
		spot.x += signf(offset.x) * (outer.x * 0.5 + 0.6)
	else:
		spot.z += signf(offset.y if offset.y != 0.0 else 1.0) * (outer.y * 0.5 + 0.6)
	var world := global_transform * spot
	var up := global_basis.y.normalized()
	var terrain := voxel_terrain()
	if terrain != null:
		# El rayo de vóxeles va en el mundo (como en TerrainLeveling).
		var height_there := TerrainLeveling.ground_height(TerrainLeveling.voxel_tool(terrain), world, up)
		if not is_nan(height_there):
			world += up * height_there
	return world


## El terreno de vóxeles del planeta en que está (el que se cava).
func voxel_terrain() -> VoxelLodTerrain:
	var planet := get_parent()
	return planet.get("voxel_terrain") as VoxelLodTerrain if planet != null else null


# --- El agua del sitio ----------------------------------------------------------------------------

## A cuántos m bajo [world_pos] está el agua en [planet] (el nodo del planeta): entre WATER_DEPTH, con
## un ruido del sitio (en el marco del terreno, así que no cambia con el origen flotante) y, si el
## planeta tiene mar, más hondo cuanto más alto sobre él.
static func water_depth_at(planet: Node3D, world_pos: Vector3) -> float:
	if _noise == null:
		_noise = FastNoiseLite.new()
		_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		_noise.seed = NOISE_SEED
		_noise.frequency = NOISE_FREQUENCY
	var terrain: VoxelLodTerrain = planet.get("voxel_terrain") as VoxelLodTerrain if planet != null else null
	var local := terrain.to_local(world_pos) if terrain != null else world_pos
	var luck := clampf(_noise.get_noise_3dv(local) * 0.8 + 0.5, 0.0, 1.0)
	var share := luck
	var info: Planet = planet.get("planet") as Planet if planet != null else null
	if info != null and info.has_water:
		var altitude := local.length() - (info.radius - info.water_radius)
		share = lerpf(luck, clampf(altitude / ALTITUDE_SPAN, 0.0, 1.0), ALTITUDE_SHARE)
	return lerpf(WATER_DEPTH.x, WATER_DEPTH.y, share)


# --- Cavar ----------------------------------------------------------------------------------------

## Un golpe de pico en la boca con la fuerza [strength] (1 con un pico de piedra): baja el fondo lo que
## saca el golpe y, si llega al agua, hasta WATER_COLUMN m por debajo. Devuelve {"status": &"dug",
## &"found" (ha dado con el agua), &"water" (ya la tenía: no se cava más) o &"far" (el terreno no está
## cargado), "point": el centro del fondo nuevo (mundo), "volume": lo sacado (m³)}.
func dig(strength: float) -> Dictionary:
	var out := {"status": &"water", "point": mouth_center(-dug), "volume": 0.0}
	if found:
		return out
	var size := inner_size()
	var area := size.x * size.y
	var step := clampf(HIT_VOLUME * maxf(strength, 0.1) / area, HIT_STEP.x, HIT_STEP.y)
	var depth := dug + step
	var reached := depth >= water_depth
	if reached:
		depth = water_depth + WATER_COLUMN
	var terrain := voxel_terrain()
	if terrain == null or not carve(terrain, depth):
		out.status = &"far"
		return out
	out.volume = (depth - dug) * area
	dug = depth
	out.point = mouth_center(-dug)
	out.status = &"found" if reached else &"dug"
	if reached:
		found = true
		water = 0.0
	_update_box()
	_update_surface()
	GridManager.mark_collapse_checks_near(out.point, maxf(size.x, size.y))
	return out


## Vacía el terreno de la boca desde CLEAR_ABOVE m sobre el brocal hasta [depth] m bajo su base.
## false si ese trozo de terreno no está cargado.
func carve(terrain: VoxelLodTerrain, depth: float) -> bool:
	var tool := terrain.get_voxel_tool() as VoxelToolLodTerrain
	if tool == null:
		return false
	var low := -depth
	var high := top() + CLEAR_ABOVE
	var size := inner_size()
	var half := Vector3(size.x * 0.5 + CARVE_MARGIN, (high - low) * 0.5, size.y * 0.5 + CARVE_MARGIN)
	var to_terrain := terrain.global_transform.affine_inverse() * global_transform
	var basis := to_terrain.basis.orthonormalized()
	var origin := to_terrain * _local_center((low + high) * 0.5)
	# La caja del pincel en el marco del terreno: do_graph la saca de girar el tamaño que se le da.
	var reach := Vector3.ZERO
	for axis in 3:
		reach += basis[axis].abs() * half[axis]
	var area := reach * 2.0 + Vector3.ONE * 2.0
	if not tool.is_area_editable(AABB(origin - area * 0.5, area)):
		return false
	tool.channel = VoxelBuffer.CHANNEL_SDF
	tool.do_graph(_brush_for(half), Transform3D(basis, origin), basis.inverse() * area)
	return true


## El pincel que vacía una caja de medias medidas [half] centrada en el origen: max(sdf, -caja). Como
## en TerrainLeveling, do_graph divide la SDF que entra por √3 (el marco es ortonormal) y multiplica lo
## que sale por lo mismo: la caja va entre √3. Las expresiones del módulo no tienen menos unario.
static func _brush_for(half: Vector3) -> VoxelGeneratorGraph:
	var key := "%.4f|%.4f|%.4f" % [half.x, half.y, half.z]
	if key == _brush_key and _brush != null:
		return _brush
	var graph := VoxelGeneratorGraph.new()
	var fn := graph.get_main_function()
	var x := fn.create_node(VoxelGraphFunction.NODE_INPUT_X, Vector2.ZERO)
	var y := fn.create_node(VoxelGraphFunction.NODE_INPUT_Y, Vector2.ZERO)
	var z := fn.create_node(VoxelGraphFunction.NODE_INPUT_Z, Vector2.ZERO)
	var sdf := fn.create_node(VoxelGraphFunction.NODE_INPUT_SDF, Vector2.ZERO)
	var box := TerrainLeveling._expression(fn, "max(max(abs(x) - %f, abs(y) - %f), abs(z) - %f)" % [
		half.x, half.y, half.z], {"x": x, "y": y, "z": z})
	var carved := TerrainLeveling._expression(fn, "max(sdf, 0.0 - d * %f)" % (1.0 / sqrt(3.0)),
		{"sdf": sdf, "d": box})
	fn.add_connection(carved, 0, fn.create_node(VoxelGraphFunction.NODE_OUTPUT_SDF, Vector2.ZERO), 0)
	var result: Dictionary = graph.compile()
	if not result.get("success", false):
		push_error("Well: el pincel no compila: %s" % result)
	_brush_key = key
	_brush = graph
	return graph


# --- Lo que se ve y lo que se apunta --------------------------------------------------------------

func _make_surface() -> void:
	_surface = MeshInstance3D.new()
	_surface.name = "Water"
	# De 1 × 1 m: la medida va en la escala del nodo (_scale_surface), que cambia con la altura.
	var plane := PlaneMesh.new()
	plane.size = Vector2.ONE
	# Agua turbia y opaca, con solo un destello pequeño de cada luz (el brillo normal, con la
	# antorcha a un palmo, llenaba la boca de blanco). Una por pozo: el rizado va con la lluvia.
	_water_material = ShaderMaterial.new()
	_water_material.shader = WATER_SHADER
	_water_material.set_shader_parameter(&"ripple_normal", _ripple_normal())
	plane.material = _water_material
	_surface.mesh = plane
	_surface.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_surface)


## La lámina del agua: del fondo (vacío) a SURFACE_FULL_BELOW bajo la base del brocal (lleno), según lo
## lleno que esté. Se llama a cada frame mientras se llena: solo la mueve y la escala.
func _update_surface() -> void:
	if _surface == null:
		return
	_surface.visible = found and water > 0.0
	var y := surface_height()
	_surface.position = _local_center(y)
	_scale_surface(y)
	# Lo que se ve del cielo desde el agua: por la boca, desde lo hondo que esté bajo el borde del
	# brocal (el reflejo del cielo, well_water.gdshader).
	var below_rim := top() - y
	var half_mouth := minf(inner_size().x, inner_size().y) * 0.5
	_water_material.set_shader_parameter(&"opening_cos", below_rim / sqrt(below_rim * below_rim + half_mouth * half_mouth))


## La medida de la lámina a [y] m: la boca más SURFACE_SPILL por lado. Con vóxeles de 1 m el hueco
## sale irregular y a veces más ancho que la boca (o se junta con lo que ya estaba cavado); lo que
## sobra queda dentro de la tierra de las paredes, que lo tapa, y el agua llega a ellas en todo el
## contorno. Arriba, bajo el brocal, no puede pasarse de él (asomaría fuera, por el suelo de al lado).
func _scale_surface(y: float) -> void:
	var near_top := clampf((y + SPILL_TOP) / (SPILL_TOP - SURFACE_FULL_BELOW), 0.0, 1.0)
	var spill := lerpf(SURFACE_SPILL, minf(SURFACE_SPILL, cell * 0.9), near_top)
	var size := inner_size() + Vector2.ONE * spill * 2.0
	_surface.scale = Vector3(size.x, 1.0, size.y)


## La textura de normales del rizado: ruido sin costuras, de 256 px (la repite el shader a dos escalas).
static func _ripple_normal() -> NoiseTexture2D:
	if _ripple_texture == null:
		var noise := FastNoiseLite.new()
		noise.noise_type = FastNoiseLite.TYPE_SIMPLEX
		noise.frequency = 0.03
		noise.fractal_octaves = 3
		_ripple_texture = NoiseTexture2D.new()
		_ripple_texture.width = 256
		_ripple_texture.height = 256
		_ripple_texture.seamless = true
		_ripple_texture.as_normal_map = true
		_ripple_texture.bump_strength = 4.0
		_ripple_texture.generate_mipmaps = true
		_ripple_texture.noise = noise
	return _ripple_texture


## Más rizado con lluvia.
func _update_ripple() -> void:
	var raining := _rain > 0.05
	if raining != _raining and _water_material != null:
		_raining = raining
		_water_material.set_shader_parameter(&"ripple", RIPPLE.y if raining else RIPPLE.x)


## La caja que apunta la E (UseTarget): la boca, del fondo al borde del brocal.
func _update_box() -> void:
	var size := inner_size()
	set_meta(UseTarget.BOX_META, AABB(Vector3(cell, -dug, cell), Vector3(size.x, dug + top() + 0.2, size.y)))


# --- Guardar --------------------------------------------------------------------------------------

func get_save_data() -> Dictionary:
	var t := transform
	return {"basis": [t.basis.x.x, t.basis.x.y, t.basis.x.z, t.basis.y.x, t.basis.y.y,
		t.basis.y.z, t.basis.z.x, t.basis.z.y, t.basis.z.z], "origin": [t.origin.x, t.origin.y, t.origin.z],
		"cell": cell, "inner": [inner.x, inner.y], "height": height, "grid": grid_id, "dug": dug,
		"water_depth": water_depth, "found": found, "water": water}


func restore_save_data(data: Dictionary) -> void:
	var b: Array = data.get("basis", [])
	var o: Array = data.get("origin", [])
	if b.size() == 9 and o.size() == 3:
		transform = Transform3D(Basis(Vector3(b[0], b[1], b[2]), Vector3(b[3], b[4], b[5]),
			Vector3(b[6], b[7], b[8])), Vector3(o[0], o[1], o[2]))
	cell = float(data.get("cell", cell))
	var size: Array = data.get("inner", [])
	if size.size() == 2:
		inner = Vector2i(int(size[0]), int(size[1]))
	height = int(data.get("height", height))
	grid_id = str(data.get("grid", ""))
	dug = float(data.get("dug", 0.0))
	water_depth = float(data.get("water_depth", water_depth))
	found = bool(data.get("found", false))
	water = float(data.get("water", 0.0))
	_orphan_left = ORPHAN_GRACE
	_update_surface()
	_update_box()
