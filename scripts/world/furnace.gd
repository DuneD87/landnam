class_name Furnace
extends FireStation

## Horno de fundición de la Edad del bronce, plantado en el suelo como la hoguera (lo planta
## SurvivalActions desde su objeto). Se ve con FurnaceVisual: una cuba de barro sobre un zócalo de
## piedras, con la boca delante y el fuelle de piel al lado. Tiene un hueco de combustible, que solo
## acepta lo que calienta para fundir (FuelTrait.smelt_heat: la madera poco, el carbón del todo),
## cuatro de crisol para la mena y dos de salida.
##
## Encendido, quema el combustible de una unidad en una unidad, como la hoguera, y funde lo del
## crisol con sus recetas (RecipeData con station = el horno y su time): cada segundo de fuego suma
## el calor de la pieza que arde y, al llegar al tiempo de la receta, gasta lo que pide y pone lo
## que sale en la salida. Con la salida llena, espera. De las recetas que se pueden hacer con lo del
## crisol, la que junta más cosas distintas: la aleación antes que un metal solo. Da algo de calor y
## de luz. Se abre con E en la columna de la derecha del inventario (InventoryUI.open_furnace) y se
## guarda con la partida. Ver docs/items.md.

const GROUP := &"furnace"
const ITEM_ID := &"smelting_furnace"
## Huecos del crisol (1-4) y de la salida (5-6).
const ORE_SLOTS := 4
const OUT_SLOTS := 2
const FIRST_OUT := 1 + ORE_SLOTS
## Calor a pie de horno (°C) y hasta dónde llega; luz, igual. Menos que la hoguera: el fuego va
## dentro.
const HEAT := 10.0
const HEAT_RADIUS := 4.0
const LIGHT_RADIUS := 6.0
const VISUAL := preload("res://scenes/world/smelting_furnace_visual.tscn")

## Lo que funde el combustible que arde ahora (FuelTrait.smelt_heat).
var fuel_heat := 0.0
## Calor que lleva la receta que funde (segundos a pleno calor, como RecipeData.time).
var progress := 0.0

## La receta a la que va el calor: si cambia lo del crisol y sale otra, se empieza de cero.
var _recipe: RecipeData


func _init() -> void:
	_heat = HEAT
	_heat_radius = HEAT_RADIUS
	_light_radius = LIGHT_RADIUS
	inventory.max_slots = FIRST_OUT + OUT_SLOTS
	inventory.rules = FurnaceInventoryRules.new()


func _ready() -> void:
	_enroll(GROUP, "furnace")
	add_child(inventory)
	_visual = VISUAL.instantiate()
	add_child(_visual)
	_add_collision(FurnaceVisual.RADIUS, FurnaceVisual.HEIGHT, FurnaceVisual.HEIGHT * 0.5)
	# Delante de la boca, para que alumbre el suelo de donde se trabaja.
	_add_light(Color(1.0, 0.6, 0.32), 2.2, LIGHT_RADIUS + 2.0, FurnaceVisual.MOUTH + Vector3(0.0, 0.05, 0.25))
	# La llama asoma por la chimenea.
	_add_flame(0.45, 0.22, FurnaceVisual.HEIGHT - 0.06)
	_add_audio(_light)
	_apply_lit()


func _burn(seconds: float) -> void:
	advance(seconds)


func _fuel_taken(fuel: FuelTrait) -> void:
	fuel_heat = fuel.smelt_heat


## Consume todo el tiempo, aunque pase por varias piezas de combustible, y funde con el calor de
## cada una mientras ha ardido.
func advance(seconds: float) -> void:
	if not lit or seconds <= 0.0:
		return
	var remaining := seconds
	while remaining > 0.0:
		if fuel_left <= 0.0 and not _take_fuel():
			fuel_left = 0.0
			break
		var step := minf(remaining, fuel_left)
		fuel_left = maxf(fuel_left - step, 0.0)
		remaining -= step
		_smelt(step * fuel_heat)
	if fuel_left <= 0.0 and not has_fuel():
		extinguish()


## Lo que funde en el horno (va en el crisol): lo que pide alguna de sus recetas.
static func smelts(id: StringName) -> bool:
	for recipe in Recipes.of_station(ITEM_ID):
		if recipe.inputs.has(id):
			return true
	return false


## La receta que funde (o fundiría encendido): de las del horno que se pueden hacer con lo del
## crisol y caben en la salida, la que junta más cosas distintas; a igualdad, la primera del
## recetario. null si no hay.
func current_recipe() -> RecipeData:
	var best: RecipeData = null
	for recipe in Recipes.of_station(ITEM_ID):
		if best != null and recipe.inputs.size() <= best.inputs.size():
			continue
		if _has_inputs(recipe) and _out_room(ItemCatalog.get_item(recipe.result)) >= recipe.amount:
			best = recipe
	return best


## De 0 a 1, lo que lleva fundido la receta de ahora.
func smelt_ratio() -> float:
	var recipe := current_recipe()
	if recipe == null or recipe != _recipe:
		return 0.0
	return clampf(progress / maxf(recipe.time, 1.0), 0.0, 1.0)


## El horno más cercano a [world_pos] a menos de [reach] (m), o null.
static func nearest(tree: SceneTree, world_pos: Vector3, reach: float = REACH) -> Furnace:
	return closest(tree, GROUP, world_pos, reach) as Furnace


## Suma [heat] (segundos a pleno calor) a lo que se funde; al acabar una receta sigue con la
## siguiente si queda calor.
func _smelt(heat: float) -> void:
	while heat > 0.0:
		var recipe := current_recipe()
		if recipe != _recipe:
			_recipe = recipe
			progress = 0.0
		if recipe == null:
			return
		var time := maxf(recipe.time, 1.0)
		var step := minf(heat, time - progress)
		progress += step
		heat -= step
		if progress < time - 1e-4:
			return
		_finish(recipe)
		progress = 0.0


## Gasta del crisol lo que pide [recipe] y pone lo que sale en la salida.
func _finish(recipe: RecipeData) -> void:
	for id: StringName in recipe.inputs:
		var left: int = recipe.inputs[id]
		for slot in range(1, FIRST_OUT):
			var item := inventory.items[slot]
			if left <= 0 or item == null or item.data.id != id:
				continue
			var taken := mini(left, item.quantity)
			item.remove(taken)
			left -= taken
			if item.is_empty():
				inventory.items[slot] = null
	var result: ItemData = ItemCatalog.get_item(recipe.result)
	var left := recipe.amount
	# Primero sobre lo que ya hay de eso, luego en un hueco libre. La salida no admite nada de
	# fuera (FurnaceInventoryRules), así que se pone a mano.
	for pass_empty in [false, true]:
		for slot in range(FIRST_OUT, FIRST_OUT + OUT_SLOTS):
			if left <= 0:
				break
			var item := inventory.items[slot]
			if item == null and pass_empty:
				var put := mini(left, maxi(result.max_stack, 1) if result.stackable else 1)
				inventory.items[slot] = InventoryItem.new(result, put)
				left -= put
			elif item != null and not pass_empty and item.data.id == result.id:
				left = item.add(left)
	inventory.inventory_changed.emit()


func _has_inputs(recipe: RecipeData) -> bool:
	for id: StringName in recipe.inputs:
		var have := 0
		for slot in range(1, FIRST_OUT):
			var item := inventory.items[slot]
			if item != null and item.data.id == id:
				have += item.quantity
		if have < recipe.inputs[id]:
			return false
	return true


## Cuántos de [data] caben todavía en la salida.
func _out_room(data: ItemData) -> int:
	if data == null:
		return 0
	var stack := maxi(data.max_stack, 1) if data.stackable else 1
	var room := 0
	for slot in range(FIRST_OUT, FIRST_OUT + OUT_SLOTS):
		var item := inventory.items[slot]
		if item == null:
			room += stack
		elif item.data.id == data.id:
			room += maxi(stack - item.quantity, 0)
	return room


func get_save_data() -> Dictionary:
	var data := super()
	data["fuel_heat"] = fuel_heat
	data["progress"] = progress
	data["recipe"] = String(_recipe.result) if _recipe != null else ""
	return data


func restore_save_data(data: Dictionary) -> void:
	fuel_heat = float(data.get("fuel_heat", 0.0))
	progress = float(data.get("progress", 0.0))
	_recipe = null
	var saved_recipe := StringName(data.get("recipe", ""))
	for recipe in Recipes.of_station(ITEM_ID):
		if recipe.result == saved_recipe:
			_recipe = recipe
	super(data)
