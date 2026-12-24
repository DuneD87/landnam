class_name SettlementVillagers extends Node

## La gente de los poblados (Villager). Cuando el jugador se acerca a uno con todas sus casas levantadas
## (SettlementManager), el poblado cobra vida (SettlementVillage, con su hoguera, SettlementFire), y sus
## vecinos (SettlementPopulation) salen por cercanía: cada uno aparece donde le toca a esa hora (en su
## lecho de noche, en su puesto en hora de trabajo, en la plaza si no), y solo si ese sitio está a menos de
## NEAR del jugador (NEAR_INSIDE si es dentro de una casa), los más cercanos primero y como mucho
## MAX_PEOPLE a la vez. Se visten en un hilo de fondo, de uno en uno (crear un humano cuesta ~100 ms: en el
## hilo principal sería un tirón por cada uno). Los de fuera no esperan a eso para vivir: salen ya con un
## cuerpo de multitud prestado (Villager.lend) y se ponen el suyo cuando está. Quien queda a más de FAR se
## va, y vuelve a salir donde le toque cuando el jugador se acerca. Así una villa de cien vecinos solo tiene
## en pie a los de alrededor.
## Al alejarse del poblado se va todo el mundo. No se guardan: salen siempre iguales del plano.

const CHECK_INTERVAL := 0.5
## Hasta dónde sale la gente (m): a su sitio de fuera, a uno de dentro de una casa, y cuándo se va.
## Lejos, para que al llegar andando ya estén vestidos del todo.
const NEAR := 220.0
const NEAR_INSIDE := 30.0
const FAR := 260.0
## Los que pueden estar en pie a la vez, entre todos los poblados.
const MAX_PEOPLE := 60
## Un perro por cada tantas casas con gente, y como mucho estos.
const DOG_HOMES := 3
const MAX_DOGS := 6
## Las miradas (CHECK_INTERVAL) que un figurante lleva vestido antes de hacerle su cuerpo de multitud.
const STAND_IN_SETTLE := 3
## Los que pueden estar ajustándose la ropa a la vez (en el WorkerThreadPool): con más no va más deprisa,
## y quien se acerca tendría que esperar detrás de todos los que ya estaban en cola.
const MAX_FITTING := 4
## Salen con la ropa ajustada deprisa (CharacterAppearanceRig.draft_first), y cuando no queda nadie por vestir
## se les termina de ajustar, los más cercanos primero y como mucho estos a la vez.
const MAX_REFINING := 3
## Los que salen con un cuerpo prestado en cada mirada (CHECK_INTERVAL), para no hacerlos todos de golpe.
const APPEAR_AT_ONCE := 10

var _manager: SettlementManager
var _host: Node3D
var _terrain: Node3D
var _player: Node3D
var _villages: Array = []
var _prefabs := {}
var _seed := 1
var _spawn_distance := 300.0
var _despawn_distance := 360.0
## Poblado -> SettlementVillage, los que tienen gente.
var _active := {}
## Poblado -> cuántas veces se ha ido su gente: lo que se esté vistiendo de antes se tira.
var _generation := {}
## Poblado -> sus perros (SettlementAnimal), sueltos mientras tiene vida.
var _dogs := {}
var _dog_jobs: Array[Dictionary] = []
## Poblado -> sus vecinos: {"who" (SettlementPopulation), "state": AWAY (no está), DRESSING (espera a su
## humano para salir) u OUT (con "villager", quizá aún con un cuerpo prestado), "villager" y "queued" (su
## humano está en la cola o vistiéndose)}.
var _roster := {}
enum { AWAY, DRESSING, OUT }
## Por vestir: {"village", "generation", "resident", "pieces"}; y vestidos: [trabajo, humano].
var _jobs: Array = []
var _done: Array = []
## Tareas de ropa de modelos ya retirados. Solo queda el contexto de cada cálculo.
var _retired_fits := {}
var _lock := Mutex.new()
## El que viste. Un hilo suyo y no una tarea del WorkerThreadPool: allí, cada vez que una tarea espera algo
## (una textura por cargar), su hilo se pone con otra de la cola, que era el ajuste de la ropa de otro, y
## vestir a uno costaba más de un segundo en vez de 0,1.
var _dresser: Thread
## Los que se están ajustando la ropa ya en el árbol (sus rigs), y cuántos son, para el hilo (con _lock).
var _fitting: Array[CharacterAppearanceRig] = []
var _fitting_count := 0
## Los que se la están terminando de ajustar.
var _refining: Array[CharacterAppearanceRig] = []
var _timer := 0.0
## La multitud de lejos: los vecinos que aún no tienen cuerpo (lejos, o vistiéndose) se ven de pie en su
## sitio, sin nodo ni esqueleto (CrowdBody en un MultiMesh). Poblado -> {"nodes", "signature"}.
var _crowds := {}
## Vecino ("id") -> [el sitio que se buscó, dónde dio con el suelo o null]; y si va con la malla de lejos.
var _crowd_ground := {}
var _crowd_far := {}
## Los figurantes: un vecino de cada clase (sexo y ropa) que se viste solo para hacer su cuerpo de
## multitud, que luego llevan de lejos todos los de su clase. Clase -> true (pedido), y los que se
## están ajustando: {"model", "rig", "kind", "wait", "asked"}.
var _stand_in_kinds := {}
var _stand_ins: Array = []


## [manager]: el que levanta las casas; [host]: el padre de los aldeanos (el de las grids);
## [field]: Planet.get_settlements(); [cfg]: settlement_settings.
func setup(manager: SettlementManager, host: Node3D, terrain: Node3D, player: Node3D, field: Dictionary,
		prefabs: Dictionary, cfg: Dictionary) -> void:
	_manager = manager
	_host = host
	_terrain = terrain
	_player = player
	_villages = field.get("villages", [])
	_prefabs = prefabs
	cfg = SettlementField.settings(cfg)
	_seed = int(cfg.seed)
	_spawn_distance = float(cfg.villager_distance)
	_despawn_distance = _spawn_distance + 60.0
	if _spawn_distance > 0.0 and not _villages.is_empty():
		# La primera consulta carga materiales y recorre el catálogo en el hilo principal.
		# Hacerla con el planeta evita pagarla al entrar en el primer poblado.
		AppearanceCatalog.categories()
		CharacterAppearanceRig.warm_materials()


func _process(delta: float) -> void:
	CrowdShader.tick(delta)
	if not _retired_fits.is_empty():
		_reap_fits()
	if _player == null or not is_instance_valid(_player) or _terrain == null:
		return
	_timer -= delta
	if _timer <= 0.0:
		_timer = CHECK_INTERVAL
		_update()
		_update_stand_ins()
	for v: int in _active:
		(_active[v] as SettlementVillage).update(delta)
	_lock.lock()
	var ready: Array = _done.pop_front() if not _done.is_empty() else []
	_lock.unlock()
	if not ready.is_empty():
		var t0 := Time.get_ticks_usec()
		_spawn(ready[0], ready[1])
		DebugStats.report_cost(&"aldeanos:salir", Time.get_ticks_usec() - t0)
	elif not _dog_jobs.is_empty():
		_spawn_dog()
	_run_dresser()


## Mantiene en marcha al hilo que viste mientras haya a quién vestir y sitio para otro (MAX_FITTING).
func _run_dresser() -> void:
	for i in range(_fitting.size() - 1, -1, -1):
		if not is_instance_valid(_fitting[i]) or not _fitting[i].is_dressing():
			_fitting.remove_at(i)
	if _dresser != null and not _dresser.is_alive():
		_dresser.wait_to_finish()
		_dresser = null
	_lock.lock()
	_fitting_count = _fitting.size()
	var room := not _jobs.is_empty() and _done.size() + _fitting_count < MAX_FITTING
	_lock.unlock()
	if _dresser == null and room and _manager.animations_ready():
		_dresser = Thread.new()
		_dresser.start(_dress_all, Thread.PRIORITY_LOW)


## Termina de ajustar la ropa de los más cercanos cuando ya no queda nadie por vestir. Cada CHECK_INTERVAL.
func _refine(local: Vector3) -> void:
	for i in range(_refining.size() - 1, -1, -1):
		if not is_instance_valid(_refining[i]) or not _refining[i].is_draft():
			_refining.remove_at(i)
	if _dresser != null or not _fitting.is_empty() or _refining.size() >= MAX_REFINING:
		return
	var rough: Array = []
	for villager in get_villagers():
		var rig := villager._rig
		if rig != null and not rig.is_dressing() and rig.is_draft() and rig not in _refining:
			rough.append([villager.local_position().distance_to(local), rig])
	rough.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	for item: Array in rough.slice(0, MAX_REFINING - _refining.size()):
		(item[1] as CharacterAppearanceRig).refine()
		_refining.append(item[1])


## Da vida a los poblados cercanos con las casas levantadas y se la quita a los lejanos; y en los vivos,
## saca a los vecinos que tocan y retira a los que quedan lejos (_stream).
func _update() -> void:
	var local := _terrain.global_transform.affine_inverse() * _player.global_position
	for v in _villages.size():
		var plan: Dictionary = _villages[v]
		var d := local.distance_to((plan.center as Vector3) * float(plan.ground))
		if _active.has(v):
			if d > _despawn_distance:
				_leave(v)
		elif d < _spawn_distance and _manager.village_ready(v):
			_arrive(v)
	_stream(local)
	_refine(local)


## Los vecinos por cercanía al jugador en [local] (marco del terreno): fuera los que se han alejado, y los
## que tocan, los más cercanos primero y hasta MAX_PEOPLE: a la cola de vestir y, si hay cuerpo que
## prestarles, ya a vivir (_appear).
func _stream(local: Vector3) -> void:
	var people := 0
	var appeared := 0
	var wanted: Array = []
	for v: int in _roster:
		var village: SettlementVillage = _active[v]
		for entry: Dictionary in _roster[v]:
			match int(entry.state):
				OUT:
					# Sin tipo hasta comprobarlo: otro (el rescate al aceptarse, la consola) puede haberlo quitado.
					if not is_instance_valid(entry.villager):
						entry.state = AWAY
						entry.villager = null
						continue
					var villager: Villager = entry.villager
					if villager.local_position().distance_to(local) > FAR and villager.act != Villager.Act.CHAT:
						# Que suelte la puerta si la estaba cruzando, o se quedaría abierta.
						villager._abort_leg()
						village.villagers.erase(villager)
						_retire(villager)
						entry.state = AWAY
						entry.villager = null
					else:
						people += 1
						if villager.wants_figure():
							villager.lend(CrowdBody.stand_in(String(entry.who.id), CrowdBody.kind_of(entry.who)))
				DRESSING:
					people += 1
					if appeared < APPEAR_AT_ONCE and _appear(v, entry):
						appeared += 1
				AWAY:
					if _manager.absent(String(entry.who.id)):
						continue
					var spot := Villager.spawn_point(entry.who, village)
					var d := (spot.at as Vector3).distance_to(local)
					if d < (NEAR_INSIDE if spot.inside else NEAR):
						wanted.append([d, v, entry])
	wanted.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	_lock.lock()
	# Al sobrevolar la plaza podemos haber dejado atrás toda la cola antes
	# de salir del radio del poblado. No empezar a vestir a esos vecinos.
	for i in range(_jobs.size() - 1, -1, -1):
		var job: Dictionary = _jobs[i]
		if job.has("stand_in"):
			continue
		var entry: Dictionary = job.entry
		job.distance = _distance_of(entry, _active[job.village], local)
		if job.distance > FAR or int(entry.state) == AWAY:
			if int(entry.state) == DRESSING:
				people -= 1
				entry.state = AWAY
			entry.queued = false
			_jobs.remove_at(i)
	for item: Array in wanted:
		if people >= MAX_PEOPLE:
			break
		var entry: Dictionary = item[2]
		entry.state = DRESSING
		people += 1
		# Puede seguir vistiéndose de antes de irse.
		if not entry.get("queued", false):
			entry.queued = true
			_jobs.append({"village": item[1], "generation": int(_generation.get(item[1], 0)), "resident": entry.who,
				"pieces": pieces_of(entry.who), "tool": tool_of(entry.who), "entry": entry, "distance": item[0]})
	# Lo que espera, también por cercanía: el que se acerca pasa delante.
	_jobs.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a.distance) < float(b.distance))
	_lock.unlock()
	for item: Array in wanted:
		if appeared >= APPEAR_AT_ONCE:
			break
		if int(item[2].state) == DRESSING and _appear(item[1], item[2]):
			appeared += 1
	# Las figuras, después: quien acaba de salir ya no lleva la suya.
	for v: int in _roster:
		_update_crowd(v)


## Lo lejos que está del jugador ([local]) el vecino de [entry]: donde anda, o donde saldría.
static func _distance_of(entry: Dictionary, village: SettlementVillage, local: Vector3) -> float:
	if int(entry.state) == OUT and is_instance_valid(entry.villager):
		return (entry.villager as Villager).local_position().distance_to(local)
	return (Villager.spawn_point(entry.who, village).at as Vector3).distance_to(local)


## El vecino de [entry] sale ya con un cuerpo prestado, sin esperar a su humano. Falso si ahora estaría
## dentro de una casa (tumbado, casi siempre: la multitud no sabe), si aún no hay cuerpo que prestarle o si
## el terreno no tiene todavía colisión donde sale.
func _appear(v: int, entry: Dictionary) -> bool:
	var village: SettlementVillage = _active[v]
	var pose := Villager.spawn_pose(entry.who, village)
	if pose.inside:
		return false
	var id := String(entry.who.id)
	var body := CrowdBody.stand_in(id, CrowdBody.kind_of(entry.who))
	# De cerca, solo con el suyo: se le vería cambiar de cara. El suyo tarda poco (draft_first).
	if body != CrowdBody.own(id) and _too_close(pose.at):
		return false
	if body == null or _ground_at(id, pose.at) == null:
		return false
	var t0 := Time.get_ticks_usec()
	var villager := Villager.new()
	villager.setup(entry.who, village)
	village.villagers.append(villager)
	_host.add_child(villager)
	villager.lend(body, true)
	entry.state = OUT
	entry.villager = villager
	DebugStats.report_cost(&"aldeanos:aparecer", Time.get_ticks_usec() - t0)
	return true


## Si en [at] (marco del terreno) se notaría que alguien lleva el cuerpo de otro.
func _too_close(at: Vector3) -> bool:
	return at.distance_to(_terrain.to_local(_player.global_position)) < Villager.UNNOTICED


## El suelo de verdad bajo el sitio [at] del vecino [id] (marco del terreno; el del plano puede quedar algo
## por encima o por debajo), o null si no se encuentra. Se busca una vez por sitio.
func _ground_at(id: String, at: Vector3) -> Variant:
	var known: Array = _crowd_ground.get(id, [])
	if known.is_empty() or known[0] != at or known[1] == null:
		var frame := _terrain.global_transform
		var above := at.normalized()
		var hit := {}
		if _host.is_inside_tree():
			hit = _host.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(
				frame * (at + above * 4.0), frame * (at - above * 8.0), 1))
		known = [at, frame.affine_inverse() * (hit.position as Vector3) if not hit.is_empty() else null]
		_crowd_ground[id] = known
	return known[1]


## La multitud del poblado [v]: una figura por vecino sin cuerpo que ahora estaría fuera, en su sitio
## (Villager.spawn_pose) y con el cuerpo de multitud suyo o de uno de su clase. Solo se rehace si cambia.
func _update_crowd(v: int) -> void:
	var t0 := Time.get_ticks_usec()
	_rebuild_crowd(v)
	DebugStats.report_cost(&"aldeanos:multitud", Time.get_ticks_usec() - t0)


func _rebuild_crowd(v: int) -> void:
	var village: SettlementVillage = _active.get(v)
	if village == null:
		return
	var frame := _terrain.global_transform
	var local := frame.affine_inverse() * _player.global_position
	var figures: Array = []
	var signature := 0
	for entry: Dictionary in _roster.get(v, []):
		if int(entry.state) == OUT or _manager.absent(String(entry.who.id)):
			continue
		var pose := Villager.spawn_pose(entry.who, village)
		if pose.inside:
			continue
		var id := String(entry.who.id)
		var kind := CrowdBody.kind_of(entry.who)
		var body := CrowdBody.borrow(id, kind)
		if body == null:
			_ask_stand_in(v, entry.who, kind)
			continue
		if body != CrowdBody.own(id) and _too_close(pose.at):
			continue
		var ground: Variant = _ground_at(id, pose.at)
		if ground == null:
			continue
		# Lejos, con la malla más ligera del cuerpo.
		var far := (ground as Vector3).distance_to(local) > CrowdBody.DISTANT_REACH + (0.0 if _crowd_far.get(id, false) else 6.0)
		_crowd_far[id] = far
		figures.append([body, ground, pose.forward, pose.clip, id, far])
		signature = hash([signature, body.get_instance_id(), ground, pose.clip, id, far])
	var crowd: Dictionary = _crowds.get(v, {})
	if not crowd.is_empty() and int(crowd.signature) == signature:
		return
	_free_crowd(v)
	if figures.is_empty():
		return
	var up := village.center.normalized()
	var east := up.cross(Vector3.UP if absf(up.y) < 0.99 else Vector3.RIGHT).normalized()
	var origin := Transform3D(Basis(east, up, east.cross(up)), village.center)
	var by_body := {}
	for figure: Array in figures:
		(by_body.get_or_add([figure[0], figure[5]], []) as Array).append(figure)
	var nodes: Array[Node3D] = []
	for key: Array in by_body:
		var body: CrowdBody = key[0]
		var group: Array = by_body[key]
		var node := body.instance(group.size(), key[1])
		var bounds := AABB()
		for i in group.size():
			var at: Vector3 = group[i][1]
			var y := at.normalized()
			var forward: Vector3 = group[i][2]
			if forward == Vector3.ZERO:
				forward = Villager._tangent(village.center - at, at)
			if forward == Vector3.ZERO:
				forward = y.cross(Vector3.RIGHT).normalized()
			var placed := origin.affine_inverse() * Transform3D(Basis(y.cross(forward), y, forward), at)
			node.multimesh.set_instance_transform(i, placed)
			# Cada uno por su punto del clip.
			node.multimesh.set_instance_custom_data(i, CrowdClips.params(group[i][3], 1.0, (hash(group[i][4]) % 997) * 0.01))
			var box := AABB(placed.origin + CrowdBody.BOUNDS.position, CrowdBody.BOUNDS.size)
			bounds = box if i == 0 else bounds.merge(box)
		node.multimesh.custom_aabb = bounds
		node.name = "SettlementCrowd_%d_%d" % [v, nodes.size()]
		node.transform = _host.global_transform.affine_inverse() * frame * origin
		_host.add_child(node)
		nodes.append(node)
	_crowds[v] = {"nodes": nodes, "signature": signature}


func _free_crowd(v: int) -> void:
	for node: Node3D in _crowds.get(v, {}).get("nodes", []):
		if is_instance_valid(node):
			node.queue_free()
	_crowds.erase(v)


## Pide un figurante de la clase [kind] (como [who]), si no hay ya un cuerpo de esa clase ni se ha pedido:
## se viste en la cola de todos, el último.
func _ask_stand_in(v: int, who: Dictionary, kind: String) -> void:
	if _stand_in_kinds.has(kind) or CrowdBody.has_kind(kind):
		return
	_stand_in_kinds[kind] = true
	_lock.lock()
	_jobs.append({"village": v, "generation": int(_generation.get(v, 0)), "resident": who, "pieces": pieces_of(who),
		"tool": "", "distance": 1.0e9, "stand_in": kind})
	_lock.unlock()


## Los figurantes ya vestidos: cuando acaba el ajuste de su ropa se les hace el cuerpo de multitud
## (HumanMerge, en su hilo) y se van.
func _update_stand_ins() -> void:
	var t0 := Time.get_ticks_usec()
	_pick_stand_ins()
	DebugStats.report_cost(&"aldeanos:figurantes", Time.get_ticks_usec() - t0)


func _pick_stand_ins() -> void:
	HumanMerge.pump()
	for stand_in: Dictionary in _stand_ins.duplicate():
		var model: Node3D = stand_in.model
		var rig: CharacterAppearanceRig = stand_in.rig
		if not stand_in.asked:
			if rig != null and rig.is_dressing():
				stand_in.wait = 0
				continue
			stand_in.wait += 1
			if stand_in.wait < STAND_IN_SETTLE:
				continue
			var job := HumanMerge.gather(model)
			if job.is_empty():
				_stand_ins.erase(stand_in)
				model.queue_free()
				continue
			job.far_only = true
			job.close = not CrowdBody.has_close(stand_in.kind)
			HumanMerge.request(model.get_instance_id(), job)
			stand_in.asked = true
			continue
		var result: Variant = HumanMerge.take(model.get_instance_id())
		if result == null:
			continue
		if not (result as Dictionary).is_empty():
			var body := HumanMerge.crowd(result)
			if body != null:
				body.kind = stand_in.kind
				CrowdBody.remember("kind:" + String(stand_in.kind), body)
		_stand_ins.erase(stand_in)
		model.queue_free()


## El poblado [v] se llena: sus vecinos, por vestir.
func _arrive(v: int) -> void:
	var village := SettlementVillage.new(v, _villages[v], _prefabs, _terrain)
	village.door_of = _manager.door_of.bind(v)
	village.nav = _manager.nav_of(v)
	village.player = _player
	village.name = SettlementPopulation.village_name(v, _seed)
	village.relations = _manager.relations
	village.trade = _manager.trade
	village.quests = _manager.quests
	village.deaths = _manager.deaths
	village.neighbour = _neighbour(v, village.center)
	_active[v] = village
	var fire := SettlementFire.new()
	fire.name = "SettlementFire_%d" % v
	var up := village.center.normalized()
	var east := up.cross(Vector3.UP if absf(up.y) < 0.99 else Vector3.RIGHT).normalized()
	fire.transform = _host.global_transform.affine_inverse() * _terrain.global_transform \
		* Transform3D(Basis(east, up, east.cross(up)), village.center)
	_host.add_child(fire)
	village.fire = fire
	village.add_benches(_host)
	var away := _manager.quests.away_ids()
	var roster: Array = []
	for who in SettlementPopulation.residents(_villages[v], v, _prefabs, _seed):
		# Su casa ya es del jugador (la ha tocado): ahí no vive nadie. Ni quien se ha ido con él, ni el que
		# anda perdido en el monte (un encargo de rescate).
		if not village.homes.has(who.home) or not _manager.is_settled(v, who.home) \
				or _manager.get_companions().has(String(who.id)) or away.has(String(who.id)):
			continue
		roster.append({"who": who, "state": AWAY, "villager": null, "queued": false})
	_roster[v] = roster
	_dogs[v] = []
	_queue_dogs(v, village)


## Los perros del poblado [v]: uno por cada DOG_HOMES casas con gente (hasta MAX_DOGS), que van de la
## plaza a la puerta de las casas.
func _queue_dogs(v: int, village: SettlementVillage) -> void:
	var spots := PackedVector3Array()
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([_seed, v, "dogs"])
	for i in 6:
		spots.append(village.plaza_spot(rng))
	for b: int in village.homes:
		spots.append(village.homes[b].outside as Vector3)
	for i in clampi(village.homes.size() / DOG_HOMES, 1, MAX_DOGS):
		var kind: StringName = SettlementAnimal.DOGS[rng.randi() % SettlementAnimal.DOGS.size()]
		_dog_jobs.append({"v": v, "kind": kind, "at": spots[rng.randi() % spots.size()],
			"seed": hash([_seed, v, "dog", i]), "spots": spots})


## Un modelo por fotograma y solo si no acaba de salir un vecino.
func _spawn_dog() -> void:
	var job: Dictionary = _dog_jobs.front()
	if not _manager.scene_ready(SettlementAnimal.SPECIES[job.kind].scene):
		return
	_dog_jobs.pop_front()
	var dog := SettlementAnimal.create(job.kind, job.at, _terrain, job.seed, Transform3D.IDENTITY,
		Vector2.ZERO, job.spots)
	if dog != null:
		if _active.has(job.v):
			dog.nav = (_active[job.v] as SettlementVillage).nav
		_host.add_child(dog)
		_dogs[job.v].append(dog)


## Lo que viste [who] (SettlementPopulation.residents), para Villager.build_model: [ruta de la escena, si
## tapa el pelo] por pieza.
static func pieces_of(who: Dictionary) -> Array:
	var pieces: Array = []
	for id in who.get("outfit", []):
		var item := ItemCatalog.get_item(StringName(id))
		if item != null and item.scene_path != "":
			pieces.append([item.scene_path, item.armor_slot == ItemData.ArmorSlot.HEAD])
	return pieces


## La escena de la herramienta de [who], o "".
static func tool_of(who: Dictionary) -> String:
	var job: Dictionary = who.get("job", {})
	if not job.has("tool"):
		return ""
	var item := ItemCatalog.get_item(StringName(job.tool))
	return item.scene_path if item != null else ""


## El poblado más cercano a [v] (SettlementVillage.neighbour), de lo que hablan sus vecinos.
func _neighbour(v: int, center: Vector3) -> Dictionary:
	var best := -1
	var best_distance := INF
	for o in _villages.size():
		if o == v:
			continue
		var plan: Dictionary = _villages[o]
		var d := center.distance_to((plan.center as Vector3) * float(plan.ground))
		if d < best_distance:
			best = o
			best_distance = d
	if best < 0:
		return {}
	var there: Vector3 = (_villages[best].center as Vector3) * float(_villages[best].ground)
	var up := center.normalized()
	return {"name": SettlementPopulation.village_name(best, _seed), "toward": (there - center).slide(up).normalized(),
		"distance": best_distance}


## Al salir deprisa puede seguir ajustándose la ropa. La escena se quita ahora y
## recogemos cada cálculo cuando termine, sin esperar en NOTIFICATION_PREDELETE.
func _retire(villager: Villager) -> void:
	var rig := villager._rig
	if is_instance_valid(rig) and villager.is_ancestor_of(rig):
		_retired_fits.merge(rig.detach_fits_for_disposal())
	villager.queue_free()


func _reap_fits(shutdown := false) -> void:
	for task: int in _retired_fits.keys():
		if shutdown or WorkerThreadPool.is_task_completed(task):
			WorkerThreadPool.wait_for_task_completion(task)
			_retired_fits.erase(task)


## El jugador se ha ido: su gente también, y lo que quedaba por vestir.
func _leave(v: int) -> void:
	var village: SettlementVillage = _active[v]
	_active.erase(v)
	_generation[v] = int(_generation.get(v, 0)) + 1
	for villager in village.villagers:
		if is_instance_valid(villager):
			_retire(villager)
	village.villagers.clear()
	_roster.erase(v)
	_dog_jobs = _dog_jobs.filter(func(job: Dictionary) -> bool: return job.v != v)
	for dog: SettlementAnimal in _dogs.get(v, []):
		if is_instance_valid(dog):
			dog.queue_free()
	_dogs.erase(v)
	if village.fire != null and is_instance_valid(village.fire):
		village.fire.queue_free()
	village.drop_benches()
	_free_crowd(v)
	_lock.lock()
	# El figurante que esperaba en su cola se vuelve a pedir cuando haga falta.
	for job: Dictionary in _jobs:
		if job.village == v and job.has("stand_in"):
			_stand_in_kinds.erase(job.stand_in)
	_jobs = _jobs.filter(func(job: Dictionary) -> bool: return job.village != v)
	_lock.unlock()


## En el hilo: viste a los que esperan, de uno en uno, mientras quede sitio (MAX_FITTING).
func _dress_all() -> void:
	while true:
		_lock.lock()
		var room := not _jobs.is_empty() and _done.size() + _fitting_count < MAX_FITTING
		var job: Dictionary = _jobs.pop_front() if room else {}
		_lock.unlock()
		if job.is_empty():
			return
		var model := Villager.build_model(job.resident, job.pieces, job.tool, {}, true)
		_lock.lock()
		_done.append([job, model])
		_lock.unlock()


func _spawn(job: Dictionary, model: Node3D) -> void:
	var village: SettlementVillage = _active.get(job.village)
	var current := village != null and int(job.generation) == int(_generation.get(job.village, 0))
	if job.has("stand_in") and current:
		# Un figurante: no sale; se queda oculto mientras se le ajusta la ropa (_update_stand_ins).
		model.visible = false
		add_child(model)
		_stand_ins.append({"model": model, "rig": model.get_node_or_null("AppearanceRig"), "kind": job.stand_in,
			"wait": 0, "asked": false})
		_count_fitting(model)
		return
	if job.has("entry"):
		job.entry.queued = false
	# Puede llegar tarde incluso después de salir y volver a entrar en el mismo poblado.
	var discard := not current or _manager.absent(String(job.resident.id))
	if not discard and int(job.entry.state) == OUT:
		# Ya vive, con un cuerpo prestado: el suyo.
		if is_instance_valid(job.entry.villager) and (job.entry.villager as Villager)._model == null:
			(job.entry.villager as Villager).wear(model)
			_count_fitting(model)
			return
		discard = true
	elif not discard:
		# El hilo ya lo estaba vistiendo cuando se recortó la cola.
		var spot := Villager.spawn_point(job.resident, village)
		discard = int(job.entry.state) == AWAY \
			or (spot.at as Vector3).distance_to(_terrain.to_local(_player.global_position)) > FAR
	if discard:
		if job.has("stand_in"):
			_stand_in_kinds.erase(job.stand_in)
		var rig := model.get_node_or_null("AppearanceRig") as CharacterAppearanceRig
		if rig != null:
			_retired_fits.merge(rig.detach_fits_for_disposal())
		model.free()
		if job.has("entry") and int(job.entry.state) == DRESSING:
			job.entry.state = AWAY
		return
	var villager := Villager.new()
	villager.setup(job.resident, village, model)
	village.villagers.append(villager)
	_host.add_child(villager)
	_count_fitting(model)
	if job.has("entry"):
		job.entry.state = OUT
		job.entry.villager = villager
	# Su figura de multitud se va en el mismo fotograma.
	_update_crowd(job.village)


## [model] acaba de entrar en el árbol: cuenta entre los que se ajustan la ropa hasta que acabe.
func _count_fitting(model: Node3D) -> void:
	var rig := model.get_node_or_null("AppearanceRig") as CharacterAppearanceRig
	if rig == null or not rig.is_dressing():
		return
	_fitting.append(rig)
	_lock.lock()
	_fitting_count = _fitting.size()
	_lock.unlock()


## Los aldeanos de ahora (para la consola y las pruebas).
func get_villagers() -> Array[Villager]:
	var out: Array[Villager] = []
	for v: int in _active:
		for villager in (_active[v] as SettlementVillage).villagers:
			if is_instance_valid(villager):
				out.append(villager)
	return out


## El plano del poblado [v] se ha rehecho (SettlementManager.nav_of): sus vecinos y sus perros siguen por él.
func nav_changed(v: int) -> void:
	if not _active.has(v):
		return
	(_active[v] as SettlementVillage).nav = _manager.nav_of(v)
	for dog: SettlementAnimal in _dogs.get(v, []):
		if is_instance_valid(dog):
			dog.nav = (_active[v] as SettlementVillage).nav


## El poblado [v] si tiene gente ahora, o null.
func village(v: int) -> SettlementVillage:
	return _active.get(v)


## Cuántos quedan por vestir o por aparecer.
func pending() -> int:
	_lock.lock()
	var count := _jobs.size() + _done.size()
	_lock.unlock()
	return count + (1 if _dresser != null else 0) + _dog_jobs.size()


## Se va todo el mundo (al cargar una partida): lo que se esté vistiendo se tira al acabar.
func clear() -> void:
	for v: int in _active.keys():
		_leave(v)


func _exit_tree() -> void:
	# Cerrar la escena en medio de la villa no debe vestir a toda la cola.
	_lock.lock()
	_jobs.clear()
	_lock.unlock()
	HumanMerge.shutdown()
	if _dresser != null:
		# Al vestir, el hilo puede pedir datos al servidor de render. Durante
		# el cierre ya no hay fotogramas que atiendan esa cola.
		while _dresser.is_alive():
			RenderingServer.force_sync()
			OS.delay_msec(1)
		_dresser.wait_to_finish()
		_dresser = null
	for ready: Array in _done:
		(ready[1] as Node).free()
	_done.clear()
	_reap_fits(true)
