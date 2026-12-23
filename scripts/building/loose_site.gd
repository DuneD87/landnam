class_name LooseSite
extends PieceSite

## Lo suelto por construir de una construcción: los bloques, puertas, velas y antorchas que se pusieron con
## el martillo sin llevar sus materiales. Es una sola obra por construcción (on), con todos ellos, que crece
## con cada uno (add) y mengua al construirlos o quitarlos: solo tiene lo que falta. Lo construido ya no es
## suyo.
##
## Se le aporta y se martillea como a cualquier obra, y además se maneja de uno en uno (aimed_entry): el clic
## construye el apuntado si se lleva lo que cuesta (fill) y, en modo quitar, lo borra (take_out).
##
## Un colocable va cuando está en pie el bloque en el que se apoya; si ese bloque se quita, se borra. También
## lo que ya no cabe porque hay otro bloque en su celda.

const LOOSE_KIND := "loose"

## Lo que se ve de los colocables por poner, en translúcido, y por entrada, su caja (m, en el marco de la obra).
var _prop_ghosts: Array[Node3D] = []
var _prop_boxes := {}
## Las versiones de sus grids la última vez que miró si algo ya no cabe.
var _seen := 0
## Si ha puesto algo: lo puesto se borra de sus datos (_prune).
var _built_some := false


## Lo suelto de la construcción de [grid], o null si no hay nada.
static func on(grid: GridBase) -> LooseSite:
	for node in grid.planet_node.get_tree().get_nodes_in_group(GROUP):
		var site := node as LooseSite
		if site == null or site.is_queued_for_deletion():
			continue
		var reference := site._reference()
		if reference != null and (reference == grid or reference.is_same_origin_basis(grid)):
			return site
	return null


## Una obra nueva, aún sin nada, en la construcción de [grid].
static func begin(grid: GridBase) -> LooseSite:
	var site := LooseSite.new()
	var data := {"version": GridBlueprint.FORMAT_VERSION, "dynamic": false, "grids": []}
	site._start(data, grid, [], "")
	return site


## Si ya hay un colocable por poner en la cara [face] de la celda [cell] de [grid].
static func plans_prop(grid: GridBase, cell: Vector3i, face: Vector3i) -> bool:
	var site := on(grid)
	var gi := site._grid_ids.find(grid.grid_id) if site != null else -1
	if gi < 0:
		return false
	for prop: Dictionary in site._data["grids"][gi]["props"]:
		if GridBase._array_to_vec3i(prop["cell"]) == cell and GridBase._array_to_vec3i(prop["face"]) == face:
			return true
	return false


## Le añade [blocks] (celda de [grid] → bloque, como en las grids) y [props] (GridBlueprint.pack_prop).
func add(grid: GridBase, blocks: Dictionary, props: Array = []) -> void:
	var gi := _grid_ids.find(grid.grid_id)
	if gi < 0:
		gi = _grid_ids.size()
		_data["grids"].append({"cell_size": grid.cell_size, "blocks": {}, "props": [], "materials": {}})
		_grids.append(grid)
		_grid_ids.append(grid.grid_id)
	var entry: Dictionary = _data["grids"][gi]
	for cell: Vector3i in blocks:
		entry["blocks"][GridBlueprint.cell_key(cell)] = GridBlueprint.pack_block(blocks[cell])
	entry["props"].append_array(props)
	GridBlueprint._restore_materials(grid, entry)
	_reindex()
	_refresh_ghost()


func _kind() -> String:
	return LOOSE_KIND


func get_title() -> String:
	return tr("LOOSE_TITLE")


func get_hint() -> String:
	return "LOOSE_HINT"


func has_built() -> bool:
	return _built_some or super()


## Lo aportado de lo que piden: lo construido ya no cuenta.
func progress() -> float:
	var needed := BuildCost.total(_needed)
	return clampf(float(BuildCost.total(get_supplied())) / needed, 0.0, 1.0) if needed > 0 else 0.0


# --- De uno en uno ----------------------------------------------------------------------------------

func aimed_entry(origin: Vector3, direction: Vector3, max_distance: float) -> int:
	var best := -1
	var best_t := INF
	var hit := aimed_cell(origin, direction, max_distance)
	if not hit.is_empty():
		best_t = hit["distance"]
		best = _cells_by_grid[_grid_ids.find((hit["grid"] as GridBase).grid_id)][hit["cell"]]
	var to_local := global_transform.affine_inverse()
	for i: int in _prop_boxes:
		var t := _box_distance(to_local * origin, (to_local.basis * direction).normalized(), _prop_boxes[i], max_distance)
		if t >= 0.0 and t < best_t:
			best_t = t
			best = i
	return best


func can_fill(i: int, inventory: Inventory) -> bool:
	return i >= 0 and i < _state.size() and _can_put(i) \
		and (BuildingSystem.free_build or BuildCost.missing(_lacking(i), inventory).is_empty())


## Construye la entrada [i] con lo que haya aportado y, lo que falte, de [inventory]. Como work.
func fill(i: int, inventory: Inventory) -> Dictionary:
	var result := {"placed": 0, "sound": &"", "problem": &"missing", "finished": false, "grids": []}
	if not can_fill(i, inventory):
		return result
	if not BuildingSystem.free_build:
		var lacking := _lacking(i)
		BuildCost.pay(lacking, inventory)
		_add_cost(deposited, lacking)
	var sound := _sound_of(i)
	var grid := _grid(_grid_of[i])
	if grid != null and _place(i, grid, _other_grids()):
		result["placed"] = 1
		result["sound"] = sound
		result["problem"] = &""
	else:
		result["problem"] = &"blocked"
	_refresh_ghost()
	if is_complete():
		result["finished"] = true
		result["grids"] = _complete()
	return result


## Borra la entrada [i]. Devuelve lo aportado que ya no hace falta (id → cantidad).
func take_out(i: int) -> Dictionary:
	if i < 0 or i >= _state.size():
		return {}
	_state[i] = State.SKIPPED
	_refresh_ghost()
	if is_complete():
		return take_down()
	var spare := {}
	for id: StringName in deposited.keys():
		var extra := int(deposited[id]) - int(_needed.get(id, 0))
		if extra > 0:
			BuildCost.add(spare, id, extra)
			deposited[id] = int(deposited[id]) - extra
			if deposited[id] <= 0:
				deposited.erase(id)
	return spare


## Lo que le falta a lo aportado para pagar la entrada [i].
func _lacking(i: int) -> Dictionary:
	var out := {}
	for id: StringName in _costs[i]:
		var amount := int(_costs[i][id]) - int(deposited.get(id, 0))
		if amount > 0:
			out[id] = amount
	return out


# --- Lo que tiene -----------------------------------------------------------------------------------

## Un colocable espera al bloque en el que se apoya, no a los demás.
func _can_put(i: int) -> bool:
	if _keys[i] is String:
		return true
	var grid := GridManager.get_grid(str(_grid_ids[_grid_of[i]]))
	return grid != null and grid.has_block(_cells[i])


## El relleno de un casco (NavalCubeMerge) comparte celda con él: ya viene recortado.
func _put(i: int, grid: GridBase, others: Array) -> bool:
	if _keys[i] is String:
		var info: Dictionary = _data["grids"][_grid_of[i]]["blocks"][_keys[i]]
		if (info.get("naval_shape", {}) as Dictionary).get("infill", false):
			return GridBlueprint.place_block(grid, _cells[i], GridBlueprint.block_info(info))
	return super(i, grid, others)


func _setup(data: Dictionary, bp_name: String, force_static: bool) -> void:
	super(data, bp_name, force_static)
	_fit_box()


## Rehace las cuentas y la caja con lo que hay en los datos.
func _reindex() -> void:
	_build_entries()
	_state = PackedByteArray()
	_state.resize(_keys.size())
	_recount()
	_ghost_blocks.clear()
	_fit_box()


func _fit_box() -> void:
	var box := AABB()
	for i in _keys.size():
		var size := _cell_sizes[_grid_of[i]]
		var cell := AABB(Vector3(_cells[i]) * size, Vector3.ONE * size)
		box = cell if i == 0 else box.merge(cell)
	_box = box


## Quita de los datos lo ya construido y lo que se ha saltado. false si no había nada que quitar.
func _prune() -> bool:
	var gone := {}
	for i in _state.size():
		if _state[i] == State.PENDING:
			continue
		_built_some = _built_some or _state[i] == State.DONE
		var grid_data: Dictionary = _data["grids"][_grid_of[i]]
		if _keys[i] is String:
			grid_data["blocks"].erase(_keys[i])
			gone[-1] = true
		else:
			gone[grid_data["props"][_keys[i]]] = true
	if gone.is_empty():
		return false
	for grid_data: Dictionary in _data["grids"]:
		grid_data["props"] = grid_data["props"].filter(func(prop: Dictionary) -> bool: return not gone.has(prop))
	return true


func _process(delta: float) -> void:
	super(delta)
	var seen := 0
	for id: Variant in _grid_ids:
		var grid := GridManager.get_grid(str(id))
		seen += grid.edit_version if grid != null else 0
	if seen == _seen or is_queued_for_deletion():
		return
	_seen = seen
	_drop_impossible()


## Borra lo que ya no se puede poner: su celda está ocupada, o no hay bloque en el que se apoye. Lo aportado
## que sobre se queda en la obra; si no queda nada por poner, cae ahí.
func _drop_impossible() -> void:
	var changed := false
	for i in _state.size():
		var grid := GridManager.get_grid(str(_grid_ids[_grid_of[i]]))
		if grid != null and grid.has_block(_cells[i]) == (_keys[i] is String):
			_state[i] = State.SKIPPED
			changed = true
	if not changed:
		return
	_refresh_ghost()
	if is_complete():
		_spill()
		take_down()


# --- Fantasma y puntería ----------------------------------------------------------------------------

func _refresh_ghost() -> void:
	if _prune():
		_reindex()
	super()
	for ghost in _prop_ghosts:
		ghost.queue_free()
	_prop_ghosts.clear()
	_prop_boxes.clear()
	for i in _keys.size():
		if _keys[i] is int:
			_add_prop_ghost(i)


func _add_prop_ghost(i: int) -> void:
	var info: Dictionary = _data["grids"][_grid_of[i]]["props"][_keys[i]]
	var item := ItemCatalog.get_item(StringName(str(info["item_id"])))
	if item == null or item.scene_path == "":
		return
	var visual := (load(item.scene_path) as PackedScene).instantiate() as Node3D
	if visual is HideSailVisual:
		visual.configure(SailDesign.from_state(info.get("state", {})))
	visual.transform = GridBase._array_to_transform(info["local_transform"])
	visual.process_mode = Node.PROCESS_MODE_DISABLED
	add_child(visual)
	if visual.has_method("restore_prop_state"):
		visual.restore_prop_state(info.get("state", {}))
	BuildPreview.ghostify(visual, _ghost_material)
	_prop_ghosts.append(visual)
	var box := BuildPreview.visual_box(visual, self)
	_prop_boxes[i] = box
	_box = _box.merge(box)


func ray_distance(origin: Vector3, direction: Vector3, max_distance: float) -> float:
	var best := super(origin, direction, max_distance)
	var to_local := global_transform.affine_inverse()
	for box: AABB in _prop_boxes.values():
		var t := _box_distance(to_local * origin, (to_local.basis * direction).normalized(), box, max_distance)
		if t >= 0.0 and (best < 0.0 or t < best):
			best = t
	return best


static func _box_distance(origin: Vector3, direction: Vector3, box: AABB, max_distance: float) -> float:
	var span := _slab(origin, direction, box)
	return -1.0 if span.y < 0.0 or span.x > max_distance else maxf(span.x, 0.0)
