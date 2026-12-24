class_name PlayerOffhand
extends CombatPart

## Lo que lleva en la mano secundaria (ranura OFFHAND): escudo o antorcha.

var shield: Node3D = null
var shield_data: ItemData = null
## El anclaje de la espalda, donde va el escudo cuando no está en el brazo.
var shield_carry: WeaponCarry
## Antorcha en la mano izquierda (attach_torch).
var torch: Node3D = null


## El escudo va en el brazo izquierdo: sin él, ni se lleva ni para nada.
func has_arm() -> bool:
	return _combat.body_damage == null or not _combat.body_damage.is_severed(&"left_arm")


## Escudo en la mano secundaria (ranura OFFHAND): antebrazo izquierdo o transporte en la espalda.
func attach_shield(node: Node3D, data: ItemData) -> void:
	detach_shield()
	shield = node
	shield_data = data
	node.top_level = true
	_combat.add_child(node)
	shield_carry = WeaponCarry.create(_combat.pose.skeleton(), data)
	refit_shield_carry()
	refresh()


func detach_shield() -> Node3D:
	var node := shield
	shield = null
	shield_data = null
	if _combat.pose != null:
		_combat.pose.shield_on = false
	_combat.guarding.drop_if_bare()
	if node != null and is_instance_valid(node) and node.get_parent() != null:
		node.get_parent().remove_child(node)
	if shield_carry != null:
		shield_carry.queue_free()
		shield_carry = null
	return node


## El anclaje de la espalda, a la talla del cuerpo.
func refit_shield_carry() -> void:
	if shield_carry != null:
		shield_carry.fit_to_body(_player.appearance_rig)


## Fuera de la vista: el escudo va con la pose, y el muñeco de trapo no la sigue.
func hide_shield() -> void:
	if shield != null and is_instance_valid(shield):
		shield.visible = false
		_combat.pose.shield_on = false


## Antorcha en la mano izquierda (ranura OFFHAND), con un arma o el martillo en la derecha. Cuelga
## del hueso como en la derecha, con su colocación reflejada: el rig refleja el eje X de los huesos
## del lado izquierdo (como LEFT_GRIP). Se ve cuando se vería el escudo.
func attach_torch(node: Node3D) -> void:
	detach_torch()
	torch = node
	node.transform = Transform3D.FLIP_X * node.transform * Transform3D.FLIP_X
	_combat.held.left_attachment.add_child(node)
	_combat.pose.hold_torch("Left", node)
	refresh()


func detach_torch() -> Node3D:
	var node := torch
	torch = null
	_combat.pose.drop_torch("Left")
	if node != null and is_instance_valid(node) and node.get_parent() != null:
		# Un arranque diferido del loop no debe sonar después de sacar la antorcha del árbol.
		for audio in node.find_children("*", "", true, false):
			if audio is EntityAudio:
				audio.set_loop_active(false)
		node.get_parent().remove_child(node)
	return node


## Lleva la antorcha en la izquierda y a la vista (el brazo la sostiene en alto).
func holds_torch() -> bool:
	return torch != null and is_instance_valid(torch) and torch.visible


## Con la izquierda libre, escudo al brazo y antorcha visible. Con ambas manos ocupadas o
## guardadas, el escudo va a su anclaje de espalda y no interviene en la guardia. De muerto se
## oculta: el muñeco de trapo no sigue la pose del antebrazo.
func refresh() -> void:
	if _combat.pose == null:
		return
	var data := _combat.weapon()
	var free_hand := data == null or not (data.is_left_handed() or data.two_handed)
	var shown := free_hand and has_arm() and (_combat.cripple == null or not _combat.cripple.active())
	if torch != null and is_instance_valid(torch) and torch.visible != shown:
		torch.visible = shown
		# Escondida, su fuego tampoco suena.
		for node in torch.find_children("*", "", true, false):
			if node is EntityAudio:
				node.set_loop_active(shown)
	if shield == null or not is_instance_valid(shield):
		return
	var in_hand := shown and (_player.loadout == null or _player.loadout.hands_ready)
	if in_hand:
		if shield.get_parent() != _combat:
			shield.get_parent().remove_child(shield)
			_combat.add_child(shield)
		shield.top_level = true
	elif shield_carry != null and shield.get_parent() != shield_carry:
		shield_carry.carry(shield)
	shield.visible = _combat.state != PlayerCombat.State.DEAD and (in_hand or shield_carry != null)
	_combat.pose.shield_on = in_hand and _combat.state != PlayerCombat.State.DEAD
