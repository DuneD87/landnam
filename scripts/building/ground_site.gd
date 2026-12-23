class_name GroundSite
extends BlueprintSite

## Un objeto que se planta en el suelo (cofre, hoguera, lecho, banco de trabajo: GroundPlaceableTrait) puesto
## con el martillo sin llevarlo (B → Objetos): su fantasma, en su sitio. Pide el objeto ya fabricado. Con él,
## el clic del martillo o la E lo plantan; un colono constructor lo lleva si está en los cofres. En modo quitar
## un clic lo borra.
##
## Cuelga del planeta o, sobre una cubierta, del cuerpo del barco. No tiene grid.

const KIND := "ground"

var item: ItemData
var _visual: Node3D = null


## Deja el fantasma de [object] en [place]: el mundo o, con [ship], el espacio de su casco.
static func lay(object: ItemData, planet: Node, ship: DynamicGridBody, place: Transform3D) -> GroundSite:
	var site := GroundSite.new()
	site._begin(object, planet, ship)
	if ship != null:
		site.transform = place
	else:
		site.global_transform = place
	return site


func _begin(object: ItemData, planet: Node, ship: DynamicGridBody) -> void:
	item = object
	(ship if ship != null else planet).add_child(self)
	_setup({}, String(object.id), true)
	_planet = planet as Node3D
	_refresh_ghost()


## Su única entrada: el objeto.
func _build_entries() -> void:
	_grid_of = PackedInt32Array([0])
	_keys = [0]
	_cells = [Vector3i.ZERO]
	_costs = [{item.id: 1}]
	_amounts = PackedInt32Array([1])
	_total_work = 1.0


func get_title() -> String:
	return item.get_display_name()


func get_hint() -> String:
	return "OBJECT_SITE_HINT"


## No es de ninguna construcción.
func raises(_grid_id: String) -> bool:
	return false


func by_hand() -> bool:
	return true


# --- Plantarlo --------------------------------------------------------------------------------------

func work(_bodies: Array = []) -> Dictionary:
	var result := {"placed": 0, "sound": &"", "problem": &"missing", "finished": false, "grids": []}
	if is_complete() or not _can_pay(0):
		return result
	var ship := DynamicGridBody.holding(get_parent())
	var ground := item.get_trait(GroundPlaceableTrait) as GroundPlaceableTrait
	if ground.plant(get_parent(), ship, transform if ship != null else global_transform) == null:
		return result
	if not BuildingSystem.free_build:
		deposited.erase(item.id)
	_state[0] = State.DONE
	_recount()
	remove()
	result.merge({"placed": 1, "sound": &"wood", "problem": &"", "finished": true}, true)
	return result


func can_fill(i: int, inventory: Inventory) -> bool:
	return i == 0 and not is_complete() and (_can_pay(0) or (inventory != null and inventory.get_item_count(item) > 0))


func fill(i: int, inventory: Inventory) -> Dictionary:
	if can_fill(i, inventory) and not _can_pay(0):
		deposit(inventory)
	return work()


func take_out(_i: int) -> Dictionary:
	var back := take_deposited()
	remove()
	return back


# --- Fantasma y puntería ----------------------------------------------------------------------------

func _refresh_ghost() -> void:
	if _visual != null:
		return
	_visual = (item.get_trait(GroundPlaceableTrait) as GroundPlaceableTrait).preview_scene.instantiate() as Node3D
	_visual.process_mode = Node.PROCESS_MODE_DISABLED
	add_child(_visual)
	BuildPreview.ghostify(_visual, _ghost_material)
	_box = BuildPreview.visual_box(_visual, self)


func ray_distance(origin: Vector3, direction: Vector3, max_distance: float) -> float:
	var to_local := global_transform.affine_inverse()
	var span := _slab(to_local * origin, (to_local.basis * direction).normalized(), _box)
	return -1.0 if span.y < 0.0 or span.x > max_distance else maxf(span.x, 0.0)


func aimed_entry(origin: Vector3, direction: Vector3, max_distance: float) -> int:
	return 0 if ray_distance(origin, direction, max_distance) >= 0.0 else -1


# --- Guardado ---------------------------------------------------------------------------------------

func get_save_data() -> Dictionary:
	var out := super()
	out["kind"] = KIND
	out["item"] = String(item.id)
	out["ship"] = GroundPlaceableTrait.ship_id(self)
	return out


## Se vuelve a poner como estaba en [entry], con las grids (y los barcos) ya restauradas.
func resume(tree: SceneTree, entry: Dictionary) -> void:
	var object := ItemCatalog.get_item(StringName(str(entry.get("item", ""))))
	var planet := tree.root.get_node_or_null(str(entry.get("planet_path", "")))
	var ship: DynamicGridBody = null
	var ship_id := str(entry.get("ship", ""))
	if ship_id != "":
		var grid := GridManager.get_grid(ship_id) as DynamicPlanetGrid
		ship = grid._body as DynamicGridBody if grid != null else null
	if object == null or object.get_trait(GroundPlaceableTrait) == null or planet == null \
			or (ship_id != "" and ship == null):
		push_warning("[GroundSite] No se pudo restaurar el fantasma de '%s'" % entry.get("item", ""))
		free()
		return
	_begin(object, planet, ship)
	transform = GridBase._array_to_transform(entry.get("transform", []))
	_restore(entry)
