class_name PlayerSaveData
extends RefCounted

## El jugador en la partida guardada: qué se guarda de él y en qué orden se le devuelve.

var _player: PlayerController


func _init(player: PlayerController) -> void:
	_player = player


## Se termina el movimiento del cursor antes de que cualquier entidad capture su contenido.
func prepare_save() -> void:
	if _player.fishing != null:
		_player.fishing.cancel()
	if _player.inventory_ui != null:
		_player.inventory_ui._cancel_floating_item()


## Antes de cargar: nada a medias.
func prepare_restore() -> void:
	if _player.fishing != null:
		_player.fishing.cancel()
	if _player.inventory_ui != null:
		_player.inventory_ui.close()


## Lo del jugador, tal y como va a la partida.
func capture() -> Dictionary:
	if _player.fishing != null:
		_player.fishing.cancel()
	var inventory_data := _player.inventory.get_save_data()

	var equipment_data: Dictionary = {}
	for slot_type in _player.character_window.equipment_slots:
		var eq_slot: EquipmentSlot = _player.character_window.equipment_slots[slot_type]
		if eq_slot.has_item() and eq_slot.equipped_item.data != null:
			equipment_data[str(int(slot_type))] = str(eq_slot.equipped_item.data.id)

	var fo := _player.get_tree().get_first_node_in_group("floating_origin_manager") as FloatingOrigin
	# A caballo se guarda de pie junto a él: al cargar no está montado.
	var saved_xf := _player.riding.save_transform() if _player.riding != null and _player.riding.is_active() else _player.global_transform
	var save_pos: Vector3 = fo.to_canonical(saved_xf.origin) if fo != null else saved_xf.origin
	var save_basis := saved_xf.basis
	var view := _player.camera_controller.save_view()
	if _player.free_flight_enabled:
		view["flight"] = _player.free_flight_controller.save_view(_player.camera)
	return {
		"position": {
			"x": save_pos.x,
			"y": save_pos.y,
			"z": save_pos.z
		},
		"basis": {
			"xx": save_basis.x.x, "xy": save_basis.x.y, "xz": save_basis.x.z,
			"yx": save_basis.y.x, "yy": save_basis.y.y, "yz": save_basis.y.z,
			"zx": save_basis.z.x, "zy": save_basis.z.y, "zz": save_basis.z.z,
		},
		"camera": view,
		"inventory": inventory_data,
		"inventory_base_slots": _player.character_window.inventory_capacity.base_slots,
		"equipment": equipment_data,
		"loadout": _player.loadout.save_data(),
		"game_state": {
			"free_flight": _player.free_flight_enabled,
			"input_enabled": _player.input_enabled,
			"current_water_time": _player.water.time,
		},
		"hotbar": _player.hotbar.get_save_data(),
		"hotbar_selected": _player.hotbar.selected_index,
		"character": GameManager.character.to_dict() if GameManager.character else {},
		"severed": _player.combat.body_damage.save_data() if _player.combat != null and _player.combat.body_damage != null else [],
		"status": _player.combat.status.save_data() if _player.combat != null and _player.combat.status != null else [],
		"needs": _player.needs.save_data() if _player.needs != null else {},
		"vitals": {
			"health": _player.health_component.health,
			"stamina": _player.combat.stamina.stamina if _player.combat != null and _player.combat.stamina != null else -1.0,
		},
		"progression": _player.progression.save_data() if _player.progression != null else {},
		"respawn": _player.combat.respawn.get_data() if _player.combat != null else {},
		"map_markers": _player.world_map_ui.markers.save_data(),
	}


## Deja al jugador como estaba al guardar. El orden importa: el cuerpo antes que su ropa, y
## la vida al final, cuando ya se sabe cuánta es la máxima.
func restore(save: Dictionary) -> void:
	_player.world_map_ui.restore_markers(save.get("map_markers", []))
	if _player.resting != null:
		_player.resting.close(false)
	if _player.riding != null:
		_player.riding.release()
	_player.input_enabled = false
	var canonical := Vector3(save.position.x, save.position.y, save.position.z)
	var fo := _player.get_tree().get_first_node_in_group("floating_origin_manager") as FloatingOrigin
	_player.global_position = fo.from_canonical(canonical) if fo != null else canonical
	var b = save.basis
	_player.global_basis = Basis(
		Vector3(b.xx, b.xy, b.xz),
		Vector3(b.yx, b.yy, b.yz),
		Vector3(b.zx, b.zy, b.zz),
	)

	_player.platform.leave()

	var character_data: Variant = save.get("character")
	if character_data is Dictionary and not character_data.is_empty():
		GameManager.character = CharacterData.from_dict(character_data)
		_player.appearance_rig.apply(GameManager.character.appearance)

	_player.climb.cancel()
	_player.free_flight_enabled = save.game_state.free_flight and save.camera.has("flight")
	_player.input_enabled = save.game_state.input_enabled
	_player.water.time = save.game_state.get("current_water_time", 0.0)

	_player.equipment.clear_visuals()

	if not _player.inventory.restore_save_data(save.inventory):
		push_error("SaveSystem: no se pudo restaurar el inventario del jugador")

	for slot_type in _player.character_window.equipment_slots:
		var eq_slot: EquipmentSlot = _player.character_window.equipment_slots[slot_type]
		if eq_slot.has_item():
			eq_slot.clear()

	_restore_equipment(save.equipment)
	# Mientras se ajusta la ropa no se ve el cuerpo sin ella.
	_player.appearance_rig.veil_until_dressed()
	var capacity := _player.character_window.inventory_capacity
	capacity.base_slots = maxi(1, int(save.get("inventory_base_slots", capacity.configured_base_slots)))
	if not capacity.sync():
		push_error("SaveSystem: el contenido no cabe en la capacidad del equipo restaurado")
	if save.has("hotbar"):
		_player.hotbar.restore_save_data(save.hotbar)
	if save.has("hotbar_selected"):
		_player.hotbar.restore_selection(int(save.hotbar_selected))
	_player.loadout.restore(save.get("loadout", {}))
	# Restaurar la barra no mueve objetos: solo hay que recuperar el modo del colocable elegido.
	var selected := _player.hotbar.get_selected_data()
	_player.building_system.select_placeable(selected if selected != null and selected.placeable else null)
	# El equipo se ha restaurado sin pasar por equipment_changed.
	_player.equipment.sync_hotbar()
	_player.equipment.sync_armor()
	_player.equipment.sync_build_mode()
	# El muñeco de la pantalla de equipo se viste ya, mientras se carga, y no al abrirla.
	_player.character_window.refresh()
	# Antes de on_restored: la vida y el aguante máximos son los de los atributos.
	if _player.progression != null:
		_player.progression.load_data(save.get("progression", {}))
	_player.combat.on_restored()
	_player.combat.respawn.restore_data(save.get("respawn", {}))
	# Después de on_restored, que deja el cuerpo entero: los miembros perdidos siguen perdidos.
	if save.has("severed") and _player.combat.body_damage != null:
		_player.combat.body_damage.load_data(save.severed)
	# Igual con los estados (pierna rota…): siguen con el tiempo que les quedaba al guardar.
	if save.has("status") and _player.combat.status != null:
		_player.combat.status.load_data(save.status)
	# on_restored las ha llenado; las de la partida, si las guardó.
	if _player.needs != null:
		_player.needs.load_data(save.get("needs", {}))
	_restore_vitals(save.get("vitals", {}))
	_player.inventory.inventory_changed.emit()
	_player._activate_player(_player.free_flight_enabled)
	_player.camera_controller.restore_view(save.camera, _player.up_direction)
	if _player.free_flight_enabled:
		_player.free_flight_controller.restore_view(save.camera.flight, _player.camera)


## Lo que llevaba puesto y en las manos, sin pasar por equipment_changed.
func _restore_equipment(equipment: Dictionary) -> void:
	for slot_key_str in equipment:
		var slot_type: ItemData.ArmorSlot = int(slot_key_str) as ItemData.ArmorSlot
		var item_id: String = equipment[slot_key_str]
		var item_data: ItemData = ItemCatalog.get_item(StringName(item_id))
		# Antes las armas ocupaban el hueco de la herramienta/mano. Conserva esa unidad.
		if item_data != null and item_data.category == ItemData.Category.WEAPON and slot_type == ItemData.ArmorSlot.RIGHT_HAND:
			slot_type = ItemData.ArmorSlot.PRIMARY
		if item_data and _player.character_window.equipment_slots.has(slot_type):
			var eq_slot: EquipmentSlot = _player.character_window.equipment_slots[slot_type]
			var inv_item := InventoryItem.new(item_data, 1)
			eq_slot.set_item(inv_item)
			_player.equipment.equip_item(true, slot_type, load(item_data.scene_path), item_data, item_data.category)


## La vida y el aguante de la partida (on_restored los ha llenado). Las partidas sin ellos, o con
## la vida a 0, se quedan llenas: se carga vivo.
func _restore_vitals(vitals: Dictionary) -> void:
	var health := float(vitals.get("health", -1.0))
	if health > 0.0:
		_player.health_component.health = minf(health, _player.health_component.max_health)
		_player.health_component.health_changed.emit(_player.health_component.health, _player.health_component.max_health)
	var stamina_value := float(vitals.get("stamina", -1.0))
	if stamina_value >= 0.0 and _player.combat != null and _player.combat.stamina != null:
		_player.combat.stamina.stamina = minf(stamina_value, _player.combat.stamina.max_stamina)
		_player.combat.stamina.changed.emit(_player.combat.stamina.stamina, _player.combat.stamina.max_stamina)


## Con todo lo demás ya cargado: el planeta en el que está, su mar y su gravedad.
func post_restore() -> void:
	if _player.planets and _player.planets.get_child_count() > 0:
		_player.update_nearest_planet()
		_player.building_system.current_planet = _player.planet
		_player.water.follow_planet(_player.planet)

	if _player.input_enabled:
		_player.visible = true
		_player.collision_shape.disabled = _player.free_flight_enabled

	if _player.planet:
		_player.gravity_direction = _player.planet.get_gravity_direction(_player.global_position)
		_player.up_direction = -_player.gravity_direction

	_player.water.reset_pitch()
	_player.locomotion.reset()
