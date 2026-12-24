extends Node3D

## godot --headless --path . res://tests/world/test_ground_path.tscn
## Caminos a pie (GroundPath, Companion.steer) para salir de una casa de 6×6 m con la puerta en -Z y una
## ventana (pared hasta 1 m, hueco hasta 2 m) en +Z, que es hacia donde queda lo que se busca.
var failures := 0
var checks := 0

const HALF := 3.0
const THICK := 0.3
const DOOR_HALF := 0.5
const WINDOW_HALF := 1.0


func _ready() -> void:
	_run.call_deferred()


func check(ok: bool, message: String) -> void:
	checks += 1
	if ok:
		print("PASS: ", message)
	else:
		failures += 1
		push_error("FAIL: " + message)


func _box(center: Vector3, size: Vector3, basis_world := Basis.IDENTITY) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.collision_layer = PhysicsLayers.WORLD
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	body.transform = Transform3D(basis_world, center)
	add_child(body)
	return body


func _house() -> void:
	_box(Vector3(0, -0.5, 0), Vector3(200, 1, 200))
	# Paredes este y oeste, enteras.
	for side in [-1.0, 1.0]:
		_box(Vector3(side * HALF, 1.5, 0), Vector3(THICK, 3, HALF * 2 + THICK))
	# Norte (+Z): la ventana.
	var piece := HALF - WINDOW_HALF
	for side in [-1.0, 1.0]:
		_box(Vector3(side * (WINDOW_HALF + piece * 0.5), 1.5, HALF), Vector3(piece, 3, THICK))
	_box(Vector3(0, 0.5, HALF), Vector3(WINDOW_HALF * 2, 1, THICK))
	_box(Vector3(0, 2.5, HALF), Vector3(WINDOW_HALF * 2, 1, THICK))
	# Sur (-Z): la puerta, un hueco entero.
	piece = HALF - DOOR_HALF
	for side in [-1.0, 1.0]:
		_box(Vector3(side * (DOOR_HALF + piece * 0.5), 1.5, -HALF), Vector3(piece, 3, THICK))
	_box(Vector3(0, 2.6, -HALF), Vector3(DOOR_HALF * 2, 0.8, THICK))
	# Tejado.
	_box(Vector3(0, 3.1, 0), Vector3(HALF * 2 + THICK, 0.2, HALF * 2 + THICK))


## Si el camino cruza la pared norte (z = HALF) por dentro de la casa: por la ventana.
func _through_window(path: PackedVector3Array) -> bool:
	for i in path.size() - 1:
		var a := path[i]
		var b := path[i + 1]
		if (a.z - HALF) * (b.z - HALF) < 0.0:
			var t := (HALF - a.z) / (b.z - a.z)
			if absf(lerpf(a.x, b.x, t)) < HALF + THICK:
				return true
	return false


func _run() -> void:
	_house()
	var walker := CharacterBody3D.new()
	add_child(walker)
	walker.position = Vector3(0, 0.05, 0)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var start := Vector3(0, 0.05, 0)

	# Lejos (más que MAX_RANGE): antes no había camino y se quedaba empujando la ventana.
	var started := Time.get_ticks_usec()
	var far := GroundPath.find(walker, start, Vector3(0, 0, 60), Vector3.UP, 1.0)
	print("Ruta larga: %d nodos, %d µs" % [GroundPath.last_stats.expanded, Time.get_ticks_usec() - started])
	check(not far.is_empty(), "hacia algo lejano hay camino (parcial)")
	check(GroundPath.last_stats.get("partial", false), "y es parcial")
	check(GroundPath.last_stats.expanded < GroundPath.MAX_NODES / 2, "sale sin agotar la búsqueda")
	check(not _through_window(far), "no sale por la ventana")
	var out_door := false
	for p in far:
		if p.z < -HALF:
			out_door = true
	check(out_door, "sale por la puerta")
	check(far.size() > 0 and far[far.size() - 1].z > HALF + 1.0, "y acaba fuera, del lado de lo que busca")

	# Cerca (dentro de MAX_RANGE): el camino entero, también por la puerta.
	started = Time.get_ticks_usec()
	var near := GroundPath.find(walker, start, Vector3(0, 0, 10), Vector3.UP, 1.0)
	print("Ruta corta: %d nodos, %d µs" % [GroundPath.last_stats.expanded, Time.get_ticks_usec() - started])
	check(not near.is_empty() and not GroundPath.last_stats.get("partial", true), "hacia algo cerca hay camino entero")
	check(not _through_window(near), "tampoco por la ventana")
	check(near.size() > 0 and Vector2(near[near.size() - 1].x, near[near.size() - 1].z).distance_to(Vector2(0, 10)) <= 1.0 + GroundPath.CELL,
		"y llega")

	# Salida directa hacia el lado de la puerta.
	var shut := GroundPath.find(walker, Vector3(0, 0.05, 0), Vector3(0, 0, -60), Vector3.UP, 1.0)
	check(not shut.is_empty(), "hacia el lado de la puerta, por la puerta")

	# Companion: ve la ventana delante (y no la ladera ni el aire libre).
	var terrain := Node3D.new()
	add_child(terrain)
	terrain.position = Vector3(0.0, -10000.0, 0.0)
	var player := Node3D.new()
	add_child(player)
	var who := {"id": "path_test", "name": "Colono", "sex": &"male", "look": 102}
	var c := Companion.new()
	c.setup(who, 0, "Prueba", null, Villager.build_model(who, []), terrain, player, Vector3(0, 0.05, 2.0))
	add_child(c)
	c.set_physics_process(false)
	c.global_position = Vector3(0, 0.05, 2.0)
	c.up_direction = Vector3.UP
	await get_tree().physics_frame
	check(c._blocked_ahead(Vector3(0, 0, 60), 58.0, Vector3.UP), "el colono ve la ventana delante")
	check(not c._blocked_ahead(Vector3(0, 0, -60), 62.0, Vector3.UP), "y hacia la puerta, nada")

	await _check_access(c)
	await _check_roads(c)
	await _check_warehouse(c)
	await _check_wall(c)
	print("GROUND PATH: %d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures else 0)


func _check_access(c: Companion) -> void:
	var grid := GridManager.create_grid_exact(self, Vector3.ZERO, Basis.IDENTITY, 1.0)
	var foot := Vector3(0, 0, -HALF)
	grid.place_prop(Vector3i.ZERO, Vector3i.UP, &"wooden_door", Transform3D(Basis.IDENTITY, foot))
	var door := get_tree().get_first_node_in_group(WoodenDoor.GROUP) as WoodenDoor
	var chest := (load("res://scenes/world/wooden_chest.tscn") as PackedScene).instantiate() as Storage
	add_child(chest)
	chest.position = Vector3(0.23, 0, HALF - 0.6)
	var outside := Vector3(0.41, 0.05, HALF + 0.55)
	c.global_position = outside
	c.mode = Companion.Mode.SETTLE
	c.base = c._terrain.to_local(outside)
	var task := SettlerTask.new(c.work)
	var reach := SettlerWork.DEPOSIT_REACH
	await get_tree().physics_frame
	check(not GroundPath.accessible(c, outside, chest.position, Vector3.UP, chest), "la pared impide usar el cofre cercano")
	check(not GroundPath.accessible(c, chest.position + Vector3.UP * 3, chest.position, Vector3.UP, chest),
		"tampoco lo alcanza desde otra planta")
	check(not GroundPath.accessible(c, foot + Vector3.BACK, foot - Vector3.BACK * 0.5, Vector3.UP, chest),
		"una hoja cerrada impide la entrega")
	c.position = foot + Vector3(-0.75, 0.05, -0.65)
	c.doors.open(foot + Vector3(0.75, 0.05, -0.65))
	check(door.open_side == 0, "pasar por la calle junto a la puerta no la abre")
	c.position = outside
	for x in [-2.27, 1.76]:
		var oblique := Vector3(x, 0.05, -HALF - 1.0)
		var entry := GroundPath.find(c, oblique, chest.position, Vector3.UP, reach * 0.8, chest)
		check(not entry.is_empty() and not GroundPath.last_stats.partial, "entra por la puerta desde x=%.2f" % x)
	var route := GroundPath.find(c, outside, chest.position, Vector3.UP, reach * 0.8, chest)
	print("Ruta al cofre: ", route, " (", GroundPath.last_stats.expanded, " nodos)")
	check(not route.is_empty() and not GroundPath.last_stats.partial, "encuentra la puerta de la fachada opuesta")
	var stone := ItemCatalog.get_item(&"stone_01")
	c.pack.add_item(stone, 1)
	c.work._chest = chest
	var opened := false
	var crossed := false
	Engine.time_scale = 4.0
	var dt := Engine.time_scale / Engine.physics_ticks_per_second
	for i in ceili(24.0 / dt):
		var step := c.work._depositing(dt)
		if chest.inventory.get_item_count(stone) > 0:
			break
		opened = opened or door.open_side != 0
		crossed = crossed or c.global_position.z < -HALF
		c._move(step[0], step[1], Vector3.UP, dt)
		await get_tree().physics_frame
	check(opened and crossed, "rodea la casa y abre la puerta para entrar")
	check(chest.inventory.get_item_count(stone) == 1 and c.position.z < HALF,
		"deja la piedra desde dentro (%s)" % c.position)
	var other := CompanionBody.new()
	other._terrain = c._terrain
	other.add_to_group(Companion.GROUP)
	add_child(other)
	other.position = foot
	c.doors.close()
	check(door.open_side != 0, "espera si otro está cruzando el umbral")
	other.position = outside
	c.doors.close()
	check(door.open_side == 0, "al alejarse cierra la puerta")
	# Encerrado, el constructor no recoge a distancia al agotar el tiempo.
	_box(foot, Vector3(1.2, 2.2, THICK))
	c.position = Vector3(0, 0.05, 2.3)
	chest.position = outside
	c.velocity = Vector3.ZERO
	c._path_dest = Vector3.INF
	await get_tree().physics_frame
	var builder := SettlerBuild.new(c.work)
	builder._chest = chest
	builder._phase = SettlerBuild.Phase.FETCH
	var waiting := builder._fetching(dt)
	check(waiting[0] == Vector3.ZERO and c._path.is_empty(), "si no hay salida deja de empujar la pared")
	# El mismo paso ya se usó para buscar desde la casa cerrada.
	other.position = c.position
	var delayed := other.steer(chest.position, reach * 0.8, dt, false, chest)
	check(delayed == Vector3.ZERO and other._path_tries == 0, "el segundo colono espera sin gastar un intento")
	await get_tree().physics_frame
	other.steer(chest.position, reach * 0.8, dt, false, chest)
	check(other._path_tries == 1, "el segundo busca camino en el siguiente paso de física")
	other.queue_free()
	c.work._stuck_left = 0.0
	builder._fetching(dt)
	check(builder._phase == SettlerBuild.Phase.SEEK and chest.inventory.get_item_count(stone) == 1,
		"al rendirse deja el material en el cofre")
	var spare := Storage.new()
	spare.item_id = &"wooden_chest"
	add_child(spare)
	check(not task.chests().has(chest) and c.work._find_chest(stone) == spare,
		"descarta temporalmente el cofre inaccesible y elige otro")
	check(task.walk(spare.position, reach, dt, spare) == SettlerTask.Walk.GOING, "va al cofre alternativo")
	c.position = Vector3(0, 0.05, 1.0)
	check(task.walk(spare.position, reach, dt, spare) == SettlerTask.Walk.THERE, "llega al cofre alternativo")
	GridManager.remove_grid(grid.grid_id)
	Engine.time_scale = 1.0


func _check_roads(c: Companion) -> void:
	_box(Vector3(24, 1.5, 0), Vector3(4, 3, 0.4))
	await get_tree().physics_frame
	var start := Vector3(24, 0.05, -6)
	var end := Vector3(24, 0, 6)
	var target := Node3D.new()
	add_child(target)
	target.position = end
	for side in [-1, 1]:
		var axis := Vector3(24 + side * 2.5, 0, 0)
		SettlementStreets.set_roads([[axis - Vector3.BACK * 5, axis + Vector3.BACK * 5, 1.2, 1.0],
			[Vector3(24 - side * 2.5, 0, -5), Vector3(24 - side * 2.5, 0, 5), 1.2, 0.5]])
		var path := GroundPath.find(c, start, end, Vector3.UP, 1.0, target)
		var used := false
		for point in path:
			if (point.x - start.x) * side >= 2.0:
				used = true
		check(used and not GroundPath.last_stats.partial, "rodea el muro por la calzada terminada (%d)" % side)
	SettlementStreets.set_roads([])


## Almacén de doce metros con paredes de un bloque y la puerta a ras de la cara exterior.
func _check_warehouse(c: Companion) -> void:
	var center := Vector3(-42, 0, 0)
	var frame := Transform3D(Basis(Vector3.UP, 0.53), center)
	var grid := GridManager.create_grid_exact(self, center, frame.basis, 1.0)
	var foot := Vector3(0, 0, -6.45)
	grid.place_prop(Vector3i.ZERO, Vector3i.UP, &"wooden_door", Transform3D(Basis.IDENTITY, foot))
	for side in [-1, 1]:
		_box(frame * Vector3(side * 6, 1.5, 0), Vector3(1, 3, 13), frame.basis)
		_box(frame * Vector3(side * 3, 1.5, -6), Vector3(5, 3, 1), frame.basis)
	_box(frame * Vector3(0, 1.5, 6), Vector3(11, 3, 1), frame.basis)
	var chest := (load("res://scenes/world/wooden_chest.tscn") as PackedScene).instantiate() as Storage
	add_child(chest)
	chest.transform = frame * Transform3D(Basis.IDENTITY, Vector3(0, 0, 5))
	c.position = frame * Vector3(0.35, 0.05, 6.85)
	c.velocity = Vector3.ZERO
	var hammer := ItemCatalog.get_item(&"stone_hammer_01")
	chest.inventory.add_item(hammer, 1)
	var errand := SettlerErrand.to_chest(c.work, chest, [&"hammer"], [])
	c.work.duties.errand = errand
	Engine.time_scale = 4.0
	var dt := Engine.time_scale / Engine.physics_ticks_per_second
	await get_tree().physics_frame
	var crossed := false
	for i in ceili(32.0 / dt):
		var step := errand.step(dt)
		if c.work.duties.errand == null:
			break
		crossed = crossed or (frame.affine_inverse() * c.position).z < -6.5
		c._move(step[0], step[1], Vector3.UP, dt)
		await get_tree().physics_frame
	check(crossed and c.pack.get_item_count(hammer) == 1 and chest.inventory.get_item_count(hammer) == 0,
		"entra en el almacén girado de 12 m y recoge el martillo (%s, %d nodos)" %
		[frame.affine_inverse() * c.position, GroundPath.last_stats.expanded])
	GridManager.remove_grid(grid.grid_id)
	Engine.time_scale = 1.0


## Desde dentro hasta el recurso de fuera, aunque el portón quede fuera del radio de
## GroundPath, y de vuelta al cofre. El paso lleva las dos hojas reales de WallDesign.
func _check_wall(c: Companion) -> void:
	var wall := Wall.new()
	wall.design = WallDesign.DEFAULT.duplicate()
	wall.closed = true
	for p in [Vector3(-50, 0, 40), Vector3(50, 0, 40), Vector3(50, 0, 80), Vector3(-50, 0, 80)]:
		wall.vertices.append(c._terrain.to_local(p))
	var layout := WallDesign.gate_blueprint(wall.design)
	var grid := GridBlueprint.instantiate(layout, self, Vector3(29, -0.85, 37.5), Basis.IDENTITY, true)[0] as GridBase
	wall.parts.append({"grid": grid.grid_id, "kind": "gate", "side": 0})
	add_child(wall)
	# Hueco de 4 m centrado en x=35. El resto del recinto no tiene salida.
	_box(Vector3(-10.5, 3, 40), Vector3(79, 6, 3))
	_box(Vector3(45.5, 3, 40), Vector3(9, 6, 3))
	_box(Vector3(-33.25, 3, 80), Vector3(33.5, 6, 3))
	_box(Vector3(17.25, 3, 80), Vector3(65.5, 6, 3))
	var plug := _box(Vector3(-16, 3, 80), Vector3(1, 6, 3))
	for side in [-1, 1]:
		_box(Vector3(side * 50, 3, 60), Vector3(3, 6, 40))
	var chest := Storage.new()
	chest.item_id = &"wooden_chest"
	add_child(chest)
	chest.position = Vector3(-12, 0, 47)
	chest.set_job(&"fell", true)
	chest.set_job(&"mine", true)
	var wood := ItemCatalog.get_item(&"wood_01")
	var stone := ItemCatalog.get_item(&"stone_01")
	c.position = Vector3(-12, 0.05, 44)
	c.base = c._terrain.to_local(c.position)
	c.velocity = Vector3.ZERO
	c.pack.add_item(ItemCatalog.get_item(&"stone_axe_01"), 1)
	c.pack.add_item(ItemCatalog.get_item(&"stone_pickaxe_01"), 1)
	var log := TreeLog.new()
	add_child(log)
	log.setup(Transform3D(Basis.IDENTITY, Vector3(-12, 0.5, 32)), 0.2, 1.5, null, wood, 3,
		Vector3.UP, Vector3.ZERO, [])
	var rock := RockFragment.new()
	add_child(rock)
	rock.setup(BoxMesh.new(), Transform3D(Basis.IDENTITY, Vector3(-12, 0.5, 87)), stone, 2, 0.1,
		Vector3.UP, Vector3.RIGHT, [], 0.0)
	Engine.time_scale = 4.0
	var dt := Engine.time_scale / Engine.physics_ticks_per_second
	for i in ceili(1.0 / dt):
		await get_tree().physics_frame
	var started := Time.get_ticks_usec()
	var path := CompanionTrips.WallRoute.new().find(c._terrain, c._terrain.to_local(c.position), c._terrain.to_local(log.position))
	print("Ruta de muralla: %d puntos, %d µs" % [path.size(), Time.get_ticks_usec() - started])
	check(path.size() == 2, "planifica el cruce aunque el portón quede a más de 35 m")
	# Las murallas guardadas antes de poder editarlas tienen explanadas y carecen de trazado.
	wall.pad_roads = ["", "pad1", "pad2", ""]
	var around := CompanionTrips.WallRoute.new().find(c._terrain, c.base, c._terrain.to_local(rock.position))
	check(around.size() >= 4 and c._terrain.to_global(around[2]).x > 50.0 + WallDesign.tower_reach(wall.design),
		"deja sitio para las torres de un guardado antiguo al rodear el recinto")
	wall.pad_roads.clear()
	chest.set_job(&"hunt", true)
	await _check_hunter(c, dt)
	c.work.assign(SettlerWork.Job.FELL)
	await _work_until(c, dt, c.pack, wood, 3)
	check(c.pack.get_item_count(wood) == 3 and c.position.z < 37.5 and not is_instance_valid(log),
		"el leñador sale por el portón a 47 m y parte el tronco (%s)" % c.position)
	await _work_until(c, dt, chest.inventory, wood, 3)
	check(chest.inventory.get_item_count(wood) == 3 and c.position.z > 42.5,
		"vuelve por el portón y deposita la madera dentro (%s)" % c.position)
	c.work.assign(SettlerWork.Job.MINE)
	await _work_until(c, dt, c.pack, stone, 2)
	check(c.pack.get_item_count(stone) == 2 and c.position.z > 81.5 and not is_instance_valid(rock),
		"el cantero rodea la muralla por fuera y pica la roca de la cara opuesta (%s)" % c.position)
	# Al añadir un postigo al otro lado, el siguiente viaje puede acortarse.
	plug.queue_free()
	var postern := GridManager.create_grid_exact(self, Vector3(-15.5, -0.85, 81.5), Basis(Vector3.UP, PI), 1.0)
	GridBlueprint.place_prop(postern, WallDesign._postern_leaf(0, 0))
	wall.parts.append({"grid": postern.grid_id, "kind": "run", "side": 2})
	wall._register()
	_box(Vector3(-16, 0.075, 80), Vector3(1, 0.15, 3))
	_box(Vector3(-16, 4.15, 80), Vector3(1, 4, 3))
	await get_tree().physics_frame
	await _work_until(c, dt, chest.inventory, stone, 2)
	check(chest.inventory.get_item_count(stone) == 2 and c.trips.route.size() == 2
			and c._terrain.to_global(c.trips.route[0]).z > 80.0,
		"vuelve por el postigo de un metro más cercano y guarda las piedras (%s)" % c.position)
	# El colono planifica el viaje por el postigo. Si lo tapiamos cuando ya ha
	# salido del cofre, tiene que volver al portón sin descartar el recurso.
	var another := TreeLog.new()
	add_child(another)
	another.setup(Transform3D(Basis.IDENTITY, Vector3(-12, 0.5, 88)), 0.2, 1.5, null, wood, 2,
		Vector3.UP, Vector3.ZERO, [])
	for i in ceili(1.0 / dt):
		await get_tree().physics_frame
	c.work.assign(SettlerWork.Job.FELL)
	c.work.step(dt)
	c.work.step(dt)
	check(c.trips.route.size() == 2 and c._terrain.to_global(c.trips.route[1]).z > 80.0,
		"el siguiente viaje empieza hacia el postigo")
	_box(Vector3(-16, 1.1, 80), Vector3(1, 2, 0.5))
	await get_tree().physics_frame
	await _work_until(c, dt, c.pack, wood, 2)
	check(c.pack.get_item_count(wood) == 2 and c.trips.retried and c.position.z > 81.5,
		"al tapiar el postigo cambia al portón y recoge la leña (%s)" % c.position)
	c.work.clear()
	# El otro extremo del portón también tiene que quedar libre antes de cerrar.
	var leaf := get_tree().get_first_node_in_group(WoodenDoor.GROUP) as WoodenDoor
	var passer := CompanionBody.new()
	add_child(passer)
	passer.add_to_group(Companion.GROUP)
	passer.position = Vector3(35 - leaf.hinge * 1.5, 0.15, 39.5)
	leaf.toggle(c.position)
	c.doors.opened.append(leaf)
	c.doors.close()
	check(leaf.paired and leaf.open_side != 0, "respeta al colono que cruza por la otra hoja")
	passer.position = chest.position
	c.doors.close()
	check(leaf.open_side == 0, "cierra las dos hojas cuando el paso queda libre")
	passer.queue_free()
	_box(Vector3(35, 2, 40), Vector3(4, 4, 1))
	await get_tree().physics_frame
	path = CompanionTrips.WallRoute.new().find(c._terrain, c._terrain.to_local(c.position), c.base)
	check(path.is_empty(), "si se tapian ambos pasos no inventa una salida")
	Engine.time_scale = 1.0
	GridManager.remove_grid(postern.grid_id)
	GridManager.remove_grid(grid.grid_id)
	wall.queue_free()


## En el muro que da al coto, aún sin animales cargados. A mitad del viaje
## aparece una presa fuera y la persecución debe seguir pasando por el portón.
func _check_hunter(c: Companion, dt: float) -> void:
	var start := c.position
	c.position = Vector3(-12, 0.05, 41.85)
	var zone := Vector3(-12, 0, -78)
	c.work.assign(SettlerWork.Job.HUNT, c._terrain.to_local(zone), 60.0)
	c.work.step(dt)
	var step := c.work.step(dt)
	check(c.trips.route.size() == 2 and (step[0] as Vector3).x > 0.9,
		"sin presas, el cazador se aparta del muro hacia el portón a 47 m")
	var deer := (load("res://scenes/animals/Deer.tscn") as PackedScene).instantiate() as NPCController
	deer.position = Vector3(-12, 0.05, -30)
	add_child(deer)
	deer.process_mode = Node.PROCESS_MODE_DISABLED
	var hunt := c.work.task as SettlerHunt
	hunt._seek_left = 0.0
	c.work.step(dt)
	check(c.fight.target == deer, "localiza una presa al otro lado de la muralla")
	for i in ceili(40.0 / dt):
		if c.fight.target != deer or c.position.z < 35.0:
			break
		deer.position.x += 0.01
		step = c.fight.step(Vector3.UP, dt)
		_walk_step(c, step, dt)
		await get_tree().physics_frame
	check(c.position.z < 35.0 and c.trips.next == 2, "sigue a la presa móvil por el portón (%s)" % c.position)
	c.position = start
	c.velocity = Vector3.ZERO
	c.doors.close()
	# Si la presa cae antes de que él salga, el destino de trabajo es ahora su cuerpo.
	deer.is_dead = true
	c.fight.target = null
	c.work.step(dt)
	step = c.work.step(dt)
	check(c.trips.next == 0 and c.trips.route.size() == 2 and (step[0] as Vector3).x > 0.9,
		"también sale por el portón para recoger la pieza")
	c.work.clear()
	deer.queue_free()
	await get_tree().physics_frame


func _walk_step(c: Companion, step: Array, dt: float) -> void:
	var heading: Vector3 = step[0]
	var speed: float = step[1] if heading != Vector3.ZERO else 0.0
	c._move(heading, speed, Vector3.UP, dt)
	if speed > 0.0:
		c._face(heading, dt)
		c._unstick(heading, speed, 0.0, dt)
	c._pose(Vector3.UP)
	c.doors.close()


## Deja que el oficio escoja, recoja y entregue el material. Solo sustituye el reloj y
## el jugador de la partida. Se mueve con la cápsula y las colisiones del compañero.
func _work_until(c: Companion, dt: float, bag: Inventory, data: ItemData, amount: int) -> void:
	for i in ceili(150.0 / dt):
		if bag.get_item_count(data) >= amount:
			return
		_walk_step(c, c.work.step(dt), dt)
		await get_tree().physics_frame
