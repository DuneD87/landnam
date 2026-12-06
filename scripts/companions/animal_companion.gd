class_name AnimalCompanion
extends CharacterBody3D

## Una mascota del jugador (el perro Nuca; más adelante el gato): va con él desde el principio y para
## siempre. No se despide, no se queda a vivir en la base y no muere: sin vida cae malherido y se
## levanta al rato. Lo que la hace distinta (modelo, clips, velocidades, a qué se atreve) está en su
## perfil (AnimalCompanionProfile); esto es lo común.
##
## Sigue al jugador (andando, al trote, corriendo o a la carrera según lo lejos que se quede; saltando lo
## bajo y buscando camino, GroundPath, si una pared se lo impide), nada si el agua la cubre, no se baja
## sola de un barco (como Companion) y aparece detrás del jugador si se queda muy atrás o atascada.
## Recibe las órdenes de la rueda del grupo (GroupCommand, con los compañeros): seguir, esperar, ir allí,
## atacar y retirada. Solo ataca a la orden, y solo a lo que se atreve (AnimalCompanionProfile.dares): a
## lo demás se niega. Lo pequeño que mata (un FaunaCorpse) se lo trae al jugador en la boca y lo deja a
## sus pies, para que lo despiece él; lo grande se queda guardándolo hasta que llega el jugador.
## Las fieras no van a por ella (no está en el grupo de los compañeros ni tiene hurtbox).
## Ver docs/animal_companions.md.

enum Mode {FOLLOW, WAIT}
## Lo que está haciendo aparte de seguir o esperar.
enum Task {NONE, HUNT, FETCH, GUARD}
## Lo que devuelve order_attack.
enum Answer {GOES, REFUSES, CANNOT}

const GROUP := &"animal_companion"
## A más de esto (m) del jugador no se mueve ni cae (por allí no hay colisión de terreno); siguiendo, a
## más de TELEPORT aparece junto a él.
const FREEZE := 120.0
const TELEPORT := 50.0
## Dónde aparece: a BEHIND m del jugador, por detrás, o girando estos grados si ahí no cabe.
const BEHIND := 2.0
const TELEPORT_ANGLES: Array[float] = [30.0, -30.0, 75.0, -75.0, 0.0, 120.0, -120.0, 180.0]
const ACCEL := 14.0
## En el suelo empuja hacia él a STICK m/s (contra una pared de una construcción no deja el suelo).
const STICK := 0.5
## Atascado (avanza a menos de STUCK_RATIO de lo que quiere): salta cada JUMP_EVERY s si delante no hay
## nada a WALL_HEIGHT m; contra una pared busca camino. Si sigue así STUCK_TELEPORT s a más de STUCK_FAR
## m del jugador, aparece detrás de él.
const STUCK_RATIO := 0.35
const JUMP_EVERY := 0.8
const WALL_HEIGHT := 0.8
const WALL_REACH := 0.5
const STUCK_TELEPORT := 4.0
const STUCK_FAR := 8.0
## Bordes: no pisa donde el suelo queda a más de LEDGE_DROP m bajo sus pies (siguiendo un camino de
## GroundPath, hasta GroundPath.DROP). Siguiendo al jugador no frena: si el jugador baja, baja detrás.
const LEDGE_DROP := 1.6
const LEDGE_UP := 0.6
const LEDGE_SAMPLES: Array[float] = [0.5, 1.0]
## Buscar camino (como Companion.steer).
const REPATH := 1.5
const PROGRESS := 0.3
const PATH_TRIES := 3
const PATH_RETRY := 8.0
const WAYPOINT := 0.5
const WALL_LOOK := 1.5
const WALL_LOOK_HEIGHTS: Array[float] = [0.25, 0.7]
const LOOK_EVERY := 0.25
const CHASE_STUCK := 0.5
## Sin suelo a menos de PROBE_DEPTH m (aún no hay colisión) no cae; se mira cada PROBE_INTERVAL s.
const PROBE_DEPTH := 60.0
const PROBE_INTERVAL := 0.25
## A bordo: como Companion.DECK_*.
const DECK_MARGIN := 0.3
const DECK_SECOND := 0.4
const DECK_UP := 0.8
const DECK_DROP := 2.5
## La marcha por la velocidad real: el clip a velocidad / su velocidad de clip, entre CLIP_RATE.x y .y;
## cambia de marcha con un margen (GAIT_MARGIN) para no ir y venir.
const CLIP_RATE := Vector2(0.6, 3.5)
const GAIT_MARGIN := 0.3
const BLEND := 0.2
## En el aire más de FALL_AFTER s: el clip de caer.
const FALL_AFTER := 0.45
## Se aparta de los compañeros (y de las otras mascotas) que tiene a menos de APART m.
const APART := 1.1
## Quieta no se queda mirando al jugador: al echar a andar tras él mira adonde va y, a menos de
## FACE_PLAYER m, le echa un vistazo de HEED s al recibir una orden (seguir, esperar). Como Companion.
const FACE_PLAYER := 8.0
const HEED := 2.0
## Lleva lo cazado: lo coge a PICK_REACH m, lo deja a DROP_AT m del jugador y se sienta SIT_PROUD s.
const PICK_REACH := 0.7
const DROP_AT := 1.4
const SIT_PROUD := 4.0
## Guardando una pieza grande: se va con el jugador cuando este llega a GUARD_NEAR m de ella.
const GUARD_NEAR := 6.0
## Retirada: corta lo que hace y vuelve a la carrera los primeros RETREAT_SPRINT s.
const RETREAT_SPRINT := 4.0
## Ir allí: llega a GOTO_REACH m del sitio.
const GOTO_REACH := 0.8
## El modelo se inclina con el suelo (_tilt): dónde se sondea delante y detrás (parte del largo del
## cuerpo) y a los lados (parte del radio), desde qué altura y hasta qué hondura, cuánto se inclina como
## mucho (grados: cabeceo, alabeo), lo que baja o sube como mucho hasta el suelo bajo su centro (m), lo
## deprisa que llega (1/s) y a qué distancia del jugador deja de sondear.
const TILT_REACH := 0.35
const TILT_SIDE := 0.9
const TILT_RAY_UP := 0.4
const TILT_RAY_DOWN := 0.6
const TILT_MAX := Vector2(35.0, 20.0)
const TILT_DROP := 0.3
const TILT_RATE := 10.0
const TILT_FAR := 40.0

signal downed
signal risen

var profile: AnimalCompanionProfile
var mode := Mode.FOLLOW
var task := Task.NONE
var gravity := 9.8
var health := 60.0
## Donde espera (marco del terreno), o INF si no espera en un sitio fijo.
var wait_spot := Vector3.INF

var _terrain: Node3D
var _player: Node3D
var _model: Node3D
var _anim_player: AnimationPlayer
var _skeleton: Skeleton3D
var _mouth_bone := -1
var _anim := &""
var _forward := Vector3.FORWARD
var _gait := 0
var _moving := false
var _stuck := 0.0
var _jump_left := 0.0
var _jump := false
var _idle := 0.0
var _air := 0.0
var _fall_speed := 0.0
var _ground := true
var _probe_left := 0.0
var _since_hit := INF
var _down_left := 0.0
## Levantándose (clip_rise) al acabar el tiempo de malherido.
var _rising := false
var _swimming := false
var _water_r := 0.0
var _water_center := Vector3.ZERO
var _kept: DynamicGridBody
## Su cápsula (tumbada a lo largo del cuerpo), para mirar si cabe donde va a aparecer (_fits_at).
var _capsule: CapsuleShape3D
var _released: DynamicGridBody
var _retreat_left := 0.0
var _rng := RandomNumberGenerator.new()
## Camino (marco del terreno) y su búsqueda.
var _path := PackedVector3Array()
var _path_index := 0
var _path_dest := Vector3.INF
var _steer_best := INF
var _steer_left := REPATH
var _path_tries := 0
var _look_left := 0.0
var _search_cool := 0.0
var _ledge_drop := LEDGE_DROP
## Ir a un sitio (marco del terreno) y esperar allí.
var _goto := Vector3.INF
## La caza: la presa (NPCController o AmbientAnimal), el mejor acercamiento y lo que lleva sin mejorar,
## el ataque en curso (lo que le queda, cuándo muerde, si es el de salto) y la espera al siguiente.
var _prey: Node3D
## El cadáver que la fauna pequeña perseguida ya tenía de antes (AmbientAnimal.corpse: es de un pool),
## para no confundirlo con el de ahora.
var _old_corpse: FaunaCorpse
var _best_gap := INF
var _no_gain := 0.0
var _attack_left := 0.0
var _hit_at := -1.0
var _leaping := false
var _pause_left := 0.0
var _leap_cool := 0.0
## Lo que lleva en la boca (FaunaCorpse) o guarda (el NPCController muerto), y lo que le queda.
var _carry: FaunaCorpse
var _kill: Node3D
var _guard_left := 0.0
var _proud_left := 0.0
## Lo que le queda a un clip de una vez (el respingo, olfatear, gruñir), que nada corta salvo moverse.
var _hurt_left := 0.0
## Lo que le queda de mirar al jugador tras una orden (s).
var _heed_left := 0.0
## Lo que falta para volver a olfatear.
var _sniff_left := 0.0
## La capa de las orejas (otro AnimationPlayer sobre el mismo esqueleto, o null) y lo que falta para
## alzarlas.
var _ears: AnimationPlayer
var _ear_left := 0.0
## Su voz (la última que suena: la sigue mientras dura), lo que falta para volver a gemir y el
## jadeo: lo que lleva corriendo y lo que le queda jadeando.
var _voice: AudioStreamPlayer3D
var _whine_left := 0.0
var _run_time := 0.0
var _pant_left := 0.0
## La inclinación del modelo con el suelo: cabeceo (morro arriba, +), alabeo (lado izquierdo arriba, +) y
## lo que baja (m, por su vertical); la pose del modelo de su escena, sobre la que se aplica.
var _tilt_now := Vector3.ZERO
var _model_rest := Transform3D.IDENTITY


## Con su perfil, el terreno (su vertical: hacia fuera desde su centro) y el jugador al que sigue.
func setup(p: AnimalCompanionProfile, terrain: Node3D, player: Node3D) -> void:
	profile = p
	_terrain = terrain
	_player = player
	name = "Pet_%s" % String(p.id)
	health = p.max_health
	add_to_group(GROUP)
	# Nadie choca con ella (ni el jugador ni los compañeros tropiezan); ella sí con el mundo y con los
	# cuerpos (las criaturas, el jugador): no se mete dentro de su presa.
	collision_layer = 0
	collision_mask = PhysicsLayers.WORLD | PhysicsLayers.BODIES
	floor_max_angle = deg_to_rad(55.0)
	floor_snap_length = 0.35
	var shape := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = p.body_radius
	capsule.height = maxf(p.body_length, p.body_radius * 2.0)
	shape.shape = capsule
	_capsule = capsule
	# Tumbada a lo largo del cuerpo (+Z) y tocando el suelo: los pies del modelo, en el origen, pisan.
	shape.transform = Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(0.0, p.body_radius, 0.0))
	add_child(shape)
	_model = p.model_scene.instantiate() as Node3D
	_model.name = "Model"
	add_child(_model)
	_model_rest = _model.transform
	var players := _model.find_children("*", "AnimationPlayer", true, false)
	_anim_player = players[0] as AnimationPlayer if not players.is_empty() else AnimationPlayer.new()
	if _anim_player.get_parent() == null:
		_model.add_child(_anim_player)
	if p.animations != null and not _anim_player.has_animation_library(&""):
		_anim_player.add_animation_library(&"", p.animations)
	_anim_player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_IDLE
	if p.clip_ears != &"" and _anim_player.has_animation(p.clip_ears):
		_ears = AnimationPlayer.new()
		_ears.name = "Ears"
		_anim_player.get_parent().add_child(_ears)
		_ears.root_node = _anim_player.root_node
		_ears.add_animation_library(&"", p.animations)
		_ears.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_IDLE
		_ears.animation_finished.connect(func(_clip: StringName) -> void: _ears.play(profile.clip_ears, 0.3))
	var skeletons := _model.find_children("*", "Skeleton3D", true, false)
	_skeleton = skeletons[0] as Skeleton3D if not skeletons.is_empty() else null
	if _skeleton != null and p.mouth_bone != &"":
		_mouth_bone = _skeleton.find_bone(String(p.mouth_bone))
	_rng.seed = hash([p.id, "pet"])
	_ear_left = _rng.randf_range(p.ear_every.x, p.ear_every.y)


func _ready() -> void:
	_forward = _tangent(global_basis.z)
	if _forward == Vector3.ZERO:
		_forward = _tangent(Vector3.FORWARD)
	_play(_clip_idle(), 0.0)
	if _ears != null:
		_ears.play(profile.clip_ears)


func _exit_tree() -> void:
	_drop_carry()


# --- Órdenes (GroupCommand, por AnimalCompanions) -------------------------------------------------

## Que siga al jugador (deja de esperar). También deja la pieza que guardaba.
func order_follow() -> void:
	mode = Mode.FOLLOW
	_heed_left = HEED
	wait_spot = Vector3.INF
	_goto = Vector3.INF
	if task == Task.GUARD:
		_end_task()
	_let_off()


## Que espere donde está.
func order_wait() -> void:
	mode = Mode.WAIT
	_goto = Vector3.INF
	wait_spot = _terrain.global_transform.affine_inverse() * global_position
	_idle = 0.0
	_heed_left = HEED


## Que vaya a [spot] (mundo) y espere allí.
func order_goto(spot: Vector3) -> void:
	if not spot.is_finite():
		return
	_end_task()
	mode = Mode.WAIT
	_goto = _terrain.global_transform.affine_inverse() * spot
	wait_spot = _goto
	_idle = 0.0
	_let_off(spot)


## A por [creature] (un NPCController o una fauna pequeña): GOES si va, REFUSES si no se atreve (y lo
## dice con el cuerpo: se echa atrás), CANNOT si no puede (malherida, la presa ya no está).
func order_attack(creature: Node3D) -> Answer:
	if is_down() or not _prey_alive(creature):
		return Answer.CANNOT
	if not profile.dares(creature):
		_refuse(creature)
		return Answer.REFUSES
	_end_task()
	task = Task.HUNT
	_prey = creature
	_old_corpse = (creature as AmbientAnimal).corpse if _small(creature) else null
	_best_gap = INF
	_no_gain = 0.0
	_retreat_left = 0.0
	_let_off(creature.global_position)
	_say(profile.sound_bark, true)
	return Answer.GOES


## Que lo deje todo y vuelva con el jugador corriendo (también si esperaba).
func order_retreat() -> void:
	_end_task()
	mode = Mode.FOLLOW
	wait_spot = Vector3.INF
	_goto = Vector3.INF
	_retreat_left = RETREAT_SPRINT
	_let_off()


func is_down() -> bool:
	return _down_left > 0.0


func is_hunting() -> bool:
	return task == Task.HUNT


func is_fetching() -> bool:
	return task == Task.FETCH


func is_guarding() -> bool:
	return task == Task.GUARD


func is_going() -> bool:
	return _goto.is_finite()


func is_swimming() -> bool:
	return _swimming


## La presa que persigue (o null).
func prey() -> Node3D:
	return _prey


## Lo que lleva en la boca (o null).
func carried() -> FaunaCorpse:
	return _carry if is_instance_valid(_carry) else null


func get_lock_point() -> Vector3:
	return global_position + up_direction * profile.body_height


func facing() -> Vector3:
	return _forward


## Daño de lo que sea (una caída, una fiera con el jugador muerto): no muere, cae malherida.
func take_damage(amount: float, _source: Node = null) -> void:
	if amount <= 0.0 or is_down():
		return
	_since_hit = 0.0
	health = maxf(health - amount, 0.0)
	if health <= 0.0:
		_fall_down()
		return
	_say(profile.sound_hurt)
	if _attack_left <= 0.0:
		var hurt := profile.pick_clip(_anim_player, profile.clip_hurt)
		if hurt != &"":
			_hurt_left = _anim_player.get_animation(hurt).length
			_play(hurt, 0.05, true)


## Restaura lo que guardó AnimalCompanions (get_save_data).
func restore(entry: Dictionary) -> void:
	health = clampf(float(entry.get("health", profile.max_health)), 0.0, profile.max_health)
	mode = Mode.WAIT if int(entry.get("mode", 0)) == Mode.WAIT else Mode.FOLLOW
	var spot: Array = entry.get("wait_spot", [])
	wait_spot = Vector3(spot[0], spot[1], spot[2]) if spot.size() == 3 else Vector3.INF
	if mode == Mode.WAIT and not wait_spot.is_finite():
		wait_spot = _terrain.global_transform.affine_inverse() * global_position
	var down := float(entry.get("down", 0.0))
	if down > 0.0:
		_fall_down(false)
		_down_left = down


func save_data() -> Dictionary:
	var out := {"health": health, "mode": int(mode)}
	if mode == Mode.WAIT and wait_spot.is_finite():
		out.wait_spot = [wait_spot.x, wait_spot.y, wait_spot.z]
	if is_down():
		out.down = _down_left
	return out


# --- El paso --------------------------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	var start := Time.get_ticks_usec()
	_step(delta)
	_follow_voice()
	DebugStats.report_cost(&"mascotas", Time.get_ticks_usec() - start)


func _step(delta: float) -> void:
	if _player == null or not is_instance_valid(_player) or _terrain == null \
			or GameManager.current_state != GameManager.State.PLAYING:
		return
	var up := (global_position - _terrain.global_position).normalized()
	up_direction = up
	var to_player := _player.global_position - global_position
	var distance := to_player.slide(up).length()
	_since_hit += delta
	# A bordo de un barco que se sigue simulando no se congela lejos del jugador (_ride).
	var riding := distance > FREEZE and _riding()
	if distance <= FREEZE or riding:
		_update_swim()
	if is_down():
		_lie(up, delta)
		return
	_recover(delta)
	_voice_tick(delta)
	if _retreat_left > 0.0:
		_retreat_left -= delta
	if _hurt_left > 0.0:
		_hurt_left -= delta
	if _heed_left > 0.0:
		_heed_left -= delta
	if _leap_cool > 0.0:
		_leap_cool -= delta
	if mode == Mode.FOLLOW and task != Task.GUARD and distance > TELEPORT and _teleport():
		return
	if distance > FREEZE:
		if riding:
			_ride(up, delta)
			return
		velocity = Vector3.ZERO
		return
	# El mordisco sigue hasta el final aunque la presa caiga o se vaya.
	if _attack_left > 0.0:
		_attack_left -= delta
		if _hit_at >= 0.0:
			_hit_at -= delta
			if _hit_at < 0.0:
				_land_bite(up)
		if _attack_left <= 0.0:
			_leaping = false
	var step := [Vector3.ZERO, 0.0]
	var guard := true
	_ledge_drop = LEDGE_DROP
	match task:
		Task.HUNT:
			step = _hunt(up, delta)
		Task.FETCH:
			step = _fetch(up, delta)
			guard = false
		Task.GUARD:
			step = _guard(delta)
		_:
			if _goto.is_finite():
				step = _go(delta)
			elif mode == Mode.FOLLOW:
				step = _follow(to_player, distance, delta)
				guard = false
			else:
				step = _wait(delta)
	var heading: Vector3 = step[0]
	var speed: float = step[1]
	if _swimming and speed > 0.0:
		speed = minf(speed, profile.swim_speed * (1.3 if speed > profile.trot_speed else 1.0))
	if guard and speed > 0.0 and _ledge_ahead(heading, _ledge_drop):
		heading = Vector3.ZERO
		speed = 0.0
		_blocked_by_ledge()
	if speed > 0.0 and _off_deck(heading):
		heading = Vector3.ZERO
		speed = 0.0
	# Mordiendo, quieta; en el salto, avanza hasta el mordisco.
	if _attack_left > 0.0 and not (_leaping and _hit_at >= 0.0):
		heading = Vector3.ZERO
		speed = 0.0
	_moving = speed > 0.0
	_move(heading, speed, up, delta)
	_watch_deck(up)
	if _moving:
		_idle = 0.0
		_face(heading, delta)
		_unstick(heading, speed, distance, delta)
	else:
		_stuck = 0.0
		_idle += delta
		if task == Task.HUNT and _alive_prey():
			_face(_prey.global_position - global_position, delta)
		elif task == Task.NONE and _heed_left > 0.0 and distance < FACE_PLAYER:
			_face(to_player, delta)
	_pose(up)
	_tilt(up, delta, distance <= TILT_FAR)
	_hold_carry()
	_animate(delta)


## Un paso siguiendo al jugador: [hacia dónde, a qué velocidad]. Suelta, a su lado: se para a
## follow_stop m y echa a andar a más de follow_start, cada vez más deprisa cuanto más lejos.
func _follow(to_player: Vector3, distance: float, delta: float) -> Array:
	var p := profile
	if distance <= p.follow_start and not (_moving and distance > p.follow_stop):
		return [Vector3.ZERO, 0.0]
	var heading := steer(_player.global_position, p.follow_stop * 0.8, delta, true)
	if heading == Vector3.ZERO:
		heading = _tangent(to_player)
	var speed := p.walk_speed
	if _retreat_left > 0.0:
		speed = p.sprint_speed
	elif distance >= p.sprint_from:
		speed = p.sprint_speed
	elif distance >= p.run_from:
		speed = remap(distance, p.run_from, p.sprint_from, p.run_speed, p.sprint_speed)
	elif distance >= p.trot_from:
		speed = p.trot_speed
	# Al paso del jugador si va más deprisa (que no se quede atrás andando).
	# (Respecto al suelo que pisa ella: en un barco, sin lo que anda el barco.)
	var body := _player as CharacterBody3D
	if body != null:
		var pace := (body.get_real_velocity() - get_platform_velocity()).slide(up_direction).length()
		speed = maxf(speed, minf(pace, p.sprint_speed))
	var push := _apart()
	if push != Vector3.ZERO:
		heading = _tangent(heading + push * 0.6)
	return [heading, speed]


## Esperando: en su sitio (si se ha movido, vuelve andando) y, quieta un rato, sentada.
func _wait(delta: float) -> Array:
	if not wait_spot.is_finite():
		return [Vector3.ZERO, 0.0]
	var spot := _terrain.global_transform * wait_spot
	var far := (spot - global_position).slide(up_direction).length()
	if far < 1.5 or (not _moving and far < 2.5):
		return [Vector3.ZERO, 0.0]
	return [steer(spot, 0.8, delta), profile.walk_speed if far < 8.0 else profile.trot_speed]


## Yendo al sitio que se le ha mandado; al llegar, espera allí.
func _go(delta: float) -> Array:
	var spot := _terrain.global_transform * _goto
	var far := (spot - global_position).slide(up_direction).length()
	if far < GOTO_REACH or (_path_tries >= PATH_TRIES and _stuck > STUCK_TELEPORT):
		_goto = Vector3.INF
		return [Vector3.ZERO, 0.0]
	var speed := profile.walk_speed if far < GOTO_REACH + 0.3 else (profile.trot_speed if far < 6.0 else profile.run_speed)
	return [steer(spot, GOTO_REACH * 0.8, delta), speed]


# --- Caza -----------------------------------------------------------------------------------------

## Persiguiendo a la presa: corre hasta tenerla a tiro y muerde (con salto si está a leap_reach). Si se
## aleja más de leash m del jugador o no se acerca en give_up_after s, la deja. Muerta, la trae o la
## guarda.
func _hunt(up: Vector3, delta: float) -> Array:
	if _killed_prey():
		return [Vector3.ZERO, 0.0]
	if not _alive_prey():
		_end_task()
		return [Vector3.ZERO, 0.0]
	var to := _prey.global_position - global_position
	var gap := to.slide(up).length() - _prey_radius(_prey) - profile.body_length * 0.5
	if _prey.global_position.distance_to(_player.global_position) > profile.leash:
		_end_task()
		return [Vector3.ZERO, 0.0]
	if gap < _best_gap - PROGRESS:
		_best_gap = gap
		_no_gain = 0.0
	else:
		_no_gain += delta
		if _no_gain > profile.give_up_after:
			_end_task()
			return [Vector3.ZERO, 0.0]
	if _attack_left > 0.0:
		# El salto la lleva hasta tenerla a tiro, no encima.
		var lunge := _leaping and _hit_at >= 0.0 and gap > profile.bite_reach * 0.5
		return [_tangent(to), profile.leap_speed if lunge else 0.0]
	if _pause_left > 0.0:
		_pause_left -= delta
	var facing_it := _forward.angle_to(_tangent(to)) < deg_to_rad(35.0)
	if _pause_left <= 0.0 and facing_it and not _swimming:
		if gap <= profile.bite_reach:
			_bite(false)
			return [Vector3.ZERO, 0.0]
		if gap <= profile.leap_reach and gap > profile.bite_reach * 2.0 and _leap_cool <= 0.0 and is_on_floor():
			_bite(true)
			return [_tangent(to), profile.leap_speed]
	# Encima de ella (la ha alcanzado de un salto, o la presa se le ha echado encima): un paso atrás.
	if gap < -0.15:
		return [-_tangent(to), profile.walk_speed]
	if gap <= profile.bite_reach:
		return [Vector3.ZERO, 0.0]
	var heading := steer(_prey.global_position, profile.bite_reach, delta, true)
	if heading == Vector3.ZERO:
		heading = _tangent(to)
	var speed := profile.sprint_speed if gap > 6.0 else remap(maxf(gap, 0.0), 0.0, 6.0, profile.trot_speed, profile.sprint_speed)
	_ledge_drop = maxf(_ledge_drop, GroundPath.DROP)
	return [heading, speed]


## Empieza un mordisco (con salto o sin él).
func _bite(leap: bool) -> void:
	var clip := profile.pick_clip(_anim_player, profile.clip_leap if leap else profile.clip_bite,
		[profile.clip_bite, profile.clip_leap])
	var length := _anim_player.get_animation(clip).length if clip != &"" else 0.6
	_leaping = leap
	_attack_left = length
	_hit_at = length * (profile.leap_hit if leap else profile.bite_hit)
	_pause_left = profile.bite_pause + length
	if leap:
		_leap_cool = profile.leap_cooldown
		_jump = true
	_say(profile.sound_snarl)
	if clip != &"":
		_play(clip, 0.08, true)


## El mordisco llega: si la presa sigue a tiro y delante, le hace daño.
func _land_bite(up: Vector3) -> void:
	if not _alive_prey():
		return
	var to := _prey.global_position - global_position
	var flat := to.slide(up)
	var gap := flat.length() - _prey_radius(_prey) - profile.body_length * 0.5
	# Pegada a ella da igual hacia dónde mire; algo más lejos, tiene que tenerla delante.
	if gap > profile.bite_reach + 0.4 or (gap > 0.0 and _forward.angle_to(flat.normalized()) > deg_to_rad(70.0)):
		return
	var dir := flat.normalized() if flat.length_squared() > 1e-4 else _forward
	if _small(_prey):
		(_prey as AmbientAnimal).take_damage(profile.bite_damage, self)
		return
	var creature := _prey as NPCController
	if creature.hurtboxes.is_empty():
		return
	var point := creature.get_lock_point()
	var info := DamageInfo.create(profile.bite_damage, self, point, dir, profile.bite_damage * 0.5)
	info.kind = ItemData.DamageKind.PIERCE
	info.knockback = 0.2
	if creature.hurtboxes[0].receive(info) > 0.0:
		CombatFx.hit_blood(creature, point, dir, info)
		CombatFx.impact(self, point, info.kind, true)


## Si la presa ha muerto: lo pequeño se lo trae (FETCH), lo grande lo guarda (GUARD). Cierto si ha
## cambiado de tarea.
func _killed_prey() -> bool:
	if _prey == null or not is_instance_valid(_prey):
		return false
	if _small(_prey):
		var animal := _prey as AmbientAnimal
		if animal.active:
			return false
		var body := animal.corpse
		_prey = null
		# Sin cadáver nuevo: se ha ido del pool (lejos), no ha muerto.
		if body != null and body != _old_corpse and is_instance_valid(body) and not body.is_queued_for_deletion():
			task = Task.FETCH
			_carry = null
			_kill = body
			return true
		_end_task()
		return true
	var creature := _prey as NPCController
	if creature != null and creature.is_dead:
		_prey = null
		task = Task.GUARD
		_kill = creature
		_guard_left = profile.guard_time
		_notify(tr("PET_GUARDS_KILL") % profile.display_name)
		return true
	return false


## A por lo cazado y, en la boca, al jugador: lo deja a sus pies y se sienta orgullosa un rato.
func _fetch(up: Vector3, delta: float) -> Array:
	if _proud_left > 0.0:
		_proud_left -= delta
		if _proud_left <= 0.0:
			_end_task()
		return [Vector3.ZERO, 0.0]
	# El cadáver puede irse en cualquier momento (FaunaCorpse.MAX_ALIVE): antes de nada, si sigue ahí.
	if _carry != null and not is_instance_valid(_carry):
		_carry = null
		_end_task()
		return [Vector3.ZERO, 0.0]
	if _carry == null:
		if _kill == null or not is_instance_valid(_kill):
			_end_task()
			return [Vector3.ZERO, 0.0]
		var body := _kill as FaunaCorpse
		if body == null or body.is_queued_for_deletion() or body.carried_by != null:
			_end_task()
			return [Vector3.ZERO, 0.0]
		var to := body.global_position - global_position
		if to.slide(up).length() <= PICK_REACH + profile.body_length * 0.5:
			_carry = body
			body.carry(self)
			return [Vector3.ZERO, 0.0]
		return [steer(body.global_position, PICK_REACH, delta, true), profile.run_speed]
	var to_player := _player.global_position - global_position
	var distance := to_player.slide(up).length()
	if distance <= DROP_AT + profile.body_length * 0.5:
		_drop_carry()
		_say(profile.sound_bark, true)
		_proud_left = SIT_PROUD
		_idle = profile.sit_after
		return [Vector3.ZERO, 0.0]
	var speed := profile.trot_speed if distance < 4.0 else profile.run_speed
	return [steer(_player.global_position, DROP_AT, delta, true), speed]


## Junto a la pieza grande hasta que llegue el jugador (o pasen guard_time s, o se le mande otra cosa).
func _guard(delta: float) -> Array:
	_guard_left -= delta
	# Un cuerpo de un pool que vuelve a la vida en otro sitio ya no es el suyo.
	if _kill != null and not is_instance_valid(_kill):
		_kill = null
	if _kill is NPCController and not (_kill as NPCController).is_dead:
		_kill = null
	if _kill == null or not is_instance_valid(_kill) or _guard_left <= 0.0 \
			or _kill.global_position.distance_to(_player.global_position) < GUARD_NEAR:
		_end_task()
		return [Vector3.ZERO, 0.0]
	var to := _kill.global_position - global_position
	if to.slide(up_direction).length() > 2.0:
		return [steer(_kill.global_position, 1.5, delta), profile.trot_speed]
	_face(to, delta)
	return [Vector3.ZERO, 0.0]


## La presa (o lo cazado) ya no importa: vuelve a seguir o a su sitio. Lo que llevaba lo suelta.
func _end_task() -> void:
	_drop_carry()
	task = Task.NONE
	_prey = null
	_kill = null
	_proud_left = 0.0
	_guard_left = 0.0
	_path = PackedVector3Array()
	_path_dest = Vector3.INF


## No se atreve: se echa atrás (el clip de ladrar o, sin él, el de alerta) y lo dice la barra.
func _refuse(creature: Node3D) -> void:
	_face(creature.global_position - global_position, 1.0)
	var clip := profile.pick_clip(_anim_player, profile.clip_bark, [profile.clip_idle])
	_say(profile.sound_growl)
	if clip != &"" and _attack_left <= 0.0:
		_hurt_left = _anim_player.get_animation(clip).length
		_play(clip, 0.1, true)


func _alive_prey() -> bool:
	return _prey_alive(_prey)


static func _prey_alive(creature: Node3D) -> bool:
	if creature == null or not is_instance_valid(creature) or not creature.is_inside_tree():
		return false
	# NPCController también es un AmbientAnimal: primero él.
	if creature is NPCController:
		return not (creature as NPCController).is_dead
	if creature is AmbientAnimal:
		return (creature as AmbientAnimal).active
	return false


## Si [creature] es fauna pequeña (AmbientAnimal que no es un NPCController): muere en un FaunaCorpse.
static func _small(creature: Node) -> bool:
	return creature is AmbientAnimal and not creature is NPCController


static func _prey_radius(creature: Node3D) -> float:
	var npc := creature as NPCController
	if npc != null and npc.collision_shape != null:
		var capsule := npc.collision_shape.shape as CapsuleShape3D
		if capsule != null:
			return capsule.radius * npc.collision_shape.global_basis.get_scale().x
	return 0.15


## Lo que lleva en la boca, en la boca: tumbado de lado entre los dientes.
func _hold_carry() -> void:
	if _carry == null:
		return
	if not is_instance_valid(_carry) or _carry.is_queued_for_deletion():
		_carry = null
		return
	var mouth := global_transform * profile.mouth_offset
	if _skeleton != null and _mouth_bone >= 0:
		mouth = (_skeleton.global_transform * _skeleton.get_bone_global_pose(_mouth_bone)).origin
	var up := up_direction
	var side := up.cross(_forward).normalized()
	# El cadáver mira a -Z (FaunaCorpse): de lado, con el largo atravesado en la boca.
	_carry.global_transform = Transform3D(Basis(_forward, up, -side).orthonormalized(),
		mouth - up * _carry.butcher_shape().x * 0.6)


func _drop_carry() -> void:
	if _carry != null and is_instance_valid(_carry):
		_carry.carry(null)
	_carry = null


# --- Moverse --------------------------------------------------------------------------------------

func _move(heading: Vector3, speed: float, up: Vector3, delta: float) -> void:
	var vertical := up * velocity.dot(up)
	var flat := velocity - vertical
	if _swimming:
		flat = flat.move_toward(heading * speed, ACCEL * 0.5 * delta)
		var depth := _water_r - global_position.distance_to(_water_center)
		var rise := clampf((depth - profile.swim_float) * 2.5, -2.0, 2.0)
		if _jump:
			rise = profile.jump_speed * 0.7
		vertical = up * move_toward(velocity.dot(up), rise, 12.0 * delta)
		_jump = false
		_ground = true
		_air = 0.0
		velocity = flat + vertical
		move_and_slide()
		return
	# En el salto del mordisco va a su velocidad desde el primer instante.
	flat = heading * speed if _leaping and _attack_left > 0.0 else flat.move_toward(heading * speed, ACCEL * delta)
	var on_floor := is_on_floor()
	if on_floor:
		if _air > 0.0:
			_land()
		_air = 0.0
	if _jump and on_floor:
		vertical = up * profile.jump_speed * (0.6 if _leaping else 1.0)
	elif on_floor:
		vertical = -up * STICK
		_ground = true
	else:
		_air += delta
		_fall_speed = maxf(_fall_speed, -velocity.dot(up))
		_probe_left -= delta
		if _probe_left <= 0.0:
			_probe_left = PROBE_INTERVAL
			_ground = _ground_below(up)
		if _ground:
			vertical -= up * gravity * delta
		else:
			vertical = Vector3.ZERO
			flat = Vector3.ZERO
	_jump = false
	velocity = flat + vertical
	move_and_slide()


## Toca el suelo tras estar en el aire: si caía muy deprisa, se hace daño.
func _land() -> void:
	var extra := _fall_speed - profile.fall_safe
	_fall_speed = 0.0
	if extra > 0.0:
		take_damage(extra * profile.fall_damage)


func _unstick(heading: Vector3, speed: float, distance: float, delta: float) -> void:
	if get_real_velocity().dot(heading) >= speed * STUCK_RATIO:
		_stuck = maxf(_stuck - delta * 2.0, 0.0)
		return
	_stuck += delta
	_jump_left -= delta
	if _swimming and _jump_left <= 0.0 and _stuck > 0.5:
		_jump_left = JUMP_EVERY * 2.0
		_jump = true
	elif is_on_floor() and _jump_left <= 0.0 and _stuck > 0.25:
		_jump_left = JUMP_EVERY
		if _wall_ahead(heading):
			_steer_left = minf(_steer_left, 0.0)
		else:
			_jump = true
	if mode == Mode.FOLLOW and task != Task.HUNT and _stuck > STUCK_TELEPORT and distance > STUCK_FAR \
			and (_path_tries >= PATH_TRIES or _stuck > STUCK_TELEPORT * 2.0) and _teleport():
		_stuck = 0.0


func _ledge_ahead(heading: Vector3, drop: float) -> bool:
	if heading == Vector3.ZERO or not is_on_floor() or _swimming:
		return false
	var up := up_direction
	var pace := velocity.slide(up).length()
	var look := profile.body_length * 0.5 + 0.3 + pace * pace / (2.0 * ACCEL)
	var space := get_world_3d().direct_space_state
	for k in LEDGE_SAMPLES:
		var at := global_position + heading * look * k
		var query := PhysicsRayQueryParameters3D.create(at + up * LEDGE_UP, at - up * drop,
			PhysicsLayers.WORLD, [get_rid()])
		if space.intersect_ray(query).is_empty():
			return true
	return false


func _blocked_by_ledge() -> void:
	_stuck = 0.0
	_path = PackedVector3Array()
	_path_index = 0
	_steer_left = minf(_steer_left, 0.0)


func _wall_ahead(heading: Vector3) -> bool:
	var from := global_position + up_direction * WALL_HEIGHT
	var query := PhysicsRayQueryParameters3D.create(from, from + heading * (profile.body_length * 0.5 + WALL_REACH),
		PhysicsLayers.WORLD, [get_rid()])
	return not get_world_3d().direct_space_state.intersect_ray(query).is_empty()


## Aparece a BEHIND m del jugador, por detrás de hacia donde va, en un sitio a la vista del jugador y con
## suelo. Lo que llevaba en la boca viene con ella. Falso si no hay sitio.
func _teleport() -> bool:
	if is_held_aboard():
		return false
	var space := get_world_3d().direct_space_state
	var up := (_player.global_position - _terrain.global_position).normalized()
	var chest := _player.global_position + up * 1.0
	var body := _player as CharacterBody3D
	var back := _tangent(-body.velocity) if body != null else Vector3.ZERO
	if back == Vector3.ZERO:
		back = _tangent(global_position - _player.global_position)
	if back == Vector3.ZERO:
		back = _tangent(Vector3.FORWARD)
	for angle in TELEPORT_ANGLES:
		var spot := chest + back.rotated(up, deg_to_rad(angle)) * BEHIND
		var clear := PhysicsRayQueryParameters3D.create(chest, spot, PhysicsLayers.WORLD)
		if not space.intersect_ray(clear).is_empty():
			continue
		var down := PhysicsRayQueryParameters3D.create(spot, spot - up * 4.0, PhysicsLayers.WORLD)
		var hit := space.intersect_ray(down)
		if hit.is_empty() or (_kept != null and hit.collider != _kept):
			continue
		var feet := hit.position as Vector3 + up * 0.05
		var facing := _tangent(_player.global_position - feet)
		# Pegada a una borda, un mástil o una pared, la cápsula quedaría metida dentro (_fits_at).
		if not _fits_at(feet, up, facing):
			continue
		global_position = feet
		velocity = Vector3.ZERO
		_forward = facing
		_ground = true
		_path = PackedVector3Array()
		_path_dest = Vector3.INF
		reset_physics_interpolation()
		_pose(up)
		_tilt(up, 0.0, true, true)
		_hold_carry()
		return true
	return false


## Para aparecer junto al jugador al empezar la partida (AnimalCompanions).
func appear_near_player() -> bool:
	return _teleport()


## Si su cápsula cabe con los pies en [feet] (mundo), mirando a [facing], sin meterse en el mundo:
## terreno, construcciones, barcos. Como Companion._fits_at: metida en un casco, el barco o ella salen
## despedidos.
func _fits_at(feet: Vector3, up: Vector3, facing: Vector3) -> bool:
	if _capsule == null:
		return true
	if facing == Vector3.ZERO:
		facing = _tangent(Vector3.FORWARD if absf(up.z) < 0.9 else Vector3.RIGHT)
	var probe := CapsuleShape3D.new()
	probe.radius = _capsule.radius * 0.9
	probe.height = maxf(_capsule.height - 0.1, probe.radius * 2.0)
	# Tumbada a lo largo de [facing], como en setup.
	var frame := Basis(up.cross(facing).normalized(), up, facing) * Basis(Vector3.RIGHT, PI * 0.5)
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = probe
	query.transform = Transform3D(frame, feet + up * (_capsule.radius + 0.05))
	query.collision_mask = PhysicsLayers.WORLD
	query.exclude = [get_rid()]
	return get_world_3d().direct_space_state.intersect_shape(query, 1).is_empty()


func _ground_below(up: Vector3) -> bool:
	var from := global_position + up * 0.4
	var query := PhysicsRayQueryParameters3D.create(from, from - up * PROBE_DEPTH, PhysicsLayers.WORLD)
	query.exclude = [get_rid()]
	if not get_world_3d().direct_space_state.intersect_ray(query).is_empty():
		return true
	return _sea_below()


## Si debajo tiene mar abierto: el agua la recoge aunque el fondo quede a más de PROBE_DEPTH m (o aún no
## tenga colisión). Sin esto, la que caía de un barco en alta mar se quedaba parada en el aire.
func _sea_below() -> bool:
	var loader: Node3D = _player.get("planet") if _player != null else null
	var core: Variant = loader.get("planet") if loader != null else null
	if core == null or not core.has_water:
		return false
	var center := loader.global_position
	var sea: float = core.radius - core.water_radius
	var offset := global_position - center
	var r := offset.length()
	if r <= sea:
		return false
	# El terreno (sin cuevas) en el punto del nivel del mar que tiene debajo: si queda por encima, es mar.
	return core.get_ground_sdf(center + offset / r * sea) > 0.0


func _face(direction: Vector3, delta: float) -> void:
	var want := _tangent(direction)
	if want == Vector3.ZERO:
		return
	var up := up_direction
	var angle := _forward.signed_angle_to(want, up)
	var turn := profile.turn_rate * delta
	_forward = _tangent(_forward.rotated(up, clampf(angle, -turn, turn)))


func _pose(up: Vector3) -> void:
	var forward := _tangent(_forward)
	if forward == Vector3.ZERO:
		forward = _tangent(Vector3.FORWARD if absf(up.z) < 0.9 else Vector3.RIGHT)
	_forward = forward
	global_basis = Basis(up.cross(forward), up, forward)


## Inclina el modelo (no el cuerpo, que sigue recto con la gravedad) con el suelo: en una cuesta el morro
## sube o baja con ella y no se quedan las patas de un lado hundidas y las del otro en el aire. Lo mide con
## rayos bajo el pecho, la cadera y los lados, y lo baja hasta el suelo bajo su centro (la cápsula,
## tumbada, se apoya en una cuesta por un extremo). En el aire, nadando o sin suelo en un extremo, vuelve a
## recto. [probe] falso: no sondea (lejos del jugador) y se queda como está; [snap]: sin suavizar.
func _tilt(up: Vector3, delta: float, probe := true, snap := false) -> void:
	if _model == null or not probe:
		return
	var want := Vector3.ZERO
	if not _swimming and _air <= FALL_AFTER:
		var forward := _tangent(_forward)
		var left := up.cross(forward)
		var reach := profile.body_length * TILT_REACH
		var side := profile.body_radius * TILT_SIDE
		var front := _ground_height(forward * reach, up)
		var rear := _ground_height(-forward * reach, up)
		if is_finite(front) and is_finite(rear):
			want.x = clampf(atan2(front - rear, reach * 2.0), -deg_to_rad(TILT_MAX.x), deg_to_rad(TILT_MAX.x))
			want.z = clampf((front + rear) * 0.5, -TILT_DROP, TILT_DROP)
			var l := _ground_height(left * side, up)
			var r := _ground_height(-left * side, up)
			if is_finite(l) and is_finite(r):
				want.y = clampf(atan2(l - r, side * 2.0), -deg_to_rad(TILT_MAX.y), deg_to_rad(TILT_MAX.y))
	_tilt_now = want if snap else _tilt_now.lerp(want, 1.0 - exp(-TILT_RATE * delta))
	# Modelo: +Z adelante, +X a la izquierda. Girar en X con ángulo positivo baja el morro.
	var lean := Basis(Vector3.BACK, _tilt_now.y) * Basis(Vector3.RIGHT, -_tilt_now.x)
	_model.transform = Transform3D(lean, Vector3.UP * _tilt_now.z) * _model_rest


## La altura (m, por [up]) del suelo bajo [offset] desde su posición, o INF si no hay.
func _ground_height(offset: Vector3, up: Vector3) -> float:
	var at := global_position + offset
	var query := PhysicsRayQueryParameters3D.create(at + up * TILT_RAY_UP, at - up * TILT_RAY_DOWN,
		PhysicsLayers.WORLD, [get_rid()])
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	return INF if hit.is_empty() else (hit.position as Vector3 - global_position).dot(up)


## Lo que la aparta de los compañeros y de las otras mascotas que tiene encima (en el plano, o cero).
## Sin normalizar: crece desde cero al entrar a APART m; normalizado, rozar el borde ya daba el empujón
## entero y el rumbo saltaba de un lado a otro al entrar y salir (las dos mascotas, juntas, temblaban).
func _apart() -> Vector3:
	var push := Vector3.ZERO
	for group in [Companion.GROUP, GROUP]:
		for node in get_tree().get_nodes_in_group(group):
			var other := node as Node3D
			if other == null or other == self:
				continue
			var away := (global_position - other.global_position).slide(up_direction)
			var d := away.length()
			if d > 0.01 and d < APART:
				push += away / d * (1.0 - d / APART)
	return push.slide(up_direction)


## Como Companion.steer: en línea recta y, si una pared se lo impide (o no avanza), por un camino de
## GroundPath. [moving]: el destino se mueve (el jugador, una presa).
func steer(dest: Vector3, reach: float, delta: float, moving := false) -> Vector3:
	var to_local := _terrain.global_transform.affine_inverse()
	var from_local := _terrain.global_transform
	var dest_local := to_local * dest
	var slack := maxf(2.0, (dest - global_position).length() * 0.3) if moving else 1.0
	if not _path_dest.is_finite() or _path_dest.distance_to(dest_local) > slack:
		if not moving or not _path_dest.is_finite():
			_path = PackedVector3Array()
		_path_dest = dest_local
		_path_tries = 0
		_steer_best = INF
		_steer_left = REPATH
	if _swimming:
		_path = PackedVector3Array()
		return _tangent(dest - global_position)
	var up := up_direction
	var aim := dest
	while _path_index < _path.size():
		var point := from_local * _path[_path_index]
		if (point - global_position).slide(up).length() > WAYPOINT:
			aim = point
			break
		_path_index += 1
		_steer_best = INF
		_steer_left = REPATH
	if _path_index >= _path.size():
		_path = PackedVector3Array()
		_path_index = 0
	var distance := (aim - global_position).slide(up).length()
	_search_cool -= delta
	if moving and _path.is_empty():
		_steer_best = INF
		var blocked := _stuck > CHASE_STUCK
		if not blocked:
			_look_left -= delta
			if _look_left <= 0.0:
				_look_left = LOOK_EVERY
				blocked = _blocked_ahead(aim, distance, up)
		_steer_left = 0.0 if blocked and _search_cool <= 0.0 else REPATH
	elif distance < _steer_best - PROGRESS:
		_steer_best = distance
		_steer_left = REPATH
	else:
		_steer_left -= delta
		if _steer_left <= -PATH_RETRY:
			_path_tries = 0
	if not moving and _path.is_empty() and _path_tries == 0 and _steer_left > 0.0:
		_look_left -= delta
		if _look_left <= 0.0:
			_look_left = LOOK_EVERY
			if _blocked_ahead(aim, distance, up):
				_steer_left = 0.0
	if _steer_left <= 0.0 and _path_tries < PATH_TRIES:
		_path_tries += 1
		_steer_left = REPATH * 2.0
		_steer_best = INF
		_search_cool = REPATH
		var found := GroundPath.find(self, global_position, dest, up, reach)
		_path = PackedVector3Array()
		for point in found:
			_path.append(to_local * point)
		_path_index = 1 if _path.size() > 1 else 0
	if not _path.is_empty():
		_ledge_drop = GroundPath.DROP + 0.2
	return _tangent(aim - global_position)


func _blocked_ahead(aim: Vector3, distance: float, up: Vector3) -> bool:
	var ahead := (aim - global_position).slide(up)
	if ahead.length_squared() < 0.01:
		return false
	var reach := ahead.normalized() * minf(distance, WALL_LOOK)
	var space := get_world_3d().direct_space_state
	for height in WALL_LOOK_HEIGHTS:
		var from := global_position + up * height
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(from, from + reach,
			PhysicsLayers.WORLD, [get_rid()]))
		if not hit.is_empty() and absf((hit.normal as Vector3).dot(up)) < 0.5:
			return true
	return false


func _tangent(v: Vector3) -> Vector3:
	var up := (global_position - _terrain.global_position).normalized() if _terrain != null else Vector3.UP
	var t := v - up * v.dot(up)
	return t.normalized() if t.length_squared() > 1e-8 else Vector3.ZERO


# --- Agua y barcos (como Companion) ---------------------------------------------------------------

func _update_swim() -> void:
	var loader: Node3D = _player.get("planet")
	var core: Variant = loader.get("planet") if loader != null else null
	if core == null or not core.has_water:
		_set_swimming(false)
		return
	var center := loader.global_position
	var sea: float = core.radius - core.water_radius
	var r := global_position.distance_to(center)
	var sampler := _player.get("water_sampler") as WaterHeightSampler
	var reach := sea + (sampler.max_wave_height() if sampler != null else 0.0)
	# En una cueva bajo tierra firme el mar no llega (Planet.is_sea_blocked).
	if r > reach or core.is_sea_blocked(global_position):
		_set_swimming(false)
		return
	var surface := sea
	if sampler != null:
		surface += sampler.get_height_at(global_position, float(_player.get("current_water_time")),
			loader.get("global_pos"))
	_water_r = surface
	_water_center = center
	var depth := surface - r
	var swim := depth >= profile.swim_depth
	if _swimming and not swim:
		var down := (global_position - center) / r
		var bottom := center + down * (surface - profile.swim_leave)
		var query := PhysicsRayQueryParameters3D.create(global_position + down * 0.15, bottom,
			PhysicsLayers.WORLD, [get_rid()])
		swim = depth > -0.2 and get_world_3d().direct_space_state.intersect_ray(query).is_empty()
	_set_swimming(swim and not GridManager.is_point_in_dry_interior(global_position))


func _set_swimming(on: bool) -> void:
	if on == _swimming:
		return
	_swimming = on
	floor_snap_length = 0.0 if on else 0.35
	_anim = &""
	if on:
		_attack_left = 0.0
		_hit_at = -1.0
		_leaping = false


func is_kept_aboard() -> bool:
	if _kept != null and (not is_instance_valid(_kept) or _kept.is_fading()):
		_kept = null
	return _kept != null


## Si va de pie en un barco que se sigue simulando (no congelado de lejos, set_far_frozen).
func _riding() -> bool:
	return is_kept_aboard() and not _kept.far_frozen


## Lejos del jugador pero a bordo de un barco que se mueve: quieta en cubierta, con física, para que el
## barco la lleve (como Companion._ride).
func _ride(up: Vector3, delta: float) -> void:
	_moving = false
	_move(Vector3.ZERO, 0.0, up, delta)
	_watch_deck(up)
	_pose(up)
	_animate(delta)


func is_held_aboard() -> bool:
	return is_kept_aboard() and _player != null and is_instance_valid(_player) \
		and not _kept.contains_point(_player.global_position, 0.5)


func _let_off(to := Vector3.INF) -> void:
	if not is_kept_aboard() or (to.is_finite() and _kept.contains_point(to, 0.5)):
		return
	_released = _kept
	_kept = null


func _watch_deck(up: Vector3) -> void:
	if _swimming:
		_kept = null
		_released = null
		return
	if not is_on_floor():
		return
	for i in get_slide_collision_count():
		var hit := get_slide_collision(i)
		if hit.get_normal().dot(up) < 0.7:
			continue
		var ship := hit.get_collider() as DynamicGridBody
		if ship == null or ship.movement_type != DynamicGridBody.MovementType.BOAT:
			_kept = null
			_released = null
		elif ship != _released:
			_kept = ship
		return


func _off_deck(heading: Vector3) -> bool:
	if heading == Vector3.ZERO or _swimming or not is_kept_aboard():
		return false
	var up := up_direction
	var pace := velocity.slide(up).length()
	var look := profile.body_length * 0.5 + DECK_MARGIN + pace * pace / (2.0 * ACCEL)
	var space := get_world_3d().direct_space_state
	for extra: float in [0.0, DECK_SECOND]:
		var at := global_position + heading * (look + extra)
		var query := PhysicsRayQueryParameters3D.create(at + up * DECK_UP, at - up * DECK_DROP,
			PhysicsLayers.WORLD, [get_rid()])
		query.hit_back_faces = false
		var hit := space.intersect_ray(query)
		if hit.is_empty() or hit.collider != _kept:
			return true
	return false


# --- Vida -----------------------------------------------------------------------------------------

func _fall_down(say := true) -> void:
	_end_task()
	_goto = Vector3.INF
	_attack_left = 0.0
	_hit_at = -1.0
	_leaping = false
	_hurt_left = 0.0
	_down_left = profile.down_time
	_rising = false
	health = 0.0
	var clip := profile.pick_clip(_anim_player, profile.clip_down, [profile.clip_lie, profile.clip_sit])
	# Al cargar la partida ya está en el suelo: sin la caída.
	if not say and _anim_player.has_animation(profile.clip_down_idle):
		clip = profile.clip_down_idle
	_play(clip, 0.15, true, profile.clip_down_idle if clip == profile.clip_down else &"")
	_whine_left = _rng.randf_range(1.5, 3.0)
	_pant_left = 0.0
	if say:
		_say(profile.sound_hurt)
		_notify(tr("PET_DOWN") % profile.display_name)
	downed.emit()


func _lie(up: Vector3, delta: float) -> void:
	_down_left -= delta
	_move(Vector3.ZERO, 0.0, up, delta)
	_pose(up)
	_tilt(up, delta)
	_whine_left -= delta
	if _whine_left <= 0.0 and not _rising:
		_whine_left = _rng.randf_range(profile.whine_every.x, profile.whine_every.y)
		_say(profile.sound_whine, true)
	if _down_left > 0.0:
		return
	# Se levanta (sigue en el suelo mientras dura el clip) y luego vuelve en sí.
	if not _rising:
		var rise := profile.pick_clip(_anim_player, profile.clip_rise)
		if rise != &"":
			_rising = true
			_down_left = _anim_player.get_animation(rise).length * 0.9
			_play(rise, 0.25, true)
			return
	_rising = false
	_down_left = 0.0
	health = profile.max_health * profile.rise_health
	_since_hit = 0.0
	_idle = 0.0
	_play(_clip_idle(), 0.3 if profile.clip_rise != &"" else 0.6)
	risen.emit()


func _recover(delta: float) -> void:
	if health >= profile.max_health or _since_hit < profile.regen_after:
		return
	health = minf(health + profile.regen * delta, profile.max_health)


# --- Voz ------------------------------------------------------------------------------------------

## Suena [id] (un evento de CombatFx: "combat_<id>") en su cabeza, con su tono; la voz la sigue
## mientras dura. [mouth]: es con la boca abierta (ladrar, gemir, jadear) y con algo en ella no puede.
func _say(id: StringName, mouth := false) -> void:
	if id == &"" or not is_inside_tree() or (mouth and _carry != null):
		return
	var ev := AudioManager.get_event(StringName("combat_" + String(id)))
	if ev == null:
		return
	var voice := AudioManager.play_event_3d(ev, _voice_spot(),
		{"source_id": get_instance_id(), "pitch": ev.roll_pitch() * profile.voice_pitch})
	if voice != null:
		_voice = voice


func _speaking() -> bool:
	return is_instance_valid(_voice) and _voice.playing and _voice.get_meta(&"source_id", 0) == get_instance_id()


## Su cabeza, oída desde los ojos del jugador (AudioManager.heard_from_player): va con él, y en
## tercera persona no tiene que oírse más flojo que en primera solo porque la cámara se aleje.
func _voice_spot() -> Vector3:
	return AudioManager.heard_from_player(global_position + up_direction * profile.body_height
		+ _forward * profile.body_length * 0.5)


func _follow_voice() -> void:
	if _speaking():
		_voice.global_position = _voice_spot()


## De pie: jadea tras correr un rato (una vez y otra mientras le dura, sin pisar otra voz suya) y, con
## poca vida y quieta, gime de vez en cuando.
func _voice_tick(delta: float) -> void:
	var speed := get_real_velocity().slide(up_direction).length()
	var running := speed > profile.trot_speed * 1.2 and not _swimming
	if running:
		_run_time += delta
		if _run_time > profile.pant_after:
			_pant_left = profile.pant_for
	else:
		_run_time = maxf(_run_time - delta * 2.0, 0.0)
		if _pant_left > 0.0:
			_pant_left -= delta
			if not _swimming and not _speaking():
				_say(profile.sound_pant, true)
	if not _moving and health < profile.max_health * profile.hurt_idle_below:
		_whine_left -= delta
		if _whine_left <= 0.0:
			_whine_left = 2.0 * _rng.randf_range(profile.whine_every.x, profile.whine_every.y)
			if not _speaking():
				_say(profile.sound_whine, true)


func _notify(text: String) -> void:
	var hotbar: Node = _player.get("hotbar") if _player != null and is_instance_valid(_player) else null
	if hotbar != null:
		hotbar.notify(text)


# --- Animación ------------------------------------------------------------------------------------

## De pie y quieta: la de alerta o, con poca vida (hurt_idle_below), la de herida.
func _clip_idle() -> StringName:
	if health < profile.max_health * profile.hurt_idle_below:
		var hurt := profile.pick_clip(_anim_player, profile.clip_idle_hurt)
		if hurt != &"":
			return hurt
	return profile.pick_clip(_anim_player, profile.clip_idle, [profile.clip_sit, profile.clip_walk])


## La marcha a la velocidad a la que va; quieta, de pie o (un rato) sentada o tumbada. El mordisco, el
## respingo y la caída los pone quien los empieza.
## De vez en cuando alza una oreja o las dos (poco: cada ear_every s), si no nada ni está malherida.
func _animate_ears(delta: float) -> void:
	if _ears == null or profile.ear_clips.is_empty():
		return
	_ear_left -= delta
	if _ear_left > 0.0 or _swimming or is_down() or _ears.current_animation != profile.clip_ears:
		return
	_ear_left = _rng.randf_range(profile.ear_every.x, profile.ear_every.y)
	var clip := profile.ear_clips[_rng.randi() % profile.ear_clips.size()]
	if _ears.has_animation(clip):
		_ears.play(clip, 0.2)


func _animate(delta: float) -> void:
	_animate_ears(delta)
	if _attack_left > 0.0:
		return
	if _hurt_left > 0.0:
		if not _moving:
			return
		_hurt_left = 0.0
	var p := profile
	var up := up_direction
	var real := get_real_velocity()
	var speed := real.slide(up).length()
	if _swimming:
		if _moving and speed > 0.15:
			_play(p.pick_clip(_anim_player, p.clip_swim, [p.clip_walk]))
			_anim_player.speed_scale = clampf(speed / p.swim_clip_speed, CLIP_RATE.x, CLIP_RATE.y)
		else:
			_play(p.pick_clip(_anim_player, p.clip_swim_idle, [p.clip_swim, p.clip_idle]))
		return
	if _air > FALL_AFTER and not _ground_close():
		_play(p.pick_clip(_anim_player, p.clip_fall, [p.clip_jump]))
		return
	if _moving and speed > 0.15:
		var trot := p.pick_clip(_anim_player, p.clip_trot)
		# Cambia de marcha a medio camino entre una y otra, o antes si el clip ya no da para más sin patinar.
		var top := Vector2(minf((p.walk_speed + p.trot_speed) * 0.5, p.walk_clip_speed * CLIP_RATE.y * 0.85),
			minf((p.trot_speed + p.run_speed) * 0.5, p.trot_clip_speed * CLIP_RATE.y * 0.85))
		if trot == &"":
			top.y = top.x
		top.y = maxf(top.y, top.x)
		var gait := 2 if speed > top.y else (1 if speed > top.x else 0)
		if gait < _gait and speed > top[gait] - GAIT_MARGIN:
			gait = _gait
		_gait = gait
		var clip := p.pick_clip(_anim_player, p.clip_walk)
		var clip_speed := p.walk_clip_speed
		if gait == 1 and trot != &"":
			clip = trot
			clip_speed = p.trot_clip_speed
		elif gait >= 1:
			clip = p.pick_clip(_anim_player, p.clip_run, [p.clip_walk])
			clip_speed = p.run_clip_speed
		_play(clip)
		_anim_player.speed_scale = clampf(speed / maxf(clip_speed, 0.05), CLIP_RATE.x, CLIP_RATE.y)
		return
	var lie := p.pick_clip(_anim_player, p.clip_lie)
	if task == Task.HUNT:
		_play(_clip_idle())
	elif mode == Mode.WAIT and lie != &"" and _idle > p.lie_after:
		_play(lie, 0.5)
	elif _idle > p.sit_after or _proud_left > 0.0 or task == Task.GUARD:
		_play(p.pick_clip(_anim_player, p.clip_sit, [p.clip_idle]), 0.4)
	elif _sniff(delta):
		pass
	else:
		_play(_clip_idle())


## De pie y quieta un rato, de vez en cuando olfatea el suelo (una vez el clip entero). Cierto si empieza.
func _sniff(delta: float) -> bool:
	_sniff_left -= delta
	if _sniff_left > 0.0 or _idle < 1.5 or task != Task.NONE:
		return false
	_sniff_left = _rng.randf_range(profile.sniff_every.x, profile.sniff_every.y)
	var clip := profile.pick_clip(_anim_player, profile.clip_sniff)
	if clip == &"":
		return false
	_hurt_left = _anim_player.get_animation(clip).length
	_play(clip, 0.3, true)
	_say(profile.sound_sniff)
	return true


## Si hay suelo a poco más de un palmo bajo los pies (un escalón, una cuesta abajo): no es una caída.
func _ground_close() -> bool:
	var from := global_position + up_direction * 0.2
	var query := PhysicsRayQueryParameters3D.create(from, from - up_direction * 1.0, PhysicsLayers.WORLD, [get_rid()])
	return not get_world_3d().direct_space_state.intersect_ray(query).is_empty()


## Pone [anim] (si no está ya, o de nuevo con [again]); si tiene entrada (profile.clip_intros), primero
## ella y luego el clip. [then] va detrás de [anim] cuando acaba (uno sin bucle).
func _play(anim: StringName, blend := BLEND, again := false, then := &"") -> void:
	if anim == &"" or (_anim == anim and not again):
		return
	_anim = anim
	_anim_player.speed_scale = 1.0
	_anim_player.clear_queue()
	var intro: StringName = profile.clip_intros.get(anim, &"")
	if intro != &"" and not again and _anim_player.has_animation(intro):
		_anim_player.play(intro, blend)
		_anim_player.queue(anim)
		return
	_anim_player.play(anim, blend)
	if again:
		_anim_player.seek(0.0, true)
	if then != &"" and _anim_player.has_animation(then):
		_anim_player.queue(then)
