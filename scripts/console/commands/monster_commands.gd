class_name MonsterCommands
extends ConsoleCommandGroup

## Monstruos: espectros, trasgos y ogros, el guardián de las cuevas y Cthulhu.


func _register() -> void:
	_add("wraith", "wraith [amount] [distance] | spawn [amount] | status | clear", "CON_HELP_WRAITH",
		_cmd_wraith, 0, _words(["spawn", "status", "clear"]))
	_add("goblin", "goblin [amount] [distance] | spawn [amount] | status | mouths | mouth [amount] | clear",
		"CON_HELP_GOBLIN", _cmd_goblin, 0, _words(["spawn", "status", "mouths", "mouth", "clear"]))
	_add("ogre", "ogre [axe|hammer|maul|greatsword|labrys] [distance] | clear", "CON_HELP_OGRE",
		_cmd_ogre, 0, _words(["axe", "hammer", "maul", "greatsword", "labrys", "clear"]))
	_add("guardian", "guardian [status | find | tp | wake | kill | reset]", "CON_HELP_GUARDIAN",
		_cmd_guardian, 0, _words(["status", "find", "tp", "wake", "kill", "reset"]))
	_add("cthulhu", "cthulhu [spawn | omen | gaze [distance] | minions | leave | reset | off <part>]", "CON_HELP_CTHULHU",
		_cmd_cthulhu, 0, _words(["spawn", "omen", "gaze", "minions", "leave", "reset", "off"]))


## Espectros (Wraith). Con un número (o nada) suelta un grupo delante, en el suelo a la altura del
## jugador: dentro de una cueva, en ella (no encima, en la superficie). spawn se lo pide al
## WraithDirector (fuera de la vista, como cuando salen solos), status dice cómo va su cuenta y clear
## los quita a todos.
func _cmd_wraith(args: PackedStringArray) -> String:
	return _cave_monsters(args, Wraith.SCENE_PATH, Wraith.WRAITH_GROUP, &"wraith_director", "CON_WRAITH")


## Trasgos (Goblin): lo mismo que los espectros, con su director (GoblinDirector), y además los de las
## bocas de las cuevas (CaveMouthGoblins): mouths dice cómo van y mouth los saca en la más cercana.
func _cmd_goblin(args: PackedStringArray) -> String:
	if args.size() > 0 and args[0].to_lower() in ["mouths", "mouth"]:
		var outside := get_tree().get_first_node_in_group(&"cave_mouth_goblins") as CaveMouthGoblins
		if outside == null:
			return paint(COLOR_ERR, tr("CON_GOBLIN_NO_DIRECTOR"))
		if args[0].to_lower() == "mouths":
			return paint(COLOR_OK, outside.describe())
		var wanted := clampi(args[1].to_int(), 1, 12) if args.size() > 1 and args[1].is_valid_int() else -1
		var made := outside.spawn_nearest(wanted)
		if made == 0:
			return paint(COLOR_ERR, tr("CON_GOBLIN_NO_MOUTH"))
		return paint(COLOR_OK, tr("CON_GOBLIN_MOUTH_SPAWNED") % made)
	return _cave_monsters(args, Goblin.GOBLIN_SCENE, Goblin.GOBLIN_GROUP, &"goblin_director", "CON_GOBLIN")


## Los comandos de los monstruos de las cuevas: [scene_path] y [group] de la especie, el grupo de su
## WraithDirector y el prefijo de sus textos ([texts]_SPAWNED, _CLEARED, _NO_DIRECTOR).
func _cave_monsters(args: PackedStringArray, scene_path: String, group: StringName, director_group: StringName,
		texts: String) -> String:
	var player := _get_planet_player()
	if player == null:
		return paint(COLOR_ERR, tr("CON_NO_PLAYER_PLANET"))
	if args.size() > 0 and args[0].to_lower() == "clear":
		return paint(COLOR_OK, tr(texts + "_CLEARED") % _clear_group(group))
	var director := get_tree().get_first_node_in_group(director_group) as WraithDirector
	if args.size() > 0 and args[0].to_lower() in ["spawn", "status"]:
		if director == null:
			return paint(COLOR_ERR, tr(texts + "_NO_DIRECTOR"))
		if args[0].to_lower() == "status":
			return paint(COLOR_OK, director.describe())
		var wanted := clampi(args[1].to_int(), 1, 12) if args.size() > 1 and args[1].is_valid_int() else -1
		var made := director.spawn_group(wanted)
		if made == 0:
			return paint(COLOR_ERR, tr("CON_WRAITH_NO_SPOT"))
		return paint(COLOR_OK, tr(texts + "_SPAWNED") % made)
	var count := clampi(args[0].to_int(), 1, 12) if args.size() > 0 and args[0].is_valid_int() else 6
	var distance := clampf(args[1].to_float(), 3.0, 60.0) if args.size() > 1 and args[1].is_valid_float() else 12.0
	var scene: PackedScene = load(scene_path)
	var up := -player.gravity_direction.normalized()
	var forward := _facing(player, up)
	var side := up.cross(forward)
	var space := player.get_world_3d().direct_space_state
	var chest := player.global_position + up * 1.2
	var leader: Wraith = null
	var placed := 0
	for i in count:
		var spread := (float(i) - (count - 1) * 0.5) * 1.8
		var aim := chest + forward * (distance + randf_range(-1.5, 1.5)) + side * spread
		# Hasta donde llega sin atravesar roca (la pared de la cueva), y de ahí al suelo.
		var query := PhysicsRayQueryParameters3D.create(chest, aim, PhysicsLayers.WORLD)
		var hit := space.intersect_ray(query)
		if not hit.is_empty():
			aim = hit.position - (aim - chest).normalized() * 0.8
		query = PhysicsRayQueryParameters3D.create(aim, aim - up * 25.0, PhysicsLayers.WORLD)
		hit = space.intersect_ray(query)
		if hit.is_empty():
			continue
		var wraith := scene.instantiate() as Wraith
		get_tree().current_scene.add_child(wraith)
		_place_creature(wraith, player, hit.position + up * 0.3)
		wraith.look_at(wraith.global_position - (player.global_position - wraith.global_position).slide(up), up)
		if leader == null:
			leader = wraith
		else:
			wraith.join_group(leader)
		placed += 1
	if placed == 0:
		return paint(COLOR_ERR, tr("CON_WRAITH_NO_ROOM"))
	return paint(COLOR_OK, tr(texts + "_SPAWNED") % placed)


## Un ogro delante (en el suelo, a [distance] m, 14 si no se dice), con el arma que se pida o una al azar;
## clear los quita.
func _cmd_ogre(args: PackedStringArray) -> String:
	var player := _get_planet_player()
	if player == null:
		return paint(COLOR_ERR, tr("CON_NO_PLAYER_PLANET"))
	if args.size() > 0 and args[0].to_lower() == "clear":
		return paint(COLOR_OK, tr("CON_OGRE_CLEARED") % _clear_group(Ogre.OGRE_GROUP))
	const WEAPONS := {"axe": 0, "hammer": 1, "maul": 2, "greatsword": 3, "labrys": 4}
	var item: ItemData = null
	var distance := 14.0
	for arg in args:
		if WEAPONS.has(arg.to_lower()):
			item = load(Ogre.WEAPONS[WEAPONS[arg.to_lower()]]) as ItemData
		elif arg.is_valid_float():
			distance = clampf(arg.to_float(), 4.0, 60.0)
	var up := -player.gravity_direction.normalized()
	var forward := _facing(player, up)
	var space := player.get_world_3d().direct_space_state
	var chest := player.global_position + up * 1.2
	var aim := chest + forward * distance
	var query := PhysicsRayQueryParameters3D.create(chest, aim, PhysicsLayers.WORLD)
	var hit := space.intersect_ray(query)
	if not hit.is_empty():
		aim = hit.position - forward * 1.5
	query = PhysicsRayQueryParameters3D.create(aim + up * 6.0, aim - up * 30.0, PhysicsLayers.WORLD)
	hit = space.intersect_ray(query)
	if hit.is_empty():
		return paint(COLOR_ERR, tr("CON_WRAITH_NO_ROOM"))
	var ogre := (load(Ogre.OGRE_SCENE) as PackedScene).instantiate() as Ogre
	if item != null:
		ogre.weapon = item
	get_tree().current_scene.add_child(ogre)
	if item != null:
		ogre.equip(item)
	_place_creature(ogre, player, hit.position + up * 0.3)
	ogre.look_at(ogre.global_position + forward, up)
	return paint(COLOR_OK, tr("CON_OGRE_SPAWNED") % String(ogre.weapon.id if ogre.weapon != null else &"-"))


## El guardián de las bajadas al nivel 2 de las cuevas (CaveGuardian): estado, la bajada más cercana
## (find, o tp para ir a su sala), sacarlo (wake), matarlo (kill) o devolverlo a la vida (reset).
func _cmd_guardian(args: PackedStringArray) -> String:
	var guardian := CaveGuardian.of(get_tree())
	if guardian == null:
		return paint(COLOR_ERR, tr("CON_GUARDIAN_NONE"))
	var sub := args[0].to_lower() if args.size() > 0 else "status"
	match sub:
		"find", "tp":
			var found := guardian.find_descent()
			if found.is_empty():
				return paint(COLOR_ERR, tr("CON_GUARDIAN_NO_DESCENT"))
			if sub == "tp":
				if not guardian.teleport_to(found):
					return paint(COLOR_ERR, tr("CON_GUARDIAN_NO_DESCENT"))
				return paint(COLOR_OK, tr("CON_GUARDIAN_TP_DONE"))
			return paint(COLOR_INFO, tr("CON_GUARDIAN_FOUND") % [found.distance,
				tr("CON_GUARDIAN_CONNECTS") if found.connects else tr("CON_GUARDIAN_DEAD_END")])
		"wake":
			return paint(COLOR_OK, tr("CON_GUARDIAN_WOKEN")) if guardian.wake() else paint(COLOR_ERR, tr("CON_GUARDIAN_NO_WAKE"))
		"kill":
			guardian.debug_kill()
			return paint(COLOR_OK, tr("CON_GUARDIAN_KILLED"))
		"reset":
			guardian.debug_reset()
			return paint(COLOR_OK, tr("CON_GUARDIAN_RESET"))
	return paint(COLOR_OK, guardian.describe())


## Cthulhu (CthulhuDirector): sin argumento dice dónde está; spawn trae la tormenta y lo saca en unos
## segundos a la distancia normal, gaze lo planta fuera del agua delante, leave lo hunde y reset quita
## la espera entre encuentros.
func _cmd_cthulhu(args: PackedStringArray) -> String:
	var director := get_tree().get_first_node_in_group(&"cthulhu_director") as CthulhuDirector
	if director == null:
		return paint(COLOR_ERR, tr("CON_NO_CTHULHU"))
	var sub := args[0].to_lower() if args.size() > 0 else ""
	match sub:
		"spawn":
			if not director.summon():
				return paint(COLOR_ERR, director.describe())
		"omen":
			if not director.summon(CthulhuDirector.OMEN_TIME):
				return paint(COLOR_ERR, director.describe())
		"gaze":
			var distance := args[1].to_float() if args.size() > 1 and args[1].is_valid_float() else 420.0
			return paint(COLOR_OK, director.summon_facing(clampf(distance, 150.0, 1500.0)))
		"minions":
			return paint(COLOR_OK, director.launch_minions())
		"off":
			return paint(COLOR_INFO, director.debug_toggle(args[1].to_lower() if args.size() > 1 else ""))
		"leave":
			director.dismiss()
		"reset":
			director.dismiss(true)
			director.restore_save_data({})
	return paint(COLOR_INFO, director.describe())
