extends RefCounted

## Los dos brazos al tocar la lira, de pie o sentado, por IK sobre la animación que suene: la izquierda la
## sujeta por un brazo contra el pecho y la derecha pulsa las cuerdas. Coloca también la lira ([node]).
var weight := 0.0
var time := 0.0
var node: Node3D


func apply(p: CombatPose) -> void:
	if weight <= 0.001:
		return
	var up := p.model_dir(Vector3.UP)
	var forward := p.model_dir(Vector3.BACK)
	var right := forward.cross(up).normalized()
	var m := p.unit()
	var chest := p.bone_pos(CombatPose.SPINE[2])
	var at := chest + (forward * 0.27 - up * 0.17 - right * 0.04) * m
	var tilt := (up + right * 0.18 + forward * 0.12).normalized()
	var face := (forward - tilt * forward.dot(tilt)).normalized()
	if node != null and is_instance_valid(node):
		node.transform = Transform3D(Basis(tilt.cross(face), tilt, face).scaled(Vector3.ONE * m), at)
	# Pulsa a golpes desiguales: dos vaivenes que no casan.
	var pluck := sin(time * 7.3) * 0.6 + sin(time * 4.1) * 0.4
	var left := at + (tilt * 0.10 - right * 0.13 - face * 0.02) * m
	var strum := at + (tilt * (0.07 + 0.045 * pluck) + right * (0.07 + 0.015 * pluck) + face * 0.075) * m
	p.two_bone(CombatPose.L_ARM, left, -right - up * 0.8, weight)
	p.orient_hand("Left", (tilt * 0.8 + right * 0.4).normalized(), right, weight)
	p.pose_grip("Left", 0.014, weight * 0.8)
	p.two_bone(CombatPose.R_ARM, strum, right - up * 0.8, weight)
	p.orient_hand("Right", (-right * 0.8 + tilt * 0.3).normalized(), -face, weight)
