class_name CompanionFight
extends CompanionPart

## La pelea del compañero: con quién, hasta dónde va a por ella, acercarse y golpear. Con el arco dispara
## CompanionBow, y lo que para o esquiva lo lleva CompanionDefense.

## Pelea con lo que ataca al jugador o a él a menos de ENGAGE m del jugador (esperando, de sí mismo), y
## con lo que el jugador ha herido; lo deja si se aleja más de LEASH m. Se mira cada SCAN_INTERVAL s.
const ENGAGE := 20.0
const LEASH := 30.0
const SCAN_INTERVAL := 0.3
## Golpea al DAMAGE_SCALE de lo que haría el jugador con lo mismo (sin arma, FIST_DAMAGE; nunca menos),
## a ATTACK_SPEED del ritmo del golpe del jugador (MeleeMoveset) y con un respiro de ATTACK_PAUSE s entre
## golpe y golpe. Llega a la fiera con el brazo y lo que mide el arma (ARM más reach).
const DAMAGE_SCALE := 0.8
const FIST_DAMAGE := 6.0
const ARM := 0.45
const ATTACK_SPEED := 1.3
const ATTACK_PAUSE := Vector2(0.4, 1.1)
## Viviendo en la base pelea con lo que ataca a menos de DEFEND m de ella.
const DEFEND := 25.0
## A bordo de un barco, cuerpo a cuerpo solo va a por lo que está a esto (m) del casco (lo que trepa por
## él); con el arco, a todo.
const DECK_REACH := 1.5
## A la orden: a por la fiera que se le marca hasta ORDER_LEASH m del jugador; en retirada no pelea
## RETREAT_TIME s y vuelve corriendo.
const ORDER_LEASH := 60.0
const RETREAT_TIME := 12.0

## Hasta dónde va (m, desde lo que guarda) a por la fiera que se le marca: el cazador, hasta más allá
## de su zona.
var order_leash := ORDER_LEASH
## La fiera con la que pelea, o null.
var target: NPCController
var _scan_left := 0.0
## El golpe: lo que le queda a la animación, cuándo llega (s, −1 ya ha llegado) y el respiro.
var attack_left := 0.0
var hit_at := -1.0
var pause_left := 0.0
## A la orden: la fiera se la ha marcado el jugador (Companion.order_attack), y lo que le queda de retirada (s).
var ordered := false
var retreat_left := 0.0


## Lo que guarda (el jugador; esperando, él mismo; viviendo en la base, la base): de ahí se mide lo que
## está a tiro.
func _guard_point() -> Vector3:
	match _c.mode:
		Companion.Mode.WAIT:
			return _c.global_position
		Companion.Mode.SETTLE:
			return _c.work.guard_point()
	return _player.global_position


## Sigue con la que tiene si aún vale la pena, o busca otra.
func _scan(player_distance: float) -> void:
	if _c.mode == Companion.Mode.LEAVE or retreat_left > 0.0:
		stand_down()
		return
	if target != null and _worth_chasing(target, player_distance):
		return
	stand_down()
	var found := _pick()
	if found == null:
		return
	engage(found)
	if _c.mode == Companion.Mode.SETTLE:
		_c.work.on_engage(found)


## Mira a quién atacar cada SCAN_INTERVAL s. [player_distance]: a cuánto está el jugador (m).
func watch(delta: float, player_distance: float) -> void:
	if _c.chatting:
		return
	_scan_left -= delta
	if _scan_left <= 0.0:
		_scan_left = SCAN_INTERVAL
		_scan(player_distance)


## Va a por [creature].
func engage(creature: NPCController) -> void:
	target = creature
	_c.hands.show()
	_c.life.to_arms()


## Deja la pelea.
func stand_down() -> void:
	target = null
	ordered = false


## Corta el golpe a medias.
func cut_swing() -> void:
	attack_left = 0.0
	hit_at = -1.0


## El golpe en curso, que sigue hasta el final aunque la fiera caiga o se vaya.
func update_swing(up: Vector3, delta: float) -> void:
	if attack_left <= 0.0:
		return
	attack_left -= delta
	if hit_at >= 0.0:
		hit_at -= delta
		if hit_at < 0.0:
			_land_hit(up)


func _worth_chasing(creature: NPCController, player_distance: float) -> bool:
	var leash := order_leash if ordered else LEASH
	# El guardia vigila una zona mayor: no suelta lo que aún está en ella.
	if _c.mode == Companion.Mode.SETTLE:
		leash = maxf(leash, _c.work.defend_radius() + 5.0)
	if not alive(creature) or (_c.mode == Companion.Mode.FOLLOW and player_distance > leash):
		return false
	if not ordered and not _deck_reach(creature):
		return false
	return creature.global_position.distance_to(_guard_point()) <= leash


## La más cercana de las que van a por el jugador o a por él, o que ha herido el jugador (siguiéndolo).
func _pick() -> NPCController:
	var guard := _guard_point()
	var best: NPCController
	var settled := _c.mode == Companion.Mode.SETTLE
	var reach := _c.work.defend_radius() if settled else ENGAGE
	var best_distance := reach
	for creature in CreatureGrid.near(guard, reach):
		if not alive(creature) or not (hostile(creature) or (settled and _c.work.is_threat(creature))) \
				or not _deck_reach(creature):
			continue
		var d := creature.global_position.distance_to(guard)
		if d < best_distance:
			best = creature
			best_distance = d
	return best


## Sin tipo en el parámetro: una fiera ya liberada (que desaparece mientras se la apunta) da false, no un
## error de tipo.
static func alive(creature: Variant) -> bool:
	if creature == null or not is_instance_valid(creature):
		return false
	var npc := creature as NPCController
	return npc != null and npc.active and not npc.is_dead and not npc.dormant


## Si [creature] es de las suyas: le ataca a él, o al jugador o a otro compañero (peleando: la presa que
## huye del jugador también lo tiene de objetivo), o el jugador la ha herido (de caza: siguiéndolo).
func hostile(creature: NPCController) -> bool:
	var ai := creature.ai_controller
	if ai.target == _c:
		return true
	if (ai.target == _player or ai.target is Companion) \
			and ai.get_node_or_null(NodePath(String(ai.get_current_state()))) is CreatureCombatState:
		return true
	return _c.mode == Companion.Mode.FOLLOW and creature.health_component != null \
		and creature.health_component.last_attacker == _player


## Un paso de pelea: [hacia dónde, a qué velocidad]. Corre hasta tenerla a tiro, la encara y golpea.
func step(up: Vector3, delta: float) -> Array:
	var to := target.global_position - _c.global_position
	var distance := to.slide(up).length()
	var toward := _c._tangent(to)
	if _c.bow.draw_left >= 0.0 and _c.bow.keep_drawing(toward, distance, up, delta):
		return STILL
	if _c.defense.dodge_time >= 0.0:
		_c._face(toward, delta)
		return _c.defense.dodge_step(delta)
	if attack_left > 0.0 or _c.defense.raised:
		_c._face(toward, delta)
		return STILL
	# Nadando no golpea: va hacia ella.
	if _c._swimming:
		return [toward, Companion.SWIM_FAST]
	if distance > CompanionBow.MIN and _c.bow.can_shoot():
		return _step_far(toward, distance, delta)
	return _step_close(toward, distance, delta)


## Con el arco: muy lejos o sin verla, se acerca; si no, quieto, la encara y tensa.
func _step_far(toward: Vector3, distance: float, delta: float) -> Array:
	if distance > CompanionBow.RANGE or not _c.bow.clear_shot():
		return [_pursue(CompanionBow.RANGE * 0.6, toward, delta), Companion.RUN_SPEED]
	if _ready_to_strike(toward, 20.0, delta):
		_c.bow.draw()
	return STILL


## Con lo de la mano: se acerca hasta tenerla a tiro y le da.
func _step_close(toward: Vector3, distance: float, delta: float) -> Array:
	if _c.bow.out:
		# Se le ha echado encima (o no le quedan flechas): guarda el arco y saca lo de la mano.
		_c.bow.out = false
		_c.hands.show()
	var reach := reach_to(target)
	if distance > reach:
		# En línea recta y, si algo se lo impide, por un camino (Companion.steer).
		var pace := remap(clampf(distance, reach, Companion.SPRINT_FROM), reach, Companion.SPRINT_FROM,
			Companion.RUN_SPEED, Companion.SPRINT_SPEED)
		return [_pursue(reach * 0.8, toward, delta), pace]
	if _ready_to_strike(toward, 40.0, delta):
		_swing()
	return STILL


## La encara y, pasado el respiro, dice si ya la tiene de frente (a menos de [angle] grados).
func _ready_to_strike(toward: Vector3, angle: float, delta: float) -> bool:
	_c._face(toward, delta)
	pause_left -= delta
	return pause_left <= 0.0 and toward != Vector3.ZERO and _c._forward.angle_to(toward) < deg_to_rad(angle)


## Al localizar una presa de camino a su zona sigue necesitando el portón. Si no
## consigue acercarse, el oficio la descartará al volver de la persecución.
func _pursue(reach: float, toward: Vector3, delta: float) -> Vector3:
	var dest := target.global_position
	if _c.work.task is SettlerHunt and (_c.work.task as SettlerHunt)._prey == target:
		var heading := _c.steer(dest, reach, delta, true, target)
		if not _c.work._approaching(target, _c.trips.remaining(dest), delta):
			stand_down()
			return Vector3.ZERO
		return heading
	var direct := _c.steer(dest, reach, delta, true)
	return direct if direct != Vector3.ZERO else toward


## Lo que hay del centro de él al de [creature] cuando la alcanza: los dos cuerpos, el brazo y el arma.
func reach_to(creature: NPCController) -> float:
	var radius := 0.5
	var capsule := creature.collision_shape.shape as CapsuleShape3D if creature.collision_shape != null else null
	if capsule != null:
		radius = capsule.radius * creature.collision_shape.global_basis.get_scale().x
	return radius + Villager.BODY_RADIUS + ARM + (_c.hands.weapon.reach if _c.hands.weapon != null else 0.0)


## Empieza un golpe: de arriba abajo con lo contundente y las hachas, de lado con lo demás.
func _swing() -> void:
	var weapon := _c.hands.weapon
	var blunt := weapon == null or weapon.damage_kind == ItemData.DamageKind.BLUNT \
		or weapon.tool_type == ItemData.ToolType.AXE
	var move: Dictionary = MeleeMoveset.VERTICAL if blunt else MeleeMoveset.HORIZONTAL
	_c.play(move.anim, 0.12, true)
	_c.anim_player.speed_scale = ATTACK_SPEED
	var window: Vector2 = move.hit
	hit_at = (window.x + window.y) * 0.5 / ATTACK_SPEED
	attack_left = float(move.end) / ATTACK_SPEED
	pause_left = _c.rng.randf_range(ATTACK_PAUSE.x, ATTACK_PAUSE.y)
	_c.hands.show()


## El golpe llega: si la fiera sigue a tiro y delante, le da en el cuerpo.
func _land_hit(up: Vector3) -> void:
	if not alive(target) or target.hurtboxes.is_empty():
		return
	var to := target.global_position - _c.global_position
	var flat := to.slide(up)
	if flat.length() > reach_to(target) + 0.5 or _c._forward.angle_to(flat.normalized()) > deg_to_rad(70.0):
		return
	var weapon := _c.hands.weapon
	var dir := flat.normalized()
	var point := target.get_lock_point()
	var damage := maxf(float(weapon.damage) if weapon != null else 0.0, FIST_DAMAGE) * DAMAGE_SCALE
	var poise := (weapon.poise_damage if weapon != null else 10.0) * DAMAGE_SCALE
	var info := DamageInfo.create(damage, _c, point, dir, poise)
	info.kind = weapon.damage_kind if weapon != null and weapon.damage > 0 else ItemData.DamageKind.BLUNT
	info.penetration = weapon.armor_penetration if weapon != null else 0.0
	info.knockback = 0.3
	if target.hurtboxes[0].receive(info) > 0.0:
		CombatFx.hit_blood(target, point, dir, info)
		CombatFx.impact(_c, point, info.kind, true)


## Si, retenido a bordo, puede ir a por [creature]: con el arco, siempre; cuerpo a cuerpo, si está en el
## barco o pegada al casco (DECK_REACH m: la que trepa).
func _deck_reach(creature: NPCController) -> bool:
	if not _c.is_kept_aboard() or _c.bow.can_shoot():
		return true
	return _c._kept.contains_point(creature.global_position, DECK_REACH)
