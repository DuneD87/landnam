extends Node

## Autoload singleton que gestiona todas las grids (estáticas y dinámicas) de todos los planetas:
## las crea, busca, alinea, convierte a dinámicas y las serializa para guardado. Registrar en
## Project > AutoLoad como "GridManager".

# Distancia máxima (en celdas) para reutilizar una grid existente.
const MAX_REUSE_CELLS := 16

# Ángulo máximo (radianes) entre bases para considerar dos grids "alineadas".
const MAX_BASIS_ANGLE := deg_to_rad(5.0)
## Distancia máxima para considerar que un bloque pertenece a una grid existente.
@export var snap_distance: float = 5.0

var _grids: Dictionary = {}
var _planet_grids: Dictionary = {}
var _next_id: int = 0
var entity_id: String = "grid_manager"
var save_category: String = "grid"


func get_save_data() -> Dictionary:
	var grids_data: Dictionary = {}

	for grid_id in _grids:
		var grid: GridBase = _grids[grid_id]
		# Las casas de los poblados que nadie ha tocado salen de su prefab (SettlementManager).
		if grid.settlement != "":
			continue
		# Un pedazo que se está desvaneciendo ya no existe para la partida.
		var dyn := grid as DynamicPlanetGrid
		if dyn != null and dyn._body != null and is_instance_valid(dyn._body) and dyn._body.is_fading():
			continue
		grids_data[grid_id] = grid.serialize()

	return {
		"next_id": _next_id,
		"grids": grids_data,
		# Desde esta marca los pedazos llevan "from_split" y no hace falta adivinarlos al cargar.
		"debris_marked": true,
		# Las obras a medio levantar (BlueprintSite) van con las grids en las que construyen.
		"sites": BlueprintSite.capture_all(get_tree()).duplicate(true),
	}


func restore_save_data(data: Dictionary) -> void:
	var t0 := Time.get_ticks_usec()
	BlueprintSite.clear_all(get_tree())
	clear_all()

	_next_id = data.get("next_id", 0)

	var grids_data: Dictionary = data.get("grids", {})

	var dynamic_grids: Dictionary = {}

	for grid_id in grids_data:
		var grid_data: Dictionary = grids_data[grid_id]
		var grid_type: String = grid_data.get("type", "static")

		if grid_type == "dynamic":
			var bid: String = grid_data.get("body_id", grid_id)
			if not dynamic_grids.has(bid):
				dynamic_grids[bid] = []
			dynamic_grids[bid].append({"grid_id": grid_id, "data": grid_data})
		else:
			var planet_path: String = grid_data.get("planet_path", "")
			var planet: Node3D = get_tree().root.get_node_or_null(planet_path)
			if not planet:
				push_warning("[GridManager] No se encontró planeta '%s' al cargar grid '%s'" % [planet_path, grid_id])
				continue

			var grid := PlanetGrid.new()
			grid.deserialize(grid_id, planet, grid_data)
			_grids[grid_id] = grid
			if not _planet_grids.has(planet):
				_planet_grids[planet] = []
			_planet_grids[planet].append(grid)

	_repair_legacy_body_groups(dynamic_grids)

	var site_grids := {}
	for site: Dictionary in data.get("sites", []):
		for id in site.get("grid_ids", []):
			site_grids[str(id)] = true
	var dropped := 0

	for bid in dynamic_grids:
		var group: Array = dynamic_grids[bid]
		if _is_leftover_body(group, site_grids, not data.get("debris_marked", false)):
			dropped += 1
			continue
		var shared_body: DynamicGridBody = null

		for i in group.size():
			var entry: Dictionary = group[i]
			var grid_id: String = entry["grid_id"]
			var grid_data: Dictionary = entry["data"]

			var planet_path: String = grid_data.get("planet_path", "")
			var planet: Node3D = get_tree().root.get_node_or_null(planet_path)
			if not planet:
				push_warning("[GridManager] No se encontró planeta '%s' al cargar grid '%s'" % [planet_path, grid_id])
				continue

			var dyn := DynamicPlanetGrid.new()

			if i == 0:
				dyn.deserialize(grid_id, planet, grid_data, null)
				shared_body = dyn._body
			else:
				dyn.deserialize(grid_id, planet, grid_data, shared_body)

			_grids[grid_id] = dyn
			if not _planet_grids.has(planet):
				_planet_grids[planet] = []
			_planet_grids[planet].append(dyn)

	for grid_id in _grids:
		var grid: GridBase = _grids[grid_id]
		if grid is DynamicPlanetGrid and (grid as DynamicPlanetGrid)._body:
			(grid as DynamicPlanetGrid)._body.update_mass_from_grids()

	BlueprintSite.restore_all(get_tree(), data.get("sites", []))
	print("[GridManager] Restauradas %d grids en %.0f ms (%d cuerpos sobrantes descartados; formas por lotes: %s)" % [
		_grids.size(), (Time.get_ticks_usec() - t0) / 1000.0, dropped, "sí" if GridBase.batch_shapes else "no"])


## True si un cuerpo dinámico guardado no merece volver al mundo: vacío (se quedaban cayendo bajo
## el terreno para siempre), o un pedazo suelto sin props. Los pedazos se reconocen por la marca
## de rotura (hasta DERELICT_MAX_BLOCKS) y, solo en partidas anteriores a la marca ([legacy]), por
## tener menos bloques de los que una rotura deja con cuerpo propio y no estar anclados. Nunca se descarta
## un cuerpo sobre el que hay una obra.
static func _is_leftover_body(group: Array, site_grids: Dictionary, legacy: bool) -> bool:
	var blocks := 0
	var props := 0
	var anchored := false
	var from_split := false
	for entry: Dictionary in group:
		if site_grids.has(str(entry["grid_id"])):
			return false
		var grid_data: Dictionary = entry["data"]
		blocks += (grid_data.get("blocks", {}) as Dictionary).size()
		props += (grid_data.get("props", {}) as Dictionary).size()
		anchored = anchored or grid_data.has("anchor")
		from_split = from_split or grid_data.get("from_split", false)
	if props > 0:
		return false
	if blocks == 0:
		return true
	if from_split:
		return blocks <= DynamicGridBody.DERELICT_MAX_BLOCKS
	return legacy and blocks < DynamicGridBody.SPLIT_MIN_BLOCKS and not anchored


## El conversor antiguo daba al propietario el id de su grid y a las demás el id de la
## grid apuntada: un mismo barco se guardaba como varios cuerpos y se bloqueaba al cargar.
## Solo se reparan partidas antiguas, con pose y planeta idénticos y celdas que se tocan;
## los fragmentos separados y los cuerpos guardados con el formato corregido se conservan.
static func _repair_legacy_body_groups(groups: Dictionary) -> void:
	var poses := {}
	for body_id: String in groups:
		var entries: Array = groups[body_id]
		if entries.is_empty():
			continue
		var first: Dictionary = entries[0]["data"]
		var transform: Array = first.get("body_transform", [])
		if transform.size() != 12 or entries.any(func(entry: Dictionary) -> bool:
			return int(entry["data"].get("body_link_version", 0)) >= 1):
			continue
		var key := str(first.get("planet_path", "")) + "|" + JSON.stringify(transform)
		if not poses.has(key):
			poses[key] = []
		poses[key].append(body_id)
	var parents := {}
	for body_id: String in groups:
		parents[body_id] = body_id
	for ids: Array in poses.values():
		if ids.size() < 2:
			continue
		# Tablas por tamaño original: evita expandir bloques grandes en miles de subceldas.
		var cells_by_size := {}
		for body_id: String in ids:
			for entry: Dictionary in groups[body_id]:
				var data: Dictionary = entry["data"]
				var size := float(data.get("cell_size", 1.0))
				if size <= 0.0:
					continue
				if not cells_by_size.has(size):
					cells_by_size[size] = {}
				var table: Dictionary = cells_by_size[size]
				for key: String in data.get("blocks", {}):
					var parsed: Variant = GridBlueprint.parse_cell(key)
					if parsed == null:
						continue
					if not table.has(parsed):
						table[parsed] = []
					if not table[parsed].has(body_id):
						table[parsed].append(body_id)
		for fine_size: float in cells_by_size:
			var fine: Dictionary = cells_by_size[fine_size]
			for coarse_size: float in cells_by_size:
				var ratio := coarse_size / fine_size
				if ratio < 1.0 or not is_equal_approx(ratio, roundf(ratio)):
					continue
				var coarse: Dictionary = cells_by_size[coarse_size]
				for cell: Vector3i in fine:
					for offset: Vector3i in [Vector3i.ZERO, Vector3i.LEFT, Vector3i.RIGHT,
							Vector3i.UP, Vector3i.DOWN, Vector3i.FORWARD, Vector3i.BACK]:
						var point := Vector3(cell + offset) / ratio
						var target := Vector3i(floori(point.x), floori(point.y), floori(point.z))
						for other: String in coarse.get(target, []):
							for owner: String in fine[cell]:
								var a := _body_group_root(parents, owner)
								var b := _body_group_root(parents, other)
								if a != b:
									parents[b] = a
	var repaired := {}
	for body_id: String in groups:
		var root := _body_group_root(parents, body_id)
		if not repaired.has(root):
			repaired[root] = []
		for entry: Dictionary in groups[body_id]:
			var normalized := entry.duplicate()
			normalized["data"] = (entry["data"] as Dictionary).duplicate()
			normalized["data"]["body_id"] = root
			repaired[root].append(normalized)
	if repaired.size() != groups.size():
		print("[GridManager] Recuperada la unión de %d cuerpos de partidas anteriores." % (groups.size() - repaired.size()))
	groups.clear()
	groups.merge(repaired)


static func _body_group_root(parents: Dictionary, id: String) -> String:
	var root := id
	while parents[root] != root:
		root = parents[root]
	return root


func _ready() -> void:
	add_to_group(GameManager.SAVEABLE_GROUP)
	_init_uniform_buffers()


const MAX_WAKES := 8
const MAX_WAKE_POINTS := 512
# Holgura (m) de la esfera de culling de cada estela; ver dónde se construye.
const WAKE_BOUNDS_MARGIN := 12.0
# Opacidad de la espuma de estela recién nacida.
const WAKE_ALPHA := 0.35
const MAX_INTERIORS := 128
# Margen (m) alrededor del casco dentro del cual se activa la máscara de interiores.
const INTERIOR_MASK_MARGIN := 12.0
# Radio (m) alrededor de la cámara cuyas cajas entran en el presupuesto antes que ninguna otra.
const INTERIOR_NEAR_RADIUS := 24.0

## Interruptor de la espuma de estela, para aislar su coste en pantalla. Lo mueve el comando 'wake'.
var wake_enabled: bool = true
## Última cuenta de estelas y puntos subidos al shader; la lee el comando 'wake'.
var wake_stat_wakes: int = 0
var wake_stat_points: int = 0

var _wake_materials_active: Array = []
var _interior_materials_active: Array = []
var _interior_counts: Dictionary = {}
var _interior_overflow_warned: bool = false

# Buffers de uniforms reutilizados entre frames: el shader solo lee las primeras 'count'
# entradas, así que la cola obsoleta no molesta y evitamos realojarlos 60 veces por segundo.
var _interior_centers := PackedVector4Array()
var _interior_axis_x := PackedVector4Array()
var _interior_axis_y := PackedVector4Array()
var _interior_axis_z := PackedVector4Array()
var _wake_points_buf := PackedVector4Array()
var _wake_alphas_buf := PackedFloat32Array()
var _wake_bounds_buf := PackedVector4Array()
var _wake_ranges_buf := PackedVector2Array()


func _init_uniform_buffers() -> void:
	_interior_centers.resize(MAX_INTERIORS)
	_interior_axis_x.resize(MAX_INTERIORS)
	_interior_axis_y.resize(MAX_INTERIORS)
	_interior_axis_z.resize(MAX_INTERIORS)
	_wake_points_buf.resize(MAX_WAKE_POINTS)
	_wake_alphas_buf.resize(MAX_WAKE_POINTS)
	_wake_bounds_buf.resize(MAX_WAKES)
	_wake_ranges_buf.resize(MAX_WAKES)


## Segundos sin ediciones antes de comprobar si una estructura estática se ha quedado sin apoyo
## (coalesce de ráfagas: un impacto quita decenas de bloques de golpe).
const COLLAPSE_DEBOUNCE := 0.4
## Cuánto alcanza a sostener cada unidad de tamaño lineal de la cimentación: el alcance del
## voladizo es √(apoyos) · esto. Súbelo y las estructuras aguantan con menos suelo debajo.
const COLLAPSE_SPAN_PER_ANCHOR := 2.5
## Suelo del alcance, para que un cobertizo con cuatro apoyos no quede con margen cero.
const COLLAPSE_MIN_SPAN := 3

var _collapse_pending: Dictionary = {}
## Solo un análisis de apoyo en vuelo a la vez: son raros y así no hay que casar resultados con
## grupos. Lo que quede pendiente se recoge en cuanto vuelve el que está corriendo.
var _collapse_running: bool = false
var _collapse_task_id: int = -1
var _collapse_group: Array = []
var _collapse_versions := PackedInt32Array()


## Celdas que se miran hacia arriba desde lo excavado, además del radio del agujero.
const DIG_COLLAPSE_REACH := 3

## Los dos ejes de grid perpendiculares a un eje unitario. A mano y no con un producto vectorial:
## Vector3i no tiene cross() (ni dot()), y es un error que solo salta en tiempo de ejecución.
static func _perpendicular_axes(axis: Vector3i) -> Array:
	if axis.x != 0:
		return [Vector3i(0, 1, 0), Vector3i(0, 0, 1)]
	if axis.y != 0:
		return [Vector3i(1, 0, 0), Vector3i(0, 0, 1)]
	return [Vector3i(1, 0, 0), Vector3i(0, 1, 0)]


## Marca una grid estática para revisar si parte de ella ha quedado en el aire.
func mark_collapse_check(grid: PlanetGrid) -> void:
	if grid and grid.grid_id != "":
		_collapse_pending[grid.grid_id] = COLLAPSE_DEBOUNCE


## Revisa el derrumbe de las estructuras que tuvieran bloques justo encima de un punto excavado.
## Picar el terreno no emite block_removed, así que sin esto a un edificio se le pueden minar los
## cimientos y se queda flotando hasta que además le rompan un bloque suyo.
func mark_collapse_checks_near(world_pos: Vector3, radius: float) -> void:
	for grid: GridBase in _grids.values():
		if not (grid is PlanetGrid) or grid.get_block_count() == 0:
			continue
		var static_grid := grid as PlanetGrid
		if _collapse_pending.has(static_grid.grid_id):
			continue

		# Solo interesa lo que estaba APOYADO en lo excavado, así que se mira hacia arriba desde
		# el agujero. Se sondean nueve columnas, no una: cavas al lado de un muro, no debajo.
		var up_step := static_grid.up_cell()
		var sides := _perpendicular_axes(up_step)
		var side_a: Vector3i = sides[0]
		var side_b: Vector3i = sides[1]
		var base := static_grid.world_to_cell(world_pos)
		var reach := DIG_COLLAPSE_REACH + int(ceil(radius / static_grid.cell_size))

		for a in [-1, 0, 1]:
			for b in [-1, 0, 1]:
				var column : Vector3i = base + side_a * a + side_b * b
				for i in range(reach + 1):
					if static_grid.has_block(column + up_step * i):
						mark_collapse_check(static_grid)
						break


## Cada cuánto (s) se mira qué cuerpos dinámicos están lejos de todos los jugadores.
const FAR_FREEZE_INTERVAL := 0.5
var _far_freeze_timer: float = 0.0


func _physics_process(delta: float) -> void:
	_process_collapse_checks(delta)

	var bodies := get_tree().get_nodes_in_group("dynamic_grid_body")
	_far_freeze_timer -= delta
	if _far_freeze_timer <= 0.0:
		_far_freeze_timer = FAR_FREEZE_INTERVAL
		_update_far_freeze(bodies)
	if bodies.is_empty() and _interior_materials_active.is_empty():
		return
	_update_interior_uniforms(bodies)


## Congela los cuerpos a más de FAR_FREEZE_DISTANCE del jugador más cercano y despierta los que
## vuelven a menos de FAR_WAKE_DISTANCE (DynamicGridBody.set_far_frozen). Sin jugadores, nada.
func _update_far_freeze(bodies: Array) -> void:
	var players := get_tree().get_nodes_in_group("player")
	if players.is_empty():
		return
	var freeze_sq := DynamicGridBody.FAR_FREEZE_DISTANCE * DynamicGridBody.FAR_FREEZE_DISTANCE
	var wake_sq := DynamicGridBody.FAR_WAKE_DISTANCE * DynamicGridBody.FAR_WAKE_DISTANCE
	var idle_freeze_sq := DynamicGridBody.IDLE_FREEZE_DISTANCE * DynamicGridBody.IDLE_FREEZE_DISTANCE
	var idle_wake_sq := DynamicGridBody.IDLE_WAKE_DISTANCE * DynamicGridBody.IDLE_WAKE_DISTANCE
	for node in bodies:
		var body := node as DynamicGridBody
		if body == null or not body.is_inside_tree() or body.is_queued_for_deletion():
			continue
		var nearest := INF
		for player: Node3D in players:
			nearest = minf(nearest, player.global_position.distance_squared_to(body.global_position))
		if body.far_frozen:
			# Congelado no se sabe si sigue parado: despierta con el umbral con el que se durmió.
			var wake: float = idle_wake_sq if body.get_meta(&"idle_frozen", false) else wake_sq
			if nearest < wake:
				body.set_far_frozen(false)
		elif nearest > freeze_sq:
			body.set_meta(&"idle_frozen", false)
			body.set_far_frozen(true)
		elif nearest > idle_freeze_sq and body.is_idle_for_freeze():
			body.set_meta(&"idle_frozen", true)
			body.set_far_frozen(true)


func _process_collapse_checks(delta: float) -> void:
	if _collapse_pending.is_empty():
		return
	for grid_id: String in _collapse_pending.keys():
		var left: float = _collapse_pending[grid_id] - delta
		if left > 0.0:
			_collapse_pending[grid_id] = left
			continue
		_collapse_pending[grid_id] = 0.0
		if _collapse_running:
			continue
		_collapse_pending.erase(grid_id)
		_start_collapse_check(grid_id)


## Lanza el análisis de apoyo de una estructura. Va sobre el GRUPO de grids alineadas y no sobre
## una sola: una estructura multi-size es una sola cosa y sus trozos se sostienen entre sí. Los
## anclajes se sondean aquí porque son raycasts y necesitan el espacio de físicas; el BFS, que es
## lo que escala con el tamaño, se va al worker.
func _start_collapse_check(grid_id: String) -> void:
	var source: PlanetGrid = _grids.get(grid_id, null) as PlanetGrid
	if not source or source.get_block_count() == 0:
		return

	var group: Array = []
	for grid: GridBase in get_grid_group(grid_id):
		if grid is PlanetGrid:
			group.append(grid)
	if group.is_empty():
		return

	var grids_data: Array = []
	var anchors: Array = []
	_collapse_versions.resize(group.size())
	for i in group.size():
		var grid: PlanetGrid = group[i]
		_collapse_versions[i] = grid.edit_version
		grids_data.append(GridSplitAnalyzer.support_data(grid))
		var probe: Dictionary = grid.compute_anchor_cells()
		# Sin poder consultar el terreno no se decide nada: cero apoyos significaría "no lo sé" y
		# con eso se derrumban edificios enteros. Se abandona la revisión; la próxima baja de
		# bloque volverá a marcarla, sin quedarse reintentando en bucle mientras tanto.
		if not probe["ok"]:
			return
		anchors.append(probe["cells"])

	_collapse_group = group
	_collapse_running = true
	_collapse_task_id = WorkerThreadPool.add_task(
		_run_collapse_analysis.bind(grids_data, anchors), false, "GridCollapseAnalysis")


func _run_collapse_analysis(grids_data: Array, anchors: Array) -> void:
	# Aquí solo se llega con todos los sondeos válidos, así que cero apoyos sí es concluyente.
	var falling := GridSplitAnalyzer.analyze_support(grids_data, anchors, COLLAPSE_MIN_SPAN,
		COLLAPSE_SPAN_PER_ANCHOR, true)
	call_deferred("_apply_collapse", falling)


## Convierte en dinámico todo lo que el análisis dejó sin apoyo.
func _apply_collapse(falling: Array) -> void:
	if _collapse_task_id >= 0:
		WorkerThreadPool.wait_for_task_completion(_collapse_task_id)
		_collapse_task_id = -1
	_collapse_running = false

	var group := _collapse_group
	_collapse_group = []
	if falling.is_empty() or group.is_empty():
		return

	# La estructura pudo cambiar mientras el worker trabajaba. Basta comparar versiones de edición:
	# si alguna cambió, el reparto es viejo y se vuelve a encolar en vez de aplicarse a ciegas.
	for i in group.size():
		var grid: PlanetGrid = group[i]
		if not _grids.has(grid.grid_id) or _grids[grid.grid_id] != grid 				or i >= _collapse_versions.size() or grid.edit_version != _collapse_versions[i]:
			mark_collapse_check(group[0])
			return

	var world_xform: Transform3D = group[0].get_grid_world_transform()
	for piece: Dictionary in falling:
		_collapse_piece(group, piece, world_xform)


## Pasa los bloques de un trozo sin apoyo a un DynamicGridBody nuevo, que nace en el transform de
## la estructura estática para conservar las coordenadas de grid. Aquí no vale re-emparentar como
## en la separación de cascos: los bloques estáticos son StaticBody3D hijos del planeta y el lado
## dinámico quiere CollisionShape3D hijos del cuerpo, así que hay que recrearlos.
func _collapse_piece(group: Array, piece: Dictionary, world_xform: Transform3D) -> void:
	var body_id := _generate_id()

	var body := DynamicGridBody.new()
	body.name = "DynGrid_%s" % body_id
	body.planet_node = group[0].planet_node
	body.spawned_from_split = true
	body.mass = DynamicGridBody.MIN_MASS
	body.gravity_scale = 0.0
	body.set_meta("grid_id", body_id)
	group[0].planet_node.get_tree().current_scene.add_child(body)
	body.global_transform = world_xform

	var owns_body := true
	for entry: Dictionary in piece["groups"]:
		var static_grid: PlanetGrid = group[entry["grid_index"]]

		var dyn := DynamicPlanetGrid.new()
		dyn.grid_id = body_id if owns_body else _generate_id()
		dyn.body_id = body_id
		dyn.planet_node = static_grid.planet_node
		dyn.cell_size = static_grid.cell_size
		dyn.mesh_materials = static_grid.mesh_materials.duplicate()
		dyn.source_blueprint = static_grid.source_blueprint.duplicate()
		dyn._body = body
		dyn._owns_body = owns_body
		owns_body = false

		var moving: Dictionary = {}
		for cell: Vector3i in entry["cells"]:
			moving[cell] = true

		static_grid.begin_batch_edit()
		dyn.begin_batch_edit()

		for key: String in static_grid.get_prop_keys_in_cells(moving):
			var prop_info := static_grid.detach_prop(key)
			var prop_node: Node3D = prop_info["node"]
			if prop_node and is_instance_valid(prop_node):
				prop_node.queue_free()
			dyn.place_prop(prop_info["cell"], prop_info["face"], prop_info["item_id"],
				prop_info["local_transform"], prop_info.get("state", {}))

		for cell: Vector3i in entry["cells"]:
			_migrate_cell_to_dynamic(static_grid, dyn, body, cell)

		dyn.end_batch_edit()
		static_grid.end_batch_edit()

		_register_grid(dyn, dyn.planet_node, dyn.grid_id)
		body.register_grid(dyn)
		dyn.block_placed.connect(body.on_block_placed.bind(dyn))
		dyn.block_removed.connect(body.on_block_removed.bind(dyn))

	body.update_mass_from_grids()
	print("[GridManager] Derrumbe: %d bloques sin apoyo pasan a '%s'" % [piece["count"], body_id])
	if body.is_loose_debris(DynamicGridBody.DERELICT_MAX_BLOCKS):
		body.fade_out()


## Mueve una celda de una grid estática a una dinámica, recreando su nodo de colisión.
func _migrate_cell_to_dynamic(static_grid: PlanetGrid, dyn: DynamicPlanetGrid,
	body: DynamicGridBody, cell: Vector3i) -> void:

	var info := static_grid.detach_block(cell)
	if info.is_empty():
		return
	# Copia antes de tocarlo: un hilo de mallado (ChunkMeshJobs) puede estar leyendo el de la estática.
	info = info.duplicate()

	var old_node: Node3D = info["node"]
	var local_xform := Transform3D(info["rotation_basis"], Vector3(cell) * static_grid.cell_size)
	if old_node and is_instance_valid(old_node):
		local_xform = body.global_transform.affine_inverse() * old_node.global_transform
		old_node.queue_free()

	var new_node: Node3D = null
	if not ChunkMeshBuilder._is_solid(info["block_id"]):
		var block_data: BlockData = GridBase.block_data_for_info(info)
		if block_data:
			new_node = dyn._make_block_wrapper(cell, block_data.for_material(info.get("material_id", "")), info["rotation_basis"], local_xform)
			dyn._apply_collision_mirror(new_node, info)
			body.add_child(new_node)

	info["node"] = new_node
	dyn.attach_block(cell, info)


## La estela se empuja por frame renderizado y no de física: el casco se dibuja con la transform
## interpolada, y a ritmo de física la estela iba un paso por detrás, tanto más cuanto más rápido.
func _process(_delta: float) -> void:
	if not wake_enabled:
		for mat in _wake_materials_active:
			if is_instance_valid(mat):
				mat.set_shader_parameter("wake_count", 0)
		_wake_materials_active = []
		wake_stat_wakes = 0
		wake_stat_points = 0
		return
	var bodies := get_tree().get_nodes_in_group("dynamic_grid_body")
	if bodies.is_empty() and _wake_materials_active.is_empty():
		return
	_update_wake_uniforms(bodies)

## Copia las cajas de compartimentos secos de los DynamicGridBody al agua de su planeta:
## dentro el shader descarta el agua; lo inundado no se empuja y el océano entra normal.
func _update_interior_uniforms(bodies: Array) -> void:
	var per_mat: Dictionary = {}
	for node in bodies:
		var body := node as DynamicGridBody
		if not body or not body.planet_node or not body.planet_node.planet.has_water:
			continue
		var mat := body.planet_node.water_sphere.mesh_manager.default_material as ShaderMaterial
		if not mat:
			continue
		if not per_mat.has(mat):
			per_mat[mat] = []
		per_mat[mat].append(body)

	for mat in _interior_materials_active:
		if is_instance_valid(mat) and not per_mat.has(mat):
			mat.set_shader_parameter("interior_count", 0)
			_interior_counts.erase(mat)
	_interior_materials_active = per_mat.keys()

	var camera := get_viewport().get_camera_3d()

	for mat: ShaderMaterial in per_mat:
		var count := 0
		for body: DynamicGridBody in per_mat[mat]:
			if count >= MAX_INTERIORS:
				break
			# El bucle del shader se paga por píxel: solo con la cámara a bordo o pegada al casco.
			if camera and not body.contains_point(camera.global_position, INTERIOR_MASK_MARGIN):
				continue
			var xf := body.global_transform
			var boxes: Array = body.get_dry_interior_boxes()

			# El presupuesto se gasta primero en las cajas que rodean a la cámara: si sobran
			# cajas, lo que se cae es interior lejano y no la sala donde estás mirando.
			if camera:
				var cam_local: Vector3 = xf.affine_inverse() * camera.global_position
				var near_r2: float = INTERIOR_NEAR_RADIUS * INTERIOR_NEAR_RADIUS
				count = _push_interior_boxes(boxes, xf, cam_local, near_r2, true, count)
				count = _push_interior_boxes(boxes, xf, cam_local, near_r2, false, count)
			else:
				count = _push_interior_boxes(boxes, xf, Vector3.ZERO, -1.0, false, count)

			if boxes.size() > MAX_INTERIORS and not _interior_overflow_warned:
				_interior_overflow_warned = true
				push_warning("[GridManager] '%s' tiene %d cajas de interior seco y MAX_INTERIORS es %d: la máscara del agua se trunca." % [body.name, boxes.size(), MAX_INTERIORS])

		# Con la cámara lejos de todo casco (el caso normal) no hay nada que empujar y el
		# contador ya está a cero: ni un set_shader_parameter por frame.
		if count == 0 and _interior_counts.get(mat, 0) == 0:
			continue
		_interior_counts[mat] = count

		mat.set_shader_parameter("interior_count", count)
		if count == 0:
			continue
		mat.set_shader_parameter("interior_center", _interior_centers)
		mat.set_shader_parameter("interior_axis_x", _interior_axis_x)
		mat.set_shader_parameter("interior_axis_y", _interior_axis_y)
		mat.set_shader_parameter("interior_axis_z", _interior_axis_z)

## Vuelca cajas de interior seco en los buffers de uniforms. Con near_pass true entran solo las
## que están a menos de near_r2 (distancia al cuerpo de la caja, en espacio local) de la cámara,
## y de cerca a lejos: si el presupuesto se agota, lo que se cae es interior lejano y no la sala
## que estás mirando. Con false, solo el resto. Devuelve el nuevo count.
func _push_interior_boxes(boxes: Array, xf: Transform3D, cam_local: Vector3, near_r2: float,
		near_pass: bool, count: int) -> int:
	var near_first: Array = []
	for box: Dictionary in boxes:
		if count >= MAX_INTERIORS:
			break
		var pos: Vector3 = box["pos"]
		var half: Vector3 = box["half"]
		var d: Vector3 = ((cam_local - pos).abs() - half).max(Vector3.ZERO)
		var d2 := d.length_squared()
		if (d2 <= near_r2) != near_pass:
			continue
		if not near_pass:
			count = _push_interior_box(box, xf, count)
			continue
		near_first.append({"d2": d2, "box": box})

	near_first.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["d2"] < b["d2"])
	for entry: Dictionary in near_first:
		if count >= MAX_INTERIORS:
			break
		count = _push_interior_box(entry["box"], xf, count)
	return count


## Escribe una caja (body-local) en la ranura `count` de los uniforms y devuelve la siguiente.
func _push_interior_box(box: Dictionary, xf: Transform3D, count: int) -> int:
	var half: Vector3 = box["half"]
	var c: Vector3 = xf * (box["pos"] as Vector3)
	_interior_centers[count] = Vector4(c.x, c.y, c.z, 0.0)
	_interior_axis_x[count] = Vector4(xf.basis.x.x, xf.basis.x.y, xf.basis.x.z, half.x)
	_interior_axis_y[count] = Vector4(xf.basis.y.x, xf.basis.y.y, xf.basis.y.z, half.y)
	_interior_axis_z[count] = Vector4(xf.basis.z.x, xf.basis.z.y, xf.basis.z.z, half.z)
	return count + 1


## Copia los puntos de estela de todos los DynamicGridBody a los uniforms del agua de su planeta.
func _update_wake_uniforms(bodies: Array) -> void:
	var now := Time.get_ticks_msec() / 1000.0
	var per_mat: Dictionary = {}

	for node in bodies:
		var body := node as DynamicGridBody
		if not body or not body.planet_node or body.get_wake_points().is_empty():
			continue
		if not body.planet_node.planet.has_water:
			continue
		var mat := body.planet_node.water_sphere.mesh_manager.default_material as ShaderMaterial
		if not mat:
			continue
		if not per_mat.has(mat):
			per_mat[mat] = []
		per_mat[mat].append(body)

	for mat in _wake_materials_active:
		if is_instance_valid(mat) and not per_mat.has(mat):
			mat.set_shader_parameter("wake_count", 0)
	_wake_materials_active = per_mat.keys()

	for mat: ShaderMaterial in per_mat:
		var wake_i := 0
		var point_i := 0
		for body: DynamicGridBody in per_mat[mat]:
			if wake_i >= MAX_WAKES or point_i >= MAX_WAKE_POINTS:
				break
			var planet_pos: Vector3 = body.planet_node.global_pos
			var start := point_i
			var bmin := Vector3.INF
			var bmax := -Vector3.INF

			var points: Array = body.get_wake_points()
			# La cabeza se recoloca donde el casco se está dibujando este frame; el resto ya está
			# quieto en el mar y no necesita interpolarse.
			var head_offset: Vector3 = body.get_wake_head_offset()
			var head_i: int = points.size() - 1

			for pi in points.size():
				if point_i >= MAX_WAKE_POINTS:
					break
				var p: Dictionary = points[pi]
				var age: float = clampf((now - p["birth"]) / DynamicGridBody.WAKE_LIFETIME, 0.0, 1.0)
				var offset: Vector3 = p["offset"]
				if pi == head_i and not head_offset.is_zero_approx():
					offset = head_offset
					age = 0.0
				var world: Vector3 = planet_pos + offset
				var radius: float = p["width"] * (1.0 + age * 1.5)
				_wake_points_buf[point_i] = Vector4(world.x, world.y, world.z, radius)
				_wake_alphas_buf[point_i] = (1.0 - smoothstep(0.2, 1.0, age)) * WAKE_ALPHA
				bmin = bmin.min(world - Vector3.ONE * radius)
				bmax = bmax.max(world + Vector3.ONE * radius)
				point_i += 1

			if point_i == start:
				continue
			var center := (bmin + bmax) * 0.5
			_wake_ranges_buf[wake_i] = Vector2(start, point_i - start)
			# Margen para la ola: los puntos viven en el radio de reposo y los píxeles del agua en la
			# superficie desplazada, así que sin él el culling se come la estela entera con oleaje.
			_wake_bounds_buf[wake_i] = Vector4(center.x, center.y, center.z,
				(bmax - center).length() + WAKE_BOUNDS_MARGIN)
			wake_i += 1

		wake_stat_wakes = wake_i
		wake_stat_points = point_i
		mat.set_shader_parameter("wake_count", wake_i)
		if wake_i == 0:
			continue
		mat.set_shader_parameter("wake_bounds", _wake_bounds_buf)
		mat.set_shader_parameter("wake_ranges", _wake_ranges_buf)
		mat.set_shader_parameter("wake_points", _wake_points_buf)
		mat.set_shader_parameter("wake_alphas", _wake_alphas_buf)


## true si el punto está dentro de un compartimento SECO de algún barco: ahí el agua no
## existe (mismo criterio que la máscara del océano). En un compartimento inundado hay
## océano real y sí se nada.
func is_point_in_dry_interior(point: Vector3) -> bool:
	for node in get_tree().get_nodes_in_group("dynamic_grid_body"):
		var body := node as DynamicGridBody
		if body and body.contains_point(point) and body.is_point_in_dry_interior(point):
			return true
	return false


## Convierte una PlanetGrid estática (y sus alineadas) a dinámicas; devuelve las nuevas grids.
func convert_to_dynamic(grid_id: String) -> Array:
	var source: PlanetGrid = _grids.get(grid_id, null) as PlanetGrid
	if source.get_block_count() == 0:
		return []

	var planet := source.planet_node

	var aligned: Array[PlanetGrid] = []
	for grid: GridBase in get_grids_for_planet(planet):
		if grid is PlanetGrid and grid.is_same_origin_basis(source):
			# Con ella van las vacías de una obra: lo que falta por poner tiene que ir en el barco.
			if grid == source:
				aligned.push_front(source)
			elif grid.get_block_count() > 0 or not BlueprintSite.cells_on(grid).is_empty():
				aligned.append(grid as PlanetGrid)

	if aligned.is_empty():
		return []

	var grid_world_xform := source.get_grid_world_transform()
	var shared_body := DynamicGridBody.new()
	shared_body.set_meta("grid_id", grid_id)
	shared_body.name = "DynGrid_%s" % grid_id
	shared_body.planet_node = planet
	shared_body.mass = DynamicGridBody.MIN_MASS
	shared_body.gravity_scale = 0.0
	shared_body.set_meta("grid_id", grid_id)
	planet.get_tree().current_scene.add_child(shared_body)
	shared_body.global_transform = grid_world_xform

	var result: Array = []

	for i in aligned.size():
		var static_grid: PlanetGrid = aligned[i]
		var sid: String = static_grid.grid_id
		var dyn := DynamicPlanetGrid.new()

		if i == 0:
			dyn._body = shared_body
			dyn._owns_body = true
			dyn.grid_id = sid
			dyn.body_id = shared_body.get_meta("grid_id")
			dyn.planet_node = planet
			dyn.cell_size = static_grid.cell_size
			dyn.mesh_materials = static_grid.mesh_materials
			_migrate_blocks_to_dynamic(dyn, static_grid, shared_body)
			dyn.block_placed.connect(shared_body.on_block_placed.bind(dyn))
			dyn.block_removed.connect(shared_body.on_block_removed.bind(dyn))
		else:
			dyn.setup_from_static_shared(sid, planet, static_grid, shared_body)
		dyn.source_blueprint = static_grid.source_blueprint

		_grids[sid] = dyn
		if _planet_grids.has(planet):
			var arr: Array = _planet_grids[planet]
			var idx := arr.find(static_grid)
			if idx >= 0:
				arr[idx] = dyn
			else:
				arr.append(dyn)

		result.append(dyn)

	shared_body.update_mass_from_grids()

	var total_blocks := 0
	for dyn in result:
		total_blocks += dyn.get_block_count()
	print("[GridManager] Convertidas %d grids alineadas a dinámicas (%d bloques total)" % [result.size(), total_blocks])
	return result


func _migrate_blocks_to_dynamic(dyn: DynamicPlanetGrid, static_grid: PlanetGrid, body: DynamicGridBody) -> void:
	# Las formas entran en el cuerpo sin que Jolt rehaga su compuesto con cada una (GridBase.hold_shapes).
	dyn._begin_shape_edit()
	var all_blocks := static_grid.get_all_blocks()
	for grid_pos: Vector3i in all_blocks:
		var info: Dictionary = all_blocks[grid_pos]
		var old_node: Node3D = info["node"]

		var local_xform := Transform3D.IDENTITY
		if old_node and is_instance_valid(old_node):
			local_xform = body.global_transform.affine_inverse() * old_node.global_transform

		var block_data: BlockData = GridBase.block_data_for_info(info)
		if not block_data:
			continue

		var rotation_basis: Basis = info.get("rotation_basis", Basis.IDENTITY)
		var col: Node3D = null
		if not ChunkMeshBuilder._is_solid(block_data.block_id):
			col = dyn._make_block_wrapper(grid_pos, block_data.for_material(info.get("material_id", "")), rotation_basis, local_xform, info.get("material_id", ""))
			dyn._apply_collision_mirror(col, info)
			body.add_child(col)

		var preserved := info.duplicate()
		preserved["node"] = col
		dyn._blocks[grid_pos] = preserved

	dyn._migrate_props_from(static_grid)
	static_grid.clear()
	body.register_grid(dyn)
	dyn.rebuild_mesh()
	dyn._end_shape_edit()

func _register_grid(grid: GridBase, planet: Node3D, grid_id: String) -> void:
	if not _planet_grids.has(planet):
		_planet_grids[planet] = []
	_planet_grids[planet].append(grid)
	_grids[grid_id] = grid

func _generate_id() -> String:
	var grid_id := "grid_%d" % _next_id
	_next_id += 1

	return grid_id

## Id nuevo para una grid creada en tiempo de ejecución (una pieza desprendida de un casco roto).
## El id hay que pedirlo ANTES de poner bloques: los colliders llevan grid_id en sus metadatos.
func generate_grid_id() -> String:
	return _generate_id()

## Da de alta una grid ya construida por otro sistema, con su grid_id ya asignado.
func register_runtime_grid(grid: GridBase, planet: Node3D) -> void:
	_register_grid(grid, planet, grid.grid_id)

## Crea una grid alineada al origin/basis de otra grid existente.
func create_grid_aligned(planet: Node3D, ref_grid: GridBase, target_cell: float) -> GridBase:
	if ref_grid is DynamicPlanetGrid:
		var dyn_ref := ref_grid as DynamicPlanetGrid
		var grid := DynamicPlanetGrid.new()
		var grid_id := _generate_id()
		grid.grid_id = grid_id
		grid.planet_node = planet
		grid.cell_size = target_cell
		grid._body = dyn_ref._body
		grid._owns_body = false
		grid.body_id = dyn_ref.body_id
		dyn_ref._body.register_grid(grid)
		_register_grid(grid, planet, grid_id)
		grid.block_placed.connect(dyn_ref._body.on_block_placed.bind(grid))
		grid.block_removed.connect(dyn_ref._body.on_block_removed.bind(grid))
		return grid
	else:
		var grid := PlanetGrid.new()
		var grid_id := _generate_id()
		grid.setup_aligned(grid_id, planet, (ref_grid as PlanetGrid).origin_local, (ref_grid as PlanetGrid).basis_local, target_cell)
		_register_grid(grid, planet, grid_id)
		return grid

## Crea una nueva grid anclada a un planeta (origin/basis en mundo se convierten a local).
func create_grid(planet: Node3D, origin_world: Vector3, basis_world: Basis, cell_size: float = 1.0) -> GridBase:
	var grid := PlanetGrid.new()
	var grid_id = _generate_id()

	var reference := find_any_nearest_grid(planet, origin_world)

	if reference:
		grid.setup_aligned(grid_id, planet, reference.origin_local, reference.basis_local, cell_size)
	else:
		grid.setup(grid_id, planet, origin_world, basis_world, cell_size)

	_register_grid(grid, planet, grid_id)
	print("[GridManager] Grid '%s' creada en planeta '%s' (total: %d)" % [grid_id, planet.name, _grids.size()])
	return grid


## Crea una grid en una pose exacta, sin alinearla a ninguna grid cercana (para instanciar
## blueprints, donde la pose la decide quien lo coloca y no el vecindario).
func create_grid_exact(planet: Node3D, origin_world: Vector3, basis_world: Basis, cell_size: float = 1.0) -> GridBase:
	var grid := PlanetGrid.new()
	var grid_id := _generate_id()
	grid.setup(grid_id, planet, origin_world, basis_world, cell_size)
	_register_grid(grid, planet, grid_id)
	return grid


## Todas las grids que forman la misma estructura que 'grid_id': las que comparten cuerpo
## dinámico, o las estáticas con el mismo origin/basis (los distintos cell_size de un barco).
func get_grid_group(grid_id: String) -> Array:
	var source: GridBase = _grids.get(grid_id, null)
	if not source:
		return []

	var group: Array = []
	for grid: GridBase in get_grids_for_planet(source.planet_node):
		if grid == source or grid.is_same_origin_basis(source):
			group.append(grid)
	return group


## Resumen del grupo de grids para la UI: bloques, props, dimensiones en metros y, si es
## dinámico, masa e inundación. Devuelve {} si el id no existe.
func get_group_stats(grid_id: String) -> Dictionary:
	var group := get_grid_group(grid_id)
	if group.is_empty():
		return {}

	var blocks := 0
	var props := 0
	var volume := 0.0
	var cells: Array = []
	var min_m := Vector3.INF
	var max_m := -Vector3.INF

	for grid: GridBase in group:
		blocks += grid.get_block_count()
		props += grid.get_all_props().size()
		volume += grid.get_total_volume()
		if not cells.has(grid.cell_size):
			cells.append(grid.cell_size)
		for grid_pos: Vector3i in grid.get_all_blocks():
			var corner := Vector3(grid_pos) * grid.cell_size
			min_m = min_m.min(corner)
			max_m = max_m.max(corner + Vector3.ONE * grid.cell_size)
	cells.sort()

	var stats := {
		"grid_id": grid_id,
		"grids": group.size(),
		"blocks": blocks,
		"props": props,
		"volume": volume,
		"cell_sizes": cells,
		"size": (max_m - min_m) if blocks > 0 else Vector3.ZERO,
		"planet": group[0].planet_node.name if group[0].planet_node else "?",
		"dynamic": group[0] is DynamicPlanetGrid,
	}

	if group[0] is DynamicPlanetGrid:
		var body: DynamicGridBody = (group[0] as DynamicPlanetGrid)._body
		if body and is_instance_valid(body):
			stats["body_id"] = (group[0] as DynamicPlanetGrid).body_id
			stats["mass"] = body.mass
			stats["flood"] = body.get_flood_state()

	return stats


## Elimina el grupo entero al que pertenece grid_id y devuelve cuántas grids se han borrado.
## La grid propietaria del DynamicGridBody va la última: al limpiarse libera el cuerpo, y las
## hermanas se quedarían apuntando a un nodo muerto.
func remove_grid_group(grid_id: String) -> int:
	var group := get_grid_group(grid_id)
	var owner_grid: GridBase = null
	var removed := 0

	for grid: GridBase in group:
		if grid is DynamicPlanetGrid and (grid as DynamicPlanetGrid)._owns_body:
			owner_grid = grid
			continue
		if remove_grid(grid.grid_id):
			removed += 1

	if owner_grid and remove_grid(owner_grid.grid_id):
		removed += 1

	return removed


## Elimina una grid y todos sus bloques.
func remove_grid(grid_id: String) -> bool:
	if not _grids.has(grid_id):
		return false

	var grid: GridBase = _grids[grid_id]
	grid.clear()

	if _planet_grids.has(grid.planet_node):
		var arr: Array = _planet_grids[grid.planet_node]
		arr.erase(grid)
		if arr.is_empty():
			_planet_grids.erase(grid.planet_node)

	_grids.erase(grid_id)
	print("[GridManager] Grid '%s' eliminada (total: %d)" % [grid_id, _grids.size()])
	return true

## True si un bloque de cell_size en grid_pos solapa con bloques de otra grid del planeta.
## Como las grids comparadas comparten origin/basis, consulta solo el rango de celdas de la
## otra grid que cubre el bloque nuevo, en vez de escanear todos sus bloques.
func check_overlap(planet: Node3D, grid_pos: Vector3i, cell_size: float, source_grid: GridBase) -> bool:
	var eps := 0.001
	var min_a := Vector3(grid_pos) * cell_size
	var max_a := min_a + Vector3.ONE * cell_size

	for grid: GridBase in get_grids_for_planet(planet):
		if grid == source_grid:
			continue
		if not grid.is_same_origin_basis(source_grid):
			continue

		var lo := Vector3i(
			floori((min_a.x + eps) / grid.cell_size),
			floori((min_a.y + eps) / grid.cell_size),
			floori((min_a.z + eps) / grid.cell_size)
		)
		var hi := Vector3i(
			ceili((max_a.x - eps) / grid.cell_size) - 1,
			ceili((max_a.y - eps) / grid.cell_size) - 1,
			ceili((max_a.z - eps) / grid.cell_size) - 1
		)

		for x in range(lo.x, hi.x + 1):
			for y in range(lo.y, hi.y + 1):
				for z in range(lo.z, hi.z + 1):
					if grid.has_block(Vector3i(x, y, z)):
						return true

	return false


## Obtiene una grid por ID.
func get_grid(grid_id: String) -> GridBase:
	return _grids.get(grid_id, null)


## Todas las grids, de todos los planetas.
func get_all_grids() -> Array:
	return _grids.values()


## Obtiene todas las grids de un planeta.
func get_grids_for_planet(planet: Node3D) -> Array:
	return _planet_grids.get(planet, [])

func find_any_nearest_grid(planet: Node3D, world_pos: Vector3, max_dist: float = -1.0) -> GridBase:
	if max_dist < 0:
		max_dist = snap_distance

	var grids: Array = get_grids_for_planet(planet)
	var best_grid: GridBase = null
	var best_dist: float = max_dist

	for grid in grids:
		var dist: float = grid.distance_to(world_pos)
		if dist < best_dist:
			best_dist = dist
			best_grid = grid

	return best_grid

func find_nearest_grid(planet: Node3D, world_pos: Vector3, target_cell_size: float, required_basis: Basis = Basis.IDENTITY, check_basis: bool = false) -> PlanetGrid:
	var best: GridBase = null
	var best_dist := INF
	var max_dist := target_cell_size * MAX_REUSE_CELLS

	for grid: GridBase in get_grids_for_planet(planet):
		if not is_equal_approx(grid.cell_size, target_cell_size):
			continue

		var dist := grid.distance_to(world_pos)

		if dist > max_dist:
			continue

		if check_basis and not _basis_aligned(grid.get_basis_world(), required_basis):
			continue

		if dist < best_dist:
			best_dist = dist
			best = grid

	return best


## Comprueba si dos bases están alineadas (cada eje apunta ±igual).
static func _basis_aligned(a: Basis, b: Basis) -> bool:
	for i in 3:
		var dot: float = abs(a[i].normalized().dot(b[i].normalized()))
		if dot < cos(MAX_BASIS_ANGLE):
			return false
	return true

## Busca una grid con cell_size dado, alineada al mismo origin/basis que ref_grid.
func find_aligned_grid(planet: Node3D, target_cell: float, ref_grid: GridBase) -> GridBase:
	for grid: GridBase in get_grids_for_planet(planet):
		if not is_equal_approx(grid.cell_size, target_cell):
			continue
		if grid.is_same_origin_basis(ref_grid):
			return grid
		if grid is DynamicPlanetGrid and ref_grid is DynamicPlanetGrid:
			if (grid as DynamicPlanetGrid)._body == (ref_grid as DynamicPlanetGrid)._body:
				return grid
	return null


## Obtiene la grid a la que pertenece un bloque, por su metadata grid_id.
func get_grid_for_block(block_node: Node3D) -> GridBase:
	if block_node.has_meta("grid_id"):
		return get_grid(block_node.get_meta("grid_id"))
	if block_node is DynamicGridBody and block_node.has_meta("grid_id"):
		return get_grid(block_node.get_meta("grid_id"))
	return null


## Elimina todas las grids.
func clear_all() -> void:
	for grid_id in _grids.keys():
		remove_grid(grid_id)
