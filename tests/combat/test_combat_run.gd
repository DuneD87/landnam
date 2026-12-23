extends Node3D

## La carrera del árbol real con cada cosa en las manos (RunCarry): los brazos van al paso de las
## piernas, el resto del cuerpo no se entera y lo que se lleva no barre de lado a lado.
## godot --headless --path . res://tests/combat/test_combat_run.tscn
const GAITS := ["run", "sprint"]
const DIRECTIONS := [Vector2(0, 1), Vector2(1, 0), Vector2(0, -1)]
const TRUNK := [HumanRig.HIPS, HumanRig.SPINE, HumanRig.SPINE1, HumanRig.SPINE2, HumanRig.NECK, HumanRig.HEAD,
	HumanRig.LEFT_UP_LEG, HumanRig.RIGHT_UP_LEG, HumanRig.LEFT_FOOT, HumanRig.RIGHT_FOOT]
## Lo que se mueve la mano de lado (m) y lo que gira (grados), como mucho, corriendo hacia delante.
## Respecto al personaje y no al pecho, que gira con cada zancada: lo que se lleva quieto lo compensa.
const MAX_SWAY := {&"onehand": 0.10, &"spear": 0.07, &"shield": 0.09, &"bow": 0.09, &"twohand": 0.07, &"torch": 0.05}
const MAX_TURN := {&"onehand": 45.0, &"spear": 15.0, &"shield": 12.0, &"bow": 25.0, &"twohand": 15.0, &"torch": 10.0}
## De lado y hacia atrás el tronco es el de los clips de Mixamo, con su propio balanceo: ahí se mide
## respecto al pecho, que el brazo no añada más.
const MAX_CHEST_SWAY := 0.16
const MAX_CHEST_TURN := 60.0
const STEP := 1.0 / 60.0
var checks := 0
var failures := 0


func _ready() -> void:
	_run.call_deferred()


func check(ok: bool, message: String) -> void:
	checks += 1
	if ok:
		print("PASS: ", message)
	else:
		failures += 1
		push_error("FAIL: " + message)


func _run() -> void:
	var base := _actor(&"", "run")
	var armed := _actor(&"", "run")
	for kind: StringName in RunCarry.LAYERS:
		for gait in GAITS:
			# Esprintando solo se va hacia delante.
			for direction in DIRECTIONS if gait == "run" else [DIRECTIONS[0]]:
				_check_carry(base, armed, kind, gait, direction)
	base.model.free()
	armed.model.free()
	_check_two_hand_grip()
	_check_clock()
	_check_ground()
	print("COMBAT RUN: %d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures else 0)


func _actor(kind: StringName, gait: String, direction := Vector2(0, 1)) -> Dictionary:
	var model: Node3D = load("res://scenes/character/character_model.tscn").instantiate()
	add_child(model)
	var skeleton: Skeleton3D = model.get_node("Armature/Skeleton3D")
	var animator: AnimationPlayer = model.get_node("AnimationPlayer")
	animator.add_animation_library(&"combat", load(PlayerCombat.COMBAT_LIBRARY))
	animator.add_animation_library(&"styles", load(PlayerCombat.STYLE_LIBRARY))
	var graph: AnimationNodeBlendTree = load("res://data/resources/third_person_player._animation_treetres.tres").duplicate(true)
	Locomotion.build(graph, animator, skeleton)
	var tree := AnimationTree.new()
	model.add_child(tree)
	tree.anim_player = tree.get_path_to(animator)
	tree.tree_root = graph
	tree.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	tree.active = true
	tree.set("parameters/bRun/blend_amount", 1.0)
	tree.set("parameters/loco_run/blend_position", direction)
	if kind != &"":
		tree.set("parameters/%s/blend_amount" % RunCarry.layer_node(kind), 1.0)
	_set_gait(tree, 1.0 if gait == "sprint" else 0.0)
	return {"model": model, "skeleton": skeleton, "tree": tree}


func _set_gait(tree: AnimationTree, sprint: float) -> void:
	tree.set("parameters/bSprint/blend_amount", sprint)
	tree.set("parameters/run_scale/scale", RunCarry.rate(sprint, 4.0, 6.0))
	for kind: StringName in RunCarry.LAYERS:
		tree.set("parameters/%s/blend_amount" % RunCarry.gait_node(kind), sprint)


func _advance(actor: Dictionary) -> void:
	actor.tree.advance(STEP)
	actor.skeleton.force_update_all_bone_transforms()


func _check_carry(base: Dictionary, armed: Dictionary, kind: StringName, gait: String, direction: Vector2) -> void:
	for actor in [base, armed]:
		actor.tree.set("parameters/loco_run/blend_position", direction)
		_set_gait(actor.tree, 1.0 if gait == "sprint" else 0.0)
	for other: StringName in RunCarry.LAYERS:
		armed.tree.set("parameters/%s/blend_amount" % RunCarry.layer_node(other), 1.0 if other == kind else 0.0)
	var hand: String = HumanRig.LEFT_HAND if RunCarry.LAYERS[kind][0] == HumanRig.LEFT_SHOULDER else HumanRig.RIGHT_HAND
	var forward := direction == DIRECTIONS[0]
	var max_sway: float = MAX_SWAY[kind] if forward else MAX_CHEST_SWAY
	var max_turn: float = MAX_TURN[kind] if forward else MAX_CHEST_TURN
	var trunk := 0.0
	var arm := 0.0
	var side := Vector2(INF, -INF)
	var turn := 0.0
	var first := Quaternion.IDENTITY
	for frame in 48:
		_advance(base)
		_advance(armed)
		for bone in TRUNK:
			var index: int = base.skeleton.find_bone(bone)
			trunk = maxf(trunk, base.skeleton.get_bone_pose_rotation(index).angle_to(armed.skeleton.get_bone_pose_rotation(index)))
		arm = maxf(arm, _held(base.skeleton, hand).origin.distance_to(_held(armed.skeleton, hand).origin))
		var held := _held(armed.skeleton, hand, not forward)
		side = Vector2(minf(side.x, held.origin.x), maxf(side.y, held.origin.x))
		var rotation := held.basis.get_rotation_quaternion()
		if frame == 0:
			first = rotation
		turn = maxf(turn, rad_to_deg(first.angle_to(rotation)))
	var label := "%s %s %s" % [kind, gait, direction]
	check(trunk < 0.002, "%s: el tronco y las piernas son los de la carrera (%.3f°)" % [label, rad_to_deg(trunk)])
	check(arm > 0.03, "%s: el brazo toma su postura (%.2f m)" % [label, arm])
	var sway := side.y - side.x
	check(sway > 0.001 and sway < max_sway and turn < max_turn,
		"%s: la mano no barre de lado (%.1f cm, gira %.0f°)" % [label, sway * 100.0, turn])


## [bone] en metros, en el marco del personaje o en uno puesto en el pecho (X, a su izquierda).
func _held(skeleton: Skeleton3D, bone: String, from_chest := false) -> Transform3D:
	var world := skeleton.global_transform * skeleton.get_bone_global_pose(skeleton.find_bone(bone))
	world.basis = world.basis.orthonormalized()
	if not from_chest:
		return world
	var at := func(other: String) -> Vector3:
		return skeleton.global_transform * skeleton.get_bone_global_pose(skeleton.find_bone(other)).origin
	var chest: Vector3 = at.call(HumanRig.SPINE2)
	var across: Vector3 = (at.call(HumanRig.LEFT_ARM) - at.call(HumanRig.RIGHT_ARM)).normalized()
	var up: Vector3 = at.call(HumanRig.NECK) - chest
	up = (up - across * up.dot(across)).normalized()
	return Transform3D(Basis(across, up, across.cross(up)), chest).affine_inverse() * world


## A dos manos, la izquierda llega al mango en todo el ciclo.
func _check_two_hand_grip() -> void:
	for gait in GAITS:
		var actor := _actor(&"twohand", gait)
		var pose := CombatPose.new()
		pose.frame_node = actor.model
		pose.grip_right = true
		pose.two_hand_grip = 1.0
		pose.active = false
		actor.skeleton.add_child(pose)
		var worst := 0.0
		for frame in 60:
			_advance(actor)
			pose._apply()
			var hand := pose.hand_frame("Left")
			var center := pose.skeleton().global_transform * (pose.bone_pos(HumanRig.LEFT_HAND)
				+ (hand.x * CombatPose.fist_handle(pose.grip_radius).x + hand.y * CombatPose.fist_handle(pose.grip_radius).y) * pose.unit())
			worst = maxf(worst, center.distance_to(pose.right_grip_xform * Vector3(0, -0.18, 0)))
		check(worst < 0.06, "%s: la mano izquierda va en el mango (%.3f m)" % [gait, worst])
		actor.model.free()


## Correr, esprintar y todos los brazos llevan el mismo reloj, también tras cambiar de paso y de
## arma: si no, el brazo se descompasa de las piernas y los pies se cruzan al mezclar.
func _check_clock() -> void:
	var actor := _actor(&"onehand", "run")
	var tree: AnimationTree = actor.tree
	for frame in 200:
		_set_gait(tree, clampf(sin(frame * 0.05) * 1.5, 0.0, 1.0))
		tree.set("parameters/carry_onehand/blend_amount", 0.0 if frame > 90 and frame < 150 else 1.0)
		tree.set("parameters/bRun/blend_amount", 0.0 if frame > 30 and frame < 60 else 1.0)
		_advance(actor)
	var reference: float = tree.get("parameters/Sprint/current_position")
	var worst := 0.0
	for kind: StringName in RunCarry.LAYERS:
		for gait in GAITS:
			var clip := animation(tree, "run/%s_%s" % [kind, gait])
			var position: float = tree.get("parameters/carry_%s_%s/current_position" % [kind, gait])
			var apart := absf(fposmod(position - reference + clip.length * 0.5, clip.length) - clip.length * 0.5)
			worst = maxf(worst, apart)
	check(worst < 0.002, "todos los brazos van al reloj de la zancada (%.4f s)" % worst)
	actor.model.free()


func animation(tree: AnimationTree, clip: StringName) -> Animation:
	return tree.get_animation(clip)


## Los pies pisan el suelo sin hundirse ni quedarse en el aire, y el apoyado retrocede a lo que
## avanza el cuerpo: es lo que evita que patine.
func _check_ground() -> void:
	for gait in GAITS:
		var actor := _actor(&"", gait)
		var skeleton: Skeleton3D = actor.skeleton
		var speed := 6.0 if gait == "sprint" else 4.0
		var lowest := INF
		var slip := 0.0
		var planted := 0
		var last := {}
		for frame in 90:
			_advance(actor)
			for bone in [HumanRig.LEFT_TOE_BASE, HumanRig.RIGHT_TOE_BASE]:
				var toe := skeleton.global_transform * skeleton.get_bone_global_pose(skeleton.find_bone(bone)).origin
				lowest = minf(lowest, toe.y)
				if last.has(bone) and toe.y < 0.015 and (last[bone] as Vector3).y < 0.015:
					slip += absf(toe.z - (last[bone] as Vector3).z + speed * STEP)
					planted += 1
				last[bone] = toe
		check(absf(lowest) < 0.02, "%s: la planta toca el suelo (%.3f m)" % [gait, lowest])
		check(planted > 10 and slip / planted < 0.25 * speed * STEP,
			"%s: el pie apoyado va a la velocidad del suelo (se desvía %.1f mm por tick)" % [gait, slip / maxi(planted, 1) * 1000.0])
		actor.model.free()
