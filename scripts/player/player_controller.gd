extends PlanetaryBody
class_name PlayerController

## Controlador del jugador: orquesta movimiento, cámara, nado/flotación, construcción, combate,
## inventario/equipamiento, la cinemática de entrada y el guardado/carga, sobre un cuerpo planetario.

const PLATFORM_ATTACH_DIST := 1.5
const PLATFORM_DETACH_DIST := 2.5
const PLATFORM_MAX_TILT_DEG := 75.0
const PLATFORM_DETACH_GRACE := 0.2
const NewGameLanding := preload("res://scripts/player/new_game_landing.gd")

## Comprobaciones seguidas de suelo listo antes de activar al jugador, y cada cuánto sondear.
## Varias confirmaciones evitan activar sobre una malla visual cuya colisión aún se hornea.
const GROUND_READY_CONFIRMATIONS := 3
const GROUND_READY_POLL_INTERVAL := 0.1
## Tope de espera de suelo: si se agota (p. ej. guardado en el aire, o terreno que no carga) se
## activa igual y el jugador cae con normalidad, en vez de quedar congelado esperando un suelo
## que no existe bajo sus pies. Un spawn normal confirma suelo mucho antes de este tope.
const GROUND_READY_TIMEOUT := 15.0

## Altura de la boca del cañón sobre el origen de PlayerModel, que está a ras de pies. Es la del
## centro de la cápsula del jugador (0.901 en third_person_player.tscn): la bala sale del pecho.
const MUZZLE_HEIGHT := 0.9
## Segundos manteniendo el gatillo para llegar al boquete máximo. La carga escala el RADIO, y el
## radio decide la energía, así que un disparo cargado del todo cuesta ~500 veces más que uno seco.
const CANNON_CHARGE_TIME := 3.0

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
@onready var collision_model: CollisionShape3D = $CollisionShape3D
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

var ship_spawn_menu: ShipSpawnMenu
var grid_manipulator_menu: GridManipulatorMenu
var world_map_ui: WorldMapUI
## Arriba a la derecha: el mapa alrededor, la estación, la hora y la altura (ver Minimap).
var minimap: Minimap
var blueprint_placer: BlueprintPlacer
## El trazado de una calzada (B → Calzadas), punto a punto.
var road_placer: RoadPlacer
var wall_placer: WallPlacer
## El trazado con el que se estaba (&"road" o &"wall"): aparcado al soltar el martillo o al colocar otra
## cosa, se vuelve a él con el martillo en la mano (_resume_trace). Esc dos veces lo descarta: el
## primero avisa y deja DISCARD_WINDOW ms para el segundo (_discard_until).
var _last_trace := &""
var _discard_until := 0
const DISCARD_WINDOW := 3000
## Rueda del martillo (clic derecho con el martillo en la mano).
var build_radial: BuildRadialMenu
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

var _ray_hit: Dictionary = {}

var _platform_body: DynamicGridBody = null
var _platform_prev_xform: Transform3D
var _platform_miss_time: float = 0.0

var current_water_time: float = 0.0
var water_sampler: WaterHeightSampler
## Suelo de la banquisa; se crea la primera vez que el jugador llega al mar helado.
var _sea_ice_floor: SeaIceFloor
var mouse_captured = true
var free_flight_enabled = false

## Gatillo del cañón: se carga mientras se mantiene y dispara al soltar. La acumulación va en
## _physics_process y no por eventos, para que funcione igual en vuelo libre, cuyo camino de input
## corta antes de llegar al ataque.
var _cannon_charging: bool = false
var _cannon_charge: float = 0.0
var current_swimming_pitch: float = 0.0
var current_animation = AnimationController.Anim.IDLE

var _water_surface_radius: float = 0.0
var _water_surface_center: Vector3 = Vector3.ZERO
## Corriente del agua en la posición del jugador, muestreada en _check_needs_swimming.
var _water_flow: Vector3 = Vector3.ZERO
## Si los pies estaban dentro del agua en la ultima comprobacion. El chapoteo va en el CRUCE de
## la lamina, no en el estado de nado, que empieza metro y medio mas abajo.
var _feet_in_water: bool = false

var equiped_weapon: ItemData
var right_hand_equipped: bool = false
var loadout: PlayerLoadout
var is_holding_atack: bool = false

## Materiales con iluminación planetaria que el jugador lleva encima (cuerpo, armaduras,
## herramienta en mano) y el nodo Planet en el que están dados de alta (no el loader).
## Ver _register_worn_node.
var _worn_planet_materials: Array[ShaderMaterial] = []
var _worn_materials_planet: Node = null

var input_enabled: bool = false
## Entrando en partida o cargando, hasta que el suelo tiene colisión (_activate_player): el cuerpo
## se queda quieto aunque haya un menú abierto, o caería a través del terreno.
var _awaiting_ground := false
var _cinematic_tween: Tween
var _new_game_planet: Node3D
var _cinematic_landing: Transform3D
var _cinematic_start_radius: float
## Primera persona: lo que se aparta la mirada del frente del cuerpo, quieto, antes de que este
## se gire (ver _turn_in_place), y si se está girando.
const FP_TURN_START := deg_to_rad(50.0)
var _fp_turning := false
## Primera persona: encara el cuerpo a la vista (FirstPersonSquare); se hace al entrar la primera
## vez. Entra y sale fundiéndose en FP_SQUARE_BLEND segundos.
var _fp_square: FirstPersonSquare
const FP_SQUARE_BLEND := 0.15
## Primera persona: lo más que se aparta la vista del frente del cuerpo. Si el cuerpo puede girar
## se le arrastra; si no, se para el ratón (ver _keep_view_in_front). Más allá, la cámara en la
## cabeza vería la espalda.
const FP_VIEW_GAP := deg_to_rad(90.0)
## Primera persona, rodando: lo que se ha quitado de la vista (ver hide_body_in_first_person), con
## cómo daba sombra cada pieza (-1: visible y sin sombra).
var _fp_hidden := {}
var _fp_body_hidden := false

func _perform_raycast() -> void:
	_ray_hit = {}
	if not camera or not camera.current:
		return
 
	var viewport := get_viewport()
	var screen_center := viewport.get_visible_rect().size * 0.5
	var space_state := get_world_3d().direct_space_state
 
	var player_rid: RID = get_rid()
 
	var cam_origin := camera.project_ray_origin(screen_center)
	var cam_dir := camera.project_ray_normal(screen_center)
	var extra := 0.0 if free_flight_enabled else camera.global_position.distance_to(global_position)
	var cam_end := cam_origin + cam_dir * (ray_distance + extra) 
	var cam_query := PhysicsRayQueryParameters3D.create(cam_origin, cam_end)
	cam_query.collision_mask = ray_collision_mask
	if player_rid.is_valid():
		cam_query.exclude = [player_rid]
 
	var cam_hit := space_state.intersect_ray(cam_query)
	var reference_pos := camera.global_position if free_flight_enabled else global_position
	# Una obra se apunta aunque detrás no haya nada; apuntándola, el martillo no pone ni quita bloques
	# sueltos: su clic es para la obra (SiteBuilder).
	if site_builder:
		site_builder.update_aim(cam_origin, cam_dir, ray_distance + extra, cam_hit, reference_pos, ray_distance)
	# Un colocable en la mano, o una puerta, se ponen también en lo construido de una obra; lo suelto por
	# construir se apunta con todo lo del martillo.
	var on_site := site_builder != null and site_builder.is_aiming() and not building_system.is_hand_prop() \
		and (not (building_system.is_prop_mode() or building_system.is_ground_mode()) or building_system.is_sail_mode() \
			or site_builder.on_single())
	# Con el martillo en modo quitar, lo plantado en el suelo (bebedero, trono...) que esté delante
	# del bloque apuntado es lo que se quita (PlacedRemover): sin resalte de bloque.
	if placed_remover:
		placed_remover.update_aim(cam_origin, cam_dir, cam_hit, reference_pos, ray_distance,
			not on_site and not is_placing() and not (fencing != null and fencing.active()))
		if placed_remover.is_aiming():
			building_system.clear_target()
			if not cam_hit.is_empty() and reference_pos.distance_to(cam_hit["position"]) <= ray_distance:
				_ray_hit = cam_hit
			return
	# Colocando un blueprint (barco, pozo, casa) el martillo no apunta: sin esto su ghost (el cubo, el
	# resalte de la celda) se veía junto al del blueprint.
	if is_placing():
		building_system.clear_target()
		return
	if fencing != null and fencing.active():
		# Con una cerca en el martillo, el rayo es para ella (PlayerFencing): ni bloques ni obras.
		building_system.clear_target()
		var near := not cam_hit.is_empty() and reference_pos.distance_to(cam_hit["position"]) <= ray_distance
		_ray_hit = cam_hit if near else {}
		fencing.aim(_ray_hit)
		return
	if survival.hammer_item() != null:
		# Con un objeto del suelo en el martillo (B → Objetos), tampoco: apunta SurvivalActions.
		building_system.clear_target()
		_ray_hit = cam_hit if not cam_hit.is_empty() and reference_pos.distance_to(cam_hit["position"]) <= ray_distance else {}
		return
	if on_site and not site_builder.clicks_single() and building_system.aim_site(site_builder.site, cam_origin, cam_dir, ray_distance + extra):
		return
	if cam_hit.is_empty() or on_site:
		if building_system.build_mode:
			building_system.clear_target()
		if on_site and not cam_hit.is_empty() and reference_pos.distance_to(cam_hit["position"]) <= ray_distance:
			_ray_hit = cam_hit
		return
 
	var hit_pos: Vector3 = cam_hit["position"]
	if reference_pos.distance_to(hit_pos) > ray_distance:
		if building_system.build_mode:
			building_system.clear_target()
		return
 
	_ray_hit = cam_hit
	if building_system.build_mode:
		var hit_normal: Vector3 = _ray_hit["normal"]
		var hit_collider: Object = _ray_hit["collider"]
		building_system.process_raycast(hit_collider, hit_normal, hit_pos, _ray_hit)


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


## La muerte vacía mochila y equipo en un único botín persistente, con la XP del nivel en curso
## (Progression.forfeit). Primero se resuelve el cursor: lo prestado de otro contenedor vuelve allí y
## lo propio vuelve al inventario.
func leave_death_loot() -> DeathLoot:
	if fishing != null:
		fishing.cancel()
	inventory_ui.close()
	# Lo que siguiera en la tumba anterior se pierde, aunque esta muerte sea con las manos vacías.
	DeathLoot.discard_previous(get_tree())
	var content: Array[InventoryItem] = []
	for i in inventory.max_slots:
		var item := inventory.take_at(i)
		if item != null:
			content.append(item)
	# Las mallas siguen en el cadáver durante la caída y el devorado; se retiran al reaparecer.
	for slot: EquipmentSlot in character_window.equipment_slots.values():
		if slot.has_item():
			# Primero la mochila, para poder recuperarla y equiparla antes del resto del botín.
			if slot.equipped_item.data.get_trait(InventoryExpansionTrait) != null:
				content.push_front(slot.equipped_item)
			else:
				content.append(slot.equipped_item)
			slot.clear()
	# El destino ya existe antes de que reducir la capacidad emita inventory_changed.
	var loot := DeathLoot.spawn(self, content, progression.forfeit() if progression != null else 0.0)
	character_window.inventory_capacity.sync()
	# Los accesos siguen asignados; no se simula una selección que pudiera reequipar objetos.
	hotbar.restore_selection(-1)
	building_system.select_placeable(null)
	_sync_hotbar_offhand()
	_sync_armor()
	_sync_build_mode()
	inventory.inventory_changed.emit()
	return loot
	
func capture_mouse(capture: bool):
	mouse_captured = capture
	Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED if capture else Input.MOUSE_MODE_VISIBLE)

## Da de alta en el planeta los materiales de iluminación planetaria de un nodo que el jugador
## pasa a llevar encima (armadura, herramienta) para que reciban sus parámetros de iluminación.
func _register_worn_node(node: Node) -> void:
	for mat in _collect_planet_materials(node):
		if not _worn_planet_materials.has(mat):
			_worn_planet_materials.append(mat)
			if _worn_materials_planet != null:
				_worn_materials_planet.register_planet_material(mat)


## Contrario de _register_worn_node: se llama ANTES de sacar el nodo del esqueleto.
func _unregister_worn_node(node: Node) -> void:
	for mat in _collect_planet_materials(node):
		_worn_planet_materials.erase(mat)
		if _worn_materials_planet != null:
			_worn_materials_planet.unregister_planet_material(mat)


## ShaderMaterials del subárbol que usan la iluminación planetaria, mirando override de nodo,
## overrides de superficie y los materiales propios de la malla (donde viven los de los .tscn
## de equipo). El uniform planet_position identifica el include de iluminación;
## también se admite light_direction para materiales antiguos.
func _collect_planet_materials(node: Node) -> Array[ShaderMaterial]:
	var found: Array[ShaderMaterial] = []
	for mesh in _find_mesh_instances(node):
		var candidates: Array[Material] = [mesh.material_override, mesh.material_overlay]
		for surface in mesh.get_surface_override_material_count():
			candidates.append(mesh.get_surface_override_material(surface))
			if mesh.mesh != null:
				candidates.append(mesh.mesh.surface_get_material(surface))
		for mat in candidates:
			var shader_mat := mat as ShaderMaterial
			if shader_mat == null or shader_mat.shader == null or found.has(shader_mat):
				continue
			for uniform in shader_mat.shader.get_shader_uniform_list():
				if uniform.name == "planet_position" or uniform.name == "light_direction":
					found.append(shader_mat)
					break
	return found


func _find_mesh_instances(node: Node) -> Array[MeshInstance3D]:
	var meshes: Array[MeshInstance3D] = []
	if node is MeshInstance3D:
		meshes.append(node as MeshInstance3D)
	for child in node.get_children():
		meshes.append_array(_find_mesh_instances(child))
	return meshes


## Traslada el registro de lo que lleva puesto al planeta actual. Los parámetros los actualiza cada
## planeta sobre su propia lista, así que al cambiar de planeta hay que rehacerlo o el equipo
## se quedaría iluminado con el centro y el sol del anterior. Mientras el planeta no haya
## terminado de cargar no hay a quién registrarse y se reintenta en el siguiente frame.
func _rebind_worn_materials() -> void:
	var core: Node = planet.planet if planet != null and is_instance_valid(planet) else null
	if core == _worn_materials_planet:
		return
	if _worn_materials_planet != null and is_instance_valid(_worn_materials_planet):
		for mat in _worn_planet_materials:
			_worn_materials_planet.unregister_planet_material(mat)
	_worn_materials_planet = core
	if core != null:
		for mat in _worn_planet_materials:
			core.register_planet_material(mat)


func equip_item(equip: bool, slot: ItemData.ArmorSlot, scene: PackedScene, data: ItemData, category: ItemData.Category) -> void:
	if slot == ItemData.ArmorSlot.BACK:
		var skeleton := player_model.get_node("Armature/Skeleton3D") as Skeleton3D
		if equip:
			var attachment := BackEquipment.attach(skeleton, scene, data, appearance_rig)
			if attachment != null:
				_register_worn_node(attachment)
		else:
			for child in skeleton.get_children():
				if child is BackEquipment and child.item_data.id == data.id:
					_unregister_worn_node(child)
					skeleton.remove_child(child)
					child.queue_free()
		return
	if equip:
		match category:
			ItemData.Category.TOOL when slot == ItemData.ArmorSlot.OFFHAND:
				# La antorcha en la izquierda: la derecha sigue con lo que lleve.
				var torch := scene.instantiate() as Node3D
				combat.attach_offhand_torch(torch)
				_register_worn_node(torch)
			ItemData.Category.TOOL, ItemData.Category.WEAPON:
				var item = scene.instantiate()
				loadout.equip(slot, item, data)
				_register_worn_node(item)
			ItemData.Category.ARMOR when data.is_shield():
				# El escudo no se viste: va en el antebrazo izquierdo (PlayerCombat).
				var shield := scene.instantiate() as Node3D
				combat.attach_shield(shield, data)
				_register_worn_node(shield)
			ItemData.Category.ARMOR:
				var item = scene.instantiate()
				item.item_data = ItemData.clone(data)
				player_model.get_node("Armature/Skeleton3D").add_child(item)
				# Made for the old scan; the rig fits it to this character's body.
				appearance_rig.dress(item, data.armor_slot == ItemData.ArmorSlot.HEAD)
				_register_worn_node(item)
	else:
		match category:
			ItemData.Category.TOOL when slot == ItemData.ArmorSlot.OFFHAND:
				var torch := combat.detach_offhand_torch()
				if torch != null:
					_unregister_worn_node(torch)
					torch.queue_free()
			ItemData.Category.TOOL, ItemData.Category.WEAPON:
				var equipped_child := loadout.unequip(slot)
				if equipped_child != null:
					_unregister_worn_node(equipped_child)
					equipped_child.queue_free()
			ItemData.Category.ARMOR when data.is_shield():
				var shield := combat.detach_shield()
				if shield != null:
					_unregister_worn_node(shield)
					shield.queue_free()
			ItemData.Category.ARMOR:
				var children = player_model.get_node("Armature/Skeleton3D").get_children()
				for child in children:
					if "item_data" in child and child.item_data:
						var remove_condition = data.armor_slot == ItemData.ArmorSlot.LEGS && child.item_data.armor_slot == ItemData.ArmorSlot.LEGS
						remove_condition = remove_condition || data.armor_slot == ItemData.ArmorSlot.CHEST && child.item_data.armor_slot == ItemData.ArmorSlot.CHEST
						remove_condition = remove_condition || data.armor_slot == ItemData.ArmorSlot.HEAD && child.item_data.armor_slot == ItemData.ArmorSlot.HEAD
						remove_condition = remove_condition || data.armor_slot == ItemData.ArmorSlot.HANDS && child.item_data.armor_slot == ItemData.ArmorSlot.HANDS
						remove_condition = remove_condition || data.armor_slot == ItemData.ArmorSlot.FEET && child.item_data.armor_slot == ItemData.ArmorSlot.FEET
						remove_condition = remove_condition || data.armor_slot == ItemData.ArmorSlot.CLOAK && child.item_data.armor_slot == ItemData.ArmorSlot.CLOAK

						if remove_condition:
							appearance_rig.undress(child)
							_unregister_worn_node(child)
							player_model.get_node("Armature/Skeleton3D").remove_child(child)
						
		
func on_equipment_changed(slot: ItemData.ArmorSlot, item: InventoryItem, equip: bool) -> void:
	var data = item.data
	var scene: PackedScene = load(item.data.scene_path)
	var category = data.category
	if category == ItemData.Category.TOOL || category == ItemData.Category.WEAPON || category == ItemData.Category.ARMOR:
		equip_item(equip, slot, scene, data, category)
	if slot == ItemData.ArmorSlot.CLOAK:
		# La mochila va encima de la capa: se aparta lo que abulta, o vuelve a la espalda.
		for child in player_model.get_node("Armature/Skeleton3D").get_children():
			if child is BackEquipment:
				child.fit_to_body(appearance_rig)
	if slot == ItemData.ArmorSlot.OFFHAND or slot == ItemData.ArmorSlot.PRIMARY:
		_sync_hotbar_offhand()
	loadout.refit()
	_sync_armor()
	_sync_build_mode()

func _on_hotbar_selection_changed(old_data: ItemData, new_data: ItemData) -> void:
	var new_is_equippable := new_data != null and (new_data.category == ItemData.Category.TOOL or new_data.category == ItemData.Category.WEAPON)

	var new_is_placeable := new_data != null and new_data.placeable

	if new_is_placeable:
		building_system.select_placeable(new_data)
		loadout.set_active(-1)
	elif new_is_equippable:
		building_system.select_placeable(null)
		_equip_from_hotbar(old_data, new_data)
	else:
		building_system.select_placeable(null)
		loadout.set_active(-1)

	_sync_build_mode()
	inventory.inventory_changed.emit()


## Se construye con el martillo en la mano (bloques) o con un colocable elegido en la barra. Se
## mira al cambiar la barra y al cambiar lo equipado, que también se puede hacer desde el muñeco.
func _sync_build_mode() -> void:
	var hammer := _holds_hammer()
	# Soltar el martillo (otro hueco de la barra, o desequiparlo) deja de colocar el blueprint: su
	# fantasma ya no se va al confirmar, se iría con el martillo.
	if not hammer and blueprint_placer != null and blueprint_placer.is_active():
		blueprint_placer.cancel()
	# Un trazado a medias no se pierde: se aparca y se sigue viendo (_resume_trace vuelve a él).
	if not hammer:
		_hold_traces()
	if building_system.is_prop_mode() and building_system.is_hand_prop() == hammer:
		building_system.select_placeable(null)
	building_system.set_build_mode(hammer or building_system.is_prop_mode())


func _holds_hammer() -> bool:
	var held := _get_right_hand_item()
	return held != null and held.tool_type == ItemData.ToolType.HAMMER


## Estados en los que el brazo izquierdo no sostiene en alto la antorcha: va con el cuerpo, como
## el de la derecha con la suya.
const LEFT_TORCH_LOOSE := [AnimationController.Anim.JUMP_START, AnimationController.Anim.JUMP_IDLE,
	AnimationController.Anim.JUMP_LAND, AnimationController.Anim.FALLING, AnimationController.Anim.SWIM,
	AnimationController.Anim.SWIM_IDLE, AnimationController.Anim.DEATH]
const LEFT_TORCH_RUNNING := [AnimationController.Anim.RUN, AnimationController.Anim.SPRINT,
	AnimationController.Anim.RUNNING_TORCH, AnimationController.Anim.SPRINT_TORCH]


## Con la antorcha en la izquierda, ese brazo en alto (los clips de la antorcha reflejados,
## Locomotion), con el de correr corriendo y esprintando; agachado, el de quieto, como en la derecha.
## Lo de la mano derecha sigue con su estado, y al golpear con ella la antorcha sigue en alto; en
## una tarea con las manos (despellejar), apuntando o lanzando, el brazo va con la animación.
func _hold_left_torch() -> void:
	var held := combat.holds_offhand_torch() and not combat.upper_busy() \
		and current_animation not in LEFT_TORCH_LOOSE
	var running: bool = current_animation in LEFT_TORCH_RUNNING and not locomotion.crouching
	animation_controller.overlay["bLeftTorch"] = 1.0 if held else 0.0
	animation_controller.overlay["bLeftTorchRun"] = 1.0 if running else 0.0


func _equip_from_hotbar(_old_data: ItemData, new_data: ItemData) -> void:
	if new_data == null:
		return
	var slot_type := ItemData.ArmorSlot.PRIMARY if new_data.category == ItemData.Category.WEAPON else ItemData.ArmorSlot.RIGHT_HAND
	var eq_slot := character_window.get_slot(slot_type)
	if eq_slot == null or not new_data.fits_slot(slot_type):
		return
	if eq_slot.has_item() and eq_slot.equipped_item.data.id == new_data.id:
		loadout.set_active(slot_type)
		return
	# Se toma primero una unidad real: su hueco permite devolver el equipo sustituido.
	# Si era parte de un montón y no cabe el anterior, se cancela sin perder ninguno.
	var source := -1
	for i in inventory.items.size():
		if inventory.items[i] != null and inventory.items[i].data.id == new_data.id:
			source = i
			break
	if source < 0:
		return
	var incoming := inventory.take_at(source, 1)
	var previous := eq_slot.equipped_item
	if previous != null and not inventory.can_insert(previous):
		inventory.put_at(source, incoming)
		return
	var returned := character_window.equip_item(eq_slot, incoming)
	if returned != null:
		inventory.insert(returned)
	inventory.inventory_changed.emit()


## Tecla de un escudo o una antorcha en la barra: si es lo que lleva en la izquierda, se lo quita;
## si no, se lo pone (y lo que llevara vuelve al inventario). La mano derecha no se toca, salvo si
## lleva esa antorcha: entonces la tecla la cambia de mano.
func _on_hotbar_offhand_toggled(data: ItemData) -> void:
	var eq_slot: EquipmentSlot = character_window.equipment_slots.get(ItemData.ArmorSlot.OFFHAND)
	if eq_slot == null:
		return
	if eq_slot.has_item() and eq_slot.equipped_item.data.id == data.id:
		# Sin sitio en el inventario (ni hueco ni montón de antorchas sin llenar) se queda puesto:
		# quitárselo lo perdería.
		if inventory.add_item(data, 1) == 0:
			character_window.unequip_item(eq_slot)
		return
	var right_slot: EquipmentSlot = character_window.equipment_slots.get(ItemData.ArmorSlot.RIGHT_HAND)
	var from_hand := right_slot != null and right_slot.has_item() and right_slot.equipped_item.data.id == data.id
	var source := -1
	var incoming: InventoryItem
	if not from_hand:
		for i in inventory.items.size():
			if inventory.items[i] != null and inventory.items[i].data.id == data.id:
				source = i
				break
		if source < 0:
			return
		incoming = inventory.take_at(source, 1)
	# La antorcha puede venir de un montón sin dejar hueco para el escudo sustituido.
	if eq_slot.has_item() and not inventory.can_insert(eq_slot.equipped_item):
		if incoming != null:
			inventory.put_at(source, incoming)
		return
	if from_hand:
		incoming = right_slot.equipped_item
		character_window.unequip_item(right_slot)
		current_animation = AnimationController.Anim.IDLE
	var returned = character_window.equip_item(eq_slot, incoming)
	if returned:
		inventory.insert(returned)
	inventory.inventory_changed.emit()


## El hueco de la barra con lo que lleva la otra mano se resalta.
func _sync_hotbar_offhand() -> void:
	var eq_slot: EquipmentSlot = character_window.equipment_slots.get(ItemData.ArmorSlot.OFFHAND)
	hotbar.set_offhand(eq_slot.equipped_item.data if eq_slot and eq_slot.has_item() else null)
	var primary := character_window.get_equipped_item(ItemData.ArmorSlot.PRIMARY)
	hotbar.set_primary(primary.data if primary != null else null)


## Lo que protege lo puesto en cada parte del cuerpo (Armor), para los golpes que le den ahí.
func _sync_armor() -> void:
	if combat != null and combat.body_damage != null:
		combat.body_damage.armor = Armor.table(character_window.get_armor_pieces())


func _unequip_right_hand() -> void:
	var eq_slot := character_window.get_slot(loadout.active_slot as ItemData.ArmorSlot)
	if eq_slot and eq_slot.has_item():
		if not inventory.can_insert(eq_slot.equipped_item):
			loadout.set_active(-1)
			return
		var unequipped = character_window.unequip_item(eq_slot)
		if unequipped:
			inventory.insert(unequipped)
			inventory.inventory_changed.emit()


func _get_right_hand_item() -> ItemData:
	return equiped_weapon if right_hand_equipped else null


## Consume el item equipado en la mano derecha (al colocar el prop que llevas en la mano):
## lo desequipa sin devolverlo al inventario.
func _consume_right_hand_item() -> bool:
	var eq_slot := character_window.get_slot(loadout.active_slot as ItemData.ArmorSlot)
	if eq_slot == null or not eq_slot.has_item():
		return false
	var unequipped = character_window.unequip_item(eq_slot)
	if unequipped:
		current_animation = AnimationController.Anim.IDLE
		return true
	return false
	
	
func _ready():
	add_to_group(GameManager.SAVEABLE_GROUP)
	add_to_group("player")
	GameManager.register_player(self)
	GameManager.state_changed.connect(_on_game_state_changed)
	hotbar.visible = GameManager.current_state == GameManager.State.PLAYING
	hotbar.set_process_unhandled_input(hotbar.visible)
	hotbar.selection_changed.connect(_on_hotbar_selection_changed)
	hotbar.offhand_toggled.connect(_on_hotbar_offhand_toggled)
	building_system.set_equipped_item_hooks(_get_right_hand_item, _consume_right_hand_item)
	movement.landed.connect(take_fall_hit)
	health_component.died.connect(_on_player_died)
	action_controller.voxel_mined.connect(_on_voxel_mined)
	free_flight_enabled = true
	visible = false
	collision_model.disabled = true
	# Los muebles de las casas (los bancos de la iglesia) solo chocan con el jugador.
	collision_layer |= PhysicsLayers.PLAYER_BODY
	collision_mask |= PhysicsLayers.FURNITURE | PhysicsLayers.CREATURE_BODY
	build_menu.setup(building_system, inventory)
	building_system.site_placed.connect(func() -> void: hotbar.notify(tr("SITE_PLACED")))
	build_menu.closed.connect(capture_mouse.bind(true))
	build_menu.well_requested.connect(_on_well_requested)
	build_menu.house_requested.connect(_on_house_requested)
	build_menu.road_requested.connect(_on_road_requested)
	build_menu.wall_requested.connect(_on_wall_requested)
	ship_spawn_menu = ShipSpawnMenu.new()
	ship_spawn_menu.spawn_requested.connect(_on_ship_spawn_requested)
	add_child(ship_spawn_menu)
	grid_manipulator_menu = GridManipulatorMenu.new()
	grid_manipulator_menu.load_requested.connect(_on_blueprint_load_requested)
	grid_manipulator_menu.notice.connect(hotbar.notify)
	grid_manipulator_menu.closed.connect(capture_mouse.bind(true))
	add_child(grid_manipulator_menu)
	grid_manipulator_menu.setup(building_system, inventory)
	blueprint_placer = BlueprintPlacer.new()
	blueprint_placer.aim_collision_mask = ray_collision_mask & ~PhysicsLayers.CLIMBABLE
	blueprint_placer.finished.connect(_set_scroll_consumers_enabled.bind(true))
	add_child(blueprint_placer)
	road_placer = RoadPlacer.new()
	road_placer.finished.connect(_set_scroll_consumers_enabled.bind(true))
	add_child(road_placer)
	wall_placer = WallPlacer.new()
	wall_placer.finished.connect(_set_scroll_consumers_enabled.bind(true))
	add_child(wall_placer)
	# Después de la cámara en el árbol: recibe la entrada antes que ella y se queda el ratón.
	build_radial = BuildRadialMenu.new()
	build_radial.option_chosen.connect(_on_build_radial_chosen)
	add_child(build_radial)
	building_system.build_mode_changed.connect(func(active: bool) -> void:
		if not active:
			build_radial.close())
	debug_stats = DebugStats.new()
	add_child(debug_stats)
	combat = PlayerCombat.new()
	add_child(combat)
	combat.setup(self)
	loadout = PlayerLoadout.new()
	loadout.name = "Loadout"
	add_child(loadout)
	loadout.setup(self)
	_sync_armor()
	needs = SurvivalNeeds.new()
	needs.name = "SurvivalNeeds"
	add_child(needs)
	needs.setup(self)
	abyss_stare = AbyssStare.new()
	abyss_stare.name = "AbyssStare"
	add_child(abyss_stare)
	abyss_stare.setup(self)
	sanity_effects = SanityEffects.new()
	sanity_effects.name = "SanityEffects"
	add_child(sanity_effects)
	sanity_effects.setup(self)
	progression = Progression.new()
	progression.name = "Progression"
	add_child(progression)
	progression.setup(self)
	progression.leveled_up.connect(_on_leveled_up)
	hotbar.track_progression(progression)
	survival = SurvivalActions.new()
	survival.name = "SurvivalActions"
	add_child(survival)
	survival.setup(self)
	fishing = PlayerFishing.new()
	add_child(fishing)
	fishing.setup(self)
	sailing = PlayerSailing.new()
	add_child(sailing)
	sailing.setup(self)
	riding = PlayerRiding.new()
	add_child(riding)
	riding.setup(self)
	fast_travel = FastTravel.new()
	fast_travel.setup(self)
	add_child(fast_travel)
	hoe_preview = HoePreview.new()
	hoe_preview.setup(self)
	add_child(hoe_preview)
	road_guide = RoadGuide.new()
	road_guide.setup(self)
	add_child(road_guide)
	farming = PlayerFarming.new()
	farming.setup(self)
	add_child(farming)
	fencing = PlayerFencing.new()
	fencing.setup(self)
	add_child(fencing)
	site_builder = SiteBuilder.new()
	site_builder.setup(self)
	add_child(site_builder)
	placed_remover = PlacedRemover.new()
	placed_remover.setup(self)
	add_child(placed_remover)
	climb = ClimbController.new()
	add_child(climb)
	climb.setup(self)
	locomotion = Locomotion.new()
	locomotion.name = "Locomotion"
	add_child(locomotion)
	locomotion.setup(self)
	resting = RestController.new()
	resting.name = "RestController"
	add_child(resting)
	resting.setup(self)
	throne_view = ThroneView.new()
	throne_view.name = "ThroneView"
	add_child(throne_view)
	throne_view.setup(self)
	villager_chat = VillagerChat.new()
	villager_chat.name = "VillagerChat"
	add_child(villager_chat)
	villager_chat.setup(self)
	quest_journal = QuestJournal.new()
	quest_journal.name = "QuestJournal"
	add_child(quest_journal)
	quest_journal.setup(self)
	group_command = GroupCommand.new()
	group_command.name = "GroupCommand"
	add_child(group_command)
	group_command.setup(self)
	_setup_gaits()
	world_map_ui = WorldMapUI.new()
	world_map_ui.setup(self)
	world_map_ui.closed.connect(capture_mouse.bind(true))
	add_child(world_map_ui)
	minimap = Minimap.new()
	minimap.setup(self)
	add_child(minimap)

	capture_mouse(false)
	water_sampler = WaterHeightSampler.new()
	add_child(water_sampler)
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
	character_window.equipment_changed.connect(on_equipment_changed)
	# El cuerpo del jugador no pasa por el equipamiento: se registra aquí para que también
	# reciba el sol si su malla usa un material planetario.
	_register_worn_node(player_model)
	appearance_rig = CharacterAppearanceRig.new()
	appearance_rig.name = "AppearanceRig"
	player_model.add_child(appearance_rig)
	# The body comes from the rig; until a character is created or loaded it is the default one.
	appearance_rig.apply(GameManager.character.appearance if GameManager.character else CharacterAppearance.new())
	camera_controller.first_person_changed.connect(_on_first_person_changed)
	if camera_controller.first_person:
		_on_first_person_changed(true)
	var btnSave := main_menu.find_child("btnSaveGame")
	btnSave.visible = false
	# Si hay partida guardada, el SpawnPoint se adelanta a la posición guardada del jugador antes de
	# usarlo, para que el terreno empiece a streamearse ahí y el planeta elegido sea el correcto.
	if spawn_point:
		spawn_point.add_to_group("floating_origin")
		# Conserva el planeta de nueva partida ANTES de que Continuar mueva el marcador a un save
		# que puede estar en otro planeta. El punto concreto se sortea al comenzar la cinemática.
		if planets:
			var nearest := INF
			for candidate in planets.get_children():
				var distance := spawn_point.global_position.distance_squared_to(candidate.global_position)
				if distance < nearest:
					nearest = distance
					_new_game_planet = candidate
		GameManager.apply_saved_spawn_point("", spawn_point)
	if spawn_point and planets and planets.get_child_count() > 0:
		var closest: Node3D = null
		var closest_dist := INF
		for p in planets.get_children():
			var dist := spawn_point.global_position.distance_to(p.global_position)
			if dist < closest_dist:
				closest_dist = dist
				closest = p
		planet = closest
		if planet and planet.planet.has_water:
			water_sampler.setup(planet.water_sphere.quadtree_material, planet.world_map)
			
			
## Se termina el movimiento del cursor antes de que cualquier entidad capture su contenido.
func prepare_save() -> void:
	if fishing != null:
		fishing.cancel()
	if inventory_ui != null:
		inventory_ui._cancel_floating_item()


func prepare_restore() -> void:
	if fishing != null:
		fishing.cancel()
	if inventory_ui != null:
		inventory_ui.close()


func get_save_data() -> Dictionary:
	if fishing != null:
		fishing.cancel()
	var inventory_data := inventory.get_save_data()

	var equipment_data: Dictionary = {}
	for slot_type in character_window.equipment_slots:
		var eq_slot: EquipmentSlot = character_window.equipment_slots[slot_type]
		if eq_slot.has_item() and eq_slot.equipped_item.data != null:
			equipment_data[str(int(slot_type))] = str(eq_slot.equipped_item.data.id)

	var fo := get_tree().get_first_node_in_group("floating_origin_manager") as FloatingOrigin
	# A caballo se guarda de pie junto a él: al cargar no está montado.
	var saved_xf := riding.save_transform() if riding != null and riding.is_active() else global_transform
	var save_pos: Vector3 = fo.to_canonical(saved_xf.origin) if fo != null else saved_xf.origin
	var save_basis := saved_xf.basis
	var view := camera_controller.save_view()
	if free_flight_enabled:
		view["flight"] = free_flight_controller.save_view(camera)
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
		"inventory_base_slots": character_window.inventory_capacity.base_slots,
		"equipment": equipment_data,
		"loadout": loadout.save_data(),
		"game_state": {
			"free_flight": free_flight_enabled,
			"input_enabled": input_enabled,
			"current_water_time": current_water_time,
		},
		"hotbar": hotbar.get_save_data(),
		"hotbar_selected": hotbar.selected_index,
		"character": GameManager.character.to_dict() if GameManager.character else {},
		"severed": combat.body_damage.save_data() if combat != null and combat.body_damage != null else [],
		"status": combat.status.save_data() if combat != null and combat.status != null else [],
		"needs": needs.save_data() if needs != null else {},
		"vitals": {
			"health": health_component.health,
			"stamina": combat.stamina.stamina if combat != null and combat.stamina != null else -1.0,
		},
		"progression": progression.save_data() if progression != null else {},
		"respawn": combat.get_respawn_data() if combat != null else {},
		"map_markers": world_map_ui.markers.save_data(),
	}

	
func restore_save_data(save: Dictionary) -> void:
	world_map_ui.restore_markers(save.get("map_markers", []))
	if resting != null:
		resting.close(false)
	if riding != null:
		riding.release()
	input_enabled = false
	var canonical := Vector3(save.position.x, save.position.y, save.position.z)
	var fo := get_tree().get_first_node_in_group("floating_origin_manager") as FloatingOrigin
	global_position = fo.from_canonical(canonical) if fo != null else canonical
	var b = save.basis
	global_basis = Basis(
		Vector3(b.xx, b.xy, b.xz),
		Vector3(b.yx, b.yy, b.yz),
		Vector3(b.zx, b.zy, b.zz),
	)

	if is_instance_valid(_platform_body):
		_platform_body._is_being_controlled = false
	_platform_body = null

	var character_data: Variant = save.get("character")
	if character_data is Dictionary and not character_data.is_empty():
		GameManager.character = CharacterData.from_dict(character_data)
		appearance_rig.apply(GameManager.character.appearance)

	climb.cancel()
	free_flight_enabled = save.game_state.free_flight and save.camera.has("flight")
	input_enabled = save.game_state.input_enabled
	current_water_time = save.game_state.get("current_water_time", 0.0)

	_clear_visual_equipment()

	if not inventory.restore_save_data(save.inventory):
		push_error("SaveSystem: no se pudo restaurar el inventario del jugador")

	for slot_type in character_window.equipment_slots:
		var eq_slot: EquipmentSlot = character_window.equipment_slots[slot_type]
		if eq_slot.has_item():
			eq_slot.clear()

	for slot_key_str in save.equipment:
		var slot_type: ItemData.ArmorSlot = int(slot_key_str) as ItemData.ArmorSlot
		var item_id: String = save.equipment[slot_key_str]
		var item_data: ItemData = ItemCatalog.get_item(StringName(item_id))
		# Antes las armas ocupaban el hueco de la herramienta/mano. Conserva esa unidad.
		if item_data != null and item_data.category == ItemData.Category.WEAPON and slot_type == ItemData.ArmorSlot.RIGHT_HAND:
			slot_type = ItemData.ArmorSlot.PRIMARY
		if item_data and character_window.equipment_slots.has(slot_type):
			var eq_slot: EquipmentSlot = character_window.equipment_slots[slot_type]
			var inv_item := InventoryItem.new(item_data, 1)
			eq_slot.set_item(inv_item)
			equip_item(true, slot_type, load(item_data.scene_path), item_data, item_data.category)
	# Mientras se ajusta la ropa no se ve el cuerpo sin ella.
	appearance_rig.veil_until_dressed()
	var capacity := character_window.inventory_capacity
	capacity.base_slots = maxi(1, int(save.get("inventory_base_slots", capacity.configured_base_slots)))
	if not capacity.sync():
		push_error("SaveSystem: el contenido no cabe en la capacidad del equipo restaurado")
	if save.has("hotbar"):
		hotbar.restore_save_data(save.hotbar)
	if save.has("hotbar_selected"):
		hotbar.restore_selection(int(save.hotbar_selected))
	loadout.restore(save.get("loadout", {}))
	# Restaurar la barra no mueve objetos: solo hay que recuperar el modo del colocable elegido.
	var selected := hotbar.get_selected_data()
	building_system.select_placeable(selected if selected != null and selected.placeable else null)
	# El equipo se ha restaurado sin pasar por equipment_changed.
	_sync_hotbar_offhand()
	_sync_armor()
	_sync_build_mode()
	# El muñeco de la pantalla de equipo se viste ya, mientras se carga, y no al abrirla.
	character_window.refresh()
	# Antes de on_restored: la vida y el aguante máximos son los de los atributos.
	if progression != null:
		progression.load_data(save.get("progression", {}))
	combat.on_restored()
	combat.restore_respawn_data(save.get("respawn", {}))
	# Después de on_restored, que deja el cuerpo entero: los miembros perdidos siguen perdidos.
	if save.has("severed") and combat.body_damage != null:
		combat.body_damage.load_data(save.severed)
	# Igual con los estados (pierna rota…): siguen con el tiempo que les quedaba al guardar.
	if save.has("status") and combat.status != null:
		combat.status.load_data(save.status)
	# on_restored las ha llenado; las de la partida, si las guardó.
	if needs != null:
		needs.load_data(save.get("needs", {}))
	_restore_vitals(save.get("vitals", {}))
	inventory.inventory_changed.emit()
	_activate_player(free_flight_enabled)
	camera_controller.restore_view(save.camera, up_direction)
	if free_flight_enabled:
		free_flight_controller.restore_view(save.camera.flight, camera)


## La vida y el aguante de la partida (on_restored los ha llenado). Las partidas sin ellos, o con
## la vida a 0, se quedan llenas: se carga vivo.
func _restore_vitals(vitals: Dictionary) -> void:
	var health := float(vitals.get("health", -1.0))
	if health > 0.0:
		health_component.health = minf(health, health_component.max_health)
		health_component.health_changed.emit(health_component.health, health_component.max_health)
	var stamina_value := float(vitals.get("stamina", -1.0))
	if stamina_value >= 0.0 and combat != null and combat.stamina != null:
		combat.stamina.stamina = minf(stamina_value, combat.stamina.max_stamina)
		combat.stamina.changed.emit(combat.stamina.stamina, combat.stamina.max_stamina)


## Reposiciona a mano el CameraPivot (top_level) tras un rebase de FloatingOrigin.
func shift_origin(offset: Vector3) -> void:
	var pivot: Node3D = camera_controller.camera_pivot
	pivot.global_position -= offset
	# En primera persona la cámara va suelta, incluso si se cargó en vuelo libre.
	if camera.top_level:
		camera.global_position -= offset
	pivot.reset_physics_interpolation()

	# La transform cacheada de la plataforma vive en el marco pre-rebase; desplázala
	# también o _apply_platform_movement le aplicaría un salto de 'offset' extra al jugador.
	if _platform_body and is_instance_valid(_platform_body):
		_platform_prev_xform.origin -= offset
	if climb != null:
		climb.shift_origin(offset)


func post_restore() -> void:
	if planets and planets.get_child_count() > 0:
		var closest: Node3D = null
		var closest_dist := INF
		for p in planets.get_children():
			var dist := global_position.distance_to(p.global_position)
			if dist < closest_dist:
				closest_dist = dist
				closest = p
		planet = closest
		building_system.current_planet = planet

		if planet and planet.planet.has_water:
			water_sampler.setup(planet.water_sphere.quadtree_material, planet.world_map)

	if input_enabled:
		visible = true
		collision_model.disabled = free_flight_enabled
	
	if planet:
		gravity_direction = planet.get_gravity_direction(global_position)
		up_direction = -gravity_direction

	current_swimming_pitch = 0.0
	player_model.rotation = Vector3.ZERO
	locomotion.reset()


func _clear_visual_equipment() -> void:
	loadout.clear()
	equiped_weapon = null
	right_hand_equipped = false
	var shield_node := combat.detach_shield()
	if shield_node != null:
		_unregister_worn_node(shield_node)
		shield_node.queue_free()
	var torch_node := combat.detach_offhand_torch()
	if torch_node != null:
		_unregister_worn_node(torch_node)
		torch_node.queue_free()

	var skeleton = player_model.get_node("Armature/Skeleton3D")
	for child in skeleton.get_children():
		if "item_data" in child and child.item_data:
			_unregister_worn_node(child)
			skeleton.remove_child(child)
			child.queue_free()

			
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
			_play_cinematic()
		GameManager.State.PLAYING:
			var btnSave := main_menu.find_child("btnSaveGame")
			btnSave.visible = true
			var btnStartGame := main_menu.find_child("btnStartGame")
			btnStartGame.visible = false
			_activate_player()

func _play_cinematic() -> void:
	if not spawn_point or not is_instance_valid(_new_game_planet):
		push_error("Player: falta el marcador o el planeta de nueva partida")
		GameManager._change_state.call_deferred(GameManager.State.MENU)
		return
	if _cinematic_tween and _cinematic_tween.is_valid():
		_cinematic_tween.kill()
	planet = _new_game_planet
	var core: Planet = planet.planet
	var map: WorldMapData = planet.world_map.map if planet.world_map != null else null
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var sunlight := Vector3.ZERO
	if is_instance_valid(core.sun):
		sunlight = core.voxel_terrain.global_basis.inverse() * core.sun.global_basis.z
	var landing: Variant = NewGameLanding.new().find_landing(core, map, rng, sunlight)
	if landing == null:
		push_error("Player: no se ha encontrado tierra segura de día entre %.0f° y %.0f° N" % [
			NewGameLanding.MIN_LATITUDE_DEGREES, NewGameLanding.MAX_LATITUDE_DEGREES])
		GameManager._change_state.call_deferred(GameManager.State.MENU)
		return
	_cinematic_landing = landing
	building_system.current_planet = planet
	if core.has_water:
		water_sampler.setup(planet.water_sphere.quadtree_material, planet.world_map)
	# El viewer del marcador carga el destino mientras la cámara desciende desde el espacio.
	spawn_point.global_transform = core.voxel_terrain.global_transform * _cinematic_landing
	_cinematic_start_radius = maxf(core.radius * 1.6, _cinematic_landing.origin.length() + 6000.0)
	input_enabled = false
	free_flight_enabled = false
	free_flight_controller.enabled = false
	collision_model.disabled = true
	# Camera3D deja de actualizar su transform de render si hereda un Node3D oculto.
	# La cámara debe seguir visible; durante el vuelo se oculta solo el modelo del personaje.
	visible = true
	player_model.visible = false
	velocity = Vector3.ZERO
	movement.velocity = Vector3.ZERO
	if camera_controller.first_person:
		camera_controller._set_first_person(false)
	camera_controller.camera_distance = 8.0
	camera_controller.target_distance = 8.0
	camera.make_current()
	_update_cinematic(0.0)
	reset_physics_interpolation()
	camera_controller.camera_pivot.reset_physics_interpolation()
	camera.reset_physics_interpolation()
	print("[Player] Aterrizaje de nueva partida: %s" % WorldMapData.format_latlon(
		WorldMapData.dir_to_latlon(_cinematic_landing.origin)))
	_cinematic_tween = create_tween()
	# El cuerpo y la cámara avanzan en física para que el render interpole el mismo recorrido.
	_cinematic_tween.set_process_mode(Tween.TWEEN_PROCESS_PHYSICS)
	_cinematic_tween.tween_method(
		_update_cinematic,
		0.0, 1.0, cinematic_duration
	).set_ease(cinematic_ease).set_trans(cinematic_trans)
	_cinematic_tween.tween_callback(_on_cinematic_tween_finished)


func _update_cinematic(progress: float) -> void:
	var terrain: VoxelLodTerrain = planet.voxel_terrain
	var up := _cinematic_landing.origin.normalized()
	var radius := lerpf(_cinematic_start_radius, _cinematic_landing.origin.length(), progress)
	global_transform = terrain.global_transform * Transform3D(_cinematic_landing.basis, up * radius)
	gravity_direction = planet.get_gravity_direction(global_position)
	up_direction = -gravity_direction
	camera_controller.pitch = lerpf(-1.1, -0.15, progress)
	camera_controller.set_view_frame(up_direction, -global_basis.z)
	camera_controller.update_camera_transform()


func _on_cinematic_tween_finished() -> void:
	_update_cinematic(1.0)
	world_map_ui.restore_markers([])
	# Una partida nueva tiene su propio punto inicial, aunque hubiera otra cargada antes.
	combat.restore_respawn_data({})
	if start_first_person:
		camera_controller.camera_distance = camera_controller.min_distance
		camera_controller.target_distance = camera_controller.min_distance
		camera_controller._set_first_person(true)
	# Equipo inicial de una partida nueva; activar al jugador también ocurre al cargar.
	inventory.add_item(ItemCatalog.get_item(&"stone_pickaxe_01"), 1)
	GameManager.cinematic_completed()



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

## En primera persona la cámara ve el cuerpo sin cabeza (CharacterAppearanceRig) y el tronco sigue
## más a la mirada (LookAtIK), para que brazos y arma suban y bajen con ella.
func _on_first_person_changed(enabled: bool) -> void:
	_fp_turning = false
	# Antes que el rig, que también cambia cómo da sombra la ropa y esconde el cuerpo sin cabeza.
	hide_body_in_first_person(false)
	if appearance_rig != null:
		appearance_rig.set_first_person(enabled)
	var skeleton: Skeleton3D = player_model.get_node("Armature/Skeleton3D")
	var look_ik := skeleton.get_node_or_null("LookAtIK") as LookAtIK
	if look_ik != null:
		look_ik.first_person = enabled
	if enabled and _fp_square == null:
		_fp_square = FirstPersonSquare.new()
		_fp_square.name = "FirstPersonSquare"
		_fp_square.frame_node = player_model
		skeleton.add_child(_fp_square)
		# Antes de FootIK, que apoya los pies donde queden, y de LookAtIK, que luego tuerce el
		# tronco hacia la mirada.
		var foot_ik := skeleton.get_node_or_null("FootIK")
		if foot_ik != null:
			skeleton.move_child(_fp_square, foot_ik.get_index())
	if _fp_square != null:
		_fp_square.influence = 0.0
		_fp_square.active = false


## Primera persona, rodando (CameraController._follow_roll): la cámara no ve el cuerpo, la ropa ni
## lo que lleva en las manos, que darían vueltas a su alrededor; la sombra sigue. Lo que ya solo da
## sombra (la cabeza, el cuerpo entero) no se toca, y lo que no da sombra se esconde.
func hide_body_in_first_person(hidden: bool) -> void:
	if hidden == _fp_body_hidden:
		return
	_fp_body_hidden = hidden
	if hidden:
		for root: Node in [player_model, combat]:
			for node in root.find_children("*", "GeometryInstance3D", true, false):
				var piece := node as GeometryInstance3D
				if not piece.is_visible_in_tree() \
						or piece.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY:
					continue
				if piece.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
					_fp_hidden[piece] = -1
					piece.visible = false
				else:
					_fp_hidden[piece] = piece.cast_shadow
					piece.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		return
	for piece in _fp_hidden.keys():
		if not is_instance_valid(piece):
			continue
		var mode: int = _fp_hidden[piece]
		if mode < 0:
			piece.visible = true
		else:
			piece.cast_shadow = mode
	_fp_hidden.clear()


## Primera persona: el cuerpo se encara a la vista mientras la pose es la de la animación (quieto,
## andando, golpeando, en guardia). Rodando la línea de los hombros da la vuelta, y apuntando,
## tambaleándose o muerto manda CombatPose, HitReact o el ragdoll.
func _update_fp_square(delta: float) -> void:
	if _fp_square == null:
		return
	var on := camera_controller.first_person and combat.state in [PlayerCombat.State.IDLE,
			PlayerCombat.State.ATTACK, PlayerCombat.State.GUARD]
	_fp_square.influence = move_toward(_fp_square.influence, 1.0 if on else 0.0, delta / FP_SQUARE_BLEND)
	_fp_square.active = _fp_square.influence > 0.0


func _process(_delta: float) -> void:
	_advance_water_time(_delta)
	_publish_torch_light(_delta)
	_perform_raycast()
	if blueprint_placer and blueprint_placer.is_active():
		blueprint_placer.update_aim()
	if road_placer and road_placer.has_draft():
		road_placer.update_aim()
	if wall_placer and wall_placer.has_draft():
		wall_placer.update_aim()
	_resume_trace()
	_update_path_pace(_delta)


func _activate_player(flying := false) -> void:
	free_flight_enabled = flying
	free_flight_controller.enabled = flying
	collision_model.disabled = flying
	visible = true
	player_model.visible = not flying
	player_model.rotation = Vector3.ZERO
	current_swimming_pitch = 0.0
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
	
## Andar: la animación (walk_relaxed, de ActorCore) avanza WALK_CLIP_SPEED m/s a ritmo 1 (lo
## que retrocede el pie apoyado, medido sobre este cuerpo). Se reproduce a walk_anim_rate y el
## cuerpo va a la velocidad que le toca a ese ritmo, así los pies no patinan.
const WALK_CLIP_SPEED := 0.50
@export var walk_anim_rate: float = 1.2
## Correr va a RUN_SPEED y esprintar a SPRINT_SPEED; sus animaciones, como la de andar, se reproducen
## al ritmo de su velocidad (RunCarry.rate). Trepar va a la velocidad de andar (ClimbController).
const RUN_SPEED := 4.0
const SPRINT_SPEED := 6.0
## Ir por un camino (_update_path_pace): cada cuánto se mira (s) y lo que tarda en cambiar el ritmo (s).
const PATH_CHECK := 0.25
const PATH_BLEND := 0.6
var _path_check_left := 0.0
var _on_path := false


func _setup_gaits() -> void:
	movement.walk_speed = WALK_CLIP_SPEED * walk_anim_rate
	movement.brisk_speed = Locomotion.BRISK_CLIP_SPEED
	movement.speed = RUN_SPEED
	movement.sprint_speed = SPRINT_SPEED
	_set_gait_rates()


## La animación de andar al ritmo de su velocidad, con lo que se va más deprisa por un camino
## (Movement.path_scale): los pies no patinan. La de correr la lleva Locomotion.
func _set_gait_rates() -> void:
	var tree := animation_controller.animation_tree
	if tree:
		tree.set("parameters/walk_scale/scale", walk_anim_rate * movement.path_scale)


## Por una calzada, una calle o una senda (Road.on_path) se va Road.PATH_PACE veces más deprisa. Se
## mira cada PATH_CHECK s con los pies en el suelo, y se pasa de un ritmo al otro en PATH_BLEND s.
func _update_path_pace(delta: float) -> void:
	_path_check_left -= delta
	if _path_check_left <= 0.0:
		_path_check_left = PATH_CHECK
		_on_path = is_on_floor() and not movement.is_swimming and not free_flight_enabled \
			and Road.on_path(planet, global_position)
	var target := Road.PATH_PACE if _on_path else 1.0
	if is_equal_approx(movement.path_scale, target):
		return
	movement.path_scale = move_toward(movement.path_scale, target, delta * (Road.PATH_PACE - 1.0) / PATH_BLEND)
	_set_gait_rates()


func is_mouse_captured() -> bool:
	return Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED


func _can_toggle_weapon() -> bool:
	return input_enabled and mouse_captured and not inventory_ui.visible \
		and not _is_text_field_focused() and not is_placing() \
		and not climb.is_active() and not build_radial.is_open() \
		and not ship_spawn_menu.visible and not grid_manipulator_menu.visible \
		and not build_menu.visible and not world_map_ui.visible \
		and not combat.upper_busy() and combat.state == PlayerCombat.State.IDLE \
		and not (is_instance_valid(_platform_body) and _platform_body is DynamicGridBody \
			and _platform_body.movement_type == DynamicGridBody.MovementType.BOAT)
	
func _input(event):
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
	if event.is_action_pressed("ui_cancel"):
		if blueprint_placer and blueprint_placer.is_active():
			blueprint_placer.cancel()
			return
		if (road_placer and road_placer.is_active()) or (wall_placer and wall_placer.is_active()):
			_discard_trace()
			return
		if build_radial and build_radial.is_open():
			build_radial.close()
			return
		if build_menu.visible:
			build_menu.close()
			return
		if inventory_ui.visible:
			inventory_ui.close()
			capture_mouse(true)
			return
		if ship_spawn_menu and ship_spawn_menu.visible:
			ship_spawn_menu.toggle()
			capture_mouse(true)
			return
		if grid_manipulator_menu and grid_manipulator_menu.visible:
			grid_manipulator_menu.close()
			capture_mouse(true)
			return
		if world_map_ui and world_map_ui.visible:
			if world_map_ui.cancel_marker_edit():
				return
			world_map_ui.close()
			capture_mouse(true)
			return
		if is_mouse_captured():
			input_enabled = false
			main_menu.fade_in()
			capture_mouse(false)
		else:
			input_enabled = true
			main_menu.fade_out()
			capture_mouse(true)
 
	if not input_enabled:
		return
	# Muerto no se hace nada hasta reaparecer (el menú de Escape sí, arriba). Paralizado por la mirada
	# del abismo, tampoco.
	if combat.is_dead() or is_transfixed():
		return
 
	if event.is_pressed() and not event.is_echo() and not is_placing():
		if event.is_action_pressed("open_build_menu") and not _is_text_field_focused():
			if build_menu.visible:
				build_menu.close()
			elif TerrainLeveling.levels(combat.weapon()) and _can_toggle_weapon():
				# Con la azada, B (o la cruceta arriba) cambia entre allanar y arar.
				farming.toggle_mode()
				get_viewport().set_input_as_handled()
				return
			elif _holds_hammer():
				build_radial.close()
				build_menu.open()
				capture_mouse(false)
			elif event is InputEventJoypadButton and _can_toggle_weapon():
				loadout.toggle_weapon()
				get_viewport().set_input_as_handled()
				return
			else:
				hotbar.notify(tr("BUILD_NEED_HAMMER"))
		elif event.is_action_pressed("open_ship_menu") and not _is_text_field_focused():
			ship_spawn_menu.toggle()
			capture_mouse(not ship_spawn_menu.visible)
		elif event.is_action_pressed("open_grid_menu") and not _is_text_field_focused():
			grid_manipulator_menu.toggle(building_system.get_aimed_grid(_ray_hit))
			capture_mouse(not grid_manipulator_menu.visible)
		elif event.is_action_pressed("world_map") and not _is_text_field_focused():
			world_map_ui.toggle()
			capture_mouse(not world_map_ui.visible)
		elif event.is_action_pressed(QuestJournal.ACTION) and not _is_text_field_focused():
			quest_journal.toggle()
		elif event.is_action_pressed(ThroneView.REMOTE_ACTION) and is_mouse_captured() and not _is_text_field_focused():
			# Los colonos de la base desde cualquier sitio cerca de un trono (ThroneView.try_remote).
			throne_view.try_remote()
		elif event.is_action_pressed(PlayerRiding.CALL_ACTION) and is_mouse_captured() and not _is_text_field_focused():
			# El silbido: viene el caballo (o se queda el que te sigue).
			riding.call_horse()

	# Con el menú de grids, el de bloques o el mapa abiertos el ratón es de la UI: los clics que
	# van a sus botones (o que arrastran el mapa) no deben además colocar bloques ni girar la cámara.
	if grid_manipulator_menu.visible or build_menu.visible or world_map_ui.visible:
		return
	if event.is_action_pressed("toggle_weapon") and not event.is_echo() and _can_toggle_weapon():
		loadout.toggle_weapon()
		get_viewport().set_input_as_handled()
		return

	if blueprint_placer.is_active() and _handle_blueprint_placement(event):
		return
	if road_placer.is_active() and _handle_road_placement(event):
		return
	if wall_placer.is_active() and _handle_wall_placement(event):
		return

	if free_flight_enabled:
		player_model.visible = false
		if event is InputEventMouseMotion and mouse_captured:
			var sensitivity := mouse_sensitivity * SettingsManager.mouse_scale
			free_flight_controller.delta_yaw += -event.screen_relative.x * sensitivity
			free_flight_controller.delta_pitch += -event.screen_relative.y * sensitivity * (-1 if invert_y != SettingsManager.invert_y else 1)
	else:
		player_model.visible = true
		camera_controller._input(event)
 
	# Andar o correr (Bloq Mayús por defecto): se queda puesto hasta volver a pulsarlo.
	if event.is_action_pressed("walk_toggle") and not _is_text_field_focused():
		movement.walking = not movement.walking

	if event.is_action_pressed("toggle_free_flight"):
		climb.cancel()
		riding.release()
		free_flight_enabled = !free_flight_enabled
		if free_flight_enabled:
			print("Free flight activado")
			free_flight_controller.orientation = Quaternion(camera.global_transform.basis)
		else:
			print("Free flight desactivado")
 
	if building_system.build_mode and not is_placing():
		_handle_build_input(event)

	# El cañón sí se dispara volando: es la forma cómoda de probar impactos contra barcos sin
	# tener que acercarse por tierra. Va ANTES del corte de vuelo libre, que apaga todo el input
	# de personaje de aquí abajo.
	if free_flight_enabled:
		if Input.is_action_just_pressed("attack_1") and right_hand_equipped 				and not building_system.build_mode and not inventory_ui.visible 				and equiped_weapon != null 				and equiped_weapon.weapon_type == ItemData.WeaponType.CANNON:
			_begin_cannon_charge()
		return

	# Colocando un blueprint no se ataca, ni se recoge, ni se abre el inventario: el clic es
	# para confirmar. Input.is_action_just_pressed sigue viendo el clic ya consumido en los
	# eventos siguientes del mismo frame, así que el corte tiene que ser por modo. Trazando una
	# calzada, igual.
	if is_placing():
		return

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

	var pressed: bool = event.is_action_pressed("action") && !free_flight_enabled and not _is_text_field_focused()
	var use := pressed and not climb.is_active()
	if pressed and not inventory_ui.visible and mouse_captured:
		# El input puede llegar antes del siguiente _process, tras girar la cámara: tanto el
		# obstáculo como el objetivo deben corresponder a la mirada de este instante.
		_perform_raycast()
		var center := get_viewport().get_visible_rect().size * 0.5
		var target := UseTarget.aimed(self, camera.project_ray_origin(center),
			camera.project_ray_normal(center), _ray_hit)
		# Trepando también se puede abrir una trampilla desde la escala.
		if target is WoodenDoor:
			UseTarget.use(self, target)
		elif use:
			if target != null:
				# Si no se puede usar (por ejemplo, inventario lleno), no se usa otra cosa.
				UseTarget.use(self, target)
			elif farming.use_ahead():
				pass
			elif site_builder.deposit():
				pass
			elif climb.request_grab():
				pass
			else:
				survival.drink_here()
		get_viewport().set_input_as_handled()
		return
	elif event.is_action_pressed("ui_cancel") and visible:
		inventory_ui.close()
 
 
	if fishing.handle_input(event):
		get_viewport().set_input_as_handled()
		return

	# Golpes (también talar y picar), esquivas, apuntar y fijar objetivo. Lo que el combate no
	# consume (el cañón, las herramientas que no golpean) sigue abajo.
	if combat.handle_input(event):
		return
	# Lo que se come, se bebe o se planta desde la barra.
	if event.is_action_pressed("attack_1") and can_perform_action() and not building_system.build_mode \
			and survival.use_selected():
		return

	if Input.is_action_just_pressed("attack_1") && can_perform_action() && !building_system.build_mode && right_hand_equipped:
		if equiped_weapon.weapon_type == ItemData.WeaponType.CANNON:
			_begin_cannon_charge()
			return
		if !equiped_weapon.is_attack_animation:
			is_holding_atack = true
			return
		var ray_origin = $PlayerModel.global_position - gravity_direction * 2.5
		action_controller.handle_attack(camera, ray_origin)
	elif Input.is_action_just_released("attack_1"):
		is_holding_atack = false


func _begin_cannon_charge() -> void:
	_cannon_charging = true
	_cannon_charge = 0.0


## Acumula la carga y dispara en cuanto el gatillo deja de estar pulsado. Se resuelve por sondeo y
## no por el evento de soltar porque el camino de input se corta en varios sitios (menús, vuelo
## libre) y un release perdido dejaría el gatillo cargado para siempre.
func _update_cannon_charge(delta: float) -> void:
	if not _cannon_charging:
		return

	if inventory_ui.visible or grid_manipulator_menu.visible or world_map_ui.visible:
		_cannon_charging = false
		return

	if Input.is_action_pressed("attack_1"):
		_cannon_charge = minf(_cannon_charge + delta, CANNON_CHARGE_TIME)
		return

	_cannon_charging = false
	_fire_cannon(_cannon_charge / CANNON_CHARGE_TIME)


## Lanza una bala desde el centro del personaje hacia donde mira la cámara. En vuelo libre el
## modelo está oculto y la colisión desactivada, pero el cuerpo sí sigue a la cámara
## (update_free_flight hace move_and_slide), así que el origen vale igual en los dos modos.
func _fire_cannon(charge: float) -> void:
	var muzzle = $PlayerModel.global_position - gravity_direction * MUZZLE_HEIGHT
	var blast := lerpf(Cannonball.DEFAULT_RADIUS, Cannonball.MAX_CHARGED_RADIUS, clampf(charge, 0.0, 1.0))
	action_controller.fire_cannonball(camera, muzzle, equiped_weapon, planet, blast)


## true si el foco está en un campo de texto (p. ej. el SpinBox del menú de barco), donde las
## teclas deben escribirse en vez de disparar acciones del jugador.
func _is_text_field_focused() -> bool:
	var focus := get_viewport().gui_get_focus_owner()
	return focus is LineEdit or focus is TextEdit


## Genera el barco de prueba con las dimensiones del menú y devuelve el control al jugador.
func _on_ship_spawn_requested(length: int, width: int, height: int, compartments: int, decks: int) -> void:
	capture_mouse(true)
	building_system.debug_spawn_ship(true, compartments, length, width, height, decks)


## Cierra el menú y pasa a modo colocación: el blueprint sigue al puntero hasta que confirmes.
func _on_blueprint_load_requested(blueprint_name: String, as_static: bool) -> void:
	var data := GridBlueprint.load_from_disk(blueprint_name)
	if data.is_empty():
		grid_manipulator_menu.set_status(tr("GRID_CANT_READ") % blueprint_name, false)
		return

	if not planet:
		grid_manipulator_menu.set_status(tr("GRID_NO_PLANET"), false)
		return

	grid_manipulator_menu.close()
	capture_mouse(true)
	_hold_traces()
	blueprint_placer.begin(data, planet, self, camera, as_static, blueprint_name, inventory)
	# La rueda solo se le cede al placer si de verdad ha arrancado; si no, el zoom se quedaría
	# apagado para siempre.
	if blueprint_placer.is_active():
		_set_scroll_consumers_enabled(false)
	print("[Player] Colocando '%s': clic izq. confirma · der. cancela · rueda gira · ctrl+rueda aleja/acerca · shift+rueda sube/baja" % blueprint_name)


## «Colocar el pozo» del menú de bloques: el brocal (WellDesign) se coloca como un blueprint, asentado
## en el suelo, y al confirmarlo sale su obra con el pozo (Well).
func _on_well_requested(design: Dictionary, cell: float) -> void:
	if not planet:
		return
	capture_mouse(true)
	_hold_traces()
	blueprint_placer.begin(WellDesign.blueprint(design, cell), planet, self, camera, true, tr("WELL_SITE_NAME"),
		inventory, {"design": design, "cell": cell})
	if blueprint_placer.is_active():
		_set_scroll_consumers_enabled(false)


## «Colocar la casa» del menú de bloques: la casa (HouseDesign) se coloca como un blueprint, asentada en
## el suelo, y al confirmarla sale su obra con la casa (House).
func _on_house_requested(design: Dictionary) -> void:
	if not planet:
		return
	capture_mouse(true)
	_hold_traces()
	blueprint_placer.begin(HouseDesign.blueprint(design), planet, self, camera, true, tr("HOUSE_SITE_NAME"),
		inventory, {}, {"design": HouseDesign.normalize(design)})
	if blueprint_placer.is_active():
		_set_scroll_consumers_enabled(false)


## «Trazar la calzada» del menú de bloques: se traza punto a punto (RoadPlacer) y queda una calzada
## (Road) que se abre a picazos.
func _on_road_requested(width: float) -> void:
	if not planet:
		return
	capture_mouse(true)
	wall_placer.hold()
	road_placer.aim_collision_mask = ray_collision_mask & ~PhysicsLayers.CLIMBABLE
	road_placer.begin(planet, self, camera, width)
	if road_placer.is_active():
		_last_trace = &"road"
		_set_scroll_consumers_enabled(false)
		hotbar.notify(tr("ROAD_PLACE_BEGIN"))


## «Trazar la muralla» del menú de bloques: se traza punto a punto (WallPlacer) y queda una muralla
## (Wall): su terreno, que se abre a picazos, y sus obras, que se levantan con el martillo.
func _on_wall_requested(design: Dictionary) -> void:
	if not planet:
		return
	capture_mouse(true)
	road_placer.hold()
	wall_placer.aim_collision_mask = ray_collision_mask & ~PhysicsLayers.CLIMBABLE
	wall_placer.begin(planet, self, camera, design)
	if wall_placer.is_active():
		_last_trace = &"wall"
		_set_scroll_consumers_enabled(false)
		hotbar.notify(tr("WALL_PLACE_BEGIN"))


## Aparca los trazados a medias (calzada y muralla): se siguen viendo, sin recoger nada.
func _hold_traces() -> void:
	if road_placer != null:
		road_placer.hold()
	if wall_placer != null:
		wall_placer.hold()


## Con el martillo en la mano y nada más entre manos (ni otro trazado, ni un blueprint, ni el menú),
## vuelve al último trazado aparcado.
func _resume_trace() -> void:
	if _last_trace == &"" or road_placer == null or wall_placer == null:
		return
	var road := _last_trace == &"road"
	if not (road_placer.has_draft() if road else wall_placer.has_draft()):
		_last_trace = &""
		return
	if road_placer.is_active() or wall_placer.is_active() or blueprint_placer.is_active() \
			or build_menu.visible or not _holds_hammer():
		return
	if road:
		road_placer.resume()
	else:
		wall_placer.resume()
	_set_scroll_consumers_enabled(false)


## Esc trazando: el primero avisa; otro antes de DISCARD_WINDOW ms descarta el trazado.
func _discard_trace() -> void:
	var now := Time.get_ticks_msec()
	if now > _discard_until:
		_discard_until = now + DISCARD_WINDOW
		hotbar.notify(tr("TRACE_DISCARD_CONFIRM"))
		return
	_discard_until = 0
	if road_placer.is_active():
		road_placer.cancel()
	if wall_placer.is_active():
		wall_placer.cancel()
	hotbar.notify(tr("TRACE_DISCARDED"))


## Si se está colocando un blueprint o trazando una calzada o una muralla: el clic y la rueda son suyos.
func is_placing() -> bool:
	return (blueprint_placer != null and blueprint_placer.is_active()) \
		or (road_placer != null and road_placer.is_active()) \
		or (wall_placer != null and wall_placer.is_active())


## Trazando una muralla: clic izquierdo pone un punto (en el primero, cierra el recinto; en el último, la
## termina), derecho quita el último, E o Intro la trazan, T quita o pone la torre del punto que se mira,
## P el portón en el lado que se mira, O un postigo donde se mira, F da la vuelta al parapeto, la rueda
## cambia el alto, Supr quita la muralla trazada que se mira y R (sin puntos puestos) reforma la que se
## mira. Devuelve true si el evento se ha consumido.
func _handle_wall_placement(event: InputEvent) -> bool:
	var message := ""
	var consumed := true
	var key := event as InputEventKey
	var pressed := key != null and key.pressed and not key.echo
	if event.is_action_pressed("attack_1"):
		var points := wall_placer.point_count()
		message = wall_placer.click()
		if message == "" and not wall_placer.is_active():
			message = tr("WALL_PLACED")
		elif message == "" and points == 0:
			message = tr("WALL_PLACE_FIRST")
	elif event.is_action_pressed("attack_2"):
		wall_placer.undo()
	elif event.is_action_pressed("action") or (pressed and key.keycode in [KEY_ENTER, KEY_KP_ENTER]):
		message = wall_placer.confirm()
		if message == "":
			message = tr("WALL_PLACED")
	elif pressed and key.keycode == KEY_T:
		message = wall_placer.toggle_tower()
	elif pressed and key.keycode == KEY_P:
		message = wall_placer.toggle_gate()
	elif pressed and key.keycode == KEY_O:
		message = wall_placer.toggle_postern()
	elif pressed and key.keycode == KEY_R:
		message = wall_placer.edit_aimed()
	elif pressed and key.keycode == KEY_F:
		message = wall_placer.flip()
	elif pressed and key.keycode == KEY_DELETE:
		var back: Variant = wall_placer.remove_aimed()
		if wall_placer.is_editing():
			message = tr("WALL_EDIT_FIXED")
		elif back == null:
			message = tr("WALL_NONE_AIMED")
		else:
			BuildCost.give(back, inventory, self, gravity_direction)
			message = tr("WALL_REMOVED")
	elif event is InputEventMouseButton and event.pressed \
			and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		wall_placer.change_height(1 if event.button_index == MOUSE_BUTTON_WHEEL_UP else -1)
	else:
		consumed = false
	if message != "":
		hotbar.notify(message)
	if consumed:
		get_viewport().set_input_as_handled()
	return consumed


## Trazando una calzada: clic izquierdo pone un punto (en el último, la termina), derecho quita el
## último, E o Intro la terminan, Supr quita el tramo de calzada que se mira (con mayúsculas, la calzada
## entera) y la rueda cambia el ancho. Devuelve true si el evento se ha consumido.
func _handle_road_placement(event: InputEvent) -> bool:
	var message := ""
	var consumed := true
	if event.is_action_pressed("attack_1"):
		var points := road_placer.point_count()
		message = road_placer.click()
		if message == "" and not road_placer.is_active():
			message = tr("ROAD_PLACED")
		elif message == "" and points == 0:
			message = tr("ROAD_PLACE_FIRST")
	elif event.is_action_pressed("attack_2"):
		road_placer.undo()
	elif event.is_action_pressed("action") or (event is InputEventKey and event.pressed and not event.echo
			and (event.keycode == KEY_ENTER or event.keycode == KEY_KP_ENTER)):
		message = road_placer.confirm()
		if message == "":
			message = tr("ROAD_PLACED")
	elif event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_DELETE:
		match road_placer.remove_aimed(event.shift_pressed):
			&"piece":
				message = tr("ROAD_PIECE_REMOVED")
			&"road":
				message = tr("ROAD_REMOVED")
			_:
				message = tr("ROAD_NONE_AIMED")
	elif event is InputEventMouseButton and event.pressed \
			and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		road_placer.change_width(1 if event.button_index == MOUSE_BUTTON_WHEEL_UP else -1)
	else:
		consumed = false
	if message != "":
		hotbar.notify(message)
	if consumed:
		get_viewport().set_input_as_handled()
	return consumed


## Clics y rueda del modo colocación. Devuelve true si el evento se ha consumido; la rotación
## de cámara tiene que seguir pasando o no se puede apuntar.
func _handle_blueprint_placement(event: InputEvent) -> bool:
	if event.is_action_pressed("attack_1"):
		var problem := blueprint_placer.confirm()
		if problem != "":
			hotbar.notify(problem)
		elif not BuildingSystem.free_build:
			hotbar.notify(tr("SITE_PLACED"))
		get_viewport().set_input_as_handled()
		return true
	if event.is_action_pressed("attack_2"):
		blueprint_placer.cancel()
		get_viewport().set_input_as_handled()
		return true
	if event is InputEventMouseButton and event.pressed:
		match event.button_index:
			MOUSE_BUTTON_WHEEL_UP:
				_blueprint_wheel(1)
				get_viewport().set_input_as_handled()
				return true
			MOUSE_BUTTON_WHEEL_DOWN:
				_blueprint_wheel(-1)
				get_viewport().set_input_as_handled()
				return true
	return false


## Rueda durante la colocación: ctrl aleja/acerca, shift sube/baja, sin modificador gira.
func _blueprint_wheel(steps: int) -> void:
	if Input.is_action_pressed("left_ctrl"):
		blueprint_placer.move_depth(steps)
	elif Input.is_action_pressed("left_shift"):
		blueprint_placer.move_height(steps)
	else:
		blueprint_placer.add_yaw(steps)


## Silencia los otros usos de la rueda mientras se coloca un blueprint. Ambos nodos tienen su
## propio _input y, por ser hijos, lo reciben antes que este: consumir el evento aquí llega
## tarde. La cámara se apaga por bandera y no con set_process_input porque su _input también
## acumula el giro de ratón, que sí hace falta para apuntar.
func _set_scroll_consumers_enabled(enabled: bool) -> void:
	camera_controller.zoom_enabled = enabled
	free_flight_controller.set_process_input(enabled)


## Lo elegido en la rueda del martillo: poner o quitar se quedan como modo del clic izquierdo; los
## menús sueltan el ratón y lo vuelven a capturar al cerrarse.
func _on_build_radial_chosen(option: BuildRadialMenu.Option) -> void:
	match option:
		BuildRadialMenu.Option.ADD:
			building_system.set_action_mode(BuildingSystem.ActionMode.BUILD)
			hotbar.notify(tr("BUILD_RADIAL_ADD"))
		BuildRadialMenu.Option.REMOVE:
			building_system.set_action_mode(BuildingSystem.ActionMode.DESTROY)
			hotbar.notify(tr("BUILD_RADIAL_REMOVE"))
		BuildRadialMenu.Option.SELECT_BLOCK:
			build_menu.open()
			capture_mouse(false)
		BuildRadialMenu.Option.BLUEPRINTS:
			grid_manipulator_menu.open(building_system.get_aimed_grid(_ray_hit))
			capture_mouse(false)
		BuildRadialMenu.Option.REPAIR:
			_start_repair()
		BuildRadialMenu.Option.SYMMETRY:
			if not building_system.cycle_symmetry(_ray_hit):
				hotbar.notify(tr("BUILD_SYMMETRY_AIM"))
			elif building_system.is_symmetry_active():
				hotbar.notify(tr("BUILD_SYMMETRY_ON") % _symmetry_axis_name())
			else:
				hotbar.notify(tr("BUILD_SYMMETRY_OFF"))


## «Reparar» de la rueda: la construcción apuntada vuelve a ser la de su blueprint (RepairSite). Si
## no se sabe cuál es, se elige en la biblioteca.
func _start_repair() -> void:
	var grid := building_system.get_aimed_grid(_ray_hit)
	if grid == null:
		hotbar.notify(tr("REPAIR_AIM"))
		return
	var result := RepairSite.start(grid.grid_id)
	if result.get("error", "") == "GRID_REPAIR_NO_MATCH":
		grid_manipulator_menu.open(grid, true)
		capture_mouse(false)
		return
	hotbar.notify(RepairSite.result_text(result))


## Eje de la simetría puesta («X», «Y», «Z») o "" sin ella.
func _symmetry_axis_name() -> String:
	if not building_system.is_symmetry_active():
		return ""
	return BuildingSystem.MirrorAxis.keys()[building_system.mirror_axis]


func _handle_build_input(event: InputEvent) -> void:
	# Con el ratón suelto (inventario, consola) los clics son de la interfaz.
	if not is_mouse_captured():
		return
	var shift_held := Input.is_action_pressed("left_shift")

	if event.is_action_pressed("attack_1") and fencing != null and fencing.active():
		fencing.primary()
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("attack_1"):
		# La acción también llega desde el gatillo derecho del mando.
		if placed_remover.primary_pressed():
			pass
		elif survival.place_with_hammer():
			pass
		elif building_system.is_hand_prop() or building_system.joins_site() \
				or (building_system.is_prop_mode() and not building_system.is_sail_mode() and not site_builder.on_single()) or not site_builder.primary_pressed():
			building_system.execute_primary_action(_ray_hit)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("attack_2"):
		if building_system.is_hand_prop():
			building_system.toggle_build_mode()
		else:
			var mode := BuildRadialMenu.Option.ADD
			if building_system.current_action_mode == BuildingSystem.ActionMode.DESTROY:
				mode = BuildRadialMenu.Option.REMOVE
			build_radial.open(mode, building_system.get_selected_block_item(), _symmetry_axis_name())
		get_viewport().set_input_as_handled()

	if event is InputEventMouseButton and event.pressed:
		match event.button_index:
			MOUSE_BUTTON_WHEEL_UP:
				if shift_held:
					building_system.increase_cell_size()
				get_viewport().set_input_as_handled()
			MOUSE_BUTTON_WHEEL_DOWN:
				if shift_held:
					building_system.decrease_cell_size()
				get_viewport().set_input_as_handled()

	if event is InputEventKey and event.pressed:
		if event.is_action_pressed("toggle_symmetry_mode"):
			building_system.toggle_symmetry(_ray_hit)
			get_viewport().set_input_as_handled()

		elif event.is_action_pressed("switch_symmetry_plane"):
			building_system.switch_symmetry_plane()
			get_viewport().set_input_as_handled()

		if event.is_action_pressed("switch_build_modes"):
			building_system.toggle_action_mode()
			get_viewport().set_input_as_handled()
			
		elif event.is_action_pressed("rotate_block_x"):
			building_system.rotate_block_x()
			get_viewport().set_input_as_handled()
		elif event.is_action_pressed("rotate_block_y"):
			building_system.rotate_block_y()
			get_viewport().set_input_as_handled()
		elif event.is_action_pressed("rotate_block_z"):
			building_system.rotate_block_z()
			get_viewport().set_input_as_handled()
		if event.is_action_pressed("convert_dynamic"):
			building_system.convert_aimed_grid(_ray_hit)


func _apply_water_buoyancy(delta: float):
	var to_center := global_position - _water_surface_center
	var distance := to_center.length()
	var radial_dir := to_center.normalized() 
	var surface_offset := distance - (_water_surface_radius - swimming_offset)
	var target_offset := -1.0
	var error := surface_offset - target_offset
	var buoyancy_strength := 1.0
	var damping := 400.0
	var radial_velocity := velocity.dot(radial_dir)
	var correction := (-error * buoyancy_strength - radial_velocity * damping) * delta
	
	velocity += radial_dir * correction


## Monta al nadador sobre el agua: la componente tangencial de la corriente se suma a la velocidad
## como una cinta transportadora. La radial se queda fuera porque de esa ya se ocupa
## _apply_water_buoyancy, que clava al jugador en la superficie y lo sube y baja con ella.
func _apply_water_flow() -> void:
	if _water_flow.is_zero_approx():
		return
	var radial_dir := (global_position - _water_surface_center).normalized()
	velocity += _water_flow - radial_dir * _water_flow.dot(radial_dir)


## El reloj de la ola avanza por FOTOGRAMA, no por tick de física. La interpolación de
## física del proyecto suaviza transforms, no uniforms: con la física a 60 Hz y el render
## sin tope, la fase de la ola —y todo lo que la sigue, incluidos los haces de luz— se
## movía a saltos de 60 Hz mientras el resto iba fluido. La física lee esta misma variable,
## así que el muestreo CPU del oleaje y lo que se dibuja siguen sobre un único reloj.
func _advance_water_time(delta: float) -> void:
	if !planet || !planet.planet.has_water || not is_inside_tree():
		return
	current_water_time += delta
	var sphere: Variant = planet.water_sphere
	if sphere == null or sphere.mesh_manager == null:
		return
	var mat := sphere.mesh_manager.default_material as ShaderMaterial
	if mat != null:
		mat.set_shader_parameter("water_time", current_water_time)


func _check_needs_swimming(_delta: float):
	if planet and is_inside_tree():
		# En el hueco de un pozo con agua se nada en su lámina, que está por encima del mar.
		var well_surface := Well.swim_surface(get_tree(), global_position, planet.global_position)
		if well_surface > 0.0:
			_swim_in_well(well_surface)
			return
	if !planet || !planet.planet.has_water || not is_inside_tree():
		AudioManager.set_underwater(false)
		return

	var to_center := global_position - planet.global_position
	var distance_from_center := to_center.length()
	# El mapa del planeta se hornea en un hilo y puede llegar mucho después de que se monte este
	# sampler. setup() lo captura una sola vez, y sin él get_height_at ignora la máscara de temporal
	# y TODA la familia de olas de orilla: la CPU calcularía oleaje de mar abierto a plena amplitud
	# hasta la playa, en otra fase que la rompiente dibujada. Reasignarlo aquí cuesta nada y es lo
	# mismo que hace OceanSystem con su sampler de la línea de flotación por este motivo exacto.
	water_sampler.world_map = planet.world_map
	var base_water_radius: float = planet.planet.radius - planet.planet.water_radius
	# Con el cuerpo y la cámara por encima de la ola más alta posible no se resuelve la ola: ni se
	# nada, ni se mojan los pies ni se oye bajo el agua, y no hay corriente que arrastre.
	var ears := camera.global_position if camera else global_position
	var rivers: Dictionary = planet.planet.get_river_network()
	var river := RiverField.surface_at(rivers, to_center)
	var camera_river := RiverField.surface_at(rivers, ears - planet.global_position)
	var reach := base_water_radius + water_sampler.max_wave_height()
	var wave_height := 0.0
	_water_flow = Vector3.ZERO
	# En una cueva bajo tierra firme el mar no llega (Planet.is_sea_blocked): ni nado ni oído.
	var body_dry := false
	var ears_dry := false
	if distance_from_center <= reach or ears.distance_to(planet.global_position) <= reach:
		body_dry = planet.planet.is_sea_blocked(global_position)
		ears_dry = planet.planet.is_sea_blocked(ears)
		wave_height = water_sampler.get_height_at(global_position, current_water_time, planet.global_pos)
		# La corriente sale del mismo muestreo, sin coste extra.
		if not body_dry:
			_water_flow = water_sampler.last_flow

	var water_surface_radius := base_water_radius + wave_height
	if river > water_surface_radius:
		water_surface_radius = river
		body_dry = false
		_water_flow = Vector3.ZERO
	_water_surface_radius = water_surface_radius
	# Banquisa: el hielo del mar apaga el oleaje y SeaIceFloor pone suelo bajo los pies.
	var on_ice := _follow_sea_ice(base_water_radius) and river <= 0.0
	# Para la muestra del frame siguiente: la profundidad no se sabe hasta tener la superficie.
	water_sampler.flow_depth = maxf(_water_surface_radius - distance_from_center, 0.0)
	var mat = planet.water_sphere.mesh_manager.default_material as ShaderMaterial
	mat.set_shader_parameter("water_time", current_water_time)
	_water_surface_center = planet.global_position
	# En un compartimento seco de un barco el agua no existe: sin nado bajo la superficie.
	movement.is_swimming = distance_from_center <= (_water_surface_radius - swimming_offset) \
		and not GridManager.is_point_in_dry_interior(global_position) and not on_ice and not body_dry

	# Chapoteo al cruzar la lámina con los pies. El origen del cuerpo está en los pies, así que la
	# comparación es directa; el nado no sirve de disparador porque arranca mucho más abajo.
	var feet_wet := distance_from_center <= _water_surface_radius and not on_ice and not body_dry
	if feet_wet != _feet_in_water:
		_feet_in_water = feet_wet
		var up := to_center / maxf(distance_from_center, 0.001)
		movement.water_crossed.emit(absf(movement.velocity.dot(up)), feet_wet)

	# En un salto de agua los oídos pueden estar en otro nivel que los pies.
	var camera_surface := maxf(camera_river, base_water_radius + wave_height)
	AudioManager.set_underwater(not on_ice and (not ears_dry or camera_river > 0.0) \
		and ears.distance_to(_water_surface_center) <= camera_surface)


## Nada en el agua de un pozo (Well.swim_surface): la misma superficie esférica que el mar, con el
## radio de su lámina (que es horizontal: perpendicular a la radial), sin olas ni corriente. Flotar,
## bucear, ahogarse, mojarse y el chapoteo van como en el mar.
func _swim_in_well(surface_radius: float) -> void:
	var center := planet.global_position
	var distance := global_position.distance_to(center)
	_water_flow = Vector3.ZERO
	_water_surface_radius = surface_radius
	_water_surface_center = center
	water_sampler.flow_depth = maxf(surface_radius - distance, 0.0)
	movement.is_swimming = distance <= surface_radius - swimming_offset
	var feet_wet := distance <= surface_radius
	if feet_wet != _feet_in_water:
		_feet_in_water = feet_wet
		var up := (global_position - center) / maxf(distance, 0.001)
		movement.water_crossed.emit(absf(movement.velocity.dot(up)), feet_wet)
	var ears := camera.global_position if camera else global_position
	AudioManager.set_underwater(ears.distance_to(center) <= surface_radius \
		and Well.swim_surface(get_tree(), ears, center) > 0.0)


## Coloca el suelo de la banquisa bajo el jugador si el mar está helado donde pisa. Devuelve true
## si camina sobre el hielo: sobre un témpano (SeaIceFloes) o sobre la banquisa cerrada. Témpanos y
## suelo van en su propia capa, que solo el jugador añade a su máscara.
func _follow_sea_ice(sea_radius: float) -> bool:
	var floes: SeaIceFloes = planet.sea_ice_floes
	var on_floe := false
	if floes != null:
		collision_mask |= PhysicsLayers.SEA_ICE_FLOOR
		on_floe = not floes.floe_under(global_position).is_empty()
	var min_ice := SeaIceFloor.PACK_ICE if floes != null else SeaIceFloor.MIN_ICE
	if water_sampler.last_ice < min_ice and _sea_ice_floor == null:
		return on_floe
	if _sea_ice_floor == null:
		_sea_ice_floor = SeaIceFloor.new()
		get_parent().add_child(_sea_ice_floor)
		collision_mask |= PhysicsLayers.SEA_ICE_FLOOR
	var on_pack := _sea_ice_floor.follow(global_position, planet.global_position, sea_radius,
		water_sampler.last_ice, min_ice)
	return on_pack or on_floe


## Nadando junto a un témpano, saltar lo sube encima (el canto asoma medio metro sobre el agua y a
## nado no se puede saltar). Devuelve true si ha subido.
func _try_haul_out() -> bool:
	var floes: SeaIceFloes = planet.sea_ice_floes
	if floes == null:
		return false
	var point := floes.haul_out_point(global_position)
	if not point.is_finite():
		return false
	global_position = point
	velocity = Vector3.ZERO
	movement.velocity = Vector3.ZERO
	reset_physics_interpolation()
	return true



func _physics_process(delta: float):
	var _t0 := Time.get_ticks_usec()
	_physics_step(delta)
	DebugStats.report_cost(&"player:control", Time.get_ticks_usec() - _t0)


func _physics_step(delta: float):
	_update_cannon_charge(delta)
	# Sentado en el trono (o sentándose), el cuerpo no se mueve: lo pone ThroneView.
	if throne_view != null and throne_view.is_busy():
		camera_controller.update_camera_transform()
		return
	if resting != null and resting.is_sleeping():
		# El lecho lleva el cuerpo (RestController). Al despertar, que el barco no aplique de golpe
		# lo que se ha movido durante el sueño.
		if is_instance_valid(_platform_body):
			_platform_prev_xform = _platform_body.global_transform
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
		
	var closest_distance = global_position.distance_to(planets.get_child(0).position)
	for _planet in planets.get_children():
		var distance = global_position.distance_to(_planet.position)
		if distance <= closest_distance:
			closest_distance = distance
			if _planet != null && _planet.planet.has_water && _planet != planet:
				water_sampler.setup(_planet.water_sphere.quadtree_material, _planet.world_map)
			planet = _planet
			building_system.current_planet = planet

	_rebind_worn_materials()

	free_flight_controller.enabled = free_flight_enabled

	if free_flight_enabled:
		collision_model.disabled = true
		camera_controller.camera_pivot.global_position = global_position
		update_free_flight(delta)
		_check_needs_swimming(delta)
	else:
		if Input.is_action_pressed("left_ctrl") || (Input.is_action_pressed("left_shift") && building_system.build_mode):
			return
		collision_model.disabled = false
		# Colocando un blueprint la rueda es suya: ni zoom, aunque el evento se consuma en _input
		# (esto es polling, no llega por evento).
		if not is_placing():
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


# --- La antorcha alzada ---------------------------------------------------------------------------

## Radio (m) del círculo de luz de la antorcha alzada del todo: los espectros (Wraith) no entran.
const TORCH_WARD_RADIUS := 6.0
## Lo que tarda en abrirse del todo al alzarla y en cerrarse al bajarla (s).
const TORCH_WARD_RISE := 0.6
const TORCH_WARD_FALL := 0.35
## La luz de la antorcha alzada: cuánto crece su alcance y su brillo (veces).
const TORCH_WARD_LIGHT_RANGE := 1.6
const TORCH_WARD_LIGHT_ENERGY := 1.8

## Radio (m) del círculo de luz ahora: crece al alzar la antorcha (mantener el ataque con ella en la
## derecha) y se cierra al bajarla.
var torch_ward := 0.0
var _torch_light: OmniLight3D
var _torch_light_range := 0.0
## El fuego de la antorcha (VolumetricFire, que hace parpadear la luz): lleva el brillo de más.
var _torch_fire: Node


## El círculo de luz de un jugador con la antorcha alzada que cubre [point] (más [margin] m), en el
## plano del suelo: {center, radius}, o vacío si no hay ninguno.
static func torch_ward_at(point: Vector3, margin: float) -> Dictionary:
	for node in Engine.get_main_loop().get_nodes_in_group(&"player"):
		var player := node as PlayerController
		# Trepando, nadando o paralizado no la sostiene (y su paso no la cierra: lo hace aquí).
		if player == null or player.torch_ward <= 0.05 or player.is_transfixed() \
				or player.movement.is_swimming or player.climb.is_active():
			continue
		var up := -player.gravity_direction.normalized()
		var flat := (point - player.global_position).slide(up)
		if flat.length() < player.torch_ward + margin and absf((point - player.global_position).dot(up)) < 6.0:
			return {"center": player.global_position, "radius": player.torch_ward}
	return {}


## Si mantiene alzada la antorcha de la derecha (el ataque con ella; ver docs/monsters.md, Espectros).
func _torch_raise_held() -> bool:
	return right_hand_equipped and equiped_weapon != null and equiped_weapon.tool_type == ItemData.ToolType.TORCH \
		and is_holding_atack and not is_transfixed() and not movement.is_swimming and not climb.is_active()


func _update_torch_ward(delta: float) -> void:
	var raised := current_animation == AnimationController.Anim.TORCH_FOCUS \
		or current_animation == AnimationController.Anim.WALK_TORCH_FOCUS
	if raised and not _torch_raise_held():
		raised = false
	var wanted := TORCH_WARD_RADIUS if raised else 0.0
	var rate := TORCH_WARD_RADIUS / (TORCH_WARD_RISE if raised else TORCH_WARD_FALL)
	torch_ward = move_toward(torch_ward, wanted, rate * delta)
	_update_torch_light()


## La luz de la antorcha de la mano crece con el círculo: más alcance y más brillo.
func _update_torch_light() -> void:
	var node := combat.weapon_node() if right_hand_equipped else null
	var light: OmniLight3D = null
	if node != null and is_instance_valid(node):
		if _torch_light != null and is_instance_valid(_torch_light) and node.is_ancestor_of(_torch_light):
			light = _torch_light
		else:
			var found := node.find_children("*", "OmniLight3D", true, false)
			light = found[0] as OmniLight3D if not found.is_empty() else null
	if light != _torch_light:
		_restore_torch_light()
		_torch_light = light
		if light != null:
			_torch_light_range = light.omni_range
			for sibling in light.get_parent().get_children():
				if &"boost" in sibling:
					_torch_fire = sibling
	if _torch_light == null:
		return
	var k := torch_ward / TORCH_WARD_RADIUS
	_torch_light.omni_range = _torch_light_range * lerpf(1.0, TORCH_WARD_LIGHT_RANGE, k)
	if _torch_fire != null and is_instance_valid(_torch_fire):
		_torch_fire.set(&"boost", lerpf(1.0, TORCH_WARD_LIGHT_ENERGY, k))


## Cada cuánto (s) se busca de nuevo el fuego que lleva en las manos.
const TORCH_LOOKUP_EVERY := 0.5
var _carried_fire_light: OmniLight3D
var _carried_fire_clock := 0.0


## Publica el fuego que lleva en la mano (cualquiera de las dos) en el global de shader torch_light:
## xyz su posición, w su brillo (0 sin fuego). Las vetas de gemas (planet_gem.gdshader) lo reflejan
## desde mucho más lejos de lo que alcanza la luz de verdad.
func _publish_torch_light(delta: float) -> void:
	_carried_fire_clock -= delta
	if _carried_fire_clock <= 0.0 or not is_instance_valid(_carried_fire_light):
		_carried_fire_clock = TORCH_LOOKUP_EVERY
		_carried_fire_light = null
		if player_model != null:
			for found in player_model.find_children("*", "OmniLight3D", true, false):
				var light := found as OmniLight3D
				# Un fuego: la luz con su VolumetricFire al lado (lo que la hace parpadear).
				if light.get_parent() != null and light.get_parent().get_children().any(
						func(sibling: Node) -> bool: return &"boost" in sibling):
					_carried_fire_light = light
					break
	var value := Vector4.ZERO
	var light := _carried_fire_light
	if light != null and is_instance_valid(light) and light.is_visible_in_tree() and visible:
		var at := light.global_position
		value = Vector4(at.x, at.y, at.z, light.light_energy)
	RenderingServer.global_shader_parameter_set(&"torch_light", value)


func _restore_torch_light() -> void:
	if _torch_light != null and is_instance_valid(_torch_light):
		_torch_light.omni_range = _torch_light_range
	if _torch_fire != null and is_instance_valid(_torch_fire):
		_torch_fire.set(&"boost", 1.0)
	_torch_light = null
	_torch_fire = null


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
	collision_model.disabled = false
	update_normal_movement(delta)
	movement.use_ai_input = ai_input
	movement.ai_direction = ai_direction


func update_free_flight(delta: float) -> void:
	free_flight_controller.update_free_flight(delta, camera)
	velocity = free_flight_controller.velocity
	move_and_slide()

func rotate_toward_movement(input_dir: Vector3, delta: float):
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


## Primera persona: que la vista no se aparte más de FP_VIEW_GAP del frente del cuerpo. En pleno
## golpe, tambaleándose o muerto el cuerpo va a lo suyo y se para el ratón (trepando, también:
## ver update_normal_movement); si no, el cuerpo se arrastra con la vista (un giro brusco del
## ratón le saca ventaja a _turn_in_place). Rodando no se toca: la voltereta se gira de golpe
## hacia donde rueda, también hacia atrás.
func _keep_view_in_front() -> void:
	var locked := combat.state in [PlayerCombat.State.ATTACK, PlayerCombat.State.STAGGER,
			PlayerCombat.State.DEAD]
	camera_controller.fp_yaw_limit = FP_VIEW_GAP if locked else INF
	if locked or combat.state == PlayerCombat.State.DODGE or not camera_controller.first_person:
		return
	var view := project_on_gravity_plane(-camera.global_transform.basis.z)
	var forward := project_on_gravity_plane(global_transform.basis.z)
	if view == Vector3.ZERO or forward == Vector3.ZERO:
		return
	var up := -gravity_direction.normalized()
	var angle := atan2(up.dot(forward.cross(view)), forward.dot(view))
	var excess := angle - clampf(angle, -FP_VIEW_GAP, FP_VIEW_GAP)
	if excess != 0.0:
		global_basis = Basis(up, excess) * global_basis
		orthonormalize()


## Primera persona, quieto: el cuerpo se queda donde está hasta que la mirada se aparta
## FP_TURN_START de su frente, y entonces se gira hasta ponerse de cara (LookAtIK cubre lo de
## en medio). Si no, mirando atrás la cámara vería el cuerpo por dentro.
func _turn_in_place(delta: float) -> void:
	var target_dir := project_on_gravity_plane(-camera.global_transform.basis.z)
	var forward := project_on_gravity_plane(global_transform.basis.z)
	if target_dir == Vector3.ZERO or forward == Vector3.ZERO:
		return
	var angle := forward.angle_to(target_dir)
	if angle > FP_TURN_START:
		_fp_turning = true
	if _fp_turning:
		rotate_toward_direction(target_dir, delta, 8.0)
		# rotate_toward_direction se para a 5°.
		_fp_turning = angle > deg_to_rad(6.0)

func apply_swimming_pitch(input_dir: Vector3, delta: float):
	var vertical_component = 0.0
	if input_dir.length() > 0.1:
		var camera_forward = -camera.global_transform.basis.z
		var camera_pitch = asin(clamp(camera_forward.dot(gravity_direction), -1.0, 1.0))
		vertical_component = camera_pitch * 0.5 
	
	var target_pitch = 0.0
	if abs(vertical_component) > 0.1:
		target_pitch = clamp(vertical_component * deg_to_rad(swimming_pitch_angle), -deg_to_rad(swimming_pitch_angle), deg_to_rad(swimming_pitch_angle))
	
	current_swimming_pitch = lerp(current_swimming_pitch, target_pitch, delta * swimming_rotation_speed)
	player_model.rotation = Vector3(current_swimming_pitch, 0, 0)

func _apply_platform_movement() -> void:
	if not _platform_body or not is_instance_valid(_platform_body):
		return

	var cur_xform := _platform_body.global_transform
	var prev_xform := _platform_prev_xform

	var delta_basis := cur_xform.basis * prev_xform.basis.inverse()
	var offset := global_position - prev_xform.origin
	global_position = cur_xform.origin + delta_basis * offset
	global_basis = (delta_basis * global_basis).orthonormalized()
	
func _detect_platform_raycast() -> DynamicGridBody:
	var space := get_world_3d().direct_space_state
	var origin := global_position
	var end := origin + gravity_direction.normalized() * PLATFORM_DETACH_DIST
	var query := PhysicsRayQueryParameters3D.create(origin, end)
	query.collision_mask = ray_collision_mask & ~PhysicsLayers.CLIMBABLE
	query.exclude = [get_rid()]

	var result := space.intersect_ray(query)
	if result.is_empty():
		return null

	# También lo plantado en cubierta (un lecho, un cofre), que cuelga del barco más abajo.
	return DynamicGridBody.holding(result["collider"])

func _update_platform_tracking(delta: float) -> void:
	var detected := _detect_platform_raycast()

	if detected:
		_platform_miss_time = 0.0
		if detected != _platform_body:
			if _platform_body:
				_platform_body._is_being_controlled = false
			_platform_body = detected
			_platform_body._is_being_controlled = true
			_platform_prev_xform = _platform_body.global_transform
	elif _platform_body:
		if not is_instance_valid(_platform_body):
			_platform_body = null
		else:
			_platform_miss_time += delta
			if _platform_miss_time > PLATFORM_DETACH_GRACE:
				_platform_body._is_being_controlled = false
				_platform_body = null
				
	if _platform_body and is_instance_valid(_platform_body):
		var platform_up := _platform_body.global_transform.basis.y.normalized()
		var player_up := -gravity_direction.normalized()
		var angle := rad_to_deg(acos(clamp(platform_up.dot(player_up), -1.0, 1.0)))
		if angle > PLATFORM_MAX_TILT_DEG:
			_platform_body._is_being_controlled = false
			_platform_body = null
			return
			
	if _platform_body and is_instance_valid(_platform_body):
		_platform_prev_xform = _platform_body.global_transform

func update_normal_movement(delta: float) -> void:
	_apply_platform_movement()
	gravity_direction = planet.get_gravity_direction(global_position)
	var on_platform := _platform_body != null and is_instance_valid(_platform_body)
	
	if on_platform:
		var platform_up := _platform_body.global_transform.basis.y.normalized()
		up_direction = platform_up
		gravity_direction = -up_direction
	else:
		up_direction = -gravity_direction
	
	movement.on_platform = on_platform and is_on_floor()
	
	var was_swimming = movement.is_swimming
	_check_needs_swimming(delta)
	if movement.is_swimming and not movement.use_ai_input and Input.is_action_just_pressed("jump") \
			and _try_haul_out():
		movement.is_swimming = false
	was_swimming = was_swimming && !movement.is_swimming
	# Trepando, el cuerpo lo lleva la escalada: sin gravedad, input de carrera ni combate.
	if climb.physics_update(delta):
		animation_controller.handle_animations(delta, current_animation, free_flight_enabled)
		camera_controller.fp_yaw_limit = FP_VIEW_GAP
		camera_controller.update_camera_rotation()
		return
	locomotion.pre_update()
	var idle_animation = AnimationController.Anim.IDLE if !right_hand_equipped else equiped_weapon.idle_animation
	var run_animation = AnimationController.Anim.RUN if !right_hand_equipped else equiped_weapon.running_animation
	# Con la antorcha alzada anda: ni corre ni esprinta (lo que eligió con walk_toggle vuelve después).
	var torch_up := _torch_raise_held()
	var chosen_walk := movement.walking
	var chosen_brisk := movement.brisk_blocked
	if torch_up:
		movement.walking = true
		movement.brisk_blocked = true
	var input_dir = movement.handle_run_movement(delta, action_controller.is_attacking, gravity_direction, camera, idle_animation, run_animation)
	movement.handle_jump_movement(delta, planet.gravity_strength, gravity_direction, is_on_floor())

	
	movement.handle_idle_movement(delta, gravity_direction, is_on_floor(), planet.gravity_strength, velocity)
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
	_update_torch_ward(delta)
	_hold_left_torch()

	combat.physics_update(delta, input_dir)
	_update_fp_square(delta)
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
		_turn_in_place(delta)
	_keep_view_in_front()

	if movement.is_swimming:
		apply_swimming_pitch(input_dir, delta)
		if !movement.is_running:
			_apply_water_buoyancy(delta)
		_apply_water_flow()

	if was_swimming:
		current_swimming_pitch = 0.0
		player_model.rotation = Vector3.ZERO

	if on_platform and is_on_floor():
		align_to_gravity(-_platform_body.global_transform.basis.y.normalized(), 1.0)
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

	_update_platform_tracking(delta)
