class_name FenceGate
extends Node3D

## Un portillo de una cerca (Fence): la hoja entre dos postes, con bisagras en el primero. E lo abre
## hacia el lado contrario de quien lo empuja y lo vuelve a cerrar (UseTarget). Abierto deja pasar; su
## colisión va con la hoja. Lo crea y lo quita su Fence, que guarda si está abierto.

const GROUP := &"fence_gate"
## Lo que gira al abrirse (grados) y lo que tarda (s).
const OPEN_ANGLE := 100.0
const SWING_TIME := 0.45

## El tramo de la cerca que cierra.
var segment := -1
var fence: Fence
var _open_side := 0
var _tween: Tween
## La pose cerrada (en su Fence): abierto gira sobre su Y. Gira el nodo entero, no un hijo: UseTarget
## guarda la caja del portillo en su marco, y así le sigue valiendo abierto o cerrado.
var _closed_pose := Transform3D.IDENTITY
var _angle := 0.0


## La hoja de [length] m con las bisagras en [pose] (su marco en la Fence, cerrada), abierta hacia
## [open_side] (0: cerrada; 1 o -1, el lado).
func setup(owner_fence: Fence, index: int, pose: Transform3D, length: float, open_side: int) -> void:
	fence = owner_fence
	segment = index
	name = "Gate_%d" % index
	add_to_group(GROUP)
	add_to_group(UseTarget.GROUP)
	_closed_pose = pose
	var builder := ProcMesh.Builder.new()
	FenceMesh.gate_leaf(builder, length)
	var mesh := MeshInstance3D.new()
	mesh.name = "Mesh"
	mesh.mesh = FenceMesh.commit(builder)
	add_child(mesh)
	var body := StaticBody3D.new()
	body.name = "Body"
	body.collision_layer = PhysicsLayers.WORLD
	body.collision_mask = 0
	add_child(body)
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	var high := FenceMesh.COLLIDE_HIGH
	box.size = Vector3(maxf(length - FenceMesh.GATE_GAP * 2.0, 0.2), high - 0.05, FenceMesh.COLLIDE_THICK)
	shape.shape = box
	shape.position = Vector3(length * 0.5, high * 0.5 + 0.03, 0.0)
	body.add_child(shape)
	_open_side = open_side
	_set_angle(deg_to_rad(OPEN_ANGLE) * open_side)


func is_open() -> bool:
	return _open_side != 0


func use(player: PlayerController) -> bool:
	toggle(player.global_position)
	return true


## Abre o cierra; abriendo, hacia el lado contrario de [from] (mundo, quien empuja).
func toggle(from: Vector3) -> void:
	if is_open():
		_swing(0)
	else:
		var closed_world := get_parent_node_3d().global_transform * _closed_pose if get_parent_node_3d() != null \
			else _closed_pose
		var local := closed_world.affine_inverse() * from
		# Girar en +Y lleva la hoja (+X) hacia -Z: se abre hacia -Z si empuja desde +Z.
		_swing(1 if local.z > 0.0 else -1)
	if fence != null:
		fence.gate_changed(segment, _open_side)
	AudioManager.play_3d(&"door_open" if _open_side != 0 else &"door_close", global_position)


func _swing(side: int) -> void:
	_open_side = side
	if _tween != null and _tween.is_valid():
		_tween.kill()
	_tween = create_tween()
	_tween.tween_method(_set_angle, _angle, deg_to_rad(OPEN_ANGLE) * side, SWING_TIME) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)


func _set_angle(angle: float) -> void:
	_angle = angle
	transform = _closed_pose * Transform3D(Basis(Vector3.UP, angle), Vector3.ZERO)
