extends Node3D

## godot --headless --path . res://tests/monsters/test_wraith.tscn
## El espectro de las cuevas: sus clips, el comportamiento al comer y cómo persigue y ataca.

class FeedTarget extends Node3D:
	var devoured := false

	func feed_point() -> Vector3:
		return global_position

var checks := 0
var failures := 0


func check(ok: bool, message: String) -> void:
	checks += 1
	if ok:
		print("PASS: ", message)
	else:
		failures += 1
		push_error("FAIL: " + message)


func _ready() -> void:
	_run.call_deferred()


func _planet() -> Node3D:
	var planet_script := GDScript.new()
	planet_script.source_code = "extends Node3D\nvar planet = null\nvar gravity_strength := 9.8\n" \
		+ "var water_sphere = null\nvar world_map = null\n" \
		+ "func get_gravity_direction(_p: Vector3) -> Vector3:\n\treturn Vector3.DOWN\n"
	planet_script.reload()
	var planet := Node3D.new()
	planet.set_script(planet_script)
	add_child(planet)
	planet.global_position = Vector3(0, -100000, 0)
	return planet


func _ground() -> void:
	var ground := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(200, 1, 200)
	shape.shape = box
	ground.add_child(shape)
	add_child(ground)
	ground.global_position = Vector3(0, -0.5, 0)


func _run() -> void:
	var model := Wraith.MODEL.instantiate()
	var imported := model.get_node(^"AnimationPlayer") as AnimationPlayer
	var feed := imported.get_animation(&"feed") if imported.has_animation(&"feed") else null
	check(feed != null and absf(feed.length - 1.6) < 0.05, "el GLB trae el ciclo feed de 1,6 s")
	for clip in [&"idle", &"walk", &"stalk", &"run", &"claw_left", &"claw_right", &"flurry", &"palm_gaze", &"threaten",
			&"pounce", &"drop", &"death", &"climb_up", &"climb_idle"]:
		check(imported.has_animation(clip), "el GLB trae %s" % clip)
	model.free()

	var planet := _planet()
	_ground()
	var wraith := (load(Wraith.SCENE_PATH) as PackedScene).instantiate() as Wraith
	add_child(wraith)
	wraith.planet = planet
	wraith.global_position = Vector3(0, 0.05, 0)
	var player := wraith._anim_player()
	check(player != null, "tiene AnimationPlayer")
	var gaze := player.get_animation(Wraith.GAZE_CLIP)
	var palm := player.get_animation(&"palm_gaze")
	check(gaze != null and absf(gaze.length - (palm.length + Wraith.GAZE_HOLD)) < 0.01,
		"la mirada sostiene las palmas %.1f s más (%.2f s)" % [Wraith.GAZE_HOLD, gaze.length if gaze else 0.0])
	check(player.has_animation(&"feed") and player.get_animation(&"feed").loop_mode == Animation.LOOP_LINEAR,
		"come en bucle (feed)")
	check(player.has_animation(&"death"), "tiene muerte")
	check(player.get_animation(&"climb_up").loop_mode == Animation.LOOP_LINEAR, "climb_up en bucle")
	check(player.get_animation(&"stalk").loop_mode == Animation.LOOP_LINEAR, "stalk en bucle")
	var pounce := player.get_animation(&"pounce")
	var advance := 0.0
	for track in pounce.get_track_count():
		if pounce.track_get_type(track) == Animation.TYPE_POSITION_3D \
				and String(pounce.track_get_path(track).get_subname(0)) == "Hips":
			advance = absf(pounce.position_track_interpolate(track, pounce.length).z \
				- pounce.position_track_interpolate(track, 0.0).z)
	check(advance < 0.05, "al salto se le quita el avance de la cadera (queda %.2f m)" % advance)
	# Las palmas, en alto en el tramo de la mirada.
	var skel := wraith.get_skeleton()
	player.play(Wraith.GAZE_CLIP)
	player.seek((Wraith.GAZE_FROM + Wraith.GAZE_TO) * 0.5, true)
	var eyes := wraith.eye_position() - wraith.global_position
	check(eyes.y > 0.9 and eyes.dot(wraith.global_basis.z) > 0.4,
		"a media mirada las palmas están delante, en alto (%.2f m arriba, %.2f m delante)" % [eyes.y, eyes.dot(wraith.global_basis.z)])
	player.seek(2.0, true)
	var facing := skel.get_bone_global_pose(skel.find_bone("Head")).basis.get_rotation_quaternion()
	player.seek(4.1, true)
	var turned := skel.get_bone_global_pose(skel.find_bone("Head")).basis.get_rotation_quaternion()
	check(facing.angle_to(turned) > deg_to_rad(1.0) and wraith.eye_position().y - wraith.global_position.y > 0.9,
		"la mirada sostenida conserva el movimiento de la cabeza con las palmas en alto")
	player.stop()
	check(skel != null, "esqueleto")

	wraith.perception.set_physics_process(false)
	await _feed(wraith, skel)

	# Persigue y ataca.
	var prey := Node3D.new()
	add_child(prey)
	prey.global_position = Vector3(0, 0, 14)
	wraith.hunt(prey)
	var attacked := false
	var closest := INF
	var t := 0.0
	while t < 12.0:
		await get_tree().physics_frame
		t += get_physics_process_delta_time()
		closest = minf(closest, wraith.global_position.distance_to(prey.global_position))
		if wraith._combat.runner != null and wraith._combat.runner.attack != null:
			attacked = true
			break
	check(closest < 9.0, "se acerca a la presa (a %.1f m)" % closest)
	check(attacked, "la ataca (en %.1f s, %s)" % [t, wraith._combat.runner.attack.id if wraith._combat.runner.attack else &"-"])
	check(not wraith._may_gaze(prey), "a lo que no es el jugador ni un compañero no lo mira")
	check(PlayerController.torch_ward_at(wraith.global_position, 1.0).is_empty(), "sin antorcha alzada no hay luz que lo aparte")
	print("WRAITH: %d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures else 0)


func _feed(wraith: Wraith, skel: Skeleton3D) -> void:
	var food := FeedTarget.new()
	add_child(food)
	food.global_position = Vector3(0, 0.28, 0.9)
	check(wraith.feed_on(food), "entra en el estado de alimentación")
	var channel := wraith.get_action_channel()
	for i in 90:
		if channel.is_playing():
			break
		await get_tree().physics_frame
	var state := wraith.ai_controller.get_node(^"FeedState") as FeedState
	check(state.is_eating() and state._anim == &"feed" and channel.is_playing(),
		"el estado de alimentación reproduce feed")
	var slot := channel._slot
	var continuous := true
	var low := INF
	var high := -INF
	var contact := INF
	var head := skel.find_bone("Head")
	# Un ciclo completo y el inicio del siguiente, con el ajuste de boca del juego.
	var elapsed := 0.0
	while elapsed < 4.1:
		await get_tree().physics_frame
		elapsed += get_physics_process_delta_time()
		continuous = continuous and channel.is_playing() and channel._slot == slot
		var height := skel.get_bone_global_pose(head).origin.y
		low = minf(low, height)
		high = maxf(high, height)
		contact = minf(contact, state.mouth_transform().origin.distance_to(food.global_position))
	check(continuous and high - low > 0.1, "feed repite el gesto completo sin reiniciarlo antes del cierre")
	check(contact < 0.12, "la boca llega al punto de alimentación (%.2f m)" % contact)
	wraith.ai_controller.transition_to(&"IdleState")
	wraith.meal = null
	food.queue_free()
