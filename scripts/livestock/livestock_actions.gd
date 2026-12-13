class_name LivestockActions
extends RefCounted

## Lo que hace el jugador con su ganado (FarmAnimal), apuntándolo:
## - E: que lo siga o que espere ahí (dentro de un cercado, Fence, pasea por él), y cómo está (comida,
##   agua, leche, lo crecido).
## - E con un cuchillo en la mano (SkinningTrait): lo sacrifica, si se repite antes de CONFIRM s. Queda
##   la fauna muerta (la de SettlementAnimal.SPECIES), que se despelleja como la cazada.
## - Clic con el cubo (LiquidContainerTrait) en la barra: lo ordeña, lo que tenga la ubre hasta llenarlo.
## - Clic con cebada o habas (FEED): come una.
## - Clic con el odre: bebe un trago.
## El caballo (FarmAnimal.can_carry), además:
## - Clic con la silla de montar (FarmAnimal.SADDLE): se la pone.
## - E, ensillado: se monta (PlayerRiding). Mayús+E: se le quita la silla, que vuelve al inventario.
## Ver docs/livestock.md y docs/horses.md.

## Lo que hay que repetir la E con el cuchillo para sacrificar (s).
const CONFIRM := 3.0
## Lo que alimenta cada bocado de la mano (días de comida, para appetite 1).
const FEED := {&"barley": 0.5, &"broad_bean": 0.5}
## Lo que dura el cadáver del sacrificado (s): da tiempo a despellejarlo.
const CORPSE_TIME := 900.0

static var _confirm: FarmAnimal
static var _confirm_until := 0


## El animal que mira el jugador (UseTarget.aimed), o null.
static func aimed(player: PlayerController) -> FarmAnimal:
	if player.camera == null:
		return null
	var center := player.get_viewport().get_visible_rect().size * 0.5
	var target := UseTarget.aimed(player, player.camera.project_ray_origin(center),
		player.camera.project_ray_normal(center), player._ray_hit)
	return target as FarmAnimal


## E sobre [animal]. true si ha hecho algo.
static func use(player: PlayerController, animal: FarmAnimal) -> bool:
	var hand := player._get_right_hand_item()
	if hand != null and hand.get_trait(SkinningTrait) != null:
		if _confirm == animal and Time.get_ticks_msec() < _confirm_until:
			_confirm = null
			var name := animal.display_name()
			kill(player, animal)
			player.survival.notify(TranslationServer.translate(&"LIVESTOCK_SLAUGHTERED") % name)
			return true
		_confirm = animal
		_confirm_until = Time.get_ticks_msec() + int(CONFIRM * 1000.0)
		player.survival.notify(TranslationServer.translate(&"LIVESTOCK_SLAUGHTER_CONFIRM") % animal.display_name())
		return true
	if animal.is_rideable():
		if Input.is_action_pressed(&"left_shift"):
			return _unsaddle(player, animal)
		return player.riding.mount(animal)
	var text := ""
	if animal.mode == FarmAnimal.Mode.FOLLOW:
		animal.order_wait()
		var pen := Fence.pen_at(animal.get_tree(), animal.global_position)
		text = TranslationServer.translate(&"LIVESTOCK_WAITS_PEN" if pen != null else &"LIVESTOCK_WAITS")
	else:
		animal.order_follow()
		text = TranslationServer.translate(&"LIVESTOCK_FOLLOWS")
	player.survival.notify("%s · %s" % [FarmAnimal._capital(text % animal.display_name()), status(animal)])
	return true


## Cómo está [animal], en una línea: comida, agua, la leche (o lo crecido) y la cría (breeding_status).
static func status(animal: FarmAnimal) -> String:
	var parts: PackedStringArray = [
		TranslationServer.translate(&"LIVESTOCK_FOOD") % _level(animal.food),
		TranslationServer.translate(&"LIVESTOCK_WATER") % _level(animal.water),
	]
	if animal.gives_milk():
		parts.append(TranslationServer.translate(&"LIVESTOCK_MILK") % roundi(animal.udder * 100.0))
	elif animal.is_young():
		parts.append(TranslationServer.translate(&"LIVESTOCK_GROWN") % roundi(animal.grown * 100.0))
	var breeding := breeding_status(animal)
	if breeding != "":
		parts.append(breeding)
	if animal.can_carry():
		parts.append(TranslationServer.translate(&"HORSE_SADDLED" if animal.saddled else &"HORSE_NO_SADDLE"))
	return " · ".join(parts)


## La cría de la hembra [animal]: preñada (cuánto lleva), descansando, o por qué no se queda preñada (sin
## macho cerca, sin sitio). "" si no es hembra o si nada se lo impide.
static func breeding_status(animal: FarmAnimal) -> String:
	if not animal.is_female():
		return ""
	if animal.pregnant >= 0.0:
		var gestation := float(animal._info.gestation)
		return TranslationServer.translate(&"LIVESTOCK_PREGNANT") % roundi(animal.pregnant / gestation * 100.0)
	if animal.rest_days > 0.0:
		return TranslationServer.translate(&"LIVESTOCK_RESTING")
	var keeper := Livestock.keeper(animal.get_tree())
	if keeper == null:
		return ""
	if keeper.find_mate(animal) == null:
		return TranslationServer.translate(&"LIVESTOCK_NO_MATE")
	if keeper.room_left(animal) < float(FarmAnimal.SPECIES[StringName(animal._info.young)].room):
		return TranslationServer.translate(&"LIVESTOCK_NO_ROOM")
	return ""


static func _level(days: float) -> String:
	if days <= 0.0:
		return TranslationServer.translate(&"LIVESTOCK_LEVEL_NONE")
	if days < FarmAnimal.THIRSTY:
		return TranslationServer.translate(&"LIVESTOCK_LEVEL_LOW")
	return TranslationServer.translate(&"LIVESTOCK_LEVEL_OK")


## Clic con [data] (lo seleccionado en la barra) sobre el animal que se mira. true si era de esto.
static func click(player: PlayerController, data: ItemData) -> bool:
	if data == null:
		return false
	var container := data.get_trait(LiquidContainerTrait) != null
	var water := data.get_trait(WaterContainerTrait) != null
	var saddle := data.id == FarmAnimal.SADDLE
	if not container and not water and not saddle and not FEED.has(data.id):
		return false
	var animal := aimed(player)
	if animal == null:
		return false
	if saddle:
		_saddle(player, data, animal)
	elif container:
		_milk(player, data, animal)
	elif water:
		_water(player, animal)
	else:
		_feed(player, data, animal)
	return true


static func _milk(player: PlayerController, data: ItemData, animal: FarmAnimal) -> void:
	var name := animal.display_name()
	if not animal.gives_milk():
		player.survival.notify(TranslationServer.translate(&"LIVESTOCK_NO_MILK_KIND") % name)
		return
	var bucket := bucket_for(player.inventory, data, Liquids.MILK)
	if bucket == null:
		player.survival.notify(TranslationServer.translate(&"LIVESTOCK_BUCKET_FULL"))
		return
	if animal.udder < 0.01:
		var why := &"LIVESTOCK_UDDER_EMPTY" if animal.is_content() else &"LIVESTOCK_UDDER_HUNGRY"
		player.survival.notify(TranslationServer.translate(why) % name)
		return
	var room := 1.0 - LiquidContainerTrait.fill_of(bucket)
	var got := animal.milk(room)
	LiquidContainerTrait.pour(bucket, Liquids.MILK, got)
	player.inventory.inventory_changed.emit()
	AudioManager.play_ui(&"item_pickup")
	player.survival.notify(TranslationServer.translate(&"LIVESTOCK_MILKED") % [name,
		roundi(LiquidContainerTrait.fill_of(bucket) * 100.0)])


## El cubo de [data] en [inventory] donde cabe [liquid]: primero uno que ya lo lleve a medias, luego
## uno vacío. null si no hay.
static func bucket_for(inventory: Inventory, data: ItemData, liquid: StringName) -> InventoryItem:
	var empty: InventoryItem
	for item in inventory.items:
		if item == null or item.data.id != data.id:
			continue
		var has := LiquidContainerTrait.liquid_of(item)
		if has == liquid and LiquidContainerTrait.fill_of(item) < 0.999:
			return item
		if has == &"" and empty == null:
			empty = item
	return empty


## El primer cubo de [data] en [inventory] que lleva algo, o null.
static func bucket_with(inventory: Inventory, data: ItemData) -> InventoryItem:
	for item in inventory.items:
		if item != null and item.data.id == data.id and LiquidContainerTrait.liquid_of(item) != &"":
			return item
	return null


static func _feed(player: PlayerController, data: ItemData, animal: FarmAnimal) -> void:
	var name := animal.display_name()
	var bite := float(FEED[data.id]) / animal.appetite()
	if animal.food > FarmAnimal.FULL - bite * 0.5:
		player.survival.notify(TranslationServer.translate(&"LIVESTOCK_NOT_HUNGRY") % FarmAnimal._capital(name))
		return
	if player.inventory.remove_item(data, 1) <= 0:
		return
	animal.feed(bite)
	player.survival.notify(TranslationServer.translate(&"LIVESTOCK_FED") % [FarmAnimal._capital(name),
		data.get_display_name().to_lower(), status(animal)])


static func _water(player: PlayerController, animal: FarmAnimal) -> void:
	var name := animal.display_name()
	var sip := FarmAnimal.SIP / animal.appetite()
	if animal.water > FarmAnimal.FULL - sip * 0.5:
		player.survival.notify(TranslationServer.translate(&"LIVESTOCK_NOT_THIRSTY") % FarmAnimal._capital(name))
		return
	var needs := player.needs
	if needs.water <= 0:
		player.survival.notify(TranslationServer.translate(&"SURV_SKIN_EMPTY"))
		return
	needs.water -= 1
	animal.give_water(sip)
	player.survival.notify(TranslationServer.translate(&"LIVESTOCK_WATERED") % [FarmAnimal._capital(name),
		status(animal)])


## Le pone la silla [data] (de la barra) al caballo [animal].
static func _saddle(player: PlayerController, data: ItemData, animal: FarmAnimal) -> void:
	var name := FarmAnimal._capital(animal.display_name())
	if not animal.can_carry():
		player.survival.notify(TranslationServer.translate(&"HORSE_CANT_SADDLE") % name)
		return
	if animal.saddled:
		player.survival.notify(TranslationServer.translate(&"HORSE_ALREADY_SADDLED") % name)
		return
	if player.inventory.remove_item(data, 1) <= 0:
		return
	animal.put_saddle(true)
	AudioManager.play_ui(&"item_pickup")
	player.survival.notify(TranslationServer.translate(&"HORSE_SADDLED_NOW") % [name, player.riding.use_key()])


## Le quita la silla a [animal]: vuelve al inventario (si no cabe, no se la quita).
static func _unsaddle(player: PlayerController, animal: FarmAnimal) -> bool:
	var saddle := ItemCatalog.get_item(FarmAnimal.SADDLE)
	if saddle == null:
		return false
	if player.inventory.add_item(saddle, 1) > 0:
		player.survival.notify(TranslationServer.translate(&"HARVEST_NO_ROOM"))
		return false
	animal.put_saddle(false)
	AudioManager.play_ui(&"item_pickup")
	player.survival.notify(TranslationServer.translate(&"HORSE_UNSADDLED") % FarmAnimal._capital(animal.display_name()))
	return true


## Lo mata: sale la fauna de su especie, que muere ahí mismo y queda para despellejarla. [animal] se va. Su
## silla, si la llevaba, va al inventario de [player] (o al suelo, si no cabe).
static func kill(player: Node3D, animal: FarmAnimal) -> void:
	if animal == null or not is_instance_valid(animal):
		return
	if animal.saddled:
		var saddle := ItemCatalog.get_item(FarmAnimal.SADDLE)
		var up := animal.global_basis.y.normalized()
		if saddle != null and DroppedItem.give(player, saddle, 1, animal.global_position + up * 1.6, up) > 0:
			DroppedItem.spawn_at(animal, saddle, 1, animal.global_position + up * 1.2, -up)
		animal.put_saddle(false)
	var info: Dictionary = SettlementAnimal.SPECIES.get(animal.species, {})
	var scene := load(String(info.get("scene", ""))) as PackedScene if not info.is_empty() else null
	var at := animal.global_transform
	var keeper := Livestock.keeper(animal.get_tree())
	var tree := animal.get_tree()
	if keeper != null:
		keeper.remove(animal)
	else:
		animal.queue_free()
	if scene == null or tree == null or tree.current_scene == null:
		return
	var creature := scene.instantiate() as NPCController
	if creature == null:
		return
	tree.current_scene.add_child(creature)
	creature.planets = player.get("planets") if player != null else null
	creature.corpse_duration = CORPSE_TIME
	creature.global_transform = at
	creature.add_to_group("floating_origin")
	creature.reset_physics_interpolation()
	var heart := at.origin + at.basis.y.normalized() * 0.6
	creature.die.call_deferred(heart)
