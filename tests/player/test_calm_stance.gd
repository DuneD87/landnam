extends Node3D

## La postura en calma (CalmStance): los clips se repiten sin salto y no mueven los pies, cada cosa
## pone su capa, y golpear, que lo hieran o agacharse la quitan.
##   godot --headless --path . res://tests/player/test_calm_stance.tscn

const DELTA := 1.0 / 60.0
const MODEL := "Armature/Skeleton3D"

var failures := 0


func _ready() -> void:
	_run.call_deferred()


func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error("FAIL: " + message)
	else:
		print("PASS: ", message)


func _run() -> void:
	var menu := Control.new()
	add_child(menu)
	var save_button := Button.new()
	save_button.name = "btnSaveGame"
	menu.add_child(save_button)
	save_button.owner = menu
	var player: PlayerController = load("res://scenes/player/third_person_player.tscn").instantiate()
	player.process_mode = Node.PROCESS_MODE_DISABLED
	player.main_menu = menu
	add_child(player)
	player.camera_controller.first_person = false
	_check_clips(player)
	_check_layers(player)
	_check_alert(player)
	GameManager.player = null
	print("RESULT: ", "OK" if failures == 0 else "%d FAILED" % failures)
	get_tree().quit(1 if failures > 0 else 0)


func _check_clips(player: PlayerController) -> void:
	var animator := player.animation_controller.animator
	var stand := animator.get_animation(&"calm/stand")
	for clip in animator.get_animation_library(&"calm").get_animation_list():
		var anim := animator.get_animation(StringName("calm/" + String(clip)))
		check(is_equal_approx(anim.length, stand.length) and anim.loop_mode == Animation.LOOP_LINEAR,
			"%s: dura como el cuerpo y se repite" % clip)
		var jump := 0.0
		var speed := 0.0
		for track in anim.get_track_count():
			if anim.track_get_type(track) != Animation.TYPE_ROTATION_3D:
				continue
			var first := anim.rotation_track_interpolate(track, 0.0)
			jump = maxf(jump, first.angle_to(anim.rotation_track_interpolate(track, anim.length)))
			var before := first
			for k in range(1, int(anim.length * 10.0)):
				var now := anim.rotation_track_interpolate(track, k * 0.1)
				speed = maxf(speed, before.angle_to(now) / 0.1)
				before = now
		check(jump < 0.002, "%s: acaba donde empieza (%.3f°)" % [clip, rad_to_deg(jump)])
		check(rad_to_deg(speed) < 130.0, "%s: nada va a tirones (%.0f°/s)" % [clip, rad_to_deg(speed)])
	var skeleton: Skeleton3D = player.player_model.get_node(MODEL)
	for bone in [HumanRig.LEFT_FOOT, HumanRig.RIGHT_FOOT]:
		var start := _posed(skeleton, stand, 0.0, bone)
		var worst := 0.0
		for k in 32:
			worst = maxf(worst, start.distance_to(_posed(skeleton, stand, stand.length * k / 32.0, bone)))
		check(worst < 0.5, "%s: el pie no se mueve del sitio (%.2f cm)" % [bone, worst])


## Dónde queda [bone] en el esqueleto (cm) con [anim] en el instante [time].
func _posed(skeleton: Skeleton3D, anim: Animation, time: float, bone: String) -> Vector3:
	var global := Transform3D.IDENTITY
	var index := skeleton.find_bone(bone)
	while index >= 0:
		var local := skeleton.get_bone_rest(index)
		var path := NodePath(MODEL + ":" + skeleton.get_bone_name(index))
		var turn := anim.find_track(path, Animation.TYPE_ROTATION_3D)
		var move := anim.find_track(path, Animation.TYPE_POSITION_3D)
		if turn >= 0:
			local.basis = Basis(anim.rotation_track_interpolate(turn, time))
		if move >= 0:
			local.origin = anim.position_track_interpolate(move, time)
		global = local * global
		index = skeleton.get_bone_parent(index)
	return global.origin


func _settle(player: PlayerController, seconds: float) -> void:
	for k in int(seconds / DELTA):
		player.combat.calm.update(player.combat, DELTA)
		player.combat.stance.update(player.combat, DELTA)


func _weight(player: PlayerController, node: String) -> float:
	return player.animation_controller.animation_tree.get("parameters/%s/blend_amount" % node)


func _hold(player: PlayerController, id: StringName) -> void:
	player.combat.detach_weapon()
	var data := ItemCatalog.get_item(id)
	player.equiped_weapon = data
	player.right_hand_equipped = true
	player.combat.attach_weapon(load(data.scene_path).instantiate(), data)


func _check_layers(player: PlayerController) -> void:
	_settle(player, 1.5)
	check(player.combat.calm.on and _weight(player, "calm_body") > 0.99, "sin peligro, de pie y en calma")
	for case in [[&"iron_sword", ["onehand"]], [&"spear", ["spear"]], [&"greatsword", ["shoulder"]],
			[&"hunting_bow", ["bow"]], [&"stone_axe_01", ["onehand"]]]:
		_hold(player, case[0])
		_settle(player, 1.0)
		var right := true
		for kind: StringName in CalmStance.LAYERS:
			right = right and is_equal_approx(_weight(player, "calm_" + String(kind)), 1.0 if String(kind) in case[1] else 0.0)
		check(right, "%s: pone %s y nada más" % [case[0], case[1]])
	_hold(player, &"greatsword")
	_settle(player, 1.0)
	check(player.combat.calm.one_handed, "el espadón descansa al hombro con una mano")
	player.velocity = player.global_basis.z * 1.5
	player.movement.walking = true
	_settle(player, 1.0)
	check(_weight(player, "calm_shoulder") > 0.99 and player.combat.calm.one_handed,
		"andando sigue al hombro, con una mano")
	player.movement.walking = false
	_settle(player, 0.1)
	check(not player.combat.calm.one_handed, "corriendo, la otra va al mango")
	check(_weight(player, "stance_greatsword") < 0.01, "y la guardia no se alza")
	player.velocity = Vector3.ZERO


func _check_alert(player: PlayerController) -> void:
	var calm := player.combat.calm
	_settle(player, 1.0)
	calm.alarm()
	_settle(player, 0.5)
	check(not calm.on and _weight(player, "calm_body") < 0.01 and _weight(player, "calm_shoulder") < 0.01,
		"herido, deja la calma en medio segundo")
	check(_weight(player, "stance_greatsword") > 0.99, "y alza la guardia")
	_settle(player, CalmStance.COOL_DOWN + 1.0)
	check(calm.on and _weight(player, "calm_body") > 0.99, "pasado el peligro, vuelve a la calma")
	player.combat.state = PlayerCombat.State.ATTACK
	_settle(player, 0.1)
	player.combat.state = PlayerCombat.State.IDLE
	_settle(player, 1.0)
	check(not calm.on, "recién peleado sigue en guardia")
	_settle(player, CalmStance.COOL_DOWN + 1.0)
	player.locomotion.crouching = true
	_settle(player, 0.5)
	check(not calm.on, "agachado, no")
	player.locomotion.crouching = false
	player.camera_controller.first_person = true
	_settle(player, 0.5)
	check(not calm.on, "en primera persona, las manos de siempre")
