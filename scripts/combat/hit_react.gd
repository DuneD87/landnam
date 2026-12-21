class_name HitReact
extends SkeletonModifier3D

## Respingo al encajar un golpe: dobla una cadena de huesos (tronco, cuello, cabeza) en el sentido
## del golpe y la devuelve con un muelle amortiguado. Sirve para cualquier esqueleto: el giro se
## hace en el espacio del esqueleto a partir de la dirección del golpe en mundo, sin mirar los
## ejes de cada hueso.

## Huesos de la cadena, de la base a la punta, y su parte del giro.
@export var chain: Array[String] = []
@export var weights: Array[float] = []
## Grados máximos que dobla un golpe de fuerza 1.
@export var max_angle: float = 22.0

const FLASH_SHADER := preload("res://shaders/combat/hit_flash.gdshader")
const FLASH_DURATION := 0.24
var _flash: ShaderMaterial
var _lit: Array[MeshInstance3D] = []
var _flash_left := 0.0
var _flash_power := 1.0
var _contact_local := Vector3.ZERO
var _skel: Skeleton3D
var _bones: PackedInt32Array = PackedInt32Array()
var _bone_weights: PackedFloat32Array = PackedFloat32Array()
var _axis_world: Vector3 = Vector3.RIGHT
var _strength: float = 0.0
var _time: float = 10.0
var _head_hit := false
var _turn := 0.0
var _up := Vector3.UP
var _recoil := Vector3.ZERO
var _recoil_left := 0.0
const RECOIL_TIME := 0.19
var _hold := 0.0
var _bend_axis := Vector3.RIGHT
var _bend_duration := 0.0
var _bend_time := 0.0
var _kneel := false
var _legs := PackedInt32Array()
var _forward := Vector3.ZERO


func _ready() -> void:
	set_process(false)
	_skel = get_skeleton()
	if _skel == null:
		active = false
		return
	for i in chain.size():
		var idx := _skel.find_bone(chain[i])
		if idx >= 0:
			_bones.append(idx)
			_bone_weights.append(weights[i] if i < weights.size() else 1.0 / chain.size())


## Dispara el respingo: [direction] es hacia donde empuja el golpe (mundo), [strength] 0..1.
func flinch(direction: Vector3, up: Vector3, strength: float, head_hit := false) -> void:
	_head_hit = head_hit
	_up = up
	_turn = 0.0
	_recoil_left = 0.0
	_hold = 0.0
	var push := direction - up * direction.dot(up)
	if push.length_squared() < 1e-6:
		push = -_skel.global_basis.z if _skel else Vector3.FORWARD
	_axis_world = up.cross(push.normalized()).normalized()
	_strength = clampf(strength, 0.0, 1.5)
	_time = 0.0


## El empuje físico aleja los cuerpos. El tajo además tuerce los hombros hacia
## el lado por el que sale la hoja, incluso si el atacante está justo de frente.
func recoil(info: DamageInfo, distance: float) -> void:
	var away := info.direction.slide(_up).normalized()
	var side := _up.cross(away)
	var lateral := info.blade_motion.normalized().dot(side)
	if absf(lateral) < 0.15 and _skel != null:
		lateral = clampf((info.point - _skel.global_position).dot(side) * 2.5, -1.0, 1.0)
	_turn = -lateral * 0.72
	_recoil = away * distance
	_recoil_left = RECOIL_TIME


## Integra el empuje antes de move_and_slide. El obstáculo frena al cuerpo y el paso
## que llevaba hacia el agresor no anula el impacto. Conserva gravedad y paso lateral.
func apply_recoil(velocity: Vector3, delta: float) -> Vector3:
	if _recoil_left <= 0.0 or delta <= 0.0:
		return velocity
	var before := _recoil_left / RECOIL_TIME
	_recoil_left = maxf(0.0, _recoil_left - delta)
	var after := _recoil_left / RECOIL_TIME
	var axis := _recoil.normalized()
	var advance := minf(velocity.dot(axis), 0.0)
	return velocity - axis * advance + _recoil * ((before * before - after * after) / delta)


## En un impacto se iluminan las mallas vestidas. En una defensa solo el arma o el escudo.
func flash(point: Vector3, tint: Color, equipment: Node3D = null, power := 1.0) -> void:
	if _skel == null:
		return
	if _flash == null:
		_flash = ShaderMaterial.new()
		_flash.shader = FLASH_SHADER
	_clear_flash()
	var root := equipment if equipment != null else _skel
	var meshes := root.find_children("*", "MeshInstance3D", true, false)
	if root is MeshInstance3D:
		meshes.append(root)
	for child in meshes:
		var mesh := child as MeshInstance3D
		if (equipment == null and mesh.skin == null) or not mesh.is_visible_in_tree() or mesh.material_overlay != null:
			continue
		mesh.material_overlay = _flash
		_lit.append(mesh)
	_contact_local = _skel.to_local(point)
	_flash.set_shader_parameter(&"tint", tint)
	_flash_power = power
	_flash.set_shader_parameter(&"strength", power)
	_flash.set_shader_parameter(&"contact", point)
	_flash_left = FLASH_DURATION
	set_process(true)


func _process(delta: float) -> void:
	_flash_left -= delta
	if _flash_left <= 0.0:
		_clear_flash()
		return
	_flash.set_shader_parameter(&"contact", _skel.to_global(_contact_local))
	_flash.set_shader_parameter(&"strength", _flash_power * smoothstep(0.0, 0.94, _flash_left / FLASH_DURATION))


func _clear_flash() -> void:
	set_process(false)
	for mesh in _lit:
		if is_instance_valid(mesh) and mesh.material_overlay == _flash:
			mesh.material_overlay = null
	_lit.clear()


func reset() -> void:
	_clear_flash()
	_recoil_left = 0.0
	_time = 10.0
	_bend_duration = 0.0


## Sostiene el máximo del respingo durante la pausa de contacto.
func hold_impact(seconds: float) -> void:
	_hold = seconds


## En esqueletos sin clip de tambaleo, cede el tronco hasta que vuelve a equilibrarse.
func buckle(forward: Vector3, up: Vector3, seconds: float, kneel := false) -> void:
	_kneel = false
	if kneel and _skel != null:
		if _legs.is_empty():
			for bone in ["Hips", "RightUpLeg", "RightLeg", "RightFoot", "LeftUpLeg", "LeftLeg", "LeftFoot"]:
				_legs.append(_skel.find_bone(bone))
		_kneel = not _legs.has(-1)
		_forward = forward.slide(up).normalized()
		_up = up
	_bend_axis = up.cross(forward).normalized()
	_bend_duration = seconds
	_bend_time = 0.0


func hold_buckle(seconds: float) -> void:
	if _bend_time < _bend_duration:
		_bend_duration = maxf(_bend_duration, _bend_time + seconds + 0.28)


func _process_modification_with_delta(delta: float) -> void:
	_bend_time += delta
	_time += delta
	_apply()


## Curva del respingo: sube en 70 ms y vuelve oscilando un poco en ~0,4 s.
func _curve(t: float) -> float:
	if t < 0.07:
		return 1.0 - pow(1.0 - t / 0.07, 2.0)
	var u := maxf(0.0, t - 0.07 - _hold)
	return exp(-u * 5.5) * cos(u * 8.0)


func _apply() -> void:
	if _skel == null or _bones.is_empty():
		return
	if _time < 0.8:
		var rotation := _axis_world + _up * _turn
		_rotate_chain(rotation, deg_to_rad(max_angle) * _strength * _curve(_time) * rotation.length(), _head_hit)
	if _bend_time < _bend_duration:
		var ramp := minf(0.28, _bend_duration * 0.35)
		var amount := smoothstep(0.0, ramp, _bend_time) * smoothstep(0.0, ramp, _bend_duration - _bend_time)
		if _kneel:
			_kneel_pose(amount)
		_rotate_chain(_bend_axis, deg_to_rad(21.0 if _kneel else 28.0) * amount, false)


## Una rodilla al suelo. El pie izquierdo conserva su apoyo y el derecho
## retrocede al bajar la pelvis. Las distancias salen de cada esqueleto.
func _kneel_pose(weight: float) -> void:
	var inv := _skel.global_basis.inverse()
	var up := (inv * _up).normalized()
	var forward := (inv * _forward).normalized()
	var hip := _skel.get_bone_global_pose(_legs[1]).origin
	var knee := _skel.get_bone_global_pose(_legs[2]).origin
	var right := _skel.get_bone_global_pose(_legs[3])
	var left := _skel.get_bone_global_pose(_legs[6])
	var thigh := hip.distance_to(knee)
	var shin := knee.distance_to(right.origin)
	var drop := clampf((hip - right.origin).dot(up) - thigh * 0.94, 0.0, thigh)
	var pelvis := _skel.get_bone_global_pose(_legs[0])
	pelvis.origin -= up * drop * weight
	_skel.set_bone_global_pose(_legs[0], pelvis)
	var back := hip - forward * shin - up * (hip - right.origin).dot(up)
	CombatPose.solve_chain(_skel, _legs[1], _legs[2], _legs[3], right.origin.lerp(back, weight), forward, weight)
	CombatPose.solve_chain(_skel, _legs[4], _legs[5], _legs[6], left.origin, forward, weight)
	for index in [3, 6]:
		var foot := _skel.get_bone_global_pose(_legs[index])
		foot.basis = right.basis if index == 3 else left.basis
		_skel.set_bone_global_pose(_legs[index], foot)


func _rotate_chain(world_axis: Vector3, angle: float, head_hit: bool) -> void:
	if absf(angle) < 0.0005 or world_axis.is_zero_approx():
		return
	var axis := (_skel.global_basis.inverse() * world_axis).normalized()
	for i in _bones.size():
		var bone := _bones[i]
		# En la cabeza el cuello absorbe la mayor parte del giro.
		var weight := _bone_weights[i]
		if head_hit:
			weight = weight * 0.4 + (0.6 if i == _bones.size() - 1 else 0.0)
		var rot := Quaternion(axis, angle * weight)
		CombatPose.rotate_joint(_skel, bone, rot)
