extends Node3D

## godot --headless --path . res://tests/monsters/test_goblin.tscn
## El trasgo de las cuevas: sus clips, que es un espectro sin lo sobrenatural (sin mirada, sin ojos que
## brillan, sin miedo al fuego), que come y caza, y que sale más arriba que los espectros.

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


## Las bocas (CaveLevels.find_mouths, la que usa CaveMouthGoblins): en el eje de la galería, a la hondura
## de la entrada y con "out" hacia donde la galería sube.
func _mouths() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var found := 0
	var good := 0
	var slowest := 0.0
	for k in 60:
		var local := Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1)).normalized() \
			* CaveLevels.PLANET_RADIUS
		var t := Time.get_ticks_usec()
		var mouths := CaveLevels.find_mouths(local, 320.0)
		slowest = maxf(slowest, (Time.get_ticks_usec() - t) / 1000.0)
		for mouth in mouths:
			found += 1
			var point: Vector3 = mouth.point
			var c1: float = CaveLevels.fields(point).c1
			var outer: float = CaveLevels.fields((point + mouth.out * 10.0).normalized() * point.length()).c1
			if point.distance_to(local) < 320.0 + CaveLevels.MOUTH_MERGE and CaveLevels.gallery_distance(point) < 1.5 \
					and absf(c1 - CaveLevels.ENTRANCE_DEPTH) < CaveLevels.MOUTH_SCAN_SLACK + 1.0 and outer < c1:
				good += 1
	check(found >= 5, "encuentra bocas (%d en 60 sitios)" % found)
	check(good == found, "todas en el eje, a la hondura de la entrada y con la salida bien (%d de %d)" % [good, found])
	check(slowest < 60.0, "la búsqueda tarda poco (la peor %.1f ms)" % slowest)


func _run() -> void:
	# Franjas: los trasgos encima, los espectros debajo, sin hueco entre medias.
	var goblins: Dictionary = WraithDirector.SPECIES[&"goblin"]
	var wraiths: Dictionary = WraithDirector.SPECIES[&"wraith"]
	check(goblins.depth.x >= WraithDirector.UNDER_DEPTH and goblins.depth.y == wraiths.depth.x,
		"los trasgos salen de %.0f a %.0f m de roca y los espectros desde ahí" % [goblins.depth.x, goblins.depth.y])

	_mouths()

	var planet := _planet()
	_ground()
	var goblin := (load(Goblin.GOBLIN_SCENE) as PackedScene).instantiate() as Goblin
	add_child(goblin)
	goblin.planet = planet
	goblin.global_position = Vector3(0, 0.05, 0)
	var player := goblin._anim_player()
	check(player != null, "tiene AnimationPlayer")
	for clip in [&"idle", &"walk", &"run", &"claw", &"slash", &"combo", &"pounce", &"drop", &"feed", &"death",
			&"climb_up", &"climb_down", &"climb_left", &"climb_right", &"climb_idle"]:
		check(player.has_animation(clip), "trae %s" % clip)
	check(player.get_animation(&"feed").loop_mode == Animation.LOOP_LINEAR, "come en bucle (feed)")
	check(not player.has_animation(Wraith.GAZE_CLIP), "no tiene la mirada")
	check(goblin.is_in_group(Goblin.GOBLIN_GROUP) and not goblin.is_in_group(Wraith.WRAITH_GROUP),
		"va en su grupo, no en el de los espectros")
	check(not goblin.fears_fire and not goblin._in_ward(goblin.global_position), "el fuego no lo aparta")
	check(not goblin._may_gaze(self), "no mira a nadie")
	var skel := goblin.get_skeleton()
	player.play(&"idle")
	player.seek(0.0, true)
	var height := (skel.global_transform * skel.get_bone_global_pose(skel.find_bone("Head")).origin \
		- goblin.global_position).y
	player.stop()
	check(height > 0.8 and height < 1.6, "más bajo que un hombre (cabeza a %.2f m)" % height)

	goblin.perception.set_physics_process(false)
	var food := FeedTarget.new()
	add_child(food)
	food.global_position = Vector3(0, 0.25, 0.8)
	check(goblin.feed_on(food), "entra en el estado de alimentación")
	var state := goblin.ai_controller.get_node(^"FeedState") as FeedState
	var contact := INF
	var t := 0.0
	while t < 4.0:
		await get_tree().physics_frame
		t += get_physics_process_delta_time()
		if state.is_eating():
			contact = minf(contact, state.mouth_transform().origin.distance_to(food.global_position))
	check(state.is_eating() and state._anim == &"feed", "come con feed")
	check(contact < 0.15, "la boca llega a la comida (%.2f m)" % contact)
	goblin.ai_controller.transition_to(&"IdleState")
	goblin.meal = null
	food.queue_free()

	var prey := Node3D.new()
	add_child(prey)
	prey.global_position = Vector3(0, 0, 14)
	goblin.hunt(prey)
	var attacked := false
	var closest := INF
	t = 0.0
	while t < 12.0:
		await get_tree().physics_frame
		t += get_physics_process_delta_time()
		closest = minf(closest, goblin.global_position.distance_to(prey.global_position))
		if goblin._combat.runner != null and goblin._combat.runner.attack != null:
			attacked = true
			break
	check(closest < 9.0, "se acerca a la presa (a %.1f m)" % closest)
	check(attacked, "la ataca (en %.1f s, %s)" % [t, goblin._combat.runner.attack.id if attacked else &"-"])
	print("GOBLIN: %d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures else 0)
