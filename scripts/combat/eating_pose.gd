extends RefCounted

## El brazo derecho al comer o beber (SettlerLeisure), por IK sobre la animación que suene, de pie o
## sentado: lo que lleva en la mano espera delante del pecho o, a la mesa (rest_at), sobre ella, y sube a la
## boca con [lift]. Lo mueve tick: un bocado o un trago cada tanto, nunca igual de largo, y a masticar.
const BITE := Vector2(3.6, 6.2)
const SIP := Vector2(5.0, 10.0)
const CHEW_TIME := 2.6

var weight := 0.0
var lift := 0.0
## Cuánto mastica (0-1).
var chew := 0.0
## Donde baja la mano entre bocado y bocado (mundo), o INF: delante del pecho.
var rest_at := Vector3.INF

var _t := INF
var _period := 0.0
var _drinking := false


## Un paso comiendo o, con [drink], bebiendo.
func tick(delta: float, rng: RandomNumberGenerator, drink := false) -> void:
	_t += delta
	if _t >= _period or drink != _drinking:
		_t = 0.0
		_drinking = drink
		_period = rng.randf_range(SIP.x, SIP.y) if drink else rng.randf_range(BITE.x, BITE.y)
	lift = smoothstep(0.5, 1.3, _t) * (1.0 - smoothstep(2.1, 2.9, _t))
	chew = 0.0 if drink else smoothstep(1.9, 2.4, _t) * (1.0 - smoothstep(2.4 + CHEW_TIME * 0.7, 2.4 + CHEW_TIME, _t))


## Suelta la comida.
func stop() -> void:
	weight = 0.0
	lift = 0.0
	chew = 0.0
	rest_at = Vector3.INF
	_t = INF


func apply(p: CombatPose) -> void:
	if weight <= 0.001:
		return
	var up := p.model_dir(Vector3.UP)
	var forward := p.model_dir(Vector3.BACK)
	var right := forward.cross(up).normalized()
	var m := p.unit()
	var rest := p.bone_pos(CombatPose.R_ARM[0]) + (forward * 0.30 - up * 0.26 - right * 0.06) * m
	if rest_at.is_finite():
		rest = p.to_skel_point(rest_at)
	# La muñeca queda por debajo y por delante de la boca: lo que asoma del puño es lo que llega a ella.
	var mouth := p.bone_pos(CombatPose.NECK[1]) + (forward * 0.17 - up * 0.05 + right * 0.06) * m
	p.two_bone(CombatPose.R_ARM, rest.lerp(mouth, lift), right - up, weight)
	p.orient_hand("Right", (up * 0.5 - right * 0.6 + forward * lerpf(0.5, 0.0, lift)).normalized(), -forward, weight)
	p.pose_grip("Right", p.grip_radius, weight)


## Pone la escena [path] en la mano derecha de [skeleton] y devuelve de lo que cuelga, o null si no hay.
static func hold(skeleton: Skeleton3D, path: String) -> BoneAttachment3D:
	if path == "":
		return null
	var hand := BoneAttachment3D.new()
	hand.name = "MealHand"
	hand.bone_name = Villager.HAND_BONE
	skeleton.add_child(hand)
	var item := (load(path) as PackedScene).instantiate() as Node3D
	item.transform = CombatPose.RIGHT_GRIP
	hand.add_child(item)
	return hand
