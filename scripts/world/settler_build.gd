class_name SettlerBuild extends SettlerTask

## El colono constructor: levanta las obras (BlueprintSite: los blueprints que el jugador deja
## colocados, y las reparaciones, RepairSite) de su zona. Hace lo que el jugador con la E y el
## martillo: coge de los cofres de la base (de todos, primero de los suyos: _sources) lo que le falta a
## la obra, lo lleva, se lo aporta (BlueprintSite.deposit) y la martillea desde fuera
## (BlueprintSite.work) hasta acabarla; lo que sobra vuelve a uno de los cofres que aceptan su oficio.
## Necesita un martillo en el morral. Si en los cofres no hay nada de lo que falta, se queda parado
## diciendo qué. Varios pueden compartir obra: cada uno
## descuenta lo que ya traen los otros (_hauls). Lo que lleva hecho (gathered) son los bloques
## puestos.
##
## Lejos del jugador hace lo mismo sin moverse: un viaje del cofre a la obra cada TRIP_TIME s y un
## martillazo cada AWAY_HIT s. En campo (SettlerWork.field) usa primero lo de su morral y luego los
## cofres de cerca de la zona; lo que sobra se queda en el morral. Lo que falta a su obra lo piden a
## los que recolectan en campo cerca (demand, SettlerWork.plan_delivery), que lo traen directo a la obra
## y se apuntan en _hauls como uno más.
##
## Sin obra que levantar, si en su zona hay una obra de muralla que espera su terreno
## (Wall.waits_for_ground), lo abre él con el pico (SettlerDig con only_grid); sin pico, lo pide como
## cualquier herramienta (wants_pick, SettlerTools.missing). Ver docs/villagers.md.

enum Phase {SEEK, FETCH, HAUL, HAMMER, RETURN}

## Lo que carga en un viaje (unidades), y a qué distancia de la caja de la obra se pone (m): con
## STAND_REACH de holgura queda siempre a más de CLEAR, sin pisar las celdas del borde (que se tapaba él
## mismo: la obra decía «blocked» y no ponía nada).
const CARRY := 60
const STAND_OFF := 1.3
const STAND_REACH := 0.7
## A mano (at_hand): a entre CLEAR y ARRIVE_NEAR m de la caja en el plano, y no muy por debajo ni por
## encima de ella (BELOW, ABOVE). Ahí aporta y martillea sin ir a su sitio exacto.
const CLEAR := BlueprintSite.BODY_RADIUS + 0.15
const ARRIVE_NEAR := 2.5
const BELOW := 2.5
const ABOVE := 1.0
## Si no llega a su sitio pero está a menos de esto de la caja (el alcance del jugador), martillea
## desde donde está, y desde entonces ese es su sitio.
const FAR_REACH := 8.0
## Su sitio (_pick_spot): tanteos cada SPOT_STEP m alrededor de la caja; si no llega a uno, prueba otro a
## más de SPOT_SPREAD m de los fallidos, hasta MAX_SPOTS; luego deja la obra un rato.
const SPOT_STEP := 2.0
const SPOT_SPREAD := 3.0
const MAX_SPOTS := 4
const HIT_PAUSE := Vector2(0.25, 0.6)
const HIT_SPEED := 1.1
## Lejos: cada cuánto hace un viaje y da un martillazo (s).
const TRIP_TIME := 30.0
const AWAY_HIT := 2.5

## Lo que trae cada uno de camino a una obra (constructores y, en campo, recolectores que se lo
## llevan: SettlerWork.plan_delivery): instance_id del Companion -> {"site": instance_id de la obra,
## "items": {id: cantidad}}.
static var _hauls := {}

var _site: BlueprintSite
## Su sitio junto a _spot_site (en el marco de la obra; INF sin escoger) y los que no ha alcanzado (x, z).
var _spot := Vector3.INF
var _spot_site: BlueprintSite
var _failed: Array[Vector2] = []
var _phase := Phase.SEEK
var _chest: Storage
var _swing_left := 0.0
var _impact_at := -1.0
var _pause_left := 0.0
var _wait_left := 0.0
var _skip := {}
var _trip_left := 0.0
var _hit_left := 0.0
## Lo que falta y no hay en los cofres: {id: cantidad} (para decirlo).
var _short := {}
## El que abre el terreno de una obra de muralla (SettlerDig), y si le hace falta un pico para eso.
var _digger: SettlerDig
var wants_pick := false


func stop() -> void:
	if _digger != null:
		_digger.stop()
	wants_pick = false
	_hauls.erase(c.get_instance_id())
	_site = null
	_spot_site = null
	_swing_left = 0.0


func describe() -> String:
	var what := c.tr("SETTLER_JOB_BUILD")
	match w.status:
		SettlerWork.Status.OFF_HOURS:
			return c.tr("SETTLER_BUILD_OFF") % [what, w.gathered]
		SettlerWork.Status.AWAY:
			return c.tr("SETTLER_BUILD_AWAY") % [what, w.gathered]
	if _site_ok():
		return c.tr("SETTLER_BUILD_WORKING") % [what, _site.get_title(), roundi(_site.progress() * 100.0)]
	return c.tr("SETTLER_BUILD_IDLE") % [what, w.gathered]


# --- Cerca ----------------------------------------------------------------------------------------

func step(delta: float) -> Array:
	if _digger != null and _digger._swing_left > 0.0:
		return _digger._swinging(delta)
	if _swing_left > 0.0:
		_swing_left -= delta
		if _impact_at >= 0.0:
			_impact_at -= delta
			if _impact_at < 0.0:
				_impact()
		return still()
	var hammer := _hammer()
	if hammer == null:
		w.block("SETTLER_NEED_HAMMER")
		return still()
	if not _site_ok():
		_hauls.erase(c.get_instance_id())
		_site = _find_site()
		_phase = Phase.SEEK
		if _site == null:
			# Sin obra: el terreno de una obra de muralla, si espera; si no, lo que le haya quedado en el
			# morral, al cofre.
			var digging := _dig_ground(delta)
			if not digging.is_empty():
				return digging
			if _leftovers() > 0:
				var going := _returning(delta)
				if _phase == Phase.RETURN:
					return going
			w.rest_done()
			return still()
	# Parado (sin material) sigue parado hasta que vuelva a mirar (_decide).
	if _phase != Phase.SEEK or w.status != SettlerWork.Status.BLOCKED:
		w.status = SettlerWork.Status.WORKING
	match _phase:
		Phase.FETCH:
			return _fetching(delta)
		Phase.HAUL:
			return _hauling(delta)
		Phase.HAMMER:
			return _hammering(delta, hammer)
		Phase.RETURN:
			return _returning(delta)
	return _decide(delta)


## Qué toca: martillear si la obra tiene con qué, llevarle lo que ya carga o ir al cofre a por lo que
## falta.
func _decide(delta: float) -> Array:
	_wait_left -= delta
	if _wait_left > 0.0:
		return still()
	w.status = SettlerWork.Status.WORKING
	var problem := _site.work_problem(_bodies())
	if problem == &"" or problem == &"blocked":
		_phase = Phase.HAMMER
		return still()
	if _carrying_for(_site) > 0:
		_phase = Phase.HAUL
		return still()
	var wanted := _wanted(_site)
	if wanted.is_empty():
		# Lo que falta ya lo traen otros.
		_wait_left = SettlerWork.SEEK_EVERY
		return still()
	var from := _sources()
	_chest = null
	_short = {}
	for chest in from:
		for id: StringName in wanted:
			if chest.inventory.get_item_count(ItemCatalog.get_item(id)) > 0:
				_chest = chest
				break
		if _chest != null:
			break
	if _chest == null:
		_short = wanted
		_block_short(from.is_empty() and not w.field)
		_wait_left = SettlerWork.SEEK_EVERY
		return still()
	_phase = Phase.FETCH
	return still()


func _fetching(delta: float) -> Array:
	if not is_instance_valid(_chest) or not _chest.is_inside_tree():
		_phase = Phase.SEEK
		return still()
	match walk(_chest.global_position, SettlerWork.DEPOSIT_REACH, delta, _chest):
		Walk.GOING:
			return [heading, SettlerWork.WALK_SPEED]
		Walk.GAVE_UP:
			_phase = Phase.SEEK
			return still()
	_load(_chest.inventory)
	_phase = Phase.HAUL if _carrying_for(_site) > 0 else Phase.SEEK
	if _phase == Phase.SEEK:
		# No ha podido coger nada (el morral lleno, otro se lo llevó antes): que no vuelva a por ello en
		# cada paso.
		_wait_left = SettlerWork.SEEK_EVERY
	return still()


## Coge de [from] lo que quiere la obra, hasta CARRY, y lo apunta como de camino.
func _load(from: Inventory) -> void:
	var wanted := _wanted(_site)
	var room := CARRY
	var mine := {}
	for id: StringName in wanted:
		if room <= 0:
			break
		var data := ItemCatalog.get_item(id)
		var got := move(from, c.pack, data, mini(int(wanted[id]), room))
		if got > 0:
			mine[id] = got
			room -= got
	if not mine.is_empty():
		_hauls[c.get_instance_id()] = {"site": _site.get_instance_id(), "items": mine}


func _hauling(delta: float) -> Array:
	match _reach_site(delta):
		Walk.GOING:
			return [heading, SettlerWork.WALK_SPEED]
		Walk.GAVE_UP:
			_hauls.erase(c.get_instance_id())
			_skip_site()
			return still()
	_site.deposit(c.pack)
	_hauls.erase(c.get_instance_id())
	_phase = Phase.SEEK
	_wait_left = 0.0
	return still()


func _skip_site() -> void:
	_skip[_site.get_instance_id()] = SettlerWork._now() + SettlerWork.SKIP_TIME
	_site = null
	# Cuando vuelva a ella, con los lados de nuevo por probar.
	_spot_site = null


## Como el jugador: desde el suelo junto a la obra, martillazo tras martillazo, sin importar a qué
## altura vaya lo que pone.
func _hammering(delta: float, hammer: ItemData) -> Array:
	var state := _reach_site(delta)
	if state == Walk.GOING:
		return [heading, SettlerWork.WALK_SPEED]
	if state == Walk.GAVE_UP:
		_skip_site()
		return still()
	var to := _site.get_center() - c.global_position
	c._face(to, delta)
	_pause_left -= delta
	var toward := c._tangent(to)
	if _pause_left > 0.0 or toward == Vector3.ZERO or c.facing().angle_to(toward) > deg_to_rad(30.0):
		return still()
	# Sin nada que poner ahora (falta material, o estorba alguien): a ver qué toca.
	var bodies := _bodies()
	var problem := _site.work_problem(bodies)
	if problem == &"blocked" and _site.work_problem(bodies.filter(func(p: Vector3) -> bool:
			return p != c.global_position)) == &"":
		# El que estorba es él: a otro lado de la obra.
		_spot_failed()
		return still()
	if problem != &"":
		_phase = Phase.SEEK
		_wait_left = 1.0
		return still()
	c.hold_work_tool(hammer)
	var move_data: Dictionary = MeleeMoveset.VERTICAL
	c.play_work(move_data.anim, HIT_SPEED)
	var hit: Vector2 = move_data.hit
	_impact_at = (hit.x + hit.y) * 0.5 / HIT_SPEED
	_swing_left = float(move_data.end) / HIT_SPEED
	c.set_busy(_swing_left)
	_pause_left = c._rng.randf_range(HIT_PAUSE.x, HIT_PAUSE.y) / w.pace()
	return still()


## El martillazo llega: pone lo que toca y suena como poner un bloque.
func _impact() -> void:
	if not _site_ok():
		return
	var site := _site
	# El último bloque retira la obra del árbol: conserva antes el punto donde suena el golpe.
	var point := site.get_center()
	var result := site.work(_bodies())
	_count(site, result, true, point)


## Apunta lo puesto y, acabada la obra, recoge lo que sobra y avisa.
func _count(site: BlueprintSite, result: Dictionary, sound: bool, point := Vector3.ZERO) -> void:
	var placed := int(result["placed"])
	if placed == 0 and not result["finished"]:
		return
	w.gathered += placed
	if sound and placed > 0:
		AudioManager.play_material(&"block_place", result["sound"], point)
	if not result["finished"]:
		return
	var title := site.get_title()
	var leftover := site.take_deposited()
	for id: StringName in leftover:
		c.pack.add_item(ItemCatalog.get_item(id), int(leftover[id]))
	c.notify(c.tr("SETTLER_REPAIR_DONE" if site is RepairSite else "SETTLER_BUILD_DONE") % [who(), title])
	_site = null
	_phase = Phase.RETURN if _leftovers() > 0 else Phase.SEEK


## Lo que le ha sobrado (materiales en el morral), de vuelta al cofre.
func _returning(delta: float) -> Array:
	var data := _leftover_item()
	if data == null:
		_phase = Phase.SEEK
		return still()
	var chest := chest_with_room(chests(SettlerWork.JOB_IDS[SettlerWork.Job.BUILD], true), data)
	if chest == null:
		_phase = Phase.SEEK
		return still()
	_phase = Phase.RETURN
	match walk(chest.global_position, SettlerWork.DEPOSIT_REACH, delta, chest):
		Walk.GOING:
			return [heading, SettlerWork.WALK_SPEED]
		Walk.GAVE_UP:
			_phase = Phase.SEEK
			return still()
	w._store(chest)
	_phase = Phase.SEEK
	return still()


# --- Lejos ----------------------------------------------------------------------------------------

func away(delta: float, _hour: float) -> void:
	_swing_left = 0.0
	if _hammer() == null:
		w.block("SETTLER_NEED_HAMMER")
		return
	if not _site_ok():
		_hauls.erase(c.get_instance_id())
		_site = _find_site()
		if _site == null:
			w.rest_done()
			return
	w.status = SettlerWork.Status.AWAY
	var pace := w.pace()
	_trip_left -= delta * pace
	_hit_left -= delta * pace
	if _trip_left <= 0.0:
		_trip_left = TRIP_TIME
		for chest in _sources():
			_load(chest.inventory)
		_site.deposit(c.pack)
		_hauls.erase(c.get_instance_id())
		# Lo que no haya querido la obra, de vuelta.
		if _leftovers() > 0:
			var data := _leftover_item()
			var chest := chest_with_room(chests(SettlerWork.JOB_IDS[SettlerWork.Job.BUILD], true), data)
			if chest != null:
				w._store(chest)
		if _site.work_problem() == &"missing" and not _wanted(_site).is_empty():
			_short = _wanted(_site)
			_block_short(false)
	if _hit_left <= 0.0:
		_hit_left = AWAY_HIT
		if _site.work_problem() == &"":
			var site := _site
			_count(site, site.work(), false)
			if _leftovers() > 0:
				var data := _leftover_item()
				var chest := chest_with_room(chests(SettlerWork.JOB_IDS[SettlerWork.Job.BUILD], true), data)
				if chest != null:
					w._store(chest)
			_phase = Phase.SEEK


# --- Qué, con qué y dónde -------------------------------------------------------------------------

## De dónde coge el material: de todos los cofres de la base (o, en campo, de los de cerca de la zona),
## no solo de los que aceptan su oficio (eso es dónde deja cada uno lo que saca: la piedra del cantero
## está en el suyo); primero los marcados para el constructor, y de cada grupo, el más cercano.
func _sources() -> Array[Storage]:
	var id: StringName = SettlerWork.JOB_IDS[SettlerWork.Job.BUILD]
	var all := chests()
	var out: Array[Storage] = []
	for chest in all:
		if chest.jobs.has(id):
			out.append(chest)
	for chest in all:
		if not chest.jobs.has(id):
			out.append(chest)
	return out


func _hammer() -> ItemData:
	return best_in_pack(func(data: ItemData) -> float:
		return 1.0 if data.tool_type == ItemData.ToolType.HAMMER else 0.0)


func _site_ok() -> bool:
	return SettlerWork._valid(_site) and not _site.is_complete() and not Wall.waits_for_ground(_site.get_grid_id())


## La obra sin acabar de su zona más cercana a él, o null.
func _find_site() -> BlueprintSite:
	var shape := w.area()
	var best: BlueprintSite
	var best_d := INF
	for node in c.get_tree().get_nodes_in_group(BlueprintSite.GROUP):
		var site := node as BlueprintSite
		if site == null or not SettlerWork._valid(site) or site.is_complete() \
				or float(_skip.get(site.get_instance_id(), 0.0)) > SettlerWork._now():
			continue
		# La obra de una muralla con el terreno sin abrir: aún no se puede levantar.
		if Wall.waits_for_ground(site.get_grid_id()):
			continue
		if not shape.has(site.get_center(), site.get_radius()):
			continue
		var d := site.get_center().distance_to(c.global_position)
		if d < best_d:
			best = site
			best_d = d
	return best


## En campo, lo que falta a su obra y no trae nadie: [la obra, {id: cantidad}], o [] si no tiene obra
## o no le falta nada. Descuenta lo que él lleva encima y lo que traen otros (_hauls).
func demand() -> Array:
	var site := _site if _site_ok() else _find_site()
	if site == null:
		return []
	var need := site.get_missing()
	for id: StringName in need.keys():
		need[id] = int(need[id]) - carried(ItemCatalog.get_item(id))
	for key in _hauls.keys():
		var other := instance_from_id(key) as Companion
		var haul: Dictionary = _hauls[key]
		if other == null or other == c or int(haul.site) != site.get_instance_id():
			continue
		for id: StringName in haul.items:
			if need.has(id):
				need[id] = int(need[id]) - int(haul.items[id])
	for id: StringName in need.keys():
		if int(need[id]) <= 0:
			need.erase(id)
	return [site, need] if not need.is_empty() else []


## Hasta la obra, a aportar o martillear: Walk.THERE si ya la tiene a mano (at_hand) o ha llegado a su
## sitio (_pick_spot), Walk.GOING andando, Walk.GAVE_UP si no llega a ningún lado de ella. El sitio se
## escoge una vez y no se mueve con él: si fuera el punto de la caja más cercano en cada paso, al rodear
## algo se desliza y el camino (Companion.steer) se tira y se vuelve a buscar sin acabar nunca.
func _reach_site(delta: float) -> Walk:
	if _spot_site != _site:
		_spot_site = _site
		_failed.clear()
		_pick_spot()
	if at_hand(_site, c.global_position):
		w._approach_for = null
		return Walk.THERE
	if not _spot.is_finite():
		return Walk.GAVE_UP
	var spot := _site.global_transform * _spot
	var state := walk(spot, STAND_REACH, delta, _site)
	if state != Walk.GAVE_UP:
		return state
	if box_gap(_site, c.global_position) <= FAR_REACH:
		# No llega, pero la tiene al alcance: martillea desde aquí, y aquí vuelve en el siguiente viaje
		# (sin perder otra vez GIVE_UP s en cada martillazo intentando llegar).
		_spot = _site.global_transform.affine_inverse() * c.global_position
		return Walk.THERE
	_spot_failed()
	return Walk.GOING if _spot.is_finite() else Walk.GAVE_UP


## Apunta su sitio como fallido y escoge otro (o ninguno: INF).
func _spot_failed() -> void:
	if _spot.is_finite():
		_failed.append(Vector2(_spot.x, _spot.z))
	_pick_spot()


## Escoge su sitio: de los puntos de alrededor de la caja agrandada STAND_OFF m (el más cercano de la
## caja y uno cada SPOT_STEP m por el borde), el más cercano a él que no esté junto a uno fallido; INF si
## ya ha fallado MAX_SPOTS.
func _pick_spot() -> void:
	_spot = Vector3.INF
	if _site == null or _failed.size() >= MAX_SPOTS:
		return
	var to_local := _site.global_transform.affine_inverse()
	var here := to_local * c.global_position
	var box := _site.get_box().grow(STAND_OFF)
	var nearest := to_local * stand_point_for(_site, c.global_position)
	var points: Array[Vector2] = [Vector2(nearest.x, nearest.z)]
	var corners: Array[Vector2] = [Vector2(box.position.x, box.position.z), Vector2(box.end.x, box.position.z),
		Vector2(box.end.x, box.end.z), Vector2(box.position.x, box.end.z)]
	for k in 4:
		var a := corners[k]
		var b := corners[(k + 1) % 4]
		var steps := maxi(1, ceili(a.distance_to(b) / SPOT_STEP))
		for s in steps:
			points.append(a.lerp(b, float(s) / steps))
	var from := Vector2(here.x, here.z)
	var best_d := INF
	for point in points:
		var near_failed := false
		for failed in _failed:
			if failed.distance_to(point) < SPOT_SPREAD:
				near_failed = true
				break
		var d := point.distance_to(from)
		if not near_failed and d < best_d:
			best_d = d
			_spot = Vector3(point.x, here.y, point.y)


## Lo que hay en el plano de [at] (mundo) a la caja de [site] (0 dentro), o INF si queda más de BELOW m por
## debajo o ABOVE m por encima de ella.
static func box_gap(site: BlueprintSite, at: Vector3) -> float:
	var box := site.get_box()
	var local := site.global_transform.affine_inverse() * at
	if local.y < box.position.y - BELOW or local.y > box.end.y + ABOVE:
		return INF
	var dx := maxf(maxf(box.position.x - local.x, local.x - box.end.x), 0.0)
	var dz := maxf(maxf(box.position.z - local.z, local.z - box.end.z), 0.0)
	return Vector2(dx, dz).length()


## Si quien está en [at] tiene [site] a mano para aportar y martillear: cerca de su caja, sin pisarla.
static func at_hand(site: BlueprintSite, at: Vector3) -> bool:
	var gap := box_gap(site, at)
	return gap >= CLEAR and gap <= ARRIVE_NEAR


## El punto más cercano a [from] (mundo) de la caja de [site] agrandada STAND_OFF m (si está dentro, sale
## por la cara más cercana), a su altura.
static func stand_point_for(site: BlueprintSite, from: Vector3) -> Vector3:
	var frame := site.global_transform
	var box := site.get_box().grow(STAND_OFF)
	var local := frame.affine_inverse() * from
	var p := Vector3(clampf(local.x, box.position.x, box.end.x), local.y, clampf(local.z, box.position.z, box.end.z))
	if local.x > box.position.x and local.x < box.end.x and local.z > box.position.z and local.z < box.end.z:
		var exits := [[local.x - box.position.x, Vector3(box.position.x, local.y, local.z)],
			[box.end.x - local.x, Vector3(box.end.x, local.y, local.z)],
			[local.z - box.position.z, Vector3(local.x, local.y, box.position.z)],
			[box.end.z - local.z, Vector3(local.x, local.y, box.end.z)]]
		var nearest := INF
		for exit in exits:
			if float(exit[0]) < nearest:
				nearest = exit[0]
				p = exit[1]
	return frame * p


## Los pies de quien anda por la obra (el jugador y los compañeros): nada se pone encima de ellos.
func _bodies() -> Array:
	var out := []
	var reach := _site.get_radius() + 3.0
	var middle := _site.get_center()
	for node in c.get_tree().get_nodes_in_group(Companion.GROUP):
		var other := node as Node3D
		if other != null and other.global_position.distance_to(middle) < reach:
			out.append(other.global_position)
	if c._player != null and is_instance_valid(c._player) and c._player.global_position.distance_to(middle) < reach:
		out.append(c._player.global_position)
	return out


## Lo que le falta a [site] y no trae ya otro (id -> cantidad).
func _wanted(site: BlueprintSite) -> Dictionary:
	var out := site.get_missing()
	for key in _hauls.keys():
		var other := instance_from_id(key) as Companion
		if other == null or not is_instance_valid(other) or other.dead or not other.is_inside_tree():
			_hauls.erase(key)
			continue
		var haul: Dictionary = _hauls[key]
		if other == c or int(haul.site) != site.get_instance_id():
			continue
		for id: StringName in haul.items:
			if out.has(id):
				out[id] = int(out[id]) - int(haul.items[id])
				if int(out[id]) <= 0:
					out.erase(id)
	return out


## Lo que lleva en el morral de lo que le falta a [site].
func _carrying_for(site: BlueprintSite) -> int:
	var count := 0
	var missing := site.get_missing()
	for id: StringName in missing:
		count += mini(carried(ItemCatalog.get_item(id)), int(missing[id]))
	return count


## Los materiales que lleva en el morral (lo que sobró de una obra).
func _leftovers() -> int:
	return w._carried()


func _leftover_item() -> ItemData:
	return w._carried_item()


## Parado por lo primero que falta en los cofres («faltan 12 de Madera») o porque no hay cofre.
func _block_short(no_chest: bool) -> void:
	if no_chest:
		w.block("SETTLER_BUILD_NO_CHEST")
		return
	for id: StringName in _short:
		var data := ItemCatalog.get_item(id)
		w.block("SETTLER_BUILD_SHORT", [int(_short[id]), data.get_display_name() if data != null else String(id)])
		return
	w.block("")


## Entre una cosa y otra (SettlerDuties).
func can_switch() -> bool:
	return _phase == Phase.SEEK and (_digger == null or _digger.can_switch())


## Sin obra que levantar: abre a pico el terreno de la obra de muralla de su zona que lo espera (la más
## cercana). [hacia dónde, a qué velocidad], o [] si no hay ninguna o no tiene con qué.
func _dig_ground(delta: float) -> Array:
	var waiting := _waiting_site()
	wants_pick = waiting != null
	if waiting == null:
		if _digger != null:
			_digger.stop()
		return []
	if _digger == null:
		_digger = SettlerDig.new(w)
	var pick := _digger.pick_tool()
	if pick == null:
		w.block("SETTLER_NEED_PICK")
		return still()
	if _digger.only_grid != waiting.get_grid_id():
		_digger.stop()
		_digger.only_grid = waiting.get_grid_id()
	var going := _digger.work_step(delta, pick)
	if going.is_empty():
		return []
	w.status = SettlerWork.Status.WORKING
	return going


## La obra de muralla de su zona, la más cercana, que espera su terreno, o null.
func _waiting_site() -> BlueprintSite:
	var shape := w.area()
	var best: BlueprintSite
	var best_d := INF
	for node in c.get_tree().get_nodes_in_group(BlueprintSite.GROUP):
		var site := node as BlueprintSite
		if site == null or not SettlerWork._valid(site) or site.is_complete() \
				or not Wall.waits_for_ground(site.get_grid_id()) or not shape.has(site.get_center(), site.get_radius()):
			continue
		var d := site.get_center().distance_to(c.global_position)
		if d < best_d:
			best = site
			best_d = d
	return best
