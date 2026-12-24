class_name PoseFeed
extends CombatPart

## Lo que CombatPose necesita saber cada tick para posar el cuerpo: a dónde se apunta, el golpe, la vista.

## Fundido (s) de la corrección de primera persona que mete la hoja en la vista al golpear.
const FP_REACH_BLEND := 0.12

## Peso del giro de cadera del golpe en marcha que se pasa al tronco (CombatPose.swing_twist).
var _run_twist: float = 0.0
## Lo que pesa la pose de apuntar (0-1), sin suavizar.
var aim_weight: float = 0.0


func update(delta: float) -> void:
	var data := _combat.weapon()
	_feed_aim(data, delta)
	_feed_swing(delta)
	_feed_first_person(data, delta)
	_feed_support_hand(data, delta)
	var ranged := _combat.ranged
	_player.camera_controller.aim_target = 1.0 if _combat.state == PlayerCombat.State.AIM \
		and (ranged.aim_held or ranged.draw > 0.2) else 0.0
	_player.camera_controller.aim_zoom = ranged.draw


## Apuntar, tensar y lanzar.
func _feed_aim(data: ItemData, delta: float) -> void:
	var pose := _combat.pose
	var channels := _combat.channels
	var ranged := _combat.ranged
	var aiming := _combat.state == PlayerCombat.State.AIM and data != null and data.is_ranged()
	aim_weight = move_toward(aim_weight, 1.0 if aiming else 0.0, delta * 6.0)
	pose.aim_weight = smoothstep(0.0, 1.0, aim_weight)
	# Al apuntar, la pose lleva el tronco y la cabeza al blanco: si la mirada (LookAtIK, que va
	# antes) también se inclinara hacia la cámara, el tronco se pasaría del blanco y la cabeza,
	# que sube más que los brazos, dejaría la mano de la cuerda en el cuello.
	if _combat.body.look_ik:
		_combat.body.look_ik.influence = 1.0 - pose.aim_weight
	pose.aim_dir = ranged.aim_dir
	pose.draw = ranged.draw
	pose.release = clampf(ranged.release_t, 0.0, 1.0) if ranged.release_t >= 0.0 else 0.0
	pose.throw.draw = ranged.draw
	pose.throw.throw_t = ranged.release_t
	# Con animación (arco, lanza) el modificador solo inclina el tronco hacia el blanco; sin
	# ella (tirachinas) pone también los brazos por IK.
	pose.aim_arms_ik = not (data != null and ((data.weapon_type == ItemData.WeaponType.BOW and channels.uses_mixamo(&"bow"))
		or (data.throwable and channels.uses_mixamo(&"throw"))))
	var upper: Dictionary = channels.clips["upper"]
	pose.upper_hips_yaw = channels.hips_yaw(upper.anim, upper.time) if upper.active else NAN
	if data == null:
		return
	match data.weapon_type:
		ItemData.WeaponType.BOW:
			pose.aim_style = &"bow"
		ItemData.WeaponType.SLINGSHOT:
			pose.aim_style = &"sling"
		_:
			pose.aim_style = &"throw"


## Golpe en marcha: el giro de cadera de su animación va al tronco, con el fundido de su canal.
func _feed_swing(delta: float) -> void:
	var slot := _combat.strikes.slot
	var swing: Dictionary = _combat.channels.clips[slot]
	var swinging: bool = _combat.strikes.on_the_run and slot.begins_with("run") and swing.active
	_run_twist = move_toward(_run_twist, 1.0 if swinging else 0.0,
		delta / (ActionChannels.ATTACK_FADE_IN if swinging else ActionChannels.ATTACK_FADE_OUT))
	_combat.pose.swing_twist = smoothstep(0.0, 1.0, _run_twist)
	if swinging:
		_combat.pose.swing_hips_yaw = _combat.channels.hips_yaw(swing.anim, swing.time)


## Primera persona: el ojo y, golpeando a una criatura, que la hoja no se salga de la vista
## (CombatPose._apply_fp_reach). Talando o picando, el golpe va donde lo pone la animación.
func _feed_first_person(data: ItemData, delta: float) -> void:
	var pose := _combat.pose
	var cam := _player.camera_controller
	pose.fp_eye = _player.appearance_rig.first_person_eye(cam.fp_eye_forward) \
			if cam.first_person and _player.appearance_rig != null else Vector3(NAN, NAN, NAN)
	pose.fp_view = _player.camera.global_basis
	var striking := cam.first_person and _combat.state == PlayerCombat.State.ATTACK and not _combat.strikes.working
	pose.fp_reach = move_toward(pose.fp_reach, 1.0 if striking else 0.0, delta / FP_REACH_BLEND)
	if data != null:
		pose.fp_reach_both = data.two_handed
		pose.fp_blade_mid = (data.blade_start + data.reach) * 0.5 if data.reach > 0.0 else 0.3


## La izquierda en el mango de un arma a dos manos.
func _feed_support_hand(data: ItemData, delta: float) -> void:
	var pose := _combat.pose
	var support := data != null and data.two_handed and pose.grip_right and not _combat.cripple.active() \
		and _combat.state in [PlayerCombat.State.IDLE, PlayerCombat.State.ATTACK, PlayerCombat.State.GUARD] \
		and _combat.offhand.has_arm() and not _combat.calm.one_handed and not _player.movement.is_swimming \
		and not _player.climb.is_active()
	pose.two_hand_grip = move_toward(pose.two_hand_grip, 1.0 if support else 0.0, delta * 12.0)
