extends RefCounted

## El brazo derecho al comer o beber (SettlerLeisure), por IK sobre la animación que suene, de pie o
## sentado: lo que lleva en la mano espera delante del pecho y sube a la boca con [lift].
var weight := 0.0
var lift := 0.0


func apply(p: CombatPose) -> void:
	if weight <= 0.001:
		return
	var up := p.model_dir(Vector3.UP)
	var forward := p.model_dir(Vector3.BACK)
	var right := forward.cross(up).normalized()
	var m := p.unit()
	var rest := p.bone_pos(CombatPose.R_ARM[0]) + (forward * 0.30 - up * 0.26 - right * 0.06) * m
	# La muñeca queda por debajo y por delante de la boca: lo que asoma del puño es lo que llega a ella.
	var mouth := p.bone_pos(CombatPose.NECK[1]) + (forward * 0.17 - up * 0.05 + right * 0.06) * m
	p.two_bone(CombatPose.R_ARM, rest.lerp(mouth, lift), right - up, weight)
	p.orient_hand("Right", (up * 0.5 - right * 0.6 + forward * lerpf(0.5, 0.0, lift)).normalized(), -forward, weight)
	p.pose_grip("Right", p.grip_radius, weight)


## Pone [data] en la mano derecha de [skeleton] y devuelve de lo que cuelga, o null si no tiene escena.
static func hold(skeleton: Skeleton3D, data: ItemData) -> BoneAttachment3D:
	if data == null or data.scene_path == "":
		return null
	var hand := BoneAttachment3D.new()
	hand.name = "MealHand"
	hand.bone_name = Villager.HAND_BONE
	skeleton.add_child(hand)
	var item := (load(data.scene_path) as PackedScene).instantiate() as Node3D
	item.transform = CombatPose.RIGHT_GRIP
	hand.add_child(item)
	return hand
