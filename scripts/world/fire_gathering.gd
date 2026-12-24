extends RefCounted

## La velada alrededor de un fuego: de noche, con dos o más sentados, uno toca la lira o cuenta una
## historia y los demás escuchan. Es la misma para los colonos (SettlerLeisure) y para los vecinos de los
## poblados (Villager): cada fuego lleva la suya (of), la abre quien actúa (begin) y la mueve él mismo en
## cada paso (tick); si deja de hacerlo, se acaba sola. Quien toca lleva la lira en la mano (MusicPose); a
## quien cuenta se le leen las frases encima de la cabeza. Al jugador que está cerca lo anima. Ver
## docs/villagers.md (Las veladas).

enum Kind {NONE, SONG, TALE}

const META := &"gathering"
const LYRE := &"lyre"
const SONG_EVENT := &"lyre_song"
const Visual := preload("res://scripts/world/furniture_visual.gd")
## Cuentos (VTALE_<n>_<frase>) y las frases de cada uno.
const TALES := 5
const TALE_LINES := 4
const LINE_TIME := 6.5
const SONG_TIME := Vector2(45.0, 80.0)
## Lo que descansa un fuego entre una actuación y otra (s).
const PAUSE := Vector2(20.0, 60.0)
## Desde qué hora se hace velada, a cuánto se leen las frases y a cuánto anima al jugador (m).
const FROM_HOUR := 18.0
const READ_RANGE := 14.0
const CHEER_RANGE := 10.0
## La cordura que devuelve al jugador por segundo.
const CHEER := 0.0012

var kind := Kind.NONE
var performer: Node3D

var _left := 0.0
var _rest_until := 0.0
var _tale := 0
var _line := -1
var _last_tale := -1
var _frame := -1
var _label: Label3D
var _audio: Node
var _lyre: MeshInstance3D
var _pose: CombatPose


## La velada de [fire] (una por fuego).
static func of(fire: Node) -> RefCounted:
	if not fire.has_meta(META):
		fire.set_meta(META, new())
	return fire.get_meta(META)


## Si es hora de velada.
static func hour_ok(h: float) -> bool:
	return h >= FROM_HOUR and h < Villager.BED_HOUR


## Si hay alguien actuando ahora.
func active() -> bool:
	if kind != Kind.NONE and (not is_instance_valid(performer) or not performer.is_inside_tree()
			or Engine.get_physics_frames() - _frame > 10):
		stop()
	return kind != Kind.NONE


## Si [who] es quien actúa.
func led_by(who: Node3D) -> bool:
	return performer == who and active()


## Si ya se puede empezar otra.
func idle() -> bool:
	return not active() and _now() >= _rest_until


## Empieza a actuar [who]: con lira ([lyre]) toca; sin ella, cuenta. [skeleton] y [pose], los de su humano
## (sin ellos, aún con un cuerpo prestado, solo se oye).
func begin(who: Node3D, lyre: bool, rng: RandomNumberGenerator, skeleton: Skeleton3D = null, pose: CombatPose = null) -> void:
	stop()
	performer = who
	_frame = Engine.get_physics_frames()
	if lyre:
		kind = Kind.SONG
		_left = rng.randf_range(SONG_TIME.x, SONG_TIME.y)
		_audio = EntityAudio.new()
		_audio.set(&"loop_event", SONG_EVENT)
		who.add_child(_audio)
		if skeleton != null and pose != null:
			_pose = pose
			_lyre = MeshInstance3D.new()
			_lyre.name = "Lyre"
			_lyre.mesh = Visual.make_mesh(LYRE)
			_lyre.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			skeleton.add_child(_lyre)
			pose.music.node = _lyre
	else:
		kind = Kind.TALE
		_tale = rng.randi() % TALES
		if _tale == _last_tale:
			_tale = (_tale + 1) % TALES
		_last_tale = _tale
		_line = -1
		_left = 0.0
		_label = Label3D.new()
		_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		_label.pixel_size = 0.0032
		_label.font_size = 44
		_label.outline_size = 12
		_label.outline_modulate = Color(0.1, 0.06, 0.02, 0.9)
		_label.modulate = Color(1.0, 0.93, 0.78)
		_label.width = 900.0
		_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_label.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
		_label.visibility_range_end = READ_RANGE
		_label.position = Vector3.UP * 2.0
		who.add_child(_label)


## Un paso de quien actúa. Falso cuando ha acabado.
func tick(delta: float, player: Node3D) -> bool:
	if kind == Kind.NONE:
		return false
	_frame = Engine.get_physics_frames()
	_left -= delta
	if kind == Kind.SONG:
		if _pose != null and is_instance_valid(_pose):
			_pose.music.weight = move_toward(_pose.music.weight, 1.0, delta * 2.0)
			_pose.music.time += delta
	elif _left <= 0.0:
		_line += 1
		if _line < TALE_LINES:
			_label.text = TranslationServer.translate("VTALE_%d_%d" % [_tale + 1, _line + 1])
			_left = LINE_TIME
	if player != null and is_instance_valid(player) \
			and player.global_position.distance_to(performer.global_position) < CHEER_RANGE:
		var needs: Variant = player.get("needs")
		if needs is SurvivalNeeds:
			needs.sanity = minf(needs.sanity + CHEER * delta, 1.0)
	if _left <= 0.0:
		_rest_until = _now() + randf_range(PAUSE.x, PAUSE.y)
		stop()
		return false
	return true


## Si el que actúa gesticula al contar (no canta).
func telling() -> bool:
	return kind == Kind.TALE


func stop() -> void:
	kind = Kind.NONE
	performer = null
	for node: Variant in [_label, _audio, _lyre]:
		if node != null and is_instance_valid(node):
			(node as Node).queue_free()
	_label = null
	_audio = null
	_lyre = null
	if _pose != null and is_instance_valid(_pose):
		_pose.music.weight = 0.0
		_pose.music.node = null
	_pose = null


static func _now() -> float:
	return Time.get_ticks_msec() * 0.001
