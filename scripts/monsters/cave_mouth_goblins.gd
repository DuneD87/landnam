class_name CaveMouthGoblins
extends Node

## Trasgos fuera de las cuevas, junto a las bocas: si das con uno, hay una boca cerca.
##
## Con el jugador en la superficie (menos de UNDER_DEPTH m de roca encima), cada SCAN_EVERY s (o al
## moverse SCAN_MOVE m) se buscan las bocas del nivel 1 a SCAN_RADIUS m (CaveLevels.find_mouths, en un
## hilo: unos ms). Cada boca nueva se mira una vez en el terreno (_inspect): la superficie sin cuevas
## encima de la entrada y si el generador la deja abierta (un poblado o una senda le ponen techo y
## entonces no hay boca), y si queda sobre el mar. Se recuerdan las KEEP_MOUTHS más cercanas.
##
## Cada CHECK_EVERY s, con menos de MAX_GROUPS grupos vivos, la boca abierta más cercana entre
## SPAWN_RANGE m del jugador que no tiene grupo y ha cumplido su espera tiene CHANCE de sacar uno
## (GROUP trasgos, y con Ogre.GROUP_CHANCE un ogro si cabe) en la superficie de alrededor de la entrada (AROUND m, más hacia fuera que hacia
## dentro), fuera de la roca, de pie y, a menos de IN_VIEW_OK m, donde el jugador no lo vea. Viven
## ahí (set_home: deambulan alrededor de la boca, WanderState) sin ir a por nadie; si ven al jugador,
## pelean como los de dentro. Tras un grupo, la boca espera MOUTH_COOLDOWN s. Se quitan los que no
## cazan a nadie a más de FORGET m y fuera de la vista. No se guardan.
##
## Lo crea PlanetLoader. Consola: goblin mouths (las bocas que conoce) y goblin mouth (un grupo en la
## boca abierta más cercana, ya). Registro: [Trasgos fuera].

const CHECK_EVERY := 4.0
const SCAN_EVERY := 20.0
const SCAN_MOVE := 60.0
const SCAN_RADIUS := 320.0
const KEEP_MOUTHS := 48
## Roca encima del jugador (m) por debajo de la cual está fuera, y la que puede tener el sitio de un trasgo.
const UNDER_DEPTH := 10.0
const OUTSIDE_DEPTH := 3.0
## Distancia al jugador (m) de la boca en la que puede salir un grupo: más cerca saldría delante de él.
const SPAWN_RANGE := Vector2(45.0, 260.0)
const CHANCE := 0.3
const GROUP := Vector2i(1, 3)
const MAX_GROUPS := 2
const MOUTH_COOLDOWN := 600.0
## Lo que se apartan de la entrada al salir (m, en el plano), y cuánto más hacia fuera de la boca.
const AROUND := Vector2(3.0, 20.0)
const OUTWARD := 10.0
## Más cerca que esto del jugador, solo salen donde no los ve (más de OUT_OF_VIEW grados fuera de donde
## mira la cámara, o con roca en medio).
const IN_VIEW_OK := 150.0
const OUT_OF_VIEW := 75.0
const FLOOR_DOT := 0.6
const HEADROOM := 1.6
## Bajo la superficie sin cuevas (m) donde se mira si el generador deja aire (la boca abierta), y en qué
## puntos de la galería hacia fuera desde la entrada.
const OPEN_PROBE := 1.5
const OPEN_ALONG: Array[float] = [0.0, 5.0, 10.0, 15.0]
const FORGET := 340.0
const KEEP := 600.0
const CORPSE_TIME := 120.0
const CUE := &"goblin_chatter"

var _planet: Planet
var _player: PlayerController
var _rng := RandomNumberGenerator.new()
var _time := 0.0
var _clock := 0.0
var _since_scan := INF
var _scan_from := Vector3.INF
var _task := -1
var _task_result: Array = []
## Las bocas conocidas: {"local": la entrada en la superficie sin cuevas (marco del terreno), "out": hacia
## fuera (tangente, marco del terreno), "open": si el generador la deja abierta, "next": cuándo (_time)
## puede volver a salir un grupo}.
var _mouths: Array[Dictionary] = []
## Los grupos vivos: {"mouth": su boca, "goblins": Array[Wraith] (los trasgos y, a veces, su ogro)}.
var _groups: Array[Dictionary] = []


func setup(planet: Planet, player: PlayerController) -> void:
	_planet = planet
	_player = player
	_rng.randomize()
	# Los ruidos de las cuevas se cargan aquí, en el hilo principal: luego los lee el hilo de la búsqueda.
	CaveLevels.fields(Vector3(0, CaveLevels.PLANET_RADIUS, 0))
	CaveLevels.gallery_distance(Vector3(0, CaveLevels.PLANET_RADIUS, 0))
	print("[Trasgos fuera] listos: junto a las bocas de las cuevas, a %.0f-%.0f m" % [SPAWN_RANGE.x, SPAWN_RANGE.y])


## Al cargar una partida: sin grupos y con las bocas sin espera. A los que hubiera los quita GameManager
## (RESET_ON_LOAD_GROUP).
func reset() -> void:
	_groups.clear()
	_clock = 0.0
	for mouth in _mouths:
		mouth.next = 0.0


func _exit_tree() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1


func _process(delta: float) -> void:
	if GameManager.current_state != GameManager.State.PLAYING or _player == null or _planet == null \
			or _planet.voxel_terrain == null:
		return
	_time += delta
	_clock += delta
	if _clock < CHECK_EVERY:
		return
	_since_scan += _clock
	_clock = 0.0
	_collect_scan()
	_tidy()
	if _player.combat.is_dead() or not _outside():
		return
	var here := _player_local()
	if _task < 0 and (_since_scan >= SCAN_EVERY or not _scan_from.is_finite() \
			or _scan_from.distance_to(here) > SCAN_MOVE):
		_start_scan(here)
	if _groups.size() >= MAX_GROUPS:
		return
	var mouth := _next_mouth(false)
	if not mouth.is_empty() and _rng.randf() < CHANCE:
		spawn_at(mouth)


## Un grupo en la boca abierta más cercana, ya (la consola: sin azar ni esperas ni distancia mínima).
## Devuelve cuántos.
func spawn_nearest(count := -1) -> int:
	if _mouths.is_empty():
		_merge(CaveLevels.find_mouths(_player_local(), SCAN_RADIUS))
	var mouth := _next_mouth(true)
	return 0 if mouth.is_empty() else spawn_at(mouth, count, true)


## Para la consola: las bocas que conoce, de la más cercana a la más lejana.
func describe() -> String:
	if _player == null or _planet == null:
		return "Trasgos fuera: sin jugador"
	if _mouths.is_empty() and _task < 0:
		_merge(CaveLevels.find_mouths(_player_local(), SCAN_RADIUS))
	var lines := PackedStringArray()
	lines.append("Trasgos fuera: %d bocas conocidas, %d grupos vivos, %s" % [_mouths.size(), _groups.size(),
		"fuera" if _outside() else "bajo tierra (no salen)"])
	for mouth in _sorted_mouths():
		var at := _world(mouth.local)
		var bearing := _bearing(at)
		lines.append("  boca a %.0f m, hacia %s: %s, %s, espera %.0f s" % [at.distance_to(_player.global_position),
			bearing, "abierta" if mouth.open else "tapada (poblado, senda o mar)",
			"con trasgos" if _group_of(mouth) >= 0 else "sin trasgos", maxf(0.0, mouth.next - _time)])
	return "\n".join(lines)


## Saca un grupo en [mouth]. [anywhere]: también cerca del jugador (la consola). Devuelve cuántos.
func spawn_at(mouth: Dictionary, count := -1, anywhere := false) -> int:
	if count <= 0:
		count = _rng.randi_range(GROUP.x, GROUP.y)
	var center := _world(mouth.local)
	var up := (_planet.voxel_terrain.global_basis * (mouth.local as Vector3)).normalized()
	var out := (_planet.voxel_terrain.global_basis * (mouth.out as Vector3)).slide(up).normalized()
	var spots: Array[Vector3] = []
	for i in 30:
		if spots.size() >= count:
			break
		var spot := _spot_near(center, up, out, anywhere)
		if not spot.is_finite():
			continue
		var apart := true
		for other in spots:
			if other.distance_to(spot) < 1.5:
				apart = false
		if apart:
			spots.append(spot)
	if spots.is_empty():
		return 0
	var scene := load(Goblin.GOBLIN_SCENE) as PackedScene
	var goblins: Array[Wraith] = []
	var leader: Goblin = null
	for spot in spots:
		var goblin := scene.instantiate() as Goblin
		get_tree().current_scene.add_child(goblin)
		goblin.planets = _player.planets
		goblin.corpse_duration = CORPSE_TIME
		goblin.global_position = spot + up * 0.3
		var facing := out.rotated(up, _rng.randf_range(-PI, PI))
		goblin.look_at(goblin.global_position - facing, up)
		goblin.add_to_group("floating_origin")
		goblin.set_home(spots[0])
		if leader == null:
			leader = goblin
		else:
			goblin.join_group(leader)
		goblins.append(goblin)
	# A veces, con un ogro (si cabe a la entrada).
	if _rng.randf() < Ogre.GROUP_CHANCE:
		var ogre := _spawn_ogre(center, up, out, anywhere, spots[0])
		if ogre != null:
			goblins.append(ogre)
	_groups.append({"mouth": mouth, "goblins": goblins})
	mouth.next = _time + MOUTH_COOLDOWN
	CombatFx.play(CUE, spots[0] + up * 1.2, {"volume_offset_db": 2.0})
	print("[Trasgos fuera] %d junto a una boca a %.0f m del jugador" % [goblins.size(),
		center.distance_to(_player.global_position)])
	return goblins.size()


# --- Las bocas -------------------------------------------------------------------------------------

func _start_scan(here: Vector3) -> void:
	_scan_from = here
	_since_scan = 0.0
	_task = WorkerThreadPool.add_task(func() -> void:
		_task_result = CaveLevels.find_mouths(here, SCAN_RADIUS), false, "CaveMouthGoblins scan")


func _collect_scan() -> void:
	if _task < 0 or not WorkerThreadPool.is_task_completed(_task):
		return
	WorkerThreadPool.wait_for_task_completion(_task)
	_task = -1
	_merge(_task_result)
	_task_result = []


## Mete las bocas de find_mouths que no conocía (las que caen a menos de MOUTH_MERGE de una conocida son
## la misma: cada búsqueda parte de otro sitio y la rejilla cae distinta).
func _merge(found: Array) -> void:
	for entry in found:
		var dir := (entry.point as Vector3).normalized()
		var known := false
		for mouth in _mouths:
			if (mouth.local as Vector3).normalized().angle_to(dir) * (mouth.local as Vector3).length() \
					< CaveLevels.MOUTH_MERGE:
				known = true
				break
		if known:
			continue
		var mouth := _inspect(entry.point, entry.out)
		if mouth.is_empty():
			continue
		_mouths.append(mouth)
		print("[Trasgos fuera] boca a %.0f m: %s" % [_world(mouth.local).distance_to(_player.global_position),
			"abierta" if mouth.open else "tapada"])
	if _mouths.size() > KEEP_MOUTHS:
		var sorted := _sorted_mouths()
		var kept: Array[Dictionary] = []
		for mouth in sorted:
			if kept.size() < KEEP_MOUTHS or _group_of(mouth) >= 0:
				kept.append(mouth)
		_mouths = kept


## La boca de [point] (eje de la entrada) en el terreno: la entrada en la superficie sin cuevas y si el
## generador deja aire bajo esa superficie en la entrada o hacia fuera (si no, un poblado o una senda le
## han puesto techo). Sobre el mar no cuenta. {} si no se sabe (sin generador).
func _inspect(point: Vector3, out: Vector3) -> Dictionary:
	var dir := point.normalized()
	var surface := _surface_radius(dir, point.length())
	if is_nan(surface):
		return {}
	var open := false
	var sea := _planet.radius - _planet.water_radius if _planet.has_water else -INF
	if surface > sea + 1.0:
		for along in OPEN_ALONG:
			var d := (point + out * along).normalized()
			var r := _surface_radius(d, surface)
			if is_nan(r):
				continue
			if _planet.get_generated_sdf(_planet.voxel_terrain.to_global(d * (r - OPEN_PROBE))) > 0.0:
				open = true
				break
	return {"local": dir * surface, "out": out, "open": open, "next": 0.0}


## Radio de la superficie sin cuevas en la dirección [dir] (marco del terreno), desde [guess]: Newton con
## el SDF del generador sin cuevas. NAN si no hay generador.
func _surface_radius(dir: Vector3, guess: float) -> float:
	var r := guess
	for i in 16:
		var sdf := _planet.get_ground_sdf(_planet.voxel_terrain.to_global(dir * r))
		if is_nan(sdf):
			return NAN
		if absf(sdf) < 0.25:
			return r - sdf
		r -= clampf(sdf, -25.0, 25.0)
	return r


## La boca abierta más cercana donde puede salir un grupo: sin grupo, con la espera cumplida y en
## SPAWN_RANGE ([anywhere]: sin esperas ni distancia mínima). {} si no hay.
func _next_mouth(anywhere: bool) -> Dictionary:
	for mouth in _sorted_mouths():
		if not mouth.open or _group_of(mouth) >= 0:
			continue
		var distance := _world(mouth.local).distance_to(_player.global_position)
		if distance > SPAWN_RANGE.y:
			break
		if anywhere or (distance >= SPAWN_RANGE.x and _time >= mouth.next):
			return mouth
	return {}


func _sorted_mouths() -> Array[Dictionary]:
	var here := _player_local()
	var sorted := _mouths.duplicate()
	sorted.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return (a.local as Vector3).distance_to(here) < (b.local as Vector3).distance_to(here))
	return sorted


func _group_of(mouth: Dictionary) -> int:
	for i in _groups.size():
		if is_same(_groups[i].mouth, mouth):
			return i
	return -1


# --- Los trasgos -----------------------------------------------------------------------------------

## Un sitio de pie fuera de la roca alrededor de [center] (la entrada), o INF.
func _spot_near(center: Vector3, up: Vector3, out: Vector3, anywhere: bool) -> Vector3:
	var side := up.cross(out).normalized()
	var angle := _rng.randf() * TAU
	var flat := (out * cos(angle) + side * sin(angle)) * _rng.randf_range(AROUND.x, AROUND.y) \
		+ out * _rng.randf_range(0.0, OUTWARD)
	var top := center + flat + up * 30.0
	var hit := _ray(top, top - up * 70.0)
	if hit.is_empty() or (hit.normal as Vector3).dot(up) < FLOOR_DOT:
		return Vector3.INF
	var ground: Vector3 = hit.position
	if not _ray(ground + up * 0.2, ground + up * HEADROOM).is_empty():
		return Vector3.INF
	if _planet.get_underground_depth_generated(ground + up * 1.0) > OUTSIDE_DEPTH:
		return Vector3.INF
	if _planet.has_water and _planet.voxel_terrain.to_local(ground).length() \
			< _planet.radius - _planet.water_radius + 0.3:
		return Vector3.INF
	var distance := ground.distance_to(_player.global_position)
	if not anywhere and (distance < SPAWN_RANGE.x * 0.8 \
			or (distance < IN_VIEW_OK and _in_view(ground + up * 1.0))):
		return Vector3.INF
	return ground


## Un ogro junto a la boca de [center], donde quepa (Ogre.has_room), viviendo en [home]. null si no cabe.
func _spawn_ogre(center: Vector3, up: Vector3, out: Vector3, anywhere: bool, home: Vector3) -> Ogre:
	var space := _player.get_world_3d().direct_space_state
	var exclude: Array[RID] = [_player.get_rid()]
	for i in 16:
		var spot := _spot_near(center, up, out, anywhere)
		if not spot.is_finite() or not Ogre.has_room(space, spot, up, exclude):
			continue
		var ogre := (load(Ogre.OGRE_SCENE) as PackedScene).instantiate() as Ogre
		get_tree().current_scene.add_child(ogre)
		ogre.planets = _player.planets
		ogre.corpse_duration = CORPSE_TIME
		ogre.global_position = spot + up * 0.3
		ogre.look_at(ogre.global_position - out.rotated(up, _rng.randf_range(-PI, PI)), up)
		ogre.add_to_group("floating_origin")
		ogre.set_home(home)
		return ogre
	return null


## Quita de los grupos los que ya no están y se lleva a los que se han quedado lejos sin cazar.
func _tidy() -> void:
	var kept: Array[Dictionary] = []
	for group in _groups:
		var alive: Array[Wraith] = []
		# Sin tipo: un trasgo ya liberado no se puede asignar a un Wraith.
		for member in group.goblins:
			if not is_instance_valid(member) or member.is_queued_for_deletion() or member.is_dead:
				continue
			var goblin := member as Wraith
			var distance := goblin.global_position.distance_to(_player.global_position)
			var idle := goblin.ai_controller.target == null
			if distance > KEEP or (idle and distance > FORGET and not _in_view(goblin.global_position)):
				goblin.queue_free()
				continue
			alive.append(goblin)
		if not alive.is_empty():
			group.goblins = alive
			kept.append(group)
	_groups = kept


# --- Ayudas ----------------------------------------------------------------------------------------

func _outside() -> bool:
	var up := -_player.gravity_direction.normalized()
	return _planet.get_underground_depth_generated(_player.global_position + up * 1.7) < UNDER_DEPTH


func _player_local() -> Vector3:
	return _planet.voxel_terrain.to_local(_player.global_position)


func _world(local: Vector3) -> Vector3:
	return _planet.voxel_terrain.to_global(local)


## Hacia dónde queda [point] desde el jugador ("el norte"...: VillagerTalk.heading_key).
func _bearing(point: Vector3) -> String:
	var here := _player_local()
	return tr(VillagerTalk.heading_key(here.normalized(), _planet.voxel_terrain.to_local(point) - here))


func _in_view(point: Vector3) -> bool:
	var camera := _player.camera
	if camera == null:
		return false
	var to := point - camera.global_position
	if rad_to_deg((-camera.global_basis.z).angle_to(to)) > OUT_OF_VIEW:
		return false
	return _ray(camera.global_position, point).is_empty()


func _ray(from: Vector3, to: Vector3) -> Dictionary:
	var query := PhysicsRayQueryParameters3D.create(from, to, PhysicsLayers.WORLD)
	query.exclude = [_player.get_rid()]
	return _player.get_world_3d().direct_space_state.intersect_ray(query)
