class_name NewGameCinematic
extends RefCounted

## La entrada de una partida nueva: elige dónde aterrizar y baja al jugador desde el espacio.

const NewGameLanding := preload("res://scripts/player/new_game_landing.gd")

## El planeta en el que se empieza: el más cercano al marcador de la escena.
var new_game_planet: Node3D
var _tween: Tween
## Dónde se aterriza, en el marco del terreno.
var _landing: Transform3D
var _start_radius: float
var _player: PlayerController


func _init(player: PlayerController) -> void:
	_player = player


func play() -> void:
	if not _player.spawn_point or not is_instance_valid(new_game_planet):
		push_error("Player: falta el marcador o el planeta de nueva partida")
		GameManager._change_state.call_deferred(GameManager.State.MENU)
		return
	if _tween and _tween.is_valid():
		_tween.kill()
	_player.planet = new_game_planet
	var core: Planet = _player.planet.planet
	var map: WorldMapData = _player.planet.world_map.map if _player.planet.world_map != null else null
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
	_landing = landing
	_player.building_system.current_planet = _player.planet
	_player.water.follow_planet(_player.planet)
	# El viewer del marcador carga el destino mientras la cámara desciende desde el espacio.
	_player.spawn_point.global_transform = core.voxel_terrain.global_transform * _landing
	_start_radius = maxf(core.radius * 1.6, _landing.origin.length() + 6000.0)
	_player.input_enabled = false
	_player.free_flight_enabled = false
	_player.free_flight_controller.enabled = false
	_player.collision_shape.disabled = true
	# Camera3D deja de actualizar su transform de render si hereda un Node3D oculto.
	# La cámara debe seguir visible; durante el vuelo se oculta solo el modelo del personaje.
	_player.visible = true
	_player.player_model.visible = false
	_player.velocity = Vector3.ZERO
	_player.movement.velocity = Vector3.ZERO
	if _player.camera_controller.first_person:
		_player.camera_controller._set_first_person(false)
	_player.camera_controller.camera_distance = 8.0
	_player.camera_controller.target_distance = 8.0
	_player.camera.make_current()
	_advance(0.0)
	_player.reset_physics_interpolation()
	_player.camera_controller.camera_pivot.reset_physics_interpolation()
	_player.camera.reset_physics_interpolation()
	print("[Player] Aterrizaje de nueva partida: %s" % WorldMapData.format_latlon(
		WorldMapData.dir_to_latlon(_landing.origin)))
	_tween = _player.create_tween()
	# El cuerpo y la cámara avanzan en física para que el render interpole el mismo recorrido.
	_tween.set_process_mode(Tween.TWEEN_PROCESS_PHYSICS)
	_tween.tween_method(
		_advance,
		0.0, 1.0, _player.cinematic_duration
	).set_ease(_player.cinematic_ease).set_trans(_player.cinematic_trans)
	_tween.tween_callback(_on_finished)


func _advance(progress: float) -> void:
	var terrain: VoxelLodTerrain = _player.planet.voxel_terrain
	var up := _landing.origin.normalized()
	var radius := lerpf(_start_radius, _landing.origin.length(), progress)
	_player.global_transform = terrain.global_transform * Transform3D(_landing.basis, up * radius)
	_player.gravity_direction = _player.planet.get_gravity_direction(_player.global_position)
	_player.up_direction = -_player.gravity_direction
	_player.camera_controller.pitch = lerpf(-1.1, -0.15, progress)
	_player.camera_controller.set_view_frame(_player.up_direction, -_player.global_basis.z)
	_player.camera_controller.update_camera_transform()


func _on_finished() -> void:
	_advance(1.0)
	_player.world_map_ui.restore_markers([])
	# Una partida nueva tiene su propio punto inicial, aunque hubiera otra cargada antes.
	_player.combat.respawn.restore_data({})
	if _player.start_first_person:
		_player.camera_controller.camera_distance = _player.camera_controller.min_distance
		_player.camera_controller.target_distance = _player.camera_controller.min_distance
		_player.camera_controller._set_first_person(true)
	# Equipo inicial de una partida nueva; activar al jugador también ocurre al cargar.
	_player.inventory.add_item(ItemCatalog.get_item(&"stone_pickaxe_01"), 1)
	GameManager.cinematic_completed()
