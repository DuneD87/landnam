class_name PlayerEquipment
extends RefCounted

## Lo que el jugador viste y empuña: monta y quita las escenas al cambiar el equipo, equipa desde la barra
## rápida y pone al día lo que depende de ello (la barra, la armadura del cuerpo y el modo construir).

## Los huecos de la ropa que se cuelga del esqueleto.
const CLOTHES := [ItemData.ArmorSlot.LEGS, ItemData.ArmorSlot.CHEST, ItemData.ArmorSlot.HEAD, ItemData.ArmorSlot.HANDS,
	ItemData.ArmorSlot.FEET, ItemData.ArmorSlot.CLOAK]

var _player: PlayerController


func _init(player: PlayerController) -> void:
	_player = player


## La muerte vacía mochila y equipo en un único botín persistente, con la XP del nivel en curso
## (Progression.forfeit). Primero se resuelve el cursor: lo prestado de otro contenedor vuelve allí y
## lo propio vuelve al inventario.
func leave_death_loot() -> DeathLoot:
	if _player.fishing != null:
		_player.fishing.cancel()
	_player.inventory_ui.close()
	# Lo que siguiera en la tumba anterior se pierde, aunque esta muerte sea con las manos vacías.
	DeathLoot.discard_previous(_player.get_tree())
	var content: Array[InventoryItem] = []
	for i in _player.inventory.max_slots:
		var item := _player.inventory.take_at(i)
		if item != null:
			content.append(item)
	# Las mallas siguen en el cadáver durante la caída y el devorado; se retiran al reaparecer.
	for slot: EquipmentSlot in _player.character_window.equipment_slots.values():
		if slot.has_item():
			# Primero la mochila, para poder recuperarla y equiparla antes del resto del botín.
			if slot.equipped_item.data.get_trait(InventoryExpansionTrait) != null:
				content.push_front(slot.equipped_item)
			else:
				content.append(slot.equipped_item)
			slot.clear()
	# El destino ya existe antes de que reducir la capacidad emita inventory_changed.
	var loot := DeathLoot.spawn(_player, content, _player.progression.forfeit() if _player.progression != null else 0.0)
	_player.character_window.inventory_capacity.sync()
	# Los accesos siguen asignados; no se simula una selección que pudiera reequipar objetos.
	_player.hotbar.restore_selection(-1)
	_player.building_system.select_placeable(null)
	sync_hotbar()
	sync_armor()
	sync_build_mode()
	_player.inventory.inventory_changed.emit()
	return loot


func _skeleton() -> Skeleton3D:
	return _player.player_model.get_node("Armature/Skeleton3D") as Skeleton3D


## Monta en el cuerpo la escena de lo que se equipa en [slot], o quita la que había.
func equip_item(equip: bool, slot: ItemData.ArmorSlot, scene: PackedScene, data: ItemData,
		category: ItemData.Category) -> void:
	if slot == ItemData.ArmorSlot.BACK:
		if equip:
			_put_on(BackEquipment.attach(_skeleton(), scene, data, _player.appearance_rig))
		else:
			for child in _skeleton().get_children():
				if child is BackEquipment and child.item_data.id == data.id:
					_strip(child)
					child.queue_free()
	elif equip:
		_mount(slot, scene, data, category)
	else:
		_unmount(slot, data, category)


func _mount(slot: ItemData.ArmorSlot, scene: PackedScene, data: ItemData, category: ItemData.Category) -> void:
	match category:
		ItemData.Category.TOOL when slot == ItemData.ArmorSlot.OFFHAND:
			# La antorcha en la izquierda: la derecha sigue con lo que lleve.
			var torch := scene.instantiate() as Node3D
			_player.combat.offhand.attach_torch(torch)
			_put_on(torch)
		ItemData.Category.TOOL, ItemData.Category.WEAPON:
			var item = scene.instantiate()
			_player.loadout.equip(slot, item, data)
			_put_on(item)
		ItemData.Category.ARMOR when data.is_shield():
			# El escudo no se viste: va en el antebrazo izquierdo (PlayerCombat).
			var shield := scene.instantiate() as Node3D
			_player.combat.offhand.attach_shield(shield, data)
			_put_on(shield)
		ItemData.Category.ARMOR:
			var item = scene.instantiate()
			item.item_data = ItemData.clone(data)
			_skeleton().add_child(item)
			# La ropa está hecha para el cuerpo escaneado de antes; el rig la ajusta al de este personaje.
			_player.appearance_rig.dress(item, data.armor_slot == ItemData.ArmorSlot.HEAD)
			_put_on(item)


func _unmount(slot: ItemData.ArmorSlot, data: ItemData, category: ItemData.Category) -> void:
	match category:
		ItemData.Category.TOOL when slot == ItemData.ArmorSlot.OFFHAND:
			_discard(_player.combat.offhand.detach_torch())
		ItemData.Category.TOOL, ItemData.Category.WEAPON:
			_discard(_player.loadout.unequip(slot))
		ItemData.Category.ARMOR when data.is_shield():
			_discard(_player.combat.offhand.detach_shield())
		ItemData.Category.ARMOR when data.armor_slot in CLOTHES:
			for child in _skeleton().get_children():
				if "item_data" in child and child.item_data and child.item_data.armor_slot == data.armor_slot:
					_player.appearance_rig.undress(child)
					_strip(child)


## Lo que se acaba de poner recibe la luz del planeta.
func _put_on(node: Node) -> void:
	if node != null:
		_player.worn_materials.register(node)


## Saca del esqueleto una pieza.
func _strip(piece: Node) -> void:
	_player.worn_materials.unregister(piece)
	_skeleton().remove_child(piece)


## Borra lo que se ha soltado de una mano, si había algo.
func _discard(node: Node) -> void:
	if node != null:
		_player.worn_materials.unregister(node)
		node.queue_free()


## El muñeco ha cambiado un hueco del equipo (CharacterWindow.equipment_changed).
func on_equipment_changed(slot: ItemData.ArmorSlot, item: InventoryItem, equip: bool) -> void:
	var data = item.data
	var scene: PackedScene = load(item.data.scene_path)
	var category = data.category
	if category in [ItemData.Category.TOOL, ItemData.Category.WEAPON, ItemData.Category.ARMOR]:
		equip_item(equip, slot, scene, data, category)
	if slot == ItemData.ArmorSlot.CLOAK:
		# La mochila va encima de la capa: se aparta lo que abulta, o vuelve a la espalda.
		for child in _skeleton().get_children():
			if child is BackEquipment:
				child.fit_to_body(_player.appearance_rig)
	if slot == ItemData.ArmorSlot.OFFHAND or slot == ItemData.ArmorSlot.PRIMARY:
		sync_hotbar()
	_player.loadout.refit()
	sync_armor()
	sync_build_mode()


## Lo elegido en la barra: un colocable va al martillo; un arma o una herramienta, a la mano.
func on_hotbar_selected(_old_data: ItemData, new_data: ItemData) -> void:
	var new_is_equippable := new_data != null and new_data.category in [ItemData.Category.TOOL, ItemData.Category.WEAPON]
	var new_is_placeable := new_data != null and new_data.placeable
	if new_is_placeable:
		_player.building_system.select_placeable(new_data)
		_player.loadout.set_active(-1)
	elif new_is_equippable:
		_player.building_system.select_placeable(null)
		equip_from_hotbar(new_data)
	else:
		_player.building_system.select_placeable(null)
		_player.loadout.set_active(-1)

	sync_build_mode()
	_player.inventory.inventory_changed.emit()


## Se construye con el martillo en la mano (bloques) o con un colocable elegido en la barra. Se
## mira al cambiar la barra y al cambiar lo equipado, que también se puede hacer desde el muñeco.
func sync_build_mode() -> void:
	var hammer := holds_hammer()
	# Soltar el martillo (otro hueco de la barra, o desequiparlo) deja de colocar el blueprint: su
	# fantasma ya no se va al confirmar, se iría con el martillo.
	var blueprint := _player.placement.blueprint_placer
	if not hammer and blueprint != null and blueprint.is_active():
		blueprint.cancel()
	# Un trazado a medias no se pierde: se aparca y se sigue viendo (PlayerPlacement._resume_trace vuelve a él).
	if not hammer:
		_player.placement.hold_traces()
	if _player.building_system.is_prop_mode() and _player.building_system.is_hand_prop() == hammer:
		_player.building_system.select_placeable(null)
	_player.building_system.set_build_mode(hammer or _player.building_system.is_prop_mode())


## Si lleva el martillo en la mano derecha.
func holds_hammer() -> bool:
	var held := held_item()
	return held != null and held.tool_type == ItemData.ToolType.HAMMER


## Equipa [new_data] sacándolo del inventario; lo que hubiera en su hueco vuelve a él.
func equip_from_hotbar(new_data: ItemData) -> void:
	if new_data == null:
		return
	var is_weapon := new_data.category == ItemData.Category.WEAPON
	var slot_type := ItemData.ArmorSlot.PRIMARY if is_weapon else ItemData.ArmorSlot.RIGHT_HAND
	var eq_slot := _player.character_window.get_slot(slot_type)
	if eq_slot == null or not new_data.fits_slot(slot_type):
		return
	if eq_slot.has_item() and eq_slot.equipped_item.data.id == new_data.id:
		_player.loadout.set_active(slot_type)
		return
	# Se toma primero una unidad real: su hueco permite devolver el equipo sustituido.
	# Si era parte de un montón y no cabe el anterior, se cancela sin perder ninguno.
	var source := _slot_with(new_data)
	if source < 0:
		return
	var incoming := _player.inventory.take_at(source, 1)
	var previous := eq_slot.equipped_item
	if previous != null and not _player.inventory.can_insert(previous):
		_player.inventory.put_at(source, incoming)
		return
	var returned := _player.character_window.equip_item(eq_slot, incoming)
	if returned != null:
		_player.inventory.insert(returned)
	_player.inventory.inventory_changed.emit()


## El primer hueco del inventario con [data], o -1.
func _slot_with(data: ItemData) -> int:
	for i in _player.inventory.items.size():
		if _player.inventory.items[i] != null and _player.inventory.items[i].data.id == data.id:
			return i
	return -1


## Tecla de un escudo o una antorcha en la barra: si es lo que lleva en la izquierda, se lo quita;
## si no, se lo pone (y lo que llevara vuelve al inventario). La mano derecha no se toca, salvo si
## lleva esa antorcha: entonces la tecla la cambia de mano.
func toggle_offhand(data: ItemData) -> void:
	var eq_slot: EquipmentSlot = _player.character_window.equipment_slots.get(ItemData.ArmorSlot.OFFHAND)
	if eq_slot == null:
		return
	if eq_slot.has_item() and eq_slot.equipped_item.data.id == data.id:
		# Sin sitio en el inventario (ni hueco ni montón de antorchas sin llenar) se queda puesto:
		# quitárselo lo perdería.
		if _player.inventory.add_item(data, 1) == 0:
			_player.character_window.unequip_item(eq_slot)
		return
	var right_slot: EquipmentSlot = _player.character_window.equipment_slots.get(ItemData.ArmorSlot.RIGHT_HAND)
	var from_hand := right_slot != null and right_slot.has_item() and right_slot.equipped_item.data.id == data.id
	var source := -1
	var incoming: InventoryItem
	if not from_hand:
		source = _slot_with(data)
		if source < 0:
			return
		incoming = _player.inventory.take_at(source, 1)
	# La antorcha puede venir de un montón sin dejar hueco para el escudo sustituido.
	if eq_slot.has_item() and not _player.inventory.can_insert(eq_slot.equipped_item):
		if incoming != null:
			_player.inventory.put_at(source, incoming)
		return
	if from_hand:
		incoming = right_slot.equipped_item
		_player.character_window.unequip_item(right_slot)
		_player.current_animation = AnimationController.Anim.IDLE
	var returned = _player.character_window.equip_item(eq_slot, incoming)
	if returned:
		_player.inventory.insert(returned)
	_player.inventory.inventory_changed.emit()


## El hueco de la barra con lo que lleva la otra mano se resalta.
func sync_hotbar() -> void:
	var eq_slot: EquipmentSlot = _player.character_window.equipment_slots.get(ItemData.ArmorSlot.OFFHAND)
	_player.hotbar.set_offhand(eq_slot.equipped_item.data if eq_slot and eq_slot.has_item() else null)
	var primary := _player.character_window.get_equipped_item(ItemData.ArmorSlot.PRIMARY)
	_player.hotbar.set_primary(primary.data if primary != null else null)


## Lo que protege lo puesto en cada parte del cuerpo (Armor), para los golpes que le den ahí.
func sync_armor() -> void:
	if _player.combat != null and _player.combat.body_damage != null:
		_player.combat.body_damage.armor = Armor.table(_player.character_window.get_armor_pieces())


## Guarda en el inventario lo que empuña; si no cabe, solo lo suelta de la mano.
func unequip_held() -> void:
	var eq_slot := _player.character_window.get_slot(_player.loadout.active_slot as ItemData.ArmorSlot)
	if eq_slot and eq_slot.has_item():
		if not _player.inventory.can_insert(eq_slot.equipped_item):
			_player.loadout.set_active(-1)
			return
		var unequipped = _player.character_window.unequip_item(eq_slot)
		if unequipped:
			_player.inventory.insert(unequipped)
			_player.inventory.inventory_changed.emit()


## Lo que empuña en la mano derecha, o null.
func held_item() -> ItemData:
	return _player.equiped_weapon if _player.right_hand_equipped else null


## Consume el item equipado en la mano derecha (al colocar el prop que llevas en la mano):
## lo desequipa sin devolverlo al inventario.
func consume_held() -> bool:
	var eq_slot := _player.character_window.get_slot(_player.loadout.active_slot as ItemData.ArmorSlot)
	if eq_slot == null or not eq_slot.has_item():
		return false
	var unequipped = _player.character_window.unequip_item(eq_slot)
	if unequipped:
		_player.current_animation = AnimationController.Anim.IDLE
		return true
	return false


## Quita del cuerpo todo lo montado, sin tocar los huecos del equipo.
func clear_visuals() -> void:
	_player.loadout.clear()
	_player.equiped_weapon = null
	_player.right_hand_equipped = false
	_discard(_player.combat.offhand.detach_shield())
	_discard(_player.combat.offhand.detach_torch())
	for child in _skeleton().get_children():
		if "item_data" in child and child.item_data:
			_strip(child)
			child.queue_free()
