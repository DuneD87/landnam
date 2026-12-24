class_name PlayerPlatform
extends RefCounted

## El barco (DynamicGridBody) sobre el que está el jugador: lo detecta bajo los pies y lo lleva con él.

## Hasta dónde se busca la cubierta bajo los pies (m), lo inclinada que puede ir (°) y lo que se tarda en
## darla por perdida (s).
const DETACH_DIST := 2.5
const MAX_TILT_DEG := 75.0
const DETACH_GRACE := 0.2

var body: DynamicGridBody = null
## Cómo estaba el barco en el paso anterior: lo que se ha movido desde entonces mueve al jugador.
var prev_xform: Transform3D
var miss_time: float = 0.0
var _player: PlayerController


func _init(player: PlayerController) -> void:
	_player = player


func is_aboard() -> bool:
	return body != null and is_instance_valid(body)


## Se sube a [ship]: a partir de ahora lo lleva.
func board(ship: DynamicGridBody) -> void:
	miss_time = 0.0
	if ship == body:
		return
	if body:
		body._is_being_controlled = false
	body = ship
	body._is_being_controlled = true
	prev_xform = body.global_transform


func leave() -> void:
	if is_instance_valid(body):
		body._is_being_controlled = false
	body = null


## Mueve al jugador lo que se ha movido el barco.
func carry() -> void:
	if not is_aboard():
		return

	var cur_xform := body.global_transform
	var prev_xform := prev_xform

	var delta_basis := cur_xform.basis * prev_xform.basis.inverse()
	var offset := _player.global_position - prev_xform.origin
	_player.global_position = cur_xform.origin + delta_basis * offset
	_player.global_basis = (delta_basis * _player.global_basis).orthonormalized()


## El barco que hay bajo los pies.
func _detect() -> DynamicGridBody:
	var space := _player.get_world_3d().direct_space_state
	var origin := _player.global_position
	var end := origin + _player.gravity_direction.normalized() * DETACH_DIST
	var query := PhysicsRayQueryParameters3D.create(origin, end)
	query.collision_mask = _player.ray_collision_mask & ~PhysicsLayers.CLIMBABLE
	query.exclude = [_player.get_rid()]

	var result := space.intersect_ray(query)
	if result.is_empty():
		return null

	# También lo plantado en cubierta (un lecho, un cofre), que cuelga del barco más abajo.
	return DynamicGridBody.holding(result["collider"])


## Al acabar el paso: se sube al barco que pisa, o deja el que ya no.
func track(delta: float) -> void:
	var detected := _detect()

	if detected:
		board(detected)
	elif body:
		if not is_instance_valid(body):
			body = null
		else:
			miss_time += delta
			if miss_time > DETACH_GRACE:
				leave()

	if is_aboard():
		var platform_up := body.global_transform.basis.y.normalized()
		var player_up := -_player.gravity_direction.normalized()
		var angle := rad_to_deg(acos(clamp(platform_up.dot(player_up), -1.0, 1.0)))
		if angle > MAX_TILT_DEG:
			leave()
			return

	if is_aboard():
		prev_xform = body.global_transform
