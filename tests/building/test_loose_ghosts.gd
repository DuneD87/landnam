extends Node3D

## Lo suelto por construir (LooseSite): bloques, puertas y velas que se dejan en fantasma sin llevar sus
## materiales, y cómo se construyen, se borran, se guardan y siguen a un barco.
##   godot --headless --path . res://tests/building/test_loose_ghosts.tscn

var failures := 0
## Hace de planeta sin mar para los cuerpos dinámicos (DynamicGridBody).
var planet := {"has_water": false}
var _building: BuildingSystem
var _inventory: Inventory
var _player: Node3D
var _wood: ItemData


func _ready() -> void:
	_run.call_deferred()


func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error("FAIL: " + message)
	else:
		print("PASS: ", message)


func _run() -> void:
	_player = Node3D.new()
	add_child(_player)
	_inventory = Inventory.new(100)
	_player.add_child(_inventory)
	_player.add_child(BuildPreview.new())
	_building = BuildingSystem.new()
	_building.current_planet = self
	_building.max_build_distance = 1000.0
	_player.add_child(_building)
	_building.build_mode = true
	_wood = ItemCatalog.get_item(&"wood_01")
	_building.pick_block(BlockDatabase.get_block_material_item(0, "wood"))
	await get_tree().process_frame
	_check_wall()
	_check_one_by_one()
	_check_mirror()
	_check_hammer()
	_check_impossible()
	_check_save()
	await _check_boat()
	await _check_props()
	_check_cost()
	BlueprintSite.clear_all(get_tree())
	GridManager.clear_all()
	_player.queue_free()
	await get_tree().process_frame
	print("RESULT: ", "OK" if failures == 0 else "%d FAILED" % failures)
	get_tree().quit(1 if failures > 0 else 0)


## Una grid con un bloque de madera en el origen.
func _base(at: Vector3, size_index := 2) -> GridBase:
	_building.select_placeable(null)
	_building.set_cell_size_index(size_index)
	_inventory.clear()
	var grid := GridManager.create_grid_exact(self, at, Basis.IDENTITY, _building.cell_size)
	_put(grid, Vector3i.ZERO)
	return grid


func _put(grid: GridBase, cell: Vector3i) -> void:
	grid.mesh_materials["wood"] = BlockDatabase.get_material_by_id("wood").surface_material
	grid.place_block(cell, BlockDatabase.get_block(0), Basis.IDENTITY,
		Transform3D(grid.get_basis_world(), grid.grid_to_world(cell)), "wood")


func _target(grid: GridBase, cell: Vector3i) -> void:
	_building._target_grid = grid
	_building._cached_grid_for_placement = grid
	_building._hit_grid_for_alignment = null
	_building._target_grid_pos = cell
	_building._target_world_pos = grid.grid_to_world(cell)
	_building._target_basis = grid.get_basis_world()
	_building._has_target = true
	_building._can_place = not grid.has_block(cell)
	_building._can_afford = _building.can_afford_block()


func _lay(grid: GridBase, cell: Vector3i) -> bool:
	_target(grid, cell)
	return _building.try_place_block()


## Apunta a [site] desde [from] hacia [to] (en el espacio de la grid) como el jugador.
func _aim(site: BlueprintSite, from: Vector3, to: Vector3) -> bool:
	return _building.aim_site(site, site.global_transform * from, site.global_basis * (to - from).normalized(), 20.0)


func _entry(site: BlueprintSite, from: Vector3, to: Vector3) -> int:
	return site.aimed_entry(site.global_transform * from, site.global_basis * (to - from).normalized(), 20.0)


func _sites() -> Array:
	return get_tree().get_nodes_in_group(BlueprintSite.GROUP).filter(func(n: Node) -> bool: return not n.is_queued_for_deletion())


func _check_wall() -> void:
	var grid := _base(Vector3(0, 10, 0))
	var placed := [0]
	var count := func() -> void: placed[0] += 1
	_building.site_placed.connect(count)
	check(_building.leaves_ghost(), "sin madera se avisa de que queda en fantasma")
	check(_lay(grid, Vector3i(1, 0, 0)) and grid.get_block_count() == 1, "sin madera se pone el fantasma, no el bloque")
	var site := LooseSite.on(grid)
	check(site != null and site.get_missing() == {&"wood_01": 1}, "y la obra pide su madera")
	# El siguiente, en la cara +X del fantasma.
	check(_aim(site, Vector3(5, 0.5, 0.5), Vector3(1.5, 0.5, 0.5)) and _building.joins_site()
		and _building._target_grid_pos == Vector3i(2, 0, 0) and _building.try_place_block(), "otro sobre la cara del fantasma")
	check(_aim(site, Vector3(1.5, 5, 0.5), Vector3(1.5, 0.5, 0.5)) and _building.try_place_block(), "y otro encima")
	check(_sites().size() == 1 and site.get_missing() == {&"wood_01": 3} and placed[0] == 1,
		"los tres van en una sola obra, que se anuncia una vez")
	check(not _lay(grid, Vector3i(2, 0, 0)), "donde ya hay un fantasma no se pone otro")
	# De otro tamaño de celda, en la misma construcción.
	_building.set_cell_size_index(1)
	check(_aim(site, Vector3(5, 0.25, 0.25), Vector3(2.5, 0.25, 0.25)) and _building.try_place_block(),
		"uno de medio metro sobre uno de un metro")
	check(_sites().size() == 1 and site._grid_ids.size() == 2, "va en la misma obra")
	_building.set_cell_size_index(2)
	_building.site_placed.disconnect(count)
	site.take_down()
	check(LooseSite.on(grid) == null and GridManager.get_grid_group(grid.grid_id).size() == 1,
		"desmontarla borra los fantasmas y las grids que quedaron vacías")
	GridManager.remove_grid_group(grid.grid_id)


func _check_one_by_one() -> void:
	var grid := _base(Vector3(0, 20, 0))
	for x in [1, 2, 3]:
		_lay(grid, Vector3i(x, 0, 0))
	var site := LooseSite.on(grid)
	var entry := _entry(site, Vector3(2.5, 5, 0.5), Vector3(2.5, 0.5, 0.5))
	check(entry >= 0 and site._cells[entry] == Vector3i(2, 0, 0), "el rayo da el fantasma apuntado")
	check(not site.can_fill(entry, _inventory), "sin madera no se construye")
	_inventory.add_item(_wood, 1)
	check(site.can_fill(entry, _inventory) and site.fill(entry, _inventory)["placed"] == 1
		and grid.has_block(Vector3i(2, 0, 0)) and _inventory.get_item_count(_wood) == 0,
		"con ella el clic construye ese y la gasta")
	check(site.get_missing() == {&"wood_01": 2}, "y la obra ya solo pide los otros dos")
	_inventory.add_item(_wood, 2)
	site.deposit(_inventory)
	entry = _entry(site, Vector3(3.5, 5, 0.5), Vector3(3.5, 0.5, 0.5))
	check(site.take_out(entry) == {&"wood_01": 1} and site._keys.size() == 1, "borrar uno devuelve su madera aportada")
	entry = _entry(site, Vector3(1.5, 5, 0.5), Vector3(1.5, 0.5, 0.5))
	check(site.take_out(entry) == {&"wood_01": 1} and LooseSite.on(grid) == null, "y borrar el último quita la obra")
	check(grid.get_block_count() == 2, "lo construido se queda")
	GridManager.remove_grid_group(grid.grid_id)


func _check_mirror() -> void:
	var grid := _base(Vector3(0, 25, 0))
	_building._mirror_active = true
	_building.mirror_grid = grid
	_building.mirror_axis = BuildingSystem.MirrorAxis.X
	_building.mirror_center_world = grid.get_grid_world_transform() * (Vector3.ONE * 0.5)
	_lay(grid, Vector3i(1, 0, 0))
	check(LooseSite.on(grid).get_missing() == {&"wood_01": 2}, "con simetría quedan los dos fantasmas")
	_inventory.add_item(_wood, 1)
	_lay(grid, Vector3i(2, 0, 0))
	check(grid.has_block(Vector3i(2, 0, 0)) and LooseSite.on(grid).get_missing() == {&"wood_01": 3},
		"con madera para uno, el reflejo queda en fantasma")
	_building._mirror_active = false
	_building.mirror_axis = BuildingSystem.MirrorAxis.NONE
	_building.mirror_grid = null
	LooseSite.on(grid).take_down()
	GridManager.remove_grid_group(grid.grid_id)


func _check_hammer() -> void:
	var grid := _base(Vector3(0, 30, 0))
	for y in range(1, 5):
		_lay(grid, Vector3i(0, y, 0))
	var site := LooseSite.on(grid)
	_inventory.add_item(_wood, 3)
	site.deposit(_inventory)
	check(is_equal_approx(site.progress(), 0.75), "la barra enseña lo aportado")
	for hit in 10:
		if site.work()["placed"] == 0:
			break
	check(grid.get_block_count() == 4 and grid.has_block(Vector3i(0, 3, 0)) and not grid.has_block(Vector3i(0, 4, 0)),
		"a martillazos se levantan de abajo arriba mientras haya madera")
	_inventory.add_item(_wood, 1)
	check(site.fill(0, _inventory)["finished"] and site.has_built() and LooseSite.on(grid) == null, "el último la acaba")
	GridManager.remove_grid_group(grid.grid_id)


func _check_impossible() -> void:
	var grid := _base(Vector3(0, 40, 0))
	_lay(grid, Vector3i(1, 0, 0))
	_lay(grid, Vector3i(2, 0, 0))
	var site := LooseSite.on(grid)
	_put(grid, Vector3i(1, 0, 0))
	site._process(1.0)
	check(site.get_missing() == {&"wood_01": 1}, "un bloque puesto a mano encima borra su fantasma")
	_put(grid, Vector3i(2, 0, 0))
	site._process(1.0)
	check(LooseSite.on(grid) == null, "y sin fantasmas no queda obra")
	GridManager.remove_grid_group(grid.grid_id)


func _check_save() -> void:
	var grid := _base(Vector3(0, 50, 0))
	_lay(grid, Vector3i(1, 0, 0))
	_lay(grid, Vector3i(2, 0, 0))
	_inventory.add_item(_wood, 1)
	LooseSite.on(grid).deposit(_inventory)
	var saved: Array = JSON.parse_string(JSON.stringify(BlueprintSite.capture_all(get_tree())))
	BlueprintSite.clear_all(get_tree())
	BlueprintSite.restore_all(get_tree(), saved)
	var site := LooseSite.on(grid)
	check(site != null and site.get_missing() == {&"wood_01": 1} and site.deposited == {&"wood_01": 1},
		"al cargar vuelven los fantasmas con lo aportado")
	_lay(grid, Vector3i(3, 0, 0))
	check(_sites().size() == 1 and site.get_missing() == {&"wood_01": 2}, "y los nuevos se le suman")
	site.take_down()
	GridManager.remove_grid_group(grid.grid_id)


func _check_boat() -> void:
	var grid := _base(Vector3(0, 60, 0))
	_lay(grid, Vector3i(1, 0, 0))
	var site := LooseSite.on(grid)
	# La grid de medio metro solo tiene fantasmas: tiene que irse con el barco.
	_building.set_cell_size_index(1)
	_aim(site, Vector3(5, 0.25, 0.25), Vector3(1.5, 0.25, 0.25))
	_building.try_place_block()
	var dynamic: Array = GridManager.convert_to_dynamic(grid.grid_id)
	var body := (dynamic[0] as DynamicPlanetGrid)._body
	body.freeze = true
	site._process(1.0)
	check(site.get_parent() == body, "al hacerlo barco los fantasmas se cuelgan de su cuerpo")
	body.global_position += Vector3(30, 0, 0)
	var ship: GridBase = dynamic[0]
	check(site.global_transform.is_equal_approx(ship.get_grid_world_transform()), "y lo siguen")
	_inventory.add_item(_wood, 10)
	site.deposit(_inventory)
	var result := {}
	for hit in 10:
		result = site.work()
		if result["finished"] or result["placed"] == 0:
			break
	var group := GridManager.get_grid_group(ship.grid_id)
	var blocks := 0
	for part: GridBase in group:
		check(part is DynamicPlanetGrid, "la grid de %s m es del barco" % part.cell_size)
		blocks += part.get_block_count()
	check(result["finished"] and group.size() == 2 and blocks == 3, "y se construyen sobre él (%d bloques)" % blocks)
	GridManager.remove_grid_group(ship.grid_id)
	await get_tree().physics_frame


func _check_props() -> void:
	# Un marco de tres de alto por uno de ancho, para la puerta.
	var grid := _base(Vector3(0, 70, 0))
	for y in 4:
		for x in [-1, 1]:
			_put(grid, Vector3i(x, y + 1, 0))
	_put(grid, Vector3i(0, 4, 0))
	await get_tree().physics_frame
	await get_tree().physics_frame
	_building.pick_door(DoorDesign.DOOR, {})
	var frame := grid.get_grid_world_transform()
	var from := frame * Vector3(0.2, 2.5, 1.6)
	var to := frame * Vector3(1.4, 2.5, 0.4)
	var aim := func() -> void:
		var hit := get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(from, to))
		_building.process_raycast(hit["collider"], hit["normal"], hit["position"], hit)
	aim.call()
	var cost := _building._prop_price()
	check(_building._can_place and _building.leaves_ghost() and _building.try_place_block()
		and grid.get_all_props().is_empty(), "una puerta sin materiales queda en fantasma")
	var site := LooseSite.on(grid)
	check(site.get_missing() == cost and site._prop_ghosts.size() == 1, "pide lo suyo y se ve (%s)" % cost)
	aim.call()
	check(not _building._can_place, "donde ya hay una por poner no cabe otra")
	var entry := _entry(site, Vector3(0.5, 2.5, 5), Vector3(0.5, 2.5, 0))
	check(entry == 0, "se apunta a su hoja")
	for id: StringName in cost:
		_inventory.add_item(ItemCatalog.get_item(id), cost[id])
	check(site.fill(entry, _inventory)["finished"] and grid.get_all_props().size() == 1, "con lo que cuesta, el clic la cuelga")
	GridManager.remove_grid_group(grid.grid_id)

	# Una vela, y la cubierta que la aguanta se quita.
	grid = _base(Vector3(0, 80, 0))
	site = LooseSite.begin(grid)
	site.add(grid, {}, [GridBlueprint.pack_prop(SailDesign.ITEM, Vector3i.ZERO, Vector3i.UP,
		Transform3D(Basis.IDENTITY, Vector3(0.5, 1, 0.5)), {})])
	check(site._prop_boxes.size() == 1 and _entry(site, Vector3(0.5, 3, 5), Vector3(0.5, 3, 0.5)) == 0, "la vela se apunta entera")
	_put(grid, Vector3i(1, 0, 0))
	grid.remove_block(Vector3i.ZERO)
	site._process(1.0)
	check(LooseSite.on(grid) == null, "sin el bloque que la aguanta se borra")
	GridManager.remove_grid_group(grid.grid_id)


## Un muro grande: poner uno más no puede dar un tirón.
func _check_cost() -> void:
	var grid := _base(Vector3(0, 90, 0))
	var blocks := {}
	for x in range(1, 26):
		for y in 20:
			blocks[Vector3i(x, y, 0)] = {"block_id": 0, "rotation_basis": Basis.IDENTITY, "material_id": "wood"}
	var site := LooseSite.begin(grid)
	site.add(grid, blocks)
	var start := Time.get_ticks_usec()
	for i in 10:
		_lay(grid, Vector3i(i, 0, 1))
	print("poner uno con 500 fantasmas: %.2f ms" % ((Time.get_ticks_usec() - start) / 10000.0))
	start = Time.get_ticks_usec()
	for i in 100:
		_entry(site, Vector3(12.5, 5.5, 8), Vector3(12.5, 5.5, 0))
		site.work_problem([Vector3.ZERO])
		_aim(site, Vector3(12.5, 5.5, 8), Vector3(12.5, 5.5, 0))
	print("apuntar con 500 fantasmas: %.3f ms" % ((Time.get_ticks_usec() - start) / 100000.0))
	site.take_down()
