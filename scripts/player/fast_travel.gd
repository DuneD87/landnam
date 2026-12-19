class_name FastTravel
extends Node

## Viaje rápido para depurar: con "fasttravel on" en la consola (ajuste debug/fast_travel, que se
## guarda en user://settings.cfg), Ctrl + clic en el mapa del mundo (WorldMapUI) deja al jugador de
## pie en ese punto.
##
## La altura sale del SDF del generador (NewGameLanding.surface_radius_at), que responde aunque el
## destino no esté cargado; no incluye lo cavado ni lo construido. En el mar, el jugador aparece
## flotando en la superficie. En tierra se queda quieto en el sitio (_awaiting_ground, como al
## empezar partida) hasta que el suelo tiene colisión, o como mucho GROUND_TIMEOUT segundos.

const SETTING := "debug/fast_travel"
## Margen de los pies sobre el suelo del SDF y sobre el agua (m).
const FOOT_CLEARANCE := 1.0
const SEA_CLEARANCE := 0.3
const GROUND_CONFIRMATIONS := 3
const GROUND_POLL := 0.1
const GROUND_TIMEOUT := 15.0

const Landing := preload("res://scripts/player/new_game_landing.gd")

var _player: PlayerController
## Cada viaje invalida la espera del anterior.
var _version := 0


static func is_enabled() -> bool:
	return bool(SettingsManager.value(SETTING))


func setup(player: PlayerController) -> void:
	_player = player
	name = "FastTravel"


## Lleva al jugador a [world_dir] (dirección desde el centro del planeta, en el marco global, la de
## WorldMapData.uv_to_dir). Devuelve false si no se puede (sin planeta, muerto, en el trono o sin
## suelo ni mar en ese punto).
func travel(world_dir: Vector3) -> bool:
	var p := _player
	if p == null or p.planet == null or p.combat.is_dead():
		return false
	if p.throne_view != null and p.throne_view.is_busy():
		return false
	var core: Planet = p.planet.planet
	if core == null or core.voxel_terrain == null:
		return false
	var frame := core.voxel_terrain.global_transform
	var local_dir := (frame.basis.inverse() * world_dir).normalized()
	var on_water := false
	var radius := Landing.new().surface_radius_at(core, local_dir)
	if is_finite(radius):
		radius += FOOT_CLEARANCE
	elif core.has_water:
		# surface_radius_at no baja del nivel del mar: ahí hay agua.
		radius = core.radius - core.water_radius + SEA_CLEARANCE
		on_water = true
	else:
		return false

	if p.resting != null:
		p.resting.close(false)
	if p.riding != null:
		p.riding.release()
	if p.climb != null and p.climb.is_active():
		p.climb.cancel()

	var target := frame * (local_dir * radius)
	var up := (target - frame.origin).normalized()
	# El mismo giro para el cuerpo y la cámara: el rumbo relativo se conserva.
	var old_up := p.global_basis.y.normalized()
	var turn := Basis(Quaternion(old_up, up)) if old_up.dot(up) > -0.999 \
		else Basis(old_up.cross(Vector3.RIGHT if absf(old_up.x) < 0.9 else Vector3.FORWARD).normalized(), PI)
	var camera := p.get_viewport().get_camera_3d()
	var view_forward := turn * (-camera.global_basis.z) if camera != null else turn * (-p.global_basis.z)
	p.global_transform = Transform3D((turn * p.global_basis).orthonormalized(), target)
	p.velocity = Vector3.ZERO
	p.movement.velocity = Vector3.ZERO
	p.movement.gravity_velocity = 0.0
	p.movement.is_falling = false
	p.movement.is_jumping = false
	p._platform_body = null
	p.reset_physics_interpolation()
	p.update_nearest_planet()
	if p.planet != null:
		p.gravity_direction = p.planet.get_gravity_direction(p.global_position)
		p.up_direction = -p.gravity_direction
	p.camera_controller.set_view_frame(p.up_direction, view_forward)
	p.camera_controller.update_camera_transform()

	_version += 1
	if on_water:
		p._awaiting_ground = false
	else:
		_hold_until_ground(_version)
	return true


func _hold_until_ground(version: int) -> void:
	var p := _player
	p._awaiting_ground = true
	var confirmations := 0
	var waited := 0.0
	while confirmations < GROUND_CONFIRMATIONS and waited < GROUND_TIMEOUT:
		await get_tree().create_timer(GROUND_POLL).timeout
		if version != _version or not is_instance_valid(p):
			return
		waited += GROUND_POLL
		confirmations = confirmations + 1 if p.is_ground_ready() else 0
	p._awaiting_ground = false
