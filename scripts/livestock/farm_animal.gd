class_name FarmAnimal
extends CompanionBody

## Un animal de granja del jugador: una cabra, una vaca o un ternero, comprados al granjero de un poblado
## (Livestock), o un caballo, que además se ensilla y se monta (PlayerRiding, docs/horses.md). Es el modelo
## de la fauna (el de SettlementAnimal, sin IA) con el cuerpo de las mascotas (CompanionBody: andar sobre el
## planeta, buscar camino, no caerse por un borde, nadar).
##
## Sigue al jugador o espera donde se le deja (E, LivestockActions), y esperando pasea un poco alrededor
## de su sitio. Lleva su comida y su agua en días de reserva (hasta FULL):
## - Quieto en tierra pasta (GRAZE), salvo con frío (Seasons.chill por encima de GRAZE_CHILL: el invierno).
## - Come cebada y habas de la mano del jugador (clic con ellas en la barra, FEED).
## - Bebe del odre del jugador y, cuando tiene sed, del bebedero que tenga cerca (va a él si espera).
## Con comida y agua está contento: entonces la ubre se llena (la vaca un cubo al día, la cabra menos) y
## el ternero crece hasta hacerse vaca. Sin ellas no da leche ni crece, pero no muere, salvo con
## FarmingRules.starve_kills. Se sacrifica con un cuchillo (LivestockActions.slaughter): queda la fauna
## muerta, que se despelleja como la cazada. Ver docs/livestock.md.

enum Mode {FOLLOW, WAIT}

const GROUP := &"farm_animal"
## Por especie:
## - los clips de estar, andar, correr y tumbarse (&"" si no hay), lo que anda y corre (m/s) y lo que avanza
##   cada clip a ritmo 1 (m/s);
## - su cápsula (radio, largo, alto del lomo) y, si su modelo es el de otra (el macho cabrío y el cabrito
##   son la cabra), a qué escala (el tinte, en SettlementAnimal.SPECIES);
## - lo que come y bebe (appetite: lo que da cada bocado se divide por esto) y el sitio que ocupa en un
##   cercado (room, m²);
## - la hembra: la leche (cubos por día contenta), con qué macho cría (mate), qué cría pare (young), lo que
##   tarda en parir (gestation, días contenta) y lo que descansa luego (rest, días);
## - la cría: en qué se convierte (grows_into: de las compradas; las nacidas salen hembra o macho al azar,
##   adults) y en cuántos días contenta.
const SPECIES := {
	&"cow": {"idle": &"Idle", "walk": &"Walk_100", "run": &"Run", "lie": &"", "walk_speed": 1.0,
		"run_speed": 3.2, "walk_clip": 0.8, "run_clip": 3.2, "radius": 0.5, "length": 2.2, "height": 1.4,
		"appetite": 2.0, "room": 12.0, "milk": 1.0, "mate": &"bull", "young": &"calf", "gestation": 5.0,
		"rest": 4.0},
	&"bull": {"idle": &"A_Standstraight_Breathing", "walk": &"A_WalkMedium_F", "run": &"A_TrotFast_F",
		"lie": &"A_Sitting_1", "walk_speed": 1.0, "run_speed": 3.0, "walk_clip": 1.1, "run_clip": 3.0,
		"radius": 0.55, "length": 2.4, "height": 1.6, "appetite": 2.0, "room": 14.0, "milk": 0.0},
	&"calf": {"idle": &"Idle", "walk": &"Walk_60", "run": &"Run", "lie": &"", "walk_speed": 0.9,
		"run_speed": 3.0, "walk_clip": 0.7, "run_clip": 2.8, "radius": 0.35, "length": 1.3, "height": 0.95,
		"appetite": 1.0, "room": 6.0, "milk": 0.0, "grows_into": &"cow", "adults": [&"cow", &"bull"],
		"grow_days": 4.0},
	&"goat": {"idle": &"idle", "walk": &"walk", "run": &"run", "lie": &"laydown", "walk_speed": 1.0,
		"run_speed": 3.4, "walk_clip": 0.7, "run_clip": 3.0, "radius": 0.3, "length": 1.1, "height": 0.8,
		"appetite": 1.0, "room": 5.0, "milk": 0.4, "mate": &"buck", "young": &"kid", "gestation": 3.0,
		"rest": 3.0},
	&"buck": {"idle": &"idle", "walk": &"walk", "run": &"run", "lie": &"laydown", "walk_speed": 1.0,
		"run_speed": 3.4, "walk_clip": 0.8, "run_clip": 3.4, "radius": 0.34, "length": 1.25, "height": 0.92,
		"appetite": 1.2, "room": 5.0, "milk": 0.0, "scale": 1.15},
	&"kid": {"idle": &"idle", "walk": &"walk", "run": &"run", "lie": &"laydown", "walk_speed": 0.9,
		"run_speed": 3.0, "walk_clip": 0.45, "run_clip": 1.8, "radius": 0.2, "length": 0.7, "height": 0.5,
		"appetite": 0.5, "room": 2.0, "milk": 0.0, "scale": 0.6,
		"grows_into": &"goat", "adults": [&"goat", &"buck"], "grow_days": 3.0},
	# Los caballos (docs/horses.md): la yegua y el semental se ensillan y se montan (mount); el potro crece.
	# Al montar se añade el trote entre el paso y el galope. SettlementAnimal._still_root quita el avance
	# del hueso "root". Inclinan el cuerpo con la cuesta (tilt).
	&"mare": {"idle": &"Idle", "walk": &"G0_Walk", "run": &"G3_Gallop", "lie": &"", "walk_speed": 1.3,
		"run_speed": 4.5, "walk_clip": 1.19, "run_clip": 6.38, "run_from": 2.8, "radius": 0.45, "length": 2.3,
		"height": 1.6, "appetite": 2.0, "room": 16.0, "milk": 0.0, "mate": &"stallion", "young": &"foal",
		"gestation": 6.0, "rest": 5.0, "mount": true, "tilt": true},
	&"stallion": {"idle": &"Idle", "walk": &"G0_Walk", "run": &"G3_Gallop", "lie": &"", "walk_speed": 1.3,
		"run_speed": 4.5, "walk_clip": 1.24, "run_clip": 6.6, "run_from": 2.8, "radius": 0.47, "length": 2.4,
		"height": 1.66, "appetite": 2.0, "room": 16.0, "milk": 0.0, "scale": 1.04, "mount": true, "tilt": true},
	&"foal": {"idle": &"Idle", "walk": &"G0_Walk", "run": &"G3_Gallop", "lie": &"", "walk_speed": 1.1,
		"run_speed": 3.6, "walk_clip": 0.74, "run_clip": 3.96, "run_from": 2.0, "radius": 0.28, "length": 1.45,
		"height": 1.0, "appetite": 1.0, "room": 8.0, "milk": 0.0, "scale": 0.62, "tilt": true,
		"grows_into": &"mare", "adults": [&"mare", &"stallion"], "grow_days": 5.0},
}
## Montar (PlayerRiding): los aires (Gait) a los que va el caballo montado (m/s) y lo que gira en cada uno
## (rad/s). Si se le lleva a más de PIVOT rad de adonde mira yendo a menos de PIVOT_PACE m/s, gira sobre sí
## mismo; a más de SLOW_TURN rad frena hasta la mitad mientras gira. Acelera RIDE_ACCEL m/s² y frena
## RIDE_BRAKE. No se tira por donde el suelo cae más de RIDE_DROP m.
enum Gait {STOP, WALK, TROT, GALLOP}
const HorseTrot := preload("res://scripts/livestock/horse_trot.gd")
const GALLOP_FROM := 5.6
const GAIT_MARGIN := 0.3
const GAIT_SPEED: Array[float] = [0.0, 1.7, 4.2, 9.0]
const GAIT_TURN: Array[float] = [2.4, 2.2, 1.8, 1.25]
const PIVOT := deg_to_rad(100.0)
const PIVOT_PACE := 2.0
const SLOW_TURN := deg_to_rad(45.0)
const RIDE_ACCEL := 3.5
const RIDE_BRAKE := 6.0
const RIDE_DROP := 2.5
## El aguante (0..1): galopando gasta 1 en GALLOP_TIME s; si no, recupera 1 en RECOVER_TIME s (parado o al
## paso; al trote, la mitad de deprisa). Agotado no galopa hasta tener WINDED_UNTIL. Sin comida o sin agua
## (is_content) tampoco galopa.
const GALLOP_TIME := 45.0
const RECOVER_TIME := 25.0
const WINDED_UNTIL := 0.35
## La silla: el objeto (SADDLE, se pone con un clic) y las superficies del modelo del caballo que la
## dibujan (ocultas sin silla, hidden_surface.tres): la silla con su manta, y las correas, cinchas, estribos
## y la brida.
const SADDLE := &"saddle"
const SADDLE_SURFACES := {"M_Saddle1": "res://models/animals/horse/horse_saddle.tres",
	"M_Saddle2": "res://models/animals/horse/horse_saddle2.tres"}
const HIDDEN_SURFACE := "res://data/fauna/hidden_surface.tres"
## El asiento de la silla (seat): un punto en el marco del hueso SEAT_BONE del esqueleto del caballo (en sus
## unidades), sacado de la silla en la pose de estar: el hondo entre el borrén y el arzón, a 1,63 m del suelo.
## Va con el hueso, así que sube y baja con el paso y el galope.
const SEAT_BONE := &"spine_02"
const SEAT_IN_BONE := Vector3(4.28968, 17.19597, 2.655871)
## Montado, una cápsula a la altura del jinete (de RIDER_LOW a RIDER_HIGH m sobre los pies, RIDER_RADIUS de
## radio) para que no se meta por un dintel ni bajo una rama baja.
const RIDER_LOW := 1.45
const RIDER_HIGH := 2.75
const RIDER_RADIUS := 0.32
## Inclinación con la cuesta (tilt): mira el suelo a TILT_REACH partes de su largo por delante y por detrás,
## como mucho TILT_MAX rad, y se acerca a ella a TILT_RATE por segundo.
const TILT_REACH := 0.4
const TILT_MAX := 0.45
const TILT_RATE := 6.0
## Cría: la hembra contenta se queda preñada con un macho de su pareja (mate) contento a menos de
## MATE_REACH m o en su mismo cercado, si al sitio le queda hueco para la cría (Livestock.room_left).
## Fuera de un cercado, el sitio es FREE_ROOM m² a menos de HERD_REACH m. Nunca más de MAX_ANIMALS.
const MATE_REACH := 15.0
const HERD_REACH := 20.0
const FREE_ROOM := 60.0
const MAX_ANIMALS := 48
## Comida y agua: lo más que lleva (días), con lo que llega, y desde cuánto tiene sed (va al bebedero).
const FULL := 1.5
const START := 1.0
const THIRSTY := 0.6
## Pastando quieto, días de comida por día (antes de lo que come: crece FULL en ~media jornada).
const GRAZE := 4.0
## Con más frío que esto (Seasons.chill) no hay pasto: el invierno.
const GRAZE_CHILL := 0.55
## Un trago del odre o del bebedero: días de agua (para appetite 1).
const SIP := 0.5
## La ubre: como mucho UDDER_DAYS días de leche.
const UDDER_DAYS := 1.5
## Siguiendo: se para a FOLLOW_STOP m del jugador, echa a andar a más de FOLLOW_START y corre a más de
## RUN_FROM; a más de TELEPORT aparece junto a él. A más de FREEZE no se mueve (no hay colisión).
const FOLLOW_STOP := 2.8
const FOLLOW_START := 4.0
const RUN_FROM := 9.0
const TELEPORT := 45.0
const FREEZE := 120.0
## En reposo sobre terreno voxel, lejos del jugador, se comprueba el apoyo cada seis pasos.
const REST_DISTANCE := 12.0
const REST_STRIDE := 6
## Esperando: pasea a menos de WANDER m de su sitio; quieto entre REST_TIME s (o tumbado LIE_TIME s, el
## que puede, con LIE_CHANCE).
const WANDER := 4.0
const REST_TIME := Vector2(6.0, 20.0)
const LIE_TIME := Vector2(20.0, 60.0)
const LIE_CHANCE := 0.2
## Va a un bebedero a menos de TROUGH_SEEK m de su sitio y bebe a TROUGH_REACH m de él.
const TROUGH_SEEK := 20.0
## El pesebre: el Storage de este objeto (solo cebada y habas, MangerInventoryRules).
const MANGER := &"manger"
const TROUGH_REACH := 1.6
## Se aparta de los otros animales a menos de su largo por APART.
const APART := 0.8
## Su hueco: al pasear elige, de STROLL_TRIES sitios al azar, el más lejos de los otros animales (y de
## adonde van), y le basta uno con SPACING m de holgura entre los cuerpos. Quieto, cada CROWD_EVERY s
## mira si otro se le ha metido encima (los cuerpos a menos de CROWD m): entonces uno de los dos se va.
## Si en STROLL_GIVE_UP s no llega adonde iba, lo deja.
const STROLL_TRIES := 10
const SPACING := 1.0
const CROWD := 0.25
const CROWD_EVERY := 1.0
const STROLL_GIVE_UP := 25.0
const BLEND := 0.25
## Lo que mira el frío (s): cambia despacio.
const CHILL_EVERY := 5.0

var species := &"goat"
var mode := Mode.FOLLOW
## Donde espera (marco del terreno), o INF.
var wait_spot := Vector3.INF
## Días de comida y de agua que le quedan, la leche de la ubre (cubos), lo crecido (el ternero, 0..1) y
## los días seguidos sin comer o sin beber.
var food := START
var water := START
var udder := 0.0
var grown := 0.0
var hungry_days := 0.0
## La cría: en qué se hará (&"" las compradas: la de grows_into). La hembra: los días que lleva preñada
## (-1 si no lo está) y los que le quedan de descanso tras parir.
var adult := &""
var pregnant := -1.0
var rest_days := 0.0

var _info: Dictionary
var _model: Node3D
var _anim_player: AnimationPlayer
var _anim := &""
var _anim_accum := 0.0
var _phase := 0
var _shape: CollisionShape3D
var _capsule: CapsuleShape3D
var _rng := RandomNumberGenerator.new()
## Esperando: adónde pasea (marco del terreno, o INF), lo que le queda quieto y si está tumbado.
var _stroll := Vector3.INF
var _stroll_left := 0.0
var _crowd_left := 0.0
var _rest_left := 0.0
var _lying := false
## El bebedero o el pesebre al que va, o null.
var _goal: Node3D
var _chill := 0.0
var _chill_left := 0.0
## Lejos del jugador, quieto y sin física (FREEZE): pasta y bebe igual, sin mirar el suelo.
var _frozen := false
## El caballo: si lleva la silla, su aguante (0..1) y si está agotado; quien lo monta (PlayerRiding), o
## null: entonces lo mueve ride_step y no hace lo suyo; lo que va de deprisa montado (m/s); si viene al
## silbido (call_over: corre y no aparece de golpe hasta FREEZE); la inclinación del modelo (rad) y su giro
## sin ella.
var saddled := false
var stamina := 1.0
var winded := false
var rider: Node3D
var _ride_speed := 0.0
var _rider_shape: CollisionShape3D
var _called := false
var _tilt := 0.0
var _model_basis := Basis.IDENTITY


func _init() -> void:
	_accel = 6.0
	_turn_rate = 3.0
	_ledge_margin = 0.4
	_ledge_up = 0.8
	_ledge_samples = [0.5, 1.0]
	_wall_height = 0.9
	_wall_reach = 0.6
	_wall_look_heights = [0.3, 0.9]
	_waypoint = 0.7
	_behind = 3.5
	_teleport_angles = [30.0, -30.0, 75.0, -75.0, 0.0, 120.0, -120.0, 180.0]
	_teleport_chest = 1.0
	_swim_depth = 1.0
	_swim_leave = 0.9
	_swim_float_move = 0.6
	_swim_float_idle = 0.8


## Con su especie, el terreno (su vertical: hacia fuera desde su centro) y el jugador al que sigue.
func setup(kind: StringName, terrain: Node3D, player: Node3D) -> void:
	_terrain = terrain
	_player = player
	add_to_group(GROUP)
	# Nadie choca con él (como las mascotas): él sí con el mundo y con los cuerpos.
	collision_layer = 0
	collision_mask = PhysicsLayers.WORLD | PhysicsLayers.BODIES
	floor_max_angle = deg_to_rad(55.0)
	floor_snap_length = 0.35
	_rng.randomize()
	_phase = _rng.randi()
	_become(kind)


## Pasa a ser de [kind]: su modelo, su cápsula y sus medidas (también el ternero al crecer).
func _become(kind: StringName) -> void:
	species = kind if SPECIES.has(kind) else &"goat"
	_info = SPECIES[species]
	name = "FarmAnimal_%s_%d" % [species, get_instance_id()]
	_body_reach = float(_info.length) * 0.5
	if _shape != null:
		_shape.queue_free()
	if _model != null:
		_model.queue_free()
	_shape = CollisionShape3D.new()
	_capsule = CapsuleShape3D.new()
	_capsule.radius = float(_info.radius)
	_capsule.height = maxf(float(_info.length), _capsule.radius * 2.0)
	_shape.shape = _capsule
	# Tumbada a lo largo del cuerpo (+Z) y tocando el suelo: los pies del modelo, en el origen, pisan.
	_shape.transform = Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(0.0, _capsule.radius, 0.0))
	add_child(_shape)
	_model = SettlementAnimal._model_of(species)
	if _model == null:
		_model = Node3D.new()
	_model.name = "Model"
	add_child(_model)
	_model.basis = _model.basis.scaled(Vector3.ONE * float(_info.get("scale", 1.0)))
	_model_basis = _model.basis
	_tilt = 0.0
	_dress_saddle()
	var players := _model.find_children("*", "AnimationPlayer", true, false)
	_anim_player = players[0] as AnimationPlayer if not players.is_empty() else null
	# Las monturas conservan su propio reloj, sincronizado con el jinete al montar.
	_anim_accum = 0.0
	if _anim_player != null:
		_anim_player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_IDLE if can_carry() \
			else AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
		_anim_player.animation_finished.connect(_on_clip_finished)
	_anim = &""
	_lying = false
	if is_inside_tree():
		_play(_info.idle, 0.0)


func _ready() -> void:
	_forward = _tangent(global_basis.z)
	if _forward == Vector3.ZERO:
		_forward = _tangent(Vector3.FORWARD)
	_play(_info.idle, 0.0)


# --- Lo que es -----------------------------------------------------------------------------------

## «la vaca», «la cabra», «el ternero» (traducido).
func display_name() -> String:
	return tr("LIVESTOCK_THE_" + String(species).to_upper())


## Si da leche (la vaca y la cabra).
func gives_milk() -> bool:
	return float(_info.milk) > 0.0


## Si es hembra que cría (la vaca, la cabra).
func is_female() -> bool:
	return _info.has("mate")


## Si es el macho con que cría [female].
func mates_with(female: FarmAnimal) -> bool:
	return female != null and female.is_female() and StringName(female._info.mate) == species


## Si es una cría (crece).
func is_young() -> bool:
	return _info.has("grows_into")


## El sitio que ocupa en un cercado (m²).
func room() -> float:
	return float(_info.room)


## En qué se hará la cría.
func adult_kind() -> StringName:
	return adult if adult != &"" else StringName(_info.get("grows_into", species))


## Si come y bebe lo que necesita: entonces da leche y crece.
func is_content() -> bool:
	return food > 0.0 and water > 0.0


func appetite() -> float:
	return float(_info.appetite)


## Lo que el jugador apunta con E o con el clic: el rayo desde [from] hacia [dir] contra su cuerpo (una
## cápsula a lo largo del lomo, algo agrandada). La distancia a lo largo del rayo, o -1.
func ray_hit(from: Vector3, dir: Vector3) -> float:
	var ends := body_segment()
	var radius := float(_info.radius) + 0.15
	# El caballo es alto para su cápsula: que la silla y el cuello también cuenten.
	if _info.has("tilt"):
		var up := global_basis.y.normalized()
		var lift := up * float(_info.height) * 0.05
		ends = [ends[0] + lift, ends[1] + lift]
		radius = maxf(radius, float(_info.height) * 0.45)
	return UseTarget._ray_capsule(from, dir, ends[0], ends[1], radius)


## Los extremos de su lomo (mundo), a media altura.
func body_segment() -> Array[Vector3]:
	var up := global_basis.y.normalized()
	var forward := global_basis.z.normalized()
	var center := global_position + up * float(_info.height) * 0.55
	var half := maxf(float(_info.length) * 0.5 - float(_info.radius), 0.05)
	return [center - forward * half, center + forward * half]


# --- Órdenes (LivestockActions) -------------------------------------------------------------------

func order_follow() -> void:
	mode = Mode.FOLLOW
	wait_spot = Vector3.INF
	_stroll = Vector3.INF
	_goal = null
	_stand_up()
	_heed()
	_let_off()


func order_wait() -> void:
	mode = Mode.WAIT
	wait_spot = _terrain.global_transform.affine_inverse() * global_position
	_stroll = Vector3.INF
	_rest_left = _rng.randf_range(REST_TIME.x, REST_TIME.y)
	_heed()


## Come [days] días de comida (ya divididos por su apetito).
func feed(days: float) -> void:
	food = minf(food + days, FULL)


## Bebe [days] días de agua.
func give_water(days: float) -> void:
	water = minf(water + days, FULL)


## Saca de la ubre hasta [amount] cubos: lo que ha salido.
func milk(amount: float) -> float:
	var out := minf(amount, udder)
	udder = maxf(udder - out, 0.0)
	return out


# --- El caballo: la silla, montarlo, el silbido ----------------------------------------------------

## Si se le puede poner la silla y montarlo (la yegua y el semental; el potro no).
func can_carry() -> bool:
	return bool(_info.get("mount", false))


## Si se puede montar ya: ensillado.
func is_rideable() -> bool:
	return can_carry() and saddled


## Le pone o le quita la silla.
func put_saddle(on: bool) -> void:
	saddled = on and can_carry()
	_dress_saddle()


## Enseña u oculta las superficies de la silla del modelo (SADDLE_SURFACES).
func _dress_saddle() -> void:
	if _model == null:
		return
	var show := saddled and can_carry()
	for node in _model.find_children("*", "MeshInstance3D", true, false):
		var mesh_node := node as MeshInstance3D
		if mesh_node.mesh == null:
			continue
		for i in mesh_node.mesh.get_surface_count():
			var path: String = SADDLE_SURFACES.get(mesh_node.mesh.surface_get_name(i), "")
			if path != "":
				mesh_node.set_surface_override_material(i, load(path if show else HIDDEN_SURFACE))


## El silbido (PlayerRiding.call_horse): viene corriendo y luego lo sigue.
func call_over() -> void:
	order_follow()
	_called = true


## El asiento de la silla (mundo): sube y baja con el paso (SEAT_BONE).
func seat_point() -> Vector3:
	var skeleton := _skeleton()
	if skeleton != null:
		var bone := skeleton.find_bone(SEAT_BONE)
		if bone >= 0:
			return skeleton.global_transform * (skeleton.get_bone_global_pose(bone) * SEAT_IN_BONE)
	return global_position + global_basis.y.normalized() * float(_info.height)


## Hacia dónde va el cuerpo (mundo, sin escala): el del modelo, inclinado con la cuesta.
func seat_basis() -> Basis:
	var basis := _model.global_basis if _model != null else global_basis
	return basis.orthonormalized()


func _skeleton() -> Skeleton3D:
	if _model == null:
		return null
	var found := _model.find_children("*", "Skeleton3D", true, false)
	return found[0] as Skeleton3D if not found.is_empty() else null


## Lo monta [who]: deja de hacer lo suyo y no se mueve hasta que ride_step lo lleve. Choca a la altura del
## jinete (RIDER_LOW..RIDER_HIGH).
func take_rider(who: Node3D) -> void:
	rider = who
	if _anim_player != null:
		HorseTrot.ensure(_anim_player, _skeleton())
		# La silla y el jinete se muestrean en el mismo paso de física.
		_anim_player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	_goal = null
	_stroll = Vector3.INF
	_called = false
	_stand_up()
	halt()
	if _rider_shape == null:
		_rider_shape = CollisionShape3D.new()
		_rider_shape.name = "RiderShape"
		var capsule := CapsuleShape3D.new()
		capsule.radius = RIDER_RADIUS
		capsule.height = RIDER_HIGH - RIDER_LOW
		_rider_shape.shape = capsule
		_rider_shape.position = Vector3(0.0, (RIDER_LOW + RIDER_HIGH) * 0.5, 0.0)
		add_child(_rider_shape)


## Se baja el jinete: espera donde está.
func drop_rider() -> void:
	rider = null
	if _anim_player != null:
		_anim_player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_IDLE
	halt()
	if _rider_shape != null:
		_rider_shape.queue_free()
		_rider_shape = null
	if is_inside_tree() and _terrain != null:
		order_wait()


## Se para en seco (al subir y bajar el jinete).
func halt(delta := 0.0) -> void:
	_ride_speed = 0.0
	velocity = Vector3.ZERO
	_moving = false
	_animate()
	if delta > 0.0 and _anim_player != null:
		_anim_player.advance(delta)


## Un paso montado: va hacia [direction] (mundo; cero, se para) al aire [gait] (Gait), girando como un
## caballo, que solo avanza hacia donde mira. Devuelve el aire al que va de verdad: sin aguante o sin comer y
## beber no galopa; nadando va al paso.
func ride_step(direction: Vector3, gait: int, delta: float) -> int:
	var up := (global_position - _terrain.global_position).normalized()
	up_direction = up
	_frozen = false
	_update_swim()
	var want := _tangent(direction)
	if want == Vector3.ZERO:
		gait = Gait.STOP
	if gait == Gait.GALLOP and (winded or not is_content()):
		gait = Gait.TROT
	if _swimming and gait > Gait.WALK:
		gait = Gait.WALK
	var pace := (velocity - get_platform_velocity()).slide(up).length()
	if gait == Gait.GALLOP and pace > GAIT_SPEED[Gait.TROT]:
		stamina = maxf(stamina - delta / GALLOP_TIME, 0.0)
		if stamina <= 0.0:
			winded = true
	else:
		stamina = minf(stamina + delta / RECOVER_TIME * (0.5 if gait == Gait.TROT else 1.0), 1.0)
		if winded and stamina >= WINDED_UNTIL:
			winded = false
	var target := GAIT_SPEED[gait]
	if want != Vector3.ZERO:
		var angle := absf(_forward.signed_angle_to(want, up))
		_turn_rate = GAIT_TURN[gait]
		if angle > PIVOT and _ride_speed < PIVOT_PACE:
			target = 0.0
		elif angle > SLOW_TURN:
			target *= lerpf(1.0, 0.5, inverse_lerp(SLOW_TURN, PIVOT, minf(angle, PIVOT)))
		_face(want, delta)
	var heading := _forward
	if target > 0.0 and _ledge_ahead(heading, RIDE_DROP):
		target = 0.0
	_ride_speed = move_toward(_ride_speed, target, (RIDE_ACCEL if target > _ride_speed else RIDE_BRAKE) * delta)
	# Contra una pared no sigue «corriendo» en el sitio.
	if _ride_speed > 0.5 and is_on_wall() and get_real_velocity().slide(up).length() < _ride_speed * 0.3:
		_ride_speed = minf(_ride_speed, GAIT_SPEED[Gait.WALK])
	_moving = _ride_speed > 0.05
	# La velocidad va siempre hacia donde mira (_move con el acelerón ya hecho aquí).
	var accel := _accel
	_accel = 1000.0
	_move(heading if _moving else Vector3.ZERO, _ride_speed, up, delta)
	_accel = accel
	if _moving:
		_unstick(heading, _ride_speed, 0.0, delta)
	else:
		_stuck = 0.0
	_pose(up)
	_tilt_model(up, delta)
	_animate(delta)
	if _anim_player != null:
		_anim_player.advance(delta)
	return gait


## El caballo inclina el cuerpo con la cuesta (tilt): el suelo bajo las manos y bajo las patas.
func _tilt_model(up: Vector3, delta: float) -> void:
	if not bool(_info.get("tilt", false)) or _model == null:
		return
	var want := 0.0
	if not _swimming and is_on_floor():
		var half := float(_info.length) * TILT_REACH
		var forward := _tangent(_forward)
		var space := get_world_3d().direct_space_state
		var heights: Array[float] = []
		for side in [1.0, -1.0]:
			var at: Vector3 = global_position + forward * half * side
			var query := PhysicsRayQueryParameters3D.create(at + up * 1.2, at - up * 1.6, PhysicsLayers.WORLD,
				[get_rid()])
			var hit := space.intersect_ray(query)
			if hit.is_empty():
				break
			heights.append(((hit.position as Vector3) - global_position).dot(up))
		if heights.size() == 2:
			want = clampf(atan2(heights[0] - heights[1], half * 2.0), -TILT_MAX, TILT_MAX)
	_tilt = lerpf(_tilt, want, 1.0 - exp(-TILT_RATE * delta))
	# Girar sobre +X por un ángulo positivo baja el morro (+Z): el morro sube con -_tilt.
	_model.basis = Basis(Vector3.RIGHT, -_tilt) * _model_basis


# --- Guardar --------------------------------------------------------------------------------------

func save_data() -> Dictionary:
	var out := {"species": String(species), "mode": int(mode), "food": food, "water": water,
		"udder": udder, "grown": grown, "hungry": hungry_days, "adult": String(adult), "pregnant": pregnant,
		"rest": rest_days}
	if saddled:
		out.saddled = true
	if mode == Mode.WAIT and wait_spot.is_finite():
		out.wait_spot = [wait_spot.x, wait_spot.y, wait_spot.z]
	return out


func restore(entry: Dictionary) -> void:
	food = clampf(float(entry.get("food", START)), 0.0, FULL)
	water = clampf(float(entry.get("water", START)), 0.0, FULL)
	udder = maxf(float(entry.get("udder", 0.0)), 0.0)
	grown = clampf(float(entry.get("grown", 0.0)), 0.0, 1.0)
	hungry_days = maxf(float(entry.get("hungry", 0.0)), 0.0)
	adult = StringName(entry.get("adult", ""))
	pregnant = float(entry.get("pregnant", -1.0))
	rest_days = maxf(float(entry.get("rest", 0.0)), 0.0)
	saddled = bool(entry.get("saddled", false)) and can_carry()
	_dress_saddle()
	mode = Mode.WAIT if int(entry.get("mode", 0)) == Mode.WAIT else Mode.FOLLOW
	var spot: Array = entry.get("wait_spot", [])
	wait_spot = Vector3(spot[0], spot[1], spot[2]) if spot.size() == 3 else Vector3.INF
	if mode == Mode.WAIT and not wait_spot.is_finite():
		wait_spot = _terrain.global_transform.affine_inverse() * global_position


# --- Vivir: comer, beber, la leche, crecer ----------------------------------------------------------

## Pasan [days] días de juego.
func live(days: float) -> void:
	if days <= 0.0:
		return
	var rules := FarmingRules.current()
	days *= rules.livestock_speed
	if _grazing():
		food = minf(food + days * GRAZE, FULL)
	food = maxf(food - days, 0.0)
	water = maxf(water - days, 0.0)
	if is_content():
		hungry_days = 0.0
		if gives_milk():
			udder = minf(udder + float(_info.milk) * days, float(_info.milk) * UDDER_DAYS)
		if is_young():
			grown = minf(grown + days / float(_info.grow_days), 1.0)
			if grown >= 1.0:
				_grow_up()
		if is_female():
			rest_days = maxf(rest_days - days, 0.0)
			if pregnant >= 0.0:
				pregnant += days
				if pregnant >= float(_info.gestation):
					_give_birth()
		return
	hungry_days += days
	if rules.starve_kills and hungry_days >= rules.starve_days:
		var keeper := Livestock.keeper(get_tree())
		if keeper != null:
			keeper.starve(self)


## Si pasta ahora: quieto, en tierra (o lejos, donde no hay colisión: se le supone) y fuera del invierno.
func _grazing() -> bool:
	return not _moving and not _swimming and _chill < GRAZE_CHILL and (_frozen or is_on_floor())


func _grow_up() -> void:
	var was := display_name()
	grown = 0.0
	var into := adult_kind()
	adult = &""
	_become(into)
	var survival = _player.get("survival") if _player != null else null
	if survival != null and global_position.distance_to(_player.global_position) < 60.0:
		survival.notify(tr("LIVESTOCK_GREW_UP") % [_capital(was), display_name()])


## Pare la cría a su lado (Livestock.born) y descansa.
func _give_birth() -> void:
	pregnant = -1.0
	rest_days = float(_info.rest)
	var keeper := Livestock.keeper(get_tree()) if is_inside_tree() else null
	if keeper == null:
		return
	var young := keeper.born(self)
	if young == null:
		return
	var survival = _player.get("survival") if _player != null else null
	if survival != null and global_position.distance_to(_player.global_position) < 60.0:
		survival.notify(tr("LIVESTOCK_BORN") % [_capital(display_name()), young.display_name()])


## Si puede quedarse preñada ahora: hembra adulta, contenta, sin estar ya preñada ni descansando.
func can_conceive() -> bool:
	return is_female() and is_content() and pregnant < 0.0 and rest_days <= 0.0


## Mira si tiene un macho cerca y sitio para la cría: entonces se queda preñada (lo llama _physics_process
## de vez en cuando).
func _try_mate() -> void:
	if not can_conceive():
		return
	var keeper := Livestock.keeper(get_tree())
	if keeper == null or keeper.find_mate(self) == null:
		return
	var young: StringName = _info.young
	if keeper.room_left(self) < float(SPECIES[young].room):
		return
	pregnant = 0.0


static func _capital(text: String) -> String:
	return text.substr(0, 1).to_upper() + text.substr(1) if text != "" else text


# --- El paso --------------------------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	if _player == null or not is_instance_valid(_player) or _terrain == null \
			or GameManager.current_state != GameManager.State.PLAYING:
		return
	_chill_left -= delta
	if _chill_left <= 0.0:
		_chill_left = CHILL_EVERY
		_chill = Seasons.chill(global_position - _terrain.global_position)
		_try_mate()
	live(WorldTime.hours_elapsed(delta) / 24.0)
	# Montado lo mueve el jinete (ride_step, desde el paso del jugador).
	if rider != null:
		if not is_instance_valid(rider):
			drop_rider()
		return
	stamina = minf(stamina + delta / RECOVER_TIME, 1.0)
	if winded and stamina >= WINDED_UNTIL:
		winded = false
	_step(delta)


func _step(delta: float) -> void:
	var up := (global_position - _terrain.global_position).normalized()
	up_direction = up
	var to_player := _player.global_position - global_position
	var distance := to_player.slide(up).length()
	var riding := distance > FREEZE and _riding()
	if distance <= FREEZE or riding:
		_update_swim()
	# Llamado con el silbido viene corriendo: solo aparece de golpe desde donde no hay colisión.
	if _called and (mode != Mode.FOLLOW or distance <= FOLLOW_START):
		_called = false
	if mode == Mode.FOLLOW and distance > (FREEZE if _called else TELEPORT) and _teleport():
		_called = false
		return
	_frozen = distance > FREEZE and not riding
	if distance > FREEZE:
		if riding:
			_ride(up, delta)
			return
		velocity = Vector3.ZERO
		_moving = false
		# Con el mismo ritmo que el frío: no hace falta mirar los bebederos cada paso.
		if _chill_left == CHILL_EVERY:
			_consume_far()
		return
	_ledge_drop = LEDGE_DROP
	var step := _follow(to_player, distance, delta) if mode == Mode.FOLLOW else _wait(delta)
	var heading: Vector3 = step[0]
	var speed: float = step[1]
	if _swimming and speed > 0.0:
		speed = minf(speed, float(_info.walk_speed) * 1.3)
	if speed > 0.0 and mode == Mode.WAIT and _ledge_ahead(heading, _ledge_drop):
		heading = Vector3.ZERO
		speed = 0.0
		_blocked_by_ledge()
		_stroll = Vector3.INF
	if speed > 0.0 and _off_deck(heading):
		heading = Vector3.ZERO
		speed = 0.0
	# _wait ya ha contado el descanso y comprobado si hay que moverse. Solo se ahorra
	# resolver otra vez el mismo contacto. Barcos, edificios y monturas siguen cada paso.
	if speed == 0.0 and distance > REST_DISTANCE and _resting_on_terrain():
		_consume_nearby()
		return
	_moving = speed > 0.0
	if _moving:
		_stand_up()
	_move(heading, speed, up, delta)
	_watch_deck(up)
	if _moving:
		_face(heading, delta)
		_unstick(heading, speed, distance, delta)
	else:
		_stuck = 0.0
		_glance(to_player, distance, delta)
	_pose(up)
	_tilt_model(up, delta)
	_consume_nearby()
	_animate(delta)


func _resting_on_terrain() -> bool:
	if mode != Mode.WAIT or _moving or _swimming or _jump or _rest_left <= 0.0 or can_carry() \
			or not velocity.is_zero_approx() or not is_on_floor() or get_slide_collision_count() != 1:
		return false
	return (Engine.get_physics_frames() + _phase) % REST_STRIDE != 0 \
		and get_slide_collision(0).get_collider() is VoxelLodTerrain


## Siguiendo al jugador: [hacia dónde, a qué velocidad].
func _follow(to_player: Vector3, distance: float, delta: float) -> Array:
	if distance <= FOLLOW_START and not (_moving and distance > FOLLOW_STOP):
		return [Vector3.ZERO, 0.0]
	var heading := steer(_player.global_position, FOLLOW_STOP * 0.8, delta, true)
	if heading == Vector3.ZERO:
		heading = _tangent(to_player)
	var speed := float(_info.walk_speed)
	if distance >= RUN_FROM:
		speed = float(_info.run_speed)
		if _called:
			speed = maxf(speed, GAIT_SPEED[Gait.TROT] * 1.4)
	elif distance >= FOLLOW_START + 1.5:
		speed = lerpf(float(_info.walk_speed), float(_info.run_speed),
			inverse_lerp(FOLLOW_START + 1.5, RUN_FROM, distance))
	var push := _apart()
	if push != Vector3.ZERO:
		heading = _tangent(heading + push * 0.6)
	return [heading, speed]


## Esperando: va al bebedero si tiene sed o al pesebre si tiene hambre y no hay pasto; si no, quieto (o
## tumbado) un rato y luego a otro sitio: dentro de su cercado si está en uno (Fence), o cerca del suyo.
func _wait(delta: float) -> Array:
	if not wait_spot.is_finite():
		order_wait()
	var frame := _terrain.global_transform
	if _goal == null:
		_goal = _find_goal(frame * wait_spot)
	if _goal != null:
		if not is_instance_valid(_goal) or not _wants(_goal):
			_goal = null
		else:
			var far := (_goal.global_position - global_position).slide(up_direction).length()
			if far > TROUGH_REACH + _body_reach:
				return [steer(_goal.global_position, TROUGH_REACH, delta), float(_info.walk_speed)]
			_face(_goal.global_position - global_position, delta)
			_consume(_goal)
			_goal = null
			return [Vector3.ZERO, 0.0]
	if _stroll.is_finite():
		var spot := frame * _stroll
		var left := (spot - global_position).slide(up_direction).length()
		_stroll_left -= delta
		if left > 0.6 and _stroll_left > 0.0:
			var heading := steer(spot, 0.5, delta)
			var push := _apart()
			if push != Vector3.ZERO and heading != Vector3.ZERO:
				heading = _tangent(heading + push * 0.8)
			return [heading, float(_info.walk_speed) * 0.8]
		_stroll = Vector3.INF
		_rest_left = _rng.randf_range(REST_TIME.x, REST_TIME.y)
	_rest_left -= delta
	_crowd_left -= delta
	if _crowd_left <= 0.0:
		_crowd_left = CROWD_EVERY
		if _must_make_room():
			_stand_up()
			_go_stroll(frame)
			return [Vector3.ZERO, 0.0]
	if _rest_left > 0.0:
		return [Vector3.ZERO, 0.0]
	if _info.lie != &"" and not _lying and _rng.randf() < LIE_CHANCE:
		_lying = true
		_rest_left = _rng.randf_range(LIE_TIME.x, LIE_TIME.y)
		_play(_info.lie)
		return [Vector3.ZERO, 0.0]
	_stand_up()
	_go_stroll(frame)
	return [Vector3.ZERO, 0.0]


func _go_stroll(frame: Transform3D) -> void:
	_stroll = _next_stroll(frame)
	_stroll_left = STROLL_GIVE_UP


## Adónde pasear ahora (marco del terreno): un sitio del cercado en que espera o, sin cercado, a menos de
## WANDER m de su sitio; de STROLL_TRIES, el que más holgura deja con los otros (_room_at).
func _next_stroll(frame: Transform3D) -> Vector3:
	var pen := Fence.pen_at(get_tree(), frame * wait_spot)
	var others := _neighbours(frame)
	var best := Vector3.INF
	var best_room := -INF
	for attempt in STROLL_TRIES:
		var spot := Vector3.INF
		if pen != null:
			var inside := pen.random_inside(_rng, maxf(float(_info.length) * 0.6, 1.0))
			if inside.is_finite():
				spot = frame.affine_inverse() * inside
		if not spot.is_finite():
			var up := wait_spot.normalized()
			var side := up.cross(Vector3.UP if absf(up.y) < 0.95 else Vector3.RIGHT).normalized()
			spot = wait_spot + side.rotated(up, _rng.randf() * TAU) * _rng.randf_range(1.0, WANDER)
		var room := _room_at(frame * spot, others)
		if room > best_room:
			best = spot
			best_room = room
		if room >= SPACING:
			break
	return best


## Los otros animales de granja cerca de su sitio, como [dónde está o adónde va (mundo), su medio largo].
## Del que pasea cuentan las dos cosas.
func _neighbours(frame: Transform3D) -> Array:
	var out := []
	var around := frame * wait_spot
	var reach := WANDER * 2.0 + 30.0
	for node in get_tree().get_nodes_in_group(GROUP):
		var other := node as FarmAnimal
		if other == null or other == self or other.global_position.distance_to(around) > reach:
			continue
		var half := float(other._info.length) * 0.5
		out.append([other.global_position, half])
		if other._stroll.is_finite():
			out.append([frame * other._stroll, half])
	return out


## La holgura (m) que le queda en [at] (mundo) con [others] (_neighbours): la menor distancia entre
## centros menos los dos medios largos.
func _room_at(at: Vector3, others: Array) -> float:
	var room := INF
	var half := float(_info.length) * 0.5
	for entry: Array in others:
		var gap := ((entry[0] as Vector3) - at).slide(up_direction).length() - half - float(entry[1])
		room = minf(room, gap)
	return room


## Si otro animal quieto (o que también espera) se le ha metido encima y le toca a él irse: se va el que
## está de pie antes que el tumbado y, si los dos igual, el de id mayor.
func _must_make_room() -> bool:
	var mine := body_segment()
	for node in get_tree().get_nodes_in_group(GROUP):
		var other := node as FarmAnimal
		if other == null or other == self or other._stroll.is_finite():
			continue
		if other.global_position.distance_to(global_position) > float(_info.length) + float(other._info.length):
			continue
		var theirs := other.body_segment()
		var closest := Geometry3D.get_closest_points_between_segments(mine[0], mine[1], theirs[0], theirs[1])
		var gap := closest[0].distance_to(closest[1]) - float(_info.radius) - float(other._info.radius)
		if gap >= CROWD:
			continue
		if _lying != other._lying:
			if not _lying:
				return true
			continue
		if get_instance_id() > other.get_instance_id():
			return true
	return false


## Si hay pasto aquí ahora (fuera del invierno).
func can_graze() -> bool:
	return _chill < GRAZE_CHILL


## Si tiene hambre para ir al pesebre: poca comida y sin pasto (o casi nada).
func _needs_manger() -> bool:
	return food < THIRSTY and (not can_graze() or food < 0.15)


## El bebedero (con sed) o el pesebre (con hambre y sin pasto) que le sirve a menos de TROUGH_SEEK m de
## [around] (mundo), o null.
func _find_goal(around: Vector3) -> Node3D:
	if water < THIRSTY:
		for trough in WaterTrough.around(get_tree(), around, TROUGH_SEEK, global_position):
			if trough.water > 0:
				return trough
	if _needs_manger():
		for manger in mangers(get_tree(), around, TROUGH_SEEK, global_position):
			if has_feed(manger):
				return manger
	return null


## Si [goal] (bebedero o pesebre) aún le sirve.
func _wants(goal: Node3D) -> bool:
	if goal is WaterTrough:
		return water < THIRSTY and (goal as WaterTrough).water > 0
	if goal is Storage:
		return _needs_manger() and has_feed(goal as Storage)
	return false


## Bebe o come en [goal] hasta casi lleno.
func _consume(goal: Node3D) -> void:
	if goal is WaterTrough:
		var trough := goal as WaterTrough
		while water < FULL - SIP / appetite() * 0.5 and trough.take(1) > 0:
			give_water(SIP / appetite())
	elif goal is Storage:
		var inventory := (goal as Storage).inventory
		while true:
			var item := _feed_in(inventory)
			if item == null:
				break
			var bite := float(LivestockActions.FEED[item.id]) / appetite()
			if food > FULL - bite * 0.5:
				break
			inventory.remove_item(item, 1)
			feed(bite)


## Los pesebres (Storage de MANGER) a menos de [reach] m de [at] (mundo), del más cercano a [from].
static func mangers(tree: SceneTree, at: Vector3, reach: float, from: Vector3) -> Array[Storage]:
	var out: Array[Storage] = []
	for node in tree.get_nodes_in_group(Storage.GROUP):
		var storage := node as Storage
		if storage != null and storage.item_id == MANGER and storage.is_inside_tree() \
				and not storage.is_queued_for_deletion() and storage.global_position.distance_to(at) <= reach:
			out.append(storage)
	out.sort_custom(func(a: Storage, b: Storage) -> bool:
		return a.global_position.distance_to(from) < b.global_position.distance_to(from))
	return out


## Si [manger] tiene algo que comer.
static func has_feed(manger: Storage) -> bool:
	return _feed_in(manger.inventory) != null


static func _feed_in(inventory: Inventory) -> ItemData:
	for item in inventory.items:
		if item != null and LivestockActions.FEED.has(item.data.id):
			return item.data
	return null


## Con sed o con hambre, bebe del bebedero o come del pesebre que tenga al lado (también siguiendo al
## jugador, si pasa junto a uno).
func _consume_nearby() -> void:
	if _moving or (water >= THIRSTY and not _needs_manger()):
		return
	var reach := TROUGH_REACH + _body_reach + 0.5
	if water < THIRSTY:
		var trough := WaterTrough.nearest(get_tree(), global_position, reach)
		if trough != null and trough.water > 0:
			_consume(trough)
	if _needs_manger():
		for manger in mangers(get_tree(), global_position, reach, global_position):
			_consume(manger)
			break
	_goal = null


## Lejos del jugador: bebe y come de lo que tenga a menos de TROUGH_SEEK m de su sitio (o de él), sin ir
## andando: allí no hay colisión.
func _consume_far() -> void:
	var around := _terrain.global_transform * wait_spot if wait_spot.is_finite() else global_position
	var goal := _find_goal(around)
	while goal != null:
		_consume(goal)
		var next := _find_goal(around)
		if next == goal:
			break
		goal = next


## Lo que lo aparta de los otros animales de granja que tiene encima (en el plano, o cero).
func _apart() -> Vector3:
	var push := Vector3.ZERO
	var reach := float(_info.length) * APART + 0.5
	for node in get_tree().get_nodes_in_group(GROUP):
		var other := node as Node3D
		if other == null or other == self:
			continue
		var away := (global_position - other.global_position).slide(up_direction)
		var d := away.length()
		if d > 0.01 and d < reach:
			push += away / d * (1.0 - d / reach)
	return push


func _stand_up() -> void:
	if _lying:
		_lying = false
		_play(_info.idle)


# --- Lo suyo de CompanionBody ---------------------------------------------------------------------

func _may_jump_to_player() -> bool:
	return mode == Mode.FOLLOW


func _jump_speed() -> float:
	return 4.0


func _fits_at(feet: Vector3, up: Vector3, look := Vector3.ZERO) -> bool:
	if _capsule == null or not is_inside_tree():
		return true
	if look == Vector3.ZERO:
		look = _tangent(Vector3.FORWARD if absf(up.z) < 0.9 else Vector3.RIGHT)
	var probe := CapsuleShape3D.new()
	probe.radius = _capsule.radius * 0.9
	probe.height = maxf(_capsule.height - 0.1, probe.radius * 2.0)
	var frame := Basis(up.cross(look).normalized(), up, look) * Basis(Vector3.RIGHT, PI * 0.5)
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = probe
	query.transform = Transform3D(frame, feet + up * (_capsule.radius + 0.05))
	query.collision_mask = PhysicsLayers.WORLD
	query.exclude = [get_rid()]
	return get_world_3d().direct_space_state.intersect_shape(query, 1).is_empty()


## Recién nacido: a un lado de [mother] o detrás, donde quepa sobre el suelo. Si no hay sitio (lejos del
## jugador no hay colisión del terreno) se queda donde ella, y se apartan al andar.
func place_beside(mother: FarmAnimal) -> void:
	if not is_inside_tree() or not mother.is_inside_tree():
		return
	var up := (mother.global_position - _terrain.global_position).normalized()
	var forward := _tangent(mother.facing())
	var side := up.cross(forward).normalized()
	var gap := float(mother._info.radius) + float(_info.radius) + 0.2
	var back := float(mother._info.length) * 0.5 + float(_info.length) * 0.5 + 0.1
	var space := get_world_3d().direct_space_state
	for offset in [side * gap, -side * gap, -forward * back]:
		var spot: Vector3 = mother.global_position + offset
		var query := PhysicsRayQueryParameters3D.create(spot + up * 1.5, spot - up * 2.0, PhysicsLayers.WORLD,
			[get_rid(), mother.get_rid()])
		var hit := space.intersect_ray(query)
		if hit.is_empty():
			continue
		var feet: Vector3 = hit.position + up * 0.05
		if _fits_at(feet, up, forward):
			global_position = feet
			reset_physics_interpolation()
			return


## Aparece junto al jugador (al comprarlo): true si ha encontrado sitio.
func appear_near_player() -> bool:
	return _teleport()


# --- Animación ------------------------------------------------------------------------------------

## Fuera de cámara se reparten las poses entre fotogramas. Al volver a entrar en
## vista se aplica todo el tiempo pendiente, sin espaciar la animación visible.
func _process(delta: float) -> void:
	if _anim_player == null or can_carry() or not _anim_player.is_playing():
		return
	_anim_accum += delta
	if (Engine.get_process_frames() + _phase) % AnimationLod.HIDDEN_STRIDE == 0 \
			or AnimationLod.in_view(self, float(_info.height) + _body_reach):
		_anim_player.advance(_anim_accum)
		_anim_accum = 0.0


## Aire y fase de la zancada que se ve, también al acelerar, frenar o girar sobre el sitio.
func animated_gait() -> Gait:
	if _anim == _info.walk:
		return Gait.WALK
	if _anim == HorseTrot.CLIP:
		return Gait.TROT
	if _anim == _info.run:
		return Gait.GALLOP
	return Gait.STOP


func stride_phase() -> float:
	if _anim_player == null or _anim_player.current_animation_length <= 0.0:
		return 0.0
	return _anim_player.current_animation_position / _anim_player.current_animation_length


func _animate(_delta: float = 0.0) -> void:
	if _anim_player == null:
		return
	if _lying:
		return
	var pace := (velocity - get_platform_velocity()).slide(up_direction).length()
	if not _moving or pace < 0.15:
		_play(_info.idle)
		_anim_player.speed_scale = 1.0
		return
	var running := pace > float(_info.get("run_from", (float(_info.walk_speed) + float(_info.run_speed)) * 0.5))
	var clip := float(_info.run_clip if running else _info.walk_clip)
	var anim: StringName = _info.run if running else _info.walk
	if rider != null and _anim_player.has_animation(HorseTrot.CLIP):
		# Al frenar cambia un poco más tarde para que una cuesta no alterne los clips sin parar.
		var gait := animated_gait()
		var trot_from := float(_info.run_from) - (GAIT_MARGIN if gait >= Gait.TROT else 0.0)
		var gallop_from := GALLOP_FROM - (GAIT_MARGIN if gait == Gait.GALLOP else 0.0)
		if pace > trot_from and pace <= gallop_from:
			anim = HorseTrot.CLIP
			clip = HorseTrot.CLIP_SPEED * float(_info.get("scale", 1.0))
	_play(anim)
	_anim_player.speed_scale = clampf(pace / clip, 0.5, 2.5)


func _play(anim: StringName, blend := BLEND) -> void:
	if _anim_player == null or anim == &"" or anim == _anim or not _anim_player.has_animation(anim):
		return
	_anim = anim
	_anim_accum = 0.0
	_anim_player.speed_scale = 1.0
	_anim_player.play(anim, blend)


## Los clips de la fauna no se repiten solos (los llevaba su AnimationTree): vuelve a empezar el de
## ahora; tumbado, se queda en el último fotograma.
func _on_clip_finished(anim: StringName) -> void:
	if anim != _anim:
		return
	if _lying:
		_anim_player.pause()
		return
	var rate := _anim_player.speed_scale
	_anim_player.play(anim, 0.0)
	_anim_player.speed_scale = rate
