class_name Campfire
extends FireStation

## Hoguera plantada en el suelo (la planta SurvivalActions desde el objeto «Hoguera», asentada con
## GroundFit). Se ve con CampfireVisual: el corro de piedras, la leña y la ceniza. Tiene un
## hueco de combustible, que acepta cualquier cosa que arda (FuelTrait), y ocho de cocina, de una
## pieza cada uno, para lo que se asa (CookableTrait). Encendida, va quemando el combustible de una
## unidad en una unidad y asa lo de los huecos; sin combustible, se apaga. Además da calor y luz:
## SurvivalNeeds suma el calor a la temperatura que se siente y, a su luz, la oscuridad no quita
## cordura. Se abre con E en la columna de la derecha del inventario (InventoryUI.open_campfire) y
## se guarda con la partida. La de un hogar de casa (hearth, la pone House) no se desmonta. Ver
## docs/items.md.

const GROUP := &"campfire"
const ITEM_ID := &"campfire"
const COOK_SLOTS := 8
## Calor a pie de fuego (°C que se suman a lo que se siente) y hasta dónde llega; luz, igual.
const HEAT := 18.0
const HEAT_RADIUS := 6.0
const LIGHT_RADIUS := 9.0
## Al raso con temporal, la lluvia hace que se consuma antes.
const STORM_BURN := 1.6
## Lo que se ve: el corro, la leña y la ceniza (CampfireVisual).
const VISUAL := preload("res://scenes/world/campfire_visual.tscn")

## La de un hogar de casa (House): es parte de ella y no se desmonta.
var hearth := false
## Segundos de fuego que lleva cada hueco de cocina.
var progress: Array[float] = []


func _init() -> void:
	_heat = HEAT
	_heat_radius = HEAT_RADIUS
	_light_radius = LIGHT_RADIUS
	inventory.max_slots = 1 + COOK_SLOTS
	inventory.rules = CampfireInventoryRules.new()
	progress.resize(COOK_SLOTS)
	progress.fill(0.0)


func _ready() -> void:
	_enroll(GROUP, "campfire")
	add_child(inventory)
	_visual = VISUAL.instantiate()
	add_child(_visual)
	_add_collision(CampfireVisual.RADIUS, 0.24, 0.1)
	_add_light(Color(1.0, 0.68, 0.4), 3.0, LIGHT_RADIUS + 3.0, Vector3(0.0, 0.5, 0.0))
	_add_flame(0.75, 0.5, 0.04)
	_add_audio(_flame)
	_apply_lit()


func removal_problem() -> String:
	return tr("REMOVE_PLACED_HEARTH") if hearth else super()


func _burn(seconds: float) -> void:
	var burn_rate := 1.0
	var weather := get_tree().get_first_node_in_group("weather")
	if weather != null and weather.get_current_weather_name() == "storm" and not weather.is_sheltered():
		burn_rate = STORM_BURN
	advance(seconds, burn_rate)


## Consume todo el tiempo, incluso si atraviesa varias piezas de combustible. Solo se cocina
## durante el tiempo que ha habido fuego, también en la última fracción antes de apagarse.
func advance(seconds: float, burn_rate := 1.0) -> void:
	if not lit or seconds <= 0.0 or burn_rate <= 0.0:
		return
	var cooking := 0.0
	var remaining := seconds
	while remaining > 0.0:
		if fuel_left <= 0.0 and not _take_fuel():
			fuel_left = 0.0
			extinguish()
			break
		var step := minf(remaining, fuel_left / burn_rate)
		fuel_left = maxf(fuel_left - step * burn_rate, 0.0)
		remaining -= step
		cooking += step
	if fuel_left <= 0.0 and not has_fuel():
		extinguish()
	for i in COOK_SLOTS:
		var item := inventory.items[1 + i]
		var cookable := item.data.get_trait(CookableTrait) as CookableTrait if item != null else null
		if cookable == null:
			continue
		progress[i] += cooking
		if progress[i] >= cookable.cook_time:
			var result: ItemData = ItemCatalog.get_item(cookable.result)
			if result != null:
				inventory.items[1 + i] = InventoryItem.new(result, item.quantity)
			progress[i] = 0.0
			inventory.inventory_changed.emit()


## Lo que cabe en el hueco: el de combustible, un montón; los de cocina, una pieza.
func capacity(slot: int, data: ItemData) -> int:
	return inventory.capacity(slot, data)


## De 0 a 1, lo que lleva asado el hueco de cocina [i] (0-7).
func cook_ratio(i: int) -> float:
	var item := inventory.items[1 + i]
	var cookable := item.data.get_trait(CookableTrait) as CookableTrait if item != null else null
	if cookable == null or cookable.cook_time <= 0.0:
		return 0.0
	return clampf(progress[i] / cookable.cook_time, 0.0, 1.0)


## La hoguera más cercana a [world_pos] a menos de [reach] (m), o null.
static func nearest(tree: SceneTree, world_pos: Vector3, reach: float = REACH) -> Campfire:
	return closest(tree, GROUP, world_pos, reach) as Campfire


func get_save_data() -> Dictionary:
	var data := super()
	data["progress"] = Array(progress)
	data["hearth"] = hearth
	return data


func restore_save_data(data: Dictionary) -> void:
	var saved: Array = data.get("progress", [])
	for i in mini(saved.size(), COOK_SLOTS):
		progress[i] = float(saved[i])
	hearth = bool(data.get("hearth", false))
	super(data)
