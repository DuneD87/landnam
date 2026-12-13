class_name SettlerDig extends SettlerTask

## El colono que abre terreno (SettlerWork.Job.DIG, «Abrir terreno»): abre a pico los tramos de las
## calzadas (Road) de su zona, también las franjas y las explanadas de las murallas (Wall). Hace lo que
## el jugador: se pone al lado del tramo, fuera de la franja (para no estorbar su propio golpe), y le da
## con el pico (Road.work_hit, con la fuerza de su pico) hasta dejarlo hecho. Primero los tramos que
## espera alguna obra de muralla (Wall.awaited); de ellos y de los demás, el más cercano. Cada tramo lo
## abre uno solo (_claims). La piedra que sale (donde se corta) va al cofre de los mineros cuando lleva
## CARRY. Necesita un pico en el morral.
##
## El constructor (SettlerBuild) también lo usa, con only_grid: abre solo el terreno que espera su obra
## de muralla antes de levantarla.
##
## Lejos del jugador no cava (el terreno no está cargado): espera a que vuelva. Ver docs/villagers.md.

## Dónde se pone: a STAND_OUT m del borde de la franja, a menos de STAND_REACH m de ese punto. Si no
## llega pero está a menos de FAR_REACH m del borde, cava desde ahí.
const STAND_OUT := 0.8
const STAND_REACH := 0.8
const FAR_REACH := 3.0
const HIT_PAUSE := Vector2(0.3, 0.7)
## Cada cuánto busca tramo sin tenerlo (s), y cuánto deja uno al que no llega o que tiene algo encima.
const SEEK_EVERY := 1.5
const SKIP_TIME := 45.0
## Las piedras que lleva antes de ir al cofre.
const CARRY := 20
## Lo que pesa, al elegir tramo, que lo espere una obra de muralla (m de ventaja).
const AWAITED_BONUS := 1000.0

## Los tramos que se están abriendo: "entity_id de la calzada:tramo" -> instance_id del Companion.
static var _claims := {}

## Solo el terreno que espera la obra de esta grid (el constructor); "" para cualquier tramo de su zona.
var only_grid := ""

var _road: Road
var _k := -1
var _returning := false
var _swing_left := 0.0
var _impact_at := -1.0
var _pause_left := 0.0
var _seek_left := 0.0
var _combo := 0
## Los tramos que deja por un rato: clave de _claims -> hasta cuándo.
var _skip := {}


func stop() -> void:
	_release()
	_swing_left = 0.0
	_impact_at = -1.0
	_returning = false


func can_switch() -> bool:
	return _swing_left <= 0.0


func paused() -> void:
	_swing_left = 0.0
	_impact_at = -1.0


func describe() -> String:
	var what := c.tr("SETTLER_JOB_DIG")
	match w.status:
		SettlerWork.Status.OFF_HOURS:
			return c.tr("SETTLER_DIG_OFF") % [what, w.gathered]
		SettlerWork.Status.AWAY:
			return c.tr("SETTLER_DIG_AWAY") % [what, w.gathered]
	if _has_piece():
		return c.tr("SETTLER_DIG_WORKING") % [what, roundi(_road.progress[_k] * 100.0)]
	return c.tr("SETTLER_DIG_IDLE") % [what, w.gathered]


# --- Cerca ----------------------------------------------------------------------------------------

func step(delta: float) -> Array:
	if _swing_left > 0.0:
		return _swinging(delta)
	var pick := pick_tool()
	if pick == null:
		w.block("SETTLER_NEED_PICK")
		return still()
	w.status = SettlerWork.Status.WORKING
	if _returning or _stones() >= CARRY:
		return _going_back(delta)
	var going := work_step(delta, pick)
	if not going.is_empty():
		return going
	# Nada que abrir: lo que lleve, al cofre; y a esperar.
	if _stones() > 0:
		return _going_back(delta)
	w.rest_done()
	return still()


## Un paso cavando con [pick]: [hacia dónde, a qué velocidad], o [] si no hay tramo que abrir.
func work_step(delta: float, pick: ItemData) -> Array:
	if _swing_left > 0.0:
		return _swinging(delta)
	if not _has_piece():
		_release()
		if SettlerWork._now() < _seek_left:
			return []
		_seek_left = SettlerWork._now() + SEEK_EVERY
		if not _find_piece():
			return []
	return _digging(delta, pick)


func _digging(delta: float, pick: ItemData) -> Array:
	var terrain := _road.voxel_terrain()
	if terrain == null:
		_release()
		return still()
	var a := terrain.to_global(_road.nodes[_k])
	var b := terrain.to_global(_road.nodes[_k + 1])
	var mid := (a + b) * 0.5
	var up := (terrain.global_basis * _road.nodes[_k].normalized()).normalized()
	var along := (b - a).slide(up)
	var across := along.cross(up).normalized() if along.length() > 0.01 else c.facing().cross(up).normalized()
	var side := 1.0 if (c.global_position - mid).dot(across) >= 0.0 else -1.0
	var half := _road.width * 0.5
	var spot := mid + across * side * (half + STAND_OUT)
	var state := walk(spot, STAND_REACH, delta, _road)
	if state == Walk.GOING:
		return [heading, SettlerWork.WALK_SPEED]
	if state == Walk.GAVE_UP and flat_to(mid) > half + FAR_REACH:
		_skip_piece()
		return still()
	var to := mid - c.global_position
	c._face(to, delta)
	_pause_left -= delta
	var toward := c._tangent(to)
	if _pause_left > 0.0 or toward == Vector3.ZERO or c.facing().angle_to(toward) > deg_to_rad(30.0):
		return still()
	_swing(pick)
	return still()


func _swing(pick: ItemData) -> void:
	c.hold_work_tool(pick)
	var move := MeleeMoveset.move(MeleeMoveset.family_for(pick), "light", _combo)
	_combo += 1
	var speed := maxf(pick.attack_speed, 0.3) * float(move.get("speed", 1.0))
	var hit: Vector2 = move.hit
	c.play_work(move.anim, speed)
	_impact_at = lerpf(hit.x, hit.y, PlayerCombat.CHOP_IMPACT) / speed
	_swing_left = float(move.end) / speed
	c.set_busy(_swing_left)
	_pause_left = c._rng.randf_range(HIT_PAUSE.x, HIT_PAUSE.y) / w.pace()


func _swinging(delta: float) -> Array:
	_swing_left -= delta
	if _impact_at >= 0.0:
		_impact_at -= delta
		if _impact_at < 0.0:
			_impact()
	return still()


## El golpe llega: abre el tramo un poco, como el pico del jugador, y lo que se corta da piedra.
func _impact() -> void:
	var pick := pick_tool()
	if not _has_piece() or pick == null:
		return
	var out := _road.work_hit(_k, RockMining.mine_power(pick) / ActionController.DIG_POWER, c)
	match out.status:
		&"far":
			_release()
			return
		&"blocked":
			# Algo encima (un árbol, una roca, alguien): a otro tramo por un rato.
			_skip_piece()
			return
		&"done":
			_release()
			return
	w.gathered += 1
	var point: Vector3 = out.point
	var up: Vector3 = out.up
	var family := &"rock" if float(out.cut) > 0.5 else &"dirtyground"
	DigDust.burst(c, point + up * 0.05, up, up, DigDust.color_of(family), 0.5)
	CombatFx.play(&"hit_world", point, {"pitch": c._rng.randf_range(1.1, 1.3)})
	AudioManager.play_material(&"land", family, point, {"pitch": c._rng.randf_range(1.1, 1.3)})
	if c._rng.randf() < float(out.cut):
		var stone := ItemCatalog.get_item(SettlerWork.STONE_ID)
		var amount := roundi(c._rng.randi_range(1, 2) * pick.harvest_multiplier)
		if stone != null and amount > 0:
			c.pack.add_item(stone, amount)
	if out.status != &"work":
		_release()


## Lo sacado, al cofre de los mineros (en campo, el de cerca de la zona). Sin cofre con sitio, lo sigue
## llevando.
func _going_back(delta: float) -> Array:
	var stone := ItemCatalog.get_item(SettlerWork.STONE_ID)
	var chest := chest_with_room(chests(SettlerWork.JOB_IDS[SettlerWork.Job.MINE], true), stone)
	if chest == null or _stones() == 0:
		_returning = false
		return still()
	_returning = true
	match walk(chest.global_position, SettlerWork.DEPOSIT_REACH, delta, chest):
		Walk.GOING:
			return [heading, SettlerWork.WALK_SPEED]
		Walk.GAVE_UP:
			return still()
	w._store(chest)
	_returning = false
	return still()


# --- Lejos ----------------------------------------------------------------------------------------

## Lejos el terreno no está cargado: no cava, espera a que vuelva el jugador.
func away(_delta: float, _hour: float) -> void:
	_swing_left = 0.0
	_impact_at = -1.0
	_release()
	w.status = SettlerWork.Status.AWAY


# --- Qué y con qué --------------------------------------------------------------------------------

## El mejor pico del morral, o null.
func pick_tool() -> ItemData:
	return best_in_pack(func(data: ItemData) -> float:
		return RockMining.mine_power(data) if RockMining.mines(data) else 0.0)


func _stones() -> int:
	return carried(ItemCatalog.get_item(SettlerWork.STONE_ID))


func _has_piece() -> bool:
	return _road != null and is_instance_valid(_road) and not _road.is_queued_for_deletion() \
		and _k >= 0 and _k < _road.pieces() and _road.progress[_k] < 1.0


## El tramo sin abrir que le toca (y lo aparta para él): con only_grid, de los que espera esa obra; si
## no, de los de su zona, antes los que espera una obra de muralla y, de ellos, el más cercano.
func _find_piece() -> bool:
	var best: Road
	var best_k := -1
	var best_score := INF
	var here := c.global_position
	var now := SettlerWork._now()
	var candidates: Array = []
	if only_grid != "":
		candidates = Wall.pending_ground(only_grid)
	else:
		for node in c.get_tree().get_nodes_in_group(Road.GROUP):
			var road := node as Road
			if road == null or road.is_queued_for_deletion() or road.finished_pieces() >= road.pieces():
				continue
			for k in road.pieces():
				if road.progress[k] < 1.0:
					candidates.append([road, k])
	var shape: WorkArea = w.area() if only_grid == "" else null
	for entry: Array in candidates:
		var road: Road = entry[0]
		var k: int = entry[1]
		var key := _key(road, k)
		if float(_skip.get(key, 0.0)) > now:
			continue
		var owner: Variant = _claims.get(key)
		if owner != null and owner != c.get_instance_id() and is_instance_valid(instance_from_id(owner)):
			continue
		var terrain := road.voxel_terrain()
		if terrain == null:
			continue
		var mid := terrain.to_global((road.nodes[k] + road.nodes[k + 1]) * 0.5)
		if shape != null and not shape.has(mid, 0.0):
			continue
		var score := mid.distance_to(here)
		if only_grid == "" and Wall.awaited(c.get_tree(), road, k):
			score -= AWAITED_BONUS
		if score < best_score:
			best = road
			best_k = k
			best_score = score
	if best == null:
		return false
	_road = best
	_k = best_k
	_claims[_key(best, best_k)] = c.get_instance_id()
	w._approach_for = null
	return true


func _skip_piece() -> void:
	if _road != null and is_instance_valid(_road):
		_skip[_key(_road, _k)] = SettlerWork._now() + SKIP_TIME
	_release()


func _release() -> void:
	if _road != null and is_instance_valid(_road):
		var key := _key(_road, _k)
		if _claims.get(key) == c.get_instance_id():
			_claims.erase(key)
	_road = null
	_k = -1
	w._approach_for = null


static func _key(road: Road, k: int) -> String:
	return "%s:%d" % [road.entity_id, k]
