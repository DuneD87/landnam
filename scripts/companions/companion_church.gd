class_name CompanionChurch
extends CompanionPart

## La campana de la iglesia: acude a ella y espera allí o, si hay sitio en un banco, entra por la puerta y
## se sienta; pasado el rato, vuelve a lo suyo.

## Llamado por la campana: lo que espera allí (s) y lo que se le da de más para llegar (s).
const MUSTER_STAY := 90.0
## Lo que se queda sentado en el banco de la iglesia (s), y a cuánto (m) del asiento deja de andar y se
## sienta (como en una bancada).
const PEW_STAY := 120.0
const PEW_TAKE := 1.2
## A cuánto (m) de delante de la puerta y de justo dentro (los dos últimos puntos de ChurchSeat.route_from)
## los da por pasados: por un hueco de una celda, desviado más de esto da en la jamba.
const DOOR_TAKE := 0.35
## Atascado (s) de camino a la iglesia (sin avanzar, ni por un camino de GroundPath): aparece delante de la puerta.
const PEW_STUCK := 10.0
## Lo que tiene de más para llegar a su sitio en la iglesia (s): la vuelta hasta la puerta.
const PEW_SPARE := 60.0
const MUSTER_SPARE := 30.0

## Llamado por la campana (TowerBell, call_to): adónde acude (marco del terreno, o INF), hacia dónde mira
## al llegar (la campana, marco del terreno), lo que le queda (s) y si ya ha llegado.
var goal := Vector3.INF
var _look := Vector3.INF
var left := 0.0
var arrived := false
## El sitio en el banco de la iglesia que le ha tocado al acudir a la campana (null: espera fuera), y
## por dónde rodea la iglesia hasta su puerta (en el marco del terreno).
var pew: ChurchSeat
var _route: Array[Vector3] = []


## Le llama la campana [bell] (mundo): deja lo que hace (despierta si duerme) y va a [at] (mundo), al
## trote o corriendo si está lejos; allí espera MUSTER_STAY s mirando a la campana y vuelve a lo suyo.
## Con [place] (un sitio en un banco de la iglesia), entra y se sienta en él PEW_STAY s; si el sitio se
## va, a [at]. Fuera de la vista del jugador llega cuando habría llegado. Solo los colonos (viviendo
## en la base).
func call_to(at: Vector3, bell: Vector3, place: ChurchSeat = null) -> bool:
	if _c.mode != Companion.Mode.SETTLE or not _c.can_obey() or not at.is_finite():
		return false
	_c.seating.stand_up()
	drop()
	if place != null and place.is_free_for(_c):
		pew = place
		pew.occupant = _c
		pew.seated = false
		_plan_route()
	_c.sleep.wake()
	_c.life.homing = false
	_c.life.meal_left = 0.0
	_c.life.drop_chore()
	goal = _c.to_terrain(at)
	_look = _c.to_terrain(bell)
	left = _c.global_position.distance_to(at) / Companion.JOG_SPEED + MUSTER_SPARE
	if pew != null:
		left = _c.global_position.distance_to(pew.global_position) / Companion.JOG_SPEED * 1.5 + PEW_SPARE
	arrived = false
	_c.life.travel = 0.0
	# El atasco de lo que hacía no cuenta para el camino a la iglesia (PEW_STUCK).
	_c._stuck = 0.0
	return true


## Por dónde rodea la iglesia hasta su puerta.
func _plan_route() -> void:
	for p in pew.route_from(_c.global_position):
		_route.append(_c.to_terrain(p))


## Si acude o espera a la llamada de la campana (también sentado en la iglesia).
func is_called() -> bool:
	return goal.is_finite()


## El sitio del banco de la iglesia en el que va a sentarse o está sentado, o null.
func seat() -> ChurchSeat:
	return pew if pew != null and is_instance_valid(pew) and pew.is_inside_tree() else null


## Se levanta del banco de la iglesia (o deja de ir a él) y lo suelta.
func release() -> void:
	if _c.seating.on_bench and _c.seating.bench is ChurchSeat:
		_c.seating.stand_up()
	drop()


## Suelta el sitio del banco que tenía apartado (si se sentó en él, ya se ha levantado).
func drop() -> void:
	if pew != null and is_instance_valid(pew) and pew.occupant == _c and not (_c.seating.on_bench and _c.seating.bench == pew):
		pew.occupant = null
		pew.seated = false
	pew = null
	_route.clear()


## Se acabó el rato en la iglesia: se levanta del banco y vuelve a lo suyo.
func leave() -> void:
	_c.seating.stand_up()
	_give_up()


## Deja de acudir a la campana.
func _give_up() -> void:
	goal = Vector3.INF
	drop()
	_c.life.rest(CompanionLife.Chore.STAND, 1.0)


## Si el sitio de la iglesia ha desaparecido, espera fuera.
func _check_pew() -> void:
	if pew != null and seat() == null:
		pew = null


func _wait_here() -> void:
	arrived = true
	left = MUSTER_STAY


func _name() -> String:
	return String(_c.resident.get("name", ""))


## Se sienta en su sitio del banco: lo toma como una bancada (la anda los últimos pasos,
## CompanionSeating.board_step) o, con [now], de golpe (fuera de la vista).
func _take(now: bool) -> void:
	_c.seating.head_for(pew)
	arrived = true
	left = PEW_STAY
	if now:
		_c.global_position = pew.global_transform * RowingBench.STAND
		_c.reset_physics_interpolation()
		_c.seating.sit(false)


## Un paso acudiendo a la campana: [hacia dónde, a qué velocidad], o [] si ya no (se acabó la espera).
func step(delta: float) -> Array:
	left -= delta
	if left <= 0.0:
		if seat() != null:
			print("[Companion] %s no llega a su banco de la iglesia (a %.1f m, %s, le quedan %d esquinas): vuelve a lo suyo" % [
				_name(), _c.global_position.distance_to(pew.global_position),
				"dentro" if pew.in_church(_c.global_position) else "fuera", _route.size()])
		_give_up()
		return []
	_check_pew()
	if pew != null:
		return _step_to_pew(delta)
	var spot := _c.to_world(goal)
	var far := _c.flat_to(spot)
	if not arrived and far > Companion.GOTO_REACH:
		return _head(spot, Companion.GOTO_REACH * 0.8, _pace(far), delta)
	if not arrived:
		_wait_here()
	_c._face(_c.to_world(_look) - _c.global_position, delta)
	return STILL


## Corriendo si queda lejos; si no, al trote.
func _pace(far: float) -> float:
	return Companion.RUN_SPEED if far > CompanionLife.HOME_NEAR else Companion.JOG_SPEED


func _head(spot: Vector3, reach: float, pace: float, delta: float) -> Array:
	_c.life.chore = CompanionLife.Chore.STAND
	return [_c.steer(spot, reach, delta), pace]


## Con sitio en la iglesia: entra por la puerta hasta el pasillo de su fila (el camino la abre) y, ya
## dentro, va de lado a su sitio y se sienta.
func _step_to_pew(delta: float) -> Array:
	var pace := _pace(pew.global_position.distance_to(_c.global_position))
	var outside := _step_route(pace, delta)
	if not outside.is_empty():
		return outside
	# Fuera sin ruta (lo han sacado, se salió): otra vez por la puerta, desde donde esté.
	if not pew.in_church(_c.global_position):
		_plan_route()
		if not _route.is_empty():
			return _head(_c.to_world(_route[0]), PEW_TAKE * 0.8, pace, delta)
	var aisle := pew.aisle_point()
	var near := _c.flat_to(aisle)
	if near > PEW_TAKE or not pew.in_church(_c.global_position):
		return _head(aisle, PEW_TAKE * 0.6, _pace(near), delta)
	_take(false)
	return STILL


## Primero rodea la iglesia hasta delante de la puerta y entra por el centro del hueco, al paso,
## abriéndola. [] si ya ha pasado todos los puntos (o ya está dentro).
func _step_route(pace: float, delta: float) -> Array:
	while not _route.is_empty():
		# Dentro (ya en el umbral cuenta): solo le queda el punto de justo dentro de la puerta. Si se le
		# borraba todo en el umbral, el camino al pasillo lo sacaba otra vez y lo llevaba por fuera.
		if pew.in_church(_c.global_position) and _route.size() > 1:
			_route = _route.slice(_route.size() - 1)
		if _c._stuck > PEW_STUCK and _route.size() >= 2:
			_jump_to_door()
		var corner := _c.to_world(_route[0])
		var at_door := _route.size() <= 2
		var take := DOOR_TAKE if at_door else PEW_TAKE
		var far := _c.flat_to(corner)
		if far > take:
			_c.doors.open(corner)
			if at_door:
				pace = Companion.WALK_SPEED if far < 3.0 else Companion.JOG_SPEED
			return _head(corner, take * 0.8, pace, delta)
		_route.remove_at(0)
	return []


## Lleva rato atascado y ni por un camino sale (una casa en alto, un corte de la explanada): aparece
## delante de la puerta y entra desde ahí.
func _jump_to_door() -> void:
	print("[Companion] %s, atascado de camino a la iglesia, aparece delante de la puerta" % _name())
	_route = _route.slice(_route.size() - 2)
	_c.global_position = _c.to_world(_route[0]) + _c.up_direction * 0.1
	_c.velocity = Vector3.ZERO
	_c._stuck = 0.0
	_c._path = PackedVector3Array()
	_c._path_dest = Vector3.INF
	_c.reset_physics_interpolation()


## Fuera de la vista: «anda» hacia la campana y aparece allí (o sentado en su sitio de la iglesia)
## cuando habría llegado; luego espera.
func away(delta: float) -> void:
	# Iba los últimos pasos hasta su sitio en el banco: se sienta ya.
	var seating := _c.seating
	if seating.on_bench and seating.bench is ChurchSeat and seating.bench == pew and not seating.seated:
		seating.sit(false)
		return
	left -= delta
	if left <= 0.0:
		if seat() != null:
			print("[Companion] %s (lejos) no llega a su banco de la iglesia" % _name())
		goal = Vector3.INF
		drop()
		return
	if arrived:
		return
	_check_pew()
	var spot := pew.global_position if pew != null else _c.to_world(goal)
	_c.life.travel += delta
	if _c.life.travel * Companion.JOG_SPEED < _c.global_position.distance_to(spot):
		return
	_c.life.travel = 0.0
	if pew != null:
		_take(true)
		return
	_wait_here()
	_c.appear_at(spot)
