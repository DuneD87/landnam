class_name CompanionBody
extends CharacterBody3D
## El cuerpo de quien va con el jugador, lo que comparten el compañero (Companion) y la mascota
## (AnimalCompanion): andar sobre el planeta (la vertical, hacia fuera desde el centro del terreno), buscar
## camino (steer), no caerse por un borde, desatascarse, aparecer detrás del jugador, nadar, ir a bordo de
## un barco y hacia dónde mira.
##
## Las medidas que dependen del cuerpo son variables (las de "Medidas", abajo) que cada uno pone a las
## suyas al crearse; lo que cada uno hace a su manera, funciones que cambia (las de "Lo de cada uno", al
## final: _steer_path, _swim_changed, _jump_speed...).

## En el suelo empuja hacia él a STICK m/s: sin eso, contra una pared de una construcción deja el suelo
## un tick sí y otro no.
const STICK := 0.5
## Atascado: avanzando a menos de STUCK_RATIO de lo que quiere, salta cada JUMP_EVERY s si lo que tiene
## delante es bajo (_wall_ahead); contra una pared no salta: busca camino (steer). Si sigue así
## STUCK_TELEPORT s a más de STUCK_FAR m del jugador, aparece detrás de él (_may_jump_to_player).
const STUCK_RATIO := 0.35
const JUMP_EVERY := 0.8
const STUCK_TELEPORT := 4.0
const STUCK_FAR := 8.0
## Bordes (_ledge_ahead): no pisa donde el suelo queda a más de LEDGE_DROP m por debajo de sus pies (un
## precipicio, la boca de una cueva) andando en línea recta; siguiendo un camino de GroundPath, que ya se
## ha mirado, hasta GroundPath.DROP (bajar de un tejado). Si se para en un borde, busca camino (steer).
## Siguiendo al jugador no frena: si el jugador baja, baja detrás (o aparece a su lado).
const LEDGE_DROP := 1.6
## Sin suelo a menos de PROBE_DEPTH m por debajo (aún no ha llegado la colisión) no cae; se mira cada
## PROBE_INTERVAL s.
const PROBE_DEPTH := 60.0
const PROBE_INTERVAL := 0.25
## A bordo (_kept): no se baja del barco por su cuenta (ni siguiendo al jugador, ni apareciendo a su lado);
## solo si una orden del jugador lo manda fuera (_let_off). No pisa donde no haya cubierta de ese barco
## entre _deck_up m por encima de los pies y DECK_DROP m por debajo (_off_deck).
const DECK_DROP := 2.5
## Caminos (steer): si en REPATH s no se acerca al menos PROGRESS m a donde va (o al siguiente punto del
## camino), busca un camino (GroundPath), como mucho PATH_TRIES veces por destino. Gastados los
## intentos, vuelve a probar a los PATH_RETRY s si sigue sin acercarse.
const REPATH := 1.5
const PROGRESS := 0.3
const PATH_TRIES := 3
const PATH_RETRY := 8.0
## Andando en línea recta, cada LOOK_EVERY s mira WALL_LOOK m por delante (_wall_look_heights): si hay
## una pared, una ventana o una puerta cerrada busca camino ya, sin pegarse a ella REPATH s.
const WALL_LOOK := 1.5
const LOOK_EVERY := 0.25
## Tras algo que se mueve (el jugador, una fiera; steer con moving): no se acerca aunque ande bien, así
## que busca camino cuando lleva CHASE_STUCK s sin avanzar lo que quiere o ve una pared delante, y no más
## de una vez cada REPATH s.
const CHASE_STUCK := 0.5
## Quieto no se queda mirando al jugador: solo al echar a andar tras él (mira adonde va), hablando con él
## (Companion) y, a menos de _glance_range m, durante HEED s al darle una orden (_heed, _glance).
const HEED := 2.0

# --- Medidas (cada uno pone las suyas al crearse) ---------------------------------------------------
## Lo que acelera en el plano (m/s²) y lo que gira (rad/s).
var _accel := 12.0
var _turn_rate := 6.0
## Lo que llega su cuerpo por delante de su centro (m): el radio de la cápsula de pie, medio largo si va
## tumbada.
var _body_reach := 0.3
## Bordes: mira hasta _body_reach + _ledge_margin m más lo que tarda en frenar (_accel), en
## _ledge_samples puntos (partes de ese largo), desde _ledge_up m por encima de los pies.
var _ledge_margin := 0.35
var _ledge_up := 1.0
var _ledge_samples: Array[float] = [0.4, 0.7, 1.0]
## Pared (no un escalón): algo a _wall_height m del suelo a _wall_reach m por delante de su cuerpo.
var _wall_height := 1.3
var _wall_reach := 0.6
## A qué alturas sobre los pies mira si tiene una pared delante (steer): una ventana deja libre una.
var _wall_look_heights: Array[float] = [0.4, 1.5]
## Llega a cada punto de un camino a menos de esto (m).
var _waypoint := 0.6
## A bordo: mira la cubierta a _body_reach + _deck_margin m más lo que tarda en frenar y _deck_second m
## más allá (tras la borda está el agua), desde _deck_up m por encima de los pies.
var _deck_margin := 0.35
var _deck_second := 0.5
var _deck_up := 1.2
## Dónde aparece junto al jugador: a _behind m de él, por detrás, o girando estos grados si ahí no cabe;
## que se vea desde _teleport_chest m sobre los pies del jugador.
var _behind := 2.5
var _teleport_angles: Array[float] = [0.0, 45.0, -45.0, 90.0, -90.0, 135.0, -135.0, 180.0]
var _teleport_chest := 1.2
## Nadar: se pone a nadar con los pies a más de _swim_depth m bajo la superficie y deja de nadar cuando
## hace pie (el fondo a menos de _swim_leave m bajo la superficie) o sale del agua más de _swim_exit m.
## Flota con los pies a _swim_float_move m bajo la superficie nadando y a _swim_float_idle quieto (un muelle
## de fuerza _swim_spring sobre la velocidad vertical); nada como mucho a _swim_top m/s y para salir a una
## orilla alta da un impulso de _swim_jump de su salto.
var _swim_depth := 1.45
var _swim_leave := 1.25
var _swim_exit := 0.3
var _swim_float_move := 0.8
var _swim_float_idle := 1.4
var _swim_spring := 2.0
var _swim_top := INF
var _swim_jump := 0.8
## Tras una orden mira al jugador si está a menos de esto (m).
var _glance_range := 6.0

# --- Estado ---------------------------------------------------------------------------------------
## La del planeta (PlanetLoader.gravity_strength).
var gravity := 9.8
var _terrain: Node3D
var _player: Node3D
## Hacia dónde mira (tangente, mundo) y si anda este paso.
var _forward := Vector3.FORWARD
var _moving := false
## Adónde va (marco del terreno), o INF.
var _goto := Vector3.INF
## Atascado: lo que lleva (s), lo que falta para volver a saltar y si salta este paso.
var _stuck := 0.0
var _jump_left := 0.0
var _jump := false
## Si tiene suelo debajo (sin él no cae) y lo que falta para volver a mirarlo.
var _ground := true
var _probe_left := 0.0
## Lo que lleva en el aire (s) y lo más deprisa que ha caído en él (m/s): al tocar el suelo, _land.
var _air := 0.0
var _fall_speed := 0.0
## Nadando; la superficie del agua aquí (radio desde el centro del planeta) y ese centro; y el
## floor_snap_length que tenía en tierra.
var _swimming := false
var _water_r := 0.0
var _water_center := Vector3.ZERO
var _walk_snap := 0.4
## El barco en cuya cubierta está y del que no se baja solo (DECK_DROP), o null; y aquel del que una orden
## le ha dejado bajar (no lo vuelve a retener hasta que se baje y suba otra vez).
var _kept: DynamicGridBody
var _released: DynamicGridBody
## El camino de ahora (puntos, marco del terreno), por cuál va, a dónde (marco del terreno), lo más cerca
## que ha llegado del punto al que va, lo que le queda para buscar otro y los intentos.
var _path := PackedVector3Array()
var _path_index := 0
var _path_dest := Vector3.INF
var _path_target := 0
var _path_failed := false
## Reparte las búsquedas entre pasos si varios colonos, o varios del grupo, las piden a la vez: una por paso.
static var _search_frame := -1
var _steer_best := INF
var _steer_left := REPATH
var _path_tries := 0
var _look_left := 0.0
## Lo que falta para poder buscar otro camino tras algo que se mueve (s).
var _search_cool := 0.0
## Lo que se deja caer este paso (_ledge_ahead): LEDGE_DROP, o GroundPath.DROP si steer va por un camino.
var _ledge_drop := LEDGE_DROP
## Hasta cuándo mira al jugador tras una orden (Time.get_ticks_msec).
var _heed_until := 0


## Hacia dónde mira (tangente, mundo).
func facing() -> Vector3:
	return _forward


## Si va nadando.
func is_swimming() -> bool:
	return _swimming


## Si va de camino a un sitio.
func is_going() -> bool:
	return _goto.is_finite()


# --- Mirar ----------------------------------------------------------------------------------------

## [v] sobre el plano tangente aquí, unitario, o cero.
func _tangent(v: Vector3) -> Vector3:
	var up := (global_position - _terrain.global_position).normalized() if _terrain != null else Vector3.UP
	var t := v - up * v.dot(up)
	return t.normalized() if t.length_squared() > 1e-8 else Vector3.ZERO


## Gira hacia [direction], como mucho _turn_rate rad/s.
func _face(direction: Vector3, delta: float) -> void:
	var want := _tangent(direction)
	if want == Vector3.ZERO:
		return
	var up := up_direction
	var angle := _forward.signed_angle_to(want, up)
	var turn := _turn_rate * delta
	_forward = _tangent(_forward.rotated(up, clampf(angle, -turn, turn)))


func _pose(up: Vector3) -> void:
	var forward := _tangent(_forward)
	if forward == Vector3.ZERO:
		forward = _tangent(Vector3.FORWARD if absf(up.z) < 0.9 else Vector3.RIGHT)
	_forward = forward
	global_basis = Basis(up.cross(forward), up, forward)


## Le han dado una orden: mira al jugador HEED s (_glance).
func _heed() -> void:
	_heed_until = Time.get_ticks_msec() + int(HEED * 1000.0)


## Quieto: recién mandado, un vistazo al jugador si está a menos de _glance_range m; si no, sigue mirando
## adonde iba.
func _glance(to_player: Vector3, distance: float, delta: float) -> void:
	if Time.get_ticks_msec() < _heed_until and distance < _glance_range:
		_face(to_player, delta)


# --- Moverse --------------------------------------------------------------------------------------

## La velocidad de este paso: en el plano, hacia [heading] a [speed]; en vertical, la gravedad (si hay
## suelo debajo: si no, espera a que llegue su colisión).
func _move(heading: Vector3, speed: float, up: Vector3, delta: float) -> void:
	var vertical := up * velocity.dot(up)
	var flat := velocity - vertical
	if _swimming:
		# Nadando: como mucho a _swim_top, y flota con la cabeza fuera (los pies a _swim_float_move o
		# _swim_float_idle m bajo la superficie: un muelle sobre la velocidad vertical); para salir a una
		# orilla alta, un impulso (_unstick).
		flat = flat.move_toward(heading * minf(speed, _swim_top), _accel * 0.5 * delta)
		var depth := _water_r - global_position.distance_to(_water_center)
		var float_at := _swim_float_move if speed > 0.0 and heading != Vector3.ZERO else _swim_float_idle
		var rise := clampf((depth - float_at) * _swim_spring, -2.0, 2.0)
		if _jump:
			rise = _jump_speed() * _swim_jump
		vertical = up * move_toward(velocity.dot(up), rise, 12.0 * delta)
		_jump = false
		_ground = true
		_air = 0.0
		velocity = flat + vertical
		move_and_slide()
		return
	# En un arranque (_burst: esquivar, el salto del mordisco) va a su velocidad desde el primer instante.
	flat = heading * speed if _burst() else flat.move_toward(heading * speed, _accel * delta)
	var on_floor := is_on_floor()
	if on_floor:
		if _air > 0.0:
			_land()
		_air = 0.0
	if _jump and on_floor:
		vertical = up * _jump_speed()
	elif on_floor:
		vertical = -up * STICK
		_ground = true
	else:
		_air += delta
		_fall_speed = maxf(_fall_speed, -velocity.dot(up))
		_probe_left -= delta
		if _probe_left <= 0.0:
			_probe_left = PROBE_INTERVAL
			_ground = _ground_below(up)
		if _ground:
			vertical -= up * gravity * delta
		else:
			vertical = Vector3.ZERO
			flat = Vector3.ZERO
	_jump = false
	velocity = flat + vertical
	move_and_slide()


## Si avanza mucho menos de lo que quiere: salta (un escalón, un bloque) y, si no sale de ahí y está
## lejos, aparece detrás del jugador.
func _unstick(heading: Vector3, speed: float, distance: float, delta: float) -> void:
	if get_real_velocity().dot(heading) >= speed * STUCK_RATIO:
		_stuck = maxf(_stuck - delta * 2.0, 0.0)
		return
	_stuck += delta
	_jump_left -= delta
	if _swimming and _jump_left <= 0.0 and _stuck > 0.5:
		# Contra la orilla: un impulso para salir del agua.
		_jump_left = JUMP_EVERY * 2.0
		_jump = true
	elif is_on_floor() and _jump_left <= 0.0 and _stuck > 0.25:
		_jump_left = JUMP_EVERY
		if _wall_ahead(heading):
			_steer_left = minf(_steer_left, 0.0)
		else:
			_jump = true
	# Aparece junto al jugador si ni por un camino sale de ahí (o lleva mucho atascado).
	if _may_jump_to_player() and _stuck > STUCK_TELEPORT and distance > STUCK_FAR \
			and (_path_tries >= PATH_TRIES or _stuck > STUCK_TELEPORT * 2.0) and _teleport():
		_stuck = 0.0


## Si andando hacia [heading] pisaría donde el suelo queda a más de [drop] m por debajo de sus pies (o
## no lo hay): mira hasta donde le da para frenar (_accel), en _ledge_samples puntos. En el aire no mira.
func _ledge_ahead(heading: Vector3, drop: float) -> bool:
	if heading == Vector3.ZERO or not is_on_floor() or _swimming:
		return false
	var up := up_direction
	var pace := velocity.slide(up).length()
	var look := _body_reach + _ledge_margin + pace * pace / (2.0 * _accel)
	var space := get_world_3d().direct_space_state
	for k in _ledge_samples:
		var at := global_position + heading * look * k
		var query := PhysicsRayQueryParameters3D.create(at + up * _ledge_up, at - up * drop,
			PhysicsLayers.WORLD, [get_rid()])
		if space.intersect_ray(query).is_empty():
			return true
	return false


## Se ha parado en un borde: el camino en línea recta (o el que llevaba) no vale; que steer busque otro.
func _blocked_by_ledge() -> void:
	_stuck = 0.0
	if not _path.is_empty():
		_path = PackedVector3Array()
		_path_index = 0
	_steer_left = minf(_steer_left, 0.0)


## Si delante (hacia [heading]) hay algo a _wall_height m del suelo: una pared, no un escalón.
func _wall_ahead(heading: Vector3) -> bool:
	var from := global_position + up_direction * _wall_height
	var query := PhysicsRayQueryParameters3D.create(from, from + heading * (_body_reach + _wall_reach),
		PhysicsLayers.WORLD, [get_rid()])
	return not get_world_3d().direct_space_state.intersect_ray(query).is_empty()


## Aparece a _behind m del jugador, por detrás de hacia donde va (o del lado por el que viene él), en
## un sitio a la vista del jugador y con suelo, mirándolo. Falso si no hay ninguno.
func _teleport() -> bool:
	# A bordo, sin el jugador, no se va del barco; con él, aparece en su cubierta.
	if is_held_aboard():
		return false
	var space := get_world_3d().direct_space_state
	var up := (_player.global_position - _terrain.global_position).normalized()
	var chest := _player.global_position + up * _teleport_chest
	var body := _player as CharacterBody3D
	var back := _tangent(-body.velocity) if body != null else Vector3.ZERO
	if back == Vector3.ZERO:
		back = _tangent(global_position - _player.global_position)
	if back == Vector3.ZERO:
		back = _tangent(Vector3.FORWARD)
	# Cada uno prueba primero un ángulo distinto (_teleport_first): no aparecen todos en el mismo sitio.
	var first := _teleport_first()
	var count := _teleport_angles.size()
	for i in count:
		var angle := _teleport_angles[(i + first) % count]
		var spot := chest + back.rotated(up, deg_to_rad(angle)) * _behind
		var clear := PhysicsRayQueryParameters3D.create(chest, spot, PhysicsLayers.WORLD)
		if not space.intersect_ray(clear).is_empty():
			continue
		var down := PhysicsRayQueryParameters3D.create(spot, spot - up * 4.0, PhysicsLayers.WORLD)
		var hit := space.intersect_ray(down)
		if hit.is_empty() or (_kept != null and hit.collider != _kept):
			continue
		var feet := hit.position as Vector3 + up * 0.05
		var look := _tangent(_player.global_position - feet)
		# Pegado a una borda, un mástil o una pared, la cápsula quedaría metida dentro (_fits_at).
		if not _fits_at(feet, up, look):
			continue
		global_position = feet
		velocity = Vector3.ZERO
		_forward = look
		_ground = true
		_path = PackedVector3Array()
		_path_dest = Vector3.INF
		reset_physics_interpolation()
		_pose(up)
		_after_teleport(up)
		return true
	return false


## Si debajo, a menos de PROBE_DEPTH m, hay suelo (o mar abierto).
func _ground_below(up: Vector3) -> bool:
	var from := global_position + up * 0.4
	var query := PhysicsRayQueryParameters3D.create(from, from - up * PROBE_DEPTH, PhysicsLayers.WORLD)
	query.exclude = [get_rid()]
	if not get_world_3d().direct_space_state.intersect_ray(query).is_empty():
		return true
	return _sea_below()


## Si debajo tiene mar abierto: el agua lo recoge aunque el fondo quede a más de PROBE_DEPTH m (o aún no
## tenga colisión). Sin esto, el que caía de un barco en alta mar se quedaba parado en el aire.
func _sea_below() -> bool:
	var loader: Node3D = _player.get("planet") if _player != null else null
	var core: Variant = loader.get("planet") if loader != null else null
	if core == null or not core.has_water:
		return false
	var center := loader.global_position
	var sea: float = core.radius - core.water_radius
	var offset := global_position - center
	var r := offset.length()
	if r <= sea:
		return false
	# El terreno (sin cuevas) en el punto del nivel del mar que tiene debajo: si queda por encima, es mar.
	return core.get_ground_sdf(center + offset / r * sea) > 0.0


# --- Caminos --------------------------------------------------------------------------------------

## Tanto el recorrido largo como el local toleran pequeños cambios de rumbo de la presa.
func _steer_slack(dest: Vector3, moving: bool) -> float:
	return maxf(2.0, global_position.distance_to(dest) * 0.3) if moving else 1.0


## El destino puede ser un objeto, una posición de trabajo sin objeto (zona, orilla...)
## o un desplazamiento corriente. Cambiar de uno a otro invalida el camino anterior.
static func _steer_key(target: Node3D, work_trip: bool) -> int:
	return target.get_instance_id() if target != null else (-1 if work_trip else 0)


## Hacia dónde andar para llegar a menos de [reach] m (en el plano) de [dest] (mundo): en línea recta y,
## si así no se acerca, por un camino (GroundPath). Con [moving], [dest] se mueve (el jugador, una fiera):
## no se mide si se acerca (yendo detrás no se acerca aunque ande bien) sino si anda lo que quiere
## (_stuck, de _unstick) o tiene una pared delante; y si se mueve, sigue con el camino que llevaba (lo saca
## de detrás de la pared) y luego va derecho. Nadando, siempre derecho.
func steer(dest: Vector3, reach: float, delta: float, moving := false,
		target: Node3D = null, work_trip := false) -> Vector3:
	var to_local := _terrain.global_transform.affine_inverse()
	var from_local := _terrain.global_transform
	var dest_local := to_local * dest
	var slack := _steer_slack(dest, moving)
	var target_id := _steer_key(target, work_trip)
	var working := target_id != 0
	if _path_target != target_id or not _path_dest.is_finite() or _path_dest.distance_to(dest_local) > slack:
		_path_failed = false
		_look_left = 0.0
		if not moving or not _path_dest.is_finite() or _path_target != target_id:
			_path = PackedVector3Array()
		_path_target = target_id
		_path_dest = dest_local
		_path_tries = 0
		_steer_best = INF
		_steer_left = REPATH
	if _swimming:
		_path = PackedVector3Array()
		return _tangent(dest - global_position)
	var up := up_direction
	# El punto al que va: el siguiente del camino o, sin camino, el destino.
	var aim := dest
	# Al doblar esquinas, 60 cm de holgura bastan para cortar la esquina y engancharse.
	var tolerance := minf(_waypoint, 0.16) if working else _waypoint
	while _path_index < _path.size():
		var point := from_local * _path[_path_index]
		if (point - global_position).slide(up).length() > tolerance:
			aim = point
			break
		_path_index += 1
		_steer_best = INF
		_steer_left = REPATH
	if _path_index >= _path.size():
		if not _path.is_empty() and working:
			_path_tries = 0
			_look_left = 0.0
		_path = PackedVector3Array()
		_path_index = 0
	var distance := (aim - global_position).slide(up).length()
	_search_cool -= delta
	if moving and _path.is_empty():
		# Tras algo que se mueve: busca si no anda lo que quiere o ve una pared, y no muy seguido.
		_steer_best = INF
		var blocked := _stuck > CHASE_STUCK
		if not blocked:
			_look_left -= delta
			if _look_left <= 0.0:
				_look_left = LOOK_EVERY
				blocked = _blocked_ahead(aim, distance, up)
		_steer_left = 0.0 if blocked and _search_cool <= 0.0 else REPATH
	elif distance < _steer_best - PROGRESS:
		_steer_best = distance
		_steer_left = REPATH
	else:
		_steer_left -= delta
		if _steer_left <= -PATH_RETRY:
			_path_tries = 0
	# Con una pared o una ventana delante no espera a atascarse contra ella (solo la primera búsqueda:
	# las demás quedan para cuando de verdad no avance).
	if not moving and _path.is_empty() and _path_tries == 0 and _steer_left > 0.0:
		_look_left -= delta
		if _look_left <= 0.0:
			_look_left = LOOK_EVERY
			if (target != null and distance <= reach) or _blocked_ahead(aim, distance, up):
				_steer_left = 0.0
	if _steer_left <= 0.0 and _path_tries < PATH_TRIES:
		var known := _known_way(dest, up) if not working else PackedVector3Array()
		if not known.is_empty():
			_steer_left = REPATH * 2.0
			_steer_best = INF
			_search_cool = REPATH
			_path = known
			_path_index = 0
		elif (working or _takes_turns()) and Engine.get_physics_frames() == _search_frame:
			# Otro ya busca en este paso: le toca en el siguiente. Un colono espera quieto; quien va detrás
			# del jugador sigue como iba.
			if working:
				return Vector3.ZERO
			_look_left = 0.0
		else:
			if working or _takes_turns():
				_search_frame = Engine.get_physics_frames()
			_path_tries += 1
			_steer_left = REPATH * 2.0
			_steer_best = INF
			_search_cool = REPATH
			var found := GroundPath.find(self, global_position, dest, up, reach, target, work_trip)
			_path = PackedVector3Array()
			for point in found:
				_path.append(to_local * point)
			_path_index = 1 if _path.size() > 1 else 0
			_path_failed = working and found.is_empty()
	if _path_failed and working:
		return Vector3.ZERO
	if not _path.is_empty():
		aim = from_local * _path[_path_index]
		_steer_path(aim)
		_ledge_drop = GroundPath.DROP + 0.2
	return _tangent(aim - global_position)


## Si en línea recta hacia [aim] (a [distance] m) tiene algo delante (no el suelo), a alguna de las
## _wall_look_heights: una ventana deja libre una de ellas (el hueco), una puerta abierta todas.
func _blocked_ahead(aim: Vector3, distance: float, up: Vector3) -> bool:
	var ahead := (aim - global_position).slide(up)
	if ahead.length_squared() < 0.01:
		return false
	var reach := ahead.normalized() * minf(distance, WALL_LOOK)
	var space := get_world_3d().direct_space_state
	for height in _wall_look_heights:
		var from := global_position + up * height
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(from, from + reach,
			PhysicsLayers.WORLD, [get_rid()]))
		# Una ladera que sube también da en el rayo; esa se sube andando (su normal mira hacia arriba).
		if not hit.is_empty() and absf((hit.normal as Vector3).dot(up)) < 0.5:
			return true
	return false


# --- Agua -----------------------------------------------------------------------------------------

## Si está en el agua hasta nadar (como el jugador: el mar y los lagos, a la altura del mar con las olas
## que tiene aquí; los ríos, a la suya, RiverField.surface_at; no en un compartimento seco de un barco).
## Nadando, hasta que hace pie.
func _update_swim() -> void:
	var loader: Node3D = _player.get("planet")
	var core: Variant = loader.get("planet") if loader != null else null
	if core == null or not core.has_water:
		_set_swimming(false)
		return
	var center := loader.global_position
	var sea: float = core.radius - core.water_radius
	var r := global_position.distance_to(center)
	var water := _player.get("water") as PlayerWater
	var sampler := water.sampler if water != null else null
	var reach := sea + (sampler.max_wave_height() if sampler != null else 0.0)
	var surface := RiverField.surface_at(core.get_river_network(), global_position - center)
	# En una cueva bajo tierra firme el mar no llega (Planet.is_sea_blocked).
	if r <= reach and not core.is_sea_blocked(global_position):
		var waves := 0.0
		if sampler != null:
			waves = sampler.get_height_at(global_position, water.time,
				loader.get("global_pos"))
		surface = maxf(surface, sea + waves)
	if surface <= 0.0:
		_set_swimming(false)
		return
	_water_r = surface
	_water_center = center
	var depth := surface - r
	var swim := depth >= _swim_depth
	if _swimming and not swim:
		# Flotando lleva los pies más arriba que _swim_depth: sigue nadando mientras no haga pie (el fondo
		# a menos de _swim_leave m bajo la superficie) y no haya salido del agua.
		var down := (global_position - center) / r
		var bottom := center + down * (surface - _swim_leave)
		var query := PhysicsRayQueryParameters3D.create(global_position + down * 0.2, bottom,
			PhysicsLayers.WORLD, [get_rid()])
		swim = depth > -_swim_exit and get_world_3d().direct_space_state.intersect_ray(query).is_empty()
	_set_swimming(swim and not GridManager.is_point_in_dry_interior(global_position))


func _set_swimming(on: bool) -> void:
	if on == _swimming:
		return
	_swimming = on
	if on:
		_walk_snap = floor_snap_length
		floor_snap_length = 0.0
	else:
		floor_snap_length = _walk_snap
	_swim_changed(on)


# --- A bordo --------------------------------------------------------------------------------------

## Si está a bordo de un barco del que no se baja solo (_kept, que sigue en el mundo).
func is_kept_aboard() -> bool:
	if _kept != null and (not is_instance_valid(_kept) or _kept.is_fading()):
		_kept = null
	return _kept != null


## Si va de pie en un barco que se sigue simulando (no congelado de lejos, set_far_frozen).
func _riding() -> bool:
	return is_kept_aboard() and not _kept.far_frozen


## Lejos del jugador (sin colisión de terreno) pero a bordo de un barco que se mueve: quieto en cubierta,
## pero con física, para que el barco lo lleve. Congelado, el casco se le iba de debajo (y quedaba
## colgado en el aire) o, al cabecear, chocaba contra él como contra un poste que no cede y salía despedido.
func _ride(up: Vector3, delta: float) -> void:
	_moving = false
	_move(Vector3.ZERO, 0.0, up, delta)
	_watch_deck(up)
	_pose(up)
	_animate(delta)


## Si está a bordo y el jugador no: la orden de seguir le hace bajar.
func is_held_aboard() -> bool:
	return is_kept_aboard() and _player != null and is_instance_valid(_player) \
		and not _kept.contains_point(_player.global_position, 0.5)


## Una orden del jugador lo lleva a [to] (mundo): si cae fuera del barco en que está (o sin [to]), le deja
## bajar de él.
func _let_off(to := Vector3.INF) -> void:
	if not is_kept_aboard() or (to.is_finite() and _kept.contains_point(to, 0.5)):
		return
	_released = _kept
	_kept = null


## Tras moverse: si pisa la cubierta de un barco, no se baja de él (salvo del que una orden le dejó bajar);
## nadando o en otro suelo, ya no está a bordo (y el próximo barco al que suba lo retiene).
func _watch_deck(up: Vector3) -> void:
	if _swimming:
		_kept = null
		_released = null
		return
	if not is_on_floor():
		return
	for i in get_slide_collision_count():
		var hit := get_slide_collision(i)
		if hit.get_normal().dot(up) < 0.7:
			continue
		var ship := hit.get_collider() as DynamicGridBody
		if ship == null or ship.movement_type != DynamicGridBody.MovementType.BOAT:
			_kept = null
			_released = null
		elif ship != _released:
			_kept = ship
		return


## Si andando hacia [heading] se saldría de la cubierta del barco en que está retenido.
func _off_deck(heading: Vector3) -> bool:
	if heading == Vector3.ZERO or _swimming or not is_kept_aboard():
		return false
	var up := up_direction
	var pace := velocity.slide(up).length()
	var look := _body_reach + _deck_margin + pace * pace / (2.0 * _accel)
	var space := get_world_3d().direct_space_state
	for extra: float in [0.0, _deck_second]:
		var at := global_position + heading * (look + extra)
		var query := PhysicsRayQueryParameters3D.create(at + up * _deck_up, at - up * DECK_DROP,
			PhysicsLayers.WORLD, [get_rid()])
		query.hit_back_faces = false
		var hit := space.intersect_ray(query)
		if hit.is_empty() or hit.collider != _kept:
			return true
	return false


# --- Lo de cada uno -------------------------------------------------------------------------------

## La animación de este paso.
func _animate(_delta: float = 0.0) -> void:
	pass


## Lo que sube al saltar (m/s).
func _jump_speed() -> float:
	return 5.0


## Si este paso va a su velocidad desde el primer instante, sin acelerar (_move).
func _burst() -> bool:
	return false


## Toca el suelo tras estar en el aire, cayendo como mucho a _fall_speed m/s.
func _land() -> void:
	_fall_speed = 0.0


## Si, atascado, puede aparecer junto al jugador (_unstick).
func _may_jump_to_player() -> bool:
	return false


## Empieza o deja de nadar (ya puesto _swimming): lo que tenga que cortar.
func _swim_changed(_on: bool) -> void:
	pass


## steer va por un camino; [point] (mundo) es el siguiente punto.
func _steer_path(_point: Vector3) -> void:
	pass


## Un camino ya sabido hacia [dest] (puntos, marco del terreno), sin buscarlo; vacío si no lo hay.
func _known_way(_dest: Vector3, _up: Vector3) -> PackedVector3Array:
	return PackedVector3Array()


## Si sus búsquedas de camino esperan turno (_search_frame).
func _takes_turns() -> bool:
	return false


## Por qué ángulo de _teleport_angles empieza a probar (_teleport).
func _teleport_first() -> int:
	return 0


## Recién aparecido junto al jugador (_teleport), ya en su sitio y mirándolo.
func _after_teleport(_up: Vector3) -> void:
	pass


## Si su cuerpo cabe con los pies en [feet] (mundo), mirando a [look], sin meterse en el mundo: terreno,
## construcciones, barcos. Un CharacterBody metido dentro de algo sale despedido al soltarse, y metido
## en un casco es además un poste que no cede: lo choca el barco y el que sale volando es el barco.
func _fits_at(_feet: Vector3, _up: Vector3, _look := Vector3.ZERO) -> bool:
	return true
