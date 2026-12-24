class_name HumanDetail extends RefCounted
## Lo que cuesta un humano vestido (Villager.build_model) según dónde lo ve la cámara: el compañero y el
## colono (Companion). El aldeano hace lo mismo a su manera (Villager._update_detail), con un nivel más
## para la multitud.
##   - la animación y el esqueleto van a mano (advance): cada fotograma en cámara, uno de cada
##     AnimationLod.HIDDEN_STRIDE fuera de ella (de cerca, uno de cada NEAR_HIDDEN_STRIDE: su sombra puede
##     asomar) y cada fotograma si quien lo lleva mide algo con sus huesos ([busy]);
##   - el vaivén del pelo y la ropa, en cámara y a menos de Villager.SWING_REACH m;
##   - a más de Villager.SHADOW_REACH m, sin sombra y con todo lo que lleva en una malla (HumanMerge), que se
##     hace en un hilo cuando ya está vestido; si cambia de ropa (undo_merge), se vuelve a hacer.
## Muerto, o si su humano pasa a otro, release() lo deja como venía.

## Fuera de cámara pero cerca (aún da sombra), de cada cuántos fotogramas se anima.
const NEAR_HIDDEN_STRIDE := 3
## Lo que ocupa alrededor de los pies (m), para saber si asoma en cámara: la cabeza y la capa.
const VIEW_RADIUS := 2.5

enum Light { NONE, BUILDING, READY, FAILED }

var _body: Node3D
var _model: Node3D
var _player: AnimationPlayer
var _skeleton: Skeleton3D
var _rig: CharacterAppearanceRig
var _accum := 0.0
var _frame := 0
var _look_left := 0.0
var _shadowless := false
var _shadow_scan := 0
## Malla -> la sombra que daba (cut_shadows).
var _shadows := {}
var _light := Light.NONE
var _light_wait := 0
var _merged: MeshInstance3D
var _merged_for: Array[MeshInstance3D] = []
var _released := false


## [body]: quien lo lleva (su origen, en los pies); [model]: su humano vestido.
func _init(body: Node3D, model: Node3D) -> void:
	_body = body
	_model = model
	_player = model.get_node("AnimationPlayer") as AnimationPlayer
	_skeleton = model.get_node("Armature/Skeleton3D") as Skeleton3D
	_rig = model.get_node_or_null("AppearanceRig") as CharacterAppearanceRig
	_player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	# Con modificadores (las proporciones, los vaivenes) el esqueleto se actualiza entero en cada fotograma
	# aunque nadie lo pose: a mano, va al paso de la animación.
	_skeleton.modifier_callback_mode_process = Skeleton3D.MODIFIER_CALLBACK_MODE_PROCESS_MANUAL
	# Repartidos: los que animan uno de cada pocos fotogramas no lo hacen todos en el mismo.
	_frame = randi() % AnimationLod.HIDDEN_STRIDE


## Cada fotograma. [busy]: a su ritmo entero aunque no se vea.
func advance(delta: float, busy := false) -> void:
	if _released or not _body.is_inside_tree():
		return
	_accum += delta
	_frame += 1
	_look_left -= delta
	if _look_left <= 0.0:
		_look_left = Villager.DETAIL_INTERVAL
		_look()
	if _frame % (1 if busy else stride()) == 0:
		_skeleton.advance(_accum)
		_player.advance(_accum)
		_accum = 0.0


## De cada cuántos fotogramas se anima ahora.
func stride() -> int:
	var s := AnimationLod.stride_for(_body, VIEW_RADIUS, AnimationLod.CREATURE_STRIDES)
	return NEAR_HIDDEN_STRIDE if s == AnimationLod.HIDDEN_STRIDE and not _shadowless else s


## Empieza un clip: el tiempo que faltaba por animar era del anterior.
func restart() -> void:
	_accum = 0.0


## Si se dibuja fundido.
func is_merged() -> bool:
	return _merged != null and _merged.visible


## Antes de cambiarle la ropa: vuelve a sus mallas, y la fundida se hará otra vez.
func undo_merge() -> void:
	HumanMerge.cancel(get_instance_id())
	_show_merged(false)
	if _merged != null:
		_merged.queue_free()
		_merged = null
	_merged_for = []
	_light_wait = 0
	if not _released:
		_light = Light.NONE


## Lo deja como venía: entero, con su sombra, y animándose solo. Ya no hace nada más.
func release() -> void:
	if _released:
		return
	_released = true
	undo_merge()
	if not is_instance_valid(_model):
		return
	_set_shadowless(false)
	if _rig != null:
		_rig.swings_enabled = true
	_player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_IDLE
	_skeleton.modifier_callback_mode_process = Skeleton3D.MODIFIER_CALLBACK_MODE_PROCESS_IDLE


## Fuera del árbol: no espera a la malla que haya pedido.
func leave_tree() -> void:
	if _light == Light.BUILDING:
		HumanMerge.cancel(get_instance_id())
		_light = Light.NONE


func _look() -> void:
	var camera := _body.get_viewport().get_camera_3d()
	if camera == null:
		return
	var d := camera.global_position.distance_to(_body.global_position)
	if _rig != null:
		_rig.swings_enabled = d < Villager.SWING_REACH and AnimationLod.in_view(_body, VIEW_RADIUS)
	var far := d > (Villager.SHADOW_REACH - Villager.SHADOW_MARGIN if _shadowless else Villager.SHADOW_REACH)
	# Solo se funde al que se aleja: el que no se separa del jugador no gasta en ello.
	if far:
		_prepare_merge()
	_show_merged(far and _light == Light.READY and not _is_snowed())
	_shadow_scan += 1
	# Sin sombra se repasa de vez en cuando: lo que coge después (una herramienta) viene con la suya.
	if far != _shadowless or (far and _shadow_scan % Villager.SHADOW_RESCAN == 0):
		_set_shadowless(far)


## Con nieve encima (CharacterSnow, una capa por malla) se queda en sus mallas: fundido, el pelo no deja
## ponérsela a lo demás y la perdería de golpe.
func _is_snowed() -> bool:
	for mesh in _merged_for:
		if is_instance_valid(mesh) and mesh.material_overlay != null:
			return true
	return false


## Pide la malla fundida cuando lleva un rato vestido y la recoge cuando está.
func _prepare_merge() -> void:
	match _light:
		Light.NONE:
			if _rig == null or _rig.is_dressing() or _rig.is_draft():
				_light_wait = 0
				return
			_light_wait += 1
			if _light_wait < Villager.LIGHT_SETTLE:
				return
			var job := HumanMerge.gather(_model)
			if job.is_empty():
				MeshArrays.forget(_model)
				_light = Light.FAILED
				return
			job.near_only = true
			_merged_for = job.nodes
			_light = Light.BUILDING
			HumanMerge.request(get_instance_id(), job)
		Light.BUILDING:
			HumanMerge.pump()
			var result: Variant = HumanMerge.take(get_instance_id())
			if result == null:
				return
			MeshArrays.forget(_model)
			if (result as Dictionary).is_empty():
				_light = Light.FAILED
				return
			_merged = HumanMerge.merged(result)
			_skeleton.add_child(_merged)
			_merged.skeleton = _merged.get_path_to(_skeleton)
			_light = Light.READY


func _show_merged(on: bool) -> void:
	if _merged == null or not is_instance_valid(_merged) or _merged.visible == on:
		return
	_merged.visible = on
	for mesh in _merged_for:
		if is_instance_valid(mesh):
			mesh.visible = not on


func _set_shadowless(off: bool) -> void:
	_shadowless = off
	if off:
		cut_shadows(_model, _merged, _shadows)
	else:
		restore_shadows(_shadows)


## Le quita la sombra a todas las mallas de [model] menos [skip] y apunta en [shadows] la que daban. La que
## solo daba sombra (el pelo bajo una capucha) se oculta: sin sombra se vería.
static func cut_shadows(model: Node3D, skip: Node, shadows: Dictionary) -> void:
	for mesh: GeometryInstance3D in model.find_children("*", "GeometryInstance3D", true, false):
		if mesh == skip or mesh.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
			continue
		shadows[mesh] = mesh.cast_shadow
		if mesh.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY:
			# Al repasar ya está oculta: lo que cuenta es cómo estaba la primera vez.
			if not mesh.has_meta(&"shadow_hidden"):
				mesh.set_meta(&"shadow_hidden", mesh.visible)
			mesh.visible = false
		else:
			mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


## Se la devuelve a las de [shadows] como la tenían.
static func restore_shadows(shadows: Dictionary) -> void:
	# keys(), no el diccionario: Godot avanza buscando la clave por la que va, y dos mallas ya borradas que
	# ocuparon la misma dirección de memoria son para él la misma. Vuelve a la primera y no acaba nunca.
	for mesh: Variant in shadows.keys():
		if not is_instance_valid(mesh):
			continue
		var instance := mesh as GeometryInstance3D
		if instance.has_meta(&"shadow_hidden"):
			instance.visible = instance.get_meta(&"shadow_hidden")
			instance.remove_meta(&"shadow_hidden")
		else:
			instance.cast_shadow = shadows[mesh]
	shadows.clear()
