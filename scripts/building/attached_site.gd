class_name AttachedSite
extends BlueprintSite

## Una obra sobre una construcción: lo que ya está en pie que se repara (RepairSite) o la pieza que se le
## añade (PieceSite, LooseSite). Va colgada de lo que la mueve (el cuerpo del barco o, si es estática, el planeta) y
## en el espacio de sus grids, así que la sigue al navegar, y las celdas de su blueprint son las de esas
## grids. Las busca por id: al convertirla en dinámica cambian de objeto, no de id.

## Cada cuánto mira si su construcción sigue ahí o se ha vuelto dinámica (s).
const RESYNC_TIME := 0.5

## Una grid de la construcción: con ella se encuentran las demás (las de su grupo).
var _anchor_id := ""
## Grids que tuvo que crear (se perdió la suya): si acaban vacías, se quitan.
var _created: Array = []
var _resync_left := RESYNC_TIME


## Empieza la obra de [data] en la construcción de [reference]. [grids] es la grid de cada una del
## blueprint (null: hay que crearla).
func _start(data: Dictionary, reference: GridBase, grids: Array, title: String) -> void:
	_anchor_id = reference.grid_id
	_attach(reference)
	_setup(data, title, true)
	_planet = reference.planet_node
	_grids = grids.duplicate()
	_grid_ids = _grids.map(func(grid: GridBase) -> String: return grid.grid_id if grid != null else "")
	_refresh_ghost()


## Su grid [gi]; si se perdió, otra alineada con la construcción.
func _grid(gi: int) -> GridBase:
	var grid: GridBase = GridManager.get_grid(str(_grid_ids[gi])) if gi < _grid_ids.size() else null
	if grid != null:
		_grids[gi] = grid
		return grid
	if _planet == null:
		return null
	grid = _new_grid(_cell_sizes[gi])
	if grid == null:
		return null
	GridBlueprint._restore_materials(grid, _data["grids"][gi])
	_grids[gi] = grid
	_grid_ids[gi] = grid.grid_id
	_created.append(grid.grid_id)
	return grid


## Una grid nueva de [cell_size] para la obra, o null si ya no hay dónde.
func _new_grid(cell_size: float) -> GridBase:
	var reference := _reference()
	return GridManager.create_grid_aligned(_planet, reference, cell_size) if reference != null else null


## Una grid de la construcción que sigue en pie, o null.
func _reference() -> GridBase:
	var grid := GridManager.get_grid(_anchor_id)
	if grid != null:
		return grid
	for id: Variant in _grid_ids:
		grid = GridManager.get_grid(str(id))
		if grid != null:
			_anchor_id = grid.grid_id
			return grid
	return null


## Se cuelga de lo que mueve a [reference] (el cuerpo del barco o el planeta), en el espacio de sus
## grids.
func _attach(reference: GridBase) -> void:
	var parent: Node3D = (reference as DynamicPlanetGrid)._body if reference is DynamicPlanetGrid else reference.planet_node
	if parent == null or not is_instance_valid(parent):
		return
	if get_parent() != parent:
		if get_parent() != null:
			get_parent().remove_child(self)
		parent.add_child(self)
	transform = parent.global_transform.affine_inverse() * reference.get_grid_world_transform()


func _process(delta: float) -> void:
	_resync_left -= delta
	if _resync_left > 0.0:
		return
	_resync_left = RESYNC_TIME
	var reference := _reference()
	if reference == null:
		_on_lost()
		return
	# Convertida en dinámica: ahora la mueve su cuerpo.
	var body: Node3D = (reference as DynamicPlanetGrid)._body if reference is DynamicPlanetGrid else null
	if body != null and get_parent() != body:
		_attach(reference)


## La construcción ya no está (desmontarla desde el menú devuelve lo aportado; aquí no se llega): lo
## aportado cae donde estaba y la obra se quita.
func _on_lost() -> void:
	_spill()
	remove()


## Lo aportado cae donde está la obra.
func _spill() -> void:
	var down := -global_basis.y
	for id: StringName in deposited:
		var data := ItemCatalog.get_item(id)
		if data != null and int(deposited[id]) > 0:
			DroppedItem.spawn_at(self, data, int(deposited[id]), get_center(), down)
	deposited = {}


## Acabada: quita las grids que tuvo que crear y se quedaron vacías. Devuelve las de la construcción.
func _complete() -> Array:
	for id: Variant in _created:
		var grid := GridManager.get_grid(str(id))
		if grid != null and grid.get_block_count() == 0 and grid.get_all_props().is_empty():
			GridManager.remove_grid(grid.grid_id)
	var reference := _reference()
	remove()
	return GridManager.get_grid_group(reference.grid_id) if reference != null else []


# --- Guardado -----------------------------------------------------------------------------------------

## Con qué clave se guarda (BlueprintSite.restore_all).
func _kind() -> String:
	return ""


func get_save_data() -> Dictionary:
	var out := super()
	out["kind"] = _kind()
	out["anchor_id"] = _anchor_id
	out["created"] = _created.duplicate()
	return out


## Se vuelve a poner como estaba en [entry], con las grids ya restauradas.
func resume(tree: SceneTree, entry: Dictionary) -> void:
	var planet := tree.root.get_node_or_null(str(entry.get("planet_path", ""))) as Node3D
	_anchor_id = str(entry.get("anchor_id", ""))
	_grid_ids = (entry.get("grid_ids", []) as Array).duplicate()
	var reference := _reference()
	if planet == null or not _resume_at(planet, reference, entry):
		push_warning("[%s] No se encontró la construcción de la obra '%s'" % [_kind(), entry.get("name", "")])
		free()
		return
	_setup(entry.get("blueprint", {}), str(entry.get("name", "")), true)
	_planet = planet
	_created = (entry.get("created", []) as Array).duplicate()
	_restore(entry)


## La pone en su sitio al cargar; false si ya no hay dónde.
func _resume_at(_on_planet: Node3D, reference: GridBase, _entry: Dictionary) -> bool:
	if reference == null:
		return false
	_attach(reference)
	return true
