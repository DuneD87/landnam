class_name PlayerCombat
extends Node

## Combate del jugador, al estilo souls: todo en tiempo real y por colisión.
##
##   Clic izquierdo   golpe ligero (encadena combo; corriendo o tras rodar, golpe a la carrera);
##                    mantenido, el pesado (se carga mientras se mantenga)
##                    · con arco/tirachinas: tensar y soltar
##   Clic derecho     guardia (escudo con un arma de una mano, o el arma a dos manos): alzarla
##                    justo antes del golpe lo para en seco · con arco/tirachinas/lanza: apuntar
##   Alt              esquivar rodando hacia donde te mueves; quieto, paso atrás
##   Q / rueda (clic) fijar objetivo; mover el ratón de lado cambia de objetivo
##
## Los golpes cuerpo a cuerpo son atómicos: una vez empezados llegan hasta el final (preparar,
## tajo y seguimiento); lo que se pulse mientras tanto, otro golpe o una esquiva, se guarda y
## sale en cuanto acaba. Solo los corta un tambaleo, y los golpes pesados y los de las armas a
## dos manos aguantan más mientras se descargan (hyperarmor). Cada familia de armas tiene su
## repertorio de animaciones y tiempos (MeleeMoveset).
##
## Los golpes de hoja se resuelven barriendo la hoja real del arma (la que mueve la pose)
## contra los Hurtbox de las criaturas en la ventana activa de cada golpe. Rodar apaga el
## hurtbox propio durante los fotogramas de invulnerabilidad. La estamina limita golpes,
## esquivas, carrera y tensar.
##
## Lo crea player_controller en _ready y le pasa el control del movimiento en los estados que lo
## necesitan (golpe, esquiva, tambaleo, muerte) a través de apply_motion() y update_facing().
##
## Aquí están el estado, el orden de cada tick y los límites que el combate pone al movimiento. Lo que
## se hace en cada estado lo lleva su pieza (CombatPart): PlayerStrikes, PlayerDodge, PlayerRanged…

signal state_changed(new_state: State)

enum State {IDLE, ATTACK, DODGE, AIM, STAGGER, DEAD, GUARD}

const RIGHT_GRIP := CombatPose.RIGHT_GRIP
const LEFT_GRIP := CombatPose.LEFT_GRIP

## Lo que cansa esprintar (por segundo).
const SPRINT_DRAIN := 11.0
## Correr (sin andar ni esprintar) también cansa, despacio, y mientras se corre no se recupera.
const RUN_DRAIN := 2.0
## En guardia: velocidad (fracción de la de andar/correr) y lo que recupera el aguante.
const GUARD_SPEED := 0.5
const GUARD_REGEN := 0.35
## Andando a paso normal (Movement.is_brisk) recupera aguante a este ritmo, y no gasta.
const BRISK_REGEN := 0.75
## Animaciones de Mixamo reorientadas al jugador (tools/combat/retarget_mixamo.gd). Tiempos en
## segundos de cada animación, medidos sobre ella.
const STYLE_LIBRARY := "res://models/player/mixamo/combat_styles.tres"
const COMBAT_LIBRARY := "res://models/player/mixamo/combat_anims.tres"
## Gravedad (m/s²) sin planeta cerca.
const NO_PLANET_GRAVITY := 9.8

var player: PlayerController
var stamina: StaminaComponent
var hurtbox: Hurtbox
var hud: CombatHUD
var pose: CombatPose
var hit_react: HitReact
## Muñeco de trapo al morir (si la muerte no es la animación de Mixamo).
var ragdoll: Ragdoll
## Daño por partes, sangrado y miembros cercenados.
var body_damage: BodyDamage
## Estados duraderos (pierna rota…): los límites que ponen los pregunta el combate cada tick.
var status: StatusEffects
## Andar lisiado (cojear, muleta o arrastrarse) cuando tiene una pierna perdida o rota.
var cripple: Cripple
## Muerto por una fiera que come carne: se lo come (y queda lo que deja).
var devouring: Devouring
## La marca: a quién se tiene fijado.
var targeting := CombatTargeting.new()
var lock_target: Node3D:
	get: return targeting.target
	set(value): targeting.target = value
var state: State = State.IDLE
## Segundos en el estado. Lo cuenta la pieza que lo lleva.
var state_time: float = 0.0
## Lo que para los golpes (cuelga del HealthComponent); con qué y cuándo lo decide PlayerGuard.
var guard: Guard
## Velocidad en el plano del suelo que pone el combate este tick (apply_motion).
var motion: Vector3 = Vector3.ZERO
var skeleton: Skeleton3D
## Posturas de los packs debajo de los canales de acción.
var stance := CombatStance.new()
## La de sin peligro (de pie, las armas bajas).
var calm := CalmStance.new()

# Las piezas (cada una, un CombatPart).
var channels: ActionChannels = ActionChannels.new(self)
var input: CombatInput = CombatInput.new(self)
var strikes: PlayerStrikes = PlayerStrikes.new(self)
var blade: PlayerBlade = PlayerBlade.new(self)
var finisher: PlayerFinisher = PlayerFinisher.new(self)
var harvest: PlayerHarvest = PlayerHarvest.new(self)
var dodge: PlayerDodge = PlayerDodge.new(self)
var guarding: PlayerGuard = PlayerGuard.new(self)
var counter: CounterWindow = CounterWindow.new(self)
var ranged: PlayerRanged = PlayerRanged.new(self)
var bow: BowCycle = BowCycle.new(self)
var held: HeldWeapon = HeldWeapon.new(self)
var offhand: PlayerOffhand = PlayerOffhand.new(self)
var body: CombatBody = CombatBody.new(self)
var pose_feed: PoseFeed = PoseFeed.new(self)
var hurt: PlayerHurt = PlayerHurt.new(self)
var death: PlayerDeath = PlayerDeath.new(self)
var respawn: PlayerRespawn = PlayerRespawn.new(self)


func setup(owner_player: PlayerController) -> void:
	player = owner_player
	targeting.player = player
	name = "PlayerCombat"
	skeleton = player.player_model.get_node("Armature/Skeleton3D")
	_create_defenses()
	held.setup()
	body.setup()
	_create_modifiers()
	_create_injuries()
	cripple = Cripple.new(self)
	blade.setup()
	channels.setup()
	hud = CombatHUD.new()
	_add_part(hud, "CombatHUD")
	hud.setup(self)


func _add_part(node: Node, node_name: String, parent: Node = self) -> void:
	node.name = node_name
	parent.add_child(node)


## Aguante, el cuerpo que se puede herir y la guardia que lo protege.
func _create_defenses() -> void:
	stamina = StaminaComponent.new()
	_add_part(stamina, "Stamina")
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.38
	capsule.height = 1.72
	var health := player.health_component
	hurtbox = Hurtbox.attach(player, player, capsule, Transform3D(Basis.IDENTITY, Vector3(0, 0.9, 0)))
	hurtbox.health = health
	hurtbox.evaded.connect(dodge.on_evaded)
	guard = Guard.new()
	guard.body = player
	guard.stamina = stamina
	guard.blocked.connect(guarding.on_blocked)
	guard.parried.connect(guarding.on_parried)
	guard.broken.connect(guarding.on_broken)
	health.max_health = 100.0
	health.guard = guard
	health.hit_received.connect(hurt.on_hit)
	health.died.connect(death.on_died)


## Los modificadores del esqueleto, en el orden en que actúan.
func _create_modifiers() -> void:
	pose = CombatPose.new()
	pose.frame_node = player.player_model
	pose.after_pose = held.place
	_add_part(pose, "CombatPose", skeleton)
	hit_react = HitReact.new()
	hit_react.chain = [HumanRig.SPINE1, HumanRig.SPINE2, HumanRig.NECK, HumanRig.HEAD]
	hit_react.weights = [0.3, 0.3, 0.2, 0.2]
	hit_react.max_angle = 30.0
	_add_part(hit_react, "HitReact", skeleton)
	# El último modificador: mientras cae, manda sobre todo lo anterior.
	ragdoll = Ragdoll.new()
	ragdoll.frame_node = player.player_model
	ragdoll.world_mask = player.collision_mask
	ragdoll.exclude_body = player
	_add_part(ragdoll, "Ragdoll", skeleton)


## Las heridas, los estados y lo que se lo come muerto.
func _create_injuries() -> void:
	body_damage = BodyDamage.new()
	_add_part(body_damage, "BodyDamage")
	body_damage.setup(player.health_component, skeleton, player)
	var body_mesh := skeleton.get_node_or_null("Mesh_0") as MeshInstance3D
	if body_mesh != null:
		body_damage.dismemberment.capped.append(body_mesh)
	body_damage.dismemberment.frame_node = player.player_model
	body_damage.dismemberment.world_mask = player.collision_mask
	body_damage.dismemberment.exclude_body = player
	body_damage.limb_lost.connect(hurt.on_limb_lost)
	status = StatusEffects.new()
	status.health = player.health_component
	_add_part(status, "StatusEffects")
	status.applied.connect(hurt.on_status_applied)
	devouring = Devouring.new()
	_add_part(devouring, "Devouring")
	devouring.setup(self, skeleton)


## El arma que sujeta: el item equipado en la mano derecha (sea del lado que sea).
func weapon() -> ItemData:
	if not player.right_hand_equipped:
		return null
	return player.equiped_weapon


## La escena del arma que sujeta, o null.
func weapon_node() -> Node3D:
	return held.weapon


## Avanza el combate un tick. La llama player_controller dentro de su movimiento normal, después
## de leer el input de movimiento y antes de fijar la velocidad.
func physics_update(delta: float, input_dir: Vector3) -> void:
	respawn.record_start()
	input.advance(delta)
	dodge.since += delta
	strikes.combo_left = maxf(0.0, strikes.combo_left - delta)
	ranged.cooldown = maxf(0.0, ranged.cooldown - delta)
	counter.advance(delta)
	motion = Vector3.ZERO
	input.update_press(delta)
	guard.update(delta)
	channels.advance(delta)
	match state:
		State.IDLE:
			input.try_buffered()
			var data := weapon()
			if ranged.is_held() and data != null and data.is_ranged() and not cripple.active():
				ranged.enter()
		State.ATTACK:
			strikes.update(delta)
		State.DODGE:
			dodge.update(delta)
		State.AIM:
			ranged.update(delta)
		State.STAGGER:
			hurt.update(delta)
		State.DEAD:
			death.update(delta)
		State.GUARD:
			guarding.update(delta)
	if state != State.DEAD:
		input.try_buffered()
	targeting.update(delta)
	_update_limits(delta, input_dir)
	body.update()
	cripple.update(delta, input_dir)
	pose_feed.update(delta)
	guarding.update_blend()
	calm.update(self, delta)
	stance.update(self, delta)
	strikes.update_recovery(input_dir)


## Velocidad final del cuerpo: en golpe, esquiva, tambaleo y muerte el combate manda en el plano
## del suelo (salvo en el golpe en marcha, que sigue la marcha); la componente vertical (gravedad,
## salto) sigue siendo la del movimiento.
func apply_motion(velocity: Vector3) -> Vector3:
	if state == State.IDLE or state == State.AIM:
		return velocity
	if state == State.GUARD:
		return velocity + guarding.push
	var up := up_axis()
	if state == State.ATTACK and strikes.on_the_run:
		# En marcha se sigue a donde se va, algo más despacio.
		var along := velocity - up * velocity.dot(up)
		return up * velocity.dot(up) + along * PlayerStrikes.RUN_PACE + motion
	return up * velocity.dot(up) + motion


## Orienta el cuerpo si el combate lo decide. Devuelve false para dejar el giro por defecto.
func update_facing(delta: float, input_dir: Vector3) -> bool:
	match state:
		State.DODGE, State.STAGGER, State.DEAD:
			return true
		State.ATTACK:
			strikes.turn(delta)
			return true
		State.AIM:
			face(camera_forward(), delta, 14.0)
			return true
		State.GUARD:
			# En guardia se mira al peligro: al fijado o hacia donde mira la cámara.
			face(lock_dir() if lock_target != null else camera_forward(), delta, 12.0)
			return true
	if lock_target == null:
		return false
	# En primera persona, siempre al fijado (Locomotion pone el paso de lado o atrás): de cara a
	# donde se mueve, la vista iría por encima del hombro.
	var moving := input_dir.length() > 0.2 and not player.camera_controller.first_person
	face(flat(input_dir) if moving else lock_dir(), delta, 10.0)
	return true


## Gira el cuerpo hacia [dir] a [speed].
func face(dir: Vector3, delta: float, speed: float) -> void:
	var heading := flat(dir)
	if heading.length_squared() < 1e-4:
		return
	player.rotate_toward_direction(heading, delta, speed)


## Hacia arriba, donde está el jugador.
func up_axis() -> Vector3:
	return -player.gravity_direction.normalized()


func gravity_strength() -> float:
	return player.planet.gravity_strength if player.planet else NO_PLANET_GRAVITY


## [v] en el plano del suelo, de longitud 1; cero si es vertical.
func flat(v: Vector3) -> Vector3:
	var up := up_axis()
	var h := v - up * v.dot(up)
	return h.normalized() if h.length_squared() > 1e-8 else Vector3.ZERO


func camera_forward() -> Vector3:
	return flat(-player.camera.global_basis.z)


func body_forward() -> Vector3:
	return flat(player.global_basis.z)


## Hacia el objetivo fijado.
func lock_dir() -> Vector3:
	return flat(targeting.point_for(lock_target) - player.global_position)


func set_state(new_state: State) -> void:
	if new_state == state:
		return
	if state == State.GUARD:
		guard.lower()
		channels.stop("upper")
	# Primera persona: la voltereta deja el cuerpo hacia donde rodó (atrás, de lado). Acabada, se
	# pone de cara a la vista mientras la cámara aún no lo enseña (CameraController._follow_roll).
	if state == State.DODGE and dodge.rolling and new_state != State.STAGGER and new_state != State.DEAD \
			and player.camera_controller.first_person:
		var view := camera_forward()
		if view != Vector3.ZERO:
			player.rotate_toward_direction(view, 1.0, 1.0)
	state = new_state
	state_time = 0.0
	# Un tambaleo o paso atrás cortado (muerte, otra acción) no sigue posando.
	if new_state != State.STAGGER and new_state != State.DODGE:
		pose.motion_x = -1.0
	state_changed.emit(new_state)


func is_busy() -> bool:
	return state != State.IDLE


## Al agarrarse a una pared: sin objetivo fijado ni nada pulsado pendiente, y el arma fuera de la
## postura de carrera. Mientras trepa no pasa por physics_update (ClimbController).
func on_climb_start() -> void:
	release_lock()
	input.forget()
	if state == State.GUARD:
		set_state(State.IDLE)


func is_dead() -> bool:
	return state == State.DEAD


## El sonido de voz [id] con la voz del personaje: el "<id>_female" si es mujer y lo hay.
func voice(id: StringName) -> StringName:
	var character: CharacterData = GameManager.character
	if character != null and character.appearance != null and character.appearance.get_sex() == &"female":
		var female := StringName(String(id) + "_female")
		if CombatFx.has_sound(female):
			return female
	return id


## Lo que está haciendo, tal como lo leen las criaturas que pelean con él (CombatRead):
## &"windup" (un golpe que aún no hiere), &"active", &"recovering" (después del golpe),
## &"dodging", &"aiming", &"guarding", &"staggered", &"dead" o &"" (nada de eso).
func get_situation() -> StringName:
	match state:
		State.DEAD:
			return &"dead"
		State.STAGGER:
			return &"staggered"
		State.DODGE:
			return &"dodging"
		State.AIM:
			return &"aiming"
		State.GUARD:
			return &"guarding"
		State.ATTACK:
			return strikes.phase()
	return &"recovering" if strikes.recovering else &""


## Al cargar una partida: fuera de cualquier golpe, esquiva o muerte, y con todo lleno.
func on_restored() -> void:
	respawn.cancel()
	hit_react.reset()
	counter.clear()
	hud.cancel_fade()
	devouring.cancel()
	hurt.last_attacker = null
	strikes.abort()
	strikes.move = {}
	ranged.end()
	release_lock()
	if player.health_component.is_dead:
		player.health_component.revive()
	respawn.make_whole()
	hud.hide_death()
	set_state(State.IDLE)


func lock_on() -> void:
	targeting.lock_on()


func release_lock() -> void:
	targeting.release()


## Lo que el combate deja hacer al movimiento, y lo que cansa moverse.
func _update_limits(delta: float, input_dir: Vector3) -> void:
	var movement: Movement = player.movement
	# Libre para moverse a su aire: sin hacer nada, o golpeando en marcha.
	var free := state == State.IDLE or (state == State.ATTACK and strikes.on_the_run)
	var moving := input_dir.length() > 0.1 and free
	# Andando, Shift es el paso normal (Movement.is_brisk): no gasta, solo recupera menos (BRISK_REGEN).
	var sprinting := Input.is_action_pressed("Sprint") and moving and not movement.walking
	if sprinting and not stamina.drain(SPRINT_DRAIN, delta):
		sprinting = false
	# Correr no deja recuperar, ni siquiera agotado: para descansar hay que andar o pararse.
	if moving and not sprinting and not movement.walking and not movement.is_swimming and not cripple.active():
		stamina.drain(RUN_DRAIN, delta)
		stamina.hold_regen()
	movement.sprint_blocked = not free or stamina.exhausted or status.blocks(&"sprint")
	movement.brisk_blocked = not free or status.blocks(&"sprint")
	movement.jump_blocked = state != State.IDLE or status.blocks(&"jump")
	var pace := 0.45 if state == State.AIM else (GUARD_SPEED if state == State.GUARD else 1.0)
	movement.speed_scale = pace * status.speed_mult()
	stamina.regen_scale = status.stamina_regen_mult() * (GUARD_REGEN if state == State.GUARD else 1.0) \
		* (BRISK_REGEN if movement.is_brisk else 1.0)
	if player.needs != null:
		stamina.regen_scale *= player.needs.stamina_regen_mult()
	player.current_animation = AnimationController.Anim.DEATH if state == State.DEAD else player.current_animation
	# Tambaleo y paso atrás procedurales van sobre la animación de estar quieto: los pasos los
	# dan las piernas por IK (si debajo corriera, las piernas seguirían corriendo). El golpe en
	# marcha deja debajo la carrera: solo pone el tronco y los brazos.
	if pose.motion_x >= 0.0 or (state == State.ATTACK and not strikes.on_the_run):
		player.current_animation = player.equiped_weapon.idle_animation if player.right_hand_equipped \
			else AnimationController.Anim.IDLE
