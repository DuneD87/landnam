class_name CharacterAppearanceRig
extends Node

## Dresses the model it is a child of in a CharacterAppearance. The model must
## be laid out like the player's: <model>/Armature/Skeleton3D/Mesh_0 (the
## player's PlayerModel and scenes/character/character_model.tscn both are).
##
## The human (tools/character/bake_character_human.gd) is a body with morphs
## and proxies refitted to it (eyes, teeth, tongue, eyebrows, eyelashes, hair,
## beard, the male genitals, which wear the body's own skin material); HumanShape evaluates both for the appearance's morph weights. The
## body goes in Mesh_0, the proxies under the skeleton, all with one Skin. The
## joints follow the morphs too: a BodyProportions modifier moves them where
## the current body has them.
##
## `live` keeps the body's morphs as blend shapes so every edit shows at once
## and refits the proxies on each change (the creation screen); otherwise
## everything is baked into static meshes on apply, which costs a moment once
## but nothing per frame (gameplay). Either way the blink stays a blend shape
## of the body and the eyelashes, which a HumanBlink child animates.
##
## Armour made for the player scan is fitted to the body with dress(): the
## body is measured (BodyMeasurements) and ArmorFit carries each piece from
## the scan's measurements to its own. Dressed pieces are fitted again when
## the body changes. A skirt that hangs from the skirt's bones (SkirtBones)
## adds them to the skeleton, and a SkirtSwing swings them while it is worn;
## so do a pelt's forelegs with theirs (PeltBones, PeltSwing).
## Loose hair hangs from the hair's bones (HairBones), shaped to each style,
## and a HairSwing swings them unless something covers the hair.
##
## In first person (set_first_person()) the camera sits inside the head: it
## sees FirstPersonBody, Mesh_0 again with a skin that folds the head into the
## top of the neck, while Mesh_0, the head's proxies and whatever covers the
## hair only cast their shadow, which keeps its head.

const BODY_DATA := "res://data/character/human/body.res"
## lod_bias in the creation screen: no LOD ever kicks in.
const LIVE_LOD_BIAS := 1.0e4
const PROXY_PATH := "res://data/character/human/proxies/%s.res"
const MATERIALS := {
	HumanProxyData.Kind.EYES: "res://data/character/materials/human_eyes.tres",
	HumanProxyData.Kind.TEETH: "res://data/character/materials/human_teeth.tres",
	HumanProxyData.Kind.TONGUE: "res://data/character/materials/human_tongue.tres",
	HumanProxyData.Kind.EYEBROWS: "res://data/character/materials/human_brows.tres",
	HumanProxyData.Kind.EYELASHES: "res://data/character/materials/human_brows.tres",
	HumanProxyData.Kind.HAIR: "res://data/character/materials/human_hair.tres",
	HumanProxyData.Kind.BEARD: "res://data/character/materials/human_hair.tres",
}
const SKIN_MATERIAL := "res://data/character/materials/human_skin.tres"
## human_hair.gdshader's occlusion_depth (metres) for hair styles and beards.
const HAIR_OCCLUSION_DEPTH := 0.02
const BEARD_OCCLUSION_DEPTH := 0.005
## Beards show more of their strands' own light and dark than hair, which
## would read as a flat block of colour on the face (texture_contrast).
const BEARD_TEXTURE_CONTRAST := 1.8
const EYELASH_COLOR := Color("1c1612")
## Buzz cut density painted on the scalp under a haircut without its own
## cover (HumanProxyData.textures.cover; more paints a hard line on the
## forehead). A style with `scalp` in the catalog sets its own.
const UNDER_HAIR_SCALP := 0.6
## Slots tucked under hoods and helmets.
const HAIR_SLOTS: Array[StringName] = [&"hair", &"beard"]
const HEAD_BONE := &"mixamorig_Head"
const SLOTS: Array[StringName] = [&"eyes", &"teeth", &"tongue", &"eyebrows", &"eyelashes", &"hair", &"beard",
		&"genitals"]
## Slots on the head, which the first-person camera does not see.
const HEAD_SLOTS: Array[StringName] = [&"eyes", &"teeth", &"tongue", &"eyebrows", &"eyelashes", &"hair", &"beard"]
## Slots too small or too buried (inside the mouth, the sockets, under the clothes) for their shadow
## to show: they cast none, which saves one draw each per shadow cascade and per fire light.
const SHADOWLESS_SLOTS: Array[StringName] = [&"eyes", &"teeth", &"tongue", &"eyebrows", &"eyelashes", &"genitals"]
## Heights (player skin space, metres) the tights mask
## (tools/character/bake_tights_mask.gd) spans, 0 to just under 1: 1 is
## skin that is never in tights.
const TIGHTS_HEIGHTS := Vector2(-1.0, 0.95)
const TIGHTS_TOP := 0.96
## How much FirstPersonBody's skin scales the head's binds: next to nothing,
## but not zero, so their normals still normalise.
const FOLDED_HEAD_SCALE := 0.001

@export var live := false
## See set_first_person().
var first_person := false

var _data: HumanBodyData
var _shape: HumanShape
var _armature: Node3D
var _skeleton: Skeleton3D
var _body: MeshInstance3D
var _proportions: BodyProportions
var _blink: HumanBlink
var _skin_material: ShaderMaterial
## Slot -> {instance: MeshInstance3D, part: StringName, proxy: HumanProxyData,
## material: Material, mesh: ArrayMesh}.
var _slots := {}
## Weights and sex of the last geometry update, to skip it when only
## colours change.
var _applied_weights := {}
var _applied_sex := &""
var _rest_origins: PackedVector3Array
var _bone_indices: PackedInt32Array
var _parents: PackedInt32Array
## Measurements of the current body; null until asked for after a change.
var _measurements: BodyMeasurements
## Bumped on every change of the body, to tell fitted armour that is stale.
var _body_version := 0
## Armour pieces handed to dress().
var _dressed: Array[Node] = []
## Source armour mesh -> {version, mesh, points}: the last fit of each.
var _fitted := {}
## Source armour mesh -> {task, version, surfaces}: the fit running for it.
var _fitting := {}
## Fits whose body changed while they ran, still to be waited for.
var _stale_tasks: Array[int] = []
## Fit what is put on roughly at first (ArmorFit.fit()'s `draft`), to be seen in it at once; refine()
## finishes it later. Set it before dress() (Villager.build_model).
var draft_first := false
## refine() is running: what is worn stays on show meanwhile.
var _refining := false
## Task -> the ArmorFit it runs on, until it is done: a Callable does not
## keep its RefCounted alive, and the context is dropped (_fit_context = null)
## when bones are added, while fits on it are still running.
var _task_contexts := {}
## Dressed pieces that cover the hair -> true.
var _covering := {}
## The hair must be tucked again; each change bumps the version, so a tuck
## that started before it is dropped.
var _hair_dirty := false
var _hair_version := 0
var _hair_task := -1
## {version, slots: slot -> surfaces (ArmorFit.source())} of the running tuck.
var _hair_job := {}
## Measurements, joints and skin of the current body for ArmorFit.
var _fit_context: ArmorFit
## The body the first-person camera sees; made on the first switch.
var _fp_body: MeshInstance3D
## Swings the skirt's bones; made when the first skirt is put on.
var _skirt_swing: SkirtSwing
## Swings a pelt's forelegs; made when the first pelt is put on.
var _pelt_swing: PeltSwing
## Swings a cloak's bones; made when the first cloak is put on.
var _cloak_swing: CloakSwing
## Swings the hair's bones; made for the first style with loose hair.
var _hair_swing: HairSwing
## Whether the hair's swing was fitted to a body yet.
var _hair_swing_fitted := false
## Whether the swings (hair, skirt, pelt, cloak) simulate at all. Far from the camera or out of
## its view nobody sees them, and each one makes its skeleton update in full every frame: whoever
## owns the human turns them off there (Villager).
var swings_enabled := true: set = set_swings_enabled
## Task -> what it works on (detach_fits_for_disposal()), of freed models: reaped once done (_reap_orphans()).
static var _orphans := {}
## The game is closing: fits not started yet are skipped, nobody will wear them.
static var _closing := false
## [part, sex] -> the hair's rig for that style (_hair_rig()), shared by everybody: working one out
## takes most of a second for long hair. Any thread, under the lock.
static var _hair_rigs := {}
static var _hair_rigs_lock := Mutex.new()
## The eyes' mesh and forward offset the eye point was taken with, and that
## point (head bone space).
var _eye_mesh: ArrayMesh
var _eye_forward := 0.0
var _eye_point := Vector3.ZERO

## The body version last shown with all its clothes on; until then (on loading, or the first
## time the equipment screen dresses its doll) the whole model is hidden while the pieces
## are fitted, instead of showing the body without them.
var _shown_version := -1
var _veiled := false

static var _reference: BodyMeasurements
## The shared materials every body copies (SKIN_MATERIAL, MATERIALS), kept loaded and warmed (warm_materials).
static var _warm: Array[Material] = []
## Shared ShaderMaterial -> {uniform: value}, what a copy of it is given (_copy_of()).
static var _warm_params := {}


## Copying a ShaderMaterial (duplicate) fills its parameter caches the first time, without a lock; and
## villagers and settlers are dressed on worker threads (SettlementVillagers, SettlementCompanions) while
## the main thread dresses others: two first copies of the same shared material at once crash the engine.
## A lock around the copy does not do: the copy asks the RenderingServer, which from a worker waits for
## the main thread. So the main thread fills those caches once, before any worker dresses anyone; from
## then on, copying them only reads. Call it on the main thread before starting a dressing task.
## It also keeps their parameters for _copy_of().
static func warm_materials() -> void:
	if not _warm.is_empty() or OS.get_thread_caller_id() != OS.get_main_thread_id():
		return
	var paths: Array = [SKIN_MATERIAL]
	for path: String in MATERIALS.values():
		if path not in paths:
			paths.append(path)
	for path: String in paths:
		var material := load(path) as Material
		while material != null:
			material.get_property_list()
			_warm.append(material)
			var shaded := material as ShaderMaterial
			if shaded != null and shaded.shader != null:
				var params := {}
				for uniform: Dictionary in shaded.shader.get_shader_uniform_list():
					var value: Variant = shaded.get_shader_parameter(uniform.name)
					if value != null:
						params[StringName(uniform.name)] = value
				_warm_params[shaded] = params
			material = material.next_pass


## A copy of a shared material, its next pass shared. Not duplicate() once warmed: it asks the
## RenderingServer about each uniform, and from a worker every answer waits for the main thread's next
## frame (the skin alone, 32 frames: dressing somebody took one to three seconds, more the lower the fps).
static func _copy_of(material: Material) -> Material:
	var shaded := material as ShaderMaterial
	if shaded == null or not _warm_params.has(shaded):
		return material.duplicate()
	var copy := ShaderMaterial.new()
	copy.shader = shaded.shader
	copy.render_priority = shaded.render_priority
	copy.next_pass = shaded.next_pass
	var params: Dictionary = _warm_params[shaded]
	for param: StringName in params:
		copy.set_shader_parameter(param, params[param])
	return copy


func _ready() -> void:
	_setup()
	# Dressed off the tree (on a worker thread), it may still have fits to pick up.
	set_process(is_dressing() or not _stale_tasks.is_empty())


func apply(appearance: CharacterAppearance) -> void:
	if not _setup():
		return
	var sex := appearance.get_sex()
	var sex_data: Dictionary = AppearanceCatalog.SEXES.get(sex, {})
	var weights := _morph_weights(appearance, sex)
	var hair_style: Dictionary = AppearanceCatalog.HAIR_STYLES.get(appearance.get_value(AppearanceCatalog.HAIR_STYLE), {})
	var beard: Dictionary = AppearanceCatalog.BEARDS.get(appearance.get_value(AppearanceCatalog.BEARD), {})
	var eyebrows: Dictionary = AppearanceCatalog.EYEBROW_STYLES.get(appearance.get_value(AppearanceCatalog.EYEBROWS), {})
	var parts := {
		&"eyes": &"eyes", &"teeth": &"teeth", &"tongue": &"tongue",
		&"eyebrows": eyebrows.get("part", &""), &"eyelashes": sex_data.get("eyelashes", &""),
		&"hair": hair_style.get("part", &""), &"beard": beard.get("part", &"") if sex == &"male" else &"",
		&"genitals": sex_data.get("genitals", &""),
	}

	var geometry_changed := weights != _applied_weights or sex != _applied_sex
	var hair_changed: bool = geometry_changed or parts[&"hair"] != _slots[&"hair"].part \
			or parts[&"beard"] != _slots[&"beard"].part
	if geometry_changed:
		_shape.set_weights(weights, sex)
		_applied_weights = weights
		_applied_sex = sex
		_update_body(weights)
		_update_skeleton()
		_measurements = null
		_body_version += 1
	for slot in SLOTS:
		_show(slot, parts[slot], geometry_changed)
	if geometry_changed:
		# After the proxies: the armour clears the genitals too.
		_refit_dressed()
		# What is put on in this same frame (loading, the doll) is part of this first look.
		_mark_shown.call_deferred()
	if hair_changed and not _covering.is_empty():
		_hair_changed()
	if hair_changed:
		_update_hair_swing(true)
	_update_blink()

	var shader := _shader_values(appearance)
	_apply_skin_material(appearance, sex, hair_style, parts[&"beard"], shader)
	var hair_color: Color = appearance.get_value(&"hair_color")
	for slot in [&"hair", &"beard", &"eyebrows"]:
		_set_param(slot, &"hair_color", hair_color)
		_set_param(slot, &"gray", shader.get(&"gray", 0.0))
	_set_param(&"eyes", &"eye_color", appearance.get_value(&"eye_color"))
	_set_param(&"eyelashes", &"hair_color", EYELASH_COLOR)
	_set_param(&"eyelashes", &"density", sex_data.get("eyelash_density", 1.0))


## Morph name -> weight for every body morph. A slider picks "<id>" or
## "<id>-" by its sign; morphs baked per sex ("<id>@female") take the
## character's sex. Crosses ("a&b-@sex") get the product of their two
## macros when both sit on the cross's side.
func _morph_weights(appearance: CharacterAppearance, sex: StringName) -> Dictionary:
	var weights := {}
	var targets := {}
	for option in AppearanceCatalog.all_options():
		if option.kind != AppearanceOption.Kind.SLIDER or not option.morph:
			continue
		var value := option.target_value(appearance.get_value(option.id))
		targets[option.morph] = value
		if is_zero_approx(value):
			continue
		var side := String(option.morph) + ("" if value >= 0.0 else "-")
		var amount := absf(value)
		if not _data.has_morph(side) and not _data.has_morph(side + "@" + sex) and value < 0.0:
			# One-sided morph: extrapolate it backwards.
			side = String(option.morph)
			amount = value
		if _data.has_morph(side + "@" + sex):
			weights[StringName(side + "@" + sex)] = amount
		elif _data.has_morph(side):
			weights[StringName(side)] = amount
	for name in _data.names:
		var at := name.find("@")
		if name.find("&") < 0 or at < 0 or name.substr(at + 1) != sex:
			continue
		var pair := name.substr(0, at).split("&")
		var product := 1.0
		for term in pair:
			var negative := term.ends_with("-")
			var value: float = targets.get(StringName(term.trim_suffix("-")), 0.0)
			product *= absf(value) if (value < 0.0) == negative and not is_zero_approx(value) else 0.0
		if product > 0.0:
			weights[StringName(name)] = product
	var sex_data: Dictionary = AppearanceCatalog.SEXES.get(sex, {})
	for morph in sex_data.get("morphs", {}):
		weights[morph] = weights.get(morph, 0.0) + sex_data.morphs[morph]
	return weights


func _shader_values(appearance: CharacterAppearance) -> Dictionary:
	var values := {}
	for option in AppearanceCatalog.all_options():
		if option.kind == AppearanceOption.Kind.SLIDER and option.shader_param:
			values[option.shader_param] = option.target_value(appearance.get_value(option.id))
	return values


func _update_body(weights: Dictionary) -> void:
	if live:
		if _body.mesh == null or _body.mesh.get_blend_shape_count() == 0:
			_body.mesh = _shape.body_morphable()
		for i in _body.get_blend_shape_count():
			_body.set_blend_shape_value(i, weights.get(StringName(_body.mesh.get_blend_shape_name(i)), 0.0))
	else:
		_body.mesh = _shape.body_baked({HumanShape.BLINK: _shape.blink_mix()})
	_body.skin = _data.skin


## Hands the blink its blend shapes: the live body's own morphs, or the baked
## body's blink, and the proxies' blinks.
func _update_blink() -> void:
	var targets: Array[Array] = []
	if live:
		var mix := _shape.blink_mix()
		for morph in mix:
			targets.append([_body, morph, _applied_weights.get(morph, 0.0), mix[morph]])
	else:
		targets.append([_body, HumanShape.BLINK, 0.0, 1.0])
	for slot in SLOTS:
		var instance: MeshInstance3D = _slots[slot].instance
		if instance.visible:
			targets.append([instance, HumanShape.BLINK, 0.0, 1.0])
	_blink.set_targets(targets)


## Moves every joint where the current body has it (see HumanShape).
func _update_skeleton() -> void:
	var joints := _shape.joint_positions()
	var globals: Array[Transform3D] = []
	globals.resize(joints.size())
	for b in joints.size():
		globals[b] = _data.skin_to_skeleton * Transform3D(_data.orientations[b], joints[b])
	var offsets := {}
	for b in joints.size():
		var bone := _bone_indices[b]
		if bone < 0:
			continue
		var parent := _parents[b]
		var local := globals[b].origin if parent < 0 else globals[parent].affine_inverse() * globals[b].origin
		offsets[bone] = local - _rest_origins[b]
	_proportions.bone_offsets = offsets


## The current body's measurements, taken in the skeleton's rest pose.
func measurements() -> BodyMeasurements:
	if _measurements == null and _setup():
		# The live body keeps its morphs as blend shapes; measure them baked.
		var mesh: ArrayMesh = _shape.body_baked() if live else _body.mesh
		_measurements = BodyMeasurements.measure([[mesh, _data.skin]], _skeleton, _body_globals(),
				_armature.transform * _skeleton.transform)
	return _measurements


## Fits the armour `item` (a MeshInstance3D and its children skinned to this
## model's skeleton, made for the player scan) to the body, and keeps it
## fitted while it stays under the skeleton. A piece that `covers_hair`
## (a hood, a helmet) also tucks the hair and beard under it (HairTuck). The
## work runs on worker threads; until it is done the piece is hidden (see
## is_dressing()).
func dress(item: Node, covers_hair := false) -> void:
	if not _setup():
		return
	if not _dressed.has(item):
		_dressed.append(item)
	if covers_hair:
		_covering[item] = true
		_hair_changed()
		if first_person:
			for instance in _armour_meshes(item):
				_shadow_only(instance, true)
	for instance in _armour_meshes(item):
		# Its bones must be there before it is fitted, and the fit must know them.
		if SkirtBones.uses(instance.skin) and SkirtBones.add_to(_skeleton):
			_fit_context = null
		if PeltBones.uses(instance.skin) and PeltBones.add_to(_skeleton):
			_fit_context = null
		if CloakBones.uses(instance.skin) and CloakBones.add_to(_skeleton):
			_fit_context = null
	_update_skirt_swing()
	_update_pelt_swing()
	_update_cloak_swing()
	_update_hair_swing(false)
	_fit(item)
	_update_skin_cover()
	_update_tights()


## Forgets a piece taken off, and lets the hair out if it covered it.
func undress(item: Node) -> void:
	_dressed.erase(item)
	if _covering.erase(item):
		_hair_changed()
		for instance in _armour_meshes(item):
			_shadow_only(instance, false)
	_update_skirt_swing()
	_update_pelt_swing()
	_update_cloak_swing()
	_update_hair_swing(false)
	_update_skin_cover()
	_update_tights()


## Whether some piece worn has binds for added bones (`uses`:
## SkirtBones.uses, PeltBones.uses).
func _wearing(uses: Callable) -> bool:
	for item in _dressed:
		if is_instance_valid(item) and _skeleton.is_ancestor_of(item):
			for instance in _armour_meshes(item):
				if uses.call(instance.skin):
					return true
	return false


func set_swings_enabled(enabled: bool) -> void:
	if swings_enabled == enabled:
		return
	swings_enabled = enabled
	for swing: SkeletonModifier3D in [_skirt_swing, _pelt_swing, _cloak_swing, _hair_swing]:
		if swing != null:
			# Turning one back on resets its simulation (SpringBoneSimulator3D), so it starts at rest.
			swing.active = enabled and bool(swing.get_meta(&"swinging", false))


## `swing` runs while its piece is worn (`swinging`) and the swings are enabled.
func _set_swing(swing: SkeletonModifier3D, swinging: bool) -> void:
	swing.set_meta(&"swinging", swinging)
	swing.active = swinging and swings_enabled


## Swings the skirt's bones while some piece worn hangs from them.
func _update_skirt_swing() -> void:
	var swinging := _wearing(SkirtBones.uses)
	if swinging and _skirt_swing == null:
		_skirt_swing = SkirtSwing.new()
		_skirt_swing.name = "SkirtSwing"
		# After BodyProportions, which moves the hips it hangs from.
		_skeleton.add_child(_skirt_swing)
	if _skirt_swing != null:
		_set_swing(_skirt_swing, swinging)
		if swinging:
			_skirt_swing.fit_legs(measurements())


## Swings a pelt's forelegs while some piece worn hangs them from their bones.
func _update_pelt_swing() -> void:
	var swinging := _wearing(PeltBones.uses)
	if swinging and _pelt_swing == null:
		_pelt_swing = PeltSwing.new()
		_pelt_swing.name = "PeltSwing"
		# After BodyProportions, which moves the spine they hang from.
		_skeleton.add_child(_pelt_swing)
	if _pelt_swing != null:
		_set_swing(_pelt_swing, swinging)


## Swings a cloak's bones while some piece worn hangs from them.
func _update_cloak_swing() -> void:
	var swinging := _wearing(CloakBones.uses)
	if swinging and _cloak_swing == null:
		_cloak_swing = CloakSwing.new()
		_cloak_swing.name = "CloakSwing"
		# After BodyProportions, which moves the spine it hangs from.
		_skeleton.add_child(_cloak_swing)
	if _cloak_swing != null:
		_set_swing(_cloak_swing, swinging)
		if swinging:
			_cloak_swing.fit_legs(measurements())


## Whether a piece for `slot` (ItemData.ArmorSlot) is worn.
func wears(slot: ItemData.ArmorSlot) -> bool:
	for item in _dressed:
		if is_instance_valid(item) and "item_data" in item and item.item_data != null \
				and item.item_data.armor_slot == slot:
			return true
	return false


## Swings the hair's bones while the style has loose hair and nothing
## covers it (tucked under a hood it stays as fitted); `restart` after the
## style or the body changed, which moved its bones. Its body is measured
## once in the creation screen (`live`), where measuring on every slider
## change cost 20 ms, and on every change otherwise.
func _update_hair_swing(restart: bool) -> void:
	var state: Dictionary = _slots[&"hair"]
	var swinging: bool = state.instance.visible and state.get("swings", false) and _covering.is_empty()
	if swinging and _hair_swing == null:
		_hair_swing = HairSwing.new()
		_hair_swing.name = "HairSwing"
		# After BodyProportions, which moves the head it hangs from.
		_skeleton.add_child(_hair_swing)
		restart = true
	if _hair_swing == null:
		return
	_set_swing(_hair_swing, swinging)
	if swinging and restart:
		if not live or not _hair_swing_fitted:
			_hair_swing.fit_body(measurements())
			_hair_swing_fitted = true
		_hair_swing.restart()


## Skins the style's loose hair to the hair's bones (HairBones), shaped to
## it, in the slot's mesh; the slot's skin is the one with their binds. The
## shape and the weights are kept per style and sex (_hair_rigs): the body's
## sliders barely move the hair against the head, and working them out again
## on every change took 50 ms.
func _rig_hair(state: Dictionary) -> void:
	state.swings = false
	state.skin = _data.skin
	var ring := HairBones.frame(_skeleton)
	if ring.is_empty():
		return
	var key := [state.part, _applied_sex]
	_hair_rigs_lock.lock()
	var rig: Dictionary = _hair_rigs.get(key, {})
	_hair_rigs_lock.unlock()
	if rig.is_empty():
		rig = _hair_rig(state.mesh, ring)
		_hair_rigs_lock.lock()
		_hair_rigs[key] = rig
		_hair_rigs_lock.unlock()
	if HairBones.add_to(_skeleton):
		_fit_context = null
	HairBones.set_joints(_skeleton, rig.joints, ring)
	if not rig.swings:
		return
	var arrays: Array = MeshArrays.read(state.mesh, 0)
	arrays[Mesh.ARRAY_BONES] = rig.bones
	arrays[Mesh.ARRAY_WEIGHTS] = rig.weights
	MeshArrays.clear(state.mesh)
	MeshArrays.add_surface(state.mesh, Mesh.PRIMITIVE_TRIANGLES, arrays)
	state.skin = rig.skin
	state.swings = true


## {joints, skin, bones, weights, swings} of a style's hair `mesh`.
func _hair_rig(mesh: ArrayMesh, ring: Dictionary) -> Dictionary:
	var arrays: Array = MeshArrays.read(mesh, 0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
	var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
	var globals := _body_globals()
	var to_head := globals[_skeleton.find_bone(HEAD_BONE)].affine_inverse()
	var transforms := BodyMeasurements.bind_transforms(_data.skin, _skeleton, globals)
	var points := PackedVector3Array()
	points.resize(vertices.size())
	for v in vertices.size():
		var p := Vector3.ZERO
		for k in 4:
			var w := weights[v * 4 + k]
			if w > 0.0:
				p += transforms[bones[v * 4 + k]] * vertices[v] * w
		points[v] = to_head * p
	if HairBones.add_to(_skeleton):
		_fit_context = null
	var joints := HairBones.shaped(points, ring)
	HairBones.set_joints(_skeleton, joints, ring)
	var skin := HairBones.skin_for(_data.skin, _skeleton)
	var swings := HairBones.weigh(points, bones, weights, skin, ring)
	return {joints = joints, skin = skin, bones = bones, weights = weights, swings = swings}


## Switches the first-person view (see the class notes).
func set_first_person(enabled: bool) -> void:
	if enabled == first_person or not _setup():
		return
	first_person = enabled
	if enabled and _fp_body == null:
		_fp_body = MeshInstance3D.new()
		_fp_body.name = "FirstPersonBody"
		# Dismemberment cuts Mesh_0, and this one takes its mesh (_sync_first_person_body).
		_fp_body.set_meta(&"no_dismember", true)
		_fp_body.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_fp_body.material_override = _skin_material
		_fp_body.lod_bias = _body.lod_bias
		_skeleton.add_child(_fp_body)
		_fp_body.skeleton = _fp_body.get_path_to(_skeleton)
		_fp_body.skin = _folded_head_skin()
	_shadow_only(_body, enabled)
	for slot in HEAD_SLOTS:
		_shadow_only(_slots[slot].instance, enabled)
	for item in _covering.keys():
		if is_instance_valid(item):
			for instance in _armour_meshes(item):
				_shadow_only(instance, enabled)
	_fp_body.visible = enabled
	if enabled:
		_sync_first_person_body()
		_skeleton.skeleton_updated.connect(_sync_first_person_body)
	elif _skeleton.skeleton_updated.is_connected(_sync_first_person_body):
		_skeleton.skeleton_updated.disconnect(_sync_first_person_body)


## Eyes shut and kept shut (asleep), or open again and blinking.
func set_eyes_shut(shut: bool) -> void:
	if _blink != null:
		_blink.set_shut(shut)


## Where the first-person camera goes, in the head bone's space: between the
## eyes, moved `forward` metres along the face (negative goes into the head,
## where turning it hardly moves the camera); NAN without eyes.
func first_person_eye(forward := 0.0) -> Vector3:
	if not _setup():
		return Vector3(NAN, NAN, NAN)
	var eyes: Dictionary = _slots[&"eyes"]
	if eyes.mesh == null or not eyes.instance.visible:
		return Vector3(NAN, NAN, NAN)
	if eyes.mesh != _eye_mesh or forward != _eye_forward:
		var bind := _bind_of(_data.skin, _skeleton.find_bone(HEAD_BONE))
		if bind < 0:
			return Vector3(NAN, NAN, NAN)
		_eye_mesh = eyes.mesh
		_eye_forward = forward
		# The skin space is the body's: metres, +Z forward.
		_eye_point = _data.skin.get_bind_pose(bind) * (_eye_mesh.get_aabb().get_center() + Vector3(0, 0, forward))
	return _eye_point


## FirstPersonBody shows whatever Mesh_0 has: another body, or one with a limb cut off.
func _sync_first_person_body() -> void:
	if _fp_body.mesh != _body.mesh:
		_fp_body.mesh = _body.mesh
	# Blood stains tag the meshes there are when it is first hit (BloodStains).
	_fp_body.layers = _body.layers


## The body's skin with the head and what hangs from it shrunk onto the head
## joint, at the top of the neck.
func _folded_head_skin() -> Skin:
	var skin: Skin = _data.skin.duplicate()
	var head := _skeleton.find_bone(HEAD_BONE)
	for b in skin.get_bind_count():
		var bone := _bind_bone(skin, b)
		while bone >= 0 and bone != head:
			bone = _skeleton.get_bone_parent(bone)
		if bone == head:
			skin.set_bind_pose(b, skin.get_bind_pose(b).scaled(Vector3.ONE * FOLDED_HEAD_SCALE))
	return skin


## The skeleton bone of a skin's bind.
func _bind_bone(skin: Skin, bind: int) -> int:
	var bind_name := skin.get_bind_name(bind)
	return _skeleton.find_bone(bind_name) if bind_name != &"" else skin.get_bind_bone(bind)


## The bind of a skeleton bone in a skin, or -1.
func _bind_of(skin: Skin, bone: int) -> int:
	for b in skin.get_bind_count():
		if _bind_bone(skin, b) == bone:
			return b
	return -1


## Leaves a mesh to the shadows (first person), or gives it back to the camera.
static func _shadow_only(instance: GeometryInstance3D, enabled: bool) -> void:
	if enabled:
		# A mesh with no shadow (SHADOWLESS_SLOTS) keeps none: it hides from the camera's layers.
		if instance.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
			if not instance.has_meta(&"camera_layers"):
				instance.set_meta(&"camera_layers", instance.layers)
			instance.layers = 0
			return
		if not instance.has_meta(&"camera_cast_shadow"):
			instance.set_meta(&"camera_cast_shadow", instance.cast_shadow)
		instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	elif instance.has_meta(&"camera_layers"):
		instance.layers = instance.get_meta(&"camera_layers")
		instance.remove_meta(&"camera_layers")
	elif instance.has_meta(&"camera_cast_shadow"):
		instance.cast_shadow = instance.get_meta(&"camera_cast_shadow")
		instance.remove_meta(&"camera_cast_shadow")


## Whether some armour is still being fitted, or the hair tucked under it.
func is_dressing() -> bool:
	return not _refining and (not _fitting.is_empty() or _hair_task >= 0 or _hair_dirty)


## Whether some piece worn still has its rough fit (draft_first).
func is_draft() -> bool:
	return _refining or _fitted.values().any(func(fit: Dictionary) -> bool:
		return fit.version == _body_version and fit.get("draft", false))


## Fits again, all the way, what has a rough fit; it stays on show until the good one replaces it.
func refine() -> void:
	draft_first = false
	if _refining or is_dressing() or not is_draft():
		return
	_refining = true
	for item in _dressed:
		if not is_instance_valid(item):
			continue
		for instance in _armour_meshes(item):
			var source: ArrayMesh = instance.get_meta(&"armor_source")
			var fitted: Dictionary = _fitted.get(source, {})
			if fitted.get("draft", false) and fitted.version == _body_version and not _fitting.has(source):
				_start_fit(item, instance, source, false)


## Only for a model about to be freed. Both worker functions are static and operate
## on their own data. Keep their contexts alive until the caller reaps each task,
## so deleting the model need not wait for an unfinished fit or hair tuck.
func detach_fits_for_disposal() -> Dictionary:
	set_process(false)
	var tasks := _task_contexts
	_task_contexts = {}
	_fitting.clear()
	_stale_tasks.clear()
	if _hair_task >= 0:
		tasks[_hair_task] = _hair_job
		_hair_task = -1
		_hair_job = {}
	_hair_dirty = false
	return tasks


## The clothes already fitted to this body, for another model of the same person (adopt_fits()).
func share_fits() -> Dictionary:
	var fits := {}
	for source in _fitted:
		if _fitted[source].version == _body_version:
			fits[source] = _fitted[source]
	return {weights = _applied_weights, sex = _applied_sex, fits = fits}


## Takes another model's fits (share_fits()) so dress() need not work them out again; after
## apply() and before dressing. Nothing if the bodies differ.
func adopt_fits(shared: Dictionary) -> void:
	if shared.is_empty() or shared.sex != _applied_sex or shared.weights != _applied_weights:
		return
	for source in shared.fits:
		var fit: Dictionary = shared.fits[source]
		_fitted[source] = {version = _body_version, mesh = fit.mesh, points = fit.points, draft = fit.get("draft", false)}


func _refit_dressed() -> void:
	_fit_context = null
	_update_skirt_swing()
	_update_pelt_swing()
	_update_cloak_swing()
	# Sin filter: una prenda liberada no entra en un parámetro tipado.
	for i in range(_dressed.size() - 1, -1, -1):
		if not is_instance_valid(_dressed[i]) or not _skeleton.is_ancestor_of(_dressed[i]):
			_dressed.remove_at(i)
	for item in _covering.keys():
		if not _dressed.has(item):
			_covering.erase(item)
	for item in _dressed:
		_fit(item)
	_update_skin_cover()
	_update_tights()


func _hair_changed() -> void:
	_hair_dirty = true
	_hair_version += 1
	set_process(true)


func _fit(item: Node) -> void:
	for instance in _armour_meshes(item):
		instance.lod_bias = _body.lod_bias
		if not instance.has_meta(&"armor_source"):
			instance.set_meta(&"armor_source", instance.mesh)
		var source: ArrayMesh = instance.get_meta(&"armor_source")
		var fitted: Dictionary = _fitted.get(source, {})
		if fitted.get("version", -1) == _body_version:
			instance.mesh = fitted.mesh
			continue
		if instance.visible:
			instance.visible = false
			instance.set_meta(&"armor_hidden", true)
		if _shown_version != _body_version:
			_veil(true)
		var running: Dictionary = _fitting.get(source, {})
		if running.get("version", -1) == _body_version:
			continue
		_start_fit(item, instance, source, draft_first)


## Starts fitting `source`, worn by `instance` of `item`, on a worker thread.
func _start_fit(item: Node, instance: MeshInstance3D, source: ArrayMesh, draft: bool) -> void:
	var running: Dictionary = _fitting.get(source, {})
	var surfaces := ArmorFit.source(source)
	var binds: Array[Transform3D] = []
	for b in instance.skin.get_bind_count():
		binds.append(instance.skin.get_bind_pose(b))
	var bones := BodyMeasurements.bind_bones(instance.skin, _skeleton)
	var context := _context()
	var bare := _bare_bones(item, instance)
	var built := {}
	var rigid := source.has_meta(&"rigid_fit") and bool(source.get_meta(&"rigid_fit"))
	var task := WorkerThreadPool.add_task(_fit_and_build.bind(context, surfaces, binds, bones, bare, rigid,
			source.resource_name, built, draft), false, "Armour fit")
	_task_contexts[task] = context
	if running.has("task"):
		_stale_tasks.append(running.task)
	_fitting[source] = {task = task, version = _body_version, surfaces = surfaces, built = built, draft = draft}
	set_process(true)


## In a worker thread: fits `surfaces` (ArmorFit.fit) and builds the fitted mesh into `built`.mesh,
## so the main thread only hands it over.
static func _fit_and_build(context: ArmorFit, surfaces: Array[Dictionary], binds: Array[Transform3D],
		bones: PackedInt32Array, bare: PackedByteArray, rigid: bool, mesh_name: String, built: Dictionary,
		draft := false) -> void:
	if _closing:
		return
	context.fit(surfaces, binds, bones, bare, rigid, draft)
	if surfaces.all(func(surface: Dictionary) -> bool: return surface.has("points")):
		built.mesh = ArmorFit.build(surfaces, mesh_name)


## The bones whose skin a piece is not pushed off (ArmorFit.fit()'s `bare`):
## a cloak's arms, which move under it, and a closed glove's hand, whose
## skin it hides (_update_skin_cover()); empty for the rest.
func _bare_bones(item: Node, instance: MeshInstance3D) -> PackedByteArray:
	var parts: Array[String] = []
	if CloakBones.uses(instance.skin):
		parts = ["Arm", "Hand"]
	elif "item_data" in item and item.item_data != null and item.item_data.covers_hands:
		parts = ["Hand"]
	var bare := PackedByteArray()
	if parts.is_empty():
		return bare
	bare.resize(_skeleton.get_bone_count())
	for bone in _skeleton.get_bone_count():
		var name := String(_skeleton.get_bone_name(bone))
		if parts.any(func(part: String) -> bool: return name.contains(part)):
			bare[bone] = 1
	return bare


## Picks up the fits that are done and hands their meshes to the armour,
## then tucks the hair under what covers it, then shows the pieces.
func _process(_delta: float) -> void:
	var t0 := Time.get_ticks_usec()
	_pick_up_fits()
	DebugStats.report_cost(&"rig:ajuste", Time.get_ticks_usec() - t0)


func _pick_up_fits() -> void:
	_stale_tasks = _stale_tasks.filter(func(task: int) -> bool:
			if not WorkerThreadPool.is_task_completed(task):
				return true
			WorkerThreadPool.wait_for_task_completion(task)
			_task_contexts.erase(task)
			return false)
	for source: ArrayMesh in _fitting.keys():
		var running: Dictionary = _fitting[source]
		if not WorkerThreadPool.is_task_completed(running.task):
			continue
		WorkerThreadPool.wait_for_task_completion(running.task)
		_task_contexts.erase(running.task)
		_fitting.erase(source)
		if running.version != _body_version:
			continue
		if running.surfaces.any(func(surface: Dictionary) -> bool: return not surface.has("points")):
			push_warning("CharacterAppearanceRig: the fit of '%s' failed" % source.resource_name)
			continue
		var mesh: ArrayMesh = running.built.get("mesh")
		if mesh == null:
			mesh = ArmorFit.build(running.surfaces, source.resource_name)
		# Its points at rest, for tucking the hair under it.
		var points := PackedVector3Array()
		for surface in running.surfaces:
			points.append_array(surface.points)
		_fitted[source] = {version = running.version, mesh = mesh, points = points, draft = running.get("draft", false)}
		for item in _dressed:
			if not is_instance_valid(item):
				continue
			for instance in _armour_meshes(item):
				if instance.has_meta(&"armor_source") and instance.get_meta(&"armor_source") == source:
					instance.mesh = mesh
					if _covering.has(item):
						_hair_changed()
	if _fitting.is_empty():
		if _hair_task >= 0 and WorkerThreadPool.is_task_completed(_hair_task):
			WorkerThreadPool.wait_for_task_completion(_hair_task)
			_hair_task = -1
			if _hair_job.version == _hair_version:
				for slot in _hair_job.slots:
					var instance: MeshInstance3D = _slots[slot].instance
					instance.mesh = ArmorFit.build(_hair_job.slots[slot], _slots[slot].mesh.resource_name)
		if _hair_dirty and _hair_task < 0:
			_tuck_hair()
		if _hair_task < 0 and not _hair_dirty:
			_reveal()
	if _fitting.is_empty() and _stale_tasks.is_empty() and _hair_task < 0 and not _hair_dirty:
		_refining = false
		set_process(false)
		# refine() was asked for while the rough fits still ran.
		if not draft_first:
			refine()


## Starts tucking the hair and beard under the covering pieces, or lets them
## out when there are none.
func _tuck_hair() -> void:
	_hair_dirty = false
	var cover := PackedVector3Array()
	for item in _covering.keys():
		if not is_instance_valid(item) or not _skeleton.is_ancestor_of(item):
			continue
		for instance in _armour_meshes(item):
			var fitted: Dictionary = _fitted.get(instance.get_meta(&"armor_source") if instance.has_meta(&"armor_source") else null, {})
			if fitted.get("version", -1) != _body_version:
				continue
			cover.append_array(fitted.points)
	var slots := {}
	for slot in HAIR_SLOTS:
		var state: Dictionary = _slots[slot]
		if state.mesh == null or not state.instance.visible:
			continue
		if cover.is_empty():
			state.instance.mesh = state.mesh
		else:
			slots[slot] = ArmorFit.source(state.mesh)
	if slots.is_empty():
		return
	var context := _context()
	var head := _skeleton.find_bone(HEAD_BONE)
	var span := context.body.spans[head]
	var middle := context.body.section_at(head, 0.5)
	var centre := context.body_globals[head] * Vector3((middle[0] + middle[1]) * 0.5, (span.x + span.y) * 0.5,
			(middle[2] + middle[3]) * 0.5)
	# The hair's skin holds the body's binds and the hair bones' after them.
	var skin: Skin = _slots[&"hair"].get("skin", _data.skin)
	var binds: Array[Transform3D] = []
	for b in skin.get_bind_count():
		binds.append(skin.get_bind_pose(b))
	_hair_job = {version = _hair_version, slots = slots}
	_hair_task = WorkerThreadPool.add_task(_tuck.bind(slots, cover, centre, context.body_globals[head].basis,
			_body_globals(), context.units, binds, BodyMeasurements.bind_bones(skin, _skeleton)),
			false, "Hair tuck")


static func _tuck(slots: Dictionary, cover: PackedVector3Array, centre: Vector3, head_basis: Basis,
		globals: Array[Transform3D], units: float, binds: Array[Transform3D], bones: PackedInt32Array) -> void:
	var tuck := HairTuck.new(cover, centre, head_basis, globals, units)
	for slot in slots:
		for surface in slots[slot]:
			tuck.tuck(surface.arrays, binds, bones)


## Hides the whole model until everything put on is fitted (see veil_until_dressed()).
func veil_until_dressed() -> void:
	if is_dressing():
		_veil(true)


## The body without anything to fit counts as shown as it is.
func _mark_shown() -> void:
	if not is_dressing():
		_shown_version = _body_version


## Hides or shows everything under the armature (body, hair, clothes, what is held) without
## touching each mesh's own `visible`, which says what is worn.
func _veil(enabled: bool) -> void:
	if enabled == _veiled or _armature == null:
		return
	_veiled = enabled
	_armature.visible = not enabled


## Shows the pieces hidden while they were fitted.
func _reveal() -> void:
	_shown_version = _body_version
	_veil(false)
	for item in _dressed:
		if not is_instance_valid(item):
			continue
		for instance in _armour_meshes(item):
			if instance.get_meta(&"armor_hidden", false):
				instance.visible = true
				instance.remove_meta(&"armor_hidden")
	_update_skin_cover()


## A height on the skin (player skin space, metres) in the tights mask's units.
static func tights_value(height: float) -> float:
	return clampf(inverse_lerp(TIGHTS_HEIGHTS.x, TIGHTS_HEIGHTS.y, height), 0.0, 1.0) * TIGHTS_TOP


## A leg piece with tights (its mesh's "tights" meta: colour, hem and waist,
## from tools/character/bake_meshy_armor.gd) dresses the skin in them
## between those heights, and the genitals in their colour.
func _update_tights() -> void:
	var tights := {}
	for item in _dressed:
		if not is_instance_valid(item) or not _skeleton.is_ancestor_of(item):
			continue
		for instance in _armour_meshes(item):
			var source: Mesh = instance.get_meta(&"armor_source", instance.mesh)
			if source != null and source.has_meta(&"tights"):
				tights = source.get_meta(&"tights")
	_skin_material.set_shader_parameter(&"use_tights", not tights.is_empty())
	var genitals: MeshInstance3D = _slots[&"genitals"].instance
	if tights.is_empty():
		genitals.material_overlay = null
		return
	_skin_material.set_shader_parameter(&"tights_range",
			Vector2(tights_value(tights.hem), tights_value(tights.waist)))
	_skin_material.set_shader_parameter(&"tights_color", tights.color)
	var cloth := StandardMaterial3D.new()
	cloth.albedo_color = tights.color
	cloth.roughness = 0.9
	genitals.material_overlay = cloth


## Once their mesh is shown, closed gloves replace the skin inside their fingers and a cuirass dresses
## the skin under it in its undershirt.
func _update_skin_cover() -> void:
	var covered := false
	var shirt := Color.TRANSPARENT
	for item in _dressed:
		if not is_instance_valid(item) or not _skeleton.is_ancestor_of(item) or not ("item_data" in item):
			continue
		var data: ItemData = item.item_data
		if data == null or not item is MeshInstance3D or not item.visible:
			continue
		covered = covered or data.covers_hands
		if data.undershirt.a > 0.0:
			shirt = data.undershirt
	_skin_material.set_shader_parameter(&"covers_hands", covered)
	_skin_material.set_shader_parameter(&"use_shirt", shirt.a > 0.0)
	_skin_material.set_shader_parameter(&"shirt_color", shirt)


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and (not _task_contexts.is_empty() or _hair_task >= 0):
		_leave_to_reaper(detach_fits_for_disposal())


## Freeing a model that is still being fitted must not wait for its tasks: behind a queue of
## other people's clothes that froze the game for seconds. They are waited for once done
## (_reap_orphans()), and here only when the game is closing or off the main thread.
static func _leave_to_reaper(tasks: Dictionary) -> void:
	var tree := Engine.get_main_loop() as SceneTree
	var main := OS.get_thread_caller_id() == OS.get_main_thread_id()
	if not main or tree == null or tree.root == null or not tree.root.is_inside_tree():
		_closing = _closing or main
		for task: int in tasks:
			WorkerThreadPool.wait_for_task_completion(task)
		return
	_orphans.merge(tasks)
	if not tree.process_frame.is_connected(_reap_orphans):
		tree.process_frame.connect(_reap_orphans)
	if not tree.root.tree_exiting.is_connected(_drain_orphans):
		tree.root.tree_exiting.connect(_drain_orphans)


## The game closes: what the tasks hold must go before the renderer does.
static func _drain_orphans() -> void:
	_closing = true
	for task: int in _orphans:
		WorkerThreadPool.wait_for_task_completion(task)
	_orphans.clear()


static func _reap_orphans() -> void:
	for task: int in _orphans.keys():
		if WorkerThreadPool.is_task_completed(task):
			WorkerThreadPool.wait_for_task_completion(task)
			_orphans.erase(task)
	if _orphans.is_empty():
		(Engine.get_main_loop() as SceneTree).process_frame.disconnect(_reap_orphans)


## The skinned meshes of an armour piece.
func _armour_meshes(item: Node) -> Array[MeshInstance3D]:
	var result: Array[MeshInstance3D] = []
	var nodes: Array[Node] = [item]
	nodes.append_array(item.find_children("*", "MeshInstance3D", true, false))
	for node in nodes:
		var instance := node as MeshInstance3D
		if instance != null and instance.skin != null and (instance.mesh != null or instance.has_meta(&"armor_source")):
			result.append(instance)
	return result


## What the armour is fitted with for the current body.
func _context() -> ArmorFit:
	if _fit_context != null:
		return _fit_context
	if _reference == null:
		_reference = load(BodyMeasurements.REFERENCE)
	var context := ArmorFit.new()
	context.reference = _reference
	context.reference_globals = BodyMeasurements.rest_globals(_skeleton)
	context.body = measurements()
	context.body_globals = _body_globals()
	context.units = 1.0 / (_armature.transform * _skeleton.transform).basis.get_scale().x
	for bone in _skeleton.get_bone_count():
		context.parents.append(_skeleton.get_bone_parent(bone))
	# The skin it must clear: the body and the genitals, which sit on it.
	var mesh: ArrayMesh = _shape.body_baked() if live else _body.mesh
	var skin_meshes := [[mesh, _data.skin]]
	var genitals: MeshInstance3D = _slots[&"genitals"].instance
	if genitals.visible and genitals.mesh != null:
		skin_meshes.append([genitals.mesh, _data.skin])
	context.surface = ArmorFit.body_surface(skin_meshes, _skeleton, context.body_globals, context.units)
	_fit_context = context
	return context


## The skin a hair or beard proxy covers (its "cover" texture), or null.
func _cover(part: StringName) -> Texture2D:
	if part == &"":
		return null
	var proxy: HumanProxyData = load(PROXY_PATH % part)
	return load(proxy.textures.cover) if proxy != null and proxy.textures.has("cover") else null


## Every bone at rest in skeleton space, with the body's joints.
func _body_globals() -> Array[Transform3D]:
	return BodyMeasurements.rest_globals(_skeleton, _proportions.bone_offsets)


func _apply_skin_material(appearance: CharacterAppearance, sex: StringName, hair_style: Dictionary,
		beard_part: StringName, shader: Dictionary) -> void:
	var skin_id: StringName = appearance.get_value(AppearanceCatalog.SKIN)
	var skin: Dictionary = _data.skins.get(skin_id, _data.skins.values()[0])
	var m := _skin_material
	m.set_shader_parameter(&"albedo_texture", load(skin.texture))
	m.set_shader_parameter(&"texture_tone", skin.tone)
	m.set_shader_parameter(&"normal_texture", load(_data.normal_maps.get(sex, _data.normal_maps.values()[0])))
	m.set_shader_parameter(&"hair_color", appearance.get_value(&"hair_color"))
	# Under a haircut the scalp shows roots, so gaps and the hairline blend:
	# the ones the style covers (its "cover" texture), or else the scalp mask.
	var haircut: bool = hair_style.get("part", &"") != &""
	var cover := _cover(hair_style.get("part", &""))
	var beard_cover := _cover(beard_part)
	m.set_shader_parameter(&"use_hair_cover", cover != null)
	m.set_shader_parameter(&"hair_cover_texture", cover)
	m.set_shader_parameter(&"use_beard_cover", beard_cover != null)
	m.set_shader_parameter(&"beard_cover_texture", beard_cover)
	m.set_shader_parameter(&"hair_gray", shader.get(&"gray", 0.0))
	var scalp: float = hair_style.get("scalp", UNDER_HAIR_SCALP if haircut else 0.0)
	m.set_shader_parameter(&"scalp_hair", 0.0 if cover != null else scalp)
	m.set_shader_parameter(&"scalp_spread", 1.0 if haircut and cover == null else 0.0)
	if sex != &"male":
		m.set_shader_parameter(&"stubble", 0.0)
	m.set_shader_parameter(&"male_pattern", 1.0 if sex == &"male" else 0.0)
	# Muscle brings out the relief; fat hides it.
	var muscle := AppearanceCatalog.find(&"muscle").target_value(appearance.get_value(&"muscle"))
	var weight := AppearanceCatalog.find(&"body_weight").target_value(appearance.get_value(&"body_weight"))
	var relief: float = shader.get(&"definition", 1.0) * (1.0 + 0.6 * maxf(muscle, 0.0) - 0.3 * maxf(-muscle, 0.0)) \
			* (1.0 - 0.5 * maxf(weight, 0.0))
	for option in AppearanceCatalog.all_options():
		if option.material != &"skin" or not option.shader_param:
			continue
		if option.kind == AppearanceOption.Kind.COLOR:
			m.set_shader_parameter(option.shader_param, appearance.get_value(option.id))
		elif option.kind == AppearanceOption.Kind.SLIDER:
			m.set_shader_parameter(option.shader_param, shader[option.shader_param])
	m.set_shader_parameter(&"definition", relief)


## Shows `part` in `slot` (an empty part hides it), refitted to the body.
func _show(slot: StringName, part: StringName, geometry_changed: bool) -> void:
	var state: Dictionary = _slots[slot]
	var instance: MeshInstance3D = state.instance
	if part == &"":
		instance.visible = false
		state.part = &""
		return
	var changed_part: bool = state.part != part
	if changed_part:
		var proxy: HumanProxyData = load(PROXY_PATH % part)
		state.part = part
		state.proxy = proxy
		state.material = _material_for(proxy)
		instance.material_override = state.material
	if changed_part or geometry_changed or not instance.visible:
		state.mesh = _shape.proxy_mesh(state.proxy, state.mesh)
		if slot == &"hair":
			_rig_hair(state)
		instance.mesh = state.mesh
	instance.skin = state.get("skin", _data.skin)
	instance.visible = true


func _material_for(proxy: HumanProxyData) -> Material:
	if proxy.kind == HumanProxyData.Kind.GENITALS:
		return _skin_material
	var material := _copy_of(load(MATERIALS[proxy.kind]))
	if material.next_pass != null:
		material.next_pass = _copy_of(material.next_pass)
	if material is StandardMaterial3D:
		if proxy.textures.has("albedo"):
			material.albedo_texture = load(proxy.textures.albedo)
		return material
	var beard := proxy.kind == HumanProxyData.Kind.BEARD
	# A beard lies within the scalp hair's occlusion depth: only its roots darken.
	var params := {&"texture_tone": proxy.tone, &"strand_axis": proxy.strand_axis,
			&"skin_normals": beard, &"occlusion_depth": BEARD_OCCLUSION_DEPTH if beard else HAIR_OCCLUSION_DEPTH,
			&"texture_contrast": BEARD_TEXTURE_CONTRAST if beard else 1.0}
	if proxy.textures.has("albedo"):
		params[&"albedo_texture"] = load(proxy.textures.albedo)
	if proxy.textures.has("normal"):
		params[&"normal_texture"] = load(proxy.textures.normal)
		params[&"use_normal"] = true
	for param in params:
		_set_material_param(material, param, params[param])
	return material


func _set_param(slot: StringName, param: StringName, value: Variant) -> void:
	_set_material_param(_slots[slot].material, param, value)


## Sets a uniform on a shader material and its further passes.
static func _set_material_param(material: Material, param: StringName, value: Variant) -> void:
	while material != null:
		if material is ShaderMaterial:
			material.set_shader_parameter(param, value)
		material = material.next_pass


func _setup() -> bool:
	if _skeleton != null:
		return true
	var model := get_parent()
	_armature = model.get_node_or_null("Armature") as Node3D
	_skeleton = model.get_node_or_null("Armature/Skeleton3D") as Skeleton3D
	_body = model.get_node_or_null("Armature/Skeleton3D/Mesh_0") as MeshInstance3D
	if _armature == null or _skeleton == null or _body == null:
		push_error("CharacterAppearanceRig: '%s' has no Armature/Skeleton3D/Mesh_0" % model.name)
		_skeleton = null
		return false
	_data = load(BODY_DATA)
	_shape = HumanShape.new(_data)
	_skin_material = _copy_of(load(SKIN_MATERIAL))
	_body.material_override = _skin_material
	# The LODs' error (MeshLods) is in the meshes' metres and the renderer scales it by the
	# instance, which carries the armature's 0.01: the bias undoes it. Live (the creation screen),
	# always the full mesh.
	_body.lod_bias = LIVE_LOD_BIAS if live \
			else 1.0 / (_armature.transform * _skeleton.transform).basis.get_scale().x
	_bone_indices.resize(_data.bone_names.size())
	_parents.resize(_data.bone_names.size())
	_rest_origins.resize(_data.bone_names.size())
	for b in _data.bone_names.size():
		var bone := _skeleton.find_bone(_data.bone_names[b])
		_bone_indices[b] = bone
		_rest_origins[b] = _skeleton.get_bone_rest(bone).origin if bone >= 0 else Vector3.ZERO
		var parent := _skeleton.get_bone_parent(bone) if bone >= 0 else -1
		_parents[b] = _data.bone_names.find(_skeleton.get_bone_name(parent)) if parent >= 0 else -1
	_proportions = BodyProportions.new()
	_proportions.name = "BodyProportions"
	_skeleton.add_child(_proportions)
	_skeleton.move_child(_proportions, 0)
	_blink = HumanBlink.new()
	_blink.name = "HumanBlink"
	add_child(_blink)
	_slots[&"body"] = {instance = _body}
	for slot in SLOTS:
		var instance := MeshInstance3D.new()
		instance.name = "Human" + String(slot).capitalize()
		instance.visible = false
		# Ojos, pelo, dientes...: no llegan a ningún miembro que se pueda cercenar (Dismemberment).
		instance.set_meta(&"no_dismember", true)
		if slot in SHADOWLESS_SLOTS:
			instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_skeleton.add_child(instance)
		instance.skeleton = instance.get_path_to(_skeleton)
		instance.lod_bias = _body.lod_bias
		_slots[slot] = {instance = instance, part = &"", proxy = null, material = null, mesh = null}
	return true
