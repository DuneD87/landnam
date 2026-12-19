extends Node3D

## godot --headless --path . res://tests/monsters/test_ogre.tscn
## El ogro de las cuevas: su tamaño, sus clips, el arma de dos manos a su escala en el puño (y dónde cae su
## cabeza en los golpes), el sitio que necesita, que va con los trasgos y que persigue y ataca.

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


func _box(center: Vector3, size: Vector3) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = PhysicsLayers.WORLD
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	add_child(body)
	body.global_position = center


func _run() -> void:
	var planet := _planet()
	_box(Vector3(0, -0.5, 0), Vector3(300, 1, 300))
	# Un techo bajo (4 m) lejos, para has_room.
	_box(Vector3(80, 4.5, 80), Vector3(10, 1, 10))
	await get_tree().physics_frame
	var space := get_world_3d().direct_space_state
	check(Ogre.has_room(space, Vector3(0, 0, 0), Vector3.UP), "cabe en campo abierto")
	check(not Ogre.has_room(space, Vector3(80, 0, 80), Vector3.UP), "no cabe bajo un techo a 4 m")

	var ogre := (load(Ogre.OGRE_SCENE) as PackedScene).instantiate() as Ogre
	ogre.weapon = load(Ogre.WEAPONS[0]) as ItemData
	add_child(ogre)
	ogre.equip(ogre.weapon)
	ogre.planet = planet
	ogre.global_position = Vector3(0, 0.05, 0)
	var player := ogre._anim_player()
	for clip in [&"idle", &"walk", &"run", &"smash", &"hammer", &"spin", &"charge", &"hurt", &"death"]:
		check(player.has_animation(clip), "trae %s" % clip)
	check(not ogre.climbs and not ogre.fears_fire, "no trepa y el fuego no lo aparta")
	var skel := ogre.get_skeleton()
	# Las poses, con el árbol de animación quieto: si no, pisa la que se pone a mano.
	var tree := ogre.get_node(^"NPCModel/AnimationTree") as AnimationTree
	tree.active = false
	ogre.set_physics_process(false)
	player.play(&"walk")
	player.seek(0.0, true)
	await get_tree().process_frame
	var head := (skel.global_transform * skel.get_bone_global_pose(skel.find_bone("Head")).origin - ogre.global_position).y
	check(head > 3.6 and head < 4.5, "dos veces y media un hombre (de pie, cabeza a %.1f m)" % head)
	player.play(&"idle")
	player.seek(0.0, true)
	await get_tree().process_frame

	check(ogre._weapon_node != null and ogre._weapon_node.get_parent() == skel, "lleva el arma (%s) colgada del esqueleto" % ogre.weapon.id)
	var tip := ogre.hit_point(Ogre.WEAPON_HEAD)
	var hand := skel.global_transform * skel.get_bone_global_pose(skel.find_bone("RightHand")).origin
	var length := ogre._weapon_length * ogre._weapon_node.global_basis.get_scale().x
	check(length > 1.8 and length < 4.5, "a su escala (%.1f m de arma)" % length)
	check(tip.distance_to(hand) > length * 0.6 and tip.distance_to(hand) < length * 1.1,
		"la cabeza del arma queda a su largo del puño (%.1f m)" % tip.distance_to(hand))
	print("  quieto: puño %s, cabeza del arma %s" % [hand - ogre.global_position, tip - ogre.global_position])
	for pose in [[&"smash", 1.15], [&"hammer", 1.65], [&"spin", 0.9]]:
		player.play(pose[0])
		player.seek(pose[1], true)
		await get_tree().process_frame
		var at: Vector3 = ogre.hit_point(Ogre.WEAPON_HEAD) - ogre.global_position
		var fist: Vector3 = skel.global_transform * skel.get_bone_global_pose(skel.find_bone("RightHand")).origin - ogre.global_position
		print("  %s a %.2f s: puño %s, cabeza del arma %s" % [pose[0], pose[1], fist, at])
		if pose[0] != &"spin":
			check(at.z > 1.5 and at.y < fist.y + 0.5, "en %s la cabeza del arma baja por delante (%.1f m delante, %.1f m alto)" % [pose[0], at.z, at.y])
	player.stop()
	tree.active = true
	ogre.set_physics_process(true)
	var smash := load("res://data/fauna/combat/attacks/ogre_smash.tres") as CreatureAttack
	check(ogre.hit_kind(smash.hits[0]) == ogre.weapon.damage_kind, "hiere como su arma")

	var goblin := (load(Goblin.GOBLIN_SCENE) as PackedScene).instantiate() as Goblin
	add_child(goblin)
	goblin.planet = planet
	goblin.global_position = Vector3(10, 0.05, 0)
	check(ogre.is_ally(goblin) and goblin.is_ally(ogre), "trasgos y ogro son aliados")
	goblin.queue_free()

	ogre.perception.set_physics_process(false)
	var prey := Node3D.new()
	add_child(prey)
	prey.global_position = Vector3(0, 0, 24)
	ogre.hunt(prey)
	var attacked := false
	var closest := INF
	var t := 0.0
	while t < 15.0:
		await get_tree().physics_frame
		t += get_physics_process_delta_time()
		closest = minf(closest, ogre.global_position.distance_to(prey.global_position))
		if ogre._combat.runner != null and ogre._combat.runner.attack != null:
			attacked = true
			break
	check(attacked, "la ataca (en %.1f s, %s, a %.1f m)" % [t, ogre._combat.runner.attack.id if attacked else &"-", closest])
	print("OGRE: %d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures else 0)
