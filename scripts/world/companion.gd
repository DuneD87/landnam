class_name Companion extends CompanionBody

## Un aldeano que se ha ido con el jugador (SettlementCompanions): lleva el humano que tenía en su
## poblado y anda por el mundo con física, con la gravedad del planeta. Sigue al jugador, lo espera donde
## se le diga, vuelve a casa o se queda a vivir donde está (SETTLE: es un colono de la base). Si no sale de
## donde está, o se queda muy atrás, aparece detrás del jugador. Se le habla como a un aldeano
## (VillagerChat).
##
## Aquí están su modo, las órdenes que se le dan y el orden en que se decide cada paso (_step). Lo que sabe
## hacer lo lleva cada pieza (CompanionPart): pelear (CompanionFight, con CompanionHands, CompanionBow y
## CompanionDefense), encajar y morir (CompanionWounds, CompanionDeath), ir con el jugador
## (CompanionFollowing, CompanionClimb), pasar puertas y murallas (CompanionDoors, CompanionTrips),
## apartarse de un árbol que cae (CompanionFalls), sentarse (CompanionSeating) y vivir en la base
## (CompanionLife, CompanionSleep, CompanionChurch). Su trabajo, SettlerWork. Moverse, nadar, buscar camino
## e ir en barco, CompanionBody. Ver docs/villagers.md.

enum Mode {FOLLOW, WAIT, LEAVE, SETTLE}
const GROUP := &"companion"
const SettlerLeisure := preload("res://scripts/world/settler_leisure.gd")
const SettlerBonds := preload("res://scripts/world/settler_bonds.gd")
const SettlerWarmth := preload("res://scripts/world/settler_warmth.gd")
## Al paso, al trote desde JOG_FROM m de lo que persigue, corriendo desde RUN_FROM y a la carrera desde
## SPRINT_FROM: cada animación casa con su velocidad (a ritmo 1, Villager.*_CLIP_SPEED).
const JOG_FROM := 7.0
const RUN_FROM := 10.0
const SPRINT_FROM := 15.0
const WALK_SPEED := 1.4
const JOG_SPEED := 2.4
const RUN_SPEED := 4.0
const SPRINT_SPEED := 8.0
const ACCEL := 12.0
const TURN_RATE := 6.0
## La animación por la velocidad real (m/s): trota por encima de GAITS.x y corre por encima de GAITS.y;
## para volver a la de abajo tiene que bajar GAIT_MARGIN más.
const GAITS := Vector2(2.0, 3.2)
const GAIT_MARGIN := 0.3
const JUMP_SPEED := 5.0
## Su cuerpo (CompanionBody: _wall_ahead, _ledge_ahead): una pared es algo a WALL_HEIGHT m del suelo a
## WALL_REACH m por delante; los bordes los mira hasta su radio más LEDGE_MARGIN m más lo que tarda en
## frenar, en LEDGE_SAMPLES puntos, desde LEDGE_UP m por encima de los pies. Si se para en un borde y no
## hay camino, su trabajo lo da por imposible (SettlerWork.GIVE_UP). Siguiendo, a más de TELEPORT m del
## jugador aparece detrás de él.
const WALL_HEIGHT := 1.3
const WALL_REACH := 0.6
const LEDGE_MARGIN := 0.35
const LEDGE_UP := 1.0
const LEDGE_SAMPLES: Array[float] = [0.4, 0.7, 1.0]
const TELEPORT := 50.0
## Dónde aparece: a esto (m) del jugador, por detrás, o girando estos grados si ahí no cabe.
const BEHIND := 2.5
const TELEPORT_ANGLES: Array[float] = [0.0, 45.0, -45.0, 90.0, -90.0, 135.0, -135.0, 180.0]
## A más de esto (m) del jugador no se mueve ni cae: por allí el terreno no tiene colisión.
const FREEZE := 120.0
## A bordo (_kept): no se baja del barco por su cuenta (ni peleando, ni siguiendo al jugador, ni
## apareciendo a su lado); solo si una orden del jugador lo manda fuera (_let_off). No pisa donde, a su
## radio más DECK_MARGIN m (y DECK_SECOND m más allá: tras la borda está el agua) más lo que tarda en
## frenar, no haya cubierta de ese barco entre DECK_UP m por encima de los pies y CompanionBody.DECK_DROP
## m por debajo.
const DECK_MARGIN := 0.35
const DECK_SECOND := 0.5
const DECK_UP := 1.2
## Esperando, se sienta al rato (s).
const SIT_AFTER := 25.0
## Quieto no se queda mirando al jugador: solo hablando con él, al echar a andar tras él y, a menos de
## FACE_PLAYER m, un momento al darle una orden (CompanionBody._glance).
const FACE_PLAYER := 6.0
## Volviendo a casa: se va del todo a más de LEAVE_GONE m del jugador o a los LEAVE_TIME s.
const LEAVE_GONE := 35.0
const LEAVE_TIME := 45.0
## Lo que aguanta y los huecos de su morral.
const MAX_HEALTH := 100.0
const PACK_SLOTS := 12
## Siguiendo al jugador a menos de esto (m), las fieras lo oyen y lo ven como a él (get_noise).
const STEALTH_REACH := 25.0
## Viviendo en la base: sus petates y hogueras son los que hay a menos de esto (m) del sitio que se le dio.
const BASE_RADIUS := 40.0
## Caminos (CompanionBody.steer): llega a cada punto a menos de WAYPOINT m y mira si tiene una pared
## delante a las alturas de WALL_LOOK_HEIGHTS (rodillas y cabeza).
const WAYPOINT := 0.6
const WALL_LOOK_HEIGHTS: Array[float] = [0.4, 1.5]
## A un sitio (go_to): llega a menos de GOTO_REACH m (en el plano) y se queda esperando allí. Si no
## llega en lo que tardaría al trote, más GOTO_SPARE s, se queda donde esté. Fuera de la vista del
## jugador (FREEZE), aparece allí.
const GOTO_REACH := 0.6
const GOTO_SPARE := 15.0
## Si al soltarlo su cápsula queda metida en algo, lo sube lo primero de estas alturas (m) en que cabe.
const UNBURY_LIFTS: Array[float] = [0.25, 0.5, 0.8, 1.2, 1.7]
## Nadar: se pone a nadar con los pies a más de SWIM_DEPTH m bajo la superficie (como el jugador,
## PlayerController.swimming_offset) y deja de nadar cuando hace pie: con el fondo a menos de SWIM_LEAVE
## m bajo la superficie (o fuera del agua). Flota con la cabeza fuera: con los pies a SWIM_FLOAT_MOVE m
## nadando (la cabeza de swimming va a 0,9 m de los pies, tumbada) y a SWIM_FLOAT_IDLE quieto (la de
## swimming_idle, a 1,55 m, de pie). Nada a SWIM_SPEED m/s y, si se queda atrás o va a pelear, a
## SWIM_FAST. En el agua no golpea ni dispara.
const SWIM_DEPTH := 1.45
const SWIM_LEAVE := 1.25
const SWIM_FLOAT_MOVE := 0.8
const SWIM_FLOAT_IDLE := 1.4
const SWIM_SPEED := 2.5
const SWIM_FAST := 3.2
const ANIM_SWIM := &"swimming"
const ANIM_SWIM_IDLE := &"swimming_idle"

## SettlementPopulation.residents: "id", "name", "sex", "job"...
var resident: Dictionary
## Su poblado (índice en el campo de poblados), su nombre y la confianza (la de SettlementManager).
var village := -1
var village_name := ""
var relations: SettlementRelations
var mode := Mode.FOLLOW
## Viviendo en la base: su sitio, en el marco del terreno (Vector3.INF si no).
var base := Vector3.INF
## Lo que lleva (se guarda con él) y su vida (la buscan las fieras y los golpes por su nombre).
var pack: Inventory
## El morral, con el nombre con el que la tala y la picada dan lo que sacan (DroppedItem.give).
var inventory: Inventory
var health: HealthComponent
## Lo que hace en su horario de trabajo (viviendo en la base), y su hambre (allí come de los cofres).
var work: SettlerWork
var meals: SettlerMeals
## Lo que hace en su rato libre.
var leisure: SettlerLeisure
## A quién conoce de la base (viaja con él) y el frío que pasa.
var bonds := SettlerBonds.new()
var warmth: SettlerWarmth
## La base y el trabajo (SettlerWork.save_data) que dejó al irse con el jugador: a ellos vuelve
## (return_to_base). Vector3.INF si no vivía en ninguna.
var return_base := Vector3.INF
var return_work := {}
## Muerto (CompanionDeath.die): no se guarda y se va en cuanto sus restos ocupan su sitio. El que va con el
## jugador se pierde; el colono vuelve a la base al rato (SettlementCompanions: is_settler).
var dead := false
## El centro de su poblado, en el marco del terreno (hacia donde vuelve).
var _home := Vector3.ZERO
## Su humano y lo que lo anima: qué clip lleva puesto (vacío: el que toque vuelve a empezar).
var model: Node3D
var _rig: CharacterAppearanceRig
## Lo que se anima y cómo se dibuja según dónde lo ve la cámara.
var detail: HumanDetail
var anim_player: AnimationPlayer
var anim := &""
## 0 anda, 1 trota, 2 corre.
var _gait := 0
## Lo que lleva parado (s).
var idle := 0.0
var _leave_time := 0.0
## Hablando con el jugador, y lo que le queda de gesticular (s).
var chatting := false
var say_left := 0.0
var rng := RandomNumberGenerator.new()
var hurtbox: Hurtbox
var shape: CollisionShape3D
## Lo que le queda para llegar a _goto (s).
var _goto_left := 0.0
## Lo que lleva puesto del morral: ropa, armadura, escudo y arco.
var gear: CompanionGear
## Si va por un encargo (SettlementQuests, QuestDirector): el perdido al que se lleva a casa o el que se
## escolta al poblado vecino. Es el "id" de quien lo pidió (el encargo es suyo), o "". No ocupa sitio en el
## grupo, no se le manda trabajar ni quedarse en la base: solo seguir o esperar.
var ward := ""
## Brazos por código sobre su animación, como los del jugador (CombatPose, combat_pose()): el arco
## (BowAnimRig: el arco en el puño, la cuerda en los dedos y la flecha, sobre bow_draw y bow_recoil) y la
## caña del pescador (FishingPose, que lleva SettlerFish). Se crea la primera vez que hace falta.
var pose: CombatPose
## Lo que sabe hacer, cada cosa en su pieza.
var fight: CompanionFight = CompanionFight.new(self)
var hands: CompanionHands = CompanionHands.new(self)
var bow: CompanionBow = CompanionBow.new(self)
var defense: CompanionDefense = CompanionDefense.new(self)
var wounds: CompanionWounds = CompanionWounds.new(self)
var death: CompanionDeath = CompanionDeath.new(self)
var following: CompanionFollowing = CompanionFollowing.new(self)
var climb: CompanionClimb = CompanionClimb.new(self)
var trips: CompanionTrips = CompanionTrips.new(self)
var doors: CompanionDoors = CompanionDoors.new(self)
var falls: CompanionFalls = CompanionFalls.new(self)
var life: CompanionLife = CompanionLife.new(self)
var sleep: CompanionSleep = CompanionSleep.new(self)
var church: CompanionChurch = CompanionChurch.new(self)
var seating: CompanionSeating = CompanionSeating.new(self)
## Si este paso se para en los bordes: siguiendo al jugador, no (va por donde va él).
var _minds_ledges := true


## [who]: su vecino (SettlementPopulation.residents) del poblado [v] ([v_name]); [human]: su humano
## vestido (Villager.build_model o el del aldeano); [home]: el centro del poblado en el marco del
## terreno [terrain].
func setup(who: Dictionary, v: int, v_name: String, trust: SettlementRelations, human: Node3D,
		terrain: Node3D, player: Node3D, home: Vector3) -> void:
	resident = who
	village = v
	village_name = v_name
	relations = trust
	_terrain = terrain
	_player = player
	_home = home
	name = "Companion_%s" % String(who.get("id", "")).replace(":", "_")
	add_to_group(GROUP)
	add_to_group(UseTarget.GROUP)
	_add_capsule()
	_add_human(human)
	_add_health()
	pack = Inventory.new(PACK_SLOTS)
	pack.name = "Pack"
	add_child(pack)
	pack.inventory_changed.connect(hands.on_pack_changed)
	inventory = pack
	meals = SettlerMeals.new(self)
	work = SettlerWork.new(self)
	leisure = SettlerLeisure.new(self)
	warmth = SettlerWarmth.new(self)
	# La herramienta que ya trae en la mano (build_model) es la de su oficio.
	hands.weapon = hands.job_tool() if hands.tool != null else null
	hands.refresh()


func _add_capsule() -> void:
	collision_layer = Villager.BODY_LAYER
	collision_mask = PhysicsLayers.WORLD
	floor_max_angle = deg_to_rad(50.0)
	floor_snap_length = 0.4
	var capsule := CapsuleShape3D.new()
	capsule.radius = Villager.BODY_RADIUS
	capsule.height = Villager.BODY_HEIGHT
	shape = CollisionShape3D.new()
	shape.shape = capsule
	shape.position = Vector3(0.0, Villager.BODY_HEIGHT * 0.5, 0.0)
	add_child(shape)


## Su humano, sus animaciones y lo que lleva puesto.
func _add_human(human: Node3D) -> void:
	model = human
	model.transform = Transform3D.IDENTITY
	add_child(model)
	anim_player = model.get_node("AnimationPlayer") as AnimationPlayer
	detail = HumanDetail.new(self, model)
	# Los golpes, el respingo y la caída, los del jugador.
	if not anim_player.has_animation_library(&"combat") and ResourceLoader.exists(PlayerCombat.COMBAT_LIBRARY):
		anim_player.add_animation_library(&"combat", load(PlayerCombat.COMBAT_LIBRARY))
	# Trabajos agachados (despiezar), empalmados de los del jugador.
	var skeleton := model.get_node("Armature/Skeleton3D") as Skeleton3D
	AnimSplice.attach(anim_player, skeleton)
	hands.tool = model.get_node_or_null("Armature/Skeleton3D/ToolHand/Grip/Tool") as Node3D
	if hands.tool != null:
		hands.tool.visible = false
	skeleton.skeleton_updated.connect(sleep.on_skeleton_updated)
	_rig = model.get_node_or_null("AppearanceRig") as CharacterAppearanceRig
	sleep.routine = SleepRoutine.new(anim_player, hash([resident.get("look", 0), "sleep"]), _rig)
	rng.seed = hash([resident.get("look", 0), "companion"])
	gear = CompanionGear.new(self, model, resident.get("outfit", []))
	gear.before_change = detail.undo_merge
	gear.guard.blocked.connect(defense.on_blocked)
	gear.guard.broken.connect(defense.on_broken)


func _add_health() -> void:
	health = HealthComponent.new()
	health.name = "HealthComponent"
	health.max_health = MAX_HEALTH
	health.guard = gear.guard
	health.hit_received.connect(wounds.on_hit)
	health.died.connect(wounds.on_down)
	add_child(health)
	hands.apply_armor()
	hurtbox = Hurtbox.attach(self, self, shape.shape as CapsuleShape3D, shape.transform, &"body")
	hurtbox.health = health


## Si aún se le está ajustando la ropa (en otros hilos).
func is_dressing() -> bool:
	return _rig != null and _rig.is_dressing()


## Su ropa ya ajustada, para otro modelo suyo (Villager.build_model).
func fitted_clothes() -> Dictionary:
	return _rig.share_fits() if _rig != null else {}


## Su cuerpo, para CompanionBody.
func _init() -> void:
	_accel = ACCEL
	_turn_rate = TURN_RATE
	_body_reach = Villager.BODY_RADIUS
	_ledge_margin = LEDGE_MARGIN
	_ledge_up = LEDGE_UP
	_ledge_samples = LEDGE_SAMPLES
	_wall_height = WALL_HEIGHT
	_wall_reach = WALL_REACH
	_wall_look_heights = WALL_LOOK_HEIGHTS
	_waypoint = WAYPOINT
	_deck_margin = DECK_MARGIN
	_deck_second = DECK_SECOND
	_deck_up = DECK_UP
	_behind = BEHIND
	_teleport_angles = TELEPORT_ANGLES
	_teleport_chest = 1.2
	_swim_depth = SWIM_DEPTH
	_swim_leave = SWIM_LEAVE
	_swim_exit = 0.3
	_swim_float_move = SWIM_FLOAT_MOVE
	_swim_float_idle = SWIM_FLOAT_IDLE
	_swim_spring = 2.0
	_swim_top = SWIM_FAST
	_swim_jump = 0.8
	_glance_range = FACE_PLAYER


func _ready() -> void:
	_forward = _tangent(global_basis.z)
	if _forward == Vector3.ZERO:
		_forward = _tangent(Vector3.FORWARD)
	play(Villager.ANIM_IDLE, 0.0)


func _exit_tree() -> void:
	# Libera reservas y rompe el ciclo SettlerWork -> SettlerTask -> SettlerWork, también al
	# cargar otra partida o retirar el planeta (no solo al morir o cambiar de oficio).
	if work != null:
		work.stop()
	if detail != null:
		detail.leave_tree()


func _physics_process(delta: float) -> void:
	var start := Time.get_ticks_usec()
	_step(delta)
	DebugStats.report_cost(&"companeros", Time.get_ticks_usec() - start)


## Un tick. El orden importa: lo que no puede evitar (muerto, malherido, paralizado, trepando), un árbol
## que cae, su asiento, la pelea y luego lo que toque según su modo.
func _step(delta: float) -> void:
	if _player == null or not is_instance_valid(_player) or _terrain == null \
			or GameManager.current_state != GameManager.State.PLAYING:
		return
	var up := up_at(global_position)
	up_direction = up
	# Aunque ya haya llegado a su destino, vuelve a mirar si terminó de pasar el siguiente.
	if not doors.opened.is_empty() and Engine.get_physics_frames() % 12 == 0:
		doors.close()
	if death.is_sinking():
		death.sink(up, delta)
		return
	var to_player := _player.global_position - global_position
	var distance := to_player.slide(up).length()
	wounds.since_hit += delta
	# A bordo de un barco que se sigue simulando no se congela lejos del jugador (_ride).
	var riding := distance > FREEZE and _riding()
	if (distance <= FREEZE or riding) and not seating.seated and not climb.active:
		_update_swim()
	gear.guard.update(delta)
	hands.show_gear()
	# Una esquiva a medias que se queda sin pelea (o malherido, muerto, trepando) se acaba: vuelve a
	# poder recibir golpes.
	if defense.dodge_time >= 0.0 and (dead or is_down() or climb.active or not CompanionFight.alive(fight.target)):
		defense.end_dodge()
	if _step_helpless(up, delta):
		return
	falls.watch(up, delta)
	if seating.step(delta, distance):
		return
	_update_fight(distance, delta)
	# Siguiendo, primero intenta aparecer junto al jugador (al que, por ejemplo, ha reaparecido lejos).
	if mode == Mode.FOLLOW and not chatting and fight.target == null and distance > TELEPORT and _teleport():
		return
	fight.retreat_left = maxf(0.0, fight.retreat_left - delta)
	leisure.watch()
	if mode == Mode.SETTLE or work.active():
		work.watch(delta)
	if mode == Mode.SETTLE:
		life.tick(delta, distance <= FREEZE)
	if distance > FREEZE and mode != Mode.LEAVE:
		if riding:
			_ride(up, delta)
		else:
			_step_away(delta)
		return
	if fight.target == null:
		wounds.recover(delta)
	fight.update_swing(up, delta)
	_ledge_drop = LEDGE_DROP
	_minds_ledges = true
	var go := _choose_step(to_player, distance, up, delta)
	if go.is_empty():
		return
	# Tumbado en el petate (o en el suelo) no se mueve ni choca.
	if life.is_asleep():
		velocity = Vector3.ZERO
		_moving = false
		_pose(up)
		_animate()
		return
	_walk(go[0], go[1], to_player, distance, up, delta)


## Lo que no depende de él: muerto, malherido, paralizado o trepando (lo lleva la ruta: ni pelea ni se
## para). Cierto si está en algo de eso.
func _step_helpless(up: Vector3, delta: float) -> bool:
	if dead:
		death.step(up, delta)
	elif is_down():
		wounds.lie(up, delta)
	elif is_transfixed():
		wounds.stay_transfixed(up, delta)
	elif climb.active:
		climb.step(up, delta)
	else:
		return false
	return true


## Con quién pelea, y el escudo, el arco y lo que lleva en la mano.
func _update_fight(distance: float, delta: float) -> void:
	# La fiera puede haberse ido del árbol (un cadáver suelto se libera).
	if fight.target != null and not is_instance_valid(fight.target):
		fight.target = null
	fight.watch(delta, distance)
	defense.update(delta)
	bow.update(delta)
	if fight.target == null:
		bow.cancel()
	hands.update(delta)


## Lejos del jugador (más de FREEZE m): ni se mueve ni cae; lo suyo sigue por cuentas.
func _step_away(delta: float) -> void:
	velocity = Vector3.ZERO
	if _goto.is_finite():
		_arrive_spot(true)
	if mode != Mode.SETTLE:
		return
	if church.is_called():
		church.away(delta)
	elif not life.travel_home(delta):
		work.away(delta, solar_hour())


## Lo que hace este paso: [hacia dónde, a qué velocidad], o [] si no hay más que hacer (se ha sentado, se
## va).
func _choose_step(to_player: Vector3, distance: float, up: Vector3, delta: float) -> Array:
	if wounds.flinch_left > 0.0:
		wounds.flinch_left -= delta
		return CompanionPart.STILL
	if falls.is_running():
		return falls.step(delta)
	if falls.hold_for != null:
		# Quieto fuera de su camino hasta que caiga.
		return CompanionPart.STILL
	if fight.target != null:
		return fight.step(up, delta)
	if chatting:
		_step_chat(to_player, delta)
		return CompanionPart.STILL
	if seating.on_bench:
		var step := seating.board_step(up, delta)
		return [] if seating.seated else step
	if _goto.is_finite():
		return _go(up, delta)
	if is_field_working():
		# Trabajando no se sienta a esperar.
		idle = 0.0
		return work.step(delta)
	match mode:
		Mode.FOLLOW:
			_minds_ledges = false
			return following.step(to_player, distance, up, delta)
		Mode.LEAVE:
			return _step_leaving(distance, delta)
		Mode.SETTLE:
			var step := life.step(delta)
			return [] if seating.seated else step
	return CompanionPart.STILL


## Hablando con el jugador: lo mira y, al acabar la frase, deja de gesticular.
func _step_chat(to_player: Vector3, delta: float) -> void:
	_face(to_player, delta)
	if say_left > 0.0:
		say_left -= delta
		if say_left <= 0.0:
			play(Villager.ANIM_IDLE)


## De vuelta a su poblado, hasta perderse de vista.
func _step_leaving(distance: float, delta: float) -> Array:
	_leave_time += delta
	if distance > LEAVE_GONE or _leave_time > LEAVE_TIME:
		queue_free()
		return []
	return [_tangent(to_world(_home) - global_position), WALK_SPEED]


## Mueve el cuerpo hacia [heading] a [speed] m/s, salvo que delante haya un borde o se acabe la cubierta.
func _walk(heading: Vector3, speed: float, to_player: Vector3, distance: float, up: Vector3, delta: float) -> void:
	# Nadando va a su ritmo (al de quien anda o al de quien corre).
	if _swimming and speed > 0.0:
		speed = SWIM_FAST if speed > JOG_SPEED else SWIM_SPEED
	# Al borde de un precipicio o de una cueva se para y busca otro camino.
	if _minds_ledges and speed > 0.0 and _ledge_ahead(heading, _ledge_drop):
		heading = Vector3.ZERO
		speed = 0.0
		_blocked_by_ledge()
	# A bordo no se baja solo: se para donde se acaba la cubierta.
	if speed > 0.0 and _off_deck(heading):
		heading = Vector3.ZERO
	# Si espera turno para buscar camino o no hay paso, tampoco camina en el sitio ni salta.
	if heading == Vector3.ZERO:
		speed = 0.0
	_moving = speed > 0.0
	_move(heading, speed, up, delta)
	_watch_deck(up)
	if _moving and defense.dodge_time < 0.0:
		_face(heading, delta)
		_unstick(heading, speed, distance, delta)
	elif fight.target != null:
		_stuck = 0.0
	elif not chatting:
		_stuck = 0.0
		idle += delta
		# Trabajando mira a lo que golpea; si no, recién mandado, un vistazo al jugador.
		if not work.busy():
			_glance(to_player, distance, delta)
	_pose(up)
	_animate()


func _process(delta: float) -> void:
	seating.frame(delta)
	var start := Time.get_ticks_usec()
	detail.advance(delta, _poses_matter())
	DebugStats.report_cost(&"companeros:anim", Time.get_ticks_usec() - start)


## Si algo de lo que hace se mide con sus huesos (el arco, el remo) o le va en ello la pose de cada
## fotograma (peleando): se anima entero aunque no se vea.
func _poses_matter() -> bool:
	return fight.target != null or fight.attack_left > 0.0 or bow.aim_weight > 0.0 or seating.sit_time >= 0.0 or seating.is_rowing()


## Si puede cumplir una orden: ni muerto, ni malherido, ni yéndose a su poblado.
func can_obey() -> bool:
	return not dead and wounds.down_left <= 0.0 and mode != Mode.LEAVE


## Andando si está a menos de JOG_FROM m; si no, al trote.
static func approach_speed(distance: float) -> float:
	return WALK_SPEED if distance < JOG_FROM else JOG_SPEED


## [spot] (marco del terreno) en el mundo.
func to_world(spot: Vector3) -> Vector3:
	return _terrain.global_transform * spot


## [point] (mundo) en el marco del terreno.
func to_terrain(point: Vector3) -> Vector3:
	return _terrain.global_transform.affine_inverse() * point


## Hacia arriba en [point] (mundo).
func up_at(point: Vector3) -> Vector3:
	return (point - _terrain.global_position).normalized()


## A cuánto está [point] (mundo) en el plano del suelo.
func flat_to(point: Vector3) -> float:
	return (point - global_position).slide(up_direction).length()


## Aparece en [spot] (mundo), lejos de la vista del jugador.
func appear_at(spot: Vector3) -> void:
	global_position = spot + up_at(spot) * 0.1
	velocity = Vector3.ZERO
	reset_physics_interpolation()


func follow() -> void:
	seating.stand_up()
	leave_base()
	_goto = Vector3.INF
	mode = Mode.FOLLOW
	idle = 0.0
	_heed()
	following.forget_slot()
	if _player != null and is_instance_valid(_player):
		_let_off(_player.global_position)


## Se queda donde está hasta que se le diga que siga.
func wait_here() -> void:
	climb.forget()
	seating.stand_up()
	leave_base()
	_goto = Vector3.INF
	mode = Mode.WAIT
	idle = 0.0
	_heed()


## Va andando (al trote si está lejos) a [spot] (mundo) y se queda esperando allí, defendiendo el sitio,
## hasta que se le diga que siga. Por el camino pelea como esperando. Falso si no puede.
func go_to(spot: Vector3) -> bool:
	if not can_obey() or not spot.is_finite():
		return false
	wait_here()
	fight.stand_down()
	chatting = false
	_goto = to_terrain(spot)
	_goto_left = global_position.distance_to(spot) / JOG_SPEED + GOTO_SPARE
	_stuck = 0.0
	_path_dest = Vector3.INF
	_let_off(spot)
	return true


## Adónde va (marco del terreno), o INF.
func goto_spot() -> Vector3:
	return _goto


## A la orden del jugador (la rueda del grupo): se pone con [job] (SettlerWork.Job) en campo, en la zona
## de alrededor de [spot] (mundo), sin dejar de ir con el jugador: espera allí trabajando hasta que se
## le diga otra cosa (SettlerWork.field). Falso si no puede.
func field_work(job: SettlerWork.Job, spot: Vector3) -> bool:
	if not can_obey() or not spot.is_finite():
		return false
	wait_here()
	fight.stand_down()
	chatting = false
	var radius := SettlerWork.CLEAR_RADIUS if job == SettlerWork.Job.CLEAR else SettlerWork.FIELD_RADIUS
	work.assign(job, to_terrain(spot), radius, 0, true)
	_let_off(spot)
	return true


## Si trabaja en campo (field_work).
func is_field_working() -> bool:
	return mode == Mode.WAIT and work.active() and work.field


## Se queda a vivir donde está (o en [at], marco del terreno: al cargar).
func settle_here(at := Vector3.INF) -> void:
	# Dormido o sentado, se levanta antes (si no, se quedaría de pie sin colisión y se hundiría).
	seating.stand_up()
	sleep.wake()
	_goto = Vector3.INF
	# El trabajo en campo era de ir con el jugador: viviendo aquí, se le manda otro desde el trono.
	if work.field:
		work.clear()
	mode = Mode.SETTLE
	church.goal = Vector3.INF
	church.drop()
	base = at if at.is_finite() else to_terrain(global_position)
	return_base = Vector3.INF
	return_work = {}
	life.homing = false
	life.travel = 0.0
	life.rest(CompanionLife.Chore.STAND, 2.0)


## Se vuelve a su poblado: echa a andar hacia allí y se va del todo al perderse de vista
## (SettlementCompanions lo quita al salir del árbol).
func go_home() -> void:
	climb.forget()
	seating.stand_up()
	leave_base()
	_goto = Vector3.INF
	mode = Mode.LEAVE
	_leave_time = 0.0
	_let_off()


## Deja de vivir en la base (la recuerda, con su trabajo: return_to_base).
func leave_base() -> void:
	life.homing = false
	church.goal = Vector3.INF
	# Sentado en la iglesia se levanta (el banco no es suyo fuera de la base).
	church.release()
	if mode == Mode.SETTLE and base.is_finite():
		return_base = base
		return_work = work.save_data()
	work.clear()
	sleep.wake()
	life.look = Vector3.INF
	life.chore = CompanionLife.Chore.STAND
	base = Vector3.INF


## Si tiene una base a la que volver (la que dejó para irse con el jugador).
func has_return_base() -> bool:
	return return_base.is_finite()


## Vuelve a vivir a la base que dejó, con el trabajo que tenía. Falso si no tenía ninguna.
func return_to_base() -> bool:
	if not return_base.is_finite() or dead or mode == Mode.LEAVE:
		return false
	var job := return_work
	_let_off()
	settle_here(return_base)
	work.restore(job)
	life.homing = true
	return true


## Su base en el mundo, o INF si no vive en ninguna.
func base_position() -> Vector3:
	if mode != Mode.SETTLE or not base.is_finite() or _terrain == null:
		return Vector3.INF
	return to_world(base)


## Donde hace su vida (mundo): su petate (el suyo o el que le tocaría esta noche) o, sin ninguno, la base.
## INF si no vive en ninguna.
func living_position() -> Vector3:
	var home := base_position()
	if not home.is_finite():
		return home
	var bed := sleep.tonight()
	return bed.global_position if bed != null else home


## Si al morir vuelve a la base al rato (SettlementCompanions): vive en ella o va con el jugador desde ella.
func is_settler() -> bool:
	return mode == Mode.SETTLE or return_base.is_finite()


## La hora solar de la base (sin sol, mediodía).
func solar_hour() -> float:
	var h := Seasons.solar_hour(base)
	return 12.0 if is_nan(h) else h


## A la orden del jugador: a por [creature]. Falso si no puede (malherido, se va) o no vale.
func order_attack(creature: NPCController) -> bool:
	if not can_obey() or not CompanionFight.alive(creature):
		return false
	seating.stand_up()
	fight.retreat_left = 0.0
	chatting = false
	fight.engage(creature)
	fight.ordered = true
	_let_off(creature.global_position)
	return true


## A la orden del jugador: deja la pelea y, si lo acompaña, vuelve con él corriendo.
func order_retreat() -> void:
	fight.stand_down()
	fight.retreat_left = CompanionFight.RETREAT_TIME
	if _player != null and is_instance_valid(_player):
		_let_off(_player.global_position)


## Si pelea ahora.
func is_fighting() -> bool:
	return fight.target != null


## Si está malherido en el suelo (se levanta al rato).
func is_down() -> bool:
	return wounds.down_left > 0.0


## Si una mirada le tiene paralizado (CombatRead: "transfixed").
func is_transfixed() -> bool:
	return wounds.transfix_left > 0.0


## Le cae un árbol encima (FallingTree): muere.
func crush() -> void:
	death.die(null, true)


## Nadando, se lo lleva al fondo [killer] (Minion). Falso si no está nadando o ya está muerto.
func drag_under(killer: Node3D) -> bool:
	return death.drag_under(killer)


## Le paraliza la mirada de [source] (Wraith) [seconds] s. Falso si no puede.
func transfix(source: Node3D, seconds: float) -> bool:
	return wounds.transfix(source, seconds)


## Le suelta la mirada de [source], si es la que le tiene.
func release_transfix(source: Node3D) -> void:
	wounds.release_transfix(source)


## Su árbol ha caído (TreeFelling._fell).
func on_felled(falling: FallingTree) -> void:
	work.on_felled(falling)


func use(player: PlayerController) -> bool:
	return player.villager_chat.try_talk(self)


func use_segment() -> PackedVector3Array:
	return UseTarget.person(self)


func use_radius() -> float:
	return UseTarget.PERSON_RADIUS


## Se le puede hablar si no se va, no pelea, no está malherido y no duerme.
func can_chat() -> bool:
	return can_obey() and fight.target == null and not life.is_asleep() and not climb.active


## El jugador le habla: se para y lo mira hasta end_chat.
func begin_chat() -> bool:
	if not can_chat():
		return false
	chatting = true
	say_left = 0.0
	if not seating.seated:
		play(Villager.ANIM_IDLE)
	return true


## Dice una frase: gesticula un rato.
func say() -> void:
	if not chatting:
		return
	say_left = Villager.SAY_TIME
	if not seating.seated:
		play(Villager.ANIM_TALK)


func end_chat() -> void:
	chatting = false
	idle = 0.0


func is_chatting() -> bool:
	return chatting


## Dónde se le mira al buscarlo con la vista (Perception): el pecho.
func get_lock_point() -> Vector3:
	return global_position + global_basis.y * Villager.BODY_HEIGHT * 0.65


## Si las fieras pueden ir a por él (Perception, como al jugador): no malherido, ni trepando, ni sentado
## en una bancada, ni yéndose a casa.
func is_prey() -> bool:
	return can_obey() and not climb.active and not seating.seated and not health.is_dead


## Lo que se le oye (Perception lo multiplica por su oído): siguiendo al jugador de cerca y sin pelear, lo
## mismo que a él (si va agachado, el grupo pasa desapercibido aunque no se agache); si no, como el jugador
## a paso normal.
func get_noise() -> float:
	var lead := _stealth_lead()
	return float(lead.call(&"get_noise")) if lead != null else 1.0


## Lo que se le ve (Perception lo multiplica por su vista), con la misma regla que get_noise.
func get_visibility() -> float:
	var lead := _stealth_lead()
	return float(lead.call(&"get_visibility")) if lead != null else 1.0


## El jugador, si el compañero va con él (siguiéndolo a menos de STEALTH_REACH m) y no pelea; null si no.
func _stealth_lead() -> Node3D:
	if mode != Mode.FOLLOW or fight.target != null or _player == null or not is_instance_valid(_player) \
			or not _player.has_method(&"get_noise") or not _player.has_method(&"get_visibility"):
		return null
	if global_position.distance_to(_player.global_position) > STEALTH_REACH:
		return null
	return _player


## Dónde guardarlo (mundo): trepando, donde acabará de pie; si no, donde está.
func save_position() -> Vector3:
	# Sentado en la iglesia se guarda de pie en su sitio: el asiento no se guarda.
	if church.seat() != null and seating.seated:
		return church.pew.global_transform * Vector3(0.0, 0.05, 0.0)
	if seating.is_lounging() and is_instance_valid(seating.bench):
		return seating.bench.global_transform * seating.bench.stand_point()
	if climb.active and climb.route.has("stand") and (climb.route.stand as Vector3).is_finite():
		return to_world(climb.route.stand as Vector3)
	return global_position


## El que el jugador tiene delante en [at] mirando hacia [look] (como Villager.find), o null.
static func find(tree: SceneTree, at: Vector3, look: Vector3, reach := 2.6) -> Companion:
	return Villager.nearest(tree, GROUP, at, look, reach) as Companion


## Los que van con el jugador y viven en sus bases, o null.
func companions() -> SettlementCompanions:
	return get_tree().get_first_node_in_group(SettlementCompanions.GROUP) as SettlementCompanions


## En los viajes de trabajo que cruzan una muralla va de paso en paso (CompanionTrips), abriendo la puerta
## del siguiente al llegar.
func steer(dest: Vector3, reach: float, delta: float, moving := false,
		target: Node3D = null, work_trip := false) -> Vector3:
	if (target == null and not work_trip) or _swimming:
		trips.forget()
		return super.steer(dest, reach, delta, moving, target, work_trip)
	var gate := trips.next_gate(dest, moving, target, work_trip)
	if not gate.is_finite():
		return super.steer(dest, reach, delta, moving, target, work_trip)
	if flat_to(gate) < WallDesign.THICKNESS.y + CompanionDoors.OPEN + CompanionTrips.WallRoute.MARGIN and _path.is_empty():
		doors.on_path(gate)
	return super.steer(gate, CompanionTrips.WALL_WAYPOINT, delta, false, target, work_trip)


## Abre la puerta que tiene delante en el camino.
func _steer_path(point: Vector3) -> void:
	doors.on_path(point)


## Siguiendo al jugador, por donde ha pasado él.
func _known_way(dest: Vector3, up: Vector3) -> PackedVector3Array:
	return following.known_way(dest, up)


## Un paso hacia el sitio al que va (go_to): [hacia dónde, a qué velocidad]. Al llegar (o al acabarse
## el tiempo) se queda allí esperando.
func _go(up: Vector3, delta: float) -> Array:
	_goto_left -= delta
	var spot := to_world(_goto)
	var flat := (spot - global_position).slide(up).length()
	if flat < GOTO_REACH or _goto_left <= 0.0:
		_arrive_spot(false)
		return CompanionPart.STILL
	var heading := steer(spot, GOTO_REACH * 0.8, delta)
	var party := companions()
	if party != null:
		var push := party.apart_from(self, up)
		if push != Vector3.ZERO:
			heading = _tangent(heading + push * 0.5)
	return [heading, approach_speed(flat)]


## Ya está (o, con [jump], aparece allí: lejos de la vista del jugador): espera en el sitio.
func _arrive_spot(jump: bool) -> void:
	if jump:
		appear_at(to_world(_goto))
	_goto = Vector3.INF
	idle = 0.0
	_moving = false


## Si su cápsula cabe de pie con los pies en [feet] (mundo) sin meterse en el mundo: terreno,
## construcciones, barcos. Un CharacterBody metido dentro de algo sale despedido al soltarse, y metido
## en un casco es además un poste que no cede: lo choca el barco y el que sale volando es el barco.
func _fits_at(feet: Vector3, up: Vector3, _look := Vector3.ZERO) -> bool:
	var capsule := shape.shape as CapsuleShape3D
	if capsule == null:
		return true
	var probe := CapsuleShape3D.new()
	probe.radius = capsule.radius * 0.9
	probe.height = maxf(capsule.height - 0.1, probe.radius * 2.0)
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = probe
	query.transform = Transform3D(Basis(Quaternion(Vector3.UP, up)), feet + up * (capsule.height * 0.5 + 0.05))
	query.collision_mask = PhysicsLayers.WORLD
	query.exclude = [get_rid()]
	return get_world_3d().direct_space_state.intersect_shape(query, 1).is_empty()


## Al soltarlo (vuelve a chocar) donde estaba sin colisión: si la cápsula ha quedado metida en algo (la
## cubierta bajo la bancada, una borda), lo sube a la primera altura de UNBURY_LIFTS en que cabe y cae
## desde ahí. Si no cabe en ninguna, se queda donde está.
func unbury() -> void:
	if _terrain == null:
		return
	var up := up_at(global_position)
	if _fits_at(global_position, up):
		return
	for lift: float in UNBURY_LIFTS:
		var feet := global_position + up * lift
		if _fits_at(feet, up):
			global_position = feet
			velocity = Vector3.ZERO
			reset_physics_interpolation()
			return


## Andar o correr a la velocidad a la que va; quieto, de pie o (esperando un rato) sentado. El golpe, el
## respingo y la caída los pone quien los empieza.
func _animate(_delta: float = 0.0) -> void:
	if chatting or fight.attack_left > 0.0 or wounds.flinch_left > 0.0 or defense.raised or climb.active:
		return
	var up := up_direction
	var real := get_real_velocity()
	var speed := (real - up * real.dot(up)).length()
	if _swimming:
		if _moving and speed > 0.15:
			play(ANIM_SWIM)
			anim_player.speed_scale = clampf(speed / SWIM_SPEED, 0.6, 1.5)
		else:
			play(ANIM_SWIM_IDLE)
		return
	if _moving and speed > 0.15:
		var gait := 2 if speed > GAITS.y else (1 if speed > GAITS.x else 0)
		if gait < _gait and speed > GAITS[gait] - GAIT_MARGIN:
			gait = _gait
		_gait = gait
		match gait:
			0:
				play(Villager.ANIM_WALK)
				anim_player.speed_scale = speed / Villager.WALK_CLIP_SPEED
			1:
				play(Villager.ANIM_JOG)
				anim_player.speed_scale = speed / Villager.JOG_CLIP_SPEED
			_:
				play(Villager.ANIM_RUN)
				anim_player.speed_scale = speed / Villager.RUN_CLIP_SPEED
		return
	anim_player.speed_scale = 1.0
	var sitting := (mode == Mode.WAIT and idle > SIT_AFTER) or (mode == Mode.SETTLE and life.chore == CompanionLife.Chore.SIT)
	if fight.target != null:
		play(Villager.ANIM_IDLE)
	elif life.is_asleep():
		pass  # SleepRoutine
	else:
		play(Villager.ANIM_SIT if sitting else (Villager.ANIM_TALK if leisure.talking() else Villager.ANIM_IDLE))


## Pone el clip [clip]; si ya es el que lleva, solo con [again] (desde el principio).
func play(clip: StringName, blend := Villager.BLEND, again := false) -> void:
	if clip == anim and not again:
		return
	anim = clip
	detail.restart()
	anim_player.speed_scale = 1.0
	anim_player.play(clip, blend)
	if again:
		anim_player.seek(0.0, true)


## Un golpe de trabajo: [clip] a [speed]; mientras, no se cambia de animación (set_busy).
func play_work(clip: StringName, speed: float) -> void:
	play(clip, 0.12, true)
	anim_player.speed_scale = speed


## Si tiene el clip [clip] (p. ej. los empalmados de AnimSplice).
func has_anim(clip: StringName) -> bool:
	return anim_player.has_animation(clip)


## Ocupado [time] s en un golpe: el movimiento no le cambia la animación.
func set_busy(time: float) -> void:
	fight.attack_left = time
	fight.hit_at = -1.0


## La pose de brazos (CombatPose) colgada de su esqueleto; la crea si aún no la tiene.
func combat_pose() -> CombatPose:
	if pose == null:
		pose = CombatPose.new()
		pose.name = "CombatPose"
		pose.frame_node = model
		pose.aim_style = &"bow"
		# Con las animaciones del arquero (bow_draw, bow_recoil): el cuerpo lo pone el clip.
		pose.aim_arms_ik = false
		pose.after_pose = bow.place
		(model.get_node("Armature/Skeleton3D") as Skeleton3D).add_child(pose)
	return pose


## Un aviso en la barra del jugador.
func notify(text: String) -> void:
	var hotbar: Node = _player.get("hotbar") if _player != null and is_instance_valid(_player) else null
	if hotbar != null:
		hotbar.notify(text)


## Los del grupo piden camino de uno en uno.
func _takes_turns() -> bool:
	return mode == Mode.FOLLOW


func _jump_speed() -> float:
	return JUMP_SPEED


## Esquivando, el paso va a su velocidad desde el primer instante.
func _burst() -> bool:
	return defense.dodge_time >= 0.0


func _may_jump_to_player() -> bool:
	return mode == Mode.FOLLOW and fight.target == null


## Al echarse a nadar baja el escudo, guarda el arco, corta el golpe y deja el trabajo.
func _swim_changed(on: bool) -> void:
	anim = &""
	if on:
		defense.lower()
		bow.put_away()
		fight.cut_swing()
		work.interrupt()


## Cada uno del grupo prueba primero un ángulo distinto: no aparecen todos en el mismo sitio.
func _teleport_first() -> int:
	var party := companions()
	return maxi(party.follower_index(self), 0) if party != null else 0
