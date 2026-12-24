class_name PlayerBlade
extends CombatPart

## La hoja del arma: barre lo que recorre en la ventana del golpe, reparte el daño a quien toca y hace
## notar el impacto (parón, encuadre, chispas, sangre).

## Lo que se para el golpe al morder (s).
const HITSTOP_TIME := 0.075

## Lo que queda de parón (s).
var hitstop: float = 0.0
var _sweep: MeleeSweep
var _last_tip := Vector3.ZERO
var _trail: WeaponTrail


func setup() -> void:
	_sweep = MeleeSweep.new()
	_sweep.exclude = [_combat.hurtbox.get_rid()]
	_trail = WeaponTrail.new()
	_trail.name = "WeaponTrail"
	_combat.add_child(_trail)


## Empieza un golpe con [data]: nadie tocado aún.
func ready_for(data: ItemData) -> void:
	_sweep.radius = maxf(data.blade_radius, 0.04)
	_sweep.reset()
	follow(data)
	hitstop = 0.0


## La punta va por aquí, sin herir.
func follow(data: ItemData) -> void:
	_last_tip = _on_blade(data.reach)


## El punto de la hoja a [height] metros del agarre (mundo).
func _on_blade(height: float) -> Vector3:
	return _combat.held.right_grip.global_transform * Vector3(0, height, 0)


## Hiere lo que ha recorrido la hoja desde el tick anterior.
func sweep(data: ItemData) -> void:
	var base := _on_blade(data.blade_start)
	var tip := _on_blade(data.reach)
	var damage := float(data.damage) * _combat.strikes.force(data, "damage")
	var poise_damage := data.poise_damage * _combat.strikes.force(data, "poise")
	var victim := _combat.finisher.victim
	for hit in _sweep.sweep(_player.get_world_3d().direct_space_state, base, tip):
		var box: Hurtbox = hit.hurtbox
		# Ni a sí mismo ni a quien le acompaña (Companion).
		if box.owner_body == _player or box.owner_body is Companion:
			continue
		var dir := _combat.flat(box.owner_body.global_position - _player.global_position)
		var info := DamageInfo.create(damage, _player, hit.point, dir if dir != Vector3.ZERO else hit.direction, poise_damage)
		# La primera muestra del barrido aún no tiene trayectoria propia.
		info.blade_motion = tip - _last_tip
		info.kind = data.damage_kind
		info.penetration = data.armor_penetration
		_combat.counter.apply(info, box.owner_body)
		if is_instance_valid(victim) and box.owner_body == victim:
			if not _combat.finisher.is_clear(victim):
				continue
			info.amount = damage * PlayerFinisher.DAMAGE
			info.critical = true
			info.execution = true
		info.knockback = (0.6 if data.damage_kind == ItemData.DamageKind.BLUNT else 0.3) \
			* (1.5 if data.two_handed else 1.0) * (1.3 if _combat.strikes.heavy else 1.0)
		var applied := box.receive(info)
		if applied > 0.0:
			on_hit(box, hit.point, info)
	_last_tip = tip
	for creature in MeleeSweep.loose_creatures_on_segment(_combat.get_tree(), base, tip, _sweep.radius):
		if not _sweep.has_hit(creature):
			_sweep.mark_hit(creature)
			creature.take_damage(damage, _player)


## La hoja ha herido a [box]: el parón, el encuadre, el sonido y la sangre del golpe [info].
func on_hit(box: Hurtbox, point: Vector3, info: DamageInfo) -> void:
	var data := _combat.weapon()
	if info.critical and box.owner_body == _combat.counter.foe:
		_combat.counter.clear()
	var weight := 1.35 + _combat.strikes.charge * 0.4 if _combat.strikes.heavy else 0.85
	if data != null and data.two_handed:
		weight *= 1.25
	var hard := info.resisted or info.mitigated < info.amount * info.part_multiplier * 0.55
	if info.execution:
		weight += 1.15
	elif info.critical or info.broke_posture:
		weight += 0.65
	elif hard:
		weight *= 0.75
	var stop := clampf(HITSTOP_TIME * weight, 0.04, 0.15)
	hitstop = maxf(hitstop, stop)
	var npc := box.owner_body as NPCController
	if npc != null and not npc.health_component.is_dead:
		var enemy := npc.ai_controller.combat_state()
		if not info.resisted:
			if enemy != null:
				enemy.runner.slow_action(stop, 0.05)
			if npc.hit_react != null:
				npc.hit_react.hold_impact(maxf(0.085, stop))
	var tint := CombatFx.HIT_STEEL if hard else CombatFx.HIT_GOLD
	CombatFx.contact(_player, info, tint, clampf(weight, 0.85, 1.4))
	var motion := info.blade_motion.normalized() if not info.blade_motion.is_zero_approx() else info.direction
	_player.camera_controller.impact(-motion if hard else motion, weight)
	CombatFx.hit_blood(box.owner_body, point, info.direction, info)
	if hard:
		CombatFx.play(&"hit_blunt", point, {"pitch": 0.75})
	else:
		CombatFx.impact(_player, point, info.kind, true)
	if info.critical and not hard:
		CombatFx.play(&"hit_blunt", point, {"pitch": 0.8})
	_combat.hud.note_enemy_hit(box.owner_body)


## Estela de la hoja mientras el golpe hiere.
func update_trail(data: ItemData) -> void:
	var base := _on_blade(data.blade_start if data != null else 0.0)
	var tip := _on_blade(data.reach if data != null else 0.0)
	_trail.push(base, tip, data != null and _combat.strikes.cuts(), _combat.get_process_delta_time())
