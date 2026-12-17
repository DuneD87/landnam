class_name ChunkMeshJobs
extends Node

## Malla de los chunks de las grids en el WorkerThreadPool. Al editar (GridBase._rebuild_chunk), la
## colisión se rehace en el acto y la malla se pide aquí: las peticiones de un fotograma se juntan,
## se lanzan al acabarlo con una copia de los bloques y se ponen todas a la vez cuando terminan, uno o
## dos fotogramas después. Un chunk de tejados costaba 12-27 ms en el hilo principal en cada clic.
##
## Lo que va al hilo es una copia superficial de GridBase._blocks: los diccionarios de cada bloque son
## compartidos, así que NADIE los modifica en el sitio; quien cambia un bloque pone uno nuevo
## (GridBase.damage_sphere, repair_block, remove_block). Un resultado se descarta si el chunk se ha
## vuelto a pedir o a mallar después (GridBase._mesh_serial) o la grid se ha vaciado (_mesh_epoch).
##
## Sin árbol de escena (alguna herramienta suelta) se malla en el acto.


class _Job extends RefCounted:
	var grid: GridBase
	var chunk: Vector3i
	var serial: int
	var epoch: int
	var blocks: Dictionary
	var positions: Dictionary
	var cell_size: float
	var opaque: Dictionary
	var surfaces: Dictionary

	func run() -> void:
		surfaces = ChunkMeshBuilder.prepare_surfaces(blocks, cell_size, opaque, positions)


class _Batch extends RefCounted:
	var jobs: Array[_Job] = []
	## [grid, chunk, serial, epoch] de los chunks que se han quedado vacíos: su malla se quita a la
	## vez que se ponen las demás, para que una construcción que pasa de una grid a otra no parpadee.
	var frees: Array = []
	var task := -1


static var _node: ChunkMeshJobs
## GridBase -> {chunk: true} pedidos en este fotograma.
static var _requests: Dictionary = {}
static var _launch_queued := false

var _batches: Array[_Batch] = []


## Pide la malla de [chunk]. Su colisión ya está puesta.
static func request(grid: GridBase, chunk: Vector3i) -> void:
	var node := _ensure()
	if node == null:
		grid._rebuild_chunk_mesh_now(chunk)
		return
	if not _requests.has(grid):
		_requests[grid] = {}
	_requests[grid][chunk] = true
	if not _launch_queued:
		_launch_queued = true
		node._launch.call_deferred()


## Olvida lo pedido para [grid] (al vaciarla).
static func forget(grid: GridBase) -> void:
	_requests.erase(grid)


## Termina en el acto todo lo pedido y en vuelo. Para quien necesita las mallas ya: las miniaturas,
## el desvanecido de un pedazo, las pruebas.
static func flush() -> void:
	if _node == null or not is_instance_valid(_node):
		return
	_node._launch()
	for batch in _node._batches:
		_node._finish(batch)
	_node._batches.clear()


static func pending() -> int:
	if _node == null or not is_instance_valid(_node):
		return 0
	var count := 0
	for grid in _requests:
		count += (_requests[grid] as Dictionary).size()
	for batch in _node._batches:
		count += batch.jobs.size() + batch.frees.size()
	return count


static func _ensure() -> ChunkMeshJobs:
	if _node != null and is_instance_valid(_node):
		return _node
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return null
	# Las piezas de la paja se cachean la primera vez que se piden; que ningún hilo las rellene.
	for id in ThatchRoofMesh.HIP_IDS:
		ThatchRoofMesh.piece_triangles(id)
	_node = ChunkMeshJobs.new()
	_node.name = "ChunkMeshJobs"
	_node.process_mode = Node.PROCESS_MODE_ALWAYS
	tree.root.add_child.call_deferred(_node)
	return _node


func _ready() -> void:
	set_process(not _batches.is_empty())


func _launch() -> void:
	_launch_queued = false
	if _requests.is_empty():
		return
	var batch := _Batch.new()
	for grid: GridBase in _requests:
		var chunks: Dictionary = _requests[grid]
		var snapshot: Dictionary = {}
		var opaque: Dictionary = {}
		for chunk: Vector3i in chunks:
			var serial := grid._next_mesh_serial(chunk)
			var positions: Dictionary = grid._chunk_blocks.get(chunk, {})
			if positions.is_empty():
				batch.frees.append([grid, chunk, serial, grid._mesh_epoch])
				continue
			if snapshot.is_empty():
				snapshot = grid._blocks.duplicate()
				opaque = ChunkMeshBuilder._opaque_materials(grid.mesh_materials)
			var job := _Job.new()
			job.grid = grid
			job.chunk = chunk
			job.serial = serial
			job.epoch = grid._mesh_epoch
			job.blocks = snapshot
			job.positions = positions.duplicate()
			job.cell_size = grid.cell_size
			job.opaque = opaque
			batch.jobs.append(job)
	_requests.clear()
	if not batch.jobs.is_empty():
		batch.task = WorkerThreadPool.add_group_task(_run.bind(batch.jobs), batch.jobs.size(), -1, false,
			"Mallas de chunks")
	_batches.append(batch)
	set_process(true)


static func _run(index: int, jobs: Array[_Job]) -> void:
	jobs[index].run()


func _process(_delta: float) -> void:
	# En orden: un lote viejo nunca pisa a uno nuevo (y si lo intentara, su serial ya no vale).
	while not _batches.is_empty():
		var batch: _Batch = _batches[0]
		if batch.task >= 0 and not WorkerThreadPool.is_group_task_completed(batch.task):
			break
		_finish(batch)
		_batches.pop_front()
	if _batches.is_empty():
		set_process(false)


func _finish(batch: _Batch) -> void:
	if batch.task >= 0:
		WorkerThreadPool.wait_for_group_task_completion(batch.task)
		batch.task = -1
	for entry: Array in batch.frees:
		var grid: GridBase = entry[0]
		if grid._mesh_is_current(entry[1], entry[2], entry[3]):
			grid._free_chunk_mesh_node(entry[1])
	for job in batch.jobs:
		if job.grid._mesh_is_current(job.chunk, job.serial, job.epoch):
			job.grid._set_chunk_mesh(job.chunk, ChunkMeshBuilder.commit_surfaces(job.surfaces,
				job.grid.mesh_materials))
	batch.jobs.clear()
	batch.frees.clear()


func _exit_tree() -> void:
	for batch in _batches:
		if batch.task >= 0:
			WorkerThreadPool.wait_for_group_task_completion(batch.task)
			batch.task = -1
	_batches.clear()
	_requests.clear()
	_launch_queued = false
