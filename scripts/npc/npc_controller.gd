@tool
extends AmbientAnimal
class_name NPCController

## Controlador de los NPCs con esqueleto (animales, humanos…): es una AmbientAnimal que además
## orquesta sus componentes hijo (Movement, AIController + estados, Inventory, y opcionalmente
## AnimationController y Perception), gestionando gravedad, animación, daño, muerte y guardado.

## Nombre del estado inicial de la FSM (nombre de un nodo hijo de AIController).
@export var initial_ai_state: StringName = &"IdleState"
## Estado al que ir cuando Perception detecta objetivo. Vacío = sin reacción automática.
@export var detect_state: StringName = &""
## Estado al que ir cuando Perception pierde el objetivo. Vacío = decide el estado activo.
@export var lose_state: StringName = &""
## Estado al que ir cuando alguien le hiere. Vacío = detect_state.
@export var provoked_state: StringName = &""
## Deja que el jugador (y sus compañeros) se acerque: percibirlo no lo lleva a detect_state, sino que reacciona cuando
## entra en el flee_trigger_radius de IdleState y WanderState. A las criaturas hostiles
## (Perception.hostile_npc_types) y a quien le hiere reacciona en el acto.
@export var lets_player_approach: bool = false
## Tipo de NPC, usado por Perception de otros NPCs para identificar amenazas (ej: &"bear", &"deer").
@export var npc_type: StringName = &""
## Identificador único para guardado; se genera automáticamente si está vacío.
@export var entity_id: String = ""
## Solo los NPCs únicos se guardan. Los de población se reciclan por distancia, así que
## guardarlos sería resucitar copias que el spawner ya no controla.
@export var persistent: bool = false
var save_category: String = "npc"

@onready var movement: Movement = $Movement
@onready var ai_controller: AIController = $AIController
@onready var inventory: Inventory = $Inventory
@onready var collision_shape: CollisionShape3D = $CollisionShape3D
@onready var npc_model: Node3D = $NPCModel
var animation_controller: AnimationController
var current_animation
var perception: Perception

## Segundos que el cadáver permanece antes de desaparecer. 0 = inmediato. Lo asigna NPCSpawner.
var corpse_duration: float = 0.0
var is_dead: bool = false
## Ya despellejado: lo que da (HuntingLoot) está en su inventario, que se saquea como un botín.
var butchered: bool = false
## Cuánto lleva despellejado (0-1): dejarlo a medias y volver lo retoma ahí (Butchering).
var butcher_progress := 0.0
var _is_dying: bool = false

## Segundos que el NPC queda paralizado tras recibir un golpe.
@export var hit_stun_duration: float = 0.35
## Desde esta velocidad (m/s) corre con la animación de esprintar en vez de la de correr.
## 0 = nunca. Conviene que esté entre la velocidad de suelo de un clip y la del otro.
@export var sprint_anim_speed: float = 0.0
## Velocidad de suelo (m/s) de los clips de correr y esprintar, medida en ellos: con ella cada
## clip se acelera o se frena a la velocidad a la que va el cuerpo, para que las patas no
## patinen. 0 = el clip a su ritmo.
@export var run_clip_speed: float = 0.0
@export var sprint_clip_speed: float = 0.0

@export_group("Combate")
## Hueso de la cabeza: lleva un hurtbox propio que duele más. Vacío = solo el del cuerpo.
@export var head_bone: StringName = &""
@export var head_radius: float = 0.35
@export var head_multiplier: float = 1.5
## Cadena de huesos que dobla el respingo al encajar un golpe (tronco → cabeza).
@export var flinch_bones: Array[String] = []
## Lo que suena al encajar daño y al morir (ids de CombatFx). Vacío = nada.
@export var hurt_sound: StringName = &""
@export var death_sound: StringName = &""

@export_group("Manada")
## Al ver a un objetivo o al ser herido, avisa a los de su especie (npc_type) que estén a menos de
## esto (m): los que no estén ya con él van a por el mismo. 0 = va por libre.
@export var alert_radius: float = 0.0
## Lo que suena al avisar (un aullido), si acude alguno.
@export var alert_sound: StringName = &""

@export_group("Caza")
## Lo que da al despellejarlo (HuntingLoot), para un adulto de tamaño 1: se escala con el suyo. Sin
## él, carne y piel según el grosor de su cuerpo.
@export var butcher_loot: LootTable
## Lo que frena estar herido: a vida v (0-1) va a 1 - (1 - v) × esto de su velocidad (con 0,6, a
## media vida al 70 %). 0 = herido corre igual.
@export_range(0.0, 1.0) var wound_slowdown: float = 0.6
## Una presa (la que huye cuando la hieren), herida ya no se fía: huye en cuanto tiene a su objetivo
## a menos de esto (m), si llega a percibirlo. 0 = como sana.
@export var wounded_wary_radius: float = 20.0

@export_group("Variedad")
## Variantes de la especie (CreatureVariant): al aparecer sortea una y su tamaño dentro de ella.
## Ninguna = todos como en la escena.
@export var variants: Array[CreatureVariant] = []
## Ids de variante de las partidas guardadas antes de pasarlos al inglés.
const LEGACY_VARIANT_IDS := {"joven": "young", "adulto": "adult", "grande": "large", "mediana": "medium",
	"pequeña": "small"}
## Tintes del pelaje (multiplican la textura), uno al azar por individuo. Ninguno = el de la textura.
@export var coat_tints: Array[Color] = []

## De la variante que le ha tocado (AmbientAnimal: variant, body_size, damage_scale, speed_scale,
## voice_pitch, que leen el combate y los sonidos), lo que aguanta su guardia.
var poise_scale: float = 1.0

## Zonas que reciben golpes: el cuerpo (copia de la cápsula de colisión) y la cabeza.
var hurtboxes: Array[Hurtbox] = []
var hit_react: HitReact
## Entre hit_received y damaged: el primer golpe también desgasta la postura si provoca combate.
var _incoming_hit: DamageInfo
var is_hit: bool = false
var _hit_timer: float = 0.0
## Lo que se está comiendo (feed_on: unos restos), hasta que acaba (FeedState) o se le acaba MEAL_TIME:
## absorto, solo nota a quien se le arrime a FEED_NOTICE m (Perception.feeding_reach), y a ese lo ataca;
## ni la llamada de su manada lo saca de comer (is_feeding); ni los golpes, hasta que le quitan
## MEAL_TOLERANCE de su vida (la ventana para atacarle); y pasada la pelea, vuelve a ello (_back_to_meal).
var meal: Node3D
## Lo que le queda para comerse [meal] (s): MEAL_TIME al empezar con ella, corre en FeedState (también
## yendo hacia ella) y no se repone al volver tras una pelea. Agotado, se va saciado.
var meal_left := 0.0
const MEAL_TIME := 15.0
## Comiendo, a quien se le acerque a menos de esto (m, del borde de su cuerpo) lo nota y le ataca.
const FEED_NOTICE := 2.0
## Lo que le han quitado mientras come (de vida) desde que se puso a ello.
var _meal_hurt := 0.0
## Comiendo, los golpes no lo sacan de ahí hasta que le quitan esto de su vida máxima (fracción).
const MEAL_TOLERANCE := 0.25
## Cuándo (ms) le hirieron por última vez, y cada cuánto mira si vuelve a su comida (s).
var _hurt_msec := -1000000
var _meal_check := 0.0
## Vuelve a su comida si la tiene a menos de esto (m) y hace al menos MEAL_CALM s que nadie le hiere.
const MEAL_RETURN := 40.0
const MEAL_CALM := 8.0
## Encima de otro cuerpo (_check_on_body): desde qué inclinación de la normal del choque cuenta (coseno) y
## con qué empuje (m/s) se baja.
const ON_BODY_NORMAL := 0.5
const SLIDE_OFF_SPEED := 3.0
var _slide_off := Vector3.ZERO

var _frame_offset: int = 0
var _ai_update_stride: int = 1
## Una de cada cuántas actualizaciones de física da entera: LIGHT_STRIDE en el tramo ligero.
var _light_stride: int = 1
## El tiempo de los fotogramas que el tramo ligero se ha saltado, para el paso entero siguiente.
var _light_delta: float = 0.0
## El último detalle se rebajó por estar fuera de cámara (set_detail), a esta distancia: en cuanto
## asoma o fija un objetivo, _physics_process lo recalcula sin esperar al spawner.
var _detail_hidden: bool = false
var _detail_distance: float = 0.0
## Cuenta de activaciones: un temporizador de cadáver de una vida anterior no debe tocar a la
## criatura que el pool ya ha vuelto a sacar.
var _life_id: int = 0

## Una de cada cuántas actualizaciones de IA corre cuando la criatura está lejos.
const AI_STRIDE_FAR := 4
## A media distancia (GroundFaunaProfile.light_detail_distance), un paso entero de física e IA de
## cada tantos; entre medias solo avanza (_glide).
const LIGHT_STRIDE := 4
## Lo mismo fuera de cámara, donde nadie ve los pasos.
const HIDDEN_LIGHT_STRIDE := 8
## El charco bajo el cadáver: cuándo sale tras morir (s, ya caído) y lo que tarda en extenderse (s).
const BLEED_OUT_DELAY := 1.6
const BLEED_OUT_GROW := 16.0
## Los que quieren saber de cada muerte: se les llama creature_killed(la criatura, quien la hirió por
## última vez o null).
const KILLS_GROUP := &"creature_kills"
## Caídas (ver _track_fall): sin daño hasta esta altura (m), mortal desde esta otra, y segundos sin
## daño al salir del pool.
const FALL_SAFE_DROP := 6.0
const FALL_LETHAL_DROP := 30.0
const FALL_GRACE := 3.0
## Altura más alta desde que dejó el suelo, a lo largo de la vertical que tenía al despegar
## (_fall_up, en el marco del planeta); -INF en el suelo.
var _fall_top := -INF
var _fall_up := Vector3.UP
var _fall_grace_until := 0

func _body_mask() -> int:
	return PhysicsLayers.WORLD | PhysicsLayers.BODIES


func _enable_body() -> void:
	collision_layer = PhysicsLayers.BODIES
	collision_mask = _body_mask()
	for state in ai_controller.get_children():
		if state is CreatureCombatState:
			collision_layer |= PhysicsLayers.CREATURE_BODY
			collision_mask |= PhysicsLayers.PLAYER_BODY
			break


func _ready() -> void:
	safe_margin = 0.008
	floor_max_angle = deg_to_rad(70.0)
	floor_snap_length = 0.1
	_enable_body()

	if entity_id.is_empty():
		entity_id = "npc_%d" % get_instance_id()
	if persistent:
		add_to_group(GameManager.SAVEABLE_GROUP)
	elif not get_parent() is AmbientFaunaSpawner:
		# Suelta (monstruos, fieras de encargo, consola) y sin guardar: al cargar se quita. Cargar cambia
		# el terreno, y la que siguiera ahí caería a través del planeta. Las del pool las recoge su spawner.
		add_to_group(GameManager.RESET_ON_LOAD_GROUP)
	add_to_group("npc")
	add_to_group(UseTarget.GROUP)
	# Vivo y alcanzable: cañones y cascos buscan a las criaturas por el grupo de AmbientAnimal.
	# El pool llama a deactivate() justo después de instanciar, así que uno de población
	# arranca dormido y uno suelto en una escena arranca vivo.
	active = true
	add_to_group(GROUP)
	if not Engine.is_editor_hint():
		CreatureGrid.add(self)
	impact_radius = 0.8

	movement.use_ai_input = true

	animation_controller = get_node_or_null("AnimationController")
	if animation_controller:
		animation_controller.throttled = true

	perception = get_node_or_null("Perception")
	if perception:
		perception.npc = self
		perception.controller = ai_controller
		if detect_state != &"":
			perception.target_detected.connect(_on_target_detected)
		if lose_state != &"":
			perception.target_lost.connect(_on_target_lost)

	ai_controller.npc = self
	ai_controller.movement = movement
	var provoked := provoked_state if provoked_state != &"" else detect_state
	_prey = provoked != &"" and ai_controller.get_node_or_null(NodePath(provoked)) is FleeState

	if not Engine.is_editor_hint():
		_capture_base()
	_build_hurtboxes()
	_gore = AnimalGore.attach(self, npc_model, health_component)
	if not Engine.is_editor_hint():
		wounds = CreatureWounds.attach(self, health_component)
	_setup_gait()
	# Uno suelto (consola, escena) sortea aquí; los del pool, otra vez al salir (activate).
	if not Engine.is_editor_hint():
		roll_variant(null)

	health_component.damaged.connect(_on_damaged)
	health_component.hit_received.connect(_on_hit_received)
	if not health_component.died.is_connected(_on_health_depleted):
		health_component.died.connect(_on_health_depleted)

	update_nearest_planet()

	if initial_ai_state != &"":
		ai_controller.start(initial_ai_state)

func _physics_process(delta: float) -> void:
	var _t0 := Time.get_ticks_usec()
	# Muriéndose va entera ya, sin esperar a que el spawner la mire otra vez.
	if _light_stride > 1 and active:
		_light_delta += delta
		if _detail_hidden and (ai_controller.target != null or AnimationLod.in_view(self, _view_radius())):
			set_detail(_detail_distance)
		if _light_stride > 1 and Engine.get_physics_frames() % _light_stride != _frame_offset % _light_stride:
			_glide(delta)
			DebugStats.report_cost(&"npc:control", Time.get_ticks_usec() - _t0)
			return
		delta = _light_delta
	_light_delta = 0.0
	_physics_step(delta)
	DebugStats.report_cost(&"npc:control", Time.get_ticks_usec() - _t0)


## Entre dos pasos ligeros avanza a su velocidad por el plano del suelo, sin consultar la física: el
## paso siguiente (move_and_slide, que mueve un fotograma) lo vuelve a pegar al terreno.
func _glide(delta: float) -> void:
	if velocity.length_squared() < 1e-4:
		return
	global_position += velocity.slide(get_floor_normal() if is_on_floor() else up_direction) * delta


func _physics_step(delta: float) -> void:
	if _head_holder != null:
		# El hueso trae la escala del armature (0,01): se deshace para que la esfera mida metros.
		var s := _head_holder.get_parent_node_3d().global_basis.get_scale().x
		if s > 1e-4:
			_head_holder.scale = Vector3.ONE / s
	if not planet:
		update_nearest_planet()
		return
	gravity_direction = _gravity_here()
	up_direction = -gravity_direction

	if is_dead:
		if animation_controller:
			animation_controller.handle_animations(delta, AnimationController.Anim.DEATH, false)
		if is_on_floor():
			velocity = Vector3.ZERO
		else:
			velocity += gravity_direction * planet.gravity_strength * delta
		align_to_gravity(gravity_direction, delta)
		move_and_slide()
		return

	# Un casco a velocidad lo mata; los que ya están muriendo no se atropellan dos veces.
	if active and _check_moving_ships(delta):
		return

	if meal != null:
		_meal_check -= delta
		if _meal_check <= 0.0:
			_meal_check = 1.0
			_back_to_meal()
	if not _is_dying and Engine.get_physics_frames() % _ai_update_stride == _frame_offset % _ai_update_stride:
		ai_controller.gravity_direction = gravity_direction
		var ai_start := Time.get_ticks_usec()
		ai_controller.update(delta * _ai_update_stride)
		DebugStats.report_cost(&"npc:ia", Time.get_ticks_usec() - ai_start)
		# Su presa (o de quien huye) no se duerme mientras dure: una dormida no se movería.
		var chased := ai_controller.target as AmbientAnimal
		if chased != null:
			chased.keep_awake()

	var raw_dir := _steer(ai_controller.desired_direction)
	movement.ai_direction = project_on_gravity_plane(raw_dir)

	if is_hit:
		_hit_timer -= delta
		if _hit_timer <= 0.0:
			is_hit = false
		movement.ai_direction = Vector3.ZERO

	movement.speed_scale = wounds.pace() if wounds != null else 1.0
	movement.handle_run_movement(delta, ai_controller.is_attacking, gravity_direction, null, AnimationController.Anim.IDLE, AnimationController.Anim.RUN)
	movement.handle_idle_movement(delta, gravity_direction, is_on_floor(), planet.gravity_strength, velocity)

	current_animation = movement.current_animation
	if current_animation == AnimationController.Anim.RUN and sprint_anim_speed > 0.0 \
			and movement.speed * movement.speed_scale >= sprint_anim_speed * body_size:
		current_animation = AnimationController.Anim.SPRINT
	if ai_controller.is_attacking:
		current_animation = AnimationController.Anim.ATTACK_1
	current_animation = _animation_for(current_animation)
	if animation_controller:
		animation_controller.handle_animations(delta, current_animation, false)
		# Un ataque (o un tambaleo del canal de acciones) mide sus golpes con los huesos.
		animation_controller.full_rate = ai_controller.is_attacking \
			or (_action_channel != null and _action_channel.is_playing())
	if not _gait.is_empty():
		_update_gait()

	velocity = movement.velocity

	var facing := ai_controller.desired_facing
	var rot_dir := project_on_gravity_plane(facing if facing != Vector3.ZERO else movement.direction)
	if rot_dir.length() > 0.1:
		if ai_controller.turn_rate > 0.0:
			_turn_toward(rot_dir, deg_to_rad(ai_controller.turn_rate) * delta)
		else:
			rotate_toward_direction(rot_dir, delta)

	align_to_gravity(gravity_direction, delta)
	_before_move(delta)
	if hit_react != null:
		velocity = hit_react.apply_recoil(velocity, delta)

	if _slide_off != Vector3.ZERO:
		velocity += _slide_off
		_slide_off = _slide_off.move_toward(Vector3.ZERO, SLIDE_OFF_SPEED * 4.0 * delta)
	var move_start := Time.get_ticks_usec()
	move_and_slide()
	DebugStats.report_cost(&"npc:mover", Time.get_ticks_usec() - move_start)
	_check_on_body()
	_track_fall()


## La gravedad de este paso: la del planeta. Las especies que trepan (Wraith) ponen la de la pared o el
## techo al que se agarran, y con ella andan por ahí como por el suelo.
func _gravity_here() -> Vector3:
	return planet.get_gravity_direction(global_position)


## La animación de este paso, dada la que sale de andar y atacar: las especies que lo necesitan la
## cambian (el espectro, trepando, pone la de trepar).
func _animation_for(anim: AnimationController.Anim) -> AnimationController.Anim:
	return anim


## Hacia dónde va de verdad, dada la dirección que pide su IA: las especies que lo necesitan la
## cambian (el esbirro, con su presa a bordo, nada derecho al casco).
func _steer(dir: Vector3) -> Vector3:
	return dir


## Justo antes de mover el cuerpo vivo (velocity ya trae la de Movement): las especies que lo
## necesitan corrigen aquí (el esbirro flota en el agua).
func _before_move(_delta: float) -> void:
	pass


## Si ha quedado encima de otro cuerpo (otra criatura, un compañero, el jugador: sus cápsulas cuentan como
## suelo por floor_max_angle), se baja por el lado: un empujón hacia fuera de él (_slide_off).
func _check_on_body() -> void:
	for i in get_slide_collision_count():
		var hit := get_slide_collision(i)
		var other := hit.get_collider() as CharacterBody3D
		if other == null or hit.get_normal().dot(up_direction) < ON_BODY_NORMAL:
			continue
		var away := (global_position - other.global_position).slide(up_direction)
		if away.length_squared() < 1e-4:
			away = global_basis.x.slide(up_direction)
		_slide_off = away.normalized() * SLIDE_OFF_SPEED
		return


## Daño por caída según lo que ha caído de verdad: la altura más alta desde que dejó el suelo
## (saltos incluidos) menos la del aterrizaje. La velocidad con que aterriza no vale: el tramo
## ligero integra la gravedad de Movement con el tiempo de varios ticks, y un escalón de nada
## llegaba a 12-18 m/s y le quitaba vida, o lo mataba. Hasta FALL_SAFE_DROP no hace daño; desde
## FALL_LETHAL_DROP mata (un barranco); entre medias, en proporción a su vida. Recién salido del
## pool tiene FALL_GRACE s sin daño, mientras se asienta donde lo ha puesto el spawner.
func _track_fall() -> void:
	if movement.is_swimming:
		_fall_top = -INF
		return
	# En el marco del planeta, que sobrevive a los rebases del origen flotante, y a lo largo de su
	# vertical al despegar: en unas decenas de metros de caída la del planeta apenas gira.
	var local := planet.to_local(global_position)
	if not is_on_floor():
		if _fall_top == -INF:
			_fall_up = (planet.global_basis.inverse() * up_direction).normalized()
		_fall_top = maxf(_fall_top, local.dot(_fall_up))
		return
	if _fall_top == -INF:
		return
	var drop := _fall_top - local.dot(_fall_up)
	_fall_top = -INF
	if drop <= FALL_SAFE_DROP or Time.get_ticks_msec() < _fall_grace_until \
			or not health_component.fall_damage_enabled:
		return
	var share := clampf((drop - FALL_SAFE_DROP) / (FALL_LETHAL_DROP - FALL_SAFE_DROP), 0.0, 1.0)
	health_component.take_damage(health_component.max_health * share)


## Gira sobre la vertical hacia [dir] como mucho [max_angle] radianes.
func _turn_toward(dir: Vector3, max_angle: float) -> void:
	var up := -gravity_direction.normalized()
	var forward := project_on_gravity_plane(global_basis.z)
	if forward == Vector3.ZERO:
		return
	var step := clampf(forward.signed_angle_to(dir, up), -max_angle, max_angle)
	if absf(step) < 1e-5:
		return
	global_basis = Basis(up, step) * global_basis
	orthonormalize()


func _on_target_detected(target: Node3D) -> void:
	# Comiendo solo lo percibe si se le arrima (Perception.feeding_reach): suelta la comida y le ataca. Pasada
	# la pelea vuelve a ella si le queda tiempo (_back_to_meal).
	if is_feeding():
		var state := provoked_state if provoked_state != &"" else detect_state
		if state != &"" and target != null:
			ai_controller.target = target
			ai_controller.transition_to(state)
		return
	# Al compañero del jugador, como al jugador.
	if lets_player_approach and target != null \
			and (target.is_in_group(&"player") or target.is_in_group(Companion.GROUP)):
		return
	ai_controller.transition_to(detect_state)
	_alert_pack(target)


## Avisa de [target] a los de su especie a menos de alert_radius. Los que acuden no avisan a su
## vez: el que avisa ya llega a todos los que tiene cerca.
func _alert_pack(target: Node3D) -> void:
	if alert_radius <= 0.0 or npc_type == &"" or target == null or _is_dying:
		return
	var called := 0
	for ally in CreatureGrid.near(global_position, alert_radius):
		if ally == self or ally.npc_type != npc_type or not ally.active or ally.is_dead:
			continue
		if ally.global_position.distance_to(global_position) <= alert_radius and ally.answer_call(target):
			called += 1
	if called > 0 and alert_sound != &"":
		CombatFx.play(alert_sound, global_position, {"pitch": voice_pitch})


## Los de su misma especie (npc_type) son aliados: no se muerden entre ellos al atacar en grupo.
func is_ally(other: Node) -> bool:
	var npc := other as NPCController
	return npc != null and npc != self and npc_type != &"" and npc.npc_type == npc_type


## Un compañero le avisa de [target]: va a por él (lo recuerda aunque aún no lo vea, ver
## Perception.memory_time). Devuelve true si acude, false si ya estaba con él o no puede.
func answer_call(target: Node3D) -> bool:
	var state := provoked_state if provoked_state != &"" else detect_state
	if _is_dying or state == &"" or ai_controller.target == target or is_feeding():
		return false
	ai_controller.target = target
	ai_controller.transition_to(state)
	return true


## El perfil de combate con el que come carne (CreatureCombatProfile.feed_anims), o null si su
## especie no la come.
func feed_profile() -> CreatureCombatProfile:
	for child in ai_controller.get_children():
		var combat := child as CreatureCombatState
		if combat != null and combat.profile != null and not combat.profile.feed_anims.is_empty():
			return combat.profile
	return null


## Va a comerse [food] (los restos del jugador, PlayerRemains): pasa a FeedState, que se monta la
## primera vez. Deja al objetivo que tuviera. Devuelve false si no come carne o no puede.
func feed_on(food: Node3D) -> bool:
	if not active or is_dead or _is_dying or not is_instance_valid(food):
		return false
	var state := ai_controller.get_node_or_null(^"FeedState") as FeedState
	if state == null:
		var feeding := feed_profile()
		if feeding == null:
			return false
		state = FeedState.new()
		state.name = "FeedState"
		state.profile = feeding
		ai_controller.add_state(state)
	var already := ai_controller.get_current_state() == &"FeedState"
	if already:
		state.exit()
	state.food = food
	if food != meal:
		meal_left = MEAL_TIME
	meal = food
	_meal_hurt = 0.0
	ai_controller.target = null
	if perception:
		perception.forget()
	if already:
		state.enter()
	else:
		ai_controller.transition_to(&"FeedState")
	return true


func _on_target_lost() -> void:
	if is_feeding():
		return
	ai_controller.transition_to(lose_state)


## Si está comiendo (FeedState, con su comida aún ahí).
func is_feeding() -> bool:
	return meal != null and is_instance_valid(meal) and ai_controller.get_current_state() == &"FeedState"


## Ya sin pelea (parado o deambulando, sin objetivo y sin que le hieran desde hace MEAL_CALM s), vuelve a su
## comida si sigue ahí, a menos de MEAL_RETURN m y le queda tiempo para ella (meal_left). Se la quita
## (meal = null) al acabar de comer (FeedState).
func _back_to_meal() -> void:
	if not is_instance_valid(meal) or meal.is_queued_for_deletion() or meal_left <= 0.0:
		meal = null
		return
	if is_dead or _is_dying or not active or ai_controller.target != null \
			or Time.get_ticks_msec() - _hurt_msec < MEAL_CALM * 1000.0:
		return
	var state := ai_controller.get_current_state()
	if state != &"IdleState" and state != &"WanderState":
		return
	if meal.global_position.distance_to(global_position) > MEAL_RETURN:
		return
	feed_on(meal)


func _on_damaged(amount: float, source: Node) -> void:
	var hit := _incoming_hit
	_incoming_hit = null
	if is_dead:
		return
	is_hit = true
	_hit_timer = hit_stun_duration
	_hurt_msec = Time.get_ticks_msec()
	if animation_controller:
		animation_controller.trigger_hit()
	# El golpe que mata suena con la muerte.
	if hurt_sound != &"" and health_component.health > 0.0:
		CombatFx.play(hurt_sound, global_position, {"pitch": voice_pitch})
	# Comiendo aguanta los golpes (los encaja sin soltar la comida) hasta que le quitan MEAL_TOLERANCE.
	if is_feeding():
		_meal_hurt += amount
		if _meal_hurt < MEAL_TOLERANCE * health_component.max_health:
			if source is Node3D and source != self:
				_alert_pack(source)
			return
	# Quien te pega es un objetivo aunque Perception no lo vigile.
	var provoked := provoked_state if provoked_state != &"" else detect_state
	if provoked != &"" and source is Node3D and source != self and not _is_dying:
		var known := ai_controller.target == source
		ai_controller.target = source
		ai_controller.transition_to(provoked)
		if not known:
			_alert_pack(source)
	if hit != null:
		var combat := ai_controller.combat_state()
		if combat != null and health_component.health > 0.0:
			combat.receive_impact(hit)
		_react_to_hit(hit, amount, combat)


## Hurtboxes del cuerpo y de la cabeza, y el respingo. Se crean aquí para que cualquier criatura
## con esqueleto se pueda golpear sin tocar su escena.
func _build_hurtboxes() -> void:
	if collision_shape != null and collision_shape.shape != null:
		var body_box := Hurtbox.attach(self, self, collision_shape.shape, collision_shape.transform, &"body")
		body_box.health = health_component
		hurtboxes.append(body_box)
		_body_box_shape = body_box.get_child(0) as CollisionShape3D
	var skeleton := get_skeleton()
	if skeleton == null:
		return
	if head_bone != &"" and skeleton.find_bone(head_bone) >= 0:
		var attachment := BoneAttachment3D.new()
		attachment.name = "HeadHurtbox"
		attachment.bone_name = head_bone
		skeleton.add_child(attachment)
		var sphere := SphereShape3D.new()
		# La esfera se mide en metros aunque el hueso venga escalado (el armature va a 0,01).
		sphere.radius = head_radius * body_size
		_head_sphere = sphere
		var holder := Node3D.new()
		attachment.add_child(holder)
		holder.set_as_top_level(false)
		var head_box := Hurtbox.attach(holder, self, sphere, Transform3D.IDENTITY, &"head", head_multiplier)
		head_box.health = health_component
		holder.scale = Vector3.ONE / maxf(attachment.global_basis.get_scale().x, 1e-4) if attachment.is_inside_tree() else Vector3.ONE
		hurtboxes.append(head_box)
		_head_holder = holder
	if not flinch_bones.is_empty():
		hit_react = HitReact.new()
		hit_react.name = "HitReact"
		hit_react.chain = flinch_bones
		hit_react.max_angle = 29.0
		skeleton.add_child(hit_react)


var _head_holder: Node3D
var _head_sphere: SphereShape3D
var _body_box_shape: CollisionShape3D
## Lo de la escena antes de ninguna variante (_capture_base), y los materiales del pelaje (copias
## propias, para teñirlas) con su color de partida.
var _base: Dictionary = {}
var _coat: Array[StandardMaterial3D] = []
var _coat_colors: Array[Color] = []
## Manada con la que salió (join_group): quién la encabeza y, en él, los que se le unieron.
var _pack_leader: NPCController
var _pack: Array[NPCController] = []
var _variant_rng: RandomNumberGenerator
## Mutilaciones al morir (solo los esqueletos con tabla en AnimalGore).
var _gore: AnimalGore
## Lo que sangra, el rastro que deja y lo que la frena (fuera del editor).
var wounds: CreatureWounds
## Huye cuando la hieren (su provoked_state es un FleeState).
var _prey := false
var _skeleton: Skeleton3D
var _action_channel: CreatureActionChannel
## Dónde vive (donde apareció), en el marco del planeta: así sobrevive a los rebases del origen
## flotante. INF = aún no se sabe.
var _home_local := Vector3.INF
## Escaladores de ritmo de los clips de correr y esprintar (ver run_clip_speed): [nodo, m/s].
var _gait: Array = []


## El esqueleto del modelo, esté donde esté dentro de él (cada rig lo cuelga de un sitio).
func get_skeleton() -> Skeleton3D:
	if _skeleton == null and npc_model != null:
		var found := npc_model.find_children("*", "Skeleton3D", true, false)
		if not found.is_empty():
			_skeleton = found[0] as Skeleton3D
	return _skeleton


## Fija dónde vive (centro de su territorio).
func set_home(point: Vector3) -> void:
	_home_local = planet.to_local(point) if planet != null else Vector3.INF


## Dónde vive, en mundo. La primera vez que se pide sin saberlo, donde está ahora (una criatura
## soltada a mano no pasa por activate()). INF si aún no tiene planeta.
func get_home() -> Vector3:
	if planet == null:
		return Vector3.INF
	if _home_local == Vector3.INF:
		set_home(global_position)
	return planet.to_global(_home_local)


## Mete un TimeScale delante de los clips de correr y esprintar del árbol (las entradas 1 de los
## Blend2 bRun y bSprint, que es como los nombra AnimationController en todas las especies).
func _setup_gait() -> void:
	# En el editor no: el árbol cambiado se guardaría con la escena.
	if Engine.is_editor_hint() or animation_controller == null \
			or (run_clip_speed <= 0.0 and sprint_clip_speed <= 0.0):
		return
	var tree := animation_controller.animation_tree
	if tree == null or not (tree.tree_root is AnimationNodeBlendTree):
		return
	var tree_root := (tree.tree_root as AnimationNodeBlendTree).duplicate(true) as AnimationNodeBlendTree
	for gait in [[&"bRun", &"gait_run", run_clip_speed], [&"bSprint", &"gait_sprint", sprint_clip_speed]]:
		if gait[2] <= 0.0:
			continue
		var source := AnimGraph.input_of(tree_root, gait[0], 1)
		if source == StringName():
			continue
		tree_root.add_node(gait[1], AnimationNodeTimeScale.new())
		tree_root.disconnect_node(gait[0], 1)
		tree_root.connect_node(gait[1], 0, source)
		tree_root.connect_node(gait[0], 1, gait[1])
		_gait.append([gait[1], gait[2]])
	tree.tree_root = tree_root


func _update_gait() -> void:
	var speed := movement.velocity.length()
	for gait in _gait:
		# Uno más grande da zancadas más largas: el mismo ciclo cubre más suelo.
		var rate := clampf(speed / (gait[1] * body_size), 0.5, 2.0) if speed > 0.3 else 1.0
		animation_controller.animation_tree.set("parameters/%s/scale" % gait[0], rate)


# ---------------------------------------------------------------------------------------------
# Variedad


## Guarda lo de la escena que cambia con la variante. La forma de colisión pasa a ser propia: la
## comparten todos los de la escena y cada uno la escala a su tamaño.
func _capture_base() -> void:
	_base = {
		"max_health": health_component.max_health,
		"speed": movement.speed,
		"model_scale": npc_model.scale,
		"eye_height": perception.eye_height if perception != null else 0.0,
	}
	if collision_shape != null and collision_shape.shape != null:
		collision_shape.shape = collision_shape.shape.duplicate()
		_base.shape_origin = collision_shape.position
		var capsule := collision_shape.shape as CapsuleShape3D
		if capsule != null:
			_base.radius = capsule.radius
			_base.height = capsule.height
	if coat_tints.is_empty():
		return
	var copies := {}
	for node in npc_model.find_children("*", "MeshInstance3D", true, false):
		var mesh_instance := node as MeshInstance3D
		if mesh_instance.mesh == null:
			continue
		for i in mesh_instance.mesh.get_surface_count():
			var material := mesh_instance.get_surface_override_material(i)
			if material == null:
				material = mesh_instance.mesh.surface_get_material(i)
			if not material is StandardMaterial3D:
				continue
			if not copies.has(material):
				var copy := material.duplicate() as StandardMaterial3D
				copies[material] = copy
				_coat.append(copy)
				_coat_colors.append(copy.albedo_color)
			mesh_instance.set_surface_override_material(i, copies[material])


func get_variants() -> Array[CreatureVariant]:
	return variants


## Sortea su variante (por peso, sin pasar del tope de su manada), su tamaño dentro de ella y su
## pelaje. [rng] null = uno propio al azar.
func roll_variant(rng: RandomNumberGenerator) -> void:
	if _base.is_empty():
		return
	if rng == null:
		rng = RandomNumberGenerator.new()
		rng.randomize()
	_variant_rng = rng
	super.roll_variant(rng)
	if not coat_tints.is_empty():
		var tint := coat_tints[rng.randi() % coat_tints.size()]
		for i in _coat.size():
			_coat[i].albedo_color = _coat_colors[i] * tint


## Además de los números (AmbientAnimal), la vida, la guardia, la velocidad, el modelo, la
## percepción y lo que choca. Repone la vida entera: es para cuando aparece.
func apply_variant(v: CreatureVariant, size: float = -1.0) -> void:
	if _base.is_empty():
		return
	super.apply_variant(v, size)
	var strength := v.strength(body_size) if v != null else 1.0
	poise_scale = (v.poise if v != null else 1.0) * strength
	health_component.max_health = _base.max_health * (v.health if v != null else 1.0) * strength
	health_component.health = health_component.max_health
	movement.speed = _base.speed * speed_scale
	npc_model.scale = _base.model_scale * body_size
	if perception != null:
		perception.eye_height = _base.eye_height * body_size
	if _base.has("shape_origin"):
		collision_shape.position = _base.shape_origin * body_size
		if _body_box_shape != null:
			_body_box_shape.position = collision_shape.position
	var capsule := collision_shape.shape as CapsuleShape3D if collision_shape != null else null
	if capsule != null and _base.has("radius"):
		capsule.radius = _base.radius * body_size
		capsule.height = _base.height * body_size
		if animation_controller != null:
			animation_controller.lod_radius = collision_shape.position.length() + maxf(capsule.height * 0.5, capsule.radius)
	if _head_sphere != null:
		_head_sphere.radius = head_radius * body_size


## Si le falta vida (un golpe, una caída).
func is_wounded() -> bool:
	return health_component.health < health_component.max_health


## Radio (m) en el que reacciona a su objetivo un estado que lo vigila con [base] (IdleState,
## WanderState): una presa herida ya no se fía (wounded_wary_radius).
func threat_radius(base: float) -> float:
	if base > 0.0 and _prey and is_wounded():
		return maxf(base, wounded_wary_radius)
	return base


## Hay un rastro de sangre fresco hasta ella (CreatureWounds.tracked).
func tracked() -> bool:
	return wounds != null and wounds.tracked()


## Si su variante sabe hacer el ataque [id] del perfil.
func can_use_attack(id: StringName) -> bool:
	return variant == null or not id in variant.excluded_attacks


func _variant_allowed(v: CreatureVariant) -> bool:
	return v.max_per_group <= 0 or _pack_count(v) < v.max_per_group


## Cuántos otros de su manada llevan la variante [v].
func _pack_count(v: CreatureVariant) -> int:
	var head := _pack_leader if _pack_leader != null and is_instance_valid(_pack_leader) else self
	var count := 0
	for member in [head] + head._pack:
		if member == self or not is_instance_valid(member) or not member.in_play() or member.variant != v:
			continue
		if member == head or member._pack_leader == head:
			count += 1
	return count


## Sale en la manada de [leader]: vive donde él y, si la variante que ha sorteado ya está cubierta
## en la manada (max_per_group: un solo macho grande), sortea otra.
func join_group(leader: AmbientAnimal) -> void:
	var head := leader as NPCController
	if head == null or head == self:
		return
	set_home(head.get_home())
	_pack_leader = head
	head._pack.append(self)
	if variant != null and variant.max_per_group > 0 and _pack_count(variant) >= variant.max_per_group:
		roll_variant(_variant_rng)


## Canal de animaciones de acción (ataques) encima de la locomoción; se monta la primera vez.
func get_action_channel() -> CreatureActionChannel:
	if _action_channel == null and animation_controller != null:
		_action_channel = CreatureActionChannel.build(animation_controller.animation_tree)
	return _action_channel


func _set_hurtboxes_enabled(value: bool) -> void:
	for box in hurtboxes:
		if is_instance_valid(box):
			box.set_enabled(value)


func _on_hit_received(info: DamageInfo, _applied: float) -> void:
	_incoming_hit = info


func _react_to_hit(info: DamageInfo, applied: float, combat: CreatureCombatState) -> void:
	if hit_react == null:
		return
	var direction := info.direction
	var motion := info.blade_motion.slide(up_direction)
	if motion.length_squared() > 0.0001 and info.kind != ItemData.DamageKind.PIERCE:
		direction = direction * 0.35 + motion.normalized() * 0.65
	var force := clampf((applied + info.poise * 0.25) / 30.0, 0.72, 1.25)
	var response := 1.0
	if combat != null:
		response = clampf(sqrt(60.0 / maxf(combat.profile.max_poise * poise_scale, 1.0)), 0.45, 1.15)
		force *= response
	if info.resisted and not info.broke_posture:
		force *= 0.4
		is_hit = false
	elif info.broke_posture or info.execution:
		force = 1.5
	hit_react.flinch(direction, up_direction, force, info.part == &"head")
	if info.source is PlayerController:
		hit_react.flash(info.point, CombatFx.HIT_STEEL if info.resisted else CombatFx.HIT_GOLD)
	if not info.resisted or info.broke_posture:
		var distance := clampf(0.12 + info.knockback * 0.48, 0.14, 0.6) * response
		if info.broke_posture:
			distance = 0.52 * response
		if info.execution:
			distance = (0.78 if info.kind == ItemData.DamageKind.BLUNT else 0.46) * response
			# Suelta el apoyo cuando ya ha empezado a caer.
			hit_react.hold_buckle(0.62)
		hit_react.recoil(info, distance)
		hit_react.hold_impact(0.15 if info.execution else 0.085)


## Lo que está haciendo en combate, para quien pelea con él (CombatRead): lo cuenta su estado de
## IA si sabe (get_situation), y si no, nada.
func get_combat_situation() -> StringName:
	if is_dead or _is_dying:
		return &"dead"
	var state := ai_controller.get_node_or_null(NodePath(ai_controller.get_current_state()))
	if state != null and state.has_method(&"get_situation"):
		return state.get_situation()
	return &""


## Le han parado un golpe en seco (Guard): se lo cuenta a su estado de IA, que sabrá qué hacer.
func on_parried(info: DamageInfo) -> void:
	var state := ai_controller.get_node_or_null(NodePath(ai_controller.get_current_state()))
	if state != null and state.has_method(&"on_parried"):
		state.on_parried(info)


## Punto al que se apunta al fijar este objetivo (centro de la cápsula).
func get_lock_point() -> Vector3:
	return collision_shape.global_position if collision_shape != null else global_position


## Muerta, se despieza.
func can_use() -> bool:
	return is_dead


func use(player: PlayerController) -> bool:
	player.survival.open_corpse(self)
	return true


## Se apunta como una bola alrededor del centro del cuerpo (UseTarget).
func use_segment() -> PackedVector3Array:
	var center := get_lock_point()
	return PackedVector3Array([center, center])


func use_radius() -> float:
	return UseTarget.CORPSE_RADIUS


## Para despiezarlo (Butchering, Carcass; lo mismo lleva FaunaCorpse): el grueso (radio) y el largo
## del cuerpo (m), los de su cápsula de colisión a su tamaño.
func butcher_shape() -> Vector2:
	var capsule := collision_shape.shape as CapsuleShape3D if collision_shape != null else null
	if capsule == null:
		return Vector2(0.4, 1.3)
	return Vector2(capsule.radius, capsule.height) * collision_shape.global_basis.get_scale().x


## Lo que se esconde al quedar la canal (Carcass.strip).
func butcher_model() -> Node3D:
	return npc_model


## Sale del pool: repone salud, estado, IA y animación, para quedar indistinguible de uno
## recién instanciado.
func activate(point: Vector3, environment: AmbientFaunaHabitat,
		rng: RandomNumberGenerator) -> void:
	var ground := environment as GroundFaunaHabitat
	if ground != null:
		planets = ground.planets
	var settings := profile as GroundFaunaProfile
	corpse_duration = settings.corpse_duration if settings != null else 0.0
	_life_id += 1
	butchered = false
	butcher_progress = 0.0
	inventory.clear()
	BloodStains.clear(self)
	MuzzleBlood.clear(self)
	Carcass.clear(self)
	if wounds != null:
		wounds.restore()
	if _gore != null:
		_gore.reset()
	is_dead = false
	_is_dying = false
	is_hit = false
	_hit_timer = 0.0
	if hit_react != null:
		hit_react.reset()
	_enable_body()
	_set_hurtboxes_enabled(true)
	_pack_leader = null
	_pack.clear()
	roll_variant(rng)
	if health_component != null:
		health_component.revive()
	_frame_offset = rng.randi() % (AI_STRIDE_FAR * LIGHT_STRIDE)
	_ai_update_stride = 1
	_light_stride = 1
	_light_delta = 0.0
	_detail_hidden = false
	_fall_top = -INF
	_fall_grace_until = Time.get_ticks_msec() + int(FALL_GRACE * 1000.0)
	super.activate(point, environment, rng)
	if persistent:
		add_to_group(GameManager.SAVEABLE_GROUP)
	CreatureGrid.add(self)
	update_nearest_planet()
	set_home(point)
	if planet != null:
		gravity_direction = planet.get_gravity_direction(global_position)
		up_direction = -gravity_direction
		align_to_gravity(gravity_direction, 1.0)
	ai_controller.target = null
	ai_controller.is_attacking = false
	ai_controller.desired_direction = Vector3.ZERO
	ai_controller.desired_facing = Vector3.ZERO
	if initial_ai_state != &"":
		ai_controller.transition_to(initial_ai_state)
	current_animation = AnimationController.Anim.IDLE
	if animation_controller:
		animation_controller.snap_to(AnimationController.Anim.IDLE)
	if perception:
		perception.set_physics_process(true)
	set_physics_process(true)
	reset_physics_interpolation()


## Un cadáver reciclado por distancia suelta su plaza: sin limpiar la muerte aquí, in_play()
## seguiría siendo cierto y el pool no lo volvería a usar nunca.
func deactivate() -> void:
	var combat := ai_controller.combat_state()
	if combat != null and combat.runner != null:
		combat.runner.cancel()
	is_dead = false
	_is_dying = false
	_set_hurtboxes_enabled(false)
	super.deactivate()
	CreatureGrid.remove(self)
	if perception:
		perception.set_physics_process(false)
	if is_in_group(GameManager.SAVEABLE_GROUP):
		remove_from_group(GameManager.SAVEABLE_GROUP)


func in_play() -> bool:
	return active or is_dead or _is_dying


## Sale de la rejilla también si se libera o se saca del árbol sin pasar por el pool; y vuelve si
## entra otra vez estando activa.
func _enter_tree() -> void:
	if active and not Engine.is_editor_hint():
		CreatureGrid.add(self)


func _exit_tree() -> void:
	CreatureGrid.remove(self)


func lockable() -> bool:
	return super.lockable() and not is_dead and not _is_dying \
		and health_component != null and not health_component.is_dead


## Detalle por distancia: cerca, entera; a media distancia, ligera (_light_stride); lejos, dormida en
## vez de reciclarse.
func set_detail(distance: float) -> void:
	var settings := profile as GroundFaunaProfile
	if settings == null:
		return
	var full := settings.full_detail_distance
	var light := maxf(settings.light_detail_distance, full)
	# Fuera de cámara, y sin nadie a quien perseguir o de quien huir, solo va entera de cerca.
	var hidden := active and full > 0.0 and ai_controller.target == null \
		and not AnimationLod.in_view(self, _view_radius())
	if hidden:
		full = minf(full, settings.near_detail_distance)
	_detail_hidden = hidden
	_detail_distance = distance
	# Un cuerpo que aún cae, o que se está muriendo, se simula entero esté donde esté. Uno que anda o
	# corre no se duerme hasta que se para o se aleja otro tanto: dormido a media zancada correría
	# en el sitio.
	var entire: bool = full <= 0.0 or distance <= full or not active or not is_on_floor()
	var awake: bool = entire or distance <= light \
		or (current_animation != AnimationController.Anim.IDLE and distance <= light + full)
	if not awake and is_physics_processing():
		_fall_asleep()
	set_physics_process(awake)
	_light_stride = 1 if entire else (HIDDEN_LIGHT_STRIDE if hidden else LIGHT_STRIDE)
	if not entire and animation_controller != null:
		animation_controller.full_rate = false
	if perception:
		perception.set_physics_process(entire and active)
	# En el tramo ligero la IA ya va al ritmo de los pasos enteros.
	_ai_update_stride = 1 if distance <= settings.near_detail_distance or not entire else AI_STRIDE_FAR


## Fuera de cámara se duerme pasada la dormant_distance de su perfil (0 = nunca).
func dormant_distance() -> float:
	var settings := profile as GroundFaunaProfile
	return settings.dormant_distance if settings != null and settings.dormant_distance > 0.0 else INF


## No se duerme con alguien a quien perseguir o de quien huir, herida (deja rastro), muriéndose o
## en el aire.
func _may_go_dormant() -> bool:
	return super._may_go_dormant() and not is_dead and not _is_dying and ai_controller.target == null \
		and not tracked() and is_on_floor()


## Radio (m) con que asoma en cámara: el de su cuerpo más un margen.
func _view_radius() -> float:
	var radius := animation_controller.lod_radius if animation_controller != null else impact_radius
	return radius + OFFSCREEN_VIEW_MARGIN


## Se queda quieta y de pie mientras duerme: sin física nadie más le cambia la animación. Al
## despertar, la IA sigue donde iba.
func _fall_asleep() -> void:
	velocity = Vector3.ZERO
	movement.velocity = Vector3.ZERO
	_light_delta = 0.0
	current_animation = AnimationController.Anim.IDLE
	if animation_controller != null:
		animation_controller.full_rate = false
		animation_controller.snap_to(AnimationController.Anim.IDLE)


## Un impacto letal (casco, bala) lo mata por su HealthComponent, para que corra la animación
## de muerte y deje cadáver. La sangre marca el punto del golpe.
func die(point: Vector3) -> void:
	if not active or _is_dying:
		return
	_is_dying = true
	CombatFx.blood(self, point, -gravity_direction.normalized(), ItemData.DamageKind.BLUNT, 60.0)
	if _gore != null:
		_gore.note_blast(point)
	if health_component != null and not health_component.is_dead:
		health_component.take_damage(health_component.health, self)
	_on_died()


func _on_died() -> void:
	var combat := ai_controller.combat_state()
	if combat != null and combat.runner != null:
		combat.runner.cancel()
	_is_dying = true
	active = false
	# Quien lleva la cuenta de las muertes: los encargos de caza (SettlementManager.creature_killed).
	get_tree().call_group(KILLS_GROUP, &"creature_killed", self,
		health_component.last_attacker if health_component != null else null)
	if death_sound != &"":
		CombatFx.play(death_sound, global_position, {"pitch": voice_pitch})
	startle_near(get_tree(), global_position, DEATH_STARTLE_RADIUS)
	_set_hurtboxes_enabled(false)
	ai_controller.desired_direction = Vector3.ZERO
	ai_controller.desired_facing = Vector3.ZERO
	ai_controller.is_attacking = false
	if perception:
		perception.set_physics_process(false)

	await get_tree().create_timer(0.4).timeout
	# El pool puede haberlo reciclado por distancia durante la espera; deactivate() limpia
	# _is_dying, y entonces esta muerte ya no va con este cuerpo.
	if not is_instance_valid(self) or not _is_dying:
		return

	is_dead = true
	collision_layer = 0
	collision_mask  = 1
	velocity = Vector3.ZERO
	if animation_controller:
		animation_controller.trigger_death()
	if corpse_duration <= 0.0:
		_retire()
		return
	ai_controller.transition_to(&"DeathState")
	var life := _life_id
	_bleed_out(life)
	# Si ha sangrado por el camino, el cadáver espera al final del rastro lo que dura el rastro.
	var duration := maxf(corpse_duration, BloodPool.TRAIL_LIFETIME) if tracked() else corpse_duration
	get_tree().create_timer(duration).timeout.connect(
		func(): if is_instance_valid(self) and _life_id == life: _retire()
	)


## El cadáver se desangra: ya en el suelo, un charco debajo que se va extendiendo, a la medida de
## la criatura.
func _bleed_out(life: int) -> void:
	await get_tree().create_timer(BLEED_OUT_DELAY).timeout
	if not is_instance_valid(self) or _life_id != life or not is_dead:
		return
	var size := 1.0
	var capsule := collision_shape.shape as CapsuleShape3D if collision_shape != null else null
	if capsule != null:
		size = clampf(capsule.radius * 8.0, 1.5, 3.8)
	var at := collision_shape.global_position if collision_shape != null else global_position
	BloodPool.spawn(self, at, gravity_direction * 9.8, size, BLEED_OUT_GROW, 1)


## Fin del cadáver: al pool si lo gobierna un spawner, o fuera de la escena si es suelto.
func _retire() -> void:
	if profile != null:
		deactivate()
	else:
		queue_free()


func get_save_data() -> Dictionary:
	return {
		"position": {
			"x": global_position.x,
			"y": global_position.y,
			"z": global_position.z,
		},
		"basis": {
			"xx": global_basis.x.x, "xy": global_basis.x.y, "xz": global_basis.x.z,
			"yx": global_basis.y.x, "yy": global_basis.y.y, "yz": global_basis.y.z,
			"zx": global_basis.z.x, "zy": global_basis.z.y, "zz": global_basis.z.z,
		},
		"health": health_component.health,
		"variant": String(variant.id) if variant != null else "",
		"size": body_size,
		"ai_state": str(ai_controller.get_current_state()),
		"planets_path": str(planets.get_path()) if planets else "",
	}


func restore_save_data(save: Dictionary) -> void:
	global_position = Vector3(save.position.x, save.position.y, save.position.z)
	var b = save.basis
	global_basis = Basis(
		Vector3(b.xx, b.xy, b.xz),
		Vector3(b.yx, b.yy, b.yz),
		Vector3(b.zx, b.zy, b.zz),
	)
	var saved_variant: CreatureVariant = null
	var saved_id: String = save.get("variant", "")
	saved_id = LEGACY_VARIANT_IDS.get(saved_id, saved_id)
	for v in variants:
		if v != null and String(v.id) == saved_id:
			saved_variant = v
	apply_variant(saved_variant, save.get("size", 1.0))
	health_component.health = save.health

	var planets_path: String = save.get("planets_path", "")
	if not planets_path.is_empty():
		var found := get_tree().root.get_node_or_null(planets_path)
		if found:
			planets = found

	var saved_state := StringName(save.get("ai_state", str(initial_ai_state)))
	if saved_state != ai_controller.get_current_state():
		ai_controller.transition_to(saved_state)


func post_restore() -> void:
	update_nearest_planet()
	if not planet:
		return
	gravity_direction = planet.get_gravity_direction(global_position)
	up_direction = -gravity_direction
	align_to_gravity(gravity_direction, 1.0)

	set_physics_process(false)
	while not is_ground_ready():
		await get_tree().create_timer(0.5).timeout
	set_physics_process(true)
