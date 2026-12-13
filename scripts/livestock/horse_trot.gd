extends RefCounted

## Trote a dos tiempos a partir del paso del propio caballo. Se prepara una sola vez, sobre el
## paso sin avance de SettlementAnimal._still_root, sin tocar la librería de la fauna.
const CLIP := &"saddle/trot"
const DURATION := 0.62
const FRAMES := 32
const CLIP_SPEED := 4.0
const FRONT := 9.0 / 32.0
const REAR := 16.5 / 32.0
## Centro del apoyo de cada pata en G0_Walk (en ciclos), y medio ciclo
## de diferencia entre las dos diagonales. Cada pata arrastra consigo todos sus huesos auxiliares.
const LEGS := {
	"clavicle_l": Vector2(FRONT, 0.0), "upperleg_r": Vector2(REAR, 0.0),
	"clavicle_r": Vector2(FRONT + 0.5, 0.5), "upperleg_l": Vector2(REAR + 0.5, 0.5),
}
static var _library: AnimationLibrary


static func ensure(player: AnimationPlayer, skeleton: Skeleton3D) -> void:
	if player == null or skeleton == null or player.has_animation(CLIP):
		return
	if _library == null:
		if not player.has_animation(&"G0_Walk"):
			return
		var walk := player.get_animation(&"G0_Walk")
		_library = AnimationLibrary.new()
		_library.add_animation(&"trot", _trot(walk, skeleton))
	player.add_animation_library(&"saddle", _library)


static func _trot(walk: Animation, skeleton: Skeleton3D) -> Animation:
	var trot := walk.duplicate() as Animation
	trot.resource_name = "Trot"
	trot.length = DURATION
	trot.loop_mode = Animation.LOOP_LINEAR
	var offsets := {}
	for bone in skeleton.get_bone_count():
		var parent := bone
		while parent >= 0:
			var name := skeleton.get_bone_name(parent)
			if LEGS.has(name):
				offsets[skeleton.get_bone_name(bone)] = LEGS[name]
				break
			parent = skeleton.get_bone_parent(parent)
	for i in walk.get_track_count():
		var type := walk.track_get_type(i)
		if walk.track_get_key_count(i) <= 1 or type not in [Animation.TYPE_ROTATION_3D, Animation.TYPE_POSITION_3D]:
			continue
		var bone := walk.track_get_path(i).get_subname(0)
		for k in range(trot.track_get_key_count(i) - 1, -1, -1):
			trot.track_remove_key(i, k)
		for k in FRAMES + 1:
			var phase := float(k) / FRAMES
			var sample := phase + FRONT
			if offsets.has(bone):
				var timing: Vector2 = offsets[bone]
				# El casco recorre la misma distancia en menos tiempo de apoyo. El resto de la
				# zancada se dedica a recoger y adelantar la pata.
				var u := wrapf(phase - timing.y, -0.5, 0.5)
				var swing := remap(absf(u), 0.18, 0.5, 0.27, 0.5)
				sample = timing.x + signf(u) * minf(1.5 * absf(u), swing)
			var time := fposmod(sample, 1.0) * walk.length
			if type == Animation.TYPE_ROTATION_3D:
				trot.rotation_track_insert_key(i, phase * DURATION, walk.rotation_track_interpolate(i, time))
			else:
				var at := walk.position_track_interpolate(i, time)
				if bone == &"pelvis":
					# Dos suspensiones breves entre apoyos. En este esqueleto +Z es arriba (cm).
					at.z += 4.0 * pow(sin(TAU * phase), 6.0)
				trot.position_track_insert_key(i, phase * DURATION, at)
	_align_hips(walk, trot)
	return trot


## El pecho y la grupa del paso van desfasados. Al adelantar las patas traseras hay que llevarse
## la grupa con ellas para que los cascos sigan tocando el suelo. "hips" es hijo de "pelvis".
static func _align_hips(walk: Animation, trot: Animation) -> void:
	var pelvis := NodePath("horse/Horse/Skeleton3D:pelvis")
	var hips := NodePath("horse/Horse/Skeleton3D:hips")
	var rot := walk.find_track(pelvis, Animation.TYPE_ROTATION_3D)
	var pos := walk.find_track(pelvis, Animation.TYPE_POSITION_3D)
	var hip_rot := walk.find_track(hips, Animation.TYPE_ROTATION_3D)
	var hip_pos := walk.find_track(hips, Animation.TYPE_POSITION_3D)
	if -1 in [rot, pos, hip_rot, hip_pos]:
		return
	for k in FRAMES + 1:
		var phase := float(k) / FRAMES
		var front := fposmod(phase + FRONT, 1.0) * walk.length
		var rear := fposmod(phase + REAR + 0.05 * sin(TAU * 2.0 * phase), 1.0) * walk.length
		var offset := walk.rotation_track_interpolate(rot, front).inverse()
		var turn := offset * walk.rotation_track_interpolate(rot, rear)
		var delta := offset * (walk.position_track_interpolate(pos, rear) - walk.position_track_interpolate(pos, front))
		trot.rotation_track_insert_key(hip_rot, phase * DURATION, turn * walk.rotation_track_interpolate(hip_rot, rear))
		trot.position_track_insert_key(hip_pos, phase * DURATION, delta + turn * walk.position_track_interpolate(hip_pos, rear))
