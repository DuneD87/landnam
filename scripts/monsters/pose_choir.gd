class_name PoseChoir
extends Node

## Coro de poses: muchos cuerpos iguales haciendo lo mismo comparten unos pocos esqueletos. Cada "voz"
## es un títere invisible (el modelo sin mallas) que reproduce un clip en bucle, en una fase propia; la
## malla de quien se une al coro apunta su skeleton a ese títere. Godot manda las poses en el espacio del
## esqueleto y cada malla se dibuja en su sitio, así que 80 esbirros nadando cuestan lo que unos pocos
## esqueletos (medido: 80 árboles propios 2,9 ms por fotograma en CPU, 8 compartidos 0,14 ms). La
## deformación sigue siendo por malla, en GPU.
##
## Lo que hace algo propio (atacar, comer, saltar, morir, pasar de un clip a otro) vuelve a su esqueleto
## y a su animación (Minion._update_choir, CthulhuBrood).
##
## Uno por escena, en la escena actual (get_choir). Las voces sin nadie se paran.

## Fases por clip: con 4, dos del mismo coro van como mucho a un octavo de ciclo de la suya.
const VOICES := 4

static var _active: PoseChoir

## Clave (escena|clip|voz|ritmo) -> {skeleton, anim, users}.
var _voices := {}


static func get_choir(tree: SceneTree) -> PoseChoir:
	if _active == null or not is_instance_valid(_active) or not _active.is_inside_tree():
		_active = PoseChoir.new()
		_active.name = "PoseChoir"
		tree.current_scene.add_child(_active)
	return _active


## El coro de la escena si lo hay (sin crearlo).
static func current() -> PoseChoir:
	return _active if _active != null and is_instance_valid(_active) else null


## Une [mesh] a la voz [voice] del clip [clip] de [scene] (a ritmo [rate]); devuelve la clave para
## soltarla (leave). La voz se crea la primera vez.
func join(mesh: MeshInstance3D, scene: PackedScene, clip: StringName, voice: int, rate: float = 1.0) -> String:
	var key := "%s|%s|%d|%.2f" % [scene.resource_path, clip, voice, rate]
	var entry: Dictionary = _voices.get(key, {})
	if entry.is_empty():
		entry = _make_voice(scene, clip, voice, rate)
		if entry.is_empty():
			return ""
		_voices[key] = entry
	entry["users"] = int(entry["users"]) + 1
	(entry["anim"] as AnimationPlayer).active = true
	mesh.skeleton = mesh.get_path_to(entry["skeleton"] as Skeleton3D)
	return key


## Suelta la voz [key] y devuelve [mesh] a su esqueleto ([own], la ruta de antes).
func leave(key: String, mesh: MeshInstance3D, own: NodePath) -> void:
	if is_instance_valid(mesh):
		mesh.skeleton = own
	var entry: Dictionary = _voices.get(key, {})
	if entry.is_empty():
		return
	entry["users"] = maxi(0, int(entry["users"]) - 1)
	if int(entry["users"]) == 0:
		(entry["anim"] as AnimationPlayer).active = false


## La voz de [clip] cuya fase queda más cerca de [position] (s dentro del clip), para unirse sin salto.
func nearest_voice(scene: PackedScene, clip: StringName, position: float, rate: float = 1.0) -> int:
	var best := 0
	var best_gap := INF
	for voice in VOICES:
		var entry: Dictionary = _voices.get("%s|%s|%d|%.2f" % [scene.resource_path, clip, voice, rate], {})
		if entry.is_empty():
			continue
		var anim := entry["anim"] as AnimationPlayer
		var length := anim.current_animation_length
		if length <= 0.0:
			continue
		var gap := absf(fposmod(anim.current_animation_position - position + length * 0.5, length) - length * 0.5)
		if gap < best_gap:
			best_gap = gap
			best = voice
	return best


func _make_voice(scene: PackedScene, clip: StringName, voice: int, rate: float) -> Dictionary:
	var puppet := scene.instantiate() as Node3D
	var skeletons := puppet.find_children("*", "Skeleton3D", true, false)
	var players := puppet.find_children("*", "AnimationPlayer", true, false)
	if skeletons.is_empty() or players.is_empty():
		puppet.free()
		return {}
	var anim := players[0] as AnimationPlayer
	var animation := anim.get_animation(clip)
	if animation == null:
		puppet.free()
		return {}
	animation.loop_mode = Animation.LOOP_LINEAR
	# El títere no se dibuja: solo pone la pose.
	for mesh in puppet.find_children("*", "MeshInstance3D", true, false):
		mesh.get_parent().remove_child(mesh)
		mesh.free()
	puppet.name = "%s_%d" % [clip, voice]
	add_child(puppet)
	anim.play(clip, 0.0, rate)
	anim.seek(animation.length * float(voice) / float(VOICES), true)
	return {"skeleton": skeletons[0], "anim": anim, "users": 0}
