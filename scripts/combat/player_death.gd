class_name PlayerDeath
extends CombatPart

## Morir: la caída, el charco, si se lo comen, el cartel y cuándo reaparece (PlayerRespawn).

## Cuándo sale el cartel y cuándo reaparece (s).
const SCREEN_DELAY := 1.3
const RESPAWN_DELAY := 5.0
## El charco bajo el cuerpo: cuándo sale (s, ya asentado el muñeco), su tamaño (m) y lo que tarda
## en extenderse (s).
const POOL_DELAY := 1.6
const POOL_SIZE := Vector2(2.2, 2.8)
const POOL_GROW := 14.0
## Devorado (Devouring): lo mata una fiera que come carne si le ha herido hace menos de esto (s; el
## que se desangra de sus heridas también) y sigue a menos de KILLER_RANGE (m). Acabado, el cartel
## de HAS MUERTO dura DEVOURED_RESPAWN_DELAY (s) hasta reaparecer.
const KILLER_MEMORY := 30.0
const KILLER_RANGE := 40.0
const DEVOURED_RESPAWN_DELAY := 3.5
## Desde cuándo (s tras morir) se puede saltar.
const SKIP_AFTER := 0.5
## Ritmo de la animación de Mixamo.
const ANIM_SPEED := 1.15

## Segundos desde que murió.
var time: float = 0.0
## Ya hay charco bajo el cuerpo de esta muerte.
var _pool: bool = false


func on_died() -> void:
	if _combat.state == PlayerCombat.State.DEAD:
		return
	_combat.strikes.abort()
	_combat.ranged.end()
	_combat.counter.clear()
	_combat.hit_react.reset()
	_combat.guarding.held = false
	_combat.offhand.hide_shield()
	_combat.release_lock()
	_combat.hurtbox.set_enabled(false)
	_combat.set_state(PlayerCombat.State.DEAD)
	time = 0.0
	_pool = false
	_combat.channels.stop("upper")
	if _combat.channels.uses_mixamo(&"death"):
		_combat.channels.play("full", &"death", ANIM_SPEED, 0.0, true)
	else:
		# Cae como un muñeco desde la pose que tenga, empujado por el golpe que lo mata.
		_player.player_model.transform = Transform3D.IDENTITY
		_combat.ragdoll.gravity = _gravity()
		_combat.ragdoll.skip_bones = _combat.body_damage.dismemberment.lost_bone_names()
		_combat.ragdoll.start(_player.velocity, _combat.hurt.last_push)
	_combat.body.set_ik(0.0)
	var killer := _devourer()
	if killer != null:
		_combat.devouring.start(killer)
	# Si se lo van a comer aún no muere: grita, y el estertor llega mientras se lo comen.
	CombatFx.play(_combat.voice(&"player_agony" if _combat.devouring.is_active() else &"player_death"), _player.global_position)
	_player.equipment.leave_death_loot()


## La fiera que lo ha matado, si come carne y sigue ahí para comérselo: la última criatura que le ha
## herido, hace menos de KILLER_MEMORY, viva y a menos de KILLER_RANGE. Si no, null.
func _devourer() -> NPCController:
	if not is_instance_valid(_combat.hurt.last_attacker) \
			or Time.get_ticks_msec() / 1000.0 - _combat.hurt.last_attack_time > KILLER_MEMORY:
		return null
	var npc := _combat.hurt.last_attacker as NPCController
	if npc == null or not npc.active or npc.is_dead or npc.feed_profile() == null \
			or npc.global_position.distance_to(_player.global_position) > KILLER_RANGE:
		return null
	return npc


func _gravity() -> Vector3:
	return _player.gravity_direction.normalized() * _combat.gravity_strength()


func update(delta: float) -> void:
	time += delta
	if not _pool and time >= POOL_DELAY:
		_pool = true
		var at := _combat.ragdoll.center() if _combat.ragdoll.is_running() else _player.global_position
		BloodPool.spawn(_player, at, _gravity(), randf_range(POOL_SIZE.x, POOL_SIZE.y), POOL_GROW, _player.collision_mask)
	_combat.state_time += delta
	if _combat.ragdoll.is_running():
		# El cuerpo físico (y con él la cámara) sigue al muñeco si rueda ladera abajo.
		var up := _combat.up_axis()
		var to := _combat.ragdoll.center() - _player.global_position
		to -= up * to.dot(up)
		_combat.motion = to.limit_length(1.0) * 5.0 if to.length() > 0.3 else Vector3.ZERO
	if _combat.devouring.is_active():
		# El cartel sale al acabar de comérselo; saltar (jump) lo acaba ya y reaparece.
		if _combat.devouring.is_over() and not _combat.hud.is_death_shown():
			_combat.hud.show_death()
		if _combat.respawn.running:
			return
		# Recién muerto no: el salto que se estaba dando no cuenta.
		if _player.input_enabled and time >= SKIP_AFTER and Input.is_action_just_pressed(&"jump"):
			_combat.respawn.run()
		elif _combat.devouring.is_over() and _combat.devouring.over_time() >= DEVOURED_RESPAWN_DELAY:
			_combat.respawn.run()
		return
	if time >= SCREEN_DELAY and not _combat.hud.is_death_shown():
		_combat.hud.show_death()
	if time >= RESPAWN_DELAY and not _combat.respawn.running:
		_combat.respawn.run()
