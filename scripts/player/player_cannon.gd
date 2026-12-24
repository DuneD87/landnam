class_name PlayerCannon
extends RefCounted

## El cañón de mano: se carga mientras se mantiene el gatillo y dispara al soltarlo.

## Altura de la boca del cañón sobre el origen de PlayerModel, que está a ras de pies. Es la del
## centro de la cápsula del jugador (0.901 en third_person_player.tscn): la bala sale del pecho.
const MUZZLE_HEIGHT := 0.9
## Segundos manteniendo el gatillo para llegar al boquete máximo. La carga escala el RADIO, y el
## radio decide la energía, así que un disparo cargado del todo cuesta ~500 veces más que uno seco.
const CHARGE_TIME := 3.0

## Gatillo del cañón: se carga mientras se mantiene y dispara al soltar. La acumulación va en
## _physics_process y no por eventos, para que funcione igual en vuelo libre, cuyo camino de input
## corta antes de llegar al ataque.
var _charging: bool = false
var _charge: float = 0.0
var _player: PlayerController


func _init(player: PlayerController) -> void:
	_player = player


## Si lo lleva en la mano.
func is_held() -> bool:
	return _player.right_hand_equipped and _player.equiped_weapon != null \
		and _player.equiped_weapon.weapon_type == ItemData.WeaponType.CANNON


func begin_charge() -> void:
	_charging = true
	_charge = 0.0


## Acumula la carga y dispara en cuanto el gatillo deja de estar pulsado. Se resuelve por sondeo y
## no por el evento de soltar porque el camino de input se corta en varios sitios (menús, vuelo
## libre) y un release perdido dejaría el gatillo cargado para siempre.
func update(delta: float) -> void:
	if not _charging:
		return

	if _player.inventory_ui.visible or _player.grid_manipulator_menu.visible or _player.world_map_ui.visible:
		_charging = false
		return

	if Input.is_action_pressed("attack_1"):
		_charge = minf(_charge + delta, CHARGE_TIME)
		return

	_charging = false
	_fire(_charge / CHARGE_TIME)


## Lanza una bala desde el centro del personaje hacia donde mira la cámara. En vuelo libre el
## modelo está oculto y la colisión desactivada, pero el cuerpo sí sigue a la cámara
## (update_free_flight hace move_and_slide), así que el origen vale igual en los dos modos.
func _fire(charge: float) -> void:
	var muzzle = _player.player_model.global_position - _player.gravity_direction * MUZZLE_HEIGHT
	var blast := lerpf(Cannonball.DEFAULT_RADIUS, Cannonball.MAX_CHARGED_RADIUS, clampf(charge, 0.0, 1.0))
	_player.action_controller.fire_cannonball(_player.camera, muzzle, _player.equiped_weapon, _player.planet, blast)
