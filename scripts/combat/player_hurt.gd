class_name PlayerHurt
extends CombatPart

## Lo que pasa al jugador cuando lo hieren: el sobresalto, tambalearse, perder un miembro o romperse algo.

## Guardia del jugador: un golpe que la supera le hace tambalearse.
const POISE := 24.0
## Lo que dura el tambaleo procedural y el de Mixamo (a HIT_ANIM_SPEED).
const STAGGER_TIME := 0.55
const STAGGER_ANIM_TIME := 0.59
const HIT_ANIM_SPEED := 1.3

## Empujón del tambaleo (m/s).
var _knock: Vector3 = Vector3.ZERO
## Dirección y fuerza del último golpe encajado (para cómo cae al morir).
var last_push: Vector3 = Vector3.ZERO
## La última criatura que le ha herido y cuándo (s), por si lo mata y se lo come (PlayerDeath._devourer).
var last_attacker: Node = null
var last_attack_time: float = -INF


func _stagger_time() -> float:
	return STAGGER_ANIM_TIME if _combat.channels.uses_mixamo(&"hit_react") else STAGGER_TIME


## Le ha dado el golpe [info], que le quita [applied] (HealthComponent.hit_received).
func on_hit(info: DamageInfo, applied: float) -> void:
	if _combat.state == PlayerCombat.State.DEAD:
		return
	_combat.calm.alarm()
	if info.source is NPCController:
		last_attacker = info.source
		last_attack_time = Time.get_ticks_msec() / 1000.0
	var up := _combat.up_axis()
	if info.guarded == Guard.Result.BLOCKED:
		# Lo que pasa a través de la guardia: duele, pero ni tambalea ni arranca un quejido salvo
		# que sea mucho.
		_combat.hud.flash_damage(clampf(applied / 40.0, 0.15, 0.6))
		if applied >= 12.0:
			CombatFx.play(_combat.voice(&"player_hurt"), _player.global_position)
		return
	var push_dir := _combat.flat(info.direction)
	last_push = push_dir * clampf(35.0 + applied * 1.2 + info.poise * 0.8, 35.0, 110.0) + up * 8.0
	var strength := clampf(0.65 + applied / 36.0, 0.75, 1.2)
	_combat.hit_react.flinch(info.direction, up, strength * (0.55 if _player.camera_controller.first_person else 1.0))
	_combat.hit_react.hold_impact(0.10)
	_combat.hit_react.flash(info.point, CombatFx.HIT_RED)
	CombatFx.contact(_player, info, CombatFx.HIT_RED, strength)
	_player.camera_controller.impact(push_dir, strength * 1.4)
	_player.camera_controller.add_shake(clampf(applied / 90.0, 0.06, 0.28))
	_combat.hud.flash_damage(clampf(applied / 30.0, 0.52, 1.0))
	CombatFx.play(_combat.voice(&"player_hurt"), _player.global_position)
	if _player.health_component.health - applied <= 0.0:
		return
	# Los golpes pesados y los de dos manos aguantan mientras se descargan (hyperarmor). Con la
	# guardia rota ya se tambalea (PlayerGuard.on_broken).
	var poise := POISE + (_player.progression.poise_bonus() if _player.progression != null else 0.0)
	if info.poise >= poise + _combat.strikes.armor() and _combat.state != PlayerCombat.State.DODGE \
			and info.guarded != Guard.Result.BROKEN:
		stagger(info)
	elif _combat.state != PlayerCombat.State.STAGGER and _combat.state != PlayerCombat.State.DODGE and _combat.strikes.armor() <= 0.0:
		_combat.hit_react.recoil(info, clampf(0.14 + info.knockback * 0.32, 0.18, 0.46))


## Sin la mano que lo sostiene, el arma vuelve al inventario: el arco y el tirachinas se tensan con
## la derecha, y las armas a dos manos necesitan las dos.
func on_limb_lost(zone: StringName, _cut: Dictionary) -> void:
	_player.camera_controller.add_shake(0.45)
	_combat.hud.flash_damage(1.0)
	_combat.offhand.refresh()
	_combat.guarding.drop_if_bare()
	var data := _combat.weapon()
	if data == null:
		return
	if zone == &"right_arm" or (zone == &"left_arm" and (data.is_left_handed() or data.two_handed)):
		_player.equipment.unequip_held()
		_player.inventory.inventory_changed.emit()


## Romperse algo se nota: sacudida, destello y quejido.
func on_status_applied(effect: StatusEffect) -> void:
	if not effect.data.impairs_zone:
		return
	_player.camera_controller.add_shake(0.35)
	_combat.hud.flash_damage(0.8)
	CombatFx.play(_combat.voice(&"player_hurt"), _player.global_position)


## Se tambalea con el golpe [info]: corta lo que estuviera haciendo.
func stagger(info: DamageInfo) -> void:
	_combat.strikes.abort()
	if _combat.state == PlayerCombat.State.AIM:
		_combat.ranged.end(true)
	var push := _combat.flat(info.direction)
	if push == Vector3.ZERO:
		push = -_combat.body_forward()
	_knock = push * maxf(info.knockback, 1.2) / (_stagger_time() * 0.5)
	_combat.channels.stop("upper")
	_combat.set_state(PlayerCombat.State.STAGGER)
	if _combat.channels.uses_mixamo(&"hit_react"):
		_combat.channels.play("full", &"hit_react", HIT_ANIM_SPEED)
	else:
		# Trastabilla hacia donde empuja el golpe (BodyMotion.STAGGER): lo que recorre el cuerpo
		# con la velocidad de update, para que los pies apoyados no patinen.
		_combat.body.start_motion(BodyMotion.STAGGER, BodyMotion.stagger_travel, push,
			_knock.length() * _stagger_time() * (1.0 / 1.8 - 0.9 / (1.8 * 1.8)), clampf(info.poise / 40.0, 0.6, 1.3))


func update(delta: float) -> void:
	_combat.state_time += delta
	var x := clampf(_combat.state_time / _stagger_time(), 0.0, 1.0)
	_combat.motion = _knock * maxf(0.0, 1.0 - x * 1.8)
	if _combat.pose.motion_x >= 0.0:
		_combat.pose.motion_x = x
	if _combat.state_time >= _stagger_time():
		_combat.channels.stop("full")
		_combat.pose.motion_x = -1.0
		_combat.set_state(PlayerCombat.State.IDLE)
