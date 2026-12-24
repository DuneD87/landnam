extends RefCounted

## El cuerpo de quien descansa sentado en un banco o a una mesa (SettlerLeisure, VillagerRest), por código sobre
## la pose sentada: se inclina, apoya los brazos en el tablero, mira a unos y a otros, a su comida o al fuego,
## mastica y, por turnos, habla moviendo las manos. Cada uno a su aire: nadie va a la par de otro. Lo lleva
## advance (quien lo sienta, en cada paso) y lo pone apply (CombatPose, antes que EatingPose, que baja la comida
## a la mesa con table_spot). Ver docs/villagers.md (El descanso).

const TABLE_Y := 0.76
## En el marco del asiento (mira a -Z): la cabeza, las muñecas sobre la mesa y la comida al bajarla.
const HEAD := Vector3(0.0, 1.22, -0.06)
const WRIST := Vector3(0.15, TABLE_Y + 0.045, -0.41)
const FOOD := Vector3(0.13, TABLE_Y + 0.09, -0.42)
const PLATE := Vector3(0.05, TABLE_Y, -0.6)
## Lo que gira la cabeza a los lados, hacia arriba y hacia abajo (grados), y cómo se reparte con la espalda.
const YAW := 62.0
const PITCH := Vector2(-14.0, 34.0)
const SHARE := Vector3(0.18, 0.34, 0.48)
## Cuánto se inclina a la mesa, y lo que añade comer, hablar y cada bocado (grados).
const LEAN := 14.0
const LEAN_MEAL := 5.0
const LEAN_TALK := 4.0
const LEAN_BITE := 5.0
## Lo que dura cada mirada, cada turno al hablar y lo que calla luego (s), y lo que tarda en arrancarse.
const LOOK_TIME := Vector2(1.6, 5.0)
const TALK_TIME := Vector2(2.5, 6.5)
const HUSH_TIME := Vector2(3.0, 10.0)
const START_TIME := 3.0

var weight := 0.0
## Dónde tiene la cabeza (mundo), para que le miren, y si está hablando.
var head := Vector3.INF
var speaking := false
var at_table := false

var _seat := Transform3D.IDENTITY
var _time := 0.0
var _phase := 0.0
var _slouch := 0.0
var _folded := false
var _look_left := 0.0
var _look := Vector3.INF
var _look_plate := false
var _look_at: RefCounted
var _talk_left := 0.0
var _hush := 0.0
var _hand := 1.0
var _yaw := 0.0
var _pitch := 0.0
var _lean := 0.0
var _talk := 0.0
var _meal := 0.0
var _lift := 0.0
var _chew := 0.0


## Se acaba de sentar en [seat] (mundo), a una mesa o no ([table]).
func begin(seat: Transform3D, table: bool, rng: RandomNumberGenerator) -> void:
	_seat = seat.orthonormalized()
	at_table = table
	head = _seat * HEAD
	_phase = rng.randf() * TAU
	_time = rng.randf() * 60.0
	_slouch = rng.randf_range(-3.0, 5.0)
	_folded = rng.randf() < 0.4
	_hush = rng.randf_range(0.5, HUSH_TIME.x)
	_look_left = 0.0


## Se levanta: suelta la pose de golpe, como se levanta.
func stop() -> void:
	weight = 0.0
	head = Vector3.INF
	speaking = false
	_talk = 0.0
	_look_at = null


## Un paso. [meal]: si está comiendo, con la mano a [lift] de la boca y masticando a [chew] (0-1, EatingPose).
## [company]: los de su lado y los de enfrente (otros como este). [focus] (mundo): a quien atienden todos (quien
## cuenta o toca, o el jugador que le habla), o INF. [fire]: el fuego al que mira de vez en cuando, o INF.
func advance(delta: float, rng: RandomNumberGenerator, meal: bool, lift: float, chew: float, company: Array, focus: Vector3,
		fire: Vector3) -> void:
	_time += delta
	weight = move_toward(weight, 1.0, delta * 1.6)
	_meal = move_toward(_meal, 1.0 if meal else 0.0, delta * 1.5)
	_lift = lift if meal else move_toward(_lift, 0.0, delta * 2.0)
	_chew = move_toward(_chew, chew, delta * 3.0)
	_take_turn(delta, rng, company, focus.is_finite() or lift > 0.1)
	_look_left -= delta
	if _look_left <= 0.0:
		_look_left = rng.randf_range(LOOK_TIME.x, LOOK_TIME.y)
		_choose(rng, meal, company, focus, fire)
	if focus.is_finite() and _look_at == null and not _look_plate:
		_look = focus
	if _look_at != null:
		var other: Vector3 = _look_at.get("head")
		_look = other if other.is_finite() else Vector3.INF
	var aim := _angles()
	# Al llevarse el bocado a la boca, la cara al frente.
	aim = aim.lerp(Vector2(0.0, 9.0), _lift * 0.85)
	var ease_in := 1.0 - exp(-delta * 4.5)
	_yaw = lerpf(_yaw, aim.x, ease_in)
	_pitch = lerpf(_pitch, aim.y, ease_in)
	_talk = move_toward(_talk, 1.0 if speaking else 0.0, delta * 2.2)
	var lean := (LEAN + LEAN_MEAL * _meal if at_table else 2.0) + _slouch + LEAN_TALK * _talk + LEAN_BITE * _lift
	_lean = lerpf(_lean, lean, 1.0 - exp(-delta * 3.0))


## Habla un rato si nadie de al lado habla, y luego calla otro. Con la boca llena o atendiendo a otro ([hush]), no.
func _take_turn(delta: float, rng: RandomNumberGenerator, company: Array, hush: bool) -> void:
	if speaking:
		_talk_left -= delta
		if _talk_left <= 0.0 or hush or company.is_empty():
			speaking = false
			_hush = rng.randf_range(HUSH_TIME.x, HUSH_TIME.y)
		return
	_hush -= delta
	if _hush > 0.0 or hush or company.is_empty() or _chew > 0.3:
		return
	if company.any(func(o: RefCounted) -> bool: return bool(o.get("speaking"))) or rng.randf() > delta / START_TIME:
		return
	speaking = true
	_talk_left = rng.randf_range(TALK_TIME.x, TALK_TIME.y)
	_hand = 1.0 if rng.randf() < 0.6 else -1.0
	_look_left = 0.0


## A dónde mira ahora: a quien habla, a otro, a su comida, al fuego o al frente.
func _choose(rng: RandomNumberGenerator, meal: bool, company: Array, focus: Vector3, fire: Vector3) -> void:
	_look_at = null
	_look_plate = false
	_look = Vector3.INF
	if focus.is_finite() and rng.randf() < 0.85:
		_look = focus
		return
	for other: RefCounted in company:
		if bool(other.get("speaking")) and rng.randf() < 0.7:
			_look_at = other
			return
	if meal and rng.randf() < 0.55:
		_look_plate = true
	elif not company.is_empty() and rng.randf() < (0.95 if speaking else 0.6):
		_look_at = company[rng.randi() % company.size()]
	elif fire.is_finite() and rng.randf() < 0.75:
		_look = fire
	else:
		var side := rng.randf_range(-35.0, 35.0)
		_look = _seat * (HEAD + Vector3(0.0, rng.randf_range(-0.9, 0.1), -2.0).rotated(Vector3.UP, deg_to_rad(side)))


## Los grados que gira la cabeza para mirar a donde mira: a un lado y hacia abajo, en el marco del cuerpo.
func _angles() -> Vector2:
	if _look_plate:
		return Vector2(0.0, 27.0) if at_table else Vector2(0.0, 18.0)
	if not _look.is_finite():
		return Vector2(0.0, 6.0)
	var to := _seat.affine_inverse() * _look - HEAD
	var yaw := rad_to_deg(atan2(-to.x, -to.z))
	var pitch := rad_to_deg(atan2(-to.y, Vector2(to.x, to.z).length()))
	return Vector2(clampf(yaw, -YAW, YAW), clampf(pitch, PITCH.x, PITCH.y))


## Donde baja la comida, sobre la mesa (mundo), o INF si no hay mesa.
func table_spot() -> Vector3:
	return _seat * FOOD if at_table and weight > 0.5 else Vector3.INF


func apply(p: CombatPose) -> void:
	if weight <= 0.001:
		return
	var w := smoothstep(0.0, 1.0, weight)
	var breath := sin(_time * 1.35 + _phase)
	var lean := (_lean + breath * 0.7) * w
	for i in 3:
		p.rotate_about(CombatPose.SPINE[i], Vector3.RIGHT, lean * [0.4, 0.35, 0.25][i])
	# Hablando, la cabeza marca lo que dice; masticando, casi nada.
	var nod := _talk * (sin(_time * 5.1 + _phase) * 2.6 + sin(_time * 2.3) * 2.2) + _chew * sin(_time * 10.5) * 1.1
	var yaw := (_yaw + sin(_time * 0.6 + _phase) * 1.5) * w
	var pitch := (_pitch + nod - _lean * 0.8) * w
	p.rotate_about(CombatPose.SPINE[2], Vector3.UP, yaw * SHARE.x)
	p.rotate_about(CombatPose.NECK[0], Vector3.UP, yaw * SHARE.y)
	p.rotate_about(CombatPose.NECK[1], Vector3.UP, yaw * SHARE.z)
	var side := Vector3.RIGHT.rotated(Vector3.UP, deg_to_rad(yaw))
	p.rotate_about(CombatPose.NECK[0], side, pitch * 0.4)
	p.rotate_about(CombatPose.NECK[1], side, pitch * 0.6)
	if at_table:
		_arm(p, "Left", -1.0, w)
		_arm(p, "Right", 1.0, w)


## El brazo de un lado ([s]: 1, el derecho) apoyado en la mesa; hablando, uno de los dos se levanta y acompaña.
func _arm(p: CombatPose, name: String, s: float, w: float) -> void:
	var up := p.model_dir(Vector3.UP)
	var forward := p.model_dir(Vector3.BACK)
	var right := forward.cross(up).normalized()
	var at := Vector3(WRIST.x * s, WRIST.y, WRIST.z)
	var inward := 0.55
	if _folded and _meal < 0.5:
		at = Vector3(0.05 * s, WRIST.y + (0.025 if s > 0.0 else 0.0), WRIST.z + 0.03 * s)
		inward = 1.6
	var talk := _talk if s == _hand and not (s > 0.0 and _meal > 0.5) else 0.0
	at += Vector3(s * (0.07 + 0.05 * sin(_time * 2.9 + _phase)), 0.15 + 0.05 * sin(_time * 4.3), 0.02 * sin(_time * 3.7)) * talk
	p.arm_ik(name, p.to_skel_point(_seat * at), right * s * 1.1 - up, w)
	var palm := (-up).lerp(up * 0.35 - right * s * 0.8, talk).normalized()
	p.orient_hand(name, (forward - right * s * inward * (1.0 - talk) + up * 0.5 * talk).normalized(), palm, w)
	p.pose_grip(name, 0.045, w * lerpf(0.35, 0.2, talk))
