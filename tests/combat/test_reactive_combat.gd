extends Node3D

## godot --headless --path . res://tests/combat/test_reactive_combat.tscn
## Prueba los barridos contra la cápsula real del jugador, sin movimiento ni planeta.
var failures := 0
var player: PlayerController
var combat: PlayerCombat
var goblin: NPCController
var ogre: NPCController


func _ready() -> void:
	_run.call_deferred()


func check(ok: bool, message: String) -> void:
	if ok:
		print("PASS: ", message)
	else:
		failures += 1
		push_error("FAIL: " + message)


func _enemy(path: String, at: Vector3) -> NPCController:
	var npc := (load(path) as PackedScene).instantiate() as NPCController
	npc.position = at
	add_child(npc)
	npc.set_physics_process(false)
	npc.perception.set_physics_process(false)
	npc.apply_variant(null)
	npc.ai_controller.target = player
	npc.ai_controller.transition_to(&"CombatState")
	return npc


func _hit(npc: NPCController, poise: float) -> DamageInfo:
	var info := DamageInfo.create(8.0, player, npc.get_lock_point(), Vector3.FORWARD, poise)
	info.blade_motion = Vector3.RIGHT
	combat._apply_counter(info, npc)
	npc.hurtboxes[0].receive(info)
	combat._on_blade_hit(npc.hurtboxes[0], info.point, info)
	return info


func _run() -> void:
	var menu := Control.new()
	add_child(menu)
	var button := Button.new()
	button.name = "btnSaveGame"
	menu.add_child(button)
	button.owner = menu
	player = load("res://scenes/player/third_person_player.tscn").instantiate()
	player.main_menu = menu
	add_child(player)
	player.set_physics_process(false)
	player.set_process(false)
	player.free_flight_enabled = false
	player.visible = true
	player.gravity_direction = Vector3.DOWN
	player.collision_shape.disabled = false
	player.position = Vector3(0, 0, 0.9)
	player.global_basis = Basis(Vector3.UP, PI)
	combat = player.combat
	goblin = _enemy(Goblin.GOBLIN_SCENE, Vector3.ZERO)
	ogre = _enemy(Ogre.OGRE_SCENE, Vector3(6, 0, 0))
	await get_tree().physics_frame
	await get_tree().physics_frame
	# Se comprueban los dos sentidos: cada move_and_slide utiliza su propia máscara.
	for npc in [goblin, ogre]:
		var start := player.position
		player.position = npc.position + Vector3.BACK * 1.8
		await get_tree().physics_frame
		var forward := KinematicCollision3D.new()
		var reverse := KinematicCollision3D.new()
		check(player.test_move(player.global_transform, Vector3.FORWARD * 2.0, forward)
			and forward.get_collider() == npc, "la cápsula del jugador se frena contra " + npc.name)
		check(npc.test_move(npc.global_transform, Vector3.BACK * 2.0, reverse)
			and reverse.get_collider() == player, "la embestida de %s se frena contra el jugador" % npc.name)
		player.position = start
		await get_tree().physics_frame
	var view := player.camera_controller
	view.yaw = 0.0
	view.pitch = -0.2
	var zoom := view.camera_distance
	combat.lock_target = goblin
	view.delta_yaw = 0.65
	view.delta_pitch = 0.1
	for i in 60:
		combat._targeting.update(1.0 / 60.0)
		view.update_camera_rotation()
	check(combat.lock_target == goblin and is_equal_approx(view.yaw, 0.65) and is_equal_approx(view.pitch, -0.1),
		"el objetivo marcado deja girar la cámara en los dos ejes")
	check(is_equal_approx(player.camera.global_position.distance_to(player.position + Vector3.UP * view.target_height_offset), zoom),
		"el combate respeta el zoom elegido")
	combat.release_lock()
	var small := goblin.ai_controller.combat_state()
	var large := ogre.ai_controller.combat_state()
	goblin.ai_controller.transition_to(&"IdleState")
	_hit(goblin, 20.0)
	check(goblin.ai_controller.combat_state() == small, "el primer golpe lo provoca y desgasta su postura")
	_hit(ogre, 20.0)
	check(not goblin.hit_react._lit.is_empty(), "se ilumina la piel del trasgo al acertar")
	var kick := goblin.hit_react.apply_recoil(Vector3.BACK * 4.0, 0.016)
	check(kick.z < -1.0, "la reacción vence el avance del trasgo")
	check(small.posture_ratio() < 0.5 and large.posture_ratio() > 0.9, "el mismo golpe pesa más en el trasgo")
	check(goblin.hit_react._strength > ogre.hit_react._strength and goblin.hit_react._axis_world.z < 0.0,
		"el tronco sigue el tajo lateral y el ogro cede menos")
	var hit := _hit(goblin, 20.0)
	check(hit.broke_posture and small.exposed and small.posture_ratio() == 0.0, "romper la postura deja una apertura")
	small.update(0.35)
	check(small.opening_fraction() < 1.0 and small.opening_fraction() > 0.0, "la señal descuenta el tiempo real de tambaleo")
	hit = _hit(goblin, 1.0)
	check(hit.critical and hit.amount == 12.0 and not _hit(goblin, 1.0).critical, "un único crítico por rotura")
	small.update(1.0)
	check(small.posture_ratio() == 1.0 and not small.exposed, "al levantarse recupera la postura")
	large.force_attack(large.profile.attacks[0])
	large.runner.time = 0.4
	var ratio := large.posture_ratio()
	hit = _hit(ogre, 20.0)
	check(hit.resisted and large.posture_ratio() == ratio and large.runner.is_running(), "el ogro aguanta mientras descarga el arma")
	check(ogre.hit_react.apply_recoil(Vector3.ZERO, 0.016).is_zero_approx(), "la armadura corta el empuje anterior")
	# Mismo esqueleto y barrido que en partida, con una ventana conocida para probar el instante exacto.
	var claw := small.profile.attacks[0].duplicate(true) as CreatureAttack
	claw.hits[0].from = 0.0
	claw.hits[0].to = 0.5
	claw.hits[0].radius = 1.1
	claw.hits[0].bones = [&"Head"]
	combat._set_state(PlayerCombat.State.DODGE)
	combat._dodge_roll = true
	combat._update_dodge(0.09, Vector3.ZERO)
	await get_tree().physics_frame
	var hp := player.health_component.health
	var space := get_world_3d().direct_space_state
	var normal := MeleeSweep.new(0.1)
	check(normal.sweep_point(space, player.position + Vector3.UP).is_empty(), "la esquiva no se ve desde barridos normales")
	goblin.position.x = -6.0
	small.force_attack(claw)
	small.update(0.02)
	check(combat.counter_fraction(goblin) == 0.0, "rodar lejos no premia")
	goblin.position.x = 0.0
	small.force_attack(claw)
	small.update(0.02)
	check(combat.counter_fraction(goblin) == 1.0 and combat.counter_fraction(ogre) == 0.0 and hp == player.health_component.health,
		"contacto preciso sin daño y premio solo contra el atacante")
	var t := small.runner.time
	small.update(0.05)
	check(small.runner.time - t < 0.02 and Engine.time_scale == 1.0, "solo se ralentiza el golpe esquivado")
	hit = _hit(goblin, 2.0)
	check(hit.amount == 10.0 and hit.poise == 3.0, "el contraataque de esquiva potencia daño y desgaste")
	check(combat.counter_fraction(goblin) == 0.0, "la esquiva se consume al acertar")
	combat._perfect_dodge = false
	combat._update_dodge(0.19, Vector3.ZERO)
	await get_tree().physics_frame
	small.force_attack(claw)
	small.update(0.02)
	check(combat.counter_fraction(goblin) == 0.0 and hp == player.health_component.health, "esquivar pronto protege sin premio")
	combat._update_dodge(1.0, Vector3.ZERO)
	await get_tree().physics_frame
	player.movement.is_falling = false
	for id in [&"greatsword", &"iron_shield"]:
		var defense := ItemCatalog.get_item(id)
		var primary := defense if defense.two_handed else ItemCatalog.get_item(&"iron_sword")
		player.inventory.add_item(primary, 1)
		player._equip_from_hotbar(null, primary)
		if not defense.two_handed:
			player.inventory.add_item(defense, 1)
			player._on_hotbar_offhand_toggled(defense)
		var gear := combat.weapon_node() if defense.two_handed else combat._shield_node
		combat._guard_held = true
		combat._request(&"guard")
		combat.guard.update(defense.parry_window + 0.02)
		var late := DamageInfo.create(8.0, goblin, player.position + Vector3.UP, Vector3.BACK, 8.0)
		combat.guard.intercept(late)
		check(late.guarded == Guard.Result.BLOCKED and not has_node("ParryBurst")
			and not combat.hit_react._lit.is_empty()
			and combat.hit_react._flash.get_shader_parameter(&"tint") == CombatFx.HIT_STEEL,
			"bloqueo de acero sin arco dorado con " + id)
		combat._set_state(PlayerCombat.State.IDLE)
		combat.guard.update(Guard.PARRY_LOCKOUT + 0.01)
		combat._request(&"guard")
		combat.guard.update(0.08)
		check(combat.guard.item == defense and combat.guard.in_parry_window(), "ventana real de " + id)
		small.force_attack(claw)
		small.update(0.02)
		check(small.phase == CreatureCombatState.Phase.STAGGER and not small.runner.is_running() and hp == player.health_component.health,
			"la parada corta el ataque sin daño con " + id)
		var lit := combat.hit_react._lit
		check(not lit.is_empty() and gear != null and gear.is_ancestor_of(lit[0])
			and combat.hit_react._flash.get_shader_parameter(&"tint") == CombatFx.HIT_GOLD,
			"se ilumina el equipo que hizo la parada con " + id)
		var clip := &"greatsword_block_hit" if defense.two_handed else &"shield_block_hit"
		check(combat._act.upper.anim == clip and has_node("ParryBurst"), "gesto y arco dorado con " + id)
		if defense.two_handed:
			combat._set_state(PlayerCombat.State.IDLE)
			combat._clear_counter()
			small.update(1.5)
			await get_tree().create_timer(0.45).timeout
			check(not has_node("ParryBurst") and lit.is_empty(), "se retiran el arco y el brillo del arma")
	check(combat._can_attack_now() and combat.guard.raised, "se puede responder sin soltar el escudo")
	combat._request(&"light")
	combat._try_buffered()
	check(combat.state == PlayerCombat.State.ATTACK and not combat.guard.raised, "atacar baja la guardia tras la parada")
	hit = _hit(goblin, 2.0)
	check(is_equal_approx(hit.amount, 12.8) and hit.poise == 4.0, "la parada conserva su contraataque superior")
	check(combat.counter_fraction(goblin) == 0.0, "la parada se consume al acertar")
	check(combat._hitstop > 0.08 and player.camera_controller._impact_fov > 0.0, "el crítico acentúa la pausa y el encuadre")
	small.update(1.5)
	_hit(goblin, 50.0)
	small.update(1.5)
	check(not _hit(goblin, 1.0).critical, "al cerrarse la apertura caduca el crítico sin usar")
	var incoming := DamageInfo.create(8.0, goblin, player.position + Vector3.UP, Vector3.BACK, 8.0)
	incoming.knockback = 0.7
	combat.hurtbox.receive(incoming)
	check(not combat.hit_react._lit.is_empty(), "el golpe ligero ilumina el cuerpo del jugador")
	kick = combat.hit_react.apply_recoil(Vector3.FORWARD * 3.0 + Vector3.DOWN, 0.016)
	check(kick.z > 1.0 and kick.y == -1.0, "retroceso del jugador sin perder gravedad")
	await get_tree().create_timer(0.35).timeout
	check(combat.hit_react._lit.is_empty() and goblin.hit_react._lit.is_empty(), "no quedan materiales de impacto")
	await _test_gore()
	GameManager.player = null
	print("REACTIVE COMBAT: %d failures" % failures)
	get_tree().quit(1 if failures else 0)


func _test_gore() -> void:
	var settings := SettingsManager._values.duplicate()
	GameManager.player = player
	var floor_body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(20, 1, 20)
	shape.shape = box
	floor_body.add_child(shape)
	add_child(floor_body)
	floor_body.position.y = -0.5
	var point := Vector3(2, 1, 0)
	var hit := DamageInfo.create(30.0, player, point, Vector3.FORWARD)
	hit.mitigated = 28.0
	hit.blade_motion = Vector3.RIGHT
	var count := get_child_count()
	var previous := CombatFx.ImpactFragments._alive.size()
	SettingsManager._values["game/gore"] = SettingsManager.GORE_OFF
	CombatFx.hit_blood(goblin, point, hit.direction, hit)
	check(get_child_count() == count, "sin sangre se omiten gotas y fragmentos")
	SettingsManager._values["game/gore"] = SettingsManager.GORE_FULL
	hit.guarded = Guard.Result.BLOCKED
	CombatFx.hit_blood(goblin, point, hit.direction, hit)
	check(get_child_count() == count, "el bloqueo no genera sangre")
	hit.guarded = Guard.Result.NONE
	SettingsManager._values["game/gore"] = SettingsManager.GORE_BLOOD
	CombatFx.hit_blood(goblin, point, hit.direction, hit)
	check(get_child_count() > count and CombatFx.ImpactFragments._alive.size() == previous, "solo sangre conserva las gotas sin fragmentos")
	SettingsManager._values["game/gore"] = SettingsManager.GORE_FULL
	hit.resisted = true
	CombatFx.hit_blood(goblin, point, hit.direction, hit)
	check(CombatFx.ImpactFragments._alive.size() == previous, "el golpe resistido no desprende fragmentos")
	hit.resisted = false
	CombatFx.hit_blood(goblin, point, hit.direction, hit)
	var pieces := CombatFx.ImpactFragments._alive.slice(previous)
	check(pieces.size() >= 2 and pieces.size() <= 6, "un tajo limpio desprende varios trozos")
	await get_tree().create_timer(1.3).timeout
	for piece in pieces:
		check(is_instance_valid(piece) and piece.global_position.y >= 0.0 and piece.linear_damp > 1.0,
			"el fragmento se frena al tocar el suelo")
	await get_tree().create_timer(3.1).timeout
	check(pieces.all(func(piece): return not is_instance_valid(piece)), "se retiran todos los fragmentos")
	SettingsManager._values = settings
