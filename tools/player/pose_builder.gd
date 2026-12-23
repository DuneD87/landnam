extends SceneTree

## Base de los generadores de animaciones del jugador (build_run_anims, build_calm_anims): el modelo
## abierto, los marcos en que se piensan las posturas, el tronco por ángulos y los brazos por IK
## con las utilidades de CombatPose.
##
## Marco del modelo: +Z adelante, +Y arriba, +X a la izquierda del personaje. Ángulos en grados.

const MODEL := "res://scenes/character/character_model.tscn"
## Hacia dónde va el mango de la antorcha en el hueso del que cuelga (el +Y de scenes/items/torches/torch.tscn).
const TORCH_AXIS := CombatPose.TORCH_AXIS

var model: Node3D
var skel: Skeleton3D
var pose: CombatPose
var animator: AnimationPlayer
var _rest := {}
var _torch_fingers := {}


## Abre el modelo en su pose de reposo.
func open_model() -> void:
	model = load(MODEL).instantiate()
	root.add_child(model)
	skel = model.get_node("Armature/Skeleton3D")
	animator = model.get_node("AnimationPlayer")
	pose = CombatPose.new()
	pose.frame_node = model
	pose.active = false
	skel.add_child(pose)
	await process_frame
	for i in skel.get_bone_count():
		_rest[i] = to_model(skel.get_bone_global_rest(i))
	_read_torch_fingers()


## 1 cuando la fase [phi] pasa por [top], -1 medio ciclo después.
static func wave(phi: float, top: float) -> float:
	return cos(TAU * (phi - top))


## Lo mismo dos veces por ciclo: una por paso.
static func wave2(phi: float, top: float) -> float:
	return cos(2.0 * TAU * (phi - top))


# ---------------------------------------------------------------------------------------------
# Marcos


func to_model(xform: Transform3D) -> Transform3D:
	var world := model.global_transform.affine_inverse() * skel.global_transform * xform
	return Transform3D(world.basis.orthonormalized(), world.origin)


func _idx(bone: String) -> int:
	return skel.find_bone(HumanRig.PREFIX + bone)


func _rest_pos(bone: String) -> Vector3:
	return (_rest[_idx(bone)] as Transform3D).origin


func pos(bone: String) -> Vector3:
	return to_model(skel.get_bone_global_pose(_idx(bone))).origin


## Punto del modelo al espacio del esqueleto (para las utilidades de CombatPose).
func to_skel(point: Vector3) -> Vector3:
	return skel.global_transform.affine_inverse() * (model.global_transform * point)


func dir(v: Vector3) -> Vector3:
	return pose.model_dir(v)


## Orienta [bone] como en reposo y girado [turn] en el marco del modelo.
func face(bone: String, turn: Basis) -> void:
	var i := _idx(bone)
	var to_skel_rot := (model.global_basis.inverse() * skel.global_basis).orthonormalized().inverse()
	var want := to_skel_rot * turn * (_rest[i] as Transform3D).basis
	var parent := skel.get_bone_parent(i)
	if parent >= 0:
		want = skel.get_bone_global_pose(parent).basis.orthonormalized().inverse() * want
	skel.set_bone_pose_rotation(i, want.orthonormalized().get_rotation_quaternion())


## Giro del tronco: [yaw] hacia la izquierda, [lean] hacia delante y [roll] (lado izquierdo arriba).
static func turn(yaw: float, lean: float, roll: float) -> Basis:
	return Basis(Vector3.UP, deg_to_rad(yaw)) * Basis(Vector3.RIGHT, deg_to_rad(lean)) \
		* Basis(Vector3.BACK, deg_to_rad(roll))


# ---------------------------------------------------------------------------------------------
# Brazos


static func outward(side: String) -> Vector3:
	return Vector3.LEFT if side == "Right" else Vector3.RIGHT


## Brazo por ángulos: [upper] del brazo desde colgando (+ adelante), [elbow] lo que dobla el codo,
## [abduct] lo que se separa del cuerpo e [inward] lo que el antebrazo cruza hacia dentro. Devuelve
## hacia dónde queda el antebrazo.
func _arm_angles(side: String, upper: float, elbow: float, abduct: float, inward: float) -> Vector3:
	var out := outward(side)
	var shoulder := pos(side + "Arm")
	var l1 := _rest_pos(side + "Arm").distance_to(_rest_pos(side + "ForeArm"))
	var l2 := _rest_pos(side + "ForeArm").distance_to(_rest_pos(side + "Hand"))
	var a := deg_to_rad(upper)
	var e := deg_to_rad(upper + elbow)
	var u := out * sin(deg_to_rad(abduct)) + (Vector3.BACK * sin(a) + Vector3.DOWN * cos(a)) * cos(deg_to_rad(abduct))
	var f := (Vector3.BACK * sin(e) + Vector3.DOWN * cos(e)) * cos(deg_to_rad(inward)) - out * sin(deg_to_rad(inward))
	var at := shoulder + u * l1
	var wrist := at + f * l2
	pose.arm_ik(side, to_skel(wrist), dir(at - (shoulder + wrist) * 0.5), 1.0)
	return f


## Lleva el puño [side] a [fist] (modelo) con el mango hacia [handle] (la punta, por el pulgar) y la
## palma hacia [palm]. [elbow]: hacia dónde sale el codo.
func _hold(side: String, fist: Vector3, handle: Vector3, palm: Vector3, elbow: Vector3) -> void:
	var blade := handle.normalized()
	var n := (palm - blade * palm.dot(blade)).normalized()
	# La derecha lleva la hoja inclinada FIST_TILT y el juego le cede la muñeca al cerrar el puño
	# (CombatPose._apply_grip); la izquierda, como queda el mango en el puño.
	var right := side == "Right"
	var thumb := blade.rotated(n, deg_to_rad(CombatPose.FIST_TILT if right else CombatPose.GRIP_TILT))
	var knuckles := n.cross(thumb) * (1.0 if right else -1.0)
	var handle_at := CombatPose.fist_handle()
	var cede := deg_to_rad(-(CombatPose.FIST_TILT + CombatPose.GRIP_TILT)) if right else 0.0
	var offset := knuckles.rotated(n, cede) * handle_at.x + n * handle_at.y
	for pass_index in 3:
		pose.arm_ik(side, to_skel(fist - offset), dir(elbow), 1.0)
		pose.orient_hand(side, dir(knuckles), dir(n), 1.0, 0.7, 62.0)
		# La muñeca puede haberse quedado en su tope: el puño se vuelve a llevar a su sitio.
		var hand := pose.hand_frame(side)
		var now := (hand.x.rotated(hand.y, cede) * handle_at.x + hand.y * handle_at.y) * pose.unit()
		offset = model.global_basis.inverse() * (skel.global_basis * now)
	pose.pose_grip(side, CombatPose.GRIP_RADIUS, 1.0)


## Dirección a [pitch] grados sobre la horizontal y [yaw] hacia fuera, desde delante.
static func aim(side: String, pitch: float, yaw: float) -> Vector3:
	var flat := Vector3.BACK * cos(deg_to_rad(yaw)) + outward(side) * sin(deg_to_rad(yaw))
	return flat * cos(deg_to_rad(pitch)) + Vector3.UP * sin(deg_to_rad(pitch))


## La antorcha cuelga del hueso del dedo corazón: conserva los dedos de su clip de siempre y gira la
## mano hasta que el mango apunta a [handle].
func _hold_torch(fist: Vector3, handle: Vector3) -> void:
	var out := outward("Right")
	for pass_index in 4:
		for i in _torch_fingers:
			skel.set_bone_pose_rotation(i, _torch_fingers[i])
		if pass_index == 0:
			pose.arm_ik("Right", to_skel(fist), dir(Vector3.DOWN + out * 0.45), 1.0)
			pose.orient_hand("Right", dir(handle.cross(-out).cross(handle) * -1.0 + Vector3.BACK), dir(-out), 1.0, 0.7, 62.0)
		var grip := to_model(skel.get_bone_global_pose(_idx("RightHandMiddle2")))
		var axis := (grip.basis * TORCH_AXIS).normalized()
		var q := CombatPose.arc(axis, handle)
		var hand := pose.hand_frame("Right")
		var turn_basis := Basis(q)
		var to_m := model.global_basis.inverse() * skel.global_basis.orthonormalized()
		pose.orient_hand("Right", dir(turn_basis * (to_m * hand.x)), dir(turn_basis * (to_m * hand.y)), 1.0, 0.7, 62.0)
		grip = to_model(skel.get_bone_global_pose(_idx("RightHandMiddle2")))
		var miss := fist - grip.origin
		pose.arm_ik("Right", to_skel(pos("RightHand") + miss), dir(Vector3.DOWN + out * 0.45), 1.0)


func _read_torch_fingers() -> void:
	var clip := animator.get_animation(&"running-torch")
	for track in clip.get_track_count():
		if clip.track_get_type(track) != Animation.TYPE_ROTATION_3D:
			continue
		var bone := clip.track_get_path(track).get_concatenated_subnames()
		if bone.begins_with(HumanRig.RIGHT_HAND) and bone != HumanRig.RIGHT_HAND:
			_torch_fingers[skel.find_bone(bone)] = clip.rotation_track_interpolate(track, 0.0)


func _under(bone: int, ancestor: String) -> bool:
	while bone >= 0:
		if skel.get_bone_name(bone) == ancestor:
			return true
		bone = skel.get_bone_parent(bone)
	return false
