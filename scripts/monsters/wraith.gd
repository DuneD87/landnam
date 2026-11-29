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
## Más adelante: trepar por las paredes y el techo de la cueva (los clips climb_*) y salir de ellos.
##
## Clips (models/monsters/three_eyed_wraith/three_eyed_wraith.glb): idle, stalk, run, claw_left,
## claw_right, pounce, palm_gaze, feed y climb_up/down/left/right. Aquí se prolonga palm_gaze
## para sacar gaze y se genera death. Los modelos antiguos sin feed conservan el ciclo provisional.
## Al salto (pounce) se le quita el avance de la raíz: lo hace el cuerpo (el lunge del ataque);
## el arco hacia arriba se queda.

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
	super._physics_step(delta)
	_update_gaze(delta)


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


# --- Ataques y fuego --------------------------------------------------------------------------------

func can_use_attack(id: StringName) -> bool:
	var target := ai_controller.target
	if target != null and is_instance_valid(target) and _in_ward(target.global_position):
		return false
	if _in_ward(global_position):
		return false
	if id == GAZE_ID:
		return target != null and is_instance_valid(target) and _may_gaze(target) and _sees(target)
	return super.can_use_attack(id)


## Fuera del círculo de luz: dentro, sale corriendo hacia fuera; llegando a él, lo rodea por el borde.
func _steer(dir: Vector3) -> Vector3:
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


## Mirando no da un paso: se planta con las palmas en alto.
func _before_move(_delta: float) -> void:
	if _gaze_time() >= 0.0:
		velocity = up_direction * velocity.dot(up_direction)
