class_name SurvivalActions
extends Node

## Lo que hace el jugador para cubrir sus necesidades (SurvivalNeeds):
## - Con algo de comer, un remedio (RemedyTrait: emplasto, bebedizo, tablilla), un odre o un cubo con
##   leche seleccionado en la barra, el clic lo come, se lo pone o bebe un trago; en el inventario, el
##   doble clic. Mirando a un animal de granja, el cubo, el odre, la cebada y las habas son para él
##   (LivestockActions).
## - Junto al agua dulce (un río, un lago o una charca), E bebe un trago si hay sed y llena todos
##   los odres. El agua del mar no quita la sed.
## - E sobre un animal muerto lo despelleja si se lleva en la mano algo que despelleje (el seax:
##   SkinningTrait), lo que lleva un rato (Butchering), y abre lo que da (HuntingLoot) como un botín.
##   También los pequeños (FaunaCorpse: conejos, zorros, aves; a las aves, se las despluma).
## - E junto a una hoguera o un horno los abre (InventoryUI.open_campfire, open_furnace); junto a una
##   estación de trabajo, abre la ventana de fabricar con sus recetas (InventoryUI.open_station).
## - Con algo que se planta seleccionado (una hoguera, un banco de trabajo: GroundPlaceableTrait),
##   se ve dónde iría y el clic lo planta en el suelo. También con el martillo, elegido en el menú de
##   bloques (B → Objetos, BuildingSystem.ground_item): si no se lleva, queda su fantasma (GroundSite).
## Los avisos salen sobre la barra rápida (Hotbar.notify). Ver docs/items.md.

const USE_COOLDOWN := 0.7
const WaterAccessQuery = preload("res://scripts/player/water_access.gd")
## Hasta dónde se planta (m desde los pies).
const PLACE_RANGE := 4.5
const GHOST_OK := Color(0.6, 0.9, 0.55, 0.5)
## Del martillo y sin llevarlo: queda por construir.
const GHOST_LATER := Color(1.0, 0.75, 0.25, 0.5)
const GHOST_BAD := Color(0.95, 0.35, 0.3, 0.5)

var _player: PlayerController
var _butchering: Butchering
var _cooldown := 0.0
var _ghost: Node3D
var _ghost_scene: PackedScene
var _ghost_material: StandardMaterial3D
var _place_ok := false
var _place_xform := Transform3D.IDENTITY
## El barco sobre cuya cubierta iría, o null; con él, _place_xform es local a su casco (se mueve
## entre el cuadro que lo calcula y el clic).
var _place_ship: DynamicGridBody


func setup(player: PlayerController) -> void:
	_player = player
	_butchering = Butchering.new()
	_butchering.name = "Butchering"
	add_child(_butchering)
	_butchering.setup(player)
	_butchering.finished.connect(_on_butchered)


func _process(delta: float) -> void:
	_cooldown = maxf(_cooldown - delta, 0.0)
	_update_ghost()
	# La hoguera abierta se cierra al alejarse.
	var fire := _player.inventory_ui.open_campfire_node()
	if fire != null and fire.global_position.distance_to(_player.global_position) > Campfire.REACH + 1.5:
		_player.inventory_ui.close_campfire()
	var furnace := _player.inventory_ui.open_furnace_node()
	if furnace != null and furnace.global_position.distance_to(_player.global_position) > Furnace.REACH + 1.5:
		_player.inventory_ui.close_furnace()
	var storage := _player.inventory_ui.open_storage_node()
	if storage != null and storage.global_position.distance_to(_player.global_position) > Storage.REACH + 1.5:
		_player.inventory_ui.close_loot()
	var loot := _player.inventory_ui.open_loot_inventory()
	if loot != null and loot.get_parent() is DeathLoot:
		var bag := loot.get_parent() as DeathLoot
		if bag.global_position.distance_to(_player.global_position) > DeathLoot.REACH + 1.5:
			_player.inventory_ui.close_loot()


func notify(text: String) -> void:
	if _player.hotbar != null:
		_player.hotbar.notify(text)


# --- Clic con lo seleccionado ---------------------------------------------------------------------

## Clic con algo de la barra que no se empuña: lo come, bebe del odre o lo planta. true si era de
## esto (y el clic ya no hace otra cosa).
func use_selected() -> bool:
	var data := _player.hotbar.get_selected_data()
	if data == null or _player.inventory_ui.visible:
		return false
	return use_item(data)


## Come [data], bebe de él, lo planta, lo siembra o riega con él (PlayerFarming). Desde el
## inventario ([from_inventory], doble clic) no se planta, ni se siembra, ni se riega: hace falta ver
## dónde, con ello seleccionado en la barra. true si era de esto.
func use_item(data: ItemData, from_inventory: bool = false) -> bool:
	var ground := data.get_trait(GroundPlaceableTrait) as GroundPlaceableTrait
	if ground != null:
		if from_inventory:
			notify(tr("SURV_PLACE_FROM_BAR"))
		else:
			_place(data, ground)
		return true
	# Mirando a un animal de granja: el cubo lo ordeña, la cebada y las habas le dan de comer, el odre de
	# beber (LivestockActions).
	if not from_inventory and LivestockActions.click(_player, data):
		return true
	if data.get_trait(LiquidContainerTrait) != null:
		_drink_from_bucket(data)
		return true
	# Semillas: se siembran en la tierra arada que se mira (las habas, sin campo delante, se comen).
	if data.get_trait(SeedTrait) != null and not from_inventory and _player.farming != null \
			and _player.farming.sow(data):
		return true
	if data.get_trait(WaterContainerTrait) != null:
		# Mirando al campo, el odre riega; si no, se bebe.
		if not from_inventory and _player.farming != null and _player.farming.water_ahead():
			return true
		_drink_from_skin()
		return true
	var edible := data.get_trait(EdibleTrait) as EdibleTrait
	var remedy := data.get_trait(RemedyTrait) as RemedyTrait
	if edible != null or remedy != null:
		_consume(data, edible, remedy)
		return true
	return false


## Come [data] o se pone el remedio: lo que dé a las necesidades ([edible]) y lo que cure
## ([remedy]). Un remedio que no es comida no se gasta si no hay nada que curar.
func _consume(data: ItemData, edible: EdibleTrait, remedy: RemedyTrait) -> void:
	if _cooldown > 0.0:
		return
	if _player.inventory.get_item_count(data) <= 0:
		notify(tr("SURV_NONE_LEFT") % data.get_display_name().to_lower())
		return
	if edible == null and not _needs_remedy(remedy):
		notify(tr("SURV_NOT_NEEDED"))
		return
	_cooldown = USE_COOLDOWN
	_player.inventory.remove_item(data, 1)
	var poisoned := _player.needs.eat(edible) if edible != null else false
	if remedy != null:
		_treat(remedy)
	if poisoned and _player.combat != null and _player.combat.status != null:
		_player.combat.status.apply(&"intoxication", &"", edible.intoxication_severity)
		notify(tr("SURV_POISONED"))
	elif remedy != null and remedy.use_text != "":
		notify(tr(remedy.use_text))
	else:
		notify(tr("SURV_EAT") % data.get_display_name().to_lower())


## Lo que hace [remedy]: vida, recuperación, sangrado, heridas y estados.
func _treat(remedy: RemedyTrait) -> void:
	var health := _player.health_component
	if remedy.health > 0.0:
		health.heal(remedy.health)
	var combat := _player.combat
	if combat == null:
		return
	if remedy.recovery_time > 0.0 and combat.status != null:
		combat.status.apply(RemedyTrait.RECOVERING, &"", 0.5, remedy.recovery_time)
	if combat.body_damage != null:
		combat.body_damage.treat(remedy.stanch, remedy.mend)
	if combat.status != null:
		for tag in remedy.cures:
			combat.status.cure(tag)


## Si [remedy] tiene algo que hacer: vida que falta, heridas que sangran o que cerrar, o un estado
## que cura.
func _needs_remedy(remedy: RemedyTrait) -> bool:
	var combat := _player.combat
	if combat != null and combat.status != null:
		for tag in remedy.cures:
			if combat.status.can_cure(tag):
				return true
	if remedy.health <= 0.0 and remedy.recovery_time <= 0.0 and remedy.stanch <= 0.0 and remedy.mend <= 0.0:
		return false
	var health := _player.health_component
	if health.health < health.max_health:
		return true
	return combat != null and combat.body_damage != null and combat.body_damage.is_hurt()


func _drink_from_skin() -> void:
	if _cooldown > 0.0:
		return
	var needs := _player.needs
	if needs.water <= 0:
		notify(tr("SURV_SKIN_EMPTY"))
		return
	_cooldown = USE_COOLDOWN
	needs.water -= 1
	needs.drink()
	notify(tr("SURV_DRINK_SKIN") % [needs.water, needs.water_capacity()])


## Un trago (Liquids.SIP) del primer cubo de [data] que lleve algo.
func _drink_from_bucket(data: ItemData) -> void:
	if _cooldown > 0.0:
		return
	var bucket := LivestockActions.bucket_with(_player.inventory, data)
	if bucket == null:
		notify(tr("SURV_BUCKET_EMPTY"))
		return
	var liquid := LiquidContainerTrait.liquid_of(bucket)
	var sip := Liquids.sip_of(liquid)
	if sip == null:
		return
	_cooldown = USE_COOLDOWN
	LiquidContainerTrait.take(bucket, Liquids.SIP)
	_player.inventory.inventory_changed.emit()
	_player.needs.eat(sip)
	notify(tr("SURV_DRINK_BUCKET") % [Liquids.name_of(liquid).to_lower(),
		roundi(LiquidContainerTrait.fill_of(bucket) * 100.0)])


# --- E --------------------------------------------------------------------------------------------

## Despelleja (o despluma) [body] si hace falta (con un cuchillo en la mano; lleva un rato) y, ya
## despellejado, abre lo que da. [body] es un NPCController muerto o un FaunaCorpse.
func open_corpse(body: Node3D) -> void:
	var bird := _is_bird(body)
	if not body.butchered:
		if _butchering.is_active():
			return
		if _skinning_tool() == null:
			notify(tr("SURV_NEED_KNIFE_PLUCK" if bird else "SURV_NEED_KNIFE_SKIN"))
			return
		_butchering.start(body)
		if body.butcher_progress == 0.0:
			notify(tr("SURV_PLUCK_START" if bird else "SURV_SKIN_START"))
		else:
			notify(tr("SURV_PLUCK_RESUME" if bird else "SURV_SKIN_RESUME"))
		return
	_open_loot(body)


func _on_butchered(body: Node3D) -> void:
	var knife := _skinning_tool()
	HuntingLoot.fill(body, knife.yield_mult if knife != null else 1.0)
	body.butchered = true
	Progression.reward(_player, &"butcher", 0.4 if _is_bird(body) else 1.0)
	notify(tr("SURV_PLUCKED" if _is_bird(body) else "SURV_SKINNED"))
	_open_loot(body)


func _open_loot(body: Node3D) -> void:
	var inventory: Inventory = body.inventory
	if inventory.get_free_slots() >= inventory.max_slots:
		notify(tr("SURV_NOTHING_LEFT"))
		return
	_player.inventory_ui.open_loot(inventory)
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)


## Si [body] es un ave (se despluma en vez de despellejarse).
static func _is_bird(body: Node3D) -> bool:
	var corpse := body as FaunaCorpse
	return corpse != null and corpse.plume.a > 0.0


## Recupera los objetos y la XP de una muerte cercana, sin necesidad de herramientas.
func open_nearby_death_loot() -> bool:
	var loot := DeathLoot.nearest(get_tree(), _player.global_position)
	if loot == null:
		return false
	open_death_loot(loot)
	return true


## Recupera la XP de [loot] y abre lo que guarda.
func open_death_loot(loot: DeathLoot) -> void:
	if loot.xp > 0.0 and _player.progression != null:
		var xp := loot.take_xp()
		_player.progression.recover(xp)
		notify(tr("XP_RECOVERED") % roundi(xp))
	if loot.inventory.get_free_slots() == loot.inventory.max_slots:
		return
	_player.inventory_ui.open_loot(loot.inventory, loot.title())
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)


## Abre el descanso en el lecho de al lado, si lo hay.
func open_nearby_bedroll() -> bool:
	var bed := Bedroll.nearest(get_tree(), _player.global_position)
	if bed == null:
		return false
	# El lecho suele estar junto al fuego: deja usar la hoguera o el banco si están más cerca.
	var distance := bed.global_position.distance_to(_player.global_position)
	for other in [Campfire.nearest(get_tree(), _player.global_position),
			Furnace.nearest(get_tree(), _player.global_position),
			Workstation.nearest(get_tree(), _player.global_position),
			Storage.nearest(get_tree(), _player.global_position)]:
		if other != null and other.global_position.distance_to(_player.global_position) < distance:
			return false
	open_bedroll(bed)
	return true


func open_bedroll(bed: Bedroll) -> void:
	_player.inventory_ui.close()
	_player.resting.open(bed)


## Resuelve los colocados por cercanía, para poder usar un cofre junto a una hoguera, un horno o un
## banco.
func open_nearby_storage() -> bool:
	var storage := Storage.nearest(get_tree(), _player.global_position)
	if storage == null:
		return false
	var distance := storage.global_position.distance_to(_player.global_position)
	for other in [Campfire.nearest(get_tree(), _player.global_position),
			Furnace.nearest(get_tree(), _player.global_position),
			Workstation.nearest(get_tree(), _player.global_position)]:
		if other != null and other.global_position.distance_to(_player.global_position) < distance:
			return false
	open_storage(storage)
	return true


func open_storage(storage: Storage) -> void:
	_player.inventory_ui.open_storage(storage)
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)


## Abre la hoguera, el horno o la estación de trabajo de al lado; si hay varias, la más cercana.
## La hoguera y el horno, en la columna de la derecha del inventario; la estación, en la ventana de
## fabricar con sus recetas.
func open_nearby_workplace() -> bool:
	var feet := _player.global_position
	var best: Node3D = null
	for node: Node3D in [Campfire.nearest(get_tree(), feet), Furnace.nearest(get_tree(), feet),
			Workstation.nearest(get_tree(), feet)]:
		if node != null and (best == null or node.global_position.distance_to(feet) < best.global_position.distance_to(feet)):
			best = node
	return open_workplace(best)


## Abre [place] (hoguera, horno o estación). false si no es ninguna de ellas.
func open_workplace(place: Node3D) -> bool:
	if place is Campfire:
		_player.inventory_ui.open_campfire(place)
	elif place is Furnace:
		_player.inventory_ui.open_furnace(place)
	elif place is Workstation:
		_player.inventory_ui.open_station(place)
	else:
		return false
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	return true


## En el bebedero (WaterTrough): vierte en él lo que llevan los odres; sin agua en ellos, bebe de él si
## tiene sed. Si no, dice cuánto tiene.
func use_trough(trough: WaterTrough) -> void:
	var needs := _player.needs
	if needs.water > 0 and trough.room() > 0:
		var poured := trough.pour(needs.water)
		needs.water -= poured
		notify(tr("SURV_TROUGH_POUR") % [poured, trough.water, WaterTrough.CAPACITY])
		AudioManager.play_ui(&"item_pickup")
		return
	if needs.thirst < 0.98 and trough.take(1) == 1:
		needs.drink()
		notify(tr("SURV_TROUGH_DRINK") % [trough.water, WaterTrough.CAPACITY])
		return
	notify(tr("SURV_TROUGH_LEVEL") % [trough.water, WaterTrough.CAPACITY]
		+ (" · " + tr("SURV_TROUGH_NO_SKIN") if needs.water <= 0 and trough.room() > 0 else ""))


## En el pozo (Well): bebe si tiene sed y llena los odres con lo que tenga. Sin agua aún, dice lo que
## lleva cavado.
func use_well(well: Well) -> void:
	if not well.found:
		notify(tr("WELL_DRY") % ItemTrait.number(snappedf(well.dug, 0.1)))
		return
	var needs := _player.needs
	var done: Array[String] = []
	if needs.thirst < 0.98 and well.take(1) == 1:
		needs.drink()
		done.append(tr("WELL_DRINK"))
	var room := needs.water_capacity() - needs.water
	if room > 0:
		var got := well.take(room)
		if got > 0:
			needs.water += got
			done.append(tr("SURV_FILL_SKINS") % needs.water)
			AudioManager.play_ui(&"item_pickup")
	if done.is_empty():
		if well.sips() <= 0:
			done.append(tr("WELL_EMPTY"))
		elif needs.water_capacity() <= 0:
			done.append(tr("SURV_NOT_THIRSTY"))
		else:
			done.append(tr("SURV_NOT_THIRSTY_FULL"))
	done.append(tr("WELL_LEVEL") % [well.sips(), well.capacity()])
	notify(" · ".join(done))


## Bebe y llena todos los odres si hay agua dulce al alcance. true si había agua, dulce o salada.
func drink_here() -> bool:
	var kind := water_here()
	if kind == &"":
		return false
	if kind == &"salt":
		notify(tr("SURV_SEA_WATER"))
		return true
	var needs := _player.needs
	var drank := needs.thirst < 0.98
	if drank:
		needs.drink()
	var capacity := needs.water_capacity()
	if needs.water < capacity:
		needs.water = capacity
		var message := tr("SURV_FILL_SKINS") % needs.water
		if drank:
			message = tr("SURV_DRINK_FRESH") + " · " + message
		notify(message)
	elif drank:
		notify(tr("SURV_DRINK_FRESH"))
	elif capacity > 0:
		notify(tr("SURV_NOT_THIRSTY_FULL"))
	else:
		notify(tr("SURV_NOT_THIRSTY"))
	return true


## Qué agua hay al alcance: &"fresh" (río, lago, charca), &"salt" (mar) o &"".
func water_here() -> StringName:
	var body: Node3D = _player.planet
	var planet: Planet = body.get("planet") as Planet if body != null else null
	# En una cueva bajo tierra firme no hay mar al alcance (Planet.is_sea_blocked).
	if planet == null or not planet.has_water or planet.is_sea_blocked(_player.global_position):
		return &""
	var map: PlanetWorldMap = body.get("world_map")
	return WaterAccessQuery.kind_at(_player.global_position, planet.voxel_terrain,
		map.map if map != null and map.is_ready() else null,
		planet.get_river_network(), planet.radius - planet.water_radius)


func _skinning_tool() -> SkinningTrait:
	var data := _player.equipment.held_item()
	return data.get_trait(SkinningTrait) as SkinningTrait if data != null else null


# --- Plantar --------------------------------------------------------------------------------------

## El objeto del suelo que pone ahora el martillo (B → Objetos), o null: en modo quitar, o apuntando a un
## fantasma suelto (el clic es para él), nada.
func hammer_item() -> ItemData:
	var building := _player.building_system
	if building == null or not building.is_ground_mode() or not building.build_mode or not _player.equipment.holds_hammer() or _player.is_placing() \
			or building.current_action_mode != BuildingSystem.ActionMode.BUILD or _player.site_builder.on_single():
		return null
	return building.ground_item


## El clic del martillo con un objeto del suelo: lo planta si se lleva; si no, deja su fantasma. false si no
## lleva ninguno.
func place_with_hammer() -> bool:
	var data := hammer_item()
	if data == null:
		return false
	_place(data, data.get_trait(GroundPlaceableTrait))
	return true


## Si el martillo deja [data] en fantasma: no se lleva.
func _leaves_ghost(data: ItemData) -> bool:
	return not BuildingSystem.free_build and _player.inventory.get_item_count(data) <= 0


func _selected_placeable() -> GroundPlaceableTrait:
	var data := hammer_item()
	if data == null and _player.hotbar != null and not _player.equipment.holds_hammer():
		data = _player.hotbar.get_selected_data()
	return data.get_trait(GroundPlaceableTrait) as GroundPlaceableTrait if data != null else null


func _update_ghost() -> void:
	var ground := _selected_placeable()
	var active := ground != null and ground.preview_scene != null and not _player.inventory_ui.visible \
		and not _player.free_flight_enabled and _player.input_enabled and _player.visible
	if not active:
		if _ghost != null:
			_ghost.visible = false
		_place_ok = false
		return
	if _ghost == null or _ghost_scene != ground.preview_scene:
		_make_ghost(ground.preview_scene)
	var cam := _player.camera
	var from := cam.global_position
	var query := PhysicsRayQueryParameters3D.create(from, from - cam.global_basis.z * (PLACE_RANGE + 8.0), PhysicsLayers.WORLD)
	query.exclude = [_player.get_rid()]
	var space := _player.get_world_3d().direct_space_state
	var hit := space.intersect_ray(query)
	if hit.is_empty() or (hit.position as Vector3).distance_to(_player.global_position) > PLACE_RANGE:
		_ghost.visible = false
		_place_ok = false
		return
	var up := -_player.gravity_direction.normalized()
	var at: Vector3 = hit.position
	var exclude: Array[RID] = [_player.get_rid()]
	var fit := GroundFit.fit(space, at, up, _player.global_position - at, ground.radius, PhysicsLayers.WORLD, exclude,
		ground.max_tilt, ground.settle, ground.max_settle)
	if not fit.ok:
		_ghost.visible = false
		_place_ok = false
		return
	_place_ship = DynamicGridBody.holding(hit.collider)
	_place_xform = _place_ship.global_transform.affine_inverse() * fit.transform if _place_ship != null \
		else fit.transform
	var crowded := _crowded(at, ground.spacing)
	var wet: bool = _player.movement.is_swimming
	_place_ok = fit.tilt <= ground.max_slope and fit.rough <= ground.max_rough and not crowded and not wet
	_ghost.global_transform = fit.transform
	var hammer := hammer_item()
	_ghost_material.albedo_color = GHOST_BAD if not _place_ok else GHOST_LATER if hammer != null and _leaves_ghost(hammer) \
		else GHOST_OK
	_ghost.visible = true


## Si hay algo plantado (una hoguera, una estación), o su fantasma, a menos de [spacing] de [at].
func _crowded(at: Vector3, spacing: float) -> bool:
	var placed := get_tree().get_nodes_in_group(GroundPlaceableTrait.PLACED_GROUP)
	placed.append_array(get_tree().get_nodes_in_group(BlueprintSite.GROUP).filter(
		func(node: Node) -> bool: return node is GroundSite))
	for node in placed:
		if node is Node3D and (node as Node3D).global_position.distance_to(at) < spacing:
			return true
	return false


## La vista previa: lo que se ve del objeto, todo translúcido.
func _make_ghost(scene: PackedScene) -> void:
	if _ghost != null:
		_ghost.queue_free()
	if _ghost_material == null:
		_ghost_material = StandardMaterial3D.new()
		_ghost_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_ghost_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_ghost_scene = scene
	_ghost = scene.instantiate() as Node3D
	add_child(_ghost)
	for node in _ghost.find_children("*", "GeometryInstance3D", true, false):
		var geometry := node as GeometryInstance3D
		geometry.material_override = _ghost_material
		geometry.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for node in _ghost.find_children("*", "Decal", true, false):
		(node as Decal).visible = false


func _place(data: ItemData, ground: GroundPlaceableTrait) -> void:
	if _cooldown > 0.0:
		return
	var hammer := hammer_item() == data
	if not hammer and _player.inventory.get_item_count(data) <= 0:
		notify(tr("SURV_NONE_LEFT") % data.get_display_name().to_lower())
		return
	if not _place_ok:
		notify(tr("SURV_CANT_PLACE"))
		return
	_cooldown = USE_COOLDOWN
	var parent: Node = _player.planet if _player.planet != null else get_tree().current_scene
	var ship: DynamicGridBody = _place_ship if is_instance_valid(_place_ship) else null
	if hammer and _leaves_ghost(data):
		GroundSite.lay(data, parent, ship, _place_xform)
		notify(tr("SITE_PLACED"))
		return
	if ground.plant(parent, ship, _place_xform) == null:
		return
	if not (hammer and BuildingSystem.free_build):
		_player.inventory.remove_item(data, 1)
	notify(tr("SURV_PLACED") % data.get_display_name())
