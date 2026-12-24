class_name CompanionDefense
extends CompanionPart

## Cómo se guarda el compañero de los golpes: alza el escudo (o el arma a dos manos) cuando la fiera va a
## por él o, sin con qué parar, da un paso atrás.

## Escudo (CompanionGear.shield): cuando la fiera con la que pelea va a por él y empieza un golpe a menos
## de su alcance más GUARD_RANGE m, lo alza tras GUARD_REACT s (una vez de cada GUARD_MISS no se da
## cuenta) y lo baja GUARD_DROP s después de que acabe. Con el escudo alzado no golpea.
const GUARD_RANGE := 2.5
const GUARD_REACT := Vector2(0.08, 0.3)
const GUARD_MISS := 0.2
const GUARD_DROP := 0.35
const GUARD_RAISE_SPEED := 1.4
const GUARD_HIT_SPEED := 1.3
const ANIM_SHIELD_RAISE := &"combat/shield_block"
## Con un arma a dos manos que para (ItemData.guard_reduction: el espadón, el hacha grande, la maza),
## sin escudo, se cubre con ella igual: la alza con la guardia del espadón.
const ANIM_WEAPON_GUARD := &"combat/greatsword_block_idle"
## Sin con qué parar (una mano sin escudo, una herramienta, los puños), esquiva: al ver venir el golpe
## (como al alzar el escudo: tras GUARD_REACT s, y una vez de cada DODGE_MISS no se da cuenta) da un paso
## atrás, como el del jugador (BodyMotion.BACKSTEP en su CombatPose, PlayerDodge.BACKSTEP_*), hacia
## atrás o en diagonal (hasta DODGE_SIDE grados), sin dejar de mirarla y sin que le den en sus primeras
## décimas. Gasta DODGE_COST de aguante (sin él, no esquiva) y no vuelve a esquivar hasta DODGE_COOL s.
const DODGE_MISS := 0.3
const DODGE_SIDE := 40.0
const DODGE_COST := 10.0
const DODGE_COOL := 1.0
const ANIM_SHIELD_HOLD := &"combat/shield_block_idle"
const ANIM_SHIELD_HIT := &"combat/shield_block_hit"

## Escudo: alzado; lo que le falta para alzarlo (s; −1 si no va a alzarlo); lo que le queda alzado
## sin peligro; y si ya ha decidido qué hacer con el golpe que viene.
var raised := false
var _guard_wait := -1.0
var _guard_calm := 0.0
var _seen := false
## Esquivando: el tiempo que lleva (s, −1 si no), hacia dónde (mundo), lo que le falta para hacerlo tras
## verlo venir (−1 si nada) y para poder volver a esquivar.
var dodge_time := -1.0
var dodge_dir := Vector3.ZERO
var _dodge_wait := -1.0
var _dodge_cool := 0.0


## Alza el escudo cuando la fiera va a por él y empieza un golpe (tras reaccionar, y no siempre), y lo
## baja al rato de acabar. Sin escudo, con el arco, nadando o sin pelea, abajo.
func update(delta: float) -> void:
	_dodge_cool -= delta
	var fighting := _c.fight.target != null and not _c.bow.out and _c.bow.draw_left < 0.0 \
		and not _c._swimming and _c.wounds.down_left <= 0.0 and not _c.seating.seated
	if not fighting or item() == null:
		lower()
		if fighting and dodge_time < 0.0:
			_watch_dodge(delta)
		else:
			_seen = false
			_dodge_wait = -1.0
		return
	if _threatened():
		_guard_calm = GUARD_DROP
		if not raised and _guard_wait < 0.0 and not _seen and _c.fight.attack_left <= 0.0:
			_seen = true
			if _c.rng.randf() >= GUARD_MISS:
				_guard_wait = _c.rng.randf_range(GUARD_REACT.x, GUARD_REACT.y)
	else:
		_seen = false
		if raised:
			_guard_calm -= delta
			if _guard_calm <= 0.0:
				lower()
	if _guard_wait >= 0.0:
		_guard_wait -= delta
		if _guard_wait < 0.0 and _hands_free():
			_raise()
	# Alzarlo y encajar un golpe acaban en la pose de sostenerlo (el arma a dos manos va siempre en ella).
	if raised and _c.gear.guard.item == _c.gear.shield and _c.anim != ANIM_SHIELD_HOLD \
			and not _c.anim_player.is_playing():
		_c.play(ANIM_SHIELD_HOLD, 0.1)


## Ni a mitad de golpe ni encajando uno.
func _hands_free() -> bool:
	return _c.fight.attack_left <= 0.0 and _c.wounds.flinch_left <= 0.0


## Con qué para ahora: el arma si es a dos manos y para golpes; si no, el escudo; o null.
func item() -> ItemData:
	var weapon := _c.hands.weapon
	if weapon != null and weapon.two_handed:
		return weapon if weapon.guard_reduction > 0.0 else null
	return _c.gear.shield


## Sin con qué parar: si la fiera va a por él y empieza un golpe, tras reaccionar (y no siempre) esquiva.
func _watch_dodge(delta: float) -> void:
	if _threatened():
		if _dodge_wait < 0.0 and not _seen and _c.fight.attack_left <= 0.0 and _dodge_cool <= 0.0:
			_seen = true
			if _c.rng.randf() >= DODGE_MISS:
				_dodge_wait = _c.rng.randf_range(GUARD_REACT.x, GUARD_REACT.y)
	else:
		_seen = false
	if _dodge_wait >= 0.0:
		_dodge_wait -= delta
		if _dodge_wait < 0.0 and _hands_free():
			_start_dodge()


## Paso atrás (o en diagonal) lejos de la fiera, con la pose del jugador.
func _start_dodge() -> void:
	var foe := _c.fight.target
	if not CompanionFight.alive(foe) or not _c.gear.stamina.spend(DODGE_COST):
		return
	var away := -_c._tangent(foe.global_position - _c.global_position)
	if away == Vector3.ZERO:
		away = -_c._forward
	var turn := deg_to_rad(_c.rng.randf_range(-DODGE_SIDE, DODGE_SIDE))
	dodge_dir = away.rotated(_c.up_direction, turn).normalized()
	dodge_time = 0.0
	_c.set_busy(PlayerDodge.BACKSTEP_TIME)
	_c.play(Villager.ANIM_IDLE, 0.08)
	var p := _c.combat_pose()
	p.motion = BodyMotion.BACKSTEP
	p.motion_travel = BodyMotion.backstep_travel
	p.motion_push = (_c.model.global_basis.inverse() * dodge_dir).normalized()
	p.motion_distance = PlayerDodge.BACKSTEP_DISTANCE
	p.motion_power = 1.0
	p.motion_left_first = not p.motion_left_first
	p.motion_x = 0.0
	CombatFx.play(&"dodge", _c.global_position)


## Un paso de la esquiva: la velocidad del paso atrás del jugador (se apaga al final y llega a su
## distancia), sin que le den en sus primeras décimas. [hacia dónde, a qué velocidad].
func dodge_step(delta: float) -> Array:
	dodge_time += delta
	var x := clampf(dodge_time / PlayerDodge.BACKSTEP_TIME, 0.0, 1.0)
	var frames := PlayerDodge.BACKSTEP_IFRAMES
	_c.hurtbox.set_enabled(not (dodge_time >= frames.x and dodge_time <= frames.y))
	if _c.pose != null:
		_c.pose.motion_x = x
	if x >= 1.0:
		end_dodge()
		return STILL
	var speed := PlayerDodge.BACKSTEP_DISTANCE / PlayerDodge.BACKSTEP_TIME * 1.3333 * (1.0 - x * x * x)
	return [dodge_dir, speed]


## Se acabó la esquiva: vuelve a poder recibir golpes.
func end_dodge() -> void:
	if dodge_time < 0.0:
		return
	dodge_time = -1.0
	_dodge_cool = DODGE_COOL
	_c.hurtbox.set_enabled(true)
	if _c.pose != null:
		_c.pose.motion_x = -1.0


## Si la fiera con la que pelea va a por él y está empezando (o dando) un golpe a su alcance.
func _threatened() -> bool:
	var foe := _c.fight.target
	if not CompanionFight.alive(foe) or foe.ai_controller == null or foe.ai_controller.target != _c:
		return false
	var situation := foe.get_combat_situation()
	if situation != &"windup" and situation != &"active":
		return false
	return foe.global_position.distance_to(_c.global_position) <= _c.fight.reach_to(foe) + GUARD_RANGE


## Alza con lo que para.
func _raise() -> void:
	var with := item()
	if with == null:
		return
	raised = true
	_guard_wait = -1.0
	_c.gear.guard.item = with
	_c.gear.guard.raise()
	if with == _c.gear.shield:
		_c.play(ANIM_SHIELD_RAISE, 0.1, true)
		_c.anim_player.speed_scale = GUARD_RAISE_SPEED
	else:
		_c.play(ANIM_WEAPON_GUARD, 0.12, true)


## Baja la guardia.
func lower() -> void:
	_guard_wait = -1.0
	if not raised:
		return
	raised = false
	_c.gear.guard.lower()
	_c.gear.guard.item = _c.gear.shield
	_c.anim = &""


## Ha parado un golpe con el escudo: suena, salta alguna chispa si es metal y lo encaja.
func on_blocked(info: DamageInfo, _cost: float) -> void:
	var gear := _c.gear.guard.item
	if gear == null:
		return
	CombatFx.play(gear.guard_sound, info.point, {"pitch": _c.rng.randf_range(0.94, 1.06)})
	if gear.guard_sound != &"block_wood":
		CombatFx.sparks(_c, info.point, -info.direction, 0.6)
	if raised and gear == _c.gear.shield:
		_c.play(ANIM_SHIELD_HIT, 0.05, true)
		_c.anim_player.speed_scale = GUARD_HIT_SPEED
	elif raised:
		# Con el arma: encaja el golpe volviendo a la guardia.
		_c.play(ANIM_WEAPON_GUARD, 0.05, true)


## Sin aguante para pararlo: el escudo cede (lo que pasa del golpe lo hace tambalearse, CompanionWounds.on_hit).
func on_broken(info: DamageInfo) -> void:
	CombatFx.play(&"guard_break", info.point)
	lower()
