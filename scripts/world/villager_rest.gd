extends RefCounted

## El descanso de un vecino de un poblado (Villager): sentarse junto a un fuego (la hoguera de la plaza o el
## hogar de su casa) o a la mesa, en un asiento libre de su poblado (SettlementVillage.seats) o en el
## suelo, con una jarra o un pan en la mano; y, de noche, la velada (FireGathering): quien sabe tocar toca la
## lira, otros cuentan, y los demás escuchan. Lo decide Villager._decide y lo mueve step mientras está
## sentado (SIT) o a cubierto (SHELTER); cualquier otra cosa lo suelta (clear, desde Villager._abort_leg).
## Ver docs/villagers.md (Las veladas).

const FireGathering := preload("res://scripts/world/fire_gathering.gd")
const EatingPose := preload("res://scripts/combat/eating_pose.gd")
const BenchSeat := preload("res://scripts/world/bench_seat.gd")
const ANIM_SEATED := &"village/throne_idle"
## Las caderas en esa pose, en el marco del cuerpo (m), mientras no tiene su humano para medirlas.
const HIPS := Vector3(0.0, 0.56, -0.02)
## Lo que tarda en sentarse (s).
const SLIDE := 0.6
## Uno de cada tantos sabe tocar la lira.
const MUSICIANS := 4
## Lo que tarda de media en arrancarse a contar (s), y lo que se adelanta quien toca.
const START_TIME := 12.0
const KEEN := 3.0
const ALE := &"ale"
const BREAD := &"barley_flatbread"
const ALE_CHANCE := 0.6
## Lo que dura el pan (s). La jarra, mientras esté sentado.
const BREAD_TIME := 40.0
## A cuánto se atiende a otro que también está sentado (m), y cada cuánto se mira quién hay (s).
const COMPANY_REACH := 2.8
const COMPANY_EVERY := 1.0

## Su asiento (uno de SettlementVillage.seats), o {}; el fuego al que está; y si ya está sentado.
var seat := {}
var fire: Node3D
var there := false
## Donde se va a sentar o está sentado (marco del terreno), o INF (SettlementVillage.ring_spot).
var spot := Vector3.INF

var _v: Villager
var _from := Vector3.ZERO
var _slide := 1.0
var _snack := &""
var _bite := 0.0
var _hand: BoneAttachment3D
var _pose: CombatPose
var _telling := false
## Los que tiene sentados cerca (sus SeatedPose).
var _near: Array = []
var _company_left := 0.0
## Las caderas de su cuerpo en la pose sentada, medidas una vez, con la pose ya puesta (_posed: lo que lleva
## con ella cerca, s; de multitud no se anima).
var _measured := Vector3.ZERO
var _posed := 0.0


func _init(villager: Villager) -> void:
	_v = villager


## Si sabe tocar la lira (siempre los mismos).
static func plays(who: Dictionary) -> bool:
	return posmod(hash([who.get("look", 0), "lyre"]), MUSICIANS) == 0


## Va a sentarse a un fuego: el hogar de la casa [b] o, con -1, la hoguera de la plaza. [table]: a comer,
## mejor a la mesa si la casa tiene. [act]: lo que hace allí (SIT o SHELTER) y [time] cuánto (s). Falso si en
## la casa no hay ni hogar ni asiento, o si el corro está lleno.
func go(b: int, act: Villager.Act, time: Vector2, table := false) -> bool:
	clear()
	var village := _v.village
	var at := village.center if b < 0 else village.hearth_near(b, _v.local_position())
	var found := village.free_seat(b, at, table)
	if found.is_empty() and not at.is_finite():
		return false
	if not found.is_empty():
		seat = found
		seat.who = _v
		spot = seat.stand
	elif b < 0:
		spot = village.ring_spot(_v._rng, _v)
		if not spot.is_finite():
			return false
	else:
		spot = village.hearth_spot(b, at, _v._rng)
	_v._go_to(spot, b, func() -> void: _sit_down(b, at, act, time, table))
	return true


func _sit_down(b: int, at: Vector3, act: Villager.Act, time: Vector2, table: bool) -> void:
	var village := _v.village
	_v.act = act
	_v._left = _v._rng.randf_range(time.x, time.y)
	fire = village.fire if b < 0 else village.hearth_fire(b)
	there = true
	_telling = false
	if seat.is_empty():
		if at.is_finite():
			_v._forward = Villager._tangent(at - _v._pos, _v._pos)
		_v._play(Villager.ANIM_SIT)
	else:
		_from = _v._pos
		_slide = 0.0
		_posed = 0.0
		_v._forward = Villager._tangent(-(seat.pose as Transform3D).basis.z, _v._pos)
		_v._grounded = true
		_v._play(ANIM_SEATED)
	var h := village.hour()
	if table or (h >= Villager.LUNCH.x and h < Villager.LUNCH.y):
		_snack = BREAD
	elif FireGathering.hour_ok(h) and _v._rng.randf() < ALE_CHANCE:
		_snack = ALE
	_bite = 0.0


## Un paso sentado.
func step(delta: float) -> void:
	if not there:
		return
	if not seat.is_empty():
		_slide = minf(_slide + delta / SLIDE, 1.0)
		_posed = _posed + delta if _v.has_own_body() and _v._tier != Villager.Tier.CROWD else 0.0
		_v._pos = _from.lerp(_seat_at(), smoothstep(0.0, 1.0, _slide))
	_evening(delta)
	_eat(delta)
	_enliven(delta)


## La velada de su fuego.
func _evening(delta: float) -> void:
	if fire == null or not is_instance_valid(fire) or not bool(fire.get("lit")):
		return
	var evening := FireGathering.of(fire)
	if evening.led_by(_v):
		if not evening.tick(delta, _v.village.player):
			_end_telling()
	elif FireGathering.hour_ok(_v.village.hour()) and evening.idle() \
			and _v._rng.randf() < delta / START_TIME * (KEEN if plays(_v.resident) else 0.5) and _company():
		var lyre := plays(_v.resident)
		_put_away()
		var body := _v.has_own_body()
		evening.begin(_v, lyre, _v._rng, _v._skeleton if body else null, _body_pose() if body and lyre else null)
		_telling = not lyre
		if _telling and seat.is_empty():
			_v._play(Villager.ANIM_TALK)
	if evening.active():
		_v._left = maxf(_v._left, 4.0)


## Si hay alguien más sentado a su fuego.
func _company() -> bool:
	return _v.village.villagers.any(func(o: Villager) -> bool:
		return is_instance_valid(o) and o != _v and o.rest.there and o.rest.fire == fire)


func _end_telling() -> void:
	if _telling:
		_telling = false
		_v._play(Villager.ANIM_SIT if seat.is_empty() else ANIM_SEATED)


## El pan o la jarra: solo se ve con su propio humano y cerca; de multitud, nada.
func _eat(delta: float) -> void:
	if _snack == &"" or not _v.has_own_body() or _v._tier == Villager.Tier.CROWD:
		return
	if _hand == null:
		_hand = EatingPose.hold(_v._skeleton, ItemCatalog.get_item(_snack).scene_path)
	_bite += delta
	if _snack == BREAD and _bite > BREAD_TIME:
		_put_away()
		return
	var eating := _body_pose().eating
	eating.weight = move_toward(eating.weight, 1.0, delta * 3.0)
	eating.rest_at = _body_pose().sitting.table_spot()
	eating.tick(delta, _v._rng, _snack == ALE)


## Sentado en un banco o a la mesa no se queda quieto: se apoya, mira a los demás y charla (SeatedPose), como
## los colonos (SettlerLeisure.enliven). Solo con su propio humano y cerca.
func _enliven(delta: float) -> void:
	if seat.is_empty() or _slide < 1.0 or not _v.has_own_body() or _v._tier == Villager.Tier.CROWD:
		return
	var pose := _body_pose()
	var frame := _v.village.frame()
	if not pose.sitting.head.is_finite():
		pose.sitting.begin(frame * (seat.pose as Transform3D), bool(seat.table), _v._rng)
		_company_left = 0.0
	_company_left -= delta
	if _company_left <= 0.0:
		_company_left = COMPANY_EVERY
		_near.clear()
		for o: Villager in _v.village.villagers:
			if is_instance_valid(o) and o != _v and o.rest.there and is_instance_valid(o.rest._pose) \
					and o._pos.distance_to(_v._pos) < COMPANY_REACH:
				_near.append(o.rest._pose.sitting)
	var up := _v.global_basis.y.normalized()
	var focus := Vector3.INF
	var company := _near
	var warm := fire != null and is_instance_valid(fire)
	var evening := FireGathering.of(fire) if warm else null
	if evening != null and evening.active():
		if evening.led_by(_v):
			company = []
		else:
			focus = evening.performer.global_position + up * 1.2
	pose.sitting.advance(delta, _v._rng, _snack == BREAD, pose.eating.lift, pose.eating.chew, company, focus,
		fire.global_position + up * 0.35 if warm else Vector3.INF)


func _put_away() -> void:
	_snack = &""
	if _hand != null and is_instance_valid(_hand):
		_hand.queue_free()
	_hand = null
	if _pose != null and is_instance_valid(_pose):
		_pose.eating.stop()


func _body_pose() -> CombatPose:
	if _pose == null or not is_instance_valid(_pose):
		_pose = CombatPose.new()
		_pose.name = "RestPose"
		_pose.frame_node = _v._model
		_v._skeleton.add_child(_pose)
	return _pose


## Dónde quedan sus pies (marco del terreno) sentado en su asiento, con las caderas en él.
func _seat_at() -> Vector3:
	var hips := HIPS
	if _v.has_own_body() and _v._anim == ANIM_SEATED:
		if _measured == Vector3.ZERO and _posed > 1.0:
			_measured = Villager.hips_in_body(_v, _v._model)
		if _measured != Vector3.ZERO:
			hips = _measured
	return (seat.pose as Transform3D) * (BenchSeat.HIPS - Basis(Vector3.UP, PI) * hips)


## Se levanta: de pie delante de su asiento, sin nada en las manos.
func clear() -> void:
	if fire != null and is_instance_valid(fire) and FireGathering.of(fire).performer == _v:
		FireGathering.of(fire).stop()
	if not seat.is_empty():
		if seat.get("who") == _v:
			seat.who = null
		if there:
			_v._pos = seat.stand
			_v._grounded = false
	seat = {}
	fire = null
	there = false
	spot = Vector3.INF
	_telling = false
	_put_away()
	if _pose != null and is_instance_valid(_pose):
		_pose.queue_free()
	_pose = null
