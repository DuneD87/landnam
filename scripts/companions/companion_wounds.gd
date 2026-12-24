class_name CompanionWounds
extends CompanionPart

## Lo que le hacen al compañero y cómo se repone: el respingo al encajar un golpe, caer malherido y
## levantarse, quedarse paralizado por una mirada y curarse. Morir es cosa de CompanionDeath.

## Lo que dura el respingo al encajar un golpe (s; a mitad de golpe no se inmuta).
const FLINCH_TIME := 0.45
## Sin vida, el que va con el jugador cae malherido: se levanta a los DOWN_TIME s con RISE_HEALTH de su vida,
## salvo que la fiera que lo ha tumbado lo remate (_finisher): sigue viva, a menos de FINISH_REACH m y sin
## huir; si además no pelea con nadie más, no espera al final, solo FINISH_AFTER s. El colono en la base
## muere sin más (CompanionDeath.die).
const DOWN_TIME := 15.0
const RISE_HEALTH := 0.4
const FINISH_REACH := 12.0
const FINISH_AFTER := 3.0
## Fuera de pelea, a los REGEN_AFTER s del último golpe recupera REGEN por segundo; y por debajo de
## EAT_BELOW de su vida come, cada EAT_EVERY s, algo de lo que lleva: lo asado cura HEAL_FOOD, un remedio
## HEAL_REMEDY.
const REGEN_AFTER := 8.0
const REGEN := 0.5
const EAT_BELOW := 0.5
const EAT_EVERY := 6.0
const HEAL_FOOD := 25.0
const HEAL_REMEDY := 40.0
const ANIM_HIT := &"combat/hit_react"
const ANIM_DOWN := &"combat/death"

## La fiera que lo ha tumbado (malherido) y cuánto lleva en el suelo (s).
var downed_by: NPCController
var _down_for := 0.0
## Lo que queda de respingo (s).
var flinch_left := 0.0
## Malherido: lo que le queda en el suelo.
var down_left := 0.0
## Paralizado por una mirada (Wraith): lo que le queda, y quien le mira.
var transfix_left := 0.0
var _transfix_from: Node3D
## Desde el último golpe, y hasta que vuelva a comer algo (s).
var since_hit := INF
var _eat_left := 0.0


## Le paraliza la mirada de [source] (Wraith) [seconds] s: se queda quieto mirándole, sin pelear, sin
## alzar el escudo ni esquivar, y encaja lo que le den. false si no puede (muerto, malherido, trepando,
## sentado en una bancada).
func transfix(source: Node3D, seconds: float) -> bool:
	if _c.dead or down_left > 0.0 or _c.climb.active or _c.seating.seated or _c.health.is_dead:
		return false
	transfix_left = seconds
	_transfix_from = source
	_c.fight.cut_swing()
	_c.chatting = false
	_c.defense.lower()
	_c.bow.cancel()
	_c.defense.end_dodge()
	_c.play(Villager.ANIM_IDLE, 0.25)
	return true


## Le suelta la mirada de [source], si es la que le tiene.
func release_transfix(source: Node3D) -> void:
	if _transfix_from == source:
		transfix_left = 0.0
		_transfix_from = null


## Un paso paralizado: quieto, mirando a quien le mira.
func stay_transfixed(up: Vector3, delta: float) -> void:
	transfix_left -= delta
	if _transfix_from == null or not is_instance_valid(_transfix_from):
		transfix_left = 0.0
	_c._move(Vector3.ZERO, 0.0, up, delta)
	if _transfix_from != null and is_instance_valid(_transfix_from):
		_c._face(_transfix_from.global_position - _c.global_position, delta)
	_c._pose(up)
	# Tras el respingo de un golpe, vuelve a quedarse quieto.
	if not _c.anim_player.is_playing():
		_c.play(Villager.ANIM_IDLE, 0.2, true)
	if transfix_left <= 0.0:
		_transfix_from = null


## Al cargar: la vida que tenía (si cayó, la de levantarse).
func restore(value: float) -> void:
	if value >= 0.0:
		_set_health(maxf(value, Companion.MAX_HEALTH * RISE_HEALTH))


func _set_health(value: float) -> void:
	_c.health.health = clampf(value, 0.0, Companion.MAX_HEALTH)
	_c.health.health_changed.emit(_c.health.health, _c.health.max_health)


## Le han dado: un respingo (si no está a mitad de golpe), deja de hablar y se revuelve contra quien
## ha sido.
func on_hit(info: DamageInfo, applied: float) -> void:
	since_hit = 0.0
	_c.chatting = false
	# Trepando aguanta: no se suelta ni se revuelve.
	if _c.climb.active:
		return
	# Sentado en su bancada aguanta: no se levanta a pelear (lo levanta una orden o caer malherido).
	if _c.seating.seated:
		if not _c.seating.lounging:
			return
		_c.leisure.clear()
	if _c.fight.target == null and info.source is NPCController and CompanionFight.alive(info.source as NPCController) \
			and _c.mode != Companion.Mode.LEAVE and _c.fight.retreat_left <= 0.0:
		_c.fight.engage(info.source as NPCController)
	if applied <= 0.0:
		return
	# Lo parado con el escudo lo encaja (CompanionDefense.on_blocked); tensando el arco, un golpe le hace
	# soltarlo.
	_c.bow.cancel()
	if _c.fight.attack_left <= 0.0 and _c.health.health > 0.0 and info.guarded != Guard.Result.BLOCKED:
		_c.defense.lower()
		flinch_left = FLINCH_TIME
		_c.play(ANIM_HIT, 0.05, true)


## Sin vida. El colono en la base muere (CompanionDeath.die); el que va con el jugador cae y se queda en
## el suelo DOWN_TIME s (las fieras lo dejan: su vida está a cero) a la espera de levantarse o de que lo
## rematen (lie).
func on_down() -> void:
	var killer := _c.health.last_attacker as NPCController
	if _c.mode == Companion.Mode.SETTLE:
		_c.death.die(killer)
		return
	downed_by = killer
	_down_for = 0.0
	_c.seating.stand_up()
	_c.climb.end(false)
	down_left = DOWN_TIME
	transfix_left = 0.0
	_transfix_from = null
	_c.fight.stand_down()
	_c.hands.put_down()
	_c.fight.cut_swing()
	flinch_left = 0.0
	_c.chatting = false
	_c.hurtbox.set_enabled(false)
	_c.play(ANIM_DOWN, 0.15)
	_c.notify(_c.tr("COMPANION_DOWN") % String(_c.resident.get("name", "")))


## Un paso malherido en el suelo: lo rematan, o se levanta al acabar.
func lie(up: Vector3, delta: float) -> void:
	down_left -= delta
	_down_for += delta
	_c._move(Vector3.ZERO, 0.0, up, delta)
	_c._pose(up)
	var finisher := _finisher()
	if finisher != null and (down_left <= 0.0 or (_down_for >= FINISH_AFTER and _free_to_finish(finisher))):
		_c.death.die(finisher)
		return
	if down_left > 0.0:
		return
	downed_by = null
	_c.health.revive()
	_set_health(Companion.MAX_HEALTH * RISE_HEALTH)
	_c.hurtbox.set_enabled(true)
	since_hit = 0.0
	_c.idle = 0.0
	_c.play(Villager.ANIM_IDLE, 0.8)


## Fuera de pelea: se recupera poco a poco y, si le hace falta, come algo de lo que lleva.
func recover(delta: float) -> void:
	if _c.health.is_dead or _c.health.health >= _c.health.max_health or since_hit < REGEN_AFTER \
			or (_c.mode == Companion.Mode.SETTLE and (_c.meals.wanting() or _c.warmth.cold)):
		return
	_c.health.heal(REGEN * delta)
	_eat_left -= delta
	if _eat_left > 0.0 or _c.health.get_health_ratio() >= EAT_BELOW:
		return
	_eat_left = EAT_EVERY
	for group in [&"cooked", &"remedy"]:
		for item in _c.pack.get_all_items():
			if item == null or item.data.category != ItemData.Category.CONSUMABLE \
					or ItemTaxonomy.group_of(item.data) != group:
				continue
			_c.pack.remove_item(item.data, 1)
			_c.health.heal(HEAL_FOOD if group == &"cooked" else HEAL_REMEDY)
			return


## La fiera que lo ha tumbado, si puede rematarlo: viva, a menos de FINISH_REACH m y sin huir. null si no
## (la han matado, espantado o se ha ido lejos).
func _finisher() -> NPCController:
	var beast := downed_by
	if not CompanionFight.alive(beast) or not beast.active or beast.global_position.distance_to(_c.global_position) > FINISH_REACH:
		return null
	var ai := beast.ai_controller
	if ai != null and ai.get_current_state() == &"FleeState":
		return null
	return beast


## Si [beast] no pelea con nadie más (ni con el jugador): entonces viene a rematarlo sin esperar.
static func _free_to_finish(beast: NPCController) -> bool:
	var ai := beast.ai_controller
	if ai == null or ai.target == null or not is_instance_valid(ai.target):
		return true
	return not (ai.get_node_or_null(NodePath(ai.get_current_state())) is CreatureCombatState)
