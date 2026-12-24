class_name HeldWeapon
extends CombatPart

## El arma en la mano: de dónde cuelga y dónde se coloca cada fotograma (arco, tirachinas, lanza, muleta),
## con la flecha encajada y la aljaba.

## La escena del arma, o null sin nada en la mano.
var weapon: Node3D = null
## La flecha encajada en la cuerda.
var arrow: MeshInstance3D
var quiver: QuiverVisual = null
## El marco de agarre de la derecha: el arma va respecto a la palma, no a un dedo (los dedos se cierran
## sobre el mango). Lo coloca CombatPose al posar (right_grip_xform), y desde él barre la hoja.
var right_grip: Node3D
var left_attachment: BoneAttachment3D
var _right_attachment: BoneAttachment3D
var _left_grip: Node3D
## La rama la coloca Cripple como muleta (o el arma va escondida al arrastrarse).
var _crippled: bool = false


func setup() -> void:
	_right_attachment = _combat.skeleton.get_node("RigthHandAttachment")
	right_grip = Node3D.new()
	right_grip.name = "CombatGrip"
	right_grip.top_level = true
	_right_attachment.add_child(right_grip)
	left_attachment = BoneAttachment3D.new()
	left_attachment.name = "LeftHandAttachment"
	left_attachment.bone_name = HumanRig.LEFT_HAND_MIDDLE2
	_combat.skeleton.add_child(left_attachment)
	_left_grip = Node3D.new()
	_left_grip.name = "CombatGrip"
	_left_grip.transform = PlayerCombat.LEFT_GRIP
	left_attachment.add_child(_left_grip)
	arrow = MeshInstance3D.new()
	arrow.name = "NockedArrow"
	arrow.mesh = load("res://data/items/meshes/weapons/arrow.res")
	arrow.top_level = true
	arrow.visible = false
	arrow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_combat.add_child(arrow)


## Cuelga la escena del arma de la mano que toca. Las armas de combate van en metros sobre el
## marco de agarre, incluidas el hacha y el pico de piedra: el puño los cierra perpendiculares
## al antebrazo. Las herramientas importadas se enderezan con ToolGrip; la antorcha cuelga del hueso
## y CombatPose la lleva al puño.
func attach(node: Node3D, data: ItemData) -> void:
	detach()
	weapon = node
	if data.is_left_handed():
		_left_grip.add_child(node)
		if data.weapon_type == ItemData.WeaponType.BOW:
			quiver = QuiverVisual.new()
			quiver.name = "Quiver"
			quiver.top_level = true
			_combat.add_child(quiver)
	elif data.scene_path.begins_with("res://scenes/items/weapons/combat/") \
			or node.get_meta(&"grip_aligned", false):
		right_grip.add_child(node)
		_combat.pose.grip_right = true
	elif data.tool_type == ItemData.ToolType.AXE or data.tool_type == ItemData.ToolType.PICKAXE:
		node.transform = ToolGrip.align(node)
		right_grip.add_child(node)
		_combat.pose.grip_right = true
	else:
		_right_attachment.add_child(node)
		if data.tool_type == ItemData.ToolType.TORCH:
			_combat.pose.hold_torch("Right", node)
	if _combat.pose.grip_right:
		# El mango, centrado en el puño y con los dedos a su grosor.
		var handle := ToolGrip.measure(node, node.transform)
		_combat.pose.grip_radius = handle.z
		node.position -= Vector3(handle.x, 0.0, handle.y)
	if _combat.state == PlayerCombat.State.AIM and _combat.ranged.release_t < 0.0:
		_combat.ranged.end(true)
	_combat.guarding.drop_if_bare()
	_combat.offhand.refresh()


## Suelta el arma de la mano y la devuelve (el que llama la libera).
func detach() -> Node3D:
	_combat.input.forget()
	if _combat.state == PlayerCombat.State.AIM:
		_combat.ranged.end()
	if _combat.state == PlayerCombat.State.GUARD:
		_combat.set_state(PlayerCombat.State.IDLE)
	if _player.fishing != null:
		_player.fishing.cancel()
	var node := weapon
	weapon = null
	_combat.pose.grip_right = false
	_combat.pose.drop_torch("Right")
	arrow.visible = false
	_combat.bow.nocked = false
	if quiver != null:
		quiver.queue_free()
		quiver = null
	if node != null and is_instance_valid(node) and node.get_parent() != null:
		node.get_parent().remove_child(node)
	if _combat.state == PlayerCombat.State.ATTACK:
		_combat.strikes.end()
	_combat.offhand.refresh()
	return node


## Coloca arco/tirachinas, flecha y lanza sobre las manos ya posadas (lo llama CombatPose al
## terminar de posar, así va en el mismo fotograma que el esqueleto).
func place(p: CombatPose) -> void:
	if p.grip_right:
		right_grip.global_transform = p.right_grip_xform
	else:
		# Lo que cuelga del hueso con su escala (la antorcha) no usa el marco de agarre, pero la
		# hoja barre desde él (golpear): sin esto se quedaba donde lo dejó el último arma de
		# combate y el golpe no tocaba nada.
		right_grip.global_transform = _right_palm(p)
	var shield := _combat.offhand.shield
	if p.shield_on and shield != null and is_instance_valid(shield):
		shield.global_transform = p.shield_xform
	var data := _combat.weapon()
	_combat.blade.update_trail(data)
	if data == null or weapon == null or not is_instance_valid(weapon):
		arrow.visible = false
		return
	if _place_crippled(p):
		return
	if quiver != null:
		_place_quiver(p)
	if data.weapon_type == ItemData.WeaponType.BOW:
		place_bow(p)
		return
	arrow.visible = false
	if data.is_left_handed():
		_place_sling(p)
	elif data.throwable:
		_place_spear(p)


## El marco de agarre en el hueso, sin la pose del puño.
static func _right_palm(p: CombatPose) -> Transform3D:
	return (p.bone_world_xform(HumanRig.RIGHT_HAND_MIDDLE2) * PlayerCombat.RIGHT_GRIP).orthonormalized()


## El arma, quieta en su agarre.
func _rest() -> void:
	weapon.top_level = false
	weapon.transform = Transform3D.IDENTITY


## La aljaba a la espalda, con una flecha menos si la lleva en la mano.
func _place_quiver(p: CombatPose) -> void:
	var q := ArcheryPose.quiver_skel(p)
	var skel_xf := p.skeleton().global_transform
	quiver.global_transform = Transform3D((skel_xf.basis * q.basis).orthonormalized(), skel_xf * q.origin)
	var arrow_mode: StringName = p.bow_rig.arrow_mode if _combat.channels.uses_mixamo(&"bow") else p.archery.arrow_mode
	var in_hand := 1 if (_combat.bow.nocked or arrow_mode != &"") and _combat.state == PlayerCombat.State.AIM else 0
	quiver.set_count(_combat.ranged.ammo_count() - in_hand)


## El tirachinas, con el mango en el puño (la cruz de la horquilla, 5 cm por encima) y la goma en la
## mano que tensa.
func _place_sling(p: CombatPose) -> void:
	var visual := weapon as RangedWeaponVisual
	if _combat.pose_feed.aim_weight <= 0.02:
		_rest()
		if visual != null:
			visual.set_draw_point(null)
		return
	var up := _combat.up_axis()
	weapon.top_level = true
	var z := p.aim_dir.normalized()
	var y := (up - z * up.dot(z)).normalized()
	weapon.global_transform = Transform3D(Basis(y.cross(z), y, z), p.sling_grip + y * 0.05)
	if visual != null:
		var drawing := _combat.ranged.draw > 0.02 or _combat.state == PlayerCombat.State.AIM
		visual.set_draw_point(p.bone_world(HumanRig.RIGHT_HAND_MIDDLE1) if drawing else null)


## La lanza, agarrada por el tercio trasero como una jabalina: casi toda el asta por delante.
func _place_spear(p: CombatPose) -> void:
	var animated := _combat.channels.uses_mixamo(&"throw")
	var released := _combat.ranged.spear_released if animated else _combat.ranged.release_t >= ThrowPose.RELEASE_AT
	if _combat.pose_feed.aim_weight <= 0.02 or _combat.state != PlayerCombat.State.AIM or released:
		_rest()
		weapon.visible = not released
		return
	weapon.top_level = true
	if animated:
		# Apuntada al blanco sobre la mano alzada.
		var y := p.aim_dir.normalized()
		var x := y.cross(_combat.up_axis()).normalized()
		weapon.global_transform = Transform3D(Basis(x, y, x.cross(y)), p.bone_world(HumanRig.RIGHT_HAND) + y * 0.40)
		return
	# Cruzando la palma, como la deja ThrowPose.
	var g := p.throw.grip_xform
	var dir := -g.basis.z
	var raised := Transform3D(Basis(g.basis.x, dir, g.basis.x.cross(dir)), g.origin + dir * 0.40)
	weapon.global_transform = _right_palm(p).interpolate_with(raised, smoothstep(0.0, 0.7, p.aim_weight))


## Arrastrándose el arma no se ve; con muleta, la rama va donde la deja CombatPose. Devuelve true
## si se ha ocupado del arma.
func _place_crippled(p: CombatPose) -> bool:
	if _combat.cripple.mode == Cripple.Mode.CRAWL:
		weapon.visible = false
		arrow.visible = false
		_crippled = true
		return true
	if p.crutch > 0.5:
		weapon.visible = true
		weapon.top_level = true
		weapon.global_transform = p.crutch_xform
		arrow.visible = false
		_crippled = true
		return true
	if _crippled:
		_crippled = false
		weapon.visible = true
		_rest()
	return false


## Arco, cuerda y flecha donde los deja BowAnimRig (con animaciones) o ArcheryPose (procedural).
## El clip ya mueve la mano al subir y bajar. Solo la pose procedural necesita fundir los marcos.
func place_bow(p: CombatPose) -> void:
	var animated := _combat.channels.uses_mixamo(&"bow")
	var a: Object = p.bow_rig if animated else p.archery
	var visual := weapon as RangedWeaponVisual
	weapon.top_level = true
	p.pose_grip("Left", CombatPose.GRIP_RADIUS, 1.0)
	if p.aim_weight <= 0.001:
		weapon.global_transform = BowAnimRig.hand_world(p)
		arrow.visible = false
		if visual != null:
			visual.flex = 0.0
			visual.set_draw_point(null)
		return
	var k := smoothstep(0.0, 0.7, p.aim_weight)
	weapon.global_transform = a.bow_xform if animated else BowAnimRig.hand_world(p).interpolate_with(a.bow_xform, k)
	if visual != null:
		visual.flex = a.bow_flex
		visual.set_draw_point(a.string_point if k > 0.95 else null)
	arrow.visible = a.arrow_mode != &"" and _combat.state == PlayerCombat.State.AIM and _combat.ranged.ammo_count() > 0 and k > 0.5
	if arrow.visible:
		arrow.global_transform = a.arrow_xform
