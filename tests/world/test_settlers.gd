extends Node

## Los colonos y el grupo que acompaña al jugador, sin el planeta: sobre un suelo llano de física, con
## un jugador de pega. Comprueba la formación (cuña y fila) y las órdenes al grupo (esperad, seguidme,
## a la base con su trabajo), el constructor (lleva del cofre a la obra y la levanta; parado sin
## martillo o sin material; lejos del jugador), el guardia (ronda, turnos y cuándo duerme), el
## cocinero (del cofre a la hoguera y lo asado al cofre o al comedero; lejos), las comidas (comen del
## comedero; con hambre van a medio ritmo), la sed (beben del bebedero, lejos sin moverse y cerca
## andando; el aguador lo llena), los bordes (no se tira de un risco, sí baja un escalón), el cazador lejos, lo que se guarda de cada trabajo,
## el equipo del morral (ropa, armadura, escudo, arco), rodear una pared siguiendo al jugador y nadar.
##   godot --headless --path . --audio-driver Dummy res://tests/world/test_settlers.tscn [-- --only=swim,climb]

const BaseFires := preload("res://scripts/world/base_fires.gd")
const SettlerLeisure := preload("res://scripts/world/settler_leisure.gd")
const AleBarrel := preload("res://scripts/world/ale_barrel.gd")
const FireGathering := preload("res://scripts/world/fire_gathering.gd")
const Furniture := preload("res://scripts/world/furniture.gd")
const SettlerBonds := preload("res://scripts/world/settler_bonds.gd")
const RADIUS := 10000.0
const SPEEDUP := 8.0

## El compañero con la hora que diga la prueba (sin sol no hay hora solar).
class TestCompanion extends Companion:
	var hour := 10.0

	func solar_hour() -> float:
		return hour


## El planeta de pega para el agua (_check_swim): el mar a [sea] m del centro.
class FakeCore extends RefCounted:
	var has_water := true
	var radius := 0.0
	var water_radius := 0.0
	## La red de ríos (RiverField); vacía, ninguno.
	var rivers := {}

	func get_river_network() -> Dictionary:
		return rivers

	## Sin cuevas: el mar llega a todas partes (Planet.is_sea_blocked).
	func is_sea_blocked(_point: Vector3) -> bool:
		return false


## Lo que trepa el jugador de pega (como ClimbController, para ClimbRoutes).
class FakeClimb extends RefCounted:
	var active := false
	var topping := false
	var normal := Vector3.BACK
	var frame := Transform3D.IDENTITY

	func is_active() -> bool:
		return active

	func on_ship() -> bool:
		return false

	func descending() -> bool:
		return false

	func topping_up() -> bool:
		return topping

	func wall_normal() -> Vector3:
		return normal

	func top_frame() -> Transform3D:
		return frame


class FakeLoader extends Node3D:
	var planet := FakeCore.new()
	var global_pos := Vector3.ZERO


## El jugador de pega: un cuerpo que anda a [walk] (mundo) y sabe su velocidad real.
class FakePlayer extends CharacterBody3D:
	var walk := Vector3.ZERO
	var hotbar: Node = null
	var planet: Node = null
	var climb: FakeClimb = null

	func _physics_process(_delta: float) -> void:
		velocity = walk
		move_and_slide()


var failures := 0
var _terrain: Node3D
var _host: Node3D
var _player: FakePlayer
var _companions: SettlementCompanions
var _made := 0


func _ready() -> void:
	_run.call_deferred()


## Las secciones que pide la línea de órdenes (-- --only=swim,climb), o todas.
func _want(section: String) -> bool:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--only="):
			return section in arg.trim_prefix("--only=").split(",")
	return true


func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error("FAIL: " + message)
	else:
		print("PASS: ", message)


func _run() -> void:
	Engine.time_scale = SPEEDUP
	Engine.max_physics_steps_per_frame = 32
	GameManager.current_state = GameManager.State.PLAYING
	_build_world()
	await _wait(0.3)
	if _want("formation"):
		print("SECTION _check_formation t=%.1f" % (Time.get_ticks_msec() / 1000.0))
		await _check_formation()
	if _want("orders"):
		print("SECTION _check_orders t=%.1f" % (Time.get_ticks_msec() / 1000.0))
		await _check_orders()
	if _want("builder"):
		print("SECTION _check_builder t=%.1f" % (Time.get_ticks_msec() / 1000.0))
		await _check_builder()
	if _want("scaffold"):
		print("SECTION _check_scaffold t=%.1f" % (Time.get_ticks_msec() / 1000.0))
		await _check_scaffold()
	if _want("guard"):
		print("SECTION _check_guard t=%.1f" % (Time.get_ticks_msec() / 1000.0))
		await _check_guard()
	if _want("cook"):
		print("SECTION _check_cook t=%.1f" % (Time.get_ticks_msec() / 1000.0))
		await _check_cook()
	if _want("field_work"):
		print("SECTION _check_field_work t=%.1f" % (Time.get_ticks_msec() / 1000.0))
		await _check_field_work()
	if _want("field_delivery"):
		print("SECTION _check_field_delivery t=%.1f" % (Time.get_ticks_msec() / 1000.0))
		await _check_field_delivery()
	if _want("tree_dodge"):
		print("SECTION _check_tree_dodge t=%.1f" % (Time.get_ticks_msec() / 1000.0))
		await _check_tree_dodge()
	if _want("ledge"):
		print("SECTION _check_ledge t=%.1f" % (Time.get_ticks_msec() / 1000.0))
		await _check_ledge()
	if _want("thirst"):
		print("SECTION _check_thirst t=%.1f" % (Time.get_ticks_msec() / 1000.0))
		await _check_thirst()
	if _want("supplies"):
		print("SECTION _check_supplies t=%.1f" % (Time.get_ticks_msec() / 1000.0))
		await _check_supplies()
	if _want("gear"):
		print("SECTION _check_gear t=%.1f" % (Time.get_ticks_msec() / 1000.0))
		await _check_gear()
	if _want("follow_wall"):
		print("SECTION _check_follow_wall t=%.1f" % (Time.get_ticks_msec() / 1000.0))
		await _check_follow_wall()
	if _want("trail"):
		print("SECTION _check_trail t=%.1f" % (Time.get_ticks_msec() / 1000.0))
		await _check_trail()
	if _want("turns"):
		print("SECTION _check_turns t=%.1f" % (Time.get_ticks_msec() / 1000.0))
		await _check_turns()
	if _want("disposal"):
		print("--- borrar a medio vestir")
		await _check_disposal()
	if _want("detail"):
		print("SECTION _check_detail t=%.1f" % (Time.get_ticks_msec() / 1000.0))
		await _check_detail()
	if _want("swim"):
		print("SECTION _check_swim t=%.1f" % (Time.get_ticks_msec() / 1000.0))
		await _check_swim()
	if _want("climb"):
		print("SECTION _check_climb t=%.1f" % (Time.get_ticks_msec() / 1000.0))
		await _check_climb()
	if _want("death"):
		print("SECTION _check_death t=%.1f" % (Time.get_ticks_msec() / 1000.0))
		await _check_death()
	if _want("meals"):
		_check_meals()
	if _want("hunter_away"):
		_check_hunter_away()
	if _want("saved"):
		_check_saved()
	if _want("talk"):
		_check_talk()
	if _want("far_zone"):
		_check_far_zone()
	if _want("task_cargo"):
		_check_task_cargo()
	if _want("task_cleanup"):
		_check_task_cleanup()
	await _clear()
	if _want("food_drop"):
		await _check_food_drop()
	if _want("zones"):
		await _check_zones()
	if _want("tools"):
		print("SECTION _check_tools t=%.1f" % (Time.get_ticks_msec() / 1000.0))
		await _check_tools()
	if _want("rest"):
		print("SECTION _check_rest t=%.1f" % (Time.get_ticks_msec() / 1000.0))
		await _check_rest()
	if _want("lodging"):
		print("SECTION _check_lodging t=%.1f" % (Time.get_ticks_msec() / 1000.0))
		await _check_lodging()
	if _want("table"):
		print("SECTION _check_table t=%.1f" % (Time.get_ticks_msec() / 1000.0))
		await _check_table()
	if _want("evening"):
		print("SECTION _check_evening t=%.1f" % (Time.get_ticks_msec() / 1000.0))
		await _check_evening()
	if _want("cold"):
		print("SECTION _check_cold t=%.1f" % (Time.get_ticks_msec() / 1000.0))
		await _check_cold()
	if _want("duties"):
		await _check_duties()
	await _clear()
	if _want("throne"):
		await _check_throne()
	await _clear()
	if _want("hunt_bow"):
		await _check_hunt_bow()
		await _clear()
	if _want("hunt_gear"):
		await _check_hunt_gear()
		await _clear()
	if _want("hunt_cover"):
		await _check_hunt_cover()
		await _clear()
	if _want("hunt_corpses"):
		await _check_hunt_corpses()
	Engine.time_scale = 1.0
	print("RESULT: %d failures" % failures)
	get_tree().quit(1 if failures > 0 else 0)


# --- El mundo de pega --------------------------------------------------------------------------------

func _build_world() -> void:
	_host = Node3D.new()
	_host.name = "Host"
	add_child(_host)
	# El «terreno» solo da el centro del planeta: muy abajo, así que arriba es +Y.
	_terrain = Node3D.new()
	_terrain.name = "Terrain"
	_host.add_child(_terrain)
	_terrain.global_position = Vector3(0.0, -RADIUS, 0.0)
	var floor_body := StaticBody3D.new()
	floor_body.collision_layer = PhysicsLayers.WORLD
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(600.0, 1.0, 600.0)
	shape.shape = box
	floor_body.add_child(shape)
	_host.add_child(floor_body)
	floor_body.global_position = Vector3(0.0, -0.5, 0.0)
	_player = FakePlayer.new()
	_player.name = "FakePlayer"
	_player.collision_layer = 0
	_player.collision_mask = PhysicsLayers.WORLD
	var capsule := CollisionShape3D.new()
	capsule.shape = CapsuleShape3D.new()
	capsule.position = Vector3(0.0, 1.0, 0.0)
	_player.add_child(capsule)
	_host.add_child(_player)
	_player.global_position = Vector3(0.0, 0.05, 0.0)
	_companions = SettlementCompanions.new()
	_companions.name = "Companions"
	_companions._terrain = _terrain
	_companions._player = _player
	_companions._host = _host
	_companions.add_to_group(SettlementCompanions.GROUP)
	add_child(_companions)


func _spawn(at: Vector3, mode := Companion.Mode.FOLLOW, outfit: Array[StringName] = []) -> TestCompanion:
	_made += 1
	var who := {"id": "test:%d" % _made, "name": "Colono%d" % _made, "sex": &"male" if _made % 2 == 0 else &"female",
		"look": 100 + _made, "outfit": outfit}
	var c := TestCompanion.new()
	c.setup(who, 0, "Prueba", null, Villager.build_model(who, SettlementVillagers.pieces_of(who)), _terrain, _player,
		Vector3(0.0, RADIUS, 500.0))
	c.mode = mode
	_companions.track(c)
	_host.add_child(c)
	c.global_position = at
	c.reset_physics_interpolation()
	return c


func _clear() -> void:
	for c in _companions._list.duplicate():
		if is_instance_valid(c):
			c.work.stop()
			c.queue_free()
	_companions._list.clear()
	_player.walk = Vector3.ZERO
	await _wait(0.1)


## Espera [seconds] de juego (la prueba va acelerada: cada paso de física es time_scale veces más largo).
func _wait(seconds: float) -> void:
	var frames := ceili(seconds * Engine.physics_ticks_per_second / Engine.time_scale)
	for i in frames:
		await get_tree().physics_frame


func _local(world: Vector3) -> Vector3:
	return _terrain.global_transform.affine_inverse() * world


func _chest(at: Vector3) -> Storage:
	var chest := Storage.new()
	chest.item_id = &"wooden_chest"
	_host.add_child(chest)
	chest.global_position = at
	return chest


func _feeder(at: Vector3) -> Storage:
	var feeder := Storage.new()
	feeder.item_id = &"feeding_trough"
	_host.add_child(feeder)
	feeder.global_position = at
	return feeder


func _trough(at: Vector3) -> WaterTrough:
	var trough := WaterTrough.new()
	_host.add_child(trough)
	trough.global_position = at
	return trough


func _item(id: StringName) -> ItemData:
	return ItemCatalog.get_item(id)


# --- El grupo ----------------------------------------------------------------------------------------

func _check_formation() -> void:
	_player.global_position = Vector3(0.0, 0.05, 0.0)
	var group: Array[TestCompanion] = []
	for i in 4:
		group.append(_spawn(Vector3(-3.0 - i, 0.05, 1.5 * (i - 1.5))))
	check(not _companions.is_full() and _companions.party().size() == 4, "cuatro en el grupo y aún caben más")
	_companions.formation = SettlementCompanions.Formation.WEDGE
	_player.walk = Vector3(2.0, 0.0, 0.0)
	await _wait(12.0)
	var behind := true
	var in_slot := true
	var gaps := PackedStringArray()
	var apart := true
	for i in group.size():
		var c := group[i]
		behind = behind and c.global_position.x < _player.global_position.x - 0.5
		var off := (_companions.slot_of(c) - c.global_position).slide(Vector3.UP).length()
		gaps.append("%.2f" % off)
		in_slot = in_slot and off < 1.0
		for j in range(i + 1, group.size()):
			apart = apart and c.global_position.distance_to(group[j].global_position) > 0.8
	check(behind, "en cuña van detrás del jugador")
	check(in_slot, "cada uno, en su hueco mientras anda (a %s m)" % ", ".join(gaps))
	check(apart, "y no se pisan")
	var rows := absf(group[0].global_position.z - group[1].global_position.z) > 1.5 \
		and group[2].global_position.x < group[0].global_position.x - 0.8
	check(rows, "la cuña se abre a los lados y la segunda fila va más atrás")
	_player.walk = Vector3.ZERO
	await _wait(4.0)
	var still := true
	for c in group:
		still = still and c.get_real_velocity().length() < 0.2
	check(still, "con el jugador quieto, se paran")
	# En fila: por donde ha pasado el jugador, tras un giro.
	_companions.formation = SettlementCompanions.Formation.FILE
	_player.walk = Vector3(0.0, 0.0, 2.0)
	await _wait(10.0)
	var lined := true
	for i in group.size():
		var c := group[i]
		lined = lined and absf(c.global_position.x - _player.global_position.x) < 1.2 \
			and c.global_position.z < _player.global_position.z - 0.8
	check(lined, "en fila van uno detrás de otro por el rastro del jugador")
	var ordered := true
	var zs := PackedStringArray()
	for i in group.size():
		zs.append("%.1f/%.1f" % [group[i].global_position.x, group[i].global_position.z])
		if i > 0:
			ordered = ordered and group[i].global_position.z < group[i - 1].global_position.z - 0.5
	check(ordered, "y cada uno detrás del anterior (jugador z=%.1f; x/z: %s)" % [_player.global_position.z, ", ".join(zs)])
	_companions.formation = SettlementCompanions.Formation.LOOSE
	check(not _companions.slot_of(group[0]).is_finite(), "sueltos no tienen hueco")
	check(_companions.next_formation() == SettlementCompanions.Formation.WEDGE, "la formación siguiente a sueltos es la cuña")
	for i in SettlementCompanions.MAX - group.size():
		_spawn(Vector3(-20.0 - i, 0.05, 5.0))
	check(_companions.is_full(), "con %d el grupo está lleno" % SettlementCompanions.MAX)
	await _clear()


func _check_orders() -> void:
	_player.global_position = Vector3(0.0, 0.05, 0.0)
	var a := _spawn(Vector3(-2.0, 0.05, 0.0))
	var b := _spawn(Vector3(-2.0, 0.05, 2.0))
	check(_companions.order_wait() == 2 and a.mode == Companion.Mode.WAIT and b.mode == Companion.Mode.WAIT,
		"«esperad aquí» deja a los dos esperando")
	check(_companions.order_follow() == 2 and a.mode == Companion.Mode.FOLLOW, "«seguidme» los pone a seguir")
	# «Id allí»: uno al sitio y el otro a su lado; llegan y se quedan esperando.
	var spot := Vector3(8.0, 0.05, 0.0)
	check(_companions.order_goto(spot, Vector3.UP) == 2 and a.mode == Companion.Mode.WAIT and a.is_going()
		and b.is_going(), "«id allí» los pone de camino, esperando")
	var going: Dictionary = (_companions.get_save_data().companions as Array)[0]
	check(going.has("goto"), "y adónde van se guarda con la partida")
	await _wait(8.0)
	var near_a := a.global_position.distance_to(spot)
	var near_b := b.global_position.distance_to(spot)
	check(not a.is_going() and not b.is_going() and minf(near_a, near_b) < 1.0
		and maxf(near_a, near_b) < SettlementCompanions.GOTO_RING + 1.0 and a.global_position.distance_to(b.global_position) > 1.0,
		"llegan, uno al sitio y el otro al lado (%.1f y %.1f m)" % [near_a, near_b])
	check(a.mode == Companion.Mode.WAIT and _companions.order_follow() == 2, "y allí esperan hasta «seguidme»")
	# Un colono con trabajo que se va con el jugador y vuelve a su base.
	var base := _local(Vector3(30.0, 0.05, 0.0))
	a.settle_here(base)
	a.work.assign(SettlerWork.Job.GUARD, _local(Vector3(34.0, 0.05, 0.0)), 10.0, 1)
	check(_companions.settler_count() == 1 and _companions.party().size() == 1, "el colono no cuenta en el grupo")
	a.follow()
	check(a.mode == Companion.Mode.FOLLOW and a.has_return_base() and a.return_base.is_equal_approx(base)
		and int(a.return_work.get("job", 0)) == SettlerWork.Job.GUARD and not a.work.active(),
		"al irse con el jugador se acuerda de su base y de su trabajo")
	var saved := _companions.get_save_data()
	var entry: Dictionary = (saved.companions as Array).filter(func(e: Dictionary) -> bool: return e.id == a.resident.id)[0]
	check(entry.has("return_base") and int((entry.get("return_work", {}) as Dictionary).get("job", 0)) == SettlerWork.Job.GUARD
		and int(saved.formation) == int(_companions.formation), "y se guarda con él (y la formación del grupo)")
	var result := _companions.order_home()
	check(int(result[0]) == 1 and int(result[1]) == 1, "«a la base»: vuelve el que tiene base; el otro no tiene")
	check(a.mode == Companion.Mode.SETTLE and a.base.is_equal_approx(base) and a.work.job == SettlerWork.Job.GUARD
		and a.work.shift == 1 and is_equal_approx(a.work.zone_radius, 10.0) and a.life.homing,
		"vuelve a ser colono de su base, con el trabajo, la zona y el turno que tenía")
	var before := a.global_position.distance_to(Vector3(30.0, 0.05, 0.0))
	await _wait(6.0)
	var after := a.global_position.distance_to(Vector3(30.0, 0.05, 0.0))
	check(after < before - 8.0, "y va hacia ella trotando (%.1f -> %.1f m)" % [before, after])
	# Fuera de la vista del jugador llega cuando habría llegado andando.
	a.global_position = Vector3(200.0, 0.05, 0.0)
	a.life.homing = true
	await _wait(1.0)
	check(a.global_position.x > 190.0 and a.life.homing, "lejos del jugador no se mueve, pero va de camino")
	a.life.travel = 1000.0
	await _wait(0.5)
	check(a.global_position.distance_to(Vector3(30.0, 0.05, 0.0)) < 1.0 and not a.life.homing,
		"y aparece en su base cuando habría llegado")
	# Retirada: deja de pelear un rato y, si esperaba, vuelve a seguir.
	b.wait_here()
	_companions.order_retreat()
	check(b.mode == Companion.Mode.FOLLOW and b.fight.retreat_left > 0.0, "«retirada» los trae de vuelta")
	await _clear()


# --- El constructor ------------------------------------------------------------------------------------

func _blueprint() -> Dictionary:
	var blocks := {}
	for x in 3:
		for y in 2:
			blocks["%d,%d,0" % [x, y]] = {"block_id": 0, "material_id": "stone"}
	return {"version": 1, "created": "2026-11-12T12:00:00", "dynamic": false, "bounds_min": [0, 0, 0],
		"bounds_max": [3, 2, 1], "block_count": 6, "prop_count": 0,
		"grids": [{"cell_size": 1.0, "blocks": blocks, "materials": {}, "props": []}]}


func _check_builder() -> void:
	_player.global_position = Vector3(0.0, 0.05, 0.0)
	var planet := Node3D.new()
	planet.name = "TestPlanet"
	_host.add_child(planet)
	var site := BlueprintSite.create(_blueprint(), planet, Transform3D(Basis.IDENTITY, Vector3(10.0, 0.0, 6.0)), "caseta")
	var cost := site.get_cost()
	check(not cost.is_empty() and not site.is_complete(), "la obra de prueba pide materiales (%s)" % [cost])
	var chest := _chest(Vector3(4.0, 0.0, -4.0))
	var builder := _spawn(Vector3(3.0, 0.05, 0.0), Companion.Mode.SETTLE)
	builder.settle_here(_local(Vector3(3.0, 0.05, 0.0)))
	builder.work.assign(SettlerWork.Job.BUILD)
	await _wait(1.0)
	check(builder.work.status == SettlerWork.Status.BLOCKED and builder.work.describe().contains(tr("SETTLER_NEED_HAMMER")),
		"sin martillo se queda parado y lo dice: «%s»" % builder.work.describe())
	builder.pack.add_item(_item(&"stone_hammer_01"), 1)
	await _wait(4.0)
	check(builder.work.status == SettlerWork.Status.BLOCKED and site.progress() == 0.0,
		"sin material en los cofres, también: «%s»" % builder.work.describe())
	for id: StringName in cost:
		chest.inventory.add_item(_item(id), int(cost[id]) + 5)
	var left := 90.0
	while left > 0.0 and is_instance_valid(site) and not site.is_complete():
		await _wait(1.0)
		left -= 1.0
	var done := not is_instance_valid(site) or site.is_complete()
	check(done, "con material en el cofre levanta la obra (%.0f s)" % (90.0 - left))
	check(builder.work.gathered == 6, "y lleva la cuenta de los bloques puestos (%d)" % builder.work.gathered)
	await _wait(12.0)
	var back := true
	for id: StringName in cost:
		back = back and chest.inventory.get_item_count(_item(id)) == 5 and builder.pack.get_item_count(_item(id)) == 0
	check(back, "lo que sobra se queda en el cofre, no en su morral")
	# Lejos del jugador: lo mismo sin moverse.
	var far := BlueprintSite.create(_blueprint(), planet, Transform3D(Basis.IDENTITY, Vector3(14.0, 0.0, -8.0)), "otra")
	for id: StringName in cost:
		chest.inventory.add_item(_item(id), int(cost[id]))
	_player.global_position = Vector3(-400.0, 0.05, 0.0)
	var at := builder.global_position
	left = 240.0
	while left > 0.0 and is_instance_valid(far) and not far.is_complete():
		await _wait(2.0)
		left -= 2.0
	check(not is_instance_valid(far) or far.is_complete(), "lejos del jugador también la acaba (%.0f s)" % (240.0 - left))
	check(builder.global_position.distance_to(at) < 0.5, "sin moverse del sitio")
	_player.global_position = Vector3(0.0, 0.05, 0.0)
	chest.queue_free()
	GridManager.clear_all()
	planet.queue_free()
	await _clear()


## Una obra alta: lo de arriba lo pone desde un andamio (SettlerScaffold) al que sube por la escalera, y
## al acabar baja y lo quita.
func _check_scaffold() -> void:
	_player.global_position = Vector3(0.0, 0.05, 0.0)
	var planet := Node3D.new()
	planet.name = "TestPlanet"
	_host.add_child(planet)
	var blocks := {}
	for x in 2:
		for y in 5:
			blocks["%d,%d,0" % [x, y]] = {"block_id": 0, "material_id": "stone"}
	var data := {"version": 1, "created": "2026-11-21T12:00:00", "dynamic": false, "bounds_min": [0, 0, 0],
		"bounds_max": [2, 5, 1], "block_count": 10, "prop_count": 0,
		"grids": [{"cell_size": 1.0, "blocks": blocks, "materials": {}, "props": []}]}
	var site := BlueprintSite.create(data, planet, Transform3D(Basis.IDENTITY, Vector3(8.0, 0.0, 6.0)), "muro")
	var chest := _chest(Vector3(4.0, 0.0, -4.0))
	var cost := site.get_cost()
	for id: StringName in cost:
		chest.inventory.add_item(_item(id), int(cost[id]) + 5)
	var builder := _spawn(Vector3(3.0, 0.05, 0.0), Companion.Mode.SETTLE)
	builder.settle_here(_local(Vector3(3.0, 0.05, 0.0)))
	builder.pack.add_item(_item(&"stone_hammer_01"), 1)
	builder.work.assign(SettlerWork.Job.BUILD)
	var left := 150.0
	var planted := false
	var aloft := 0.0
	var high := 0.0
	while left > 0.0 and is_instance_valid(site) and not site.is_complete():
		await _wait(0.5)
		left -= 0.5
		var task := builder.work.task as SettlerBuild
		if task != null and task._scaffold != null and is_instance_valid(task._scaffold):
			planted = true
			high = maxf(high, task._scaffold.height)
			if task._on_scaffold():
				aloft += 0.5
	check(not is_instance_valid(site) or site.is_complete(), "levanta el muro de 5 m (%.0f s)" % (150.0 - left))
	check(planted and high >= 1.0, "planta un andamio para lo alto (hasta %.1f m)" % high)
	check(aloft > 2.0, "y martillea desde arriba (%.1f s en la plataforma)" % aloft)
	await _wait(15.0)
	var task := builder.work.task as SettlerBuild
	check(task == null or task._scaffold == null, "al acabar lo quita")
	check(not builder.climb.active and (builder.global_position - Vector3(0, 0, 0)).y < 0.6,
		"y queda en el suelo (a %.2f m)" % builder.global_position.y)
	chest.queue_free()
	GridManager.clear_all()
	planet.queue_free()
	await _clear()


# --- Trabajo en campo (la rueda del grupo) ------------------------------------------------------------

func _check_field_work() -> void:
	_player.global_position = Vector3(0.0, 0.05, 0.0)
	var planet := Node3D.new()
	planet.name = "FieldPlanet"
	_host.add_child(planet)
	var site := BlueprintSite.create(_blueprint(), planet, Transform3D(Basis.IDENTITY, Vector3(10.0, 0.0, 6.0)), "campo")
	var cost := site.get_cost()
	var builder := _spawn(Vector3(3.0, 0.05, 0.0))
	builder.pack.add_item(_item(&"stone_hammer_01"), 1)
	for id: StringName in cost:
		builder.pack.add_item(_item(id), int(cost[id]) + 5)
	var who: Array[Companion] = [builder]
	check(_companions.order_work(SettlerWork.Job.BUILD, site.get_center(), who) == 1 and builder.is_field_working()
		and builder.mode == Companion.Mode.WAIT and builder.work.field, "«trabajad: construid» lo pone a construir en campo")
	var saved: Dictionary = (_companions.get_save_data().companions as Array)[0]
	check(saved.has("field_work") and bool((saved.field_work as Dictionary).get("field", false)),
		"y el trabajo en campo se guarda con él")
	var left := 90.0
	while left > 0.0 and is_instance_valid(site) and not site.is_complete():
		await _wait(1.0)
		left -= 1.0
	check(not is_instance_valid(site) or site.is_complete(),
		"sin cofres, levanta la obra con lo de su morral (%.0f s; %s)" % [90.0 - left, builder.work.describe()])
	var kept := true
	for id: StringName in cost:
		kept = kept and builder.pack.get_item_count(_item(id)) == 5
	check(kept, "y lo que sobra se queda en su morral")
	check(_companions.order_follow(who) == 1 and not builder.work.active() and builder.mode == Companion.Mode.FOLLOW,
		"«seguidme» lo saca del trabajo")
	# Cocinar en campo: la hoguera de cerca, lo crudo y la leña de su morral.
	var fire := Campfire.new()
	_host.add_child(fire)
	fire.global_position = Vector3(-10.0, 0.0, 2.0)
	var raw := _item(&"raw_meat")
	var cooked := _item(&"cooked_meat")
	var cook := _spawn(Vector3(-5.0, 0.05, 0.0))
	cook.pack.add_item(raw, 3)
	cook.pack.add_item(_item(SettlerWork.WOOD_ID), 10)
	who = [cook]
	check(_companions.order_work(SettlerWork.Job.COOK, fire.global_position, who) == 1, "«cocinad» lo pone a cocinar en campo")
	left = 240.0
	while left > 0.0 and cook.pack.get_item_count(cooked) < 3:
		await _wait(2.0)
		left -= 2.0
	check(cook.pack.get_item_count(cooked) == 3 and cook.pack.get_item_count(raw) == 0,
		"asa lo crudo de su morral y se queda lo asado (%.0f s)" % (240.0 - left))
	cook.work.pack_full()
	check(not cook.work.active() and cook.mode == Companion.Mode.WAIT, "con el morral lleno lo deja y se queda esperando")
	fire.queue_free()
	GridManager.clear_all()
	planet.queue_free()
	await _clear()


## En campo, los que recolectan llevan lo que sacan a quien lo necesita: al constructor, a su obra; al
## cocinero, en mano. Solo lo que falta.
func _check_field_delivery() -> void:
	_player.global_position = Vector3(0.0, 0.05, 0.0)
	var planet := Node3D.new()
	planet.name = "DeliveryPlanet"
	_host.add_child(planet)
	var site := BlueprintSite.create(_blueprint(), planet, Transform3D(Basis.IDENTITY, Vector3(10.0, 0.0, 6.0)), "reparto")
	var cost := site.get_cost()
	var builder := _spawn(Vector3(8.0, 0.05, 2.0))
	builder.pack.add_item(_item(&"stone_hammer_01"), 1)
	var quarry := _spawn(Vector3(-12.0, 0.05, -6.0))
	quarry.pack.add_item(_item(&"stone_pickaxe_01"), 1)
	for id: StringName in cost:
		quarry.pack.add_item(_item(id), int(cost[id]) + 4)
	_companions.order_work(SettlerWork.Job.BUILD, site.get_center(), [builder] as Array[Companion])
	# El cantero pica lejos de la obra (no hay rocas en la prueba: lo que lleva hace de lo picado).
	_companions.order_work(SettlerWork.Job.MINE, Vector3(-14.0, 0.0, -8.0), [quarry] as Array[Companion])
	var left := 120.0
	while left > 0.0 and is_instance_valid(site) and not site.is_complete():
		await _wait(1.0)
		left -= 1.0
	check(not is_instance_valid(site) or site.is_complete(),
		"el cantero lleva la piedra a la obra y el constructor la levanta (%.0f s; %s)" % [120.0 - left, builder.work.describe()])
	var only_needed := true
	for id: StringName in cost:
		only_needed = only_needed and quarry.pack.get_item_count(_item(id)) == 4 and builder.pack.get_item_count(_item(id)) == 0
	check(only_needed, "solo lleva lo que falta: el resto se lo queda")
	check(not SettlerBuild._hauls.has(quarry.get_instance_id()), "y ya no se apunta como que trae nada")
	# Al cocinero: lo crudo y la leña, en mano.
	var fire := Campfire.new()
	_host.add_child(fire)
	fire.global_position = Vector3(-6.0, 0.0, 8.0)
	var raw := _item(&"raw_meat")
	var cook := _spawn(Vector3(-4.0, 0.05, 8.0))
	var woodcutter := _spawn(Vector3(6.0, 0.05, -10.0))
	woodcutter.pack.add_item(_item(&"stone_axe_01"), 1)
	woodcutter.pack.add_item(raw, 3)
	woodcutter.pack.add_item(_item(SettlerWork.WOOD_ID), 20)
	_companions.order_work(SettlerWork.Job.COOK, fire.global_position, [cook] as Array[Companion])
	_companions.order_work(SettlerWork.Job.FELL, Vector3(8.0, 0.0, -12.0), [woodcutter] as Array[Companion])
	left = 240.0
	var cooked := _item(&"cooked_meat")
	while left > 0.0 and cook.pack.get_item_count(cooked) < 3:
		await _wait(2.0)
		left -= 2.0
	check(cook.pack.get_item_count(cooked) == 3 and woodcutter.pack.get_item_count(raw) == 0,
		"el leñador le lleva lo crudo y la leña al cocinero, que lo asa (%.0f s)" % (240.0 - left))
	check(woodcutter.pack.get_item_count(_item(SettlerWork.WOOD_ID)) == 20 - SettlerCook.WANT_FUEL,
		"y de leña, solo lo que pide (le quedan %d)" % woodcutter.pack.get_item_count(_item(SettlerWork.WOOD_ID)))
	fire.queue_free()
	GridManager.clear_all()
	planet.queue_free()
	await _clear()


## Al oír caer un árbol, el que está en su camino se aparta de lado; el que está detrás del tocón, no.
func _check_tree_dodge() -> void:
	_player.global_position = Vector3(0.0, 0.05, 0.0)
	check(is_equal_approx(CompanionFalls.hear_chance(10.0, false), CompanionFalls.HEAR_SURE_CHANCE)
		and CompanionFalls.hear_chance(60.0, false) == 0.0 and CompanionFalls.hear_chance(10.0, true) < 0.5
		and CompanionFalls.hear_chance(35.0, false) < CompanionFalls.HEAR_SURE_CHANCE,
		"cerca casi siempre lo oye; lejos, no; dormido, la mitad")
	var a := Vector3(20.0, 0.05, 0.0)
	var b := Vector3(20.0, 0.05, 12.0)
	var half := 1.0
	var under := _spawn(Vector3(20.3, 0.05, 6.0))
	under.wait_here()
	var behind := _spawn(Vector3(20.0, 0.05, -3.0))
	behind.wait_here()
	check(under.falls.dodge(a, b, half) and not behind.falls.dodge(a, b, half),
		"se aparta el que está en su camino, no el que está detrás del tocón")
	await _wait(3.0)
	var lateral := absf(under.global_position.x - 20.0)
	check(lateral > half + Villager.BODY_RADIUS + CompanionFalls.FLEE_MARGIN,
		"y en 3 s ya está fuera de su camino (a %.1f m del tronco)" % lateral)
	check(behind.global_position.distance_to(Vector3(20.0, 0.05, -3.0)) < 0.5, "el de detrás sigue donde estaba")
	await _clear()


## Una caja de [size] con la base en [base] (mundo), de suelo.
func _block(base: Vector3, size: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.collision_layer = PhysicsLayers.WORLD
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	_host.add_child(body)
	body.global_position = base + Vector3(0.0, size.y * 0.5, 0.0)
	return body


## Mandado a un sitio al pie de un risco de 6 m (sin bajada) se para en el borde; de un escalón de 1 m
## baja andando.
func _check_ledge() -> void:
	_player.global_position = Vector3(-140.0, 0.05, 0.0)
	var cliff := _block(Vector3(-150.0, 0.0, 0.0), Vector3(10.0, 6.0, 10.0))
	var step := _block(Vector3(-150.0, 0.0, 30.0), Vector3(10.0, 1.0, 10.0))
	var top := _spawn(Vector3(-150.0, 6.05, 0.0))
	var low := _spawn(Vector3(-150.0, 1.05, 30.0))
	await _wait(0.3)
	check(top.go_to(Vector3(-150.0, 0.05, 12.0)) and low.go_to(Vector3(-150.0, 0.05, 42.0)), "se les manda bajar")
	await _wait(10.0)
	var height := top.global_position.y
	check(height > 5.5, "no se tira del risco (a %.1f m de alto, a %.1f m del borde)"
		% [height, 5.0 - absf(top.global_position.z)])
	check(low.global_position.y < 0.5 and low.global_position.distance_to(Vector3(-150.0, 0.05, 42.0)) < 1.5,
		"del escalón baja y llega (a %.1f m)" % low.global_position.distance_to(Vector3(-150.0, 0.05, 42.0)))
	cliff.queue_free()
	step.queue_free()
	await _clear()


# --- El guardia ------------------------------------------------------------------------------------------

func _check_guard() -> void:
	var guard := _spawn(Vector3(20.0, 0.05, 20.0), Companion.Mode.SETTLE)
	guard.settle_here(_local(Vector3(20.0, 0.05, 20.0)))
	guard.work.assign(SettlerWork.Job.GUARD, _local(Vector3(20.0, 0.05, 20.0)), 12.0, 0)
	guard.hour = 10.0
	_player.global_position = Vector3(20.0, 0.05, 40.0)
	var seen := {}
	var out_far := 0.0
	for i in 120:
		await _wait(1.0)
		var flat := (guard.global_position - Vector3(20.0, 0.05, 20.0)).slide(Vector3.UP)
		out_far = maxf(out_far, flat.length())
		seen[roundi(rad_to_deg(atan2(flat.z, flat.x)) / 45.0)] = true
	check(out_far > 8.0 and out_far < 12.5 and seen.size() >= 3,
		"de ronda recorre el borde de su zona (hasta %.1f m, %d tramos)" % [out_far, seen.size()])
	check(guard.work.describe().contains(tr("SETTLER_JOB_GUARD_DAY")), "y lo dice: «%s»" % guard.work.describe())
	var task := guard.work.task as SettlerGuard
	check(task.on_duty(10.0) and task.on_duty(20.0) and not task.on_duty(23.0) and task.sleeps(2.0) and not task.sleeps(12.0),
		"el guardia de día vigila hasta acostarse y duerme de noche")
	guard.work.assign(SettlerWork.Job.GUARD, _local(Vector3(20.0, 0.05, 20.0)), 4.0, 1)
	task = guard.work.task as SettlerGuard
	check(task.is_post() and task.on_duty(23.0) and task.on_duty(3.0) and not task.on_duty(12.0) and task.sleeps(12.0)
		and not task.sleeps(2.0), "el de noche vigila de noche y duerme de día; con zona pequeña es un puesto")
	check(is_equal_approx(guard.work.defend_radius(), 4.0 + SettlerGuard.ALERT)
		and guard.work.guard_point().distance_to(Vector3(20.0, 0.05, 20.0)) < 0.1, "y lo que guarda es su zona")
	guard.hour = 23.0
	await _wait(25.0)
	check((guard.global_position - Vector3(20.0, 0.05, 20.0)).slide(Vector3.UP).length() < 1.5
		and guard.life.chore != CompanionLife.Chore.SLEEP, "de noche está en su puesto, despierto")
	await _clear()
	_player.global_position = Vector3(0.0, 0.05, 0.0)


# --- La muerte -------------------------------------------------------------------------------------------

## Una fiera quieta (sin física ni sentidos) en [at], la que da los golpes.
func _beast(at: Vector3) -> NPCController:
	var wolf := (load("res://scenes/animals/Wolf.tscn") as PackedScene).instantiate() as NPCController
	_host.add_child(wolf)
	wolf.set_physics_process(false)
	wolf.perception.set_physics_process(false)
	wolf.global_position = at
	return wolf


func _kill(c: Companion, by: Node3D) -> void:
	c.health.receive_hit(DamageInfo.create(c.health.health + 1.0, by, c.global_position, Vector3.FORWARD))


## El que va con el jugador cae malherido: se levanta si la fiera se ha ido; si sigue ahí, lo remata, se lo
## come y se pierde, con su morral en un saco. El colono muere sin más y vuelve a la base al rato.
func _check_death() -> void:
	var saved := _spawn(Vector3(4.0, 0.05, 0.0))
	var far := _beast(Vector3(60.0, 0.05, 0.0))
	_kill(saved, far)
	check(saved.is_down() and not saved.dead, "sin vida, el que va con el jugador cae malherido")
	await _wait(CompanionWounds.DOWN_TIME + 1.0)
	check(not saved.is_down() and not saved.dead and saved.health.health > 0.0,
		"con la fiera lejos, a los %.0f s se levanta" % CompanionWounds.DOWN_TIME)
	far.queue_free()
	var lost := _spawn(Vector3(-4.0, 0.05, 0.0))
	var lost_id := String(lost.resident.id)
	lost.pack.add_item(_item(&"stone_hammer_01"), 1)
	var wolf := _beast(Vector3(-7.0, 0.05, 0.0))
	_kill(lost, wolf)
	check(lost.is_down() and not lost.dead, "tumbado, otra vez malherido")
	await _wait(CompanionWounds.FINISH_AFTER + 0.5)
	check(is_instance_valid(lost) and lost.dead, "la fiera que lo ha tumbado, cerca y sin nadie más, lo remata")
	var sack: DeathLoot
	for node in get_tree().get_nodes_in_group(DeathLoot.GROUP):
		if (node as DeathLoot).owner_name == String(lost.resident.name):
			sack = node
	check(sack != null and sack.inventory.get_item_count(_item(&"stone_hammer_01")) == 1 and lost.pack.get_free_slots()
		== lost.pack.max_slots, "su morral queda en un saco junto a él")
	DeathLoot.discard_previous(get_tree())
	check(is_instance_valid(sack) and not sack.is_queued_for_deletion(), "que no se lleva la muerte del jugador")
	check(get_tree().current_scene.get_children().any(func(n: Node) -> bool: return n is NpcDevouring),
		"y empieza su devorado")
	await _wait(NpcDevouring.BODY_DELAY + Devouring.POSE_TIMEOUT + 1.0)
	check(not is_instance_valid(lost) and _companions.is_dead(lost_id) and _companions.has(lost_id),
		"con sus restos en su sitio se va, y se pierde: su poblado no lo vuelve a sacar")
	var settler := _spawn(Vector3(0.0, 0.05, 6.0), Companion.Mode.SETTLE)
	settler.settle_here(_local(Vector3(0.0, 0.05, 6.0)))
	var settler_id := String(settler.resident.id)
	_kill(settler, wolf)
	check(settler.dead and not settler.is_down(), "el colono en la base muere sin más")
	var feast: NpcDevouring
	for node in get_tree().current_scene.get_children():
		if node is NpcDevouring and (node as NpcDevouring)._victim == settler:
			feast = node
	await _wait(NpcDevouring.BODY_DELAY + Devouring.POSE_TIMEOUT + 1.0)
	var remains := feast.remains if feast != null and is_instance_valid(feast) else null
	var head := INF
	if remains != null and is_instance_valid(remains) and remains.built:
		var up := (remains.global_position - _terrain.global_position).normalized()
		head = (remains.head_point() - remains.global_position).dot(up)
	check(head < 0.6,
		"sus restos se montan ya tumbados, no de pie aunque la fiera coma antes (cabeza a %.2f m)" % head)
	check(not is_instance_valid(settler) and _companions._returning.has(settler_id) and not _companions.is_dead(settler_id)
		and _companions.has(settler_id) and _companions.settler_count() >= 1,
		"y se va, pero vuelve a la base: cuenta como colono y su poblado no lo saca")
	_companions._tick_returning(SettlementCompanions.RETURN_TIME)
	check(not _companions._returning.has(settler_id), "a los %.0f min vuelve" % (SettlementCompanions.RETURN_TIME / 60.0))
	for node in get_tree().current_scene.get_children():
		if node is NpcDevouring:
			(node as NpcDevouring).cancel()
	for node in get_tree().get_nodes_in_group(DeathLoot.GROUP):
		node.queue_free()
	wolf.queue_free()
	await _clear()


# --- El cocinero y la comida -----------------------------------------------------------------------------

func _check_cook() -> void:
	_player.global_position = Vector3(0.0, 0.05, 0.0)
	var chest := _chest(Vector3(-6.0, 0.0, -3.0))
	var fire := Campfire.new()
	_host.add_child(fire)
	fire.global_position = Vector3(-10.0, 0.0, 2.0)
	var raw := _item(&"raw_meat")
	var cooked := _item(&"cooked_meat")
	var wood := _item(SettlerWork.WOOD_ID)
	chest.inventory.add_item(raw, 5)
	chest.inventory.add_item(wood, 20)
	var cook := _spawn(Vector3(-5.0, 0.05, 0.0), Companion.Mode.SETTLE)
	cook.settle_here(_local(Vector3(-5.0, 0.05, 0.0)))
	cook.work.assign(SettlerWork.Job.COOK)
	var left := 240.0
	while left > 0.0 and chest.inventory.get_item_count(cooked) < 5:
		await _wait(2.0)
		left -= 2.0
	check(chest.inventory.get_item_count(cooked) == 5 and chest.inventory.get_item_count(raw) == 0,
		"el cocinero asa lo crudo del cofre y guarda lo asado (%.0f s; quedan %d de leña)" % [240.0 - left,
			chest.inventory.get_item_count(wood)])
	check(chest.inventory.get_item_count(wood) < 20 and cook.work.gathered == 5, "con leña del cofre, y lleva la cuenta")
	check(cook.pack.get_item_count(cooked) == 0 and cook.pack.get_item_count(raw) == 0, "sin quedarse nada en el morral")
	# Lejos: igual, sin andar.
	chest.inventory.add_item(raw, 3)
	_player.global_position = Vector3(-400.0, 0.05, 0.0)
	left = 300.0
	while left > 0.0 and chest.inventory.get_item_count(cooked) < 8:
		await _wait(2.0)
		left -= 2.0
	check(chest.inventory.get_item_count(cooked) == 8, "lejos del jugador también asa (%.0f s)" % (300.0 - left))
	_player.global_position = Vector3(0.0, 0.05, 0.0)
	var task := cook.work.task as SettlerCook
	check(task.on_duty(10.0) and task.on_duty(20.0) and not task.on_duty(23.0), "trabaja hasta la hora de acostarse")
	# Las comidas: del comedero de su base (los cofres ya no dan de comer), lo asado antes que lo crudo.
	cook.meals.fed = 1.0
	check(cook.meals.eat(cook.meals._feeders()) == 0 and chest.inventory.get_item_count(cooked) == 8,
		"sin comedero no come de los cofres")
	var feeder := _feeder(Vector3(-4.0, 0.0, -5.0))
	check(feeder.inventory.add_item(wood, 1) == 1 and not feeder.accepts_job(&"fell"),
		"el comedero solo admite comida y nadie deja allí lo que saca")
	feeder.inventory.add_item(cooked, 3)
	feeder.inventory.add_item(raw, 2)
	var eaten := cook.meals.eat(cook.meals._feeders())
	check(eaten >= 1 and cook.meals.fed >= SettlerMeals.EAT_UNTIL and feeder.inventory.get_item_count(cooked) == 3 - eaten
		and feeder.inventory.get_item_count(raw) == 2, "con hambre come lo asado del comedero (%d piezas)" % eaten)
	feeder.inventory.remove_item(cooked, 99)
	cook.meals.fed = 0.5
	cook.meals.eat(cook.meals._feeders())
	check(feeder.inventory.get_item_count(raw) < 2, "y lo crudo solo si no hay otra cosa")
	# Con comedero, lo asado va a él.
	feeder.inventory.remove_item(raw, 99)
	chest.inventory.add_item(raw, 2)
	left = 240.0
	while left > 0.0 and feeder.inventory.get_item_count(cooked) < 2:
		await _wait(2.0)
		left -= 2.0
	check(feeder.inventory.get_item_count(cooked) == 2 and chest.inventory.get_item_count(cooked) == 8,
		"con comedero, el cocinero deja en él lo asado (%.0f s)" % (240.0 - left))
	fire.queue_free()
	chest.queue_free()
	feeder.queue_free()
	await _clear()


## Lo que tiene la base (BaseSupplies, el panel del trono): camas, comida del comedero, de los morrales
## y de los cofres, agua y para cuántos días.
func _check_supplies() -> void:
	await _clear()
	for node in get_tree().get_nodes_in_group(Storage.GROUP) + get_tree().get_nodes_in_group(WaterTrough.GROUP) \
			+ get_tree().get_nodes_in_group(Bedroll.GROUP):
		node.queue_free()
	await _wait(0.1)
	var at := Vector3(60.0, 0.05, -60.0)
	var group: Array[Companion] = []
	for k in 2:
		var c := _spawn(at + Vector3(k, 0.0, 0.0), Companion.Mode.SETTLE)
		c.settle_here(_local(at))
		c.pack.clear()
		group.append(c)
	var empty := BaseSupplies.gather(get_tree(), group)
	check(empty.settlers == 2 and empty.beds == 0 and empty.feeders == 0 and empty.troughs == 0
		and is_zero_approx(empty.water_days), "sin nada en la base: dos colonos, sin camas ni comedero ni bebedero")
	check(BaseSupplies.level_of_beds(0, 2) == BaseSupplies.Level.BAD and BaseSupplies.level_of_beds(1, 2) == BaseSupplies.Level.LOW
		and BaseSupplies.level_of_beds(2, 2) == BaseSupplies.Level.GOOD, "camas: ninguna mal, alguna regular, una por cabeza bien")
	var bed := Bedroll.new()
	_host.add_child(bed)
	bed.global_position = at + Vector3(5.0, 0.0, 0.0)
	var far_bed := Bedroll.new()
	_host.add_child(far_bed)
	far_bed.global_position = at + Vector3(Companion.BASE_RADIUS + 10.0, 0.0, 0.0)
	var feeder := _feeder(at + Vector3(0.0, 0.0, 4.0))
	feeder.inventory.add_item(_item(&"cooked_meat"), 4)
	var chest := _chest(at + Vector3(0.0, 0.0, -4.0))
	chest.inventory.add_item(_item(&"cooked_meat"), 3)
	var trough := _trough(at + Vector3(4.0, 0.0, 4.0))
	trough.pour(30)
	group[0].pack.add_item(_item(&"cooked_meat"), 1)
	var b := BaseSupplies.gather(get_tree(), group)
	var meal := (_item(&"cooked_meat").get_trait(EdibleTrait) as EdibleTrait).hunger * SettlerMeals.FULL_HOURS
	check(b.beds == 1, "cuenta el petate de la base y no el de lejos (%d)" % b.beds)
	check(b.feeders == 1 and b.feeder_food == 4 and b.cooked == 4 and b.pack_food == 1 and b.chest_food == 3,
		"comida: 4 en el comedero (asadas), 1 en un morral y 3 en el cofre aparte")
	check(is_equal_approx(b.food_days, meal * 5.0 / 48.0), "días de comida: lo del comedero y los morrales entre dos (%.2f)" % b.food_days)
	check(b.troughs == 1 and b.water == 30 and b.water_capacity == WaterTrough.CAPACITY
		and is_equal_approx(b.water_days, 30.0 * SettlerMeals.SIP_HOURS / 48.0), "agua: 30 tragos, %.1f días para dos" % b.water_days)
	group[1].meals.fed = 0.0
	group[1].meals.watered = 0.0
	b = BaseSupplies.gather(get_tree(), group)
	check(b.hungry == 1 and b.thirsty == 1, "cuenta quién tiene hambre y sed")
	for node in [bed, far_bed, feeder, chest, trough]:
		node.queue_free()
	await _clear()


## La sed y el bebedero: beben de él lejos sin moverse y cerca van andando, primero a comer.
func _check_thirst() -> void:
	_player.global_position = Vector3(0.0, 0.05, 0.0)
	var c := _spawn(Vector3(20.0, 0.05, 20.0), Companion.Mode.SETTLE)
	c.settle_here(_local(c.global_position))
	c.hour = 15.0
	var trough := _trough(Vector3(26.0, 0.0, 20.0))
	check(trough.pour(70) == WaterTrough.CAPACITY and trough.room() == 0, "el bebedero guarda hasta %d tragos" % WaterTrough.CAPACITY)
	trough.take(WaterTrough.CAPACITY)
	c.meals.watered = 0.0
	check(c.meals.thirsty() and is_equal_approx(c.work.pace(), SettlerWork.HUNGRY_PACE), "con sed, a la mitad")
	c.meals.fed = 0.0
	check(is_equal_approx(c.work.pace(), SettlerWork.HUNGRY_PACE * SettlerWork.HUNGRY_PACE), "con hambre y sed, a un cuarto")
	check(c.work.wants() == tr("SETTLER_HUNGRY") + tr("SETTLER_THIRSTY"), "y se dice: «%s»" % c.work.wants())
	c.meals._check_left = 0.0
	c.meals.tick(0.01, false)
	check(c.meals.thirsty(), "con el bebedero vacío sigue con sed")
	trough.pour(10)
	c.meals._check_left = 0.0
	c.meals.tick(0.01, false)
	check(not c.meals.thirsty() and c.meals.watered >= SettlerMeals.DRINK_BELOW and trough.water < 10 and c.meals.trip == null,
		"lejos bebe del bebedero sin moverse (%d tragos)" % (10 - trough.water))
	# Cerca va andando: con hambre y sed, primero al comedero y luego al bebedero.
	var feeder := _feeder(Vector3(20.0, 0.0, 27.0))
	var chest := _chest(Vector3(19.0, 0.0, 18.0))
	chest.inventory.add_item(_item(&"cooked_meat"), 5)
	feeder.inventory.add_item(_item(&"cooked_meat"), 3)
	c.meals.fed = 1.0
	c.meals.watered = 1.0
	c.meals._check_left = 0.0
	c.meals.tick(0.01, true)
	check(c.meals.trip == feeder, "cerca, con hambre y sed, va antes al comedero")
	var left := 40.0
	while left > 0.0 and (c.meals.fed < SettlerMeals.EAT_UNTIL or c.meals.watered < SettlerMeals.DRINK_BELOW):
		await _wait(1.0)
		left -= 1.0
	check(c.meals.fed >= SettlerMeals.EAT_UNTIL and feeder.inventory.get_item_count(_item(&"cooked_meat")) < 3
		and chest.inventory.get_item_count(_item(&"cooked_meat")) == 5, "llega andando al comedero y come (%.0f s)" % (40.0 - left))
	check(c.meals.watered >= SettlerMeals.DRINK_BELOW and c.global_position.distance_to(trough.global_position) < 2.5,
		"y luego bebe en el bebedero (a %.1f m)" % c.global_position.distance_to(trough.global_position))
	# El aguador.
	c.process_mode = Node.PROCESS_MODE_DISABLED
	c.work.assign(SettlerWork.Job.WATER)
	c.work.away(1.0, 10.0)
	check(c.work.status == SettlerWork.Status.BLOCKED, "el aguador sin odre se queda parado: «%s»" % c.work.describe())
	c.pack.add_item(_item(&"waterskin"), 1)
	var water := c.work.task as SettlerWater
	var before := trough.water
	c.work.away(SettlerWater.AWAY_TRIP + 1.0, 10.0)
	check(trough.water == before, "sin haber encontrado agua dulce no trae nada lejos")
	water._spot = _local(Vector3(30.0, 0.0, 20.0))
	water._water = _local(Vector3(32.0, 0.0, 20.0))
	c.work.away(SettlerWater.AWAY_TRIP + 1.0, 10.0)
	check(trough.water == mini(before + water.capacity(), WaterTrough.CAPACITY) and water.capacity() > 0,
		"con su orilla vista, lejos llena el bebedero (%d → %d)" % [before, trough.water])
	water._carry = 7
	var data: Dictionary = JSON.parse_string(JSON.stringify(c.work.save_data()))
	c.work.stop()
	c.work.restore(data)
	check(c.work.task is SettlerWater and (c.work.task as SettlerWater)._carry == 7
		and (c.work.task as SettlerWater)._spot.is_finite(), "el aguador guarda lo que lleva y su orilla")
	trough.water = WaterTrough.CAPACITY
	var saved := trough.get_save_data()
	var copy := WaterTrough.new()
	copy.restore_save_data(saved)
	check(copy.water == WaterTrough.CAPACITY, "el bebedero se guarda con su agua")
	copy.free()
	trough.queue_free()
	feeder.queue_free()
	chest.queue_free()
	await _clear()


func _check_meals() -> void:
	var c := _spawn(Vector3(40.0, 0.05, 0.0), Companion.Mode.SETTLE)
	c.settle_here(_local(Vector3(40.0, 0.05, 0.0)))
	c.work.assign(SettlerWork.Job.FELL)
	check(is_equal_approx(c.work.pace(), 1.0), "saciado trabaja a su ritmo")
	c.meals.fed = 0.0
	check(c.meals.hungry() and is_equal_approx(c.work.pace(), SettlerWork.HUNGRY_PACE), "con hambre, a la mitad")
	c.work.status = SettlerWork.Status.WORKING
	check(c.work.describe().ends_with(tr("SETTLER_HUNGRY")), "y se dice: «%s»" % c.work.describe())
	c.pack.add_item(_item(&"cooked_meat"), 2)
	c.meals.eat([])
	check(not c.meals.hungry() and c.pack.get_item_count(_item(&"cooked_meat")) < 2, "come de su morral si lleva algo")
	c.work.stop()
	c.queue_free()
	_companions._list.clear()


func _check_hunter_away() -> void:
	var chest := _chest(Vector3(60.0, 0.0, 0.0))
	var hunter := _spawn(Vector3(62.0, 0.05, 0.0), Companion.Mode.SETTLE)
	hunter.settle_here(_local(Vector3(62.0, 0.05, 0.0)))
	hunter.work.assign(SettlerWork.Job.HUNT)
	hunter.hands.weapon = null
	hunter.work.away(1.0, 10.0)
	check(hunter.work.status == SettlerWork.Status.BLOCKED, "el cazador sin arma se queda parado: «%s»" % hunter.work.describe())
	hunter.pack.add_item(_item(&"stone_axe_01"), 1)
	check(hunter.hands.weapon != null, "con un hacha en el morral ya tiene arma")
	hunter.work.away(SettlerHunt.AWAY_KILL + 1.0, 10.0)
	var meat := chest.inventory.get_item_count(_item(HuntingLoot.MEAT))
	check(meat == SettlerHunt.AWAY_MEAT and hunter.work.status == SettlerWork.Status.AWAY,
		"lejos del jugador trae una pieza cada tanto (%d de carne)" % meat)
	hunter.work.away(1.0, 2.0)
	check(hunter.work.status == SettlerWork.Status.OFF_HOURS, "fuera de su horario, no")
	# El pescador sin caña, y sin haber visto el agua.
	hunter.work.assign(SettlerWork.Job.FISH)
	hunter.work.away(500.0, 10.0)
	check(hunter.work.status == SettlerWork.Status.BLOCKED, "el pescador sin caña se queda parado")
	hunter.pack.add_item(_item(&"fishing_rod"), 1)
	hunter.work.away(500.0, 10.0)
	check(chest.inventory.get_item_count(_item(&"raw_fish")) == 0, "y sin haber encontrado orilla no saca nada lejos")
	(hunter.work.task as SettlerFish)._spot = _local(Vector3(70.0, 0.0, 0.0))
	(hunter.work.task as SettlerFish)._water = _local(Vector3(72.0, 0.0, 0.0))
	hunter.work.away(SettlerFish.AWAY_CATCH + 1.0, 10.0)
	check(chest.inventory.get_item_count(_item(&"raw_fish")) == 1, "con su orilla ya vista, sí")
	chest.queue_free()


## Sin cocinero en la base, lo que se come que traen el cazador y el pescador va al comedero; con
## cocinero, al cofre (él lo asa). Y despiezan con el clip agachado (AnimSplice).
func _check_food_drop() -> void:
	var chest := _chest(Vector3(80.0, 0.0, 0.0))
	var feeder := _feeder(Vector3(82.0, 0.0, 0.0))
	var hunter := _spawn(Vector3(81.0, 0.05, 2.0), Companion.Mode.SETTLE)
	hunter.settle_here(_local(Vector3(81.0, 0.05, 2.0)))
	check(hunter.has_anim(AnimSplice.BUTCHER), "el colono tiene el clip de despiezar agachado")
	hunter.pack.add_item(_item(&"stone_axe_01"), 1)
	hunter.work.assign(SettlerWork.Job.HUNT)
	hunter.work.away(SettlerHunt.AWAY_KILL + 1.0, 10.0)
	var meat := _item(HuntingLoot.MEAT)
	check(feeder.inventory.get_item_count(meat) == SettlerHunt.AWAY_MEAT and chest.inventory.get_item_count(meat) == 0,
		"sin cocinero, la carne al comedero (%d en el comedero, %d en el cofre)" % [
			feeder.inventory.get_item_count(meat), chest.inventory.get_item_count(meat)])
	check(chest.inventory.get_item_count(_item(HuntingLoot.HIDE)) == SettlerHunt.AWAY_HIDE, "y la piel al cofre")
	var cook := _spawn(Vector3(84.0, 0.05, 2.0), Companion.Mode.SETTLE)
	cook.settle_here(_local(Vector3(84.0, 0.05, 2.0)))
	cook.work.assign(SettlerWork.Job.COOK)
	hunter.work.away(SettlerHunt.AWAY_KILL + 1.0, 10.0)
	check(chest.inventory.get_item_count(meat) == SettlerHunt.AWAY_MEAT, "con cocinero, al cofre")
	chest.queue_free()
	feeder.queue_free()
	await _clear()


## Las zonas del trono (SettlerZones): los sin oficio de cerca la llenan hasta el cupo; bajarlo suelta
## al que sobra; quitarla para a los suyos; y se guardan.
func _check_zones() -> void:
	var zones := _companions.zones
	var settlers: Array[TestCompanion] = []
	for i in 3:
		var c := _spawn(Vector3(-30.0 - i * 2.0, 0.05, 10.0), Companion.Mode.SETTLE)
		c.settle_here(_local(c.global_position))
		settlers.append(c)
	var zone := zones.add(SettlerWork.Job.FELL, 0, _local(Vector3(-40.0, 0.0, 20.0)), 10.0, 2)
	var id := int(zone.id)
	await _wait(SettlerZones.TICK + 0.5)
	var inside := zones.members(id, _companions.get_companions())
	check(inside.size() == 2, "dos de los tres sin oficio van a la zona de cupo 2 (%d)" % inside.size())
	check(inside.all(func(c: Companion) -> bool: return c.work.job == SettlerWork.Job.FELL and c.work.zone.is_finite()),
		"talando en ella")
	zones.set_quota(id, 1)
	await _wait(SettlerZones.TICK + 0.5)
	check(zones.members(id, _companions.get_companions()).size() == 1, "con cupo 1, uno la deja")
	var saved := zones.save_data()
	var copy := SettlerZones.new()
	copy.restore(saved)
	check(copy.list.size() == 1 and int(copy.find(id).quota) == 1, "se guarda con su cupo")
	zones.remove(id, _companions.get_companions())
	check(zones.list.is_empty() and settlers.all(func(c: Companion) -> bool: return c.work.job == SettlerWork.Job.NONE),
		"al quitarla, los suyos lo dejan")
	# Un rectángulo largo (40 × 8 m) a lo largo de X: lo de dentro vale aunque quede más lejos que el
	# lado corto, y lo de fuera no, aunque quede más cerca del centro.
	var middle := Vector3(-40.0, 0.0, 20.0)
	var xf := _terrain.global_transform.affine_inverse()
	var rect := zones.add(SettlerWork.Job.FELL, 0, xf * middle, 0.0, 1, Vector2(20.0, 4.0), xf.basis * Vector3.RIGHT)
	zones.rename(int(rect.id), "  Bosque del río  ")
	check(is_equal_approx(float(rect.radius), Vector2(20.0, 4.0).length()), "el radio del rectángulo es el que lo contiene")
	await _wait(SettlerZones.TICK + 0.5)
	var worker: Array[Companion] = zones.members(int(rect.id), _companions.get_companions())
	check(worker.size() == 1 and worker[0].work.zone_half == Vector2(20.0, 4.0), "el que va lleva el rectángulo")
	if worker.size() == 1:
		var area := worker[0].work.area()
		check(area.is_rect() and area.has(middle + Vector3(18.0, 0.0, 0.0)) and not area.has(middle + Vector3(0.0, 0.0, 6.0)),
			"dentro a lo largo, fuera a lo ancho")
		var back := SettlerWork.new(worker[0])
		back.restore(worker[0].work.save_data())
		check(back.zone_half == Vector2(20.0, 4.0) and back.zone_axis.is_equal_approx(worker[0].work.zone_axis),
			"el trabajo se guarda con el rectángulo")
	var copy_rect := SettlerZones.new()
	copy_rect.restore(zones.save_data())
	var again := copy_rect.find(int(rect.id))
	check(again.get("half") == Vector2(20.0, 4.0) and again.get("name") == "Bosque del río"
		and SettlerZones.title(again, self) == "Bosque del río", "la zona se guarda con su forma y su nombre")
	var ring := WorkArea.make(middle, _terrain.global_position, Vector3.RIGHT, Vector2(20.0, 4.0))
	var corner := ring.edge(0.0)
	check(corner.distance_to(ring.at(-1, -1)) < 0.01 and ring.edge(0.5).distance_to(ring.at(1, 1)) < 0.01,
		"la vuelta del borde pasa por las esquinas")
	zones.remove(int(rect.id), _companions.get_companions())
	await _clear()


## La jornada (SettlerDuties): varias tareas en equilibrio, el cofre de herramientas, pedir al jugador y
## el herrero.
func _check_duties() -> void:
	_player.global_position = Vector3(0.0, 0.05, 0.0)
	var wood := _item(SettlerWork.WOOD_ID)
	var stone := _item(SettlerWork.STONE_ID)
	var stock := _chest(Vector3(-6.0, 0.0, -6.0))
	var tools := _chest(Vector3(-4.0, 0.0, 4.0))
	tools.set_job(SettlerTools.TOOL_CHEST, true)
	var c := _spawn(Vector3(-2.0, 0.05, 0.0), Companion.Mode.SETTLE)
	c.settle_here(_local(c.global_position))
	var duties := c.work.duties
	var two := duties.add(SettlerDuties.make(SettlerWork.Job.FELL)) and duties.add(SettlerDuties.make(SettlerWork.Job.MINE))
	check(two and not duties.add(SettlerDuties.make(SettlerWork.Job.FELL)) and duties.list.size() == 2,
		"dos tareas en la jornada, sin repetir")
	check(c.work.job == SettlerWork.Job.FELL, "empieza por la primera")
	# Equilibrio: va a lo que más falta en los cofres.
	stock.inventory.add_item(wood, 150)
	duties._stuck = 0.0
	duties._pick(true)
	check(c.work.job == SettlerWork.Job.MINE, "con madera y sin piedra, a picar")
	stock.inventory.remove_item(wood, 150)
	stock.inventory.add_item(stone, 150)
	duties._pick(true)
	check(c.work.job == SettlerWork.Job.FELL, "con piedra y sin madera, a talar")
	stock.inventory.remove_item(stone, 150)
	duties.list[0].worked = 600.0
	duties.list[1].worked = 0.0
	duties._skip.clear()
	duties._pick(true)
	check(c.work.job == SettlerWork.Job.MINE, "con lo mismo en los cofres, a la que menos tiempo lleva")
	# Sin herramienta en ningún sitio y sin herrero: la pide y va a pedírsela al jugador.
	duties._asked.clear()
	duties._switch(0)
	check(SettlerTools.asked_by(c) == &"axe" and duties.wanting.has(&"axe"), "sin hacha la pide")
	check(duties.errand != null and duties.errand.kind == SettlerErrand.Kind.ASK, "y va a pedírsela al jugador")
	await _wait(6.0)
	check(c.global_position.distance_to(_player.global_position) < 4.0, "llega hasta el jugador (%.1f m)"
		% c.global_position.distance_to(_player.global_position))
	# Con el hacha en el cofre de herramientas va a por ella y deja allí lo que no usa.
	tools.inventory.add_item(_item(&"stone_axe_01"), 1)
	c.pack.add_item(_item(&"fishing_rod"), 1)
	duties.errand = null
	duties._switch(0)
	check(duties.errand != null and duties.errand.kind == SettlerErrand.Kind.CHEST, "con el hacha en el cofre, va a por ella")
	var left := 20.0
	while left > 0.0 and duties.errand != null:
		await _wait(1.0)
		left -= 1.0
	check(SettlerTools.has(c, &"axe") and tools.inventory.get_item_count(_item(&"stone_axe_01")) == 0,
		"coge el hacha del cofre")
	check(tools.inventory.get_item_count(_item(&"fishing_rod")) == 1 and not SettlerTools.has(c, &"rod"),
		"y deja la caña, que no le vale para su jornada")
	check(SettlerTools.asked_by(c) != &"axe", "ya no pide el hacha")
	# El herrero hace lo que se pide con lo de los cofres y lo deja en el cofre de herramientas.
	var smith := _spawn(Vector3(-3.0, 0.05, -3.0), Companion.Mode.SETTLE)
	smith.settle_here(_local(smith.global_position))
	smith.work.duties.set_only(SettlerDuties.make(SettlerWork.Job.SMITH))
	check(smith.work.job == SettlerWork.Job.SMITH, "el herrero tiene su oficio")
	var asker := _spawn(Vector3(-1.0, 0.05, 3.0), Companion.Mode.SETTLE)
	asker.settle_here(_local(asker.global_position))
	asker.work.duties.set_only(SettlerDuties.make(SettlerWork.Job.MINE))
	check(SettlerTools.asked_by(asker) == &"pick" and asker.work.duties.errand == null,
		"con herrero en la base no va al jugador: se la pide a él")
	for id: StringName in [&"branch_01", &"plant_fiber", &"stone_01"]:
		stock.inventory.add_item(_item(id), 10)
	var recipe := SettlerTools.recipe_for(&"pick")
	if recipe != null and recipe.station != &"":
		var bench := load("res://scenes/world/stone_workbench.tscn") if ResourceLoader.exists("res://scenes/world/stone_workbench.tscn") else null
		if bench != null:
			var station := (bench as PackedScene).instantiate() as Node3D
			_host.add_child(station)
			station.global_position = Vector3(-5.0, 0.0, -1.0)
		for id: StringName in recipe.inputs:
			stock.inventory.add_item(_item(id), int(recipe.inputs[id]) * 2)
	left = 60.0
	while left > 0.0 and not SettlerTools.has(asker, &"pick"):
		await _wait(1.0)
		left -= 1.0
	check(SettlerTools.has(asker, &"pick"), "el herrero le hace el pico y él va a por él al cofre (%.0f s, herrero: «%s»)"
		% [60.0 - left, smith.work.describe()])
	# Se guarda con su trabajo.
	var back := SettlerWork.new(c)
	back.restore(c.work.save_data())
	check(back.duties.list.size() == 2 and int(back.duties.list[1].job) == SettlerWork.Job.MINE, "la jornada se guarda")
	stock.queue_free()
	tools.queue_free()
	await _clear()


## Las herramientas del cofre: cada oficio va a por la suya, también antes de su hora; para limpiar, la que
## haya; y en campo, del cofre de cerca.
func _check_tools() -> void:
	_player.global_position = Vector3(0.0, 0.05, 0.0)
	var left := 0.0
	var tools := _chest(Vector3(-4.0, 0.0, 4.0))
	tools.set_job(SettlerTools.TOOL_CHEST, true)
	# Fuera de su horario, despierto: va a por la herramienta al cofre, la de cada oficio, y no trabaja aún.
	var kits := {SettlerWork.Job.FELL: &"stone_axe_01", SettlerWork.Job.MINE: &"bronze_pickaxe",
		SettlerWork.Job.DIG: &"stone_pickaxe_01", SettlerWork.Job.BUILD: &"stone_hammer_01",
		SettlerWork.Job.FISH: &"fishing_rod", SettlerWork.Job.WATER: &"waterskin",
		SettlerWork.Job.FARM: &"stone_hoe_01", SettlerWork.Job.HUNT: &"flint_spear"}
	var early := _spawn(Vector3(-1.0, 0.05, 0.0), Companion.Mode.SETTLE) as TestCompanion
	early.settle_here(_local(early.global_position))
	for job: SettlerWork.Job in kits:
		tools.inventory.items.fill(null)
		early.pack.items.fill(null)
		early.hour = 3.0
		early.work.duties.set_only(SettlerDuties.make(job))
		# La herramienta llega al cofre después de darle la tarea.
		early.work.duties.errand = null
		tools.inventory.add_item(_item(kits[job]), 1)
		await _wait(1.0)
		check(early.work.duties.errand == null, "de noche no sale a por ella (%s)" % kits[job])
		early.hour = 7.0
		left = 60.0
		while left > 0.0 and early.pack.get_item_count(_item(kits[job])) == 0:
			await _wait(1.0)
			left -= 1.0
		check(early.pack.get_item_count(_item(kits[job])) == 1,
			"antes de su hora coge %s del cofre (%.0f s)" % [kits[job], 60.0 - left])
	# Limpiar: con el pico en el cofre y ningún hacha, coge el pico y no se para a pedir la otra.
	tools.inventory.items.fill(null)
	early.pack.items.fill(null)
	early.hour = 10.0
	tools.inventory.add_item(_item(&"stone_pickaxe_01"), 1)
	early.work.duties.set_only(SettlerDuties.make(SettlerWork.Job.CLEAR, 0, _local(Vector3(3.0, 0.0, 0.0)), 6.0))
	left = 30.0
	while left > 0.0 and not SettlerTools.has(early, &"pick"):
		await _wait(1.0)
		left -= 1.0
	check(SettlerTools.has(early, &"pick") and early.work.duties.errand == null, "para limpiar coge el pico aunque no haya hacha")
	# En campo: también del cofre de cerca, sin dejar en él lo suyo.
	var mate := _spawn(Vector3(0.0, 0.05, 1.0))
	mate.pack.add_item(_item(&"flint_spear"), 1)
	tools.inventory.add_item(_item(&"stone_pickaxe_01"), 1)
	check(mate.field_work(SettlerWork.Job.MINE, Vector3(2.0, 0.0, 0.0)), "un compañero, a picar en campo")
	left = 30.0
	while left > 0.0 and not SettlerTools.has(mate, &"pick"):
		await _wait(1.0)
		left -= 1.0
	check(SettlerTools.has(mate, &"pick") and mate.pack.get_item_count(_item(&"flint_spear")) == 1,
		"en campo coge el pico del cofre de cerca y conserva su lanza")
	tools.queue_free()
	await _clear()


## El descanso: los fuegos de la casa se mantienen solos con la leña de los cofres; al atardecer los colonos
## van al comedero y al bebedero, entran en la casa y se sientan alrededor del fuego a comer y a beber; el
## estado lo dice, con la hora a la que empiezan, también dormidos.
func _check_rest() -> void:
	_player.global_position = Vector3(0.0, 0.05, 12.0)
	var planet := Node3D.new()
	_host.add_child(planet)
	var design := HouseDesign.normalize({"shape": "long", "length": 16, "width": 9, "floors": 1, "chimneys": 2})
	var placement := Transform3D(Basis.IDENTITY, Vector3(-8.0, 0.0, -14.0) * 1.0 + Vector3.DOWN * HouseDesign.CELL)
	var grids := GridBlueprint.instantiate(HouseDesign.blueprint(design), planet, placement.origin, placement.basis, true)
	var house := House.create(planet, placement, design, grids[0].grid_id)
	var store := _chest(Vector3(6.0, 0.0, 0.0))
	var wood := _item(SettlerWork.WOOD_ID)
	store.inventory.add_item(wood, BaseFires.RESERVE)
	var feeder := _feeder(Vector3(4.0, 0.0, 2.0))
	feeder.inventory.add_item(_item(&"cooked_meat"), 12)
	var trough := _trough(Vector3(-4.0, 0.0, 2.0))
	trough.water = 20
	var crew: Array[TestCompanion] = []
	for i in 4:
		var c := _spawn(Vector3(-3.0 + 2.0 * i, 0.05, 0.0), Companion.Mode.SETTLE) as TestCompanion
		c.settle_here(_local(c.global_position))
		c.hour = 19.0
		c.meals.fed = 8.0
		c.meals.watered = 10.0
		c.work.duties.set_only(SettlerDuties.make(SettlerWork.Job.MINE))
		c.work.duties.errand = null
		crew.append(c)
	await _wait(12.0)
	check(house.built and house.fire(0) != null and not house.fire(0).lit
		and store.inventory.get_item_count(wood) == BaseFires.RESERVE, "con solo la reserva de leña, el hogar no se enciende")
	store.inventory.add_item(wood, 20)
	await _wait(8.0)
	check(house.fire(0).lit and house.fire(1).lit and store.inventory.get_item_count(wood) >= BaseFires.RESERVE,
		"con leña en el cofre los hogares de la casa se encienden solos (quedan %d)" % store.inventory.get_item_count(wood))
	house.fire(0).advance(house.fire(0).burn_seconds_left() - 100.0)
	store.inventory.add_item(wood, 20)
	await _wait(8.0)
	check(house.fire(0).lit and house.fire(0).burn_seconds_left() > BaseFires.LOW, "y se ceban antes de apagarse")
	var seated := {}
	var ate := {}
	var drank := {}
	var bite := INF
	var left := 200.0
	while left > 0.0 and (seated.size() < crew.size() or ate.size() < crew.size() or drank.size() < crew.size() or bite > 0.3):
		await _wait(0.4)
		left -= 0.4
		for c in crew:
			var free := c.leisure
			if free.act == SettlerLeisure.Act.SEAT and free.there and house.contains(c.global_position + Vector3.UP * 0.3):
				seated[c] = true
			if c.work.rest_verb() == tr("SETTLER_REST_EAT") and free._shown != null:
				ate[c] = true
				if c.pose.eating.lift > 0.95 and c.pose.eating.weight > 0.95:
					var skeleton := c.pose.skeleton()
					# La mano, por lo que cuelga de ella: el hueso leído desde fuera no lleva el IK.
					var hand := free._hand.global_position
					var head := skeleton.global_transform * skeleton.get_bone_global_pose(skeleton.find_bone("mixamorig_Head")).origin
					bite = minf(bite, hand.distance_to(head))
			if free._shown != null and free._shown.id == SettlerLeisure.DRINK_ITEM:
				drank[c] = true
	check(seated.size() == crew.size(), "los %d se sientan al fuego dentro de la casa (%d, %.0f s)" % [crew.size(), seated.size(), 200.0 - left])
	check(ate.size() == crew.size() and drank.size() == crew.size(), "comen y beben lo del comedero y el bebedero (%d y %d)" % [ate.size(), drank.size()])
	check(bite < 0.3, "la mano llega a la boca (a %.2f m de la cabeza)" % bite)
	var close := INF
	for a in crew:
		for b in crew:
			if a != b and a.leisure.act == SettlerLeisure.Act.SEAT and b.leisure.act == SettlerLeisure.Act.SEAT:
				close = minf(close, a.leisure.seat.distance_to(b.leisure.seat))
	check(close >= SettlerLeisure.SPACING - 0.15, "cada uno en su sitio (%.1f m)" % close)
	# Lo que se dice.
	var one := crew[0]
	print("  estado: «%s» / «%s»" % [one.work.describe(), one.work.describe_short()])
	check(one.work.resting() and one.work.describe().contains("8:00") and one.work.describe_short().contains("8:00"),
		"dice que descansa y hasta qué hora")
	one.hour = 23.0
	await _wait(40.0)
	var worked := float(one.work.duties.list[0].worked)
	one.work.duties.set_only(SettlerDuties.make(SettlerWork.Job.FELL))
	await _wait(1.0)
	print("  dormido: «%s»" % one.work.describe())
	check(one.work.status == SettlerWork.Status.OFF_HOURS and one.work.rest_verb() == tr("SETTLER_REST_SLEEP")
		and float(one.work.duties.list[0].worked) < 0.2 and worked < 5.0, "con una tarea nueva mientras duerme, no dice que trabaja")
	# Al empezar la jornada lo sueltan todo.
	var two := crew[1]
	two.hour = 10.0
	await _wait(2.0)
	check(not two.work.resting() and two.leisure.act == SettlerLeisure.Act.NONE and two.leisure._hand == null,
		"a su hora suelta lo que tenía y se pone a lo suyo («%s»)" % two.work.describe())
	# Las horas de cada oficio.
	two.hour = 12.5
	check(is_equal_approx(two.work.starts_at(), 13.0), "al mediodía, hasta las 13:00")
	two.work.duties.add(SettlerDuties.make(SettlerWork.Job.GUARD, 1))
	two.hour = 19.0
	check(is_equal_approx(two.work.starts_at(), 21.5), "con guardia de noche en la jornada, hasta las 21:30")
	# Charlar, sin fuego.
	for c in crew:
		c.leisure.clear()
	var a := crew[2]
	var b := crew[3]
	a.hour = 19.0
	b.hour = 19.0
	a.meals.trip = null
	b.meals.trip = null
	b.life.rest(CompanionLife.Chore.STAND, 5.0)
	a.life.rest(CompanionLife.Chore.STAND, 5.0)
	check(a.leisure._plan_chat(), "otro libre con quien charlar")
	left = 25.0
	var spoke := {}
	while left > 0.0 and spoke.size() < 2:
		await _wait(0.4)
		left -= 0.4
		for c in crew:
			if c.leisure.talking():
				spoke[c] = true
	check(spoke.size() >= 2, "charlan por turnos (%d)" % spoke.size())
	for node: Node in [store, feeder, trough]:
		node.queue_free()
	for i in 2:
		if house.fire(i) != null:
			house.fire(i).queue_free()
	GridManager.clear_all()
	planet.queue_free()
	await _clear()


## Pone un mueble (Furniture, AleBarrel) por su escena.
## Dos casas con hogar, una junto a la base y otra más allá con los petates: sin petates van a la de la base; con
## ellos, a la suya desde el primer rato libre, sin tener que haber dormido allí, y pasean a su alrededor.
func _check_lodging() -> void:
	_player.global_position = Vector3(0.0, 0.05, 12.0)
	var planet := Node3D.new()
	_host.add_child(planet)
	var design := HouseDesign.normalize({"shape": "long", "length": 10, "width": 7, "floors": 1, "chimneys": 1})
	var houses: Array[House] = []
	for x: float in [-5.0, 19.0]:
		var placement := Transform3D(Basis.IDENTITY, Vector3(x, -HouseDesign.CELL, -14.0))
		var grids := GridBlueprint.instantiate(HouseDesign.blueprint(design), planet, placement.origin, placement.basis, true)
		houses.append(House.create(planet, placement, design, grids[0].grid_id))
	var store := _chest(Vector3(6.0, 0.0, 4.0))
	store.inventory.add_item(_item(SettlerWork.WOOD_ID), BaseFires.RESERVE + 40)
	var crew: Array[TestCompanion] = []
	for i in 3:
		var c := _spawn(Vector3(-3.0 + 2.0 * i, 0.05, 0.0), Companion.Mode.SETTLE) as TestCompanion
		c.settle_here(_local(c.global_position))
		c.hour = 10.0
		c.meals.fed = 20.0
		c.meals.watered = 20.0
		crew.append(c)
	await _wait(12.0)
	var near := houses[0].fire(0)
	var far := houses[1].fire(0)
	check(near != null and near.lit and far != null and far.lit, "los hogares de las dos casas, encendidos")
	var one := crew[0]
	one.leisure.clear()
	check(one.leisure._plan_seat() and one.leisure.fire == near, "sin petates, al fuego más cercano a la base")
	one.leisure.clear()
	var beds: Array[Bedroll] = []
	for i in crew.size():
		var bed := Bedroll.new()
		_host.add_child(bed)
		bed.global_position = far.global_position + Vector3(-1.0 + i, 0.0, 2.0)
		beds.append(bed)
	check(houses[1].contains(beds[0].global_position + Vector3.UP * 0.3) and one.sleep.bed_id == "", "los petates, en la otra casa y sin dueño")
	for c in crew:
		c.leisure.clear()
		c.hour = 19.0
	var seated := {}
	var left := 150.0
	while left > 0.0 and seated.size() < crew.size():
		await _wait(0.4)
		left -= 0.4
		for c in crew:
			if c.leisure.act == SettlerLeisure.Act.SEAT and c.leisure.there and c.leisure.fire == far \
					and houses[1].contains(c.global_position + Vector3.UP * 0.3):
				seated[c] = true
	check(seated.size() == crew.size(), "con petates, al fuego de la casa donde están (%d de %d, %.0f s)" % [seated.size(), crew.size(), 150.0 - left])
	var stray := 0.0
	for i in 20:
		stray = maxf(stray, (_terrain.to_global(one.life._roam_spot()) - one.living_position()).slide(Vector3.UP).length())
	check(stray <= CompanionLife.ROAM + 0.1 and one.living_position().distance_to(far.global_position) < 4.0,
		"y pasean alrededor de ella (hasta %.1f m)" % stray)
	for bed in beds:
		bed.queue_free()
	planet.queue_free()
	store.queue_free()
	await _clear()


## Los barriles y la mesa: con hambre en plena faena coge comida del barril, se la come sentado a la mesa (aunque
## el fuego esté en otra parte) y vuelve al trabajo; en el descanso, igual. El cocinero asa en el fuego que tiene
## más cerca el barril. Del barril de agua bebe la gente, y del bebedero solo sin agua en él; los animales, al revés.
func _check_table() -> void:
	_player.global_position = Vector3(0.0, 0.05, 14.0)
	var by_base := _lit_fire(Vector3(-3.0, 0.0, -3.0))
	var by_barrel := _lit_fire(Vector3(20.0, 0.0, -3.0))
	var table := _furniture(&"long_table", Vector3(9.0, 0.0, -2.0)) as Furniture
	var food := _furniture(&"feeding_trough", Vector3(16.0, 0.0, 2.0)) as Storage
	food.inventory.add_item(_item(&"cooked_meat"), 12)
	var barrel := _furniture(&"water_barrel", Vector3(14.0, 0.0, 3.0)) as WaterTrough
	barrel.water = 20
	var trough := _trough(Vector3(-2.0, 0.0, 3.0))
	trough.water = 20
	var c := _spawn(Vector3(0.0, 0.05, 0.0), Companion.Mode.SETTLE) as TestCompanion
	c.settle_here(_local(c.global_position))
	c.hour = 10.0
	c.meals.fed = 3.0
	c.meals.watered = 3.0
	c.pack.add_item(_item(&"stone_pickaxe_01"), 1)
	c.work.duties.set_only(SettlerDuties.make(SettlerWork.Job.MINE))
	check(food.feeder and barrel.is_barrel() and barrel._surface.visible, "el barril de comida y el de agua, con su agua a la vista")
	var ate := false
	var drank := false
	var said := ""
	var left := 120.0
	while left > 0.0 and not (ate and drank and not c.leisure.dining and c.leisure._shown == null):
		await _wait(0.2)
		left -= 0.2
		var free := c.leisure
		if free.dining and c.seating.is_lounging() and free.place.get_parent() == table and free._shown != null:
			ate = ate or free._shown.id == &"cooked_meat"
			drank = drank or free._shown.id == SettlerLeisure.DRINK_ITEM
			said = c.work.describe()
	check(ate and drank, "con hambre y sed trabajando, come y bebe sentado a la mesa (%.0f s)" % (120.0 - left))
	check(said.contains(tr("SETTLER_REST_EAT")), "y lo dice («%s»)" % said)
	await _wait(1.0)
	check(not c.seating.is_lounging() and c.work.on_duty(c.hour) and table.seats.all(func(s: RowingBench) -> bool: return s.occupant == null),
		"al acabar se levanta y vuelve a lo suyo")
	check(trough.water == 20 and barrel.water < 20 and c.meals.fed >= SettlerMeals.EAT_UNTIL, "el agua, del barril y no del bebedero")
	c.hour = 12.5
	c.meals.fed = 8.0
	c.leisure._ate_at = -INF
	ate = false
	left = 120.0
	while left > 0.0 and not ate:
		await _wait(0.2)
		left -= 0.2
		ate = c.seating.is_lounging() and c.leisure.place.get_parent() == table and c.leisure._shown != null
	check(ate and not c.leisure.dining, "en el descanso también come a la mesa, no al fuego")
	# Sentados no son estatuas: comen, se miran y charlan por turnos.
	var mate := _spawn(Vector3(8.0, 0.05, 1.0), Companion.Mode.SETTLE) as TestCompanion
	mate.settle_here(_local(mate.global_position))
	mate.hour = 12.5
	mate.leisure.clear()
	mate.leisure._begin_on(table.seats.filter(func(s: RowingBench) -> bool: return s.is_free_for(mate))[0])
	mate.leisure._left = 400.0
	c.leisure._left = 400.0
	var talked := {}
	var both := false
	var looks := {}
	var bites := 0
	var up_before := false
	var plate := false
	for i in 400:
		await _wait(0.2)
		if not c.seating.is_lounging() or not mate.seating.is_lounging():
			continue
		var a := c.pose.sitting
		var b := mate.pose.sitting if mate.pose != null else null
		if b == null:
			continue
		plate = plate or c.leisure._plate != null
		both = both or (a.speaking and b.speaking)
		if a.speaking:
			talked[c] = true
		if b.speaking:
			talked[mate] = true
		looks[roundi(a._yaw / 15.0)] = true
		var biting := c.pose.eating.lift > 0.9
		bites += int(biting and not up_before)
		up_before = biting
	check(talked.size() == 2 and not both, "a la mesa charlan los dos, por turnos (%d)" % talked.size())
	check(looks.size() >= 3 and bites >= 2 and plate, "miran a un lado y a otro (%d) y comen de su cuenco a bocados (%d)" % [looks.size(), bites])
	mate.work.stop()
	mate.queue_free()
	_companions._list.erase(mate)
	c.leisure.clear()
	# De quién es cada agua.
	var here := c.global_position
	check(WaterTrough.for_animals(get_tree(), here, 60.0, here) == [trough] and WaterTrough.for_people(get_tree(), here, 60.0, here) == [barrel, trough],
		"los animales, solo del bebedero; la gente, antes del barril")
	barrel.water = 0
	c.meals.watered = 2.0
	check(c.meals.drink(c.meals._troughs()) > 0 and trough.water < 20, "sin agua en el barril, del bebedero")
	trough.water = 0
	check(SettlerWater._need(barrel) > SettlerWater._need(trough), "el aguador llena antes el barril")
	barrel.water = 40
	check(SettlerWater._need(barrel) < SettlerWater._need(trough), "y con el barril mediado, el bebedero")
	# El fuego del cocinero.
	c.hour = 10.0
	c.work.duties.set_only(SettlerDuties.make(SettlerWork.Job.COOK))
	await _wait(1.0)
	var cook := c.work.task as SettlerCook
	check(cook != null and cook._fire() == by_barrel, "el cocinero asa en el fuego más cercano al barril de comida")
	food.queue_free()
	await _wait(SettlerCook.HEARTH_EVERY * SPEEDUP + 1.0)
	check(cook._fire() == by_base, "y sin barril, en el más cercano a la base")
	for node: Node in [by_base, by_barrel, table, barrel, trough]:
		node.queue_free()
	await _clear()


func _furniture(id: StringName, at: Vector3, yaw := 0.0) -> Node3D:
	var node := (load("res://scenes/world/%s.tscn" % id) as PackedScene).instantiate() as Node3D
	_host.add_child(node)
	node.global_transform = Transform3D(Basis(Vector3.UP, yaw), at)
	return node


func _lit_fire(at: Vector3) -> Campfire:
	var fire := Campfire.new()
	_host.add_child(fire)
	fire.global_position = at
	fire.lit = true
	fire.fuel_left = 100000.0
	return fire


## La velada: al atardecer se sientan en los bancos del fuego (y no dos en el mismo sitio), uno coge la lira del
## cofre y toca, otro cuenta y los demás escuchan; se sirven cerveza del barril; así se hacen amigos. El barril
## fermenta con lo de los cofres. De noche cada uno va a su petate, el mismo siempre. Lo que se conocen y el
## petate se guardan; si uno muere, los amigos lo echan de menos.
func _check_evening() -> void:
	_player.global_position = Vector3(0.0, 0.05, 14.0)
	var fire := _lit_fire(Vector3(0.0, 0.0, -4.0))
	# Los sitios miran a -Z: el de la derecha del fuego, girado.
	var benches: Array[Furniture] = [
		_furniture(&"long_bench", Vector3(0.0, 0.0, -2.0)) as Furniture,
		_furniture(&"long_bench", Vector3(0.0, 0.0, -6.0), PI) as Furniture]
	var barrel := _furniture(&"ale_barrel", Vector3(5.0, 0.0, -2.0)) as AleBarrel
	var store := _chest(Vector3(6.0, 0.0, 2.0))
	var lyre := _item(FireGathering.LYRE)
	store.inventory.add_item(lyre, 1)
	store.inventory.add_item(_item(AleBarrel.BARLEY), BaseFires.BARLEY_RESERVE + 12)
	var trough := _trough(Vector3(-5.0, 0.0, 2.0))
	trough.water = 30
	var beds: Array[Bedroll] = []
	var crew: Array[TestCompanion] = []
	for i in 4:
		var bed := Bedroll.new()
		_host.add_child(bed)
		bed.global_position = Vector3(-6.0 + 3.0 * i, 0.0, 7.0)
		beds.append(bed)
		var c := _spawn(Vector3(-3.0 + 2.0 * i, 0.05, 1.0), Companion.Mode.SETTLE) as TestCompanion
		c.resident = c.resident.duplicate()
		c.resident.id = "velada_%d" % i
		c.resident.name = "Vecino %d" % i
		c.settle_here(_local(c.global_position))
		c.hour = 19.0
		c.meals.fed = 20.0
		c.meals.watered = 20.0
		crew.append(c)
	await _wait(8.0)
	check(barrel.brewing > 0 and trough.water < 30
		and store.inventory.get_item_count(_item(AleBarrel.BARLEY)) == BaseFires.BARLEY_RESERVE, "el barril fermenta con la cebada y el agua de la base (%d jarras)" % barrel.brewing)
	barrel.hours_left = 0.0
	await _wait(0.5)
	check(barrel.mugs > 0 and barrel.brewing == 0, "y da cerveza (%d)" % barrel.mugs)
	var full := barrel.mugs
	for c in crew:
		c.leisure._ale_at = -INF
	var on_bench := {}
	var shared := false
	var seen := {}
	var high := 0.0
	var left := 420.0
	while left > 0.0 and (on_bench.size() < 4 or seen.size() < 4 or crew[0].bonds.known.size() < 3):
		await _wait(0.4)
		left -= 0.4
		var spots := {}
		# La pausa entre actuaciones va por el reloj de verdad, y aquí se va acelerado. (Sin ninguna no se
		# levantarían a por la cerveza.)
		if seen.has("SETTLER_REST_ALE"):
			FireGathering.of(fire)._rest_until = 0.0
		for c in crew:
			var free := c.leisure
			if c.seating.is_lounging() and free.place != null:
				on_bench[c] = true
				shared = shared or spots.has(free.place)
				spots[free.place] = true
				if free.there and free._left < 50.0:
					high = maxf(high, absf(c.global_position.y - free.place.global_position.y))
			var doing := free.doing()
			if doing in ["SETTLER_REST_ALE", "SETTLER_REST_PLAY", "SETTLER_REST_TELL", "SETTLER_REST_LISTEN"]:
				seen[doing] = true
	check(on_bench.size() == 4 and not shared, "los cuatro se sientan en los bancos, cada uno en su sitio (%d)" % on_bench.size())
	check(high < 0.35, "a la altura del banco (los pies a %.2f m del suelo)" % high)
	check(seen.size() == 4, "beben cerveza, tocan, cuentan y escuchan (%s, %.0f s)" % [seen.keys(), 420.0 - left])
	check(barrel.mugs < full, "la cerveza sale del barril (%d de %d)" % [barrel.mugs, full])
	var owners := crew.filter(func(c: TestCompanion) -> bool: return c.leisure.has_lyre())
	check(owners.size() == 1 and store.inventory.get_item_count(lyre) == 0, "la lira la lleva uno")
	check(crew[0].bonds.known.size() == 3,
		"compartiendo el fuego se van conociendo (%s)" % [crew[0].bonds.known])
	print("  relaciones: %s" % crew[0].work.describe())

	# Trabajando, nadie se queda en el banco ni con la lira en la mano.
	for c in crew:
		c.hour = 10.0
		c.work.duties.set_only(SettlerDuties.make(SettlerWork.Job.MINE))
		c.work.duties.errand = null
	await _wait(6.0)
	check(crew.all(func(c: TestCompanion) -> bool: return not c.seating.is_lounging() and c.leisure.place == null)
		and benches.all(func(b: Furniture) -> bool: return not b.occupied()) and not FireGathering.of(fire).active(),
		"a su hora se levantan, los bancos quedan libres y se acaba la velada")
	check(crew.all(func(c: TestCompanion) -> bool: return c.is_on_floor()), "y vuelven a pisar el suelo")

	# Cada uno, su petate.
	for c in crew:
		c.hour = 23.0
	await _wait(60.0)
	var own := {}
	for c in crew:
		if c.sleep.has_own_bed():
			own[c.sleep.bed_id] = true
	check(own.size() == 4, "cada uno hace suyo un petate (%d)" % own.size())
	var before := crew.map(func(c: TestCompanion) -> String: return c.sleep.bed_id)
	for c in crew:
		c.hour = 10.0
	await _wait(4.0)
	crew.reverse()
	for c in crew:
		c.hour = 23.0
	await _wait(60.0)
	crew.reverse()
	check(before == crew.map(func(c: TestCompanion) -> String: return c.sleep.bed_id), "y a la noche siguiente vuelve al mismo")

	# Se guarda, y se echa de menos a los amigos.
	SettlerBonds.share(crew[0], crew[1], 60.0)
	var entries: Array = _companions.get_save_data().companions
	var saved: Dictionary = {}
	for entry: Dictionary in entries:
		if entry.id == "velada_0":
			saved = entry
	check(str(saved.get("bed", "")) == crew[0].sleep.bed_id and saved.has("bonds"), "se guardan su petate y sus amistades")
	var copy := SettlerBonds.new()
	copy.restore(JSON.parse_string(JSON.stringify(saved.get("bonds", {}))))
	check(is_equal_approx(copy.known.get("velada_1", 0.0), crew[0].bonds.value(crew[1])), "y se leen igual")
	check(SettlerBonds.level(crew[0].bonds.value(crew[1])) == "BOND_FRIEND", "ya son amigos")
	_companions._mourn(crew[1])
	check(crew[0].bonds.grief > 0.0 and crew[0].bonds.mourned == "Vecino 1", "si muere, lo echa de menos")
	check(BaseSupplies.gather(get_tree(), _companions.get_companions()).ale == barrel.mugs, "el trono cuenta la cerveza")
	_companions._returning.clear()
	for node: Node in [fire, barrel, store, trough] + benches + beds:
		node.queue_free()
	await _clear()


## El frío: con frío deja la tarea, va al fuego y se queda hasta entrar en calor; sin fuego sigue, más despacio,
## y lo dice.
func _check_cold() -> void:
	_player.global_position = Vector3(0.0, 0.05, 14.0)
	var c := _spawn(Vector3(3.0, 0.05, 0.0), Companion.Mode.SETTLE) as TestCompanion
	c.settle_here(_local(c.global_position))
	c.hour = 10.0
	c.meals.fed = 20.0
	c.meals.watered = 20.0
	c.pack.add_item(_item(&"stone_pickaxe_01"), 1)
	c.work.duties.set_only(SettlerDuties.make(SettlerWork.Job.MINE))
	await _wait(2.0)
	check(not c.warmth.cold and is_equal_approx(c.warmth.pace(), 1.0), "con buen tiempo no tiene frío (%.0f °C)" % c.warmth.felt)
	c.warmth.warmth = 0.1
	c.warmth.cold = true
	await _wait(3.0)
	check(not c.leisure.warming and c.warmth.pace() < 1.0 and c.work.wants().contains(tr("SETTLER_COLD")),
		"sin fuego sigue con lo suyo, más despacio, y lo dice («%s»)" % c.work.describe_short())
	check(BaseSupplies.gather(get_tree(), _companions.get_companions()).cold == 1, "el trono lo cuenta")
	var fire := _lit_fire(Vector3(-4.0, 0.0, 0.0))
	c.leisure._warm_after = 0.0
	c.warmth.warmth = 0.1
	c.warmth.cold = true
	var left := 30.0
	while left > 0.0 and not (c.leisure.warming and c.leisure.there):
		await _wait(0.4)
		left -= 0.4
	check(c.leisure.warming and c.global_position.distance_to(fire.global_position) < 4.0,
		"con un fuego encendido deja la tarea y va a calentarse («%s»)" % c.work.describe_short())
	left = 200.0
	while left > 0.0 and (c.warmth.cold or c.leisure.warming):
		await _wait(1.0)
		left -= 1.0
	check(not c.warmth.cold and not c.leisure.warming and not c.work.resting(), "y cuando entra en calor vuelve al trabajo (%.0f s)" % (200.0 - left))
	# Lo calado y lo que abriga la ropa cuentan.
	var dry := c.warmth._felt(0.0)
	c.warmth.wet = 1.0
	check(c.warmth._felt(0.0) < dry - 5.0, "calado siente más frío")
	c.warmth.tick(5.0, false)
	check(is_equal_approx(c.warmth.warmth, 1.0) and not c.warmth.cold, "lejos del jugador no se enfría")
	fire.queue_free()
	await _clear()


func _check_saved() -> void:
	var c: TestCompanion = _companions._list[_companions._list.size() - 1]
	var data := c.work.save_data()
	c.work.stop()
	c.work.restore(data)
	check(c.work.job == SettlerWork.Job.FISH and c.work.task is SettlerFish
		and (c.work.task as SettlerFish)._spot.is_finite(), "el trabajo se guarda con lo suyo (la orilla del pescador)")
	c.work.assign(SettlerWork.Job.GUARD, _local(Vector3(5.0, 0.0, 5.0)), 8.0, 1)
	data = c.work.save_data()
	c.work.stop()
	c.work.restore(data)
	check(c.work.job == SettlerWork.Job.GUARD and c.work.shift == 1 and is_equal_approx(c.work.zone_radius, 8.0)
		and c.work.zone.is_finite(), "y el guardia, con su turno y su zona")
	for job: SettlerWork.Job in SettlerWork.JOB_NAMES:
		check(tr(SettlerWork.JOB_NAMES[job]) != SettlerWork.JOB_NAMES[job], "el oficio %d tiene nombre" % job)


## La charla con un colono: «¿qué haces?» y «¿qué te falta?» dicen en primera persona lo que le para,
## y el aviso de que está parado sale una vez.
func _check_talk() -> void:
	var c := _spawn(Vector3(-60.0, 0.05, 0.0), Companion.Mode.SETTLE)
	c.settle_here(_local(Vector3(-60.0, 0.05, 0.0)))
	var needs := VillagerTalk.settler_needs(c)
	check(needs.text.contains(tr("SETTLER_ME_NO_JOB")), "sin oficio dice que se lo mandes: «%s»" % needs.text)
	check(VillagerTalk.settler_doing(c).key == "SETTLER_SAY_IDLE", "y que hace su vida")
	c.work.assign(SettlerWork.Job.FELL)
	c.work.away(1.0, 10.0)
	var stuck := c.work.stuck()
	check(not stuck.is_empty() and stuck[0] == "SETTLER_ME_NO_AXE", "el leñador sin hacha sabe qué le falta")
	var doing := VillagerTalk.settler_doing(c)
	check(doing.text.contains(tr("SETTLER_ME_NO_AXE")) and doing.text.contains(tr("SETTLER_SAY_AROUND_BASE")),
		"«¿qué haces?»: «%s»" % doing.text)
	check(VillagerTalk.settler_needs(c).text.contains(tr("SETTLER_ME_NO_AXE")), "«¿qué te falta?» también lo dice")
	# El aviso: tras seguir parado por lo mismo, una vez.
	c.work.watch(SettlerWork.WATCH_EVERY)
	c.work._stuck_since -= SettlerWork.STUCK_NOTICE + 1.0
	c.work.watch(SettlerWork.WATCH_EVERY)
	c.work.watch(SettlerWork.WATCH_EVERY)
	check(c.work._noticed.size() == 1, "avisa una vez de que está parado (%d)" % c.work._noticed.size())
	c.work.block("SETTLER_BUILD_SHORT", [12, "Madera"])
	check(c.work.reason == tr("SETTLER_BUILD_SHORT") % [12, "Madera"]
		and c.work.say_stuck(c.work.stuck()) == tr("SETTLER_BUILD_SHORT_ME") % [12, "Madera"],
		"parado por algo con argumentos: «%s»" % c.work.say_stuck(c.work.stuck()))
	# Todas las frases existen.
	for key in ["SETTLER_NEED_HAMMER", "SETTLER_NEED_WEAPON", "SETTLER_NEED_ROD", "SETTLER_NEED_SKIN",
			"SETTLER_NO_WATER", "SETTLER_NO_FRESH_WATER", "SETTLER_NO_TROUGH", "SETTLER_NO_FIRE",
			"SETTLER_CHEST_FULL_SHORT", "SETTLER_NO_CHEST_SHORT", "SETTLER_BUILD_NO_CHEST", "SETTLER_BUILD_SHORT",
			"SETTLER_ME_NO_PICK", "SETTLER_ME_NO_TOOL_CLEAR", "SETTLER_ME_FINE", "SETTLER_ME_NO_BED", "SETTLER_ME_HURT"]:
		var me: String = key if key.begins_with("SETTLER_ME_") else key + "_ME"
		check(tr(me) != me, "existe la frase %s" % me)
	for what in ["FOOD", "WATER"]:
		for state in ["LACKING", "LACKING_EMPTY", "LACKING_NONE", "EMPTY", "NONE"]:
			var key := "SETTLER_ME_%s_%s" % [what, state]
			check(tr(key) != key, "existe la frase %s" % key)
	for job: int in SettlerWork.Job.values():
		if job == SettlerWork.Job.NONE:
			continue
		var key: String = "SETTLER_SAY_" + SettlerWork.Job.keys()[job]
		for variant in (["_DAY", "_NIGHT"] if job == SettlerWork.Job.GUARD else [""]):
			check(tr(key + variant) != key + variant, "existe la frase %s" % (key + variant))
	c.work.stop()


## Con la zona marcada lejos de la cámara (sin cargar: no se ven orillas ni animales), el pescador y el
## cazador van hacia ella en vez de quedarse en la base diciendo que trabajan.
func _check_far_zone() -> void:
	var camera := Camera3D.new()
	_host.add_child(camera)
	camera.global_position = Vector3(0.0, 2.0, 0.0)
	camera.current = true
	var chest := _chest(Vector3(-80.0, 0.0, 40.0))
	var c := _spawn(Vector3(-80.0, 0.05, 45.0), Companion.Mode.SETTLE)
	c.settle_here(_local(Vector3(-80.0, 0.05, 45.0)))
	c.pack.add_item(_item(&"fishing_rod"), 1)
	c.work.assign(SettlerWork.Job.FISH, _local(Vector3(-80.0, 0.0, 230.0)), 20.0)
	check(not c.work._zone_loaded(), "la zona lejana no está cargada")
	for label in ["al buscar", "y entre búsqueda y búsqueda"]:
		var go: Array = c.work.step(0.1)
		check(float(go[1]) > 0.0 and (go[0] as Vector3).dot(Vector3.BACK) > 0.5,
			"el pescador va hacia su zona lejana %s (%s)" % [label, str(go)])
	check(c.work.status == SettlerWork.Status.WORKING, "y no se da por parado")
	c.pack.add_item(_item(&"stone_axe_01"), 1)
	c.work.assign(SettlerWork.Job.HUNT, _local(Vector3(-80.0, 0.0, 230.0)), 20.0)
	c.work.step(0.1)
	var hunt: Array = c.work.step(0.1)
	check(float(hunt[1]) > 0.0 and (hunt[0] as Vector3).dot(Vector3.BACK) > 0.5,
		"el cazador sin presas a la vista va a su zona (%s)" % str(hunt))
	c.work.stop()
	chest.queue_free()
	camera.queue_free()


## Guardar a mitad de viaje no debe dejar la carga olvidada en el morral.
func _check_task_cargo() -> void:
	var chest := _chest(Vector3(80, 0, 0))
	var fire := Campfire.new()
	_host.add_child(fire)
	fire.global_position = Vector3(82, 0, 0)
	var c := _spawn(Vector3(80, 0.05, 0), Companion.Mode.SETTLE)
	c.process_mode = Node.PROCESS_MODE_DISABLED
	c.settle_here(_local(c.global_position))
	c.work.assign(SettlerWork.Job.COOK)
	var cooked := _item(&"cooked_meat")
	var raw := _item(&"raw_meat")
	var wood := _item(SettlerWork.WOOD_ID)
	c.pack.add_item(cooked, 2)
	c.pack.add_item(raw, 1)
	c.pack.add_item(wood, 2)
	(c.work.task as SettlerCook)._done = {cooked.id: 2}
	(c.work.task as SettlerCook)._load = {raw.id: 1, wood.id: 2}
	var saved: Dictionary = JSON.parse_string(JSON.stringify(c.work.save_data()))
	c.work.stop()
	c.work.restore(saved)
	c.work.away(1.0, 10.0)
	check(chest.inventory.get_item_count(cooked) == 2 and c.pack.get_item_count(cooked) == 0,
		"tras cargar la partida el cocinero entrega lo asado que llevaba")
	check(c.pack.get_item_count(raw) == 0 and fire.inventory.get_item_count(raw) == 1
		and fire.lit, "tras cargar lleva a la hoguera lo crudo y la leña que cargaba")
	c.pack.clear()
	c.work.assign(SettlerWork.Job.HUNT)
	var meat := _item(HuntingLoot.MEAT)
	var hide := _item(HuntingLoot.HIDE)
	c.pack.add_item(meat, 4)
	c.pack.add_item(hide, 1)
	(c.work.task as SettlerHunt)._haul = {meat.id: 4, hide.id: 1}
	saved = JSON.parse_string(JSON.stringify(c.work.save_data()))
	c.work.stop()
	c.work.restore(saved)
	(c.work.task as SettlerHunt)._depositing(0.1)
	check(chest.inventory.get_item_count(meat) == 4 and chest.inventory.get_item_count(hide) == 1
		and c.pack.get_item_count(meat) == 0, "tras cargar el cazador entrega la pieza que transportaba")
	c.work.stop()
	chest.queue_free()
	fire.queue_free()


func _check_task_cleanup() -> void:
	var c := _spawn(Vector3(90, 0.05, 0), Companion.Mode.SETTLE)
	c.settle_here(_local(c.global_position))
	c.work.assign(SettlerWork.Job.GUARD)
	var task: WeakRef = weakref(c.work.task)
	_companions._list.erase(c)
	c.free()
	check(task.get_ref() == null, "al desaparecer un colono se libera también su tarea")


# --- Equipo, caminos y agua ------------------------------------------------------------------------

## Se pone del morral la ropa, la armadura, el escudo y el arco; quitándoselos vuelve a lo suyo.
func _check_gear() -> void:
	_player.global_position = Vector3(0.0, 0.05, 0.0)
	var outfit: Array[StringName] = [&"fur_mantle", &"fur_loincloth", &"fur_moccasins"]
	var c := _spawn(Vector3(3.0, 0.05, 0.0), Companion.Mode.WAIT, outfit)
	await _wait(0.2)
	var worn := c.gear.worn()
	check(worn.size() == 3 and (worn[ItemData.ArmorSlot.CHEST] as ItemData).id == &"fur_mantle",
		"lleva puesta la ropa de su poblado (%s)" % [worn.values().map(func(d): return d.id)])
	var before := c.health.armor_slash + c.health.armor_blunt + c.health.armor_pierce
	var tunic := _item(&"hide_tunic")
	c.pack.add_item(tunic, 1)
	worn = c.gear.worn()
	check((worn[ItemData.ArmorSlot.CHEST] as ItemData).id == (&"hide_tunic" if Armor.of(tunic).length() > Armor.of(_item(&"fur_mantle")).length() else &"fur_mantle"),
		"se pone la pieza del morral que más protege en su hueco (%s)" % (worn[ItemData.ArmorSlot.CHEST] as ItemData).id)
	var skeleton := c.get_node("%s/Armature/Skeleton3D" % c.model.name) as Skeleton3D
	var tunics := skeleton.get_children().filter(func(n): return n.scene_file_path == tunic.scene_path).size()
	var mantles := skeleton.get_children().filter(func(n): return n.scene_file_path == _item(&"fur_mantle").scene_path \
		and not n.is_queued_for_deletion()).size()
	if (worn[ItemData.ArmorSlot.CHEST] as ItemData).id == &"hide_tunic":
		check(tunics == 1 and mantles == 0, "y se quita la de su poblado (túnicas %d, mantos %d)" % [tunics, mantles])
		var after := c.health.armor_slash + c.health.armor_blunt + c.health.armor_pierce
		check(after > before, "y le protege más (%.1f → %.1f)" % [before, after])
	var helmet: ItemData
	for id in [&"hide_hood", &"firstage_skin_hood", &"fur_hood", &"wolf_hood"]:
		if _item(id) != null and _item(id).armor_slot == ItemData.ArmorSlot.HEAD:
			helmet = _item(id)
			break
	if helmet != null:
		c.pack.add_item(helmet, 1)
		check(c.gear.worn().has(ItemData.ArmorSlot.HEAD), "se pone en la cabeza lo que le falta (%s)" % helmet.id)
		c.pack.remove_item(helmet, 1)
		check(not c.gear.worn().has(ItemData.ArmorSlot.HEAD), "y se lo quita al sacárselo del morral")
	c.pack.remove_item(tunic, 1)
	worn = c.gear.worn()
	check((worn[ItemData.ArmorSlot.CHEST] as ItemData).id == &"fur_mantle", "sin la túnica vuelve a su manto")
	check(is_equal_approx(c.health.armor_slash + c.health.armor_blunt + c.health.armor_pierce, before),
		"y a lo que le protegía")
	# Escudo y arco.
	c.pack.add_item(_item(&"hide_shield"), 1)
	check(c.gear.shield != null and c.gear.shield.id == &"hide_shield" and c.health.guard.item == c.gear.shield,
		"lleva el escudo y para con él")
	c.pack.add_item(_item(&"hunting_bow"), 1)
	check(c.gear.bow != null and not c.bow.can_shoot(), "con el arco y sin flechas no dispara")
	c.pack.add_item(_item(&"arrow"), 5)
	check(c.bow.can_shoot() and c.gear.ammo_left(c.pack) == 5, "con flechas sí")
	check(c.hands.weapon == null or c.hands.weapon.id != &"hunting_bow", "el arco no es su arma de mano")
	c.pack.remove_item(_item(&"hide_shield"), 1)
	check(c.gear.shield == null and c.health.guard.item == null, "sin escudo no para")
	# Sin escudo: con un arma a dos manos que para, para con ella; con lo demás, esquiva.
	c.hands.weapon = _item(&"stone_maul")
	check(c.defense.item() == c.hands.weapon, "con la maza a dos manos se cubre con ella")
	c.hands.weapon = _item(&"stone_axe_01")
	check(c.defense.item() == null, "con un hacha de una mano no tiene con qué parar")
	c.defense.dodge_dir = Vector3.BACK
	c.defense.dodge_time = 0.0
	c.combat_pose()
	var went := 0.0
	var safe := false
	for i in 60:
		var step: Array = c.defense.dodge_step(1.0 / 60.0)
		went += float(step[1]) / 60.0
		safe = safe or not c.hurtbox.is_enabled()
		if c.defense.dodge_time < 0.0:
			break
	check(c.defense.dodge_time < 0.0 and absf(went - PlayerDodge.BACKSTEP_DISTANCE) < 0.4,
		"el paso atrás recorre lo del jugador (%.2f m)" % went)
	check(safe and c.hurtbox.is_enabled(), "sin que le den al principio, y luego otra vez sí")
	await _clear()


## Suelto, siguiendo al jugador al otro lado de una pared, la rodea por un camino (sin aparecer de golpe).
func _check_follow_wall() -> void:
	_companions.formation = SettlementCompanions.Formation.LOOSE
	_player.global_position = Vector3(0.0, 0.05, -4.0)
	# Una pared de 12 m de ancho y 3 de alto entre los dos.
	var wall := StaticBody3D.new()
	wall.collision_layer = PhysicsLayers.WORLD
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(12.0, 3.0, 0.4)
	shape.shape = box
	wall.add_child(shape)
	_host.add_child(wall)
	wall.global_position = Vector3(0.0, 1.5, 0.0)
	var c := _spawn(Vector3(0.0, 0.05, 3.0))
	c.follow()
	var last := c.global_position
	var jump := 0.0
	for i in 40:
		await _wait(0.5)
		jump = maxf(jump, c.global_position.distance_to(last))
		last = c.global_position
		if c.global_position.distance_to(_player.global_position) < 4.0:
			break
	var d := c.global_position.distance_to(_player.global_position)
	check(d < 4.5, "rodea la pared hasta el jugador (a %.1f m)" % d)
	check(jump < 4.0, "andando, sin aparecer de golpe (mayor salto %.1f m en 0,5 s)" % jump)
	wall.queue_free()
	_companions.formation = SettlementCompanions.Formation.WEDGE
	await _clear()


## Una pared de [size] en [at].
func _wall(at: Vector3, size: Vector3) -> StaticBody3D:
	var wall := StaticBody3D.new()
	wall.collision_layer = PhysicsLayers.WORLD
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	wall.add_child(shape)
	_host.add_child(wall)
	wall.global_position = at
	return wall


## El jugador rodea una pared por un extremo: el que se queda detrás va por donde pasó él, sin buscar camino.
func _check_trail() -> void:
	_companions.formation = SettlementCompanions.Formation.LOOSE
	_player.global_position = Vector3(0.0, 0.05, 2.0)
	await _wait(0.2)
	_companions._trail.clear()
	var wall := _wall(Vector3(0.0, 1.5, 0.0), Vector3(10.0, 3.0, 0.4))
	var c := _spawn(Vector3(0.0, 0.05, 3.5), Companion.Mode.WAIT)
	# Hasta pasado el extremo, al otro lado y de vuelta al medio.
	for spot: Vector3 in [Vector3(6.5, 0.0, 2.0), Vector3(6.5, 0.0, -2.5), Vector3(0.0, 0.0, -2.5)]:
		for i in 120:
			var to := (spot - _player.global_position).slide(Vector3.UP)
			if to.length() < 0.3:
				break
			_player.walk = to.limit_length(3.0)
			await get_tree().physics_frame
	_player.walk = Vector3.ZERO
	await _wait(0.2)
	c.follow()
	var searches := 0
	var on_trail := false
	var last := c.global_position
	var jump := 0.0
	for i in 60:
		var tries := c._path_tries
		await _wait(0.25)
		searches += maxi(c._path_tries - tries, 0)
		on_trail = on_trail or c.following.on_trail
		jump = maxf(jump, c.global_position.distance_to(last))
		last = c.global_position
		if c.global_position.distance_to(_player.global_position) < 4.0 and c.global_position.z < 0.0:
			break
	var d := c.global_position.distance_to(_player.global_position)
	check(d < 4.5 and c.global_position.z < 0.0, "va hasta el jugador por detrás de la pared (a %.1f m)" % d)
	check(on_trail and searches == 0, "por su rastro, sin buscar camino (%d búsquedas)" % searches)
	check(jump < 2.5, "andando (mayor salto %.1f m en 0,25 s)" % jump)
	# Si trepó por el medio, el rastro no vale.
	var climbed := PackedVector3Array()
	for i in 12:
		climbed.append(_local(Vector3(0.0, 0.5 * clampi(i - 4, 0, 6), -4.0 - 0.5 * mini(i, 4))))
	_companions._trail = climbed
	check(_companions.way_behind(Vector3(0.0, 0.05, -3.0), func(at: Vector3) -> bool: return at.y < 0.3).is_empty(),
		"por donde trepó no se va andando")
	_companions._trail.clear()
	wall.queue_free()
	_companions.formation = SettlementCompanions.Formation.WEDGE
	await _clear()


## Seis a la vez contra una pared, sin rastro que seguir: buscan camino de uno en uno, y todos llegan.
func _check_turns() -> void:
	_companions.formation = SettlementCompanions.Formation.LOOSE
	_player.global_position = Vector3(0.0, 0.05, -9.0)
	var wall := _wall(Vector3(0.0, 1.5, 0.0), Vector3(12.0, 3.0, 0.4))
	await _wait(0.2)
	_companions._trail.clear()
	var group: Array[TestCompanion] = []
	for i in SettlementCompanions.MAX:
		group.append(_spawn(Vector3(-2.5 + i, 0.05, 2.0)))
	var most := 0
	var total := 0
	# Hasta que lleguen todos, como mucho 40 s de juego.
	for i in ceili(40.0 * Engine.physics_ticks_per_second / Engine.time_scale):
		var before := group.map(func(c: TestCompanion) -> int: return c._path_tries)
		await get_tree().physics_frame
		var now := 0
		for k in group.size():
			now += 1 if group[k]._path_tries > int(before[k]) else 0
		most = maxi(most, now)
		total += now
		if group.all(func(c: TestCompanion) -> bool: return c.global_position.z < -1.0):
			break
	var near := 0
	var gaps := PackedStringArray()
	for c in group:
		var d := c.global_position.distance_to(_player.global_position)
		gaps.append("%.1f" % d)
		near += 1 if c.global_position.z < -1.0 else 0
	check(total >= 1 and most == 1, "como mucho uno busca camino en cada paso (%d búsquedas, %d a la vez)" % [total, most])
	check(near == group.size(), "y los seis rodean la pared (a %s m del jugador)" % ", ".join(gaps))
	wall.queue_free()
	_companions.formation = SettlementCompanions.Formation.WEDGE
	await _clear()


## Fuera de cámara se anima a saltos, y entero si pelea; lejos, sin sombra y fundido; al cambiarle la ropa
## vuelve a sus mallas y, muerto, queda como venía.
func _check_detail() -> void:
	var camera := Camera3D.new()
	_host.add_child(camera)
	camera.current = true
	_player.global_position = Vector3(0.0, 0.05, 0.0)
	var c := _spawn(Vector3(0.0, 0.05, -4.0), Companion.Mode.WAIT)
	await _wait(0.5)
	camera.look_at_from_position(Vector3(0.0, 1.6, 0.0), Vector3(0.0, 1.6, -10.0))
	await _frames(2)
	check(c.detail.stride() == 1, "en cámara, cada fotograma")
	camera.look_at_from_position(Vector3(0.0, 1.6, 0.0), Vector3(0.0, 1.6, 10.0))
	await _frames(2)
	check(c.detail.stride() == HumanDetail.NEAR_HIDDEN_STRIDE, "a la espalda y cerca, uno de cada pocos")
	var skeleton := c.model.get_node("Armature/Skeleton3D") as Skeleton3D
	var poses := [0]
	skeleton.skeleton_updated.connect(func() -> void: poses[0] += 1)
	await _frames(30)
	check(poses[0] >= 8 and poses[0] <= 12, "el esqueleto se mueve a ese paso (%d de 30)" % poses[0])
	c.seating.sit_time = 0.0
	poses[0] = 0
	await _frames(30)
	check(poses[0] >= 28, "y entero si su pose cuenta (%d de 30)" % poses[0])
	c.seating.sit_time = -1.0
	# Lejos: sin sombra y, con la malla hecha (sin ventana no se puede leer la suya: una de pega), fundido.
	camera.look_at_from_position(Vector3(0.0, 1.6, 20.0), Vector3(0.0, 1.6, 40.0))
	c.detail._look()
	check(c.detail._shadowless and c.detail.stride() == AnimationLod.HIDDEN_STRIDE, "lejos y sin verse, uno de cada ocho y sin sombra")
	c.detail.undo_merge()
	var job := HumanMerge.gather(c.model)
	check(not job.is_empty(), "sus mallas se pueden fundir")
	c.detail._merged_for = job.nodes
	c.detail._merged = MeshInstance3D.new()
	c.detail._merged.visible = false
	skeleton.add_child(c.detail._merged)
	c.detail._light = HumanDetail.Light.READY
	c.detail._look()
	var hidden := func() -> bool: return job.nodes.all(func(m: MeshInstance3D) -> bool: return not m.visible)
	var shown := func() -> bool: return job.nodes.all(func(m: Variant) -> bool: return not is_instance_valid(m) or m.visible)
	check(c.detail.is_merged() and hidden.call(), "fundido, sus mallas se ocultan")
	(job.nodes[0] as MeshInstance3D).material_overlay = StandardMaterial3D.new()
	c.detail._look()
	check(not c.detail.is_merged() and shown.call(), "con nieve encima, sus mallas")
	(job.nodes[0] as MeshInstance3D).material_overlay = null
	c.detail._look()
	check(c.detail.is_merged(), "y sin ella, fundido otra vez")
	c.pack.add_item(_item(&"hide_tunic"), 1)
	check(not c.detail.is_merged() and shown.call(), "al ponerse otra ropa vuelve a sus mallas")
	camera.look_at_from_position(Vector3(0.0, 1.6, 0.0), Vector3(0.0, 1.6, -10.0))
	c.detail._look()
	check(not c.detail._shadowless and c.detail._shadows.is_empty(), "de cerca recupera la sombra")
	# De cerca con la fundida hecha, la sombra la da la suya; en un corro, quien no está entre los más cercanos
	# va fundido, conserva los ojos y se anima menos; y al deshacerse vuelve todo.
	await _frames(2)
	c.detail.undo_merge()
	job = HumanMerge.gather(c.model)
	var solid: MeshInstance3D = job.nodes.filter(func(m: MeshInstance3D) -> bool:
		return m.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_ON)[0]
	c.detail._merged_for = job.nodes
	c.detail._merged = HumanMerge.merged({near = ArrayMesh.new(), shadow = ArrayMesh.new(), skin = Skin.new()})
	HumanMerge.attach(c.detail._merged, skeleton)
	c.detail._light = HumanDetail.Light.READY
	c.detail._look()
	var shade := HumanMerge.shadow_of(c.detail._merged)
	check(shade.visible and not c.detail.is_merged() and solid.visible
		and solid.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "de cerca, entero y con la sombra de la fundida")
	check(HumanMerge.gather(c.model).nodes.size() == job.nodes.size(), "la fundida no entra al fundir otra vez")
	var others: Array[RefCounted] = []
	for i in HumanDetail.WHOLE + HumanDetail.WHOLE_MARGIN:
		others.append(RefCounted.new())
		HumanDetail.rank(others[i], 0.5)
	c.detail._look()
	var eyes: Array = job.nodes.filter(func(m: MeshInstance3D) -> bool: return HumanMerge.FACE.has(m.name))
	check(c.detail.is_merged() and shade.visible and not solid.visible and not eyes.is_empty()
		and eyes.all(func(m: MeshInstance3D) -> bool: return m.visible), "con muchos más cerca va fundido, con sus ojos y su sombra")
	check(c.detail.stride() == 2, "y se anima uno de cada dos")
	for other in others:
		HumanDetail.leave_rank(other)
	c.detail._look()
	check(not c.detail.is_merged() and c.detail.stride() == 1, "al irse los demás, entero otra vez")
	c.detail.undo_merge()
	check(solid.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_ON and c.detail._shadows.is_empty()
		and not is_instance_valid(shade), "sin la fundida, cada pieza da su sombra")
	c.death.die(null, false, true)
	check(c.anim_player.callback_mode_process == AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_IDLE
		and skeleton.modifier_callback_mode_process == Skeleton3D.MODIFIER_CALLBACK_MODE_PROCESS_IDLE, "muerto se anima solo")
	camera.queue_free()
	await _clear()


## Borrar a alguien a medio vestir no espera a sus ajustes, que se recogen luego, y otro modelo suyo (el
## del retrato) se queda con la ropa ya ajustada.
func _check_disposal() -> void:
	var outfit: Array[StringName] = [&"arctic_coat", &"arctic_breeches", &"arctic_boots", &"arctic_gauntlets"]
	var who := {"id": "0:0:0", "sex": &"female", "look": 1611377665, "outfit": outfit}
	var pieces := SettlementVillagers.pieces_of(who)
	var worn := Villager.build_model(who, pieces)
	_host.add_child(worn)
	var dropped := Villager.build_model(who, pieces)
	_host.add_child(dropped)
	await get_tree().process_frame
	var tasks: Array = (dropped.get_node("AppearanceRig") as CharacterAppearanceRig)._task_contexts.keys()
	dropped.free()
	check(not tasks.is_empty() and tasks.all(func(task: int) -> bool: return CharacterAppearanceRig._orphans.has(task)),
			"borrarlo a medio vestir deja sus ajustes en marcha, sin esperarlos")
	var rig: CharacterAppearanceRig = worn.get_node("AppearanceRig")
	while rig.is_dressing():
		await get_tree().process_frame
	for i in 1200:
		if CharacterAppearanceRig._orphans.is_empty():
			break
		await get_tree().process_frame
	check(CharacterAppearanceRig._orphans.is_empty() and not get_tree().process_frame.is_connected(CharacterAppearanceRig._reap_orphans),
			"y se recogen al acabar")
	var twin := Villager.build_model(who, pieces, "", rig.share_fits())
	_host.add_child(twin)
	check(not (twin.get_node("AppearanceRig") as CharacterAppearanceRig).is_dressing(),
			"otro modelo suyo se queda con la ropa ya ajustada")
	who.look = 5
	var other := Villager.build_model(who, pieces, "", rig.share_fits())
	_host.add_child(other)
	check((other.get_node("AppearanceRig") as CharacterAppearanceRig).is_dressing(), "el cuerpo de otro, no")
	for model: Node in [worn, twin, other]:
		model.free()


func _frames(count: int) -> void:
	for i in count:
		await get_tree().process_frame


## En agua honda nada con la cabeza fuera (quieto, los pies a SWIM_FLOAT_IDLE m; nadando, a
## SWIM_FLOAT_MOVE) y sigue al jugador; donde hace pie vuelve a andar.
func _check_swim() -> void:
	_companions.formation = SettlementCompanions.Formation.LOOSE
	var loader := FakeLoader.new()
	_host.add_child(loader)
	loader.global_position = _terrain.global_position
	loader.global_pos = _terrain.global_position
	# El suelo (y = 0) a RADIUS del centro: el mar 3,5 m por encima.
	loader.planet.radius = RADIUS + 3.5
	loader.planet.water_radius = 0.0
	_player.planet = loader
	_player.global_position = Vector3(0.0, 0.05, 0.0)
	var c := _spawn(Vector3(0.0, 0.05, 1.0))
	c.follow()
	await _wait(3.0)
	check(c.is_swimming(), "en agua de 3,5 m nada")
	var feet := c.global_position.distance_to(_terrain.global_position)
	check(absf(RADIUS + 3.5 - feet - Companion.SWIM_FLOAT_IDLE) < 0.3,
		"quieto flota con los pies a %.2f m bajo la superficie, la cabeza fuera (%.2f)" % [Companion.SWIM_FLOAT_IDLE,
		RADIUS + 3.5 - feet])
	_player.global_position = Vector3(0.0, 0.05, -20.0)
	var lowest := INF
	for i in 12:
		await _wait(0.5)
		lowest = minf(lowest, c.global_position.distance_to(_terrain.global_position))
	check(RADIUS + 3.5 - lowest < Companion.SWIM_FLOAT_IDLE + 0.3,
		"nadando no se hunde (los pies, como mucho a %.2f m)" % (RADIUS + 3.5 - lowest))
	check(c.is_swimming(), "y sigue nadando aunque lleve los pies más arriba de donde se pone a nadar")
	var d := c.global_position.distance_to(_player.global_position)
	check(d < 6.0, "nadando sigue al jugador (a %.1f m)" % d)
	check(c.anim == Companion.ANIM_SWIM or c.anim == Companion.ANIM_SWIM_IDLE, "con la animación de nadar (%s)" % c.anim)
	loader.planet.radius = RADIUS + 1.0
	await _wait(1.5)
	check(not c.is_swimming() and c.is_on_floor(), "donde hace pie vuelve a andar por el fondo")
	# Un río de montaña, con el mar 50 m por debajo del suelo y 3,5 m de agua.
	loader.planet.radius = RADIUS - 50.0
	await _wait(0.5)
	check(not c.is_swimming(), "con el mar muy por debajo no nada")
	var dist := Image.create(8, 4, false, Image.FORMAT_R8)
	dist.fill(Color.WHITE)
	var bed := Image.create(8, 4, false, Image.FORMAT_RF)
	bed.fill(Color(53.5, 0.0, 0.0))
	loader.planet.rivers = {"dist": dist, "bed": bed, "sea_radius": RADIUS - 50.0, "carve_range": 190.0,
		"bank_width": 12.0, "bank_height": 2.8, "channel_depth": 3.5}
	await _wait(3.0)
	feet = c.global_position.distance_to(_terrain.global_position)
	check(c.is_swimming() and absf(RADIUS + 3.5 - feet - Companion.SWIM_FLOAT_IDLE) < 0.3,
		"en un río por encima del mar nada, a la altura del río (los pies a %.2f m)" % (RADIUS + 3.5 - feet))
	loader.planet.rivers = {}
	await _wait(1.5)
	check(not c.is_swimming() and c.is_on_floor(), "y sin el río vuelve a pisar el fondo")
	_player.planet = null
	loader.queue_free()
	_companions.formation = SettlementCompanions.Formation.WEDGE
	await _clear()


## El jugador trepa una pared de 4 m y corona: el compañero va al pie, trepa por donde él y queda de pie
## arriba (sin aparecer de golpe); el que viene detrás espera su turno.
func _check_climb() -> void:
	_companions.formation = SettlementCompanions.Formation.LOOSE
	# Un bloque de 6 m de ancho y 4 de alto: su cara, en z = 0, mirando a +Z.
	var wall := StaticBody3D.new()
	wall.collision_layer = PhysicsLayers.WORLD
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(6.0, 4.0, 4.0)
	shape.shape = box
	wall.add_child(shape)
	_host.add_child(wall)
	wall.global_position = Vector3(0.0, 2.0, -2.0)
	var climb := FakeClimb.new()
	_player.climb = climb
	_player.global_position = Vector3(0.0, 0.05, 1.0)
	var a := _spawn(Vector3(-1.0, 0.05, 6.0))
	var b := _spawn(Vector3(1.0, 0.05, 6.5))
	a.follow()
	b.follow()
	await _wait(0.5)
	# Trepa: de pie contra la pared hasta 2,4 m, y corona hasta 0,8 m dentro de lo alto.
	climb.active = true
	for i in 25:
		_player.global_position = Vector3(0.0, 0.05 + 0.1 * i, 0.38)
		await get_tree().physics_frame
	await _wait(1.0)
	var foot := Vector3(0.0, 0.05, 0.38)
	check(a.global_position.distance_to(foot) < 2.0 and not a.climb.active,
		"mientras trepa, el compañero va a su pie y espera (a %.1f m)" % a.global_position.distance_to(foot))
	climb.frame = Transform3D(Basis(Vector3.LEFT, Vector3.UP, Vector3.FORWARD), Vector3(0.0, 4.0, -0.8))
	climb.topping = true
	await get_tree().physics_frame
	await get_tree().physics_frame
	climb.active = false
	climb.topping = false
	_player.global_position = Vector3(0.0, 4.05, -1.2)
	await get_tree().physics_frame
	var route_done: bool = not _companions.routes.routes.is_empty() and _companions.routes.routes[-1].done
	check(route_done, "al coronar, la ruta queda hecha (%d puntos)" % (_companions.routes.routes[-1].points.size() if not _companions.routes.routes.is_empty() else 0))
	var climbed := {a: false, b: false}
	var started := {a: -1.0, b: -1.0}
	var jump := 0.0
	var last := {a: a.global_position, b: b.global_position}
	var topping := {a: false, b: false}
	for i in 60:
		await _wait(0.25)
		for c in [a, b]:
			climbed[c] = climbed[c] or c.climb.active
			if c.climb.active and started[c] < 0.0:
				started[c] = _companions.routes.clock
			# Al empezar a coronar el cuerpo salta al marco del clip (la cadera no): eso no cuenta.
			if c.climb.topping == topping[c]:
				jump = maxf(jump, c.global_position.distance_to(last[c]))
			topping[c] = c.climb.topping
			last[c] = c.global_position
		if not a.climb.active and not b.climb.active and a.global_position.y > 3.5 and b.global_position.y > 3.5:
			break
	check(climbed[a] and climbed[b], "los dos trepan")
	check(a.global_position.y > 3.5 and b.global_position.y > 3.5,
		"y quedan arriba (a %.2f y %.2f m)" % [a.global_position.y, b.global_position.y])
	check(a.is_on_floor() or b.is_on_floor() or (not a.climb.active and not b.climb.active), "de pie")
	var gap := absf(float(started[b]) - float(started[a]))
	check(gap >= ClimbRoutes.GAP - 0.3, "de uno en uno: el segundo empieza %.1f s después" % gap)
	check(jump < 1.5, "sin aparecer de golpe (mayor salto %.2f m en 0,25 s)" % jump)
	_player.climb = null
	_companions.routes.routes.clear()
	wall.queue_free()
	_companions.formation = SettlementCompanions.Formation.WEDGE
	await _clear()


## El panel del trono (ThronePanel) colono a colono, sin abrir la vista: la lista, la ficha, añadir una
## tarea sin zona, alrededor de su casa, en una zona nueva y en una que ya hay; varios elegidos; la
## pestaña de zonas (nombre, cupo, una nueva para los sin tareas) y quitar tareas y zonas.
func _check_throne() -> void:
	var throne := Throne.new()
	_host.add_child(throne)
	throne.global_position = Vector3(0.0, 0.05, 0.0)
	var a := _spawn(Vector3(3.0, 0.05, 0.0), Companion.Mode.SETTLE)
	a.settle_here(_local(a.global_position))
	var b := _spawn(Vector3(-3.0, 0.05, 0.0), Companion.Mode.SETTLE)
	b.settle_here(_local(b.global_position))
	var view := ThroneView.new()
	add_child(view)
	view._throne = throne
	view._zones = view._ring_node()
	view.visible = true
	view._layout()
	view._refresh()
	var panel := view._panel
	check(view._settlers.size() == 2 and panel._page.get_child_count() == 3,
		"la lista: «elegir a todos» y una fila por colono (%d)" % panel._page.get_child_count())
	view.pick_only(a)
	check(view.picked().size() == 1 and view.picked()[0] == a and panel._signature.contains(str(a.get_instance_id())),
		"pinchar a uno enseña su ficha")
	panel._choose_task(SettlerOrders.find(SettlerWork.Job.COOK))
	view._refresh()
	check(a.work.duties.has_job(SettlerWork.Job.COOK) and panel.pending.is_empty(), "el cocinero se añade sin zona")
	panel._choose_task(SettlerOrders.find(SettlerWork.Job.FELL))
	view._refresh()
	check(not panel.pending.is_empty(), "talar pregunta dónde")
	view.give_job(panel.pending, ThroneView.WHERE_HOME)
	check(a.work.duties.has_job(SettlerWork.Job.FELL) and a.work.duties.list.size() == 2,
		"alrededor de su casa: dos tareas")
	var mine := SettlerOrders.find(SettlerWork.Job.MINE)
	panel._choose_task(mine)
	view.start_placing(panel.pending, false)
	view._refresh()
	var area := WorkArea.make(throne.global_position + Vector3(12.0, 0.0, 0.0), _terrain.global_position,
		Vector3.RIGHT, Vector2(8.0, 6.0))
	view._assign(SettlerWork.Job.MINE, area)
	var zones := view.base_zones()
	check(zones.size() == 1 and a.work.duties.has_zone(int(zones[0].id)) and a.work.duties.list.size() == 3,
		"zona nueva marcada: se suma a su jornada")
	var id := int(zones[0].id) if not zones.is_empty() else -1
	view.pick_only(b)
	panel._choose_task(mine)
	view._refresh()
	view.give_job(panel.pending, id)
	view._refresh()
	check(b.work.duties.has_zone(id) and view.zone_members(id).size() == 2, "otro, a la zona que ya hay")
	view.toggle_pick(a)
	view._refresh()
	check(view.picked().size() == 2, "Ctrl+clic: dos elegidos")
	view.give_job(SettlerOrders.find(SettlerWork.Job.WATER), ThroneView.WHERE_HOME)
	check(a.work.duties.has_job(SettlerWork.Job.WATER) and b.work.duties.has_job(SettlerWork.Job.WATER),
		"lo añadido es para los dos")
	view.select_zone(id)
	view._refresh()
	check(panel.tab == ThronePanel.Tab.ZONES and panel._zone_name != null, "la zona elegida, en su pestaña")
	view._on_zone_name("Cantera")
	view._on_zone_quota(1)
	view._refresh()
	check(SettlerZones.title(view.zone_by_id(id), view) == "Cantera" and int(view.zone_by_id(id).quota) == 3,
		"nombre y cupo")
	panel.new_zone = true
	view._refresh()
	view.start_placing(SettlerOrders.find(SettlerWork.Job.FELL), true)
	view._refresh()
	view._assign(SettlerWork.Job.FELL, WorkArea.make(throne.global_position + Vector3(-12.0, 0.0, 0.0),
		_terrain.global_position, Vector3.RIGHT, Vector2(6.0, 6.0)))
	view._refresh()
	check(view.base_zones().size() == 2 and not a.work.duties.has_zone(view._zone_sel)
		and not b.work.duties.has_zone(view._zone_sel), "nueva zona desde la pestaña: no es de los elegidos")
	var before := a.work.duties.list.size()
	view._on_duty_remove(a, 0)
	check(a.work.duties.list.size() == before - 1, "quitar una tarea de su ficha")
	view._zone_sel = id
	view._on_zone_remove()
	check(not a.work.duties.has_zone(id) and not b.work.duties.has_zone(id), "quitar la zona se la quita a los suyos")
	view.clear_jobs()
	check(a.work.duties.list.is_empty() and b.work.duties.list.is_empty(), "que lo dejen todo")
	view._panel.tab = ThronePanel.Tab.SETTLERS
	view._selected.clear()
	view._refresh()
	check(panel._page.get_child_count() == 3, "vuelta a la lista")
	view.queue_free()
	throne.queue_free()


## El cazador con arco: solo con arco y flechas caza (le tira desde lejos); sin arco, coge uno con flechas
## del cofre de herramientas.
func _check_hunt_bow() -> void:
	_player.global_position = Vector3(0.0, 0.05, 0.0)
	var chest := _chest(Vector3(-6.0, 0.0, 0.0))
	var arrow := _item(&"arrow")
	var c := _spawn(Vector3(0.0, 0.05, 2.0), Companion.Mode.SETTLE)
	c.settle_here(_local(c.global_position))
	c.pack.add_item(_item(&"hunting_bow"), 1)
	c.pack.add_item(arrow, 10)
	c.hands.weapon = null
	check(c.hands.armed() and SettlerTools.has(c, &"weapon"), "con arco y flechas está armado aunque no lleve arma de mano")
	var deer := (load("res://scenes/animals/Deer.tscn") as PackedScene).instantiate() as NPCController
	_host.add_child(deer)
	deer.set_physics_process(false)
	deer.perception.set_physics_process(false)
	deer.global_position = Vector3(18.0, 0.05, 2.0)
	c.work.duties.set_only(SettlerDuties.make(SettlerWork.Job.HUNT, 0, _local(Vector3(12.0, 0.0, 2.0)), 30.0))
	# Mide la distancia en el primer disparo. A los 10 s la presa puede haber desaparecido.
	var distance := 0.0
	for i in ceili(10.0 * Engine.physics_ticks_per_second / Engine.time_scale):
		await get_tree().physics_frame
		if not is_instance_valid(deer):
			break
		if c.pack.get_item_count(arrow) < 10:
			distance = c.global_position.distance_to(deer.global_position)
			break
	var shot := 10 - c.pack.get_item_count(arrow)
	check(c.work.status != SettlerWork.Status.BLOCKED and shot > 0,
		"caza con el arco: %d flechas tiradas (%s)" % [shot, c.work.describe()])
	check(distance > CompanionBow.MIN, "desde lejos (a %.1f m)" % distance)
	if is_instance_valid(deer):
		deer.queue_free()
	# Otro cazador, con lanza y sin arco: del cofre de herramientas coge el arco y flechas.
	var tools := _chest(Vector3(-4.0, 0.0, 4.0))
	tools.set_job(SettlerTools.TOOL_CHEST, true)
	tools.inventory.add_item(_item(&"hunting_bow"), 1)
	tools.inventory.add_item(arrow, 50)
	var h := _spawn(Vector3(-2.0, 0.05, 4.0), Companion.Mode.SETTLE)
	h.settle_here(_local(h.global_position))
	h.pack.add_item(_item(&"flint_spear"), 1)
	h.work.duties.set_only(SettlerDuties.make(SettlerWork.Job.HUNT))
	check(h.work.duties.errand != null and h.work.duties.errand.bow, "el cazador sin arco va a por uno al cofre")
	await _wait(5.0)
	check(h.bow.can_shoot() and h.pack.get_item_count(arrow) == SettlerTools.ARROWS,
		"y vuelve con arco y %d flechas" % h.pack.get_item_count(arrow))
	chest.queue_free()
	tools.queue_free()


## El cazador con un pico y un arco sin flechas: del cofre coge un cuchillo y deja el pico; las flechas las
## pide y se las hace el herrero; sin herrero, va a pedírselas al jugador.
func _check_hunt_gear() -> void:
	_player.global_position = Vector3(0.0, 0.05, 0.0)
	var arrow := _item(&"arrow")
	var stock := _chest(Vector3(-6.0, 0.0, -6.0))
	var tools := _chest(Vector3(-4.0, 0.0, 4.0))
	tools.set_job(SettlerTools.TOOL_CHEST, true)
	tools.inventory.add_item(_item(&"flint_knife"), 2)
	tools.inventory.add_item(_item(&"hunting_bow"), 1)
	var h := _spawn(Vector3(-2.0, 0.05, 2.0), Companion.Mode.SETTLE)
	h.settle_here(_local(h.global_position))
	h.pack.add_item(_item(&"bronze_pickaxe"), 1)
	h.pack.add_item(_item(&"hunting_bow"), 1)
	h.work.duties.set_only(SettlerDuties.make(SettlerWork.Job.HUNT))
	check(h.work.duties.errand != null and h.work.duties.errand.tools == ([&"knife"] as Array[StringName]),
		"el cazador sin cuchillo va a por uno al cofre")
	await _wait(6.0)
	check(SettlerTools.has(h, &"knife") and h.pack.get_item_count(_item(&"bronze_pickaxe")) == 0
		and tools.inventory.get_item_count(_item(&"bronze_pickaxe")) == 1, "coge el cuchillo y deja el pico")
	check(h.pack.get_item_count(_item(&"hunting_bow")) == 1 and tools.inventory.get_item_count(_item(&"hunting_bow")) == 1,
		"se queda con su arco y no coge otro")
	var left := 40.0
	while left > 0.0 and h._player != null and not h.work.duties._asked.has(SettlerTools.ARROW_KIND):
		await _wait(1.0)
		left -= 1.0
	check(h.work.duties._asked.has(SettlerTools.ARROW_KIND), "sin flechas ni herrero, se las pide al jugador")
	check(SettlerTools.asked_by(h) == SettlerTools.ARROW_KIND and h.work.duties.wanting.has(SettlerTools.ARROW_KIND),
		"y quedan pedidas")
	check(h.work.wants().contains(h.tr("SETTLER_NO_ARROWS")), "su ficha dice que va sin flechas («%s»)" % h.work.describe())
	var bench := (load("res://scenes/world/stone_workbench.tscn") as PackedScene).instantiate() as Node3D
	_host.add_child(bench)
	bench.global_position = Vector3(-5.0, 0.0, -1.0)
	stock.inventory.add_item(_item(&"branch_01"), 3)
	stock.inventory.add_item(_item(&"stone_01"), 10)
	var smith := _spawn(Vector3(-3.0, 0.05, -2.0), Companion.Mode.SETTLE)
	smith.settle_here(_local(smith.global_position))
	smith.work.duties.set_only(SettlerDuties.make(SettlerWork.Job.SMITH))
	left = 120.0
	while left > 0.0 and not h.bow.can_shoot():
		# ARROW_RECHECK va en tiempo de verdad y la prueba, acelerada.
		if tools.inventory.get_item_count(arrow) > 0:
			h.work.duties.recheck_bow()
		await _wait(1.0)
		left -= 1.0
	check(h.pack.get_item_count(arrow) == 12, "el herrero hace flechas con las 3 ramas que hay y el cazador las coge (%d, %.0f s, herrero: «%s»)"
		% [h.pack.get_item_count(arrow), 120.0 - left, smith.work.describe()])
	await _wait(12.0)
	check(SettlerTools.asked_by(h) == &"" and h.work.duties.wanting.is_empty() and not h.work.wants().contains(h.tr("SETTLER_NO_ARROWS")),
		"con flechas ya no las pide")
	# Sin nada encima y con arco y flechas en cofres distintos, acaba con todo.
	tools.inventory.add_item(_item(&"flint_spear"), 1)
	var other := _chest(Vector3(-8.0, 0.0, 4.0))
	other.set_job(SettlerTools.TOOL_CHEST, true)
	other.inventory.add_item(arrow, 20)
	var n := _spawn(Vector3(-2.0, 0.05, 4.0), Companion.Mode.SETTLE)
	n.settle_here(_local(n.global_position))
	n.work.duties.set_only(SettlerDuties.make(SettlerWork.Job.HUNT))
	left = 40.0
	while left > 0.0 and not n.bow.can_shoot():
		await _wait(1.0)
		left -= 1.0
	check(n.pack.get_item_count(arrow) == 20 and SettlerTools.has(n, &"knife") and n.pack.get_item_count(_item(&"flint_spear")) == 1,
		"de cero coge lanza, cuchillo, arco y flechas aunque estén en dos cofres (%.0f s)" % (40.0 - left))
	for node: Node in [stock, tools, other, bench]:
		node.queue_free()


## La presa tras un muro, a tiro pero tapada: rodea hasta verla y dispara.
func _check_hunt_cover() -> void:
	_player.global_position = Vector3(0.0, 0.05, 0.0)
	var chest := _chest(Vector3(-6.0, 0.0, 0.0))
	var arrow := _item(&"arrow")
	var wall := _wall(Vector3(8.0, 1.5, 2.0), Vector3(0.4, 3.0, 12.0))
	var c := _spawn(Vector3(0.0, 0.05, 2.0), Companion.Mode.SETTLE)
	c.settle_here(_local(c.global_position))
	c.pack.add_item(_item(&"hunting_bow"), 1)
	c.pack.add_item(_item(&"flint_knife"), 1)
	c.pack.add_item(arrow, 10)
	var deer := (load("res://scenes/animals/Deer.tscn") as PackedScene).instantiate() as NPCController
	_host.add_child(deer)
	deer.set_physics_process(false)
	deer.perception.set_physics_process(false)
	deer.global_position = Vector3(16.0, 0.05, 2.0)
	c.work.duties.set_only(SettlerDuties.make(SettlerWork.Job.HUNT, 0, _local(Vector3(12.0, 0.0, 2.0)), 30.0))
	var left := 30.0
	while left > 0.0 and is_instance_valid(deer) and c.pack.get_item_count(arrow) == 10:
		await _wait(0.5)
		left -= 0.5
	check(c.pack.get_item_count(arrow) < 10, "tapada por un muro, lo rodea y le tira (%.0f s, está en %s)"
		% [30.0 - left, str(c.global_position)])
	if is_instance_valid(deer):
		deer.queue_free()
	wall.queue_free()
	chest.queue_free()


## Un ciervo que ha matado él fuera de su zona, tras dejarlo por escapado, y un lobo muerto al lado: despieza
## los dos, el suyo primero, antes de ir al cofre. El ciervo ajeno de fuera de la zona, no.
func _check_hunt_corpses() -> void:
	_player.global_position = Vector3(0.0, 0.05, 0.0)
	var chest := _chest(Vector3(-6.0, 0.0, 0.0))
	var c := _spawn(Vector3(0.0, 0.05, 2.0), Companion.Mode.SETTLE)
	c.settle_here(_local(c.global_position))
	c.pack.add_item(_item(&"flint_knife"), 1)
	c.work.duties.set_only(SettlerDuties.make(SettlerWork.Job.HUNT, 0, _local(Vector3(0.0, 0.0, 2.0)), 10.0))
	var bodies: Array[NPCController] = []
	for spec: Array in [["Deer", Vector3(24.0, 0.05, 2.0), c], ["Wolf", Vector3(5.0, 0.05, 2.0), _player],
			["Hind", Vector3(0.0, 0.05, 24.0), _player]]:
		var body := (load("res://scenes/animals/%s.tscn" % spec[0]) as PackedScene).instantiate() as NPCController
		_host.add_child(body)
		body.corpse_duration = 600.0
		body.global_position = spec[1]
		body.health_component.take_damage(10000.0, spec[2])
		bodies.append(body)
	var hunt := c.work.task as SettlerHunt
	hunt._skip[bodies[0].get_instance_id()] = SettlerWork._now() + 1000.0
	var order: Array[int] = []
	var left := 100.0
	while left > 0.0 and order.size() < 2:
		# SEEK_EVERY va en tiempo de verdad y la prueba, acelerada.
		hunt._seek_left = 0.0
		await _wait(0.5)
		left -= 0.5
		for i in bodies.size():
			if is_instance_valid(bodies[i]) and bodies[i].butchered and not order.has(i):
				order.append(i)
	check(order == ([0, 1] as Array[int]), "despieza su ciervo de fuera de la zona y luego el lobo (%s, %.0f s, %s)"
		% [str(order), 100.0 - left, c.work.describe()])
	check(hunt._haul.size() > 0 and chest.inventory.get_item_count(_item(HuntingLoot.MEAT)) == 0, "los dos antes de ir al cofre")
	await _wait(15.0)
	check(chest.inventory.get_item_count(_item(HuntingLoot.MEAT)) > 0, "y lo lleva todo al cofre")
	# La presa que acaba de abatir tarda un momento en contar como muerta: no la da por escapada.
	var prey := (load("res://scenes/animals/Hind.tscn") as PackedScene).instantiate() as NPCController
	_host.add_child(prey)
	prey.corpse_duration = 600.0
	prey.global_position = Vector3(6.0, 0.05, 4.0)
	bodies.append(prey)
	hunt._haul.clear()
	hunt._prey = prey
	hunt._phase = SettlerHunt.Phase.CHASE
	prey.health_component.take_damage(10000.0, c)
	hunt.step(0.1)
	check(not prey.is_dead and hunt._phase == SettlerHunt.Phase.CHASE and hunt._skip.get(prey.get_instance_id()) == null,
		"la recién abatida no la da por escapada")
	await _wait(30.0)
	check(is_instance_valid(prey) and prey.butchered, "y la despieza en cuanto cae")
	check(is_instance_valid(bodies[2]) and not bodies[2].butchered, "el ajeno de fuera de su zona no lo toca")
	for body in bodies:
		if is_instance_valid(body):
			body.queue_free()
	chest.queue_free()
