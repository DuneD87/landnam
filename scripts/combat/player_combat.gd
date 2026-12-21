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

signal state_changed(new_state: State)

enum State {IDLE, ATTACK, DODGE, AIM, STAGGER, DEAD, GUARD}

const RIGHT_GRIP := CombatPose.RIGHT_GRIP
const LEFT_GRIP := CombatPose.LEFT_GRIP

## Segundos para cargar del todo un golpe pesado manteniendo el botón.
const CHARGE_TIME := 0.9
## Un golpe ligero hasta estos segundos después de rodar sale como golpe a la carrera.
const DASH_WINDOW := 0.3
## Golpe en marcha: el que sale moviéndose suena solo en el tronco y los brazos (canales
## "run_a"/"run_b") y se sigue andando, corriendo o esprintando, a este ritmo de la marcha. Así se
## alcanza lo que huye (un conejo va a 5 m/s; esprintando, a 6).
const RUN_ATTACK_PACE := 0.85
## Fundido (s) de las animaciones de golpe al entrar, y al salir de vuelta a la guardia: al
## encadenar, el siguiente golpe se funde sobre el anterior.
const ATTACK_FADE_IN := 0.15
const ATTACK_FADE_OUT := 0.3
## Tras acabar un golpe, segundos en que otro golpe todavía sigue el combo.
const COMBO_WINDOW := 0.4

const ROLL_COST := 18.0
const BACKSTEP_COST := 10.0
## Duración de la voltereta procedural (RollMotion) y de la de Mixamo (1,17 s a
## ROLL_ANIM_SPEED).
const ROLL_TIME := 0.68
const ROLL_ANIM_TIME := 0.86
const ROLL_DISTANCE := 4.4
## Ventana de invulnerabilidad de la voltereta, en segundos desde que empieza.
const ROLL_IFRAMES := Vector2(0.04, 0.46)
const ROLL_ANIM_IFRAMES := Vector2(0.06, 0.56)
const BACKSTEP_TIME := 0.42
const BACKSTEP_ANIM_TIME := 0.63
const BACKSTEP_DISTANCE := 2.1
const BACKSTEP_IFRAMES := Vector2(0.03, 0.24)
const BACKSTEP_ANIM_IFRAMES := Vector2(0.04, 0.30)
const SPRINT_DRAIN := 11.0
## Correr (sin andar ni esprintar) también cansa, despacio, y mientras se corre no se recupera.
const RUN_DRAIN := 2.0
const HOLD_DRAW_DRAIN := 6.0
## Guardia del jugador: un golpe que la supera le hace tambalearse.
const PLAYER_POISE := 24.0
const STAGGER_TIME := 0.55
const STAGGER_ANIM_TIME := 0.59
## Cuánto tiempo sirve una pulsación guardada (golpe o esquiva) mientras otra acción termina.
const INPUT_BUFFER := 0.45
## Clic izquierdo: soltado antes de esto es un golpe ligero; mantenido hasta aquí, el pesado.
const HOLD_TO_HEAVY := 0.18
## En guardia: velocidad (fracción de la de andar/correr) y lo que recupera el aguante.
const GUARD_SPEED := 0.5
const GUARD_REGEN := 0.35
## Andando a paso normal (Movement.is_brisk) recupera aguante a este ritmo, y no gasta.
const BRISK_REGEN := 0.75
## Un toque al botón de guardia la deja alzada al menos esto: el gesto de la parada entero.
const GUARD_MIN_TIME := 0.25
## Animaciones de guardia (canal de tronco y brazos) según con qué se para: alzarla (acaba en la
## pose de sostenerla), sostenerla y encajar un golpe (empieza y acaba en ella). Sin "raise", el
## fundido del canal la alza; sin "hit", el golpe solo sacude el tronco (HitReact).
const GUARD_ANIMS := {
	&"shield": {"raise": &"shield_block", "hold": &"shield_block_idle", "hit": &"shield_block_hit"},
	&"two_handed": {"hold": &"greatsword_block_idle", "hit": &"greatsword_block_hit"},
}
## Ritmo de alzar el escudo (a 1,4 queda arriba a los ~0,25 s: lo que dura la ventana de parada)
## y de encajar un golpe.
const GUARD_RAISE_SPEED := 1.4
const GUARD_HIT_SPEED := 1.3
## Tras una parada, segundos en los que el siguiente golpe es un contraataque, y cuánto más hace.
const RIPOSTE_WINDOW := 1.2
const PERFECT_DODGE_TIME := 0.12
const DODGE_COUNTER_WINDOW := 0.95
const DODGE_COUNTER_DAMAGE := 1.25
const BREAK_DAMAGE := 1.5
const FINISH_DAMAGE := 2.0
const FINISH_STEP := 0.85
const RIPOSTE_DAMAGE := 1.6
const RIPOSTE_POISE := 2.0
const HITSTOP_TIME := 0.075
## Momento del impacto dentro de la ventana del golpe (0..1) en que entra el golpe a un tronco o una
## roca (talar, picar).
const CHOP_IMPACT := 0.4
const DEATH_SCREEN_DELAY := 1.3
## El charco bajo el cuerpo: cuándo sale (s, ya asentado el muñeco), su tamaño (m) y lo que tarda
## en extenderse (s).
const DEATH_POOL_DELAY := 1.6
const DEATH_POOL_SIZE := Vector2(2.2, 2.8)
const DEATH_POOL_GROW := 14.0
const RESPAWN_DELAY := 5.0
## Devorado (Devouring): lo mata una fiera que come carne si le ha herido hace menos de esto (s; el
## que se desangra de sus heridas también) y sigue a menos de KILLER_RANGE (m). Acabado, el cartel
## de HAS MUERTO dura DEVOURED_RESPAWN_DELAY (s) hasta reaparecer.
const KILLER_MEMORY := 30.0
const KILLER_RANGE := 40.0
const DEVOURED_RESPAWN_DELAY := 3.5
## Desde cuándo (s tras morir) se puede saltar.
const SKIP_AFTER := 0.5

## Animaciones de Mixamo reorientadas al jugador (tools/combat/retarget_mixamo.gd). Tiempos en
## segundos de cada animación, medidos sobre ella.
const STYLE_LIBRARY := "res://models/player/mixamo/combat_styles.tres"
const COMBAT_LIBRARY := "res://models/player/mixamo/combat_anims.tres"
## Qué acciones usan la animación de Mixamo (true) y cuáles la procedural (false). Elegido a ojo
## en el juego: la voltereta y el arco (Pro Longbow Pack, con BowAnimRig) de Mixamo; el resto,
## las procedurales. Con el arco en false vuelve ArcheryPose.
const USE_MIXAMO := {
	&"roll": true,
	&"dodge_back": false,
	&"hit_react": false,
	&"death": false,
	&"bow": true,
	&"throw": false,
}
const ROLL_ANIM_SPEED := 1.35
## Fundido (s) de la corrección de primera persona que mete la hoja en la vista al golpear.
const FP_REACH_BLEND := 0.12
const BACKSTEP_ANIM_FROM := 0.2
const BACKSTEP_ANIM_SPEED := 1.5
const HIT_ANIM_SPEED := 1.3
const DEATH_ANIM_SPEED := 1.15
## Arco con animaciones (Pro Longbow Pack, ver BowAnimRig): velocidad de sacar la flecha de la
## aljaba y encajarla (bow_draw hasta BowAnimRig.NOCK_T), y del retroceso al soltar.
const BOW_NOCK_SPEED := 1.2
const BOW_RECOIL_SPEED := 1.2
## throw: brazo listo, brazo atrás del todo y suelta.
const THROW_READY := 0.4
const THROW_COCKED := 1.15
const THROW_RELEASE := 1.33
const THROW_SPEED := 1.3
## Huesos que mueve el canal de tronco y brazos (y sus descendientes).
const UPPER_ROOT := HumanRig.SPINE
## Arco procedural: tras soltar, cuánto se sostiene el gesto antes de ir a por otra flecha, y
## desde qué punto de la recarga se empieza al subir el arco sin flecha (la mano ya va subiendo).
const BOW_FOLLOW_THROUGH := 0.26
const BOW_RAISE_RELOAD_FROM := 0.25
## Giro del cuerpo al apuntar quieto con el arco (grados; el tronco pone el resto).
const BOW_STANCE_YAW := -50.0
const THROW_STANCE_YAW := -25.0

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
## La rama la coloca Cripple como muleta (o el arma va escondida al arrastrarse).
var _cripple_visual: bool = false
var _targeting := CombatTargeting.new()
var lock_target: Node3D:
	get: return _targeting.target
	set(value): _targeting.target = value

var state: State = State.IDLE
var _t: float = 0.0

# Golpe: el de MeleeMoveset en curso (o el último, mientras su animación acaba), de qué tipo
# es ("light", "heavy", "dash", "finish"), su puesto en el combo y en qué canal de ataque suena.
var _move: Dictionary = {}
var _move_kind: String = ""
var _finisher: NPCController
var _move_family: StringName = &""
var _combo: int = 0
var _attack_slot: String = "attack_a"
var _attack_t_prev: float = 0.0
## Ritmo del golpe (escala de tiempo de su animación) y segundos de animación ya sonados.
var _move_speed: float = 1.0
var _heavy: bool = false
## Talar o picar con una herramienta (trabajo, no combate).
var _working: bool = false
## Lo que hace el golpe de trabajo en curso al llegar al impacto (work_strike), en vez de cosechar.
var _work_impact := Callable()
## El golpe salió en marcha (RUN_ATTACK_PACE): suena en "run_a"/"run_b" y no para las piernas.
var _on_the_run: bool = false
## Peso del giro de cadera del golpe en marcha que se pasa al tronco (CombatPose.swing_twist).
var _run_twist: float = 0.0
var _charge: float = 0.0
var _charged: bool = false
var _whooshed: bool = false
var _attack_dir: Vector3 = Vector3.FORWARD
var _hitstop: float = 0.0
var _sweep: MeleeSweep
var _last_tip := Vector3.ZERO
## La animación del último golpe sigue hasta su final aunque ya se pueda actuar; moverse o
## hacer otra cosa la corta.
var _recovering: bool = false
var _combo_window: float = 0.0
var _since_dodge: float = 999.0
var _trail: WeaponTrail
var _buffered: StringName = &""
## Escudo o arma con la que se para (cuelga del HealthComponent); ver _guard_item().
var guard: Guard
## Se mantiene el botón de guardia.
var _guard_held: bool = false
## Clic izquierdo pulsado y aún sin decidir si es ligero o pesado (HOLD_TO_HEAVY).
var _press_pending: bool = false
var _press_t: float = 0.0
var _riposte_left: float = 0.0
var _riposte_target: Node3D
var _perfect_dodge := false
var _dodge_counter := false
## Empujón que deja un golpe encajado en guardia (m/s, se va apagando).
var _guard_push: Vector3 = Vector3.ZERO
var _shield_node: Node3D = null
var _shield_carry: WeaponCarry
var _shield_data: ItemData = null
## Antorcha en la mano izquierda (attach_offhand_torch).
var _offhand_torch: Node3D = null
var _buffer_age: float = 0.0

# Esquiva
var _dodge_dir: Vector3 = Vector3.FORWARD
var _dodge_roll: bool = true

# Apuntar
var _aim_held: bool = false
var _draw_held: bool = false
var _draw: float = 0.0
var _release_t: float = -1.0
var _fire_cooldown: float = 0.0
var _aim_point: Vector3 = Vector3.ZERO
var _aim_dir: Vector3 = Vector3.FORWARD
var _aim_weight: float = 0.0
var _ranged_visual: Node3D = null
var _arrow_visual: MeshInstance3D

# Tambaleo / muerte
var _knock: Vector3 = Vector3.ZERO
var _motion_h: Vector3 = Vector3.ZERO
var _death_time: float = 0.0
## Ya hay charco bajo el cuerpo de esta muerte.
var _death_pool: bool = false
## Dirección y fuerza del último golpe encajado (para cómo cae al morir).
var _last_hit_push: Vector3 = Vector3.ZERO
## La última criatura que le ha herido y cuándo (s), por si lo mata y se lo come (_devourer).
var _last_attacker: Node = null
var _last_attacker_time: float = -INF
var _respawning: bool = false
## Invalida las esperas de una reaparición al cargar otra partida o iniciar la siguiente.
var _respawn_version := 0
## Último lecho en el que se ha empezado a dormir. Se resuelve por identidad al reaparecer.
var respawn_bed_id := ""

var _skeleton: Skeleton3D
var _right_attachment: BoneAttachment3D
var _left_attachment: BoneAttachment3D
var _right_grip: Node3D
var _left_grip: Node3D
var _weapon_node: Node3D = null
var _foot_ik: SkeletonModifier3D
var _look_ik: SkeletonModifier3D
var _tree: AnimationTree
var _anims_ready: bool = false
## Estado de los canales de acción: "full" (cuerpo entero), "attack_a"/"attack_b" (golpes),
## "run_a"/"run_b" (golpes en marcha, tronco y brazos) y "upper" (tronco y brazos). "loop": la
## animación es un ciclo y suena hasta que se pare.
var _act := {
	"full": {"anim": &"", "time": 0.0, "speed": 1.0, "length": 0.0, "active": false, "hold_end": false,
		"loop": false},
	"attack_a": {"anim": &"", "time": 0.0, "speed": 1.0, "length": 0.0, "active": false, "hold_end": false,
		"loop": false},
	"attack_b": {"anim": &"", "time": 0.0, "speed": 1.0, "length": 0.0, "active": false, "hold_end": false,
		"loop": false},
	"run_a": {"anim": &"", "time": 0.0, "speed": 1.0, "length": 0.0, "active": false, "hold_end": false,
		"loop": false},
	"run_b": {"anim": &"", "time": 0.0, "speed": 1.0, "length": 0.0, "active": false, "hold_end": false,
		"loop": false},
	"upper": {"anim": &"", "time": 0.0, "speed": 1.0, "length": 0.0, "active": false, "hold_end": false,
		"loop": false, "weight": 0.0},
}
## Fundidos del canal de tronco y brazos (s): entrar y salir.
const UPPER_FADE_IN := 0.12
const UPPER_FADE_OUT := 0.25
## Arco: "" (sin arco en alto), "nock" (encajando), "ready" (encajada, tensa con el clic) o
## "recoil" (acaba de soltar).
var _bow_phase: StringName = &""
var _spear_released: bool = false
## Arco procedural (ArcheryPose): fases "" (bajado), "reload" (sacando y encajando flecha),
## "ready" (encajada, tensa con el clic), "release" (acaba de soltar) y "empty" (sin flechas).
var _bow_reload: float = -1.0
var _bow_release: float = -1.0
var _bow_hold: float = 0.0
## La flecha sigue encajada aunque baje el arco: al volver a subirlo no hay que sacar otra.
var _bow_nocked: bool = false
var _quiver: QuiverVisual = null
## Giro del cuerpo (grados) al apuntar con el arco quieto: de perfil al blanco.
var _stance_yaw: float = 0.0
## Posturas de los packs debajo de los canales de acción.
var stance := CombatStance.new()
## 0..1 llevar el arma al correr (CombatPose.carry), y a qué ritmo entra y sale (1/s).
var _carry: float = 0.0
const CARRY_BLEND_SPEED := 5.0

## Punto de reaparición cuando no queda un lecho válido: donde empezó la partida (canónico).
var _spawn_canonical: Variant = null
var _spawn_basis: Basis = Basis.IDENTITY


func setup(owner_player: PlayerController) -> void:
	player = owner_player
	_targeting.player = player
	name = "PlayerCombat"
	stamina = StaminaComponent.new()
	stamina.name = "Stamina"
	add_child(stamina)

	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.38
	capsule.height = 1.72
	hurtbox = Hurtbox.attach(player, player, capsule, Transform3D(Basis.IDENTITY, Vector3(0, 0.9, 0)))
	hurtbox.health = player.health_component
	hurtbox.evaded.connect(_on_perfect_dodge)
	player.health_component.max_health = 100.0
	player.health_component.hit_received.connect(_on_hit_received)
	guard = Guard.new()
	guard.body = player
	guard.stamina = stamina
	guard.blocked.connect(_on_guard_blocked)
	guard.parried.connect(_on_guard_parried)
	guard.broken.connect(_on_guard_broken)
	player.health_component.guard = guard
	player.health_component.died.connect(_on_died)

	_skeleton = player.player_model.get_node("Armature/Skeleton3D")
	_right_attachment = _skeleton.get_node("RigthHandAttachment")
	_foot_ik = _skeleton.get_node_or_null("FootIK")
	_look_ik = _skeleton.get_node_or_null("LookAtIK")
	# El arma va respecto a la palma, no a un dedo (los dedos se cierran sobre el mango): la
	# coloca CombatPose al posar (right_grip_xform).
	_right_grip = Node3D.new()
	_right_grip.name = "CombatGrip"
	_right_grip.top_level = true
	_right_attachment.add_child(_right_grip)
	_left_attachment = BoneAttachment3D.new()
	_left_attachment.name = "LeftHandAttachment"
	_left_attachment.bone_name = HumanRig.LEFT_HAND_MIDDLE2
	_skeleton.add_child(_left_attachment)
	_left_grip = Node3D.new()
	_left_grip.name = "CombatGrip"
	_left_grip.transform = LEFT_GRIP
	_left_attachment.add_child(_left_grip)

	pose = CombatPose.new()
	pose.name = "CombatPose"
	pose.frame_node = player.player_model
	pose.after_pose = _place_ranged_visuals
	_skeleton.add_child(pose)
	hit_react = HitReact.new()
	hit_react.name = "HitReact"
	hit_react.chain = [HumanRig.SPINE1, HumanRig.SPINE2, HumanRig.NECK, HumanRig.HEAD]
	hit_react.weights = [0.3, 0.3, 0.2, 0.2]
	hit_react.max_angle = 30.0
	_skeleton.add_child(hit_react)
	# El último modificador: mientras cae, manda sobre todo lo anterior.
	ragdoll = Ragdoll.new()
	ragdoll.name = "Ragdoll"
	ragdoll.frame_node = player.player_model
	ragdoll.world_mask = player.collision_mask
	ragdoll.exclude_body = player
	_skeleton.add_child(ragdoll)

	body_damage = BodyDamage.new()
	body_damage.name = "BodyDamage"
	add_child(body_damage)
	body_damage.setup(player.health_component, _skeleton, player)
	var body_mesh := _skeleton.get_node_or_null("Mesh_0") as MeshInstance3D
	if body_mesh != null:
		body_damage.dismemberment.capped.append(body_mesh)
	body_damage.dismemberment.frame_node = player.player_model
	body_damage.dismemberment.world_mask = player.collision_mask
	body_damage.dismemberment.exclude_body = player
	body_damage.limb_lost.connect(_on_limb_lost)
	status = StatusEffects.new()
	status.name = "StatusEffects"
	status.health = player.health_component
	add_child(status)
	status.applied.connect(_on_status_applied)
	devouring = Devouring.new()
	devouring.name = "Devouring"
	add_child(devouring)
	devouring.setup(self, _skeleton)

	_arrow_visual = MeshInstance3D.new()
	_arrow_visual.name = "NockedArrow"
	_arrow_visual.mesh = load("res://data/items/meshes/weapons/arrow.res")
	_arrow_visual.top_level = true
	_arrow_visual.visible = false
	_arrow_visual.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_arrow_visual)

	cripple = Cripple.new(self)
	_sweep = MeleeSweep.new()
	_sweep.exclude = [hurtbox.get_rid()]
	_trail = WeaponTrail.new()
	_trail.name = "WeaponTrail"
	add_child(_trail)
	_setup_animation()

	hud = CombatHUD.new()
	hud.name = "CombatHUD"
	add_child(hud)
	hud.setup(self)


## Monta los canales de acción sobre una copia del árbol de animación del jugador.
func _setup_animation() -> void:
	_tree = player.animation_controller.animation_tree
	if _tree == null or not (_tree.tree_root is AnimationNodeBlendTree):
		return
	var tree_root := (_tree.tree_root as AnimationNodeBlendTree).duplicate(true) as AnimationNodeBlendTree
	_setup_action_channels(tree_root)
	_tree.tree_root = tree_root
	# Las mezclas nuevas (la antorcha en la izquierda) las mueve el AnimationController.
	player.animation_controller.cache_blend_paths()


## Canales de acción encima de todo el árbol (solo la escalada va encima de ellos): "upper",
## filtrado al tronco y los brazos (arco, lanzamiento: las piernas siguen con la locomoción);
## "attack_a" y "attack_b", los golpes cuerpo a cuerpo, que se turnan para que el siguiente se
## funda sobre el anterior al encadenar; "run_a" y "run_b", lo mismo para los golpes en marcha,
## filtrados al tronco y los brazos; la antorcha de la izquierda; y "full" (voltereta, paso
## atrás, tambaleo, muerte), encima de los otros. Cada uno: animación → TimeSeek → TimeScale →
## mezcla, para poder reproducirla, acelerarla o arrastrarla a un instante concreto. "full" mezcla
## con un OneShot; "upper" con un Blend2 cuyo peso lleva _act_advance: un OneShot cuenta su propio
## tiempo desde que se dispara y se apaga al pasar la duración del clip aunque este vaya arrastrado
## (tensar y sostener el arco), y al cambiar de clip dentro de él se daría por acabado.
func _setup_action_channels(tree_root: AnimationNodeBlendTree) -> void:
	var animator: AnimationPlayer = player.animation_controller.animator
	if animator == null or not ResourceLoader.exists(COMBAT_LIBRARY):
		return
	if not animator.has_animation_library(&"combat"):
		animator.add_animation_library(&"combat", load(COMBAT_LIBRARY))
	if not animator.has_animation_library(&"styles"):
		animator.add_animation_library(&"styles", load(STYLE_LIBRARY))
	# Andar y correr en todas direcciones y agachado, dentro de la locomoción de debajo.
	Locomotion.build(tree_root, animator, _skeleton)
	var top := AnimGraph.input_of(tree_root, &"output", 0)
	if top == StringName():
		return
	tree_root.disconnect_node(&"output", 0)
	var below := Cripple.build(tree_root, top)
	for channel in ["upper", "attack_a", "attack_b", "run_a", "run_b", "full"]:
		if channel == "full":
			# La antorcha de la mano izquierda, encima de los golpes: se sigue sosteniendo en alto al
			# pegar con la derecha (PlayerController._hold_left_torch la suelta en las tareas).
			below = Locomotion.add_left_torch(tree_root, animator, _skeleton, below)
		var anim := AnimationNodeAnimation.new()
		anim.animation = &"combat/roll"
		var shot: AnimationNode
		if channel == "upper":
			shot = AnimationNodeBlend2.new()
		else:
			var oneshot := AnimationNodeOneShot.new()
			oneshot.fadein_time = 0.12 if channel == "full" else ATTACK_FADE_IN
			oneshot.fadeout_time = 0.25 if channel == "full" else ATTACK_FADE_OUT
			shot = oneshot
		if channel == "upper" or channel.begins_with("run"):
			AnimGraph.filter_branch(shot, _skeleton, UPPER_ROOT)
		var clip := AnimGraph.add_clip(tree_root, "act_%s" % channel, anim)
		tree_root.add_node(StringName("act_%s" % channel), shot)
		tree_root.connect_node(StringName("act_%s" % channel), 0, below)
		tree_root.connect_node(StringName("act_%s" % channel), 1, clip)
		below = StringName("act_%s" % channel)
	# La escalada, encima de todo: en la pared no se golpea ni se apunta.
	below = ClimbController.build(tree_root, below)
	tree_root.connect_node(&"output", 0, below)
	_anims_ready = true


## Ruta de [anim_name]: primero "styles" (packs), después "combat" y, por último,
## la librería por defecto del rig (como los golpes originales).
func _anim_path(anim_name: StringName) -> StringName:
	var combat := StringName("combat/" + String(anim_name))
	var style := StringName("styles/" + String(anim_name))
	var animator: AnimationPlayer = player.animation_controller.animator
	if animator != null and animator.has_animation(style):
		return style
	return combat if animator == null or animator.has_animation(combat) else anim_name


## Reproduce [anim_name] (ver _anim_path) en el canal, desde [from] y a [speed].
## [hold_end] la deja congelada en su último fotograma (muerte).
func _act_play(channel: String, anim_name: StringName, speed: float, from: float = 0.0,
		hold_end: bool = false) -> void:
	if not _anims_ready:
		return
	var ch: Dictionary = _act[channel]
	var tree_root := _tree.tree_root as AnimationNodeBlendTree
	var anim_path := _anim_path(anim_name)
	(tree_root.get_node(StringName("act_%s_anim" % channel)) as AnimationNodeAnimation).animation = anim_path
	ch.anim = anim_name
	ch.length = _clip_length(anim_name)
	ch.loop = _clip_loops(anim_name)
	ch.time = from
	ch.speed = speed
	ch.active = true
	ch.hold_end = hold_end
	_tree.set("parameters/act_%s_seek/seek_request" % channel, from)
	_tree.set("parameters/act_%s_speed/scale" % channel, speed)
	if channel != "upper":
		_tree.set("parameters/act_%s/request" % channel, AnimationNodeOneShot.ONE_SHOT_REQUEST_FIRE)


## Cambia la animación de un canal que ya suena sin volver a dispararlo (disparar hace un fundido
## desde lo de debajo): para encadenar clips que empiezan donde acaba el anterior. Si el canal no
## suena, la reproduce como _act_play.
func _act_switch(channel: String, anim_name: StringName, speed: float, from: float = 0.0) -> void:
	if not _anims_ready:
		return
	var ch: Dictionary = _act[channel]
	if not ch.active or (channel != "upper" and not bool(_tree.get("parameters/act_%s/active" % channel))):
		_act_play(channel, anim_name, speed, from)
		return
	var tree_root := _tree.tree_root as AnimationNodeBlendTree
	var anim_path := _anim_path(anim_name)
	(tree_root.get_node(StringName("act_%s_anim" % channel)) as AnimationNodeAnimation).animation = anim_path
	ch.anim = anim_name
	ch.length = _clip_length(anim_name)
	ch.loop = _clip_loops(anim_name)
	ch.time = from
	ch.speed = speed
	ch.hold_end = false
	_tree.set("parameters/act_%s_seek/seek_request" % channel, from)
	_tree.set("parameters/act_%s_speed/scale" % channel, speed)


## Deja el canal quieto en [time] (tensar el arco, cargar la lanza): se arrastra, no se reproduce.
func _act_scrub(channel: String, time: float) -> void:
	if not _anims_ready:
		return
	var ch: Dictionary = _act[channel]
	ch.time = clampf(time, 0.0, ch.length)
	ch.speed = 0.0
	_tree.set("parameters/act_%s_speed/scale" % channel, 0.0)
	_tree.set("parameters/act_%s_seek/seek_request" % channel, ch.time)


func _act_set_speed(channel: String, speed: float) -> void:
	if not _anims_ready:
		return
	_act[channel].speed = speed
	_tree.set("parameters/act_%s_speed/scale" % channel, speed)


func _act_stop(channel: String) -> void:
	if not _anims_ready or not _act[channel].active:
		return
	_act[channel].active = false
	_act[channel].hold_end = false
	_tree.set("parameters/act_%s_speed/scale" % channel, 1.0)
	if channel != "upper":
		_tree.set("parameters/act_%s/request" % channel, AnimationNodeOneShot.ONE_SHOT_REQUEST_FADE_OUT)


## Giro de la cadera (grados, marco del modelo) en [anim_name] a [time], leído de la pista.
func _anim_hips_yaw(anim_name: StringName, time: float) -> float:
	var animator: AnimationPlayer = player.animation_controller.animator
	var path := _anim_path(anim_name)
	if animator == null or not animator.has_animation(path):
		return NAN
	var anim := animator.get_animation(path)
	var track := anim.find_track(NodePath("Armature/Skeleton3D:mixamorig_Hips"), Animation.TYPE_ROTATION_3D)
	if track < 0:
		return NAN
	var local := Basis(anim.rotation_track_interpolate(track, clampf(time, 0.0, anim.length)))
	var to_model := player.player_model.global_basis.inverse() * _skeleton.global_basis
	var z := (to_model * local).orthonormalized().z
	return rad_to_deg(atan2(z.x, z.z))


func _act_time(channel: String) -> float:
	return _act[channel].time


## Lleva la cuenta del tiempo de cada canal (para sincronizar golpes, disparos e invulnerabilidad
## con la animación), congela al final los que lo piden y da la vuelta a los ciclos.
func _act_advance(delta: float) -> void:
	if _anims_ready:
		# El canal de tronco y brazos entra y sale fundiéndose (Blend2, ver _setup_action_channels).
		var up: Dictionary = _act["upper"]
		up.weight = move_toward(up.weight, 1.0 if up.active else 0.0,
			delta / (UPPER_FADE_IN if up.active else UPPER_FADE_OUT))
		_tree.set("parameters/act_upper/blend_amount", smoothstep(0.0, 1.0, up.weight))
	for channel in _act:
		var ch: Dictionary = _act[channel]
		if not ch.active:
			continue
		ch.time += delta * ch.speed
		if ch.loop and ch.speed > 0.0:
			ch.time = fmod(ch.time, maxf(ch.length, 0.001))
		elif ch.hold_end and ch.time >= ch.length - 0.03 and ch.speed > 0.0:
			_act_scrub(channel, ch.length - 0.03)
		elif not ch.hold_end and ch.speed > 0.0 and ch.time >= ch.length:
			ch.active = false


# ---------------------------------------------------------------------------------------------
# Armas


## El arma que sujeta: el item equipado en la mano derecha (sea del lado que sea).
func weapon() -> ItemData:
	if not player.right_hand_equipped:
		return null
	return player.equiped_weapon


## Cuelga la escena del arma de la mano que toca. Las armas de combate van en metros sobre el
## marco de agarre, incluidas el hacha y el pico de piedra: el puño los cierra perpendiculares
## al antebrazo. Las herramientas importadas se enderezan con ToolGrip; la antorcha cuelga del hueso.
func attach_weapon(node: Node3D, data: ItemData) -> void:
	detach_weapon()
	_weapon_node = node
	if data.is_left_handed():
		_left_grip.add_child(node)
		_ranged_visual = node
		if data.weapon_type == ItemData.WeaponType.BOW:
			_quiver = QuiverVisual.new()
			_quiver.name = "Quiver"
			_quiver.top_level = true
			add_child(_quiver)
	elif data.scene_path.begins_with("res://scenes/items/weapons/combat/") \
			or node.get_meta(&"grip_aligned", false):
		_right_grip.add_child(node)
		pose.grip_right = true
	elif data.tool_type == ItemData.ToolType.AXE or data.tool_type == ItemData.ToolType.PICKAXE:
		node.transform = ToolGrip.align(node)
		_right_grip.add_child(node)
		pose.grip_right = true
	else:
		_right_attachment.add_child(node)
	if state == State.AIM and _release_t < 0.0:
		_end_aim(true)
	if state == State.GUARD and _guard_item() == null:
		_set_state(State.IDLE)
	_update_shield_visibility()


## Suelta el arma de la mano y la devuelve (el que llama la libera).
func detach_weapon() -> Node3D:
	_press_pending = false
	_buffered = &""
	_guard_held = false
	if state == State.AIM:
		_end_aim()
	if state == State.GUARD:
		_set_state(State.IDLE)
	if player.fishing != null:
		player.fishing.cancel()
	var node := _weapon_node
	_weapon_node = null
	_ranged_visual = null
	pose.grip_right = false
	_arrow_visual.visible = false
	_bow_nocked = false
	if _quiver != null:
		_quiver.queue_free()
		_quiver = null
	if node != null and is_instance_valid(node) and node.get_parent() != null:
		node.get_parent().remove_child(node)
	if state == State.ATTACK:
		_end_attack()
	_update_shield_visibility()
	return node


func weapon_node() -> Node3D:
	return _weapon_node


func _ammo_item() -> ItemData:
	var data := weapon()
	if data == null or data.ammo_id == &"":
		return null
	return ItemCatalog.get_item(data.ammo_id)


func ammo_count() -> int:
	var data := weapon()
	if data == null:
		return 0
	if data.throwable and data.ammo_id == &"":
		return 1 + player.inventory.get_item_count(data)
	var ammo := _ammo_item()
	return player.inventory.get_item_count(ammo) if ammo != null else 0


# ---------------------------------------------------------------------------------------------
# Entrada


## Devuelve true si el evento es del combate (y ya no debe hacer otra cosa).
func handle_input(event: InputEvent) -> bool:
	if state == State.DEAD or _respawning:
		return event is InputEventMouseButton or event.is_action("dodge") or event.is_action("lock_on")
	if player.inventory_ui.visible or player.building_system.build_mode:
		return false
	if player.climb != null and player.climb.is_active():
		return false
	if event.is_action_pressed("lock_on"):
		if lock_target != null:
			release_lock()
		else:
			lock_on()
		return true
	if event.is_action_pressed("dodge"):
		_request(&"dodge")
		return true
	# Clic derecho: guardia, si hay con qué (escudo con un arma de una mano, o arma a dos manos).
	if event.is_action("attack_2") and _guard_item() != null:
		if event.is_action_pressed("attack_2"):
			_guard_held = true
			_request(&"guard")
		elif event.is_action_released("attack_2"):
			_guard_held = false
		return true
	var data := weapon()
	if data == null:
		return false
	if data.is_ranged():
		return _ranged_input(event, data)
	if not data.is_melee():
		return false
	var is_tool := data.category == ItemData.Category.TOOL
	if event.is_action_pressed("attack_1"):
		# El hacha, el pico y la azada talan, pican y allanan con su golpe de verdad (_harvest).
		if is_tool and not _enemy_near() and not TreeFelling.fells(data) and not RockMining.mines(data) \
				and not TerrainLeveling.levels(data):
			return false
		# Toque: golpe ligero al soltar; mantener: el pesado, que se carga (_update_press).
		_press_pending = true
		_press_t = 0.0
		return true
	if event.is_action_released("attack_1"):
		if _press_pending:
			_press_pending = false
			_request(&"light")
			return true
		return state == State.ATTACK and _heavy
	return false


func _ranged_input(event: InputEvent, data: ItemData) -> bool:
	if event.is_action_pressed("attack_2"):
		_aim_held = true
		_enter_aim()
		return true
	if event.is_action_released("attack_2"):
		_aim_held = false
		return true
	if event.is_action_pressed("attack_1"):
		# La lanza sin apuntar pica cuerpo a cuerpo; apuntando, se carga el lanzamiento.
		if data.throwable and not _aim_held:
			_request(&"light")
			return true
		_draw_held = true
		_enter_aim()
		return true
	if event.is_action_released("attack_1"):
		_draw_held = false
		return true
	return false


## Hay algo a lo que pegar delante: con otra herramienta en la mano (una antorcha), el clic sigue
## siendo suyo salvo que haya un enemigo encima.
func _enemy_near() -> bool:
	if lock_target != null:
		return true
	var forward := _camera_forward_h()
	for node in get_tree().get_nodes_in_group("npc"):
		var npc := node as NPCController
		if npc == null or not npc.active or npc.is_dead:
			continue
		var to := npc.global_position - player.global_position
		if to.length() < 3.6 and to.normalized().dot(forward) > 0.2:
			return true
	return false


func _request(action: StringName) -> void:
	_buffered = action
	_buffer_age = 0.0
	_try_buffered()


## Ejecuta la acción guardada si el estado actual la admite ya.
func _try_buffered() -> void:
	if _buffered == &"":
		return
	match _buffered:
		&"dodge":
			if _can_dodge_now():
				_buffered = &""
				_start_dodge()
		&"light", &"heavy":
			if _can_attack_now():
				var heavy := _buffered == &"heavy"
				_buffered = &""
				_start_attack(heavy)
		&"guard":
			if _can_guard_now():
				_buffered = &""
				_start_guard()


## Un golpe no se corta ni con otro golpe ni con una esquiva: lo pulsado espera a que acabe
## (_finish_attack) y sale entonces.
func _can_dodge_now() -> bool:
	if cripple.active() or status.blocks(&"dodge"):
		return false
	if player.movement.is_swimming or player.movement.is_falling or player.movement.is_jumping:
		return false
	match state:
		State.IDLE, State.AIM:
			return true
		State.DODGE:
			return _t >= _dodge_time() * 0.82
	return false


func _can_attack_now() -> bool:
	if cripple.active() or status.blocks(&"attack"):
		return false
	if player.movement.is_swimming or player.movement.is_falling or weapon() == null:
		return false
	match state:
		State.IDLE:
			return true
		State.GUARD:
			return _riposte_left > 0.0 and not _dodge_counter
		State.DODGE:
			return _t >= _dodge_time() * 0.9
	return false


# ---------------------------------------------------------------------------------------------
# Bucle


## Avanza el combate un tick. La llama player_controller dentro de su movimiento normal, después
## de leer el input de movimiento y antes de fijar la velocidad.
func physics_update(delta: float, input_dir: Vector3) -> void:
	_record_spawn()
	# Lo pulsado durante un golpe no caduca: sale en cuanto el golpe acaba.
	# Un contraataque pedido al oír la esquiva espera hasta que los pies vuelven al suelo.
	if state != State.ATTACK and not (state == State.DODGE and _perfect_dodge and _buffered in [&"light", &"heavy"]):
		_buffer_age += delta
	if _buffer_age > INPUT_BUFFER:
		_buffered = &""
	_since_dodge += delta
	_combo_window = maxf(0.0, _combo_window - delta)
	_fire_cooldown = maxf(0.0, _fire_cooldown - delta)
	if _riposte_left > 0.0:
		_riposte_left -= delta
		if _riposte_left <= 0.0 or not is_instance_valid(_riposte_target):
			_clear_counter()
	_motion_h = Vector3.ZERO
	_update_press(delta)
	guard.update(delta)
	_act_advance(delta)
	match state:
		State.IDLE:
			_try_buffered()
			var data := weapon()
			if (_aim_held or _draw_held) and data != null and data.is_ranged() and not cripple.active():
				_enter_aim()
		State.ATTACK:
			_update_attack(delta)
		State.DODGE:
			_update_dodge(delta, input_dir)
		State.AIM:
			_update_aim(delta)
		State.STAGGER:
			_update_stagger(delta)
		State.DEAD:
			_update_dead(delta)
		State.GUARD:
			_update_guard(delta)
	if state != State.DEAD:
		_try_buffered()
	_targeting.update(delta)
	_update_limits(delta, input_dir)
	cripple.update(delta, input_dir)
	_update_aim_blend(delta)
	_update_guard_blend()
	stance.update(self, delta)
	_update_carry(delta)
	_update_recovery(input_dir)


## Velocidad final del cuerpo: en golpe, esquiva, tambaleo y muerte el combate manda en el plano
## del suelo (salvo en el golpe en marcha, que sigue la marcha); la componente vertical (gravedad,
## salto) sigue siendo la del movimiento.
func apply_motion(velocity: Vector3) -> Vector3:
	if state == State.IDLE or state == State.AIM:
		return velocity
	if state == State.GUARD:
		return velocity + _guard_push
	var up := -player.gravity_direction.normalized()
	if state == State.ATTACK and _on_the_run:
		# En marcha se sigue a donde se va, algo más despacio.
		var flat := velocity - up * velocity.dot(up)
		return up * velocity.dot(up) + flat * RUN_ATTACK_PACE + _motion_h
	return up * velocity.dot(up) + _motion_h


## Orienta el cuerpo si el combate lo decide. Devuelve false para dejar el giro por defecto.
func update_facing(delta: float, input_dir: Vector3) -> bool:
	match state:
		State.DODGE, State.STAGGER, State.DEAD:
			return true
		State.ATTACK:
			# Se puede reorientar mientras prepara; desde el tajo, el golpe va a donde iba.
			if _act_time(_attack_slot) < float(_move.get("track", 0.5)):
				if is_instance_valid(_finisher):
					_attack_dir = _flat(_finisher.global_position - player.global_position)
				elif lock_target != null:
					_attack_dir = _flat(_targeting.point_for(lock_target) - player.global_position)
				elif _on_the_run and player.movement.direction.length() > 0.3 \
						and not player.camera_controller.first_person:
					# En marcha se tuerce con la carrera, tras lo que se persigue.
					_attack_dir = _flat(player.movement.direction)
				_face(_attack_dir, delta, 9.0)
			return true
		State.AIM:
			_face(_camera_forward_h(), delta, 14.0)
			return true
		State.GUARD:
			# En guardia se mira al peligro: al fijado o hacia donde mira la cámara.
			var to := _flat(_targeting.point_for(lock_target) - player.global_position) if lock_target != null else _camera_forward_h()
			_face(to, delta, 12.0)
			return true
	if lock_target != null:
		# En primera persona, siempre al fijado (Locomotion pone el paso de lado o atrás): de cara a
		# donde se mueve, la vista iría por encima del hombro.
		var moving := input_dir.length() > 0.2 and not player.camera_controller.first_person
		_face(_flat(input_dir) if moving else _flat(_targeting.point_for(lock_target) - player.global_position),
			delta, 10.0)
		return true
	return false


func _face(dir: Vector3, delta: float, speed: float) -> void:
	var flat := _flat(dir)
	if flat.length_squared() < 1e-4:
		return
	player.rotate_toward_direction(flat, delta, speed)


func _flat(v: Vector3) -> Vector3:
	var up := -player.gravity_direction.normalized()
	var h := v - up * v.dot(up)
	return h.normalized() if h.length_squared() > 1e-8 else Vector3.ZERO


func _camera_forward_h() -> Vector3:
	return _flat(-player.camera.global_basis.z)


func _body_forward() -> Vector3:
	return _flat(player.global_basis.z)


func _set_state(new_state: State) -> void:
	if new_state == state:
		return
	if state == State.GUARD:
		guard.lower()
		_act_stop("upper")
	# Primera persona: la voltereta deja el cuerpo hacia donde rodó (atrás, de lado). Acabada, se
	# pone de cara a la vista mientras la cámara aún no lo enseña (CameraController._follow_roll).
	if state == State.DODGE and _dodge_roll and new_state != State.STAGGER and new_state != State.DEAD \
			and player.camera_controller.first_person:
		var view := _flat(-player.camera.global_basis.z)
		if view != Vector3.ZERO:
			player.rotate_toward_direction(view, 1.0, 1.0)
	state = new_state
	_t = 0.0
	# Un tambaleo o paso atrás cortado (muerte, otra acción) no sigue posando.
	if new_state != State.STAGGER and new_state != State.DODGE:
		pose.motion_x = -1.0
	state_changed.emit(new_state)


func is_busy() -> bool:
	return state != State.IDLE


## Va un golpe pesado (cargándose o ya descargando): con la azada, allana a la altura de los pies.
func is_heavy_swing() -> bool:
	return state == State.ATTACK and _heavy


## Un golpe de trabajo con lo que se lleva en la mano (el martillo en una obra: SiteBuilder), parado
## y en el sitio como talar o picar. En el impacto llama a [on_impact], que devuelve si ha mordido
## (entonces, hitstop y temblor). false si ahora no se puede golpear (ocupado, sin aguante).
func work_strike(on_impact: Callable) -> bool:
	if not _can_attack_now():
		return false
	_start_attack(false, on_impact)
	return state == State.ATTACK and _work_impact == on_impact


## Una tarea con las manos (despellejar: Butchering): [anim_name] en el canal de tronco y brazos,
## sobre la locomoción (agachado), en bucle si el clip lo es.
func play_task(anim_name: StringName, speed: float = 1.0) -> void:
	_act_play("upper", anim_name, speed)


## Quita la tarea [anim_name] si es lo que suena: no corta la guardia o el arco que la hayan
## interrumpido.
func stop_task(anim_name: StringName) -> void:
	if _act["upper"].active and _act["upper"].anim == anim_name:
		_act_stop("upper")


## Por dónde va la tarea [anim_name] en su clip (s), o -1 si no suena.
func task_time(anim_name: StringName) -> float:
	var up: Dictionary = _act["upper"]
	return up.time if up.active and up.anim == anim_name else -1.0


## Suena algo en el canal de tronco y brazos (una tarea, apuntar, lanzar): los brazos son suyos.
func upper_busy() -> bool:
	return _act["upper"].active


## Al agarrarse a una pared: sin objetivo fijado ni nada pulsado pendiente, y el arma fuera de la
## postura de carrera. Mientras trepa no pasa por physics_update (ClimbController).
func on_climb_start() -> void:
	release_lock()
	_buffered = &""
	_guard_held = false
	_press_pending = false
	if state == State.GUARD:
		_set_state(State.IDLE)
	_carry = 0.0
	pose.carry = 0.0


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
			if _move.is_empty():
				return &"active"
			var hit: Vector2 = _move.hit
			var t := _act_time(_attack_slot)
			if t < hit.x:
				return &"windup"
			return &"active" if t <= hit.y else &"recovering"
	return &"recovering" if _recovering else &""


# ---------------------------------------------------------------------------------------------
# Guardia


## Con qué se para ahora: el arma si es a dos manos y para golpes; si no, el escudo, si lo hay y
## la derecha lleva un arma de una mano cuerpo a cuerpo, una herramienta o nada. null = sin guardia
## (arco, tirachinas, o una lanza sin escudo: el clic derecho apunta).
func _guard_item() -> ItemData:
	var data := weapon()
	if data != null and data.two_handed:
		return data if data.guard_reduction > 0.0 else null
	if _shield_data == null or (data != null and data.is_left_handed()) or not _shield_arm() \
			or (player.loadout != null and not player.loadout.hands_ready):
		return null
	return _shield_data


## El escudo va en el brazo izquierdo: sin él, ni se lleva ni para nada.
func _shield_arm() -> bool:
	return body_damage == null or not body_damage.is_severed(&"left_arm")


func _can_guard_now() -> bool:
	if cripple.active() or status.blocks(&"attack") or _guard_item() == null:
		return false
	if player.movement.is_swimming or player.movement.is_falling or player.movement.is_jumping:
		return false
	match state:
		State.IDLE:
			return true
		State.DODGE:
			return _t >= _dodge_time() * 0.82
	return false


func _start_guard() -> void:
	guard.item = _guard_item()
	pose.guard_style = &"two_handed" if guard.item.two_handed else &"shield"
	_set_state(State.GUARD)
	guard.raise()
	var anims: Dictionary = GUARD_ANIMS[pose.guard_style]
	if anims.has("raise"):
		_act_play("upper", anims.raise, GUARD_RAISE_SPEED)
	else:
		_act_play("upper", anims.hold, 1.0)


func _update_guard(delta: float) -> void:
	_t += delta
	_guard_push = _guard_push.move_toward(Vector3.ZERO, _guard_push.length() * 6.0 * delta + 0.5 * delta)
	if guard.item != _guard_item():
		_set_state(State.IDLE)
		return
	# Soltar el botón la baja, pero un toque dura al menos el gesto de la parada.
	if not _guard_held and _t >= maxf(GUARD_MIN_TIME, guard.item.parry_window):
		_set_state(State.IDLE)
		return
	# Alzarla y encajar un golpe acaban en la pose de sostenerla (un ciclo): de ahí, a sostenerla.
	if not _act["upper"].active:
		_act_switch("upper", GUARD_ANIMS[pose.guard_style].hold, 1.0)


## La pose de guardia (CombatPose.guard, que la lleva al frente) entra y sale con su animación.
func _update_guard_blend() -> void:
	var up: Dictionary = _act["upper"]
	pose.guard = smoothstep(0.0, 1.0, up.weight) if _is_guard_anim(up.anim) else 0.0


func _is_guard_anim(anim_name: StringName) -> bool:
	for anims: Dictionary in GUARD_ANIMS.values():
		if anim_name in anims.values():
			return true
	return false


## El barrido detecta el cuerpo. Para el choque se usa la cara exterior del escudo
## o el punto del filo más próximo, sin alterar dónde acertó el ataque.
func _guard_contact(info: DamageInfo, perfect: bool) -> Vector3:
	var gear := _weapon_node if guard.item.two_handed else _shield_node
	if not is_instance_valid(gear) or not gear.is_visible_in_tree():
		return info.point
	var point := info.point
	if guard.item.two_handed:
		var frame := _right_grip.global_transform
		var start := frame * (Vector3.UP * guard.item.blade_start)
		var end := frame * (Vector3.UP * guard.item.reach)
		point = Geometry3D.get_closest_point_to_segment(info.point, start, end)
	else:
		point = gear.global_position + gear.global_basis.z * 0.07
	# Durante la subida el arma aún puede estar a la espalda.
	point = info.point + (point - info.point).limit_length(0.52)
	var power := 1.0 if perfect else 0.42
	if player.camera_controller.first_person:
		power *= 0.3
	hit_react.flash(point, CombatFx.HIT_GOLD if perfect else CombatFx.HIT_STEEL, gear, power)
	return point


func _on_guard_blocked(info: DamageInfo, _cost: float) -> void:
	var point := _guard_contact(info, false)
	CombatFx.play(guard.item.guard_sound, point, {"pitch": randf_range(0.94, 1.06)})
	var anims: Dictionary = GUARD_ANIMS[pose.guard_style]
	if anims.has("hit") and _act["upper"].active and _act["upper"].anim == anims.hold:
		_act_switch("upper", anims.hit, GUARD_HIT_SPEED)
	if guard.item.guard_sound != &"block_wood":
		CombatFx.sparks(player, point, -info.direction, 0.6)
	_guard_push = _flat(info.direction) * info.knockback * 4.0
	player.camera_controller.add_shake(clampf(0.06 + info.knockback * 0.08, 0.06, 0.25))
	hit_react.flinch(info.direction, -player.gravity_direction.normalized(), 0.35)
	hud.flash_stamina()


## La parada desvía el arma de inmediato. El golpe de respuesta puede cortar el gesto.
func _on_guard_parried(info: DamageInfo) -> void:
	var point := _guard_contact(info, true)
	CombatFx.parry(player, point, -info.direction)
	player.camera_controller.impact(-info.direction, 1.9)
	if state == State.GUARD:
		_act_switch("upper", GUARD_ANIMS[pose.guard_style].hit, GUARD_HIT_SPEED * 1.25)
		hit_react.flinch(info.direction, -player.gravity_direction.normalized(),
			0.2 if player.camera_controller.first_person else 0.48)
		hit_react.hold_impact(0.06)
	_riposte_target = info.source
	_dodge_counter = false
	_riposte_left = RIPOSTE_WINDOW
	hud.note_enemy_hit(info.source, 0.0)
	Progression.reward(player, &"parry")


func _on_perfect_dodge(info: DamageInfo) -> void:
	if state != State.DODGE or _perfect_dodge or info.ranged or info.amount <= 0.0:
		return
	var npc := info.source as NPCController
	if npc == null:
		return
	_perfect_dodge = true
	_dodge_counter = true
	_riposte_target = npc
	_riposte_left = DODGE_COUNTER_WINDOW + maxf(0.0, _dodge_time() - _t)
	var enemy := npc.ai_controller.combat_state()
	if enemy != null:
		enemy.runner.slow_action(0.24, 0.24)
	CombatFx.play(&"swing_heavy", info.point, {"pitch": 0.68})
	player.camera_controller.impact(_dodge_dir, 1.15)
	hud.note_enemy_hit(npc, 0.0)


func _clear_counter() -> void:
	_riposte_left = 0.0
	_riposte_target = null
	_dodge_counter = false


## La señal y el daño consultan el mismo objetivo. Un barrido no bonifica a toda la manada.
func counter_fraction(target: Node3D) -> float:
	if _riposte_left <= 0.0 or not is_instance_valid(_riposte_target) or target != _riposte_target:
		return 0.0
	return minf(1.0, _riposte_left / (DODGE_COUNTER_WINDOW if _dodge_counter else RIPOSTE_WINDOW))


## Sin aguante para pararlo: la guardia cede y tambalea (lo que pasa del golpe llega después).
func _on_guard_broken(info: DamageInfo) -> void:
	CombatFx.play(&"guard_break", info.point)
	if guard.item.guard_sound != &"block_wood":
		CombatFx.sparks(player, info.point, -info.direction, 0.8)
	_start_stagger(info)


## Escudo en la mano secundaria (ranura OFFHAND): antebrazo izquierdo o transporte en la espalda.
func attach_shield(node: Node3D, data: ItemData) -> void:
	detach_shield()
	_shield_node = node
	_shield_data = data
	node.top_level = true
	add_child(node)
	_shield_carry = WeaponCarry.create(pose.skeleton(), data)
	refit_shield_carry()
	_update_shield_visibility()


func detach_shield() -> Node3D:
	var node := _shield_node
	_shield_node = null
	_shield_data = null
	if pose != null:
		pose.shield_on = false
	if state == State.GUARD and _guard_item() == null:
		_set_state(State.IDLE)
	if node != null and is_instance_valid(node) and node.get_parent() != null:
		node.get_parent().remove_child(node)
	if _shield_carry != null:
		_shield_carry.queue_free()
		_shield_carry = null
	return node


func refit_shield_carry() -> void:
	if _shield_carry != null:
		_shield_carry.fit_to_body(player.appearance_rig)


## Antorcha en la mano izquierda (ranura OFFHAND), con un arma o el martillo en la derecha. Cuelga
## del hueso como en la derecha, con su colocación reflejada: el rig refleja el eje X de los huesos
## del lado izquierdo (como LEFT_GRIP). Se ve cuando se vería el escudo.
func attach_offhand_torch(node: Node3D) -> void:
	detach_offhand_torch()
	_offhand_torch = node
	node.transform = Transform3D.FLIP_X * node.transform * Transform3D.FLIP_X
	_left_attachment.add_child(node)
	_update_shield_visibility()


func detach_offhand_torch() -> Node3D:
	var node := _offhand_torch
	_offhand_torch = null
	if node != null and is_instance_valid(node) and node.get_parent() != null:
		# Un arranque diferido del loop no debe sonar después de sacar la antorcha del árbol.
		for audio in node.find_children("*", "", true, false):
			if audio is EntityAudio:
				audio.set_loop_active(false)
		node.get_parent().remove_child(node)
	return node


## Lleva la antorcha en la izquierda y a la vista (el brazo la sostiene en alto).
func holds_offhand_torch() -> bool:
	return _offhand_torch != null and is_instance_valid(_offhand_torch) and _offhand_torch.visible


## Con la izquierda libre, escudo al brazo y antorcha visible. Con ambas manos ocupadas o
## guardadas, el escudo va a su anclaje de espalda y no interviene en la guardia. De muerto se
## oculta: el muñeco de trapo no sigue la pose del antebrazo.
func _update_shield_visibility() -> void:
	if pose == null:
		return
	var data := weapon()
	var free_hand := data == null or not (data.is_left_handed() or data.two_handed)
	var shown := free_hand and _shield_arm() and (cripple == null or not cripple.active())
	if _offhand_torch != null and is_instance_valid(_offhand_torch) and _offhand_torch.visible != shown:
		_offhand_torch.visible = shown
		# Escondida, su fuego tampoco suena.
		for node in _offhand_torch.find_children("*", "", true, false):
			if node is EntityAudio:
				node.set_loop_active(shown)
	if _shield_node == null or not is_instance_valid(_shield_node):
		return
	var in_hand := shown and (player.loadout == null or player.loadout.hands_ready)
	if in_hand:
		if _shield_node.get_parent() != self:
			_shield_node.get_parent().remove_child(_shield_node)
			add_child(_shield_node)
		_shield_node.top_level = true
	elif _shield_carry != null and _shield_node.get_parent() != _shield_carry:
		_shield_carry.carry(_shield_node)
	_shield_node.visible = state != State.DEAD and (in_hand or _shield_carry != null)
	pose.shield_on = in_hand and state != State.DEAD


# ---------------------------------------------------------------------------------------------
# Golpes


## Clic izquierdo mantenido: al pasar HOLD_TO_HEAVY sin soltar sale el pesado (que se sigue
## cargando mientras se mantenga); si se suelta antes, el ligero.
func _update_press(delta: float) -> void:
	if not _press_pending:
		return
	if not Input.is_action_pressed("attack_1"):
		_press_pending = false
		_request(&"light")
		return
	_press_t += delta
	if _press_t >= HOLD_TO_HEAVY:
		_press_pending = false
		_request(&"heavy")


## Una apertura permite rematar antes, pero la hoja aún tiene que poder
## matar de un golpe al torso tras descontar la armadura.
func can_finish(npc: NPCController, data: ItemData) -> bool:
	if not is_instance_valid(npc) or not npc.active or npc.is_dead or data == null \
			or data.category != ItemData.Category.WEAPON or data.is_left_handed():
		return false
	var hp := npc.health_component
	if hp == null or hp.is_dead or hp.invincible or hp.get_health_ratio() > 0.6:
		return false
	var to := npc.global_position - player.global_position
	if to.length() > data.reach + FINISH_STEP or (lock_target != null and lock_target != npc) \
			or _flat(to).dot(_choose_attack_dir()) < 0.75:
		return false
	var enemy := npc.ai_controller.combat_state()
	if enemy == null or npc.ai_controller.target != player:
		return false
	var parried := not _dodge_counter and counter_fraction(npc) > 0.0
	if hp.get_health_ratio() > 0.25 and not enemy.exposed and not parried:
		return false
	var probe := DamageInfo.create(data.damage * _strength() * FINISH_DAMAGE, player, npc.get_lock_point(), to)
	probe.kind = data.damage_kind
	var armor := Armor.against(hp.armor_for(probe), probe.kind)
	return hp.health <= Armor.mitigate(probe.amount, armor, data.armor_penetration)


func _clear_strike(npc: NPCController) -> bool:
	var start := player.global_position + player.up_direction * 1.05
	return Raycast.cast(player, start, npc.get_lock_point(), PhysicsLayers.WORLD, [player.get_rid()]).is_empty()


func _finish_target(data: ItemData) -> NPCController:
	var best: NPCController
	var distance := INF
	if lock_target != null:
		var marked := lock_target as NPCController
		return marked if can_finish(marked, data) and _clear_strike(marked) else null
	for npc in CreatureGrid.near(player.global_position, data.reach + FINISH_STEP):
		if not can_finish(npc, data):
			continue
		var d := player.global_position.distance_squared_to(npc.global_position)
		if d < distance and _clear_strike(npc):
			best = npc
			distance = d
	return best


func _start_attack(heavy: bool, work := Callable()) -> void:
	var data := weapon()
	if data == null:
		return
	var family := MeleeMoveset.family_for(data, _guard_item() == _shield_data and _shield_data != null)
	var kind := "heavy" if heavy else "light"
	var after_dodge := state == State.DODGE or _since_dodge < DASH_WINDOW
	# En marcha (andando, corriendo o esprintando) no se para: el golpe va en el tronco y los
	# brazos y las piernas siguen, también con el hacha o el pico (tala o pica igual si hay algo
	# delante). Saliendo de una voltereta, el golpe a la carrera de cuerpo entero. Un golpe de trabajo
	# (work_strike) siempre para.
	var on_the_run := not after_dodge and _anims_ready and player.movement.direction.length() > 0.3 \
		and not work.is_valid()
	# Talar y picar parado es trabajo, no combate: el golpe se da en el sitio, sin paso adelante ni
	# a la carrera. Con un enemigo encima, la herramienta pega como un arma.
	var working := work.is_valid() or data.category == ItemData.Category.TOOL and (TreeFelling.fells(data)
		or RockMining.mines(data) or TerrainLeveling.levels(data)) and not _enemy_near() and not on_the_run
	if not heavy and not working and (after_dodge or (player.movement.is_sprinting and not on_the_run)):
		kind = "dash"
	var victim := _finish_target(data) if kind == "light" and not working and not on_the_run else null
	if victim != null:
		kind = "finish"
	# Encadena el combo si la animación del anterior aún suena o acaba de terminar.
	var chained := (_recovering or _combo_window > 0.0) and _move_family == family and not _move.is_empty()
	var index := _combo + 1 if chained and kind == _move_kind else 0
	var mv := MeleeMoveset.finisher(family) if victim != null else MeleeMoveset.move(family, kind, index)
	# Sin paso adelante: trabajando, el golpe se da en el sitio; en marcha, ya avanza la carrera.
	if working or on_the_run:
		mv = mv.duplicate()
		mv.erase("lunge")
	var cost := data.stamina_cost * float(mv.get("stamina", 1.0)) * (1.6 if heavy else 1.0)
	if not stamina.spend(cost):
		hud.flash_stamina()
		return
	if state == State.AIM:
		_end_aim()
	_move = mv
	_finisher = victim
	_move_kind = kind
	_move_family = family
	_combo = index
	_heavy = heavy
	_working = working
	_work_impact = work
	_on_the_run = on_the_run
	_charge = 0.0
	_charged = false
	_move_speed = maxf(data.attack_speed, 0.3) * float(mv.get("speed", 1.0))
	_attack_dir = _choose_attack_dir()
	if victim != null:
		_attack_dir = _flat(victim.global_position - player.global_position)
		var contact := (float(mv.hit.y) - float(mv.from)) / _move_speed
		victim.ai_controller.combat_state().brace_finisher(contact)
	_sweep.radius = maxf(data.blade_radius, 0.04)
	_sweep.reset()
	_last_tip = _right_grip.global_transform * Vector3(0, data.reach, 0)
	_hitstop = 0.0
	_whooshed = false
	_recovering = false
	_combo_window = 0.0
	# Cada golpe en el canal que no suena: se funde sobre el anterior.
	var previous := _attack_slot
	if on_the_run:
		_attack_slot = "run_b" if _attack_slot == "run_a" else "run_a"
	else:
		_attack_slot = "attack_b" if _attack_slot == "attack_a" else "attack_a"
	_act_stop(previous)
	_attack_t_prev = float(mv.get("from", 0.0))
	_act_play(_attack_slot, mv.anim, _move_speed, _attack_t_prev)
	_set_state(State.ATTACK)


## Hacia dónde sale el golpe: al objetivo fijado; si no, hacia donde se mueve; si no, hacia
## donde mira la cámara. En primera persona, a donde se mira: el cuerpo se encara a su frente
## (FirstPersonSquare), y uno girado de lado metería el hombro en la vista.
func _choose_attack_dir() -> Vector3:
	if lock_target != null:
		return _flat(_targeting.point_for(lock_target) - player.global_position)
	var move := _flat(player.movement.direction)
	if player.movement.direction.length() > 0.3 and move != Vector3.ZERO \
			and not player.camera_controller.first_person:
		return move
	var cam := _camera_forward_h()
	return cam if cam != Vector3.ZERO else _body_forward()


## El golpe avanza con su animación: los tiempos del golpe (MeleeMoveset) son segundos de ella.
## _act_advance ya la ha avanzado en este tick; lo que ha sonado va de _attack_t_prev a ahora.
func _update_attack(delta: float) -> void:
	var data := weapon()
	if data == null or _move.is_empty():
		_end_attack()
		return
	var t := _act_time(_attack_slot)
	var prev := _attack_t_prev
	_attack_t_prev = t
	# Paso adelante: lo que ha recorrido la animación dentro del tramo del paso, a velocidad;
	# se frena pegado a lo que tiene delante.
	var lunge: Vector3 = _move.get("lunge", Vector3.ZERO)
	if lunge.z > 0.0 and lunge.y > lunge.x and (is_instance_valid(_finisher) or not _blocked_ahead()):
		var covered := maxf(0.0, minf(t, lunge.y) - maxf(prev, lunge.x))
		var dist := covered / (lunge.y - lunge.x) * lunge.z * (1.0 + 0.3 * _charge)
		if is_instance_valid(_finisher):
			var room := player.global_position.distance_to(_finisher.global_position) - maxf(0.85, data.reach * 0.85)
			dist = minf(dist, maxf(0.0, room))
		_motion_h = _body_forward() * dist / maxf(delta, 1e-4)
	var hit: Vector2 = _move.hit
	if t < hit.x:
		_last_tip = _right_grip.global_transform * Vector3(0, data.reach, 0)
	elif prev <= hit.y:
		if not _whooshed:
			_whooshed = true
			CombatFx.play(_swing_sound(data), player.global_position, {"pitch": _swing_pitch(data) * randf_range(0.96, 1.04)})
		_sweep_blade(data)
	# Talar o picar entra en el impacto del gesto: lo que hay delante, al alcance. Un golpe de
	# trabajo hace lo suyo.
	var impact := lerpf(hit.x, hit.y, CHOP_IMPACT)
	if prev < impact and t >= impact:
		if _work_impact.is_valid():
			var work := _work_impact
			_work_impact = Callable()
			if work.call():
				_hitstop = HITSTOP_TIME
				player.camera_controller.add_shake(0.02)
		else:
			_harvest(data)
	if t >= float(_move.commit):
		_finish_attack()
		return
	# Ritmo del siguiente tick: casi parado en el hitstop; cargando, quieto arriba mientras se
	# mantiene el botón (la carga completa lo suelta sola) y al soltar baja algo más deprisa.
	var speed := _move_speed
	if _hitstop > 0.0:
		_hitstop -= delta
		speed *= 0.03
	elif _heavy and _move.has("charge") and not _charged and t >= float(_move.charge):
		if Input.is_action_pressed("attack_1") and _charge < 1.0:
			_charge = minf(1.0, _charge + delta / CHARGE_TIME)
			speed = 0.0
		else:
			_charged = true
	if _charged and _hitstop <= 0.0:
		speed *= 1.25
	_act_set_speed(_attack_slot, speed)


## Tono del silbido del arma: algo más grave en las de dos manos y en el golpe pesado.
func _swing_pitch(data: ItemData) -> float:
	var pitch := 1.0
	if data.two_handed:
		pitch = 0.9
	return pitch * (0.92 if _heavy else 1.0)


## El silbido del arma: las pesadas (hachas, mazas, las de dos manos) mueven más aire.
func _swing_sound(data: ItemData) -> StringName:
	if data.two_handed:
		return &"swing_heavy"
	match data.weapon_type:
		ItemData.WeaponType.AXE, ItemData.WeaponType.MACE:
			return &"swing_heavy"
	return &"swing_light"


## Hay algo pegado delante (el objetivo fijado o una criatura en la cara): el paso del golpe no
## lo atraviesa.
func _blocked_ahead() -> bool:
	var forward := _body_forward()
	if lock_target != null and is_instance_valid(lock_target):
		var to := lock_target.global_position - player.global_position
		if to.length() < 1.9 and _flat(to).dot(forward) > 0.3:
			return true
	for node in get_tree().get_nodes_in_group("npc"):
		var npc := node as NPCController
		if npc == null or not npc.active or npc.is_dead:
			continue
		var to := npc.global_position - player.global_position
		if to.length() < 1.3 and _flat(to).dot(forward) > 0.4:
			return true
	return false


## Guardia extra mientras dura la ventana de hyperarmor del golpe.
func _attack_armor() -> float:
	if state != State.ATTACK or _move.is_empty() or not _move.has("armor"):
		return 0.0
	var a: Vector3 = _move.armor
	var t := _act_time(_attack_slot)
	return a.z if t >= a.x and t <= a.y else 0.0


func _sweep_blade(data: ItemData) -> void:
	var frame := _right_grip.global_transform
	var base := frame * Vector3(0, data.blade_start, 0)
	var tip := frame * Vector3(0, data.reach, 0)
	var space := player.get_world_3d().direct_space_state
	var damage := float(data.damage) * float(_move.get("damage", 1.0)) * _strength()
	var poise_damage := data.poise_damage * float(_move.get("poise", 1.0)) * _strength()
	if _heavy:
		var mult := lerpf(1.25, data.heavy_multiplier, _charge)
		damage *= mult
		poise_damage *= mult
	for hit in _sweep.sweep(space, base, tip):
		var box: Hurtbox = hit.hurtbox
		# Ni a sí mismo ni a quien le acompaña (Companion).
		if box.owner_body == player or box.owner_body is Companion:
			continue
		var dir := _flat(box.owner_body.global_position - player.global_position)
		var info := DamageInfo.create(damage, player, hit.point, dir if dir != Vector3.ZERO else hit.direction, poise_damage)
		# La primera muestra del barrido aún no tiene trayectoria propia.
		info.blade_motion = tip - _last_tip
		info.kind = data.damage_kind
		info.penetration = data.armor_penetration
		_apply_counter(info, box.owner_body)
		if is_instance_valid(_finisher) and box.owner_body == _finisher:
			if not _clear_strike(_finisher):
				continue
			info.amount = damage * FINISH_DAMAGE
			info.critical = true
			info.execution = true
		info.knockback = (0.6 if data.damage_kind == ItemData.DamageKind.BLUNT else 0.3) \
			* (1.5 if data.two_handed else 1.0) * (1.3 if _heavy else 1.0)
		var applied := box.receive(info)
		if applied > 0.0:
			_on_blade_hit(box, hit.point, info)
	_last_tip = tip
	for creature in MeleeSweep.loose_creatures_on_segment(get_tree(), base, tip, _sweep.radius):
		if not _sweep.has_hit(creature):
			_sweep.mark_hit(creature)
			creature.take_damage(damage, player)


## El golpe contra lo que tiene delante para cosechar: un tronco en pie (talar) o caído
## (trocear), una roca o un fragmento suyo (picar). Si hay varios, lo más cercano. Sin nada de eso,
## el pico excava el terreno que se mira. Va con la fuerza del golpe (el combo y la carga).
## No sigue la hoja: un tronco fino o una piedra baja ni los rozaba; se mira lo que hay delante
## del cuerpo. Muerde como en un cuerpo: hitstop y temblor. La azada solo trabaja el suelo: allana
## lo que se mira (el pesado, a la altura de los pies) o, en modo arar, labra la celda que se mira
## (PlayerFarming); en la roca rebota.
func _harvest(data: ItemData) -> void:
	if TerrainLeveling.levels(data):
		if player.farming != null and player.farming.tilling():
			player.farming.till_ahead(data.harvest_multiplier)
			return
		if player.action_controller.level_ahead(player.camera, _heavy, data.harvest_multiplier) == &"rock":
			player.survival.notify(tr("HOE_TOO_HARD"))
		return
	var up := -player.gravity_direction.normalized()
	var space := player.get_world_3d().direct_space_state
	var feet := player.global_position
	var tree := TreeFelling.strike(get_tree(), space, feet, _body_forward(), up)
	var rock := RockMining.strike(get_tree(), space, feet, _body_forward(), up)
	var mult := float(_move.get("damage", 1.0)) * _strength()
	if _heavy:
		mult *= lerpf(1.25, data.heavy_multiplier, _charge)
	var done := false
	if not rock.is_empty() and (tree.is_empty() or rock.distance < _flat_distance(feet, tree.point, up)):
		done = RockMining.hit_any(rock.body, rock.point, RockMining.mine_power(data) * mult, player)
	elif not tree.is_empty():
		done = TreeFelling.chop_any(tree.body, tree.point, TreeFelling.chop_power(data) * mult, player)
	elif RockMining.mines(data):
		var origin: Vector3 = player.get_node("PlayerModel").global_position - player.gravity_direction * 2.5
		var dug := player.action_controller.dig_ahead(player.camera, origin, RockMining.mine_power(data) * mult, data)
		match dug:
			&"too_hard":
				player.survival.notify(tr("PICK_TOO_WEAK"))
			&"sealed":
				player.survival.notify(tr("CAVE_ROCK_SEALED"))
			&"well_dug":
				player.survival.notify(tr("WELL_DEPTH") % ItemTrait.number(snappedf(player.action_controller.last_well.dug, 0.1)))
			&"well_found":
				player.survival.notify(tr("WELL_FOUND") % player.action_controller.last_well.capacity())
			&"well_water":
				player.survival.notify(tr("WELL_HAS_WATER"))
			&"road_work", &"road_piece", &"road_done", &"road_finished":
				var road := player.action_controller.last_road
				var piece := player.action_controller.last_road_piece
				var wall := Wall.of(player.get_tree(), road.wall_id)
				if wall != null:
					# La franja o la explanada de una muralla: cómo va todo su terreno y cuántas obras se
					# pueden levantar ya.
					var ground := wall.ground_totals()
					var ready := wall.ready_parts()
					if ground[0] >= ground[1]:
						player.survival.notify(tr("WALL_GROUND_FINISHED"))
					else:
						player.survival.notify(tr("WALL_GROUND_WORK") % [roundi(road.progress[piece] * 100.0),
							ground[0], ground[1], ground[2], ready[0], ready[1]])
				elif dug == &"road_finished":
					player.survival.notify(tr("ROAD_FINISHED"))
				else:
					var key := {&"road_work": "ROAD_WORK", &"road_piece": "ROAD_PIECE_DONE", &"road_done": "ROAD_PIECE_ALREADY"}
					player.survival.notify(tr(key[dug]) % [roundi(road.progress[piece] * 100.0),
						road.finished_pieces(), road.pieces(), road.hits_left()])
			&"road_blocked":
				player.survival.notify(tr("ROAD_BLOCKED"))
	if not done:
		return
	var weight := (1.6 if _heavy else 1.0) * (1.3 if data.two_handed else 1.0)
	_hitstop = HITSTOP_TIME * weight
	player.camera_controller.add_shake(0.03 * weight)


## Lo que la fuerza del personaje (Progression) multiplica el daño cuerpo a cuerpo y lanzado, el
## desgaste de guardia y la potencia al talar y picar.
func _strength() -> float:
	return player.progression.strength_mult() if player.progression != null else 1.0


static func _flat_distance(from: Vector3, to: Vector3, up: Vector3) -> float:
	var offset := to - from
	return (offset - up * offset.dot(up)).length()


func _apply_counter(info: DamageInfo, target: Node3D) -> void:
	var npc := target as NPCController
	var enemy := npc.ai_controller.combat_state() if npc != null else null
	var multiplier := BREAK_DAMAGE if enemy != null and enemy.exposed else 1.0
	if counter_fraction(target) > 0.0:
		multiplier = maxf(multiplier, DODGE_COUNTER_DAMAGE if _dodge_counter else RIPOSTE_DAMAGE)
		info.poise *= 1.5 if _dodge_counter else RIPOSTE_POISE
	info.critical = multiplier > 1.0
	info.amount *= multiplier


func _on_blade_hit(box: Hurtbox, point: Vector3, info: DamageInfo) -> void:
	var data := weapon()
	if info.critical and box.owner_body == _riposte_target:
		_clear_counter()
	var weight := 1.35 + _charge * 0.4 if _heavy else 0.85
	if data != null and data.two_handed:
		weight *= 1.25
	var hard := info.resisted or info.mitigated < info.amount * info.part_multiplier * 0.55
	if info.execution:
		weight += 1.15
	elif info.critical or info.broke_posture:
		weight += 0.65
	elif hard:
		weight *= 0.75
	var stop := clampf(HITSTOP_TIME * weight, 0.04, 0.15)
	_hitstop = maxf(_hitstop, stop)
	var npc := box.owner_body as NPCController
	if npc != null and not npc.health_component.is_dead:
		var enemy := npc.ai_controller.combat_state()
		if not info.resisted:
			if enemy != null:
				enemy.runner.slow_action(stop, 0.05)
			if npc.hit_react != null:
				npc.hit_react.hold_impact(maxf(0.085, stop))
	var tint := CombatFx.HIT_STEEL if hard else CombatFx.HIT_GOLD
	CombatFx.contact(player, info, tint, clampf(weight, 0.85, 1.4))
	var motion := info.blade_motion.normalized() if not info.blade_motion.is_zero_approx() else info.direction
	player.camera_controller.impact(-motion if hard else motion, weight)
	CombatFx.hit_blood(box.owner_body, point, info.direction, info)
	if hard:
		CombatFx.play(&"hit_blunt", point, {"pitch": 0.75})
	else:
		CombatFx.impact(player, point, info.kind, true)
	if info.critical and not hard:
		CombatFx.play(&"hit_blunt", point, {"pitch": 0.8})
	hud.note_enemy_hit(box.owner_body)


## El golpe ha llegado al final de su gesto: queda libre para lo siguiente (lo que se pulsó
## sale ahora) y su animación sigue hasta acabar mientras no se haga otra cosa.
func _finish_attack() -> void:
	_finisher = null
	_heavy = false
	_recovering = true
	_combo_window = COMBO_WINDOW
	_act_set_speed(_attack_slot, _move_speed)
	if state == State.ATTACK:
		_set_state(State.IDLE)
	if _aim_held or _draw_held:
		_enter_aim()


## La animación del último golpe acaba sola en MeleeMoveset "end", o antes si se mueve o hace
## otra cosa.
func _update_recovery(input_dir: Vector3) -> void:
	if not _recovering:
		return
	var done: bool = _move.is_empty() or _act_time(_attack_slot) >= float(_move.get("end", 99.0)) \
		or not _act[_attack_slot].active
	if state != State.IDLE or input_dir.length() > 0.2 or done:
		_recovering = false
		if state != State.ATTACK:
			_act_stop(_attack_slot)


## Sin golpe de golpe (se ha soltado el arma).
func _end_attack() -> void:
	_abort_attack()
	_move = {}
	if state == State.ATTACK:
		_set_state(State.IDLE)
	if _aim_held or _draw_held:
		_enter_aim()


## Corta el golpe y su animación (tambaleo, esquiva, muerte, carga de partida).
func _abort_attack() -> void:
	_finisher = null
	_heavy = false
	_recovering = false
	_hitstop = 0.0
	_act_stop("attack_a")
	_act_stop("attack_b")
	_act_stop("run_a")
	_act_stop("run_b")


# ---------------------------------------------------------------------------------------------
# Esquiva


## La acción [action] se hace con la animación de Mixamo (ver USE_MIXAMO).
func _mixamo(action: StringName) -> bool:
	return _anims_ready and USE_MIXAMO.get(action, false)


func _dodge_time() -> float:
	if _dodge_roll:
		return ROLL_ANIM_TIME if _mixamo(&"roll") else ROLL_TIME
	return BACKSTEP_ANIM_TIME if _mixamo(&"dodge_back") else BACKSTEP_TIME


func _dodge_iframes() -> Vector2:
	if _dodge_roll:
		return ROLL_ANIM_IFRAMES if _mixamo(&"roll") else ROLL_IFRAMES
	return BACKSTEP_ANIM_IFRAMES if _mixamo(&"dodge_back") else BACKSTEP_IFRAMES


func _stagger_time() -> float:
	return STAGGER_ANIM_TIME if _mixamo(&"hit_react") else STAGGER_TIME


func _start_dodge() -> void:
	_roll_mirror = not _roll_mirror
	_roll_ground_normal = Vector3.UP
	_roll_ground_offset = 0.0
	var move := player.movement.direction
	_dodge_roll = move.length() > 0.25
	if not stamina.spend(ROLL_COST if _dodge_roll else BACKSTEP_COST):
		hud.flash_stamina()
		return
	_abort_attack()
	if state == State.AIM:
		_end_aim(true)
	_perfect_dodge = false
	_dodge_dir = _flat(move) if _dodge_roll else -_body_forward()
	if _dodge_dir == Vector3.ZERO:
		_dodge_dir = -_body_forward()
	# Rodando de lado se cae sobre el hombro de ese lado; adelante o atrás, alterna.
	var side := _dodge_dir.dot(player.camera.global_basis.x)
	if absf(side) > 0.5:
		_roll_mirror = side < 0.0
	if _dodge_roll:
		# Se gira de golpe hacia donde rueda, como en los souls.
		player.rotate_toward_direction(_dodge_dir, 1.0, 1.0)
	_set_state(State.DODGE)
	# Encadenada con otra, _set_state no hace nada: la esquiva empieza de cero igual.
	_t = 0.0
	if _dodge_roll and _mixamo(&"roll"):
		_act_play("full", &"roll", ROLL_ANIM_SPEED)
	elif not _dodge_roll and _mixamo(&"dodge_back"):
		_act_play("full", &"dodge_back", BACKSTEP_ANIM_SPEED, BACKSTEP_ANIM_FROM)
	elif not _dodge_roll:
		_start_body_motion(BodyMotion.BACKSTEP, BodyMotion.backstep_travel, _dodge_dir, BACKSTEP_DISTANCE, 1.0)
	CombatFx.play(&"dodge", player.global_position)


## Cuánto lleva de la voltereta (0-1) en lo que se dibuja: entre los dos últimos ticks, como el
## cuerpo interpolado. -1 si no está rodando (el paso atrás no cuenta). La usa la cámara de
## primera persona.
func roll_progress() -> float:
	if state != State.DODGE or not _dodge_roll:
		return -1.0
	var tick := 1.0 / Engine.physics_ticks_per_second
	var t := _t - tick * (1.0 - Engine.get_physics_interpolation_fraction())
	return clampf(t / _dodge_time(), 0.0, 1.0)


## Hacia dónde rueda (en el plano del suelo).
func roll_direction() -> Vector3:
	return _dodge_dir


func _update_dodge(delta: float, _input_dir: Vector3) -> void:
	_t += delta
	var duration := _dodge_time()
	var x := clampf(_t / duration, 0.0, 1.0)
	var distance := ROLL_DISTANCE if _dodge_roll else BACKSTEP_DISTANCE
	# Velocidad casi constante que se apaga al final (integra exactamente a la distancia).
	var v := distance / duration * 1.3333 * (1.0 - x * x * x)
	_motion_h = _dodge_dir * v
	var frames := _dodge_iframes()
	var invulnerable := _t >= frames.x and _t <= frames.y
	hurtbox.set_enabled(not invulnerable, invulnerable and not _perfect_dodge and _t < frames.x + PERFECT_DODGE_TIME)
	if pose.motion_x >= 0.0:
		pose.motion_x = x
	if _t >= duration:
		pose.motion_x = -1.0
		hurtbox.set_enabled(true)
		_act_stop("full")
		_since_dodge = 0.0
		_set_state(State.IDLE)
		if _aim_held or _draw_held:
			_enter_aim()


# ---------------------------------------------------------------------------------------------
# Apuntar y disparar


func _enter_aim() -> void:
	if state == State.DEAD or state == State.DODGE or state == State.STAGGER:
		return
	if state == State.ATTACK:
		return
	_set_state(State.AIM)


func _end_aim(keep_input: bool = false) -> void:
	_draw = 0.0
	_release_t = -1.0
	_bow_phase = &""
	_bow_reload = -1.0
	_bow_release = -1.0
	_bow_hold = 0.0
	_spear_released = false
	_act_stop("upper")
	_arrow_visual.visible = false
	if not keep_input:
		_aim_held = false
		_draw_held = false
	if state == State.AIM:
		_set_state(State.IDLE)


func _update_aim(delta: float) -> void:
	var data := weapon()
	if data == null or not data.is_ranged():
		_end_aim()
		return
	_t += delta
	_draw_held = _draw_held and Input.is_action_pressed("attack_1")
	_aim_held = _aim_held and Input.is_action_pressed("attack_2")
	_update_aim_point(data)
	if _mixamo(&"throw") and data.throwable:
		_update_throw(delta, data)
		return
	var is_bow := data.weapon_type == ItemData.WeaponType.BOW
	if is_bow and _mixamo(&"bow"):
		_update_bow_anim(delta)
	elif is_bow:
		_update_bow_cycle(delta)
	if _release_t >= 0.0:
		# Lanzando (segundos desde que arranca el gesto, ThrowPose): la lanza sale cuando la
		# mano la suelta, por delante del hombro.
		var before := _release_t
		_release_t += delta
		if before < ThrowPose.RELEASE_AT and _release_t >= ThrowPose.RELEASE_AT:
			_fire(data, _draw)
		if _release_t >= ThrowPose.THROW_TIME:
			_release_t = -1.0
			_draw = 0.0
		return
	var has_ammo := ammo_count() > 0
	var can_draw := _bow_phase == &"ready" or not is_bow
	if _draw_held and has_ammo and _fire_cooldown <= 0.0 and not stamina.exhausted and can_draw:
		# La destreza (Progression) tensa antes y cansa menos con la cuerda tensa; la lanza va aparte.
		var dexterity: Progression = player.progression if not data.throwable else null
		var speed := dexterity.draw_speed_mult() if dexterity != null else 1.0
		_draw = minf(1.0, _draw + delta * speed / maxf(data.draw_time, 0.1))
		if _draw >= 1.0:
			stamina.drain(HOLD_DRAW_DRAIN * (dexterity.hold_drain_mult() if dexterity != null else 1.0), delta)
	elif _draw > 0.0 and not _draw_held:
		if _draw >= 0.3:
			if data.throwable:
				_release_t = 0.0
				return
			_fire(data, _draw)
		_draw = 0.0
	elif stamina.exhausted and _draw > 0.0:
		# Sin aguante no se sostiene la cuerda: se afloja sin disparar.
		_draw = maxf(0.0, _draw - delta * 3.0)
	if not _aim_held and not _draw_held and _draw <= 0.0 and _release_t < 0.0 \
			and _bow_phase != &"recoil" and _bow_phase != &"release":
		_end_aim()


## Arco procedural (ArcheryPose): al subirlo saca una flecha si no la lleva encajada; tras
## soltar sostiene el gesto y, si sigue apuntando y quedan flechas, va a por otra a la aljaba.
func _update_bow_cycle(delta: float) -> void:
	var has_ammo := ammo_count() > 0
	var keep := _aim_held or _draw_held
	match _bow_phase:
		&"":
			if _bow_nocked and has_ammo:
				_bow_phase = &"ready"
			elif has_ammo:
				_bow_phase = &"reload"
				_bow_reload = BOW_RAISE_RELOAD_FROM
			else:
				_bow_phase = &"empty"
		&"reload":
			_bow_reload += delta / ArcheryPose.RELOAD_TIME
			if _bow_release >= 0.0:
				_bow_release += delta
			if _bow_reload >= 1.0:
				_bow_reload = -1.0
				_bow_release = -1.0
				_bow_nocked = true
				_bow_phase = &"ready"
		&"release":
			_bow_release += delta
			if _bow_release >= BOW_FOLLOW_THROUGH and keep:
				if has_ammo:
					_bow_phase = &"reload"
					_bow_reload = 0.0
				else:
					_bow_phase = &"empty"
			elif _bow_release >= BOW_FOLLOW_THROUGH + 0.2:
				_bow_phase = &"empty"
		&"empty":
			_bow_release = -1.0
			if has_ammo and keep:
				_bow_phase = &"reload"
				_bow_reload = 0.0
		&"ready":
			if not has_ammo:
				_bow_nocked = false
				_bow_phase = &"empty"
	_bow_hold = _bow_hold + delta if _draw >= 1.0 else 0.0
	var a := pose.archery
	a.draw = _draw
	a.release_t = _bow_release
	a.reload = _bow_reload if _bow_phase == &"reload" else -1.0
	a.hold_t = _bow_hold
	a.nocked = _bow_phase == &"ready"
	a.fatigue = clampf(1.0 - stamina.stamina / (stamina.max_stamina * 0.25), 0.0, 1.0)


## Arco con las animaciones del Pro Longbow Pack (BowAnimRig coloca arco, cuerda y flecha): la
## mano va por encima del hombro a la aljaba, saca la flecha y la encaja (bow_draw hasta
## NOCK_T); tensar arrastra el resto de bow_draw con la tensión real y a tope se queda en su
## final; al soltar suena bow_recoil, que acaba donde empieza bow_draw: si sigue apuntando, va a
## por otra flecha sin cortes.
func _update_bow_anim(delta: float) -> void:
	var has_ammo := ammo_count() > 0
	var keep := _aim_held or _draw_held
	var t := _act_time("upper")
	match _bow_phase:
		&"":
			_bow_nocked = false
			if has_ammo:
				_bow_clip(&"bow_draw", 0.0)
				_bow_phase = &"nock"
			else:
				_bow_phase = &"empty"
		&"nock":
			t += delta * BOW_NOCK_SPEED
			_bow_clip(&"bow_draw", minf(t, BowAnimRig.NOCK_T))
			if t >= BowAnimRig.NOCK_T:
				_bow_phase = &"ready"
				_bow_nocked = true
		&"ready":
			if not has_ammo:
				_bow_phase = &"empty"
				_bow_nocked = false
				_act_stop("upper")
			else:
				# A tope se queda en el último fotograma (ver BowAnimRig).
				var length := _clip_length(&"bow_draw")
				_bow_clip(&"bow_draw", lerpf(BowAnimRig.NOCK_T, length, clampf(_draw, 0.0, 1.0)))
		&"recoil":
			_bow_nocked = false
			t += delta * BOW_RECOIL_SPEED
			var length := _clip_length(&"bow_recoil")
			_bow_clip(&"bow_recoil", minf(t, length))
			if t >= length:
				if keep and has_ammo:
					_bow_clip(&"bow_draw", 0.0)
					_bow_phase = &"nock"
				else:
					_bow_phase = &"empty" if keep else &""
					if not keep:
						_end_aim()
		&"empty":
			if has_ammo and keep:
				_bow_phase = &""
	var rig := pose.bow_rig
	var ch: Dictionary = _act["upper"]
	rig.clip = ch.anim if ch.active else &""
	rig.time = ch.time


## Deja el canal de tronco y brazos en [anim_name] a [time], arrastrado (el tiempo lo lleva el
## arco): los clips del arquero se encadenan sin fundidos y el canal no se acaba solo.
func _bow_clip(anim_name: StringName, time: float) -> void:
	if _act["upper"].anim != anim_name or not _act["upper"].active:
		_act_switch("upper", anim_name, 0.0, time)
	else:
		_act_scrub("upper", time)


func _clip_length(anim_name: StringName) -> float:
	var animator: AnimationPlayer = player.animation_controller.animator
	var path := _anim_path(anim_name)
	return animator.get_animation(path).length if animator.has_animation(path) else 1.0


func _clip_loops(anim_name: StringName) -> bool:
	var animator: AnimationPlayer = player.animation_controller.animator
	var path := _anim_path(anim_name)
	return animator.has_animation(path) and animator.get_animation(path).loop_mode != Animation.LOOP_NONE


## Lanza con la animación de Mixamo: con el botón derecho el brazo se queda listo; cargando se
## lleva atrás (se arrastra la animación hasta el brazo del todo atrás) y al soltar se reproduce
## el lanzamiento; la lanza sale en el instante en que la mano la suelta en la animación.
func _update_throw(delta: float, data: ItemData) -> void:
	if _release_t >= 0.0:
		if not _spear_released and _act_time("upper") >= THROW_RELEASE:
			_spear_released = true
			_fire(data, _draw)
		if _act_time("upper") >= _act["upper"].length - 0.05 or not _act["upper"].active:
			_release_t = -1.0
			_draw = 0.0
			_spear_released = false
			if not _aim_held and not _draw_held:
				_end_aim()
		return
	if _draw_held and not stamina.exhausted:
		_draw = minf(1.0, _draw + delta / maxf(data.draw_time, 0.1))
	elif _draw > 0.0 and not _draw_held:
		if _draw >= 0.3:
			_release_t = 0.0
			_spear_released = false
			_act_play("upper", &"throw", THROW_SPEED, _act_time("upper"))
			return
		_draw = 0.0
	if not _act["upper"].active or _act["upper"].anim != &"throw":
		_act_play("upper", &"throw", 1.0, 0.0)
	# Brazo listo y, cargando, llevándolo atrás; con un suavizado para que no salte.
	var target := lerpf(THROW_READY, THROW_COCKED, _draw)
	_act_scrub("upper", move_toward(_act_time("upper"), target, delta * 2.2))
	if not _aim_held and not _draw_held and _draw <= 0.0:
		_end_aim()


## Punto al que se apunta: con objetivo fijado, el objetivo con la caída compensada (la cámara
## fijada lo encuadra algo por debajo del centro, así que la mira no vale); sin fijar, lo que
## hay bajo la mira (rayo desde el centro de la cámara).
func _update_aim_point(data: ItemData) -> void:
	var cam := player.camera
	if lock_target != null:
		var target := _targeting.point_for(lock_target)
		var speed := maxf(data.projectile_speed, 1.0)
		var flight := player.global_position.distance_to(target) / speed
		# Adelanto: donde estará el objetivo cuando llegue el proyectil (dos pasadas bastan).
		var lead := _targeting.velocity_of(lock_target)
		for _pass in 2:
			flight = player.global_position.distance_to(target + lead * flight) / speed
		target += lead * flight
		var g: float = player.planet.gravity_strength if player.planet else 9.8
		_aim_point = target - player.gravity_direction * (0.5 * g * flight * flight)
	else:
		var from := cam.global_position
		var to := from - cam.global_basis.z * 300.0
		var query := PhysicsRayQueryParameters3D.create(from, to)
		query.collision_mask = PhysicsLayers.WORLD | PhysicsLayers.HURTBOX
		query.collide_with_areas = true
		query.exclude = [player.get_rid(), hurtbox.get_rid()]
		var hit := player.get_world_3d().direct_space_state.intersect_ray(query)
		_aim_point = hit.position if not hit.is_empty() else to
	# En primera persona, desde el ojo: así la línea de mira (la horquilla del tirachinas) cae
	# justo en la mira.
	var origin := cam.global_position if player.camera_controller.first_person \
			else player.global_position - player.gravity_direction * 1.45
	_aim_dir = (_aim_point - origin).normalized()


func _fire(data: ItemData, draw: float) -> void:
	if not stamina.spend(data.stamina_cost):
		hud.flash_stamina()
		return
	var kind := CombatProjectile.Kind.ARROW
	var visual: Node3D = null
	var ammo := _ammo_item()
	var from: Vector3
	if data.weapon_type == ItemData.WeaponType.SLINGSHOT:
		kind = CombatProjectile.Kind.STONE
		from = pose.bone_world(HumanRig.RIGHT_HAND_MIDDLE1)
	elif data.throwable:
		kind = CombatProjectile.Kind.SPEAR
		from = pose.bone_world(HumanRig.RIGHT_HAND) - player.gravity_direction * 0.05
		ammo = data
		visual = load(data.scene_path).instantiate()
	else:
		from = _arrow_visual.global_position if _arrow_visual.visible else pose.bone_world(HumanRig.RIGHT_HAND)
	var power := lerpf(0.45, 1.0, clampf(draw, 0.0, 1.0))
	var projectile := CombatProjectile.new()
	projectile.kind = kind
	projectile.shooter = player
	projectile.item_data = ammo
	projectile.planet_node = player.planet
	# La munición pone lo suyo: una punta de obsidiana corta más que una de sílex, una de hueso
	# entra mejor entre placas.
	var ammo_damage := float(ammo.damage) if ammo != null and ammo != data else 0.0
	# La lanza la arroja la fuerza; el arco y el tirachinas los afina la destreza (Progression).
	var skill := 1.0
	if player.progression != null:
		skill = player.progression.strength_mult() if data.throwable else player.progression.ranged_mult()
	projectile.damage = (float(data.damage) + ammo_damage) * (1.5 if data.throwable else 1.0) \
		* lerpf(0.35, 1.0, pow(clampf(draw, 0.0, 1.0), 1.5)) * skill
	projectile.poise = data.poise_damage * power * skill
	projectile.damage_kind = data.damage_kind
	projectile.penetration = maxf(data.armor_penetration, ammo.armor_penetration if ammo != null else 0.0)
	projectile.set_exclude([player.get_rid(), hurtbox.get_rid()])
	get_tree().current_scene.add_child(projectile)
	var dir := (_aim_point - from).normalized()
	projectile.launch(from, dir, data.projectile_speed * power, visual)
	CombatFx.play(&"bow_release" if kind == CombatProjectile.Kind.ARROW else &"throw", from,
		{"pitch": 1.3 if kind == CombatProjectile.Kind.STONE else 1.0})
	_fire_cooldown = 0.35
	_arrow_visual.visible = false
	if _mixamo(&"bow") and data.weapon_type == ItemData.WeaponType.BOW:
		_bow_clip(&"bow_recoil", 0.0)
		_bow_phase = &"recoil"
		_bow_nocked = false
	elif data.weapon_type == ItemData.WeaponType.BOW:
		_bow_phase = &"release"
		_bow_release = 0.0
		_bow_nocked = false
	if data.throwable:
		_consume_thrown_weapon(data)
	elif ammo != null:
		player.inventory.remove_item(ammo, 1)
		player.inventory.inventory_changed.emit()


## La lanza se va con el lanzamiento: sale de la mano y, si quedan más en el inventario, se
## empuña la siguiente.
func _consume_thrown_weapon(data: ItemData) -> void:
	player._consume_right_hand_item()
	if player.inventory.get_item_count(data) > 0:
		player._equip_from_hotbar(null, data)
	else:
		_end_aim()


## Recoge [target] o, sin él, la lanza clavada más cercana. Devuelve true si ha recogido algo.
func try_pickup(target: CombatProjectile = null) -> bool:
	var best: CombatProjectile = target
	var best_d := 2.6
	for node in get_tree().get_nodes_in_group(CombatProjectile.PICKUP_GROUP) if target == null else []:
		var p := node as CombatProjectile
		if p == null or not p.is_pickable():
			continue
		var d := p.global_position.distance_to(player.global_position)
		if d < best_d:
			best = p
			best_d = d
	if best == null or best.item_data == null:
		return false
	var data := best.item_data
	if not best.pick_into(player.inventory):
		return false
	AudioManager.play_ui(&"item_pickup")
	if weapon() == null and player.hotbar.get_selected_data() != null \
			and player.hotbar.get_selected_data().id == data.id:
		player._equip_from_hotbar(null, data)
	return true


## Coloca arco/tirachinas, flecha y lanza sobre las manos ya posadas (lo llama CombatPose al
## terminar de posar, así va en el mismo fotograma que el esqueleto).
func _place_ranged_visuals(p: CombatPose) -> void:
	if p.grip_right:
		_right_grip.global_transform = p.right_grip_xform
	else:
		# Lo que cuelga del hueso con su escala (la antorcha) no usa el marco de agarre, pero la
		# hoja barre desde él (golpear): sin esto se quedaba donde lo dejó el último arma de
		# combate y el golpe no tocaba nada.
		_right_grip.global_transform = (p.bone_world_xform(HumanRig.RIGHT_HAND_MIDDLE2) * RIGHT_GRIP).orthonormalized()
	if p.shield_on and _shield_node != null and is_instance_valid(_shield_node):
		_shield_node.global_transform = p.shield_xform
	var data := weapon()
	_update_trail(data)
	if data == null or _weapon_node == null or not is_instance_valid(_weapon_node):
		_arrow_visual.visible = false
		return
	if _place_cripple_visual(p):
		return
	var aiming := _aim_weight > 0.02
	var up := -player.gravity_direction.normalized()
	if _quiver != null:
		var q := ArcheryPose.quiver_skel(p)
		var skel_xf := p.skeleton().global_transform
		_quiver.global_transform = Transform3D((skel_xf.basis * q.basis).orthonormalized(), skel_xf * q.origin)
		var arrow_mode: StringName = pose.bow_rig.arrow_mode if _mixamo(&"bow") else pose.archery.arrow_mode
		var in_hand := 1 if (_bow_nocked or arrow_mode != &"") and state == State.AIM else 0
		_quiver.set_count(ammo_count() - in_hand)
	if data.weapon_type == ItemData.WeaponType.BOW:
		_place_bow(p, data)
		return
	if data.is_left_handed():
		var visual := _weapon_node as RangedWeaponVisual
		if aiming:
			_weapon_node.top_level = true
			var z := p.aim_dir.normalized()
			var y := (up - z * up.dot(z)).normalized()
			# Arco algo ladeado, como se sujeta de verdad.
			y = y.rotated(z, deg_to_rad(-12.0 if data.weapon_type == ItemData.WeaponType.BOW else 0.0))
			# El tirachinas, con el mango en el puño (la cruz de la horquilla, 5 cm por encima).
			var held := p.sling_grip + y * 0.05 if data.weapon_type == ItemData.WeaponType.SLINGSHOT \
					else p.bone_world(HumanRig.LEFT_HAND) + z * 0.03
			_weapon_node.global_transform = Transform3D(Basis(y.cross(z), y, z), held)
			var nock := p.bone_world(HumanRig.RIGHT_HAND_MIDDLE1)
			if visual != null:
				visual.set_draw_point(nock if _draw > 0.02 or state == State.AIM else null)
			var show_arrow := data.weapon_type == ItemData.WeaponType.BOW and ammo_count() > 0 \
				and _fire_cooldown <= 0.15 and state == State.AIM
			_arrow_visual.visible = show_arrow
			if show_arrow:
				var grip := _weapon_node.global_position
				var axis := (grip - nock).normalized()
				var center := nock + axis * (WeaponMeshes.ARROW_LENGTH * 0.5 - 0.03)
				var ax := axis.cross(up).normalized()
				_arrow_visual.global_transform = Transform3D(Basis(ax, axis, ax.cross(axis)), center)
		else:
			_weapon_node.top_level = false
			_weapon_node.transform = Transform3D.IDENTITY
			_arrow_visual.visible = false
			if visual != null:
				visual.set_draw_point(null)
	elif data.throwable:
		_arrow_visual.visible = false
		var released := _spear_released if _mixamo(&"throw") else _release_t >= ThrowPose.RELEASE_AT
		if aiming and state == State.AIM and not released:
			_weapon_node.top_level = true
			if _mixamo(&"throw"):
				# La lanza, apuntada al blanco sobre la mano alzada.
				var y := p.aim_dir.normalized()
				var x := y.cross(up).normalized()
				var hand := p.bone_world(HumanRig.RIGHT_HAND)
				# Agarrada por el tercio trasero, como una jabalina: casi todo el asta por delante.
				_weapon_node.global_transform = Transform3D(Basis(x, y, x.cross(y)), hand + y * 0.40)
			else:
				# Cruzando la palma, como la deja ThrowPose; agarrada por el tercio trasero.
				var g := p.throw.grip_xform
				var dir := -g.basis.z
				var hanging := p.bone_world_xform(HumanRig.RIGHT_HAND_MIDDLE2) * RIGHT_GRIP
				var held := Transform3D(Basis(g.basis.x, dir, g.basis.x.cross(dir)), g.origin + dir * 0.40)
				_weapon_node.global_transform = hanging.orthonormalized().interpolate_with(held, smoothstep(0.0, 0.7, p.aim_weight))
		else:
			_weapon_node.top_level = false
			_weapon_node.transform = Transform3D.IDENTITY
			_weapon_node.visible = not released
	else:
		_arrow_visual.visible = false


## Arrastrándose el arma no se ve; con muleta, la rama va donde la deja CombatPose. Devuelve true
## si se ha ocupado del arma.
func _place_cripple_visual(p: CombatPose) -> bool:
	if cripple.mode == Cripple.Mode.CRAWL:
		_weapon_node.visible = false
		_arrow_visual.visible = false
		_cripple_visual = true
		return true
	if p.crutch > 0.5:
		_weapon_node.visible = true
		_weapon_node.top_level = true
		_weapon_node.global_transform = p.crutch_xform
		_arrow_visual.visible = false
		_cripple_visual = true
		return true
	if _cripple_visual:
		_cripple_visual = false
		_weapon_node.visible = true
		_weapon_node.top_level = false
		_weapon_node.transform = Transform3D.IDENTITY
	return false


## Estela de la hoja mientras el golpe hiere.
func _update_trail(data: ItemData) -> void:
	var t := _act_time(_attack_slot)
	var active := data != null and state == State.ATTACK and not _move.is_empty() \
		and t >= float(_move.hit.x) and t <= float(_move.hit.y)
	var frame := _right_grip.global_transform
	var base := frame * Vector3(0, data.blade_start if data != null else 0.0, 0)
	var tip := frame * Vector3(0, data.reach if data != null else 0.0, 0)
	_trail.push(base, tip, active, get_process_delta_time())


## Arco, cuerda y flecha donde los deja BowAnimRig (con animaciones) o ArcheryPose (procedural).
## El clip ya mueve la mano al subir y bajar. Solo la pose procedural necesita fundir los marcos.
func _place_bow(p: CombatPose, _data: ItemData) -> void:
	var animated := _mixamo(&"bow")
	var a: Object = p.bow_rig if animated else p.archery
	var visual := _weapon_node as RangedWeaponVisual
	_weapon_node.top_level = true
	if p.aim_weight <= 0.001:
		_weapon_node.global_transform = BowAnimRig.hand_world(p)
		_arrow_visual.visible = false
		if visual != null:
			visual.flex = 0.0
			visual.set_draw_point(null)
		return
	var k := smoothstep(0.0, 0.7, p.aim_weight)
	_weapon_node.global_transform = a.bow_xform if animated else BowAnimRig.hand_world(p).interpolate_with(a.bow_xform, k)
	if visual != null:
		visual.flex = a.bow_flex
		visual.set_draw_point(a.string_point if k > 0.95 else null)
	_arrow_visual.visible = a.arrow_mode != &"" and state == State.AIM and ammo_count() > 0 and k > 0.5
	if _arrow_visual.visible:
		_arrow_visual.global_transform = a.arrow_xform


## Al correr con un arma de combate en la derecha, el brazo la lleva a un costado (ver
## CombatPose._apply_carry): la animación de correr cruza la hoja por el cuerpo.
func _update_carry(delta: float) -> void:
	var m := player.movement
	var data := weapon()
	# Andando el brazo va como en la animación de andar, que no lo cruza por delante; cojeando,
	# como en la de cojear (la pose de correr lo pegaría al costado).
	var target := 1.0 if pose.grip_right and data != null and not data.two_handed and state == State.IDLE \
		and (m.is_sprinting or (m.is_running and not m.walking)) and not m.is_swimming \
		and not cripple.active() and not stance.active(&"shield") else 0.0
	# Al golpear, esquivar o apuntar se suelta enseguida para no arrastrarla sobre la acción.
	var rate := CARRY_BLEND_SPEED if state == State.IDLE else CARRY_BLEND_SPEED * 3.0
	_carry = move_toward(_carry, target, delta * rate)
	pose.carry = smoothstep(0.0, 1.0, _carry)
	if data != null:
		pose.carry_perpendicular = data.weapon_type != ItemData.WeaponType.SPEAR


func _update_aim_blend(delta: float) -> void:
	var data := weapon()
	var target := 1.0 if state == State.AIM and data != null and data.is_ranged() else 0.0
	_aim_weight = move_toward(_aim_weight, target, delta * 6.0)
	pose.aim_weight = smoothstep(0.0, 1.0, _aim_weight)
	# Al apuntar, la pose lleva el tronco y la cabeza al blanco: si la mirada (LookAtIK, que va
	# antes) también se inclinara hacia la cámara, el tronco se pasaría del blanco y la cabeza,
	# que sube más que los brazos, dejaría la mano de la cuerda en el cuello.
	if _look_ik:
		_look_ik.influence = 1.0 - pose.aim_weight
	pose.aim_dir = _aim_dir
	# Golpe en marcha: el giro de cadera de su animación va al tronco, con el fundido de su canal.
	var run_ch: Dictionary = _act[_attack_slot]
	var swinging: bool = _on_the_run and _attack_slot.begins_with("run") and run_ch.active
	_run_twist = move_toward(_run_twist, 1.0 if swinging else 0.0,
		delta / (ATTACK_FADE_IN if swinging else ATTACK_FADE_OUT))
	pose.swing_twist = smoothstep(0.0, 1.0, _run_twist)
	if swinging:
		pose.swing_hips_yaw = _anim_hips_yaw(run_ch.anim, run_ch.time)
	pose.fp_eye = player.appearance_rig.first_person_eye(player.camera_controller.fp_eye_forward) \
			if player.camera_controller.first_person and player.appearance_rig != null else Vector3(NAN, NAN, NAN)
	# Primera persona, golpeando a una criatura: la hoja no se sale de la vista
	# (CombatPose._apply_fp_reach). Talando o picando, el golpe va donde lo pone la animación.
	pose.fp_view = player.camera.global_basis
	var striking := player.camera_controller.first_person and state == State.ATTACK and not _working
	pose.fp_reach = move_toward(pose.fp_reach, 1.0 if striking else 0.0, delta / FP_REACH_BLEND)
	if data != null:
		pose.fp_reach_both = data.two_handed
		pose.fp_blade_mid = (data.blade_start + data.reach) * 0.5 if data.reach > 0.0 else 0.3
	var support := data != null and data.two_handed and pose.grip_right and not cripple.active() \
		and state in [State.IDLE, State.ATTACK, State.GUARD] and _shield_arm() \
		and not player.movement.is_swimming and not player.climb.is_active()
	pose.two_hand_grip = move_toward(pose.two_hand_grip, 1.0 if support else 0.0, delta * 12.0)
	pose.draw = _draw
	pose.release = clampf(_release_t, 0.0, 1.0) if _release_t >= 0.0 else 0.0
	pose.throw.draw = _draw
	pose.throw.throw_t = _release_t
	# Con animación (arco, lanza) el modificador solo inclina el tronco hacia el blanco; sin
	# ella (tirachinas) pone también los brazos por IK.
	pose.aim_arms_ik = not (data != null and ((data.weapon_type == ItemData.WeaponType.BOW and _mixamo(&"bow"))
		or (data.throwable and _mixamo(&"throw"))))
	pose.upper_hips_yaw = _anim_hips_yaw(_act["upper"].anim, _act["upper"].time) if _act["upper"].active else NAN
	if data != null:
		match data.weapon_type:
			ItemData.WeaponType.BOW:
				pose.aim_style = &"bow"
			ItemData.WeaponType.SLINGSHOT:
				pose.aim_style = &"sling"
			_:
				pose.aim_style = &"throw"
	var cam_aim := 1.0 if state == State.AIM and (_aim_held or _draw > 0.2) else 0.0
	player.camera_controller.aim_target = cam_aim
	player.camera_controller.aim_zoom = _draw


# ---------------------------------------------------------------------------------------------
# Golpes recibidos


func _on_hit_received(info: DamageInfo, applied: float) -> void:
	if state == State.DEAD:
		return
	if info.source is NPCController:
		_last_attacker = info.source
		_last_attacker_time = Time.get_ticks_msec() / 1000.0
	var up := -player.gravity_direction.normalized()
	if info.guarded == Guard.Result.BLOCKED:
		# Lo que pasa a través de la guardia: duele, pero ni tambalea ni arranca un quejido salvo
		# que sea mucho.
		hud.flash_damage(clampf(applied / 40.0, 0.15, 0.6))
		if applied >= 12.0:
			CombatFx.play(voice(&"player_hurt"), player.global_position)
		return
	var push_dir := _flat(info.direction)
	_last_hit_push = push_dir * clampf(35.0 + applied * 1.2 + info.poise * 0.8, 35.0, 110.0) + up * 8.0
	var strength := clampf(0.65 + applied / 36.0, 0.75, 1.2)
	hit_react.flinch(info.direction, up, strength * (0.55 if player.camera_controller.first_person else 1.0))
	hit_react.hold_impact(0.10)
	hit_react.flash(info.point, CombatFx.HIT_RED)
	CombatFx.contact(player, info, CombatFx.HIT_RED, strength)
	player.camera_controller.impact(push_dir, strength * 1.4)
	player.camera_controller.add_shake(clampf(applied / 90.0, 0.06, 0.28))
	hud.flash_damage(clampf(applied / 30.0, 0.52, 1.0))
	CombatFx.play(voice(&"player_hurt"), player.global_position)
	if player.health_component.health - applied <= 0.0:
		return
	# Los golpes pesados y los de dos manos aguantan mientras se descargan (hyperarmor). Con la
	# guardia rota ya se tambalea (_on_guard_broken).
	var poise := PLAYER_POISE + (player.progression.poise_bonus() if player.progression != null else 0.0)
	if info.poise >= poise + _attack_armor() and state != State.DODGE \
			and info.guarded != Guard.Result.BROKEN:
		_start_stagger(info)
	elif state != State.STAGGER and state != State.DODGE and _attack_armor() <= 0.0:
		hit_react.recoil(info, clampf(0.14 + info.knockback * 0.32, 0.18, 0.46))


## Sin la mano que lo sostiene, el arma vuelve al inventario: el arco y el tirachinas se tensan con
## la derecha, y las armas a dos manos necesitan las dos.
func _on_limb_lost(zone: StringName, _cut: Dictionary) -> void:
	player.camera_controller.add_shake(0.45)
	hud.flash_damage(1.0)
	_update_shield_visibility()
	if state == State.GUARD and _guard_item() == null:
		_set_state(State.IDLE)
	var data := weapon()
	if data == null:
		return
	if zone == &"right_arm" or (zone == &"left_arm" and (data.is_left_handed() or data.two_handed)):
		player._unequip_right_hand()
		player.inventory.inventory_changed.emit()


## Romperse algo se nota: sacudida, destello y quejido.
func _on_status_applied(effect: StatusEffect) -> void:
	if not effect.data.impairs_zone:
		return
	player.camera_controller.add_shake(0.35)
	hud.flash_damage(0.8)
	CombatFx.play(voice(&"player_hurt"), player.global_position)


func _start_stagger(info: DamageInfo) -> void:
	_abort_attack()
	if state == State.AIM:
		_end_aim(true)
	var push := _flat(info.direction)
	if push == Vector3.ZERO:
		push = -_body_forward()
	_knock = push * maxf(info.knockback, 1.2) / (_stagger_time() * 0.5)
	_act_stop("upper")
	_set_state(State.STAGGER)
	if _mixamo(&"hit_react"):
		_act_play("full", &"hit_react", HIT_ANIM_SPEED)
	else:
		# Trastabilla hacia donde empuja el golpe (BodyMotion.STAGGER): lo que recorre el cuerpo
		# con la velocidad de _update_stagger, para que los pies apoyados no patinen.
		_start_body_motion(BodyMotion.STAGGER, BodyMotion.stagger_travel, push,
			_knock.length() * _stagger_time() * (1.0 / 1.8 - 0.9 / (1.8 * 1.8)), clampf(info.poise / 40.0, 0.6, 1.3))


func _update_stagger(delta: float) -> void:
	_t += delta
	var x := clampf(_t / _stagger_time(), 0.0, 1.0)
	_motion_h = _knock * maxf(0.0, 1.0 - x * 1.8)
	if pose.motion_x >= 0.0:
		pose.motion_x = x
	if _t >= _stagger_time():
		_act_stop("full")
		pose.motion_x = -1.0
		_set_state(State.IDLE)


## Arranca un movimiento de cuerpo entero de BodyMotion. [push] en mundo.
func _start_body_motion(motion: Dictionary, travel: Callable, push: Vector3, distance: float, power: float) -> void:
	pose.motion = motion
	pose.motion_travel = travel
	pose.motion_push = (player.player_model.global_basis.inverse() * push).normalized()
	pose.motion_distance = distance
	pose.motion_power = power
	pose.motion_left_first = not pose.motion_left_first
	pose.motion_x = 0.0


# ---------------------------------------------------------------------------------------------
# Muerte y reaparición


func _on_died() -> void:
	if state == State.DEAD:
		return
	_abort_attack()
	_end_aim()
	_clear_counter()
	hit_react.reset()
	# El escudo va con la pose, y el muñeco de trapo no la sigue: fuera hasta reaparecer.
	_guard_held = false
	if _shield_node != null and is_instance_valid(_shield_node):
		_shield_node.visible = false
		pose.shield_on = false
	release_lock()
	hurtbox.set_enabled(false)
	_set_state(State.DEAD)
	_death_time = 0.0
	_death_pool = false
	_act_stop("upper")
	if _mixamo(&"death"):
		_act_play("full", &"death", DEATH_ANIM_SPEED, 0.0, true)
	else:
		# Cae como un muñeco desde la pose que tenga, empujado por el golpe que lo mata.
		player.player_model.transform = Transform3D.IDENTITY
		ragdoll.gravity = player.gravity_direction.normalized() * (player.planet.gravity_strength if player.planet else 9.8)
		ragdoll.skip_bones = body_damage.dismemberment.lost_bone_names()
		ragdoll.start(player.velocity, _last_hit_push)
	if _foot_ik:
		_foot_ik.influence = 0.0
	if _look_ik:
		_look_ik.active = false
	var killer := _devourer()
	if killer != null:
		devouring.start(killer)
	# Si se lo van a comer aún no muere: grita, y el estertor llega mientras se lo comen.
	CombatFx.play(voice(&"player_agony" if devouring.is_active() else &"player_death"), player.global_position)
	player.leave_death_loot()


## La fiera que lo ha matado, si come carne y sigue ahí para comérselo: la última criatura que le ha
## herido, hace menos de KILLER_MEMORY, viva y a menos de KILLER_RANGE. Si no, null.
func _devourer() -> NPCController:
	if not is_instance_valid(_last_attacker) \
			or Time.get_ticks_msec() / 1000.0 - _last_attacker_time > KILLER_MEMORY:
		return null
	var npc := _last_attacker as NPCController
	if npc == null or not npc.active or npc.is_dead or npc.feed_profile() == null \
			or npc.global_position.distance_to(player.global_position) > KILLER_RANGE:
		return null
	return npc


func _update_dead(delta: float) -> void:
	_death_time += delta
	if not _death_pool and _death_time >= DEATH_POOL_DELAY:
		_death_pool = true
		var at := ragdoll.center() if ragdoll.is_running() else player.global_position
		var gravity: Vector3 = player.gravity_direction.normalized() * (player.planet.gravity_strength if player.planet else 9.8)
		BloodPool.spawn(player, at, gravity, randf_range(DEATH_POOL_SIZE.x, DEATH_POOL_SIZE.y),
				DEATH_POOL_GROW, player.collision_mask)
	_t += delta
	if ragdoll.is_running():
		# El cuerpo físico (y con él la cámara) sigue al muñeco si rueda ladera abajo.
		var up := -player.gravity_direction.normalized()
		var to := ragdoll.center() - player.global_position
		to -= up * to.dot(up)
		_motion_h = to.limit_length(1.0) * 5.0 if to.length() > 0.3 else Vector3.ZERO
	if devouring.is_active():
		# El cartel sale al acabar de comérselo; saltar (jump) lo acaba ya y reaparece.
		if devouring.is_over() and not hud.is_death_shown():
			hud.show_death()
		if _respawning:
			return
		# Recién muerto no: el salto que se estaba dando no cuenta.
		if player.input_enabled and _death_time >= SKIP_AFTER and Input.is_action_just_pressed(&"jump"):
			_respawn()
		elif devouring.is_over() and devouring.over_time() >= DEVOURED_RESPAWN_DELAY:
			_respawn()
		return
	if _death_time >= DEATH_SCREEN_DELAY and not hud.is_death_shown():
		hud.show_death()
	if _death_time >= RESPAWN_DELAY and not _respawning:
		_respawn()


## Vuelve al último lecho usado (o al inicio de la partida si ya no está) con la
## vida y el aguante llenos, y calma a las criaturas que venían a por él.
func _respawn() -> void:
	if _respawning:
		return
	_respawn_version += 1
	var version := _respawn_version
	_respawning = true
	await hud.fade_to_black(0.9)
	if version != _respawn_version:
		return
	# Devorado: a oscuras se acaba lo que faltara y los restos se quedan donde están.
	await devouring.release()
	if version != _respawn_version:
		return
	player._clear_visual_equipment()
	_last_attacker = null
	var xform := _respawn_transform()
	player.input_enabled = false
	player.global_transform = xform
	player.velocity = Vector3.ZERO
	player.movement.velocity = Vector3.ZERO
	player.movement.gravity_velocity = 0.0
	player.movement.is_falling = false
	player.movement.is_jumping = false
	player.reset_physics_interpolation()
	ragdoll.stop()
	player.player_model.transform = Transform3D.IDENTITY
	_act_stop("full")
	_act_stop("upper")
	player.health_component.revive()
	stamina.refill()
	body_damage.restore()
	status.restore()
	if player.needs != null:
		player.needs.refill()
	pose.death = 0.0
	pose.tuck = 0.0
	hurtbox.set_enabled(true)
	if _foot_ik:
		_foot_ik.influence = 1.0
	if _look_ik:
		_look_ik.active = true
	_calm_hostiles()
	hud.hide_death()
	player.update_nearest_planet()
	if player.planet:
		player.gravity_direction = player.planet.get_gravity_direction(player.global_position)
		player.up_direction = -player.gravity_direction
	# Como al activar al jugador: esperar a que el suelo de destino tenga colisión.
	var confirmations := 0
	var waited := 0.0
	while confirmations < 3 and waited < 15.0:
		await get_tree().create_timer(0.1).timeout
		if version != _respawn_version:
			return
		waited += 0.1
		confirmations = confirmations + 1 if player.is_ground_ready() else 0
	_set_state(State.IDLE)
	_update_shield_visibility()
	player.input_enabled = true
	_respawning = false
	await hud.fade_from_black(1.2)


## Al cargar una partida: fuera de cualquier golpe, esquiva o muerte, y con todo lleno.
func on_restored() -> void:
	hit_react.reset()
	_clear_counter()
	_respawn_version += 1
	hud.cancel_fade()
	devouring.cancel()
	_last_attacker = null
	_abort_attack()
	_move = {}
	_act_stop("full")
	_act_stop("upper")
	_end_aim()
	release_lock()
	if player.health_component.is_dead:
		player.health_component.revive()
	stamina.refill()
	body_damage.restore()
	status.restore()
	if player.needs != null:
		player.needs.refill()
	hurtbox.set_enabled(true)
	ragdoll.stop()
	pose.death = 0.0
	pose.tuck = 0.0
	player.player_model.transform = Transform3D.IDENTITY
	if _foot_ik:
		_foot_ik.influence = 1.0
	if _look_ik:
		_look_ik.active = true
	hud.hide_death()
	_respawning = false
	_set_state(State.IDLE)


func _respawn_transform() -> Transform3D:
	var bed := Bedroll.find_by_id(get_tree(), respawn_bed_id)
	if bed != null:
		return bed.respawn_transform()
	var fo := get_tree().get_first_node_in_group("floating_origin_manager") as FloatingOrigin
	if _spawn_canonical != null:
		return Transform3D(_spawn_basis, fo.from_canonical(_spawn_canonical) if fo != null else _spawn_canonical)
	return player.global_transform


func get_respawn_data() -> Dictionary:
	var data := {"bed_id": respawn_bed_id}
	if _spawn_canonical != null:
		data["start"] = DroppedItem.VisualState.encode(Transform3D(_spawn_basis, _spawn_canonical))
	return data


func restore_respawn_data(data: Dictionary) -> void:
	respawn_bed_id = str(data.get("bed_id", ""))
	var start: Variant = DroppedItem.VisualState.decode(data.start) if data.has("start") else null
	var fo := get_tree().get_first_node_in_group("floating_origin_manager") as FloatingOrigin
	# Partidas antiguas: la posición cargada es el único punto de inicio conocido.
	_spawn_canonical = start.origin if start is Transform3D else (
		fo.to_canonical(player.global_position) if fo != null else player.global_position)
	_spawn_basis = start.basis if start is Transform3D else player.global_basis.orthonormalized()


## Guarda dónde empezó a jugar, para reaparecer ahí cuando no quede un lecho válido.
func _record_spawn() -> void:
	if _spawn_canonical != null or not player.input_enabled or not player.is_on_floor():
		return
	var fo := get_tree().get_first_node_in_group("floating_origin_manager") as FloatingOrigin
	_spawn_canonical = fo.to_canonical(player.global_position) if fo != null else player.global_position
	_spawn_basis = player.global_basis.orthonormalized()


func _calm_hostiles() -> void:
	for node in get_tree().get_nodes_in_group("npc"):
		var npc := node as NPCController
		if npc == null or npc.is_dead or npc.ai_controller == null:
			continue
		if npc.ai_controller.target != player:
			continue
		npc.ai_controller.target = null
		if npc.perception:
			npc.perception.forget()
		npc.ai_controller.transition_to(npc.initial_ai_state)
		if npc.health_component and not npc.health_component.is_dead:
			npc.health_component.revive()


# ---------------------------------------------------------------------------------------------
# Objetivo fijado


func lock_on() -> void:
	_targeting.lock_on()


func release_lock() -> void:
	_targeting.release()


func _lock_point(target: Node3D) -> Vector3:
	return _targeting.point_for(target)


func _lock_velocity(target: Node3D) -> Vector3:
	return _targeting.velocity_of(target)


func _lockable(target: Node) -> bool:
	return _targeting.is_lockable(target)


# ---------------------------------------------------------------------------------------------
# Límites al movimiento y visual del cuerpo


func _update_limits(delta: float, input_dir: Vector3) -> void:
	var movement: Movement = player.movement
	# Libre para moverse a su aire: sin hacer nada, o golpeando en marcha.
	var free := state == State.IDLE or (state == State.ATTACK and _on_the_run)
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
	if pose.motion_x >= 0.0 or (state == State.ATTACK and not _on_the_run):
		player.current_animation = player.equiped_weapon.idle_animation if player.right_hand_equipped \
			else AnimationController.Anim.IDLE
	_update_body_visual()


## Hombro sobre el que rueda: alterna en cada voltereta (y según hacia qué lado se rueda).
var _roll_mirror: bool = false
var _roll_ground_normal: Vector3 = Vector3.UP
var _roll_ground_offset: float = 0.0


## Suelo bajo el cuerpo durante la voltereta, en su espacio local: en una ladera el ovillo se
## apoya en ella y no en el plano horizontal de los pies. Suavizado para que las irregularidades
## del terreno no hagan temblar el cuerpo.
func _update_roll_ground() -> void:
	var up := -player.gravity_direction.normalized()
	var from := player.global_position + up * 1.0
	var query := PhysicsRayQueryParameters3D.create(from, from - up * 3.0)
	query.collision_mask = player.collision_mask
	query.exclude = [player.get_rid()]
	var hit := player.get_world_3d().direct_space_state.intersect_ray(query)
	var normal := Vector3.UP
	var offset := 0.0
	if not hit.is_empty():
		normal = (player.global_basis.inverse() * (hit.normal as Vector3)).normalized()
		if normal.y < 0.5:
			normal = Vector3.UP
		offset = normal.dot(player.to_local(hit.position))
	_roll_ground_normal = _roll_ground_normal.lerp(normal, 0.35).normalized()
	_roll_ground_offset = lerpf(_roll_ground_offset, offset, 0.35)


## IK de pies y mirada: fuera mientras rueda (el de pies intentaría clavar los pies al suelo en
## plena vuelta y el de mirada giraría la cabeza hacia la cámara); vuelven suaves al terminar.
func _set_body_ik(target: float) -> void:
	if _foot_ik:
		_foot_ik.influence = target if target <= 0.0 else move_toward(_foot_ik.influence, target, 0.12)
	if _look_ik:
		_look_ik.active = target > 0.0


## Giro y ovillo de la voltereta y vuelco al morir, sobre PlayerModel (el cuerpo físico no gira).
func _update_body_visual() -> void:
	var model: Node3D = player.player_model
	var animated := false
	match state:
		State.DODGE:
			animated = _mixamo(&"roll") if _dodge_roll else _mixamo(&"dodge_back")
		State.DEAD:
			animated = _mixamo(&"death")
		State.STAGGER:
			animated = _mixamo(&"hit_react")
	if animated:
		# La pose la pone la animación de Mixamo; aquí solo se evita que se hunda en una ladera
		# (el cuerpo sube lo justo para que su punto más bajo quede sobre el suelo real).
		pose.sample_contacts = true
		pose.tuck = 0.0
		pose.roll_x = -1.0
		pose.death = 0.0
		var sample: Dictionary = pose.contact_sample
		var lift := 0.0
		if not sample.is_empty():
			_update_roll_ground()
			lift = RollMotion.ground_lift(sample.points, sample.radii, _roll_ground_normal, _roll_ground_offset)
		var current := model.transform.origin.y
		model.transform = Transform3D(Basis.IDENTITY, Vector3(0, lerpf(current, lift, 0.5), 0))
		if state != State.STAGGER:
			_set_body_ik(0.0)
		return
	match state:
		State.DODGE:
			var x := clampf(_t / _dodge_time(), 0.0, 1.0)
			if _dodge_roll:
				# Posturas clave, vuelta en diagonal y apoyo en el suelo (RollMotion). Los huesos
				# de contacto los mide CombatPose ya encogidos.
				pose.sample_contacts = true
				pose.tuck = 0.0
				pose.roll_x = x
				pose.roll_mirror = _roll_mirror
				var sample: Dictionary = pose.contact_sample
				if not sample.is_empty():
					_update_roll_ground()
					model.transform = RollMotion.model_transform(x, sample.points, sample.radii,
						sample.pivot, _roll_ground_normal, _roll_ground_offset, _roll_mirror)
				_set_body_ik(0.0)
			else:
				# Paso atrás: lo pone entero BodyMotion.BACKSTEP en CombatPose.
				pose.tuck = 0.0
				model.transform = Transform3D.IDENTITY
		State.DEAD:
			if ragdoll.is_running():
				pose.death = 0.0
				pose.tuck = 0.0
				return
			var x := clampf(_death_time / 0.75, 0.0, 1.0)
			# Cae hacia atrás con un pequeño rebote al dar en el suelo.
			var fall := x * x
			if x >= 1.0:
				fall = 1.0 + 0.04 * sin(minf((_death_time - 0.75) / 0.25, 1.0) * PI)
			var angle := deg_to_rad(-86.0) * fall
			var pivot := Vector3(0, 0.0, -0.12)
			var basis := Basis(Vector3.RIGHT, angle)
			model.transform = Transform3D(basis, pivot - basis * pivot + Vector3(0, 0.14 * x, 0))
			pose.death = smoothstep(0.2, 1.0, x)
			pose.tuck = 0.0
		_:
			pose.sample_contacts = false
			pose.roll_x = -1.0
			pose.tuck = 0.0
			if state != State.DEAD:
				var air: Vector2 = _move.get("air", Vector2.ZERO)
				var time := _act_time(_attack_slot)
				var jumping_attack := state == State.ATTACK and not _on_the_run and air.y > air.x \
					and time >= air.x and time <= air.y
				_set_body_ik(0.0 if jumping_attack else 1.0)
			# Apuntando con el arco sin moverse, el cuerpo se pone de perfil (los pies con él);
			# andando vuelve de frente y el giro lo hace solo el tronco.
			var data := weapon()
			var target := 0.0
			var aim_stance := 0.0
			if state == State.AIM and data != null:
				if data.weapon_type == ItemData.WeaponType.BOW and not _mixamo(&"bow"):
					aim_stance = BOW_STANCE_YAW
				elif data.throwable and not _mixamo(&"throw"):
					aim_stance = THROW_STANCE_YAW
			if aim_stance != 0.0:
				var up := -player.gravity_direction.normalized()
				var h_speed := (player.velocity - up * player.velocity.dot(up)).length()
				target = aim_stance * _aim_weight * (1.0 - clampf(h_speed / 1.5, 0.0, 1.0))
				# En cuesta, girar los pies deja uno muy por encima del otro: se gira menos.
				if player.is_on_floor():
					var slope := rad_to_deg(player.get_floor_normal().angle_to(up))
					target *= 1.0 - smoothstep(8.0, 22.0, slope)
			_stance_yaw = move_toward(_stance_yaw, target, 240.0 * get_physics_process_delta_time())
			# Recién soltado de una pared, PlayerModel lo sigue colocando la escalada.
			if not player.movement.is_swimming and not player.climb.holds_model():
				var want := Transform3D.IDENTITY
				if absf(_stance_yaw) > 0.01:
					want = Transform3D(Basis(Vector3.UP, deg_to_rad(_stance_yaw)), Vector3.ZERO)
				if model.transform != want:
					model.transform = want
			return
	_stance_yaw = 0.0
