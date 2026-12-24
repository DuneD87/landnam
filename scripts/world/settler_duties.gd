class_name SettlerDuties extends RefCounted

## La jornada de un colono: las tareas que tiene (hasta MAX), cada una un oficio con su zona (la del
## trono, SettlerZones, o alrededor de la base), y cuál hace ahora. La lleva su SettlerWork, que hace la
## de ahora como antes hacía su único oficio; aquí se decide cuál:
##
## - **En equilibrio**: cada tarea tiene una cuenta (_score) que suma lo servida que está la base de lo
##   suyo (_fullness: la leña y la piedra de los cofres contra STOCK_TARGET, los días de comida de los
##   barriles de comida, lo lleno de los bebederos, si hay obras o pedidos de herramientas) y la parte del tiempo
##   que le ha dedicado últimamente (worked, que se olvida con SHARE_HALF_LIFE). Va a la más baja: con
##   mucha madera y nada de piedra, a picar; si las dos van parejas, se reparten el tiempo por igual.
## - **Sin ir y venir**: antes de cambiar trabaja al menos MIN_STINT s en la de ahora y espera a acabar lo
##   que tiene entre manos (SettlerWork.at_rest: el árbol, la roca, la presa, el viaje al cofre); luego
##   mira cada REVIEW s y solo cambia si la otra gana por MARGIN.
## - **Parada** (sin herramienta, sin cofre, cofre lleno, nada que hacer) STUCK_SWITCH s: la deja
##   SKIP_TIME s y pasa a otra.
## - **La guardia** va por turnos: en su turno es la que hace; fuera de él, no cuenta. Con la guardia de
##   noche en la jornada duerme de día como el guardia (SettlerWork.sleeps).
## - **Las herramientas**: al empezar una tarea, y luego cada TOOL_RECHECK s, mira lo que le falta
##   (SettlerTools.wished), igual en todos los oficios. Si está en el cofre de herramientas va a por ello
##   (SettlerErrand), también fuera de su horario mientras esté despierto (SettlerWork.off_duty_step), y
##   deja allí las que no le valen para ninguna de sus tareas. En campo (SettlerWork.field) también va al
##   cofre de cerca de la zona, pero no deja nada ni las pide. Si no está, lo pide (SettlerTools.request): con herrero en la base, lo hará él; sin
##   herrero, se lo pide al jugador si está a menos de ASK_REACH m de la base (va hasta él y se lo dice; se
##   le da hablándole, en su morral), como mucho cada ASK_REPEAT s por cosa. Mientras, hace otra tarea.
##
## Lejos del jugador (SettlerWork.away) decide igual, y los viajes al cofre se dan por hechos. Se guarda
## con su trabajo (SettlerWork.save_data). Ver docs/villagers.md (La jornada).

const MAX := 6
const MIN_STINT := 90.0
const REVIEW := 15.0
const MARGIN := 0.15
const STUCK_SWITCH := 8.0
const SKIP_TIME := 180.0
const SHARE_WEIGHT := 0.6
const SHARE_HALF_LIFE := 1800.0
## Lo que se tiene por bien servido: leña y piedra en los cofres, días de comida.
const STOCK_TARGET := 200.0
const FOOD_DAYS := 5.0
## Sin herramienta: cada cuánto vuelve a mirar el cofre (s); tras un viaje, si puede trabajar sin lo que
## le sigue faltando, cada cuánto (s); a quién pide y cada cuánto.
const TOOL_RECHECK := 10.0
const EXTRA_RECHECK := 120.0
## Cada cuánto mira el cazador sin arco si hay uno en el cofre de herramientas, y con arco y sin flechas, si
## hay flechas (s).
const BOW_RECHECK := 120.0
const ARROW_RECHECK := 30.0
const ASK_REACH := 90.0
const ASK_REPEAT := 300.0

## Las tareas: {"job" (SettlerWork.Job), "shift", "zone_id" (-1: sin zona del trono), "at" (marco del
## terreno; INF: alrededor de la base), "radius", "half", "axis" (la forma, WorkArea), "worked" (s)}.
var list: Array[Dictionary] = []
var current := -1
## Lo está cambiando él (SettlerWork.assign no la toca).
var switching := false
## Yendo al cofre de herramientas o al jugador.
var errand: SettlerErrand
## Lo que le falta para alguna de sus tareas y no ha encontrado (para el trono).
var wanting: Array[StringName] = []

var _w: SettlerWork
var _c: Companion
var _stint := 0.0
var _review := 0.0
var _stuck := 0.0
var _tool_check := 0.0
## Hasta cuándo no vuelve a mirar si hay un arco con flechas en el cofre (el cazador que no dispara).
var _bow_check := 0.0
## Índice -> hasta cuándo se deja (s).
var _skip := {}
## Clase de herramienta -> cuándo la pidió al jugador (s).
var _asked := {}


func _init(work: SettlerWork) -> void:
	_w = work
	_c = work._c


## Una tarea de [job] en la zona del trono [zone] (SettlerZones).
static func of_zone(zone: Dictionary) -> Dictionary:
	return {"job": int(zone.job), "shift": int(zone.shift), "zone_id": int(zone.id), "at": zone.at,
		"radius": float(zone.radius), "half": zone.get("half", Vector2.ZERO), "axis": zone.get("axis", Vector3.ZERO),
		"worked": 0.0}


## Una tarea de [job] sin zona del trono: en [at] (marco del terreno; INF, alrededor de la base).
static func make(job: SettlerWork.Job, shift := 0, at := Vector3.INF, radius := -1.0, half := Vector2.ZERO,
		axis := Vector3.ZERO) -> Dictionary:
	return {"job": int(job), "shift": shift, "zone_id": -1, "at": at, "radius": radius, "half": half,
		"axis": axis, "worked": 0.0}


static func _same(a: Dictionary, b: Dictionary) -> bool:
	if int(a.job) != int(b.job) or int(a.shift) != int(b.shift) or int(a.zone_id) != int(b.zone_id):
		return false
	return int(a.zone_id) >= 0 or (a.at as Vector3).is_equal_approx(b.at as Vector3) \
		or (not (a.at as Vector3).is_finite() and not (b.at as Vector3).is_finite())


## Añade [duty] (si no la tiene ya y cabe). Sin nada que hacer ahora, empieza por ella.
func add(duty: Dictionary) -> bool:
	for d in list:
		if _same(d, duty):
			return false
	if list.size() >= MAX:
		return false
	list.append(duty)
	if current < 0 or not _w.active():
		_switch(list.size() - 1)
	return true


## La jornada es solo [duty].
func set_only(duty: Dictionary) -> void:
	list = [duty]
	_skip.clear()
	_switch(0)


func remove_at(i: int) -> void:
	if i < 0 or i >= list.size():
		return
	list.remove_at(i)
	_skip.clear()
	if i == current:
		current = -1
		errand = null
		_w.stop()
		if not list.is_empty():
			_pick(true)
	elif i < current:
		current -= 1


## Quita las tareas de la zona del trono [id].
func remove_zone(id: int) -> void:
	for i in range(list.size() - 1, -1, -1):
		if int(list[i].zone_id) == id:
			remove_at(i)


func has_zone(id: int) -> bool:
	return list.any(func(d: Dictionary) -> bool: return int(d.zone_id) == id)


func has_job(job: SettlerWork.Job) -> bool:
	return list.any(func(d: Dictionary) -> bool: return int(d.job) == int(job))


## La parte del tiempo de cada tarea (0-1), en su orden.
func shares() -> Array[float]:
	var total := 0.0
	for d in list:
		total += float(d.worked)
	var out: Array[float] = []
	for d in list:
		out.append(float(d.worked) / total if total > 0.0 else 0.0)
	return out


func clear() -> void:
	list.clear()
	current = -1
	errand = null
	wanting.clear()
	_skip.clear()
	SettlerTools.clear(_c)


## Lo que se le ha mandado de fuera (SettlerWork.assign, no la jornada): la jornada pasa a ser eso.
func adopt() -> void:
	if not _w.active():
		clear()
		return
	list = [{"job": int(_w.job), "shift": _w.shift, "zone_id": -1, "at": _w.zone, "radius": _w.zone_radius,
		"half": _w.zone_half, "axis": _w.zone_axis, "worked": 0.0}]
	current = 0
	errand = null
	_stint = 0.0
	_skip.clear()


## Si la guardia de noche está en su jornada (duerme de día).
func night_guard() -> bool:
	return list.any(func(d: Dictionary) -> bool:
		return int(d.job) == SettlerWork.Job.GUARD and int(d.shift) == 1)


## Si a la hora [hour] le toca alguna guardia de su jornada.
func guards_at(hour: float) -> bool:
	return list.any(func(d: Dictionary) -> bool:
		return int(d.job) == SettlerWork.Job.GUARD and _guard_on(int(d.shift), hour))


# --- Cada paso --------------------------------------------------------------------------------------

## Cada paso de su Companion (cerca o lejos; SettlerWork.watch).
func tick(delta: float) -> void:
	if list.is_empty() or _c.dead:
		return
	if _w.field:
		if _c.is_field_working() and errand == null:
			_check_tools(delta)
		return
	if _c.mode != Companion.Mode.SETTLE:
		return
	_decay(delta)
	if current < 0 or current >= list.size() or not _w.active():
		_pick(true)
		return
	var duty := list[current]
	if _w.status == SettlerWork.Status.WORKING or _w.status == SettlerWork.Status.AWAY:
		duty.worked = float(duty.worked) + delta
		_stint += delta
	if errand != null:
		return
	var stuck := _w.status in [SettlerWork.Status.NO_TOOL, SettlerWork.Status.NO_CHEST, SettlerWork.Status.CHEST_FULL,
		SettlerWork.Status.BLOCKED, SettlerWork.Status.DONE]
	_stuck = _stuck + delta if stuck else 0.0
	# La guardia, en su turno, antes que nada.
	var hour := _c.solar_hour()
	if int(duty.job) != SettlerWork.Job.GUARD:
		for i in list.size():
			if int(list[i].job) == SettlerWork.Job.GUARD and _guard_on(int(list[i].shift), hour):
				_switch(i)
				return
	elif not _guard_on(int(duty.shift), hour) and list.size() > 1:
		_pick(true)
		return
	# Sin herramienta: a por ella (o a pedirla), aunque no sea su hora de trabajar si está despierto.
	if not _w.sleeps(hour):
		if _check_tools(delta):
			return
		# El cazador que no puede disparar mira de vez en cuando si hay arco o flechas en el cofre de herramientas
		# y, con arco y sin flechas, las pide.
		if SettlerWork._now() >= _bow_check and SettlerTools.wants_bow(_c, _w.job) and _w.at_rest() \
				and _seek_tools(false):
			return
	if _stuck >= STUCK_SWITCH and list.size() > 1:
		_skip[current] = SettlerWork._now() + SKIP_TIME
		_pick(true)
		return
	if list.size() > 1 and _stint >= MIN_STINT and _w.at_rest():
		_review -= delta
		if _review <= 0.0:
			_review = REVIEW
			_pick(false)


func _decay(delta: float) -> void:
	var keep := pow(0.5, delta / SHARE_HALF_LIFE)
	for d in list:
		d.worked = float(d.worked) * keep


static func _guard_on(shift: int, hour: float) -> bool:
	return Villager._is_night(hour) if shift == 1 else not Villager._is_night(hour)


## Elige la tarea (ver arriba). Con [force], cambia aunque la de ahora no pierda por MARGIN.
func _pick(force: bool) -> void:
	if list.is_empty():
		return
	var now := SettlerWork._now()
	var hour := _c.solar_hour()
	var stock := _stock()
	var best := -1
	var best_score := INF
	var here := INF
	for i in list.size():
		var score := _score(i, hour, stock)
		if i == current:
			here = score
		if float(_skip.get(i, 0.0)) > now or (force and i == current and _stuck > 0.0):
			continue
		if score < best_score:
			best = i
			best_score = score
	if best < 0:
		# Todas paradas o fuera de turno: la menos mala que no sea una guardia fuera de turno.
		for i in list.size():
			if is_finite(_score(i, hour, stock)):
				best = i
				break
	if best < 0:
		return
	if best == current and _w.active():
		_stint = 0.0
		return
	if not force and current >= 0 and best_score > here - MARGIN:
		return
	_switch(best)


func _score(i: int, hour: float, stock: Dictionary) -> float:
	var duty := list[i]
	var job := int(duty.job) as SettlerWork.Job
	if job == SettlerWork.Job.GUARD:
		return -1.0 if _guard_on(int(duty.shift), hour) else INF
	var share := shares()[i]
	return _fullness(job, stock) + SHARE_WEIGHT * share


## Lo servida que está la base de lo que da [job] (0: hace mucha falta; 1: de sobra).
func _fullness(job: SettlerWork.Job, stock: Dictionary) -> float:
	match job:
		SettlerWork.Job.FELL:
			return clampf(float(stock.wood) / STOCK_TARGET, 0.0, 1.0)
		SettlerWork.Job.MINE:
			return clampf(float(stock.stone) / STOCK_TARGET, 0.0, 1.0)
		SettlerWork.Job.CLEAR:
			return 0.5
		SettlerWork.Job.HUNT, SettlerWork.Job.FISH, SettlerWork.Job.COOK, SettlerWork.Job.FARM:
			return clampf(float(stock.food_days) / FOOD_DAYS, 0.0, 1.0)
		SettlerWork.Job.WATER:
			return float(stock.water)
		SettlerWork.Job.BUILD:
			return 0.0 if bool(stock.sites) else 1.0
		SettlerWork.Job.SMITH:
			return 0.0 if bool(stock.requests) else 1.0
		SettlerWork.Job.DIG:
			return 0.0 if bool(stock.ground) else 1.0
	return 0.5


## Lo que hay en la base: leña y piedra de los cofres, días de comida, lo lleno de los bebederos (0-1),
## si hay obras sin acabar y si hay herramientas pedidas.
func _stock() -> Dictionary:
	var out := {"wood": 0, "stone": 0, "food_days": FOOD_DAYS, "water": 1.0, "sites": false, "requests": false,
		"ground": false}
	var home := _w.home()
	if not home.is_finite():
		return out
	var tree := _c.get_tree()
	var wood := ItemCatalog.get_item(SettlerWork.WOOD_ID)
	var stone := ItemCatalog.get_item(SettlerWork.STONE_ID)
	for node in tree.get_nodes_in_group(Storage.GROUP):
		var chest := node as Storage
		if chest == null or chest.feeder or chest.inventory == null \
				or chest.global_position.distance_to(home) > SettlerWork.CHEST_REACH:
			continue
		out.wood += chest.inventory.get_item_count(wood)
		out.stone += chest.inventory.get_item_count(stone)
	var settlers: Array[Companion] = []
	var companions := tree.get_first_node_in_group(SettlementCompanions.GROUP) as SettlementCompanions
	if companions != null:
		for c in companions.get_companions():
			if c.mode == Companion.Mode.SETTLE and c.base.is_finite() \
					and (c._terrain.global_transform * c.base).distance_to(home) <= SettlerWork.CHEST_REACH:
				settlers.append(c)
	var supplies := BaseSupplies.gather(tree, settlers)
	if int(supplies.feeders) > 0 or int(supplies.pack_food) > 0:
		out.food_days = float(supplies.food_days)
	if int(supplies.water_capacity) > 0:
		out.water = float(supplies.water) / float(supplies.water_capacity)
	for node in tree.get_nodes_in_group(BlueprintSite.GROUP):
		var site := node as BlueprintSite
		if site != null and SettlerWork._valid(site) and not site.is_complete() \
				and site.get_center().distance_to(home) <= SettlerWork.WORK_RADIUS:
			out.sites = true
			break
	out.requests = not SettlerTools.pending(home, SettlerWork.CHEST_REACH).is_empty()
	out.ground = _ground_near(tree, home)
	return out


## Si hay terreno de calzada o de muralla sin abrir a menos de SettlerWork.WORK_RADIUS m de [home].
static func _ground_near(tree: SceneTree, home: Vector3) -> bool:
	for node in tree.get_nodes_in_group(Road.GROUP):
		var road := node as Road
		if road == null or road.is_queued_for_deletion() or road.finished_pieces() >= road.pieces():
			continue
		var terrain := road.voxel_terrain()
		if terrain == null:
			continue
		for k in road.pieces():
			if road.progress[k] < 1.0 and terrain.to_global(road.nodes[k]).distance_to(home) <= SettlerWork.WORK_RADIUS:
				return true
	return false


## Pasa a la tarea [i]: se la manda a su SettlerWork y mira sus herramientas.
func _switch(i: int) -> void:
	var duty := list[i]
	switching = true
	_w.assign(int(duty.job) as SettlerWork.Job, duty.at, float(duty.radius), int(duty.shift), false,
		duty.get("half", Vector2.ZERO), duty.get("axis", Vector3.ZERO))
	_w.zone_id = int(duty.zone_id)
	switching = false
	current = i
	_stint = 0.0
	_stuck = 0.0
	_review = REVIEW
	_tool_check = TOOL_RECHECK
	errand = null
	_seek_tools()


# --- Herramientas -----------------------------------------------------------------------------------

## Lo que necesita de herramientas para alguna de sus tareas (para quedarse con ellas).
func _keep() -> Array[StringName]:
	var out: Array[StringName] = []
	# En campo va con el jugador: no deja en el cofre nada de lo suyo.
	if _w.field:
		out.assign(SettlerTools.KINDS.keys())
		return out
	for d in list:
		for kind in SettlerTools.keeps_for(int(d.job) as SettlerWork.Job):
			if not out.has(kind):
				out.append(kind)
	return out


## Cada TOOL_RECHECK s, si le falta algo para la tarea de ahora y no está a medias con nada, _seek_tools.
## Al jugador solo se la pide si está parado. True si ha salido a por ella.
func _check_tools(delta: float) -> bool:
	_tool_check -= delta
	if _tool_check > 0.0:
		return false
	_tool_check = TOOL_RECHECK
	var stopped := _w.status == SettlerWork.Status.NO_TOOL or _w.status == SettlerWork.Status.BLOCKED
	if SettlerTools.wished(_c, _w.job).is_empty():
		_update_wanting(SettlerTools.missing(_c, _w.job))
		_settle_request()
		return false
	if not stopped and not _w.at_rest():
		return false
	return _seek_tools(stopped)


## Si a la tarea de ahora le falta herramienta: del cofre de herramientas (yendo a por ella, o al momento
## lejos) o pidiéndola (al jugador, solo con [ask]). True si ha salido a por ella (al cofre o al jugador).
func _seek_tools(ask := true) -> bool:
	var missing := SettlerTools.missing(_c, _w.job)
	var wished := SettlerTools.wished(_c, _w.job)
	_settle_request()
	var home := _w.home()
	var bow := SettlerTools.wants_bow(_c, _w.job)
	if missing.is_empty():
		_update_wanting(missing)
	if (wished.is_empty() and not bow) or not home.is_finite():
		return false
	var chests := SettlerTools.chests(_c.get_tree(), home, _w.chest_reach(), _c.global_position).filter(_w.can_visit)
	var chest := SettlerTools.find_any(chests, wished)
	if chest == null and bow and SettlerWork._now() >= _bow_check:
		# El cazador que no puede disparar: el arco o las flechas que haya en el cofre de herramientas.
		_bow_check = SettlerWork._now() + (ARROW_RECHECK if SettlerTools.lacks_arrows(_c, _w.job) else BOW_RECHECK)
		chest = SettlerTools.find_bow(chests, _c)
	if chest != null:
		if _w._away:
			SettlerTools.swap(_c, chest, wished, _keep(), bow)
			return false
		errand = SettlerErrand.to_chest(_w, chest, wished, _keep(), bow)
		return true
	# En campo no la pide: ya avisa de que está parado (SettlerWork.watch).
	if _w.field:
		return false
	_update_wanting(missing)
	if wanting.is_empty():
		return false
	var kind := wanting[0]
	SettlerTools.request(_c, kind)
	if SettlerTools.smith_near(_c.get_tree(), home, SettlerWork.CHEST_REACH):
		return false
	# Sin herrero, al jugador, si anda por la base y no puede trabajar sin ella (o son las flechas).
	if kind != SettlerTools.ARROW_KIND and (not ask or SettlerTools.ready(_c, _w.job)):
		return false
	var player := _c._player
	if _w._away or player == null or not is_instance_valid(player) or player.global_position.distance_to(home) > ASK_REACH:
		return false
	if SettlerWork._now() - float(_asked.get(kind, -INF)) < ASK_REPEAT:
		return false
	_asked[kind] = SettlerWork._now()
	errand = SettlerErrand.to_player(_w, kind)
	return true


## Lo que le falta y no ha encontrado: las herramientas de [missing] y, al cazador con arco, las flechas.
func _update_wanting(missing: Array[StringName]) -> void:
	wanting = missing.duplicate()
	if SettlerTools.lacks_arrows(_c, _w.job):
		wanting.append(SettlerTools.ARROW_KIND)


## Ha cogido algo del cofre: si aún no puede disparar, que mire ya si lo que le falta está en otro.
func recheck_bow() -> void:
	_bow_check = 0.0


## Lo que pidió ya lo tiene (se lo ha dado el jugador, o lo ha cogido del cofre): ya no lo pide.
func _settle_request() -> void:
	var asked := SettlerTools.asked_by(_c)
	if asked != &"" and SettlerTools.has(_c, asked):
		SettlerTools.clear(_c)


## Ha vuelto del cofre o de hablar con el jugador.
func errand_done() -> void:
	errand = null
	_stuck = 0.0
	var ready := SettlerTools.ready(_c, _w.job)
	# Si puede trabajar sin lo que le falta (o no le cabía en el morral), que no se pase el día yendo al cofre.
	_tool_check = EXTRA_RECHECK if ready else 0.0
	_settle_request()
	if SettlerTools.missing(_c, _w.job).is_empty():
		_update_wanting([])
	elif not ready and list.size() > 1:
		# Sigue sin ella: otra tarea mientras.
		_skip[current] = SettlerWork._now() + SKIP_TIME
		_pick(true)


# --- Guardado ---------------------------------------------------------------------------------------

func save_data() -> Dictionary:
	var out: Array = []
	for d in list:
		var at: Vector3 = d.at
		var half: Vector2 = d.get("half", Vector2.ZERO)
		var axis: Vector3 = d.get("axis", Vector3.ZERO)
		var entry := {"job": int(d.job), "shift": int(d.shift), "zone_id": int(d.zone_id), "radius": float(d.radius),
			"worked": float(d.worked)}
		if at.is_finite():
			entry.at = [at.x, at.y, at.z]
		if half != Vector2.ZERO:
			entry.half = [half.x, half.y]
			entry.axis = [axis.x, axis.y, axis.z]
		out.append(entry)
	return {"list": out, "current": current}


func restore(data: Dictionary) -> void:
	list.clear()
	for raw in data.get("list", []):
		if not raw is Dictionary:
			continue
		var at: Array = raw.get("at", [])
		var half: Array = raw.get("half", [])
		var axis: Array = raw.get("axis", [])
		list.append({"job": int(raw.get("job", 0)), "shift": int(raw.get("shift", 0)),
			"zone_id": int(raw.get("zone_id", -1)), "radius": float(raw.get("radius", -1.0)),
			"at": Vector3(at[0], at[1], at[2]) if at.size() == 3 else Vector3.INF,
			"half": Vector2(half[0], half[1]) if half.size() == 2 else Vector2.ZERO,
			"axis": Vector3(axis[0], axis[1], axis[2]) if axis.size() == 3 else Vector3.ZERO,
			"worked": float(raw.get("worked", 0.0))})
	current = clampi(int(data.get("current", 0)), -1, list.size() - 1)
	if list.is_empty():
		current = -1
