class_name PlayerGaits
extends RefCounted

## Lo deprisa que va a pie el jugador: andar, correr, esprintar y lo que se gana yendo por un camino.

## Andar: la animación (walk_relaxed, de ActorCore) avanza WALK_CLIP_SPEED m/s a ritmo 1 (lo
## que retrocede el pie apoyado, medido sobre este cuerpo). Se reproduce a walk_anim_rate y el
## cuerpo va a la velocidad que le toca a ese ritmo, así los pies no patinan.
const WALK_CLIP_SPEED := 0.50
## Correr va a RUN_SPEED y esprintar a SPRINT_SPEED; sus animaciones, como la de andar, se reproducen
## al ritmo de su velocidad (RunCarry.rate). Trepar va a la velocidad de andar (ClimbController).
const RUN_SPEED := 4.0
const SPRINT_SPEED := 6.0
## Ir por un camino (update_path_pace): cada cuánto se mira (s) y lo que tarda en cambiar el ritmo (s).
const PATH_CHECK := 0.25
const PATH_BLEND := 0.6

var _path_check_left := 0.0
var _on_path := false
var _player: PlayerController


func _init(player: PlayerController) -> void:
	_player = player


## Las velocidades de Movement, al crear al jugador.
func setup() -> void:
	_player.movement.walk_speed = WALK_CLIP_SPEED * _player.walk_anim_rate
	_player.movement.brisk_speed = Locomotion.BRISK_CLIP_SPEED
	_player.movement.speed = RUN_SPEED
	_player.movement.sprint_speed = SPRINT_SPEED
	_set_rates()


## La animación de andar al ritmo de su velocidad, con lo que se va más deprisa por un camino
## (Movement.path_scale): los pies no patinan. La de correr la lleva Locomotion.
func _set_rates() -> void:
	var tree := _player.animation_controller.animation_tree
	if tree:
		tree.set("parameters/walk_scale/scale", _player.walk_anim_rate * _player.movement.path_scale)


## Por una calzada, una calle o una senda (Road.on_path) se va Road.PATH_PACE veces más deprisa. Se
## mira cada PATH_CHECK s con los pies en el suelo, y se pasa de un ritmo al otro en PATH_BLEND s.
func update_path_pace(delta: float) -> void:
	_path_check_left -= delta
	if _path_check_left <= 0.0:
		_path_check_left = PATH_CHECK
		_on_path = _player.is_on_floor() and not _player.movement.is_swimming and not _player.free_flight_enabled \
			and Road.on_path(_player.planet, _player.global_position)
	var target := Road.PATH_PACE if _on_path else 1.0
	if is_equal_approx(_player.movement.path_scale, target):
		return
	_player.movement.path_scale = move_toward(_player.movement.path_scale, target, delta * (Road.PATH_PACE - 1.0) / PATH_BLEND)
	_set_rates()
