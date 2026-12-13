class_name RiderPose
extends RefCounted

## Animaciones del jinete. Se preparan una vez con las medidas del esqueleto del jugador.
##  - RIDE, sentado en reposo a partir de village/throne_idle, con su respiración.
##  - WALK, TROT y GALLOP, un ciclo por zancada, con los pies apoyados y las manos en las riendas.
##  - MOUNT, subirse por la izquierda del caballo, por fotogramas clave (MOUNT_KEYS): de pie (el primer
##    fotograma de STAND), el pie izquierdo en el estribo y las manos en la silla, de pie en el estribo con
##    el cuerpo echado sobre la silla y la pierna derecha estirada hacia atrás por encima de la grupa, la
##    pierna derecha ya al otro lado, y sentado (RIDE). Bajarse es MOUNT al revés. El clip solo mueve los
##    huesos: las caderas, por donde pasan, las lleva PlayerRiding (todas las poses llevan la cadera en el
##    mismo sitio del esqueleto, la de STAND).
##
## Las direcciones van en el marco del modelo del jugador (+Z delante, +Y arriba, +X a su izquierda), para la
## pierna izquierda; la derecha es su espejo. Medidas con el caballo de la granja: lomo de ±0,32 m a la altura
## de las rodillas (1,15-1,35 m), asiento a 1,63 m.

const LIBRARY := &"riding"
const RIDE := &"riding/ride"
const WALK := &"riding/walk"
const TROT := &"riding/trot"
const GALLOP := &"riding/gallop"
const MOUNT := &"riding/mount"
const SOURCE := &"village/throne_idle"
## De pie (el primer fotograma).
const STAND := &"idle"
## Los fotogramas clave de MOUNT (s): de pie, el pie en el estribo, de pie en el estribo, la pierna al otro
## lado, sentado.
const MOUNT_KEYS: Array[float] = [0.0, 0.4, 0.75, 0.95, 1.2]
## Las poses intermedias de MOUNT. "lean": cada hueso se gira esto (eje por ángulo, en rad,
## en el marco del modelo: x echa hacia delante, z hacia la derecha, donde está el caballo al subir).
## "aim": [hueso, su hijo, dirección]: el hueso apunta hacia ahí (marco del modelo), sin girar sobre sí.
## "from": la pose de la que parte (STAND o RIDE).
const POSE_STIRRUP := {"from": STAND,
	"lean": {"Spine": Vector3(0.15, 0.0, 0.15)},
	"aim": [["LeftUpLeg", "LeftLeg", Vector3(-0.4, 0.5, 0.77)], ["LeftLeg", "LeftFoot", Vector3(-0.25, -0.85, -0.45)],
		["RightUpLeg", "RightLeg", Vector3(-0.05, -1.0, -0.05)], ["RightLeg", "RightFoot", Vector3(0.0, -1.0, 0.05)],
		["LeftArm", "LeftForeArm", Vector3(-0.8, 0.3, 0.5)], ["LeftForeArm", "LeftHand", Vector3(-0.75, 0.4, 0.5)],
		["RightArm", "RightForeArm", Vector3(-0.6, 0.45, -0.1)],
		["RightForeArm", "RightHand", Vector3(-0.55, 0.6, -0.05)]]}
const POSE_OVER := {"from": RIDE,
	"lean": {"Spine": Vector3(0.45, 0.0, 0.3)},
	"aim": [["LeftUpLeg", "LeftLeg", Vector3(-0.2, -0.97, 0.05)], ["LeftLeg", "LeftFoot", Vector3(-0.1, -0.98, -0.1)],
		["RightUpLeg", "RightLeg", Vector3(-0.35, -0.1, -0.93)], ["RightLeg", "RightFoot", Vector3(-0.3, -0.1, -0.95)],
		["LeftArm", "LeftForeArm", Vector3(-0.25, -0.92, 0.3)], ["LeftForeArm", "LeftHand", Vector3(-0.25, -0.9, 0.35)],
		["RightArm", "RightForeArm", Vector3(-0.35, -0.9, 0.25)],
		["RightForeArm", "RightHand", Vector3(-0.3, -0.9, 0.3)]]}
const POSE_ACROSS := {"from": RIDE,
	"lean": {"Spine": Vector3(0.2, 0.0, 0.1)},
	"aim": [["RightUpLeg", "RightLeg", Vector3(-0.8, -0.1, -0.55)],
		["RightLeg", "RightFoot", Vector3(-0.3, -0.9, -0.25)]]}
const CYCLE_FRAMES := 16
const PREFIX := "mixamorig_"
## El muslo: de la cadera a la rodilla, abierto (la rodilla a ~0,37 m del centro, por fuera del lomo y de los
## faldones de la silla) y bajando hacia delante.
const THIGH := Vector3(0.27, -0.175, 0.32)
## La espinilla vuelve atrás. La base de los dedos queda a unos 61 cm bajo el asiento.
const SHIN := Vector3(-0.005, -0.39, -0.25)
## El pie: la puntera hacia fuera y hacia arriba (talón abajo), en grados.
const TOE_OUT := 6.0
const HEEL_DOWN := 10.0
## Las manos (en las riendas): sube cada una esto (m del modelo) y las acerca al centro hasta HAND_X.
const HAND_LIFT := Vector3(0.0, 0.1, 0.04)
const HAND_X := 0.13


## Deja las animaciones de montar en [animator] (del modelo [model], con el esqueleto [skeleton]). Falso si no se puede (falta el
## clip de origen o un hueso). Pone [animator] en la pose de origen para medirla.
static func ensure(animator: AnimationPlayer, model: Node3D, skeleton: Skeleton3D) -> bool:
	if animator == null or model == null or skeleton == null:
		return false
	if animator.has_animation(RIDE) and animator.has_animation(TROT) and animator.has_animation(MOUNT):
		return true
	if not animator.has_animation_library(&"village"):
		animator.add_animation_library(&"village", load(Villager.ANIMS))
	if not animator.has_animation(SOURCE) or not animator.has_animation(STAND):
		return false
	var hips_bone := skeleton.find_bone(PREFIX + "Hips")
	if hips_bone < 0 or skeleton.find_bone(PREFIX + "Spine") < 0 or skeleton.find_bone(PREFIX + "Neck") < 0:
		return false
	# De pie: el primer fotograma de STAND y el origen de la cadera en la silla.
	animator.play(STAND)
	animator.seek(0.0, true)
	var stand := _locals(skeleton)
	var positions := []
	for bone in skeleton.get_bone_count():
		positions.append(skeleton.get_bone_pose_position(bone))
	var hips_position: Vector3 = positions[hips_bone]
	var source := animator.get_animation(SOURCE)
	animator.play(SOURCE)
	animator.seek(0.0, true)
	# Del marco del modelo al del esqueleto (el Armature puede ir girado y a escala).
	var to_skeleton := (model.global_transform.affine_inverse() * skeleton.global_transform).basis.inverse()
	var keys := {}
	for side in [1.0, -1.0]:
		var name := "Left" if side > 0.0 else "Right"
		var up_leg := skeleton.find_bone(PREFIX + name + "UpLeg")
		var leg := skeleton.find_bone(PREFIX + name + "Leg")
		var foot := skeleton.find_bone(PREFIX + name + "Foot")
		var upper_arm := skeleton.find_bone(PREFIX + name + "Arm")
		var arm := skeleton.find_bone(PREFIX + name + "ForeArm")
		var hand := skeleton.find_bone(PREFIX + name + "Hand")
		if up_leg < 0 or leg < 0 or foot < 0 or arm < 0 or hand < 0 or upper_arm < 0:
			return false
		var mirror := Vector3(side, 1.0, 1.0)
		var g_hips := _global(skeleton, hips_bone)
		var g_up := _global(skeleton, up_leg)
		var g_leg := _global(skeleton, leg)
		var g_foot := _global(skeleton, foot)
		# El muslo.
		var thigh_old := (g_leg.origin - g_up.origin).normalized()
		var thigh_new := (to_skeleton * (THIGH * mirror)).normalized()
		var turn_thigh := Basis(Quaternion(thigh_old, thigh_new))
		var up_basis := turn_thigh * g_up.basis
		# La espinilla, desde donde ha quedado tras girar el muslo.
		var leg_basis := turn_thigh * g_leg.basis
		var shin_old := (turn_thigh * (g_foot.origin - g_leg.origin)).normalized()
		var shin_new := (to_skeleton * (SHIN * mirror)).normalized()
		leg_basis = Basis(Quaternion(shin_old, shin_new)) * leg_basis
		# El pie: como estaba en el suelo bajo el trono, con la puntera afuera y arriba.
		var up_axis := (to_skeleton * Vector3.UP).normalized()
		var side_axis := (to_skeleton * Vector3.RIGHT).normalized()
		var foot_basis := Basis(up_axis, deg_to_rad(TOE_OUT) * side) * Basis(side_axis, -deg_to_rad(HEEL_DOWN)) \
				* g_foot.basis
		keys[up_leg] = (g_hips.basis.inverse() * up_basis).get_rotation_quaternion()
		keys[leg] = (up_basis.inverse() * leg_basis).get_rotation_quaternion()
		keys[foot] = (leg_basis.inverse() * foot_basis).get_rotation_quaternion()
		# El antebrazo, para que la mano suba y se acerque al centro; la mano sigue al antebrazo.
		var g_arm := _global(skeleton, arm)
		var g_hand := _global(skeleton, hand)
		var model_from_skeleton := to_skeleton.inverse()
		var hand_model := model_from_skeleton * g_hand.origin + HAND_LIFT
		hand_model.x = HAND_X * side
		var hand_target := to_skeleton * hand_model
		var fore_old := (g_hand.origin - g_arm.origin).normalized()
		var fore_new := (hand_target - g_arm.origin).normalized()
		var fore_basis := Basis(Quaternion(fore_old, fore_new)) * g_arm.basis
		var parent := skeleton.get_bone_parent(arm)
		var g_parent := _global(skeleton, parent) if parent >= 0 else Transform3D.IDENTITY
		keys[arm] = (g_parent.basis.inverse() * fore_basis).get_rotation_quaternion()
	var anim := source.duplicate(true) as Animation
	# Las pistas nuevas, con la misma ruta al esqueleto que las del clip de origen.
	var skeleton_path := String(source.track_get_path(0)).get_slice(":", 0) if source.get_track_count() > 0 \
			else "Armature/Skeleton3D"
	for bone: int in keys:
		var path := NodePath(skeleton_path + ":" + skeleton.get_bone_name(bone))
		var track := anim.find_track(path, Animation.TYPE_ROTATION_3D)
		if track >= 0:
			anim.remove_track(track)
		track = anim.add_track(Animation.TYPE_ROTATION_3D)
		anim.track_set_path(track, path)
		anim.rotation_track_insert_key(track, 0.0, keys[bone])
	var hips_path := NodePath(skeleton_path + ":" + skeleton.get_bone_name(hips_bone))
	_set_position(anim, hips_path, hips_position)
	anim.loop_mode = Animation.LOOP_LINEAR
	# Sentado, para las poses que parten de ahí.
	var ride := _locals(skeleton)
	for bone: int in keys:
		ride[bone] = keys[bone]
	var from := {STAND: stand, RIDE: ride}
	var order := _parents_first(skeleton)
	var poses := [stand]
	for spec: Dictionary in [POSE_STIRRUP, POSE_OVER, POSE_ACROSS]:
		poses.append(_pose(skeleton, from[spec.from], positions, order, to_skeleton, spec))
	poses.append(ride)
	# Subirse.
	var mount := Animation.new()
	mount.length = MOUNT_KEYS[MOUNT_KEYS.size() - 1]
	for bone in skeleton.get_bone_count():
		var track := mount.add_track(Animation.TYPE_ROTATION_3D)
		mount.track_set_path(track, NodePath(skeleton_path + ":" + skeleton.get_bone_name(bone)))
		for k in MOUNT_KEYS.size():
			mount.rotation_track_insert_key(track, MOUNT_KEYS[k], poses[k][bone])
	_set_position(mount, hips_path, hips_position)
	if animator.has_animation_library(LIBRARY):
		animator.remove_animation_library(LIBRARY)
	var library := AnimationLibrary.new()
	library.add_animation(&"ride", anim)
	for gait: StringName in [WALK, TROT, GALLOP]:
		library.add_animation(String(gait).get_slice("/", 1),
			_cycle(gait, skeleton, skeleton_path, ride, positions, order, to_skeleton))
	library.add_animation(&"mount", mount)
	animator.add_animation_library(LIBRARY, library)
	return true


## Un segundo por zancada. PlayerRiding la recorre según la fase del caballo. Los giros de cada
## extremidad se calculan aquí, al montar por primera vez, sin resolver la postura en cada paso.
static func _cycle(gait: StringName, skeleton: Skeleton3D, path: String, ride: Array, positions: Array,
		order: Array[int], to_skeleton: Basis) -> Animation:
	var anim := Animation.new()
	anim.length = 1.0
	anim.loop_mode = Animation.LOOP_LINEAR
	var base := _globals(skeleton, ride, positions, order)
	var tracks := {}
	for bone in order:
		var name := String(skeleton.get_bone_name(bone))
		if not name.begins_with(PREFIX):
			continue
		var track := anim.add_track(Animation.TYPE_ROTATION_3D)
		anim.track_set_path(track, NodePath(path + ":" + name))
		anim.rotation_track_insert_key(track, 0.0, ride[bone])
		tracks[bone] = track
	var hips := skeleton.find_bone(PREFIX + "Hips")
	var spine := skeleton.find_bone(PREFIX + "Spine")
	var neck := skeleton.find_bone(PREFIX + "Neck")
	var lift := anim.add_track(Animation.TYPE_POSITION_3D)
	anim.track_set_path(lift, NodePath(path + ":" + skeleton.get_bone_name(hips)))
	var axes := to_skeleton.orthonormalized()
	for frame in CYCLE_FRAMES + 1:
		var t := float(frame) / CYCLE_FRAMES
		var angle := TAU * t
		var offset := Vector3.ZERO
		var lean := Vector3.ZERO
		var reins := Vector3.ZERO
		match gait:
			WALK:
				# El pecho compensa el vaivén lateral. Las manos acompañan el cabeceo.
				lean = Vector3(0.045 + 0.03 * sin(2.0 * angle), 0.045 * cos(angle), 0.05 * sin(angle))
				offset.z = 0.012 * sin(2.0 * angle)
				reins.z = -0.024 * cos(2.0 * angle)
			TROT:
				# Trote levantado: sentado sobre una diagonal, de pie en los estribos sobre la otra.
				var rise := 0.5 - 0.5 * cos(angle)
				offset = Vector3(0.0, 0.062, 0.045) * rise
				lean.x = 0.12 + 0.12 * rise + 0.035 * sin(2.0 * angle)
				lean.z = 0.025 * sin(angle)
				reins = Vector3(0.0, 0.012 * rise, 0.035 * rise)
			GALLOP:
				# El punto bajo de la silla en G3_Gallop llega a 0,20 del ciclo. Las rodillas
				# amortiguan el descenso y el tronco se recoge al volver a subir la grupa.
				var beat := angle - TAU * 0.2
				offset = Vector3(0.0, 0.038 + 0.028 * cos(beat), 0.025 + 0.025 * sin(beat))
				lean.x = 0.42 - 0.095 * cos(beat)
				reins = Vector3(0.0, -0.025 - 0.02 * cos(beat), 0.08 + 0.035 * cos(beat))
		var shift := to_skeleton * offset
		anim.position_track_insert_key(lift, t, positions[hips] + shift)
		var turn := axes * Basis.from_euler(lean) * axes.inverse()
		var rotations := {}
		rotations[spine] = _local_rotation(skeleton, base, spine, turn * base[spine].basis)
		# La mirada se mantiene al frente al inclinarse.
		rotations[neck] = _local_rotation(skeleton, base, neck, turn.inverse() * base[neck].basis)
		for side: String in ["Left", "Right"]:
			var arm := skeleton.find_bone(PREFIX + side + "Arm")
			var hand := skeleton.find_bone(PREFIX + side + "Hand")
			var foot := skeleton.find_bone(PREFIX + side + "Foot")
			var shoulder: Vector3 = base[arm].origin - base[spine].origin
			var reach := to_skeleton * reins - shift + shoulder - turn * shoulder
			_bend(skeleton, rotations, base, hand, reach, turn)
			_bend(skeleton, rotations, base, foot, -shift, Basis.IDENTITY)
		for bone: int in rotations:
			anim.rotation_track_insert_key(tracks[bone], t, rotations[bone])
	return anim


## Cadena de dos huesos (brazo o pierna). El extremo se desplaza [delta] respecto a su raíz
## y conserva la orientación de la pose sentada. La rodilla o el codo se pliegan al mismo lado.
static func _bend(skeleton: Skeleton3D, rotations: Dictionary, base: Array, end: int,
		delta: Vector3, parent_turn: Basis) -> void:
	var joint := skeleton.get_bone_parent(end)
	var root := skeleton.get_bone_parent(joint)
	var a: Vector3 = base[joint].origin - base[root].origin
	var b: Vector3 = base[end].origin - base[joint].origin
	var target := a + b + delta
	var axis := target.normalized()
	var d := clampf(target.length(), absf(a.length() - b.length()) + 0.001, a.length() + b.length() - 0.001)
	var along := (d * d + a.length_squared() - b.length_squared()) / (2.0 * d)
	var pole := a.slide((a + b).normalized()).slide(axis).normalized()
	var bent := axis * along + pole * sqrt(maxf(0.0, a.length_squared() - along * along))
	var upper := Basis(Quaternion(a.normalized(), bent.normalized()))
	var lower := Basis(Quaternion(b.normalized(), (axis * d - bent).normalized()))
	rotations[root] = _local_rotation(skeleton, base, root, parent_turn.inverse() * upper * base[root].basis)
	rotations[joint] = _local_rotation(skeleton, base, joint, upper.inverse() * lower * base[joint].basis)
	rotations[end] = _local_rotation(skeleton, base, end, lower.inverse() * base[end].basis)


## La pose [spec] (ver POSE_STIRRUP) desde [base] (giro local de cada hueso), con las posiciones locales
## [positions]: los giros locales nuevos.
static func _pose(skeleton: Skeleton3D, base: Array, positions: Array, order: Array[int], to_skeleton: Basis,
		spec: Dictionary) -> Array:
	var locals := base.duplicate()
	var leans: Dictionary = spec.get("lean", {})
	for name: String in leans:
		var bone := skeleton.find_bone(PREFIX + name)
		var turn: Vector3 = leans[name]
		if bone < 0 or turn.is_zero_approx():
			continue
		var globals := _globals(skeleton, locals, positions, order)
		var axis := (to_skeleton * turn.normalized()).normalized()
		locals[bone] = _local_rotation(skeleton, globals, bone, Basis(axis, turn.length()) * globals[bone].basis)
	for aim: Array in spec.get("aim", []):
		var bone := skeleton.find_bone(PREFIX + String(aim[0]))
		var child := skeleton.find_bone(PREFIX + String(aim[1]))
		if bone < 0 or child < 0:
			continue
		var globals := _globals(skeleton, locals, positions, order)
		var now: Vector3 = (globals[child].origin - globals[bone].origin).normalized()
		var want := (to_skeleton * (aim[2] as Vector3)).normalized()
		locals[bone] = _local_rotation(skeleton, globals, bone, Basis(Quaternion(now, want)) * globals[bone].basis)
	return locals


## Giro local de [bone] que lo deja con [basis] en el marco del esqueleto.
static func _local_rotation(skeleton: Skeleton3D, globals: Array, bone: int, basis: Basis) -> Quaternion:
	var parent := skeleton.get_bone_parent(bone)
	var parent_basis: Basis = globals[parent].basis if parent >= 0 else Basis.IDENTITY
	return (parent_basis.inverse() * basis.orthonormalized()).get_rotation_quaternion()


## Las poses de los huesos en el marco del esqueleto, con los giros [locals] y las posiciones [positions].
static func _globals(skeleton: Skeleton3D, locals: Array, positions: Array, order: Array[int]) -> Array:
	var globals := []
	globals.resize(skeleton.get_bone_count())
	for bone in order:
		var local := Transform3D(Basis(locals[bone] as Quaternion), positions[bone])
		var parent := skeleton.get_bone_parent(bone)
		globals[bone] = (globals[parent] as Transform3D) * local if parent >= 0 else local
	return globals


## El giro local de cada hueso, con la pose de ahora.
static func _locals(skeleton: Skeleton3D) -> Array:
	var out := []
	for bone in skeleton.get_bone_count():
		out.append(skeleton.get_bone_pose_rotation(bone))
	return out


static func _parents_first(skeleton: Skeleton3D) -> Array[int]:
	var order: Array[int] = []
	var depth := {}
	for bone in skeleton.get_bone_count():
		var d := 0
		var parent := skeleton.get_bone_parent(bone)
		while parent >= 0:
			d += 1
			parent = skeleton.get_bone_parent(parent)
		depth[bone] = d
		order.append(bone)
	order.sort_custom(func(a: int, b: int) -> bool: return depth[a] < depth[b])
	return order


## Deja en [anim] una sola clave de posición [at] para [path].
static func _set_position(anim: Animation, path: NodePath, at: Vector3) -> void:
	var track := anim.find_track(path, Animation.TYPE_POSITION_3D)
	if track >= 0:
		anim.remove_track(track)
	track = anim.add_track(Animation.TYPE_POSITION_3D)
	anim.track_set_path(track, path)
	anim.position_track_insert_key(track, 0.0, at)


## La pose de [bone] en el marco del esqueleto, sin escala.
static func _global(skeleton: Skeleton3D, bone: int) -> Transform3D:
	var pose := skeleton.get_bone_global_pose(bone)
	return Transform3D(pose.basis.orthonormalized(), pose.origin)
