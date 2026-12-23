extends Node3D

## Los objetos del suelo puestos con el martillo sin llevarlos (GroundSite) y la categoría «Objetos» del menú.
##   godot --headless --path . res://tests/building/test_ground_ghosts.tscn

var failures := 0
var planet := {"has_water": false}
var _inventory: Inventory


func _ready() -> void:
	_run.call_deferred()


func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error("FAIL: " + message)
	else:
		print("PASS: ", message)


func _run() -> void:
	_inventory = Inventory.new(40)
	add_child(_inventory)
	await get_tree().process_frame
	_check_all()
	_check_site()
	await _check_boat()
	_check_menu()
	BlueprintSite.clear_all(get_tree())
	GridManager.clear_all()
	await get_tree().process_frame
	print("RESULT: ", "OK" if failures == 0 else "%d FAILED" % failures)
	get_tree().quit(1 if failures > 0 else 0)


func _placed() -> Array:
	return get_tree().get_nodes_in_group(GroundPlaceableTrait.PLACED_GROUP).filter(
		func(n: Node) -> bool: return not n.is_queued_for_deletion())


## Todos los objetos del suelo se ven y se apuntan en fantasma.
func _check_all() -> void:
	var count := 0
	for item in ItemCatalog.placeables():
		if item.get_trait(GroundPlaceableTrait) == null:
			continue
		count += 1
		var site := GroundSite.lay(item, self, null, Transform3D(Basis.IDENTITY, Vector3(count * 10, 0, 0)))
		var center := site.get_center()
		check(site.get_box().size.length() > 0.2 and site.aimed_entry(center + Vector3(0, 6, 0), Vector3.DOWN, 10.0) == 0
			and site.get_missing() == {item.id: 1}, "%s: se ve, se apunta y se pide" % item.id)
		site.take_out(0)
	check(count >= 10 and get_tree().get_nodes_in_group(BlueprintSite.GROUP).is_empty(), "%d objetos del suelo" % count)


func _check_site() -> void:
	var chest := ItemCatalog.get_item(&"wooden_chest")
	var place := Transform3D(Basis(Vector3.UP, 0.7), Vector3(3, 1, 5))
	var site := GroundSite.lay(chest, self, null, place)
	check(not site.can_fill(0, _inventory) and site.work()["problem"] == &"missing" and _placed().is_empty(),
		"sin el cofre no se planta nada")
	var saved: Array = JSON.parse_string(JSON.stringify(BlueprintSite.capture_all(get_tree())))
	BlueprintSite.clear_all(get_tree())
	BlueprintSite.restore_all(get_tree(), saved)
	site = get_tree().get_first_node_in_group(BlueprintSite.GROUP) as GroundSite
	check(site != null and site.item == chest and site.global_transform.is_equal_approx(place), "al cargar vuelve a su sitio")
	_inventory.add_item(chest, 1)
	var result := site.fill(0, _inventory)
	check(result["finished"] and site.has_built() and site.take_deposited().is_empty() and _inventory.get_item_count(chest) == 0,
		"con él en la mochila, un clic lo planta y lo gasta")
	check(_placed().size() == 1 and _placed()[0] is Storage and (_placed()[0] as Node3D).global_transform.is_equal_approx(place),
		"queda un cofre de verdad donde estaba el fantasma")
	_placed()[0].queue_free()
	# Con la E (o un colono): se aporta y se pone sin fabricar nada.
	site = GroundSite.lay(chest, self, null, place)
	_inventory.add_item(chest, 2)
	check(site.deposit(_inventory) == {&"wooden_chest": 1} and site.by_hand() and site.work_problem() == &"", "se aporta uno solo")
	check(site.take_out(0) == {&"wooden_chest": 1}, "borrarlo devuelve lo aportado")
	_inventory.clear()


func _check_boat() -> void:
	var grid := GridManager.create_grid_exact(self, Vector3(0, 40, 0), Basis.IDENTITY, 1.0)
	grid.mesh_materials["wood"] = BlockDatabase.get_material_by_id("wood").surface_material
	grid.place_block(Vector3i.ZERO, BlockDatabase.get_block(0), Basis.IDENTITY, grid.get_grid_world_transform(), "wood")
	var body := (GridManager.convert_to_dynamic(grid.grid_id)[0] as DynamicPlanetGrid)._body
	body.freeze = true
	var local := Transform3D(Basis.IDENTITY, Vector3(0.5, 1, 0.5))
	GroundSite.lay(ItemCatalog.get_item(&"wooden_chest"), self, body, local)
	var saved: Array = JSON.parse_string(JSON.stringify(BlueprintSite.capture_all(get_tree())))
	BlueprintSite.clear_all(get_tree())
	BlueprintSite.restore_all(get_tree(), saved)
	var site := get_tree().get_first_node_in_group(BlueprintSite.GROUP) as GroundSite
	check(site != null and site.get_parent() == body and site.transform.is_equal_approx(local), "en un barco cuelga de él, también al cargar")
	body.global_position += Vector3(10, 0, 0)
	_inventory.add_item(ItemCatalog.get_item(&"wooden_chest"), 1)
	site.fill(0, _inventory)
	var chest := _placed().back() as Node3D
	check(chest != null and chest.get_parent() == body and chest.transform.is_equal_approx(local), "y se planta en su cubierta")
	GridManager.remove_grid_group(GridManager.get_grids_for_planet(self)[0].grid_id)
	await get_tree().physics_frame


func _check_menu() -> void:
	var holder := Node3D.new()
	add_child(holder)
	var building := BuildingSystem.new()
	holder.add_child(building)
	var menu := BuildMenu.new()
	add_child(menu)
	menu.setup(building, _inventory)
	_inventory.clear()
	menu.open()
	menu._set_material(BuildMenu.OBJECTS_CATEGORY)
	var chest := ItemCatalog.get_item(&"wooden_chest")
	var torch := ItemCatalog.get_item(&"torch_placeable_01")
	check(menu._tile_buttons.size() == ItemCatalog.placeables().size() and menu._tile_buttons.has(chest)
		and menu._tile_buttons.has(torch) and not menu._tile_buttons.has(ItemCatalog.get_item(&"wooden_door")),
		"B → Objetos enseña lo que se planta, sin puertas ni velas (%d)" % menu._tile_buttons.size())
	menu._show(chest)
	check(menu._reason.visible and menu._detail_box.visible, "la ficha avisa de que queda en fantasma")
	(menu._tile_buttons[chest] as Button).pressed.emit()
	check(building.is_ground_mode() and building.ground_item == chest and not menu.visible, "elegir el cofre lo deja en el martillo")
	menu.open()
	check(menu._material_id == BuildMenu.OBJECTS_CATEGORY and menu._selected_item() == chest, "B vuelve a los objetos")
	(menu._tile_buttons[torch] as Button).pressed.emit()
	check(not building.is_ground_mode() and building.is_prop_mode() and not building.is_hand_prop() and building.is_object_mode(),
		"la antorcha va en los bloques")
	building.pick_object(chest)
	check(building.is_ground_mode() and not building.is_prop_mode(), "de la antorcha al cofre")
	building.pick_fence(&"fence")
	check(not building.is_ground_mode() and building.is_fence_mode(), "del cofre a la cerca")
	building.pick_object(chest)
	building.pick_block(BlockDatabase.get_block_material_item(0, "wood"))
	check(not building.is_ground_mode() and not building.is_fence_mode() and not building.is_object_mode(), "y a un bloque")
	menu.queue_free()
	holder.queue_free()
