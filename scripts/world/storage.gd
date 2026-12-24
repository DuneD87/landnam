class_name Storage
extends PlacedStructure

## Contenedor del mundo. Su ItemData aporta StorageTrait y GroundPlaceableTrait; cada instancia
## tiene contenido propio. Las escenas solo eligen el objeto, el aspecto y la colisión.
## Los colonos dejan en él lo que sacan si acepta su oficio (jobs; vacío, todos: SettlerWork). El
## barril de comida (feeder; su objeto se llama aún feeding_trough, de cuando era un comedero) es aparte: solo
## admite comida, de él comen los colonos y solo el cocinero deja en él (lo asado).
const GROUP := &"storage"

@export var item_id: StringName

var inventory := Inventory.new()
## Los oficios de los colonos que dejan aquí lo que sacan (SettlerWork.JOB_IDS); vacío, todos.
var jobs: Array[StringName] = []
## Barril de comida (StorageTrait.feeder).
var feeder := false


func _ready() -> void:
	var data := ItemCatalog.get_item(item_id)
	var config := data.get_trait(StorageTrait) as StorageTrait if data != null else null
	if config == null:
		push_error("Storage: '%s' necesita StorageTrait" % item_id)
		return
	inventory.max_slots = config.slots
	inventory.rules = config.rules
	feeder = config.feeder
	add_child(inventory)
	_enroll(GROUP, item_id)


func use(player: PlayerController) -> bool:
	player.survival.open_storage(self)
	return true


func removal_problem() -> String:
	return "" if inventory.get_free_slots() == inventory.max_slots else tr("REMOVE_PLACED_EMPTY_FIRST")


## Si el colono de oficio [id] deja aquí lo que saca. En el barril de comida, nadie (el cocinero lo deja
## aparte: SettlerTask.feeders).
func accepts_job(id: StringName) -> bool:
	return not feeder and (jobs.is_empty() or jobs.has(id))


## Los barriles de comida a menos de [reach] m de [at] (mundo), del más cercano a [from] al más lejano.
static func feeders(tree: SceneTree, at: Vector3, reach: float, from: Vector3) -> Array[Storage]:
	var out: Array[Storage] = []
	for storage: Storage in within(tree, GROUP, at, reach, from):
		if storage.feeder:
			out.append(storage)
	return out


## Marca o desmarca el oficio [id].
func set_job(id: StringName, on: bool) -> void:
	if on and not jobs.has(id):
		jobs.append(id)
	elif not on:
		jobs.erase(id)


static func nearest(tree: SceneTree, position: Vector3) -> Storage:
	return closest(tree, GROUP, position, REACH) as Storage


func get_save_data() -> Dictionary:
	var data := super()
	data["inventory"] = inventory.get_save_data()
	data["jobs"] = jobs.map(func(id: StringName) -> String: return String(id))
	return data


func restore_save_data(data: Dictionary) -> void:
	super(data)
	jobs.clear()
	for id in data.get("jobs", []):
		jobs.append(StringName(id))
	if not inventory.restore_save_data(data.get("inventory", {})):
		push_error("Storage: no se pudo restaurar el contenido de '%s'" % entity_id)
