extends Node

## El ganado sin mundo (FarmAnimal.live): comer, beber, la leche y crecer el ternero; lo blando por
## defecto y starve_kills; guardarse. El cubo (LiquidContainerTrait, Liquids): llenarlo, beberlo y que
## lo que lleva se guarde con el inventario. Los objetos del ganado y que el granjero los venda. La cerca
## (Fence): cerrarla, lo de dentro, portillos, quitar postes y tramos, guardarse. El pesebre. La cría:
## preñarse con un macho cerca, parir, la cría que sale hembra o macho, y el tope del cercado. Que no
## se queden unos dentro de otros en el cercado.
## Lo que se ve (andar, seguir, ordeñar), en juego.
##   godot --headless --path . --audio-driver Dummy res://tests/world/test_livestock.tscn

var failures := 0


func _ready() -> void:
	Seasons.enabled = false
	_run()
	print("RESULT: %d failures" % failures)
	get_tree().quit(1 if failures > 0 else 0)


func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error("FAIL: " + message)
	else:
		print("PASS: ", message)


func _run() -> void:
	_check_items()
	_check_bucket()
	_check_needs()
	_check_calf()
	_check_animation()
	_check_save()
	_check_fence()
	_check_manger()
	_check_breeding()
	_check_spacing()


func _animal(kind: StringName) -> FarmAnimal:
	var animal := FarmAnimal.new()
	animal.setup(kind, null, null)
	animal.set_physics_process(false)
	return animal


## Las que solo nacen (no se venden).
const BORN_ONLY: Array[StringName] = [&"kid"]


func _check_items() -> void:
	for kind: StringName in FarmAnimal.SPECIES:
		if kind in BORN_ONLY:
			check(SettlementAnimal.SPECIES.has(kind), "%s tiene fauna para el modelo" % kind)
			continue
		var item := ItemCatalog.get_item(kind)
		check(item != null and item.icon != null, "%s existe con su icono" % kind)
		var livestock := item.get_trait(LivestockTrait) as LivestockTrait if item != null else null
		check(livestock != null and livestock.species == kind, "%s lleva LivestockTrait de su especie" % kind)
		check(SettlementAnimal.SPECIES.has(kind), "%s tiene fauna para el modelo y el sacrificio" % kind)
		var found := false
		for entry: Array in SettlementTrade.STOCK[&"garden"]:
			found = found or entry[0] == kind
		check(found, "el granjero vende %s" % kind)
	var bucket := ItemCatalog.get_item(&"wooden_bucket")
	check(bucket != null and bucket.icon != null and bucket.get_trait(LiquidContainerTrait) != null, "el cubo existe")
	check(load("res://data/recipes/stone/stone_workbench/wooden_bucket.tres") is RecipeData, "receta del cubo")
	for id: StringName in LivestockActions.FEED:
		check(ItemCatalog.get_item(id) != null, "se les da de comer %s, que existe" % id)


func _check_bucket() -> void:
	var data := ItemCatalog.get_item(&"wooden_bucket")
	var inventory := Inventory.new(4)
	inventory.add_item(data, 2)
	var first := LivestockActions.bucket_for(inventory, data, Liquids.MILK)
	check(first != null and LiquidContainerTrait.liquid_of(first) == &"", "un cubo vacío acepta leche")
	check(is_equal_approx(LiquidContainerTrait.pour(first, Liquids.MILK, 0.6), 0.6), "se echa leche")
	check(is_equal_approx(LiquidContainerTrait.pour(first, Liquids.MILK, 0.6), 0.4), "hasta lleno")
	check(LivestockActions.bucket_for(inventory, data, Liquids.MILK) != first, "lleno, el siguiente cubo")
	check(LivestockActions.bucket_with(inventory, data) == first, "se bebe del que lleva algo")
	check(is_equal_approx(LiquidContainerTrait.take(first, Liquids.SIP), Liquids.SIP), "un trago")
	check(Liquids.sip_of(Liquids.MILK) != null and Liquids.sip_of(Liquids.MILK).thirst > 0.0, "la leche quita la sed")
	check(not first.can_stack_with(inventory.items[1] if inventory.items[1] != first else inventory.items[0]),
		"un cubo con algo no se apila")
	var back := Inventory.new(4)
	back.restore_save_data(inventory.get_save_data())
	var restored := LivestockActions.bucket_with(back, data)
	check(restored != null and absf(LiquidContainerTrait.fill_of(restored) - 0.9) < 0.01, "lo que lleva el cubo se guarda")
	LiquidContainerTrait.take(first, 1.0)
	check(first.state.is_empty() and LiquidContainerTrait.liquid_of(first) == &"", "vacío ya no lleva nada")


func _check_needs() -> void:
	var cow := _animal(&"cow")
	check(cow.gives_milk() and cow.is_content(), "la vaca llega contenta y da leche")
	cow.live(0.5)
	check(cow.udder > 0.45 and cow.udder < 0.55, "medio día contenta, media ubre")
	cow.live(5.0)
	check(not cow.is_content() and cow.udder <= float(FarmAnimal.SPECIES[&"cow"].milk) * FarmAnimal.UDDER_DAYS,
		"sin comer ni beber se queda sin, y la ubre tiene tope")
	var udder := cow.udder
	cow.live(10.0)
	check(is_instance_valid(cow) and cow.udder == udder and cow.hungry_days > 9.0,
		"por defecto no muere: no da más leche y cuenta los días")
	cow.feed(1.0)
	cow.give_water(1.0)
	check(cow.is_content(), "comida y agua de la mano la contentan")
	check(is_equal_approx(cow.milk(0.3), minf(0.3, udder)), "se ordeña lo que tiene")
	cow.free()


func _check_calf() -> void:
	var calf := _animal(&"calf")
	check(not calf.gives_milk(), "el ternero no da leche")
	for i in 20:
		calf.feed(1.0)
		calf.give_water(1.0)
		calf.live(0.5)
	check(calf.species == &"cow" and calf.gives_milk(), "contento unos días, el ternero se hace vaca")
	calf.free()


func _check_animation() -> void:
	var camera := Camera3D.new()
	add_child(camera)
	camera.make_current()
	var cow := _animal(&"cow")
	cow.position = Vector3(0, 0, 25)
	add_child(cow)
	# No le toca actualizar la pose si está fuera de cámara.
	cow._phase = 1 - Engine.get_process_frames()
	cow._process(0.02)
	check(is_equal_approx(cow._anim_accum, 0.02), "fuera de cámara acumula tiempo sin posar")
	cow.position.z = -25
	cow._process(0.01)
	check(is_zero_approx(cow._anim_accum) and is_equal_approx(cow._anim_player.current_animation_position, 0.03),
		"al entrar en cámara recupera el tiempo pendiente en el primer fotograma")
	cow.free()
	camera.free()


func _check_save() -> void:
	var goat := _animal(&"goat")
	goat.food = 0.7
	goat.udder = 0.25
	var data := goat.save_data()
	var back := _animal(StringName(data.species))
	back.restore(data)
	check(back.species == &"goat" and is_equal_approx(back.food, 0.7) and is_equal_approx(back.udder, 0.25),
		"se guarda la especie, la comida y la leche")
	goat.free()
	back.free()


## Una cerca cuadrada de [side] m con un poste cada [step] m, sin cerrar.
func _square(side: float, step: float) -> Fence:
	var fence := Fence.create(self, Vector3.ZERO, Vector3.UP)
	var corners := [Vector3(0, 0, 0), Vector3(side, 0, 0), Vector3(side, 0, side), Vector3(0, 0, side)]
	for c in 4:
		var a: Vector3 = corners[c]
		var b: Vector3 = corners[(c + 1) % 4]
		var count := roundi(side / step)
		for k in range(1, count + 1):
			if c == 3 and k == count:
				break
			fence.add_post(a.lerp(b, float(k) / count))
	return fence


func _check_fence() -> void:
	var fence := _square(6.0, 2.0)
	check(fence.posts.size() == 12 and fence.segment_count() == 11, "una cerca de 12 postes y 11 tramos")
	check(not fence.contains(Vector3(3, 0, 3)), "abierta no es un cercado")
	fence.close_loop()
	check(fence.closed and fence.segment_count() == 12, "cerrada, el último poste se une al primero")
	check(fence.contains(Vector3(3, 0, 3)) and not fence.contains(Vector3(8, 0, 3)), "lo de dentro y lo de fuera")
	check(absf(fence.area() - 36.0) < 0.01, "mide 36 m²")
	check(Fence.pen_at(get_tree(), Vector3(2, 0, 4)) == fence, "se encuentra el cercado de un sitio")
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var inside := fence.random_inside(rng, 1.0)
	check(inside.is_finite() and fence.contains(inside) and inside.x > 0.9 and inside.x < 5.1,
		"se pasea por dentro, lejos de la cerca")
	var part := fence.part_at(Vector3(1.0, 0.5, 0.05), 0.6)
	check(part.get("kind") == &"segment" and int(part.index) == 0, "se apunta un tramo")
	part = fence.part_at(Vector3(2.1, 0.5, 0.0), 0.6)
	check(part.get("kind") == &"post" and int(part.index) == 1, "se apunta un poste")
	fence.set_gate(0, true)
	check(fence.segment_cost(0) == FenceMesh.GATE_COST and fence.get_child_count() > 0, "un portillo en el tramo")
	var data := fence.get_save_data()
	var back := Fence.create(self, Vector3.ZERO, Vector3.UP)
	back.restore_save_data(data)
	check(back.closed and back.posts.size() == 12 and back.gates.has(0), "se guarda, con su portillo")
	back.queue_free()
	var refund := fence.remove_post(6)
	check(not fence.closed and fence.posts.size() == 11, "quitar un poste abre el cercado")
	check(int(refund.get(&"wood_01", 0)) == 1 and int(refund.get(&"branch_01", 0)) == 6, "devuelve el poste y sus varas")
	check(fence.gates.size() == 1, "el portillo sigue en su tramo")
	var before := get_tree().get_nodes_in_group(Fence.GROUP).size()
	fence.remove_segment(3)
	check(fence.posts.size() == 4 and get_tree().get_nodes_in_group(Fence.GROUP).size() == before + 1,
		"quitar un tramo de una abierta la parte en dos")
	for node in get_tree().get_nodes_in_group(Fence.GROUP):
		node.queue_free()


func _check_manger() -> void:
	var rules := MangerInventoryRules.new()
	check(rules.accepts(0, ItemCatalog.get_item(&"barley")) and not rules.accepts(0, ItemCatalog.get_item(&"raw_meat")),
		"en el pesebre solo cebada y habas")
	check(ItemCatalog.get_item(&"manger") != null and load("res://data/recipes/stone/stone_workbench/manger.tres") is RecipeData,
		"el pesebre existe y se fabrica")
	var manger := (load("res://scenes/world/manger.tscn") as PackedScene).instantiate() as Storage
	add_child(manger)
	manger.inventory.add_item(ItemCatalog.get_item(&"barley"), 10)
	var cow := _animal(&"cow")
	cow.food = 0.1
	check(FarmAnimal.has_feed(manger) and cow._wants(manger), "con hambre y sin pasto va al pesebre")
	cow._consume(manger)
	check(cow.food > 1.0 and manger.inventory.get_item_count(ItemCatalog.get_item(&"barley")) < 10,
		"come del pesebre hasta llenarse")
	cow.free()
	manger.queue_free()


## Cría sin mundo: un Livestock con su planeta en (0, -1000, 0), así la vertical es +Y.
func _check_breeding() -> void:
	var host := Node3D.new()
	add_child(host)
	var terrain := Node3D.new()
	host.add_child(terrain)
	terrain.global_position = Vector3(0, -1000, 0)
	var player := Node3D.new()
	add_child(player)
	player.global_position = Vector3(0, 0, 50)
	var keeper := Livestock.new()
	add_child(keeper)
	keeper.setup(host, terrain, player)
	var cow := _spawn(keeper, &"cow", Vector3(0, 0, 0))
	var bull := _spawn(keeper, &"bull", Vector3(4, 0, 0))
	check(cow.is_female() and bull.mates_with(cow) and not cow.mates_with(bull), "la vaca cría con el toro")
	check(keeper.find_mate(cow) == bull, "encuentra al toro cerca")
	cow._try_mate()
	check(cow.pregnant == 0.0, "con el toro cerca y sitio, preñada")
	for i in 20:
		for animal in keeper.animals():
			animal.feed(1.0)
			animal.give_water(1.0)
		cow.live(0.5)
		if cow.pregnant < 0.0:
			break
	var young: FarmAnimal
	for animal in keeper.animals():
		if animal.species == &"calf":
			young = animal
	check(young != null and keeper.animals().size() == 3, "pasada la preñez, pare un ternero")
	check(cow.pregnant < 0.0 and cow.rest_days > 0.0 and not cow.can_conceive(), "tras parir descansa")
	if young != null:
		check(young.adult in [&"cow", &"bull"], "el ternero nacido será vaca o toro")
		young.adult = &"bull"
		for i in 20:
			young.feed(1.0)
			young.give_water(1.0)
			young.live(0.5)
		check(young.species == &"bull", "y crece en lo que le tocó")
	# El tope: un cercado de 4 × 4 (16 m²) con la vaca dentro (12) no tiene sitio para un ternero (6).
	for animal in keeper.animals():
		if animal != cow and animal != bull:
			keeper.remove(animal)
	cow.rest_days = 0.0
	var pen := _square(4.0, 2.0)
	pen.close_loop()
	cow.global_position = Vector3(2, 0, 2)
	check(pen.contains(cow.global_position) and keeper.room_left(cow) < 6.0, "en un cercado pequeño no cabe una cría")
	cow._try_mate()
	check(cow.pregnant < 0.0, "sin sitio no se preña")
	check(LivestockActions.breeding_status(cow) != "", "y lo dice al mirarla")
	var goat := _spawn(keeper, &"goat", Vector3(40, 0, 0))
	check(keeper.find_mate(goat) == null, "sin macho cabrío cerca, la cabra no cría")
	pen.queue_free()
	keeper.queue_free()
	host.queue_free()
	player.queue_free()


func _spawn(keeper: Livestock, kind: StringName, at: Vector3) -> FarmAnimal:
	var local := at + Vector3(0, 1000, 0)
	var animal := keeper.spawn(kind, {"species": String(kind), "at": [local.x, local.y, local.z]})
	animal.set_physics_process(false)
	return animal


## Tres cabras en el mismo sitio de un cercado de 8 × 8: se va una (la de id mayor) y adonde va queda
## holgura con las otras.
func _check_spacing() -> void:
	var host := Node3D.new()
	add_child(host)
	var terrain := Node3D.new()
	host.add_child(terrain)
	terrain.global_position = Vector3(0, -1000, 0)
	var player := Node3D.new()
	add_child(player)
	player.global_position = Vector3(0, 0, 50)
	var keeper := Livestock.new()
	add_child(keeper)
	keeper.setup(host, terrain, player)
	var pen := _square(8.0, 2.0)
	pen.close_loop()
	var goats: Array[FarmAnimal] = []
	for i in 3:
		var goat := _spawn(keeper, &"goat", Vector3(4, 0, 4))
		goat.order_wait()
		goats.append(goat)
	goats.sort_custom(func(a: FarmAnimal, b: FarmAnimal) -> bool: return a.get_instance_id() < b.get_instance_id())
	check(not goats[0]._must_make_room() and goats[2]._must_make_room(), "encima unas de otras, se va la de id mayor")
	var frame := terrain.global_transform
	var spot := frame * goats[2]._next_stroll(frame)
	check(pen.contains(spot) and goats[2]._room_at(spot, goats[2]._neighbours(frame)) > 0.0,
		"y se va a un hueco del cercado, apartada de las otras")
	pen.queue_free()
	keeper.queue_free()
	host.queue_free()
	player.queue_free()
