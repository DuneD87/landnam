class_name PlayerGuard
extends CombatPart

## La guardia del jugador: con qué se para, alzarla y bajarla, y lo que pasa al encajar, parar o no aguantar
## un golpe. Lo que para y lo que cuesta lo lleva Guard.

## Un toque al botón de guardia la deja alzada al menos esto: el gesto de la parada entero.
const MIN_TIME := 0.25
## Animaciones de guardia (canal de tronco y brazos) según con qué se para: alzarla (acaba en la
## pose de sostenerla), sostenerla y encajar un golpe (empieza y acaba en ella). Sin "raise", el
## fundido del canal la alza; sin "hit", el golpe solo sacude el tronco (HitReact).
const ANIMS := {
	&"shield": {"raise": &"shield_block", "hold": &"shield_block_idle", "hit": &"shield_block_hit"},
	&"two_handed": {"hold": &"greatsword_block_idle", "hit": &"greatsword_block_hit"},
}
## Ritmo de alzar el escudo (a 1,4 queda arriba a los ~0,25 s: lo que dura la ventana de parada)
## y de encajar un golpe.
const RAISE_SPEED := 1.4
const HIT_SPEED := 1.3

## Se mantiene el botón de guardia.
var held: bool = false
## Empujón que deja un golpe encajado en guardia (m/s, se va apagando).
var push: Vector3 = Vector3.ZERO


## Con qué se para ahora: el arma si es a dos manos y para golpes; si no, el escudo, si lo hay y
## la derecha lleva un arma de una mano cuerpo a cuerpo, una herramienta o nada. null = sin guardia
## (arco, tirachinas, o una lanza sin escudo: el clic derecho apunta).
func item() -> ItemData:
	var data := _combat.weapon()
	if data != null and data.two_handed:
		return data if data.guard_reduction > 0.0 else null
	if _combat.offhand.shield_data == null or (data != null and data.is_left_handed()) or not _combat.offhand.has_arm() \
			or (_player.loadout != null and not _player.loadout.hands_ready):
		return null
	return _combat.offhand.shield_data


## Se puede alzar ahora.
func can_raise() -> bool:
	if _combat.cripple.active() or _combat.status.blocks(&"attack") or item() == null:
		return false
	if _player.movement.is_swimming or _player.movement.is_falling or _player.movement.is_jumping:
		return false
	match _combat.state:
		PlayerCombat.State.IDLE:
			return true
		PlayerCombat.State.DODGE:
			return _combat.state_time >= _combat.dodge.total_time() * 0.82
	return false


func start() -> void:
	var guard := _combat.guard
	guard.item = item()
	_combat.pose.guard_style = &"two_handed" if guard.item.two_handed else &"shield"
	_combat.set_state(PlayerCombat.State.GUARD)
	guard.raise()
	var anims: Dictionary = ANIMS[_combat.pose.guard_style]
	if anims.has("raise"):
		_combat.channels.play("upper", anims.raise, RAISE_SPEED)
	else:
		_combat.channels.play("upper", anims.hold, 1.0)


## Sin nada con qué parar (se ha soltado o guardado), la guardia se baja.
func drop_if_bare() -> void:
	if _combat.state == PlayerCombat.State.GUARD and item() == null:
		_combat.set_state(PlayerCombat.State.IDLE)


func update(delta: float) -> void:
	_combat.state_time += delta
	push = push.move_toward(Vector3.ZERO, push.length() * 6.0 * delta + 0.5 * delta)
	if _combat.guard.item != item():
		_combat.set_state(PlayerCombat.State.IDLE)
		return
	# Soltar el botón la baja, pero un toque dura al menos el gesto de la parada.
	if not held and _combat.state_time >= maxf(MIN_TIME, _combat.guard.item.parry_window):
		_combat.set_state(PlayerCombat.State.IDLE)
		return
	# Alzarla y encajar un golpe acaban en la pose de sostenerla (un ciclo): de ahí, a sostenerla.
	if not _combat.channels.clips["upper"].active:
		_combat.channels.switch_to("upper", ANIMS[_combat.pose.guard_style].hold, 1.0)


## La pose de guardia (CombatPose.guard, que la lleva al frente) entra y sale con su animación.
func update_blend() -> void:
	var up: Dictionary = _combat.channels.clips["upper"]
	_combat.pose.guard = smoothstep(0.0, 1.0, up.weight) if _is_guard_anim(up.anim) else 0.0


func _is_guard_anim(anim_name: StringName) -> bool:
	for anims: Dictionary in ANIMS.values():
		if anim_name in anims.values():
			return true
	return false


## El barrido detecta el cuerpo. Para el choque se usa la cara exterior del escudo
## o el punto del filo más próximo, sin alterar dónde acertó el ataque.
func _contact(info: DamageInfo, perfect: bool) -> Vector3:
	var gear := _combat.held.weapon if _combat.guard.item.two_handed else _combat.offhand.shield
	if not is_instance_valid(gear) or not gear.is_visible_in_tree():
		return info.point
	var point := info.point
	if _combat.guard.item.two_handed:
		var frame := _combat.held.right_grip.global_transform
		var start := frame * (Vector3.UP * _combat.guard.item.blade_start)
		var end := frame * (Vector3.UP * _combat.guard.item.reach)
		point = Geometry3D.get_closest_point_to_segment(info.point, start, end)
	else:
		point = gear.global_position + gear.global_basis.z * 0.07
	# Durante la subida el arma aún puede estar a la espalda.
	point = info.point + (point - info.point).limit_length(0.52)
	var power := 1.0 if perfect else 0.42
	if _player.camera_controller.first_person:
		power *= 0.3
	_combat.hit_react.flash(point, CombatFx.HIT_GOLD if perfect else CombatFx.HIT_STEEL, gear, power)
	return point


func on_blocked(info: DamageInfo, _cost: float) -> void:
	var point := _contact(info, false)
	CombatFx.play(_combat.guard.item.guard_sound, point, {"pitch": randf_range(0.94, 1.06)})
	var anims: Dictionary = ANIMS[_combat.pose.guard_style]
	if anims.has("hit") and _combat.channels.plays("upper", anims.hold):
		_combat.channels.switch_to("upper", anims.hit, HIT_SPEED)
	if _combat.guard.item.guard_sound != &"block_wood":
		CombatFx.sparks(_player, point, -info.direction, 0.6)
	push = _combat.flat(info.direction) * info.knockback * 4.0
	_player.camera_controller.add_shake(clampf(0.06 + info.knockback * 0.08, 0.06, 0.25))
	_combat.hit_react.flinch(info.direction, _combat.up_axis(), 0.35)
	_combat.hud.flash_stamina()


## La parada desvía el arma de inmediato. El golpe de respuesta puede cortar el gesto.
func on_parried(info: DamageInfo) -> void:
	var point := _contact(info, true)
	CombatFx.parry(_player, point, -info.direction)
	_player.camera_controller.impact(-info.direction, 1.9)
	if _combat.state == PlayerCombat.State.GUARD:
		_combat.channels.switch_to("upper", ANIMS[_combat.pose.guard_style].hit, HIT_SPEED * 1.25)
		_combat.hit_react.flinch(info.direction, _combat.up_axis(),
			0.2 if _player.camera_controller.first_person else 0.48)
		_combat.hit_react.hold_impact(0.06)
	_combat.counter.open(info.source, false)
	_combat.hud.note_enemy_hit(info.source, 0.0)
	Progression.reward(_player, &"parry")


## Sin aguante para pararlo: la guardia cede y tambalea (lo que pasa del golpe llega después).
func on_broken(info: DamageInfo) -> void:
	CombatFx.play(&"guard_break", info.point)
	if _combat.guard.item.guard_sound != &"block_wood":
		CombatFx.sparks(_player, info.point, -info.direction, 0.8)
	_combat.hurt.stagger(info)
