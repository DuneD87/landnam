class_name PlayerDodge
extends CombatPart

## La esquiva: voltereta hacia donde se mueve o, quieto, paso atrás.

const ROLL_COST := 18.0
const BACKSTEP_COST := 10.0
## Duración de la voltereta procedural (RollMotion) y de la de Mixamo (1,17 s a
## ROLL_ANIM_SPEED).
const ROLL_TIME := 0.68
const ROLL_ANIM_TIME := 0.86
const ROLL_DISTANCE := 4.4
## Ventana de invulnerabilidad de la voltereta, en segundos desde que empieza.
const ROLL_IFRAMES := Vector2(0.04, 0.46)
const ROLL_ANIM_IFRAMES := Vector2(0.06, 0.56)
const BACKSTEP_TIME := 0.42
const BACKSTEP_ANIM_TIME := 0.63
const BACKSTEP_DISTANCE := 2.1
const BACKSTEP_IFRAMES := Vector2(0.03, 0.24)
const BACKSTEP_ANIM_IFRAMES := Vector2(0.04, 0.30)
## Esquivar un golpe en los primeros segundos de la ventana es una esquiva perfecta: abre un contraataque.
const PERFECT_TIME := 0.12
const ROLL_ANIM_SPEED := 1.35
const BACKSTEP_ANIM_FROM := 0.2
const BACKSTEP_ANIM_SPEED := 1.5

## Segundos desde la última.
var since: float = 999.0
## Esta ha sido perfecta.
var perfect := false
## Hacia dónde va (en el plano del suelo).
var dir: Vector3 = Vector3.FORWARD
## Rueda; si no, da un paso atrás.
var rolling: bool = true
## Hombro sobre el que rueda: alterna en cada voltereta (y según hacia qué lado se rueda).
var mirror: bool = false
## El suelo en el que rueda, en el espacio del cuerpo (update_ground).
var ground_normal: Vector3 = Vector3.UP
var ground_offset: float = 0.0


## Un golpe ha pasado por el cuerpo sin tocarlo (Hurtbox.evaded).
func on_evaded(info: DamageInfo) -> void:
	if _combat.state != PlayerCombat.State.DODGE or perfect or info.ranged or info.amount <= 0.0:
		return
	var npc := info.source as NPCController
	if npc == null:
		return
	perfect = true
	_combat.counter.open(npc, true, maxf(0.0, total_time() - _combat.state_time))
	var enemy := npc.ai_controller.combat_state()
	if enemy != null:
		enemy.runner.slow_action(0.24, 0.24)
	CombatFx.play(&"swing_heavy", info.point, {"pitch": 0.68})
	_player.camera_controller.impact(dir, 1.15)
	_combat.hud.note_enemy_hit(npc, 0.0)


## Lo que dura la que se está haciendo (s).
func total_time() -> float:
	if rolling:
		return ROLL_ANIM_TIME if _combat.channels.uses_mixamo(&"roll") else ROLL_TIME
	return BACKSTEP_ANIM_TIME if _combat.channels.uses_mixamo(&"dodge_back") else BACKSTEP_TIME


func _iframes() -> Vector2:
	if rolling:
		return ROLL_ANIM_IFRAMES if _combat.channels.uses_mixamo(&"roll") else ROLL_IFRAMES
	return BACKSTEP_ANIM_IFRAMES if _combat.channels.uses_mixamo(&"dodge_back") else BACKSTEP_IFRAMES


func start() -> void:
	mirror = not mirror
	ground_normal = Vector3.UP
	ground_offset = 0.0
	var move := _player.movement.direction
	rolling = move.length() > 0.25
	if not _combat.stamina.spend(ROLL_COST if rolling else BACKSTEP_COST):
		_combat.hud.flash_stamina()
		return
	_combat.strikes.abort()
	if _combat.state == PlayerCombat.State.AIM:
		_combat.ranged.end(true)
	perfect = false
	dir = _combat.flat(move) if rolling else -_combat.body_forward()
	if dir == Vector3.ZERO:
		dir = -_combat.body_forward()
	# Rodando de lado se cae sobre el hombro de ese lado; adelante o atrás, alterna.
	var side := dir.dot(_player.camera.global_basis.x)
	if absf(side) > 0.5:
		mirror = side < 0.0
	if rolling:
		# Se gira de golpe hacia donde rueda, como en los souls.
		_player.rotate_toward_direction(dir, 1.0, 1.0)
	_combat.set_state(PlayerCombat.State.DODGE)
	# Encadenada con otra, set_state no hace nada: la esquiva empieza de cero igual.
	_combat.state_time = 0.0
	if rolling and _combat.channels.uses_mixamo(&"roll"):
		_combat.channels.play("full", &"roll", ROLL_ANIM_SPEED)
	elif not rolling and _combat.channels.uses_mixamo(&"dodge_back"):
		_combat.channels.play("full", &"dodge_back", BACKSTEP_ANIM_SPEED, BACKSTEP_ANIM_FROM)
	elif not rolling:
		_combat.body.start_motion(BodyMotion.BACKSTEP, BodyMotion.backstep_travel, dir, BACKSTEP_DISTANCE, 1.0)
	CombatFx.play(&"dodge", _player.global_position)


## Cuánto lleva de la voltereta (0-1) en lo que se dibuja: entre los dos últimos ticks, como el
## cuerpo interpolado. -1 si no está rodando (el paso atrás no cuenta). La usa la cámara de
## primera persona.
func roll_progress() -> float:
	if _combat.state != PlayerCombat.State.DODGE or not rolling:
		return -1.0
	var tick := 1.0 / Engine.physics_ticks_per_second
	var t := _combat.state_time - tick * (1.0 - Engine.get_physics_interpolation_fraction())
	return clampf(t / total_time(), 0.0, 1.0)


func update(delta: float) -> void:
	_combat.state_time += delta
	var duration := total_time()
	var x := clampf(_combat.state_time / duration, 0.0, 1.0)
	var distance := ROLL_DISTANCE if rolling else BACKSTEP_DISTANCE
	# Velocidad casi constante que se apaga al final (integra exactamente a la distancia).
	var v := distance / duration * 1.3333 * (1.0 - x * x * x)
	_combat.motion = dir * v
	var frames := _iframes()
	var invulnerable := _combat.state_time >= frames.x and _combat.state_time <= frames.y
	_combat.hurtbox.set_enabled(not invulnerable, invulnerable and not perfect and _combat.state_time < frames.x + PERFECT_TIME)
	if _combat.pose.motion_x >= 0.0:
		_combat.pose.motion_x = x
	if _combat.state_time >= duration:
		_combat.pose.motion_x = -1.0
		_combat.hurtbox.set_enabled(true)
		_combat.channels.stop("full")
		since = 0.0
		_combat.set_state(PlayerCombat.State.IDLE)
		_combat.ranged.resume()


## Suelo bajo el cuerpo durante la voltereta, en su espacio local: en una ladera el ovillo se
## apoya en ella y no en el plano horizontal de los pies. Suavizado para que las irregularidades
## del terreno no hagan temblar el cuerpo.
func update_ground() -> void:
	var up := _combat.up_axis()
	var from := _player.global_position + up * 1.0
	var query := PhysicsRayQueryParameters3D.create(from, from - up * 3.0)
	query.collision_mask = _player.collision_mask
	query.exclude = [_player.get_rid()]
	var hit := _player.get_world_3d().direct_space_state.intersect_ray(query)
	var normal := Vector3.UP
	var offset := 0.0
	if not hit.is_empty():
		normal = (_player.global_basis.inverse() * (hit.normal as Vector3)).normalized()
		if normal.y < 0.5:
			normal = Vector3.UP
		offset = normal.dot(_player.to_local(hit.position))
	ground_normal = ground_normal.lerp(normal, 0.35).normalized()
	ground_offset = lerpf(ground_offset, offset, 0.35)
