extends RefCounted

## Los fuegos de la base se mantienen solos: mientras viva algún colono, cada TICK s se les echa leña de
## los cofres de la base antes de que se apaguen, sin que nadie tenga que mandarlo ni ir a hacerlo. Los
## hogares de las casas (Campfire.hearth) se encienden también solos; una hoguera suelta solo se mantiene
## si alguien la ha encendido. En los cofres siempre queda una reserva (RESERVE), para no dejar sin leña al
## constructor. Lo mismo la cerveza: al barril vacío (AleBarrel) le echan cebada de los cofres, de la que
## pasa de la reserva para sembrar (BARLEY_RESERVE), y agua de los bebederos. Lo lleva
## SettlementCompanions. Ver docs/villagers.md (El descanso, Las veladas).

const TICK := 3.0
## Con menos de LOW s de fuego, leña hasta tener FULL s.
const LOW := 300.0
const FULL := 600.0
const RESERVE := 10
const AleBarrel := preload("res://scripts/world/ale_barrel.gd")
const BARLEY_RESERVE := 20
## Lo que se deja siempre en los bebederos (tragos) y lo menos que se pone a fermentar (medidas).
const WATER_RESERVE := 15
const LEAST_BARLEY := 4

var _tick := 0.0


func tick(delta: float, settlers: Array[Companion]) -> void:
	_tick -= delta
	if _tick > 0.0:
		return
	_tick = TICK
	var homes: Array[Vector3] = []
	for c in settlers:
		if is_instance_valid(c) and not c.dead and c.base_position().is_finite():
			homes.append(c.base_position())
	if homes.is_empty():
		return
	var tree := settlers[0].get_tree()
	for node in tree.get_nodes_in_group(Campfire.GROUP):
		var fire := node as Campfire
		if fire == null or not fire.is_inside_tree() or fire.is_queued_for_deletion() or not (fire.lit or fire.hearth):
			continue
		var at := fire.global_position
		if fire.lit and fire.burn_seconds_left() >= LOW:
			continue
		for home in homes:
			if home.distance_to(at) <= Companion.BASE_RADIUS:
				_feed(tree, fire, home)
				break
	for node in tree.get_nodes_in_group(AleBarrel.GROUP):
		var barrel := node as AleBarrel
		if barrel == null or not barrel.is_inside_tree() or barrel.is_queued_for_deletion() or barrel.wants_barley() <= 0:
			continue
		for home in homes:
			if home.distance_to(barrel.global_position) <= Companion.BASE_RADIUS:
				_brew(tree, barrel, home)
				break


## Los cofres de la base de [home] (no los barriles de comida).
func _chests(tree: SceneTree, home: Vector3) -> Array[Storage]:
	var out: Array[Storage] = []
	for node in tree.get_nodes_in_group(Storage.GROUP):
		var chest := node as Storage
		if chest != null and chest.is_inside_tree() and not chest.is_queued_for_deletion() and not chest.feeder \
				and chest.global_position.distance_to(home) <= SettlerWork.CHEST_REACH:
			out.append(chest)
	return out


## Cebada y agua para [barrel], de lo que sobra en la base de [home].
func _brew(tree: SceneTree, barrel: AleBarrel, home: Vector3) -> void:
	var barley := ItemCatalog.get_item(AleBarrel.BARLEY)
	var chests := _chests(tree, home)
	var troughs := WaterTrough.around(tree, home, SettlerWork.CHEST_REACH, barrel.global_position)
	var water := -WATER_RESERVE
	for trough in troughs:
		water += trough.water
	var amount := mini(mini(barrel.wants_barley(), SettlerTask.stock(chests, barley) - BARLEY_RESERVE),
		water * AleBarrel.BARLEY_PER_SIP)
	if amount < LEAST_BARLEY:
		return
	var left := amount
	for chest in chests:
		left -= chest.inventory.remove_item(barley, mini(left, chest.inventory.get_item_count(barley)))
		if left <= 0:
			break
	left = AleBarrel.water_for(amount)
	for trough in troughs:
		left -= trough.take(left)
	barrel.brew(amount)


## Leña para [fire] de los cofres de la base de [home] y, si estaba apagado, lo enciende.
func _feed(tree: SceneTree, fire: Campfire, home: Vector3) -> void:
	var wood := ItemCatalog.get_item(SettlerWork.WOOD_ID)
	var burn := (wood.get_trait(FuelTrait) as FuelTrait).burn_time
	var want := ceili((FULL - fire.burn_seconds_left()) / burn)
	var bag := fire.inventory
	var stock := bag.items[Campfire.FUEL_SLOT]
	if want > 0 and (stock == null or stock.data == wood):
		var chests := _chests(tree, home)
		var have := SettlerTask.stock(chests, wood)
		var room := bag.capacity(Campfire.FUEL_SLOT, wood) - (stock.quantity if stock != null else 0)
		var left := mini(mini(want, have - RESERVE), room)
		var got := 0
		for chest in chests:
			if got >= left:
				break
			got += chest.inventory.remove_item(wood, mini(left - got, chest.inventory.get_item_count(wood)))
		if got > 0:
			if stock == null:
				bag.items[Campfire.FUEL_SLOT] = InventoryItem.new(wood, got)
			else:
				stock.quantity += got
			bag.inventory_changed.emit()
	if not fire.lit and fire.has_fuel():
		fire.ignite()
