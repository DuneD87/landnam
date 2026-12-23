class_name PieceSite
extends AttachedSite

## La obra de una pieza suelta del martillo que se añade a una construcción: una pieza naval (NavalPiece)
## o una vela (SailDesign). Se coloca sin pagar nada y se levanta como cualquier obra (BlueprintSite): los
## materiales con la E y a martillazos, o la hacen los colonos.
##
## Comparte grid con lo que haya en ella: el casco al que se engancha y las otras piezas por construir. Por
## eso se apunta solo por sus celdas (o por la caja de la vela), y al desmontarla (take_down) solo se va lo
## suyo.
##
## Si no queda nada de la construcción sigue donde estaba, como las obras; en un barco, se va con él.

const KIND := "piece"

## Lo que se ve de los colocables por poner (la vela), en translúcido.
var _prop_ghosts: Array[Node3D] = []


## Deja la obra de [data] (celdas de [grid]) en la construcción de [grid].
static func lay(data: Dictionary, grid: GridBase, title: String) -> PieceSite:
	var site := PieceSite.new()
	GridBlueprint._restore_materials(grid, data["grids"][0])
	site._start(data, grid, [grid], title)
	return site


## Si alguna pieza por construir ya tiene un colocable en la cara [face] de la celda [cell] de [grid].
static func plans_prop(tree: SceneTree, grid: GridBase, cell: Vector3i, face: Vector3i) -> bool:
	for node in tree.get_nodes_in_group(GROUP):
		var site := node as PieceSite
		if site == null or site.is_queued_for_deletion() or not site._is_own(grid):
			continue
		for grid_data: Dictionary in site._data["grids"]:
			for prop: Dictionary in grid_data["props"]:
				if GridBase._array_to_vec3i(prop["cell"]) == cell and GridBase._array_to_vec3i(prop["face"]) == face:
					return true
	return false


func _kind() -> String:
	return KIND


## Por id: la grid es de la construcción, y su objeto cambia al hacerla dinámica.
func _is_own(grid: GridBase) -> bool:
	return grid != null and _grid_ids.has(grid.grid_id)


func aims_whole(_grid_hit: GridBase) -> bool:
	return false


func _new_grid(cell_size: float) -> GridBase:
	var grid := super(cell_size)
	if grid == null and is_inside_tree():
		grid = GridManager.create_grid_exact(_planet, global_transform.origin, global_transform.basis, cell_size)
	return grid


func _on_lost() -> void:
	if get_parent() != _planet:
		super()


func _resume_at(planet: Node3D, reference: GridBase, entry: Dictionary) -> bool:
	if reference == null:
		planet.add_child(self)
		transform = GridBase._array_to_transform(entry.get("transform", []))
		return true
	return super(planet, reference, entry)


## La desmonta: quita los bloques que puso y siguen en pie, y desaparece. Devuelve lo que se recupera (id →
## cantidad): lo aportado entero y lo construido según la vida de cada bloque, como al quitarlos a mano.
func take_down() -> Dictionary:
	var back := take_deposited()
	var editing := {}
	for i in _state.size():
		if _state[i] != State.DONE or not _keys[i] is String:
			continue
		var grid := GridManager.get_grid(str(_grid_ids[_grid_of[i]]))
		if grid == null or not grid.has_block(_cells[i]):
			continue
		if not editing.has(grid):
			editing[grid] = true
			grid.begin_batch_edit()
		var info := grid.remove_block(_cells[i])
		if BuildingSystem.free_build:
			continue
		_add_cost(back, BuildCost.of_block(info, grid.cell_size, true))
		for prop: Dictionary in info["detached_prop_data"]:
			_add_cost(back, BuildCost.prop_cost(prop))
	for grid: GridBase in editing:
		grid.end_batch_edit()
	var ids := _grid_ids
	remove()
	for id: Variant in ids:
		# Su grid, si era solo suya. La de un barco es cosa de su cuerpo.
		var grid := GridManager.get_grid(str(id))
		if grid is PlanetGrid and grid.get_block_count() == 0 and BlueprintSite.cells_on(grid).is_empty():
			GridManager.remove_grid(grid.grid_id)
	return back


static func _add_cost(total: Dictionary, cost: Dictionary) -> void:
	for id: StringName in cost:
		BuildCost.add(total, id, int(cost[id]))


# --- Fantasma y puntería ----------------------------------------------------------------------------

func _refresh_ghost() -> void:
	super()
	for ghost in _prop_ghosts:
		ghost.queue_free()
	_prop_ghosts.clear()
	for i in _state.size():
		if _state[i] == State.PENDING and _keys[i] is int:
			_add_prop_ghost(_data["grids"][_grid_of[i]]["props"][_keys[i]])


func _add_prop_ghost(info: Dictionary) -> void:
	var item := ItemCatalog.get_item(StringName(str(info["item_id"])))
	if item == null or item.scene_path == "":
		return
	var visual := (load(item.scene_path) as PackedScene).instantiate() as Node3D
	if visual is HideSailVisual:
		visual.configure(SailDesign.from_state(info.get("state", {})))
	visual.transform = GridBase._array_to_transform(info["local_transform"])
	add_child(visual)
	BuildPreview.ghostify(visual, _ghost_material)
	_prop_ghosts.append(visual)


## Una vela por poner no tiene celdas: se apunta a su caja.
func ray_distance(origin: Vector3, direction: Vector3, max_distance: float) -> float:
	if not _prop_ghosts.is_empty() and _blocks_left == 0:
		var to_local := global_transform.affine_inverse()
		var span := _slab(to_local * origin, (to_local.basis * direction).normalized(), _box)
		return -1.0 if span.y < 0.0 or span.x > max_distance else maxf(span.x, 0.0)
	return super(origin, direction, max_distance)
