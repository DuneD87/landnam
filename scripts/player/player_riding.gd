class_name PlayerRiding
extends Node

## Montar a caballo (docs/horses.md). E junto a un caballo ensillado (FarmAnimal.is_rideable) lo monta: el
## jugador va a su costado izquierdo y se sube (RiderPose.MOUNT: el pie en el estribo, la pierna derecha por
## encima de la grupa). En la silla sigue la zancada del caballo con el AnimationPlayer y el árbol de
## animación parado, como en el trono. Las caderas pasan por MOUNT_HIPS. Montado, el cuerpo del
## jugador no choca ni anda: cada paso de física lleva al caballo (FarmAnimal.ride_step) y pone las caderas
## del jugador sobre el asiento de la silla (FarmAnimal.seat_point, que sube y baja con el galope).
##
## El caballo va hacia donde se le lleva con WASD respecto a la cámara, como el jugador a pie, pero solo
## avanza hacia donde mira y gira poco a poco (más despacio cuanto más deprisa va): al trote por defecto, al
## paso con la tecla de andar (walk_toggle) y al galope con la de esprintar, mientras le dure el aguante. E
## lo desmonta: se baja por la izquierda, con MOUNT al revés (si ahí no cabe, salta por la derecha, detrás o
## delante), y el caballo espera ahí. Montado no se golpea, ni se usa nada, ni se trepa.
##
## El silbido (CALL_ACTION): el caballo más cercano a menos de CALL_REACH m viene corriendo y te sigue; si
## uno ya te sigue cerca (FOLLOWING_NEAR), se queda donde está.

enum Phase {NONE, MOUNTING, RIDING, DISMOUNTING}

const CALL_ACTION := &"horse_call"
## Ir hasta el costado del caballo antes de subir: a APPROACH_SPEED m/s, entre APPROACH_MIN y APPROACH_MAX s.
const APPROACH_SPEED := 2.0
const APPROACH_MIN := 0.25
const APPROACH_MAX := 0.9
## Bajarse va DISMOUNT_RATE veces más deprisa que subirse; si no se baja por la izquierda, salta en
## DISMOUNT_TIME s.
const DISMOUNT_RATE := 1.3
const DISMOUNT_BLEND := 0.12
const DISMOUNT_TIME := 0.35
## Para subir y bajar, de pie a MOUNT_SIDE m del costado izquierdo del caballo (más su radio); con el pie en
## el estribo, MOUNT_STEP_IN m más cerca.
const MOUNT_SIDE := 0.4
const MOUNT_STEP_IN := 0.2
## Las caderas en los fotogramas de en medio de RiderPose.MOUNT (de pie en el estribo, la pierna al otro
## lado), respecto al asiento, en el marco de la silla (x hacia la izquierda del caballo).
const MOUNT_HIPS: Array[Vector3] = [Vector3(0.32, 0.28, -0.05), Vector3(0.1, 0.18, 0.0)]
## Una animación por FarmAnimal.Gait. La mezcla dura lo mismo que la del caballo.
const SEATED := [RiderPose.RIDE, RiderPose.WALK, RiderPose.TROT, RiderPose.GALLOP]
## Las caderas del jinete, por encima del asiento (m).
const HIP_LIFT := 0.09
## Se baja a esto del costado del caballo (m, más su radio).
const SIDE_GAP := 0.75
## El silbido se oye hasta CALL_REACH m; el caballo que ya te sigue a menos de FOLLOWING_NEAR m se queda.
const CALL_REACH := 250.0
const FOLLOWING_NEAR := 30.0

var hud: RidingHUD
var _player: PlayerController
var _horse: FarmAnimal
var _phase := Phase.NONE
var _clock := 0.0
## Al subir, de dónde sale el cuerpo; al bajar, de dónde sale y adónde va (mundo).
var _from := Transform3D()
var _to := Transform3D()
## Las caderas del jinete en el marco del jugador, con la pose de montar puesta.
var _hips := Vector3(0.0, 0.6, 0.0)
var _tree_was_active := true
var _animator_mode := AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_IDLE
var _gait := FarmAnimal.Gait.STOP
## Por dónde va de RiderPose.MOUNT (s), lo que tarda en llegar al costado y dónde pisa al lado del caballo
## (mundo). Bajando con salto (_hop), MOUNT no se usa.
var _clip_time := 0.0
var _approach := APPROACH_MIN
var _ground := Vector3.ZERO
var _hop := false


func setup(player: PlayerController) -> void:
	_player = player
	name = "Riding"
	var layer := CanvasLayer.new()
	layer.layer = 10
	add_child(layer)
	hud = RidingHUD.new()
	layer.add_child(hud)
	hud.hide()


## Si va montado (también subiendo y bajando).
func is_active() -> bool:
	return _phase != Phase.NONE


## El caballo que monta, o null.
func horse() -> FarmAnimal:
	return _horse if _phase != Phase.NONE and is_instance_valid(_horse) else null


## La tecla de usar, para los avisos («E»).
func use_key() -> String:
	return SailingHUD._key(&"action")


# --- Subir y bajar --------------------------------------------------------------------------------

## E sobre un caballo ensillado. Falso (con un aviso) si ahora no se puede.
func mount(target: FarmAnimal) -> bool:
	var p := _player
	if _phase != Phase.NONE or target == null or not is_instance_valid(target) or not target.is_rideable() \
			or target.rider != null:
		return false
	if p.health_component.is_dead or p.free_flight_enabled or p.climb.is_active() or p.combat.is_busy() \
			or (p.throne_view != null and p.throne_view.is_busy()) or (p.resting != null and p.resting.is_open()):
		return false
	if p.movement.is_swimming or target.is_swimming():
		p.survival.notify(tr("HORSE_NOT_IN_WATER"))
		return false
	var animator := _animator()
	var model := p.player_model
	var skeleton := model.get_node_or_null("Armature/Skeleton3D") as Skeleton3D if model != null else null
	var tree := _anim_tree()
	_tree_was_active = tree != null and tree.active
	if tree != null:
		tree.active = false
	if not RiderPose.ensure(animator, model, skeleton):
		if tree != null:
			tree.active = _tree_was_active
		return false
	if p.fishing.is_active():
		p.fishing.cancel()
	_animator_mode = animator.callback_mode_process
	animator.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	animator.play(RiderPose.RIDE, 0.0)
	animator.advance(0.0)
	_hips = _hips_now(skeleton)
	animator.play(RiderPose.MOUNT, 0.0)
	animator.pause()
	_horse = target
	target.take_rider(p)
	p.collision_shape.disabled = true
	p.velocity = Vector3.ZERO
	p.movement.velocity = Vector3.ZERO
	# Lo que llevaba a pie no sigue contando montado (el ruido, el aguante del jugador).
	p.movement.is_running = false
	p.movement.is_sprinting = false
	p.movement.is_jumping = false
	p.movement.is_falling = false
	p.movement.is_brisk = false
	_from = p.global_transform
	_ground = _side_ground()
	_approach = clampf(_from.origin.distance_to(_ground) / APPROACH_SPEED, APPROACH_MIN, APPROACH_MAX)
	_clip_time = 0.0
	_pose_at(0.0)
	_gait = FarmAnimal.Gait.STOP
	_phase = Phase.MOUNTING
	return true


## E montado: se baja. Si no hay sitio a ningún lado, lo dice y sigue montado.
func dismount() -> void:
	if _phase != Phase.RIDING:
		return
	_from = _player.global_transform
	_ground = _side_ground()
	var up := -_player.gravity_direction.normalized()
	_hop = not _fits(_ground, up)
	if _hop:
		var spot: Variant = _ground_spot()
		if spot == null:
			_player.survival.notify(tr("HORSE_NO_ROOM_DOWN"))
			return
		_to = spot
		_stand_pose()
	else:
		# Si venía al galope, endereza el tronco mientras empieza a sacar la pierna.
		_animator().play(RiderPose.MOUNT, DISMOUNT_BLEND, 0.0)
		_clip_time = RiderPose.MOUNT_KEYS[RiderPose.MOUNT_KEYS.size() - 1]
	_clock = 0.0
	_phase = Phase.DISMOUNTING


## Se baja de golpe (al morir, al cargar, al volar, si el caballo ya no está): de pie junto al caballo o, si
## no hay sitio, donde está.
func release() -> void:
	if _phase == Phase.NONE:
		return
	var spot: Variant = _ground_spot() if is_instance_valid(_horse) and _horse.is_inside_tree() else null
	_stand_pose()
	if spot != null:
		_player.global_transform = spot
	_finish()


## Donde se guarda la posición del jugador montado: de pie junto al caballo (o donde está).
func save_transform() -> Transform3D:
	var spot: Variant = _ground_spot() if is_instance_valid(_horse) and _horse.is_inside_tree() else null
	return spot if spot != null else _player.global_transform


func _finish() -> void:
	_phase = Phase.NONE
	hud.hide()
	var p := _player
	p.collision_shape.disabled = false
	p.velocity = Vector3.ZERO
	p.movement.velocity = Vector3.ZERO
	p.reset_physics_interpolation()
	if is_instance_valid(_horse):
		_horse.drop_rider()
	_horse = null


## De pie otra vez: el árbol de animación vuelve a mandar.
func _stand_pose() -> void:
	var animator := _animator()
	if animator != null:
		animator.stop()
		animator.callback_mode_process = _animator_mode
	var tree := _anim_tree()
	if tree != null:
		tree.active = _tree_was_active


## De pie junto al caballo: a su izquierda, a su derecha, detrás o delante, donde haya suelo y quepa el
## jugador, mirando hacia donde mira el caballo. null si no hay sitio.
func _ground_spot() -> Variant:
	var p := _player
	var up := -p.gravity_direction.normalized()
	var forward := _horse.facing()
	forward = (forward - up * forward.dot(up)).normalized()
	if forward == Vector3.ZERO or not forward.is_finite():
		return null
	var left := up.cross(forward).normalized()
	var info: Dictionary = _horse._info
	var side := float(info.radius) + SIDE_GAP
	var ends := float(info.length) * 0.5 + SIDE_GAP
	var space := p.get_world_3d().direct_space_state
	for offset in [left * side, -left * side, -forward * ends, forward * ends]:
		var at: Vector3 = _horse.global_position + offset
		var query := PhysicsRayQueryParameters3D.create(at + up * 1.8, at - up * 3.0, PhysicsLayers.WORLD,
			[p.get_rid(), _horse.get_rid()])
		var hit := space.intersect_ray(query)
		if hit.is_empty():
			continue
		var feet: Vector3 = (hit.position as Vector3) + up * 0.05
		if _fits(feet, up):
			return Transform3D(Basis(left, up, forward), feet)
	return null


## Si el cuerpo del jugador cabe de pie en [feet].
func _fits(feet: Vector3, up: Vector3) -> bool:
	var shape_node := _player.collision_shape
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = shape_node.shape
	var lift := shape_node.position.y
	query.transform = Transform3D(Basis(Quaternion(Vector3.UP, up)), feet + up * (lift + 0.05))
	query.collision_mask = PhysicsLayers.WORLD
	query.exclude = [_player.get_rid(), _horse.get_rid()]
	return _player.get_world_3d().direct_space_state.intersect_shape(query, 1).is_empty()


# --- Montado --------------------------------------------------------------------------------------

## El paso de física del jugador montado (PlayerController._physics_step): lleva al caballo y se pone en la
## silla.
func physics_update(delta: float) -> void:
	var p := _player
	if not is_instance_valid(_horse) or not _horse.is_inside_tree() or _horse.is_queued_for_deletion() \
			or _horse.rider != p:
		_stand_pose()
		_finish()
		return
	if p.planet != null:
		p.gravity_direction = p.planet.get_gravity_direction(p.global_position)
	p.up_direction = -p.gravity_direction
	match _phase:
		Phase.MOUNTING:
			_horse.halt(delta)
			var keys := RiderPose.MOUNT_KEYS
			var end := keys[keys.size() - 1]
			# Hasta el costado, al paso que haga falta; luego, el clip a su ritmo.
			var rate := keys[1] / _approach if _clip_time < keys[1] else 1.0
			_clip_time = minf(_clip_time + delta * rate, end)
			_pose_at(_clip_time)
			p.global_transform = _mount_transform(_clip_time, true)
			if _clip_time >= end:
				_animator().play(RiderPose.RIDE, 0.0)
				p.global_transform = _saddle_transform()
				_phase = Phase.RIDING
		Phase.RIDING:
			var direction := Vector3.ZERO
			var gait := FarmAnimal.Gait.TROT
			if _can_control():
				direction = p.movement.get_input_direction(p.camera, p.gravity_direction, true)
				if Input.is_action_pressed(&"Sprint"):
					gait = FarmAnimal.Gait.GALLOP
				elif p.movement.walking:
					gait = FarmAnimal.Gait.WALK
			_gait = _horse.ride_step(direction, gait, delta)
			p.global_transform = _saddle_transform()
			_ride_pose(delta)
		Phase.DISMOUNTING:
			_horse.halt(delta)
			if _hop:
				_clock += delta
				var s := smoothstep(0.0, 1.0, clampf(_clock / DISMOUNT_TIME, 0.0, 1.0))
				p.global_transform = _from.interpolate_with(_to, s)
				if _clock >= DISMOUNT_TIME:
					p.global_transform = _to
					_finish()
					p.camera_controller.update_camera_rotation()
					return
			else:
				_clip_time = maxf(_clip_time - delta * DISMOUNT_RATE, 0.0)
				var animator := _animator()
				animator.seek(_clip_time)
				animator.advance(delta)
				p.global_transform = _mount_transform(_clip_time, false)
				if _clip_time <= 0.0:
					_stand_pose()
					_finish()
					p.camera_controller.update_camera_rotation()
					return
	p.velocity = _horse.velocity
	p.movement.velocity = p.velocity
	p.camera_controller.update_camera_rotation()
	_update_hud()


## El caballo ya avanzó este paso. Se usa su fase real, sin acumular un segundo reloj al
## acelerar o cambiar de aire. En reposo sí corre libremente el clip de respiración.
func _ride_pose(delta: float) -> void:
	var animator := _animator()
	if animator == null:
		return
	var gait := _horse.animated_gait()
	var clip: StringName = SEATED[gait]
	if animator.current_animation != clip:
		animator.play(clip, FarmAnimal.BLEND, 1.0 if gait == FarmAnimal.Gait.STOP else 0.0)
	if gait != FarmAnimal.Gait.STOP:
		animator.seek(_horse.stride_phase())
	animator.advance(delta)


## El origen de los ciclos va HIP_LIFT m sobre el asiento, mirando adonde el caballo y con su cuesta.
## La elevación de las caderas al trote y al galope es parte del clip del jinete.
func _saddle_transform() -> Transform3D:
	var basis := _horse.seat_basis()
	var seat := _horse.seat_point() + basis.y * HIP_LIFT
	return Transform3D(basis, seat - basis * _hips)


## Donde está el jugador a [t] s de RiderPose.MOUNT: del sitio de partida (subiendo, [from_start]) o del
## costado (_ground) a la silla, pasando las caderas por MOUNT_HIPS.
func _mount_transform(t: float, from_start: bool) -> Transform3D:
	var basis := _horse.seat_basis()
	var seat := _horse.seat_point()
	var side := Transform3D(basis, _ground)
	var up := -_player.gravity_direction.normalized()
	var inward := -(basis.x - up * basis.x.dot(up)).normalized() * MOUNT_STEP_IN
	var steps: Array[Transform3D] = [_from if from_start else side, side.translated(inward)]
	for hips in MOUNT_HIPS:
		steps.append(Transform3D(basis, seat + basis * hips - basis * _hips))
	steps.append(_saddle_transform())
	var keys := RiderPose.MOUNT_KEYS
	for k in keys.size() - 1:
		if t <= keys[k + 1] or k == keys.size() - 2:
			var f := clampf((t - keys[k]) / (keys[k + 1] - keys[k]), 0.0, 1.0)
			return steps[k].interpolate_with(steps[k + 1], smoothstep(0.0, 1.0, f) if k == 0 else f)
	return steps[steps.size() - 1]


## El suelo a MOUNT_SIDE m del costado izquierdo del caballo (o a su altura, si no lo hay).
func _side_ground() -> Vector3:
	var basis := _horse.seat_basis()
	var up := -_player.gravity_direction.normalized()
	var left := (basis.x - up * basis.x.dot(up)).normalized()
	var at := _horse.global_position + left * (float(_horse._info.radius) + MOUNT_SIDE)
	var query := PhysicsRayQueryParameters3D.create(at + up * 1.5, at - up * 3.0, PhysicsLayers.WORLD,
		[_player.get_rid(), _horse.get_rid()])
	var hit := _player.get_world_3d().direct_space_state.intersect_ray(query)
	return (hit.position as Vector3) + up * 0.05 if not hit.is_empty() else at


## Pone la pose de RiderPose.MOUNT a [t] s.
func _pose_at(t: float) -> void:
	var animator := _animator()
	if animator != null and animator.assigned_animation == String(RiderPose.MOUNT):
		animator.seek(t, true)


## Si ahora manda el jugador: sin menús abiertos (si no, el caballo se para).
func _can_control() -> bool:
	var p := _player
	return p.input_enabled and p.mouse_captured and not p.is_transfixed() \
		and GameManager.current_state == GameManager.State.PLAYING and not OptionsScreen.is_open() \
		and not SavesScreen.is_open() and not p.inventory_ui.visible and not p.world_map_ui.visible \
		and not p.build_menu.visible and not p.grid_manipulator_menu.visible \
		and not (p.villager_chat != null and p.villager_chat.is_open()) and not p._is_text_field_focused() \
		and not (p.throne_view != null and p.throne_view.is_open())


## La entrada montado (PlayerController._input): E se baja.
func handle_input(event: InputEvent) -> bool:
	if _phase != Phase.RIDING:
		return event.is_action_pressed(&"action")
	if event.is_action_pressed(&"action") and not event.is_echo() and _can_control():
		dismount()
		return true
	return false


# --- El silbido -----------------------------------------------------------------------------------

## CALL_ACTION: llama al caballo más cercano (o manda quedarse al que ya te sigue cerca).
func call_horse() -> void:
	var p := _player
	if _phase != Phase.NONE or p.health_component.is_dead:
		return
	var keeper := Livestock.keeper(get_tree())
	if keeper == null:
		return
	var nearest: FarmAnimal = null
	var nearest_d := INF
	var follower: FarmAnimal = null
	var follower_d := INF
	for animal in keeper.animals():
		if not animal.can_carry():
			continue
		var d := animal.global_position.distance_to(p.global_position)
		if animal.mode == FarmAnimal.Mode.FOLLOW and d < FOLLOWING_NEAR and d < follower_d:
			follower = animal
			follower_d = d
		# El ensillado antes: cuenta como si estuviera a la mitad.
		var score := d * (0.5 if animal.saddled else 1.0)
		if d <= CALL_REACH and animal.mode == FarmAnimal.Mode.WAIT and score < nearest_d:
			nearest = animal
			nearest_d = score
	if follower != null:
		follower.order_wait()
		p.survival.notify(tr("HORSE_STAYS") % FarmAnimal._capital(follower.display_name()))
	elif nearest != null:
		nearest.call_over()
		p.survival.notify(tr("HORSE_CALLED") % FarmAnimal._capital(nearest.display_name()))
	else:
		p.survival.notify(tr("HORSE_NONE_HEARS"))


# --- Lo de cada paso ------------------------------------------------------------------------------

func _update_hud() -> void:
	if _phase != Phase.RIDING:
		hud.hide()
		return
	hud.show()
	hud.horse_name = FarmAnimal._capital(_horse.display_name())
	hud.gait = _gait
	hud.speed = _horse.velocity.slide(-_player.gravity_direction).length()
	hud.stamina = _horse.stamina
	hud.winded = _horse.winded
	hud.hungry = not _horse.is_content()
	hud.swimming = _horse.is_swimming()
	hud.scale = Vector2.ONE * GameTheme.scale_for(get_viewport())
	var top := maxf(280.0 * hud.scale.y, _player.minimap.bottom() + 16.0 * hud.scale.y)
	hud.position = Vector2(get_viewport().get_visible_rect().size.x - (RidingHUD.SIZE.x + 36.0) * hud.scale.x, top)
	hud.queue_redraw()


## Las caderas del jugador (en su marco) con la pose de ahora.
func _hips_now(skeleton: Skeleton3D) -> Vector3:
	var bone := skeleton.find_bone(ThroneView.HIPS) if skeleton != null else -1
	if bone < 0:
		return Vector3(0.0, 0.6, 0.0)
	var world := skeleton.global_transform * skeleton.get_bone_global_pose(bone).origin
	return _player.global_transform.affine_inverse() * world


func _anim_tree() -> AnimationTree:
	if _player.animation_controller != null and _player.animation_controller.animation_tree != null:
		return _player.animation_controller.animation_tree
	return _player.animator_tree


func _animator() -> AnimationPlayer:
	return _player.animation_controller.animator if _player.animation_controller != null else null
