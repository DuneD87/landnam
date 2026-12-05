class_name Minion
extends NPCController

## Esbirro de Cthulhu (Abyssal Maw): una criatura de 1,58 m que vive en comuna sobre el monstruo. Es una
## fiera más (CombatState con su perfil, Perception, Devouring si mata a alguien), con lo que las
## demás no tienen:
##   - Nada. En agua honda flota con la espalda a flor de agua (o de pie, pataleando, si va despacio) y
##     va deprisa (SWIM_SPEED), dejando estela (HullWaves, como un vadeador) y rocío. Al tocar fondo en
##     la orilla se pone a correr; al meterse en agua honda, nada. El agua no la esquiva
##     (AIController.amphibious).
##   - Salta desde Cthulhu (leap): un arco hasta el mar, con su clip, y al caer nada hacia su presa.
##   - En el agua no pelea con quien nada: un compañero nadando a su alcance se lo lleva al fondo
##     (_try_snatch, Companion.drag_under) y deja un charco de sangre en la superficie (WaterBloodPool).
##   - Aborda: con su presa en un barco nada hasta el casco, trepa por él (climb) y remonta la borda
##     (board) hasta la cubierta. Mientras trepa va pegado al casco y se mueve con él; un golpe lo tira
##     al agua. En cubierta el barco lo lleva (_carry_deck). Como mucho BOARD_MAX a la vez por barco
##     (trepando o en cubierta); los demás esperan en el agua, en el corro, a que caiga alguno.
## Muriendo en el agua se hunde.
##
## Clips (models/monsters/minion/minion.glb, tools/monsters/blender/export_minion.py): idle, run, swim,
## idle_water, leap, claws (zarpazos), devour (comer), climb, board, y aún sin usar grab. La muerte no
## tiene clip todavía: se cae de lado (_ensure_death_clip).

const MINION_GROUP := &"cthulhu_minion"
const SCENE_PATH := "res://scenes/monsters/Minion.tscn"
## Nado: velocidad (m/s), hondura del origen (los pies) bajo la superficie nadando y en el sitio, desde
## qué hondura de los pies se pone a nadar, y lo que tira la flotación hacia su altura (1/s).
const SWIM_SPEED := 9.0
const SWIM_DEPTH := 0.62
const TREAD_DEPTH := 0.92
const SWIM_ENTER := 0.75
const BUOYANCY := 3.5
## La altura del agua, simplificada para 80 (medido en juego: con get_height_at, el de los barcos, eran
## 5–9 ms por fotograma). Una sola evaluación de las olas en su sitio (rest_displacement, sin buscar el
## punto que el desplazamiento lateral trae debajo: queda un desfase en el vaivén que no se ve), sin el
## rizo de menos de WAVE_MIN_LENGTH m, y cada tantos pasos de física: SAMPLE_EVERY cerca de la cámara,
## SAMPLE_EVERY_FAR más allá de SAMPLE_NEAR m y SAMPLE_EVERY_LAND en tierra (ahí solo importa saber
## cuándo vuelve a lo hondo). Entre muestras se prolonga con lo que subía o bajaba (_wave_rate).
const SAMPLE_EVERY := 8
const SAMPLE_EVERY_FAR := 24
const SAMPLE_NEAR := 120.0
const SAMPLE_EVERY_LAND := 30
const WAVE_MIN_LENGTH := 6.0
## Lo más que se prolonga una muestra (s) y lo más deprisa que sube o baja la superficie (m/s).
const WAVE_PREDICT_MAX := 0.6
const WAVE_RATE_MAX := 3.0
## Y se comparte por celdas de WAVE_CELL m (relativas al planeta) durante WAVE_CACHE_MS: apiñados en
## un corro, uno la calcula y los demás la leen.
const WAVE_CELL := 3.0
const WAVE_CACHE_MS := 100
## Ritmo del clip de nadar a SWIM_SPEED (el clip no avanza: es lo que se ve bien).
const SWIM_ANIM_RATE := 1.6
## Estela: hasta dónde de la cámara (m), su forma y su tope de altura (m).
const WAKE_REACH := 450.0
const WAKE_LENGTH := 1.2
const WAKE_BEAM := 0.35
const WAKE_MAX := 0.35
## Rocío nadando deprisa: cada cuánto (s), desde qué velocidad (m/s) y hasta dónde de la cámara (m; los
## rociones son de centímetros).
const SPRAY_EVERY := 0.1
const SPRAY_SPEED := 4.0
const SPRAY_RANGE := 150.0
## Hasta dónde (m) huele a su presa: más cerca no la pierde aunque no la vea, y si se queda parado
## vuelve a por ella.
const PREY_SENSE := 1500.0
## Salto: el impulso del clip (F8 a 30 fps).
const LEAP_IMPULSE_AT := 8.0 / 30.0
## Los clips que son ciclos (en el .glb vienen sin bucle).
const LOOPS: Array[StringName] = [&"idle", &"idle_water", &"swim", &"run"]
## Ritmo (con la comuna entera, 80, la IA y la física de todos cada paso no caben). Nadando lejos de
## su presa (más de GLIDE_FROM m) en mar abierto, paso entero uno de cada GLIDE_STRIDE y entre medias
## se desliza (NPCController._glide). Sin turno de ataque y a más de AI_NEAR m de ella, la IA una de
## cada AI_STRIDE (la física, cada paso). Atacando o encima de ella, todo cada paso.
const GLIDE_FROM := 40.0
const GLIDE_STRIDE := 3
const AI_NEAR := 8.0
const AI_STRIDE := 3
## Coro (PoseChoir): qué clip comparte en cada estado de locomoción, y el nodo del árbol que lo
## reproduce (para unirse en la fase más cercana a la suya). Lo demás va con su árbol propio.
const CHOIR_CLIPS := {
	AnimationController.Anim.IDLE: [&"idle", &"idle"],
	AnimationController.Anim.RUN: [&"run", &"run"],
	AnimationController.Anim.SPRINT: [&"run", &"run"],
	AnimationController.Anim.SWIM: [&"swim", &"swim"],
	AnimationController.Anim.SWIM_IDLE: [&"idle_water", &"swim_idle"],
}
## Segundos en el mismo estado antes de unirse: el cambio de clip lo funde su árbol, y entra al coro
## cuando la mezcla ya ha terminado.
const CHOIR_SETTLE := 0.5
const MODEL := preload("res://models/monsters/minion/minion.glb")
## Muerte de reserva: lo que dura y hasta dónde se tumba (grados).
const DEATH_TIME := 0.9
const DEATH_TILT := 86.0
## Abordaje. Trepando sube CLIMB_SPEED m/s; el clip climb, a ritmo 1, CLIMB_CLIP_SPEED (medido: la mano
## que agarra baja 0,45 m en 0,93 s), así que va a CLIMB_SPEED / CLIMB_CLIP_SPEED. Con los pies a
## CLIMB_GAP m de la pared (en el clip las manos la tocan a 0,21–0,26 m y las puntas de los pies a 0,3).
const CLIMB_SPEED := 1.3
const CLIMB_CLIP_SPEED := 0.48
const CLIMB_GAP := 0.28
## Fundido entre vueltas del clip de trepar (s): se relanza antes de acabar, sobre su misma pose.
const CLIMB_FADE := 0.1
## A cuánto del casco (m, en plano, desde los pies) se agarra, y desde cuánto nada derecho hacia él
## (con la presa a bordo el corro no vale: lo dejaría esperando en el agua).
const CLIMB_REACH := 0.9
const APPROACH_REACH := 14.0
## Cada cuántos pasos mira si su presa está a bordo y dónde queda el casco.
const PROBE_EVERY := 6
## Pasos seguidos sin pared antes de soltarse, lo más que trepa (s), y lo que tarda en volver a
## agarrarse tras soltarse o caerse (s).
const CLIMB_LOST := 6
const CLIMB_MAX_TIME := 40.0
const REGRAB_DELAY := 2.5
## board: agarra la borda a BOARD_EDGE m sobre los pies (lo que sube el clip: 1,35 m arriba y 0,94
## adelante, en el hueso Raiz, que aquí se vuelve recorrido del cuerpo), a ritmo BOARD_RATE. Acaba de
## pie BOARD_IN m dentro de la cara del casco, o en el primer sitio con suelo y hueco más adentro (hasta
## BOARD_SCAN m, y hasta BOARD_DROP m por debajo de la borda: una cubierta tras la regala).
const BOARD_EDGE := 1.5
const BOARD_RATE := 1.25
const BOARD_IN := 0.65
const BOARD_SCAN := 2.5
const BOARD_DROP := 2.5
const BOARD_STEP := 0.15
const BOARD_FPS := 30.0
## Altura libre (m) que pide para ponerse de pie, y lo más inclinado (coseno) que es suelo.
const STAND_ROOM := 1.3
const FLOOR_DOT := 0.7
## Una pared, por su normal frente a la vertical (coseno): entre techo y suelo.
const WALL_DOT_MIN := -0.4
const WALL_DOT_MAX := 0.65
## Lo que su presa tiene que estar por encima de sus pies (m) para que suba a por ella.
const TARGET_ABOVE := 0.8
## Sin pisar la cubierta (un cabeceo, un salto) se sigue contando a bordo este tiempo (s).
const DECK_GRACE := 0.4

## Llevarse al fondo a un compañero que nada: a cuánto de él (m, en plano y en vertical), y la zambullida
## que da con él (lo que baja, m, y lo que tarda en bajar y volver, s).
const SNATCH_REACH := 2.2
const SNATCH_DEPTH_REACH := 2.0
const DIVE_DEPTH := 2.2
const DIVE_TIME := 1.8

## Como mucho tantos a la vez trepando por un mismo barco o en su cubierta (vivos): 80 a bordo, cada uno
## con su animación y su pelea, hundían el juego. Los demás esperan nadando en el corro (baratos, en el
## coro) y suben según caen los de arriba o se van al agua.
const BOARD_MAX := 10

enum Climb { NONE, CLIMB, BOARD }

## En el aire, saltando desde Cthulhu.
var leaping := false
## A quién va (lo pone quien la suelta): en cuanto cae al agua va a por él.
var prey: Node3D

## El recorrido del hueso Raiz en board (en su espacio, a BOARD_FPS), que el clip ya no lleva.
static var _board_root := PackedVector3Array()
## Los que han empezado a trepar y aún siguen en el barco (trepando o en cubierta); _boarders_on los
## limpia.
static var _boarders: Array = []

static var _wave_cache := {}
static var _wave_cache_msec := 0
## Un muestreador para todos (cada uno relee cada fotograma los parámetros del mar).
static var _shared_sampler: WaterHeightSampler

var _leap_velocity := Vector3.ZERO
## La última muestra de las olas (altura sobre el mar en reposo, m), cuándo (s) y cómo cambiaba (m/s).
var _wave_h := 0.0
var _wave_t := -1.0
var _wave_rate := 0.0
## Radio de la superficie del agua aquí (o -INF lejos del mar).
var _surface := -INF
var _sample_clock := 0
var _spray_clock := 0.0
## 0 en el sitio, 1 nadando a fondo: la hondura y el ritmo del clip.
var _swim_blend := 0.0
## Coro: la malla, su esqueleto propio (ruta), la voz en la que está ("" si va por su cuenta), el estado
## de locomoción que canta y lo que lleva en el estado actual.
var _choir_mesh: MeshInstance3D
var _own_skeleton := NodePath()
var _choir_key := ""
var _choir_anim := -1
var _choir_timer := 0.0
var _choir_last := -1
## Abordaje: en qué va, el barco al que trepa y, en su marco, el cuerpo y la normal del casco.
var _climb := Climb.NONE
var _carrier: DynamicGridBody
var _climb_local := Transform3D.IDENTITY
var _climb_normal := Vector3.ZERO
var _climb_time := 0.0
var _climb_lost := 0
var _climb_check := 0.0
## Lo que queda de la vuelta del clip de trepar (s del clip) y lo que dura.
var _clip_left := 0.0
var _climb_len := 1.0
## board: su marco (en el del barco), el recorrido del cuerpo en él, lo que se corre para casar con la
## borda (con la subida) y con donde se pone de pie (con el avance), y por dónde va (s del clip).
var _board_frame := Transform3D.IDENTITY
var _board_path := PackedVector3Array()
var _board_edge := Vector3.ZERO
var _board_rest := Vector3.ZERO
var _board_t := 0.0
## Con su presa a bordo: hacia dónde nada (al casco) y el barco; cada cuánto lo mira.
var _approach := Vector3.ZERO
var _target_boat: DynamicGridBody
var _probe_clock := 0
var _regrab_msec := 0
## En el último sondeo, si quedaba sitio en _target_boat (BOARD_MAX).
var _board_room := false
## Zambulléndose con su presa (s que le quedan).
var _dive_left := 0.0
## La cubierta que pisa y él en su marco: el barco lo lleva.
var _deck: DynamicGridBody
var _deck_local := Transform3D.IDENTITY
var _deck_miss := 0.0


## Pone en bucle los ciclos de [player] (los comparten todos los esbirros y los posados en Cthulhu).
static func prepare_clips(player: AnimationPlayer) -> void:
	for clip in LOOPS:
		var animation := player.get_animation(clip)
		if animation != null:
			animation.loop_mode = Animation.LOOP_LINEAR
	var board := player.get_animation(&"board")
	if board != null:
		_strip_board_root(board)


## board sube el hueso Raiz (1,35 m arriba, 0,94 adelante): se guarda ese recorrido y se le quita al
## clip, para que lo haga el cuerpo (si no, la cápsula se quedaría en el agua y al acabar el clip
## volvería de golpe).
static func _strip_board_root(anim: Animation) -> void:
	for track in anim.get_track_count():
		if anim.track_get_type(track) != Animation.TYPE_POSITION_3D \
				or String(anim.track_get_path(track).get_subname(0)) != "Raiz":
			continue
		if _board_root.is_empty():
			var path := PackedVector3Array()
			for i in int(ceil(anim.length * BOARD_FPS)) + 1:
				path.append(anim.position_track_interpolate(track, minf(i / BOARD_FPS, anim.length)))
			# El clip se comparte: si ya se le quitó (otro esbirro), no queda recorrido que guardar.
			if path[path.size() - 1].distance_to(path[0]) > 0.1:
				_board_root = path
		for key in anim.track_get_key_count(track):
			anim.track_set_key_value(track, key, Vector3.ZERO)


func _ready() -> void:
	var player := _anim_player()
	if player != null:
		prepare_clips(player)
		_ensure_death_clip(player)
		var climb := player.get_animation(&"climb")
		if climb != null:
			_climb_len = climb.length
	super._ready()
	add_to_group(MINION_GROUP)
	# Solo choca con el mundo (terreno, construcciones, barcos), como los compañeros: 80 cuerpos
	# empujándose en el corro eran la mitad del coste de moverlos. El corro ya los reparte.
	collision_mask = PhysicsLayers.WORLD
	# A bordo lo lleva el barco (_carry_deck), como al jugador: el enganche de plataforma de Godot solo
	# pasaría la velocidad, y además dos veces.
	platform_floor_layers = 0
	# Repartidos: los que van a ritmo no dan sus pasos enteros todos en el mismo fotograma.
	_frame_offset = randi() % (GLIDE_STRIDE * AI_STRIDE * 4)
	movement.swim_speed = SWIM_SPEED
	ai_controller.amphibious = true
	if animation_controller != null and animation_controller.animation_tree != null:
		animation_controller.animation_tree.active = true
	var meshes := npc_model.find_children("*", "MeshInstance3D", true, false) if npc_model != null else []
	if not meshes.is_empty():
		_choir_mesh = meshes[0] as MeshInstance3D
		_own_skeleton = _choir_mesh.skeleton
	HullWaves.add_wader(self)


func _exit_tree() -> void:
	_boarders.erase(self)
	_leave_choir()
	super._exit_tree()


func _anim_player() -> AnimationPlayer:
	var found := npc_model.find_children("*", "AnimationPlayer", true, false) if npc_model != null else []
	return found[0] as AnimationPlayer if not found.is_empty() else null


## Salta desde [from] (mundo) con [launch] (m/s), ya pasado el agacharse del clip: cae al mar (o donde
## caiga) y va a por [target].
func leap(from: Transform3D, launch: Vector3, target: Node3D) -> void:
	global_transform = from
	reset_physics_interpolation()
	leaping = true
	prey = target
	_leap_velocity = launch
	velocity = Vector3.ZERO
	movement.velocity = Vector3.ZERO
	# Tras el clip queda en la pose de nadar (el clip acaba en ella): cae así hasta el agua.
	movement.is_swimming = true
	var channel := get_action_channel()
	if channel != null:
		channel.play(&"leap", 1.0, 0.05, 0.35, LEAP_IMPULSE_AT)


## Va a por [target] (el jugador o uno de sus compañeros).
func hunt(target: Node3D) -> void:
	if target == null or not is_instance_valid(target) or is_dead:
		return
	prey = target
	ai_controller.target = target
	ai_controller.transition_to(detect_state)


func _physics_step(delta: float) -> void:
	var start := Time.get_ticks_usec()
	if leaping:
		_leap_step(delta)
	elif _climb != Climb.NONE:
		_climb_step(delta)
	else:
		_carry_deck()
		var water_start := Time.get_ticks_usec()
		_update_water()
		DebugStats.report_cost(&"esbirros:agua", Time.get_ticks_usec() - water_start)
		_keep_prey()
		super._physics_step(delta)
		_track_deck(delta)
		_try_snatch()
		_seek_boarding()
		_update_swim_rate()
	_update_choir(delta)
	_update_pace()
	DebugStats.report_cost(&"esbirros", Time.get_ticks_usec() - start)


## El ritmo de los pasos siguientes (ver GLIDE_FROM).
func _update_pace() -> void:
	var target: Node3D = ai_controller.target if is_instance_valid(ai_controller.target) else null
	var distance := global_position.distance_to(target.global_position) if target != null else INF
	var busy := leaping or _climb != Climb.NONE or _approach != Vector3.ZERO or _dive_left > 0.0 or is_dead or _is_dying or is_hit or ai_controller.is_attacking or meal != null \
		or (target != null and CombatDirector.has_turn(target, self))
	var glide := not busy and movement.is_swimming and distance > GLIDE_FROM
	_light_stride = GLIDE_STRIDE if glide else 1
	# Con pasos ligeros la IA ya va a su ritmo (y su delta es el acumulado): una por paso entero.
	_ai_update_stride = 1 if glide or busy or distance < AI_NEAR else AI_STRIDE


## Una vez lanzado a por alguien no lo suelta hasta que muere: lo huele a PREY_SENSE m aunque no lo vea
## (lejos, tras una loma), y si se ha quedado parado (lo perdió de vista y lo olvidó) vuelve a por él.
func _keep_prey() -> void:
	if is_dead or prey == null:
		return
	var health := prey.get_node_or_null("HealthComponent") as HealthComponent if is_instance_valid(prey) else null
	if not is_instance_valid(prey) or (health != null and health.is_dead):
		prey = null
		return
	if global_position.distance_to(prey.global_position) > PREY_SENSE:
		return
	var state := ai_controller.get_current_state()
	if state == &"IdleState" or state == &"WanderState":
		hunt(prey)
	elif state == detect_state and ai_controller.target == prey:
		ai_controller.target_seen = true


# --- Agua ----------------------------------------------------------------------------------------

func _update_water() -> void:
	if planet == null or not is_instance_valid(planet) or not planet.planet.has_water:
		_surface = -INF
		movement.is_swimming = false
		return
	var center: Vector3 = planet.global_position
	var r := global_position.distance_to(center)
	var base: float = planet.planet.radius - planet.planet.water_radius
	if r > base + 30.0:
		_surface = -INF
		movement.is_swimming = false
		return
	_sample_clock -= 1
	if _sample_clock <= 0 or _wave_t < 0.0 or _now() - _wave_t > 1.0:
		if not movement.is_swimming and is_on_floor():
			_sample_clock = SAMPLE_EVERY_LAND
		else:
			_sample_clock = SAMPLE_EVERY if _camera_distance() < SAMPLE_NEAR else SAMPLE_EVERY_FAR
		_take_wave_sample(center, base)
	var ahead := clampf(_now() - _wave_t, 0.0, WAVE_PREDICT_MAX)
	_surface = base + _wave_h + _wave_rate * ahead
	if is_dead:
		movement.is_swimming = false
		return
	if movement.is_swimming:
		# Tocando fondo donde ya hace pie (la orilla) o fuera del agua (lo ha subido algo): de pie.
		if (is_on_floor() and r > _surface - SWIM_ENTER - 0.05) or r > _surface + 0.3:
			movement.is_swimming = false
	else:
		movement.is_swimming = r < _surface - SWIM_ENTER and not GridManager.is_point_in_dry_interior(global_position) \
			and not planet.planet.is_sea_blocked(global_position)


static func _now() -> float:
	return Time.get_ticks_msec() * 0.001


## Muestra nueva (la de la celda si otro la ha tomado hace poco) y, con la anterior, lo que cambia.
func _take_wave_sample(center: Vector3, base: float) -> void:
	var sample := _wave_height(center, base)
	var height: float = sample[0]
	var at: float = sample[1]
	if _wave_t >= 0.0 and at - _wave_t > 0.02:
		_wave_rate = clampf((height - _wave_h) / (at - _wave_t), -WAVE_RATE_MAX, WAVE_RATE_MAX)
	elif _wave_t < 0.0:
		_wave_rate = 0.0
	_wave_h = height
	_wave_t = at


## [altura de las olas sobre el mar en reposo (m), cuándo se midió (s)], compartida por celdas.
func _wave_height(center: Vector3, base: float) -> Array:
	var now := Time.get_ticks_msec()
	if now - _wave_cache_msec > WAVE_CACHE_MS:
		_wave_cache.clear()
		_wave_cache_msec = now
	var cell := Vector3i(((global_position - center) / WAVE_CELL).floor())
	var cached: Variant = _wave_cache.get(cell)
	if cached != null:
		return cached
	var sample := [_sample_wave(center, base), _now()]
	_wave_cache[cell] = sample
	return sample


func _sample_wave(center: Vector3, base: float) -> float:
	var material := planet.water_sphere.quadtree_material as ShaderMaterial
	if _shared_sampler == null or not is_instance_valid(_shared_sampler) or not _shared_sampler.is_inside_tree():
		_shared_sampler = WaterHeightSampler.new()
		_shared_sampler.name = "MinionWaterSampler"
		get_tree().current_scene.add_child(_shared_sampler)
		_shared_sampler.setup(material, planet.world_map)
	_shared_sampler.world_map = planet.world_map
	var local := (global_position - center).normalized() * base
	var disp := _shared_sampler.rest_displacement(local, WaterHeightSampler.get_water_time(material), WAVE_MIN_LENGTH)
	return (local + disp).length() - base


func _camera_distance() -> float:
	var camera := get_viewport().get_camera_3d()
	return camera.global_position.distance_to(global_position) if camera != null else 0.0


## Con su presa a bordo, nadando, va derecho al casco (el corro lo dejaría esperando en el agua).
func _steer(dir: Vector3) -> Vector3:
	if _approach != Vector3.ZERO and movement.is_swimming and not ai_controller.is_attacking:
		return _approach
	return dir


## Nadando, la flotación lleva el cuerpo a su altura: la espalda a flor de agua o, en el sitio, la
## cabeza fuera.
func _before_move(delta: float) -> void:
	if not movement.is_swimming or _surface == -INF:
		_swim_blend = 0.0
		return
	var up := up_direction
	var flat := velocity.slide(up)
	var speed := flat.length()
	_swim_blend = move_toward(_swim_blend, clampf(speed / 3.0, 0.0, 1.0), delta * 2.0)
	var depth := lerpf(TREAD_DEPTH, SWIM_DEPTH, _swim_blend)
	if _dive_left > 0.0:
		_dive_left = maxf(_dive_left - delta, 0.0)
		depth += DIVE_DEPTH * sin(PI * (1.0 - _dive_left / DIVE_TIME))
	var r := global_position.distance_to(planet.global_position)
	velocity = flat + up * clampf((_surface - depth - r) * BUOYANCY, -4.0, 4.0)
	_swim_spray(delta, speed, flat)


func _swim_spray(delta: float, speed: float, flat: Vector3) -> void:
	if speed < SPRAY_SPEED:
		return
	_spray_clock -= delta
	if _spray_clock > 0.0:
		return
	_spray_clock = SPRAY_EVERY
	if _camera_distance() > SPRAY_RANGE:
		return
	var up := up_direction
	var at := planet.global_position + (global_position - planet.global_position).normalized() * _surface
	OceanSpray.splash(at + flat.normalized() * 0.6 + up * 0.05, clampf(speed / SWIM_SPEED, 0.2, 0.5))


func _update_swim_rate() -> void:
	if animation_controller == null or animation_controller.animation_tree == null:
		return
	var rate := lerpf(1.0, SWIM_ANIM_RATE, clampf(velocity.slide(up_direction).length() / SWIM_SPEED, 0.0, 1.0))
	animation_controller.animation_tree.set(&"parameters/swim_rate/scale", rate)


## Para HullWaves: nadando deprisa abre una estela como la de una barca pequeña.
func wake_source() -> Dictionary:
	if leaping or is_dead or not movement.is_swimming or _surface == -INF or planet == null:
		return {}
	var up := up_direction
	var flat := velocity.slide(up)
	var speed := flat.length()
	if speed < 1.5:
		return {}
	var center: Vector3 = planet.global_position + (global_position - planet.global_position).normalized() * _surface
	return {"center": center, "heading": flat / speed, "length": WAKE_LENGTH, "beam": WAKE_BEAM, "speed": speed,
		"amplitude": minf(0.42 * speed * speed / 19.6, WAKE_MAX), "reach": WAKE_REACH}


# --- Coro ----------------------------------------------------------------------------------------

## Con la masa (nadar, flotar, correr, quieto) toma la pose de una voz del coro; con algo propio (salto,
## ataque, comer, golpe, morir, un clip a medio fundir) vuelve a su árbol.
func _update_choir(delta: float) -> void:
	if _choir_mesh == null or animation_controller == null:
		return
	# Sin tipo en NPCController, y null hasta su primer paso entero (el que salta de Cthulhu aún no lo ha
	# dado): sin estado, va por su cuenta.
	var state: int = current_animation if current_animation is int else -1
	if state != _choir_last:
		_choir_last = state
		_choir_timer = 0.0
	else:
		_choir_timer += delta
	var shared := CHOIR_CLIPS.has(state) and not leaping and _climb == Climb.NONE and not is_dead and not _is_dying and not is_hit \
		and meal == null and not ai_controller.is_attacking and not animation_controller.full_rate
	if shared:
		var channel := get_action_channel()
		shared = channel == null or not channel.is_playing()
	if not shared or (_choir_key != "" and state != _choir_anim):
		_leave_choir()
		return
	if _choir_key != "" or _choir_timer < CHOIR_SETTLE:
		return
	var pair: Array = CHOIR_CLIPS[state]
	var clip: StringName = pair[0]
	var rate := SWIM_ANIM_RATE if clip == &"swim" else 1.0
	var choir := PoseChoir.get_choir(get_tree())
	var position: Variant = animation_controller.animation_tree.get("parameters/%s/current_position" % pair[1])
	var voice := choir.nearest_voice(MODEL, clip, float(position), rate) if position is float \
		else get_instance_id() % PoseChoir.VOICES
	_choir_key = choir.join(_choir_mesh, MODEL, clip, voice, rate)
	if _choir_key != "":
		_choir_anim = state
		animation_controller.paused = true


func _leave_choir() -> void:
	if _choir_key == "":
		return
	var choir := PoseChoir.current()
	if choir != null:
		choir.leave(_choir_key, _choir_mesh, _own_skeleton)
	elif is_instance_valid(_choir_mesh):
		_choir_mesh.skeleton = _own_skeleton
	_choir_key = ""
	_choir_anim = -1
	_choir_timer = 0.0
	if animation_controller != null:
		animation_controller.paused = false


# --- En el agua ---------------------------------------------------------------------------------

## Un compañero que nada a su alcance: se lo lleva al fondo de un tirón (sin pelea: en el agua ni él ni
## el compañero sabían golpearse). Chapoteo, sangre, la ola y el charco; él se zambulle con él.
func _try_snatch() -> void:
	if is_dead or _is_dying or meal != null or not movement.is_swimming or _surface == -INF or planet == null:
		return
	var victim := ai_controller.target as Companion
	if victim == null or not is_instance_valid(victim) or victim.dead or not victim.is_swimming():
		return
	var up := up_direction
	var to := victim.global_position - global_position
	if to.slide(up).length() > SNATCH_REACH or absf(to.dot(up)) > SNATCH_DEPTH_REACH:
		return
	var at: Vector3 = planet.global_position + (victim.global_position - planet.global_position).normalized() * _surface
	if not victim.drag_under(self):
		return
	OceanSpray.splash(at, 1.0)
	HullWaves.wave_ring(at, 0.35, 0.6, 3.0, 5.0)
	AudioManager.play_3d(&"water_splash", at, {"volume_offset_db": 6.0})
	if alert_sound != &"":
		AudioManager.play_3d(alert_sound, at)
	CombatFx.blood(victim, at + up * 0.15, up, ItemData.DamageKind.SLASH, 55.0)
	WaterBloodPool.spawn(planet, at)
	_dive_left = DIVE_TIME
	var channel := get_action_channel()
	if channel != null:
		channel.play(&"claws", 1.4, 0.1, 0.3)
	# A por el siguiente: su presa de antes (si era otra) o lo que vea.
	if prey == victim:
		prey = null
	if prey != null and is_instance_valid(prey):
		hunt(prey)
	else:
		ai_controller.target = null
		_on_target_lost()


# --- Abordaje ------------------------------------------------------------------------------------

## A quién va: su objetivo de combate o, si no tiene, la presa que no suelta.
func _hunted() -> Node3D:
	if is_instance_valid(ai_controller.target):
		return ai_controller.target
	return prey if prey != null and is_instance_valid(prey) else null


## El barco en el que está [target] (dentro de su casco, en cubierta o bajo ella), o null.
func _boat_of(target: Node3D) -> DynamicGridBody:
	if target == null or not is_instance_valid(target):
		return null
	for node in DynamicGridBody.bodies_near(get_tree(), target.global_position, 4.0):
		var body := node as DynamicGridBody
		if body != null and is_instance_valid(body) and body.movement_type == DynamicGridBody.MovementType.BOAT \
				and not body.is_fading() and body.contains_point(target.global_position, 0.5):
			return body
	return null


static func _is_wall(normal: Vector3, up: Vector3) -> bool:
	var d := normal.dot(up)
	return d > WALL_DOT_MIN and d < WALL_DOT_MAX


## Tras moverse: con su presa en un barco (y él fuera), mira cada PROBE_EVERY pasos dónde queda el casco
## hacia ella; a menos de APPROACH_REACH nada derecho a él (_approach) y a CLIMB_REACH, o si ha chocado
## con él, se agarra.
func _seek_boarding() -> void:
	if is_dead or _is_dying or meal != null or _deck != null or ai_controller.is_attacking \
			or Time.get_ticks_msec() < _regrab_msec:
		_approach = Vector3.ZERO
		return
	var target := _hunted()
	_probe_clock -= 1
	if _probe_clock <= 0:
		_probe_clock = PROBE_EVERY
		_approach = Vector3.ZERO
		# A bordo y por encima de él (no un compañero en la orilla junto a un barco varado).
		var above := target != null and (target.global_position - global_position).dot(up_direction) > TARGET_ABOVE
		_target_boat = _boat_of(target) if above else null
		_board_room = _target_boat != null and _boarders_on(_target_boat) < BOARD_MAX
		if _board_room and _probe_hull(target):
			return
	if _target_boat == null or not is_instance_valid(_target_boat):
		_target_boat = null
		_approach = Vector3.ZERO
		return
	# Sin sitio, espera en el agua (en el corro, sin ir derecho al casco ni agarrarse).
	if not _board_room:
		return
	# Lo que ha tocado al moverse.
	for i in get_slide_collision_count():
		var hit := get_slide_collision(i)
		var normal := hit.get_normal()
		if _is_wall(normal, up_direction) and DynamicGridBody.holding(hit.get_collider() as Node) == _target_boat:
			_start_climb(_target_boat, hit.get_position(), normal)
			return


## El barco por el que trepa o en cuya cubierta está, o null.
func _boarding_on() -> DynamicGridBody:
	return _carrier if _climb != Climb.NONE else _deck


## Cuántos de los que abordaron (vivos) siguen trepando por [boat] o en su cubierta. Quita de la lista a
## los que ya no están en ningún barco (al agua, muertos).
static func _boarders_on(boat: DynamicGridBody) -> int:
	var count := 0
	for i in range(_boarders.size() - 1, -1, -1):
		var m: Object = _boarders[i]
		var minion := m as Minion if is_instance_valid(m) else null
		var on: DynamicGridBody = null
		if minion != null and not minion.is_dead and not minion._is_dying:
			on = minion._boarding_on()
		if on == null or not is_instance_valid(on):
			_boarders.remove_at(i)
		elif on == boat:
			count += 1
	return count


## Con su presa a bordo no ataca desde el agua: los zarpazos al casco (con ella asomada a la borda, a su
## alcance en plano) lo tenían atacando sin parar en vez de trepar.
func can_use_attack(id: StringName) -> bool:
	if movement.is_swimming and _target_boat != null and is_instance_valid(_target_boat):
		return false
	return super.can_use_attack(id)


## Rayos hacia [target] (a la altura del pecho y de las rodillas) contra su barco: true si se ha agarrado.
func _probe_hull(target: Node3D) -> bool:
	var up := up_direction
	var to := (target.global_position - global_position).slide(up)
	var flat := to.length()
	if flat < 0.05:
		return false
	var dir := to / flat
	var reach := minf(flat, APPROACH_REACH)
	for height: float in [0.9, 0.35]:
		var from := global_position + up * height
		var hit := _ray(from, from + dir * reach)
		if hit.is_empty() or DynamicGridBody.holding(hit.collider as Node) != _target_boat \
				or not _is_wall(hit.normal, up):
			continue
		var gap := ((hit.position as Vector3) - global_position).slide(up)
		if gap.length() <= CLIMB_REACH:
			_start_climb(_target_boat, hit.position, hit.normal)
			return true
		_approach = gap.normalized()
		return false
	return false


## Se agarra al casco de [body] por [point] (normal [normal]) a la altura a la que está.
func _start_climb(body: DynamicGridBody, point: Vector3, normal: Vector3) -> void:
	var up := up_direction
	var n := normal.normalized()
	var along := (up - n * up.dot(n)).normalized()
	var pos := global_position + n * (CLIMB_GAP - (global_position - point).dot(n))
	if movement.is_swimming and _surface != -INF and _camera_distance() < SPRAY_RANGE:
		OceanSpray.splash(planet.global_position + (pos - planet.global_position).normalized() * _surface, 0.4)
	_climb = Climb.CLIMB
	_carrier = body
	if not _boarders.has(self):
		_boarders.append(self)
	_climb_time = 0.0
	_climb_lost = 0
	_climb_check = 0.5
	_approach = Vector3.ZERO
	_deck = null
	movement.is_swimming = false
	velocity = Vector3.ZERO
	movement.velocity = Vector3.ZERO
	_fall_top = -INF
	# Desde el primer paso, entero: el barco se mueve y tiene que llevarlo cada paso.
	_light_stride = 1
	global_transform = Transform3D(_wall_basis(n, along), pos)
	_store_climb()
	print("[Esbirro] %s trepa por el casco de %s" % [name, body.name])
	var channel := get_action_channel()
	if channel != null:
		channel.play(&"climb", CLIMB_SPEED / CLIMB_CLIP_SPEED, 0.25, CLIMB_FADE)
	_clip_left = _climb_len


## De cara a la pared de normal [n], con la cabeza hacia [along] (la vertical sobre la pared).
static func _wall_basis(n: Vector3, along: Vector3) -> Basis:
	var z := -n
	return Basis(along.cross(z).normalized(), along, z)


func _store_climb() -> void:
	var carrier := _carrier.global_transform
	_climb_local = carrier.affine_inverse() * global_transform
	_climb_normal = (carrier.basis.inverse() * _climb_normal_world()).normalized()


## La normal del casco donde está (la que mira su espalda).
func _climb_normal_world() -> Vector3:
	return -global_basis.z.normalized()


## Un paso trepando o remontando: va con el barco, sube por el casco siguiéndolo con rayos y, cuando el
## casco se acaba por debajo de BOARD_EDGE, remonta la borda. Se suelta (y cae al agua) si le dan, si se
## queda sin pared o si su presa ya no está a bordo.
func _climb_step(delta: float) -> void:
	if is_dead or _is_dying:
		_let_go(false)
		return
	if not is_instance_valid(_carrier) or planet == null or is_hit or meal != null:
		_let_go(true, "le han dado" if is_hit else "sin barco")
		return
	_climb_time += delta
	var carrier := _carrier.global_transform
	var up := (global_position - planet.global_position).normalized()
	up_direction = up
	gravity_direction = -up
	if animation_controller != null:
		animation_controller.handle_animations(delta, AnimationController.Anim.IDLE, false)
	if _climb == Climb.BOARD:
		_board_step(delta, carrier)
		return
	_climb_check -= delta
	if _climb_check <= 0.0:
		_climb_check = 0.5
		var target := _hunted()
		if target == null or not _carrier.contains_point(target.global_position, 1.5) or _climb_time > CLIMB_MAX_TIME:
			_let_go(true, "su presa ya no está a bordo" if _climb_time <= CLIMB_MAX_TIME else "demasiado tiempo trepando")
			return
	global_transform = carrier * _climb_local
	var n := (carrier.basis * _climb_normal).normalized()
	var along := (up - n * up.dot(n)).normalized()
	var pos := global_position + along * CLIMB_SPEED * delta
	var wall := _wall_hit(pos, n, along, 0.9)
	if wall.is_empty():
		wall = _wall_hit(pos, n, along, 0.3)
	if wall.is_empty():
		_climb_lost += 1
		if _climb_lost > CLIMB_LOST:
			_let_go(true, "sin pared (a %.1f m sobre el agua)" % (global_position.distance_to(planet.global_position) - _surface))
			return
	else:
		_climb_lost = 0
		var wn: Vector3 = wall.normal
		if _is_wall(wn, up):
			n = n.slerp(wn, minf(1.0, delta * 10.0)).normalized()
			along = (up - n * up.dot(n)).normalized()
			pos += n * (CLIMB_GAP - (pos - (wall.position as Vector3)).dot(n))
	# Sin casco a la altura de la borda del clip: arriba.
	var top := pos + along * (BOARD_EDGE + 0.1)
	if _ray(top + n * 0.8, top - n * 0.6).is_empty() and _start_board(pos, n, up, carrier):
		return
	global_transform = Transform3D(_wall_basis(n, along), pos)
	_store_climb()
	_loop_climb_clip(delta)


## El casco a [height] m sobre los pies en [pos], de fuera adentro: {} si no es de su barco.
func _wall_hit(pos: Vector3, n: Vector3, along: Vector3, height: float) -> Dictionary:
	var at := pos + along * height
	var hit := _ray(at + n * 0.8, at - n * 0.8)
	if hit.is_empty() or DynamicGridBody.holding(hit.collider as Node) != _carrier:
		return {}
	return hit


func _loop_climb_clip(delta: float) -> void:
	var channel := get_action_channel()
	if channel == null:
		return
	var rate := CLIMB_SPEED / CLIMB_CLIP_SPEED
	_clip_left -= delta * rate
	# Por tiempo y no por is_playing(): recién lanzado, el árbol aún no lo ha activado.
	if _clip_left <= CLIMB_FADE * rate:
		channel.play(&"climb", rate, CLIMB_FADE, CLIMB_FADE)
		_clip_left = _climb_len


## Arriba: dónde está la borda (a lo más BOARD_EDGE + 0,15 m sobre los pies) y dónde ponerse de pie
## dentro; si hay sitio, empieza board. Falso si aún no (o no hay dónde ponerse).
func _start_board(pos: Vector3, n: Vector3, up: Vector3, carrier: Transform3D) -> bool:
	if _board_root.size() < 2:
		return false
	var f := (-n).slide(up)
	if f.length_squared() < 0.01:
		return false
	f = f.normalized()
	var face := pos + f * CLIMB_GAP
	var edge := -INF
	for inward: float in [0.12, 0.3, 0.5]:
		var x := face + f * inward
		var hit := _ray(x + up * (BOARD_EDGE + 0.8), x + up * 0.2)
		if not hit.is_empty():
			edge = ((hit.position as Vector3) - pos).dot(up)
			break
	if edge == -INF or edge > BOARD_EDGE + 0.15:
		return false
	var stand := Vector3.INF
	var steps := int(ceil((BOARD_SCAN - BOARD_IN) / BOARD_STEP))
	for i in steps + 1:
		var x := face + f * (BOARD_IN + i * BOARD_STEP)
		var ground := _ray(x + up * (edge + 1.2), x + up * (edge - BOARD_DROP))
		if ground.is_empty() or (ground.normal as Vector3).dot(up) < FLOOR_DOT:
			continue
		var at: Vector3 = ground.position
		if _ray(at + up * 0.05, at + up * STAND_ROOM).is_empty():
			stand = at
			break
	if stand == Vector3.INF:
		return false
	# El recorrido de Raiz en el marco del cuerpo (el modelo puede ir girado o escalado).
	var skeleton := get_skeleton()
	var model := (global_transform.affine_inverse() * skeleton.global_transform).basis if skeleton != null else Basis.IDENTITY
	_board_path = PackedVector3Array()
	for p in _board_root:
		_board_path.append(model * (p - _board_root[0]))
	var basis := Basis(up.cross(f).normalized(), up, f)
	var frame := Transform3D(basis, pos)
	var warp := stand - frame * _board_path[_board_path.size() - 1]
	var edge_warp := up * (edge - BOARD_EDGE)
	_board_edge = basis.transposed() * edge_warp
	_board_rest = basis.transposed() * (warp - edge_warp)
	_board_frame = carrier.affine_inverse() * frame
	_board_t = 0.0
	_climb = Climb.BOARD
	print("[Esbirro] %s remonta la borda (a %.2f m sobre sus pies; de pie %.2f m dentro)" % [name, edge,
		(stand - face).slide(up).length()])
	global_transform = frame
	var channel := get_action_channel()
	if channel != null:
		channel.play(&"board", BOARD_RATE, 0.15, 0.3)
	return true


## Remontando: el cuerpo sigue el recorrido de Raiz, corrido poco a poco hasta casar con la borda (según
## sube) y con donde se pone de pie (según avanza). Todo en el marco del barco.
func _board_step(delta: float, carrier: Transform3D) -> void:
	_board_t += delta * BOARD_RATE
	var last := _board_path.size() - 1
	var at := clampf(_board_t * BOARD_FPS, 0.0, float(last))
	var i := mini(int(at), last - 1)
	var p := _board_path[i].lerp(_board_path[i + 1], at - i)
	var end := _board_path[last]
	var rise := clampf(p.dot(Vector3.UP) / end.y, 0.0, 1.0) if end.y > 0.01 else at / last
	var ahead := clampf(p.z / end.z, 0.0, 1.0) if end.z > 0.01 else at / last
	var frame := carrier * _board_frame
	global_transform = Transform3D(frame.basis, frame * (p + _board_edge * rise + _board_rest * ahead))
	if at >= last:
		_finish_board()


## De pie en cubierta: vuelve a la IA, ya a bordo.
func _finish_board() -> void:
	print("[Esbirro] %s a bordo de %s" % [name, _carrier.name])
	_deck = _carrier
	_deck_local = _deck.global_transform.affine_inverse() * global_transform
	_deck_miss = 0.0
	_end_climb()
	velocity = Vector3.ZERO
	movement.velocity = Vector3.ZERO
	if prey != null and is_instance_valid(prey):
		hunt(prey)


## Se suelta del casco: con [push], apartándose de él (cae al agua). [why] va al log.
func _let_go(push: bool, why := "") -> void:
	if why != "":
		print("[Esbirro] %s se suelta del casco: %s" % [name, why])
	var away := _climb_normal_world()
	var channel := get_action_channel()
	if channel != null:
		channel.stop()
	_end_climb()
	_regrab_msec = Time.get_ticks_msec() + int(REGRAB_DELAY * 1000.0)
	velocity = away * 2.0 if push else Vector3.ZERO
	movement.velocity = velocity.slide(up_direction)


func _end_climb() -> void:
	_climb = Climb.NONE
	_carrier = null
	_target_boat = null
	_approach = Vector3.ZERO
	_probe_clock = 0
	_fall_top = -INF
	# El suelo de antes no vale: lo que diga el siguiente move_and_slide.
	movement.is_swimming = false


## En cubierta, lo que se ha movido el barco desde el último paso se lo lleva a él.
func _carry_deck() -> void:
	if _deck == null:
		return
	if not is_instance_valid(_deck) or _deck.is_fading():
		_deck = null
		return
	global_transform = _deck.global_transform * _deck_local


## Tras moverse: si pisa un barco, a bordo de él (y cuánto se ha movido en su marco). Sin pisar nada se
## sigue a bordo un momento (DECK_GRACE); en el agua o en otro suelo, ya no.
func _track_deck(delta: float) -> void:
	var found: DynamicGridBody = null
	var floor_other := false
	if is_on_floor():
		for i in get_slide_collision_count():
			var hit := get_slide_collision(i)
			if hit.get_normal().dot(up_direction) < FLOOR_DOT:
				continue
			found = DynamicGridBody.holding(hit.get_collider() as Node)
			if found != null:
				break
			floor_other = true
	if found != null:
		_deck = found
		_deck_miss = 0.0
	elif _deck != null:
		_deck_miss += delta
		if floor_other or movement.is_swimming or _deck_miss > DECK_GRACE or not is_instance_valid(_deck):
			_deck = null
	if _deck != null:
		_deck_local = _deck.global_transform.affine_inverse() * global_transform


## A bordo (o trepando) va con el casco: no lo atropella.
func _check_moving_ships(delta: float) -> bool:
	if _deck != null or _climb != Climb.NONE:
		return false
	return super._check_moving_ships(delta)


func _ray(from: Vector3, to: Vector3) -> Dictionary:
	var query := PhysicsRayQueryParameters3D.create(from, to, PhysicsLayers.WORLD, [get_rid()])
	query.hit_back_faces = false
	return get_world_3d().direct_space_state.intersect_ray(query)


# --- Salto ---------------------------------------------------------------------------------------

func _leap_step(delta: float) -> void:
	if planet == null or not is_instance_valid(planet):
		update_nearest_planet()
		return
	var center: Vector3 = planet.global_position
	var up := (global_position - center).normalized()
	up_direction = up
	gravity_direction = -up
	_leap_velocity += -up * planet.gravity_strength * delta
	var next := global_position + _leap_velocity * delta
	var flat := _leap_velocity.slide(up)
	if flat.length_squared() > 0.01:
		global_basis = Basis.looking_at(-flat.normalized(), up)
	if animation_controller != null:
		animation_controller.handle_animations(delta, AnimationController.Anim.SWIM, false)
	# Lo que haya en medio: el terreno o un casco.
	var query := PhysicsRayQueryParameters3D.create(global_position, next, PhysicsLayers.WORLD | PhysicsLayers.BODIES)
	query.exclude = [get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if not hit.is_empty():
		global_position = hit["position"] + up * 0.05
		_land(false)
		return
	global_position = next
	var base: float = planet.planet.radius - planet.planet.water_radius
	var r := next.distance_to(center)
	if planet.planet.has_water and r < base + 20.0:
		_surface = base + float(_wave_height(center, base)[0])
		if r <= _surface:
			_land(true)


func _land(water: bool) -> void:
	leaping = false
	var up := up_direction
	var flat := _leap_velocity.slide(up)
	if water:
		var at := planet.global_position + (global_position - planet.global_position).normalized() * _surface
		OceanSpray.splash(at, 1.0)
		HullWaves.wave_ring(at, 0.3, 0.8, 3.5, 6.0)
		AudioManager.play_3d(&"water_splash", at, {"volume_offset_db": 6.0})
		movement.is_swimming = true
		# Entra de cabeza: sale hacia delante con algo de lo que traía.
		velocity = flat * 0.35 - up * minf(-_leap_velocity.dot(up), 6.0)
	else:
		movement.is_swimming = false
		velocity = flat * 0.2
	movement.velocity = velocity.slide(up)
	# La caída del salto no se cobra: es su forma de bajar.
	_fall_top = -INF
	if prey != null and is_instance_valid(prey):
		hunt(prey)


# --- Muerte de reserva ---------------------------------------------------------------------------

## Mientras no haya clip de muerte: se cae de lado girando la raíz.
func _ensure_death_clip(player: AnimationPlayer) -> void:
	if player.has_animation(&"death"):
		return
	var skel := get_skeleton()
	var root_node := player.get_node_or_null(player.root_node)
	if skel == null or root_node == null:
		return
	var bone := skel.find_bone("Raiz")
	if bone < 0:
		return
	var anim := Animation.new()
	anim.length = DEATH_TIME
	var track := anim.add_track(Animation.TYPE_ROTATION_3D)
	anim.track_set_path(track, NodePath(String(root_node.get_path_to(skel)) + ":Raiz"))
	var rest := skel.get_bone_rest(bone).basis.get_rotation_quaternion()
	for key: Vector2 in [Vector2(0.0, 0.0), Vector2(0.3, 0.22), Vector2(0.75, 1.03), Vector2(DEATH_TIME, 1.0)]:
		var tilt := Quaternion(Vector3.BACK, deg_to_rad(DEATH_TILT) * key.y)
		anim.rotation_track_insert_key(track, key.x, tilt * rest)
	var library := player.get_animation_library(&"")
	if library != null:
		library.add_animation(&"death", anim)
