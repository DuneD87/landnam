extends "res://tools/player/pose_builder.gd"

## Construye la familia de carrera del jugador (librería "run", models/player/run_anims.tres): el
## cuerpo corriendo y esprintando, y los brazos llevando cada cosa en la mano.
##   godot --headless --path . --script res://tools/player/build_run_anims.gd
##
## No sale de una captura: cada articulación sigue curvas del ciclo de carrera (ángulos de cadera,
## rodilla y tobillo de la biomecánica de correr a 4 y a 6 m/s) y las piernas se resuelven por IK
## sobre el rig del jugador, así que el pie apoyado retrocede justo a la velocidad del cuerpo y no
## patina, y las dos piernas hacen lo mismo con medio ciclo de diferencia.
##
## Todos los clips duran lo mismo (CYCLE) y empiezan igual: el pie izquierdo toca el suelo en la
## fase 0 y el derecho en la 0,5. Así correr, esprintar y los brazos comparten un reloj (Locomotion,
## run_scale) y se mezclan sin perder el paso. El ritmo de cada uno lo pone Locomotion.
##
## Marco del modelo: +Z adelante, +Y arriba, +X a la izquierda del personaje. Ángulos en grados.
## La fase va de 0 a 1; un vaivén de un paso doble es wave(fase, cuándo_está_arriba), y uno por paso
## (el bote), wave2.

const OUT := "res://models/player/run_anims.tres"
const KEYS := 36
## Duración de los clips (s): la del ciclo corriendo a RUN.speed.
const CYCLE := 0.72

## Punta del pie en el suelo respecto al tobillo (la bola, ToeBase), y del talón a la bola (m).
const HEEL_TO_BALL := 0.21

## Cada forma de correr. stance: parte del ciclo que apoya cada pie; ahead: cuánto por delante de la
## cadera cae la bola del pie (m). swing: [fase, cadera, rodilla, tobillo] con el pie en el aire
## (muslo respecto a la vertical, + adelante; rodilla y tobillo, + doblar). roll: inclinación del pie
## apoyado [parte del apoyo, grados, + punta arriba].
const GAITS := {
	"run": {
		"speed": 4.0, "cycle": 0.72, "stance": 0.32, "ahead": 0.45, "track": 0.055,
		"height": 0.945, "bounce": 0.036, "low": 0.17, "shift": 0.016,
		"pelvis_lean": 11.0, "chest_lean": 20.0, "pelvis_yaw": 8.0, "chest_yaw": 16.0,
		"pelvis_roll": 4.0, "chest_roll": 2.5, "crunch": 2.8, "head_pitch": 5.0,
		"roll": [[0.0, 7.0], [0.14, 0.0], [0.42, 0.0], [0.62, -13.0], [0.82, -36.0], [1.0, -63.0]],
		"swing": [[0.42, -12.0, 60.0, -20.0], [0.54, 9.0, 96.0, -10.0], [0.66, 34.0, 99.0, 0.0],
			[0.78, 49.0, 76.0, 5.0], [0.88, 48.0, 43.0, 5.0], [0.95, 41.0, 25.0, 4.0]],
		"arm_mid": -20.0, "arm_amp": 37.0, "elbow": 108.0, "elbow_amp": 10.0, "elbow_open": 3.0,
	},
	"sprint": {
		"speed": 6.0, "cycle": 0.62, "stance": 0.245, "ahead": 0.40, "track": 0.045,
		"height": 0.935, "bounce": 0.030, "low": 0.14, "shift": 0.012,
		"pelvis_lean": 18.0, "chest_lean": 32.0, "pelvis_yaw": 11.0, "chest_yaw": 21.0,
		"pelvis_roll": 4.5, "chest_roll": 3.0, "crunch": 1.8, "head_pitch": 7.0,
		"roll": [[0.0, 2.0], [0.12, -2.0], [0.4, -6.0], [0.62, -20.0], [0.82, -43.0], [1.0, -68.0]],
		"swing": [[0.33, -15.0, 58.0, -20.0], [0.45, 9.0, 108.0, -10.0], [0.58, 43.0, 119.0, 0.0],
			[0.70, 65.0, 95.0, 6.0], [0.80, 66.0, 60.0, 6.0], [0.90, 53.0, 31.0, 5.0]],
		"arm_mid": -17.0, "arm_amp": 53.0, "elbow": 105.0, "elbow_amp": 12.0, "elbow_open": 6.0,
	},
}

## Lo que lleva en las manos, por clip: el brazo o los brazos que pone.
const CARRIES := {
	"onehand": ["Right"], "spear": ["Right"], "torch": ["Right"], "shield": ["Left"], "bow": ["Left"],
	"twohand": ["Right", "Left"],
}
## La mano libre va en un puño suelto, como quien lleva algo de este radio (m).
const LOOSE_RADIUS := 0.013

## Lo largo del muslo y de la pierna (m), y la bola del pie respecto al tobillo con el pie plano.
var thigh := 0.0
var shank := 0.0
var ball := {}
var _legs := {}


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await open_model()
	thigh = _rest_pos("LeftUpLeg").distance_to(_rest_pos("LeftLeg"))
	shank = _rest_pos("LeftLeg").distance_to(_rest_pos("LeftFoot"))
	for side in ["Left", "Right"]:
		ball[side] = _rest_pos(side + "ToeBase") - _rest_pos(side + "Foot")
	var library := AnimationLibrary.new()
	for gait in GAITS:
		_solve_legs(gait)
		library.add_animation(gait, _bake(gait, ""))
		for carry in CARRIES:
			library.add_animation("%s_%s" % [carry, gait], _bake(gait, carry))
	var err := ResourceSaver.save(library, OUT)
	print("saved %s (%d): %s" % [OUT, err, ", ".join(library.get_animation_list())])
	quit()


# ---------------------------------------------------------------------------------------------
# Curvas


## Curva suave por [keys] ([x, valor...]), con las pendientes de los extremos dadas.
static func hermite(keys: Array, column: int, x: float, slope_a: float, slope_b: float) -> float:
	var last := keys.size() - 1
	if x <= keys[0][0]:
		return keys[0][column]
	if x >= keys[last][0]:
		return keys[last][column]
	var i := 0
	while x > keys[i + 1][0]:
		i += 1
	var slope := func(k: int) -> float:
		if k == 0:
			return slope_a
		if k == last:
			return slope_b
		return (keys[k + 1][column] - keys[k - 1][column]) / (keys[k + 1][0] - keys[k - 1][0])
	var h: float = keys[i + 1][0] - keys[i][0]
	var t: float = (x - keys[i][0]) / h
	var t2 := t * t
	var t3 := t2 * t
	return (2.0 * t3 - 3.0 * t2 + 1.0) * keys[i][column] + (t3 - 2.0 * t2 + t) * h * float(slope.call(i)) \
		+ (-2.0 * t3 + 3.0 * t2) * keys[i + 1][column] + (t3 - t2) * h * float(slope.call(i + 1))


# ---------------------------------------------------------------------------------------------
# Cuerpo


## Pone el tronco, la cadera y la cabeza en la fase [phi].
func _pose_trunk(g: Dictionary, phi: float) -> void:
	for i in skel.get_bone_count():
		skel.reset_bone_pose(i)
	# La cadera acompaña a la pierna que va delante; los hombros, al contrario y un pelo después.
	var pelvis := Vector3(-g.pelvis_yaw * wave(phi, 0.97), g.pelvis_lean + 1.5 * wave2(phi, 0.36),
		g.pelvis_roll * wave(phi, 0.13))
	var chest := Vector3(g.chest_yaw * wave(phi, 0.99), g.chest_lean + g.crunch * wave2(phi, g.low + 0.03),
		-g.chest_roll * wave(phi, 0.15))
	var hips := Vector3(g.shift * wave(phi, g.low), g.height - g.bounce * wave2(phi, g.low),
		-0.015 + 0.008 * wave2(phi, 0.42))
	skel.set_bone_pose_position(_idx("Hips"), to_skel(hips))
	face("Hips", turn(pelvis.x, pelvis.y, pelvis.z))
	for part in [["Spine", 0.3], ["Spine1", 0.65], ["Spine2", 1.0]]:
		var v := pelvis.lerp(chest, part[1])
		face(part[0], turn(v.x, v.y, v.z))
	# La cabeza se queda mirando al frente y absorbe casi todo el bote.
	var head := Vector3(chest.x * 0.12, g.head_pitch - 1.2 * wave2(phi, g.low + 0.08), chest.z * 0.2)
	var neck := chest.lerp(head, 0.5)
	face("Neck", turn(neck.x, neck.y, neck.z))
	face("Head", turn(head.x, head.y, head.z))


## La bola del pie apoyado (z, y respecto al suelo) y la inclinación del pie, en la parte [s] del
## apoyo. Retrocede a la velocidad del cuerpo.
func _stance(g: Dictionary, s: float) -> Vector3:
	var pitch := hermite(g.roll, 1, s, 0.0, -160.0)
	var z: float = g.ahead - float(g.speed) * float(g.cycle) * float(g.stance) * s
	return Vector3(z, HEEL_TO_BALL * sin(deg_to_rad(maxf(pitch, 0.0))), pitch)


## El tobillo (z, y) con la bola del pie en [foot] (ver _stance).
func _ankle(side: String, foot: Vector3) -> Vector2:
	var back: Vector3 = Basis(Vector3.RIGHT, deg_to_rad(-foot.z)) * -(ball[side] as Vector3)
	return Vector2(foot.x + back.z, foot.y + back.y)


## Ángulos [cadera, rodilla, tobillo] de cada pierna en todo el ciclo: apoyada, los que ponen el pie
## donde toca; en el aire, los de swing, enganchados a los del apoyo con su misma velocidad.
func _solve_legs(gait: String) -> void:
	var g: Dictionary = GAITS[gait]
	for side in ["Left", "Right"]:
		var joint := func(s: float) -> Vector3:
			var phi: float = s * float(g.stance) + (0.0 if side == "Left" else 0.5)
			_pose_trunk(g, phi)
			var hip := pos(side + "UpLeg")
			var foot := _stance(g, s)
			var to := _ankle(side, foot) - Vector2(hip.z, hip.y)
			var d := clampf(to.length(), 0.3, (thigh + shank) * 0.995)
			if to.length() > d + 0.001:
				push_warning("%s: la pierna %s no llega al suelo en %.2f del apoyo (%.3f m)" % [gait, side, s, to.length()])
			var knee := 180.0 - rad_to_deg(acos(clampf((thigh * thigh + shank * shank - d * d) / (2.0 * thigh * shank), -1.0, 1.0)))
			var at_hip := rad_to_deg(acos(clampf((thigh * thigh + d * d - shank * shank) / (2.0 * thigh * d), -1.0, 1.0)))
			var flex := rad_to_deg(atan2(to.x, -to.y)) + at_hip
			return Vector3(flex, knee, foot.z - (flex - knee))
		var end: float = g.stance
		var step := 0.02
		var off: Vector3 = joint.call(1.0)
		var off_slope: Vector3 = (off - (joint.call(1.0 - step) as Vector3)) / (step * end)
		var on: Vector3 = joint.call(0.0)
		var on_slope: Vector3 = ((joint.call(step) as Vector3) - on) / (step * end)
		# El pie apoyado frena de golpe: en el aire se engancha con parte de esa velocidad.
		on_slope *= 0.5
		var keys: Array = [[end, off.x, off.y, off.z]] + (g.swing as Array) + [[1.0, on.x, on.y, on.z]]
		_legs[side] = func(phase: float) -> Vector3:
			if phase <= end:
				return joint.call(phase / end)
			return Vector3(hermite(keys, 1, phase, off_slope.x, on_slope.x), hermite(keys, 2, phase, off_slope.y, on_slope.y),
				hermite(keys, 3, phase, off_slope.z, on_slope.z))


## El cuerpo entero sin los brazos.
func _pose_body(g: Dictionary, phi: float) -> void:
	# Los ángulos primero: para medirlos se mueve el tronco (_solve_legs).
	var phases := {}
	var angles := {}
	for side in ["Left", "Right"]:
		phases[side] = fposmod(phi - (0.0 if side == "Left" else 0.5), 1.0)
		angles[side] = (_legs[side] as Callable).call(phases[side])
	_pose_trunk(g, phi)
	for side in ["Left", "Right"]:
		var phase: float = phases[side]
		var a: Vector3 = angles[side]
		var hip := pos(side + "UpLeg")
		var out := 1.0 if side == "Left" else -1.0
		var flex := deg_to_rad(a.x)
		var lower := deg_to_rad(a.x - a.y)
		var ankle := Vector3(0.0, hip.y - thigh * cos(flex) - shank * cos(lower), hip.z + thigh * sin(flex) + shank * sin(lower))
		# Los pies caen casi en línea; en el aire la rodilla recogida pasa algo más abierta.
		var swing := smoothstep(float(g.stance), 0.62, phase) * (1.0 - smoothstep(0.7, 1.0, phase))
		ankle.x = out * (float(g.track) + 0.025 * swing)
		pose.two_bone(CombatPose.L_LEG if side == "Left" else CombatPose.R_LEG, to_skel(ankle),
			dir(Vector3(out * 0.10, 0.0, 1.0)), 1.0)
		var pitch := a.x - a.y + a.z
		var toe_out := out * lerpf(6.0, 3.0, swing)
		face(side + "Foot", Basis(Vector3.UP, deg_to_rad(toe_out)) * Basis(Vector3.RIGHT, deg_to_rad(-pitch)))
		# Los dedos se quedan planos en el suelo mientras el talón se levanta, y luego se sueltan.
		var bend := clampf(-pitch, 0.0, 60.0) if phase <= float(g.stance) \
			else lerpf(60.0, 6.0, smoothstep(float(g.stance), float(g.stance) + 0.12, phase))
		face(side + "ToeBase", Basis(Vector3.UP, deg_to_rad(toe_out)) * Basis(Vector3.RIGHT, deg_to_rad(-pitch - bend)))


# ---------------------------------------------------------------------------------------------
# Brazos


## Cuánto va hacia delante (1) o hacia atrás (-1) el brazo [side]: al contrario que su pierna.
static func arm_swing(side: String, phi: float, lag: float = 0.0) -> float:
	return wave(phi - lag, 0.98 if side == "Right" else 0.48)


## Clavícula: el hombro acompaña al brazo y se encoge un poco al caer sobre el pie.
func _pose_clavicle(g: Dictionary, side: String, phi: float, swing: float, lift: float = 0.0) -> void:
	var bone := HumanRig.PREFIX + side + "Shoulder"
	var s := 1.0 if side == "Left" else -1.0
	pose.rotate_about(bone, Vector3.UP, -s * 5.0 * swing)
	pose.rotate_about(bone, Vector3.BACK, s * (lift + 2.0 * wave2(phi, float(g.low) + 0.05)))


## Brazo libre: bracea desde el hombro, el codo se cierra delante y se abre al pasar por la cadera.
func _free_arm(g: Dictionary, side: String, phi: float, share: float = 1.0) -> void:
	var c := arm_swing(side, phi)
	_pose_clavicle(g, side, phi, c * share)
	var front := (c + 1.0) * 0.5
	var elbow: float = g.elbow + g.elbow_amp * arm_swing(side, phi, 0.05) - g.elbow_open * (1.0 - c * c)
	var f := _arm_angles(side, g.arm_mid + g.arm_amp * share * c, elbow, lerpf(17.0, 10.0, front), lerpf(2.0, 24.0, front))
	var out := outward(side)
	# La muñeca suelta va un poco detrás del antebrazo.
	var knuckles := (f + Vector3.UP * (0.10 * arm_swing(side, phi, 0.14) + 0.10)).normalized()
	pose.orient_hand(side, dir(knuckles), dir(-out), 1.0)
	pose.pose_grip(side, LOOSE_RADIUS, 1.0, true)


func _pose_carry(g: Dictionary, gait: String, carry: String, phi: float) -> void:
	var sprint := gait == "sprint"
	# El bote que le llega a lo que pesa: con retraso respecto a la cadera.
	var bob := wave2(phi, float(g.low) + 0.10)
	match carry:
		"onehand":
			# Bracea con el arma: el codo doblado, el puño por fuera de las costillas y la hoja
			# adelante y arriba, abierta para no cruzar la cara. La punta sube y baja con el
			# antebrazo, un poco tarde y menos que él: la muñeca acompaña sin llegar a su tope.
			var c := arm_swing("Right", phi, 0.02)
			_pose_clavicle(g, "Right", phi, c * 0.8)
			var front := (c + 1.0) * 0.5
			var f := _arm_angles("Right", lerpf(-50.0, 22.0, front) if sprint else lerpf(-40.0, 12.0, front),
				(98.0 if sprint else 102.0) + 8.0 * arm_swing("Right", phi, 0.06), lerpf(19.0, 16.0, front), lerpf(-3.0, 3.0, front))
			var late := arm_swing("Right", phi, 0.05)
			var pitch := 56.0 + (13.0 if sprint else 11.0) * late - 3.0 * bob
			var fist := pos("RightHand") + f * 0.075
			_hold("Right", fist, aim("Right", pitch, 13.0), -outward("Right") + Vector3.DOWN * 0.15,
				pos("RightForeArm") - (pos("RightArm") + pos("RightHand")) * 0.5)
		"spear":
			# Al costado, cogida por donde se equilibra, con el codo doblado y la punta adelante y arriba:
			# lo justo para que la muñeca la mantenga con la misma inclinación en todo el braceo.
			var c := arm_swing("Right", phi)
			_pose_clavicle(g, "Right", phi, c * 0.6, -2.0)
			var front := (c + 1.0) * 0.5
			var f := _arm_angles("Right", lerpf(-42.0, 4.0, front) if sprint else lerpf(-34.0, 2.0, front),
				lerpf(76.0, 70.0, front), 17.0, 0.0)
			var fist := pos("RightHand") + f * 0.05
			_hold("Right", fist, aim("Right", 28.0 + 2.0 * arm_swing("Right", phi, 0.1) - 1.5 * bob, 7.0),
				-outward("Right"), Vector3.FORWARD + outward("Right") * 0.25)
		"torch":
			# En alto, delante y abierta: el hombro absorbe el bote y la llama va casi quieta y echada
			# hacia delante, lejos de la cara.
			var c := arm_swing("Right", phi)
			_pose_clavicle(g, "Right", phi, 0.25 * c, 5.0)
			var shoulder := pos("RightArm")
			var steady := Vector3(shoulder.x * 0.4 - 0.19 * 0.6, 0.0, shoulder.z * 0.5 + (0.14 if sprint else 0.09) * 0.5)
			steady.y = shoulder.y - 0.55 * (pos("Hips").y - float(g.height))
			var fist := steady + outward("Right") * 0.17 + Vector3.BACK * ((0.37 if sprint else 0.35) + 0.02 * c) \
				+ Vector3.UP * (-0.03 - 0.008 * bob)
			_hold_torch(fist, aim("Right", 68.0 - 2.5 * bob, 28.0))
		"shield":
			# Recogido contra el costado: el antebrazo cruzado delante de las costillas, el escudo
			# tapando el flanco. Casi no bracea; bota con el paso.
			var c := arm_swing("Left", phi, 0.03)
			_pose_clavicle(g, "Left", phi, 0.35 * c, 2.0)
			var shoulder := pos("LeftArm")
			var wrist := shoulder + outward("Left") * (-0.02 - 0.015 * c) + Vector3.DOWN * (0.175 - 0.012 * bob) \
				+ Vector3.BACK * ((0.30 if sprint else 0.28) + 0.035 * c)
			pose.arm_ik("Left", to_skel(wrist), dir(outward("Left") * 0.55 + Vector3.DOWN * 0.9 + Vector3.FORWARD * 0.35), 1.0)
			var f := (pos("LeftHand") - pos("LeftForeArm")).normalized()
			pose.orient_hand("Left", dir(f), dir(-outward("Left") + Vector3.DOWN * 0.18), 1.0)
			pose.pose_grip("Left", CombatPose.CLOSED_RADIUS, 1.0, true)
		"bow":
			# El arco en la izquierda, tumbado a lo largo del costado: bracea corto, con el codo doblado.
			var c := arm_swing("Left", phi, 0.02)
			_pose_clavicle(g, "Left", phi, c * 0.7)
			var front := (c + 1.0) * 0.5
			var f := _arm_angles("Left", lerpf(-44.0, 14.0, front) if sprint else lerpf(-36.0, 8.0, front),
				lerpf(84.0, 98.0, front), lerpf(20.0, 15.0, front), 0.0)
			_hold("Left", pos("LeftHand") + f * 0.07, aim("Left", 30.0 - 8.0 * arm_swing("Left", phi, 0.12) - 2.0 * bob, 6.0),
				-outward("Left") + Vector3.DOWN * 0.1, pos("LeftForeArm") - (pos("LeftArm") + pos("LeftHand")) * 0.5)
		"twohand":
			# Al hombro derecho: la hoja descansa sobre él, hacia atrás y arriba, y las dos manos
			# delante del pecho. El tronco la mece y a cada paso cae un poco sobre el hombro.
			var c := arm_swing("Right", phi)
			_pose_clavicle(g, "Right", phi, 0.2 * c, 5.0)
			_pose_clavicle(g, "Left", phi, 0.5, 1.0)
			var shoulder := pos("RightArm")
			var blade := -aim("Left", -38.0 - 3.5 * bob, 13.0 + 3.0 * c)
			var fist := shoulder - outward("Right") * 0.015 + Vector3.BACK * 0.24 + Vector3.DOWN * (0.085 + 0.012 * bob)
			_hold("Right", fist, blade, -outward("Right") + Vector3.FORWARD * 0.25, Vector3.DOWN + outward("Right") * 0.55)
			var low := fist - blade * 0.18
			_hold("Left", low, blade, outward("Right") * 0.4 + Vector3.FORWARD, Vector3.DOWN + outward("Left") * 0.7)


# ---------------------------------------------------------------------------------------------
# Horneado


func _bake(gait: String, carry: String) -> Animation:
	var g: Dictionary = GAITS[gait]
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
	var tracks := {}
	for i in bones:
		tracks[i] = anim.add_track(Animation.TYPE_ROTATION_3D)
		anim.track_set_path(tracks[i], NodePath("Armature/Skeleton3D:" + skel.get_bone_name(i)))
	var hips := -1
	if carry == "":
		hips = anim.add_track(Animation.TYPE_POSITION_3D)
		anim.track_set_path(hips, NodePath("Armature/Skeleton3D:" + HumanRig.HIPS))
	var before := {}
	for k in KEYS + 1:
		var phi := float(k % KEYS) / KEYS
		_pose_body(g, phi)
		if carry == "" or not (CARRIES[carry] as Array).has("Right"):
			_free_arm(g, "Right", phi)
		if carry == "" or not (CARRIES[carry] as Array).has("Left"):
			_free_arm(g, "Left", phi)
		if carry != "":
			_pose_carry(g, gait, carry, phi)
		var time := CYCLE * k / KEYS
		for i in bones:
			var q := skel.get_bone_pose_rotation(i)
			if before.has(i) and (before[i] as Quaternion).dot(q) < 0.0:
				q = -q
			before[i] = q
			anim.rotation_track_insert_key(tracks[i], time, q)
		if hips >= 0:
			anim.position_track_insert_key(hips, time, skel.get_bone_pose_position(0))
	return anim
