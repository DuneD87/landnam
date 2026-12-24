extends RefCounted

## El rato libre de un colono (Companion viviendo en la base), para que se vea que descansa y no que está
## parado. En las horas de descanso (resting_hour: al amanecer, al mediodía y al atardecer) va al barril de
## la comida y al del agua, se lleva lo suyo en la mano y se sienta a tomarlo: la comida, a la mesa más cercana
## (_plan_table), también si le entra hambre trabajando (dine). Sin mesa, y al acabar, alrededor del fuego: antes el
## de dentro de una casa que uno al raso, cada uno en su sitio: en un banco o a una mesa si los hay
## (Furniture, o una bancada en tierra), y si no en el suelo. Sin fuego, o con el corro lleno, charla con
## otro. Sin tarea, también en horas de trabajo, de vez en cuando. Con frío (SettlerWarmth), a cualquier hora
## deja lo que hace y va a calentarse (warm_up). Al atardecer se sirve una cerveza del barril (AleBarrel),
## coge una lira de un cofre si la hay y, en el corro, toca o cuenta (FireGathering). Charlando y al mismo
## fuego se hacen amigos (SettlerBonds), y a los amigos los busca.
##
## Lo decide plan (desde CompanionLife.decide) y lo anda step (desde CompanionLife.step) mientras no haya nada
## antes: el trabajo, la comida, la campana, una pelea. Si deja de darse pasos lo suelta solo (watch). El
## gesto es EatingPose. La comida y el agua son las de SettlerMeals: aquí solo se ven. Ver
## docs/villagers.md (El descanso).

enum Act {NONE, SEAT, CHAT, FETCH}

const EatingPose := preload("res://scripts/combat/eating_pose.gd")
const Furniture := preload("res://scripts/world/furniture.gd")
const AleBarrel := preload("res://scripts/world/ale_barrel.gd")
const FireGathering := preload("res://scripts/world/fire_gathering.gd")
const SettlerBonds := preload("res://scripts/world/settler_bonds.gd")

## Cada cuánto vuelve a la mesa en un descanso (s) y con cuántas horas de saciado o de bebido ya no va.
const MEAL_GAP := 400.0
const FULL_ENOUGH := 13.0
const DRUNK_ENOUGH := 14.0
## Cuánto se queda sentado o charlando (s), y lo que tarda como mucho en llegar.
const SEAT_TIME := Vector2(60.0, 150.0)
## Lo que se queda a la mesa sin fuego al lado, además de lo que tarde en comer.
const TABLE_TIME := Vector2(15.0, 40.0)
const TABLE := &"long_table"
const CHAT_TIME := Vector2(15.0, 35.0)
const WALK_TIME := 60.0
## Los corros alrededor del fuego (m), los sitios que se tantean en cada uno, lo que se separan y a cuánto
## de su sitio se sienta.
const RINGS: Array[float] = [1.5, 2.3, 3.1]
const SPOTS := 12
const SPACING := 0.9
const SEAT_REACH := 0.45
## Un fuego bajo techo vale como uno al raso esto (m) más cerca; el de la casa donde duerme, otro tanto.
const INDOORS := 30.0
const CHAT_REACH := 25.0
const CHAT_GAP := 1.3
const TURN := 4.0
## Lo que dura cada cosa en la mano (s).
const EAT_TIME := 32.0
const DRINK_TIME := 14.0
const ALE_TIME := 40.0
## Lo servido que no se empieza en este rato (s), se da por comido.
const STALE := 60.0
const DRINK_ITEM := &"waterskin"
## A la mesa, lo que se ve: el agua en una jarra y, comiendo, un cuenco delante.
const CUP_SCENE := "res://scenes/items/survival/cup.tscn"
const FurnitureVisual := preload("res://scripts/world/furniture_visual.gd")
const SeatedPose := preload("res://scripts/combat/seated_pose.gd")
## A cuánto se atiende a otro que también está sentado (m), y cada cuánto se mira quién hay (s).
const COMPANY_REACH := 2.8
const COMPANY_EVERY := 1.0
## Entre cerveza y cerveza (s).
const ALE_GAP := 500.0
## Un asiento es del fuego que tiene a menos de esto (m). Lo que vale, en metros, tenerlo detrás, y
## sentarse junto a un amigo.
const SEAT_FIRE := 4.5
const BACK_TURNED := 3.0
const BY_FRIEND := 2.5
## Sin fuego para calentarse, cuándo vuelve a mirar (s).
const WARM_RETRY := 20.0
## Lo que tarda de media en arrancarse a contar (s), lo que se adelanta quien lleva la lira, y cada cuánto se cuenta lo compartido.
const START_TIME := 10.0
const KEEN := 3.0
const SHARE_EVERY := 10.0

var act := Act.NONE
var fire: Campfire
var partner: Companion
## Su sitio (marco del terreno) y si ya está en él.
var seat := Vector3.INF
var there := false
## Su asiento, o null si va al suelo; y si ha dejado la faena por el frío.
var place: RowingBench
var warming := false
## Ha dejado la faena para comer a la mesa (dine).
var dining := false

var _chest: Storage
var _warm_after := 0.0
var _ale_at := -INF
var _share_left := SHARE_EVERY
var _c: Companion
## Sentado al fuego (no donde le pilló).
var _by_fire := false
var _left := 0.0
var _walk_left := 0.0
var _ate_at := -INF
var _drank_at := -INF
var _servings: Array[ItemData] = []
var _served_at := 0.0
var _bite := 0.0
var _hand: BoneAttachment3D
var _shown: ItemData
var _plate: MeshInstance3D
## Los que tiene sentados cerca (sus SeatedPose).
var _company: Array[SeatedPose] = []
var _company_left := 0.0
## El último fotograma de física en que se le dio un paso, o -1.
var _frame := -1


func _init(companion: Companion) -> void:
	_c = companion


## Si a la hora [h] la base descansa: despiertos y fuera de la jornada.
static func resting_hour(h: float) -> bool:
	return not Villager._work_hour(h) and not Villager._is_night(h)


## Lo que hace ahora, para decirlo (clave de traducción), o "".
func doing() -> String:
	if _shown != null:
		match _shown.id:
			DRINK_ITEM:
				return "SETTLER_REST_DRINK"
			AleBarrel.ALE:
				return "SETTLER_REST_ALE"
		return "SETTLER_REST_EAT"
	if act == Act.CHAT:
		return "SETTLER_REST_TALK"
	if act == Act.FETCH:
		return "SETTLER_REST_LYRE"
	if act != Act.SEAT or not _by_fire:
		return ""
	if warming:
		return "SETTLER_REST_WARM"
	var evening := _gathering()
	if evening != null and evening.active():
		if evening.led_by(_c):
			return "SETTLER_REST_TELL" if evening.telling() else "SETTLER_REST_PLAY"
		return "SETTLER_REST_LISTEN"
	return "SETTLER_REST_FIRE"


## La velada de su fuego, si está sentado a él; o null.
func _gathering() -> FireGathering:
	return FireGathering.of(fire) if act == Act.SEAT and _by_fire and there and is_instance_valid(fire) else null


## Si le toca hablar (Companion._animate): en la charla con otro se turnan; en la velada, quien cuenta.
func talking() -> bool:
	var evening := _gathering()
	if evening != null and evening.led_by(_c):
		return evening.telling()
	return act == Act.CHAT and there and partner != null and is_instance_valid(partner) and partner.leisure.there \
		and (int(_left / TURN) % 2 == 0) == (_c.get_instance_id() < partner.get_instance_id())


# --- Decidir ----------------------------------------------------------------------------------------

## Qué hace en su rato libre a la hora [h]. Falso si nada de esto: hace su vida por la base.
func plan(h: float) -> bool:
	if act != Act.NONE:
		return true
	if not resting_hour(h):
		var roll := _c.rng.randf()
		return (roll < 0.25 and _plan_seat()) or (roll > 0.8 and _plan_chat())
	if _plan_meal(h) or _plan_lyre(h):
		return true
	if _servings.is_empty() and _c.rng.randf() < 0.2 and _plan_chat():
		return true
	return _plan_table() or _plan_seat() or _plan_here() or _plan_chat()


## A por comida, luego a por agua y, al atardecer, a por cerveza, una vez por descanso (CompanionLife._go_eat).
func _plan_meal(h: float) -> bool:
	var meals := _c.meals
	if meals.trip != null:
		return true
	var now := SettlerWork._now()
	if now - _ate_at > MEAL_GAP:
		_ate_at = now
		if meals.fed < FULL_ENOUGH:
			for feeder in meals._feeders():
				if _c.work.can_visit(feeder) and SettlerMeals.best_food(feeder.inventory) != null:
					meals.trip = feeder
					return true
	if now - _drank_at > MEAL_GAP:
		_drank_at = now
		if meals.watered < DRUNK_ENOUGH:
			for trough in meals._troughs():
				if _c.work.can_visit(trough) and trough.water > 0:
					meals.trip = trough
					return true
	if FireGathering.hour_ok(h) and now - _ale_at > ALE_GAP:
		_ale_at = now
		for node in PlacedStructure.within(_c.get_tree(), AleBarrel.GROUP, _c.base_position(), Companion.BASE_RADIUS,
				_c.global_position):
			if (node as AleBarrel).mugs > 0 and _c.work.can_visit(node):
				meals.trip = node
				return true
	return false


## Al atardecer, sin lira, a por la que haya en un cofre de la base: se la queda, y será quien toque.
func _plan_lyre(h: float) -> bool:
	if not FireGathering.hour_ok(h) or has_lyre() or _c.pack.get_free_slots() <= 0 or not _servings.is_empty():
		return false
	var data := ItemCatalog.get_item(FireGathering.LYRE)
	for node in _c.get_tree().get_nodes_in_group(Companion.GROUP):
		var other := node as Companion
		if other != null and other != _c and other.leisure != null and other.leisure.act == Act.FETCH:
			return false
	for node in _c.get_tree().get_nodes_in_group(Storage.GROUP):
		var chest := node as Storage
		if chest == null or not chest.is_inside_tree() or chest.is_queued_for_deletion() or chest.inventory == null \
				or chest.global_position.distance_to(_c.base_position()) > Companion.BASE_RADIUS \
				or chest.inventory.get_item_count(data) <= 0 or not _c.work.can_visit(chest):
			continue
		_begin(Act.FETCH, chest.global_position, SEAT_TIME)
		_chest = chest
		return true
	return false


func has_lyre() -> bool:
	return _c.pack.get_item_count(ItemCatalog.get_item(FireGathering.LYRE)) > 0


## Con frío, al fuego hasta entrar en calor, sea la hora que sea (CompanionLife.step, antes que el trabajo).
## Falso si no tiene frío, si ya descansa o si no hay fuego.
func warm_up() -> bool:
	if warming:
		if act == Act.SEAT and _c.warmth.cold:
			return true
		clear()
		return false
	if not _c.warmth.cold or (act == Act.SEAT and _by_fire) or SettlerWork._now() < _warm_after:
		return false
	_warm_after = SettlerWork._now() + WARM_RETRY
	clear()
	if not _plan_seat(true):
		return false
	warming = true
	return true


## Con hambre en horas de trabajo, la comida que ha cogido se la toma a la mesa y luego vuelve a lo suyo
## (CompanionLife). Falso si no lleva comida, si es hora de descansar (plan) o si no hay mesa.
func dine() -> bool:
	if dining:
		if act == Act.SEAT and not _servings.is_empty():
			return true
		clear()
		return false
	if act != Act.NONE or not has_plate() or resting_hour(_c.solar_hour()) or _c.work.sleeps(_c.solar_hour()):
		return false
	if not _plan_table():
		_servings.clear()
		return false
	dining = true
	_left = 0.0
	return true


## Si lleva comida servida (no solo de beber).
func has_plate() -> bool:
	return _servings.any(func(data: ItemData) -> bool: return data.id != DRINK_ITEM and data.id != AleBarrel.ALE)


## Los sitios libres a las mesas de la base.
func table_seats() -> Array[RowingBench]:
	var home := _c.base_position()
	if not home.is_finite():
		return []
	return _seats(home).filter(_at_table)


static func _at_table(s: RowingBench) -> bool:
	return s.get_parent() is Furniture and (s.get_parent() as Furniture).item_id == TABLE


## Con comida en la mano, a la mesa más cercana (y junto a los amigos), tenga o no un fuego al lado. Falso
## si no lleva comida o no hay sitio en ninguna.
func _plan_table() -> bool:
	if not has_plate():
		return false
	var bench := _best_seat(table_seats(), null, null)
	if bench == null:
		return false
	_begin_on(bench)
	fire = _fire_by(bench.global_position)
	_by_fire = fire != null
	if not _by_fire:
		_left = _c.rng.randf_range(TABLE_TIME.x, TABLE_TIME.y)
	return true


## El fuego encendido junto al que queda un asiento en [pos] (mundo), o null.
func _fire_by(pos: Vector3) -> Campfire:
	var up := _c.up_direction
	var house := House.containing(_c.get_tree(), pos + up * 0.3)
	var best: Campfire
	var best_d := SEAT_FIRE
	for node in _c.get_tree().get_nodes_in_group(Campfire.GROUP):
		var at := node as Campfire
		if at == null or not at.lit or not at.is_inside_tree() or at.is_queued_for_deletion():
			continue
		var to := at.global_position - pos
		if to.length() < best_d and absf(to.dot(up)) <= 1.0 \
				and House.containing(_c.get_tree(), at.global_position + up * 0.3) == house:
			best = at
			best_d = to.length()
	return best


## Los asientos libres de la base (bancos, mesas y bancadas en tierra).
func _seats(home: Vector3) -> Array[RowingBench]:
	var out: Array[RowingBench] = []
	for node in PlacedStructure.within(_c.get_tree(), Furniture.GROUP, home, Companion.BASE_RADIUS, _c.global_position):
		out.append_array((node as Furniture).seats)
	for node in PlacedStructure.within(_c.get_tree(), RowingBench.GROUP, home, Companion.BASE_RADIUS, _c.global_position):
		if (node as RowingBench).ship() == null:
			out.append(node as RowingBench)
	return out.filter(func(s: RowingBench) -> bool: return s.is_free_for(_c))


## El mejor asiento de [from] para [at] (un fuego, o null: cualquiera): el más cerca de él, de cara mejor
## que de espaldas y junto a los amigos; comiendo, a la mesa. Null si no hay ninguno al que se llegue.
func _best_seat(from: Array[RowingBench], at: Campfire, house: House) -> RowingBench:
	var up := _c.up_direction
	var ranked: Array = []
	for s in from:
		var pos := s.global_position
		var score := pos.distance_to(_c.global_position)
		if at != null:
			var to := at.global_position - pos
			if to.length() > SEAT_FIRE or absf(to.dot(up)) > 1.0 or (house != null and not house.contains(pos + up * 0.3)):
				continue
			score = to.length() + (BACK_TURNED if to.dot(-s.global_basis.z) < 0.0 else 0.0)
		if _at_table(s) and not _servings.is_empty():
			score -= BACK_TURNED * 2.0
		for node in _c.get_tree().get_nodes_in_group(Companion.GROUP):
			var other := node as Companion
			if other != null and other != _c and other.bonds.is_friend(_c) and other.leisure.act == Act.SEAT \
					and _c._terrain.to_global(other.leisure.seat).distance_to(pos) < 1.8:
				score -= BY_FRIEND
		ranked.append([score, s])
	ranked.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	for entry: Array in ranked:
		var s: RowingBench = entry[1]
		if _c.work.can_visit(s):
			return s
	return null


func _begin_on(s: RowingBench) -> void:
	_begin(Act.SEAT, s.global_transform * s.stand_point(), SEAT_TIME)
	place = s
	s.occupant = _c


## A sentarse: al fuego (el de la casa donde duerme; si no, los demás de la base, del más cercano a su
## petate al más lejano) y, sin ninguno (y sin [fire_only]), en un banco o a la mesa.
func _plan_seat(fire_only := false) -> bool:
	var home := _c.base_position()
	if not home.is_finite():
		return false
	var living := _c.living_position()
	var lodging := House.containing(_c.get_tree(), living + _c.up_direction * 0.3)
	var fires: Array = []
	for node in _c.get_tree().get_nodes_in_group(Campfire.GROUP):
		var at := node as Campfire
		if at == null or not at.lit or not at.is_inside_tree() or not _c.work.can_visit(at):
			continue
		if at.global_position.distance_to(home) < Companion.BASE_RADIUS:
			var d := at.global_position.distance_to(living)
			var house := House.containing(_c.get_tree(), at.global_position + _c.up_direction * 0.3)
			var far := INDOORS if house == null else (-INDOORS if house == lodging else 0.0)
			fires.append([d + far, at, house])
	fires.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	var seats := _seats(home)
	for entry: Array in fires:
		var bench := _best_seat(seats, entry[1], entry[2])
		if bench != null:
			_begin_on(bench)
			fire = entry[1]
			_by_fire = true
			return true
		var spot := _free_spot(entry[1], entry[2])
		if spot.is_finite():
			_begin(Act.SEAT, spot, SEAT_TIME)
			fire = entry[1]
			_by_fire = true
			return true
	if fire_only:
		return false
	var bench := _best_seat(seats, null, null)
	if bench != null:
		_begin_on(bench)
	return bench != null


## Sin fuego donde sentarse, con la comida en la mano: se sienta a tomarla allí mismo.
func _plan_here() -> bool:
	if _servings.is_empty():
		return false
	_begin(Act.SEAT, _c.global_position, SEAT_TIME * 0.5)
	there = true
	return true


## Un sitio libre alrededor de [at] (mundo): en el suelo, donde quepa, viendo el fuego, sin nadie y, si el
## fuego está en una casa ([house]), dentro de ella. INF si no queda.
func _free_spot(at: Campfire, house: House) -> Vector3:
	var up := _c.up_direction
	var side := up.cross(Vector3.UP if absf(up.y) < 0.99 else Vector3.RIGHT).normalized()
	var taken: Array[Vector3] = []
	for node in _c.get_tree().get_nodes_in_group(Companion.GROUP):
		var other := node as Companion
		if other != null and other != _c and other.leisure != null and other.leisure.act != Act.NONE:
			taken.append(_c._terrain.to_global(other.leisure.seat))
	var space := _c.get_world_3d().direct_space_state
	var start := _c.rng.randi() % SPOTS
	for ring in RINGS:
		for k in SPOTS:
			var p := at.global_position + side.rotated(up, TAU * float(start + k) / SPOTS) * ring
			if taken.any(func(other: Vector3) -> bool: return other.distance_to(p) < SPACING):
				continue
			var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(p + up * 1.0, p - up * 1.0,
				PhysicsLayers.WORLD, [_c.get_rid()]))
			if hit.is_empty():
				continue
			p = hit.position
			if absf((p - at.global_position).dot(up)) > 0.6 or (house != null and not house.contains(p + up * 0.3)):
				continue
			if _c._fits_at(p, up) and GroundPath.accessible(_c, p, at.global_position, up, at):
				return p
	return Vector3.INF


## A charlar con otro que tampoco tenga nada que hacer.
func _plan_chat() -> bool:
	var best: Companion
	var best_d := CHAT_REACH
	for node in _c.get_tree().get_nodes_in_group(Companion.GROUP):
		var other := node as Companion
		if other == null or other == _c or other.leisure == null or not other.leisure.free_to_chat():
			continue
		var d := other.global_position.distance_to(_c.global_position)
		if d < CHAT_REACH and _c.bonds.is_friend(other):
			d *= 0.3
		if d < best_d:
			best = other
			best_d = d
	if best == null:
		return false
	var away := (_c.global_position - best.global_position).slide(_c.up_direction)
	if away.length() < 0.1:
		away = _c.facing()
	_begin(Act.CHAT, best.global_position + away.normalized() * CHAT_GAP, CHAT_TIME)
	partner = best
	best.leisure._begin(Act.CHAT, best.global_position, CHAT_TIME)
	best.leisure.partner = _c
	best.leisure.there = true
	return true


## Si otro puede acercársele a charlar: en la base, despierto, quieto y sin nada entre manos.
func free_to_chat() -> bool:
	return act == Act.NONE and _servings.is_empty() and not _c.dead and _c.mode == Companion.Mode.SETTLE \
		and _c.meals.trip == null and not _c.life.homing and _c.fight.target == null and not _c.is_chatting() \
		and _c.life.chore != CompanionLife.Chore.SLEEP and _c.life.chore != CompanionLife.Chore.WALK \
		and not _c.work._duty_at(_c.solar_hour()) and _c.work.duties.errand == null \
		and not _c.work.sleeps(_c.solar_hour())


func _begin(what: Act, spot: Vector3, time: Vector2) -> void:
	_let_go()
	act = what
	seat = _c._terrain.to_local(spot)
	there = false
	partner = null
	fire = null
	_by_fire = false
	_left = _c.rng.randf_range(time.x, time.y)
	_walk_left = WALK_TIME
	_frame = Engine.get_physics_frames()


# --- Hacer ------------------------------------------------------------------------------------------

## Un paso de su rato libre: [hacia dónde, a qué velocidad], o [] si no hay o se acaba.
func step(delta: float) -> Array:
	if act == Act.NONE:
		return []
	_frame = Engine.get_physics_frames()
	var ended := not is_instance_valid(partner) or partner.leisure.partner != _c if act == Act.CHAT \
		else _by_fire and (not is_instance_valid(fire) or not fire.is_inside_tree() or not fire.lit)
	if ended or _c.work.sleeps(_c.solar_hour()):
		clear()
		return []
	if act == Act.FETCH:
		return _fetching(delta)
	if place != null and (not is_instance_valid(place) or not place.is_inside_tree() or place.occupant != _c
			or (there and not _c.seating.is_lounging())):
		clear()
		return []
	if not there:
		_c.life.chore = CompanionLife.Chore.STAND
		var spot := _c._terrain.to_global(seat)
		_walk_left -= delta
		if (spot - _c.global_position).slide(_c.up_direction).length() <= SEAT_REACH:
			there = true
			if place != null:
				_c.seating.lounge(place)
				return [Vector3.ZERO, 0.0]
		elif _walk_left <= 0.0:
			if act == Act.SEAT:
				_c.work.skip_access(place if place != null else fire)
			clear()
			return []
		else:
			_carry(delta)
			return [_c.steer(spot, SEAT_REACH * 0.8, delta, false, place if place != null else fire), SettlerWork.WALK_SPEED]
	var evening := _spend_evening(delta)
	_c.life.chore = CompanionLife.Chore.SIT if act == Act.SEAT and not (evening != null and evening.led_by(_c)
		and evening.telling()) else CompanionLife.Chore.STAND
	_c.life.chore_left = 0.0
	var toward: Node3D = fire if act == Act.SEAT else partner
	if toward != null and not _c.seating.is_lounging():
		_c._face(_c._tangent(toward.global_position - _c.global_position), delta)
	gesture(delta)
	if act == Act.SEAT or partner.leisure.there:
		_left -= delta
	# No se levanta con el bocado en la mano.
	if warming or (evening != null and evening.active()):
		_left = maxf(_left, 4.0)
	if _left <= 0.0 and _servings.is_empty():
		if act == Act.CHAT and is_instance_valid(partner):
			SettlerBonds.share(_c, partner, SettlerBonds.CHAT)
		clear()
		return []
	return [Vector3.ZERO, 0.0]


## Un paso sentado en un banco (CompanionSeating._lounge_step). Falso cuando se acaba.
func lounge(delta: float) -> bool:
	return not step(delta).is_empty()


## Al cofre a por la lira.
func _fetching(delta: float) -> Array:
	_c.life.chore = CompanionLife.Chore.STAND
	_walk_left -= delta
	if _walk_left <= 0.0 or not is_instance_valid(_chest) or not _chest.is_inside_tree():
		if is_instance_valid(_chest):
			_c.work.skip_access(_chest)
		clear()
		return []
	var to := (_chest.global_position - _c.global_position).slide(_c.up_direction)
	if to.length() <= SettlerWork.DEPOSIT_REACH:
		SettlerTask.move(_chest.inventory, _c.pack, ItemCatalog.get_item(FireGathering.LYRE), 1)
		clear()
		return []
	return [_c.steer(_chest.global_position, SettlerWork.DEPOSIT_REACH * 0.8, delta, false, _chest), SettlerWork.WALK_SPEED]


## Sentado al fuego: comparte el rato con los demás del corro y, si es hora de velada, toca o cuenta.
## Devuelve la velada de su fuego, o null.
func _spend_evening(delta: float) -> FireGathering:
	var evening := _gathering()
	if evening == null:
		return null
	var company: Array[Companion] = []
	for node in _c.get_tree().get_nodes_in_group(Companion.GROUP):
		var other := node as Companion
		if other != null and other != _c and other.leisure != null and other.leisure.there and other.leisure.fire == fire:
			company.append(other)
	_share_left -= delta
	if _share_left <= 0.0:
		_share_left = SHARE_EVERY
		var each := SettlerBonds.EVENING_MINUTE if evening.active() else SettlerBonds.FIRE_MINUTE
		for other in company:
			if _c.get_instance_id() < other.get_instance_id():
				SettlerBonds.share(_c, other, each * SHARE_EVERY / 60.0)
	if evening.led_by(_c):
		if not _servings.is_empty() or not evening.tick(delta, _c._player):
			evening.stop()
		return evening
	if FireGathering.hour_ok(_c.solar_hour()) and not warming and not company.is_empty() and _servings.is_empty() \
			and evening.idle() and _c.rng.randf() < delta / START_TIME * (KEEN if has_lyre() else 1.0):
		var lyre := has_lyre() and _c.rng.randf() < 0.75
		evening.begin(_c, lyre, _c.rng, _c.model.get_node("Armature/Skeleton3D") as Skeleton3D, _c.combat_pose())
		if lyre:
			_c.hands.stow()
	return evening


## Le sirven [data] (lo que coge del barril de la comida, o el odre del agua): lo toma al sentarse o, si no
## descansa, allí mismo de pie (gesture).
func serve(data: ItemData) -> void:
	if data == null:
		return
	if SettlerWork._now() - _served_at > STALE:
		_servings.clear()
	_served_at = SettlerWork._now()
	_servings.append(data)
	# Recién llegado: que watch no lo dé por soltado con lo que tardó en venir.
	_frame = Engine.get_physics_frames()


## Un paso comiendo o bebiendo lo servido, si hay algo.
func gesture(delta: float) -> void:
	_frame = Engine.get_physics_frames()
	if _servings.is_empty():
		_lower(delta)
		return
	var data := _servings[0]
	if _shown != data:
		_show(data)
		_bite = 0.0
	_bite += delta
	var eating := _pose()
	eating.weight = move_toward(eating.weight, 1.0, delta * 4.0)
	eating.rest_at = _c.combat_pose().sitting.table_spot()
	eating.tick(delta, _c.rng, data.id == DRINK_ITEM or data.id == AleBarrel.ALE)
	if _bite >= (DRINK_TIME if data.id == DRINK_ITEM else (ALE_TIME if data.id == AleBarrel.ALE else EAT_TIME)):
		_servings.pop_front()
		_show(null)


## Sentado en un banco o a la mesa (CompanionSeating._lounge_step): no se queda como una estatua. Se apoya en
## la mesa, mira a los de al lado, a su cuenco o al fuego, y charla (SeatedPose). Atiende a quien cuenta o toca
## en la velada y al jugador que le habla.
func enliven(delta: float) -> void:
	if not is_instance_valid(place) or not _c.seating.is_lounging() or _c.seating.sit_time >= 0.0:
		return
	var sitting := _c.combat_pose().sitting
	if not sitting.head.is_finite():
		sitting.begin(place.global_transform, _at_table(place), _c.rng)
		_company_left = 0.0
	_company_left -= delta
	if _company_left <= 0.0:
		_company_left = COMPANY_EVERY
		_find_company()
	var up := _c.up_direction
	var focus := Vector3.INF
	var company := _company
	var evening := _gathering()
	if _c.is_chatting():
		focus = _c._player.global_position + up * 1.55
	elif evening != null and evening.active():
		if evening.led_by(_c):
			company = []
		else:
			focus = evening.performer.global_position + up * 1.2
	var eating := _pose()
	var at := fire.global_position + up * 0.35 if is_instance_valid(fire) else Vector3.INF
	sitting.advance(delta, _c.rng, not _servings.is_empty(), eating.lift, eating.chew, company, focus, at)
	_lay_plate()


## Quién más está sentado cerca, descansando.
func _find_company() -> void:
	_company.clear()
	for node in _c.get_tree().get_nodes_in_group(Companion.GROUP):
		var other := node as Companion
		if other != null and other != _c and other.seating.is_lounging() and other.pose != null \
				and other.global_position.distance_to(_c.global_position) < COMPANY_REACH:
			_company.append(other.pose.sitting)


## El cuenco en la mesa, delante de él, mientras come.
func _lay_plate() -> void:
	var wants := has_plate() and _at_table(place)
	if wants == (_plate != null and is_instance_valid(_plate)):
		return
	if not wants:
		_clear_plate()
		return
	_plate = MeshInstance3D.new()
	_plate.name = "Plate"
	_plate.mesh = FurnitureVisual.make_mesh(&"plate")
	_plate.position = SeatedPose.PLATE
	place.add_child(_plate)


func _clear_plate() -> void:
	if _plate != null and is_instance_valid(_plate):
		_plate.queue_free()
	_plate = null


## De camino, lo servido va en la mano delante del pecho.
func _carry(delta: float) -> void:
	if _servings.is_empty():
		return
	if _shown != _servings[0]:
		_show(_servings[0])
		_bite = 0.0
	_pose().weight = move_toward(_pose().weight, 1.0, delta * 4.0)
	_pose().lift = move_toward(_pose().lift, 0.0, delta * 3.0)


## Suelta lo que hacía (y al otro, si charlaban).
func clear() -> void:
	var other := partner
	_let_go()
	act = Act.NONE
	warming = false
	dining = false
	_chest = null
	there = false
	partner = null
	fire = null
	seat = Vector3.INF
	_frame = -1
	_servings.clear()
	_show(null)
	_clear_plate()
	_company.clear()
	if _c.pose != null:
		_pose().stop()
		_c.pose.sitting.stop()
	if other != null and is_instance_valid(other) and other.leisure.partner == _c:
		other.leisure.clear()


## Deja su asiento, si tenía, y la velada que llevase.
func _let_go() -> void:
	if act == Act.SEAT and is_instance_valid(fire) and FireGathering.of(fire).performer == _c:
		FireGathering.of(fire).stop()
	var was := place
	place = null
	if was == null:
		return
	if _c.seating.is_lounging():
		_c.seating.stand_up()
	elif is_instance_valid(was) and was.occupant == _c:
		was.occupant = null


## Cada paso de su Companion: si ha dejado de darse pasos (trabaja, pelea, duerme, habla con el jugador),
## suelta lo suyo. Si es que va de un barril a otro, lo servido lo guarda para la mesa.
func watch() -> void:
	if _frame >= 0 and Engine.get_physics_frames() - _frame > 3:
		var kept := _servings.duplicate() if _c.meals.trip != null else []
		clear()
		_servings.assign(kept)


func _pose() -> EatingPose:
	return _c.combat_pose().eating


func _lower(delta: float) -> void:
	if _c.pose != null and _pose().weight > 0.0:
		_pose().weight = move_toward(_pose().weight, 0.0, delta * 3.0)
		_pose().lift = move_toward(_pose().lift, 0.0, delta * 2.0)
		_pose().chew = move_toward(_pose().chew, 0.0, delta)


## Pone [data] en su mano derecha, o nada. Va aparte de su arma, que se guarda.
func _show(data: ItemData) -> void:
	_shown = data
	if _hand != null and is_instance_valid(_hand):
		_hand.queue_free()
	_hand = null
	if data == null or data.scene_path == "":
		return
	_c.hands.stow()
	var scene := CUP_SCENE if data.id == DRINK_ITEM and place != null and _at_table(place) else data.scene_path
	_hand = EatingPose.hold(_c.model.get_node("Armature/Skeleton3D") as Skeleton3D, scene)
