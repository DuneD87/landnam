class_name WraithDirector
extends Node

## Cuándo y dónde salen los espectros (Wraith) en las cuevas. Mientras el jugador anda bajo tierra (con
## UNDER_DEPTH m de roca encima o más: dentro de la cueva, no en su boca), pasado FIRST_DELAY s ahí
## abajo, cada CHECK_EVERY s hay SPAWN_CHANCE de que salga un grupo de GROUP_SIZE: a SPAWN_DISTANCE m,
## donde él no lo vea (detrás de un recodo o a su espalda), también bajo tierra, y van a por él (lo han
## olido). Solo un grupo vivo a la vez; cuando ya no queda ninguno (muertos o idos), COOLDOWN s sin otro
## (contando solo bajo tierra).
## Mientras el jugador sigue bajo tierra, el que pierde la presa (lo dejó de ver y se le pasó el
## recuerdo) lo vuelve a oler y va a por él otra vez: antes se quedaban quietos tras un recodo y se
## quitaban sin haber llegado. Se van (se quitan) los que no cazan a nadie cuando él ya ha salido, a
## más de FORGET m y fuera de su vista, y cualquiera a más de KEEP m. Cada salida va al registro con su
## motivo. No se guardan: al cargar la partida no hay ninguno.
##
## Lo crea PlanetLoader. Consola: wraith spawn / wraith status.

const CHECK_EVERY := 3.0
## Roca encima del jugador (m, UndergroundDepth) para contar como dentro de la cueva, y la que pide el
## sitio donde salen.
const UNDER_DEPTH := 10.0
const SPAWN_DEPTH := 8.0
const FIRST_DELAY := 45.0
const SPAWN_CHANCE := 0.2
const COOLDOWN := 300.0
const GROUP_SIZE := Vector2i(3, 5)
## Distancia en línea recta al jugador (m) del sitio donde sale el grupo, y cuánto se reparten.
const SPAWN_DISTANCE := Vector2(14.0, 45.0)
const SPREAD := 3.0
## El sitio se busca recorriendo la cueva desde el jugador (_walk): WALKS recorridos (la mitad hacia su
## espalda) de hasta WALK_STEPS pasos de WALK_STEP m, cada uno hacia donde más aire hay de PROBES rayos
## de PROBE_REACH m abiertos PROBE_SPREAD grados a cada lado de por donde va. Así sigue el túnel y dobla
## sus recodos; con rayos rectos al azar, en un túnel casi todos chocaban con la pared a 1-3 m.
const WALKS := 10
const WALK_STEPS := 9
const WALK_STEP := Vector2(3.0, 8.0)
const PROBES := 9
const PROBE_REACH := 14.0
const PROBE_SPREAD := 80.0
## Sin sitio: el aviso en el log, como mucho cada tanto (s).
const NO_SPOT_LOG_EVERY := 30.0
## Más abierto que esto (grados desde donde mira la cámara), no lo ve aunque no haya roca en medio.
const OUT_OF_VIEW := 75.0
## Sitio para estar de pie: suelo más llano que esto (dot con la vertical) y libre hasta HEADROOM m.
const FLOOR_DOT := 0.6
const HEADROOM := 1.9
const FORGET := 90.0
const KEEP := 260.0
const CORPSE_TIME := 120.0

var _player: PlayerController
var _planet: Planet
var _rng := RandomNumberGenerator.new()
var _clock := 0.0
## Segundos seguidos bajo tierra, y los que faltan para que pueda salir otro grupo.
var _under := 0.0
var _cooldown := 0.0
var _group: Array[Wraith] = []
var _last_depth := -1.0
var _no_spot_log := 0.0
var _no_spot := 0


func setup(planet: Planet, player: PlayerController) -> void:
	_planet = planet
	_player = player
	_rng.randomize()
	print("[Espectros] listos: salen con %.0f m de roca encima tras %.0f s bajo tierra" % [UNDER_DEPTH, FIRST_DELAY])


func _process(delta: float) -> void:
	if GameManager.current_state != GameManager.State.PLAYING or _player == null or _planet == null:
		return
	_clock += delta
	if _clock < CHECK_EVERY:
		return
	var step := _clock
	_clock = 0.0
	_no_spot_log = maxf(0.0, _no_spot_log - step)
	_tidy()
	if _player.combat.is_dead():
		return
	_last_depth = _player_depth()
	if _last_depth >= UNDER_DEPTH:
		if _under < FIRST_DELAY and _under + step >= FIRST_DELAY:
			print("[Espectros] ya pueden salir (roca encima %.1f m, espera %.0f s)" % [_last_depth, _cooldown])
		_under += step
		if _alive() == 0:
			_cooldown = maxf(0.0, _cooldown - step)
	else:
		_under = 0.0
	if _alive() > 0 or _cooldown > 0.0 or _under < FIRST_DELAY:
		return
	if _rng.randf() < SPAWN_CHANCE:
		spawn_group()


## Saca un grupo ya (la consola: sin esperas ni azar, pero sí donde no se vea). Devuelve cuántos.
func spawn_group(count := -1) -> int:
	var spot := _find_spot()
	if not spot.is_finite():
		_no_spot += 1
		if _no_spot_log <= 0.0:
			_no_spot_log = NO_SPOT_LOG_EVERY
			print("[Espectros] sin sitio bajo tierra fuera de la vista (%d veces; roca encima %.1f m)" % [_no_spot, _last_depth])
		return 0
	_no_spot = 0
	if count <= 0:
		count = _rng.randi_range(GROUP_SIZE.x, GROUP_SIZE.y)
	var scene := load(Wraith.SCENE_PATH) as PackedScene
	var up := -_player.gravity_direction.normalized()
	var leader: Wraith = null
	for i in count:
		var at := spot if i == 0 else _floor_near(spot, up)
		if not at.is_finite():
			at = spot
		var wraith := scene.instantiate() as Wraith
		get_tree().current_scene.add_child(wraith)
		wraith.planets = _player.planets
		wraith.corpse_duration = CORPSE_TIME
		wraith.global_position = at + up * 0.3
		var to := (_player.global_position - at).slide(up)
		if to.length_squared() > 0.01:
			wraith.look_at(wraith.global_position - to, up)
		wraith.add_to_group("floating_origin")
		wraith.set_home(at)
		if leader == null:
			leader = wraith
		else:
			wraith.join_group(leader)
		_group.append(wraith)
		# Lo han olido: van a por él. Sin verlo, a donde estaba (CombatState lo busca).
		wraith.hunt(_player)
	_cooldown = COOLDOWN
	CombatFx.play(&"sanity_whisper", spot + up * 1.5, {"volume_offset_db": 4.0})
	print("[Espectros] %d a %.0f m (roca encima del jugador %.0f m)" % [count, spot.distance_to(_player.global_position), _last_depth])
	return count


## Roca encima del jugador (m): lo más de lo que se lee en la cámara (donde lo lee la luz del cielo,
## SkyLighting, la que oscurece las cuevas), en la cabeza y a un metro de los pies. -1 sin dato.
func _player_depth() -> float:
	var depths := _depth_samples()
	return maxf(maxf(depths.x, depths.y), depths.z)


## (cámara, cabeza, a un metro de los pies).
func _depth_samples() -> Vector3:
	var up := -_player.gravity_direction.normalized()
	var at_camera := _planet.get_underground_depth_generated(_player.camera.global_position) if _player.camera != null else -1.0
	var at_head := _planet.get_underground_depth_generated(_player.global_position + up * 1.7)
	var at_feet := _planet.get_underground_depth_generated(_player.global_position + up * 1.0)
	return Vector3(at_camera, at_head, at_feet)


## Para la consola.
func describe() -> String:
	var ready := _player != null and _planet != null
	var depths := _depth_samples() if ready else Vector3(-1, -1, -1)
	# En la cámara, lo que da el vóxel cargado a secas (lo que lee SkyLighting).
	var loaded := _planet.get_underground_depth(_player.camera.global_position) if ready and _player.camera != null else -1.0
	return ("bajo tierra %.0f s de %.0f (roca encima %.1f m, hace falta %.0f; cámara %.1f, cabeza %.1f, pies %.1f;" \
		+ " vóxel cargado en la cámara %.1f), espera %.0f s, vivos %d, sin sitio %d veces") \
		% [_under, FIRST_DELAY, _last_depth, UNDER_DEPTH, depths.x, depths.y, depths.z, loaded, _cooldown, _alive(), _no_spot]


func _alive() -> int:
	var n := 0
	for wraith in _group:
		if is_instance_valid(wraith) and not wraith.is_dead:
			n += 1
	return n


## Quita del grupo los que ya no están y se lleva a los que se han quedado lejos sin cazar.
func _tidy() -> void:
	var kept: Array[Wraith] = []
	var camera := _player.camera
	for wraith in _group:
		if not is_instance_valid(wraith) or wraith.is_queued_for_deletion():
			continue
		if wraith.is_dead:
			kept.append(wraith)
			continue
		var distance := wraith.global_position.distance_to(_player.global_position)
		var idle := wraith.ai_controller.target == null
		if distance > KEEP:
			print("[Espectros] se quita uno a %.0f m (más de %.0f m: ¿se cayó del terreno?)" % [distance, KEEP])
			wraith.queue_free()
			continue
		if idle and _last_depth >= UNDER_DEPTH:
			wraith.hunt(_player)
		elif idle and distance > FORGET and not _in_view(camera, wraith.global_position):
			print("[Espectros] se quita uno a %.0f m: sin presa y el jugador fuera de la cueva" % distance)
			wraith.queue_free()
			continue
		kept.append(wraith)
	_group = kept


## Un sitio de pie donde salir: recorriendo la cueva desde el pecho del jugador (_walk), a
## SPAWN_DISTANCE en línea recta, con suelo, sitio encima, roca encima y fuera de su vista.
func _find_spot() -> Vector3:
	return find_spot(_player.global_position, -_player.gravity_direction.normalized(), _player.camera)


## Lo mismo desde unos pies cualesquiera (la prueba).
func find_spot(feet: Vector3, up: Vector3, camera: Camera3D) -> Vector3:
	var chest := feet + up * 1.2
	var view := (-camera.global_basis.z).slide(up).normalized() if camera != null else Vector3.ZERO
	for w in WALKS:
		var heading := _random_dir(up).slide(up).normalized()
		if w % 2 == 0 and view != Vector3.ZERO:
			heading = (-view).rotated(up, _rng.randf_range(-1.2, 1.2))
		var spot := _walk(chest, heading, up, camera)
		if spot.is_finite():
			return spot
	return Vector3.INF


## Un recorrido por la cueva desde [from] empezando hacia [heading]: el primer sitio bueno, o INF.
func _walk(from: Vector3, heading: Vector3, up: Vector3, camera: Camera3D) -> Vector3:
	var pos := from
	for step in WALK_STEPS:
		var best_dir := Vector3.ZERO
		var best_free := 0.0
		var best_score := 0.0
		for p in PROBES:
			var yaw := deg_to_rad(_rng.randf_range(-PROBE_SPREAD, PROBE_SPREAD))
			var dir := (heading.rotated(up, yaw) + up * _rng.randf_range(-0.3, 0.3)).normalized()
			var hit := _ray(pos, pos + dir * PROBE_REACH)
			var free := PROBE_REACH if hit.is_empty() else pos.distance_to(hit.position)
			# Algo mejor seguir de frente que torcer.
			var score := free * (1.0 - absf(yaw) / PI * 0.5)
			if score > best_score:
				best_score = score
				best_free = free
				best_dir = dir
		if best_free < 1.5:
			return Vector3.INF
		pos += best_dir * minf(best_free - 0.8, _rng.randf_range(WALK_STEP.x, WALK_STEP.y))
		heading = best_dir.slide(up).normalized()
		if heading == Vector3.ZERO:
			return Vector3.INF
		var ground := _floor(pos, up)
		if not ground.is_finite():
			continue
		# Sigue a la altura del pecho sobre el suelo: así no se mete por el techo ni se hunde.
		pos = ground + up * 1.2
		var dist := ground.distance_to(from)
		if dist < SPAWN_DISTANCE.x or dist > SPAWN_DISTANCE.y:
			continue
		if _depth(ground + up * 1.0) < SPAWN_DEPTH:
			continue
		if not _in_view(camera, ground + up * 1.2):
			return ground
	return Vector3.INF


func _random_dir(up: Vector3) -> Vector3:
	var side := up.cross(Vector3.FORWARD if absf(up.dot(Vector3.FORWARD)) < 0.9 else Vector3.RIGHT).normalized()
	var flat := side.rotated(up, _rng.randf() * TAU)
	# Algo de subida o bajada: las cuevas no van a nivel.
	return (flat + up * _rng.randf_range(-0.35, 0.35)).normalized()


## El suelo bajo [point] (hasta 12 m), si es de pie y con sitio encima; INF si no.
func _floor(point: Vector3, up: Vector3) -> Vector3:
	var hit := _ray(point + up * 0.5, point - up * 12.0)
	if hit.is_empty() or (hit.normal as Vector3).dot(up) < FLOOR_DOT:
		return Vector3.INF
	var ground: Vector3 = hit.position
	if not _ray(ground + up * 0.2, ground + up * HEADROOM).is_empty():
		return Vector3.INF
	return ground


## Otro sitio de pie a SPREAD m de [center], al que se llega por el aire.
func _floor_near(center: Vector3, up: Vector3) -> Vector3:
	for i in 6:
		var from := center + up * 1.0
		var to := from + _random_dir(up).slide(up).normalized() * _rng.randf_range(1.0, SPREAD)
		if not _ray(from, to).is_empty():
			continue
		var ground := _floor(to, up)
		if ground.is_finite():
			return ground
	return Vector3.INF


## Si la cámara lo ve: dentro de su campo y sin roca en medio.
func _in_view(camera: Camera3D, point: Vector3) -> bool:
	if camera == null:
		return false
	var to := point - camera.global_position
	if rad_to_deg((-camera.global_basis.z).angle_to(to)) > OUT_OF_VIEW:
		return false
	return _clear(camera.global_position, point)


func _clear(from: Vector3, to: Vector3) -> bool:
	return _ray(from, to).is_empty()


## Roca encima de [point] (m). La prueba la cambia.
func _depth(point: Vector3) -> float:
	return _planet.get_underground_depth_generated(point) if _planet != null else 0.0


func _ray(from: Vector3, to: Vector3) -> Dictionary:
	var world := _player.get_world_3d() if _player != null else get_viewport().find_world_3d()
	var query := PhysicsRayQueryParameters3D.create(from, to, PhysicsLayers.WORLD)
	if _player != null:
		query.exclude = [_player.get_rid()]
	return world.direct_space_state.intersect_ray(query)
