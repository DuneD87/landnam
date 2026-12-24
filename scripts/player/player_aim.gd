class_name PlayerAim
extends RefCounted

## Lo que apunta el jugador con el centro de la pantalla: un rayo por fotograma, que reparte entre la obra,
## lo que se quita con el martillo, la cerca, los objetos del suelo y los bloques, por ese orden.

## Lo apuntado a mano (ray_distance), como lo da intersect_ray; vacío si no hay nada.
var hit: Dictionary = {}
var _player: PlayerController


func _init(player: PlayerController) -> void:
	_player = player


func update() -> void:
	hit = {}
	var camera := _player.camera
	if not camera or not camera.current:
		return

	var screen_center := _player.get_viewport().get_visible_rect().size * 0.5
	var player_rid: RID = _player.get_rid()
	var ray_distance := _player.ray_distance
	var cam_origin := camera.project_ray_origin(screen_center)
	var cam_dir := camera.project_ray_normal(screen_center)
	var extra := 0.0 if _player.free_flight_enabled else camera.global_position.distance_to(_player.global_position)
	var cam_query := PhysicsRayQueryParameters3D.create(cam_origin, cam_origin + cam_dir * (ray_distance + extra))
	cam_query.collision_mask = _player.ray_collision_mask
	if player_rid.is_valid():
		cam_query.exclude = [player_rid]

	var cam_hit := _player.get_world_3d().direct_space_state.intersect_ray(cam_query)
	var reference_pos := camera.global_position if _player.free_flight_enabled else _player.global_position
	var in_reach := not cam_hit.is_empty() and reference_pos.distance_to(cam_hit["position"]) <= ray_distance
	var building := _player.building_system
	var site := _player.site_builder
	var fencing := _player.fencing
	# Una obra se apunta aunque detrás no haya nada; apuntándola, el martillo no pone ni quita bloques
	# sueltos: su clic es para la obra (SiteBuilder).
	if site:
		site.update_aim(cam_origin, cam_dir, ray_distance + extra, cam_hit, reference_pos, ray_distance)
	# Un colocable en la mano, o una puerta, se ponen también en lo construido de una obra; lo suelto por
	# construir se apunta con todo lo del martillo.
	var on_site := site != null and site.is_aiming() and not building.is_hand_prop() \
		and (not (building.is_prop_mode() or building.is_ground_mode()) or building.is_sail_mode() or site.on_single())
	# Con el martillo en modo quitar, lo plantado en el suelo (bebedero, trono...) que esté delante
	# del bloque apuntado es lo que se quita (PlacedRemover): sin resalte de bloque.
	if _player.placed_remover:
		_player.placed_remover.update_aim(cam_origin, cam_dir, cam_hit, reference_pos, ray_distance,
			not on_site and not _player.is_placing() and not (fencing != null and fencing.active()))
		if _player.placed_remover.is_aiming():
			building.clear_target()
			if in_reach:
				hit = cam_hit
			return
	# Colocando un blueprint (barco, pozo, casa) el martillo no apunta: sin esto su ghost (el cubo, el
	# resalte de la celda) se veía junto al del blueprint.
	if _player.is_placing():
		building.clear_target()
		return
	if fencing != null and fencing.active():
		# Con una cerca en el martillo, el rayo es para ella (PlayerFencing): ni bloques ni obras.
		building.clear_target()
		hit = cam_hit if in_reach else {}
		fencing.aim(hit)
		return
	if _player.survival.hammer_item() != null:
		# Con un objeto del suelo en el martillo (B → Objetos), tampoco: apunta SurvivalActions.
		building.clear_target()
		hit = cam_hit if in_reach else {}
		return
	if on_site and not site.clicks_single() and building.aim_site(site.site, cam_origin, cam_dir, ray_distance + extra):
		return
	if on_site or not in_reach:
		if building.build_mode:
			building.clear_target()
		if in_reach:
			hit = cam_hit
		return

	hit = cam_hit
	if building.build_mode:
		building.process_raycast(hit["collider"], hit["normal"], hit["position"], hit)
