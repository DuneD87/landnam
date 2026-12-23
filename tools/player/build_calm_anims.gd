extends "res://tools/player/pose_builder.gd"

## Construye las posturas en calma del jugador (librería "calm", models/player/calm_anims.tres): el
## cuerpo de pie sin peligro cerca y los brazos llevando cada cosa (CalmStance).
##   godot --headless --path . --script res://tools/player/build_calm_anims.gd
##
## El peso descansa en una pierna: esa cadera sube y el hombro de su lado baja, la otra rodilla se
## suelta y la cabeza queda alta y derecha. Todo se mueve despacio y por capas: respira cada BREATH
## segundos (el pecho primero, luego los hombros, los codos y al final las manos) y a mitad del clip
## el peso pasa a la otra pierna sin mover los pies. Todos los clips duran lo mismo (CYCLE).

const OUT := "res://models/player/calm_anims.tres"
const CYCLE := 16.0
const BREATH := 4.0
const FPS := 12

## Dónde pisa cada pie: el tobillo de lado y adelante (m), y lo que abre la punta (grados).
const FEET := {"Right": Vector3(0.165, -0.070, 34.0), "Left": Vector3(0.165, 0.110, 12.0)}
## Alto del tobillo con la planta en el suelo (m), el mismo al que lo deja FootIK (foot_height).
const ANKLE := 0.12
## Cuánto se estira como mucho la pierna que lleva el peso.
const REACH := 0.992
## Con el peso en la derecha y en la izquierda: cadera de lado (m), y [giro, inclinación, ladeo] de la
## cadera, del pecho y de la cabeza (ver turn).
const WEIGHT := [
	{"shift": -0.045, "pelvis": Vector3(-6.0, -2.0, -4.5), "chest": Vector3(-1.0, -3.0, 2.0), "head": Vector3(3.0, 4.0, -1.5)},
	{"shift": 0.040, "pelvis": Vector3(-4.0, -2.0, 4.0), "chest": Vector3(-3.0, -3.0, -2.0), "head": Vector3(-1.0, 4.0, 1.5)},
]
## Cuándo pasa el peso a la izquierda y cuándo vuelve [empieza, acaba] (s).
const TO_LEFT := Vector2(6.0, 8.2)
const TO_RIGHT := Vector2(13.8, 16.0)

## La mano suelta: los dedos caen en abanico, el índice casi recto y el meñique más recogido.
const SOFT_HAND := {"Index": Vector3(20, 30, 18), "Middle": Vector3(28, 36, 22), "Ring": Vector3(34, 40, 24),
	"Pinky": Vector3(40, 42, 24), "Thumb": Vector3(26, 14, 10)}
## Casi cerrada: se recoge así de vez en cuando.
const CLOSED_HAND := {"Index": Vector3(34, 46, 26), "Middle": Vector3(42, 52, 30), "Ring": Vector3(48, 56, 32),
	"Pinky": Vector3(54, 58, 32), "Thumb": Vector3(34, 20, 16)}

## Los brazos que pone cada clip; el del cuerpo ("stand"), los dos.
const CARRIES := {
	"onehand": ["Right"], "spear": ["Right"], "shoulder": ["Right"], "torch": ["Right"],
	"shield": ["Left"], "bow": ["Left"],
}

var leg := 0.0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await open_model()
	leg = _rest_pos("LeftUpLeg").distance_to(_rest_pos("LeftLeg")) + _rest_pos("LeftLeg").distance_to(_rest_pos("LeftFoot"))
	var library := AnimationLibrary.new()
	library.add_animation("stand", _bake(""))
	for carry in CARRIES:
		library.add_animation(carry, _bake(carry))
	var err := ResourceSaver.save(library, OUT)
	print("saved %s (%d): %s" % [OUT, err, ", ".join(library.get_animation_list())])
	quit()


# ---------------------------------------------------------------------------------------------
# Cuerpo


## -1 (vacío) a 1 (lleno): se llena más deprisa de lo que se vacía. [lag]: con cuánto retraso (s).
static func breath(t: float, lag: float = 0.0) -> float:
	var x := TAU * (t - lag) / BREATH
	return sin(x + 0.35 * sin(x))


## 0 con el peso en la pierna derecha, 1 en la izquierda.
static func weight(t: float, lag: float = 0.0) -> float:
	var x := fposmod(t - lag, CYCLE)
	# Con retraso, lo que le faltaba para volver acaba al empezar el clip.
	var back := smoothstep(TO_RIGHT.x, TO_RIGHT.y, x)
	return smoothstep(TO_LEFT.x, TO_LEFT.y, x) * (1.0 - back)


static func _mix(part: String, w: float) -> Vector3:
	return (WEIGHT[0][part] as Vector3).lerp(WEIGHT[1][part], w)


func _pose_body(t: float) -> void:
	for i in skel.get_bone_count():
		skel.reset_bone_pose(i)
	# La cadera abre el cambio de peso, el pecho la sigue y la cabeza llega la última.
	var w := weight(t)
	var pelvis := _mix("pelvis", w)
	var chest := _mix("chest", weight(t, 0.25)) + Vector3(0.0, -1.7 * breath(t), 0.0)
	var head := _mix("head", weight(t, 0.5)) + Vector3(0.0, 0.8 * breath(t, 0.5), 0.0)
	head.x += 3.0 * sin(TAU * t / CYCLE)
	face("Hips", turn(pelvis.x, pelvis.y, pelvis.z))
	var hips := Vector3(lerpf(WEIGHT[0].shift, WEIGHT[1].shift, w), 1.0, 0.012)
	skel.set_bone_pose_position(_idx("Hips"), to_skel(hips))
	# Tan alta como deje la pierna del peso, casi estirada.
	var height := INF
	for side in FEET:
		var hip := pos(side + "UpLeg")
		var foot := _ankle(side)
		var flat := Vector2(hip.x - foot.x, hip.z - foot.z).length()
		var top := foot.y + sqrt(pow(leg * REACH, 2.0) - flat * flat) - (hip.y - hips.y)
		height = top if height == INF else -0.012 * log(exp(-height / 0.012) + exp(-top / 0.012))
	hips.y = height + 0.0015 * breath(t)
	skel.set_bone_pose_position(_idx("Hips"), to_skel(hips))
	for part in [["Spine", 0.2], ["Spine1", 0.6], ["Spine2", 1.0]]:
		var v := pelvis.lerp(chest, part[1])
		face(part[0], turn(v.x, v.y, v.z))
	var neck := chest.lerp(head, 0.45) + Vector3(0.0, 5.0, 0.0)
	face("Neck", turn(neck.x, neck.y, neck.z))
	face("Head", turn(head.x, head.y, head.z))
	for side in FEET:
		var out := outward(side)
		var toe := deg_to_rad(float(FEET[side].z)) * out.x
		pose.two_bone(CombatPose.L_LEG if side == "Left" else CombatPose.R_LEG, to_skel(_ankle(side)),
			dir(Vector3.BACK.rotated(Vector3.UP, toe * 0.8)), 1.0)
		face(side + "Foot", Basis(Vector3.UP, toe))
		face(side + "ToeBase", Basis(Vector3.UP, toe))
		# Los hombros suben al llenar el pecho, abiertos hacia atrás.
		var s := out.x
		pose.rotate_about(HumanRig.PREFIX + side + "Shoulder", Vector3.BACK, s * (0.5 + 1.2 * breath(t, 0.25)))
		pose.rotate_about(HumanRig.PREFIX + side + "Shoulder", Vector3.UP, s * 3.0)


func _ankle(side: String) -> Vector3:
	var foot: Vector3 = FEET[side]
	return Vector3(outward(side).x * foot.x, ANKLE, foot.y)


# ---------------------------------------------------------------------------------------------
# Brazos


## El brazo colgando por ángulos (_arm_angles), con el codo hacia atrás: hacia dentro, la hombrera se
## retuerce y la coraza se abre en la axila. Devuelve hacia dónde queda el antebrazo.
func _hang(side: String, upper: float, elbow: float, abduct: float, inward: float) -> Vector3:
	_arm_angles(side, upper, elbow, abduct, inward)
	pose.arm_ik(side, to_skel(pos(side + "Hand")), dir(Vector3.FORWARD + outward(side) * 0.4), 1.0)
	return (pos(side + "Hand") - pos(side + "ForeArm")).normalized()


## El brazo suelto, a plomo desde el hombro, con el codo algo doblado y la mano blanda junto al muslo,
## separada lo justo para librar la armadura.
func _loose_arm(side: String, t: float) -> void:
	var out := outward(side)
	var late := breath(t, 0.45)
	var f := _hang(side, (1.0 if side == "Right" else -2.0) + 1.0 * late, (20.0 if side == "Right" else 25.0) - 2.0 * late, 18.0 + 0.8 * late, -3.0)
	pose.orient_hand(side, dir(f + Vector3.DOWN * 0.45 - out * 0.12), dir(-out + Vector3.FORWARD * 0.45), 1.0)
	# Una mano y luego la otra se recogen un momento.
	var fold := pow(maxf(cos(TAU * (t - (4.0 if side == "Right" else 11.0)) / CYCLE), 0.0), 12.0)
	pose.pose_fingers(side, CombatPose.blend_fingers(SOFT_HAND, CLOSED_HAND, fold), 1.0)


func _pose_carry(carry: String, t: float) -> void:
	var late := breath(t, 0.45)
	match carry:
		"onehand":
			# Bajada al costado, con la punta adelante, abajo y hacia fuera.
			var f := _hang("Right", 0.0 + 1.0 * late, 22.0 - 1.5 * late, 17.0 + 0.8 * late, -5.0)
			_hold("Right", pos("RightHand") + f * 0.07, aim("Right", -34.0 + 1.5 * breath(t, 0.7), 24.0),
				-outward("Right"), Vector3.FORWARD + outward("Right") * 0.4)
		"spear":
			# De pie a su lado, con el regatón en el suelo.
			_hold("Right", Vector3(-0.44, 1.08, 0.20), Vector3(-0.02, 1.0, -0.02),
				-outward("Right") + Vector3.BACK * 0.25, Vector3.FORWARD + outward("Right") * 0.4)
		"shoulder":
			# Con una mano, la hoja cruzada tras el cuello y descansando en los hombros.
			var shoulder := pos("RightArm")
			var fist := shoulder + Vector3(-0.29, 0.05 + 0.004 * late, 0.10)
			_hold("Right", fist, Vector3(0.78, 0.26, -0.56), Vector3.BACK + outward("Right") * 0.3,
				Vector3.DOWN + outward("Right") * 1.7)
		"torch":
			var shoulder := pos("RightArm")
			_hold_torch(shoulder + Vector3(-0.13, -0.13 + 0.006 * late, 0.36), aim("Right", 76.0, 30.0))
		"shield":
			var f := _arm_angles("Left", -4.0 + 1.0 * late, 48.0 - 1.5 * late, 20.0 + 0.8 * late, 2.0)
			pose.orient_hand("Left", dir(f), dir(-outward("Left")), 1.0)
			pose.pose_grip("Left", CombatPose.CLOSED_RADIUS, 1.0, true)
		"bow":
			var f := _hang("Left", 0.0 + 1.0 * late, 22.0 - 1.5 * late, 17.0 + 0.8 * late, -5.0)
			pose.orient_hand("Left", dir(f), dir(-outward("Left")), 1.0)
			pose.pose_grip("Left", CombatPose.GRIP_RADIUS, 1.0)


# ---------------------------------------------------------------------------------------------
# Horneado


func _bake(carry: String) -> Animation:
	var anim := Animation.new()
	anim.length = CYCLE
	anim.loop_mode = Animation.LOOP_LINEAR
	var bones: Array[int] = []
	for i in skel.get_bone_count():
		var bone_name := skel.get_bone_name(i)
		if bone_name.ends_with("End") or bone_name.ends_with("4"):
			continue
		var wanted := carry == ""
		for side in CARRIES.get(carry, []):
			wanted = wanted or _under(i, HumanRig.PREFIX + String(side) + "Shoulder")
		if wanted:
			bones.append(i)
	var turns := {}
	for i in bones:
		turns[i] = []
	var heights: Array[Vector3] = []
	var keys := int(CYCLE * FPS)
	for k in keys:
		var t := float(k) / FPS
		_pose_body(t)
		if carry == "":
			_loose_arm("Right", t)
			_loose_arm("Left", t)
		else:
			_pose_carry(carry, t)
		for i in bones:
			var q := skel.get_bone_pose_rotation(i)
			if k > 0 and (turns[i][k - 1] as Quaternion).dot(q) < 0.0:
				q = -q
			turns[i].append(q)
		heights.append(skel.get_bone_pose_position(_idx("Hips")))
	for i in bones:
		var track := anim.add_track(Animation.TYPE_ROTATION_3D)
		anim.track_set_path(track, NodePath("Armature/Skeleton3D:" + skel.get_bone_name(i)))
		var still := (turns[i] as Array).all(func(q: Quaternion) -> bool: return q.angle_to(turns[i][0]) < 0.001)
		for k in (1 if still else keys + 1):
			anim.rotation_track_insert_key(track, float(k) / FPS, turns[i][k % keys])
	if carry == "":
		var hips := anim.add_track(Animation.TYPE_POSITION_3D)
		anim.track_set_path(hips, NodePath("Armature/Skeleton3D:" + HumanRig.HIPS))
		for k in keys + 1:
			anim.position_track_insert_key(hips, float(k) / FPS, heights[k % keys])
	return anim
