class_name WraithDirector
extends Node

## Cuándo y dónde salen los monstruos de las cuevas: uno por especie (SPECIES), los espectros (Wraith) y
## los trasgos (Goblin, a veces con un ogro: Ogre), cada uno con su franja de roca encima del jugador: los trasgos en el primer nivel
## de las cuevas (de UNDER_DEPTH a 70 m de roca: dentro de la cueva, no en su boca), los espectros más
## abajo (lo hondo del nivel 1, las bajadas y el nivel 2). Mientras el jugador anda en esa franja, pasado
## first_delay s en ella, cada CHECK_EVERY s hay chance de que salga un grupo (group): a SPAWN_DISTANCE m,
## donde él no lo vea (detrás de un recodo o a su espalda), también bajo tierra, y van a por él (lo han
## olido). Solo un grupo vivo a la vez por especie; cuando ya no queda ninguno (muertos o idos), cooldown
## s sin otro (contando solo en la franja).
## Mientras el jugador sigue bajo tierra, el que pierde la presa (lo dejó de ver y se le pasó el
## recuerdo) lo vuelve a oler y va a por él otra vez: antes se quedaban quietos tras un recodo y se
## quitaban sin haber llegado. Se van (se quitan) los que no cazan a nadie cuando él ya ha salido, a
## más de FORGET m y fuera de su vista, y cualquiera a más de KEEP m. Cada salida va al registro con su
## motivo. No se guardan: al cargar la partida no hay ninguno.
##
## Lo crea PlanetLoader (uno por especie). Consola: wraith spawn|status y goblin spawn|status.

## Por especie: su escena, su nombre en el registro, la roca encima del jugador (m, de x a y) en la que
## salen, el tamaño del grupo, la espera la primera vez, la probabilidad de cada mirada, la espera entre
## grupos y lo que se oye al salir (CombatFx).
const SPECIES := {
	&"wraith": {"scene": "res://scenes/monsters/Wraith.tscn", "tag": "Espectros", "depth": Vector2(70.0, INF),
		"group": Vector2i(3, 5), "first_delay": 45.0, "chance": 0.2, "cooldown": 300.0, "cue": &"sanity_whisper"},
	&"goblin": {"scene": "res://scenes/monsters/Goblin.tscn", "tag": "Trasgos", "depth": Vector2(10.0, 70.0),
		"group": Vector2i(2, 4), "first_delay": 30.0, "chance": 0.25, "cooldown": 240.0, "cue": &"goblin_chatter",
		"ogre": Ogre.GROUP_CHANCE},
}

const CHECK_EVERY := 3.0
## Roca encima del jugador (m, UndergroundDepth) para contar como dentro de la cueva (los que salieron
## le siguen cazando mientras siga ahí), y la que pide como poco el sitio donde salen.
const UNDER_DEPTH := 10.0
const SPAWN_DEPTH := 8.0
## El sitio donde salen puede tener tanto menos (o más) roca encima que la franja de la especie: el
## jugador está en ella, pero la galería sube y baja.
const SPAWN_SLACK := 10.0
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
var _species: StringName = &"wraith"
var _scene_path: String = SPECIES[&"wraith"].scene
var _tag: String = SPECIES[&"wraith"].tag
var _depth_range := Vector2(UNDER_DEPTH, INF)
## La roca encima que se acepta en el sitio donde salen (sin setup: cualquiera bajo tierra).
var _spot_depth := Vector2(SPAWN_DEPTH, INF)
var _group_size: Vector2i = SPECIES[&"wraith"].group
var _first_delay: float = SPECIES[&"wraith"].first_delay
var _chance: float = SPECIES[&"wraith"].chance
var _cooldown_time: float = SPECIES[&"wraith"].cooldown
var _cue: StringName = SPECIES[&"wraith"].cue
var _rng := RandomNumberGenerator.new()
var _clock := 0.0
## Segundos seguidos en la franja de la especie, y los que faltan para que pueda salir otro grupo.
var _under := 0.0
var _cooldown := 0.0
var _group: Array[Wraith] = []
var _last_depth := -1.0
var _no_spot_log := 0.0
var _no_spot := 0


func setup(planet: Planet, player: PlayerController, species: StringName = &"wraith") -> void:
	_planet = planet
	_player = player
	_rng.randomize()
	var config: Dictionary = SPECIES[species]
	_species = species
	_scene_path = config.scene
	_tag = config.tag
	_depth_range = config.depth
	_spot_depth = Vector2(maxf(SPAWN_DEPTH, _depth_range.x - SPAWN_SLACK), _depth_range.y + SPAWN_SLACK)
	_group_size = config.group
	_first_delay = config.first_delay
	_chance = config.chance
	_cooldown_time = config.cooldown
	_cue = config.cue
	print("[%s] listos: salen con %.0f-%.0f m de roca encima tras %.0f s ahí" \
		% [_tag, _depth_range.x, _depth_range.y, _first_delay])


## Al cargar una partida: sin grupo y con las esperas de una recién abierta. A los que hubiera los quita
## GameManager (RESET_ON_LOAD_GROUP).
func reset() -> void:
	_group.clear()
	_clock = 0.0
	_under = 0.0
	_cooldown = 0.0
	_last_depth = -1.0


func species() -> StringName:
	return _species


## Si [depth] m de roca encima del jugador están en la franja de la especie.
func in_band(depth: float) -> bool:
	return depth >= _depth_range.x and depth < _depth_range.y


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
	if in_band(_last_depth):
		if _under < _first_delay and _under + step >= _first_delay:
			print("[%s] ya pueden salir (roca encima %.1f m, espera %.0f s)" % [_tag, _last_depth, _cooldown])
		_under += step
		if _alive() == 0:
			_cooldown = maxf(0.0, _cooldown - step)
	else:
		_under = 0.0
	if _alive() > 0 or _cooldown > 0.0 or _under < _first_delay:
		return
	if _rng.randf() < _chance:
		spawn_group()


## Saca un grupo ya (la consola: sin esperas ni azar, pero sí donde no se vea). Devuelve cuántos.
func spawn_group(count := -1) -> int:
	var spot := _find_spot()
	if not spot.is_finite():
		_no_spot += 1
		if _no_spot_log <= 0.0:
			_no_spot_log = NO_SPOT_LOG_EVERY
			print("[%s] sin sitio bajo tierra fuera de la vista (%d veces; roca encima %.1f m)" % [_tag, _no_spot, _last_depth])
		return 0
	_no_spot = 0
	if count <= 0:
		count = _rng.randi_range(_group_size.x, _group_size.y)
	var scene := load(_scene_path) as PackedScene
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
	# Con algunos grupos de trasgos va un ogro, si cabe.
	if _rng.randf() < float(SPECIES[_species].get("ogre", 0.0)):
		var ogre := spawn_ogre(spot, up)
		if ogre != null:
			count += 1
	_cooldown = _cooldown_time
	CombatFx.play(_cue, spot + up * 1.5, {"volume_offset_db": 4.0})
	print("[%s] %d a %.0f m (roca encima del jugador %.0f m)" % [_tag, count, spot.distance_to(_player.global_position), _last_depth])
	return count


## Un ogro junto a [spot] (en él o a unos metros, donde quepa: Ogre.has_room), que va a por el jugador
## con el grupo. null si no cabe.
func spawn_ogre(spot: Vector3, up: Vector3) -> Ogre:
	var space := _player.get_world_3d().direct_space_state
	var exclude: Array[RID] = [_player.get_rid()]
	var at := Vector3.INF
	for i in 10:
		var ground := spot if i == 0 else _floor_near(spot, up)
		if ground.is_finite() and Ogre.has_room(space, ground, up, exclude):
			at = ground
			break
	if not at.is_finite():
		print("[%s] el ogro no cabe junto al grupo" % _tag)
		return null
	var ogre := (load(Ogre.OGRE_SCENE) as PackedScene).instantiate() as Ogre
	get_tree().current_scene.add_child(ogre)
	ogre.planets = _player.planets
	ogre.corpse_duration = CORPSE_TIME
	ogre.global_position = at + up * 0.3
	var to := (_player.global_position - at).slide(up)
	if to.length_squared() > 0.01:
		ogre.look_at(ogre.global_position - to, up)
	ogre.add_to_group("floating_origin")
	ogre.set_home(at)
	_group.append(ogre)
	ogre.hunt(_player)
	print("[%s] con un ogro (%s)" % [_tag, ogre.weapon.id if ogre.weapon != null else &"sin arma"])
	return ogre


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
	return ("%s: en su franja %.0f s de %.0f (roca encima %.1f m, hace falta %.0f-%.0f; cámara %.1f, cabeza %.1f," \
		+ " pies %.1f; vóxel cargado en la cámara %.1f), espera %.0f s, vivos %d, sin sitio %d veces") \
		% [_tag, _under, _first_delay, _last_depth, _depth_range.x, _depth_range.y, depths.x, depths.y, depths.z,
			loaded, _cooldown, _alive(), _no_spot]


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
			print("[%s] se quita uno a %.0f m (más de %.0f m: ¿se cayó del terreno?)" % [_tag, distance, KEEP])
			wraith.queue_free()
			continue
		if idle and _last_depth >= UNDER_DEPTH:
			wraith.hunt(_player)
		elif idle and distance > FORGET and not _in_view(camera, wraith.global_position):
			print("[%s] se quita uno a %.0f m: sin presa y el jugador fuera de la cueva" % [_tag, distance])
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
		var rock := _depth(ground + up * 1.0)
		if rock < _spot_depth.x or rock > _spot_depth.y:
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
