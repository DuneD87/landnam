class_name SettlementManager extends Node

## Levanta las construcciones de los poblados (Planet.get_settlements, de SettlementField) cuando el
## jugador se acerca y las quita cuando se aleja: cada una de su prefab, con su zócalo y su rampa, en
## varios fotogramas. Un hilo prepara los bloques y sus caras. La escena recibe los nodos por tandas.
##
## Mientras nadie las toque no se guardan (GridBase.settlement): salen siempre iguales del plano, y si
## cambia un prefab cambian con él. En cuanto el jugador pone o quita un bloque o un colocable, rompe uno,
## o sus grids desaparecen por otra vía (desmontarla, convertirla en dinámica), la casa pasa a ser una
## construcción normal: se guarda con la partida como cualquier otra y el poblado apunta que esa ya no
## la levanta él (get_save_data).
##
## Cada casa lleva sus lechos (SettlementPrefab.beds) y sus sitios de trabajo (SettlementDecor), decorado
## que no se guarda; y los poblados cercanos, su gente (SettlementVillagers), menos quien se ha ido con
## el jugador (SettlementCompanions). Lleva la confianza de cada poblado, el trueque y los encargos, que se
## guardan con la partida; y cuenta las fieras que caen para los encargos de caza (creature_killed).
##
## De lejos (hasta far_distance), cada poblado es una malla barata (SettlementFar). Apunta los poblados que
## el jugador ha visto de cerca (a menos de load_distance), que el mapa nombra (map_sites).

## Cada cuánto se mira a qué distancia está el jugador (s).
const CHECK_INTERVAL := 0.5
## Límite blando para colocar bloques. Un nodo o un lote de colisiones se termina entero.
const BUILD_USEC := 1800
## Hasta dónde (m más allá de lo más lejano del poblado) cuenta para su plano de paso lo que levanta el jugador.
const NAV_REACH := 40.0
const PREFETCH_MARGIN := 300.0
## Lo que tiene que medir una casa a lo largo de X o de Z (celdas) para centrarla en su grid (_centering).
const CENTER_ABOVE := 12
const BED_VISUAL := "res://scenes/world/bedroll_visual.tscn"
## La colisión del lecho (la del Bedroll del jugador).
const BED_SIZE := Vector3(0.85, 0.13, 2.0)

var entity_id := ""
var save_category := "planet"

## Padre de las grids (el PlanetLoader) y marco del terreno, en el que va el plano.
var _planet: Node3D
var _terrain: Node3D
var _player: Node3D
var _villages: Array = []
var _prefabs := {}
var _load_distance := 600.0
var _unload_distance := 800.0
## Las mallas de lejos de los poblados.
var _far: SettlementFar
## Poblado -> true: los que el jugador ha visto de cerca. Se guarda con la partida.
var _known := {}
## Los sitios para el mapa (map_sites), sin los nombres.
var _sites: Array = []
## La semilla de los poblados (la de sus nombres).
var _seed := 1
## "<poblado>:<casa>" -> true: las que ya son de la partida.
var _claimed := {}
## "<poblado>:<casa>" -> las grids levantadas.
var _built := {}
## Casas por levantar (poblado, casa), y las mismas como claves.
var _queue: Array[Vector2i] = []
var _queued := {}
## Una casa en preparación. Solo se consulta el resultado cuando termina la tarea.
var _pending := {}
## Mantiene viva la tarea cancelada hasta poder recogerla sin bloquear.
var _discarded := {}
var _retiring: Array[Vector2i] = []
var _buoyancy := {}
var _scene_paths := {}
var _dog_paths: Array[String] = []
var _animation_paths: Array[String] = []
var _loading := {}
var _scenes := {}
var _timer := 0.0
## "<poblado>:<casa>" -> su decorado: los lechos, los sitios de trabajo y los adornos.
var _decor := {}
var _crop_scene: PackedScene = preload(CropField.SCENE)
## Poblado -> su cerca (SettlementWall), mientras está cerca; sus calles las pinta el terreno (SettlementStreets).
var _walls := {}
var _people: SettlementVillagers
## Los que se han ido con el jugador: se guardan aparte, en la categoría "npc".
var _companions: SettlementCompanions
## Por dónde se anda en cada poblado (SettlementNav): los de todas las partidas, comprimidos y como salen de
## la caché; y los rehechos con lo que el jugador ha tocado o levantado en ellos.
var _navs: Array = []
var _own_navs := {}
## Poblado -> lo del jugador con que se hizo el suyo (_own_marks); los que hay que rehacer, y el que se hace
## ahora: {"v", "marks", "task", "result"}.
var _nav_marks := {}
var _nav_stale: Array[int] = []
var _nav_job := {}
## Lo que es el jugador para cada poblado (la confianza): se guarda con la partida.
var relations := SettlementRelations.new()
## Lo que tiene cada vecino para cambiar y lo que se ha llevado el jugador hoy: se guarda con la partida.
var trade := SettlementTrade.new(relations, 1)
## Lo que piden los vecinos y lo que el jugador tiene entre manos: se guarda con la partida.
var quests := SettlementQuests.new(relations, 1)
## Los aldeanos muertos, hasta que vuelven (Villager._die).
var deaths := SettlementDeaths.new()
## Lo que los encargos ponen en el mundo (el perdido, el escoltado, las emboscadas, la fiera con nombre).
var director: QuestDirector


## Sin nodos, recursos de material ni referencias al gestor. Los planos de los prefabs
## son compartidos y de solo lectura. El zócalo de cada casa va en su propia copia.
class _House extends RefCounted:
	var blocks: Array[Dictionary] = []
	var prepared: Array[Dictionary] = []

	func prepare(data: Dictionary, extra: PackedInt32Array, foundation: String, shift: Vector3,
			opacity: Array[Dictionary], buoyancy: Dictionary) -> void:
		for i in data.grids.size():
			var source: Dictionary = data.grids[i]
			var size := float(source.get("cell_size", 1.0))
			var moved := Vector3i((shift / size).round())
			var cells := GridBlueprint.blocks_dict(source)
			if i == 0:
				SettlementPrefab.add_foundation(cells, extra, foundation)
			var placed := {}
			var chunks := {}
			for cell: Vector3i in cells:
				var pos := cell + moved
				placed[pos] = cells[cell]
				var chunk := GridBase._chunk_of(pos)
				if not chunks.has(chunk):
					chunks[chunk] = {}
				chunks[chunk][pos] = true
			var result := {}
			for chunk: Vector3i in chunks:
				result[chunk] = {
					"surfaces": ChunkMeshBuilder.prepare_surfaces(placed, size, opacity[i], chunks[chunk]),
					"boxes": GridBase.chunk_boxes(placed, chunks[chunk], buoyancy),
				}
			blocks.append(placed)
			prepared.append(result)


## [planet]: el PlanetLoader; [terrain]: su VoxelLodTerrain; [field]: Planet.get_settlements().
func setup(planet: Node3D, terrain: Node3D, player: Node3D, field: Dictionary, cfg: Dictionary) -> void:
	_planet = planet
	_terrain = terrain
	_player = player
	_villages = field.get("villages", [])
	_navs = field.get("navs", [])
	_sites = []
	cfg = SettlementField.settings(cfg)
	trade = SettlementTrade.new(relations, int(cfg.seed))
	quests = SettlementQuests.new(relations, int(cfg.seed))
	quests.villages = _villages
	var seed := int(cfg.seed)
	_seed = seed
	quests.residents_of = func(v: int) -> Array:
		return SettlementPopulation.residents(_villages[v], v, _prefabs, seed) if v >= 0 and v < _villages.size() else []
	_load_distance = float(cfg.load_distance)
	_unload_distance = maxf(float(cfg.unload_distance), _load_distance + 50.0)
	for material in BlockDatabase.build_materials:
		_buoyancy[material.material_id] = material.buoyant
	for kind in SettlementAnimal.DOGS:
		_dog_paths.append(SettlementAnimal.SPECIES[kind].scene)
	if float(cfg.villager_distance) > 0.0:
		_animation_paths.assign([Villager.ANIMS, PlayerCombat.COMBAT_LIBRARY])
	if not _villages.is_empty():
		# Preparar una sola vez las mallas comunes y sus texturas de ruido.
		# La empalizada comparte la madera y la corteza de la fragua.
		ForgeVisual.warm_up()
		ProcMesh.warm_textures(SettlementDecor.plant_mesh())
		ProcMesh.warm_textures(preload("res://scripts/world/bedroll_visual.gd").make_mesh())
		for kind in [&"barrel", &"crate", &"sack"]:
			ProcMesh.warm_textures(SettlementDecor.prop_mesh(kind))
		for kind in [&"long_bench", &"long_table", &"ale_barrel"]:
			ProcMesh.warm_textures(SettlementDecor.FurnitureVisual.make_mesh(kind))
		# La leñera y las hojas de madera curtida de las casas, de los postigos y de los portones (DoorMesh
		# las guarda): la primera de cada una costaba de 15 a 25 ms al levantar el poblado.
		ProcMesh.warm_textures(SettlementDecor.woodpile_mesh())
		for cells: Vector2i in [Vector2i(1, 2), Vector2i(2, 2), Vector2i(2, 4)]:
			for side: int in [1, -1]:
				DoorMesh.make(cells, side, DoorMesh.WEATHERED)
		# Las mallas de los cultivos de los campos de labor (SettlementCropland): la primera de cada una
		# costaba de 1 a 17 ms (44 entre todas) al ver el primer campo.
		CropField.warm_looks()
	for t in SettlementField.load_templates():
		var prefabs: Array = t.all_prefabs()
		for p: SettlementPrefab in prefabs:
			if p != null and not _prefabs.has(p.id):
				_prefabs[p.id] = p
				var paths := SettlementDecor.scene_paths(p)
				if not p.beds.is_empty():
					paths.append(BED_VISUAL)
				_scene_paths[p.id] = paths
	add_to_group(GameManager.SAVEABLE_GROUP)
	add_to_group(NPCController.KILLS_GROUP)
	_far = SettlementFar.new()
	_far.setup(_villages, _prefabs, planet.global_transform.affine_inverse() * terrain.global_transform,
		float(cfg.far_distance))
	planet.add_child(_far)
	_companions = SettlementCompanions.new()
	_companions.name = "Companions"
	_companions.entity_id = entity_id + "_companions"
	add_child(_companions)
	_companions.setup(self, planet, terrain, player, field, _prefabs, cfg)
	# Las mascotas del jugador (el perro Nuca): con él desde el principio.
	var pets := AnimalCompanions.new()
	pets.name = "Pets"
	pets.entity_id = entity_id + "_pets"
	add_child(pets)
	pets.setup(planet, terrain, player)
	# El ganado del jugador (FarmAnimal): el que compra al granjero.
	var livestock := Livestock.new()
	livestock.name = "Livestock"
	livestock.entity_id = entity_id + "_livestock"
	add_child(livestock)
	livestock.setup(planet, terrain, player)
	_people = SettlementVillagers.new()
	_people.name = "Villagers"
	add_child(_people)
	_people.setup(self, planet, terrain, player, field, _prefabs, cfg)
	director = QuestDirector.new()
	director.setup(self, terrain, player)
	add_child(director)


func _exit_tree() -> void:
	_discard_task()
	for task in _discarded:
		WorkerThreadPool.wait_for_task_completion(task)
	_discarded.clear()
	if _nav_job.has("task"):
		WorkerThreadPool.wait_for_task_completion(_nav_job.task)
		_nav_job = {}
	for path: String in _loading:
		ResourceLoader.load_threaded_get(path)
	_loading.clear()
	# La malla de lejos cuelga del planeta, no de aquí.
	if _far != null and is_instance_valid(_far):
		_far.queue_free()


func _process(delta: float) -> void:
	relations.advance(WorldTime.hours_elapsed(delta))
	if GameManager.current_state == GameManager.State.PLAYING:
		deaths.advance(delta)
	if _player == null or not is_instance_valid(_player) or _terrain == null:
		return
	var start := Time.get_ticks_usec()
	if not _discarded.is_empty():
		for task: int in _discarded.keys():
			if WorkerThreadPool.is_task_completed(task):
				WorkerThreadPool.wait_for_task_completion(task)
				_discarded.erase(task)
	_update_navs()
	_timer -= delta
	if _timer <= 0.0:
		_timer = CHECK_INTERVAL
		_update()
	while not _retiring.is_empty():
		var old: Vector2i = _retiring.pop_back()
		if not _walls.has(old.x):
			_unbuild(_key(old.x, old.y))
			break
	if Time.get_ticks_usec() - start >= BUILD_USEC:
		return
	if not _pending.is_empty():
		_advance(start + BUILD_USEC)
	if _pending.is_empty() and not _queue.is_empty() and Time.get_ticks_usec() - start < BUILD_USEC:
		var job: Vector2i = _queue.pop_front()
		_queued.erase(job)
		_build(job.x, job.y)


## Se piden una vez al aproximarse. Conservar las escenas evita releerlas en la siguiente
## pasada. Solo se recoge una petición terminada, incluso tras un teletransporte.
func _prefetch(paths: Array, type_hint := "PackedScene") -> void:
	for path: String in paths:
		if _scenes.has(path) or _loading.has(path):
			continue
		if ResourceLoader.exists(path) and ResourceLoader.load_threaded_request(path, type_hint) == OK:
			_loading[path] = true


## Las bibliotecas son grandes. Evitar que el primer vecino tenga que leerlas
## en medio de su tarea de vestuario, incluso si se cierra la escena al llegar.
func animations_ready() -> bool:
	for path in _animation_paths:
		if not scene_ready(path):
			return false
	return true


func scene_ready(path: String) -> bool:
	if not _loading.has(path):
		return true
	if ResourceLoader.load_threaded_get_status(path) == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
		return false
	_scenes[path] = ResourceLoader.load_threaded_get(path)
	_loading.erase(path)
	return true


func _discard_task() -> void:
	if _pending.has("task"):
		_discarded[_pending.task] = _pending.house
		_pending.erase("task")


## Encola las casas de los poblados cercanos y quita las de los lejanos.
func _update() -> void:
	_find_lost()
	var local := _terrain.global_transform.affine_inverse() * _player.global_position
	for v in _villages.size():
		var plan: Dictionary = _villages[v]
		var d := local.distance_to((plan.center as Vector3) * float(plan.ground))
		if d < _load_distance + PREFETCH_MARGIN and not _walls.has(v):
			_prefetch(_animation_paths, "AnimationLibrary")
			_prefetch(_dog_paths)
			for info: Dictionary in plan.buildings:
				if _scene_paths.has(info.prefab):
					_prefetch(_scene_paths[info.prefab])
		var count := (plan.buildings as Array).size()
		if d < _load_distance:
			_known[v] = true
			if not _walls.has(v):
				_walls[v] = _build_grounds(v, plan)
			for b in count:
				var job := Vector2i(v, b)
				var key := _key(v, b)
				if not _claimed.has(key) and not _is_up(key) and not _queued.has(job):
					_queue.append(job)
					_queued[job] = true
		elif d > _unload_distance and _walls.has(v):
			_free_wall(v)
			_check_navs([v])
			if _pending.get("v", -1) == v:
				_discard_task()
				_built[_pending.key] = _pending.grids
				_unbuild(_pending.key)
				_pending = {}
			for b in count:
				var job := Vector2i(v, b)
				var key := _key(v, b)
				if _built.has(key) or _decor.has(key):
					_retiring.append(job)
				if _queued.has(job):
					_queued.erase(job)
					_queue.erase(job)
	if _far != null:
		_far.update(local, _claimed, _village_up)


## Si todas las casas del poblado [v] están levantadas (o son de la partida): entonces no hace falta su
## malla de lejos.
func _village_up(v: int) -> bool:
	if not _walls.has(v):
		return false
	for b in (_villages[v].buildings as Array).size():
		var key := _key(v, b)
		if not _claimed.has(key) and not _built.has(key):
			return false
	return true


## Empieza la casa sin clonar el JSON. Las grids fijan los materiales y el anclaje,
## pero la tarea solo recibe el plano y los valores necesarios para descartar caras.
func _build(v: int, b: int) -> void:
	var key := _key(v, b)
	if _claimed.has(key) or _is_up(key):
		return
	var info: Dictionary = _villages[v].buildings[b]
	var prefab := _prefab_of(info)
	if prefab == null or prefab.load_data().is_empty():
		return
	var data := prefab.load_data()
	var frame := _terrain.global_transform
	var basis := frame.basis * (info.basis as Basis)
	# Las casas de HouseDesign van sin centrar: su nodo House lee la grid en el marco del blueprint.
	var shift := _centering(data) if prefab.design.is_empty() else Vector3.ZERO
	var grids := GridBlueprint.create_grids(data, _planet, frame * (info.origin as Vector3) - basis * shift,
		basis, String(info.prefab))
	var opacity: Array[Dictionary] = []
	var extra: PackedInt32Array = info.extra
	for i in grids.size():
		var grid: GridBase = grids[i]
		grid.settlement = key
		grid.set_source_blueprint(String(info.prefab), i, shift)
		if i == 0 and not extra.is_empty():
			var mat := BlockDatabase.get_material_by_id(prefab.foundation_material)
			if mat != null and mat.surface_material != null:
				grid.mesh_materials[prefab.foundation_material] = mat.surface_material
		opacity.append(ChunkMeshBuilder._opaque_materials(grid.mesh_materials))
	var house := _House.new()
	var task := WorkerThreadPool.add_task(house.prepare.bind(data, extra, prefab.foundation_material, shift, opacity, _buoyancy),
		false, "SettlementHouse")
	_pending = {"key": key, "v": v, "grids": grids, "data": data, "shift": shift, "prefab": prefab,
		"task": task, "house": house, "index": 0, "next": 0}


## Espera sin bloquear. Coloca los bloques en lotes cortos y deja los colocables y el
## decorado para el fotograma siguiente a la instalación de la última malla.
func _advance(deadline: int) -> void:
	if _pending.has("task"):
		var task: int = _pending.task
		if not WorkerThreadPool.is_task_completed(task):
			return
		WorkerThreadPool.wait_for_task_completion(task)
		_pending.erase("task")
	var key: String = _pending.key
	var grids: Array = _pending.grids
	var index: int = _pending.index
	if index < grids.size():
		var grid: GridBase = grids[index]
		var house: _House = _pending.house
		var blocks: Dictionary = house.blocks[index]
		if not _pending.has("positions"):
			grid.begin_bulk_edit()
			_pending.positions = blocks.keys()
		var positions: Array = _pending.positions
		var next: int = _pending.next
		while next < positions.size():
			var pos: Vector3i = positions[next]
			GridBlueprint.place_block(grid, pos, blocks[pos])
			next += 1
			if next % 8 == 0 and Time.get_ticks_usec() >= deadline:
				_pending.next = next
				return
		grid.finish_prepared_build(blocks.size(), house.prepared[index])
		_pending.erase("positions")
		_pending.next = 0
		_pending.index = index + 1
		return
	for path: String in _scene_paths[_pending.prefab.id]:
		if not scene_ready(path):
			return
	var data: Dictionary = _pending.data
	var shift: Vector3 = _pending.shift
	var prefab: SettlementPrefab = _pending.prefab
	_pending = {}
	for i in grids.size():
		var grid: GridBase = grids[i]
		if grid.settlement != key:
			continue
		var moved := Vector3i((shift / grid.cell_size).round())
		for prop: Dictionary in data.grids[i].get("props", []):
			var placed := prop.duplicate()
			placed.cell = GridBase._vec3i_to_array(GridBase._array_to_vec3i(prop.get("cell", [])) + moved)
			var xform := GridBase._array_to_transform(prop.get("local_transform", []))
			xform.origin += shift
			placed.local_transform = GridBase._transform_to_array(xform)
			GridBlueprint.place_prop(grid, placed)
		grid.block_placed.connect(func(_p: Vector3i, _id: int) -> void: _on_edited(grid, key))
		grid.block_removed.connect(func(_p: Vector3i) -> void: _on_edited(grid, key))
		grid.props_changed.connect(func() -> void: _on_edited(grid, key))
	_built[key] = grids
	if not grids.is_empty() and (grids[0] as GridBase).settlement == key:
		_place_beds(key, grids[0], prefab, shift)
		_place_work(key)
		if not prefab.design.is_empty():
			_place_house(key, grids[0], prefab)


## El nodo House de la casa [key] (de HouseDesign: [prefab].design) sobre su grid principal [grid]: los
## remates, los hogares con su humo a su hora, la campana y los bancos. Va con su decorado: se quita con
## ella, salvo que pase a la partida (_claim).
func _place_house(key: String, grid: GridBase, prefab: SettlementPrefab) -> void:
	var v := int(key.get_slice(":", 0))
	var plan: Dictionary = _villages[v]
	var center: Vector3 = (plan.center as Vector3) * float(plan.ground)
	var hour := func() -> float: return Seasons.solar_hour(center)
	var house := House.create_village(_planet, grid.get_grid_world_transform(), prefab.design, grid.grid_id, hour,
		prefab.kind != &"smithy")
	house.village_cold = func() -> bool:
		var village := village_of(v)
		return village != null and village.cold()
	house.name = "SettlementHouse_%s" % key.replace(":", "_")
	(_decor.get_or_add(key, [] as Array[Node3D]) as Array).append(house)


## El prefab de la construcción [info] del plano: el de su plantilla o, una obra de la muralla, el que se
## hace en memoria la primera vez (SettlementRampart.prefab).
func _prefab_of(info: Dictionary) -> SettlementPrefab:
	var prefab: SettlementPrefab = _prefabs.get(info.prefab)
	if prefab == null and info.has("part"):
		prefab = SettlementRampart.prefab(info)
		_prefabs[prefab.id] = prefab
		_scene_paths[prefab.id] = SettlementDecor.scene_paths(prefab)
	return prefab


## Los lechos de la casa [key] en su grid principal [grid] (corrida [shift], _centering): el del jugador
## sin lo que lo hace un objeto de la partida, que no se guarda ni se recoge.
func _place_beds(key: String, grid: GridBase, prefab: SettlementPrefab, shift: Vector3) -> void:
	var beds: Array[Node3D] = []
	for pose in prefab.beds:
		var bed := Node3D.new()
		bed.name = "SettlementBed_%s_%d" % [key.replace(":", "_"), beds.size()]
		bed.add_child((load(BED_VISUAL) as PackedScene).instantiate())
		var body := StaticBody3D.new()
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = BED_SIZE
		shape.shape = box
		shape.position = Vector3(0.0, BED_SIZE.y * 0.5, 0.0)
		body.add_child(shape)
		bed.add_child(body)
		bed.transform = grid._prop_anchor_transform(Transform3D(pose.basis, pose.origin + shift))
		SettlementDecor.no_shadows(bed)
		grid.planet_node.add_child(bed)
		beds.append(bed)
	_decor[key] = beds


## Los sitios de trabajo de la casa [key] (SettlementLayout._workplace, ya en el suelo).
func _place_work(key: String) -> void:
	var parts := key.split(":")
	var info: Dictionary = _villages[int(parts[0])].buildings[int(parts[1])]
	var frame := _planet.global_transform.affine_inverse() * _terrain.global_transform
	var decor: Array = _decor.get_or_add(key, [] as Array[Node3D])
	for work: Dictionary in info.get("work", []):
		var node := SettlementDecor.make(work, frame)
		node.name = "SettlementWork_%s_%d" % [key.replace(":", "_"), decor.size()]
		SettlementDecor.no_shadows(node)
		_planet.add_child(node)
		decor.append(node)
	var props: Array = info.get("props", [])
	for i in props.size():
		var prop: Dictionary = props[i]
		if StringName(prop.kind) == &"pen":
			_place_pen(key, prop, frame, decor)
			continue
		var node := SettlementDecor.prop(prop, frame)
		if node == null:
			continue
		node.name = "SettlementProp_%s_%d" % [key.replace(":", "_"), decor.size()]
		SettlementDecor.no_shadows(node)
		if SettlementStash.KINDS.has(StringName(prop.kind)):
			# Los arcones, cajas, barriles y sacos se abren (SettlementStash).
			var stash := SettlementStash.new()
			stash.name = node.name
			stash.key = "%s:%d" % [key, i]
			stash.kind = StringName(prop.kind)
			stash.village_index = int(parts[0])
			stash.manager = self
			stash.transform = node.transform
			node.transform = Transform3D.IDENTITY
			node.name = "Prop"
			stash.add_child(node)
			node = stash
		_planet.add_child(node)
		decor.append(node)


## Lo que el poblado [v] (su plano [plan]) tiene fuera de las casas: la cerca, los campos de labor y, en
## una villa, las calles y la plaza (que pinta el terreno: SettlementStreets).
func _build_grounds(v: int, plan: Dictionary) -> Array[Node3D]:
	var frame := _planet.global_transform.affine_inverse() * _terrain.global_transform
	var nodes: Array[Node3D] = []
	# La muralla de piedra no es decorado: sus obras se levantan como casas (pendiente).
	var fence: Dictionary = plan.get("wall", {})
	if not fence.is_empty() and StringName(fence.kind) != &"stone":
		var wall := SettlementWall.build(plan.wall, frame, hash([v, "wall"]))
		wall.name = "SettlementWall_%d" % v
		nodes.append(wall)
	if plan.has("streets"):
		SettlementStreets.show(v, plan, _terrain.global_transform)
	# Los campos de labor, de adorno (SettlementCropland): rellenan sus celdas y sus matas por tandas.
	var fields: Array = plan.get("fields", [])
	for k in fields.size():
		var block: Dictionary = fields[k]
		var field := _crop_scene.instantiate() as CropField
		field.decor = true
		field.decor_block = block
		field.name = "SettlementCrops_%d_%d" % [v, k]
		field.transform = frame * Transform3D(block.basis, block.origin)
		nodes.append(field)
	for node in nodes:
		_planet.add_child(node)
	return nodes


func _free_wall(v: int) -> void:
	SettlementStreets.hide(v)
	for node: Node3D in _walls.get(v, []):
		if is_instance_valid(node):
			node.queue_free()
	_walls.erase(v)


## Un cercado (SettlementProp &"pen", ya en el suelo): la cerca de varas por su contorno y sus animales
## (SettlementAnimal) repartidos dentro, en [decor] con lo demás de la casa [key].
func _place_pen(key: String, prop: Dictionary, frame: Transform3D, decor: Array) -> void:
	var outline: PackedVector3Array = prop.get("outline", PackedVector3Array())
	if outline.size() >= 3:
		var open := PackedByteArray()
		open.resize(outline.size())
		var fence := SettlementWall.build({"kind": &"fence", "points": outline, "open": open}, frame, hash([key, "pen"]))
		fence.name = "SettlementPen_%s_%d" % [key.replace(":", "_"), decor.size()]
		_planet.add_child(fence)
		decor.append(fence)
	var pose: Transform3D = prop.pose
	var size: Vector2 = prop.get("size", Vector2(6.0, 6.0))
	var animals: Array = prop.get("animals", [])
	for i in animals.size():
		var seed := hash([key, "animal", i])
		var rng := RandomNumberGenerator.new()
		rng.seed = seed
		var at := pose * Vector3(rng.randf_range(-0.3, 0.3) * size.x, 0.0, rng.randf_range(-0.3, 0.3) * size.y)
		var animal := SettlementAnimal.create(StringName(animals[i]), at, _terrain, seed, pose, size)
		if animal == null:
			continue
		_planet.add_child(animal)
		decor.append(animal)


func _free_decor(key: String) -> void:
	for node: Node3D in _decor.get(key, []):
		if is_instance_valid(node):
			node.queue_free()
	_decor.erase(key)


## Lo que se mueven las celdas de [data] (m, en el espacio de sus grids) para centrar la casa en el
## origen de la grid a lo largo de X y de Z cuando mide más de CENTER_ABOVE celdas: así cae en dos chunks
## (de 16 celdas) parecidos y _advance malla cada mitad en su fotograma, en vez de casi toda de una vez.
## La casa no se mueve en el mundo: la grid se corre lo contrario. Cero si alguna grid no tiene un
## número entero de celdas en ese desplazamiento.
static func _centering(data: Dictionary) -> Vector3:
	var grids: Array = data.grids
	var cell := float(grids[0].get("cell_size", 1.0))
	var lo := GridBase._array_to_vec3(data.get("bounds_min", [0, 0, 0]))
	var hi := GridBase._array_to_vec3(data.get("bounds_max", [0, 0, 0]))
	var shift := Vector3.ZERO
	for axis in [0, 2]:
		if (hi[axis] - lo[axis]) / cell > CENTER_ABOVE:
			shift[axis] = -roundf((lo[axis] + hi[axis]) * 0.5 / cell) * cell
	for g: Dictionary in grids:
		var size := float(g.get("cell_size", 1.0))
		for axis in 3:
			if absf(shift[axis] / size - roundf(shift[axis] / size)) > 0.001:
				return Vector3.ZERO
	return shift


## Quita la casa [key] si está levantada y nadie la ha tocado.
func _unbuild(key: String) -> void:
	var grids: Array = _built.get(key, [])
	_built.erase(key)
	_free_decor(key)
	for grid: GridBase in grids:
		if grid.settlement != key:
			continue
		# Antes de quitarla: al vaciarse avisa de que cambió, y no es que la haya tocado nadie.
		grid.settlement = ""
		if GridManager.get_grid(grid.grid_id) == grid:
			GridManager.remove_grid(grid.grid_id)


func _on_edited(grid: GridBase, key: String) -> void:
	if grid.settlement == key:
		_claim(key)


## La casa [key] pasa a ser de la partida: sus grids se guardan y el poblado ya no la levanta.
func _claim(key: String) -> void:
	for grid: GridBase in _built.get(key, []):
		if grid.settlement == key:
			grid.settlement = ""
	# Su nodo House se queda con ella y se guarda.
	var decor: Array = _decor.get(key, [])
	for node in decor.duplicate():
		if node is House and is_instance_valid(node):
			(node as House).adopt()
			decor.erase(node)
	_built.erase(key)
	_claimed[key] = true
	if _far != null:
		_far.changed(int(key.get_slice(":", 0)))


## Las casas a las que les ha desaparecido alguna grid sin quitarlas el poblado (desmontada, convertida
## en dinámica): son de la partida.
func _find_lost() -> void:
	for key: String in _built.keys():
		for grid: GridBase in _built[key]:
			if GridManager.get_grid(grid.grid_id) != grid:
				_claim(key)
				break


## Si la casa [key] está levantada o a medias.
func _is_up(key: String) -> bool:
	return _built.has(key) or _pending.get("key", "") == key


static func _key(v: int, b: int) -> String:
	return "%d:%d" % [v, b]


## El jugador se ha llevado [items] (id -> cuántos, que valen [value]) de [stash]: se apunta, y si lo ve
## alguien del poblado, es robar (SettlementVillage.robbed).
func stash_taken(stash: SettlementStash, items: Dictionary, value: float) -> void:
	trade.take_stash(stash.key, items)
	var village := village_of(stash.village_index)
	if village != null and _player != null and is_instance_valid(_player):
		village.robbed(value, _player.global_position)


## El plano de paso del poblado [v] (SettlementNav), o null si no hay.
func nav_of(v: int) -> SettlementNav:
	if _own_navs.has(v):
		return _own_navs[v]
	return SettlementNav.unpack(_villages[v], _navs[v]) if v < _navs.size() else null


## Mira si el jugador ha tocado o levantado algo en los poblados [which] desde que se hizo su plano de paso, y
## apunta los que hay que rehacer. Al cargar la partida (todos) y al alejarse de uno.
func _check_navs(which: Array) -> void:
	if _navs.is_empty():
		return
	var marks := _own_marks(which)
	for v: int in which:
		var now: Dictionary = marks.get(v, {})
		if now.hash() == (_nav_marks.get(v, {}) as Dictionary).hash():
			continue
		if v not in _nav_stale:
			_nav_stale.append(v)


## Lo del jugador en los poblados [which]: poblado -> {casa suya o id de una grid suya -> sus bloques}.
func _own_marks(which: Array) -> Dictionary:
	var out := {}
	for key: String in _claimed:
		var v := int(key.get_slice(":", 0))
		if v in which:
			(out.get_or_add(v, {}) as Dictionary)[key] = 0
	var to_local := _terrain.global_transform.affine_inverse()
	for grid: GridBase in GridManager.get_all_grids():
		if grid.settlement != "" or not grid is PlanetGrid:
			continue
		var at := to_local * grid.get_grid_world_transform().origin
		for v: int in which:
			var plan: Dictionary = _villages[v]
			if at.distance_to((plan.center as Vector3) * float(plan.ground)) < float(plan.extent) + NAV_REACH:
				(out.get_or_add(v, {}) as Dictionary)[grid.grid_id] = [grid.get_block_count(), grid.edit_version]
				break
	return out


## Rehace los planos apuntados, de uno en uno y en un hilo. Mientras tanto vale el que hubiera.
func _update_navs() -> void:
	if _nav_job.has("task"):
		if not WorkerThreadPool.is_task_completed(_nav_job.task):
			return
		WorkerThreadPool.wait_for_task_completion(_nav_job.task)
		var done := _nav_job
		_nav_job = {}
		# Se cargó otra partida mientras se hacía.
		if not done.has("dropped"):
			_own_navs[done.v] = done.result[0]
			_nav_marks[done.v] = done.marks
			if _people != null:
				_people.nav_changed(done.v)
	if _nav_stale.is_empty():
		return
	var v: int = _nav_stale.pop_front()
	var marks: Dictionary = _own_marks([v]).get(v, {})
	if marks.is_empty():
		_own_navs.erase(v)
		_nav_marks.erase(v)
		if _people != null:
			_people.nav_changed(v)
		return
	var own := {"claimed": {}, "grids": []}
	for key: String in marks:
		if _claimed.has(key):
			own.claimed[int(key.get_slice(":", 1))] = true
		elif GridManager.get_grid(key) != null:
			own.grids.append(SettlementNav.own_grid(GridManager.get_grid(key), _terrain))
	var plan: Dictionary = _villages[v]
	var prefabs := _prefabs.duplicate()
	var result: Array[SettlementNav] = [null]
	var task := WorkerThreadPool.add_task(func() -> void: result[0] = SettlementNav.build(plan, prefabs, own),
		false, "SettlementNav")
	_nav_job = {"v": v, "marks": marks, "task": task, "result": result}


## Con todas las construcciones de la partida ya en su sitio (GameManager).
func post_restore() -> void:
	_check_navs(range(_villages.size()))


## El SettlementManager de [loader] (un PlanetLoader), o null.
static func of(loader: Object) -> SettlementManager:
	return (loader as Node).get_node_or_null(^"Settlements") as SettlementManager if loader is Node else null


## Los poblados para el mapa: [{"v", "dir": su centro (unitario, marco del terreno, como los trazos de
## TrailMap), "kind": la plantilla (&"granja", &"aldea", &"villa", &"castillo"), "name": "" si el jugador
## no lo conoce}]. Lo conoce si lo ha visto de cerca o si un encargo abierto lo nombra.
func map_sites() -> Array:
	var sites := map_positions()
	refresh_map_names(sites)
	return sites


## Posiciones estables para que el minimapa pueda quedarse solo con las cercanas.
func map_positions() -> Array:
	if _sites.size() != _villages.size():
		_sites = []
		for v in _villages.size():
			var plan: Dictionary = _villages[v]
			_sites.append({"v": v, "dir": (plan.center as Vector3).normalized(),
				"kind": StringName(plan.get("template", &"")), "name": ""})
	return _sites


## Un encargo o una carga pueden cambiar los nombres sin mover al jugador.
func refresh_map_names(sites: Array) -> void:
	if sites.is_empty():
		return
	var named := _known.duplicate()
	for quest: Dictionary in quests.open_list():
		for field in ["village", "dest"]:
			if quest.get(field) != null:
				named[int(quest[field])] = true
	for site: Dictionary in sites:
		var v: int = site.v
		if named.has(v) and String(site.name).is_empty():
			site.name = SettlementPopulation.village_name(v, _seed)
		elif not named.has(v):
			site.name = ""


## Si el jugador conoce el poblado [v] (map_sites).
func is_known(v: int) -> bool:
	return _known.has(v)


## Los poblados levantados: {casa: grids}. Para las pruebas.
func get_built() -> Dictionary:
	return _built


## La gente de los poblados.
func get_people() -> SettlementVillagers:
	return _people


func get_companions() -> SettlementCompanions:
	return _companions


## Si el vecino [id] no está en su poblado: va con el jugador (o se va, o ha muerto con él:
## SettlementCompanions.has), ha muerto y aún no ha vuelto (deaths) o anda perdido por un encargo de rescate.
func absent(id: String) -> bool:
	return deaths.has(id) or (_companions != null and _companions.has(id)) or quests.away_ids().has(id)


## El poblado [v] con su gente, si está a la vista (SettlementVillagers), o null.
func village_of(v: int) -> SettlementVillage:
	return _people.village(v) if _people != null else null


## Si el poblado [v] tiene todas sus casas levantadas (o ya son de la partida): puede tener gente.
func village_ready(v: int) -> bool:
	var buildings: Array = _villages[v].buildings
	for b in buildings.size():
		# La muralla no hace falta para que salga la gente: se sigue levantando.
		if (buildings[b] as Dictionary).has("part"):
			continue
		var key := _key(v, b)
		if not _claimed.has(key) and (not _built.has(key) or _queued.has(Vector2i(v, b))):
			return false
	return true


## Si la casa [b] del poblado [v] está levantada y sigue siendo del poblado.
func is_settled(v: int, b: int) -> bool:
	return _built.has(_key(v, b))


## La puerta (WoodenDoor) de la casa [b] del poblado [v], o null. (El poblado va detrás: SettlementVillage
## la pide con door_of.bind(v).)
func door_of(b: int, v: int) -> WoodenDoor:
	for grid: GridBase in _built.get(_key(v, b), []):
		for info: Dictionary in grid.get_all_props().values():
			if info.get("item_id") != &"wooden_door":
				continue
			var anchor: Node = info.get("node")
			if anchor != null and is_instance_valid(anchor):
				for child in anchor.get_children():
					if child is WoodenDoor:
						return child
	return null


## Ha caído [creature] (NPCController.KILLS_GROUP): si ha sido el jugador o su compañero, cuenta para los
## encargos de caza, y se avisa de cómo van.
func creature_killed(creature: NPCController, killer: Object) -> void:
	if director != null:
		director.on_killed(creature)
	if killer == null or not is_instance_valid(killer) or (killer != _player and not killer is Companion) \
			or _terrain == null or not is_instance_valid(creature):
		return
	var at := _terrain.global_transform.affine_inverse() * creature.global_position
	var hotbar: Node = _player.get("hotbar") if _player != null and is_instance_valid(_player) else null
	for quest: Dictionary in quests.killed(creature.npc_type, at):
		if hotbar != null:
			hotbar.notify(tr("VQUEST_PROGRESS") % [quest.name, VillagerTalk.quest_status(quest)])


func get_save_data() -> Dictionary:
	return {"claimed": _claimed.keys(), "relations": relations.save_data(), "trade": trade.save_data(),
		"quests": quests.save_data(), "known": _known.keys(), "deaths": deaths.save_data()}


## Antes de cargar una partida: GridManager va a quitar todas las grids, y al vaciarse avisan; las del
## poblado se sueltan antes para que no cuenten como tocadas.
func prepare_restore() -> void:
	_discard_task()
	_retiring.clear()
	if not _pending.is_empty():
		_built[_pending.key] = _pending.grids
		_pending = {}
	for key: String in _built:
		for grid: GridBase in _built[key]:
			if grid.settlement == key:
				grid.settlement = ""
	_built.clear()
	for key: String in _decor.keys():
		_free_decor(key)
	for v: int in _walls.keys():
		_free_wall(v)
	if _people != null:
		_people.clear()
	if director != null:
		director.reset()
	_queue.clear()
	_queued.clear()
	_nav_stale.clear()
	_own_navs.clear()
	_nav_marks.clear()
	if not _nav_job.is_empty():
		_nav_job.dropped = true


func restore_save_data(data: Dictionary) -> void:
	prepare_restore()
	_claimed.clear()
	for key in data.get("claimed", []):
		_claimed[str(key)] = true
	_known.clear()
	for v in data.get("known", []):
		_known[int(v)] = true
	if _far != null:
		_far.reset()
	relations.restore(data.get("relations", {}))
	trade.restore(data.get("trade", {}))
	quests.restore(data.get("quests", {}))
	deaths.restore(data.get("deaths", {}))
	_timer = 0.0
