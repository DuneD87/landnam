class_name CompanionLife
extends CompanionPart

## La vida del colono en la base cuando no trabaja: de noche a dormir (CompanionSleep), comer y beber, el
## fuego y el descanso (SettlerLeisure) y pasear por allí. También decide qué va antes: la campana, el
## hambre, el frío, el trabajo.

const SettlerLeisure := preload("res://scripts/world/settler_leisure.gd")
const AleBarrel := preload("res://scripts/world/ale_barrel.gd")
## Lo que hace en la base.
enum Chore {STAND, WALK, SIT, SLEEP}
## Comer y beber (SettlerMeals.trip): llega al barril de comida o al de agua a menos de MEAL_REACH m, se rinde a
## los MEAL_GIVE_UP s y se queda MEAL_TIME s de pie junto a él.
const MEAL_REACH := 1.3
const MEAL_GIVE_UP := 60.0
const MEAL_TIME := 6.0
## Pasea a menos de ROAM m de donde vive, se sienta a FIRE_RING m de la hoguera y llega a un sitio a menos
## de ARRIVE m.
const ROAM := 10.0
const FIRE_RING := Vector2(1.6, 2.4)
const ARRIVE := 0.6
## Mandado a su base desde lejos (homing): va derecho a ella, trotando, hasta quedar a HOME_NEAR m; fuera
## de la vista del jugador (FREEZE) llega cuando habría llegado andando.
const HOME_NEAR := 12.0

## Lo que hace, lo que le queda, adónde va andando (marco del terreno) y qué hará al llegar,
## hacia dónde mira sentado (la hoguera, marco del terreno).
var chore := Chore.STAND
var chore_left := 0.0
## Lo que lleva yendo al barril de comida o al de agua (s); 0 si no va.
var _meal_time := 0.0
## Lo que le queda de pie junto al barril de comida o al de agua tras comer o beber (s).
var meal_left := 0.0
var _spot := Vector3.ZERO
var _then := Chore.STAND
var look := Vector3.INF
## De vuelta a su base (Companion.return_to_base) y lo que lleva andado (s) fuera de la vista del jugador.
var homing := false
var travel := 0.0


## Fuera de la vista del jugador y lejos de su base: «anda» hacia ella y aparece allí cuando habría
## llegado. Cierto mientras va de camino (aún no trabaja).
func travel_home(delta: float) -> bool:
	if not homing or not _c.base.is_finite():
		return false
	var home := _c.to_world(_c.base)
	var far := _c.global_position.distance_to(home)
	travel += delta
	if far > HOME_NEAR and travel * Companion.WALK_SPEED < far:
		return true
	homing = false
	travel = 0.0
	if far <= HOME_NEAR:
		return false
	_c.appear_at(home)
	return false


## Un paso de su vida en la base: [hacia dónde, a qué velocidad].
func step(delta: float) -> Array:
	# Le ha llamado la campana: antes que nada, allí.
	if _c.church.is_called():
		var called := _c.church.step(delta)
		if not called.is_empty():
			return called
	# Lo han mandado volver a su base: va derecho a ella, trotando.
	if homing:
		var home := _c.to_world(_c.base)
		if _c.flat_to(home) > HOME_NEAR:
			rest(Chore.STAND, 0.0)
			travel = 0.0
			return [_c.steer(home, HOME_NEAR * 0.8, delta), Companion.JOG_SPEED]
		homing = false
	# Acaba de comer o beber: se queda un rato allí.
	if meal_left > 0.0:
		meal_left -= delta
		_c.leisure.gesture(delta)
		return STILL
	if not is_asleep():
		var awake := _step_awake(delta)
		if not awake.is_empty():
			return awake
	if chore == Chore.WALK:
		return _step_walk(delta)
	_step_rest(delta)
	return STILL


## Despierto, lo que va antes que pasear: comer, entrar en calor, trabajar y descansar. [] si nada de eso.
func _step_awake(delta: float) -> Array:
	# Con hambre o sed, antes de nada al barril de comida o al de agua (SettlerMeals.trip).
	if _c.meals.trip != null:
		var meal := _go_eat(delta)
		if not meal.is_empty():
			return meal
	# La comida que ha cogido en horas de trabajo, a la mesa; luego sigue con lo suyo.
	if _c.meals.trip == null and _c.leisure.dine():
		var eating := _c.leisure.step(delta)
		if not eating.is_empty():
			return eating
	# Con frío, al fuego hasta entrar en calor; luego sigue con lo suyo.
	var was_warming := _c.leisure.warming
	if _c.leisure.warm_up():
		if not was_warming:
			_c.work.interrupt()
		var thawing := _c.leisure.step(delta)
		if not thawing.is_empty():
			return thawing
	if _c.work.on_duty(_c.solar_hour()):
		drop_chore()
		return _c.work.step(delta)
	var fetching := _c.work.off_duty_step(delta)
	if not fetching.is_empty():
		drop_chore()
		return fetching
	return _c.leisure.step(delta)


## Andando a _spot. Si no llega ni por un camino (CompanionBody.STUCK_TELEPORT s atascado tras los
## intentos), hace allí lo suyo.
func _step_walk(delta: float) -> Array:
	var spot := _c.to_world(_spot)
	if _c.flat_to(spot) < ARRIVE \
			or (_c._stuck > Companion.STUCK_TELEPORT and _c._path_tries >= Companion.PATH_TRIES):
		_c._stuck = 0.0
		_arrive()
		return STILL
	return [_c.steer(spot, ARRIVE, delta), Companion.WALK_SPEED]


## Quieto (de pie, sentado o durmiendo), hasta que toque otra cosa.
func _step_rest(delta: float) -> void:
	chore_left -= delta
	var night := _c.work.sleeps(_c.solar_hour())
	if is_asleep():
		if _c.sleep.update(delta, night):
			decide()
	elif night or chore_left <= 0.0:
		decide()
	if chore == Chore.SIT and look.is_finite():
		_c._face(_c.to_world(look) - _c.global_position, delta)


## Si está acostado.
func is_asleep() -> bool:
	return chore == Chore.SLEEP


## Deja lo que hiciera por la base.
func drop_chore() -> void:
	rest(Chore.STAND, 0.0)
	look = Vector3.INF


## Un paso hacia el barril de comida o el de agua (SettlerMeals.trip): [hacia dónde, a qué velocidad], o []
## si ya no va. Al llegar come o bebe allí y se queda un rato de pie, de cara a él.
func _go_eat(delta: float) -> Array:
	var at := _c.meals.trip
	if not is_instance_valid(at) or not at.is_inside_tree() or at.is_queued_for_deletion():
		return _skip_meal()
	if _meal_time == 0.0:
		# Deja lo que tenía a medias (el golpe); al volver sigue con su trabajo.
		_c.work.interrupt()
		rest(Chore.STAND, 0.0)
	_meal_time += delta
	var to := (at.global_position - _c.global_position).slide(_c.up_direction)
	if to.length() > MEAL_REACH or not GroundPath.accessible(_c, _c.global_position, at.global_position, _c.up_direction, at):
		if _meal_time < MEAL_GIVE_UP:
			return [_c.steer(at.global_position, MEAL_REACH * 0.8, delta, false, at), Companion.WALK_SPEED]
		_c.work.skip_access(at)
		return _skip_meal()
	_meal_time = 0.0
	_c._face(to, delta)
	var plate := SettlerMeals.best_food((at as Storage).inventory) if at is Storage \
		else ItemCatalog.get_item(AleBarrel.ALE if at is AleBarrel else SettlerLeisure.DRINK_ITEM)
	var before := _c.meals.fed + _c.meals.watered
	_c.meals.arrive()
	if _c.meals.fed + _c.meals.watered > before:
		_c.leisure.serve(plate)
	# Se lo lleva a la mesa o, descansando, junto al fuego; en horas de trabajo y sin mesa lo toma allí
	# mismo, de pie.
	var takes_away := (SettlerLeisure.resting_hour(_c.solar_hour()) and not _c.work._duty_at(_c.solar_hour())) \
		or (_c.leisure.has_plate() and not _c.leisure.table_seats().is_empty())
	var stay := 1.5 if takes_away else MEAL_TIME
	rest(Chore.STAND, 0.0 if stay < MEAL_TIME else MEAL_TIME)
	meal_left = stay
	return STILL


func _skip_meal() -> Array:
	_c.meals.trip = null
	_meal_time = 0.0
	return []


## Lo siguiente, según la hora: de noche a dormir, en los descansos a comer, a beber y junto al fuego
## (SettlerLeisure) y si no, por la base.
func decide() -> void:
	look = Vector3.INF
	var h := _c.solar_hour()
	if _c.work.sleeps(h):
		_c.sleep.bed = _c.sleep.own_bed()
		var campfire := fire()
		if _c.sleep.bed != null:
			_walk_to(_c.to_terrain(_c.sleep.bed_foot()), Chore.SLEEP)
		elif campfire != null:
			_walk_to(_c.to_terrain(_ring_spot(campfire)), Chore.SLEEP)
		else:
			_walk_to(_roam_spot(), Chore.SLEEP)
		return
	if _c.leisure.plan(h):
		rest(Chore.STAND, 0.0)
		return
	var roll := _c.rng.randf()
	if roll < 0.5:
		_walk_to(_roam_spot(), Chore.STAND)
	elif roll < 0.75:
		_rest_a_while(Chore.SIT)
	else:
		_rest_a_while(Chore.STAND)


func _walk_to(spot: Vector3, then: Chore) -> void:
	chore = Chore.WALK
	_spot = spot
	_then = then
	_c._stuck = 0.0


func _arrive() -> void:
	if _then == Chore.SLEEP:
		_c.sleep.lie_down()
	else:
		_rest_a_while(Chore.SIT if _then == Chore.SIT else Chore.STAND)


## Se queda sentado o de pie un rato cualquiera.
func _rest_a_while(how: Chore) -> void:
	var time := Villager.SIT_TIME if how == Chore.SIT else Villager.STAND_TIME
	rest(how, _c.rng.randf_range(time.x, time.y))


## Se queda [time] s haciendo [what].
func rest(what: Chore, time: float) -> void:
	chore = what
	chore_left = time


## A pelear: deja lo que hace en la base.
func to_arms() -> void:
	_c.sleep.wake()
	look = Vector3.INF
	if _c.mode == Companion.Mode.SETTLE:
		rest(Chore.STAND, 2.0)


## La hoguera encendida más cercana a la base, o null.
func fire() -> Campfire:
	var center := _c.to_world(_c.base)
	var best: Campfire
	var best_distance := Companion.BASE_RADIUS
	for node in _c.get_tree().get_nodes_in_group(Campfire.GROUP):
		var found := node as Campfire
		if found == null or not found.lit or not found.is_inside_tree():
			continue
		var d := found.global_position.distance_to(center)
		if d < best_distance:
			best = found
			best_distance = d
	return best


## Un sitio alrededor de [campfire] (mundo).
func _ring_spot(campfire: Campfire) -> Vector3:
	var at := campfire.global_position
	return at + _any_direction(_c.up_at(at)) * _c.rng.randf_range(FIRE_RING.x, FIRE_RING.y)


## Un sitio de la base para pasear (marco del terreno).
func _roam_spot() -> Vector3:
	var home := _c.living_position()
	var center := _c.to_terrain(home) if home.is_finite() else _c.base
	return center + _any_direction(center.normalized()) * ROAM * sqrt(_c.rng.randf())


## Una dirección cualquiera en el plano del suelo, con [up] hacia arriba.
func _any_direction(up: Vector3) -> Vector3:
	var side := up.cross(Vector3.UP if absf(up.y) < 0.99 else Vector3.RIGHT).normalized()
	return side.rotated(up, _c.rng.randf() * TAU)


## Lo que le pasa por vivir en la base: el hambre, la sed, el frío y el luto.
func tick(delta: float, near: bool) -> void:
	_c.meals.tick(delta, near)
	_c.warmth.tick(delta, near)
	_c.bonds.tick(delta)
