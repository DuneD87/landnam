extends Node3D

## godot --headless --path . res://tests/player/test_riding.tscn
## Prueba los dos esqueletos reales y los cambios de aire sin depender del teclado ni del planeta.
const DT := 1.0 / 60.0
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
	player.gravity_direction = Vector3.DOWN
	player.input_enabled = false
	player.free_flight_enabled = false
	var terrain := Node3D.new()
	terrain.position.y = -10000.0
	add_child(terrain)
	var ground := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(100.0, 1.0, 300.0)
	shape.shape = box
	ground.add_child(shape)
	ground.position.y = -0.5
	add_child(ground)
	await _check_mount(player, terrain, &"mare")
	await _check_mount(player, terrain, &"stallion")
	GameManager.player = null
	print("RESULT: ", "OK" if failures == 0 else "%d FAILED" % failures)
	get_tree().quit(1 if failures > 0 else 0)


func _check_mount(player: PlayerController, terrain: Node3D, kind: StringName) -> void:
	var horse := FarmAnimal.new()
	horse.setup(kind, terrain, player)
	horse.put_saddle(true)
	add_child(horse)
	horse.set_physics_process(false)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var riding := player.riding
	var animator := player.animation_controller.animator
	var tree := player.animation_controller.animation_tree
	var active := tree.active
	var mode := animator.callback_mode_process
	player.position = Vector3(0.85, 0.05, 0.0)
	check(riding.mount(horse), "se puede montar con la silla (%s)" % kind)
	if riding.is_active():
		for i in 120:
			if riding._phase == PlayerRiding.Phase.RIDING:
				break
			riding.physics_update(DT)
		check(animator.current_animation == RiderPose.RIDE, "al acabar de subir respira en reposo")
		_check_stride(player, horse)
		_check_trot(horse)
		if kind == &"stallion":
			for i in 180:
				horse.ride_step(Vector3.BACK, FarmAnimal.Gait.GALLOP, DT)
				riding._ride_pose(DT)
			check(animator.current_animation == RiderPose.GALLOP, "también puede bajar desde el galope")
		riding.dismount()
		for i in 90:
			if not riding.is_active():
				break
			riding.physics_update(DT)
			if i == 10:
				check(animator.current_animation == RiderPose.MOUNT and
					is_equal_approx(animator.current_animation_position, riding._clip_time),
					"la bajada recorre el clip de subida al revés")
		check(not riding.is_active() and horse.rider == null and not player.collision_shape.disabled,
			"al bajar recupera el control a pie")
		check(tree.active == active and animator.callback_mode_process == mode and
			horse._anim_player.callback_mode_process == AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_IDLE,
			"ambos recuperan sus relojes de animación")
	horse.queue_free()


func _check_stride(player: PlayerController, horse: FarmAnimal) -> void:
	var animator := player.animation_controller.animator
	var sk := player.player_model.get_node("Armature/Skeleton3D") as Skeleton3D
	var hips := sk.find_bone("mixamorig_Hips")
	var head := sk.find_bone("mixamorig_Head")
	var feet := {}
	for name in ["mixamorig_LeftFoot", "mixamorig_RightFoot"]:
		var foot := sk.find_bone(name)
		feet[foot] = sk.get_bone_global_pose(foot).origin
	var max_slip := 0.0
	var max_error := 0.0
	for gait in [FarmAnimal.Gait.WALK, FarmAnimal.Gait.TROT, FarmAnimal.Gait.GALLOP, FarmAnimal.Gait.STOP]:
		var heading := Vector3.ZERO if gait == FarmAnimal.Gait.STOP else Vector3.BACK
		var bounds := AABB()
		for i in 150:
			horse.ride_step(heading, gait, DT)
			player.riding._ride_pose(DT)
			var actual := horse.animated_gait()
			if actual != FarmAnimal.Gait.STOP:
				max_error = maxf(max_error, absf(animator.current_animation_position - horse.stride_phase()))
			if i < 90:
				continue
			var h := sk.global_basis * sk.get_bone_global_pose(hips).origin
			var gaze := sk.global_basis * sk.get_bone_global_pose(head).origin
			var sample := Vector3(gaze.x, h.y, gaze.z - h.z)
			bounds = AABB(sample, Vector3.ZERO) if i == 90 else bounds.expand(sample)
			for foot: int in feet:
				var slip: Vector3 = sk.global_basis * (sk.get_bone_global_pose(foot).origin - feet[foot])
				max_slip = maxf(max_slip, slip.length())
		check(horse.animated_gait() == gait and animator.current_animation == PlayerRiding.SEATED[gait],
			"caballo y jinete pasan a %s" % PlayerRiding.SEATED[gait])
		match gait:
			FarmAnimal.Gait.WALK:
				check(bounds.size.x > 0.025, "al paso compensa el balanceo")
			FarmAnimal.Gait.TROT:
				check(bounds.size.y > 0.05, "al trote se levanta de la silla")
			FarmAnimal.Gait.GALLOP:
				check(bounds.position.z > 0.15 and bounds.size.z > 0.04, "al galope se inclina y amortigua")
	check(max_slip < 0.015, "los pies se mantienen estables respecto a la silla (%.1f mm)" % (1000.0 * max_slip))
	check(max_error < 0.001, "no hay desfase al acelerar y frenar (%.5f ciclos)" % max_error)


func _check_trot(horse: FarmAnimal) -> void:
	var sk := horse._skeleton()
	var anim := horse._anim_player
	anim.play(FarmAnimal.HorseTrot.CLIP, 0.0)
	for diagonal in 2:
		anim.seek(diagonal * 0.5 * anim.current_animation_length, true)
		var heights := []
		for name in ["fingers_02_l", "toes_02_r", "fingers_02_r", "toes_02_l"]:
			heights.append((sk.global_transform * sk.get_bone_global_pose(sk.find_bone(name)).origin).y)
		var a := diagonal * 2
		var b := 2 - a
		check(maxf(heights[a], heights[a + 1]) + 0.05 < minf(heights[b], heights[b + 1]),
			"al trote apoya la diagonal %d" % (diagonal + 1))
	anim.play(horse._info.idle, 0.0)
