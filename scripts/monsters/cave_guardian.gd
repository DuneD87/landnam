class_name CaveGuardian
extends Node

## El guardián de las bajadas al nivel 2 de las cuevas (ver CaveLevels): el Terror Alado de Obsidiana
## (ObsidianTerror), primer jefe del juego.
##
## Mientras no esté muerto:
##   - Cada bajada tiene su sello de obsidiana (ObsidianSeal) atravesado en la galería justo pasada la
##     sala del guardián (CaveLevels.SEAL_U). Se ponen al acercarse: con el jugador bajo tierra
##     (SEARCH_DEPTH m de roca) dentro de una zona de bajada, se sigue la galería desde él hasta donde
##     va el sello (CaveLevels.trace_down, en un hilo: unos ms) y se cuelga ahí, del terreno. Cada
##     celda de CELL m del recorrido del jugador se mira una vez.
##   - En la sala del primer sello al que se acerca el jugador (a WAKE_DISTANCE m) sale el jefe, delante
##     del sello, y va a por él. Uno a la vez: si el jugador se va lejos o sale de la cueva, se quita
##     (vuelve a salir entero la próxima vez). No se guarda.
##   - El pico no entra en la roca más honda que CaveLevels.DIG_LOCK_DEPTH ni cerca de un sello
##     (LOCK_RADIUS m): sin eso se podría cavar alrededor del sello o hasta el nivel 2 (dig_locked).
## Cuando muere (creature_killed: está en NPCController.KILLS_GROUP), todos los sellos se rompen y ya no
## se ponen más: el paso queda abierto para siempre. Eso es lo único que se guarda (defeated).
##
## Lo crea PlanetLoader. Consola: guardian status | wake | kill | reset.

const GROUP := &"cave_guardian"
const CHECK_EVERY := 0.5
## Roca encima del jugador (m) para buscar bajadas: dentro de la cueva, no en su boca.
const SEARCH_DEPTH := 25.0
## Celdas (m) del recorrido del jugador: cada una se mira una vez.
const CELL := 24.0
## Lo más lejos (m, por la galería) que se busca el sello desde el jugador.
const TRACE_REACH := 500.0
## Sellos más lejos que esto (m) se quitan (se vuelven a poner al volver).
const SEAL_KEEP := 650.0
## Del jugador al sello (m) para que despierte el jefe, y a cuántos m del sello sale, sala arriba.
const WAKE_DISTANCE := 70.0
const BOSS_OFFSET := 14.0
## Si el jugador se aleja más que esto del jefe (m), o sale de la cueva, el jefe se quita.
const BOSS_FORGET := 170.0
const LEAVE_DEPTH := 10.0
## Radio (m) alrededor de un sello donde no entra el pico.
const LOCK_RADIUS := 32.0
const CORPSE_TIME := 900.0
## Dos sitios de sello a menos de esto (m) son el mismo.
const SAME_SEAL := 40.0

var entity_id := "cave_guardian"
var save_category := "planet"
## Si ya murió el guardián: los sellos rotos y el nivel 2 abierto.
var defeated := false

var _planet: Planet
var _player: PlayerController
var _terrain: VoxelLodTerrain
var _clock := 0.0
## Sellos puestos: clave (celda de 16 m del sitio) → ObsidianSeal.
var _seals: Dictionary = {}
## Celdas del recorrido ya miradas → clave del sello que les toca, o "" si ninguno.
var _cells: Dictionary = {}
var _task := -1
var _task_cell := Vector3i.ZERO
var _task_result: Dictionary = {}
var _boss: ObsidianTerror
var _boss_seal := ""


static func of(tree: SceneTree) -> CaveGuardian:
	return tree.get_first_node_in_group(GROUP) as CaveGuardian if tree != null else null


func setup(planet: Planet, player: PlayerController) -> void:
	_planet = planet
	_player = player
	_terrain = planet.voxel_terrain
	add_to_group(GROUP)
	add_to_group(GameManager.SAVEABLE_GROUP)
	add_to_group(NPCController.KILLS_GROUP)
	# Los ruidos y ondas de CaveLevels se cargan aquí, en el hilo principal, antes de usarlos en otro.
	CaveLevels.descent_u(Vector3(0, CaveLevels.PLANET_RADIUS, 0))
	CaveLevels.gallery_distance(Vector3(0, CaveLevels.PLANET_RADIUS, 0))
	print("[Guardián] listo (%s)" % ("muerto: nivel 2 abierto" if defeated else "vivo: bajadas selladas"))


func _exit_tree() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1


func _process(delta: float) -> void:
	if GameManager.current_state != GameManager.State.PLAYING or _player == null or _terrain == null:
		return
	_clock += delta
	if _clock < CHECK_EVERY:
		return
	_clock = 0.0
	_poll_task()
	if defeated:
		return
	_tidy_seals()
	_update_boss()
	if _task >= 0 or _player.combat.is_dead():
		return
	var local := _terrain.to_local(_player.global_position)
	if CaveLevels.descent_u(local) <= 0.0:
		return
	var cell := Vector3i((local / CELL).floor())
	if _cells.has(cell):
		return
	if _player_depth() < SEARCH_DEPTH:
		return
	_task_cell = cell
	_task_result = {}
	var start := local
	_task = WorkerThreadPool.add_task(func() -> void:
		_task_result = CaveLevels.trace_down(start, CaveLevels.SEAL_U, TRACE_REACH), false, "CaveGuardian trace")


func _poll_task() -> void:
	if _task < 0 or not WorkerThreadPool.is_task_completed(_task):
		return
	WorkerThreadPool.wait_for_task_completion(_task)
	_task = -1
	var result := _task_result
	if result.is_empty() or defeated:
		_cells[_task_cell] = ""
		return
	var point: Vector3 = result.point
	# La misma rampa trazada desde otra celda acaba a unos metros: es el mismo sello.
	var key := _seal_near(point, SAME_SEAL)
	if key == "":
		key = _seal_key(point)
		var seal := _place_seal(point, result.dir)
		if seal == null:
			_cells[_task_cell] = ""
			return
		_seals[key] = seal
	_cells[_task_cell] = key


## Clave del sello puesto a menos de [reach] m (en horizontal) de [local], o "".
func _seal_near(local: Vector3, reach: float) -> String:
	for key: String in _seals:
		var seal: ObsidianSeal = _seals[key]
		if is_instance_valid(seal) and seal.position.normalized().distance_to(local.normalized()) * local.length() < reach:
			return key
	return ""


func _seal_key(local: Vector3) -> String:
	return str(Vector3i((local / 16.0).round()))


## Cuelga un sello del terreno en el eje de la galería en [point] (coordenadas del terreno, al radio
## del jugador), a la hondura de su centro, de cara a [down] (hacia donde baja la rampa).
func _place_seal(point: Vector3, down: Vector3) -> ObsidianSeal:
	var up := point.normalized()
	var ground := _planet.get_ground_sdf(_terrain.to_global(point))
	if is_nan(ground):
		return null
	var surface := point.length() - ground
	var depth: float = CaveLevels.fields(point).c1
	var center := up * (surface - depth)
	var z := down.slide(up).normalized()
	var x := up.cross(z).normalized()
	# Más ancho que la galería ahí, por los dos lados, y más alto que su alto mayor.
	var half := CaveLevels.half_width(point, x)
	var tall := 2.0 * CaveLevels.L1_HEIGHT * (CaveLevels.L1_RADIUS + CaveLevels.L1_WALL_AMP) + 5.0
	var seal := ObsidianSeal.new()
	seal.name = "ObsidianSeal"
	seal.size = Vector3(clampf(2.0 * half + 6.0, 24.0, 90.0), tall, ObsidianSeal.SIZE.z)
	_terrain.add_child(seal)
	seal.transform = Transform3D(Basis(x, up, z), center)
	print("[Guardián] sello de %.0f × %.0f m a %.0f m del jugador (%.0f m de roca encima)" % [
		seal.size.x, seal.size.y, seal.global_position.distance_to(_player.global_position), depth])
	return seal


func _tidy_seals() -> void:
	for key: String in _seals.keys():
		var seal: ObsidianSeal = _seals[key]
		if not is_instance_valid(seal):
			_seals.erase(key)
			continue
		if seal.global_position.distance_to(_player.global_position) > SEAL_KEEP and key != _boss_seal:
			seal.queue_free()
			_seals.erase(key)
			# Las celdas que lo encontraron se volverán a mirar al volver.
			for cell in _cells.keys():
				if _cells[cell] == key:
					_cells.erase(cell)
	if _cells.size() > 4000:
		_cells.clear()


# --- El jefe ----------------------------------------------------------------------------------------

func _update_boss() -> void:
	if _boss != null and not is_instance_valid(_boss):
		_boss = null
	if _boss != null:
		if _boss.is_dead:
			return
		var far := _boss.global_position.distance_to(_player.global_position) > BOSS_FORGET
		if far or _player_depth() < LEAVE_DEPTH:
			print("[Guardián] se retira: el jugador %s" % ("se ha ido lejos" if far else "ha salido de la cueva"))
			_boss.queue_free()
			_boss = null
		return
	if _seals.is_empty() or _player_depth() < SEARCH_DEPTH:
		return
	var nearest := ""
	var best := WAKE_DISTANCE
	for key: String in _seals:
		var seal: ObsidianSeal = _seals[key]
		if is_instance_valid(seal):
			var d := seal.global_position.distance_to(_player.global_position)
			if d < best:
				best = d
				nearest = key
	if nearest != "":
		wake(nearest)


## Saca al jefe delante del sello [key] (o del más cercano). Devuelve si salió.
func wake(key := "") -> bool:
	if defeated or (_boss != null and is_instance_valid(_boss)):
		return false
	if key == "":
		var best := INF
		for k: String in _seals:
			var d := (_seals[k] as Node3D).global_position.distance_to(_player.global_position)
			if d < best:
				best = d
				key = k
	if not _seals.has(key):
		return false
	var seal: ObsidianSeal = _seals[key]
	var up := seal.global_basis.y.normalized()
	# Sala arriba: -Z del sello.
	var toward_hall := -seal.global_basis.z.normalized()
	var at := _floor(seal.global_position + toward_hall * BOSS_OFFSET + up * 6.0, up)
	if not at.is_finite():
		# Sin suelo con colisión (lejos del jugador): delante del jugador, como mucho.
		return false
	var boss := load(ObsidianTerror.SCENE_PATH).instantiate() as ObsidianTerror
	get_tree().current_scene.add_child(boss)
	boss.planets = _player.planets
	boss.corpse_duration = CORPSE_TIME
	boss.global_position = at + up * 0.3
	var to := (_player.global_position - at).slide(up)
	if to.length_squared() > 0.01:
		boss.look_at(boss.global_position - to, up)
	boss.add_to_group("floating_origin")
	boss.set_home(at)
	_boss = boss
	_boss_seal = key
	boss.awaken(_player)
	print("[Guardián] despierta a %.0f m del jugador" % at.distance_to(_player.global_position))
	return true


## Lo llaman todos los que matan algo (NPCController.KILLS_GROUP).
func creature_killed(creature: Node, _killer: Node) -> void:
	if creature != null and creature == _boss and not defeated:
		_on_defeated()


func _on_defeated() -> void:
	defeated = true
	print("[Guardián] muerto: los sellos se rompen, el nivel 2 queda abierto")
	for key: String in _seals:
		var seal: ObsidianSeal = _seals[key]
		if is_instance_valid(seal):
			seal.shatter()
	_seals.clear()
	_cells.clear()
	if _player != null and _player.survival != null:
		_player.survival.notify(tr("CAVE_GUARDIAN_SLAIN"))


## Para la consola: mata al jefe si está (o da por muerto al guardián si no).
func debug_kill() -> void:
	if _boss != null and is_instance_valid(_boss) and not _boss.is_dead:
		_boss.die(_boss.global_position + _boss.up_direction * 2.0)
	elif not defeated:
		_on_defeated()


## Para la consola: el guardián vuelve a estar vivo y las bajadas selladas.
func debug_reset() -> void:
	prepare_restore()


# --- El pico ------------------------------------------------------------------------------------------

## Si el pico no puede entrar en [world_pos]: mientras viva el guardián, la roca más honda que
## CaveLevels.DIG_LOCK_DEPTH y la de alrededor de un sello.
func dig_locked(world_pos: Vector3) -> bool:
	if defeated or _planet == null:
		return false
	for key: String in _seals:
		var seal: ObsidianSeal = _seals[key]
		if is_instance_valid(seal) and seal.global_position.distance_to(world_pos) < LOCK_RADIUS:
			return true
	return _planet.get_rock_depth(world_pos) >= CaveLevels.DIG_LOCK_DEPTH


# --- Guardado -----------------------------------------------------------------------------------------

func get_save_data() -> Dictionary:
	return {"defeated": defeated}


## Antes de cargar: como en una partida nueva (una partida guardada sin esto no lo restaura).
func prepare_restore() -> void:
	defeated = false
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
	for key: String in _seals:
		if is_instance_valid(_seals[key]):
			(_seals[key] as Node).queue_free()
	_seals.clear()
	_cells.clear()
	if _boss != null and is_instance_valid(_boss):
		_boss.queue_free()
	_boss = null
	_boss_seal = ""


func restore_save_data(data: Dictionary) -> void:
	defeated = bool(data.get("defeated", false))


# --- Consola: la bajada más cercana -----------------------------------------------------------------

## La bajada al nivel 2 más cercana al jugador (hasta [reach] m): {"seal": punto del sello y "down":
## hacia dónde baja (coordenadas del terreno, al radio del jugador), "hall": centro de la sala,
## "connects": si la galería llega hasta el nivel 2} o {}. Busca bordes de zona con galería en una
## rejilla y sigue la galería; prefiere las que llegan abajo. Unos cientos de ms: solo la consola.
func find_descent(reach := 3000.0) -> Dictionary:
	if _player == null or _terrain == null:
		return {}
	var origin := _terrain.to_local(_player.global_position)
	var r := origin.length()
	var up := origin.normalized()
	var a := up.cross(Vector3.FORWARD if absf(up.dot(Vector3.FORWARD)) < 0.9 else Vector3.RIGHT).normalized()
	var b := up.cross(a)
	var candidates := []
	const STEP := 40.0
	var n := int(reach / STEP)
	for i in range(-n, n + 1):
		for j in range(-n, n + 1):
			var off := a * (i * STEP) + b * (j * STEP)
			if off.length() > reach:
				continue
			var p := (origin + off).normalized() * r
			var u := CaveLevels.descent_u(p)
			if u > 0.05 and u < 0.25:
				candidates.append([off.length(), p])
	candidates.sort_custom(func(x, y): return x[0] < y[0])
	var fallback := {}
	var tried := 0
	for c in candidates:
		var p: Vector3 = c[1]
		if CaveLevels.gallery_distance(p) > 25.0:
			continue
		tried += 1
		if tried > 40:
			break
		var seal := CaveLevels.trace_down(p, CaveLevels.SEAL_U, 800.0)
		if seal.is_empty():
			continue
		var deep := CaveLevels.trace_down(p, 0.9, 900.0)
		var hall := CaveLevels.snap_to_axis(((seal.point as Vector3) - (seal.dir as Vector3) * 25.0).normalized() * r)
		var found := {"seal": seal.point, "down": seal.dir, "hall": hall, "connects": not deep.is_empty(),
			"distance": c[0]}
		if not deep.is_empty():
			return found
		if fallback.is_empty():
			fallback = found
	return fallback


## Lleva al jugador a la sala de la bajada [descent] (find_descent), en el aire del centro de la
## galería, y lo sujeta ahí hasta que haya suelo con colisión debajo.
func teleport_to(descent: Dictionary) -> bool:
	var hall: Vector3 = descent.hall
	var ground := _planet.get_ground_sdf(_terrain.to_global(hall))
	if is_nan(ground):
		return false
	var surface := hall.length() - ground
	var depth: float = CaveLevels.fields(hall).c1
	_hold_local = hall.normalized() * (surface - depth)
	_hold_time = HOLD_MAX
	_player.global_position = _terrain.to_global(_hold_local)
	_player.velocity = Vector3.ZERO
	_player.movement.velocity = Vector3.ZERO
	return true


const HOLD_MAX := 15.0
var _hold_local := Vector3.INF
var _hold_time := 0.0


func _physics_process(delta: float) -> void:
	if _hold_time <= 0.0 or _player == null:
		return
	_hold_time -= delta
	var at := _terrain.to_global(_hold_local)
	var up := -_player.gravity_direction.normalized()
	var query := PhysicsRayQueryParameters3D.create(at, at - up * 16.0, PhysicsLayers.WORLD)
	query.exclude = [_player.get_rid()]
	if not _player.get_world_3d().direct_space_state.intersect_ray(query).is_empty():
		_hold_time = 0.0
		return
	_player.global_position = at
	_player.velocity = Vector3.ZERO
	_player.movement.velocity = Vector3.ZERO


# --- Utilidades ---------------------------------------------------------------------------------------

## Roca encima del jugador (m), a un metro de los pies.
func _player_depth() -> float:
	var up := -_player.gravity_direction.normalized()
	return _planet.get_underground_depth_generated(_player.global_position + up * 1.0)


## El suelo bajo [point] (hasta 30 m), o INF.
func _floor(point: Vector3, up: Vector3) -> Vector3:
	var query := PhysicsRayQueryParameters3D.create(point, point - up * 30.0, PhysicsLayers.WORLD)
	query.exclude = [_player.get_rid()]
	var hit := _player.get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty() or (hit.normal as Vector3).dot(up) < 0.5:
		return Vector3.INF
	return hit.position


## Para la consola.
func describe() -> String:
	if _player == null or _terrain == null:
		return "sin jugador"
	var local := _terrain.to_local(_player.global_position)
	var f := CaveLevels.fields(local)
	var nearest := INF
	for key: String in _seals:
		if is_instance_valid(_seals[key]):
			nearest = minf(nearest, (_seals[key] as Node3D).global_position.distance_to(_player.global_position))
	return ("%s; roca encima %.1f m (sin tope %.1f); bajada u %.2f (sello en %.2f), centro del nivel 1 aquí %.0f m," \
		+ " del 2 %.0f m; distancia al eje %.1f m; sellos %d (el más cerca a %s m); celdas miradas %d; jefe %s") % [
		"MUERTO (nivel 2 abierto)" if defeated else "vivo", _player_depth(), _planet.get_rock_depth(_player.global_position),
		f.u, CaveLevels.SEAL_U, f.c1, f.c2, CaveLevels.gallery_distance(local), _seals.size(),
		"%.0f" % nearest if nearest < INF else "-", _cells.size(),
		("vivo a %.0f m" % _boss.global_position.distance_to(_player.global_position)) if _boss != null and is_instance_valid(_boss) and not _boss.is_dead else "no"]
