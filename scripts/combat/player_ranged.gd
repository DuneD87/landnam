class_name PlayerRanged
extends CombatPart

## Apuntar y disparar: arco, tirachinas y lanza arrojadiza. El gesto del arco (sacar flecha, encajarla,
## soltar) lo lleva BowCycle.

## Lo que cansa sostener la cuerda tensa a tope (por segundo).
const HOLD_DRAW_DRAIN := 6.0
## throw: brazo listo, brazo atrás del todo y suelta.
const THROW_READY := 0.4
const THROW_COCKED := 1.15
const THROW_RELEASE := 1.33
const THROW_SPEED := 1.3

## Se mantiene el botón de apuntar, y el de tensar.
var aim_held: bool = false
var draw_held: bool = false
## Lo tenso (0-1).
var draw: float = 0.0
## Lanzando: segundos desde que arranca el gesto, o -1.
var release_t: float = -1.0
var spear_released: bool = false
## Lo que falta para poder tirar otra vez (s).
var cooldown: float = 0.0
## A qué punto se apunta (mundo) y en qué dirección.
var aim_point: Vector3 = Vector3.ZERO
var aim_dir: Vector3 = Vector3.FORWARD


func _ammo_item() -> ItemData:
	var data := _combat.weapon()
	if data == null or data.ammo_id == &"":
		return null
	return ItemCatalog.get_item(data.ammo_id)


## Los tiros que quedan con lo que lleva en la mano.
func ammo_count() -> int:
	var data := _combat.weapon()
	if data == null:
		return 0
	if data.throwable and data.ammo_id == &"":
		return 1 + _player.inventory.get_item_count(data)
	var ammo := _ammo_item()
	return _player.inventory.get_item_count(ammo) if ammo != null else 0


## Se pone a apuntar, si no está en algo que lo impida.
func enter() -> void:
	if _combat.state in [PlayerCombat.State.DEAD, PlayerCombat.State.DODGE, PlayerCombat.State.STAGGER,
			PlayerCombat.State.ATTACK]:
		return
	_combat.set_state(PlayerCombat.State.AIM)


## Se sigue pidiendo apuntar o tensar.
func is_held() -> bool:
	return aim_held or draw_held


## Acabada otra acción, vuelve a apuntar si se seguía manteniendo el botón.
func resume() -> void:
	if is_held():
		enter()


## Deja de apuntar. [keep_input]: el botón se sigue manteniendo (otra acción lo ha interrumpido).
func end(keep_input: bool = false) -> void:
	draw = 0.0
	release_t = -1.0
	_combat.bow.reset()
	spear_released = false
	_combat.channels.stop("upper")
	_combat.held.arrow.visible = false
	if not keep_input:
		aim_held = false
		draw_held = false
	if _combat.state == PlayerCombat.State.AIM:
		_combat.set_state(PlayerCombat.State.IDLE)


func update(delta: float) -> void:
	var data := _combat.weapon()
	if data == null or not data.is_ranged():
		end()
		return
	_combat.state_time += delta
	draw_held = draw_held and Input.is_action_pressed("attack_1")
	aim_held = aim_held and Input.is_action_pressed("attack_2")
	_update_aim_point(data)
	if _combat.channels.uses_mixamo(&"throw") and data.throwable:
		_update_throw(delta, data)
		return
	var is_bow := data.weapon_type == ItemData.WeaponType.BOW
	if is_bow:
		_combat.bow.update(delta)
	if release_t >= 0.0:
		# Lanzando (segundos desde que arranca el gesto, ThrowPose): la lanza sale cuando la
		# mano la suelta, por delante del hombro.
		var before := release_t
		release_t += delta
		if before < ThrowPose.RELEASE_AT and release_t >= ThrowPose.RELEASE_AT:
			_fire(data)
		if release_t >= ThrowPose.THROW_TIME:
			release_t = -1.0
			draw = 0.0
		return
	var has_ammo := ammo_count() > 0
	var can_draw := _combat.bow.phase == &"ready" or not is_bow
	if draw_held and has_ammo and cooldown <= 0.0 and not _combat.stamina.exhausted and can_draw:
		# La destreza (Progression) tensa antes y cansa menos con la cuerda tensa; la lanza va aparte.
		var dexterity: Progression = _player.progression if not data.throwable else null
		var speed := dexterity.draw_speed_mult() if dexterity != null else 1.0
		draw = minf(1.0, draw + delta * speed / maxf(data.draw_time, 0.1))
		if draw >= 1.0:
			_combat.stamina.drain(HOLD_DRAW_DRAIN * (dexterity.hold_drain_mult() if dexterity != null else 1.0), delta)
	elif draw > 0.0 and not draw_held:
		if draw >= 0.3:
			if data.throwable:
				release_t = 0.0
				return
			_fire(data)
		draw = 0.0
	elif _combat.stamina.exhausted and draw > 0.0:
		# Sin aguante no se sostiene la cuerda: se afloja sin disparar.
		draw = maxf(0.0, draw - delta * 3.0)
	if not is_held() and draw <= 0.0 and release_t < 0.0 \
			and not _combat.bow.is_loosing():
		end()


## Lanza con la animación de Mixamo: con el botón derecho el brazo se queda listo; cargando se
## lleva atrás (se arrastra la animación hasta el brazo del todo atrás) y al soltar se reproduce
## el lanzamiento; la lanza sale en el instante en que la mano la suelta en la animación.
func _update_throw(delta: float, data: ItemData) -> void:
	if release_t >= 0.0:
		if not spear_released and _combat.channels.time_of("upper") >= THROW_RELEASE:
			spear_released = true
			_fire(data)
		if _combat.channels.time_of("upper") >= _combat.channels.clips["upper"].length - 0.05 \
				or not _combat.channels.clips["upper"].active:
			release_t = -1.0
			draw = 0.0
			spear_released = false
			if not is_held():
				end()
		return
	if draw_held and not _combat.stamina.exhausted:
		draw = minf(1.0, draw + delta / maxf(data.draw_time, 0.1))
	elif draw > 0.0 and not draw_held:
		if draw >= 0.3:
			release_t = 0.0
			spear_released = false
			_combat.channels.play("upper", &"throw", THROW_SPEED, _combat.channels.time_of("upper"))
			return
		draw = 0.0
	if not _combat.channels.plays("upper", &"throw"):
		_combat.channels.play("upper", &"throw", 1.0, 0.0)
	# Brazo listo y, cargando, llevándolo atrás; con un suavizado para que no salte.
	var target := lerpf(THROW_READY, THROW_COCKED, draw)
	_combat.channels.scrub("upper", move_toward(_combat.channels.time_of("upper"), target, delta * 2.2))
	if not is_held() and draw <= 0.0:
		end()


## Punto al que se apunta: con objetivo fijado, el objetivo con la caída compensada (la cámara
## fijada lo encuadra algo por debajo del centro, así que la mira no vale); sin fijar, lo que
## hay bajo la mira (rayo desde el centro de la cámara).
func _update_aim_point(data: ItemData) -> void:
	var cam := _player.camera
	if _combat.lock_target != null:
		var target := _combat.targeting.point_for(_combat.lock_target)
		var speed := maxf(data.projectile_speed, 1.0)
		var flight := _player.global_position.distance_to(target) / speed
		# Adelanto: donde estará el objetivo cuando llegue el proyectil (dos pasadas bastan).
		var lead := _combat.targeting.velocity_of(_combat.lock_target)
		for _pass in 2:
			flight = _player.global_position.distance_to(target + lead * flight) / speed
		target += lead * flight
		aim_point = target - _player.gravity_direction * (0.5 * _combat.gravity_strength() * flight * flight)
	else:
		var from := cam.global_position
		var to := from - cam.global_basis.z * 300.0
		var query := PhysicsRayQueryParameters3D.create(from, to)
		query.collision_mask = PhysicsLayers.WORLD | PhysicsLayers.HURTBOX
		query.collide_with_areas = true
		query.exclude = [_player.get_rid(), _combat.hurtbox.get_rid()]
		var hit := _player.get_world_3d().direct_space_state.intersect_ray(query)
		aim_point = hit.position if not hit.is_empty() else to
	# En primera persona, desde el ojo: así la línea de mira (la horquilla del tirachinas) cae
	# justo en la mira.
	var origin := cam.global_position if _player.camera_controller.first_person \
			else _player.global_position - _player.gravity_direction * 1.45
	aim_dir = (aim_point - origin).normalized()


## Suelta el proyectil con lo que hay tenso.
func _fire(data: ItemData) -> void:
	if not _combat.stamina.spend(data.stamina_cost):
		_combat.hud.flash_stamina()
		return
	var kind := CombatProjectile.Kind.ARROW
	var visual: Node3D = null
	var ammo := _ammo_item()
	var from: Vector3
	if data.weapon_type == ItemData.WeaponType.SLINGSHOT:
		kind = CombatProjectile.Kind.STONE
		from = _combat.pose.bone_world(HumanRig.RIGHT_HAND_MIDDLE1)
	elif data.throwable:
		kind = CombatProjectile.Kind.SPEAR
		from = _combat.pose.bone_world(HumanRig.RIGHT_HAND) - _player.gravity_direction * 0.05
		ammo = data
		visual = load(data.scene_path).instantiate()
	else:
		from = _combat.held.arrow.global_position if _combat.held.arrow.visible else _combat.pose.bone_world(HumanRig.RIGHT_HAND)
	var power := lerpf(0.45, 1.0, clampf(draw, 0.0, 1.0))
	var projectile := CombatProjectile.new()
	projectile.kind = kind
	projectile.shooter = _player
	projectile.item_data = ammo
	projectile.planet_node = _player.planet
	# La munición pone lo suyo: una punta de obsidiana corta más que una de sílex, una de hueso
	# entra mejor entre placas.
	var ammo_damage := float(ammo.damage) if ammo != null and ammo != data else 0.0
	# La lanza la arroja la fuerza; el arco y el tirachinas los afina la destreza (Progression).
	var skill := 1.0
	if _player.progression != null:
		skill = _player.progression.strength_mult() if data.throwable else _player.progression.ranged_mult()
	projectile.damage = (float(data.damage) + ammo_damage) * (1.5 if data.throwable else 1.0) \
		* lerpf(0.35, 1.0, pow(clampf(draw, 0.0, 1.0), 1.5)) * skill
	projectile.poise = data.poise_damage * power * skill
	projectile.damage_kind = data.damage_kind
	projectile.penetration = maxf(data.armor_penetration, ammo.armor_penetration if ammo != null else 0.0)
	projectile.set_exclude([_player.get_rid(), _combat.hurtbox.get_rid()])
	_combat.get_tree().current_scene.add_child(projectile)
	var dir := (aim_point - from).normalized()
	projectile.launch(from, dir, data.projectile_speed * power, visual)
	CombatFx.play(&"bow_release" if kind == CombatProjectile.Kind.ARROW else &"throw", from,
		{"pitch": 1.3 if kind == CombatProjectile.Kind.STONE else 1.0})
	cooldown = 0.35
	_combat.held.arrow.visible = false
	if data.weapon_type == ItemData.WeaponType.BOW:
		_combat.bow.loose()
	if data.throwable:
		_consume_thrown(data)
	elif ammo != null:
		_player.inventory.remove_item(ammo, 1)
		_player.inventory.inventory_changed.emit()


## La lanza se va con el lanzamiento: sale de la mano y, si quedan más en el inventario, se
## empuña la siguiente.
func _consume_thrown(data: ItemData) -> void:
	_player.equipment.consume_held()
	if _player.inventory.get_item_count(data) > 0:
		_player.equipment.equip_from_hotbar(data)
	else:
		end()


## Recoge [target] o, sin él, la lanza clavada más cercana. Devuelve true si ha recogido algo.
func try_pickup(target: CombatProjectile = null) -> bool:
	var best: CombatProjectile = target
	var best_d := 2.6
	for node in _combat.get_tree().get_nodes_in_group(CombatProjectile.PICKUP_GROUP) if target == null else []:
		var p := node as CombatProjectile
		if p == null or not p.is_pickable():
			continue
		var d := p.global_position.distance_to(_player.global_position)
		if d < best_d:
			best = p
			best_d = d
	if best == null or best.item_data == null:
		return false
	var data := best.item_data
	if not best.pick_into(_player.inventory):
		return false
	AudioManager.play_ui(&"item_pickup")
	if _combat.weapon() == null and _player.hotbar.get_selected_data() != null \
			and _player.hotbar.get_selected_data().id == data.id:
		_player.equipment.equip_from_hotbar(data)
	return true
