class_name PieceSite
extends AttachedSite

## La obra de una pieza naval (NavalPiece). Se coloca sin pagar nada y se levanta como cualquier obra
## (BlueprintSite): los materiales con la E y a martillazos, o la hacen los colonos.
##
## Comparte grid con lo que haya en ella: el casco al que se engancha y las otras piezas por construir. Por
## eso se apunta solo por sus celdas, y al desmontarla (take_down) solo se va lo suyo. Lo suelto por construir
## (LooseSite) también es así.
##
## Si no queda nada de la construcción sigue donde estaba, como las obras; en un barco, se va con él.

const KIND := "piece"


## Deja la obra de [data] (celdas de [grid]) en la construcción de [grid].
static func lay(data: Dictionary, grid: GridBase, title: String) -> PieceSite:
	var site := PieceSite.new()
	GridBlueprint._restore_materials(grid, data["grids"][0])
	site._start(data, grid, [grid], title)
	return site


func _kind() -> String:
	return KIND


## Por id: la grid es de la construcción, y su objeto cambia al hacerla dinámica.
func _is_own(grid: GridBase) -> bool:
	return grid != null and _grid_ids.has(grid.grid_id)


func aims_whole(_grid_hit: GridBase) -> bool:
	return false


## Es un añadido: la casa, el pozo o la muralla de esa grid no son esta obra.
func raises(_grid_id: String) -> bool:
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


func _complete() -> Array:
	var ids := _grid_ids
	var result := super()
	_drop_empty(ids)
	return result.filter(func(grid: GridBase) -> bool: return GridManager.get_grid(grid.grid_id) == grid)


## Quita las grids de [ids] que se quedan sin nada ni obra. La de un barco es cosa de su cuerpo.
static func _drop_empty(ids: Array) -> void:
	for id: Variant in ids:
		var grid := GridManager.get_grid(str(id))
		if grid is PlanetGrid and grid.get_block_count() == 0 and grid.get_all_props().is_empty() \
				and BlueprintSite.cells_on(grid).is_empty():
			GridManager.remove_grid(grid.grid_id)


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
	_drop_empty(ids)
	return back


static func _add_cost(total: Dictionary, cost: Dictionary) -> void:
	for id: StringName in cost:
		BuildCost.add(total, id, int(cost[id]))
