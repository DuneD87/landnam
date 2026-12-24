class_name FirstPersonBody
extends RefCounted

## El cuerpo en primera persona: lo encara a la vista, lo gira cuando la mirada se aparta y lo esconde al
## rodar.

## Lo que se aparta la mirada del frente del cuerpo, quieto, antes de que este se gire (ver turn_in_place).
const TURN_START := deg_to_rad(50.0)
## Lo que tarda el cuerpo en encararse a la vista, o en dejar de hacerlo (s).
const SQUARE_BLEND := 0.15
## Lo más que se aparta la vista del frente del cuerpo. Si el cuerpo puede girar
## se le arrastra; si no, se para el ratón (ver keep_view_in_front). Más allá, la cámara en la
## cabeza vería la espalda.
const VIEW_GAP := deg_to_rad(90.0)

## Si se está girando sobre el sitio.
var _turning := false
## Encara el cuerpo a la vista; se hace al entrar en primera persona la primera vez.
var _square: FirstPersonSquare
## Rodando: lo que se ha quitado de la vista (ver hide_body), con
## cómo daba sombra cada pieza (-1: visible y sin sombra).
var _hidden := {}
var _body_hidden := false
var _player: PlayerController


func _init(player: PlayerController) -> void:
	_player = player


## En primera persona la cámara ve el cuerpo sin cabeza (CharacterAppearanceRig) y el tronco sigue
## más a la mirada (LookAtIK), para que brazos y arma suban y bajen con ella.
func on_view_changed(enabled: bool) -> void:
	_turning = false
	# Antes que el rig, que también cambia cómo da sombra la ropa y esconde el cuerpo sin cabeza.
	hide_body(false)
	if _player.appearance_rig != null:
		_player.appearance_rig.set_first_person(enabled)
	var skeleton: Skeleton3D = _player.player_model.get_node("Armature/Skeleton3D")
	var look_ik := skeleton.get_node_or_null("LookAtIK") as LookAtIK
	if look_ik != null:
		look_ik.first_person = enabled
	if enabled and _square == null:
		_square = FirstPersonSquare.new()
		_square.name = "FirstPersonSquare"
		_square.frame_node = _player.player_model
		skeleton.add_child(_square)
		# Antes de FootIK, que apoya los pies donde queden, y de LookAtIK, que luego tuerce el
		# tronco hacia la mirada.
		var foot_ik := skeleton.get_node_or_null("FootIK")
		if foot_ik != null:
			skeleton.move_child(_square, foot_ik.get_index())
	if _square != null:
		_square.influence = 0.0
		_square.active = false


## Primera persona, rodando (CameraController._follow_roll): la cámara no ve el cuerpo, la ropa ni
## lo que lleva en las manos, que darían vueltas a su alrededor; la sombra sigue. Lo que ya solo da
## sombra (la cabeza, el cuerpo entero) no se toca, y lo que no da sombra se esconde.
func hide_body(hidden: bool) -> void:
	if hidden == _body_hidden:
		return
	_body_hidden = hidden
	if hidden:
		for root: Node in [_player.player_model, _player.combat]:
			for node in root.find_children("*", "GeometryInstance3D", true, false):
				var piece := node as GeometryInstance3D
				if not piece.is_visible_in_tree() \
						or piece.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY:
					continue
				if piece.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
					_hidden[piece] = -1
					piece.visible = false
				else:
					_hidden[piece] = piece.cast_shadow
					piece.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		return
	for piece in _hidden.keys():
		if not is_instance_valid(piece):
			continue
		var mode: int = _hidden[piece]
		if mode < 0:
			piece.visible = true
		else:
			piece.cast_shadow = mode
	_hidden.clear()


## Primera persona: el cuerpo se encara a la vista mientras la pose es la de la animación (quieto,
## andando, golpeando, en guardia). Rodando la línea de los hombros da la vuelta, y apuntando,
## tambaleándose o muerto manda CombatPose, HitReact o el ragdoll.
func update_square(delta: float) -> void:
	if _square == null:
		return
	var on := _player.camera_controller.first_person and _player.combat.state in [PlayerCombat.State.IDLE,
			PlayerCombat.State.ATTACK, PlayerCombat.State.GUARD]
	_square.influence = move_toward(_square.influence, 1.0 if on else 0.0, delta / SQUARE_BLEND)
	_square.active = _square.influence > 0.0


## Primera persona: que la vista no se aparte más de VIEW_GAP del frente del cuerpo. En pleno
## golpe, tambaleándose o muerto el cuerpo va a lo suyo y se para el ratón (trepando, también:
## ver update_normal_movement); si no, el cuerpo se arrastra con la vista (un giro brusco del
## ratón le saca ventaja a turn_in_place). Rodando no se toca: la voltereta se gira de golpe
## hacia donde rueda, también hacia atrás.
func keep_view_in_front() -> void:
	var locked := _player.combat.state in [PlayerCombat.State.ATTACK, PlayerCombat.State.STAGGER,
			PlayerCombat.State.DEAD]
	_player.camera_controller.fp_yaw_limit = VIEW_GAP if locked else INF
	if locked or _player.combat.state == PlayerCombat.State.DODGE or not _player.camera_controller.first_person:
		return
	var view := _player.project_on_gravity_plane(-_player.camera.global_transform.basis.z)
	var forward := _player.project_on_gravity_plane(_player.global_transform.basis.z)
	if view == Vector3.ZERO or forward == Vector3.ZERO:
		return
	var up := -_player.gravity_direction.normalized()
	var angle := atan2(up.dot(forward.cross(view)), forward.dot(view))
	var excess := angle - clampf(angle, -VIEW_GAP, VIEW_GAP)
	if excess != 0.0:
		_player.global_basis = Basis(up, excess) * _player.global_basis
		_player.orthonormalize()


## Primera persona, quieto: el cuerpo se queda donde está hasta que la mirada se aparta
## TURN_START de su frente, y entonces se gira hasta ponerse de cara (LookAtIK cubre lo de
## en medio). Si no, mirando atrás la cámara vería el cuerpo por dentro.
func turn_in_place(delta: float) -> void:
	var target_dir := _player.project_on_gravity_plane(-_player.camera.global_transform.basis.z)
	var forward := _player.project_on_gravity_plane(_player.global_transform.basis.z)
	if target_dir == Vector3.ZERO or forward == Vector3.ZERO:
		return
	var angle := forward.angle_to(target_dir)
	if angle > TURN_START:
		_turning = true
	if _turning:
		_player.rotate_toward_direction(target_dir, delta, 8.0)
		# rotate_toward_direction se para a 5°.
		_turning = angle > deg_to_rad(6.0)
