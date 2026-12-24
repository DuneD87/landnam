class_name PlayerFinisher
extends CombatPart

## El remate: a quién se le puede dar el golpe de gracia y a quién se le está dando.

## Cuánto más hace el remate, y el paso (m) que alcanza más allá del arma.
const DAMAGE := 2.0
const STEP := 0.85

## A quién está rematando el golpe en curso.
var victim: NPCController


## Una apertura permite rematar antes, pero la hoja aún tiene que poder
## matar de un golpe al torso tras descontar la armadura.
func can_finish(npc: NPCController, data: ItemData) -> bool:
	if not is_instance_valid(npc) or not npc.active or npc.is_dead or data == null \
			or data.category != ItemData.Category.WEAPON or data.is_left_handed():
		return false
	var hp := npc.health_component
	if hp == null or hp.is_dead or hp.invincible or hp.get_health_ratio() > 0.6:
		return false
	var to := npc.global_position - _player.global_position
	if to.length() > data.reach + STEP or (_combat.lock_target != null and _combat.lock_target != npc) \
			or _combat.flat(to).dot(_combat.strikes.choose_dir()) < 0.75:
		return false
	var enemy := npc.ai_controller.combat_state()
	if enemy == null or npc.ai_controller.target != _player:
		return false
	var parried := not _combat.counter.after_dodge and _combat.counter.fraction(npc) > 0.0
	if hp.get_health_ratio() > 0.25 and not enemy.exposed and not parried:
		return false
	var probe := DamageInfo.create(data.damage * _combat.strikes.strength() * DAMAGE, _player, npc.get_lock_point(), to)
	probe.kind = data.damage_kind
	var armor := Armor.against(hp.armor_for(probe), probe.kind)
	return hp.health <= Armor.mitigate(probe.amount, armor, data.armor_penetration)


## No hay una pared entre el jugador y [npc].
func is_clear(npc: NPCController) -> bool:
	var start := _player.global_position + _player.up_direction * 1.05
	return Raycast.cast(_player, start, npc.get_lock_point(), PhysicsLayers.WORLD, [_player.get_rid()]).is_empty()


## A quién remataría ahora un golpe ligero con [data]: el fijado o, sin fijar, el más cercano.
func find(data: ItemData) -> NPCController:
	var best: NPCController
	var distance := INF
	if _combat.lock_target != null:
		var marked := _combat.lock_target as NPCController
		return marked if can_finish(marked, data) and is_clear(marked) else null
	for npc in CreatureGrid.near(_player.global_position, data.reach + STEP):
		if not can_finish(npc, data):
			continue
		var d := _player.global_position.distance_squared_to(npc.global_position)
		if d < distance and is_clear(npc):
			best = npc
			distance = d
	return best
