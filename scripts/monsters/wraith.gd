class_name Wraith
extends NPCController

## El espectro de tres ojos (Three Eyed Wraith): vive en las cuevas, en grupos de 3 a 5. Es una fiera
## más (CombatState con su perfil, Perception, Devouring si mata a alguien), con lo que las demás no
## tienen:
##   - La mirada de las palmas (ataque "gaze"): alza las manos con los ojos que tiene en ellas hacia su
##     presa y, mientras las sostiene, la deja paralizada. Al jugador le quita cordura (AbyssStare, con
##     la sangría de stare_drain: mucho menos que Cthulhu) y puede apartar la vista o taparse los ojos;
##     a un compañero lo deja quieto e indefenso (Companion.transfix). Los demás espectros aprovechan
##     (CombatRead "transfixed"). Si le hieren y se tambalea, o muere, suelta la mirada. Después de una
##     mirada, ningún otro mira a esa misma presa hasta pasados GAZE_GAP s.
##   - El fuego lo aparta: con la antorcha alzada (PlayerController.torch_ward), nada entra en el
##     círculo de luz (_steer): quien está dentro sale y quien llega lo rodea por el borde. A quien
##     está dentro no lo ataca ni lo mira.
##   - Trepa por las paredes y el techo: mientras se agarra, su gravedad es la de la superficie
##     (_gravity_here) y anda por ella como por el suelo, con la misma IA. Los trepadores del grupo
##     (CLIMBER_SHARE) buscan pared cuando su presa está lejos y van al techo sobre ella; cualquiera
##     sube si tiene la pared delante y la presa por encima. Desde arriba se deja caer sobre ella
##     (_drop_onto: el ataque drop, con su chillido). Se suelta al llegar al suelo, si le hieren en el
##     techo o pasado CLIMB_TIME, y sin daño por la caída.
##   - Los ojos le brillan en la oscuridad (los de la cara y los de las palmas: una máscara de emisión
##     sacada de la textura), más durante la mirada; se apagan al morir.
##   - Voz propia (audio/monsters/wraith, tools/audio/build_wraith_sounds.py): estertor, bufido,
##     chillido, quejido, muerte y los chasquidos de cuando trepa.
##
## Clips (models/monsters/three_eyed_wraith/three_eyed_wraith.glb): idle, stalk, run, claw_left,
## claw_right, pounce, palm_gaze, feed y climb_up/down/left/right. Aquí se prolonga palm_gaze
## para sacar gaze, se recorta pounce para sacar drop y se genera death. Los modelos antiguos sin
## feed conservan el ciclo provisional. Al salto (pounce) se le quita el avance de la raíz: lo hace
## el cuerpo (el lunge del ataque); el arco hacia arriba se queda. Al drop, también el arco: cae el
## cuerpo. Trepando suena climb_up (el hueco swim del árbol): siempre mira hacia donde va.

const WRAITH_GROUP := &"wraith"
const SCENE_PATH := "res://scenes/monsters/Wraith.tscn"
const LOOPS: Array[StringName] = [&"idle", &"stalk", &"run", &"climb_up", &"climb_down", &"climb_left",
	&"climb_right", &"feed"]

## La mirada prolonga el tramo de palm_gaze con los ojos de las palmas al frente.
const GAZE_ID := &"gaze"
const GAZE_CLIP := &"gaze"
const GAZE_SPLIT := 1.3
const GAZE_STRETCH_END := 2.4
const GAZE_HOLD := 3.4
## Tramo del clip gaze (s) con las palmas hacia la presa: lo que dura la parálisis.
const GAZE_FROM := 1.05
const GAZE_TO := 2.75 + GAZE_HOLD
## Cordura por segundo mirándole de lleno y con la vista apartada (AbyssStare.stare_drain): de lleno
## toda la mirada (~5 s) quita ~30 %; apartando la vista, casi nada.
const GAZE_DRAIN := Vector2(0.06, 0.005)
## Tras una mirada, lo que tarda otro espectro en poder mirar a la misma presa (s).
const GAZE_GAP := 7.0
## Cada cuánto mira si sus palmas ven a la presa (s).
const SIGHT_EVERY := 0.2

## Ciclo de reserva para modelos sin feed: pounce en FEED_POSE s con un descenso de FEED_DIP grados.
const FEED_POSE := 0.4
const FEED_LEN := 1.6
const FEED_DIP := 28.0
## Eje (marco del hueso Chest) sobre el que baja el pecho al comer.
const FEED_AXIS := Vector3.RIGHT

## Muerte de reserva: se cae de lado girando la raíz.
const DEATH_TIME := 0.9
const DEATH_TILT := 86.0

## Fuego: margen (m) fuera del círculo de luz donde se queda, y a qué velocidad sale de dentro.
const WARD_MARGIN := 0.8
const WARD_FLEE_SPEED := 6.5
## Un siseo, como mucho cada tanto (s), al toparse con la luz.
const WARD_HISS_EVERY := 3.0

## Trepar. Parte del grupo que va por paredes y techo cuando la presa está lejos (los demás solo suben
## si tienen la pared delante y la presa por encima).
const CLIMBER_SHARE := 0.6
const CLIMB_SPEED := 2.6
## Distancia a la presa (m) en la que un trepador busca pared.
const CLIMB_DISTANCE := Vector2(7.0, 35.0)
## Alcance de la búsqueda de pared (m), cada cuánto (s) y cuánto la persigue antes de rendirse (s).
const WALL_SEARCH := 9.0
const WALL_SEARCH_EVERY := 0.5
const WALL_GOAL_TIME := 4.0
## A cuánto de la pared (m, en el plano del suelo) se agarra.
const ATTACH_DISTANCE := 1.0
## Pared: la normal casi horizontal (|normal·arriba| por debajo). Suelo: la normal casi vertical.
const STEEP_DOT := 0.5
const FLOOR_DOT := 0.75
## Con la presa más alta que esto (m), sube por la pared que tenga delante.
const CLIMB_RISE := 1.5
## Trepando apunta a tantos m por encima de su presa: en la pared casi todo es subir, así que llega al
## techo, y en el techo lo vertical no cuenta y va derecho sobre ella.
const CEILING_AIM := 40.0
## Lo que aguanta agarrado (s) y lo que espera en el suelo antes de volver a subir (s).
const CLIMB_TIME := 14.0
const CLIMB_REST := Vector2(5.0, 9.0)
## Lo deprisa que se endereza al agarrarse y al soltarse (veces por segundo).
const ALIGN_RATE := 10.0
const REALIGN_TIME := 1.0
## Se deja caer sobre la presa si la tiene a menos de DROP_REACH m en horizontal (más medio metro
## por metro de altura) y está al menos DROP_MIN_HEIGHT m más arriba.
const DROP_REACH := 4.5
const DROP_MIN_HEIGHT := 1.6
const DROP_CHECK_EVERY := 0.25
## Lo que tarda la caída (s): de la distancia, entre estos.
const DROP_TIME := Vector2(0.35, 0.75)
const DROP_ATTACK := preload("res://data/fauna/combat/attacks/wraith_drop.tres")
## El clip drop: pounce desde aquí (s), con las garras ya por delante.
const DROP_CLIP := &"drop"
const DROP_FROM := 0.8
## Sin daño por caer al soltarse (ms).
const FALL_GRACE_MS := 3000
## Chasquidos trepando, cada tanto (s).
const CRAWL_EVERY := Vector2(1.2, 2.6)

## Ojos: la máscara de emisión (los ojos rojos de la textura) y lo que brillan.
const EYE_MASK := preload("res://models/monsters/three_eyed_wraith/three_eyed_wraith_eyes.png")
const EYE_COLOR := Color(1.0, 0.1, 0.03)
const EYE_GLOW := 2.5
const EYE_GAZE_GLOW := 10.0
## Lo que tardan en encenderse del todo y en apagarse al morir (energía por segundo).
const EYE_RISE := 20.0
const EYE_FADE := 1.5

const MODEL := preload("res://models/monsters/three_eyed_wraith/three_eyed_wraith.glb")

## Presa (instance_id) → msec desde el que se la puede volver a mirar.
static var _gaze_free_at: Dictionary = {}

## Para AbyssStare: si sus palmas ven a la presa (nada en medio).
var target_visible := true

var _combat: CreatureCombatState
var _skel: Skeleton3D
## Los ojos de las manos: entre el hueso de la palma (en la muñeca) y el nacimiento del dedo corazón.
var _palm_l := -1
var _palm_r := -1
var _finger_l := -1
var _finger_r := -1
## A quién tiene paralizado ahora la mirada (el jugador o un compañero), o null.
var _victim: Node3D
var _sight_clock := 0.0
var _hiss_left := 0.0

## Si va por paredes y techo cuando la presa está lejos (se sortea al nacer).
var climber := false
var _climbing := false
## La normal de la superficie a la que se agarra (su arriba mientras trepa).
var _surface_up := Vector3.ZERO
## La pared que busca (punto y normal) y lo que le queda para llegar.
var _wall_goal := Vector3.INF
var _wall_normal := Vector3.ZERO
var _wall_goal_left := 0.0
var _wall_search_clock := 0.0
var _climb_left := 0.0
var _climb_rest := 0.0
var _realign_left := 0.0
var _drop_clock := 0.0
## La caída sobre la presa: su velocidad (con la gravedad del planeta) y lo que le queda.
var _leap_velocity := Vector3.ZERO
var _leap_left := 0.0
var _leap_time := 0.0
var _crawl_clock := 0.0
var _eye_material: StandardMaterial3D
var _eye_glow := 0.0


## Los clips de [player], listos: los ciclos en bucle, el salto sin avance de raíz y los hechos aquí.
## Las animaciones del modelo las comparten todos los espectros: lo hecho una vez ya está.
static func prepare_clips(player: AnimationPlayer, skel: Skeleton3D) -> void:
	var library := player.get_animation_library(&"")
	if library == null:
		return
	var pounce := player.get_animation(&"pounce")
	if pounce != null:
		if not pounce.has_meta(&"wraith_advance_stripped"):
			_strip_root_advance(pounce)
			pounce.set_meta(&"wraith_advance_stripped", true)
		if not player.has_animation(&"feed"):
			library.add_animation(&"feed", _make_feed(pounce, skel))
		if not player.has_animation(DROP_CLIP):
			library.add_animation(DROP_CLIP, _make_drop(pounce))
	var gaze := player.get_animation(&"palm_gaze")
	if gaze != null and not player.has_animation(GAZE_CLIP):
		library.add_animation(GAZE_CLIP, _make_gaze(gaze))
	if not player.has_animation(&"death"):
		var death := _make_death(player, skel)
		if death != null:
			library.add_animation(&"death", death)
	for clip in LOOPS:
		var animation := player.get_animation(clip)
		if animation != null:
			animation.loop_mode = Animation.LOOP_LINEAR


## El salto sube y avanza la raíz (2,35 m arriba, 1,85 adelante): el avance lo hace el cuerpo.
static func _strip_root_advance(anim: Animation) -> void:
	for track in anim.get_track_count():
		if anim.track_get_type(track) != Animation.TYPE_POSITION_3D \
				or String(anim.track_get_path(track).get_subname(0)) != "Root":
			continue
		for key in anim.track_get_key_count(track):
			var value: Vector3 = anim.track_get_key_value(track, key)
			anim.track_set_key_value(track, key, Vector3(value.x, value.y, 0.0))


## pounce desde DROP_FROM, con el tiempo desde 0 y la raíz quieta donde empieza el salto: la caída
## la hace el cuerpo.
static func _make_drop(pounce: Animation) -> Animation:
	var anim := Animation.new()
	anim.length = maxf(pounce.length - DROP_FROM, 0.1)
	for track in pounce.get_track_count():
		var t := anim.add_track(pounce.track_get_type(track))
		anim.track_set_path(t, pounce.track_get_path(track))
		anim.track_set_interpolation_type(t, pounce.track_get_interpolation_type(track))
		var is_root := pounce.track_get_type(track) == Animation.TYPE_POSITION_3D \
			and String(pounce.track_get_path(track).get_subname(0)) == "Root"
		if is_root:
			var still: Variant = _sample(pounce, track, 0.0)
			anim.track_insert_key(t, 0.0, still)
			anim.track_insert_key(t, anim.length, still)
			continue
		var start: Variant = _sample(pounce, track, DROP_FROM)
		if start != null:
			anim.track_insert_key(t, 0.0, start)
		for key in pounce.track_get_key_count(track):
			var time := pounce.track_get_key_time(track, key)
			if time > DROP_FROM:
				anim.track_insert_key(t, time - DROP_FROM, pounce.track_get_key_value(track, key),
					pounce.track_get_key_transition(track, key))
	return anim


## Alarga el gesto sostenido y sus ajustes de postura durante GAZE_HOLD s.
static func _make_gaze(source: Animation) -> Animation:
	var anim := Animation.new()
	anim.length = source.length + GAZE_HOLD
	for track in source.get_track_count():
		var t := anim.add_track(source.track_get_type(track))
		anim.track_set_path(t, source.track_get_path(track))
		anim.track_set_interpolation_type(t, source.track_get_interpolation_type(track))
		for key in source.track_get_key_count(track):
			var time := source.track_get_key_time(track, key)
			var delay := GAZE_HOLD * smoothstep(GAZE_SPLIT, GAZE_STRETCH_END, time)
			anim.track_insert_key(t, time + delay, source.track_get_key_value(track, key),
				source.track_get_key_transition(track, key))
		# Conserva el instante de entrada y salida aunque una pista tenga pocas claves.
		var start: Variant = _sample(source, track, GAZE_SPLIT)
		var finish: Variant = _sample(source, track, GAZE_STRETCH_END)
		if start != null and finish != null:
			anim.track_insert_key(t, GAZE_SPLIT, start)
			anim.track_insert_key(t, GAZE_STRETCH_END + GAZE_HOLD, finish)
	return anim


## Agachado como antes del salto (pounce en FEED_POSE) y el pecho bajando a la carne y volviendo.
static func _make_feed(pounce: Animation, skel: Skeleton3D) -> Animation:
	var anim := Animation.new()
	anim.length = FEED_LEN
	anim.loop_mode = Animation.LOOP_LINEAR
	for track in pounce.get_track_count():
		var type := pounce.track_get_type(track)
		var value: Variant = _sample(pounce, track, FEED_POSE)
		if value == null:
			continue
		var t := anim.add_track(type)
		anim.track_set_path(t, pounce.track_get_path(track))
		var bone := String(pounce.track_get_path(track).get_subname(0))
		if type == Animation.TYPE_ROTATION_3D and (bone == "Chest" or bone == "Neck"):
			var share := 1.0 if bone == "Chest" else 0.6
			var q: Quaternion = value
			var dip := q * Quaternion(FEED_AXIS, deg_to_rad(FEED_DIP * share))
			anim.track_insert_key(t, 0.0, q)
			anim.track_insert_key(t, 0.45, dip)
			anim.track_insert_key(t, 0.75, q.slerp(dip, 0.7))
			anim.track_insert_key(t, 1.05, dip)
			anim.track_insert_key(t, FEED_LEN, q)
		else:
			anim.track_insert_key(t, 0.0, value)
			anim.track_insert_key(t, FEED_LEN, value)
	if skel != null and skel.find_bone("Chest") < 0:
		push_warning("[Espectro] sin hueso Chest: comer no baja el pecho")
	return anim


## Se cae de lado: la raíz gira DEATH_TILT grados sobre la dirección en que mira.
static func _make_death(player: AnimationPlayer, skel: Skeleton3D) -> Animation:
	var root_node := player.get_node_or_null(player.root_node)
	if skel == null or root_node == null:
		return null
	var bone := skel.find_bone("Root")
	if bone < 0:
		return null
	var anim := Animation.new()
	anim.length = DEATH_TIME
	var track := anim.add_track(Animation.TYPE_ROTATION_3D)
	anim.track_set_path(track, NodePath(String(root_node.get_path_to(skel)) + ":Root"))
	var rest := skel.get_bone_rest(bone).basis.get_rotation_quaternion()
	for key: Vector2 in [Vector2(0.0, 0.0), Vector2(0.3, 0.22), Vector2(0.75, 1.03), Vector2(DEATH_TIME, 1.0)]:
		var tilt := Quaternion(Vector3.BACK, deg_to_rad(DEATH_TILT) * key.y)
		anim.rotation_track_insert_key(track, key.x, tilt * rest)
	return anim


static func _sample(anim: Animation, track: int, time: float) -> Variant:
	match anim.track_get_type(track):
		Animation.TYPE_POSITION_3D:
			return anim.position_track_interpolate(track, time)
		Animation.TYPE_ROTATION_3D:
			return anim.rotation_track_interpolate(track, time)
		Animation.TYPE_SCALE_3D:
			return anim.scale_track_interpolate(track, time)
	return null


func _ready() -> void:
	var player := _anim_player()
	_skel = get_skeleton()
	if player != null:
		prepare_clips(player, _skel)
	super._ready()
	add_to_group(WRAITH_GROUP)
	# Solo choca con el mundo, como los esbirros y los compañeros: en grupo, en una cueva estrecha, se
	# empujarían sin parar. El corro ya los reparte.
	collision_mask = PhysicsLayers.WORLD
	_combat = ai_controller.get_node_or_null(NodePath(detect_state)) as CreatureCombatState
	if animation_controller != null and animation_controller.animation_tree != null:
		animation_controller.animation_tree.active = true
	if _skel != null:
		_palm_l = _skel.find_bone("Palm.L")
		_palm_r = _skel.find_bone("Palm.R")
		_finger_l = _skel.find_bone("Middle.L")
		_finger_r = _skel.find_bone("Middle.R")
	climber = randf() < CLIMBER_SHARE
	_setup_eyes()


func _exit_tree() -> void:
	_release_victim()
	super._exit_tree()


func _anim_player() -> AnimationPlayer:
	var found := npc_model.find_children("*", "AnimationPlayer", true, false) if npc_model != null else []
	return found[0] as AnimationPlayer if not found.is_empty() else null


## Va a por [target] (el jugador o uno de sus compañeros).
func hunt(target: Node3D) -> void:
	if target == null or not is_instance_valid(target) or is_dead:
		return
	ai_controller.target = target
	ai_controller.transition_to(detect_state)


func _physics_step(delta: float) -> void:
	_hiss_left = maxf(0.0, _hiss_left - delta)
	if planet != null:
		_update_climb(delta)
	super._physics_step(delta)
	_update_gaze(delta)
	_update_eyes(delta)


# --- La mirada ------------------------------------------------------------------------------------

## Dónde están sus ojos (mundo): entre las dos palmas, o la cabeza si no hay esqueleto.
func eye_position() -> Vector3:
	if _skel == null or _palm_l < 0 or _palm_r < 0:
		return global_position + up_direction * 1.6
	var l := _bone_point(_palm_l)
	var r := _bone_point(_palm_r)
	if _finger_l >= 0 and _finger_r >= 0:
		l = l.lerp(_bone_point(_finger_l), 0.5)
		r = r.lerp(_bone_point(_finger_r), 0.5)
	return (l + r) * 0.5 + global_basis.z.normalized() * 0.06


func _bone_point(bone: int) -> Vector3:
	return _skel.global_transform * _skel.get_bone_global_pose(bone).origin


## Lo que quita de cordura por segundo mirándole de lleno (x) y con la vista apartada (y).
func stare_drain() -> Vector2:
	return GAZE_DRAIN


## Si está con la mirada puesta en alguien.
func is_gazing() -> bool:
	return _victim != null


func _gaze_time() -> float:
	if _combat == null or _combat.runner == null or ai_controller.get_current_state() != detect_state:
		return -1.0
	var attack := _combat.runner.attack
	return _combat.runner.time if attack != null and attack.id == GAZE_ID else -1.0


func _update_gaze(delta: float) -> void:
	var time := _gaze_time()
	if _victim != null:
		if is_dead or time < 0.0 or time >= GAZE_TO or not is_instance_valid(_victim) or _dead(_victim) \
				or _in_ward(_victim.global_position):
			_release_victim()
			return
		_sight_clock -= delta
		if _sight_clock <= 0.0:
			_sight_clock = SIGHT_EVERY
			target_visible = _sees(_victim)
		return
	if time < GAZE_FROM or time >= GAZE_TO or is_dead:
		return
	var target := ai_controller.target
	if target == null or not is_instance_valid(target) or not _may_gaze(target) or not _sees(target):
		return
	var seconds := GAZE_TO - time
	if target is PlayerController:
		var player := target as PlayerController
		if player.abyss_stare == null:
			return
		player.abyss_stare.begin(self, seconds)
	elif target is Companion:
		if not (target as Companion).transfix(self, seconds):
			return
	else:
		return
	_victim = target
	target_visible = true
	# Con la presa paralizada cede su turno: que entren otros dos (CombatDirector.MAX_TURNS).
	CombatDirector.release_turn(target, self)
	_sight_clock = SIGHT_EVERY
	_gaze_free_at[target.get_instance_id()] = Time.get_ticks_msec() + int((seconds + GAZE_GAP) * 1000.0)


func _release_victim() -> void:
	if _victim == null:
		return
	if is_instance_valid(_victim):
		if _victim is PlayerController and (_victim as PlayerController).abyss_stare != null:
			(_victim as PlayerController).abyss_stare.release_from(self)
		elif _victim is Companion:
			(_victim as Companion).release_transfix(self)
		# Se suelta antes de tiempo: la espera de los demás cuenta desde ahora.
		_gaze_free_at[_victim.get_instance_id()] = Time.get_ticks_msec() + int(GAZE_GAP * 1000.0)
	_victim = null


## Si puede empezar a mirar a [target]: el jugador o un compañero, fuera de la luz, sin que otro lo
## tenga ya paralizado ni lo haya soltado hace poco.
func _may_gaze(target: Node3D) -> bool:
	if not (target is PlayerController or target is Companion) or _dead(target):
		return false
	if target.has_method(&"is_transfixed") and target.is_transfixed():
		return false
	if Time.get_ticks_msec() < int(_gaze_free_at.get(target.get_instance_id(), 0)):
		return false
	return not _in_ward(target.global_position) and not _in_ward(global_position)


## Si de sus palmas a [target] (a sus ojos: la cámara del jugador, la cabeza de un compañero) no hay
## nada del mundo en medio.
func _sees(target: Node3D) -> bool:
	var to := target.global_position + up_direction * 1.55
	if target is PlayerController and (target as PlayerController).camera != null:
		to = (target as PlayerController).camera.global_position
	var query := PhysicsRayQueryParameters3D.create(eye_position(), to, PhysicsLayers.WORLD)
	query.exclude = [get_rid()]
	return get_world_3d().direct_space_state.intersect_ray(query).is_empty()


func _dead(node: Node3D) -> bool:
	var health := node.get_node_or_null("HealthComponent") as HealthComponent
	if health != null and health.is_dead:
		return true
	return node is Companion and ((node as Companion).dead or (node as Companion).is_down())


# --- Trepar -----------------------------------------------------------------------------------------

## Si está agarrado a una pared o al techo.
func is_climbing() -> bool:
	return _climbing


func _gravity_here() -> Vector3:
	if _climbing and not is_dead:
		return -_surface_up
	return super._gravity_here()


func _animation_for(anim: AnimationController.Anim) -> AnimationController.Anim:
	if not _climbing:
		return anim
	match anim:
		AnimationController.Anim.IDLE:
			return AnimationController.Anim.SWIM_IDLE
		AnimationController.Anim.RUN, AnimationController.Anim.SPRINT, AnimationController.Anim.WALK:
			return AnimationController.Anim.SWIM
	return anim


## Al agarrarse y al soltarse se endereza deprisa (lo normal es girar despacio al ir por el terreno).
## Boca abajo del todo, el giro hacia arriba no tiene eje: se le da un empujón de lado.
func align_to_gravity(gravity_dir: Vector3, blend: float) -> void:
	if (_climbing or _realign_left > 0.0) and blend < 1.0:
		blend = minf(1.0, blend * ALIGN_RATE)
		if global_basis.y.normalized().dot(-gravity_dir.normalized()) < -0.98:
			global_basis = Basis(global_basis.x.normalized(), 0.3) * global_basis
	super.align_to_gravity(gravity_dir, blend)


func _planet_up() -> Vector3:
	return -planet.get_gravity_direction(global_position).normalized()


func _update_climb(delta: float) -> void:
	_climb_rest = maxf(0.0, _climb_rest - delta)
	_realign_left = maxf(0.0, _realign_left - delta)
	if is_dead:
		if _climbing:
			_detach()
		_leap_left = 0.0
		return
	if _leap_left > 0.0:
		_leap_time += delta
		_leap_left -= delta
		return
	if _climbing:
		_follow_surface(delta)
	else:
		_plan_climb(delta)


## En el suelo: sube por la pared que tiene delante si la presa está por encima; si es trepador y la
## presa está lejos, busca una pared hacia ella y va.
func _plan_climb(delta: float) -> void:
	var target := ai_controller.target
	if _climb_rest > 0.0 or not is_on_floor() or is_hit or target == null or not is_instance_valid(target) \
			or ai_controller.get_current_state() != detect_state or _gaze_time() >= 0.0 \
			or (_combat != null and _combat.runner != null and _combat.runner.attack != null) \
			or _in_ward(global_position):
		_wall_goal = Vector3.INF
		return
	var up := _planet_up()
	var chest := global_position + up * 1.2
	var to := target.global_position - global_position
	if to.dot(up) > CLIMB_RISE:
		var ahead := velocity.slide(up)
		if ahead.length_squared() < 0.04:
			ahead = global_basis.z.slide(up)
		var front := _ray(chest, chest + ahead.normalized() * 1.2)
		if _is_wall(front, up):
			_attach(front)
			return
	if _wall_goal.is_finite():
		_wall_goal_left -= delta
		if _wall_goal_left <= 0.0:
			_wall_goal = Vector3.INF
			_climb_rest = CLIMB_REST.x
		elif (_wall_goal - global_position).slide(up).length() < ATTACH_DISTANCE + 0.3:
			var wall := _ray(chest, chest - _wall_normal * (ATTACH_DISTANCE + 1.0))
			if _is_wall(wall, up):
				_attach(wall)
			else:
				_wall_goal = Vector3.INF
				_climb_rest = CLIMB_REST.x
		return
	if not climber:
		return
	var dist := to.length()
	if dist < CLIMB_DISTANCE.x or dist > CLIMB_DISTANCE.y:
		return
	_wall_search_clock -= delta
	if _wall_search_clock > 0.0:
		return
	_wall_search_clock = WALL_SEARCH_EVERY * randf_range(0.8, 1.2)
	var toward := to.slide(up).normalized()
	if toward == Vector3.ZERO:
		return
	var best := INF
	for k in 8:
		var dir := toward.rotated(up, TAU * float(k) / 8.0)
		var hit := _ray(chest, chest + dir * WALL_SEARCH)
		if not _is_wall(hit, up):
			continue
		# Cerca y hacia la presa.
		var score := chest.distance_to(hit.position) - 3.0 * dir.dot(toward)
		if score < best:
			best = score
			_wall_goal = hit.position
			_wall_normal = hit.normal
	if _wall_goal.is_finite():
		_wall_goal_left = WALL_GOAL_TIME


## Se agarra a la pared de [hit]: a la altura del pecho, mirando hacia arriba por ella.
func _attach(hit: Dictionary) -> void:
	var n := (hit.normal as Vector3).normalized()
	var up := _planet_up()
	_climbing = true
	_surface_up = n
	_wall_goal = Vector3.INF
	_climb_left = CLIMB_TIME
	_crawl_clock = 0.0
	_drop_clock = DROP_CHECK_EVERY
	global_position = (hit.position as Vector3) + n * 0.05
	var forward := up.slide(n).normalized()
	if forward == Vector3.ZERO:
		forward = global_basis.z.slide(n).normalized()
	if forward != Vector3.ZERO:
		global_basis = Basis.looking_at(-forward, n)
	velocity = Vector3.ZERO
	movement.velocity = Vector3.ZERO
	movement.gravity_velocity = 0.0
	CombatFx.play(&"wraith_crawl", global_position)


## Agarrado: sigue la superficie. Una esquina hacia dentro delante (de la pared al techo) pasa a ella;
## si debajo no hay nada, rodea la arista; si tampoco, se cae. Se suelta al llegar al suelo, al acabar
## su tiempo o si le hieren boca abajo; desde arriba, se deja caer sobre la presa.
func _follow_surface(delta: float) -> void:
	_climb_left -= delta
	var up := _planet_up()
	var n_old := _surface_up
	var pos := global_position
	var forward := global_basis.z.slide(n_old).normalized()
	var normal := Vector3.ZERO
	if forward != Vector3.ZERO:
		var a := pos + n_old * 0.4
		var front := _ray(a, a + forward * 0.8)
		if not front.is_empty() and (front.normal as Vector3).dot(n_old) < 0.9:
			normal = front.normal
	if normal == Vector3.ZERO:
		var under := _ray(pos + n_old * 0.5, pos - n_old * 0.9)
		if not under.is_empty():
			normal = under.normal
		elif forward != Vector3.ZERO:
			var b := pos - n_old * 0.35 + forward * 0.5
			var edge := _ray(b, b - forward * 1.2)
			if not edge.is_empty():
				normal = edge.normal
				global_position = (edge.position as Vector3) + (edge.normal as Vector3) * 0.03
	if normal == Vector3.ZERO:
		_detach()
		return
	_surface_up = _surface_up.slerp(normal.normalized(), minf(1.0, delta * ALIGN_RATE)).normalized()
	if _surface_up.dot(up) > FLOOR_DOT or _climb_left <= 0.0 or (is_hit and _surface_up.dot(up) < 0.0):
		_detach()
		return
	_try_drop(delta, up)
	if _climbing and velocity.length() > 0.5:
		_crawl_clock -= delta
		if _crawl_clock <= 0.0:
			_crawl_clock = randf_range(CRAWL_EVERY.x, CRAWL_EVERY.y)
			CombatFx.play(&"wraith_crawl", global_position)


## Se suelta. Se da la vuelta sobre el centro del cuerpo, no sobre los pies: colgado del techo, girar
## sobre los pies metía la cápsula en la roca y la física lo sacaba por encima.
func _detach() -> void:
	if _climbing and planet != null:
		var up := _planet_up()
		var half := collision_shape.position.y * collision_shape.global_basis.get_scale().y \
			if collision_shape != null else 0.9
		var center := global_position + _surface_up * half
		var forward := global_basis.z.slide(up).normalized()
		if forward == Vector3.ZERO:
			forward = (-_surface_up).slide(up).normalized()
		global_position = center - up * half
		if forward != Vector3.ZERO:
			global_basis = Basis.looking_at(-forward, up)
	_climbing = false
	_surface_up = Vector3.ZERO
	_realign_left = REALIGN_TIME
	_climb_rest = randf_range(CLIMB_REST.x, CLIMB_REST.y)
	_fall_grace_until = Time.get_ticks_msec() + FALL_GRACE_MS


## Trepando: al techo sobre su presa (la pared lo lleva hacia arriba y el techo hacia ella); sin presa,
## hacia abajo.
func _climb_dir() -> Vector3:
	var target := ai_controller.target
	if target == null or not is_instance_valid(target) or ai_controller.get_current_state() != detect_state:
		return -_planet_up()
	return target.global_position + _planet_up() * CEILING_AIM - global_position


func _try_drop(delta: float, up: Vector3) -> void:
	_drop_clock -= delta
	if _drop_clock > 0.0:
		return
	_drop_clock = DROP_CHECK_EVERY
	var target := ai_controller.target
	if target == null or not is_instance_valid(target) or _dead(target) \
			or ai_controller.get_current_state() != detect_state or _combat == null:
		return
	if _in_ward(target.global_position) or _in_ward(global_position):
		return
	var to := target.global_position - global_position
	var height := -to.dot(up)
	if height < DROP_MIN_HEIGHT or to.slide(up).length() > DROP_REACH + height * 0.5:
		return
	if not _ray(global_position + _surface_up * 0.5, target.global_position + up * 1.0).is_empty():
		return
	_drop_onto(target, up)


## Se suelta y cae sobre [target]: un tiro con la gravedad del planeta que acaba a su lado en
## DROP_TIME s, con el ataque drop (las garras por delante y el chillido).
func _drop_onto(target: Node3D, up: Vector3) -> void:
	_detach()
	_climb_rest = CLIMB_REST.y
	var flat := (global_position - target.global_position).slide(up)
	var aim := target.global_position + (flat.normalized() * 0.8 if flat.length() > 0.1 else Vector3.ZERO)
	var d := aim - global_position
	var t := clampf(sqrt(d.length()) * 0.25, DROP_TIME.x, DROP_TIME.y)
	var g: Vector3 = -up * planet.gravity_strength
	_leap_velocity = d / t - g * t * 0.5
	_leap_left = t + 0.6
	_leap_time = 0.0
	velocity = _leap_velocity
	var face := (target.global_position - global_position).slide(up).normalized()
	if face == Vector3.ZERO:
		face = global_basis.z.slide(up).normalized()
	if face != Vector3.ZERO:
		global_basis = Basis.looking_at(-face, up)
	_combat.force_attack(DROP_ATTACK)


func _is_wall(hit: Dictionary, up: Vector3) -> bool:
	return not hit.is_empty() and absf((hit.normal as Vector3).dot(up)) < STEEP_DOT


func _ray(from: Vector3, to: Vector3) -> Dictionary:
	var query := PhysicsRayQueryParameters3D.create(from, to, PhysicsLayers.WORLD)
	query.exclude = [get_rid()]
	return get_world_3d().direct_space_state.intersect_ray(query)


# --- Ojos -------------------------------------------------------------------------------------------

## Su propio material, con los ojos (EYE_MASK) emitiendo: cada uno brilla por su cuenta.
func _setup_eyes() -> void:
	if npc_model == null:
		return
	for node in npc_model.find_children("*", "MeshInstance3D", true, false):
		var mesh_instance := node as MeshInstance3D
		if mesh_instance.mesh == null:
			continue
		var base := mesh_instance.get_surface_override_material(0)
		if base == null:
			base = mesh_instance.mesh.surface_get_material(0)
		if not base is StandardMaterial3D:
			continue
		_eye_material = base.duplicate() as StandardMaterial3D
		_eye_material.emission_enabled = true
		_eye_material.emission = EYE_COLOR
		_eye_material.emission_texture = EYE_MASK
		# Por defecto el color se suma a la textura y brillaría el cuerpo entero: la máscara multiplica.
		_eye_material.emission_operator = BaseMaterial3D.EMISSION_OP_MULTIPLY
		_eye_material.emission_energy_multiplier = 0.0
		mesh_instance.set_surface_override_material(0, _eye_material)
		return


## Brillan con un leve pulso, se encienden con la mirada y se apagan al morir.
func _update_eyes(delta: float) -> void:
	if _eye_material == null:
		return
	var wanted := 0.0
	if not is_dead:
		var time := _gaze_time()
		if _victim != null or (time >= GAZE_FROM and time < GAZE_TO):
			wanted = EYE_GAZE_GLOW
		else:
			wanted = EYE_GLOW * (0.85 + 0.15 * sin(Time.get_ticks_msec() * 0.003 + float(get_instance_id() % 7)))
	var rate := EYE_RISE if wanted > _eye_glow else (EYE_FADE if is_dead else EYE_RISE * 0.5)
	_eye_glow = move_toward(_eye_glow, wanted, rate * delta)
	_eye_material.emission_energy_multiplier = _eye_glow


# --- Ataques y fuego --------------------------------------------------------------------------------

func can_use_attack(id: StringName) -> bool:
	# Agarrado o cayendo no da zarpazos al aire: desde arriba solo se deja caer (_try_drop).
	if _climbing or _leap_left > 0.0:
		return false
	var target := ai_controller.target
	if target != null and is_instance_valid(target) and _in_ward(target.global_position):
		return false
	if _in_ward(global_position):
		return false
	if id == GAZE_ID:
		return target != null and is_instance_valid(target) and _may_gaze(target) and _sees(target)
	return super.can_use_attack(id)


## Trepando va al techo sobre su presa, y buscando pared va hacia ella. Fuera del círculo de luz:
## dentro, sale corriendo hacia fuera; llegando a él, lo rodea por el borde.
func _steer(dir: Vector3) -> Vector3:
	if _leap_left > 0.0:
		return dir
	if _climbing:
		dir = _climb_dir()
		movement.speed = CLIMB_SPEED * speed_scale
	elif _wall_goal.is_finite():
		dir = _wall_goal - global_position
	var ward := PlayerController.torch_ward_at(global_position, WARD_MARGIN)
	if ward.is_empty():
		return dir
	var center: Vector3 = ward["center"]
	var radius: float = ward["radius"]
	var flat := (global_position - center).slide(up_direction)
	var out := flat.normalized() if flat.length_squared() > 1e-4 else -global_basis.z.slide(up_direction).normalized()
	if flat.length() < radius:
		# Dentro: se aparta de la luz, y suelta lo que estuviera haciendo.
		if _combat != null and _combat.runner != null and _combat.runner.attack != null:
			_combat.runner.cancel()
		ai_controller.is_attacking = false
		movement.speed = WARD_FLEE_SPEED * speed_scale
		_hiss()
		return out
	# En el borde: no da un paso hacia dentro.
	var inward := dir.dot(-out)
	if inward > 0.0:
		_hiss()
		return dir + out * inward
	return dir


func _in_ward(point: Vector3) -> bool:
	return not PlayerController.torch_ward_at(point, 0.0).is_empty()


func _hiss() -> void:
	if _hiss_left > 0.0:
		return
	_hiss_left = WARD_HISS_EVERY * randf_range(0.8, 1.4)
	var profile := _combat.profile if _combat != null else null
	if profile != null and profile.attack_sound != &"":
		CombatFx.play(profile.attack_sound, global_position, {"pitch": profile.voice_pitch})


## Cayendo sobre su presa, lo lleva el tiro (con la gravedad del planeta) hasta que toca suelo. Mirando
## no da un paso: se planta con las palmas en alto.
func _before_move(delta: float) -> void:
	if _leap_left > 0.0:
		velocity = _leap_velocity
		_leap_velocity += -_planet_up() * planet.gravity_strength * delta
		if _leap_time > 0.15 and is_on_floor():
			_leap_left = 0.0
		return
	if _gaze_time() >= 0.0:
		velocity = up_direction * velocity.dot(up_direction)
