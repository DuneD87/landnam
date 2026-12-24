class_name CombatBody
extends CombatPart

## El cuerpo dibujado (PlayerModel) en los movimientos de cuerpo entero: voltereta, paso atrás, tambaleo,
## caída al morir y el perfil al apuntar. El cuerpo físico no gira.

## Giro del cuerpo al apuntar quieto con el arco (grados; el tronco pone el resto).
const BOW_STANCE_YAW := -50.0
const THROW_STANCE_YAW := -25.0

## IK de pies y de mirada del esqueleto (pueden faltar).
var foot_ik: SkeletonModifier3D
var look_ik: SkeletonModifier3D
## Giro del cuerpo (grados) al apuntar con el arco quieto: de perfil al blanco.
var stance_yaw: float = 0.0


func setup() -> void:
	foot_ik = _combat.skeleton.get_node_or_null("FootIK")
	look_ik = _combat.skeleton.get_node_or_null("LookAtIK")


## Arranca un movimiento de cuerpo entero de BodyMotion. [push] en mundo.
func start_motion(motion: Dictionary, travel: Callable, push: Vector3, distance: float, power: float) -> void:
	var pose := _combat.pose
	pose.motion = motion
	pose.motion_travel = travel
	pose.motion_push = (_player.player_model.global_basis.inverse() * push).normalized()
	pose.motion_distance = distance
	pose.motion_power = power
	pose.motion_left_first = not pose.motion_left_first
	pose.motion_x = 0.0


## IK de pies y mirada: fuera mientras rueda (el de pies intentaría clavar los pies al suelo en
## plena vuelta y el de mirada giraría la cabeza hacia la cámara); vuelven suaves al terminar.
func set_ik(target: float) -> void:
	if foot_ik:
		foot_ik.influence = target if target <= 0.0 else move_toward(foot_ik.influence, target, 0.12)
	if look_ik:
		look_ik.active = target > 0.0


## De pie otra vez, sin nada de la caída: al reaparecer o cargar.
func stand_up() -> void:
	_combat.ragdoll.stop()
	_player.player_model.transform = Transform3D.IDENTITY
	_combat.pose.death = 0.0
	_combat.pose.tuck = 0.0
	if foot_ik:
		foot_ik.influence = 1.0
	if look_ik:
		look_ik.active = true


func update() -> void:
	var state := _combat.state
	if _is_animated(state):
		_follow_ground(state)
		return
	match state:
		PlayerCombat.State.DODGE:
			_roll()
		PlayerCombat.State.DEAD:
			if _combat.ragdoll.is_running():
				_combat.pose.death = 0.0
				_combat.pose.tuck = 0.0
				return
			_fall()
		_:
			_stand()
			return
	stance_yaw = 0.0


## El movimiento de cuerpo entero de [state] lo pone una animación de Mixamo.
func _is_animated(state: PlayerCombat.State) -> bool:
	match state:
		PlayerCombat.State.DODGE:
			return _combat.channels.uses_mixamo(&"roll" if _combat.dodge.rolling else &"dodge_back")
		PlayerCombat.State.DEAD:
			return _combat.channels.uses_mixamo(&"death")
		PlayerCombat.State.STAGGER:
			return _combat.channels.uses_mixamo(&"hit_react")
	return false


## La pose la pone la animación de Mixamo; aquí solo se evita que se hunda en una ladera
## (el cuerpo sube lo justo para que su punto más bajo quede sobre el suelo real).
func _follow_ground(state: PlayerCombat.State) -> void:
	var pose := _combat.pose
	var dodge := _combat.dodge
	pose.sample_contacts = true
	pose.tuck = 0.0
	pose.roll_x = -1.0
	pose.death = 0.0
	var sample: Dictionary = pose.contact_sample
	var lift := 0.0
	if not sample.is_empty():
		dodge.update_ground()
		lift = RollMotion.ground_lift(sample.points, sample.radii, dodge.ground_normal, dodge.ground_offset)
	var model: Node3D = _player.player_model
	var current := model.transform.origin.y
	model.transform = Transform3D(Basis.IDENTITY, Vector3(0, lerpf(current, lift, 0.5), 0))
	if state != PlayerCombat.State.STAGGER:
		set_ik(0.0)


## Giro y ovillo de la esquiva procedural.
func _roll() -> void:
	var pose := _combat.pose
	var dodge := _combat.dodge
	pose.tuck = 0.0
	if not dodge.rolling:
		# Paso atrás: lo pone entero BodyMotion.BACKSTEP en CombatPose.
		_player.player_model.transform = Transform3D.IDENTITY
		return
	# Posturas clave, vuelta en diagonal y apoyo en el suelo (RollMotion). Los huesos
	# de contacto los mide CombatPose ya encogidos.
	var x := clampf(_combat.state_time / dodge.total_time(), 0.0, 1.0)
	pose.sample_contacts = true
	pose.roll_x = x
	pose.roll_mirror = dodge.mirror
	var sample: Dictionary = pose.contact_sample
	if not sample.is_empty():
		dodge.update_ground()
		_player.player_model.transform = RollMotion.model_transform(x, sample.points, sample.radii, sample.pivot,
			dodge.ground_normal, dodge.ground_offset, dodge.mirror)
	set_ik(0.0)


## Al morir sin muñeco de trapo: cae hacia atrás con un pequeño rebote al dar en el suelo.
func _fall() -> void:
	var time := _combat.death.time
	var x := clampf(time / 0.75, 0.0, 1.0)
	var fall := x * x
	if x >= 1.0:
		fall = 1.0 + 0.04 * sin(minf((time - 0.75) / 0.25, 1.0) * PI)
	var pivot := Vector3(0, 0.0, -0.12)
	var turn := Basis(Vector3.RIGHT, deg_to_rad(-86.0) * fall)
	_player.player_model.transform = Transform3D(turn, pivot - turn * pivot + Vector3(0, 0.14 * x, 0))
	_combat.pose.death = smoothstep(0.2, 1.0, x)
	_combat.pose.tuck = 0.0


## En pie: derecho o, apuntando quieto, de perfil al blanco.
func _stand() -> void:
	_combat.pose.sample_contacts = false
	_combat.pose.roll_x = -1.0
	_combat.pose.tuck = 0.0
	set_ik(0.0 if _combat.strikes.is_airborne() else 1.0)
	stance_yaw = move_toward(stance_yaw, _aim_yaw(), 240.0 * _combat.get_physics_process_delta_time())
	# Recién soltado de una pared, PlayerModel lo sigue colocando la escalada.
	if _player.movement.is_swimming or _player.climb.holds_model():
		return
	var want := Transform3D.IDENTITY
	if absf(stance_yaw) > 0.01:
		want = Transform3D(Basis(Vector3.UP, deg_to_rad(stance_yaw)), Vector3.ZERO)
	if _player.player_model.transform != want:
		_player.player_model.transform = want


## Apuntando con el arco sin moverse, el cuerpo se pone de perfil (los pies con él);
## andando vuelve de frente y el giro lo hace solo el tronco.
func _aim_yaw() -> float:
	var data := _combat.weapon()
	if _combat.state != PlayerCombat.State.AIM or data == null:
		return 0.0
	var yaw := 0.0
	if data.weapon_type == ItemData.WeaponType.BOW and not _combat.channels.uses_mixamo(&"bow"):
		yaw = BOW_STANCE_YAW
	elif data.throwable and not _combat.channels.uses_mixamo(&"throw"):
		yaw = THROW_STANCE_YAW
	if yaw == 0.0:
		return 0.0
	var up := _combat.up_axis()
	var h_speed := (_player.velocity - up * _player.velocity.dot(up)).length()
	yaw *= _combat.pose_feed.aim_weight * (1.0 - clampf(h_speed / 1.5, 0.0, 1.0))
	# En cuesta, girar los pies deja uno muy por encima del otro: se gira menos.
	if _player.is_on_floor():
		yaw *= 1.0 - smoothstep(8.0, 22.0, rad_to_deg(_player.get_floor_normal().angle_to(up)))
	return yaw
