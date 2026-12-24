class_name CompanionFollowing
extends CompanionPart

## Ir con el jugador: suelto (a STOP m de él) o en su hueco de la formación, al paso que haga falta, y por
## donde ha pasado él si algo le corta el paso.

## Siguiendo: se para a STOP m del jugador y echa a andar a más de START; a más de Companion.JOG_FROM m
## trota y a más de RUN_FROM corre, cada vez más deprisa hasta la carrera (SPRINT_FROM m). Por pasos y no
## subiendo poco a poco: cada animación casa con su velocidad (a ritmo 1, Villager.*_CLIP_SPEED).
const STOP := 2.2
const START := 3.5
## En formación (SettlementCompanions.slot_of): echa a andar a más de SLOT_START m de su hueco y se para a
## menos de SLOT_STOP con el jugador quieto. Va al paso del jugador y, si se queda atrás, más deprisa
## (SLOT_GAIN por metro; al menos al trote a más de SLOT_JOG m y corriendo a más de SLOT_RUN, hasta la
## carrera a SLOT_SPRINT). Si en SLOT_GIVE_UP s no se acerca al hueco (cae dentro de una pared) estando a menos de SLOT_NEAR m del
## jugador, se queda donde está hasta que el hueco se mueva SLOT_MOVED m. Se aparta de otro del grupo a
## menos de APART m.
const SLOT_START := 1.2
const SLOT_STOP := 0.5
const SLOT_JOG := 3.0
const SLOT_RUN := 6.0
const SLOT_SPRINT := 12.0
## Fuera de su hueco va al paso del jugador más SLOT_GAIN m/s por cada metro que le falta.
const SLOT_GAIN := 1.2
const SLOT_GIVE_UP := 1.5
const SLOT_NEAR := 7.0
const SLOT_MOVED := 1.5
## Yendo a su hueco a menos de esto (m/s), se queda quieto (ver step).
const SLOT_IDLE := 0.25
const APART := 0.9
## Ir por donde pasó el jugador (known_way): si por ahí no avanza, busca otro camino durante TRAIL_REST s;
## y solo hacia un sitio a menos de TRAIL_NEAR m del jugador (él o su hueco en la formación).
const TRAIL_REST := 8.0
const TRAIL_NEAR := 12.0

## En formación: lo más cerca que ha llegado de su hueco, lo que le queda para darlo por imposible y el
## hueco (marco del terreno) que dejó por imposible.
var _slot_best := INF
var _slot_left := SLOT_GIVE_UP
var _slot_held := Vector3.INF
## Si el camino que lleva es el rastro del jugador, y hasta cuándo no vale (Time.get_ticks_msec).
var on_trail := false
var _trail_rest := 0


## Un paso siguiendo al jugador: [hacia dónde, a qué velocidad]. Con formación (cuña o fila) va a su
## hueco, al paso del jugador y más deprisa si se queda atrás; suelto (o en retirada), hacia el jugador
## como siempre. Se aparta de los otros del grupo.
func step(to_player: Vector3, distance: float, up: Vector3, delta: float) -> Array:
	var party := _c.companions()
	var slot := Vector3.INF
	if party != null and _c.fight.retreat_left <= 0.0:
		# Si el jugador ha trepado (o trepa), al pie de su ruta a subir detrás.
		var climb := _c.climb.approach(party, delta)
		if not climb.is_empty():
			return climb
		slot = party.slot_of(_c)
	var go := _to_slot(slot, distance, up, delta) if slot.is_finite() else _to_player(party, to_player, distance, delta)
	if go[1] > 0.0 and party != null:
		var push := party.apart_from(_c, up)
		if push != Vector3.ZERO:
			return [_c._tangent(go[0] + push * 0.7), go[1]]
	return go


## Suelto: hacia el jugador, en línea recta y, si una pared o una casa se lo impide, por un camino (rodea,
## busca la puerta).
func _to_player(party: SettlementCompanions, to_player: Vector3, distance: float, delta: float) -> Array:
	var stop := STOP + (party.loose_margin(_c) if party != null else 0.0)
	if distance <= stop or (not _c._moving and distance <= stop + (START - STOP)):
		return STILL
	var heading := _c.steer(_player.global_position, stop * 0.8, delta, true)
	if heading == Vector3.ZERO:
		heading = _c._tangent(to_player)
	return [heading, _pace_to_player(distance, stop)]


func _pace_to_player(distance: float, stop: float) -> float:
	if _c.fight.retreat_left > 0.0:
		return remap(clampf(distance, stop, Companion.SPRINT_FROM), stop, Companion.SPRINT_FROM,
			Companion.RUN_SPEED, Companion.SPRINT_SPEED)
	if distance < Companion.JOG_FROM:
		return Companion.WALK_SPEED
	if distance < Companion.RUN_FROM:
		return Companion.JOG_SPEED
	return remap(minf(distance, Companion.SPRINT_FROM), Companion.RUN_FROM, Companion.SPRINT_FROM,
		Companion.RUN_SPEED, Companion.SPRINT_SPEED)


## Al hueco [slot] (mundo) de la formación, estando el jugador a [distance] m.
func _to_slot(slot: Vector3, distance: float, up: Vector3, delta: float) -> Array:
	var slot_local := _c.to_terrain(slot)
	# El hueco que dio por imposible sigue ahí: quieto.
	if _slot_held.is_finite():
		if _slot_held.distance_to(slot_local) < SLOT_MOVED:
			return STILL
		forget_slot()
		_restart_slot()
	var d := (slot - _c.global_position).slide(up).length()
	var body := _player as CharacterBody3D
	var pace := body.get_real_velocity().slide(up).length() if body != null else 0.0
	if d <= SLOT_START and not (_c._moving and (d > SLOT_STOP or pace > 0.3)):
		_restart_slot()
		return STILL
	var heading := _c.steer(slot, SLOT_STOP * 0.8, delta, true)
	var catch_up := Companion.WALK_SPEED
	if d > SLOT_RUN:
		catch_up = remap(minf(d, SLOT_SPRINT), SLOT_RUN, SLOT_SPRINT, Companion.RUN_SPEED, Companion.SPRINT_SPEED)
	elif d > SLOT_JOG:
		catch_up = Companion.JOG_SPEED
	# Al paso del jugador y, fuera del hueco, más deprisa cuanto más lejos.
	var speed := maxf(catch_up, pace + d * SLOT_GAIN) if d > SLOT_STOP else pace
	# Sin camino: la marcha del jugador más lo que le falta para el hueco, no derecho al hueco (a un
	# palmo, rozarlo o pasarse le daba la vuelta de golpe, y al cruzar SLOT_STOP cambiaba de rumbo:
	# temblaba). Lejos manda lo que falta; cerca, la marcha del jugador.
	if _c._path.is_empty() and body != null:
		var want := (body.get_real_velocity() - _c.get_platform_velocity()).slide(up) \
			+ (slot - _c.global_position).slide(up) * SLOT_GAIN
		if want.length() < SLOT_IDLE:
			# Por delante de su hueco lo que el jugador anda: quieto, que el hueco llegue (hacia el
			# hueco sería darse la vuelta, y hacia lo que sale de ahí, un rumbo cualquiera).
			return STILL
		heading = _c._tangent(want)
		speed = maxf(want.length(), catch_up) if d > SLOT_STOP else want.length()
	if d < _slot_best - Companion.PROGRESS:
		_slot_best = d
		_slot_left = SLOT_GIVE_UP
	else:
		_slot_left -= delta
		if _slot_left <= 0.0 and distance < SLOT_NEAR and pace < 0.3:
			_slot_held = slot_local
			return STILL
	return [heading, minf(speed, Companion.SPRINT_SPEED)]


## Vuelve a intentar llegar a su hueco, aunque lo hubiera dado por imposible.
func forget_slot() -> void:
	_slot_held = Vector3.INF


func _restart_slot() -> void:
	_slot_best = INF
	_slot_left = SLOT_GIVE_UP


## Siguiendo al jugador, si algo le corta el paso va primero por donde pasó él (SettlementCompanions.way_behind).
## Si por ahí tampoco avanza (steer vuelve a pedir camino antes de acabarlo), lo deja TRAIL_REST s y busca.
func known_way(dest: Vector3, up: Vector3) -> PackedVector3Array:
	if _c.mode != Companion.Mode.FOLLOW or _c.fight.target != null or _c._swimming or _c.is_kept_aboard():
		return PackedVector3Array()
	var now := Time.get_ticks_msec()
	if on_trail and not _c._path.is_empty():
		_trail_rest = now + int(TRAIL_REST * 1000.0)
	on_trail = false
	var party := _c.companions()
	if now < _trail_rest or party == null or dest.distance_to(_player.global_position) > TRAIL_NEAR:
		return PackedVector3Array()
	var way := party.way_behind(_c.global_position, func(at: Vector3) -> bool: return _walks_straight(at, up))
	on_trail = not way.is_empty()
	return way


## Si su cuerpo pasa derecho de donde está a [at] (mundo), por encima de lo que sube de un escalón.
func _walks_straight(at: Vector3, up: Vector3) -> bool:
	var probe := CapsuleShape3D.new()
	probe.radius = GroundPath.RADIUS
	probe.height = Villager.BODY_HEIGHT - GroundPath.STEP
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = probe
	query.collision_mask = PhysicsLayers.WORLD
	query.exclude = [_c.get_rid()]
	query.transform = Transform3D(Basis(Quaternion(Vector3.UP, up)),
		_c.global_position + up * (GroundPath.STEP + probe.height * 0.5))
	query.motion = at - _c.global_position
	return _c.get_world_3d().direct_space_state.cast_motion(query)[0] >= 1.0
