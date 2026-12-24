class_name SettlementCompanions extends Node

## Los aldeanos que se han ido con el jugador (Companion): los que lo acompañan y los que viven en su
## base (colonos, Companion.Mode.SETTLE). Se recluta en la charla (VillagerChat) a quien
## sea de un poblado que se fía bastante (SettlementRelations.RECRUIT_TRUST): el aldeano deja su poblado,
## que ya no lo saca mientras vaya con el jugador (SettlementVillagers), y se lleva su humano. Se guardan
## con la partida (categoría "npc"): su poblado, su vecino (que se vuelve a sacar del plano, como en el
## poblado), si sigue, espera o vive en la base (y dónde la tiene), dónde está (en el marco del
## terreno), lo que lleva, su vida y su trabajo (SettlerWork). Los que mueren (Companion.crush) no vuelven a
## salir en su poblado.
##
## Los que acompañan forman un grupo (hasta MAX) que sigue al jugador en formación: en cuña detrás de él,
## en fila por donde ha pasado o sueltos. Aquí se lleva el rastro del jugador y hacia dónde va, y de ahí
## sale el hueco de cada uno (slot_of). Las órdenes al grupo (GroupCommand: la rueda) pasan por aquí:
## seguid, esperad, atacad, retirada y volved a la base. Ver docs/villagers.md.

enum Formation {WEDGE, FILE, LOOSE}

## Cuántos acompañan a la vez, y cuántos viven en la base.
const MAX := 6
const MAX_SETTLERS := 20
## «A los bancos» en tierra: las bancadas a menos de esto del jugador (m).
const BENCH_RADIUS := 30.0
## Mandados a un sitio (order_goto), a esta distancia (m) uno de otro.
const GOTO_RING := 1.6
const FORMATION_NAMES := {Formation.WEDGE: "GROUP_FORMATION_WEDGE", Formation.FILE: "GROUP_FORMATION_FILE",
	Formation.LOOSE: "GROUP_FORMATION_LOOSE"}
const FORMATION_GLYPHS := {Formation.WEDGE: &"wedge", Formation.FILE: &"file", Formation.LOOSE: &"loose"}
## La cuña: cada fila, ROW m más atrás y SIDE m más abierta; uno solo va a ALONE m, justo detrás.
const ROW := 1.7
const SIDE := 1.3
const ALONE := 2.2
## La fila: cada uno a GAP m del anterior por el rastro, que guarda un punto cada CRUMB m (hasta CRUMBS).
## Un salto del jugador de más de TRAIL_BREAK m (reaparece, viaja) lo empieza de cero.
const GAP := 1.7
const CRUMB := 0.5
const CRUMBS := 48
const TRAIL_BREAK := 20.0
## El rastro como camino (way_behind): se entra en él a menos de TRAIL_JOIN m, y no vale si sube más de
## TRAIL_RISE m en TRAIL_RISE_SPAN puntos (1,5 m de rastro): por ahí se trepa, no se anda.
const TRAIL_JOIN := 12.0
const TRAIL_RISE := 1.2
const TRAIL_RISE_SPAN := 3
## Dos puntos seguidos a más de esto (m): el jugador no anduvo de uno a otro.
const TRAIL_GAP := 2.0
## Hacia dónde va el jugador: de donde estaba HEADING_BACK m atrás a donde está.
const HEADING_BACK := 1.5
## Sueltos: cada uno se para LOOSE_STEP m más lejos que el anterior.
const LOOSE_STEP := 0.6
## Para que la charla (VillagerChat) lo encuentre.
const GROUP := &"settlement_companions"
## Al cargar, los colonos a más de esto (m) del jugador se visten en un hilo (restore_save_data).
const DRESS_NOW := 150.0
## Lo que tarda en volver a la base un colono muerto (s de juego; Companion.is_settler).
const RETURN_TIME := 1200.0

var entity_id := ""
var save_category := "npc"

var _manager: SettlementManager
var _host: Node3D
var _terrain: Node3D
var _player: Node3D
var _villages: Array = []
var _prefabs := {}
var _seed := 1
var _list: Array[Companion] = []
## Los colonos muertos, hasta que vuelven a la base (_come_back): id -> {"left" (s), "village", "entry": como
## los de get_save_data, en su base}.
var _returning := {}
## Cómo va el grupo que acompaña.
var formation := Formation.WEDGE
## Por dónde ha pasado el jugador (marco del terreno, lo último al final) y hacia dónde va (marco del
## terreno; cero si aún no se ha movido).
var _trail := PackedVector3Array()
var _heading := Vector3.ZERO
## Donde está el jugador ahora (marco del terreno): la cabeza del rastro. Los huecos salen de aquí y no de
## la última miga, que va a saltos de CRUMB m (el hueco saltaba, lo alcanzaban, lo pasaban y se daban
## la vuelta: temblaban al andar).
var _here := Vector3.INF
## Los vecinos (SettlementPopulation: "id") que han muerto.
var _dead := {}
## Lo que ha trepado el jugador, para que el grupo suba detrás (CompanionClimb.approach).
var routes := ClimbRoutes.new()
## Las zonas de trabajo de la base, con su cupo (se marcan desde el trono), y sus mojones en el mundo.
var zones := SettlerZones.new()
## Los fuegos de la base, que se mantienen solos.
var fires := preload("res://scripts/world/base_fires.gd").new()
var _markers: ZoneMarkers
## Los colonos de la partida que aún se visten en el hilo ({"entry", "village", "who", "local", "pieces",
## "tool"} y, ya vestidos, "model"), la tarea del hilo y su candado.
var _pending: Array[Dictionary] = []
var _dress_task := -1
var _dress_lock := Mutex.new()


## Como SettlementVillagers.setup.
func setup(manager: SettlementManager, host: Node3D, terrain: Node3D, player: Node3D, field: Dictionary,
		prefabs: Dictionary, cfg: Dictionary) -> void:
	_manager = manager
	_host = host
	_terrain = terrain
	_player = player
	_villages = field.get("villages", [])
	_prefabs = prefabs
	_seed = int(SettlementField.settings(cfg).seed)
	_markers = ZoneMarkers.new()
	_markers.name = "ZoneMarkers"
	add_child(_markers)
	add_to_group(GameManager.SAVEABLE_GROUP)
	add_to_group(GROUP)


## Los de ahora (también el que se está yendo a casa; no los muertos).
func get_companions() -> Array[Companion]:
	var out: Array[Companion] = []
	for c in _list:
		if is_instance_valid(c) and not c.dead:
			out.append(c)
	return out


## Los encargos (los de SettlementManager), para la charla con un compañero.
func quests() -> SettlementQuests:
	return _manager.quests if _manager != null else null


## Si el vecino [id] (SettlementPopulation: "id") va con el jugador, se está yendo o ha muerto: su poblado no
## lo saca.
func has(id: String) -> bool:
	if _dead.has(id) or _returning.has(id):
		return true
	for job in _pending:
		if String(job.who.get("id", "")) == id:
			return true
	for c in _list:
		if not is_instance_valid(c):
			continue
		if c.dead:
			_mourn(c)
		if String(c.resident.get("id", "")) == id:
			return true
	return false


## Si el vecino [id] ha muerto yendo con el jugador.
func is_dead(id: String) -> bool:
	if _dead.has(id):
		return true
	for c in _list:
		if is_instance_valid(c) and c.dead and String(c.resident.get("id", "")) == id:
			return true
	return false


## Si ya van todos los que caben (MAX), sin contar al que se va a casa ni a los colonos.
func is_full() -> bool:
	return party().size() >= MAX


## El grupo: los que acompañan al jugador o lo esperan (sin los que van por un encargo: Companion.ward).
func party() -> Array[Companion]:
	var out: Array[Companion] = []
	for c in get_companions():
		if c.ward == "" and (c.mode == Companion.Mode.FOLLOW or c.mode == Companion.Mode.WAIT):
			out.append(c)
	return out


## Los que siguen al jugador ahora, en el orden de la formación.
func followers() -> Array[Companion]:
	var out: Array[Companion] = []
	for c in _list:
		if is_instance_valid(c) and not c.dead and c.mode == Companion.Mode.FOLLOW:
			out.append(c)
	return out


## El puesto de [c] entre los que siguen (0 el primero), o -1.
func follower_index(c: Companion) -> int:
	return followers().find(c)


# --- Formación ------------------------------------------------------------------------------------

## Los colonos de la partida que se vestían en el hilo: sale uno por fotograma al estar listo.
func _process(_delta: float) -> void:
	if _pending.is_empty():
		return
	if _dress_task < 0:
		CharacterAppearanceRig.warm_materials()
		_dress_task = WorkerThreadPool.add_task(_dress_pending, false, "Settlers")
	_dress_lock.lock()
	var ready := {}
	for job in _pending:
		if job.has("model"):
			ready = job
			break
	if not ready.is_empty():
		_pending.erase(ready)
	_dress_lock.unlock()
	if not ready.is_empty() and _terrain != null and is_instance_valid(_terrain):
		_apply_entry(ready.entry, int(ready.village), ready.who, ready.model,
			_terrain.global_transform * (ready.local as Transform3D))
	if WorkerThreadPool.is_task_completed(_dress_task):
		WorkerThreadPool.wait_for_task_completion(_dress_task)
		_dress_task = -1


## En el hilo: viste a los que esperan, de uno en uno.
func _dress_pending() -> void:
	while true:
		_dress_lock.lock()
		var job := {}
		for pending in _pending:
			if not pending.has("model") and not pending.has("dressing"):
				job = pending
				job.dressing = true
				break
		_dress_lock.unlock()
		if job.is_empty():
			return
		var model := Villager.build_model(job.who, job.pieces, job.tool)
		_dress_lock.lock()
		job.model = model
		_dress_lock.unlock()


## Espera al hilo y suelta lo que estaba por vestir.
func _drop_pending() -> void:
	if _dress_task >= 0:
		WorkerThreadPool.wait_for_task_completion(_dress_task)
		_dress_task = -1
	for job in _pending:
		if job.has("model") and is_instance_valid(job.model):
			(job.model as Node).free()
	_pending.clear()


func _exit_tree() -> void:
	_drop_pending()


func _physics_process(delta: float) -> void:
	if _player == null or not is_instance_valid(_player) or _terrain == null or not is_instance_valid(_terrain):
		return
	_tick_returning(delta)
	routes.update(_player, _terrain, delta)
	zones.tick(delta, get_companions())
	fires.tick(delta, get_companions())
	if _markers != null:
		_markers.update(zones, _terrain, _player, delta)
	var here := _terrain.global_transform.affine_inverse() * _player.global_position
	_here = here
	if _trail.is_empty() or _trail[_trail.size() - 1].distance_to(here) > TRAIL_BREAK:
		_trail = PackedVector3Array([here])
		return
	if _trail[_trail.size() - 1].distance_to(here) >= CRUMB:
		_trail.append(here)
		if _trail.size() > CRUMBS:
			_trail = _trail.slice(_trail.size() - CRUMBS)
	# Cada paso, no solo al dejar una miga: si no, los huecos de la cuña giran a saltos en las curvas.
	var back := _trail_point(HEADING_BACK)
	var up := here.normalized()
	var way := (here - back).slide(up)
	if way.length() > 0.3:
		_heading = way.normalized()


## El hueco de [c] en la formación (mundo), o Vector3.INF si va suelto (o el jugador aún no se ha movido).
func slot_of(c: Companion) -> Vector3:
	if formation == Formation.LOOSE or _heading == Vector3.ZERO or _trail.is_empty():
		return Vector3.INF
	var group := followers()
	var i := group.find(c)
	if i < 0:
		return Vector3.INF
	var to_world := _terrain.global_transform
	if formation == Formation.FILE:
		return to_world * _trail_point(GAP * (i + 1))
	var here := _head()
	var up := here.normalized()
	var back := -(_heading.slide(up)).normalized()
	var right := up.cross(back)
	if group.size() == 1:
		return to_world * (here + back * ALONE)
	@warning_ignore("integer_division")
	var row := i / 2 + 1
	var side := -1.0 if i % 2 == 0 else 1.0
	return to_world * (here + back * ROW * row + right * side * SIDE * row)


## El punto del rastro a [behind] m del jugador (marco del terreno); si el rastro no llega, sigue recto
## hacia atrás.
func _trail_point(behind: float) -> Vector3:
	var last := _head()
	var left := behind
	for i in range(_trail.size() - 1, -1, -1):
		var step := _trail[i].distance_to(last)
		if step >= left:
			return last.lerp(_trail[i], left / step) if step > 0.0 else last
		left -= step
		last = _trail[i]
	var up := last.normalized()
	var back := -(_heading.slide(up))
	return last + (back.normalized() * left if back.length() > 0.01 else Vector3.ZERO)


## Por dónde ha pasado el jugador desde donde lo alcanza un cuerpo que está en [feet] (mundo) hasta donde está
## (marco del terreno): de los puntos del rastro a los que [reaches] (Callable: punto en mundo -> bool) dice
## que se llega derecho, desde el más cercano al jugador. Vacío si a ninguno, si se llega derecho hasta el
## jugador (el rastro no aporta nada) o si por el medio trepó, o apareció en otro sitio.
func way_behind(feet: Vector3, reaches: Callable) -> PackedVector3Array:
	var out := PackedVector3Array()
	var to_world := _terrain.global_transform
	for i in range(_trail.size() - 1, -1, -1):
		# Lo que sube en los últimos TRAIL_RISE_SPAN puntos hacia el jugador.
		var ahead := mini(i + TRAIL_RISE_SPAN, _trail.size() - 1)
		if (_trail[ahead] - _trail[i]).dot(_trail[i].normalized()) > TRAIL_RISE:
			return out
		if i + 1 < _trail.size() and _trail[i].distance_to(_trail[i + 1]) > TRAIL_GAP:
			return out
		var at := to_world * _trail[i]
		if at.distance_to(feet) <= TRAIL_JOIN and reaches.call(at):
			return _trail.slice(i) if i < _trail.size() - 2 else out
	return out


## Donde está el jugador (marco del terreno): _here, o la última miga si aún no se ha tomado.
func _head() -> Vector3:
	return _here if _here.is_finite() else _trail[_trail.size() - 1]


## Sueltos: lo que [c] se para más lejos del jugador que el primero (m).
func loose_margin(c: Companion) -> float:
	return LOOSE_STEP * maxi(follower_index(c), 0)


## Hacia dónde se aparta [c] de los otros del grupo que tiene encima (en el plano, de 0 al borde a 1 o más
## pegado a otro; o cero).
func apart_from(c: Companion, up: Vector3) -> Vector3:
	var push := Vector3.ZERO
	for other in _list:
		if other == c or not is_instance_valid(other) or other.dead or other.mode != Companion.Mode.FOLLOW:
			continue
		var away := (c.global_position - other.global_position).slide(up)
		var d := away.length()
		if d < CompanionFollowing.APART and d > 0.01:
			push += away / d * (1.0 - d / CompanionFollowing.APART)
	# Sin normalizar: crece desde cero al entrar a APART m. Normalizado, rozar el borde ya daba el empujón
	# entero y el rumbo saltaba de un lado a otro al entrar y salir (temblaban al andar juntos).
	return push if push.length() > 0.001 else Vector3.ZERO


# --- Órdenes al grupo ------------------------------------------------------------------------------
# Cada orden va a [who] (los elegidos en la rueda) o, si viene vacío, a todo el grupo.

func _to(who: Array[Companion]) -> Array[Companion]:
	var group := party()
	if who.is_empty():
		return group
	var out: Array[Companion] = []
	for c in who:
		if group.has(c):
			out.append(c)
	return out


## Que sigan los que esperan (y los que se han quedado en un barco sin el jugador: bajan). Cuántos han
## echado a andar.
func order_follow(who: Array[Companion] = []) -> int:
	var count := 0
	for c in _to(who):
		if c.mode == Companion.Mode.WAIT or c.is_held_aboard():
			c.follow()
			count += 1
	return count


## Que esperen aquí los que siguen. Cuántos se quedan.
func order_wait(who: Array[Companion] = []) -> int:
	var count := 0
	for c in _to(who):
		if c.mode == Companion.Mode.FOLLOW:
			c.wait_here()
			count += 1
	return count


## A por [creature]. Cuántos van.
func order_attack(creature: NPCController, who: Array[Companion] = []) -> int:
	var count := 0
	for c in _to(who):
		if c.order_attack(creature):
			count += 1
	return count


## Que vayan a [spot] (mundo; [up], la vertical allí) y esperen allí: uno en el sitio y los demás en
## corro alrededor (GOTO_RING m entre uno y otro; si son muchos, en otro corro más afuera). El que está
## más cerca va al hueco más cercano. Cuántos van.
func order_goto(spot: Vector3, up: Vector3, who: Array[Companion] = []) -> int:
	var group: Array[Companion] = []
	for c in _to(who):
		if not c.dead and c.mode != Companion.Mode.LEAVE:
			group.append(c)
	if group.is_empty():
		return 0
	var spots := goto_spots(spot, up, group.size())
	var count := 0
	for at in spots:
		var best := -1
		var best_d := INF
		for k in group.size():
			var d := group[k].global_position.distance_squared_to(at)
			if d < best_d:
				best = k
				best_d = d
		if group[best].go_to(at):
			count += 1
		group.remove_at(best)
	return count


## Que se pongan con [job] (SettlerWork.Job) en campo alrededor de [spot] (mundo): Companion.field_work.
## Cuántos se ponen.
func order_work(job: SettlerWork.Job, spot: Vector3, who: Array[Companion] = []) -> int:
	var count := 0
	for c in _to(who):
		if c.field_work(job, spot):
			count += 1
	return count


## Los [count] huecos alrededor de [spot] (con la vertical [up]): el sitio mismo y corros de GOTO_RING m.
static func goto_spots(spot: Vector3, up: Vector3, count: int) -> Array[Vector3]:
	var out: Array[Vector3] = [spot]
	var side := up.cross(Vector3.FORWARD if absf(up.dot(Vector3.FORWARD)) < 0.9 else Vector3.RIGHT).normalized()
	var ring := 1
	while out.size() < count:
		var radius := GOTO_RING * ring
		# Caben ~2πr / GOTO_RING en cada corro.
		var room := maxi(int(TAU * radius / GOTO_RING), 1)
		var here := mini(room, count - out.size())
		for k in here:
			out.append(spot + side.rotated(up, TAU * k / here + ring * 0.5) * radius)
		ring += 1
	return out


## Retirada: dejan la pelea y vuelven con el jugador (también los que esperaban). Cuántos.
func order_retreat(who: Array[Companion] = []) -> int:
	var count := 0
	for c in _to(who):
		c.order_retreat()
		if c.mode == Companion.Mode.WAIT:
			c.follow()
		count += 1
	return count


## Vuelven a su base los que la tienen (con el trabajo que dejaron). [cuántos vuelven, cuántos no tienen].
func order_home(who: Array[Companion] = []) -> Array:
	var went := 0
	var homeless := 0
	for c in _to(who):
		if c.return_to_base():
			went += 1
		else:
			homeless += 1
	return [went, homeless]


## A las bancadas (RowingBench): las del barco en el que va el jugador ([ship]) o, en tierra, las de
## a menos de BENCH_RADIUS m de [at]; primero las de remo y las más cercanas. Los que ya van sentados
## en una de ellas se quedan en la suya. [cuántos se sientan, cuántos se quedan sin sitio].
func order_board(at: Vector3, ship: DynamicGridBody, who: Array[Companion] = []) -> Array:
	var group := _to(who)
	var seated := 0
	var left: Array[Companion] = []
	for c in group:
		var b := c.seating.seat()
		if b != null and (ship == null or b.ship() == ship):
			seated += 1
		else:
			left.append(c)
	if left.is_empty():
		return [seated, 0]
	var benches := RowingBench.free_near(get_tree(), at, BENCH_RADIUS, ship)
	# Va primero quien está más cerca de las bancadas.
	if not benches.is_empty():
		var first := benches[0].global_position
		left.sort_custom(func(a: Companion, b: Companion) -> bool:
			return a.global_position.distance_squared_to(first) < b.global_position.distance_squared_to(first))
	var spare := 0
	for c in left:
		var done := false
		while not benches.is_empty() and not done:
			done = c.seating.board(benches.pop_front())
		if done:
			seated += 1
		else:
			spare += 1
	return [seated, spare]


## Pasa a [f].
func set_formation(f: Formation) -> void:
	formation = f


## Pasa a la formación siguiente y la devuelve.
func next_formation() -> Formation:
	formation = ((int(formation) + 1) % Formation.size()) as Formation
	return formation


## Los que viven en la base.
func settler_count() -> int:
	var count := _pending.size() + _returning.size()
	for c in get_companions():
		if c.mode == Companion.Mode.SETTLE:
			count += 1
	return count


func settlers_full() -> bool:
	return settler_count() >= MAX_SETTLERS


## [villager] se va con el jugador: el compañero que lo sustituye, donde estaba y con su humano.
func recruit(villager: Villager) -> Companion:
	var v := villager.village.index
	var who := villager.resident
	var at := villager.global_transform
	var model := villager.leave_with_player()
	villager.queue_free()
	return _add(v, who, model, at, Companion.Mode.FOLLOW)


## Un vecino que va por un encargo (Companion.ward = [ward], el "id" de quien lo pidió): [villager], que se
## va de su poblado como al reclutarlo (la escolta), o [who] del poblado [v] vestido con [model] en [at]
## (mundo; el perdido). En [mode].
func add_ward(ward: String, mode: Companion.Mode, villager: Villager = null, v := -1, who := {},
		model: Node3D = null, at := Transform3D.IDENTITY) -> Companion:
	var c: Companion
	if villager != null:
		c = recruit(villager)
		c.mode = mode
	else:
		c = _add(v, who, model, at, mode)
	c.ward = ward
	return c


## El que va por el encargo de [ward] (Companion.ward), o null.
func ward_of(ward: String) -> Companion:
	for c in get_companions():
		if c.ward == ward:
			return c
	return null


## Las herramientas de todos los oficios, para los colonos de prueba (spawn_settlers con kit).
const KIT: Array[StringName] = [&"stone_axe_01", &"stone_pickaxe_01", &"stone_hammer_01", &"flint_spear",
	&"flint_knife", &"fishing_rod"]


## Para probar (consola `settler`): hasta [count] vecinos de los poblados más cercanos a [at] (mundo) que
## no vayan ya con el jugador se quedan a vivir allí (su base, [at]), de pie alrededor. Con [kit] llevan
## en el morral las herramientas de todos los oficios. El que anda como aldeano por su poblado se va de
## allí. No pasa de MAX_SETTLERS.
func spawn_settlers(count: int, at: Vector3, kit := false) -> Array[Companion]:
	var out: Array[Companion] = []
	count = mini(count, MAX_SETTLERS - settler_count())
	if count <= 0 or _villages.is_empty():
		return out
	var base := _terrain.global_transform.affine_inverse() * at
	var up := base.normalized()
	var order: Array = range(_villages.size())
	order.sort_custom(func(a: int, b: int) -> bool:
		return (_villages[a].center as Vector3).normalized().dot(up) > (_villages[b].center as Vector3).normalized().dot(up))
	var walking := {}
	for node in get_tree().get_nodes_in_group(Villager.GROUP):
		var villager := node as Villager
		if villager != null and not villager.is_queued_for_deletion():
			walking[String(villager.resident.get("id", ""))] = villager
	AppearanceCatalog.categories()
	var world_up := (at - _terrain.global_position).normalized()
	var east := world_up.cross(Vector3.UP if absf(world_up.y) < 0.99 else Vector3.RIGHT).normalized()
	for v: int in order:
		if out.size() >= count:
			break
		for who in SettlementPopulation.residents(_villages[v], v, _prefabs, _seed):
			if out.size() >= count:
				break
			var id := String(who.id)
			if has(id):
				continue
			# En corro alrededor de la base, cada vez un poco más lejos, mirando hacia ella.
			var k := out.size()
			var dir := east.rotated(world_up, k * 2.39996)
			var spot := at + dir * (2.0 + 0.35 * k) + world_up * 0.5
			var forward := -dir
			var place := Transform3D(Basis(world_up.cross(forward), world_up, forward).orthonormalized(), spot)
			var model: Node3D
			var villager := walking.get(id) as Villager
			if villager != null:
				model = villager.leave_with_player()
				villager.queue_free()
			else:
				model = Villager.build_model(who, SettlementVillagers.pieces_of(who), SettlementVillagers.tool_of(who))
			var companion := _add(v, who, model, place, Companion.Mode.FOLLOW)
			companion.settle_here(base)
			if kit:
				for item_id in KIT:
					var data := ItemCatalog.get_item(item_id)
					if data != null:
						companion.pack.add_item(data)
			out.append(companion)
	return out


func _add(v: int, who: Dictionary, model: Node3D, at: Transform3D, mode: Companion.Mode) -> Companion:
	var plan: Dictionary = _villages[v]
	var companion := Companion.new()
	companion.setup(who, v, SettlementPopulation.village_name(v, _seed), _manager.relations, model, _terrain,
		_player, (plan.center as Vector3) * float(plan.ground))
	companion.gravity = float(_host.get("gravity_strength")) if _host.get("gravity_strength") != null else 9.8
	companion.mode = mode
	companion.transform = _host.global_transform.affine_inverse() * at
	track(companion)
	_host.add_child(companion)
	companion.reset_physics_interpolation()
	return companion


## Lleva la cuenta de [companion]: en la lista y, al irse muerto, a los muertos o a los que vuelven (_mourn).
func track(companion: Companion) -> void:
	companion.tree_exiting.connect(func() -> void:
		_list.erase(companion)
		if companion.dead:
			_mourn(companion))
	_list.append(companion)


func get_save_data() -> Dictionary:
	var out: Array = []
	var to_local := _terrain.global_transform.affine_inverse()
	for c in get_companions():
		# El que vuelve a casa ya es del poblado.
		if c.mode == Companion.Mode.LEAVE:
			continue
		var at := to_local * c.save_position()
		var facing := to_local.basis * c.facing()
		var entry := {"village": c.village, "id": String(c.resident.get("id", "")), "mode": int(c.mode),
			"at": [at.x, at.y, at.z], "facing": [facing.x, facing.y, facing.z], "pack": c.pack.get_save_data(),
			"health": c.health.health, "fed": c.meals.fed,
			"watered": c.meals.watered}
		if c.sleep.bed_id != "":
			entry.bed = c.sleep.bed_id
		var bonds := c.bonds.save_data()
		if not bonds.is_empty():
			entry.bonds = bonds
		if c.seating.seat() != null:
			entry.bench = c.seating.seat().entity_id
		if c.ward != "":
			entry.ward = c.ward
		if c.is_going():
			var spot := c.goto_spot()
			entry.goto = [spot.x, spot.y, spot.z]
		if c.is_field_working():
			entry.field_work = c.work.save_data()
		if c.mode == Companion.Mode.SETTLE:
			entry.base = [c.base.x, c.base.y, c.base.z]
			var work := c.work.save_data()
			if not work.is_empty():
				entry.work = work
			if c.life.homing:
				entry.homing = true
		elif c.has_return_base():
			entry.return_base = [c.return_base.x, c.return_base.y, c.return_base.z]
			if not c.return_work.is_empty():
				entry.return_work = c.return_work
		out.append(entry)
	# Los que aún se visten, como venían.
	for job in _pending:
		out.append(job.entry)
	for c in _list:
		if is_instance_valid(c) and c.dead:
			_mourn(c)
	var returning: Array = []
	for id: String in _returning:
		var r: Dictionary = _returning[id]
		returning.append({"id": id, "left": r.left, "village": r.village, "entry": r.entry})
	return {"companions": out, "dead": _dead.keys(), "returning": returning, "formation": int(formation),
		"zones": zones.save_data()}


## Antes de cargar una partida: los de ahora se van (si la partida no trae ninguno, no queda ninguno).
func prepare_restore() -> void:
	_drop_pending()
	for c in get_companions():
		_list.erase(c)
		if c.get_parent() != null:
			c.get_parent().remove_child(c)
		c.queue_free()


## Cada uno donde estaba. Vestir a un humano son ~100 ms: los del grupo y los colonos a menos de
## DRESS_NOW m del jugador se visten aquí mismo; los demás colonos, en un hilo de uno en uno
## (_dress_pending), y salen al estar listos (_process). Mientras, cuentan como colonos y se guardan
## tal cual (_pending).
func restore_save_data(data: Dictionary) -> void:
	prepare_restore()
	_dead.clear()
	for id in data.get("dead", []):
		_dead[str(id)] = true
	_returning.clear()
	for r: Dictionary in data.get("returning", []):
		var v := int(r.get("village", -1))
		if v >= 0 and v < _villages.size() and r.get("entry", null) is Dictionary:
			_returning[str(r.get("id", ""))] = {"left": clampf(float(r.get("left", 0.0)), 0.0, RETURN_TIME),
				"village": v, "entry": r.entry}
	formation = clampi(int(data.get("formation", Formation.WEDGE)), 0, Formation.size() - 1) as Formation
	zones.restore(data.get("zones", []))
	_trail = PackedVector3Array()
	_heading = Vector3.ZERO
	_here = Vector3.INF
	AppearanceCatalog.categories()
	for entry: Dictionary in data.get("companions", []):
		var v := int(entry.get("village", -1))
		if v < 0 or v >= _villages.size():
			continue
		var who := _resident(v, str(entry.get("id", "")))
		if who.is_empty():
			continue
		var raw: Array = entry.get("at", [])
		var facing_raw: Array = entry.get("facing", [])
		if raw.size() != 3:
			continue
		var local := Vector3(raw[0], raw[1], raw[2])
		var up := local.normalized()
		var forward := Vector3(facing_raw[0], facing_raw[1], facing_raw[2]) if facing_raw.size() == 3 \
			else Vector3.FORWARD
		forward = (forward - up * forward.dot(up)).normalized()
		if not forward.is_finite() or forward.is_zero_approx():
			forward = (Vector3.FORWARD - up * up.z).normalized()
		var at := _terrain.global_transform * Transform3D(Basis(up.cross(forward), up, forward), local)
		if int(entry.get("mode", 0)) == Companion.Mode.SETTLE and _player != null and is_instance_valid(_player) \
				and at.origin.distance_to(_player.global_position) > DRESS_NOW:
			_pending.append({"entry": entry, "village": v, "who": who,
				"local": Transform3D(Basis(up.cross(forward), up, forward), local),
				"pieces": SettlementVillagers.pieces_of(who), "tool": SettlementVillagers.tool_of(who)})
			continue
		var model := Villager.build_model(who, SettlementVillagers.pieces_of(who), SettlementVillagers.tool_of(who))
		_apply_entry(entry, v, who, model, at)


## Uno de la partida, ya vestido ([model]), en [at] (mundo) y con lo que traía [entry].
func _apply_entry(entry: Dictionary, v: int, who: Dictionary, model: Node3D, at: Transform3D) -> void:
	var saved_mode := int(entry.get("mode", 0))
	var mode := Companion.Mode.WAIT if saved_mode == Companion.Mode.WAIT else Companion.Mode.FOLLOW
	var companion := _add(v, who, model, at, mode)
	companion.ward = str(entry.get("ward", ""))
	var base_raw: Array = entry.get("base", [])
	if saved_mode == Companion.Mode.SETTLE and base_raw.size() == 3:
		companion.settle_here(Vector3(base_raw[0], base_raw[1], base_raw[2]))
		companion.work.restore(entry.get("work", {}))
		companion.life.homing = bool(entry.get("homing", false))
	var return_raw: Array = entry.get("return_base", [])
	if saved_mode != Companion.Mode.SETTLE and return_raw.size() == 3:
		companion.return_base = Vector3(return_raw[0], return_raw[1], return_raw[2])
		companion.return_work = entry.get("return_work", {})
	if mode == Companion.Mode.WAIT and str(entry.get("bench", "")) != "":
		companion.seating.sit_on_load(str(entry.bench))
	if mode == Companion.Mode.WAIT and entry.has("field_work"):
		companion.work.restore(entry.field_work)
	var goto_raw: Array = entry.get("goto", [])
	if mode == Companion.Mode.WAIT and goto_raw.size() == 3:
		companion.go_to(_terrain.global_transform * Vector3(goto_raw[0], goto_raw[1], goto_raw[2]))
	if entry.has("pack"):
		companion.pack.restore_save_data(entry.pack)
	companion.wounds.restore(float(entry.get("health", -1.0)))
	companion.meals.fed = float(entry.get("fed", SettlerMeals.START_HOURS))
	companion.meals.watered = float(entry.get("watered", SettlerMeals.START_WATER))
	companion.sleep.bed_id = str(entry.get("bed", ""))
	companion.bonds.restore(entry.get("bonds", {}))


## Ha muerto [c]: el que iba con el jugador se pierde (_dead: su poblado no lo vuelve a sacar); el colono
## vuelve a la base a los RETURN_TIME s (_returning).
func _mourn(c: Companion) -> void:
	var id := String(c.resident.get("id", ""))
	if id == "" or _dead.has(id) or _returning.has(id):
		return
	if not c.is_settler():
		_dead[id] = true
		return
	var settled := c.mode == Companion.Mode.SETTLE
	var base: Vector3 = c.base if settled else c.return_base
	var entry := {"village": c.village, "id": id, "mode": int(Companion.Mode.SETTLE),
		"at": [base.x, base.y, base.z], "base": [base.x, base.y, base.z], "health": Companion.MAX_HEALTH}
	var work: Dictionary = c.work.save_data() if settled else c.return_work
	if not work.is_empty():
		entry.work = work
	entry.bed = c.sleep.bed_id
	entry.bonds = c.bonds.save_data()
	for other in get_companions():
		if other != c and other.bonds.mourn(c):
			other.notify(tr("SETTLER_MOURNS") % [String(other.resident.get("name", "")), String(c.resident.get("name", ""))])
	_returning[id] = {"left": RETURN_TIME, "village": c.village, "entry": entry}


## El tiempo de los colonos muertos (solo jugando): al cumplirse, vuelven (_come_back).
func _tick_returning(delta: float) -> void:
	if _returning.is_empty() or GameManager.current_state != GameManager.State.PLAYING:
		return
	for id: String in _returning.keys():
		var r: Dictionary = _returning[id]
		r.left = float(r.left) - delta
		if float(r.left) <= 0.0:
			_returning.erase(id)
			_come_back(r)


## Un colono muerto vuelve a la base: en el petate más cercano a ella o, sin ninguno, en ella; con toda su
## vida, comido y bebido, el morral vacío y su oficio. Se viste en el hilo (_pending) y sale al estar listo.
func _come_back(r: Dictionary) -> void:
	var v := int(r.village)
	if v < 0 or v >= _villages.size():
		return
	var entry: Dictionary = r.entry
	var who := _resident(v, str(entry.get("id", "")))
	var raw: Array = entry.get("at", [])
	if who.is_empty() or raw.size() != 3:
		return
	var frame := _terrain.global_transform
	var local := Vector3(raw[0], raw[1], raw[2])
	var center := frame * local
	var best_distance := Companion.BASE_RADIUS
	for node in get_tree().get_nodes_in_group(Bedroll.GROUP):
		var bed := node as Bedroll
		if bed == null or not bed.is_inside_tree() or bed.is_queued_for_deletion():
			continue
		var d := bed.global_position.distance_to(center)
		if d < best_distance:
			best_distance = d
			local = frame.affine_inverse() * bed.global_position
	var up := local.normalized()
	var forward := (Vector3.FORWARD - up * up.dot(Vector3.FORWARD)).normalized()
	if not forward.is_finite() or forward.is_zero_approx():
		forward = (Vector3.RIGHT - up * up.dot(Vector3.RIGHT)).normalized()
	_pending.append({"entry": entry, "village": v, "who": who,
		"local": Transform3D(Basis(up.cross(forward), up, forward), local),
		"pieces": SettlementVillagers.pieces_of(who), "tool": SettlementVillagers.tool_of(who)})
	for c in get_companions():
		if c.bonds.mourned == String(who.get("name", "")):
			c.bonds.grief = 0.0
	var hotbar: Node = _player.get("hotbar") if _player != null and is_instance_valid(_player) else null
	if hotbar != null:
		hotbar.notify(tr("SETTLER_BACK") % String(who.get("name", "")))


## El vecino [id] del poblado [v], como lo saca su poblado, o {}.
func _resident(v: int, id: String) -> Dictionary:
	for who in SettlementPopulation.residents(_villages[v], v, _prefabs, _seed):
		if String(who.id) == id:
			return who
	return {}
