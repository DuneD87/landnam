extends PlanetaryBody
class_name PlayerController

## Controlador del jugador: crea sus partes, les reparte la entrada y ordena cada paso de física sobre un cuerpo
## planetario. Lo que hace cada una está en la suya: los nodos hijos (PlayerCombat, SurvivalActions...) y los
## componentes que no son nodos (PlayerWater, PlayerEquipment...).

## Comprobaciones seguidas de suelo listo antes de activar al jugador, y cada cuánto sondear.
## Varias confirmaciones evitan activar sobre una malla visual cuya colisión aún se hornea.
const GROUND_READY_CONFIRMATIONS := 3
const GROUND_READY_POLL_INTERVAL := 0.1
## Tope de espera de suelo: si se agota (p. ej. guardado en el aire, o terreno que no carga) se
## activa igual y el jugador cae con normalidad, en vez de quedar congelado esperando un suelo
## que no existe bajo sus pies. Un spawn normal confirma suelo mucho antes de este tope.
const GROUND_READY_TIMEOUT := 15.0

## Lo que se le oye a cada paso, para el oído de las criaturas (ver get_noise): 1 = corriendo.
const NOISE_STILL := 0.15
const NOISE_CROUCH := 0.25
const NOISE_WALK := 0.5
const NOISE_SPRINT := 1.3
## Por debajo de esta velocidad (m/s) está quieto, para el ruido.
const STILL_SPEED := 0.3
## Lo que se le ve agachado, para la vista de las criaturas (ver get_visibility).
const VISIBILITY_CROUCH := 0.6
## Hasta dónde llega E a un animal pequeño muerto (m, de los pies al centro del cadáver).
const SMALL_CORPSE_REACH := 2.5

const data = preload("res://scripts/items/item_data.gd")
@onready var movement: Movement = $Movement
@onready var health_component: HealthComponent = $HealthComponent
@onready var camera_controller: CameraController = $CameraController
@onready var camera: Camera3D = $CameraPivot/PitchPivot/Camera3D
@onready var animation_controller: AnimationController = $AnimationController
@onready var free_flight_controller: FreeFlightController = $FreeFlightController
@onready var player_model: Node3D = $PlayerModel
@onready var action_controller: ActionController = $ActionController
@onready var inventory: Inventory = $Inventory
@onready var inventory_ui: InventoryUI = $InventoryUI
@onready var character_window: CharacterWindow = $CharacterWindow
@onready var hotbar: Hotbar = $Hotbar
@onready var building_system: BuildingSystem = $BuildingSystem
@onready var build_preview: BuildPreview = $BuildPreview
@onready var collision_shape: CollisionShape3D = $CollisionShape3D
@onready var build_menu: BuildMenu = $BuildMenu
@onready var step_up: StepUpSystem = $StepUpSystem

## Las partes del jugador que no son nodos: cada una lleva lo suyo y mueve este cuerpo.
var aim: PlayerAim = PlayerAim.new(self)
var placement: PlayerPlacement = PlayerPlacement.new(self)
var hammer: HammerControls = HammerControls.new(self)
var equipment: PlayerEquipment = PlayerEquipment.new(self)
var worn_materials: WornMaterials = WornMaterials.new(self)
var water: PlayerWater = PlayerWater.new(self)
var platform: PlayerPlatform = PlayerPlatform.new(self)
var gaits: PlayerGaits = PlayerGaits.new(self)
var torch: PlayerTorch = PlayerTorch.new(self)
var cannon: PlayerCannon = PlayerCannon.new(self)
var first_person_body: FirstPersonBody = FirstPersonBody.new(self)
var cinematic: NewGameCinematic = NewGameCinematic.new(self)
var _save_data: PlayerSaveData = PlayerSaveData.new(self)

var ship_spawn_menu: ShipSpawnMenu
var grid_manipulator_menu: GridManipulatorMenu
var world_map_ui: WorldMapUI
## Arriba a la derecha: el mapa alrededor, la estación, la hora y la altura (ver Minimap).
var minimap: Minimap
var debug_stats: DebugStats
## Aplica la apariencia de GameManager.character al PlayerModel (ver CharacterAppearanceRig).
var appearance_rig: CharacterAppearanceRig
## Combate cuerpo a cuerpo y a distancia, esquivas, objetivo fijado y muerte (ver PlayerCombat).
var combat: PlayerCombat
## Hambre, sed, descanso, cordura, oxígeno y temperatura (los enseña la barra rápida).
var needs: SurvivalNeeds
## La mirada del abismo: paraliza, lleva la cámara y vacía la cordura (Cthulhu).
var abyss_stare: AbyssStare
## Lo que hace la cordura baja: susurros, sombras, pasos y fieras que no están.
var sanity_effects: SanityEffects
## Nivel, experiencia y atributos (ver Progression).
var progression: Progression
## Descanso en lechos y aceleración temporal mientras se duerme.
var resting: RestController
## Sentado en el trono, mandando a los colonos (ThroneView).
var throne_view: ThroneView
## Hablar con los aldeanos de los poblados.
var villager_chat: VillagerChat
## El diario de encargos (L): QuestJournal.
var quest_journal: QuestJournal
## Las órdenes al grupo que lo acompaña (la rueda de group_orders).
var group_command: GroupCommand
## Comer, beber, despellejar y las hogueras.
var survival: SurvivalActions
var fishing: PlayerFishing
var sailing: PlayerSailing
## A caballo (docs/horses.md).
var riding: PlayerRiding
## Viaje rápido de depuración desde el mapa (FastTravel, "fasttravel on").
var fast_travel: FastTravel
## El círculo de lo que va a allanar la azada (ver TerrainLeveling).
var hoe_preview: HoePreview
## El replanteo de las calzadas trazadas con el pico o el martillo en la mano (RoadGuide).
var road_guide: RoadGuide
## El campo a mano: el modo de la azada, arar, sembrar, regar y cosechar.
var farming: PlayerFarming
## La cerca con el martillo (B → Cercas).
var fencing: PlayerFencing
## Las obras (blueprints colocados por construir): apuntarlas, aportarles material y martillearlas.
var site_builder: SiteBuilder
var placed_remover: PlacedRemover
## Trepar por paredes que no se pueden andar y coronarlas (ver ClimbController).
var climb: ClimbController
## Andar y correr en todas direcciones, y agacharse (ver Locomotion).
var locomotion: Locomotion

@export var main_menu: Control
@export var spawn_point: Marker3D
@export var start_first_person: bool = false
@export var animator_tree: AnimationTree
@export var mouse_sensitivity: float = 0.002
@export var invert_y: bool = false

@export var swimming_pitch_angle: float = 90.0
@export var swimming_rotation_speed: float = 5.0
## Profundidad de agua (m) a la que se empieza a nadar. Se compara contra el origen del cuerpo, que
## en third_person_player.tscn está en los PIES (cápsula de 1.81 m centrada en y = 0.901), así que
## este número es literalmente cuánta agua hay que tener encima. A 1.0 se nadaba con el agua por la
## cintura, en calma y sin que llegara ninguna ola: se leía como que el nado se adelantaba al oleaje.
@export var swimming_offset: float = 1.45

@export var ray_distance: float = 8.0
## Lo que apunta el jugador: el mundo, los cuerpos y lo que se trepa sin chocar (para quitar una
## escala con el martillo).
@export_flags_3d_physics var ray_collision_mask: int = PhysicsLayers.WORLD | PhysicsLayers.BODIES \
	| PhysicsLayers.CLIMBABLE

@export var float_depth := 1.0
@export var surface_stiffness := 10.0
@export var surface_damping := 5.0
@export var max_correction_speed := 8.0

@export var cinematic_duration: float = 16.0
@export var cinematic_ease: Tween.EaseType = Tween.EASE_OUT
@export var cinematic_trans: Tween.TransitionType = Tween.TRANS_CUBIC

@export var entity_id: String = "player"
var save_category: String = "player"

var mouse_captured := true
var free_flight_enabled := false
var current_animation: AnimationController.Anim = AnimationController.Anim.IDLE

var equiped_weapon: ItemData
var right_hand_equipped: bool = false
var loadout: PlayerLoadout
var is_holding_atack: bool = false

var input_enabled: bool = false
## Entrando en partida o cargando, hasta que el suelo tiene colisión (_activate_player): el cuerpo
## se queda quieto aunque haya un menú abierto, o caería a través del terreno.
var _awaiting_ground := false


func _ready() -> void:
	add_to_group(GameManager.SAVEABLE_GROUP)
	add_to_group("player")
	GameManager.register_player(self)
	GameManager.state_changed.connect(_on_game_state_changed)
	hotbar.visible = GameManager.current_state == GameManager.State.PLAYING
	hotbar.set_process_unhandled_input(hotbar.visible)
	hotbar.selection_changed.connect(equipment.on_hotbar_selected)
	hotbar.offhand_toggled.connect(equipment.toggle_offhand)
	building_system.set_equipped_item_hooks(equipment.held_item, equipment.consume_held)
	movement.landed.connect(take_fall_hit)
	health_component.died.connect(_on_player_died)
	action_controller.voxel_mined.connect(_on_voxel_mined)
	free_flight_enabled = true
	visible = false
	collision_shape.disabled = true
	# Los muebles de las casas (los bancos de la iglesia) solo chocan con el jugador.
	collision_layer |= PhysicsLayers.PLAYER_BODY
	collision_mask |= PhysicsLayers.FURNITURE | PhysicsLayers.CREATURE_BODY
	_create_build_menus()
	_create_systems()
	_create_map()

	capture_mouse(false)
	water.sampler = WaterHeightSampler.new()
	add_child(water.sampler)
	inventory.clear()
	'
	inventory.add_item(ItemCatalog.get_item(&"firstage_skin_boots"), 1)
	inventory.add_item(ItemCatalog.get_item(&"firstage_skin_hands"), 1)
	inventory.add_item(ItemCatalog.get_item(&"firstage_skin_pants"), 1)
	inventory.add_item(ItemCatalog.get_item(&"firstage_skin_chest"), 1)
	inventory.add_item(ItemCatalog.get_item(&"firstage_skin_hood"), 1)
	# Los dos atuendos de la Edad de Piedra, para probarlos.
	for armor_id in [&"fur_mantle", &"fur_loincloth", &"fur_mittens", &"fur_moccasins",
			&"hide_tunic", &"hide_trousers", &"hide_mittens", &"hide_boots"]:
		inventory.add_item(ItemCatalog.get_item(armor_id), 1)
	inventory.add_item(ItemCatalog.get_item(&"stone_axe_01"), 1)
	inventory.add_item(ItemCatalog.get_item(&"stone_pickaxe_01"), 1)
	inventory.add_item(ItemCatalog.get_item(&"stone_hammer_01"), 1)
	inventory.add_item(ItemCatalog.get_item(&"seax"), 1)
	# Armas para plantar cara a la fauna hostil: una de cada familia y su munición.
	for weapon_id in [&"iron_sword", &"battle_axe", &"iron_mace", &"greatsword", &"great_axe", &"war_hammer",
			&"hunting_bow", &"slingshot"]:
		inventory.add_item(ItemCatalog.get_item(weapon_id), 1)
	inventory.add_item(ItemCatalog.get_item(&"spear"), 3)
	for shield_id in [&"iron_shield", &"heater_shield"]:
		inventory.add_item(ItemCatalog.get_item(shield_id), 1)
	inventory.add_item(ItemCatalog.get_item(&"arrow"), 40)
	inventory.add_item(ItemCatalog.get_item(&"wood_01"), 100)
	inventory.add_item(ItemCatalog.get_item(&"stone_01"), 100)'
	_connect_inventory()
	# El cuerpo del jugador no pasa por el equipamiento: se registra aquí para que también
	# reciba el sol si su malla usa un material planetario.
	worn_materials.register(player_model)
	appearance_rig = CharacterAppearanceRig.new()
	appearance_rig.name = "AppearanceRig"
	player_model.add_child(appearance_rig)
	# The body comes from the rig; until a character is created or loaded it is the default one.
	appearance_rig.apply(GameManager.character.appearance if GameManager.character else CharacterAppearance.new())
	camera_controller.first_person_changed.connect(first_person_body.on_view_changed)
	if camera_controller.first_person:
		first_person_body.on_view_changed(true)
	var btnSave := main_menu.find_child("btnSaveGame")
	btnSave.visible = false
	_choose_start_planet()


## El menú de bloques, los de barcos y grids, y lo que se coloca con ellos.
func _create_build_menus() -> void:
	build_menu.setup(building_system, inventory)
	building_system.site_placed.connect(func() -> void: hotbar.notify(tr("SITE_PLACED")))
	build_menu.closed.connect(capture_mouse.bind(true))
	build_menu.well_requested.connect(placement.place_well)
	build_menu.house_requested.connect(placement.place_house)
	build_menu.road_requested.connect(placement.trace_road)
	build_menu.wall_requested.connect(placement.trace_wall)
	ship_spawn_menu = ShipSpawnMenu.new()
	ship_spawn_menu.spawn_requested.connect(placement.spawn_ship)
	add_child(ship_spawn_menu)
	grid_manipulator_menu = GridManipulatorMenu.new()
	grid_manipulator_menu.load_requested.connect(placement.place_blueprint)
	grid_manipulator_menu.notice.connect(hotbar.notify)
	grid_manipulator_menu.closed.connect(capture_mouse.bind(true))
	add_child(grid_manipulator_menu)
	grid_manipulator_menu.setup(building_system, inventory)
	placement.create_placers()
	hammer.create_radial()


## Los nodos que llevan cada cosa que hace el jugador. El orden importa: la entrada, los procesos y lo que
## unos toman de otros al prepararse.
func _create_systems() -> void:
	debug_stats = DebugStats.new()
	add_child(debug_stats)
	combat = _add_system(PlayerCombat.new())
	loadout = _add_system(PlayerLoadout.new(), "Loadout")
	equipment.sync_armor()
	needs = _add_system(SurvivalNeeds.new(), "SurvivalNeeds")
	abyss_stare = _add_system(AbyssStare.new(), "AbyssStare")
	sanity_effects = _add_system(SanityEffects.new(), "SanityEffects")
	progression = _add_system(Progression.new(), "Progression")
	progression.leveled_up.connect(_on_leveled_up)
	hotbar.track_progression(progression)
	survival = _add_system(SurvivalActions.new(), "SurvivalActions")
	fishing = _add_system(PlayerFishing.new())
	sailing = _add_system(PlayerSailing.new())
	riding = _add_system(PlayerRiding.new())
	fast_travel = FastTravel.new()
	hoe_preview = HoePreview.new()
	road_guide = RoadGuide.new()
	farming = PlayerFarming.new()
	fencing = PlayerFencing.new()
	site_builder = SiteBuilder.new()
	placed_remover = PlacedRemover.new()
	# Estos se preparan antes de entrar en el árbol.
	for system in [fast_travel, hoe_preview, road_guide, farming, fencing, site_builder, placed_remover]:
		system.setup(self)
		add_child(system)
	climb = _add_system(ClimbController.new())
	locomotion = _add_system(Locomotion.new(), "Locomotion")
	resting = _add_system(RestController.new(), "RestController")
	throne_view = _add_system(ThroneView.new(), "ThroneView")
	villager_chat = _add_system(VillagerChat.new(), "VillagerChat")
	quest_journal = _add_system(QuestJournal.new(), "QuestJournal")
	group_command = _add_system(GroupCommand.new(), "GroupCommand")
	gaits.setup()


## Cuelga [system] del jugador y lo prepara. Sin [system_name], se lo pone él.
func _add_system(system: Node, system_name := "") -> Node:
	if system_name != "":
		system.name = system_name
	add_child(system)
	system.call(&"setup", self)
	return system


func _create_map() -> void:
	world_map_ui = WorldMapUI.new()
	world_map_ui.setup(self)
	world_map_ui.closed.connect(capture_mouse.bind(true))
	add_child(world_map_ui)
	minimap = Minimap.new()
	minimap.setup(self)
	add_child(minimap)


func _connect_inventory() -> void:
	inventory_ui.setup(inventory, character_window, hotbar)
	inventory_ui.crafter = self
	inventory_ui.set_vitals(health_component, combat.stamina, needs)
	inventory_ui.set_progression(progression)
	inventory_ui.drop_requested.connect(_on_inventory_drop)
	inventory_ui.use_requested.connect(survival.use_item.bind(true))
	# Cerrada con el aspa (o con su propio Escape) devuelve el ratón al juego.
	inventory_ui.closed.connect(func() -> void:
		if GameManager.current_state == GameManager.State.PLAYING:
			capture_mouse(true))
	character_window.equipment_changed.connect(equipment.on_equipment_changed)


## Si hay partida guardada, el SpawnPoint se adelanta a la posición guardada del jugador antes de
## usarlo, para que el terreno empiece a streamearse ahí y el planeta elegido sea el correcto.
func _choose_start_planet() -> void:
	if not spawn_point:
		return
	spawn_point.add_to_group("floating_origin")
	# Conserva el planeta de nueva partida ANTES de que Continuar mueva el marcador a un save
	# que puede estar en otro planeta. El punto concreto se sortea al comenzar la cinemática.
	cinematic.new_game_planet = nearest_planet_to(spawn_point.global_position)
	GameManager.apply_saved_spawn_point("", spawn_point)
	if planets and planets.get_child_count() > 0:
		planet = nearest_planet_to(spawn_point.global_position)
		water.follow_planet(planet)


## Lo excavado entra solo en el inventario; lo que no cabe cae donde se ha picado.
func _on_voxel_mined(item_id: StringName, amount: int, point: Vector3) -> void:
	Progression.reward(self, &"dig")
	var item_data := ItemCatalog.get_item(item_id)
	if item_data:
		var up := -gravity_direction.normalized()
		var left := DroppedItem.give(self, item_data, amount, point + up * 0.3, up)
		if left > 0:
			DroppedItem.spawn_at(self, item_data, left, point + up * 0.4, -up)


## Lo que se arrastra fuera del inventario cae al suelo, delante.
func _on_inventory_drop(data: ItemData, quantity: int) -> void:
	DroppedItem.spawn(self, data, quantity, gravity_direction)


func capture_mouse(capture: bool) -> void:
	mouse_captured = capture
	Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED if capture else Input.MOUSE_MODE_VISIBLE)


## Reposiciona a mano el CameraPivot (top_level) tras un rebase de FloatingOrigin.
func shift_origin(offset: Vector3) -> void:
	var pivot: Node3D = camera_controller.camera_pivot
	pivot.global_position -= offset
	# En primera persona la cámara va suelta, incluso si se cargó en vuelo libre.
	if camera.top_level:
		camera.global_position -= offset
	pivot.reset_physics_interpolation()

	# La transform cacheada de la plataforma vive en el marco pre-rebase; desplázala
	# también o PlayerPlatform.carry le aplicaría un salto de 'offset' extra al jugador.
	if platform.is_aboard():
		platform.prev_xform.origin -= offset
	if climb != null:
		climb.shift_origin(offset)


## El cadáver más cercano que se puede despiezar o saquear: un animal grande muerto (NPCController,
## a menos de [max_dist]) o uno pequeño (FaunaCorpse, a menos de SMALL_CORPSE_REACH) cuya especie
## dé algo.
func _find_nearby_corpse(max_dist: float = 4.0) -> Node3D:
	var best: Node3D = FaunaCorpse.nearest(global_position, SMALL_CORPSE_REACH)
	var best_dist := global_position.distance_to(best.global_position) if best != null else INF
	for node in get_tree().get_nodes_in_group("npc"):
		if not is_instance_valid(node):
			continue
		var npc := node as NPCController
		if npc == null or not npc.is_dead:
			continue
		var dist := global_position.distance_to(npc.global_position)
		if dist <= max_dist and dist < best_dist:
			best = npc
			best_dist = dist
	return best


## Lo que está haciendo en combate, para las criaturas que pelean con él (CombatRead).
func get_combat_situation() -> StringName:
	return combat.get_situation() if combat != null else &""


## Lo que se le oye, para el oído de las criaturas (Perception escala su hearing_range): todo
## corriendo, más esprintando, la mitad andando, poco agachado y casi nada quieto.
func get_noise() -> float:
	if movement.velocity.length() < STILL_SPEED:
		return NOISE_STILL
	if locomotion != null and locomotion.crouching:
		return NOISE_CROUCH
	if movement.is_sprinting:
		return NOISE_SPRINT
	return NOISE_WALK if movement.walking else 1.0


## Lo que se le ve, para la vista de las criaturas (Perception escala su vision_range).
func get_visibility() -> float:
	return VISIBILITY_CROUCH if locomotion != null and locomotion.crouching else 1.0


func can_perform_action() -> bool:
	return not (
		(resting != null and resting.is_open()) or
		(throne_view != null and throne_view.is_open()) or
		(villager_chat != null and villager_chat.is_open()) or
		(riding != null and riding.is_active()) or
		combat.is_busy() or
		climb.is_active() or
		action_controller.is_attacking or
		movement.is_running or
		movement.is_sprinting or
		movement.is_swimming or
		movement.is_falling or
		inventory_ui.visible
	)


func _on_game_state_changed(new_state: GameManager.State) -> void:
	print("[Player] State changed to: %s" % GameManager.State.keys()[new_state])
	hotbar.visible = new_state == GameManager.State.PLAYING
	hotbar.set_process_unhandled_input(hotbar.visible)
	match new_state:
		GameManager.State.MENU:
			input_enabled = false
			var btnSave := main_menu.find_child("btnSaveGame")
			btnSave.visible = false
			var btnStartGame := main_menu.find_child("btnStartGame")
			btnStartGame.visible = true
		GameManager.State.CINEMATIC:
			input_enabled = false
			if GameManager.character:
				appearance_rig.apply(GameManager.character.appearance)
			cinematic.play()
		GameManager.State.PLAYING:
			var btnSave := main_menu.find_child("btnSaveGame")
			btnSave.visible = true
			var btnStartGame := main_menu.find_child("btnStartGame")
			btnStartGame.visible = false
			_activate_player()


## El golpe de parar una caída a [impact_speed] (m/s): al aterrizar, o al agarrarse a una pared en
## el aire (ClimbController).
func take_fall_hit(impact_speed: float) -> void:
	var damage := health_component.take_fall_damage(impact_speed)
	FallInjury.roll(combat.status, combat.body_damage, impact_speed, damage)


func _on_leveled_up(level: int) -> void:
	hotbar.notify(tr("LEVEL_UP") % level)


func _on_player_died() -> void:
	# La caída, el cartel de HAS MUERTO y la reaparición los lleva PlayerCombat (_on_died).
	if riding != null:
		riding.release()
	if world_map_ui != null:
		world_map_ui.mark_last_death()
	print("[Player] Died — impact or damage")


func _process(delta: float) -> void:
	water.advance_time(delta)
	torch.publish_light(delta)
	aim.update()
	placement.update()
	gaits.update_path_pace(delta)


## Si se está colocando un blueprint o trazando una calzada o una muralla: el clic y la rueda son suyos.
func is_placing() -> bool:
	return placement.is_active()


# --- Partida guardada (GameManager; ver PlayerSaveData) ------------------------------------------------

func prepare_save() -> void:
	_save_data.prepare_save()


func prepare_restore() -> void:
	_save_data.prepare_restore()


func get_save_data() -> Dictionary:
	return _save_data.capture()


func restore_save_data(save: Dictionary) -> void:
	_save_data.restore(save)


func post_restore() -> void:
	_save_data.post_restore()


func _activate_player(flying := false) -> void:
	free_flight_enabled = flying
	free_flight_controller.enabled = flying
	collision_shape.disabled = flying
	visible = true
	player_model.visible = not flying
	water.reset_pitch()
	locomotion.reset()
	# Partida nueva: el muñeco se prepara al empezar (si nada cambió, no cuesta nada).
	character_window.refresh()

	update_nearest_planet()
	if planet:
		gravity_direction = planet.get_gravity_direction(global_position)
		up_direction = -gravity_direction

	var confirmations := 0
	var waited := 0.0
	_awaiting_ground = true
	while not flying and confirmations < GROUND_READY_CONFIRMATIONS and waited < GROUND_READY_TIMEOUT:
		await get_tree().create_timer(GROUND_READY_POLL_INTERVAL).timeout
		waited += GROUND_READY_POLL_INTERVAL
		confirmations = confirmations + 1 if is_ground_ready() else 0
	_awaiting_ground = false
	mouse_captured = true
	input_enabled = true
	Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)


@export var walk_anim_rate: float = 1.2


func is_mouse_captured() -> bool:
	return Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED


func _can_toggle_weapon() -> bool:
	return input_enabled and mouse_captured and not inventory_ui.visible \
		and not _is_text_field_focused() and not placement.is_active() \
		and not climb.is_active() and not hammer.radial.is_open() \
		and not ship_spawn_menu.visible and not grid_manipulator_menu.visible \
		and not build_menu.visible and not world_map_ui.visible \
		and not combat.channels.upper_busy() and combat.state == PlayerCombat.State.IDLE \
		and not (platform.is_aboard() and platform.body.movement_type == DynamicGridBody.MovementType.BOAT)


## Reparte cada evento por orden: las pantallas que se quedan la entrada, Escape, los menús que se abren con una
## tecla, lo que se está colocando, la cámara, el martillo y, al final, lo que hace el personaje.
func _input(event: InputEvent) -> void:
	# La creación gestiona su Escape; durante el descenso no se puede activar el movimiento
	# abriendo/cerrando el menú de pausa antes de llegar al suelo.
	if GameManager.current_state in [GameManager.State.CHARACTER_CREATION, GameManager.State.CINEMATIC]:
		return
	# Las pantallas de opciones y de partidas se cierran con su propio Escape.
	if OptionsScreen.is_open() or SavesScreen.is_open():
		return
	# El trono lleva su entrada (ThroneView).
	if throne_view != null and throne_view.is_open():
		return
	if resting != null and resting.is_open():
		if event.is_action_pressed("ui_cancel") or event.is_action_pressed("action"):
			resting.close()
			get_viewport().set_input_as_handled()
		return
	if villager_chat != null and villager_chat.is_open():
		if (event.is_action_pressed("ui_cancel") or event.is_action_pressed("action")) and not _is_text_field_focused():
			villager_chat.close()
			get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("ui_cancel") and _cancel():
		return

	if not input_enabled:
		return
	# Muerto no se hace nada hasta reaparecer (el menú de Escape sí, arriba). Paralizado por la mirada
	# del abismo, tampoco.
	if combat.is_dead() or is_transfixed():
		return

	if event.is_pressed() and not event.is_echo() and not is_placing() and _open_with_key(event):
		get_viewport().set_input_as_handled()
		return

	# Con el menú de grids, el de bloques o el mapa abiertos el ratón es de la UI: los clics que
	# van a sus botones (o que arrastran el mapa) no deben además colocar bloques ni girar la cámara.
	if grid_manipulator_menu.visible or build_menu.visible or world_map_ui.visible:
		return
	if event.is_action_pressed("toggle_weapon") and not event.is_echo() and _can_toggle_weapon():
		loadout.toggle_weapon()
		get_viewport().set_input_as_handled()
		return

	if placement.handle_input(event):
		return

	_look_around(event)

	# Andar o correr (Bloq Mayús por defecto): se queda puesto hasta volver a pulsarlo.
	if event.is_action_pressed("walk_toggle") and not _is_text_field_focused():
		movement.walking = not movement.walking

	if event.is_action_pressed("toggle_free_flight"):
		_toggle_free_flight()

	if building_system.build_mode and not is_placing():
		hammer.handle_input(event)

	# El cañón sí se dispara volando: es la forma cómoda de probar impactos contra barcos sin
	# tener que acercarse por tierra. Va ANTES del corte de vuelo libre, que apaga todo el input
	# de personaje de aquí abajo.
	if free_flight_enabled:
		if Input.is_action_just_pressed("attack_1") and not building_system.build_mode and not inventory_ui.visible \
				and cannon.is_held():
			cannon.begin_charge()
		return

	# Colocando un blueprint no se ataca, ni se recoge, ni se abre el inventario: el clic es
	# para confirmar. Input.is_action_just_pressed sigue viendo el clic ya consumido en los
	# eventos siguientes del mismo frame, así que el corte tiene que ser por modo. Trazando una
	# calzada, igual.
	if is_placing():
		return

	_act(event)


## Escape: cierra lo que haya abierto, de lo más inmediato a lo menos; sin nada, el menú de pausa. Devuelve true
## si el evento acaba ahí.
func _cancel() -> bool:
	if placement.handle_cancel():
		return true
	if hammer.radial and hammer.radial.is_open():
		hammer.radial.close()
		return true
	if build_menu.visible:
		build_menu.close()
		return true
	if inventory_ui.visible:
		inventory_ui.close()
		capture_mouse(true)
		return true
	if ship_spawn_menu and ship_spawn_menu.visible:
		ship_spawn_menu.toggle()
		capture_mouse(true)
		return true
	if grid_manipulator_menu and grid_manipulator_menu.visible:
		grid_manipulator_menu.close()
		capture_mouse(true)
		return true
	if world_map_ui and world_map_ui.visible:
		if world_map_ui.cancel_marker_edit():
			return true
		world_map_ui.close()
		capture_mouse(true)
		return true
	if is_mouse_captured():
		input_enabled = false
		main_menu.fade_in()
		capture_mouse(false)
	else:
		input_enabled = true
		main_menu.fade_out()
		capture_mouse(true)
	return false


## Las teclas que abren algo: el menú de bloques, los de barcos y grids, el mapa, el diario, los colonos y el
## silbido. Devuelve true si el evento acaba ahí; abrir una pantalla no lo consume.
func _open_with_key(event: InputEvent) -> bool:
	if _is_text_field_focused():
		return false
	if event.is_action_pressed("open_build_menu"):
		if build_menu.visible:
			build_menu.close()
		elif TerrainLeveling.levels(combat.weapon()) and _can_toggle_weapon():
			# Con la azada, B (o la cruceta arriba) cambia entre allanar y arar.
			farming.toggle_mode()
			return true
		elif equipment.holds_hammer():
			hammer.radial.close()
			build_menu.open()
			capture_mouse(false)
		elif event is InputEventJoypadButton and _can_toggle_weapon():
			loadout.toggle_weapon()
			return true
		else:
			hotbar.notify(tr("BUILD_NEED_HAMMER"))
	elif event.is_action_pressed("open_ship_menu"):
		ship_spawn_menu.toggle()
		capture_mouse(not ship_spawn_menu.visible)
	elif event.is_action_pressed("open_grid_menu"):
		grid_manipulator_menu.toggle(building_system.get_aimed_grid(aim.hit))
		capture_mouse(not grid_manipulator_menu.visible)
	elif event.is_action_pressed("world_map"):
		world_map_ui.toggle()
		capture_mouse(not world_map_ui.visible)
	elif event.is_action_pressed(QuestJournal.ACTION):
		quest_journal.toggle()
	elif event.is_action_pressed(ThroneView.REMOTE_ACTION) and is_mouse_captured():
		# Los colonos de la base desde cualquier sitio cerca de un trono (ThroneView.try_remote).
		throne_view.try_remote()
	elif event.is_action_pressed(PlayerRiding.CALL_ACTION) and is_mouse_captured():
		# El silbido: viene el caballo (o se queda el que te sigue).
		riding.call_horse()
	return false


func _look_around(event: InputEvent) -> void:
	player_model.visible = not free_flight_enabled
	if not free_flight_enabled:
		camera_controller._input(event)
	elif event is InputEventMouseMotion and mouse_captured:
		var sensitivity := mouse_sensitivity * SettingsManager.mouse_scale
		var pitch_sign := -1 if invert_y != SettingsManager.invert_y else 1
		free_flight_controller.delta_yaw += -event.screen_relative.x * sensitivity
		free_flight_controller.delta_pitch += -event.screen_relative.y * sensitivity * pitch_sign


func _toggle_free_flight() -> void:
	climb.cancel()
	riding.release()
	free_flight_enabled = !free_flight_enabled
	if free_flight_enabled:
		print("Free flight activado")
		free_flight_controller.orientation = Quaternion(camera.global_transform.basis)
	else:
		print("Free flight desactivado")


## Lo que hace el personaje: sus pantallas, montar, usar, pescar, pelear y las herramientas.
func _act(event: InputEvent) -> void:
	# I: el inventario solo, sin tapar el mundo. C: la pantalla de personaje entera. Tab: fabricar.
	if (event.is_action_pressed("inventory") or event.is_action_pressed("character_window")
			or event.is_action_pressed("crafting")) and not _is_text_field_focused():
		var which := InventoryUI.View.INVENTORY
		if event.is_action_pressed("character_window"):
			which = InventoryUI.View.CHARACTER
		elif event.is_action_pressed("crafting"):
			which = InventoryUI.View.CRAFTING
		inventory_ui.toggle(which)
		capture_mouse(not inventory_ui.visible)

	# A caballo: E desmonta; ni se usa nada, ni se pesca, ni se golpea.
	if riding.is_active():
		if riding.handle_input(event):
			get_viewport().set_input_as_handled()
		return

	if event.is_action_pressed("action") and not _is_text_field_focused() and not inventory_ui.visible and mouse_captured:
		_use_ahead()
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("ui_cancel") and visible:
		inventory_ui.close()

	if fishing.handle_input(event):
		get_viewport().set_input_as_handled()
		return

	# Golpes (también talar y picar), esquivas, apuntar y fijar objetivo. Lo que el combate no
	# consume (el cañón, las herramientas que no golpean) sigue abajo.
	if combat.input.handle(event):
		return
	# Lo que se come, se bebe o se planta desde la barra.
	if event.is_action_pressed("attack_1") and can_perform_action() and not building_system.build_mode \
			and survival.use_selected():
		return

	if Input.is_action_just_pressed("attack_1") and can_perform_action() and not building_system.build_mode \
			and right_hand_equipped:
		if cannon.is_held():
			cannon.begin_charge()
			return
		if !equiped_weapon.is_attack_animation:
			is_holding_atack = true
			return
		action_controller.handle_attack(camera, player_model.global_position - gravity_direction * 2.5)
	elif Input.is_action_just_released("attack_1"):
		is_holding_atack = false


## E: usa lo que se mira y, si no hay nada, el campo, la obra, la pared por la que trepar o el agua de delante.
func _use_ahead() -> void:
	# El input puede llegar antes del siguiente _process, tras girar la cámara: tanto el
	# obstáculo como el objetivo deben corresponder a la mirada de este instante.
	aim.update()
	var center := get_viewport().get_visible_rect().size * 0.5
	var target := UseTarget.aimed(self, camera.project_ray_origin(center),
		camera.project_ray_normal(center), aim.hit)
	# Trepando también se puede abrir una trampilla desde la escala.
	if climb.is_active() and not target is WoodenDoor:
		return
	# Dentro de un pozo siempre se apunta a él: empujando contra la pared o mirando una escala, la E
	# agarra para salir; si no, bebe.
	if target is Well and (water.in_well or (target as Well).in_shaft(global_position)) and climb.request_grab():
		return
	if target != null:
		# Si no se puede usar (por ejemplo, inventario lleno), no se usa otra cosa.
		UseTarget.use(self, target)
	elif not farming.use_ahead() and not site_builder.deposit() and not climb.request_grab():
		survival.drink_here()


## true si el foco está en un campo de texto (p. ej. el SpinBox del menú de barco), donde las
## teclas deben escribirse en vez de disparar acciones del jugador.
func _is_text_field_focused() -> bool:
	var focus := get_viewport().gui_get_focus_owner()
	return focus is LineEdit or focus is TextEdit


func _physics_process(delta: float) -> void:
	var _t0 := Time.get_ticks_usec()
	_physics_step(delta)
	DebugStats.report_cost(&"player:control", Time.get_ticks_usec() - _t0)


func _physics_step(delta: float) -> void:
	cannon.update(delta)
	# Sentado en el trono (o sentándose), el cuerpo no se mueve: lo pone ThroneView.
	if throne_view != null and throne_view.is_busy():
		camera_controller.update_camera_transform()
		return
	if resting != null and resting.is_sleeping():
		# El lecho lleva el cuerpo (RestController). Al despertar, que el barco no aplique de golpe
		# lo que se ha movido durante el sueño.
		if is_instance_valid(platform.body):
			platform.prev_xform = platform.body.global_transform
		camera_controller.update_camera_transform()
		return
	# Esperando a que el suelo de destino tenga colisión (al empezar o tras un viaje rápido): quieto.
	if _awaiting_ground:
		camera_controller.update_camera_transform()
		return
	# A caballo el cuerpo lo lleva la silla (PlayerRiding), también con un menú abierto.
	if riding != null and riding.is_active() and planet != null:
		riding.physics_update(delta)
		return
	# Bajo la mirada del abismo el cuerpo no responde: el paso sigue con el input en reposo y la vista
	# la lleva AbyssStare. Trepando se queda colgado donde está.
	if is_transfixed():
		if _body_runs_hands_off():
			_hands_off_step(delta)
		else:
			camera_controller.update_camera_rotation()
		return
	if not input_enabled or not mouse_captured:
		if _body_runs_hands_off():
			_hands_off_step(delta)
		elif not input_enabled and GameManager.current_state == GameManager.State.PLAYING:
			camera_controller.update_camera_transform()
		return

	if planets == null || planets.get_child_count() == 0:
		return

	var closest := nearest_planet_to(global_position)
	if closest != planet:
		planet = closest
		water.follow_planet(planet)
	building_system.current_planet = planet

	worn_materials.rebind()

	free_flight_controller.enabled = free_flight_enabled

	if free_flight_enabled:
		collision_shape.disabled = true
		camera_controller.camera_pivot.global_position = global_position
		update_free_flight(delta)
		water.update_swimming()
	else:
		if Input.is_action_pressed("left_ctrl") || (Input.is_action_pressed("left_shift") && building_system.build_mode):
			return
		collision_shape.disabled = false
		# Colocando un blueprint la rueda es suya: ni zoom, aunque el evento se consuma en _input
		# (esto es polling, no llega por evento).
		if not placement.is_active():
			if Input.is_action_just_released("camera_zoom_in"):
				camera_controller.camera_distance -= 1
				camera_controller.update_camera_transform()
			if Input.is_action_just_released("camera_zoom_out"):
				camera_controller.camera_distance += 1
				camera_controller.update_camera_transform()

		update_normal_movement(delta)


## Paralizado por la mirada del abismo (AbyssStare).
func is_transfixed() -> bool:
	return abyss_stare != null and abyss_stare.is_transfixed()


## Con el menú de pausa, la consola o una ventana abiertos el jugador no manda, pero el cuerpo
## sigue en el mundo: cae, nada y va con el barco. No al entrar en partida ni al reaparecer (el
## suelo aún no tiene colisión), muerto, trepando (se queda agarrado) ni en vuelo libre.
func _body_runs_hands_off() -> bool:
	return GameManager.current_state == GameManager.State.PLAYING and visible and planet != null \
		and not _awaiting_ground and not combat.is_dead() and not climb.is_active() \
		and not free_flight_enabled


## El paso normal con el input en reposo: sin dirección (use_ai_input sin ai_direction, que también
## para el esprint y salir del agua), sin salto y con la animación de quieto.
func _hands_off_step(delta: float) -> void:
	var ai_input := movement.use_ai_input
	var ai_direction := movement.ai_direction
	movement.use_ai_input = true
	movement.ai_direction = Vector3.ZERO
	movement.jump_blocked = true
	collision_shape.disabled = false
	update_normal_movement(delta)
	movement.use_ai_input = ai_input
	movement.ai_direction = ai_direction


func update_free_flight(delta: float) -> void:
	free_flight_controller.update_free_flight(delta, camera)
	velocity = free_flight_controller.velocity
	move_and_slide()


func rotate_toward_movement(input_dir: Vector3, delta: float) -> void:
	if input_dir.length() < 0.1:
		return
	# Esprintar solo va hacia delante, y agachado solo hay andar hacia delante: miran hacia donde
	# van. Si no, el cuerpo mira con la cámara y Locomotion pone el paso de lado o hacia atrás.
	if movement.is_sprinting or locomotion.crouching:
		rotate_toward_direction(project_on_gravity_plane(input_dir), delta, 8.0)
		return
	var target_dir := project_on_gravity_plane(-camera.global_transform.basis.z)
	# En primera persona brazos y arma tienen que ir a donde se mira.
	rotate_toward_direction(target_dir, delta, 8.0 if camera_controller.first_person else 3.0)


## La animación del paso: la que pide Movement, con lo que cambia lo que lleva en la mano.
func _pick_animation(run_animation: AnimationController.Anim, torch_up: bool) -> void:
	current_animation = movement.current_animation

	if right_hand_equipped && (action_controller.is_attacking || (is_holding_atack && !movement.is_running)):
		current_animation = equiped_weapon.attack_animation
	# Con la antorcha, el brazo en alto también andando, esprintando y agachado. Agachado, el de
	# quieto: el de correr bota al paso de la carrera.
	if run_animation == AnimationController.Anim.RUNNING_TORCH:
		if current_animation == AnimationController.Anim.WALK \
				or (locomotion.crouching and current_animation == AnimationController.Anim.RUNNING_TORCH):
			current_animation = AnimationController.Anim.WALK_TORCH
		elif current_animation == AnimationController.Anim.SPRINT:
			current_animation = AnimationController.Anim.SPRINT_TORCH
		if torch_up and current_animation == AnimationController.Anim.WALK_TORCH:
			current_animation = AnimationController.Anim.WALK_TORCH_FOCUS


## El paso a pie: el barco que lo lleva, el agua, trepar, andar o saltar, el combate, el giro del cuerpo y el
## deslizamiento contra el mundo, por ese orden.
func update_normal_movement(delta: float) -> void:
	platform.carry()
	gravity_direction = planet.get_gravity_direction(global_position)
	var on_platform := platform.is_aboard()

	if on_platform:
		var platform_up := platform.body.global_transform.basis.y.normalized()
		up_direction = platform_up
		gravity_direction = -up_direction
	else:
		up_direction = -gravity_direction

	movement.on_platform = on_platform and is_on_floor()

	var was_swimming = movement.is_swimming
	water.update_swimming()
	if movement.is_swimming and not movement.use_ai_input and Input.is_action_just_pressed("jump") \
			and water.try_haul_out():
		movement.is_swimming = false
	was_swimming = was_swimming && !movement.is_swimming
	# Trepando, el cuerpo lo lleva la escalada: sin gravedad, input de carrera ni combate.
	if climb.physics_update(delta):
		animation_controller.handle_animations(delta, current_animation, free_flight_enabled)
		camera_controller.fp_yaw_limit = FirstPersonBody.VIEW_GAP
		camera_controller.update_camera_rotation()
		return
	locomotion.pre_update()
	var idle_animation = AnimationController.Anim.IDLE if !right_hand_equipped else equiped_weapon.idle_animation
	var run_animation = AnimationController.Anim.RUN if !right_hand_equipped else equiped_weapon.running_animation
	# Con la antorcha alzada anda: ni corre ni esprinta (lo que eligió con walk_toggle vuelve después).
	var torch_up := torch.is_raise_held()
	var chosen_walk := movement.walking
	var chosen_brisk := movement.brisk_blocked
	if torch_up:
		movement.walking = true
		movement.brisk_blocked = true
	var input_dir = movement.handle_run_movement(delta, action_controller.is_attacking, gravity_direction, camera,
		idle_animation, run_animation)
	movement.handle_jump_movement(delta, planet.gravity_strength, gravity_direction, is_on_floor())
	movement.handle_idle_movement(delta, gravity_direction, is_on_floor(), planet.gravity_strength, velocity)
	_pick_animation(run_animation, torch_up)
	torch.update_ward(delta)
	torch.hold_left()

	combat.physics_update(delta, input_dir)
	first_person_body.update_square(delta)
	animation_controller.handle_animations(delta, current_animation, free_flight_enabled)
	locomotion.update(delta)
	movement.walking = chosen_walk
	movement.brisk_blocked = chosen_brisk
	velocity = combat.apply_motion(movement.velocity)
	velocity = combat.hit_react.apply_recoil(velocity, delta)

	if fishing.is_active():
		rotate_toward_direction(fishing.facing_direction(), delta, 8.0)
	elif combat.update_facing(delta, input_dir):
		pass
	elif movement.is_running || movement.is_sprinting:
		rotate_toward_movement(input_dir, delta)
	elif camera_controller.first_person:
		first_person_body.turn_in_place(delta)
	first_person_body.keep_view_in_front()

	if movement.is_swimming:
		water.apply_pitch(input_dir, delta)
		if !movement.is_running:
			water.apply_buoyancy(delta)
		water.apply_flow()

	if was_swimming:
		water.reset_pitch()

	if on_platform and is_on_floor():
		align_to_gravity(-platform.body.global_transform.basis.y.normalized(), 1.0)
	else:
		align_to_gravity(gravity_direction, delta)

	camera_controller.update_camera_rotation()

	if on_platform and is_on_floor() and not movement.is_jumping:
		var normal_comp := velocity.dot(up_direction)
		if normal_comp < 0.0:
			velocity -= up_direction * normal_comp

	var pre_slide_velocity := velocity
	move_and_slide()

	# Un escalón empezado se acaba de subir aunque al alzarse ya no pise el suelo: cortado a medias,
	# el cuerpo volvía a caer y lo intentaba otra vez (saltitos).
	if (is_on_floor() or step_up.is_stepping()) and not movement.is_swimming:
		step_up.try_step_up(delta, gravity_direction, pre_slide_velocity)

	platform.track(delta)
